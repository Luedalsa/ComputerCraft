-- deployer_config.lua
-- Constantes de la rutina de despliegue de perifericos (deployer.lua). No contiene logica.
-- Vive en common/, asi que lo reciben todas las computadoras. El nombre lleva prefijo
-- para no chocar con el config.lua de otras carpetas (p. ej. miau/stock_manager/config.lua).
-- Una turtle concreta puede cambiar su catalogo de sets poniendo un deployer_config.lua
-- propio en la carpeta de su label: update.lua da prioridad a ese archivo.

return {
    -- Items que usa la rutina (se buscan por nombre en el inventario de la turtle)
    RAIL = "minecraft:rail",
    CART_ASSEMBLER = "create:cart_assembler",
    PICKAXE = "minecraft:diamond_pickaxe",
    WRENCH = "create:wrench", -- no se equipa: se usa con agent.actuator.placeFromInventory()

    -- Lado donde se equipa el pico ("left" | "right").
    -- Lo que hubiera equipado en ese lado pasa al inventario y no se vuelve a equipar.
    PICKAXE_SIDE = "right",

    -- Lado de la turtle por donde sale la senal de redstone hacia el cart assembler
    REDSTONE_SIDE = "front",

    -- Segundos de espera tras cambiar la senal, para que Create ensamble/desensamble el carro
    SETTLE_DELAY = 1.5,

    -- Archivo donde se guarda que set esta desplegado (sobrevive a reinicios)
    STATE_FILE = "deployer_state",

    -- Sets de perifericos. Solo se puede tener UNO desplegado a la vez.
    --   label        = texto para mensajes
    --   contraption  = item del carro (minecart contraption) que lleva el set
    --   display_name = (opcional) nombre del item, para distinguir varios sets: todos
    --                  los minecart contraption comparten id y solo cambia el nombre
    DEFAULT_SET = "stock_requester",
    SETS = {
        stock_requester = {
            label = "stock ticker + redstone requester",
            contraption = "create:minecart_contraption",
        },
    },
}
