-- job_script.lua
-- Worker "compacting" del contract net: espera tareas de compactado y las ejecuta en una
-- cuenca (create:basin) del set desplegado. Lo lanza el startup.lua comun (en una pestana
-- de multishell si esta disponible); sustituye al antiguo startup.lua de este rol.
--
-- Contrato de la Task (kind = "compacting"):
--   item        producto esperado (p. ej. "create:brass_ingot")
--   operations  veces que se ejecuta la receta
--   recipe      {
--                   items  = { ["mod:item"]  = cantidad por operacion },  (opcional)
--                   fluids = { ["mod:fluid"] = mB por operacion },        (opcional)
--                   output = unidades de `item` por operacion,
--               }
--   peripheralSet  (opcional) si se indica, solo oferta el worker que tenga ese set en uso
--
-- Por tarea (el set ya debe estar desplegado):
--   1. Pide los ingredientes por PITP, coloca el minecart packet y calienta el buffer de
--      items (igual que miau.producer).
--   2. Calienta el acceso al set (desequipa todas las herramientas).
--   3. Vacia el buffer de items en la cuenca y lo enfria.
--   4. Si hay fluidos: calienta el buffer de fluidos, lo vacia en la cuenca y lo enfria.
--   5. Calienta el buffer de items y, cada EXTRACT_INTERVAL, extrae de la cuenca el
--      producto hasta que el buffer tiene la cantidad esperada (output * operations).
--   6. Recoge el minecart packet y lo devuelve al slot PITP del jugador; despues subasta
--      una tarea "store" para que un storage cluster guarde su contenido (igual que
--      miau.producer).
--
-- Fail-stop: tras un fallo la turtle puede quedar con herramientas guardadas, un buffer
-- caliente o un minecart a medias, asi que deja de ofertar hasta que se revise y se reinicie.
--
-- Aviso: el paso 2 desequipa TODAS las herramientas. Si el modem de rednet es una de ellas,
-- los heartbeats del lease fallaran mientras dure el trabajo; el modem debe ser un bloque
-- (p. ej. cableado) y no una herramienta de la turtle.

local agent = require("agent")
local config = require("config")
local contractNet = require("contract_net")
local pitp = require("pitp")
local pitpConfig = require("pitp_config")
local protocol = require("pitp_protocol")
local Task = require("task")

local function now()
    return os.epoch("utc") / 1000
end

--- Lanza error con contexto si una operacion del agente fallo.
local function check(ok, err, context)
    if not ok then error(("%s: %s"):format(context, tostring(err)), 0) end
end

-- ------------------------------------------------------------------ plan de la tarea

local function isCount(value)
    return type(value) == "number" and value >= 1 and value == math.floor(value)
end

--- Agrega a `request` una entrada por cada { nombre = cantidad } de `byName`, escalada por
-- el numero de operaciones. Orden estable por nombre.
-- @return boolean, string|nil
local function addEntries(request, kind, byName, operations)
    if byName == nil then return true end
    if type(byName) ~= "table" then return false, ("recipe.%ss debe ser una tabla"):format(kind) end

    local names = {}
    for name, amount in pairs(byName) do
        if type(name) ~= "string" or not isCount(amount) then
            return false, ("recipe.%ss: entrada invalida (%s = %s)"):format(kind, tostring(name), tostring(amount))
        end
        names[#names + 1] = name
    end
    table.sort(names)

    for _, name in ipairs(names) do
        request[#request + 1] = { kind = kind, name = name, count = byName[name] * operations }
    end
    return true
end

--- Valida la tarea y calcula lo que hay que pedir y lo que se espera obtener.
-- @return table|nil, string|nil  { request, hasFluids, expected } o nil + el motivo
local function planOf(task)
    local recipe = task.recipe
    if not isCount(recipe.output) then
        return nil, "recipe.output debe ser un entero >= 1"
    end

    local request = {}
    local ok, err = addEntries(request, "item", recipe.items, task.operations)
    if not ok then return nil, err end
    local itemEntries = #request
    ok, err = addEntries(request, "fluid", recipe.fluids, task.operations)
    if not ok then return nil, err end
    if #request == 0 then return nil, "la receta no tiene ingredientes" end

    return {
        request = request,
        hasItems = itemEntries > 0,
        hasFluids = #request > itemEntries,
        expected = recipe.output * task.operations,
    }
end

-- ------------------------------------------------------------------ perifericos

--- Espera a que aparezca un endpoint (service discovery con reintentos): tras calentar un
-- acceso, Create tarda un poco en exponer el periferico.
-- @return table, string  endpoint y nombre fisico (para usarlo como destino en pushItems...)
local function waitForEndpoint(selector, label)
    local deadline = now() + config.PERIPHERAL_TIMEOUT
    repeat
        local endpoint, name = agent.peripherals.discover(selector)
        if endpoint then return endpoint, name end
        sleep(config.POLL_INTERVAL)
    until now() >= deadline
    error(("no se encontro el periferico %s"):format(label), 0)
end

local function waitForBasin()
    return waitForEndpoint(config.PERIPHERAL_TYPES.basin, "create:basin")
end

local function waitForItemBuffer()
    return waitForEndpoint(pitpConfig.PERIPHERAL_TYPES.portable_storage_interface,
        "create:portable_storage_interface")
end

local function waitForFluidBuffer()
    return waitForEndpoint(config.PERIPHERAL_TYPES.portable_fluid_interface,
        "create:portable_fluid_interface")
end

-- ------------------------------------------------------------------ transferencias

--- Vacia el buffer de items en la cuenca. Es un drenaje con control de estancamiento
-- (backpressure): mientras la cuenca acepte algo se renueva el plazo; si deja de aceptar,
-- o el buffer nunca mostro items cuando se esperaban, lanza error.
local function drainItems(buffer, basinName, expectsItems)
    local seen = false -- una lista vacia solo cuenta despues de haber visto los items
    local deadline = now() + config.TRANSFER_STALL_TIMEOUT
    while true do
        local items = buffer.list()
        if next(items) == nil and (seen or not expectsItems) then return end

        for slot in pairs(items) do
            seen = true
            if buffer.pushItems(basinName, slot) > 0 then
                deadline = now() + config.TRANSFER_STALL_TIMEOUT
            end
        end

        if now() >= deadline then
            error(seen and "la cuenca no acepta mas items" or "el minecart no tiene items", 0)
        end
        sleep(config.POLL_INTERVAL)
    end
end

--- Cantidad total de fluido que hay en el buffer de fluidos.
local function fluidAmount(buffer)
    local total = 0
    for _, tank in pairs(buffer.tanks()) do
        total = total + (tank.amount or 0)
    end
    return total
end

--- Vacia el buffer de fluidos en la cuenca (mismo esquema que drainItems).
local function drainFluids(buffer, basinName)
    local seen = false
    local deadline = now() + config.TRANSFER_STALL_TIMEOUT
    while true do
        local left = fluidAmount(buffer)
        if left == 0 and seen then return end

        if left > 0 then
            seen = true
            if buffer.pushFluid(basinName) > 0 then
                deadline = now() + config.TRANSFER_STALL_TIMEOUT
            end
        end

        if now() >= deadline then
            error(seen and "la cuenca no acepta mas fluido" or "el minecart no tiene fluidos", 0)
        end
        sleep(config.POLL_INTERVAL)
    end
end

--- Cantidad del item `name` que hay en el buffer de items.
local function countOf(buffer, name)
    local total = 0
    for _, item in pairs(buffer.list()) do
        if item.name == name then total = total + item.count end
    end
    return total
end

--- Extrae de la cuenca el producto y lo deja en el buffer de items hasta tener `expected`.
-- Es un polling con plazo de estancamiento: el plazo se renueva cada vez que aparece
-- producto nuevo, asi que una cuenca lenta no falla pero una atascada si.
local function awaitProduct(product, expected)
    local have, lastProgress = -1, now()
    while true do
        local buffer, bufferName = waitForItemBuffer()
        local basin = waitForBasin()

        local current = countOf(buffer, product)
        if current >= expected then return current end
        if current ~= have then
            have, lastProgress = current, now()
        end

        for slot, item in pairs(basin.list()) do
            if item.name == product and current < expected then
                current = current + basin.pushItems(bufferName, slot, expected - current)
            end
        end
        if current >= expected then return current end

        if now() - lastProgress >= config.PRODUCTION_STALL_TIMEOUT then
            error(("la cuenca no produjo %s: esperado %d, en el buffer %d")
                :format(product, expected, current), 0)
        end
        sleep(config.EXTRACT_INTERVAL)
    end
end

-- ------------------------------------------------------------------ programa

--- Subasta entre los storage clusters el guardado del minecart y espera a que termine,
-- para que el slot PITP quede libre antes de la siguiente tarea. Lanza error si falla.
local function storeCart(hash)
    local task = assert(Task.new({ employerType = config.EMPLOYER_TYPE, kind = "store", cartHash = hash }))
    local err
    for _ = 1, config.STORE_ATTEMPTS do
        local ok, derr, worker = contractNet.dispatch(task)
        if ok then return end
        err = derr
        -- Con un worker adjudicado el estado del cart es incierto: no se reasigna.
        if worker then break end
        sleep(config.STORE_RETRY_DELAY)
    end
    error("no se pudo guardar el minecart " .. hash .. ": " .. tostring(err), 0)
end

--- Ejecuta una tarea de compactado. Lanza error si algo falla.
local function compact(task, plan)
    print(("compacting: %s x%d (esperado %d, %d entrada(s) en el pedido)")
        :format(task.item, task.operations, plan.expected, #plan.request))

    -- 1. Minecart packet en el mundo y buffer de items caliente
    local ok, err = pitp.request(plan.request)
    check(ok, err, "no se pudieron pedir los ingredientes")

    -- 2. Sin herramientas: el acceso al set deja libres los perifericos del set
    ok, err = agent.access.set.heat()
    check(ok, err, "no se pudo calentar el acceso al set")

    -- 3. Items: buffer -> cuenca, y se enfria el buffer
    do
        local buffer = waitForItemBuffer()
        local _, basinName = waitForBasin()
        drainItems(buffer, basinName, plan.hasItems)
    end
    ok, err = agent.access.itemBuffer.cool()
    check(ok, err, "no se pudo enfriar el buffer de items")

    -- 4. Fluidos: buffer -> cuenca, y se enfria el buffer
    if plan.hasFluids then
        ok, err = agent.access.fluidBuffer.heat()
        check(ok, err, "no se pudo calentar el buffer de fluidos")
        do
            local buffer = waitForFluidBuffer()
            local _, basinName = waitForBasin()
            drainFluids(buffer, basinName)
        end
        ok, err = agent.access.fluidBuffer.cool()
        check(ok, err, "no se pudo enfriar el buffer de fluidos")
    end

    -- 5. Producto: cuenca -> buffer de items hasta la cantidad esperada
    ok, err = agent.access.itemBuffer.heat()
    check(ok, err, "no se pudo calentar el buffer de items")
    local produced = awaitProduct(task.item, plan.expected)
    print(("compacting: %s x%d en el buffer"):format(task.item, produced))

    -- 6. Recoger el minecart y devolverlo al slot PITP del jugador
    ok, err = agent.actuator.collectMinecartPacket()
    check(ok, err, "no se pudo recoger el minecart packet")

    local cartHash
    ok, cartHash = pitp.returnCart()
    check(ok, cartHash, "no se pudo devolver el minecart al jugador")
    print(("compacting: %s x%d entregado en el slot %d del jugador")
        :format(task.item, produced, pitpConfig.PACKET_SLOT))

    -- Se devuelven las herramientas que se quitaron en el paso 2 y se reabren los modems
    -- (un modem equipado como herramienta se cerro al quitarlo).
    ok, err = agent.access.set.cool()
    check(ok, err, "no se pudieron reequipar las herramientas")
    ok, err = protocol.openModem()
    check(ok, err, "no se pudo reabrir el modem")

    storeCart(cartHash)
    print("compacting: minecart guardado en el almacen")
end

assert(protocol.openModem())

local faulted = false

print("compacting: esperando tareas...")
contractNet.serve({
    evaluate = function(task)
        if faulted or task.kind ~= config.KIND then return nil end
        -- Necesita un set desplegado y, si la tarea pide uno concreto, que sea ese.
        if not agent.peripheralSet then return nil end
        if task.peripheralSet and task.peripheralSet ~= agent.peripheralSet then return nil end
        -- No se oferta por una tarea mal formada
        if not planOf(task) then return nil end
        -- Mas ranuras libres = menor costo (hacen falta para guardar las herramientas)
        return -agent.inventory.emptySlotCount()
    end,
    execute = function(task)
        local plan, perr = planOf(task)
        local ok, err
        if plan then
            ok, err = pcall(compact, task, plan)
        else
            ok, err = false, perr
        end
        if not ok then
            faulted = true
            printError(tostring(err))
            printError("compacting: fuera de servicio; revisa la turtle y reiniciala")
        end
        return ok, not ok and tostring(err) or nil
    end,
})
