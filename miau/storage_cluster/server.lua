-- server.lua
-- Servidor PITP del storage cluster.
--
-- Escucha por rednet una solicitud con una lista de items/fluidos/energia, contesta con
-- el hash NBT del minecart packet que contiene el pedido y ejecuta el ciclo fisico:
--   1. coloca el minecart packet (rail + minecart + portable storage interface arriba)
--   2. mueve lo pedido desde el periferico iron_vault al portable storage interface
--   3. recoge el minecart packet
--   4. lo pasa al contenedor de entrada del inventory manager (@right) y le pide que lo
--      importe al slot 18 del inventario del jugador
--
-- La solicitud/respuesta es una sola: el storage contesta cuando el cart ya esta listo
-- (con su hash NBT definitivo). Si algo falla, contesta ok=false con el motivo.
--
-- Arquitectura productor/consumidor: un listener recibe SIEMPRE por rednet y encola en el
-- inbox; un worker atiende UNA solicitud a la vez (el ciclo fisico es un recurso exclusivo).
-- Asi no se pierden solicitudes mientras el worker esta ocupado (un rednet_message que llega
-- a una corrutina esperando otro evento se descarta). Con el inbox lleno se rechaza de
-- inmediato (backpressure); lo caducado se rechaza al sacarlo de la cola.
--
-- Uso: lo arranca startup.lua (o ejecutar `server` a mano).

local agent = require("agent")
local config = require("config")
local protocol = require("pitp_protocol")
local pitp = require("pitp_config")
local cart = require("pitp_cart")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")
local rednet = assert(rawget(_G, "rednet"), "rednet no disponible")
local parallel = assert(rawget(_G, "parallel"), "parallel no disponible")

local function now()
    return epoch("utc") / 1000
end

local function log(fmt, ...)
    print(fmt:format(...))
end

local function errorResponse(id, message)
    return { type = protocol.RESPONSE, id = id, ok = false, error = message }
end

-- ------------------------------------------------------------------ perifericos

--- Selector del agente a partir de los tipos candidatos y un nombre fisico opcional.
local function selector(types, name)
    if name then return { types = types, name = name } end
    return types
end

--- Descubre un periferico sin esperar.
-- @return table|nil, string|nil, string|nil  endpoint, nombre fisico, error
local function discover(types, name, label)
    local endpoint, physical = agent.peripherals.discover(selector(types, name))
    if not endpoint then return nil, nil, "no se encontro el periferico " .. label end
    return endpoint, physical
end

--- Espera a que aparezca un periferico (util tras colocar el portable storage interface).
-- @return table|nil, string|nil, string|nil  endpoint, nombre fisico, error
local function waitPeripheral(types, name, label)
    local deadline = now() + pitp.PERIPHERAL_TIMEOUT
    repeat
        local endpoint, physical = agent.peripherals.discover(selector(types, name))
        if endpoint then return endpoint, physical end
        sleep(pitp.POLL_INTERVAL)
    until now() >= deadline
    return nil, nil, "no se encontro el periferico " .. label
end

-- ------------------------------------------------------------------ stock

--- Ranuras ordenadas numericamente de un mapa slot -> item/tanque.
local function sortedSlots(map)
    local slots = {}
    for slot in pairs(map) do slots[#slots + 1] = slot end
    table.sort(slots)
    return slots
end

--- { nombre -> cantidad } de los items del inventario.
local function itemStock(inventory)
    if type(inventory.list) ~= "function" then
        return nil, "el iron vault no expone list()"
    end
    local stock = {}
    for _, item in pairs(inventory.list()) do
        stock[item.name] = (stock[item.name] or 0) + item.count
    end
    return stock
end

--- { nombre -> cantidad } de los fluidos del contenedor.
local function fluidStock(inventory)
    if type(inventory.tanks) ~= "function" then
        return nil, "el iron vault no expone tanks()"
    end
    local stock = {}
    for _, tank in pairs(inventory.tanks()) do
        stock[tank.name] = (stock[tank.name] or 0) + (tank.amount or 0)
    end
    return stock
end

--- Valida que el iron vault tenga todo lo pedido antes de colocar nada.
-- @return boolean, string|nil
local function validateStock(vault, entries)
    local items, fluids
    local energy = 0

    for _, entry in ipairs(entries) do
        if entry.kind == "item" then
            if type(vault.pushItems) ~= "function" then
                return false, "el iron vault no puede empujar items (pushItems)"
            end
            if not items then
                local err
                items, err = itemStock(vault)
                if not items then return false, err end
            end
            local have = items[entry.name] or 0
            if have < entry.count then
                return false, ("stock insuficiente de %s (hay %d, pides %d)")
                    :format(entry.name, have, entry.count)
            end
        elseif entry.kind == "fluid" then
            if type(vault.pushFluid) ~= "function" then
                return false, "el iron vault no puede empujar fluidos (pushFluid)"
            end
            if not fluids then
                local err
                fluids, err = fluidStock(vault)
                if not fluids then return false, err end
            end
            local have = fluids[entry.name] or 0
            if have < entry.count then
                return false, ("fluido insuficiente de %s (hay %d, pides %d)")
                    :format(entry.name, have, entry.count)
            end
        elseif entry.kind == "energy" then
            energy = energy + entry.count
        end
    end

    if energy > 0 then
        if type(vault.getEnergy) ~= "function" then
            return false, "el iron vault no reporta energia (getEnergy)"
        end
        if type(vault.pushEnergy) ~= "function" then
            return false, "el iron vault no puede empujar energia (pushEnergy)"
        end
        local have = tonumber(vault.getEnergy()) or 0
        if have < energy then
            return false, ("energia insuficiente (hay %d, pides %d)"):format(have, energy)
        end
    end

    return true
end

-- ------------------------------------------------------------------ transferencia

--- Mueve los items pedidos del vault al portable storage interface.
-- @return boolean, string|nil
local function moveItems(vault, psiName, entries)
    local remainingByItem = {}
    for _, entry in ipairs(entries) do
        if entry.kind == "item" then
            remainingByItem[entry.name] = (remainingByItem[entry.name] or 0) + entry.count
        end
    end

    for name, total in pairs(remainingByItem) do
        local remaining = total
        local deadline = now() + pitp.TRANSFER_STALL_TIMEOUT
        while remaining > 0 do
            local inventory = vault.list()
            local moved = 0
            for _, slot in ipairs(sortedSlots(inventory)) do
                local item = inventory[slot]
                if item.name == name then
                    local ok, count = pcall(vault.pushItems, psiName, slot, math.min(remaining, item.count))
                    if not ok then return false, "pushItems: " .. tostring(count) end
                    count = tonumber(count) or 0
                    moved = moved + count
                    remaining = remaining - count
                    if remaining <= 0 then break end
                end
            end

            if moved == 0 then
                if now() >= deadline then
                    return false, ("el portable storage interface no acepta mas %s (quedan %d)")
                        :format(name, remaining)
                end
                sleep(pitp.POLL_INTERVAL)
            else
                deadline = now() + pitp.TRANSFER_STALL_TIMEOUT
            end
        end
    end
    return true
end

--- Mueve los fluidos pedidos del vault al portable storage interface.
-- @return boolean, string|nil
local function moveFluids(vault, psiName, entries)
    local remainingByFluid = {}
    for _, entry in ipairs(entries) do
        if entry.kind == "fluid" then
            remainingByFluid[entry.name] = (remainingByFluid[entry.name] or 0) + entry.count
        end
    end

    for name, total in pairs(remainingByFluid) do
        local remaining = total
        local deadline = now() + pitp.TRANSFER_STALL_TIMEOUT
        while remaining > 0 do
            local ok, moved = pcall(vault.pushFluid, psiName, remaining, name)
            if not ok then return false, "pushFluid: " .. tostring(moved) end
            moved = tonumber(moved) or 0
            remaining = remaining - moved
            if moved == 0 then
                if now() >= deadline then
                    return false, ("el portable storage interface no acepta mas %s (quedan %d)")
                        :format(name, remaining)
                end
                sleep(pitp.POLL_INTERVAL)
            else
                deadline = now() + pitp.TRANSFER_STALL_TIMEOUT
            end
        end
    end
    return true
end

--- Mueve la energia pedida del vault al portable storage interface, si el mod la expone.
-- @return boolean, string|nil
local function moveEnergy(vault, psiName, entries)
    local total = 0
    for _, entry in ipairs(entries) do
        if entry.kind == "energy" then total = total + entry.count end
    end
    if total == 0 then return true end

    if type(vault.pushEnergy) ~= "function" then
        return false, "el iron vault no puede empujar energia (pushEnergy)"
    end
    local ok, moved = pcall(vault.pushEnergy, psiName, total)
    if not ok then return false, "pushEnergy: " .. tostring(moved) end
    moved = tonumber(moved) or 0
    if moved < total then
        return false, ("el portable storage interface solo acepto %d de %d de energia"):format(moved, total)
    end
    return true
end

--- Transfiere todo lo pedido. Los items y fluidos van en llamadas separadas porque la
-- API generica de CC los expone con metodos distintos.
-- @return boolean, string|nil
local function transfer(vault, psiName, entries)
    local ok, err = moveItems(vault, psiName, entries)
    if not ok then return false, err end
    ok, err = moveFluids(vault, psiName, entries)
    if not ok then return false, err end
    return moveEnergy(vault, psiName, entries)
end

-- ------------------------------------------------------------------ entrega

--- Indica si el slot PITP del jugador ya tiene el minecart con ese hash.
-- @return boolean
local function playerHasCart(manager, hash)
    local ok, items = pcall(manager.list)
    if not ok or type(items) ~= "table" then return false end
    local item = items[pitp.PACKET_SLOT]
    return item ~= nil
        and protocol.isPacket(item)
        and protocol.sameHash(item.nbt, hash)
end

--- Entrega el minecart recien recogido al jugador.
-- La turtle suelta el cart en el contenedor de entrada del inventory manager
-- (CART_OUTPUT, que debe estar en el lado CART_INPUT del manager) y el inventory manager
-- lo importa desde ahi al slot PITP del jugador.
-- @param slot number  ranura del inventario de la turtle con el cart
-- @param detail table  detalle del cart (name y nbt)
-- @return boolean, string|nil
local function deliverCart(slot, detail)
    local manager, managerName, merr = waitPeripheral(
        pitp.PERIPHERAL_TYPES.manager, config.INVENTORY_MANAGER_NAME, "inventory manager")
    if not manager then return false, merr end

    -- 1. Pasar el cart de la turtle al contenedor del lado CART_INPUT del manager.
    local deadline = now() + config.OUTPUT_TIMEOUT
    local warned = false
    local dropped = false
    repeat
        local ok, err = agent.actuator.dropFromSlot(slot, config.CART_OUTPUT)
        if ok then
            local left = agent.inventory.detail(slot, true)
            if not left or not protocol.isPacket(left) or not protocol.sameHash(left.nbt, detail.nbt) then
                dropped = true
                break
            end
        elseif not warned then
            log("Aviso: no se pudo soltar el minecart: %s", tostring(err))
            warned = true
        end
        sleep(pitp.POLL_INTERVAL)
    until now() >= deadline
    if not dropped then
        return false, "el contenedor de entrada del inventory manager no acepto el minecart packet"
    end

    -- 2. El inventory manager lo importa desde CART_INPUT al slot del jugador. Se comprueba
    -- el slot en cada vuelta porque el cart_unloader del inventory manager puede haberlo
    -- importado ya (entonces importItem devolveria 0 para siempre).
    local filter = {
        name = detail.name,
        toSlot = pitp.PACKET_SLOT,
        count = 1,
        nbtHash = detail.nbt,
    }
    deadline = now() + config.OUTPUT_TIMEOUT
    repeat
        if playerHasCart(manager, detail.nbt) then return true end

        local ok, moved, ierr = pcall(manager.importItem, config.CART_INPUT, filter)
        if not ok then
            return false, ("inventory manager (%s): %s"):format(tostring(managerName), tostring(moved))
        end
        if ierr then
            return false, ("inventory manager (%s): %s"):format(tostring(managerName), tostring(ierr))
        end
        if (tonumber(moved) or 0) > 0 then return true end
        sleep(pitp.POLL_INTERVAL)
    until now() >= deadline
    return false, ("el inventory manager no importo el minecart al slot %d del jugador")
        :format(pitp.PACKET_SLOT)
end

-- ------------------------------------------------------------------ solicitud

local dirtyHashes = {} -- hashes de carts que ya no son vacios (transferencia fallida)

--- Atiende una solicitud completa y devuelve la respuesta rednet.
-- @return table
local function serve(request)
    local id = request.id
    local entries, nerr = protocol.normalizeEntries(request.entries or request.items)
    if not entries then return errorResponse(id, nerr) end

    if request.sentAt and (now() - request.sentAt) > pitp.REQUEST_MAX_AGE then
        return errorResponse(id, "solicitud caducada; vuelve a pedirla")
    end

    local vault, vaultName, verr = discover(
        pitp.PERIPHERAL_TYPES.iron_vault, config.IRON_VAULT_NAME, "iron vault")
    if not vault then return errorResponse(id, verr) end

    local ok, serr = validateStock(vault, entries)
    if not ok then return errorResponse(id, serr) end

    -- Elegir un cart vacio del stock. Si una transferencia anterior fallo a medias, su
    -- cart lleno se marca en dirtyHashes y no se vuelve a usar para un pedido nuevo.
    local emptySlot, emptyDetail = cart.findSlot(nil, dirtyHashes)
    if not emptySlot then
        return errorResponse(id, "no hay minecart packet vacio en el inventario del storage")
    end
    if type(emptyDetail.nbt) ~= "string" or emptyDetail.nbt == "" then
        return errorResponse(id, "el minecart packet del stock no tiene hash NBT")
    end

    local beforeHashes = cart.hashes()

    --- Marca como no vacio el cart que se acaba de recoger, para no reutilizarlo.
    local function markCollectedDirty()
        local s, d = cart.findNew(beforeHashes)
        if s and d and d.nbt then
            dirtyHashes[d.nbt] = true
            log("Aviso: minecart con restos en la ranura %d (hash %s); no se reutilizara", s, d.nbt)
        end
    end

    local placed, perr = cart.place(emptyDetail.nbt)
    if not placed then return errorResponse(id, perr) end
    log("Minecart packet colocado; transfiriendo desde %s", tostring(vaultName))

    local psi, psiName, pserr = waitPeripheral(
        pitp.PERIPHERAL_TYPES.portable_storage_interface,
        config.PORTABLE_STORAGE_INTERFACE_NAME,
        "portable storage interface")
    if not psi then
        cart.collect()
        return errorResponse(id, pserr)
    end

    local moved, merr = transfer(vault, psiName, entries)
    if not moved then
        cart.collect()
        markCollectedDirty()
        return errorResponse(id, "transferencia incompleta: " .. tostring(merr))
    end

    local collected, cerr = cart.collect()
    if not collected then
        markCollectedDirty()
        return errorResponse(id, "no se pudo recoger el minecart packet: " .. tostring(cerr))
    end

    local slot, detail = cart.findNew(beforeHashes)
    if not slot then
        return errorResponse(id, "no se encontro el minecart packet recogido en el inventario")
    end
    if type(detail.nbt) ~= "string" or detail.nbt == "" then
        return errorResponse(id, "el minecart packet no tiene hash NBT")
    end

    local delivered, derr = deliverCart(slot, detail)
    if not delivered then
        dirtyHashes[detail.nbt] = true
        return errorResponse(id, derr)
    end

    log("Minecart packet entregado (hash %s)", detail.nbt)
    return {
        type = protocol.RESPONSE,
        id = id,
        ok = true,
        hash = detail.nbt,
        cart = {
            name = detail.name,
            displayName = detail.displayName or pitp.CART_DISPLAY_NAME,
        },
        contents = entries,
    }
end

-- ------------------------------------------------------------------ bucle principal

local inbox = {} -- cola FIFO de { sender, message } pendientes de atender

--- Listener: recibe sin parar, valida la forma del mensaje y lo encola (o rechaza si no cabe).
local function listener()
    while true do
        local ok, sender, message = pcall(rednet.receive, pitp.PROTOCOL)
        if not ok then
            print("Error de rednet: " .. tostring(sender))
            sleep(config.CHECK_INTERVAL)
        elseif type(message) == "table" and message.type == protocol.REQUEST then
            if message.id == nil then
                print(("Solicitud de %s ignorada: no trae id"):format(tostring(sender)))
            elseif #inbox >= config.QUEUE_MAX then
                print(("Solicitud de %s (%s) rechazada: cola llena (%d)")
                    :format(tostring(sender), tostring(message.id), #inbox))
                local sent, err = rednet.send(sender, errorResponse(message.id,
                    "storage ocupado; vuelve a intentarlo mas tarde"), pitp.PROTOCOL)
                if not sent then print("No se pudo contestar: " .. tostring(err)) end
            else
                inbox[#inbox + 1] = { sender = sender, message = message }
                print(("Solicitud de %s (%s) en cola (posicion %d)")
                    :format(tostring(sender), tostring(message.id), #inbox))
            end
        end
    end
end

--- Worker: saca solicitudes del inbox de una en una y contesta a cada remitente.
local function worker()
    while true do
        local job = table.remove(inbox, 1)
        if not job then
            sleep(pitp.POLL_INTERVAL)
        else
            local message = job.message
            print(("Atendiendo %s (%s)"):format(tostring(job.sender), tostring(message.id)))
            local served, response = pcall(serve, message)
            if not served then
                response = errorResponse(message.id, tostring(response))
            end
            local sent, err = rednet.send(job.sender, response, pitp.PROTOCOL)
            if not sent then print("No se pudo contestar: " .. tostring(err)) end
        end
    end
end

local function main()
    local opened, modemNames = protocol.openModem()
    if not opened then error(modemNames, 0) end

    local hostname = pitp.STORAGE_HOSTNAME
    if hostname and hostname ~= "" then
        -- rednet.host no devuelve nada: lanza excepcion si no puede registrarse.
        local called, err = pcall(rednet.host, pitp.PROTOCOL, hostname)
        if not called then
            print("Aviso: no se pudo anunciar por rednet: " .. tostring(err))
        end
    end

    print(("storage_cluster PITP activo (modems: %s, host: %s, cola: %d)")
        :format(tostring(modemNames), tostring(hostname or "(sin host)"), config.QUEUE_MAX))

    -- Cada corrutina recibe solo los eventos de su filtro: el listener sigue recibiendo
    -- rednet_message mientras el worker espera timers o respuestas de la turtle.
    parallel.waitForAny(listener, worker)
end

main()
