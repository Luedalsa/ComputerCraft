-- pitp.lua
-- PITP (Player Inventory Transfer Protocol): pedir y guardar items del almacenamiento
-- distribuido desde una turtle (via el agente, agent.lua). Vive en common/ (pitpctl.lua
-- es su CLI). Constantes y descripcion del flujo: pitp_config.lua.
--
-- El transporte ya no son paquetes de Create ni un redstone requester: la turtle envia
-- una solicitud por rednet, el storage cluster contesta con el hash NBT del minecart
-- packet que contiene el pedido y el inventory manager lo deja en el slot del jugador.
-- Esta turtle comprueba el hash, exporta el minecart a su contenedor de salida y espera
-- a que llegue a su inventario para colocarlo con agent.actuator.placeMinecartPacket().
--
-- Uso:
--   local pitp = require("pitp")
--   local ok, delivered, extra = pitp.request({
--       { kind = "item", name = "minecraft:iron_ingot", count = 64 },
--       { kind = "fluid", name = "minecraft:water", count = 1000 },
--   })
--   local ok, stored = pitp.store()
--   local ok, msg = pitp.flush()
--   local ok, msg = pitp.returnCart()
--
-- Todas las funciones devuelven ok, resultado_o_error.

local config = require("pitp_config")
local protocol = require("pitp_protocol")
local agent = require("agent")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local M = {}

local function log(fmt, ...)
    print(fmt:format(...))
end

-- Segundos (con decimales) desde la epoca
local function now()
    return epoch("utc") / 1000
end

-- ------------------------------------------------------------------ perifericos

--- Inventory manager que lee/escribe el inventario del jugador (nil + error si no esta).
-- @return table|nil, string|nil
local function discoverManager()
    local manager = agent.peripherals.discover(config.PERIPHERAL_TYPES.manager)
    if not manager then return nil, "no se encontro el periferico inventory_manager" end
    return manager
end

--- Falla si la memory card no tiene dueno conectado (getOwner devuelve nil).
local function checkOwner(manager)
    local ok, owner = pcall(manager.getOwner)
    if not ok then return false, "inventory manager: " .. tostring(owner) end
    if not owner then
        return false, "el inventory manager no tiene memory card o su dueno esta desconectado"
    end
    return true
end

-- ------------------------------------------------------------------ minecart en el jugador

--- Item que hay en el slot PITP del jugador (nil si esta vacio).
-- @return table|nil, string|nil
local function itemInPacketSlot(manager)
    local ok, items = pcall(manager.list)
    if not ok then return nil, "inventory manager: " .. tostring(items) end
    -- Advanced Peripherals 0.8: list() devuelve un mapa slot -> item (el item no lleva "slot")
    local item = items[config.PACKET_SLOT]
    if item then item.slot = config.PACKET_SLOT end
    return item
end

--- Espera a que el minecart con el hash NBT indicado aparezca en el slot PITP del jugador.
-- Si el slot tiene un minecart de otro pedido, espera sin tocarlo.
-- @return table|nil, string|nil
local function waitForPlayerCart(manager, hash)
    local deadline = now() + config.PACKET_TIMEOUT
    local warnedFor
    while now() < deadline do
        local item, err = itemInPacketSlot(manager)
        if err then return nil, err end

        if item then
            if not protocol.isPacket(item) then
                return nil, ("el slot %d del jugador esta ocupado por %s, no por un minecart packet")
                    :format(config.PACKET_SLOT, tostring(item.displayName or item.name))
            end
            if not item.nbt then
                return nil, ("no se pudo leer el hash NBT del minecart del slot %d (revisa 'pitpctl inspect')")
                    :format(config.PACKET_SLOT)
            end
            if protocol.sameHash(item.nbt, hash) then return item end
            if warnedFor ~= item.nbt then
                log("El slot %d tiene un minecart de otro pedido (%s); esperando", config.PACKET_SLOT, item.nbt)
                warnedFor = item.nbt
            end
        end
        sleep(config.POLL_INTERVAL)
    end
    return nil, "tiempo agotado esperando el minecart packet en el slot " .. config.PACKET_SLOT
end

--- Cantidad movida segun lo que devuelva la API (numero, o tabla con count/amount).
local function movedCount(result)
    if type(result) == "table" then return tonumber(result.count or result.amount) or 0 end
    return tonumber(result) or 0
end

--- Pasa UN minecart del slot PITP al contenedor de CART_DIRECTION. Reintenta mientras
-- el contenedor este ocupado. El filtro incluye el hash NBT para no exportar por error
-- otro item que haya podido ocupar el slot entre la comprobacion y la exportacion.
-- @return boolean, string|nil
local function exportCart(manager, hash)
    -- Segun la version del mod, la funcion se llama exportItem (0.8) o removeItemFromPlayer (0.7)
    local export = manager.exportItem or manager.removeItemFromPlayer
    if not export then
        return false, "el inventory manager no tiene exportItem/removeItemFromPlayer"
    end

    local filter = { fromSlot = config.PACKET_SLOT, count = 1 }
    if hash then filter.nbtHash = hash end

    local deadline = now() + config.CART_TRANSFER_TIMEOUT
    repeat
        local ok, result = pcall(export, config.CART_DIRECTION, filter)
        if not ok then return false, "no se pudo sacar el minecart del slot del jugador: " .. tostring(result) end
        if movedCount(result) > 0 then return true end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    return false, "el contenedor de " .. config.CART_DIRECTION .. " no acepto el minecart (lleno o ausente)"
end

--- Espera a que el minecart aparezca en el inventario de la turtle. La turtle no succiona:
-- el contenedor de CART_DIRECTION es quien se lo entrega.
-- @return boolean, string|nil
local function waitForTurtleCart(hash)
    local deadline = now() + config.CART_TRANSFER_TIMEOUT
    repeat
        if agent.inventory.findPacketSlot(hash) then return true end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    return false, "el minecart packet no llego al inventario de la turtle desde " .. config.CART_DIRECTION
end

--- Saca el minecart del slot del jugador y espera a que llegue al inventario de la turtle.
-- @return boolean, string|nil
local function pullCartToTurtle(manager, hash)
    -- Si ya esta en la turtle (p. ej. de un intento anterior), no hay nada que mover.
    if agent.inventory.findPacketSlot(hash) then return true end

    local exported, err = exportCart(manager, hash)
    if not exported then return false, err end

    return waitForTurtleCart(hash)
end

--- Devuelve al slot PITP del jugador el minecart packet que hay en la turtle.
-- Es el paso inverso de pullCartToTurtle(): el inventory manager importa el cart desde
-- el contenedor de CART_DIRECTION (donde esta la turtle) al slot PACKET_SLOT.
-- @param hash string|nil  hash NBT del cart a entregar (nil = el primero que haya)
-- @return boolean, string  true + hash entregado, o false + error
function M.returnCart(hash)
    local manager, derr = discoverManager()
    if not manager then return false, derr end
    local ok, oerr = checkOwner(manager)
    if not ok then return false, oerr end

    local slot, detail = agent.inventory.findPacketSlot(hash)
    if not slot then
        return false, "no hay un minecart packet en el inventario de la turtle"
    end
    if type(detail.nbt) ~= "string" or detail.nbt == "" then
        return false, "el minecart packet de la ranura " .. slot .. " no tiene hash NBT"
    end

    local filter = {
        name = detail.name,
        toSlot = config.PACKET_SLOT,
        count = 1,
        nbtHash = detail.nbt,
    }
    local deadline = now() + config.CART_TRANSFER_TIMEOUT
    repeat
        local iok, moved, ierr = pcall(manager.importItem, config.CART_DIRECTION, filter)
        if not iok then
            return false, "inventory manager: " .. tostring(moved)
        end
        if ierr then
            return false, "inventory manager: " .. tostring(ierr)
        end
        if movedCount(moved) > 0 then return true, detail.nbt end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    return false, ("el inventory manager no movio el minecart al slot %d del jugador")
        :format(config.PACKET_SLOT)
end

--- Espera el minecart con ese hash en el slot PITP del jugador y lo trae a la turtle.
-- @return boolean, string|nil
function M.fetchCart(hash)
    if agent.inventory.findPacketSlot(hash) then return true end

    local manager, derr = discoverManager()
    if not manager then return false, derr end
    local ok, oerr = checkOwner(manager)
    if not ok then return false, oerr end

    local item, werr = waitForPlayerCart(manager, hash)
    if not item then return false, werr end
    return pullCartToTurtle(manager, hash)
end

-- ------------------------------------------------------------------ pedido

--- Pide items/fluidos/energia al almacenamiento distribuido por rednet y coloca el
-- minecart packet en el bloque de enfrente cuando el hash NBT coincide.
-- @param entries table  lista de { kind, name, count }
-- @param opts table|nil  (reservado; se acepta por compatibilidad)
-- @return boolean, table|string, table|nil
--         true + lista entregada + { hash = ... }, o false + error
function M.request(entries, opts)
    opts = opts or {}

    local list, err = protocol.normalizeEntries(entries)
    if not list then return false, err end

    local opened, merr = protocol.openModem()
    if not opened then return false, merr end

    local manager, derr = discoverManager()
    if not manager then return false, derr end
    local ok, oerr = checkOwner(manager)
    if not ok then return false, oerr end

    local existing, ierr = itemInPacketSlot(manager)
    if ierr then return false, ierr end
    if existing then
        return false, ("el slot %d del jugador ya esta ocupado por %s; espera o usa 'pitpctl flush'")
            :format(config.PACKET_SLOT, tostring(existing.displayName or existing.name))
    end

    local id = protocol.newRequestId()
    local message = {
        type = protocol.REQUEST,
        id = id,
        sentAt = now(),
        entries = list,
    }

    local sent, target, serr = protocol.sendRequest(message)
    if not sent then return false, serr end
    log("Solicitud enviada (%s, %d entrada(s))", target and ("id " .. target) or "difusion", #list)

    local response, rerr = protocol.receiveResponse(id)
    if not response then return false, rerr end
    if not response.ok then
        return false, response.error or "el storage rechazo la solicitud"
    end
    if type(response.hash) ~= "string" or response.hash == "" then
        return false, "la respuesta del storage no incluye un hash NBT"
    end

    local item, werr = waitForPlayerCart(manager, response.hash)
    if not item then return false, werr end
    log("Minecart packet en el slot %d (hash %s)", config.PACKET_SLOT, item.nbt)

    local pulled, perr = pullCartToTurtle(manager, response.hash)
    if not pulled then return false, perr end
    log("Minecart packet en el inventario de la turtle")

    local placed, plerr = agent.actuator.placeMinecartPacket(response.hash)
    if not placed then return false, plerr end
    log("Minecart packet colocado")

    return true, response.contents or list, { hash = response.hash }
end

--- Obtiene UN minecart packet del almacenamiento distribuido.
-- Se mantiene como alias de request() para no romper a quien ya lo usaba.
-- @param entries table  lista de { kind, name, count }
-- @return boolean, table|string, table|nil
function M.requestPackage(entries)
    return M.request(entries)
end

-- ------------------------------------------------------------------ guardar

--- Items que la turtle necesita para operar y que nunca se guardan.
local function protectedItems()
    local protected = {
        [config.RAIL] = true,
        [config.PORTABLE_STORAGE_INTERFACE] = true,
        [config.WRENCH] = true,
        [config.PICKAXE] = true,
    }
    for _, name in ipairs(config.CART_ITEMS) do protected[name] = true end
    return protected
end

--- Guarda en el almacenamiento distribuido los items de la turtle, soltandolos en el
-- inventario de abajo. No toca los materiales del protocolo (rail, minecart, PSI,
-- wrench, pico).
-- @param filter string|nil  solo los items cuyo nombre contenga este texto
-- @return boolean, table|string, table|nil
--         true + { nombre = cantidad guardada }, o false + error + lo guardado hasta el fallo
function M.store(filter)
    local protected = protectedItems()
    local stored = {}
    for slot, detail in agent.inventory.occupiedSlots() do
        if not protected[detail.name] and (not filter or detail.name:find(filter, 1, true)) then
            -- dropBelow suelta el stack entero; si queda algo, el inventario de abajo no cabe mas
            local left = agent.actuator.dropBelow(slot)
            stored[detail.name] = (stored[detail.name] or 0) + (detail.count - left)
            if left > 0 then
                agent.inventory.resetCursor()
                return false, ("el inventario de abajo no acepta mas (quedan %d de %s en la turtle)")
                    :format(left, detail.name), stored
            end
        end
    end
    agent.inventory.resetCursor()
    return true, stored
end

-- ------------------------------------------------------------------ utilidades

--- Saca el minecart que haya en el slot PITP (sea de quien sea) y lo trae al inventario
--- de la turtle a traves de su contenedor de salida. Sirve para liberar el slot cuando un
--- pedido se agoto y el minecart llego tarde.
-- @return boolean, string
function M.flush()
    local manager, err = discoverManager()
    if not manager then return false, err end
    local ok, cerr = checkOwner(manager)
    if not ok then return false, cerr end

    local item, ierr = itemInPacketSlot(manager)
    if ierr then return false, ierr end
    if not item then return true, "no hay nada en el slot " .. config.PACKET_SLOT end
    if not protocol.isPacket(item) then
        return false, ("el slot %d tiene %s, que no es un minecart packet")
            :format(config.PACKET_SLOT, tostring(item.displayName or item.name))
    end

    local exported, perr = exportCart(manager, item.nbt)
    if not exported then return false, perr end

    local arrived, aerr = waitForTurtleCart(item.nbt)
    if not arrived then return false, aerr end
    return true, "minecart packet movido del slot " .. config.PACKET_SLOT .. " al inventario de la turtle"
end

--- Item del slot PITP tal cual lo devuelve el inventory manager (para depurar).
-- @return table|nil, string|nil  el item (nil si el slot esta vacio) y, si falla, el error
function M.inspect()
    local manager, err = discoverManager()
    if not manager then return nil, err end
    return itemInPacketSlot(manager)
end

--- Estado de los perifericos/protocolo.
-- @return table { modem, manager, owner, packet_slot, cart_direction, storage_hostname }
function M.status()
    local manager = agent.peripherals.discover(config.PERIPHERAL_TYPES.manager)
    local owner
    if manager then
        local ok, value = pcall(manager.getOwner)
        owner = ok and value or nil
    end
    return {
        modem = agent.peripherals.isReachable(config.PERIPHERAL_TYPES.modem),
        manager = manager ~= nil,
        owner = owner,
        packet_slot = config.PACKET_SLOT,
        cart_direction = config.CART_DIRECTION,
        storage_hostname = config.STORAGE_HOSTNAME,
    }
end

return M
