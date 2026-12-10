-- job_script.lua
-- Worker "store" del contract net, junto al servidor PITP (server.lua).
--
-- Por tarea: trae del slot PITP del jugador el minecart con el hash NBT indicado, lo
-- coloca, pasa sus items del portable storage interface al iron vault y lo recoge. El
-- cart vacio queda en la turtle como stock para los siguientes pedidos.

local agent = require("agent")
local config = require("config")
local contractNet = require("contract_net")
local pitp = require("pitp")
local pitpConfig = require("pitp_config")
local protocol = require("pitp_protocol")
local server = require("server")

local function now()
    return os.epoch("utc") / 1000
end

local function waitFor(kind, name, label)
    local endpoint, physical, err = server.waitPeripheral(
        pitpConfig.PERIPHERAL_TYPES[kind], name, label)
    if not endpoint then error(err, 0) end
    return endpoint, physical
end

--- Vacia el portable storage interface en el iron vault. Lanza error si se estanca.
local function drain(vault, psi, psiName)
    local seen = false -- una lista vacia solo cuenta despues de haber visto los items
    local deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
    while true do
        local items = psi.list()
        if seen and next(items) == nil then return end

        for slot in pairs(items) do
            seen = true
            if vault.pullItems(psiName, slot) > 0 then
                deadline = now() + pitpConfig.TRANSFER_STALL_TIMEOUT
            end
        end

        if now() >= deadline then
            error(seen and "el iron vault no acepta mas items" or "el minecart no tiene items", 0)
        end
        sleep(pitpConfig.POLL_INTERVAL)
    end
end

local function store(hash)
    local vault = waitFor("iron_vault", config.IRON_VAULT_NAME, "iron vault")

    local fetched, ferr = pitp.fetchCart(hash)
    if not fetched then error(ferr, 0) end
    -- Lleno: el servidor PITP no debe usarlo como cart vacio.
    server.dirtyHashes[hash] = true

    local before = agent.inventory.packetHashes()
    local placed, perr = agent.actuator.placeMinecartPacket(hash)
    if not placed then error(perr, 0) end

    local drained, derr = pcall(function()
        local psi, psiName = waitFor("portable_storage_interface",
            config.PORTABLE_STORAGE_INTERFACE_NAME, "portable storage interface")
        drain(vault, psi, psiName)
    end)

    local collected, cerr = agent.actuator.collectMinecartPacket()
    if not drained then
        local _, detail = agent.inventory.findNewPacket(before)
        if detail then server.dirtyHashes[detail.nbt] = true end
        error(derr, 0)
    end
    if not collected then error(cerr, 0) end
    server.dirtyHashes[hash] = nil
end

assert(protocol.openModem())

-- Fail-stop de las tareas "store"; el servidor PITP sigue atendiendo pedidos.
local faulted = false

parallel.waitForAny(server.run, function()
    contractNet.serve({
        evaluate = function(task)
            if faulted or task.kind ~= "store" then return nil end
            return 0
        end,
        execute = function(task)
            local ok, err = pcall(server.exclusive, store, task.cartHash)
            if not ok then
                faulted = true
                printError("store: " .. tostring(err))
            else
                print("store: minecart " .. task.cartHash .. " guardado")
            end
            return ok, not ok and tostring(err) or nil
        end,
    })
end)
