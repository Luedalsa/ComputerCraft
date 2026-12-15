-- stock_plan.lua
-- Decisiones del storage cluster sobre un manifiesto, a partir de una foto (snapshot) de su
-- stock. Modulo puro: no toca perifericos ni rednet, asi que se puede probar fuera del juego.
--
-- snapshot = {
--     items  = { [item]  = cantidad } | nil,   nil si el cluster no tiene iron vault
--     fluids = { [fluido] = mB }      | nil,   nil si el cluster no tiene fluid tank
--     energy = number | nil,                   solo si el vault reporta energia
-- }
--
-- Los costos siguen la convencion de contract_net: menor costo gana.

local M = {}

local BIG = 1000000 -- separa los niveles de prioridad de un costo

local function have(snapshot, entry)
    if entry.kind == "item" then return (snapshot.items or {})[entry.name] or 0 end
    if entry.kind == "fluid" then return (snapshot.fluids or {})[entry.name] or 0 end
    if entry.kind == "energy" then return math.floor(snapshot.energy or 0) end
    return 0
end

--- Reparte un pedido entre lo que este cluster puede dar y lo que le falta.
-- @param entries table  manifiesto pedido
-- @param snapshot table
-- @return table  { fill = manifiesto|{}, remaining = manifiesto|nil, coverage = 0..1, available = number }
--   fill       lo que este cluster puede entregar ya
--   remaining  lo que tendria que dar otro cluster (nil si lo cubre todo)
--   coverage   fraccion media cubierta por entrada
--   available  unidades totales entregables (desempata: gana el cluster con mas items)
function M.fill(entries, snapshot)
    local fill, remaining = {}, {}
    local coverage, available = 0, 0

    for _, entry in ipairs(entries) do
        local take = math.min(have(snapshot, entry), entry.count)
        if take > 0 then
            fill[#fill + 1] = { kind = entry.kind, name = entry.name, count = take }
        end
        if take < entry.count then
            remaining[#remaining + 1] = { kind = entry.kind, name = entry.name, count = entry.count - take }
        end
        coverage = coverage + take / entry.count
        available = available + take
    end

    return {
        fill = fill,
        remaining = #remaining > 0 and remaining or nil,
        coverage = #entries > 0 and coverage / #entries or 0,
        available = available,
    }
end

--- Costo de ofertar por un pedido (retrieve): gana el cluster que mas cubra y, a igual
-- cobertura, el que mas unidades pueda entregar. nil si no puede dar nada.
-- @param plan table  resultado de M.fill
-- @return number|nil
function M.retrieveCost(plan)
    if #plan.fill == 0 then return nil end
    return (1 - plan.coverage) * BIG - math.min(plan.available, BIG - 1)
end

--- Que entradas de un cart puede guardar este cluster: los items necesitan iron vault y los
-- fluidos fluid tank. La energia no se guarda.
-- @return table  manifiesto de lo almacenable
function M.storable(contents, snapshot)
    local list = {}
    for _, entry in ipairs(contents) do
        if (entry.kind == "item" and snapshot.items ~= nil)
            or (entry.kind == "fluid" and snapshot.fluids ~= nil) then
            list[#list + 1] = entry
        end
    end
    return list
end

--- Costo de ofertar por un guardado (store): gana el que menos cantidad tenga de lo que se
-- guarda (reparte el stock entre clusters). Quien no puede guardar todo queda por detras de
-- quien si, porque tendria que ceder el resto. nil si no puede guardar nada.
-- @param contents table  manifiesto del cart
-- @param snapshot table
-- @return number|nil
function M.storeCost(contents, snapshot)
    local storable = M.storable(contents, snapshot)
    if #storable == 0 then return nil end

    local stock = 0
    for _, entry in ipairs(storable) do stock = stock + have(snapshot, entry) end
    return (#contents - #storable) * BIG + math.min(stock, BIG - 1)
end

return M
