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
--
-- Tags (ingredientes con lista de prioridad):
--   Un ingrediente con `options` es un tag. Para un paquete se elige UN item de la
--   lista: el primero que cubra la cantidad completa del paquete; si no alcanza, se
--   pasa al siguiente. El resultado es `picks[key] = item`, que se pasa a toStacks.

local config = require("config")
local registry = require("registry")
local stacksizes = require("stacksizes")

local GRID_SLOTS = config.GRID_SLOTS

local M = {}

-- Stack de un ingrediente. Para un tag se usa el menor de sus items: se elija
-- el que se elija despues, el paquete calculado con este valor siempre cabe.
local function stackOf(ing)
    if ing.options then
        local size = math.huge
        for _, name in ipairs(ing.options) do
            size = math.min(size, stacksizes.get(name))
        end
        return size
    end
    return stacksizes.get(ing.name)
end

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
            options = ing.options,
            key = ing.key,
            label = ing.label,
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
            slots = slots + math.ceil(ing.count * times / stackOf(ing))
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
                maxTimes = math.min(maxTimes, math.floor(stackOf(ing) / ing.count))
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
        hi = math.min(hi, math.floor(GRID_SLOTS * stackOf(ing) / ing.count))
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

-- Grupos de ingredientes reales (sin relleno): items fijos primero, tags despues.
-- Suma los slots repetidos (4 slots de brass_sheet = 4 por operacion; el mismo tag
-- en 4 slots = 4 por operacion). Cada grupo: { key, name | options, label, count }.
function M.groups(ingredients)
    local byKey, fixed, tags = {}, {}, {}
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            local g = byKey[ing.key]
            if g then
                g.count = g.count + ing.count
            else
                g = { key = ing.key, name = ing.name, options = ing.options, label = ing.label, count = ing.count }
                byKey[ing.key] = g
                local list = g.options and tags or fixed
                list[#list + 1] = g
            end
        end
    end
    for _, g in ipairs(tags) do fixed[#fixed + 1] = g end
    return fixed
end

-- Elige un item concreto para cada tag de `times` operaciones.
-- Primero se descuentan los items fijos (pueden coincidir con items de un tag);
-- despues cada tag toma el primer item de su lista que cubra TODA su cantidad y
-- solo pasa al siguiente si no alcanza.
-- @return picks|nil, label  picks[key] = item; si falta stock, nil y el grupo que falla
function M.resolve(ingredients, stock, times)
    local used, picks = {}, {}
    local function free(name) return (stock[name] or 0) - (used[name] or 0) end

    local groups = M.groups(ingredients)

    for _, g in ipairs(groups) do
        if g.name then
            local need = g.count * times
            if free(g.name) < need then return nil, g.label end
            used[g.name] = (used[g.name] or 0) + need
        end
    end

    for _, g in ipairs(groups) do
        if g.options then
            local need = g.count * times
            local chosen
            for _, name in ipairs(g.options) do
                if free(name) >= need then
                    chosen = name
                    break
                end
            end
            if not chosen then return nil, g.label end
            used[chosen] = (used[chosen] or 0) + need
            picks[g.key] = chosen
        end
    end

    return picks
end

-- Operaciones que permite el stock disponible y el ingrediente que limita.
-- Para un tag cuenta el item de la lista con mas stock (solo se usa uno por paquete).
function M.maxTimesByStock(ingredients, stock)
    local hi, limiting = math.huge, nil
    for _, g in ipairs(M.groups(ingredients)) do
        local best = 0
        if g.name then
            best = math.floor((stock[g.name] or 0) / g.count)
        else
            for _, name in ipairs(g.options) do
                best = math.max(best, math.floor((stock[name] or 0) / g.count))
            end
        end
        if best < hi then
            hi, limiting = best, g.label
        end
    end
    if hi == math.huge or hi == 0 then return hi, limiting end

    -- La cota anterior ignora que fijos y tags pueden compartir items:
    -- se confirma con resolve y, si no cabe, se busca el mayor que si (lo=0 siempre vale)
    local picks, failed = M.resolve(ingredients, stock, hi)
    if picks then return hi, limiting end

    local lo, top = 0, hi - 1
    while lo < top do
        local mid = math.ceil((lo + top) / 2)
        if M.resolve(ingredients, stock, mid) then
            lo = mid
        else
            top = mid - 1
        end
    end
    return lo, failed
end

-- Item concreto de un ingrediente: el fijo, o el elegido para su tag
local function concrete(ing, picks)
    if ing.name then return ing.name end
    local chosen = picks and picks[ing.key]
    assert(chosen, ("Falta elegir un item para %s"):format(ing.label))
    return chosen
end

-- Lista de stacks {name, count} lista para setRequest.
--   * ordenadas: un stack por slot (posicional), sin partir cantidades.
--   * no ordenadas: cada ingrediente se reparte en stacks de hasta su maxCount.
-- `picks` (de resolve) es obligatorio si la receta tiene tags.
function M.toStacks(item, times, picks)
    local scaled = M.scale(M.getBase(item), times)
    local stacks = {}

    if registry[item].ordered then
        for i, ing in ipairs(scaled) do
            stacks[i] = { name = concrete(ing, picks), count = ing.count }
        end
        return stacks
    end

    for _, ing in ipairs(scaled) do
        local name = concrete(ing, picks)
        local left = ing.count
        local size = stacksizes.get(name)
        while left > 0 do
            local n = math.min(left, size)
            stacks[#stacks + 1] = { name = name, count = n }
            left = left - n
        end
    end
    assert(#stacks <= GRID_SLOTS,
        ("El paquete de %s x%d ocupa %d slots (max %d)"):format(item, times, #stacks, GRID_SLOTS))
    return stacks
end

return M
