-- startup.lua
-- Punto de entrada: conecta los modulos y ejecuta el bucle principal.

local config = require("config")
local devices = require("devices")
local requester = require("requester")
local autocrafter = require("autocrafter")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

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
