-- ingredients.lua
-- Calculo puro sobre ingredientes: escalado, demanda, slots y operaciones posibles.
-- No toca perifericos ni estado propio.
--
-- Reglas del multiplicador por paquete:
--   * ORDENADAS (crafting): cada slot lleva `times` items, asi que el maximo es el
--     menor maxCount de stack entre los ingredientes reales (el relleno no cuenta).
--     Ej.: si un ingrediente es una espada (stack 1), el maximo es 1.
--   * NO ORDENADAS: cada ingrediente ocupa ceil(count * times / stack) slots y el
--     total no puede pasar de GRID_SLOTS. El multiplicador puede superar 64.
--     Ej.: 2 cubetas de agua + 1 de lava (stack 1) -> 3 slots por operacion -> max 3.

local config = require("config")
local registry = require("registry")
local stacksizes = require("stacksizes")

local GRID_SLOTS = config.GRID_SLOTS

local M = {}

-- Ingredientes base (1 operacion) de un item
function M.getBase(item)
    local proc = registry[item]
    return proc.build(proc.recipes[item])
end

-- Multiplica los ingredientes reales; el relleno conserva su cantidad
function M.scale(ingredients, times)
    local scaled = {}
    for i, ing in ipairs(ingredients) do
        scaled[i] = {
            name = ing.name,
            count = ing.filler and ing.count or ing.count * times,
            filler = ing.filler,
        }
    end
    return scaled
end

-- Slots que ocupa un paquete no ordenado de `times` operaciones
local function slotsNeeded(ingredients, times)
    local slots = 0
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            slots = slots + math.ceil(ing.count * times / stacksizes.get(ing.name))
        end
    end
    return slots
end

-- Maximo de operaciones que caben en UN paquete (0 si ni una operacion cabe).
function M.maxTimesPerPackage(item, ingredients)
    if registry[item].ordered then
        local maxTimes = math.huge
        for _, ing in ipairs(ingredients) do
            if not ing.filler then
                maxTimes = math.min(maxTimes, math.floor(stacksizes.get(ing.name) / ing.count))
            end
        end
        if maxTimes == math.huge then return 1 end
        return math.max(maxTimes, 1)
    end

    if slotsNeeded(ingredients, 1) > GRID_SLOTS then
        return 0
    end

    -- Cota superior: ningun ingrediente puede pasar de GRID_SLOTS slots por si solo
    local hi = math.huge
    for _, ing in ipairs(ingredients) do
        hi = math.min(hi, math.floor(GRID_SLOTS * stacksizes.get(ing.name) / ing.count))
    end
    hi = math.max(hi, 1)

    -- slotsNeeded crece con times, asi que se busca el mayor que aun cabe
    local lo = 1
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if slotsNeeded(ingredients, mid) <= GRID_SLOTS then
            lo = mid
        else
            hi = mid - 1
        end
    end
    return lo
end

-- Cantidad total por operacion de cada ingrediente real.
-- Suma los slots repetidos (ej. 4 slots de brass_sheet = 4 por operacion).
function M.demand(ingredients)
    local demand = {}
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            demand[ing.name] = (demand[ing.name] or 0) + ing.count
        end
    end
    return demand
end

-- Operaciones que permite el stock disponible y el ingrediente que limita
function M.maxTimesByStock(ingredients, stock)
    local maxTimes, limiting = math.huge, nil
    for name, perOp in pairs(M.demand(ingredients)) do
        local possible = math.floor((stock[name] or 0) / perOp)
        if possible < maxTimes then
            maxTimes, limiting = possible, name
        end
    end
    return maxTimes, limiting
end

-- Lista de stacks {name, count} lista para setRequest.
--   * ordenadas: un stack por slot (posicional), sin partir cantidades.
--   * no ordenadas: cada ingrediente se reparte en stacks de hasta su maxCount.
function M.toStacks(item, times)
    local scaled = M.scale(M.getBase(item), times)
    local stacks = {}

    if registry[item].ordered then
        for i, ing in ipairs(scaled) do
            stacks[i] = { name = ing.name, count = ing.count }
        end
        return stacks
    end

    for _, ing in ipairs(scaled) do
        local left = ing.count
        local size = stacksizes.get(ing.name)
        while left > 0 do
            local n = math.min(left, size)
            stacks[#stacks + 1] = { name = ing.name, count = n }
            left = left - n
        end
    end
    assert(#stacks <= GRID_SLOTS,
        ("El paquete de %s x%d ocupa %d slots (max %d)"):format(item, times, #stacks, GRID_SLOTS))
    return stacks
end

return M
