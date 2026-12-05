-- config.lua
-- Constantes del inventory manager. No contiene logica.

return {
    -- Barril sobre el inventory manager (barrel_unloader.lua)
    BARREL_DIRECTION = "@up",     -- direccion del barril respecto al inventory manager
    BARREL_POLL_INTERVAL = 0.25,  -- segundos entre revisiones (los barriles no emiten eventos)
    CHECK_INTERVAL = 10,          -- espera tras un error (ej. periferico desconectado)
}
