-- config.lua
-- Constantes del storage cluster (servidor PITP). No contiene logica.
-- Las constantes compartidas con el protocolo (minecart, slot, tiempos, tipos de
-- periferico...) estan en common/pitp_config.lua.

return {
    -- Lado de la turtle donde se suelta el minecart packet ya recogido. Ese contenedor
    -- es el que el inventory manager importa: debe estar en su lado CART_INPUT (@right).
    -- La turtle no puede meter items en el inventario del jugador por si misma; el
    -- inventory manager es quien importa el cart desde ese contenedor al slot 18.
    -- Valores: "front", "back", "left", "right", "up", "down".
    CART_OUTPUT = "down",

    -- Lado del inventory manager del que se importa el minecart al jugador. La turtle deja
    -- el cart en el contenedor de ese lado (CART_OUTPUT) y despues llama a importItem.
    CART_INPUT = "@right",

    -- Nombres fisicos opcionales para desambiguar si hay varios perifericos del mismo
    -- tipo conectados a la turtle (lado o nombre de red). nil = el primero que aparezca.
    IRON_VAULT_NAME = nil,
    PORTABLE_STORAGE_INTERFACE_NAME = nil,
    INVENTORY_MANAGER_NAME = nil,

    -- Tiempos (segundos)
    OUTPUT_TIMEOUT = 30,    -- esperando que el contenedor de salida acepte el minecart
    CHECK_INTERVAL = 10,    -- espera tras un error inesperado del bucle

    -- Cola de solicitudes (inbox del servidor). Con la cola llena se rechaza de inmediato
    -- con "storage ocupado" (backpressure). La edad maxima de una solicitud esta en
    -- pitp_config.REQUEST_MAX_AGE (se compara al sacarla de la cola, asi que la espera
    -- en cola cuenta). Una cola larga solo sirve si QUEUE_MAX * ciclo cabe en ese margen.
    QUEUE_MAX = 4,
}
