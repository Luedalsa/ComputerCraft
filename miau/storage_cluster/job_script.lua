-- job_script.lua
-- Worker del storage cluster en el contract net. Atiende dos capabilities:
--
--   retrieve  llena un minecart con lo pedido. Si el cluster no lo cubre todo, llena su
--             parte, subasta el resto entre los demas clusters y les cede el ownership:
--             el cart viaja por el slot del jugador, el nuevo dueño contesta al
--             solicitante original y este cluster queda libre. El ultimo cluster deja el
--             cart en el slot y devuelve su hash NBT como pre-final.
--   store     guarda en este cluster el contenido del cart que el solicitante dejo en el
--             slot del jugador (el hash llega en el start). Lo que no cabe se cede a otro
--             cluster con el mismo mecanismo.
--
-- Una orden que ningun cluster puede completar se deshace: el cluster que la tiene devuelve
-- al almacen lo que cargo y avisa del fallo (rollback del dueño actual).
--
-- Los costos de las ofertas estan en stock_plan.lua (retrieve: mejor cobertura; store: el
-- que menos cantidad tiene de lo que se guarda). Un cluster ocupado no oferta.

local cluster = require("cluster")
local config = require("config")
local contractNet = require("contract_net")
local protocol = require("pitp_protocol")
local stockPlan = require("stock_plan")
local Task = require("task")

local function visitedWithSelf(task)
    local visited = {}
    for _, id in ipairs(task.visited or {}) do visited[#visited + 1] = id end
    visited[#visited + 1] = os.getComputerID()
    return visited
end

--- Cede el resto de la orden a otro cluster; `cartHash` es el cart ya cargado que lo acompana.
-- @param field string  "requires" (retrieve) o "contents" (store)
-- @return boolean, string|number|nil  true + nuevo dueño, o false + motivo
local function handOff(task, ctx, capability, field, remaining, cartHash)
    local visited = visitedWithSelf(task)
    if #visited >= config.MAX_HOPS then
        return false, ("se alcanzo el maximo de saltos entre clusters (%d)"):format(config.MAX_HOPS)
    end

    local subTask, err = Task.new({
        employerType = config.EMPLOYER_TYPE,
        capability = capability,
        [field] = remaining,
        visited = visited,
        reportTo = ctx.origin,
        priority = task.priority,
        leaseSeconds = task.leaseSeconds,
    })
    if not subTask then return false, err end

    return contractNet.handoff(ctx, subTask, function()
        -- El cart sale ANTES de avisar a nadie: si no se puede enviar, nada cambio de manos.
        local sent, serr = cluster.send(cartHash)
        if not sent then return false, serr end
        return true, { hash = cartHash }
    end, { timeout = config.HANDOFF_TIMEOUT })
end

--- Llena un minecart con lo que este cluster tiene del pedido.
-- @return boolean|string, table|string|number|nil  ver contract_net.serve (execute)
local function retrieve(task, ctx)
    local plan = stockPlan.fill(task.requires, cluster.snapshot())
    if #plan.fill == 0 then return false, "este cluster no tiene nada de lo pedido" end

    -- Con hash en el start, el cart es el que dejo el cluster anterior; si no, uno vacio.
    local incoming = ctx.startPayload and ctx.startPayload.hash
    local hash = cluster.load(plan.fill, incoming)

    if not plan.remaining then
        local sent, err = cluster.send(hash)
        if not sent then error(err, 0) end
        print("retrieve: minecart " .. hash .. " en el slot del jugador")
        return true, { hash = hash }
    end

    local ok, err = handOff(task, ctx, "retrieve", "requires", plan.remaining, hash)
    if ok then
        print("retrieve: resto cedido al cluster " .. tostring(err))
        return contractNet.HANDOFF
    end

    -- Nadie puede completar la orden: se devuelve al almacen lo que se habia cargado.
    local leftover = cluster.unload(hash, nil)
    if leftover then
        error("el rollback no cupo en este cluster; el minecart " .. hash .. " queda en la turtle", 0)
    end
    return false, ("no se pudo completar el pedido (%s); lo cargado volvio al almacen"):format(tostring(err))
end

--- Guarda el contenido del cart que dejo el solicitante (o el cluster anterior).
local function store(task, ctx)
    local incoming = ctx.startPayload and ctx.startPayload.hash
    if not incoming then return false, "el solicitante no envio el hash del minecart" end

    local leftover, newHash = cluster.unloadIncoming(incoming, task.contents)
    if not leftover then
        print("store: minecart " .. incoming .. " guardado")
        return true, {}
    end

    local ok, err = handOff(task, ctx, "store", "contents", leftover, newHash)
    if ok then
        print("store: resto cedido al cluster " .. tostring(err))
        return contractNet.HANDOFF
    end
    printError("ALARMA: sobran items en el minecart " .. newHash .. " y ningun cluster los guarda")
    return false, ("no hay un cluster que pueda guardar el resto (%s); el minecart %s queda en esta turtle")
        :format(tostring(err), newHash)
end

assert(protocol.openModem())

-- Fail-stop de los errores fisicos: tras uno la turtle puede quedar con un minecart a
-- medias, asi que deja de ofertar hasta que se revise y se reinicie.
local faulted = false

print("storage_cluster: esperando tareas (retrieve / store)...")
contractNet.serve({
    evaluate = function(task)
        if faulted then return nil end
        if task.capability ~= "retrieve" and task.capability ~= "store" then return nil end

        -- Una orden no vuelve a un cluster por el que ya paso
        for _, id in ipairs(task.visited or {}) do
            if id == os.getComputerID() then return nil end
        end

        if task.capability == "store" then
            return stockPlan.storeCost(task.contents, cluster.snapshot())
        end

        -- El primer cluster de una orden necesita un cart vacio; los demas reciben el que viaja.
        if #(task.visited or {}) == 0 and not cluster.hasEmptyCart() then return nil end
        return stockPlan.retrieveCost(stockPlan.fill(task.requires, cluster.snapshot()))
    end,

    execute = function(task, ctx)
        local run = task.capability == "retrieve" and retrieve or store
        local called, ok, value = pcall(run, task, ctx)
        if not called then
            faulted = true
            printError(task.capability .. ": " .. tostring(ok))
            printError("storage_cluster: fuera de servicio; revisa la turtle y reiniciala")
            return false, tostring(ok)
        end
        return ok, value
    end,

    onFinal = function(task, final)
        if final and final.ok then
            print(task.capability .. ": " .. task.id .. " confirmada")
        else
            -- Normalmente es un cart que el solicitante no llego a recoger: solo alarma.
            printError(("ALARMA: %s %s sin confirmar (%s)"):format(
                task.capability, task.id, tostring(final and final.error)))
        end
    end,
})
