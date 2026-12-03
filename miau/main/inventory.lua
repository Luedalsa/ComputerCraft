-- inventory.lua
-- Lectura del stock a traves del stock_ticker.
-- Usa stock(true) para obtener tambien maxCount y registrarlo en stacksizes.

local stacksizes = require("stacksizes")

local M = {}

-- @return table  [nombre_item] = cantidad total
function M.read(stock_ticker)
    local stock = {}
    for _, entry in ipairs(stock_ticker.stock(true)) do
        stock[entry.name] = (stock[entry.name] or 0) + entry.count
        stacksizes.learn(entry.name, entry.maxCount)
    end
    return stock
end

return M
