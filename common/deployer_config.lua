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

    -- Peripheralsets: minecart contraptions con un label. El label ES el nombre del item
    -- (ponselo con un yunque): todos los minecart contraption comparten id y solo cambia el
    -- nombre, asi que el label es lo que distingue un set de otro. Solo se puede tener UNO
    -- desplegado a la vez.
    --   [label]      = clave de la tabla, p. ej. "miau.peripheralset.stock_requester"
    --   description = texto para mensajes
    --   contraption = item del carro (minecart contraption) que lleva el set
    DEFAULT_SET = "miau.peripheralset.stock_requester",
    SETS = {
        ["miau.peripheralset.stock_requester"] = {
            description = "stock ticker + redstone requester",
            contraption = "create:minecart_contraption",
        },
        ["miau.peripheralset.compacting"] = {
            description = "basin + mechanical press + liquid burner",
            contraption = "create:minecart_contraption",
        },
    },

    -- Los estados guardados antes de los labels usaban el id corto ("stock_requester");
    -- deployer.lua les antepone este prefijo para reconocerlos al cargar el estado.
    LEGACY_LABEL_PREFIX = "miau.peripheralset.",
}
