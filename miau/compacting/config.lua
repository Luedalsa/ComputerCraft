-- config.lua
-- Constantes del worker de compactado (miau.compacting). No contiene logica.

return {
    -- Capability que atiende este worker (Task.capability)
    CAPABILITY = "compacting",
    -- Perifericos de la cuenca y del buffer de fluidos. Se descubren con
    -- agent.peripherals.discover; cada entrada es una lista de tipos candidatos que se
    -- prueban en orden. El portable storage interface (buffer de items) esta en
    -- pitp_config.PERIPHERAL_TYPES.
    PERIPHERAL_TYPES = {
        basin = { "create:basin", "basin" },
        portable_fluid_interface = {
            "create_portable_fluid_interface",
            "create:portable_fluid_interface",
            "portable_fluid_interface",
        },
    },

    -- Tiempos (segundos)
    PERIPHERAL_TIMEOUT = 10,        -- esperando que aparezca un periferico tras calentar un acceso
    POLL_INTERVAL = 0.5,            -- sondeo mientras se vacia un buffer
    TRANSFER_STALL_TIMEOUT = 15,    -- sin mover nada a la cuenca durante este tiempo = fallo
    EXTRACT_INTERVAL = 2,           -- cada cuanto se extrae producto de la cuenca al buffer
    PRODUCTION_STALL_TIMEOUT = 120, -- sin aparecer producto nuevo durante este tiempo = fallo
}
