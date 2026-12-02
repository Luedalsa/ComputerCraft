-- config.lua
-- Constantes generales del sistema. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite",
    CHECK_INTERVAL = 10,
    PENDING_TIMEOUT = 300,
    MAX_BATCH = 64,
    MAX_STACK = 64, -- maximo de items por slot del paquete
    DEBUG = true,   -- avisa cuando falta un ingrediente

    -- id del periferico -> lado / nombre de red
    PERIPHERALS = {
        stock_ticker = "right",
        redstone_requester = "left",
    },
}
