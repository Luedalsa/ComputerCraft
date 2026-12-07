-- devices.lua
-- Conecta los perifericos declarados en config y los expone ya envueltos.

local config = require("config")
local periph = require("peripherals")

for id, target in pairs(config.PERIPHERALS) do
    periph.register(id, target)
end

local stock_ticker = assert(periph.get("Create_StockTicker"), "stock_ticker no esta conectado")
local redstone_requester = assert(periph.get("Create_RedstoneRequester"), "redstone_requester no esta conectado")

redstone_requester.setConfiguration("strict")

return {
    stock_ticker = stock_ticker,
    redstone_requester = redstone_requester,
}
