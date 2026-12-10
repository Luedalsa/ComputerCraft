-- config.lua
-- Constantes del stock manager. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite", -- solo lo usa processors.lua; no viaja en las tareas
    CHECK_INTERVAL = 10,
    PENDING_TIMEOUT = 300,
    DEFAULT_STACK_SIZE = 64,
    DEBUG = true,

    EMPLOYER_TYPE = "stock_manager",
    KINDS = { crafting = true }, -- categorias de receta que algun worker sabe ejecutar

    STOCK_TICKER = { types = { "Create_StockTicker", "stock_ticker" } },
}
