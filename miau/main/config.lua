-- config.lua
-- Constantes generales del sistema. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite",
    CHECK_INTERVAL = 10,
    PENDING_TIMEOUT = 300,
    DEFAULT_STACK_SIZE = 64, -- se usa solo si el stock_ticker aun no reporto el maxCount del item
    DEBUG = true,            -- avisa cuando falta un ingrediente

    -- Barril sobre el inventory manager (barrel_unloader.lua)
    BARREL_DIRECTION = "@up",     -- direccion del barril respecto al inventory manager
    BARREL_POLL_INTERVAL = 0.25,  -- segundos entre revisiones (los barriles no emiten eventos)

    -- id del periferico -> lado / nombre de red
    PERIPHERALS = {
        stock_ticker = "right",
        redstone_requester = "left",
    },
}
