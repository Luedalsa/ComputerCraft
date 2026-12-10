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
--   agent.actuator     acciones con efecto en el mundo (place, dig, drop, craft) y el ciclo
--                      fisico del minecart packet PITP (placeMinecartPacket/collect...)
--   agent.tool         herramientas equipables (pico, wrench...) por lado
--   agent.inventory    estado local del nodo: consultas (incluidos los minecart packet),
--                      snapshots, transferencias y cursor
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

-- Global de ComputerCraft (se lee con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")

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

-- pitp_config y pitp_protocol se cargan en la primera llamada, no al cargar este modulo:
-- pitp_protocol requiere agent, asi que hacerlo arriba crearia un ciclo de require.
local function pitpModules()
    return require("pitp_config"), require("pitp_protocol")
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

--- Nombre del bloque que hay debajo (nil si esta libre).
-- @return string|nil
function sensor.downBlockName()
    local has, block = turtleNode().inspectDown()
    return has and block.name or nil
end

-- Bloque que hay debajo con su estado (propiedades como `facing`), o nil si esta libre.
-- @return table|nil  { name = string, state = table }
function sensor.downBlock()
    local has, block = turtleNode().inspectDown()
    if not has then return nil end
    return { name = block.name, state = block.state or {} }
end

--- Combustible disponible, en movimientos. math.huge si el servidor no exige combustible.
-- @return number
function sensor.fuelLevel()
    local level = turtleNode().getFuelLevel()
    if level == "unlimited" then return math.huge end
    return level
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

-- Selector interno del buffer de almacenamiento portatil (portable storage interface).
local BUFFER_SELECTOR = "create:portable_storage_interface"

-- Resuelve el lado de la turtle donde esta conectado el buffer.
-- @return string|nil, string|nil  lado (front/back/left/right/up/down) o nil+error
local function bufferSide()
    local _, name = peripherals.discover(BUFFER_SELECTOR)
    if not name then
        return nil, "no se encontro el periferico " .. BUFFER_SELECTOR
    end

    -- El nombre fisico del periferico indica el lado; la API de turtle usa up/down.
    local side = name
    if side == "top" then side = "up" end
    if side == "bottom" then side = "down" end

    local validSide = { front = true, back = true, left = true, right = true, up = true, down = true }
    if not validSide[side] then
        return nil, ("el portable storage interface esta en '%s' (no es un lado adyacente de la turtle)"):format(tostring(name))
    end
    return side
end

--- Mueve el stack de la ranura `slot` de la turtle al buffer (portable storage interface).
-- @param slot number  ranura de la turtle a vaciar
-- @return boolean, string|nil  true si se movio todo, o false y el motivo
function inventory.pushToBuffer(slot)
    local t = turtleNode()
    local side, err = bufferSide()
    if not side then return false, err end

    local ok, derr = actuator.dropFromSlot(slot, side)
    if not ok then
        inventory.resetCursor()
        return false, ("no se pudo soltar la ranura %d: %s"):format(slot, tostring(derr))
    end
    if t.getItemCount(slot) > 0 then
        inventory.resetCursor()
        return false, ("el portable storage interface no acepto todo (quedan %d en la ranura %d)")
            :format(t.getItemCount(slot), slot)
    end
    return true
end

--- Saca items del buffer (portable storage interface) al inventario de la turtle.
-- Succiona desde el buffer hacia `slot` / la ranura seleccionada / la primera libre.
-- @param count number|nil  cantidad maxima a sacar (nil = un stack completo, comportamiento de suck)
-- @param slot number|nil  ranura destino; si se omite, se mantiene la seleccionada
-- @return boolean, string|nil  true si se saco algo, o false y el motivo
function inventory.pullFromBuffer(count, slot)
    local t = turtleNode()
    local side, err = bufferSide()
    if not side then return false, err end
    if slot then t.select(slot) end

    local ok, serr
    if side == "front" then
        ok, serr = t.suck(count)
    elseif side == "up" then
        ok, serr = t.suckUp(count)
    elseif side == "down" then
        ok, serr = t.suckDown(count)
    elseif side == "back" then
        t.turnRight(); t.turnRight()
        ok, serr = t.suck(count)
        t.turnRight(); t.turnRight()
    elseif side == "left" then
        t.turnLeft()
        ok, serr = t.suck(count)
        t.turnRight()
    elseif side == "right" then
        t.turnRight()
        ok, serr = t.suck(count)
        t.turnLeft()
    else
        return false, "lado invalido: " .. tostring(side)
    end

    if not ok then return false, tostring(serr or "no se pudo sacar items del buffer") end
    return true
end

--- Mueve hasta `count` items de la ranura `fromSlot` a `toSlot`.
-- La turtle solo apila si `toSlot` esta vacia o tiene el mismo item, asi que el numero
-- movido puede ser menor que `count`.
-- @param fromSlot number  ranura origen
-- @param toSlot number  ranura destino
-- @param count number|nil  maximo a mover (nil = todo el stack)
-- @return number, string|nil  items movidos, o 0 y el motivo si falla
function inventory.transfer(fromSlot, toSlot, count)
    local t = turtleNode()
    if fromSlot == toSlot then return 0 end

    local before = t.getItemCount(fromSlot)
    t.select(fromSlot)
    local ok, err = t.transferTo(toSlot, count)
    if not ok then return 0, tostring(err) end
    return before - t.getItemCount(fromSlot)
end

-- Memoria del flush: items que la turtle movio al buffer y de los que aun no se ha
-- recuperado todo, con la ranura de origen para devolverlos a su sitio. Nil si no hay
-- ningun flush pendiente de deshacer. Se acumula entre flush() consecutivos: unflush()
-- recupera todo lo movido desde la ultima recuperacion.
local flushedManifest = nil

--- Indica si el detalle leido del buffer corresponde a la entrada del manifiesto: mismo
-- item y, si se registraron, mismo nombre visible y mismo hash NBT (los minecart packet
-- se distinguen por su hash).
-- @param entry table  entrada de flushedManifest
-- @param detail table  detalle leido de la turtle
-- @return boolean
local function entryMatches(entry, detail)
    return entry.name == detail.name
        and (entry.displayName == nil or detail.displayName == nil
            or entry.displayName == detail.displayName)
        and (entry.nbt == nil or detail.nbt == nil or entry.nbt == detail.nbt)
end

--- Entradas del manifiesto a las que aun les falta el item leido.
-- @param manifest table
-- @param detail table
-- @return table  lista (vacia si el item no salio del flush)
local function pendingEntries(manifest, detail)
    local entries = {}
    for _, entry in ipairs(manifest) do
        if entry.count > 0 and entryMatches(entry, detail) then
            entries[#entries + 1] = entry
        end
    end
    return entries
end

--- Devuelve al buffer los items ajenos al flush que unflush() tuvo que apartar.
-- @param slots table  lista de ranuras ocupadas por esos items
-- @return boolean, string|nil
local function returnForeignToBuffer(slots)
    for _, slot in ipairs(slots) do
        if inventory.detail(slot) ~= nil then
            local ok, err = inventory.pushToBuffer(slot)
            if not ok then return false, err end
        end
    end
    return true
end

--- Vacia todo el inventario de la turtle en el buffer (portable storage interface).
-- Recuerda lo movido (item, cantidad y ranura de origen) para que inventory.unflush()
-- pueda recuperarlo.
-- @return boolean, string|nil  true si se vacio todo, o false y el motivo
function inventory.flush()
    local manifest = flushedManifest or {}
    for slot, _ in inventory.occupiedSlots() do
        local detail = inventory.detail(slot, true)
        local ok, err = inventory.pushToBuffer(slot)
        if not ok then
            flushedManifest = #manifest > 0 and manifest or nil
            inventory.resetCursor()
            return false, err
        end
        if detail then
            manifest[#manifest + 1] = {
                slot = slot,
                name = detail.name,
                displayName = detail.displayName,
                nbt = detail.nbt,
                count = detail.count,
            }
        end
    end
    flushedManifest = #manifest > 0 and manifest or nil
    inventory.resetCursor()
    return true
end

--- Deshace el flush: recupera del buffer los items que la turtle habia movido alli.
-- Saca stacks del buffer y los devuelve a su ranura de origen (o a otra libre si esa ya
-- esta ocupada). Los items que el buffer entrega y no salieron de un flush se apartan y se
-- devuelven al buffer al final, para no mezclarlos con los recuperados.
-- Si el buffer no contiene todo lo pendiente, recupera lo que haya y conserva el resto en
-- memoria para reintentarlo en otra llamada.
-- @return boolean, string|nil  true si se recupero todo, o false y el motivo
function inventory.unflush()
    if not flushedManifest then
        return false, "no hay ningun flush pendiente de deshacer"
    end

    local manifest = flushedManifest
    local pending = 0
    for _, entry in ipairs(manifest) do pending = pending + entry.count end
    if pending == 0 then
        flushedManifest = nil
        return true
    end

    local foreign = {} -- ranuras con items ajenos al flush, a devolver al buffer al final
    local function giveUp(reason)
        local ok, ferr = returnForeignToBuffer(foreign)
        if not ok then
            reason = reason
                .. (" (ademas, no se pudo devolver al buffer un item ajeno al flush: %s)")
                    :format(tostring(ferr))
        end
        return false, reason
    end

    -- Ranura donde dejar el proximo stack sacado del buffer. Se evitan las ranuras de
    -- origen pendientes: si el buffer entrega un item ajeno y lo ocupa, luego no podria
    -- devolverse a su sitio el item del flush que la necesita.
    local function stagingSlot()
        local t = turtleNode()
        local reserved, fallback = {}, nil
        for _, entry in ipairs(manifest) do
            if entry.count > 0 then reserved[entry.slot] = true end
        end
        for slot = 1, SLOT_COUNT do
            if t.getItemCount(slot) == 0 then
                if not reserved[slot] then return slot end
                fallback = fallback or slot
            end
        end
        return fallback
    end

    while pending > 0 do
        local staging = stagingSlot()
        if not staging then
            return giveUp(("no hay ranuras libres para recuperar %d item(s) del buffer"):format(pending))
        end

        local ok, err = inventory.pullFromBuffer(nil, staging)
        if not ok then
            return giveUp(("el buffer no devolvio los %d item(s) que faltan: %s")
                :format(pending, tostring(err)))
        end
        inventory.resetCursor()

        local detail = inventory.detail(staging, true)
        local entries = detail and pendingEntries(manifest, detail) or nil
        if not entries or #entries == 0 then
            -- Item ajeno: se aparta para seguir sacando y se devuelve al buffer al final.
            foreign[#foreign + 1] = staging
        else
            -- El stack sacado puede cubrir varias entradas (el buffer puede haber unido
            -- stacks del mismo item) e incluso sobrar; se reparte por cantidades.
            local left = detail.count
            for _, entry in ipairs(entries) do
                if left == 0 then break end
                local recovered = math.min(entry.count, left)
                entry.count = entry.count - recovered
                pending = pending - recovered
                left = left - recovered

                -- Se devuelve a su ranura original si sigue libre; si no, se queda donde cayo.
                local target = entry.slot
                if target ~= staging and turtleNode().getItemCount(target) == 0 then
                    inventory.transfer(staging, target, recovered)
                end
            end
        end
    end

    flushedManifest = nil
    local ok, err = returnForeignToBuffer(foreign)
    inventory.resetCursor()
    if not ok then
        return false, ("items recuperados, pero no se pudo devolver al buffer lo que no era del flush: %s")
            :format(tostring(err))
    end
    return true
end

--- Deja el cursor en la ranura 1 (posicion de reposo).
function inventory.resetCursor()
    turtleNode().select(1)
end

-- ------------------------------------------------------------------ minecart packet (PITP)

--- Ranura del inventario con un minecart packet (y, si se indica, con ese hash NBT).
-- Sin hash devuelve el primer minecart packet del protocolo.
-- @param hash string|nil
-- @param exclude table|nil  conjunto { [hash] = true } de carts que no hay que devolver
-- @return number|nil, table|nil  ranura y detalle
function inventory.findPacketSlot(hash, exclude)
    local _, protocol = pitpModules()
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail)
            and not (exclude and detail.nbt and exclude[detail.nbt])
            and (hash == nil or (detail.nbt and detail.nbt:lower() == hash:lower())) then
            return slot, detail
        end
    end
    return nil
end

--- Conjunto de hashes NBT de los minecarts packet que hay ahora en la turtle.
-- Sirve para distinguir el cart recien recogido de otros carts que ya estuvieran.
-- @return table  { [hash] = true }
function inventory.packetHashes()
    local _, protocol = pitpModules()
    local set = {}
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt then
            set[detail.nbt] = true
        end
    end
    return set
end

--- Busca un minecart packet que no estuviera antes (el recien recogido).
-- @param before table  resultado de inventory.packetHashes() antes de colocar el cart
-- @return number|nil, table|nil
function inventory.findNewPacket(before)
    local _, protocol = pitpModules()
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt and not before[detail.nbt] then
            return slot, detail
        end
    end
    return nil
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

-- Direccion de movimiento -> funcion de la turtle que mueve el nodo un bloque
local MOVE_FUNCTION_BY_DIRECTION = {
    forward = "forward",
    back = "back",
    up = "up",
    down = "down",
}

--- Mueve la turtle un bloque en `direction` (forward, back, up o down). No cava: si el
-- destino esta ocupado falla y la turtle no se mueve (el que llama decide si reintenta).
-- Consume 1 de combustible si el servidor lo exige.
-- @return boolean, string|nil
function actuator.move(direction)
    local fn = MOVE_FUNCTION_BY_DIRECTION[direction]
    if not fn then return false, "direccion invalida: " .. tostring(direction) end
    local ok, err = turtleNode()[fn]()
    if not ok then return false, tostring(err) end
    return true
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

--- Ranura con el item, o nil y el error si no esta en el inventario.
-- @return number|nil, string|nil
local function slotOf(name, displayName)
    local slot = inventory.findSlot(name, displayName)
    if not slot and displayName ~= nil then
        -- displayName es opcional: si el detalle no lo informa, basta con el nombre
        slot = inventory.findSlot(name)
    end
    if not slot then
        return nil, "no hay " .. inventory.describe(name, displayName) .. " en el inventario"
    end
    return slot
end

--- Selecciona el item y lo coloca / usa en `side` (front, up o down).
-- @return boolean, string|nil
local function placeFromInventory(side, name, displayName)
    local t = turtleNode()
    local fn = PLACE_FUNCTION_BY_SIDE[side]
    if not fn then return false, "lado invalido: " .. tostring(side) end

    local slot, serr = slotOf(name, displayName)
    if not slot then return false, serr end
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

--- Selecciona el item y lo coloca / usa abajo.
-- @return boolean, string|nil
function actuator.placeDownFromInventory(name, displayName)
    return placeFromInventory("down", name, displayName)
end

--- Coloca con precision el item `name` con placeBlock() de un automata core de Advanced
-- Peripherals (weak automata y derivados). A diferencia de place/placeUp/placeDown, la
-- orientacion del bloque no depende de hacia donde mira la turtle: la fijan las opciones.
-- Requiere un compass de Advanced Peripherals equipado en el otro lado.
--
-- placeBlock usa el item de la ranura seleccionada, por eso esta operacion vive aqui: el
-- cursor (turtle.select) y la llamada al endpoint tienen que ir juntos.
--
-- @param automataSelector  selector del endpoint del automata core (ver discover)
-- @param name string  item a colocar
-- @param options table  opciones de placeBlock:
--   x, y, z   desplazamiento en ejes del MUNDO (no relativos al rumbo), por defecto 0
--   anchor    direccion en la que "se apoya" el bloque; es la que el BlockPlaceContext
--             reporta como direccion de la mirada (getNearestLookingDirection)
--   front     direccion del frente (por defecto = anchor); top (por defecto "up")
--   Direcciones: absolutas (north, south, east, west, up, down) o relativas a la turtle
--   (front, back, left, right, top, bottom).
-- @param displayName string|nil
-- @return boolean, string|nil  true, o false y el error de placeBlock (p. ej.
--   COMPASS_NOT_EQUIPPED, OUT_OF_RANGE, CANNOT_PLACE, o un aviso de cooldown)
function actuator.placeBlockFromInventory(automataSelector, name, options, displayName)
    local t = turtleNode()
    local automata = peripherals.discover(automataSelector)
    if not automata then return false, "no hay automata core equipado" end

    local slot, serr = slotOf(name, displayName)
    if not slot then return false, serr end
    t.select(slot)
    local ok, err = automata.placeBlock(options or {})
    if not ok then return false, tostring(err) end
    return true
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

--- Craftea con la rejilla 3x3 de la turtle hasta `limit` veces.
-- La turtle tiene 16 ranuras (4x4) y coloca la rejilla 3x3 en una ventana dentro de ellas;
-- las ranuras que quedan fuera de esa ventana deben estar vacias. Requiere una crafting
-- table equipada. El resultado aparece en `outputSlot` si se indica; si no, en la ranura
-- seleccionada y, si esta ocupada, en la siguiente libre.
-- @param limit number|nil  maximo de crafteos (nil = los que permita la rejilla)
-- @param outputSlot number|nil  ranura destino del resultado (debe estar vacia)
-- @return boolean, string|nil
function actuator.craft(limit, outputSlot)
    local t = turtleNode()
    if outputSlot then t.select(outputSlot) end
    local ok, err = t.craft(limit)
    if not ok then return false, tostring(err) end
    return true
end

-- ------------------------------------------------------------------ minecart packet (PITP)
--
-- Ciclo fisico del minecart packet, igual en el storage cluster y en la computadora
-- solicitante. Toda la interaccion con la turtle (giros, place, digUp, inventario) pasa
-- por el agente.
--
-- Colocar:
--   dos vueltas a la derecha -> rail -> minecart con display name -> PSI arriba
--   -> dos vueltas a la derecha
-- Recoger:
--   dos vueltas a la derecha -> place() con wrench -> equipar pico y digUp()
--   -> dos vueltas a la derecha

local function turnAround()
    local ok, err = actuator.turnRight()
    if not ok then return false, err end
    return actuator.turnRight()
end

--- Indica si el nombre de bloque es un rail (normal, powered, detector o activator).
-- @param name string|nil
-- @return boolean
local function isRail(name)
    return type(name) == "string" and name:match("rail$") ~= nil
end

--- Recoge solo el cart (usa el wrench) y vuelve a la orientacion original. No toca el
-- bloque de encima; eso lo hace collectMinecartPacket() despues.
-- @return boolean, string|nil
local function pickUpMinecartPacket()
    local config = require("pitp_config")

    local ok, err = turnAround()
    if not ok then return false, "giro: " .. tostring(err) end

    local placed, perr = actuator.placeFromInventory(config.WRENCH)
    if not placed then
        turnAround()
        return false, "wrench: " .. tostring(perr)
    end
    sleep(config.SETTLE_DELAY)

    local back, berr = turnAround()
    if not back then return false, "giro: " .. tostring(berr) end
    return true
end

--- Coloca un minecart packet en el bloque de enfrente.
-- @param hash string|nil  si se indica, coloca exactamente el cart con ese hash NBT
-- @return boolean, string|nil
function actuator.placeMinecartPacket(hash)
    local config = require("pitp_config")

    local cartSlot = inventory.findPacketSlot(hash)
    if not cartSlot then
        if hash then
            return false, "no hay un minecart packet con el hash " .. hash .. " en el inventario"
        end
        return false, "falta en el inventario: " .. config.CART_DISPLAY_NAME
    end

    -- El PSI va encima. Se reutiliza el que ya este colocado de un ciclo anterior; si no
    -- hay nada, hace falta en el inventario. Comprobarlo antes de colocar evita dejar el
    -- cart en el mundo y tener que recuperarlo.
    local up = sensor.upBlockName()
    if up ~= nil and up ~= config.PORTABLE_STORAGE_INTERFACE then
        return false, "el bloque de encima no esta libre: " .. tostring(up)
    end
    if up == nil and not inventory.findSlot(config.PORTABLE_STORAGE_INTERFACE) then
        return false, "falta en el inventario: " .. config.PORTABLE_STORAGE_INTERFACE
    end

    local ok, err = turnAround()
    if not ok then return false, "giro: " .. tostring(err) end

    -- El rail se queda en el suelo al recoger el cart; en el siguiente pedido se reutiliza.
    local front = sensor.frontBlockName()
    if isRail(front) then
        -- ya hay via, no hace falta colocar otra
    elseif front ~= nil then
        turnAround()
        return false, "el bloque de delante no esta libre: " .. tostring(front)
    else
        if not inventory.findSlot(config.RAIL) then
            turnAround()
            return false, "falta en el inventario: " .. config.RAIL
        end
        ok, err = actuator.placeFromInventory(config.RAIL)
        if not ok then
            turnAround()
            return false, "rail: " .. tostring(err)
        end
    end

    ok, err = actuator.placeFromSlot(cartSlot)
    if not ok then
        turnAround()
        return false, "minecart: " .. tostring(err)
    end

    if up == nil then
        ok, err = actuator.placeUpFromInventory(config.PORTABLE_STORAGE_INTERFACE)
        if not ok then
            -- El cart ya esta colocado: recuperarlo para no dejar el puesto ocupado.
            turnAround()
            pickUpMinecartPacket()
            return false, "portable storage interface: " .. tostring(err)
        end
    end

    ok, err = turnAround()
    if not ok then return false, "giro: " .. tostring(err) end

    sleep(config.SETTLE_DELAY)
    return true
end

--- Recoge el minecart packet colocado en el bloque de enfrente y el PSI de encima.
-- @return boolean, string|nil
function actuator.collectMinecartPacket()
    local config = require("pitp_config")

    local picked, perr = pickUpMinecartPacket()
    if not picked then return false, perr end

    local equipped = tool.equipped(config.PICKAXE_SIDE)
    local equippedByUs = false
    if not (equipped and equipped.name == config.PICKAXE) then
        local slot = inventory.findSlot(config.PICKAXE)
        if not slot then
            return false, "falta en el inventario: " .. config.PICKAXE
        end
        local eok, eerr = tool.equipFromSlot(config.PICKAXE_SIDE, slot)
        if not eok then
            return false, "no se pudo equipar el pico: " .. tostring(eerr)
        end
        equippedByUs = true
    end

    local dug, derr = actuator.digUp(config.PICKAXE_SIDE)

    if equippedByUs then
        local empty = inventory.findEmptySlot()
        if empty then
            tool.unequipIntoSlot(config.PICKAXE_SIDE, empty)
        else
            print("Aviso: inventario lleno, el pico queda equipado")
        end
    end

    if not dug then return false, "digUp: " .. tostring(derr) end
    return true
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
