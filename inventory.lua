-- inventory.lua
-- Lectura del stock a traves del stock_ticker.

local M = {}

-- @return table  [nombre_item] = cantidad total
function M.read(stock_ticker)
    local stock = {}
    for _, entry in ipairs(stock_ticker.stock()) do
        stock[entry.name] = (stock[entry.name] or 0) + entry.count
    end
    return stock
end

return M
