-- registry.lua
-- Indice item -> procesador, con validacion de recetas y limites.
-- Se ejecuta una sola vez (require cachea el modulo) y falla rapido si hay errores.

local config = require("config")
local limits = require("limits")
local processors = require("processors")

local GRID_SLOTS = config.GRID_SLOTS

-- Un tag es una lista de prioridad: tabla no vacia de nombres de item
local function assertItemList(list, where)
    assert(type(list) == "table" and #list > 0, "Lista de prioridad vacia en " .. where)
    for _, name in ipairs(list) do
        assert(type(name) == "string", "Item invalido en la lista de prioridad de " .. where)
    end
end

local registry = {}

for _, proc in pairs(processors) do
    for item, recipe in pairs(proc.recipes) do
        assert(not registry[item], "Receta duplicada en varios tipos: " .. item)

        if proc.ordered then
            for slot, name in pairs(recipe) do
                assert(type(slot) == "number" and slot >= 1 and slot <= GRID_SLOTS,
                    ("Slot inválido %s en %s"):format(tostring(slot), item))
                if type(name) == "table" then
                    assertItemList(name, item)
                else
                    assert(type(name) == "string", "Ingrediente inválido en " .. item)
                end
            end
        else
            -- Compacting: los items viven en recipe.items y ademas hay fluidos (mB) y output
            local ingredientTable = proc.itemsOf and proc.itemsOf(recipe) or recipe
            assert(type(ingredientTable) == "table", "Faltan los items de la receta de " .. item)
            if proc.fluidsOf then
                assert(type(recipe.output) == "number" and recipe.output >= 1 and recipe.output == math.floor(recipe.output),
                    "output invalido en " .. item)
                for fluid, mB in pairs(proc.fluidsOf(recipe)) do
                    assert(type(fluid) == "string" and fluid:find(":", 1, true), "Fluido invalido en " .. item)
                    assert(type(mB) == "number" and mB >= 1 and mB == math.floor(mB),
                        ("Cantidad invalida de %s (mB) en %s"):format(fluid, item))
                end
            end
            local n = 0
            for name, value in pairs(ingredientTable) do
                if type(value) == "table" then
                    assert(type(value.count) == "number" and value.count > 0,
                        ("Cantidad inválida de %s en %s"):format(name, item))
                    assertItemList(value.items, item)
                else
                    assert(type(value) == "number" and value > 0,
                        ("Cantidad inválida de %s en %s"):format(name, item))
                end
                n = n + 1
            end
            assert(n > 0 and n <= GRID_SLOTS, "Número de ingredientes inválido en " .. item)
        end

        registry[item] = proc
    end
end

for item in pairs(limits) do
    assert(registry[item], "Falta receta para: " .. item)
end

return registry
