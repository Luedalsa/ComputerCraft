-- startup.lua
-- Stock manager (employer): reconcilia el stock observado contra limits.lua y subasta
-- por contract net una tarea por cada item que falte.
--
-- Flujo de cada tarea (ver contract_net.lua):
--   1. El stock manager detecta que falta un item y crea una tarea con su receta.
--   2. Una turtle con el rol correspondiente la reclama (propose / accept / ack).
--   3. El stock manager confirma el inicio (start) si el item sigue faltando.
--   4. La turtle trabaja: pide ingredientes y guarda el resultado en el almacenamiento
--      (tareas "retrieve" y "store" entre ella y los storage clusters).
--   5. La turtle informa el pre-final. El stock manager comprueba en el stock ticker que
--      las existencias subieron y confirma el final.
--
-- Hay varias tareas en vuelo a la vez (hasta MAX_CONCURRENT_TASKS, una por item): el slot
-- PITP del jugador es un buzon de capacidad 1 que los nodos se turnan, asi que las turtles
-- no se estorban. Los ingredientes de las tareas en vuelo se descuentan del stock al
-- planificar para no prometer lo mismo dos veces.

local agent = require("agent")
local config = require("config")
local contractNet = require("contract_net")
local ingredients = require("ingredients")
local inventory = require("inventory")
local limits = require("limits")
local manifest = require("manifest")
local processors = require("processors")
local protocol = require("pitp_protocol")
local recipePlan = require("recipe_plan")
local registry = require("registry")
local stacksizes = require("stacksizes")
local Task = require("task")

local ticker = assert(agent.peripherals.discover(config.STOCK_TICKER), "falta el stock ticker")
assert(protocol.openModem())

local function now()
    return os.epoch("utc") / 1000
end

local inflight = {}  -- [item] = Task mientras hay una tarea en curso
local cooldown = {}  -- [item] = hora hasta la que no se reintenta tras un fallo
local queue = {}     -- tareas planificadas que aun no ha tomado un ejecutor
local warned = {}

-- Items monitoreados cuya receta es de una categoria soportada, en orden estable.
local monitored = {}
for item in pairs(limits) do
    local processor = registry[item]
    for capability, candidate in pairs(processors) do
        if candidate == processor and config.CAPABILITIES[capability] then
            monitored[#monitored + 1] = { item = item, capability = capability }
        end
    end
end
table.sort(monitored, function(a, b) return a.item < b.item end)

--- Relanza "Terminated" para que Ctrl+T pare el programa aunque haya pcall por medio.
local function guarded(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        if err == "Terminated" then error(err, 0) end
        print("Error: " .. tostring(err))
    end
end

local function inflightCount()
    local count = 0
    for _ in pairs(inflight) do count = count + 1 end
    return count
end

--- Descuenta del stock los ingredientes que ya prometieron las tareas en vuelo.
local function withoutReserved(stock)
    local available = {}
    for name, count in pairs(stock) do available[name] = count end
    for _, task in pairs(inflight) do
        for _, entry in ipairs(task.requires or {}) do
            if entry.kind == "item" and available[entry.name] then
                available[entry.name] = math.max(0, available[entry.name] - entry.count)
            end
        end
    end
    return available
end

--- Planifica la produccion de un item.
-- @return table|nil, number|nil  receta con los items ya elegidos y numero de operaciones
local function plan(item, current, stock)
    local cfg = limits[item]
    local base = ingredients.getBase(item)
    local byStock, limiting = ingredients.maxTimesByStock(base, stock)
    local times = math.min(
        math.ceil((cfg.target - current) / cfg.output),
        ingredients.maxTimesPerPackage(item, base),
        -- el resultado debe caber en un stack: la turtle solo entrega una ranura
        math.max(1, math.floor(stacksizes.get(item) / cfg.output)),
        byStock)

    local picks
    if times > 0 then picks, limiting = ingredients.resolve(base, stock, times) end
    if not picks then
        if config.DEBUG and not warned[item] then
            warned[item] = true
            print(("%s: faltan ingredientes (%s)"):format(item, tostring(limiting)))
        end
        return nil
    end
    warned[item] = nil

    local proc = registry[item]
    if proc.ordered then
        local recipe = {}
        for slot, ingredient in ipairs(base) do
            if not ingredient.filler then recipe[slot] = ingredient.name or picks[ingredient.key] end
        end
        return recipe, times
    end

    -- Recetas no ordenadas (compacting): items concretos y fluidos, ambos POR OPERACION
    -- (recipe_plan los multiplica por `times`). El stock ticker solo ve items, asi que los
    -- fluidos no se comprueban aqui: el storage cluster los valida al servir el pedido PITP
    -- y, si faltan, la tarea de retrieve falla y el item entra en cooldown.
    local recipe = { items = {}, fluids = {}, output = cfg.output }
    for _, ingredient in ipairs(base) do
        local name = ingredient.name or picks[ingredient.key]
        recipe.items[name] = (recipe.items[name] or 0) + ingredient.count
    end
    local fluids = proc.fluidsOf and proc.fluidsOf(proc.recipes[item]) or {}
    for fluid, mB in pairs(fluids) do recipe.fluids[fluid] = mB end
    return recipe, times
end

--- Un ciclo de reconciliacion: planifica las tareas que faltan y las deja en la cola.
local function reconcile()
    for _, entry in ipairs(monitored) do
        if inflightCount() >= config.MAX_CONCURRENT_TASKS then return end

        local item, cfg = entry.item, limits[entry.item]
        local coolingUntil = cooldown[item]
        if coolingUntil and now() >= coolingUntil then cooldown[item], coolingUntil = nil, nil end

        if not inflight[item] and not coolingUntil then
            -- Se relee en cada item: las tareas en vuelo consumen ingredientes.
            local stock = inventory.read(ticker)
            local current = stock[item] or 0

            if current < cfg.min then
                local recipe, times = plan(item, current, withoutReserved(stock))

                -- El employer decide que pedir y que se espera obtener; el worker solo ejecuta.
                local planned, perr
                if recipe then
                    planned, perr = recipePlan.of(entry.capability, {
                        item = item, recipe = recipe, operations = times, output = cfg.output,
                    })
                    if not planned then print(("%s: %s"):format(item, tostring(perr))) end
                end

                if planned then
                    local task = assert(Task.new({
                        employerType = config.EMPLOYER_TYPE,
                        capability = entry.capability,
                        item = item,
                        recipe = recipe,
                        operations = times,
                        requires = planned.requires,
                        produces = planned.produces,
                    }))
                    print(("%s: %d/%d -> tarea x%d"):format(item, current, cfg.target, times))
                    inflight[item] = task
                    queue[#queue + 1] = { item = item, cfg = cfg, task = task }
                end
            end
        end
    end
end

--- Ejecuta una tarea: subasta, confirma el inicio y verifica el pre-final.
local function runJob(job)
    local item, cfg, task = job.item, job.cfg, job.task
    local produced = manifest.amountOf(task.produces, "item", item)
    local baseline

    -- Un worker que esta negociando otra tarea no oye esta convocatoria: se repite la
    -- subasta unos segundos antes de darla por desierta.
    local ok, err, owner = contractNet.dispatchRetrying(task, {
        -- 3. Confirmar el inicio: solo si el item sigue faltando.
        onStart = function(worker)
            baseline = inventory.read(ticker)[item] or 0
            if baseline >= cfg.min then return false, "el stock de " .. item .. " ya se repuso" end
            print(("%s: la turtle %d empieza (stock %d)"):format(item, worker, baseline))
            return true, { baseline = baseline }
        end,

        -- 5. Pre-final: las existencias deben haber subido lo producido.
        verify = function(worker, _payload)
            local deadline = now() + config.VERIFY_TIMEOUT
            local current
            repeat
                current = inventory.read(ticker)[item] or 0
                if current >= baseline + produced then return true end
                sleep(config.VERIFY_INTERVAL)
            until now() >= deadline
            return false, ("el stock de %s no llego a %d (hay %d tras %d s)")
                :format(item, baseline + produced, current, config.VERIFY_TIMEOUT)
        end,
    }, { timeout = config.BID_RETRY_TIMEOUT })

    inflight[item] = nil
    if ok then
        print(("%s: confirmado (turtle %d)"):format(item, owner))
    elseif err == contractNet.NO_BIDS then
        print(("%s: sin turtles libres; se reintenta"):format(item))
    else
        print(("%s: fallo%s: %s"):format(item, owner and (" (turtle " .. owner .. ")") or "", tostring(err)))
        -- No se reintenta enseguida: el estado de la turtle puede ser incierto.
        cooldown[item] = now() + config.FAILURE_BACKOFF
    end
end

local function planner()
    while true do
        guarded(reconcile)
        sleep(config.CHECK_INTERVAL)
    end
end

--- Ejecutor: toma tareas de la cola de una en una. Hay MAX_CONCURRENT_TASKS en paralelo.
local function runner()
    while true do
        local job = table.remove(queue, 1)
        if job then
            guarded(runJob, job)
            inflight[job.item] = nil -- por si runJob fallo antes de limpiarlo
        else
            sleep(1)
        end
    end
end

print(("Stock manager: %d items monitoreados, hasta %d tareas en paralelo")
    :format(#monitored, config.MAX_CONCURRENT_TASKS))

local routines = { planner }
for _ = 1, config.MAX_CONCURRENT_TASKS do routines[#routines + 1] = runner end
parallel.waitForAny((table.unpack or unpack)(routines))
