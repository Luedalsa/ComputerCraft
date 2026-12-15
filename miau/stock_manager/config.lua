-- config.lua
-- Constantes del stock manager. No contiene logica.

return {
    GRID_SLOTS = 9,
    FILLER = "minecraft:calcite", -- solo lo usa processors.lua; no viaja en las tareas
    CHECK_INTERVAL = 10,
    MAX_CONCURRENT_TASKS = 4,  -- tareas en vuelo a la vez (una por item faltante)
    BID_RETRY_TIMEOUT = 20,    -- repite la subasta durante este tiempo si ningun worker oferta
    VERIFY_TIMEOUT = 30,       -- espera maxima a que el stock ticker muestre lo producido
    VERIFY_INTERVAL = 3,       -- segundos entre lecturas del stock ticker al verificar
    FAILURE_BACKOFF = 60,      -- tras un fallo no se reintenta ese item durante este tiempo
    DEFAULT_STACK_SIZE = 64,
    DEBUG = true,

    EMPLOYER_TYPE = "stock_manager",
    CAPABILITIES = { crafting = true, compacting = true }, -- categorias de receta que algun worker sabe ejecutar

    STOCK_TICKER = { types = { "Create_StockTicker", "stock_ticker" } },
}
