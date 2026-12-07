-- config.lua
-- Constantes del storage cluster (servidor PITP). No contiene logica.
-- Las constantes compartidas con el protocolo (minecart, slot, tiempos, tipos de
-- periferico...) estan en common/pitp_config.lua.

return {
    -- Lado del inventory manager del que se importa el minecart al jugador. El cart tiene
    -- que estar en el contenedor de ese lado; el server no lo mueve: solo le pide al
    -- inventory manager que lo importe al slot 18 del inventario del jugador.
    CART_INPUT = "@right",

    -- Nombres fisicos opcionales para desambiguar si hay varios perifericos del mismo
    -- tipo conectados a la turtle (lado o nombre de red). nil = el primero que aparezca.
    IRON_VAULT_NAME = nil,
    PORTABLE_STORAGE_INTERFACE_NAME = nil,
    INVENTORY_MANAGER_NAME = nil,

    -- Tiempos (segundos)
    OUTPUT_TIMEOUT = 30,    -- esperando que el inventory manager importe el minecart al jugador
    CHECK_INTERVAL = 10,    -- espera tras un error inesperado del bucle

    -- Cola de solicitudes (inbox del servidor). Con la cola llena se rechaza de inmediato
    -- con "storage ocupado" (backpressure). La edad maxima de una solicitud esta en
    -- pitp_config.REQUEST_MAX_AGE (se compara al sacarla de la cola, asi que la espera
    -- en cola cuenta). Una cola larga solo sirve si QUEUE_MAX * ciclo cabe en ese margen.
    QUEUE_MAX = 4,
}
