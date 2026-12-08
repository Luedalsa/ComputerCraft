-- printer.lua
-- Construye una impresora de perifericos a partir de un blueprint (.nbt de estructura):
-- recorre la estructura y coloca un deployer mirando hacia abajo por cada celda no aire.
-- No le importa que bloque es cada celda, solo si esta ocupada o no.
--
-- Colocacion: con placeBlock() del weak automata core (via agent.actuator), que fija la
-- orientacion del bloque de forma explicita (config.PLACEMENT) en lugar de deducirla de
-- hacia donde mira la turtle. Asi todos los deployers quedan con el mismo `facing`.
--
-- Es un bucle de reconciliacion (como un controlador de Kubernetes): el blueprint es el
-- estado deseado, lo que la turtle observa con el sensor (bloque y su `facing`) es el
-- estado real, y en cada celda solo actua si difieren.
--
-- Recuperacion: tras cada celda se guarda un checkpoint durable (config.STATE_FILE) con
-- los pasos completados. Si la construccion se interrumpe, se lleva la turtle a START y
-- se relanza: retoma en el primer paso sin confirmar. Ese paso puede haberse hecho justo
-- antes de la caida (efecto aplicado, checkpoint sin escribir); la reconciliacion lo
-- detecta y lo salta, asi que reintentar es seguro (entrega at-least-once + operacion
-- idempotente = efecto exactly-once). Retomar desde START es seguro porque la ruta hasta
-- el siguiente paso solo pasa por capas que aun no se han construido.
--
-- Orden de construccion: la turtle trabaja un bloque por encima de cada celda, capa por
-- capa de abajo hacia arriba, asi nunca tiene que atravesar un deployer ya colocado.
-- Dentro de cada capa sigue un recorrido en serpentina (boustrophedon).
--
-- Uso:
--   local printer = require("printer")
--   local ok, report = printer.build("miau_packet_cart")
--   local bp = printer.load("miau_packet_cart"); local plan = printer.plan(bp)

local config = require("printer_config")
local agent = require("agent")
local blueprint = require("blueprint")
local odometry = require("odometry")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")

local M = {}

-- La turtle se coloca encima de la celda: el desplazamiento de placeBlock debe apuntar a
-- la celda de debajo (ver config.PLACEMENT)
local STAND_DY = -config.PLACEMENT.y
assert(STAND_DY >= 1 and config.PLACEMENT.x == 0 and config.PLACEMENT.z == 0,
    "printer_config.PLACEMENT debe apuntar a una celda debajo de la turtle (x = 0, z = 0, y < 0)")

local function log(fmt, ...)
    print(fmt:format(...))
end

--- Cede el turno al scheduler de CC (evita "Too long without yielding" en archivos grandes).
local function yieldNow()
    os.queueEvent("printer_yield")
    os.pullEvent("printer_yield")
end

-- ------------------------------------------------------------------ blueprints

--- Ruta del .nbt en el repositorio: un nombre suelto se busca en BLUEPRINT_DIR
-- ("miau_packet_cart" -> "miau/nbt/miau_packet_cart.nbt").
function M.resolve(name)
    if name:find("/", 1, true) or name:match("%.nbt$") then return name end
    return fs.combine(config.BLUEPRINT_DIR, name .. ".nbt")
end

--- Nombres de los blueprints disponibles en el repositorio (via GitHub raw).
-- @return table  lista ordenada
function M.list()
    return blueprint.list(config.BLUEPRINT_DIR)
end

--- Carga un blueprint por nombre o ruta.
function M.load(name)
    return blueprint.load(M.resolve(name), { onProgress = yieldNow })
end

-- ------------------------------------------------------------------ plan

local function insideFootprint(bp, p)
    return p.x >= 0 and p.x < bp.size.x and p.z >= 0 and p.z < bp.size.z
end

--- Movimientos estimados para hacer los pasos desde `fromIndex` saliendo de START y
-- volviendo a el (Manhattan; los giros no gastan combustible).
function M.routeMoves(plan, fromIndex)
    local start = config.START
    local moves, pos = 0, start
    for i = fromIndex, #plan.steps do
        local stand = plan.steps[i].stand
        moves = moves + odometry.distance(pos, stand)
        pos = stand
    end
    return moves + odometry.distance(pos, start)
end

--- Ordena las celdas en el recorrido de construccion y estima los movimientos.
-- @return table|nil, string|nil  { steps = { { cell, stand } }, moves = n }
function M.plan(bp)
    local start = config.START

    -- START debe estar fuera de la huella: es la columna por la que la turtle sube/baja
    if insideFootprint(bp, start) then
        return nil, ("START %s esta dentro de la huella de la estructura (%dx%d en x,z)")
            :format(odometry.format(start), bp.size.x, bp.size.z)
    end

    -- Agrupa las celdas por capa, de abajo hacia arriba
    local layers, ys = {}, {}
    for _, cell in ipairs(bp.cells) do
        if not layers[cell.y] then
            layers[cell.y] = {}
            ys[#ys + 1] = cell.y
        end
        table.insert(layers[cell.y], cell)
    end
    table.sort(ys)

    local steps = {}
    for layerIndex, y in ipairs(ys) do
        -- Serpentina: x alterna de sentido por capa, z alterna por fila
        local xDescending = layerIndex % 2 == 0
        local rows, xs = {}, {}
        for _, cell in ipairs(layers[y]) do
            if not rows[cell.x] then
                rows[cell.x] = {}
                xs[#xs + 1] = cell.x
            end
            table.insert(rows[cell.x], cell)
        end
        table.sort(xs, function(a, b)
            if xDescending then return a > b end
            return a < b
        end)
        for rowIndex, x in ipairs(xs) do
            local row = rows[x]
            local zDescending = rowIndex % 2 == 0
            table.sort(row, function(a, b)
                if zDescending then return a.z > b.z end
                return a.z < b.z
            end)
            for _, cell in ipairs(row) do
                steps[#steps + 1] = {
                    cell = cell,
                    stand = { x = cell.x, y = cell.y + STAND_DY, z = cell.z },
                }
            end
        end
    end

    local plan = { steps = steps }
    plan.moves = M.routeMoves(plan, 1)
    return plan
end

-- ------------------------------------------------------------------ checkpoint

-- { blueprint = nombre, total = n, completed = n }
local function loadCheckpoint()
    if not fs.exists(config.STATE_FILE) then return nil end
    local f = fs.open(config.STATE_FILE, "r")
    if not f then return nil end
    local data = textutils.unserialise(f.readAll())
    f.close()
    if type(data) == "table" and type(data.completed) == "number" then return data end
    return nil
end

local function saveCheckpoint(state)
    local f = assert(fs.open(config.STATE_FILE, "w"))
    f.write(textutils.serialise(state))
    f.close()
end

--- Construccion en curso segun el checkpoint, o nil.
-- @return table|nil  { blueprint, total, completed }
function M.checkpoint()
    return loadCheckpoint()
end

--- Olvida el checkpoint (la siguiente construccion empieza desde el primer paso).
function M.forget()
    if fs.exists(config.STATE_FILE) then fs.delete(config.STATE_FILE) end
end

-- ------------------------------------------------------------------ reconciliacion

--- Estado observado de la celda de debajo: "empty", "ok" (deployer con el facing
-- correcto) o "wrong" con una descripcion de lo que hay.
local function observeCell()
    local block = agent.sensor.downBlock()
    if not block then return "empty" end
    if block.name == config.DEPLOYER and block.state.facing == config.DEPLOYER_FACING then
        return "ok"
    end
    local facing = block.state.facing
    return "wrong", facing and ("%s (facing=%s)"):format(block.name, tostring(facing)) or block.name
end

--- placeBlock con reintentos para fallos transitorios (cooldown del automata).
local function placeDeployer()
    local lastErr
    for attempt = 1, config.PLACE_RETRIES do
        local ok, err = agent.actuator.placeBlockFromInventory(config.AUTOMATA, config.DEPLOYER, config.PLACEMENT)
        if ok then return true end
        lastErr = err
        if config.FATAL_PLACE_ERRORS[err] then break end
        -- Puede haberse colocado aunque la llamada informe error: el sensor decide
        if observeCell() ~= "empty" then return true end
        if attempt < config.PLACE_RETRIES then sleep(config.PLACE_RETRY_DELAY) end
    end
    return false, lastErr
end

--- Lleva una celda al estado deseado (un deployer mirando hacia DEPLOYER_FACING).
-- @return string|nil, string|nil  "placed" | "skipped", o nil y el error
local function reconcileCell()
    local observed, what = observeCell()
    if observed == "ok" then return "skipped" end
    if observed == "wrong" then return nil, "la celda esta ocupada por " .. what end

    local ok, err = placeDeployer()
    if not ok then return nil, "placeBlock: " .. tostring(err) end

    -- El ack lo da el estado observado, no el resultado de la llamada
    observed, what = observeCell()
    if observed ~= "ok" then
        return nil, ("tras colocar, la celda tiene %s (se esperaba %s con facing=%s)")
            :format(tostring(what), config.DEPLOYER, config.DEPLOYER_FACING)
    end
    return "placed"
end

-- ------------------------------------------------------------------ API

--- Construye la impresora del blueprint `name`. La turtle debe estar en config.START.
-- Si hay un checkpoint del mismo blueprint, retoma desde el primer paso sin confirmar.
-- @return boolean, table|string  true y { placed, skipped, moves }, o false y el error
function M.build(name)
    local loaded, bp = pcall(M.load, name)
    if not loaded then return false, tostring(bp) end
    if #bp.cells == 0 then return false, "el blueprint no tiene bloques" end

    local plan, perr = M.plan(bp)
    if not plan then return false, perr end

    -- Retoma una construccion interrumpida del mismo blueprint
    local state = loadCheckpoint()
    if state and state.blueprint ~= bp.name then
        return false, ("hay una construccion de %s sin terminar (%d/%d): terminala o usa 'printerctl forget'")
            :format(tostring(state.blueprint), state.completed, state.total or 0)
    end
    if state and state.total ~= #plan.steps then
        return false, "el blueprint cambio desde el checkpoint: usa 'printerctl forget' y revisa lo construido"
    end
    state = state or { blueprint = bp.name, total = #plan.steps, completed = 0 }
    local first = state.completed + 1
    local remaining = #plan.steps - state.completed

    -- Control de admision: se comprueba todo antes de mover nada
    if not agent.peripherals.isReachable(config.AUTOMATA) then
        return false, "falta el weak automata core (tipos: " .. table.concat(config.AUTOMATA, ", ") .. ")"
    end
    if not agent.peripherals.isReachable(config.COMPASS) then
        return false, "falta el " .. config.COMPASS .. " equipado (placeBlock lo exige)"
    end
    local have = agent.inventory.countOf(config.DEPLOYER)
    if have < remaining then
        return false, ("faltan deployers: hay %d, se necesitan %d"):format(have, remaining)
    end
    local routeMoves = M.routeMoves(plan, first)
    local fuelNeeded = routeMoves + config.FUEL_MARGIN
    local fuel = agent.sensor.fuelLevel()
    if fuel < fuelNeeded then
        return false, ("combustible insuficiente: hay %d, se necesitan %d"):format(fuel, fuelNeeded)
    end

    if first > 1 then
        log("Retomando %s en el paso %d/%d", bp.name, first, #plan.steps)
    end
    log("Imprimiendo %s: %d deployers (facing=%s), ~%d movimientos",
        bp.name, remaining, config.DEPLOYER_FACING, routeMoves)
    saveCheckpoint(state)

    local nav = odometry.new(config.START, {
        retries = config.MOVE_RETRIES,
        retryDelay = config.MOVE_RETRY_DELAY,
    })
    local report = { placed = 0, skipped = 0 }

    local function abort(err)
        return false, ("%s\nLa turtle quedo en %s. Llevala a START %s y relanza: retoma donde se quedo.")
            :format(err, odometry.format(nav:pose()), odometry.format(config.START))
    end

    for i = first, #plan.steps do
        local s = plan.steps[i]
        -- Primero vertical y luego horizontal: la turtle siempre avanza por capas vacias
        local moved, merr = nav:moveTo(s.stand, "yxz")
        if not moved then return abort(merr) end

        local result, rerr = reconcileCell()
        if not result then
            return abort(("celda %s: %s"):format(odometry.format(s.cell), rerr))
        end
        state.completed = i
        saveCheckpoint(state)
        report[result] = report[result] + 1
        log("[%d/%d] %s %s", i, #plan.steps, odometry.format(s.cell),
            result == "placed" and "deployer colocado" or "ya estaba")
    end

    -- Regreso: horizontal a la altura de salida (encima de lo construido) y luego
    -- vertical por la columna de START
    local back, berr = nav:moveTo(config.START, "xzy")
    if not back then return abort(berr) end
    local turned, terr = nav:turnTo(config.START.heading)
    if not turned then return abort(terr) end

    M.forget()
    report.moves = nav.moves
    return true, report
end

return M
