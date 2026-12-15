-- cluster.lua
-- Operaciones fisicas del storage cluster: foto del stock, llenar un minecart packet desde
-- el almacenamiento, vaciar uno en el almacenamiento y enviarlo al slot del jugador. No usa
-- rednet: la coordinacion (ofertas, cesion de ownership) es de job_script.lua.
--
-- Un cluster guarda items en un iron vault y fluidos en un fluid tank, y casi nunca tiene
-- los dos: por eso una orden mixta pasa por al menos dos clusters.
--
-- Los errores fisicos (periferico ausente, cart atascado) se lanzan con error(); las
-- condiciones normales se devuelven como valores. Un cart con restos o que fallo a medias se
-- marca en dirtyHashes y no se reutiliza como cart vacio.

local agent = require("agent")
local config = require("config")
local manifest = require("manifest")
local pitp = require("pitp")
local pitpConfig = require("pitp_config")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local M = {}

--- Hashes de carts que ya no estan vacios (restos o transferencia fallida).
M.dirtyHashes = {}

local function now()
    return epoch("utc") / 1000
end

-- ------------------------------------------------------------------ perifericos

local function selector(types, name)
    if name then return { types = types, name = name } end
    return types
end

--- Iron vault de este cluster (nil si no tiene).
-- @return table|nil, string|nil  endpoint y nombre fisico
function M.vault()
    return agent.peripherals.discover(selector(pitpConfig.PERIPHERAL_TYPES.iron_vault, config.IRON_VAULT_NAME))
end

--- Fluid tank de este cluster (nil si no tiene).
-- @return table|nil, string|nil
function M.tank()
    return agent.peripherals.discover(selector(pitpConfig.PERIPHERAL_TYPES.fluid_tank, config.FLUID_TANK_NAME))
end

--- Espera a que aparezca un periferico (el portable storage interface tarda en exponerse).
-- @return table|nil, string|nil, string|nil  endpoint, nombre fisico, error
local function waitPeripheral(types, name, label)
    local deadline = now() + pitpConfig.PERIPHERAL_TIMEOUT
    repeat
        local endpoint, physical = agent.peripherals.discover(selector(types, name))
        if endpoint then return endpoint, physical end
        sleep(pitpConfig.POLL_INTERVAL)
    until now() >= deadline
    return nil, nil, "no se encontro el periferico " .. label
end

--- Cambia del buffer de items (PSI) al de fluidos (PFI): enfria el PSI, calienta el PFI
-- (moviendo la turtle a y=1) y espera a que el periferico del PFI este disponible.
-- @return table|nil, string|nil, string|nil  endpoint, nombre fisico y error
local function heatFluidBuffer()
    local cooled, cerr = agent.access.itemBuffer.cool()
    if not cooled then
        return nil, nil, "no se pudo enfriar el buffer de items: " .. tostring(cerr)
    end
    local heated, herr = agent.access.fluidBuffer.heat()
    if not heated then
        return nil, nil, "no se pudo calentar el buffer de fluidos: " .. tostring(herr)
    end
    return waitPeripheral(pitpConfig.PERIPHERAL_TYPES.portable_fluid_interface,
        config.PORTABLE_FLUID_INTERFACE_NAME, "portable fluid interface")
end

-- ------------------------------------------------------------------ stock

local function itemStock(vault)
    local stock = {}
    for _, item in pairs(vault.list()) do
        stock[item.name] = (stock[item.name] or 0) + item.count
    end
    return stock
end

local function fluidStock(tank)
    local stock = {}
    for _, entry in pairs(tank.tanks()) do
        if entry.name then stock[entry.name] = (stock[entry.name] or 0) + (entry.amount or 0) end
    end
    return stock
end

--- Foto del stock de este cluster (ver stock_plan.lua). Un periferico ausente o que falla
-- deja ese kind en nil: el cluster simplemente no ofrece ni guarda ese tipo de recurso.
-- @return table
function M.snapshot()
    local snapshot = {}

    local vault = M.vault()
    if vault then
        local ok, items = pcall(itemStock, vault)
        if ok then snapshot.items = items end
        if type(vault.getEnergy) == "function" and type(vault.pushEnergy) == "function" then
            local eok, energy = pcall(vault.getEnergy)
            if eok then snapshot.energy = tonumber(energy) end
        end
    end

    local tank = M.tank()
    if tank then
        local ok, fluids = pcall(fluidStock, tank)
        if ok then snapshot.fluids = fluids end
    end
    return snapshot
end

--- Indica si queda algun minecart packet vacio en el inventario de la turtle.
-- @return boolean
function M.hasEmptyCart()
    return agent.inventory.findPacketSlot(nil, M.dirtyHashes) ~= nil
end

-- ------------------------------------------------------------------ almacen -> cart

local function totalsOf(entries, kind)
    local totals = {}
    for _, entry in ipairs(entries) do
        if entry.kind == kind then totals[entry.name] = (totals[entry.name] or 0) + entry.count end
    end
    return totals
end

local function sortedSlots(map)
    local slots = {}
    for slot in pairs(map) do slots[#slots + 1] = slot end
    table.sort(slots)
    return slots
end

--- Mueve los items pedidos del vault al portable storage interface.
-- @return boolean, string|nil
local function moveItems(vault, psiName, entries)
    for name, total in pairs(totalsOf(entries, "item")) do
        local remaining = total
        local deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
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
                sleep(pitpConfig.POLL_INTERVAL)
            else
                deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
            end
        end
    end
    return true
end

--- Mueve los fluidos pedidos del fluid tank al portable fluid interface.
-- @return boolean, string|nil
local function moveFluids(tank, pfiName, entries)
    for name, total in pairs(totalsOf(entries, "fluid")) do
        local remaining = total
        local deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
        while remaining > 0 do
            local ok, moved = pcall(tank.pushFluid, pfiName, remaining, name)
            if not ok then return false, "pushFluid: " .. tostring(moved) end
            moved = tonumber(moved) or 0
            remaining = remaining - moved
            if moved == 0 then
                if now() >= deadline then
                    return false, ("el portable fluid interface no acepta mas %s (quedan %d)")
                        :format(name, remaining)
                end
                sleep(pitpConfig.POLL_INTERVAL)
            else
                deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
            end
        end
    end
    return true
end

--- Mueve la energia pedida del vault al portable storage interface.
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

--- Transfiere todo `entries` del almacenamiento al minecart: items/energia por el PSI y
-- fluidos por el PFI (enfriando el buffer de items y calentando el de fluidos).
-- @return boolean, string|nil
local function transferOut(psiName, entries)
    local fluidTank
    if manifest.has(entries, "fluid") then
        fluidTank = M.tank()
        if not fluidTank then return false, "este cluster no tiene fluid tank" end
    end

    if manifest.has(entries, "item") or manifest.has(entries, "energy") then
        local vault = M.vault()
        if not vault then return false, "este cluster no tiene iron vault" end
        local ok, err = moveItems(vault, psiName, entries)
        if not ok then return false, err end
        ok, err = moveEnergy(vault, psiName, entries)
        if not ok then return false, err end
    end

    if fluidTank then
        local pfi, pfiName, perr = heatFluidBuffer()
        if not pfi then return false, perr end
        local ok, err = moveFluids(fluidTank, pfiName, entries)
        if not ok then return false, err end
    end
    return true
end

-- ------------------------------------------------------------------ cart -> almacen

--- Items que quedan en el portable storage interface, como lista de manifiesto.
local function itemLeftoversOf(psi)
    local entries = {}
    for _, item in pairs(psi.list()) do
        entries[#entries + 1] = { kind = "item", name = item.name, count = item.count }
    end
    return entries
end

--- Fluidos que quedan en el portable fluid interface, como lista de manifiesto.
local function fluidLeftoversOf(pfi)
    local entries = {}
    for _, entry in pairs(pfi.tanks()) do
        if entry.name and (entry.amount or 0) > 0 then
            entries[#entries + 1] = { kind = "fluid", name = entry.name, count = entry.amount }
        end
    end
    return entries
end

--- Vacia los items del PSI en el vault. Lo que no cabe queda en el cart. Un estancamiento
-- (nada se mueve durante TRANSFER_STALL_TIMEOUT) corta el intento sin error.
-- @return table  lista de items sobrantes
local function drainItems(psi, psiName, expected)
    local vault = M.vault()
    if not vault then return itemLeftoversOf(psi) end

    local expectItems = manifest.has(expected, "item")
    local seen = false
    local deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT

    while true do
        local pending, progressed = false, false
        for slot in pairs(psi.list()) do
            seen, pending = true, true
            local ok, moved = pcall(vault.pullItems, psiName, slot)
            if ok and (tonumber(moved) or 0) > 0 then progressed = true end
        end

        if progressed then deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT end
        -- Una lista vacia solo cuenta despues de haber visto lo esperado.
        local waiting = expectItems and not seen
        if not pending and not waiting then break end
        if now() >= deadline then
            if waiting and not pending then error("el minecart no tiene items", 0) end
            break
        end
        sleep(pitpConfig.POLL_INTERVAL)
    end
    return itemLeftoversOf(psi)
end

--- Vacia los fluidos del PFI en el fluid tank. Lo que no cabe queda en el cart. Un
-- estancamiento (nada se mueve durante TRANSFER_STALL_TIMEOUT) corta el intento sin error.
-- @return table  lista de fluidos sobrantes
local function drainFluids(pfi, pfiName, expected)
    local tank = M.tank()
    if not tank then return fluidLeftoversOf(pfi) end

    local expectFluids = manifest.has(expected, "fluid")
    local seen = false
    local deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT

    while true do
        local pending, progressed = false, false
        for _, entry in pairs(pfi.tanks()) do
            if entry.name and (entry.amount or 0) > 0 then
                seen, pending = true, true
                local ok, moved = pcall(tank.pullFluid, pfiName, entry.amount, entry.name)
                if not ok then error("pullFluid: " .. tostring(moved), 0) end
                if (tonumber(moved) or 0) > 0 then progressed = true end
            end
        end

        if progressed then deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT end
        -- Una lista vacia solo cuenta despues de haber visto lo esperado.
        local waiting = expectFluids and not seen
        if not pending and not waiting then break end
        if now() >= deadline then
            if waiting and not pending then error("el minecart no tiene fluidos", 0) end
            break
        end
        sleep(pitpConfig.POLL_INTERVAL)
    end
    return fluidLeftoversOf(pfi)
end

--- Vacia el minecart en el almacenamiento de este cluster: primero los items del PSI al vault
-- y despues los fluidos del PFI al fluid tank (cambiando de buffer: enfria items y calienta
-- fluidos). Lo que no cabe (o no se puede guardar aqui) queda en el cart. Un estancamiento
-- (nada se mueve durante TRANSFER_STALL_TIMEOUT) corta el intento sin error.
-- @param expected table|nil  manifiesto de lo que debe haber; si nunca aparece, error
-- @return table|nil  manifiesto de lo que sobro
local function drainInto(psi, psiName, expected)
    local items = drainItems(psi, psiName, expected)

    -- Con expected nil (rollback) no se sabe que lleva el cart: si este cluster tiene
    -- tanque hay que inspeccionar tambien el lado de fluidos.
    local fluidPhase = manifest.has(expected, "fluid")
        or (expected == nil and M.tank() ~= nil)
    local fluids = {}
    if fluidPhase then
        local pfi, pfiName, err = heatFluidBuffer()
        if not pfi then error(err, 0) end
        fluids = drainFluids(pfi, pfiName, expected)
    end

    local entries = {}
    for _, entry in ipairs(items) do entries[#entries + 1] = entry end
    for _, entry in ipairs(fluids) do entries[#entries + 1] = entry end
    if #entries == 0 then return nil end
    return (manifest.normalize(entries))
end

-- ------------------------------------------------------------------ carts

--- Coloca el cart, ejecuta `action(psi, psiName)` con su portable storage interface y lo
-- recoge. Si algo falla, el cart recogido queda marcado como sucio.
-- @param needHash boolean  exigir el hash del cart recogido (cambia al modificarlo)
-- @return string|nil  hash del cart recogido
local function withPlacedCart(hash, action, needHash)
    local before = agent.inventory.packetHashes()
    local placed, perr = agent.actuator.placeMinecartPacket(hash)
    if not placed then error(perr, 0) end

    local ok, result = pcall(function()
        local psi, psiName, err = waitPeripheral(pitpConfig.PERIPHERAL_TYPES.portable_storage_interface,
            config.PORTABLE_STORAGE_INTERFACE_NAME, "portable storage interface")
        if not psi then error(err, 0) end
        return action(psi, psiName)
    end)

    -- Si la accion dejo caliente el buffer de fluidos (PFI encima), hay que enfriarlo
    -- antes de recoger el cart: con un buffer caliente el agente prohibe moverse en y.
    if agent.access.fluidBuffer.hot then
        local cooled, cerr = agent.access.fluidBuffer.cool()
        if ok and not cooled then
            ok, result = false, "no se pudo enfriar el buffer de fluidos: " .. tostring(cerr)
        end
    end

    local collected, cerr = agent.actuator.collectMinecartPacket()
    local _, detail = agent.inventory.findNewPacket(before)
    local newHash = detail and type(detail.nbt) == "string" and detail.nbt ~= "" and detail.nbt or nil

    if not ok then
        if newHash then M.dirtyHashes[newHash] = true end
        error(result, 0)
    end
    if not collected then
        if newHash then M.dirtyHashes[newHash] = true end
        error("no se pudo recoger el minecart packet: " .. tostring(cerr), 0)
    end
    if needHash and not newHash then
        error("no se encontro el minecart packet recogido en el inventario", 0)
    end
    return newHash
end

--- Llena un cart con `fill` desde el almacenamiento. Con `incomingHash` continua el cart que
-- dejo otro cluster en el slot del jugador; sin el, usa un cart vacio del stock.
-- @param fill table  manifiesto a cargar (lo que este cluster puede dar)
-- @param incomingHash string|nil
-- @return string  hash del cart lleno, ya en el inventario de la turtle
function M.load(fill, incomingHash)
    local hash
    if incomingHash then
        local fetched, ferr = pitp.fetchCart(incomingHash)
        if not fetched then error(ferr, 0) end
        hash = incomingHash
    else
        local slot, detail = agent.inventory.findPacketSlot(nil, M.dirtyHashes)
        if not slot then error("no hay minecart packet vacio en el inventario del storage", 0) end
        if type(detail.nbt) ~= "string" or detail.nbt == "" then
            error("el minecart packet del stock no tiene hash NBT", 0)
        end
        hash = detail.nbt
    end

    M.dirtyHashes[hash] = true
    local newHash = withPlacedCart(hash, function(_, psiName)
        local ok, err = transferOut(psiName, fill)
        if not ok then error("transferencia incompleta: " .. tostring(err), 0) end
    end, true)
    M.dirtyHashes[hash] = nil
    M.dirtyHashes[newHash] = true -- lleno hasta que se entregue
    return newHash
end

--- Vacia en este cluster el cart `hash` que ya esta en la turtle.
-- @param expected table|nil  manifiesto de lo que debe llevar el cart
-- @return table|nil, string|nil  lo que sobro (nil si cupo todo) y el hash del cart recogido
function M.unload(hash, expected)
    local leftover
    local newHash = withPlacedCart(hash, function(psi, psiName)
        leftover = drainInto(psi, psiName, expected)
    end, false)

    if leftover then
        if not newHash then error("quedaron restos en el minecart pero no se encontro su hash", 0) end
        M.dirtyHashes[newHash] = true
    end
    return leftover, newHash
end

--- Trae del slot del jugador el cart `hash` (lo dejo otro nodo) y lo vacia aqui.
-- @return table|nil, string|nil  como unload
function M.unloadIncoming(hash, expected)
    local fetched, ferr = pitp.fetchCart(hash)
    if not fetched then error(ferr, 0) end

    M.dirtyHashes[hash] = true
    local leftover, newHash = M.unload(hash, expected)
    M.dirtyHashes[hash] = nil
    return leftover, newHash
end

--- Envia el cart al slot del jugador (reintenta mientras este ocupado).
-- @return boolean, string  true + hash, o false + error
function M.send(hash)
    local ok, result = pitp.returnCart(hash)
    if ok then M.dirtyHashes[hash] = nil end
    return ok, result
end

return M
