-- config.lua
-- Constantes del storage cluster. No contiene logica.
-- Las constantes compartidas con el protocolo (minecart, slot, tiempos, tipos de
-- periferico...) estan en common/pitp_config.lua.

return {
    -- employerType de las sub-tareas que este cluster subasta al ceder una orden a otro
    EMPLOYER_TYPE = "storage_cluster",

    -- Nombres fisicos opcionales para desambiguar si hay varios perifericos del mismo
    -- tipo conectados a la turtle (lado o nombre de red). nil = el primero que aparezca.
    IRON_VAULT_NAME = nil,
    FLUID_TANK_NAME = nil,
    PORTABLE_STORAGE_INTERFACE_NAME = nil,
    PORTABLE_FLUID_INTERFACE_NAME = nil,

    -- Cesion de ownership: maximo de clusters por los que puede pasar una orden y plazo
    -- para encontrar al siguiente mientras todos esten ocupados (segundos).
    MAX_HOPS = 8,
    HANDOFF_TIMEOUT = 300,
}
