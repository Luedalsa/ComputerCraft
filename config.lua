-- config.lua
-- Constantes generales del sistema. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite",
    CHECK_INTERVAL = 10,
    PENDING_TIMEOUT = 300,
    DEFAULT_STACK_SIZE = 64, -- se usa solo si el stock_ticker aun no reporto el maxCount del item
    DEBUG = true,            -- avisa cuando falta un ingrediente

    -- id del periferico -> lado / nombre de red
    PERIPHERALS = {
        stock_ticker = "right",
        redstone_requester = "left",
    },
}
