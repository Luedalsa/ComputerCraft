-- registry.lua
-- Indice item -> procesador, con validacion de recetas y limites.
-- Se ejecuta una sola vez (require cachea el modulo) y falla rapido si hay errores.

local config = require("config")
local limits = require("limits")
local processors = require("processors")

local GRID_SLOTS = config.GRID_SLOTS

local registry = {}

for _, proc in pairs(processors) do
    for item, recipe in pairs(proc.recipes) do
        assert(not registry[item], "Receta duplicada en varios tipos: " .. item)

        if proc.ordered then
            for slot, name in pairs(recipe) do
                assert(type(slot) == "number" and slot >= 1 and slot <= GRID_SLOTS,
                    ("Slot inválido %s en %s"):format(tostring(slot), item))
                assert(type(name) == "string", "Ingrediente inválido en " .. item)
            end
        else
            local n = 0
            for name, count in pairs(recipe) do
                assert(type(count) == "number" and count > 0,
                    ("Cantidad inválida de %s en %s"):format(name, item))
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
