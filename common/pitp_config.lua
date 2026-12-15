-- pitp_config.lua
-- Constantes del protocolo PITP (Player Inventory Transfer Protocol). No contiene logica.
-- Vive en common/: lo usan la turtle solicitante (pitp.lua), el inventario del jugador
-- (miau/inventory_manager/cart_unloader.lua) y el servidor de almacenamiento
-- (miau/storage_cluster/cluster.lua), que deben coincidir en nombres y slot.
--
-- Resumen del protocolo (el transporte fisico es un minecart packet; la coordinacion son
-- tareas de contract_net, ver contract_net.lua y task.lua):
--   pedir   (capability "retrieve"): la turtle subasta un pedido; el storage cluster que
--           mejor lo cubra llena un minecart y, si no lo completa, cede la tarea a otro
--           cluster pasandole el cart por el slot del jugador. El ultimo cluster deja el
--           cart en el slot y devuelve su hash NBT como pre-final; la turtle lo recoge del
--           slot, lo coloca y confirma el final.
--   guardar (capability "store"): la turtle subasta el guardado del contenido de un cart;
--           al confirmar el inicio deja el cart en el slot y manda su hash NBT. El cluster
--           lo guarda y, si no le cabe todo, cede el resto a otro cluster.
--
--   El slot del jugador es un buzon de capacidad 1: quien envia reintenta mientras este
--   ocupado y el destinatario lo libera al recoger el cart. Si nadie lo recoge solo hay
--   alarma (aviso por pantalla); no se rescata solo.

return {
    -- Slot del inventario del jugador donde el inventory manager deja el minecart.
    -- Es la numeracion de Advanced Peripherals 0.8 (claves de list() / toSlot / fromSlot),
    -- que empieza en 1. Si dudas de la numeracion, usa `pitpctl inspect` con un cart puesto.
    PACKET_SLOT = 36,

    -- El "paquete" ahora es un minecart con nombre visible (display name) concreto.
    -- El nombre de registro puede variar (minecart normal, minecart contraption de
    -- Create...), asi que la identidad real es el display name; los nombres de registro
    -- solo se usan como respaldo y para los filtros de inventario, que solo aceptan
    -- `name`. Si tu modpack usa otro, anadelo a CART_ITEMS.
    -- OJO: Advanced Peripherals devuelve el nombre personalizado entre corchetes
    -- ("[miau.packet.minecart]"); pitp_protocol.isPacket los quita antes de comparar.
    CART_DISPLAY_NAME = "miau.packet.minecart",
    CART_ITEMS = {
        "minecraft:minecart",
        "create:minecart_contraption",
        "create:chest_minecart_contraption",
    },

    -- Materiales que la turtle necesita para colocar/recoger un minecart packet
    RAIL = "minecraft:rail",
    PORTABLE_STORAGE_INTERFACE = "create:portable_storage_interface",
    PORTABLE_FLUID_INTERFACE = "create:portable_fluid_interface",
    WRENCH = "create:wrench",                 -- no se equipa: se usa con place()
    PICKAXE = "minecraft:diamond_pickaxe",    -- se equipa para digUp()
    PICKAXE_SIDE = "right",                   -- "left" | "right"

    -- Direccion (respecto al inventory manager) del contenedor al que la turtle
    -- solicitante saca el minecart del slot del jugador. La turtle no usa ningun
    -- periferico ni succiona: solo espera a que el minecart llegue a su inventario.
    CART_DIRECTION = "@back",

    -- Perifericos. Se descubren con agent.peripherals.discover (peripheral.find por tipo);
    -- cada entrada es una lista de tipos candidatos que se prueban en orden.
    PERIPHERAL_TYPES = {
        modem = { "modem" },
        manager = { "inventory_manager" },
        iron_vault = { "create_iron_vaults:iron_vault", "iron_vault" },
        fluid_tank = { "create:fluid_tank", "fluid_tank" },
        portable_storage_interface = {
            "create_portable_storage_interface",
            "create:portable_storage_interface",
            "portable_storage_interface",
        },
        portable_fluid_interface = {
            "create_portable_fluid_interface",
            "create:portable_fluid_interface",
            "portable_fluid_interface",
        },
    },

    -- Tiempos (segundos)
    POLL_INTERVAL = 0.5,
    SETTLE_DELAY = 1.5,           -- espera a que Create asiente contraption/PSI
    PERIPHERAL_TIMEOUT = 10,      -- esperando que aparezca un periferico
    PACKET_TIMEOUT = 120,         -- esperando el minecart en el slot del jugador
    CART_TRANSFER_TIMEOUT = 90,   -- esperando que el minecart llegue a la turtle
    TRANSFER_STALL_TIMEOUT = 15,  -- sin mover nada hacia el PSI durante este tiempo = fallo
    SLOT_WAIT_TIMEOUT = 300,      -- esperando que el slot del jugador quede libre para enviar un cart
    SLOT_WAIT_WARNING = 30,       -- avisa si el slot sigue ocupado tras este tiempo
    TASK_TIMEOUT = 300,           -- plazo de las subastas retrieve/store mientras ningun cluster oferte
}
