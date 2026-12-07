-- pitp_config.lua
-- Constantes del protocolo PITP (Player Inventory Transfer Protocol). No contiene logica.
-- Vive en common/: lo usan las turtles (pitp.lua) y el inventory manager
-- (miau/inventory_manager/barrel_unloader.lua), que deben coincidir en el slot.
--
-- Resumen del protocolo (el jugador ligado a la memory card es el "bus"):
--   pedir:   la turtle pide items con una direccion aleatoria -> el paquete llega al barril
--            del inventory manager fijo -> barrel_unloader lo pone en PACKAGE_SLOT del jugador
--            -> la turtle ve su direccion en ese slot y lo pasa al hopper de su inventory
--            manager -> packager -> inventario de la turtle.
--   guardar: la turtle suelta los items en el inventario que tiene debajo.

return {
    -- Peripheralset (label, clave de deployer_config.SETS) que necesita el protocolo.
    -- Es un minecart contraption con ese nombre de item.
    SET_LABEL = "miau.peripheralset.stock_requester",

    -- Slot del inventario del jugador donde se deja el paquete.
    -- Es la numeracion de Advanced Peripherals 0.8 (claves de list() / toSlot / fromSlot),
    -- que empieza en 1. Si dudas de la numeracion, usa `pitpctl inspect` con un paquete puesto.
    PACKAGE_SLOT = 18,

    -- Direccion aleatoria de cada pedido (se compara sin distinguir mayusculas)
    ADDRESS_LENGTH = 10,
    ADDRESS_CHARS = "abcdefghijklmnopqrstuvwxyz0123456789",

    -- Un item es un paquete si su nombre contiene este texto (create:cardboard_package_10x12, ...)
    PACKAGE_NAME_MATCH = "package",

    -- Filtros con los que el inventory manager fijo busca paquetes en el barril (se prueban en
    -- orden). Cuando compruebes cual funciona en tu version, deja solo ese para no gastar llamadas.
    PACKAGE_FILTERS = {
        { tag = "create:packages" },
        { name = "create:cardboard_package_10x12" },
        { name = "create:cardboard_package_10x8" },
        { name = "create:cardboard_package_12x10" },
        { name = "create:cardboard_package_12x12" },
    },

    -- Direccion (respecto al inventory manager de la turtle) del hopper al que se pasa el paquete
    HOPPER_DIRECTION = "@back",

    -- Perifericos del set. Se descubren con peripheral.find (tipo EXACTO, via el agente);
    -- cada entrada es una lista de tipos candidatos que se prueban en orden, porque el nombre
    -- del tipo cambia segun la version del mod. Si el tuyo no esta, anadelo: `peripherals`
    -- (programa de CC) muestra el tipo de cada periferico conectado.
    PERIPHERAL_TYPES = {
        requester = { "Create_RedstoneRequester", "redstone_requester" },
        ticker = { "Create_StockTicker", "stock_ticker" },
        manager = { "inventory_manager" },
    },
    REQUESTER_CONFIGURATION = "strict", -- como devices.lua del stock manager (nil para no tocarlo)

    -- Un paquete lleva como maximo tantos stacks como slots tiene el redstone requester
    MAX_STACKS_PER_PACKAGE = 9,
    DEFAULT_STACK_SIZE = 64, -- si el stock ticker no informa el maxCount del item
    CHECK_STOCK = true,      -- rechaza el pedido si el stock ticker indica que no hay suficiente

    -- Tiempos (segundos)
    POLL_INTERVAL = 0.5,
    PERIPHERAL_TIMEOUT = 10, -- esperando que los perifericos aparezcan tras desplegar el set
    PACKAGE_TIMEOUT = 120,   -- esperando el paquete en el slot del jugador
    HOPPER_TIMEOUT = 30,     -- esperando espacio en el hopper
    DELIVERY_TIMEOUT = 60,   -- esperando los items en la turtle tras pasar el paquete al hopper
}
