-- requester.lua
-- Envio de paquetes al redstone_requester.

local registry = require("registry")
local ingredients = require("ingredients")

local M = {}

-- Crea una funcion request(item, times) ligada a un redstone_requester.
-- Envia UN solo paquete con los inputs ya multiplicados (sin contador).
function M.new(redstone_requester)
    return function(item, times)
        local proc = registry[item]
        local scaled = ingredients.scale(ingredients.getBase(item), times)

        -- Tablas limpias {name, count}, sin el campo "filler".
        -- Crafting siempre tiene 9; pressing/mixing solo los que tengan.
        local stacks = {}
        for i = 1, #scaled do
            stacks[i] = { name = scaled[i].name, count = scaled[i].count }
        end

        redstone_requester.setAddress(proc.address)
        redstone_requester.setRequest(table.unpack(stacks, 1, #stacks))
        return redstone_requester.request()
    end
end

return M
