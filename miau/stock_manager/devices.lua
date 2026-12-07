-- devices.lua
-- Descubre los perifericos declarados en config y los expone ya envueltos.

local agent = require("agent")
local config = require("config")

local devices = {}

for id, selector in pairs(config.PERIPHERALS) do
    devices[id] = assert(
        agent.peripherals.discover(selector),
        "periferico '" .. id .. "' no esta conectado"
    )
end

devices.redstone_requester.setConfiguration("strict")

return devices
