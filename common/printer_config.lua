-- printer_config.lua
-- Constantes de la construccion de impresoras de perifericos (printer.lua). Sin logica.
-- Vive en common/; una turtle concreta puede sobreescribirlo con un printer_config.lua en
-- la carpeta de su label (update.lua da prioridad a ese archivo).

return {
    -- Item que se coloca por cada celda no aire del blueprint
    DEPLOYER = "create:deployer",

    -- Orientacion que deben tener TODOS los deployers (propiedad `facing` del bloque).
    -- Se comprueba despues de colocar cada uno.
    DEPLOYER_FACING = "down",

    -- Opciones de placeBlock() del automata core. La turtle esta encima de la celda, asi
    -- que el deployer va un bloque abajo (y = -1, ejes del mundo).
    -- Por que anchor = "up": placeBlock hace que el contexto de colocacion reporte `anchor`
    -- como la direccion de la mirada, y el deployer de Create (DirectionalAxisKineticBlock)
    -- toma facing = mirada opuesta. Sin jugador en el contexto no hay "sneak" que lo
    -- invierta, asi que anchor "up" da siempre facing "down", sin importar el rumbo de la
    -- turtle ni los bloques vecinos.
    PLACEMENT = { x = 0, y = -1, z = 0, anchor = "up" },

    -- Endpoints necesarios (Advanced Peripherals): el automata core que coloca y el
    -- compass, que placeBlock exige equipado en el otro lado de la turtle.
    AUTOMATA = { "weak_automata" },
    COMPASS = "compass",

    -- Reintentos de placeBlock cuando falla por algo transitorio (p. ej. el cooldown de la
    -- operacion). Los errores permanentes (FATAL_PLACE_ERRORS) no se reintentan.
    PLACE_RETRIES = 5,
    PLACE_RETRY_DELAY = 1,
    FATAL_PLACE_ERRORS = {
        COMPASS_NOT_EQUIPPED = true,
        OUT_OF_RANGE = true,
        NOT_BLOCK = true,
        EMPTY_SLOT = true,
        EVENT_CANCELED = true,
    },

    -- Carpeta de blueprints en el repositorio (miau/nbt/): los .nbt se piden a GitHub en
    -- raw al imprimir y no se guardan en la turtle (update.lua no los descarga).
    BLUEPRINT_DIR = "miau/nbt",

    -- Pose inicial (y final) de la turtle en coordenadas de la estructura: posicion y eje
    -- hacia el que mira. Debe estar FUERA de la huella (x, z) de la estructura, porque la
    -- turtle sube y baja por esa columna. Por defecto: un bloque al oeste de la esquina
    -- (0, 0, 0), al nivel de la capa inferior, mirando hacia -z.
    START = { x = -1, y = 0, z = 0, heading = "-z" },

    -- Reintentos de cada movimiento bloqueado (p. ej. una entidad que pasa)
    MOVE_RETRIES = 5,
    MOVE_RETRY_DELAY = 0.5,

    -- Combustible extra exigido sobre la ruta estimada. placeBlock tambien puede gastar
    -- combustible segun la configuracion del automata, por eso el margen es generoso.
    FUEL_MARGIN = 20,

    -- Checkpoint de la construccion en curso (sobrevive a reinicios)
    STATE_FILE = "printer_state",
}
