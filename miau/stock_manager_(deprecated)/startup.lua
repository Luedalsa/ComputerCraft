-- startup.lua
-- Punto de entrada del stock manager: resumen inicial y bucle principal del
-- autocrafter. El inventory manager es otra computadora y arranca por su cuenta
-- (miau/inventory_manager/startup.lua).

local autocrafter = require("autocrafter")
local config = require("config")
local devices = require("devices")
local inventory = require("inventory")
local limits = require("limits")
local requester = require("requester")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

-- Resumen inicial: items monitoreados (limits.lua) y contenido del stock ticker
do
    local monitored = 0
    for _ in pairs(limits) do monitored = monitored + 1 end
    print(("Items monitoreados: %d"):format(monitored))

    local ok, stock = pcall(inventory.read, devices.stock_ticker)
    if ok then
        local kinds, total = 0, 0
        for _, count in pairs(stock) do
            kinds = kinds + 1
            total = total + count
        end
        print(("Items en el stock ticker: %d tipos (%d unidades)"):format(kinds, total))
    else
        print("No se pudo leer el stock ticker: " .. tostring(stock))
    end
end

local crafter = autocrafter.new({
    stock_ticker = devices.stock_ticker,
    request = requester.new(devices.redstone_requester),
    now = function() return epoch("utc") / 1000 end,
})

while true do
    local ok, err = pcall(crafter.check)
    if not ok then
        print("Error: " .. tostring(err))
    end
    sleep(config.CHECK_INTERVAL)
end
