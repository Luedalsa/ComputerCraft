-- agent.lua
-- Agent: la frontera entre la logica del sistema y el nodo fisico (turtle, inventory
-- manager, ...). Es el UNICO modulo que toca las APIs `turtle` y `peripheral`; el resto
-- del codigo (deployer, pitp, cart_unloader, stock manager...) habla con el agente y
-- nunca con el hardware directamente. Es el patron adapter / anti-corruption layer de un
-- sistema distribuido: si cambia el nodo (otra version de CC:Tweaked, otro tipo de
-- actuador, un mock para pruebas), solo cambia este archivo.
--
-- Responsabilidades:
--   agent.sensor       lecturas sin efectos (observa el entorno)
--   agent.actuator     acciones con efecto en el mundo (place, dig, drop)
--   agent.tool         herramientas equipables (pico, wrench...) por lado
--   agent.inventory    estado local del nodo: consultas, snapshots y cursor
--   agent.peripherals  service discovery: localiza endpoints (perifericos) por tipo
--   agent.peripheralSet  label del peripheralset en uso (string) o nil
--   agent.panic        fallo irrecuperable del nodo (STUB)
--
-- Las partes de turtle (sensor, actuator, tool, inventory) solo funcionan en una turtle;
-- en otra computadora fallan con un error claro. peripherals y panic sirven en cualquier
-- computadora, por eso cart_unloader (inventory manager) tambien usa el agente.
--
-- Peripheral API: de `peripheral` se usa find() para descubrir endpoints por tipo (como en
-- service discovery) y, solo para el listado de diagnostico peripherals.listEndpoints(),
-- getNames() y getType(). Nunca se usa wrap, isPresent ni getMethods: fuera de find() no se
-- obtiene ni se consulta un endpoint por nombre o por lado.
--
-- Peripheralset: minecart contraption con un label (su nombre de item), p. ej.
-- "miau.peripheralset.stock_requester". Solo puede haber UNO en uso a la vez (exclusion
-- mutua sobre el frente de la turtle). agent.peripheralSet es el label del set en uso,
-- por ahora un string; lo mantiene deployer.lua, que persiste el estado entre programas.
--
-- Cursor: turtle.select es estado mutable compartido (como un registro global), asi que
-- cada accion del agente que lo necesita lo posiciona por si misma (select + accion) en
-- vez de depender de lo que dejo la operacion anterior.
--
-- Uso:
--   local agent = require("agent")
--   local slot = agent.inventory.findSlot("minecraft:rail")
--   local ok, err = agent.actuator.placeFromInventory("minecraft:rail")
--   local manager = agent.peripherals.discover("inventory_manager")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local turtleApi = rawget(_G, "turtle") -- nil si esta computadora no es una turtle

-- De peripheral solo se toman find() (discovery) y getNames()/getType() (listEndpoints)
local peripheralApi = rawget(_G, "peripheral") or {}
local peripheralFind = peripheralApi.find
local peripheralGetNames = peripheralApi.getNames
local peripheralGetType = peripheralApi.getType
assert(peripheralFind, "peripheral.find no disponible")

local SLOT_COUNT = 16

-- Lado de la herramienta -> funcion de la turtle que equipa/desequipa ahi
local EQUIP_FUNCTION_BY_SIDE = {
    left = "equipLeft",
    right = "equipRight",
}

local agent = {
    SLOT_COUNT = SLOT_COUNT,
    sensor = {},
    actuator = {},
    tool = {},
    inventory = {},
    peripherals = {},

    -- Label del peripheralset en uso (string), o nil si no hay ninguno desplegado.
    -- Lo escribe deployer.lua al desplegar/recoger; el resto solo lo lee.
    peripheralSet = nil,
}

local sensor, actuator, tool, inventory, peripherals =
    agent.sensor, agent.actuator, agent.tool, agent.inventory, agent.peripherals

--- API de la turtle; falla si este computador no es una turtle.
local function turtleNode()
    if not turtleApi then
        error("esta operacion requiere una turtle", 3)
    end
    return turtleApi
end

-- ------------------------------------------------------------------ panic (STUB)

--- Panico del nodo: un contrato esencial no se puede cumplir y seguir seria peor que parar.
--
-- STUB: de momento solo detiene la ejecucion (fail-stop) con un error que lleva el motivo.
-- TODO: contencion real (dejar la turtle en un estado seguro, avisar al operador o al
-- resto del cluster, registrar el incidente).
--
-- @param reason string  codigo corto del motivo, p. ej. "peripheralset.missing"
-- @param detail string|nil  explicacion para el humano
function agent.panic(reason, detail)
    error(("PANIC [%s] %s"):format(tostring(reason), tostring(detail or "")), 0)
end

-- ------------------------------------------------------------------ sensor

--- Nombre del bloque que hay delante (nil si esta libre).
-- @return string|nil
function sensor.frontBlockName()
    local has, block = turtleNode().inspect()
    return has and block.name or nil
end

--- Nombre del bloque que hay encima (nil si esta libre).
-- @return string|nil
function sensor.upBlockName()
    local has, block = turtleNode().inspectUp()
    return has and block.name or nil
end

-- ------------------------------------------------------------------ inventory

--- Texto legible de un item: "nombre" o "nombre (nombre visible)".
function inventory.describe(name, displayName)
    return displayName and ("%s (%s)"):format(name, displayName) or name
end

local function matches(detail, name, displayName)
    return detail ~= nil
        and detail.name == name
        and (displayName == nil or detail.displayName == displayName)
end

--- Primera ranura con el item (y, si se indica, ese nombre visible).
-- @return number|nil
function inventory.findSlot(name, displayName)
    local t = turtleNode()
    for slot = 1, SLOT_COUNT do
        if matches(t.getItemDetail(slot, displayName ~= nil), name, displayName) then
            return slot
        end
    end
    return nil
end

--- Cantidad total del item en todas las ranuras.
-- @return number
function inventory.countOf(name, displayName)
    local t = turtleNode()
    local total = 0
    for slot = 1, SLOT_COUNT do
        if matches(t.getItemDetail(slot, displayName ~= nil), name, displayName) then
            total = total + t.getItemCount(slot)
        end
    end
    return total
end

--- Primera ranura vacia.
-- @return number|nil
function inventory.findEmptySlot()
    local t = turtleNode()
    for slot = 1, SLOT_COUNT do
        if t.getItemCount(slot) == 0 then return slot end
    end
    return nil
end

--- Cantidad de ranuras vacias.
-- @return number
function inventory.emptySlotCount()
    local t = turtleNode()
    local n = 0
    for slot = 1, SLOT_COUNT do
        if t.getItemCount(slot) == 0 then n = n + 1 end
    end
    return n
end

--- Detalle de una ranura. Sin `detailed` incluye el hash NBT basico (`nbt`), que es lo
-- que usa PITP para identificar el minecart packet; con `detailed` incluye displayName...
-- @return table|nil
function inventory.detail(slot, detailed)
    return turtleNode().getItemDetail(slot, detailed)
end

--- Snapshot del inventario: { nombre = cantidad total } en este instante.
-- Comparar dos snapshots (antes/despues) da el delta confirmado, que es como pitp
-- verifica una entrega (el ack lo da el estado observado, no el mensaje enviado).
-- @return table
function inventory.snapshot()
    local t = turtleNode()
    local counts = {}
    for slot = 1, SLOT_COUNT do
        local detail = t.getItemDetail(slot)
        if detail then counts[detail.name] = (counts[detail.name] or 0) + detail.count end
    end
    return counts
end

--- Iterador perezoso sobre las ranuras ocupadas: for slot, detail in ... do
-- El detalle de cada ranura se lee al llegar a ella, asi que refleja los cambios
-- hechos por el cuerpo del bucle en ranuras anteriores.
function inventory.occupiedSlots()
    local t = turtleNode()
    local slot = 0
    return function()
        while slot < SLOT_COUNT do
            slot = slot + 1
            local detail = t.getItemDetail(slot)
            if detail then return slot, detail end
        end
        return nil
    end
end

--- Deja el cursor en la ranura 1 (posicion de reposo).
function inventory.resetCursor()
    turtleNode().select(1)
end

-- ------------------------------------------------------------------ tool

--- Falla si `side` no es un lado valido para equipar ("left" o "right").
-- @param label string|nil  nombre de la opcion de configuracion, para el mensaje
function tool.assertValidSide(side, label)
    if not EQUIP_FUNCTION_BY_SIDE[side] then
        error(("%s debe ser 'left' o 'right' (recibido: %s)"):format(label or "side", tostring(side)), 2)
    end
end

local function equip(side, slot)
    local t = turtleNode()
    tool.assertValidSide(side, "side")
    t.select(slot)
    return t[EQUIP_FUNCTION_BY_SIDE[side]]()
end

--- Equipa en `side` el item de la ranura `slot`.
-- @return boolean, string|nil
function tool.equipFromSlot(side, slot)
    return equip(side, slot)
end

--- Quita lo equipado en `side` y lo deja en la ranura `slot`, que debe estar vacia
-- (equipar con una ranura vacia seleccionada desequipa y devuelve el item al inventario).
-- @return boolean, string|nil
function tool.unequipIntoSlot(side, slot)
    return equip(side, slot)
end

--- Detalle de lo que hay equipado en `side` (nil si no hay nada o la API no lo soporta).
-- @return table|nil
function tool.equipped(side)
    local t = turtleNode()
    tool.assertValidSide(side, "side")
    local ok, detail
    if side == "left" then
        ok, detail = pcall(function() return t.getEquippedLeft() end)
    else
        ok, detail = pcall(function() return t.getEquippedRight() end)
    end
    return ok and detail or nil
end

-- ------------------------------------------------------------------ actuator

-- Lado -> funcion de la turtle que coloca/usar el item seleccionado en ese lado
local PLACE_FUNCTION_BY_SIDE = {
    front = "place",
    up = "placeUp",
    down = "placeDown",
}

-- Lado -> funcion de la turtle que suelta el stack seleccionado en ese lado
local DROP_FUNCTION_BY_SIDE = {
    front = "drop",
    up = "dropUp",
    down = "dropDown",
}

--- Gira la turtle 90 grados (no consume combustible).
-- @return boolean, string|nil
function actuator.turnRight()
    return turtleNode().turnRight()
end

--- Gira la turtle 90 grados a la izquierda (no consume combustible).
-- @return boolean, string|nil
function actuator.turnLeft()
    return turtleNode().turnLeft()
end

--- Cava el bloque de delante con la herramienta equipada en `toolSide`.
-- @return boolean, string|nil
function actuator.digFront(toolSide)
    local t = turtleNode()
    tool.assertValidSide(toolSide, "toolSide")
    return t.dig(toolSide)
end

--- Cava el bloque de arriba con la herramienta equipada en `toolSide`.
-- @return boolean, string|nil
function actuator.digUp(toolSide)
    local t = turtleNode()
    tool.assertValidSide(toolSide, "toolSide")
    return t.digUp(toolSide)
end

--- Selecciona el item y lo coloca / usa en `side` (front, up o down).
-- @return boolean, string|nil
local function placeFromInventory(side, name, displayName)
    local t = turtleNode()
    local fn = PLACE_FUNCTION_BY_SIDE[side]
    if not fn then return false, "lado invalido: " .. tostring(side) end

    local slot = inventory.findSlot(name, displayName)
    if not slot and displayName ~= nil then
        -- displayName es opcional: si el detalle no lo informa, basta con el nombre
        slot = inventory.findSlot(name)
    end
    if not slot then
        return false, "no hay " .. inventory.describe(name, displayName) .. " en el inventario"
    end
    t.select(slot)
    local ok, err = t[fn]()
    if not ok then return false, tostring(err) end
    return true
end

--- Selecciona la ranura `slot` y coloca / usa su item en `side` (front, up o down).
-- @return boolean, string|nil
function actuator.placeFromSlot(slot, side)
    local t = turtleNode()
    local fn = PLACE_FUNCTION_BY_SIDE[side or "front"]
    if not fn then return false, "lado invalido: " .. tostring(side) end
    t.select(slot)
    local ok, err = t[fn]()
    if not ok then return false, tostring(err) end
    return true
end

--- Selecciona el item y lo coloca / usa delante.
-- @return boolean, string|nil
function actuator.placeFromInventory(name, displayName)
    return placeFromInventory("front", name, displayName)
end

--- Selecciona el item y lo coloca / usa arriba.
-- @return boolean, string|nil
function actuator.placeUpFromInventory(name, displayName)
    return placeFromInventory("up", name, displayName)
end

--- Suelta hacia abajo el stack entero de la ranura `slot`.
-- @return number  cantidad que NO cupo y sigue en la ranura (0 = todo entregado)
function actuator.dropBelow(slot)
    local t = turtleNode()
    t.select(slot)
    t.dropDown()
    return t.getItemCount(slot)
end

--- Suelta el stack de la ranura `slot` en `side` (front, back, left, right, up o down).
-- Para los lados que la turtle no tiene como funcion directa (back/left/right) gira,
-- suelta y vuelve a la orientacion original.
-- @return boolean, string|nil
function actuator.dropFromSlot(slot, side)
    local t = turtleNode()
    t.select(slot)

    if DROP_FUNCTION_BY_SIDE[side] then
        return t[DROP_FUNCTION_BY_SIDE[side]]()
    end

    if side == "back" then
        t.turnRight(); t.turnRight()
        local ok, err = t.drop()
        t.turnRight(); t.turnRight()
        return ok, err
    elseif side == "left" then
        t.turnLeft()
        local ok, err = t.drop()
        t.turnRight()
        return ok, err
    elseif side == "right" then
        t.turnRight()
        local ok, err = t.drop()
        t.turnLeft()
        return ok, err
    end

    return false, "lado invalido: " .. tostring(side)
end

-- Lado (nombre de periferico de CC:T) -> funcion de la turtle que succiona de ese lado
local SUCK_FUNCTION_BY_SIDE = {
    front = "suck",
    top = "suckUp",
    bottom = "suckDown",
}

--- Succiona hasta `count` items del contenedor que hay en `side`.
-- Acepta los nombres de lado de CC:T ("front", "top", "bottom") y los de la API de la
-- turtle ("up", "down"). Para back/left/right gira, succiona y vuelve a la orientacion
-- original, igual que dropFromSlot.
-- @param side string  lado del contenedor
-- @param count number|nil  maximo de items a mover (por defecto 1)
-- @return boolean, string|nil
function actuator.suckFrom(side, count)
    local t = turtleNode()
    local limit = count or 1

    local fn
    if side == "up" then
        fn = SUCK_FUNCTION_BY_SIDE.top
    elseif side == "down" then
        fn = SUCK_FUNCTION_BY_SIDE.bottom
    else
        fn = SUCK_FUNCTION_BY_SIDE[side]
    end
    if fn then return t[fn](limit) end

    if side == "back" then
        t.turnRight(); t.turnRight()
        local ok, err = t.suck(limit)
        t.turnRight(); t.turnRight()
        return ok, err
    elseif side == "left" then
        t.turnLeft()
        local ok, err = t.suck(limit)
        t.turnRight()
        return ok, err
    elseif side == "right" then
        t.turnRight()
        local ok, err = t.suck(limit)
        t.turnLeft()
        return ok, err
    end

    return false, "lado invalido: " .. tostring(side)
end

-- ------------------------------------------------------------------ peripherals

--- Normaliza un selector de endpoint. Formas validas:
--   "inventory_manager"                          un tipo
--   { "Create_StockTicker", "stock_ticker" }     varios tipos candidatos (se prueban en orden;
--                                                sirve cuando el tipo varia segun la version)
--   { types = <tipo|lista>, name = "right" }     ademas, solo el que tenga ese nombre fisico
--                                                (lado o nombre de red) para desambiguar
-- @return table, string|nil  lista de tipos y nombre exigido
local function parseSelector(selector)
    local types, wantedName
    if type(selector) == "string" then
        types = { selector }
    elseif type(selector) == "table" then
        local spec = selector.types
        if spec == nil then spec = selector end
        types = type(spec) == "string" and { spec } or spec
        wantedName = selector.name
    end

    local valid = type(types) == "table" and #types > 0
    if valid then
        for _, ptype in ipairs(types) do
            if type(ptype) ~= "string" or ptype == "" then valid = false end
        end
    end
    if wantedName ~= nil and (type(wantedName) ~= "string" or wantedName == "") then valid = false end
    if not valid then
        error("selector de periferico invalido: se esperaba un tipo, una lista de tipos o { types = ..., name = ... }", 3)
    end
    return types, wantedName
end

--- Descubre el primer endpoint que cumple el selector (peripheral.find, por tipo exacto).
-- Se descubre en cada llamada, asi que tolera desconexiones y reconexiones.
-- @return table|nil, string|nil, string|nil  endpoint envuelto, nombre fisico y tipo con el que coincidio
function peripherals.discover(selector)
    local types, wantedName = parseSelector(selector)
    for _, ptype in ipairs(types) do
        local foundName
        -- find llama al filtro con (nombre, endpoint) por cada periferico de ese tipo
        local endpoint = peripheralFind(ptype, function(name)
            if wantedName and name ~= wantedName then return false end
            foundName = foundName or name
            return true
        end)
        if endpoint then return endpoint, foundName, ptype end
    end
    return nil
end

--- Descubre TODOS los endpoints que cumplen el selector (peripheral.find sobre cada tipo).
-- Util cuando varios perifericos del mismo tipo son validos a la vez (p. ej. un modem
-- cableado y otro inalambrico en la misma computadora). Sin duplicados por nombre fisico.
-- @return table  lista de { endpoint = table, name = string, type = string } (vacia si no hay)
function peripherals.discoverAll(selector)
    local types, wantedName = parseSelector(selector)
    local found, seen = {}, {}
    for _, ptype in ipairs(types) do
        -- find llama al filtro con (nombre, endpoint) por cada periferico de ese tipo
        peripheralFind(ptype, function(name, endpoint)
            if wantedName and name ~= wantedName then return false end
            if not seen[name] then
                seen[name] = true
                found[#found + 1] = { endpoint = endpoint, name = name, type = ptype }
            end
            return true
        end)
    end
    return found
end

--- Indica si hay ahora algun endpoint que cumple el selector.
-- @return boolean
function peripherals.isReachable(selector)
    return peripherals.discover(selector) ~= nil
end

--- Lista TODOS los endpoints visibles ahora, sin filtrar por tipo: el volcado completo del
-- registro de servicios, pensado para diagnostico (que ve realmente esta computadora).
-- Es una foto del instante: un endpoint que se desconecta entre getNames y getType se omite.
-- Solo lee nombres y tipos; no envuelve (wrap) ningun endpoint.
-- @return table  lista ordenada por nombre de { name = string, types = { string, ... } }
function peripherals.listEndpoints()
    assert(peripheralGetNames and peripheralGetType, "peripheral.getNames/getType no disponible")
    local endpoints = {}
    for _, name in ipairs(peripheralGetNames()) do
        local types = { peripheralGetType(name) }
        if #types > 0 then
            endpoints[#endpoints + 1] = { name = name, types = types }
        end
    end
    table.sort(endpoints, function(a, b) return a.name < b.name end)
    return endpoints
end

return agent
