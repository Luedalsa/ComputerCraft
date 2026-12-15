-- processors.lua
-- Define cada tipo de procesador: su direccion de red, su tabla de recetas
-- y como construir la lista de ingredientes base de una receta.
--
-- Ingrediente normalizado (lo que devuelve build):
--   fijo: { name, key = name, label, count }
--   tag:  { options, key, label, count }   options = lista de prioridad de items;
--         el primero es el preferido y los siguientes son respaldo.

local config = require("config")
local recipes = require("recipes")

local GRID_SLOTS = config.GRID_SLOTS
local FILLER = config.FILLER

-- spec string -> item fijo; spec tabla -> tag (lista de prioridad)
local function make(spec, count, label)
    if type(spec) == "table" then
        local first = spec[1]
        return {
            options = spec,
            key = "#" .. table.concat(spec, "|"), -- el mismo tag en varios slots forma un solo grupo
            label = label or (#spec > 1 and ("%s (+%d)"):format(first, #spec - 1) or first),
            count = count,
        }
    end
    return { name = spec, key = spec, label = label or spec, count = count }
end

-- Recetas ordenadas (crafting): 9 slots, los vacios se llenan con relleno.
-- Cada slot es un item o una lista de prioridad de items (tag).
local function buildOrdered(recipe)
    local ingredients = {}
    for i = 1, GRID_SLOTS do
        if recipe[i] then
            ingredients[i] = make(recipe[i], 1)
        else
            -- El relleno nunca se multiplica
            ingredients[i] = { name = FILLER, key = FILLER, label = FILLER, count = 1, filler = true }
        end
    end
    return ingredients
end

-- Recetas no ordenadas:
--   [item]   = cantidad
--   ["#tag"] = { count = cantidad, items = { lista de prioridad } }
local function buildUnordered(recipe)
    local names = {}
    for name in pairs(recipe) do names[#names + 1] = name end
    table.sort(names) -- orden estable entre ciclos

    local ingredients = {}
    for _, name in ipairs(names) do
        local value = recipe[name]
        if type(value) == "table" then
            ingredients[#ingredients + 1] = make(value.items, value.count, name)
        else
            ingredients[#ingredients + 1] = make(name, value)
        end
    end
    return ingredients
end

-- Compacting: { output = n, items = { como las no ordenadas }, fluids = { [fluido] = mB } }.
-- Los fluidos no ocupan ranuras del paquete ni se leen del stock ticker (solo lista items):
-- por eso no pasan por build/ingredients; se leen aparte con fluidsOf.
local function buildCompacting(recipe)
    return buildUnordered(recipe.items)
end

return {
    crafting = { recipes = recipes.crafting, address = "miau.crafting",       build = buildOrdered,   ordered = true  },
    pressing = { recipes = recipes.pressing, address = "miau.pressing",       build = buildUnordered, ordered = false },
    mixing   = { recipes = recipes.mixing,   address = "miau.mixing.heat",    build = buildUnordered, ordered = false },
    seething = { recipes = recipes.seething, address = "miau.bulk.seething",  build = buildUnordered, ordered = false },
    sanding  = { recipes = recipes.sanding,  address = "miau.bulk.sanding",   build = buildUnordered, ordered = false },
    washing  = { recipes = recipes.washing,  address = "miau.bulk.washing",   build = buildUnordered, ordered = false },
    haunting = { recipes = recipes.haunting, address = "miau.bulk.haunting",  build = buildUnordered, ordered = false },
    smoking  = { recipes = recipes.smoking,  address = "miau.bulk.smoking",   build = buildUnordered, ordered = false },
    smelting = { recipes = recipes.smelting, address = "miau.bulk.smelting",  build = buildUnordered, ordered = false },
    crushing = { recipes = recipes.crushing, address = "miau.crushing",       build = buildUnordered, ordered = false },
    mekanism_crushing = { recipes = recipes.mekanism_crushing, address = "miau.mekanism_crushing", build = buildUnordered, ordered = false },
    sawing   = { recipes = recipes.sawing,   address = "miau.sawing",         build = buildUnordered, ordered = false },
    infusing = { recipes = recipes.infusing, address = "miau.infusing",       build = buildUnordered, ordered = false },
    compacting = {
        recipes = recipes.compacting, address = "miau.compacting", build = buildCompacting, ordered = false,
        itemsOf = function(recipe) return recipe.items end,
        fluidsOf = function(recipe) return recipe.fluids or {} end,
    },
}
