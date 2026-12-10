-- startup.lua
-- Stock manager (employer): reconcilia el stock observado contra limits.lua y subasta
-- por contract net una tarea por cada item que falte.
--
-- Solo hay UNA tarea en vuelo: todos los workers comparten el mismo slot PITP del
-- jugador, que es un recurso de exclusion mutua.

local agent = require("agent")
local config = require("config")
local contractNet = require("contract_net")
local ingredients = require("ingredients")
local inventory = require("inventory")
local limits = require("limits")
local protocol = require("pitp_protocol")
local registry = require("registry")
local stacksizes = require("stacksizes")
local Task = require("task")
local processors = require("processors")

local ticker = assert(agent.peripherals.discover(config.STOCK_TICKER), "falta el stock ticker")
assert(protocol.openModem())

local function now()
    return os.epoch("utc") / 1000
end

local pending = {} -- [item] = { expected, time }: produccion que aun no se ve en el stock
local warned = {}

-- Items monitoreados cuya receta es de una categoria soportada, en orden estable.
local monitored = {}
for item in pairs(limits) do
    local processor = registry[item]
    for kind, candidate in pairs(processors) do
        if candidate == processor and config.KINDS[kind] then
            monitored[#monitored + 1] = { item = item, kind = kind }
        end
    end
end
table.sort(monitored, function(a, b) return a.item < b.item end)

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

    local recipe = {}
    for slot, ingredient in ipairs(base) do
        if not ingredient.filler then recipe[slot] = ingredient.name or picks[ingredient.key] end
    end
    return recipe, times
end

--- Un ciclo de reconciliacion.
local function reconcile()
    for _, entry in ipairs(monitored) do
        local item, cfg = entry.item, limits[entry.item]
        -- Se relee en cada item: la tarea anterior pudo consumir ingredientes.
        local stock = inventory.read(ticker)
        local current = stock[item] or 0

        local p = pending[item]
        if p and (current >= p.expected or now() - p.time >= config.PENDING_TIMEOUT) then
            pending[item], p = nil, nil
        end

        if not p and current < cfg.min then
            local recipe, times = plan(item, current, stock)
            if recipe then
                local task = assert(Task.new({
                    employerType = config.EMPLOYER_TYPE,
                    kind = entry.kind,
                    item = item,
                    recipe = recipe,
                    operations = times,
                }))
                print(("%s: %d/%d -> tarea x%d"):format(item, current, cfg.target, times))

                local ok, err, worker = contractNet.dispatch(task)
                if not worker then
                    print("  " .. tostring(err))
                    return -- no hay workers libres; se reintenta en el siguiente ciclo
                end
                if not ok then print(("  worker %d: %s"):format(worker, tostring(err))) end
                -- Si fallo, el pending hace de backoff y evita duplicar un trabajo incierto.
                pending[item] = { expected = current + times * cfg.output, time = now() }
            end
        end
    end
end

print(("Stock manager: %d items monitoreados"):format(#monitored))
while true do
    local ok, err = pcall(reconcile)
    if not ok then
        if err == "Terminated" then break end
        print("Error: " .. tostring(err))
    end
    sleep(config.CHECK_INTERVAL)
end
