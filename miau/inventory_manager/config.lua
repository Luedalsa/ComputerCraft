-- config.lua
-- Constantes del inventory manager. No contiene logica.
-- Las del protocolo PITP (slot 18, nombre del minecart...) estan en common/pitp_config.lua.

return {
    -- Contenedor del que se importa el minecart packet. Es el lado derecho del inventory
    -- manager: ahi tiene que llegar el cart que suelta el storage cluster.
    CART_SOURCE = "@right",

    CART_POLL_INTERVAL = 0.25,  -- segundos entre revisiones (el contenedor no emite eventos)
    CHECK_INTERVAL = 10,        -- espera tras un error (ej. periferico desconectado)

    -- Segundos con un minecart en el slot antes de avisar de que nadie lo recoge
    STALE_CART_WARNING = 300,
}
