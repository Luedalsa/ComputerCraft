-- printer.lua
-- Construye una impresora de perifericos a partir de un blueprint (.nbt de estructura):
-- recorre la estructura y coloca un deployer por cada celda no aire. No le importa que
-- bloque es cada celda, solo si esta ocupada o no.
--
-- Es un bucle de reconciliacion (como un controlador de Kubernetes): el blueprint es el
-- estado deseado, lo que la turtle observa con el sensor es el estado real, y en cada
-- celda solo actua si difieren.
--
-- Recuperacion: tras cada celda se guarda un checkpoint durable (config.STATE_FILE) con
-- los pasos completados. Si la construccion se interrumpe, se lleva la turtle a START y
-- se relanza: retoma en el primer paso sin confirmar. Ese paso puede haberse hecho justo
-- antes de la caida (efecto aplicado, checkpoint sin escribir); la reconciliacion lo
-- detecta y lo salta, asi que reintentar es seguro (entrega at-least-once + operacion
-- idempotente = efecto exactly-once). Retomar desde START es seguro porque la ruta hasta
-- el siguiente paso solo pasa por capas que aun no se han construido.
--
-- Orden de construccion (ver printer_config.PLACE_FROM): la turtle trabaja desde el lado
-- donde todavia no hay nada construido, capa por capa, alejandose de lo ya colocado, asi
-- nunca tiene que atravesar un deployer. Dentro de cada capa sigue un recorrido en
-- serpentina (boustrophedon) para no ir y volver en vacio.
--
-- Uso:
--   local printer = require("printer")
--   local ok, report = printer.build("miau_packet_cart")
--   local bp = printer.load("miau_packet_cart"); local plan = printer.plan(bp)

local config = require("printer_config")
local agent = require("agent")
local blueprint = require("blueprint")
local odometry = require("odometry")

local M = {}

-- Modo de colocacion -> desplazamiento vertical de la turtle respecto a la celda, orden de
-- las capas y lado por el que actua
local PLACE_MODES = {
    below = { dy = -1, ascending = false, side = "up" },
    above = { dy = 1, ascending = true, side = "down" },
}

local function log(fmt, ...)
    print(fmt:format(...))
end

local function placeMode()
    local mode = PLACE_MODES[config.PLACE_FROM]
    if not mode then
        error("PLACE_FROM debe ser 'below' o 'above' (recibido: " .. tostring(config.PLACE_FROM) .. ")", 0)
    end
    return mode
end

--- Cede el turno al scheduler de CC (evita "Too long without yielding" en archivos grandes).
local function yieldNow()
    os.queueEvent("printer_yield")
    os.pullEvent("printer_yield")
end

-- ------------------------------------------------------------------ blueprints

--- Ruta del .nbt: un nombre suelto se busca en BLUEPRINT_DIR ("x" -> "nbt/x.nbt").
function M.resolve(name)
    if name:find("/", 1, true) or name:match("%.nbt$") then return name end
    return fs.combine(config.BLUEPRINT_DIR, name .. ".nbt")
end

--- Nombres de los blueprints disponibles localmente.
-- @return table  lista ordenada
function M.list()
    local names = {}
    if fs.isDir(config.BLUEPRINT_DIR) then
        for _, file in ipairs(fs.list(config.BLUEPRINT_DIR)) do
            local base = file:match("^(.*)%.nbt$")
            if base then names[#names + 1] = base end
        end
    end
    table.sort(names)
    return names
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
    local mode = placeMode()
    local start = config.START

    -- START debe estar fuera de la huella: es la columna por la que la turtle sube/baja
    if insideFootprint(bp, start) then
        return nil, ("START %s esta dentro de la huella de la estructura (%dx%d en x,z)")
            :format(odometry.format(start), bp.size.x, bp.size.z)
    end

    -- Agrupa las celdas por capa
    local layers, ys = {}, {}
    for _, cell in ipairs(bp.cells) do
        if not layers[cell.y] then
            layers[cell.y] = {}
            ys[#ys + 1] = cell.y
        end
        table.insert(layers[cell.y], cell)
    end
    table.sort(ys, function(a, b)
        if mode.ascending then return a < b end
        return a > b
    end)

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
                    stand = { x = cell.x, y = cell.y + mode.dy, z = cell.z },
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

local function observeCell(mode)
    if mode.side == "up" then return agent.sensor.upBlockName() end
    return agent.sensor.downBlockName()
end

local function placeDeployer(mode)
    if mode.side == "up" then return agent.actuator.placeUpFromInventory(config.DEPLOYER) end
    return agent.actuator.placeDownFromInventory(config.DEPLOYER)
end

--- Lleva una celda al estado deseado (un deployer).
-- @return string|nil, string|nil  "placed" | "skipped", o nil y el error
local function reconcileCell(mode)
    local observed = observeCell(mode)
    if observed == config.DEPLOYER then return "skipped" end
    if observed ~= nil then return nil, "la celda esta ocupada por " .. observed end

    local ok, err = placeDeployer(mode)
    if not ok then return nil, "no se pudo colocar el deployer: " .. tostring(err) end

    -- El ack lo da el estado observado, no el resultado de la llamada
    observed = observeCell(mode)
    if observed ~= config.DEPLOYER then
        return nil, "tras colocar, la celda tiene " .. tostring(observed)
    end
    return "placed"
end

-- ------------------------------------------------------------------ API

--- Construye la impresora del blueprint `name`. La turtle debe estar en config.START.
-- Si hay un checkpoint del mismo blueprint, retoma desde el primer paso sin confirmar.
-- @return boolean, table|string  true y { placed, skipped, moves }, o false y el error
function M.build(name)
    local mode = placeMode()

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
    log("Imprimiendo %s: %d deployers, ~%d movimientos (desde %s)",
        bp.name, remaining, routeMoves, config.PLACE_FROM)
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

        local result, rerr = reconcileCell(mode)
        if not result then
            return abort(("celda %s: %s"):format(odometry.format(s.cell), rerr))
        end
        state.completed = i
        saveCheckpoint(state)
        report[result] = report[result] + 1
        log("[%d/%d] %s %s", i, #plan.steps, odometry.format(s.cell),
            result == "placed" and "deployer colocado" or "ya estaba")
    end

    -- Regreso: horizontal a la altura de salida (fuera de lo construido) y luego vertical
    -- por la columna de START
    local back, berr = nav:moveTo(config.START, "xzy")
    if not back then return abort(berr) end
    local turned, terr = nav:turnTo(config.START.heading)
    if not turned then return abort(terr) end

    M.forget()
    report.moves = nav.moves
    return true, report
end

return M
