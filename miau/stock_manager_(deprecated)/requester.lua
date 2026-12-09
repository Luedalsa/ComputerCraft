-- requester.lua
-- Envio de paquetes al redstone_requester.

local ingredients = require("ingredients")
local registry = require("registry")

local M = {}

-- Crea una funcion request(item, times, picks) ligada a un redstone_requester.
-- Envia UN solo paquete con los inputs ya multiplicados (sin contador).
-- `picks` es el item elegido para cada tag (ingredients.resolve).
function M.new(redstone_requester)
    return function(item, times, picks)
        local stacks = ingredients.toStacks(item, times, picks)

        redstone_requester.setAddress(registry[item].address)
        redstone_requester.setRequest(table.unpack(stacks, 1, #stacks))
        return redstone_requester.request()
    end
end

return M
