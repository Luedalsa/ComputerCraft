-- ingredients.lua
-- Calculo puro sobre ingredientes: escalado, demanda y operaciones posibles.
-- No toca perifericos ni estado.

local config = require("config")
local registry = require("registry")

local MAX_BATCH = config.MAX_BATCH
local MAX_STACK = config.MAX_STACK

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

-- Maximo de operaciones por paquete sin pasar de un stack por slot (el relleno no cuenta)
function M.maxTimesPerPackage(ingredients)
    local maxTimes = MAX_BATCH
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            maxTimes = math.min(maxTimes, math.floor(MAX_STACK / ing.count))
        end
    end
    return math.max(maxTimes, 1)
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

return M
