-- config.lua
-- Constantes del inventory manager. No contiene logica.
-- Las del protocolo PITP (slot del paquete, filtros) estan en common/pitp_config.lua.

return {
    -- Barril sobre el inventory manager (barrel_unloader.lua)
    BARREL_DIRECTION = "@up",     -- direccion del barril respecto al inventory manager
    BARREL_POLL_INTERVAL = 0.25,  -- segundos entre revisiones (los barriles no emiten eventos)
    CHECK_INTERVAL = 10,          -- espera tras un error (ej. periferico desconectado)

    -- Segundos con un paquete PITP en el slot antes de avisar de que nadie lo recoge
    STALE_PACKAGE_WARNING = 300,
}
