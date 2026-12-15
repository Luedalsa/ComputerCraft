-- contract_net.lua
-- Contract Net Protocol sobre rednet: asignacion de tareas por subasta, con confirmacion
-- de inicio, resultado en dos fases (pre-final / final) y cesion de ownership.
--
--   employer                                       worker (contractor)
--     cfp (broadcast)  ------------------------>   evalua la tarea
--                      <------------------------   propose { cost }
--     accept al mejor / reject al resto -------->
--                      <------------------------   ack                      CLAIMED
--     [hooks.onStart] start { payload } -------->                            STARTED
--                      <------------------------   heartbeat (renueva el lease)
--                      <------------------------   prefinal { payload }      PREFINAL
--     [hooks.verify]   final { ok, error } ----->                            DONE
--
--   Si algo falla en el worker: result { ok = false, error } en lugar de prefinal.
--
--   Cesion de ownership (el worker A no puede terminar y otro B si):
--     A subasta una sub-tarea (reportTo = el employer original); al ganar B, A prepara lo
--     fisico (hooks.onStart), avisa al employer original con `transfer { from, to }` y
--     manda `start` a B. A queda libre; B responde al employer original (heartbeat,
--     prefinal) y A no vuelve a intervenir. Ver M.handoff.
--
-- Un worker negocia y ejecuta UNA tarea a la vez, asi que nunca se compromete dos veces.
-- El modem debe estar abierto antes de llamar a dispatch o serve.

local Task = require("task")

local M = {}

M.PROTOCOL = "miau.contract_net"

--- Error de dispatch cuando ningun worker oferto (todos ocupados o sin capacidad).
M.NO_BIDS = "ningun worker hizo una oferta"

--- Valor que devuelve execute() cuando cedio el ownership de la tarea a otro worker.
M.HANDOFF = "handoff"

local BID_WINDOW = 2           -- segundos que el employer acepta ofertas
local ACK_TIMEOUT = 3          -- segundos para que el ganador confirme
local MAX_HEARTBEAT = 5        -- segundos maximos entre heartbeats
local START_TIMEOUT = 600      -- segundos que el worker espera el `start` (el hook del employer puede tardar)
local FINAL_TIMEOUT = 600      -- segundos que el worker espera el `final` tras el prefinal
local RETRY_TIMEOUT = 300      -- plazo por defecto de dispatchRetrying
local RETRY_INTERVAL = 3       -- segundos entre subastas de dispatchRetrying

local function now()
    return os.epoch("utc") / 1000
end

local function send(target, kind, taskId, fields)
    local message = fields or {}
    message.type, message.taskId = kind, taskId
    rednet.send(target, message, M.PROTOCOL)
end

--- Espera un mensaje de la tarea indicada que cumpla `matches`; descarta los demas.
-- @return number|nil, table|nil  emisor y mensaje, o nil si vence el plazo
local function await(taskId, timeout, matches)
    local deadline = now() + timeout
    while now() < deadline do
        local sender, message = rednet.receive(M.PROTOCOL, deadline - now())
        if type(message) == "table" and message.taskId == taskId and matches(sender, message) then
            return sender, message
        end
    end
end

--- Ejecuta un hook protegido. Un hook devuelve `ok, valor_o_error`.
-- @return boolean, any
local function runHook(hook, ...)
    local called, ok, value = pcall(hook, ...)
    if not called then return false, tostring(ok) end
    return ok == true, value
end

-- ------------------------------------------------------------------ employer

--- Subasta la tarea, confirma el inicio y espera a que el ganador termine. Bloquea; para
-- tener varias tareas en vuelo, llamarla desde varias corrutinas con `parallel`.
--
-- No reasigna solo: si vence el lease, el worker puede seguir vivo (particion de red,
-- chunk descargado) y repetir un trabajo fisico duplicaria items. Decide quien llama.
--
-- @param task Task
-- @param hooks table|nil
--   onStart(owner) -> ok, payload|error   se ejecuta cuando el worker confirma (ack) y antes
--                                         de enviarle `start`; el payload viaja en el start.
--                                         Si falla, el worker recibe start { ok = false }.
--   verify(owner, payload) -> ok, error   se ejecuta con el prefinal; su resultado es el `final`.
--                                         Sin hook se acepta.
--   onTransfer(from, to)                  el ownership paso a otro worker (informativo).
-- @return boolean, string|nil, number|nil, table|nil
--         ok, error, id del ultimo dueño (nil si no se llego a adjudicar) y payload del prefinal.
--         Con task.reportTo (cesion) devuelve en cuanto el nuevo dueño recibe el start.
function M.dispatch(task, hooks)
    hooks = hooks or {}

    rednet.broadcast({
        type = "cfp", taskId = task.id, task = task:toMessage(), bidWindow = BID_WINDOW,
    }, M.PROTOCOL)

    local bids = {}
    await(task.id, BID_WINDOW, function(sender, message)
        if message.type == "propose" and type(message.cost) == "number" then
            bids[#bids + 1] = { worker = sender, cost = message.cost }
        end
        return false -- se escucha durante toda la ventana
    end)
    if #bids == 0 then return false, M.NO_BIDS end

    -- Menor costo gana; el id de computadora desempata de forma determinista.
    table.sort(bids, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.worker < b.worker
    end)

    local owner = bids[1].worker
    for i = 2, #bids do send(bids[i].worker, "reject", task.id) end
    send(owner, "accept", task.id)

    local _, ack = await(task.id, ACK_TIMEOUT, function(sender, message)
        return sender == owner and message.type == "ack"
    end)
    if not ack then return false, "el ganador no confirmo la adjudicacion", owner end

    -- CLAIMED -> STARTED: el employer confirma el inicio (y puede aportar datos).
    local startPayload
    if hooks.onStart then
        local ok, value = runHook(hooks.onStart, owner)
        if not ok then
            send(owner, "start", task.id, { ok = false, error = tostring(value) })
            return false, tostring(value) -- no se hizo nada fisico: se puede reasignar
        end
        startPayload = value
    end
    send(owner, "start", task.id, { ok = true, payload = startPayload })

    -- Cesion: el nuevo dueño responde al employer original, no a quien lo subasto.
    if task.reportTo then return true, nil, owner end

    local function fromOwner(sender, message)
        return sender == owner and (message.type == "heartbeat" or message.type == "transfer"
            or message.type == "prefinal" or message.type == "result")
    end

    -- Cada mensaje del dueño renueva el lease.
    local prefinal
    while not prefinal do
        local _, message = await(task.id, task.leaseSeconds, fromOwner)
        if not message then return false, "lease vencido sin heartbeats", owner end

        if message.type == "transfer" then
            if type(message.to) == "number" then
                if hooks.onTransfer then runHook(hooks.onTransfer, owner, message.to) end
                owner = message.to
            end
        elseif message.type == "result" then
            return message.ok == true, message.error, owner
        elseif message.type == "prefinal" then
            prefinal = message
        end
    end

    -- PREFINAL -> DONE: el employer comprueba el resultado y confirma el final.
    local verified, verr = true, nil
    if hooks.verify then verified, verr = runHook(hooks.verify, owner, prefinal.payload) end
    send(owner, "final", task.id, { ok = verified, error = verr })
    return verified, verr, owner, prefinal.payload
end

--- dispatch() que repite la subasta mientras ningun worker oferte (todos ocupados). Cualquier
-- otro resultado, exito o fallo, se devuelve tal cual.
-- @param opts table|nil  { timeout = segundos (300), interval = segundos entre subastas (3) }
function M.dispatchRetrying(task, hooks, opts)
    opts = opts or {}
    local deadline = now() + (opts.timeout or RETRY_TIMEOUT)
    while true do
        local ok, err, owner, payload = M.dispatch(task, hooks)
        if err ~= M.NO_BIDS or now() >= deadline then return ok, err, owner, payload end
        sleep(opts.interval or RETRY_INTERVAL)
    end
end

--- Cede el ownership de la tarea en curso a otro worker (lado del dueño actual).
-- Subasta `subTask` (creada con Task.new y reportTo = ctx.origin). Cuando un worker gana,
-- `prepare(newOwner)` entrega lo fisico (p. ej. envia el minecart al slot del jugador) y
-- devuelve `ok, payload`; despues se avisa al employer original (`transfer`) y se le manda
-- `start` al nuevo dueño con ese payload. Tras esto el worker debe devolver M.HANDOFF.
-- Si falla, nada ha cambiado de manos y el dueño actual sigue siendo responsable.
-- @param ctx table  el ctx que recibio execute()
-- @param subTask Task
-- @param prepare function(newOwner) -> boolean, table|string
-- @param opts table|nil  como dispatchRetrying
-- @return boolean, string|number|nil  true + id del nuevo dueño, o false + error
function M.handoff(ctx, subTask, prepare, opts)
    local selfId = os.getComputerID()
    local ok, err, owner = M.dispatchRetrying(subTask, {
        onStart = function(newOwner)
            local prepared, payload = prepare(newOwner)
            if not prepared then return false, payload end
            send(ctx.origin.employerId, "transfer", ctx.origin.taskId, { from = selfId, to = newOwner })
            return true, payload
        end,
    }, opts)
    if not ok then return false, err end
    return true, owner
end

-- ------------------------------------------------------------------ worker

--- Ejecuta la tarea mientras envia heartbeats al employer; al terminar con exito envia el
-- prefinal y espera el final.
-- @return table  { ok, error, payload, final } | { handoff = true }
local function perform(task, handlers, startPayload, done)
    -- A quien se responde: el employer de la tarea, o el original si es una cesion.
    local origin = task.reportTo or { employerId = task.employerId, taskId = task.id }
    local ctx = { origin = origin, employerId = task.employerId, startPayload = startPayload }

    local result
    local interval = math.min(MAX_HEARTBEAT, task.leaseSeconds / 3)
    parallel.waitForAny(function()
        if done then
            result = { ok = done.ok, payload = done.payload, error = done.error }
        else
            local called, ok, value = pcall(handlers.execute, task, ctx)
            if not called then
                result = { ok = false, error = tostring(ok) }
            elseif ok == M.HANDOFF then
                result = { handoff = true }
            elseif ok == true then
                result = { ok = true, payload = value }
            else
                result = { ok = false, error = value or "la tarea fallo sin detalle" }
            end
        end

        if result.ok then
            send(origin.employerId, "prefinal", origin.taskId, { payload = result.payload })
            local _, final = await(origin.taskId, FINAL_TIMEOUT, function(sender, message)
                return sender == origin.employerId and message.type == "final"
            end)
            result.final = final or { ok = false, error = "el employer no confirmo el final" }
        end
    end, function()
        while true do
            sleep(interval)
            send(origin.employerId, "heartbeat", origin.taskId)
        end
    end)
    return result, origin
end

--- Atiende convocatorias indefinidamente.
-- @param handlers table
--   evaluate(task) -> number|nil          costo de la oferta, o nil para no participar
--   execute(task, ctx) -> ok, value       ok = true: value es el payload del prefinal;
--                                         ok = false: value es el error;
--                                         ok = M.HANDOFF: cedio el ownership (ver M.handoff).
--                                         ctx = { startPayload, origin, employerId }
--   onFinal(task, final, result)          opcional; el employer confirmo (o no) el final
function M.serve(handlers)
    local highestTerm = {}  -- [employerType] = term mas alto visto (fencing)
    local completed = {}    -- [taskId] = resultado (idempotencia, solo en memoria)

    while true do
        local sender, message = rednet.receive(M.PROTOCOL)
        local task
        if type(message) == "table" and message.type == "cfp" then
            local taskError
            task, taskError = Task.fromMessage(message.task)
            -- Sin esto una tarea de otra version del esquema se ignoraria sin dejar rastro.
            if not task then print("contract_net: cfp descartado: " .. tostring(taskError)) end
        end

        if task and sender == task.employerId
            and task.term >= (highestTerm[task.employerType] or 0) then
            highestTerm[task.employerType] = task.term

            local done = completed[task.id]
            -- Si ya se hizo, se oferta a costo 0 para reportarla sin repetir el trabajo.
            local cost = done and 0 or handlers.evaluate(task)
            if cost then
                send(sender, "propose", task.id, { cost = cost })
                local window = (tonumber(message.bidWindow) or BID_WINDOW) + ACK_TIMEOUT
                local _, reply = await(task.id, window, function(from, m)
                    return from == sender and (m.type == "accept" or m.type == "reject")
                end)
                if reply and reply.type == "accept" then
                    send(sender, "ack", task.id)
                    local _, start = await(task.id, START_TIMEOUT, function(from, m)
                        return from == sender and m.type == "start"
                    end)

                    if not start then
                        print("contract_net: el employer no confirmo el inicio de " .. task.id)
                    elseif not start.ok then
                        print("contract_net: inicio cancelado por el employer: " .. tostring(start.error))
                    else
                        local result, origin = perform(task, handlers, start.payload, done)
                        if result.handoff then
                            print("contract_net: ownership de " .. task.id .. " cedido")
                        else
                            completed[task.id] = result
                            if not result.ok then
                                send(origin.employerId, "result", origin.taskId,
                                    { ok = false, error = result.error })
                            end
                            if handlers.onFinal then pcall(handlers.onFinal, task, result.final, result) end
                        end
                    end
                end
            end
        end
    end
end

return M
