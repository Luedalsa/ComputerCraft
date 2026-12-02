-- requester.lua
-- Envio de paquetes al redstone_requester.

local registry = require("registry")
local ingredients = require("ingredients")

local M = {}

-- Crea una funcion request(item, times) ligada a un redstone_requester.
-- Envia UN solo paquete con los inputs ya multiplicados (sin contador).
function M.new(redstone_requester)
    return function(item, times)
        local stacks = ingredients.toStacks(item, times)

        redstone_requester.setAddress(registry[item].address)
        redstone_requester.setRequest(table.unpack(stacks, 1, #stacks))
        return redstone_requester.request()
    end
end

return M
