-- pitp_config.lua
-- Constantes del protocolo PITP (Player Inventory Transfer Protocol). No contiene logica.
-- Vive en common/: lo usan la turtle solicitante (pitp.lua), el inventario del jugador
-- (miau/inventory_manager/cart_unloader.lua) y el servidor de almacenamiento
-- (miau/storage_cluster/server.lua), que deben coincidir en nombres, slot y protocolo.
--
-- Resumen del protocolo (el transporte fisico es un minecart packet, no un paquete de Create):
--   pedir:   una computadora envia por rednet una lista de items/fluidos/energia.
--            El storage coloca el minecart, transfiere lo pedido desde el iron vault al
--            portable storage interface, recoge el minecart y contesta con su hash NBT.
--            El inventory manager mueve el minecart desde su lado derecho al slot 18
--            del jugador; la computadora solicitante comprueba el hash NBT, exporta el
--            minecart al hopper, lo succiona a su inventario y lo coloca con la rutina
--            de pitp_cart.lua.
--   guardar: la turtle suelta los items en el inventario que tiene debajo.

-- Presupuesto de tiempo de una solicitud (segundos). El solicitante espera la respuesta
-- REQUEST_TIMEOUT desde que envia; el storage solo acepta una solicitud si, sumando lo que
-- ya lleva de edad (cola incluida) y SERVICE_TIME_MAX, la respuesta llegara antes de que el
-- solicitante se rinda. Si no, el cart quedaria huerfano en el slot del jugador.
local REQUEST_TIMEOUT = 300
local SERVICE_TIME_MAX = 90 -- peor caso de un ciclo: PSI 10 + transferencia 15+ + salida 30 + margen

return {
    -- Rednet: todas las solicitudes/respuestas viajan por este protocolo.
    PROTOCOL = "miau.pitp",
    -- Nombre con el que el storage se anuncia en rednet (rednet.host). Si es nil, el
    -- solicitante difunde la peticion y el storage responde al remitente.
    STORAGE_HOSTNAME = "miau.storage_cluster",

    -- Slot del inventario del jugador donde el inventory manager deja el minecart.
    -- Es la numeracion de Advanced Peripherals 0.8 (claves de list() / toSlot / fromSlot),
    -- que empieza en 1. Si dudas de la numeracion, usa `pitpctl inspect` con un cart puesto.
    PACKET_SLOT = 18,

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
    WRENCH = "create:wrench",                 -- no se equipa: se usa con place()
    PICKAXE = "minecraft:diamond_pickaxe",    -- se equipa para digUp()
    PICKAXE_SIDE = "right",                   -- "left" | "right"

    -- Direccion (respecto al inventory manager) del contenedor al que la turtle
    -- solicitante saca el minecart del slot del jugador. Debe ser un hopper pegado a la
    -- turtle: un hopper no puede insertar items en el inventario de una turtle, asi que
    -- despues de exportarlo la turtle lo succiona del periferico hopper (su lado se
    -- detecta con el nombre del periferico). Ver PERIPHERAL_TYPES.hopper.
    HOPPER_DIRECTION = "@back",

    -- Perifericos. Se descubren con agent.peripherals.discover (peripheral.find por tipo);
    -- cada entrada es una lista de tipos candidatos que se prueban en orden.
    PERIPHERAL_TYPES = {
        modem = { "modem" },
        manager = { "inventory_manager" },
        iron_vault = { "create_iron_vaults:iron_vault", "iron_vault" },
        portable_storage_interface = {
            "create_portable_storage_interface",
            "create:portable_storage_interface",
            "portable_storage_interface",
        },
        -- Contenedor donde el inventory manager deja el minecart (HOPPER_DIRECTION).
        -- CC:T expone los hoppers como periferico "minecraft:hopper".
        hopper = { "minecraft:hopper" },
    },

    -- Tiempos (segundos)
    POLL_INTERVAL = 0.5,
    SETTLE_DELAY = 1.5,           -- espera a que Create asiente contraption/PSI
    PERIPHERAL_TIMEOUT = 10,      -- esperando que aparezca un periferico
    REQUEST_TIMEOUT = REQUEST_TIMEOUT,   -- esperando la respuesta del storage por rednet
    SERVICE_TIME_MAX = SERVICE_TIME_MAX, -- duracion maxima esperada de atender una solicitud
    REQUEST_MAX_AGE = REQUEST_TIMEOUT - SERVICE_TIME_MAX, -- el storage rechaza solicitudes mas viejas
    PACKET_TIMEOUT = 120,         -- esperando el minecart en el slot del jugador
    CART_TRANSFER_TIMEOUT = 90,   -- esperando que el minecart llegue a la turtle
    TRANSFER_STALL_TIMEOUT = 15,  -- sin mover nada hacia el PSI durante este tiempo = fallo
}
