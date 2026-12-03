-- processors.lua
-- Define cada tipo de procesador: su direccion de red, su tabla de recetas
-- y como construir la lista de ingredientes base de una receta.

local config = require("config")
local recipes = require("recipes")

local GRID_SLOTS = config.GRID_SLOTS
local FILLER = config.FILLER

-- Recetas ordenadas (crafting): 9 slots, los vacios se llenan con relleno
local function buildOrdered(recipe)
    local ingredients = {}
    for i = 1, GRID_SLOTS do
        if recipe[i] then
            ingredients[i] = { name = recipe[i], count = 1 }
        else
            -- El relleno nunca se multiplica
            ingredients[i] = { name = FILLER, count = 1, filler = true }
        end
    end
    return ingredients
end

-- Recetas no ordenadas: [ingrediente] = cantidad
local function buildUnordered(recipe)
    local names = {}
    for name in pairs(recipe) do names[#names + 1] = name end
    table.sort(names) -- orden estable entre ciclos

    local ingredients = {}
    for _, name in ipairs(names) do
        ingredients[#ingredients + 1] = { name = name, count = recipe[name] }
    end
    return ingredients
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
    sawing   = { recipes = recipes.sawing,   address = "miau.sawing",         build = buildUnordered, ordered = false },
}
