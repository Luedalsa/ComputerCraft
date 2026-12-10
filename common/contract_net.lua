-- contract_net.lua
-- Contract Net Protocol sobre rednet: asignacion de tareas por subasta.
--
--   employer (manager)                     workers libres (contractors)
--     cfp (broadcast)  ------------------>   evaluan la tarea
--                      <------------------   propose { cost }
--     accept al mejor / reject al resto -->
--                      <------------------   ack
--                      <------------------   heartbeat (renueva el lease)
--                      <------------------   result { ok, error }
--
-- Un worker negocia y ejecuta UNA tarea a la vez, asi que nunca se compromete dos veces.
-- El modem debe estar abierto antes de llamar a dispatch o serve.

local Task = require("task")

local M = {}

M.PROTOCOL = "miau.contract_net"

local BID_WINDOW = 2          -- segundos que el employer acepta ofertas
local ACK_TIMEOUT = 3         -- segundos para que el ganador confirme
local MAX_HEARTBEAT = 5       -- segundos maximos entre heartbeats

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

-- ------------------------------------------------------------------ employer

--- Subasta la tarea y espera a que el ganador la termine. Bloquea; para tener varias
-- tareas en vuelo, llamarla desde varias corrutinas con `parallel`.
--
-- No reasigna solo: si vence el lease, el worker puede seguir vivo (particion de red,
-- chunk descargado) y repetir un trabajo fisico duplicaria items. Decide quien llama.
-- @param task Task
-- @return boolean, string|nil, number|nil  ok, error, id del worker adjudicado
function M.dispatch(task)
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
    if #bids == 0 then return false, "ningun worker hizo una oferta" end

    -- Menor costo gana; el id de computadora desempata de forma determinista.
    table.sort(bids, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.worker < b.worker
    end)

    local winner = bids[1].worker
    for i = 2, #bids do send(bids[i].worker, "reject", task.id) end
    send(winner, "accept", task.id)

    local function fromWinner(sender, message)
        return sender == winner
            and (message.type == "ack" or message.type == "heartbeat" or message.type == "result")
    end

    local _, message = await(task.id, ACK_TIMEOUT, fromWinner)
    if not message then return false, "el ganador no confirmo la adjudicacion", winner end

    -- Cada mensaje del ganador renueva el lease.
    while message.type ~= "result" do
        _, message = await(task.id, task.leaseSeconds, fromWinner)
        if not message then return false, "lease vencido sin heartbeats", winner end
    end
    return message.ok == true, message.error, winner
end

-- ------------------------------------------------------------------ worker

--- Ejecuta la tarea mientras envia heartbeats al employer.
-- @return table  { ok = boolean, error = string|nil }
local function perform(task, execute)
    local result
    local interval = math.min(MAX_HEARTBEAT, task.leaseSeconds / 3)
    parallel.waitForAny(function()
        local called, ok, err = pcall(execute, task)
        if called then
            result = { ok = ok == true, error = err }
        else
            result = { ok = false, error = tostring(ok) }
        end
    end, function()
        while true do
            sleep(interval)
            send(task.employerId, "heartbeat", task.id)
        end
    end)
    return result
end

--- Atiende convocatorias indefinidamente.
-- @param handlers table
--   evaluate(task) -> number|nil     costo de la oferta, o nil para no participar
--   execute(task)  -> boolean, string|nil
function M.serve(handlers)
    local highestTerm = {}  -- [employerType] = term mas alto visto (fencing)
    local completed = {}    -- [taskId] = resultado (idempotencia, solo en memoria)

    while true do
        local sender, message = rednet.receive(M.PROTOCOL)
        local task = type(message) == "table" and message.type == "cfp"
            and Task.fromMessage(message.task)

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
                    local result = done or perform(task, handlers.execute)
                    completed[task.id] = result
                    send(sender, "result", task.id, { ok = result.ok, error = result.error })
                end
            end
        end
    end
end

return M
