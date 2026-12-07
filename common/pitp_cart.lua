-- pitp_cart.lua
-- Rutinas fisicas del minecart packet: colocarlo y recogerlo con la turtle.
-- Las usan tanto el storage cluster (servidor) como la computadora solicitante.
--
-- Colocar:
--   dos vueltas a la derecha -> rail -> minecart con display name -> PSI arriba
--   -> dos vueltas a la derecha
-- Recoger:
--   dos vueltas a la derecha -> place() con wrench -> equipar pico y digUp()
--   -> dos vueltas a la derecha
--
-- Toda interaccion con la turtle pasa por agent.lua.

local config = require("pitp_config")
local protocol = require("pitp_protocol")
local agent = require("agent")

local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")

local M = {}

local function turnAround()
    local ok, err = agent.actuator.turnRight()
    if not ok then return false, err end
    return agent.actuator.turnRight()
end

--- Ranura del inventario de la turtle con un minecart packet (y, si se indica, con ese
-- hash NBT). Sin hash devuelve el primer minecart packet del protocolo.
-- @param hash string|nil
-- @param exclude table|nil  conjunto { [hash] = true } de carts que no hay que devolver
-- @return number|nil, table|nil  ranura y detalle
function M.findSlot(hash, exclude)
    for slot = 1, agent.SLOT_COUNT do
        local detail = agent.inventory.detail(slot, true)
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
function M.hashes()
    local set = {}
    for slot = 1, agent.SLOT_COUNT do
        local detail = agent.inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt then
            set[detail.nbt] = true
        end
    end
    return set
end

--- Busca un minecart packet que no estuviera antes (el recien recogido).
-- @param before table  resultado de M.hashes() antes de colocar el cart
-- @return number|nil, table|nil
function M.findNew(before)
    for slot = 1, agent.SLOT_COUNT do
        local detail = agent.inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt and not before[detail.nbt] then
            return slot, detail
        end
    end
    return nil
end

--- Indica si el nombre de bloque es un rail (normal, powered, detector o activator).
-- @param name string|nil
-- @return boolean
local function isRail(name)
    return type(name) == "string" and name:match("rail$") ~= nil
end

--- Recoge solo el cart (usa el wrench) y vuelve a la orientacion original. No toca el
-- bloque de encima; eso lo hace collect() despues.
-- @return boolean, string|nil
local function pickUpCart()
    local ok, err = turnAround()
    if not ok then return false, "giro: " .. tostring(err) end

    local placed, perr = agent.actuator.placeFromInventory(config.WRENCH)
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
function M.place(hash)
    local cartSlot = M.findSlot(hash)
    if not cartSlot then
        if hash then
            return false, "no hay un minecart packet con el hash " .. hash .. " en el inventario"
        end
        return false, "falta en el inventario: " .. config.CART_DISPLAY_NAME
    end

    -- El PSI va encima. Se reutiliza el que ya este colocado de un ciclo anterior; si no
    -- hay nada, hace falta en el inventario. Comprobarlo antes de colocar evita dejar el
    -- cart en el mundo y tener que recuperarlo.
    local up = agent.sensor.upBlockName()
    if up ~= nil and up ~= config.PORTABLE_STORAGE_INTERFACE then
        return false, "el bloque de encima no esta libre: " .. tostring(up)
    end
    if up == nil and not agent.inventory.findSlot(config.PORTABLE_STORAGE_INTERFACE) then
        return false, "falta en el inventario: " .. config.PORTABLE_STORAGE_INTERFACE
    end

    local ok, err = turnAround()
    if not ok then return false, "giro: " .. tostring(err) end

    -- El rail se queda en el suelo al recoger el cart; en el siguiente pedido se reutiliza.
    local front = agent.sensor.frontBlockName()
    if isRail(front) then
        -- ya hay via, no hace falta colocar otra
    elseif front ~= nil then
        turnAround()
        return false, "el bloque de delante no esta libre: " .. tostring(front)
    else
        if not agent.inventory.findSlot(config.RAIL) then
            turnAround()
            return false, "falta en el inventario: " .. config.RAIL
        end
        ok, err = agent.actuator.placeFromInventory(config.RAIL)
        if not ok then
            turnAround()
            return false, "rail: " .. tostring(err)
        end
    end

    ok, err = agent.actuator.placeFromSlot(cartSlot)
    if not ok then
        turnAround()
        return false, "minecart: " .. tostring(err)
    end

    if up == nil then
        ok, err = agent.actuator.placeUpFromInventory(config.PORTABLE_STORAGE_INTERFACE)
        if not ok then
            -- El cart ya esta colocado: recuperarlo para no dejar el puesto ocupado.
            turnAround()
            pickUpCart()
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
function M.collect()
    local picked, perr = pickUpCart()
    if not picked then return false, perr end

    local equipped = agent.tool.equipped(config.PICKAXE_SIDE)
    local equippedByUs = false
    if not (equipped and equipped.name == config.PICKAXE) then
        local slot = agent.inventory.findSlot(config.PICKAXE)
        if not slot then
            return false, "falta en el inventario: " .. config.PICKAXE
        end
        local eok, eerr = agent.tool.equipFromSlot(config.PICKAXE_SIDE, slot)
        if not eok then
            return false, "no se pudo equipar el pico: " .. tostring(eerr)
        end
        equippedByUs = true
    end

    local dug, derr = agent.actuator.digUp(config.PICKAXE_SIDE)

    if equippedByUs then
        local empty = agent.inventory.findEmptySlot()
        if empty then
            agent.tool.unequipIntoSlot(config.PICKAXE_SIDE, empty)
        else
            print("Aviso: inventario lleno, el pico queda equipado")
        end
    end

    if not dug then return false, "digUp: " .. tostring(derr) end
    return true
end

return M
