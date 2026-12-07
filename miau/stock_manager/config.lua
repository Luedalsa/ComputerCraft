-- config.lua
-- Constantes generales del sistema. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite",
    CHECK_INTERVAL = 10,
    PENDING_TIMEOUT = 300,
    DEFAULT_STACK_SIZE = 64, -- se usa solo si el stock_ticker aun no reporto el maxCount del item
    DEBUG = true,            -- avisa cuando falta un ingrediente

    -- id del periferico -> selector del agente (agent.peripherals.discover): tipos candidatos
    -- (se prueban en orden, el nombre del tipo cambia segun la version del mod) y, opcional,
    -- el lado / nombre de red para desambiguar si hubiera varios del mismo tipo
    PERIPHERALS = {
        stock_ticker = { types = { "Create_StockTicker", "stock_ticker" }, name = "right" },
        redstone_requester = { types = { "Create_RedstoneRequester", "redstone_requester" }, name = "left" },
    },
}
