-- startup.lua
-- Punto de entrada: abre el descargador del barril en otra pestana y ejecuta
-- el bucle principal del autocrafter.

local config = require("config")
local devices = require("devices")
local requester = require("requester")
local autocrafter = require("autocrafter")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

-- shell y multishell viven en el entorno del shell, no en _G
local shell = _ENV["shell"]
local multishell = _ENV["multishell"]

-- Los barriles no emiten eventos: barrel_unloader necesita su propio bucle,
-- asi que corre en una pestana aparte (requiere multishell: computador avanzado).
if shell and multishell then
    local tab = shell.openTab("barrel_unloader")
    if tab then
        multishell.setTitle(tab, "barril")
        multishell.setFocus(multishell.getCurrent()) -- deja visible esta pestana
    else
        print("No se pudo abrir la pestana de barrel_unloader")
    end
else
    print("multishell no disponible: ejecuta barrel_unloader en otro computador")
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
