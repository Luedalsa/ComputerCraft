-- agent.lua
-- Agent: la frontera entre la logica del sistema y el nodo fisico (la turtle).
-- Es el UNICO modulo que toca la API `turtle`; el resto del codigo (deployer, pitp,
-- ...) habla con el agente y nunca con la turtle directamente. Es el patron
-- adapter / anti-corruption layer de un sistema distribuido: si cambia el actuador
-- (otra version de CC:Tweaked, otro tipo de nodo, un mock para pruebas), solo cambia
-- este archivo.
--
-- El agente se divide en cuatro responsabilidades:
--   agent.sensor     lecturas sin efectos (observa el entorno)
--   agent.actuator   acciones con efecto en el mundo (place, dig, drop)
--   agent.tool       herramientas equipables (pico, wrench...) por lado
--   agent.inventory  estado local del nodo: consultas, snapshots y cursor
--
-- Cursor: turtle.select es estado mutable compartido (como un registro global), asi
-- que cada accion del agente que lo necesita lo posiciona por si misma (select + accion)
-- en vez de depender de lo que dejo la operacion anterior.
--
-- Uso:
--   local agent = require("agent")
--   local slot = agent.inventory.findSlot("minecraft:rail")
--   local ok, err = agent.actuator.placeFromInventory("minecraft:rail")

-- Global de ComputerCraft (se lee con rawget para evitar avisos del analizador)
local turtleApi = rawget(_G, "turtle")
assert(turtleApi, "agent.lua debe ejecutarse en una turtle")

local SLOT_COUNT = 16

-- Lado de la herramienta -> funcion que equipa/desequipa ahi
local EQUIP_BY_SIDE = {
    left = turtleApi.equipLeft,
    right = turtleApi.equipRight,
}

local agent = {
    SLOT_COUNT = SLOT_COUNT,
    sensor = {},
    actuator = {},
    tool = {},
    inventory = {},
}

local sensor, actuator, tool, inventory = agent.sensor, agent.actuator, agent.tool, agent.inventory

-- ------------------------------------------------------------------ sensor

--- Nombre del bloque que hay delante (nil si esta libre).
-- @return string|nil
function sensor.frontBlockName()
    local has, block = turtleApi.inspect()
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
    for slot = 1, SLOT_COUNT do
        if matches(turtleApi.getItemDetail(slot, displayName ~= nil), name, displayName) then
            return slot
        end
    end
    return nil
end

--- Cantidad total del item en todas las ranuras.
-- @return number
function inventory.countOf(name, displayName)
    local total = 0
    for slot = 1, SLOT_COUNT do
        if matches(turtleApi.getItemDetail(slot, displayName ~= nil), name, displayName) then
            total = total + turtleApi.getItemCount(slot)
        end
    end
    return total
end

--- Primera ranura vacia.
-- @return number|nil
function inventory.findEmptySlot()
    for slot = 1, SLOT_COUNT do
        if turtleApi.getItemCount(slot) == 0 then return slot end
    end
    return nil
end

--- Cantidad de ranuras vacias.
-- @return number
function inventory.emptySlotCount()
    local n = 0
    for slot = 1, SLOT_COUNT do
        if turtleApi.getItemCount(slot) == 0 then n = n + 1 end
    end
    return n
end

--- Snapshot del inventario: { nombre = cantidad total } en este instante.
-- Comparar dos snapshots (antes/despues) da el delta confirmado, que es como pitp
-- verifica una entrega (el ack lo da el estado observado, no el mensaje enviado).
-- @return table
function inventory.snapshot()
    local counts = {}
    for slot = 1, SLOT_COUNT do
        local detail = turtleApi.getItemDetail(slot)
        if detail then counts[detail.name] = (counts[detail.name] or 0) + detail.count end
    end
    return counts
end

--- Iterador perezoso sobre las ranuras ocupadas: for slot, detail in ... do
-- El detalle de cada ranura se lee al llegar a ella, asi que refleja los cambios
-- hechos por el cuerpo del bucle en ranuras anteriores.
function inventory.occupiedSlots()
    local slot = 0
    return function()
        while slot < SLOT_COUNT do
            slot = slot + 1
            local detail = turtleApi.getItemDetail(slot)
            if detail then return slot, detail end
        end
        return nil
    end
end

--- Deja el cursor en la ranura 1 (posicion de reposo).
function inventory.resetCursor()
    turtleApi.select(1)
end

-- ------------------------------------------------------------------ tool

--- Falla si `side` no es un lado valido para equipar ("left" o "right").
-- @param label string|nil  nombre de la opcion de configuracion, para el mensaje
function tool.assertValidSide(side, label)
    if not EQUIP_BY_SIDE[side] then
        error(("%s debe ser 'left' o 'right' (recibido: %s)"):format(label or "side", tostring(side)), 2)
    end
end

--- Equipa en `side` el item de la ranura `slot`.
-- @return boolean, string|nil
function tool.equipFromSlot(side, slot)
    tool.assertValidSide(side, "side")
    turtleApi.select(slot)
    return EQUIP_BY_SIDE[side]()
end

--- Quita lo equipado en `side` y lo deja en la ranura `slot`, que debe estar vacia
-- (equipar con una ranura vacia seleccionada desequipa y devuelve el item al inventario).
-- La API no permite consultar que hay equipado, asi que quien llama debe llevar la cuenta.
-- @return boolean, string|nil
function tool.unequipIntoSlot(side, slot)
    tool.assertValidSide(side, "side")
    turtleApi.select(slot)
    return EQUIP_BY_SIDE[side]()
end

-- ------------------------------------------------------------------ actuator

--- Cava el bloque de delante con la herramienta equipada en `toolSide`.
-- @return boolean, string|nil
function actuator.digFront(toolSide)
    tool.assertValidSide(toolSide, "toolSide")
    return turtleApi.dig(toolSide)
end

--- Selecciona el item y lo coloca / usa delante.
-- @return boolean, string|nil
function actuator.placeFromInventory(name, displayName)
    local slot = inventory.findSlot(name, displayName)
    if not slot then
        return false, "no hay " .. inventory.describe(name, displayName) .. " en el inventario"
    end
    turtleApi.select(slot)
    local ok, err = turtleApi.place()
    if not ok then return false, tostring(err) end
    return true
end

--- Suelta hacia abajo el stack entero de la ranura `slot`.
-- @return number  cantidad que NO cupo y sigue en la ranura (0 = todo entregado)
function actuator.dropBelow(slot)
    turtleApi.select(slot)
    turtleApi.dropDown()
    return turtleApi.getItemCount(slot)
end

return agent
