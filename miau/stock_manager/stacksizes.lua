-- stacksizes.lua
-- Tamano maximo de stack por item. Se aprende del stock_ticker (maxCount)
-- cada vez que se lee el inventario; si un item aun no se ha visto, se usa
-- DEFAULT_STACK_SIZE.

local config = require("config")

local known = {}

local M = {}

function M.learn(name, maxCount)
    if type(maxCount) == "number" and maxCount >= 1 then
        known[name] = maxCount
    end
end

function M.get(name)
    return known[name] or config.DEFAULT_STACK_SIZE
end

return M
