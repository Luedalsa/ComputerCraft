-- printer_config.lua
-- Constantes de la construccion de impresoras de perifericos (printer.lua). Sin logica.
-- Vive en common/; una turtle concreta puede sobreescribirlo con un printer_config.lua en
-- la carpeta de su label (update.lua da prioridad a ese archivo).

return {
    -- Item que se coloca por cada celda no aire del blueprint
    DEPLOYER = "create:deployer",

    -- Carpeta de blueprints en el repositorio (miau/nbt/): los .nbt se piden a GitHub en
    -- raw al imprimir y no se guardan en la turtle (update.lua no los descarga).
    BLUEPRINT_DIR = "miau/nbt",

    -- Desde que lado coloca la turtle cada deployer:
    --   "below": la turtle esta debajo de la celda y usa placeUp. Create orienta los
    --            bloques direccionales al contrario de hacia donde mira quien los coloca,
    --            asi que el deployer queda mirando HACIA ABAJO. Se construye de arriba
    --            hacia abajo y necesita una capa libre bajo la impresora (y = -1).
    --   "above": la turtle esta encima y usa placeDown (el deployer quedaria mirando hacia
    --            arriba con esa misma regla). Se construye de abajo hacia arriba.
    -- Comprobarlo en el juego con un solo deployer antes de imprimir algo grande.
    PLACE_FROM = "above",

    -- Pose inicial (y final) de la turtle en coordenadas de la estructura: posicion y eje
    -- hacia el que mira. Debe estar FUERA de la huella (x, z) de la estructura, porque la
    -- turtle sube y baja por esa columna. Por defecto: un bloque al oeste de la esquina
    -- (0, 0, 0), al nivel de la capa inferior, mirando hacia +x.
    START = { x = -1, y = 0, z = 0, heading = "-z" },

    -- Reintentos de cada movimiento bloqueado (p. ej. una entidad que pasa)
    MOVE_RETRIES = 5,
    MOVE_RETRY_DELAY = 0.5,

    -- Combustible extra exigido sobre la ruta estimada
    FUEL_MARGIN = 10,

    -- Checkpoint de la construccion en curso (sobrevive a reinicios)
    STATE_FILE = "printer_state",
}
