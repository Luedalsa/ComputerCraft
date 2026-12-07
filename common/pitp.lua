-- pitp.lua
-- PITP (Player Inventory Transfer Protocol): pedir y guardar items del almacenamiento
-- distribuido desde una turtle (via el agente, agent.lua). Vive en common/ (pitpctl.lua es su CLI).
-- Constantes y descripcion del flujo: pitp_config.lua.
--
-- Uso:
--   local pitp = require("pitp")
--   local ok, delivered = pitp.request({ { name = "minecraft:iron_ingot", count = 64 } })
--   local ok, delivered = pitp.requestPackage({ { name = "minecraft:iron_ingot", count = 64 } })
--   local ok, stored = pitp.store()
--   local ok, msg = pitp.flush()
--
-- Todas las funciones devuelven ok, resultado_o_error.

local config = require("pitp_config")
local deployerConfig = require("deployer_config")
local deployer = require("deployer")
local agent = require("agent")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")
local computerId = assert(rawget(os, "getComputerID"), "os.getComputerID no disponible")

local M = {}

local function log(fmt, ...)
    print(fmt:format(...))
end

-- Segundos (con decimales) desde la epoca
local function now()
    return epoch("utc") / 1000
end

-- ------------------------------------------------------------------ direccion

local seeded = false

--- Direccion aleatoria de ADDRESS_LENGTH caracteres alfanumericos.
function M.newAddress()
    if not seeded then
        -- Cada turtle tiene su semilla (id + hora) para que dos turtles no repitan secuencia
        math.randomseed(epoch("utc") + computerId() * 7919)
        seeded = true
    end
    local chars = config.ADDRESS_CHARS
    local out = {}
    for i = 1, config.ADDRESS_LENGTH do
        local n = math.random(#chars)
        out[i] = chars:sub(n, n)
    end
    return table.concat(out)
end

-- ------------------------------------------------------------------ perifericos

--- Espera a descubrir un endpoint (selector de config.PERIPHERAL_TYPES) tras desplegar el set.
local function waitPeripheral(selector, label)
    local deadline = now() + config.PERIPHERAL_TIMEOUT
    repeat
        local found = agent.peripherals.discover(selector)
        if found then return found end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    return nil, "no se encontro el periferico " .. label
end

--- Exige que el peripheralset exista: ya desplegado, o en el inventario de la turtle.
-- Si no existe en ninguno de los dos sitios no se puede cumplir el contrato: panico.
local function requireSet()
    if not deployer.locate(config.SET_LABEL) then
        agent.panic("peripheralset.missing",
            ("falta el peripheralset %s (ni desplegado ni en el inventario de la turtle)"):format(config.SET_LABEL))
    end
end

--- Despliega el set si hace falta (solo puede haber uno desplegado a la vez).
-- @return boolean, string|nil
local function ensureSet()
    local state = deployer.status()
    if state.deployed == config.SET_LABEL then return true end
    if state.deployed then
        return false, ("hay otro set desplegado (%s); recogelo con 'setctl collect'"):format(state.deployed)
    end
    log("Desplegando el set %s", config.SET_LABEL)
    return deployer.deploy(config.SET_LABEL)
end

--- Con el set ya desplegado, descubre sus endpoints: { requester, manager, ticker }.
-- El stock ticker es opcional (solo sirve para validar el stock y los tamanos de stack).
-- @return table|nil, string|nil
local function attach()
    local types = config.PERIPHERAL_TYPES
    local requester, err = waitPeripheral(types.requester, "redstone requester")
    if not requester then return nil, err end
    local manager, merr = waitPeripheral(types.manager, "inventory manager")
    if not manager then return nil, merr end

    return {
        requester = requester,
        manager = manager,
        ticker = agent.peripherals.discover(types.ticker),
    }
end

--- Despliega el set si hace falta y devuelve sus endpoints.
-- @return table|nil, string|nil
local function connect()
    local deployed, derr = ensureSet()
    if not deployed then return nil, derr end
    return attach()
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

-- ------------------------------------------------------------------ paquete en el jugador

--- Item que hay en el slot PITP del jugador (nil si esta vacio).
-- @return table|nil, string|nil
local function itemInPackageSlot(manager)
    local ok, items = pcall(manager.list)
    if not ok then return nil, "inventory manager: " .. tostring(items) end
    -- Advanced Peripherals 0.8: list() devuelve un mapa slot -> item (el item no lleva "slot")
    local item = items[config.PACKAGE_SLOT]
    if item then item.slot = config.PACKAGE_SLOT end
    return item
end

local function isPackage(item)
    return type(item.name) == "string" and item.name:find(config.PACKAGE_NAME_MATCH, 1, true) ~= nil
end

--- Busca en el item un valor de direccion (clave que contenga "address" con un string).
-- Segun la version, la direccion cuelga de nbt, de componentes, etc., asi que se busca
-- recursivamente en vez de fijar una ruta. `pitpctl inspect` muestra el item completo.
local function findAddress(value, depth)
    if type(value) ~= "table" or depth > 6 then return nil end
    for key, v in pairs(value) do
        if type(key) == "string" and key:lower():find("address", 1, true) then
            if type(v) == "string" and v ~= "" then return v end
            local nested = findAddress(v, depth + 1)
            if nested then return nested end
        end
    end
    for _, v in pairs(value) do
        local found = findAddress(v, depth + 1)
        if found then return found end
    end
    return nil
end

--- Direccion escrita en un paquete (nil si no se pudo leer).
function M.packageAddress(item)
    return findAddress(item, 0)
end

--- Espera a que el paquete con `address` aparezca en el slot PITP.
-- Si el slot tiene el paquete de otro pedido, espera sin tocarlo.
local function waitForPackage(manager, address)
    local wanted = address:lower()
    local deadline = now() + config.PACKAGE_TIMEOUT
    local warnedFor
    while now() < deadline do
        local item, err = itemInPackageSlot(manager)
        if err then return false, err end

        if item then
            if not isPackage(item) then
                return false, ("el slot %d del jugador esta ocupado por %s, no por un paquete")
                    :format(config.PACKAGE_SLOT, tostring(item.name))
            end
            local found = M.packageAddress(item)
            if not found then
                return false, ("no se pudo leer la direccion del paquete del slot %d (revisa 'pitpctl inspect')")
                    :format(config.PACKAGE_SLOT)
            end
            if found:lower() == wanted then return true end
            if warnedFor ~= found then
                log("El slot %d tiene el paquete de otro pedido (%s); esperando", config.PACKAGE_SLOT, found)
                warnedFor = found
            end
        end
        sleep(config.POLL_INTERVAL)
    end
    return false, "tiempo agotado esperando el paquete en el slot " .. config.PACKAGE_SLOT
end

--- Cantidad movida segun lo que devuelva la API (numero, o tabla con count/amount).
local function movedCount(result)
    if type(result) == "table" then return tonumber(result.count or result.amount) or 0 end
    return tonumber(result) or 0
end

--- Pasa el paquete del slot PITP al hopper. Reintenta mientras el hopper este ocupado.
local function pullToHopper(manager)
    -- Segun la version del mod, la funcion se llama exportItem (0.8) o removeItemFromPlayer (0.7)
    local export = manager.exportItem or manager.removeItemFromPlayer
    if not export then
        return false, "el inventory manager no tiene exportItem/removeItemFromPlayer"
    end

    local deadline = now() + config.HOPPER_TIMEOUT
    repeat
        local ok, result = pcall(export, config.HOPPER_DIRECTION, { fromSlot = config.PACKAGE_SLOT, count = 1 })
        if not ok then return false, "no se pudo pasar el paquete al hopper: " .. tostring(result) end
        if movedCount(result) > 0 then return true end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    return false, "el hopper no acepto el paquete (esta lleno o no esta en " .. config.HOPPER_DIRECTION .. ")"
end

-- ------------------------------------------------------------------ inventario del agente

--- Espera a que `expected` (nombre -> cantidad) llegue al inventario respecto al
-- snapshot `before` (la entrega se confirma por el estado observado, no por el envio).
local function waitForItems(before, expected)
    local deadline = now() + config.DELIVERY_TIMEOUT
    while true do
        local current = agent.inventory.snapshot()
        local missing = {}
        for name, count in pairs(expected) do
            local got = (current[name] or 0) - (before[name] or 0)
            if got < count then missing[#missing + 1] = ("%s (%d/%d)"):format(name, math.max(got, 0), count) end
        end
        if #missing == 0 then return true end
        if now() >= deadline then
            table.sort(missing)
            return false, "no llegaron todos los items: " .. table.concat(missing, ", ")
        end
        sleep(config.POLL_INTERVAL)
    end
end

-- ------------------------------------------------------------------ pedido

--- Lista de { name, count } validada y sin repetidos (los nombres sin namespace son minecraft:).
local function normalizeItems(items)
    if type(items) ~= "table" or #items == 0 then return nil, "el pedido esta vacio" end

    local totals, order = {}, {}
    for _, entry in ipairs(items) do
        local name, count = entry.name, tonumber(entry.count)
        if type(name) ~= "string" or name == "" then return nil, "hay un item sin nombre en el pedido" end
        if not count or count < 1 or count ~= math.floor(count) then
            return nil, ("cantidad invalida para %s"):format(name)
        end
        if not name:find(":", 1, true) then name = "minecraft:" .. name end
        if not totals[name] then
            totals[name] = 0
            order[#order + 1] = name
        end
        totals[name] = totals[name] + count
    end

    local list = {}
    for _, name in ipairs(order) do list[#list + 1] = { name = name, count = totals[name] } end
    return list
end

--- nombre -> { count, maxCount } segun el stock ticker (nil si no hay ticker o falla).
local function readStock(ticker)
    if not ticker then return nil end
    local ok, entries = pcall(ticker.stock, true)
    if not ok or type(entries) ~= "table" then return nil end
    local stock = {}
    for _, entry in ipairs(entries) do
        local slot = stock[entry.name]
        if not slot then
            slot = { count = 0, maxCount = entry.maxCount }
            stock[entry.name] = slot
        end
        slot.count = slot.count + entry.count
        slot.maxCount = slot.maxCount or entry.maxCount
    end
    return stock
end

--- Reparte el pedido en stacks (hasta maxCount) y los agrupa en paquetes de hasta
-- MAX_STACKS_PER_PACKAGE stacks.
local function buildBatches(list, stock)
    local stacks = {}
    for _, item in ipairs(list) do
        local entry = stock and stock[item.name]
        local size = (entry and entry.maxCount) or config.DEFAULT_STACK_SIZE
        local left = item.count
        while left > 0 do
            local n = math.min(left, size)
            stacks[#stacks + 1] = { name = item.name, count = n }
            left = left - n
        end
    end

    local batches = {}
    local per = config.MAX_STACKS_PER_PACKAGE
    for i = 1, #stacks, per do
        batches[#batches + 1] = { table.unpack(stacks, i, math.min(i + per - 1, #stacks)) }
    end
    return batches
end

--- Un paquete completo: direccion -> request -> paquete en el slot -> hopper -> items en la turtle.
local function runBatch(ctx, stacks)
    local expected = {}
    for _, stack in ipairs(stacks) do expected[stack.name] = (expected[stack.name] or 0) + stack.count end

    local free = agent.inventory.emptySlotCount()
    if free < #stacks then
        return false, ("la turtle necesita %d slots libres y tiene %d"):format(#stacks, free)
    end
    local ok, err = checkOwner(ctx.manager)
    if not ok then return false, err end

    local before = agent.inventory.snapshot()
    local address = M.newAddress()

    local sent, serr = pcall(function()
        if config.REQUESTER_CONFIGURATION then
            pcall(ctx.requester.setConfiguration, config.REQUESTER_CONFIGURATION)
        end
        ctx.requester.setAddress(address)
        ctx.requester.setRequest(table.unpack(stacks, 1, #stacks))
        ctx.requester.request()
    end)
    if not sent then return false, "no se pudo enviar el pedido: " .. tostring(serr) end
    log("Pedido enviado (direccion %s, %d stack(s))", address, #stacks)

    -- Si ya hay un paquete ajeno en el slot, waitForPackage espera a que se libere
    ok, err = waitForPackage(ctx.manager, address)
    if not ok then return false, err end
    log("Paquete en el slot %d", config.PACKAGE_SLOT)

    ok, err = pullToHopper(ctx.manager)
    if not ok then return false, err end

    ok, err = waitForItems(before, expected)
    if not ok then return false, err end
    return true, expected
end

--- Con el set desplegado y conectado: valida el stock y entrega los paquetes del pedido.
-- @param ctx table  endpoints de attach()
-- @param list table  pedido ya normalizado
-- @param maxPackages number|nil  limite de paquetes (nil = sin limite)
-- @return boolean, table|string  true + { nombre = cantidad recibida }, o false + error
local function fulfil(ctx, list, maxPackages)
    local stock = readStock(ctx.ticker)
    if stock and config.CHECK_STOCK then
        local short = {}
        for _, item in ipairs(list) do
            local have = stock[item.name] and stock[item.name].count or 0
            if have < item.count then
                short[#short + 1] = ("%s (hay %d, pides %d)"):format(item.name, have, item.count)
            end
        end
        if #short > 0 then return false, "stock insuficiente: " .. table.concat(short, ", ") end
    end

    local batches = buildBatches(list, stock)
    if maxPackages and #batches > maxPackages then
        return false, ("el pedido necesita %d paquetes y solo se permiten %d"):format(#batches, maxPackages)
    end

    local delivered = {}
    for i, stacks in ipairs(batches) do
        if #batches > 1 then log("Paquete %d de %d", i, #batches) end
        local ok, result = runBatch(ctx, stacks)
        if not ok then return false, result end
        for name, count in pairs(result) do delivered[name] = (delivered[name] or 0) + count end
    end
    return true, delivered
end

--- Pide items al almacenamiento distribuido.
-- Los pedidos grandes se reparten en varios paquetes que se piden de uno en uno.
-- @param items table  lista de { name = "mod:item", count = n }
-- @param opts table|nil  { collect = true } recoge el set al terminar con exito
-- @return boolean, table|string, string|nil
--         true + { nombre = cantidad recibida } (+ aviso si no se pudo recoger el set),
--         o false + error (los paquetes ya entregados antes del fallo no se deshacen)
function M.request(items, opts)
    opts = opts or {}

    local list, err = normalizeItems(items)
    if not list then return false, err end

    local ctx, cerr = connect()
    if not ctx then return false, cerr end

    local ok, delivered = fulfil(ctx, list)
    if not ok then return false, delivered end

    if opts.collect then
        local ok, collectErr = deployer.collect()
        if not ok then
            return true, delivered, "pedido completo, pero no se pudo recoger el set: " .. tostring(collectErr)
        end
    end
    return true, delivered
end

--- Obtiene UN paquete de items del almacenamiento distribuido (adquirir -> usar -> liberar).
--   1. Exige el peripheralset config.SET_LABEL (desplegado o en el inventario); si no existe,
--      agent.panic (stub) y no se hace nada mas.
--   2. Lo despliega con normalidad; si hay otro set estorbando devuelve false + error.
--   3. Pide el paquete y espera a que sus items lleguen a la turtle.
--   4. Vuelve a guardar el set al terminar, haya salido bien o mal (liberacion).
-- Si el pedido no cabe en un paquete (mas de MAX_STACKS_PER_PACKAGE stacks) falla sin pedir nada.
-- Si el pedido falla despues de enviarse, el paquete puede llegar tarde y quedarse en el slot del
-- jugador: se libera con `pitpctl flush` (despliega el set otra vez).
-- @param items table  lista de { name = "mod:item", count = n }
-- @return boolean, table|string
--         true + { nombre = cantidad recibida } (+ aviso si no se pudo guardar el set),
--         o false + error (si ademas falla guardar el set, va anexado al error)
function M.requestPackage(items)
    local list, err = normalizeItems(items)
    if not list then return false, err end

    requireSet()

    local deployed, derr = ensureSet()
    if not deployed then return false, derr end

    -- Desde aqui el set esta en uso: pase lo que pase se devuelve antes de salir
    local ctx, cerr = attach()
    local pok, ok, result
    if ctx then
        pok, ok, result = pcall(fulfil, ctx, list, 1)
    else
        pok, ok, result = true, false, cerr
    end

    local released, rerr = deployer.collect()
    if not pok then error(ok, 0) end -- error inesperado: se relanza con el set ya guardado

    local warning
    if not released then warning = "no se pudo guardar el set: " .. tostring(rerr) end
    if not ok then
        return false, warning and (tostring(result) .. " (ademas: " .. warning .. ")") or result
    end
    return true, result, warning
end

-- ------------------------------------------------------------------ guardar

--- Items que la turtle necesita para operar el set y que nunca se guardan.
local function protectedItems()
    local protected = {
        [deployerConfig.RAIL] = true,
        [deployerConfig.CART_ASSEMBLER] = true,
        [deployerConfig.PICKAXE] = true,
        [deployerConfig.WRENCH] = true,
    }
    for _, set in pairs(deployerConfig.SETS) do protected[set.contraption] = true end
    return protected
end

--- Guarda en el almacenamiento distribuido los items de la turtle, soltandolos en el
-- inventario de abajo. No toca los items del set (rail, cart assembler, pico, wrench, contraptions).
-- @param filter string|nil  solo los items cuyo nombre contenga este texto
-- @return boolean, table|string, table|nil
--         true + { nombre = cantidad guardada }, o false + error + lo guardado hasta el fallo
function M.store(filter)
    local deployed, err = ensureSet()
    if not deployed then return false, err end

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

--- Saca el paquete que haya en el slot PITP (sea de quien sea) y lo manda al hopper.
-- Sirve para liberar el slot cuando un pedido se agoto y el paquete llego tarde.
-- Los items acaban en la turtle (hace falta espacio libre).
-- @return boolean, string
function M.flush()
    local ctx, err = connect()
    if not ctx then return false, err end
    local ok, cerr = checkOwner(ctx.manager)
    if not ok then return false, cerr end

    local item, ierr = itemInPackageSlot(ctx.manager)
    if ierr then return false, ierr end
    if not item then return true, "no hay nada en el slot " .. config.PACKAGE_SLOT end
    if not isPackage(item) then
        return false, ("el slot %d tiene %s, que no es un paquete"):format(config.PACKAGE_SLOT, tostring(item.name))
    end

    local pok, perr = pullToHopper(ctx.manager)
    if not pok then return false, perr end
    return true, "paquete enviado al hopper"
end

--- Item del slot PITP tal cual lo devuelve el inventory manager (para depurar).
-- @return table|nil, string|nil  el item (nil si el slot esta vacio) y, si falla, el error
function M.inspect()
    local ctx, err = connect()
    if not ctx then return nil, err end
    return itemInPackageSlot(ctx.manager)
end

--- Estado de los perifericos, sin desplegar nada.
-- @return table { deployed, requester, ticker, manager, owner }
function M.status()
    local types = config.PERIPHERAL_TYPES
    local manager = agent.peripherals.discover(types.manager)
    local owner
    if manager then
        local ok, value = pcall(manager.getOwner)
        owner = ok and value or nil
    end
    return {
        deployed = deployer.status().deployed,
        requester = agent.peripherals.isReachable(types.requester),
        ticker = agent.peripherals.isReachable(types.ticker),
        manager = manager ~= nil,
        owner = owner,
    }
end

return M
