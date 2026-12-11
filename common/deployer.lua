-- deployer.lua
-- Despliega y recoge un set de perifericos (stock ticker + redstone requester)
-- montado en un minecart contraption de Create, usando una turtle.
-- Vive en common/: lo tienen todas las turtles del sistema (setctl.lua es su CLI).
-- Toda interaccion con la turtle pasa por el agente (agent.lua).
--
-- Todo ocurre en el bloque de FRENTE de la turtle:
--   * el rail se coloca en ese bloque,
--   * el cart assembler se coloca sobre ese rail,
--   * el minecart contraption se coloca sobre el assembler.
-- La senal de redstone que sale por el frente alimenta al cart assembler.
--
--   deploy:  rail -> cart assembler -> minecart contraption; redstone front = false
--   collect: redstone front = true; pico de diamante a la derecha; dig; wrench + place
--
-- Un set (peripheralset) es un minecart contraption con un label, p. ej.
-- "miau.peripheralset.stock_requester"; el label es el nombre del item y la clave en
-- config.SETS. Solo puede haber UN set desplegado a la vez: se guarda en config.STATE_FILE.
-- El agente gobierna agent.peripheralSet (placeSet / adoptSet / releaseSet); este modulo lo
-- reconcilia con su propio registro (STATE_FILE) cada vez que lee el estado.
--
-- Uso:
--   local deployer = require("deployer")
--   local ok, err = deployer.deploy("miau.peripheralset.stock_requester")
--   local ok, err = deployer.collect()
--   local info = deployer.status()
--   local where = deployer.locate("miau.peripheralset.stock_requester") -- "deployed"|"inventory"|nil

local config = require("deployer_config")
local agent = require("agent")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local SIDE = config.REDSTONE_SIDE
local PICKAXE_SIDE = config.PICKAXE_SIDE
agent.tool.assertValidSide(PICKAXE_SIDE, "PICKAXE_SIDE")

-- Bloque de frente -> etapa del despliegue que ya esta hecha (permite reanudar)
local STAGE_OF_BLOCK = {
    [config.RAIL] = 1,
    [config.CART_ASSEMBLER] = 2,
}

local M = {}

local function log(fmt, ...)
    print(fmt:format(...))
end

-- ------------------------------------------------------------------ estado

-- { deployed = label|nil, since = ms|nil, pickaxe_equipped = true|nil }
-- Cada lectura reconcilia con el agente: si este registro dice que hay un set y el agente
-- aun no lo conoce (estado anterior a agent_state), el agente lo adopta.
local function loadState()
    local state = {}
    if fs.exists(config.STATE_FILE) then
        local f = fs.open(config.STATE_FILE, "r")
        if f then
            local data = textutils.unserialise(f.readAll())
            f.close()
            if type(data) == "table" then state = data end
        end
    end

    -- Estado guardado con el id corto de antes de los labels ("stock_requester")
    local deployed = state.deployed
    if deployed and not config.SETS[deployed] and config.SETS[config.LEGACY_LABEL_PREFIX .. deployed] then
        state.deployed = config.LEGACY_LABEL_PREFIX .. deployed
    end

    if state.deployed and agent.peripheralSet == nil then
        agent.actuator.adoptSet(state.deployed)
    end
    return state
end

local function saveState(state)
    local f = assert(fs.open(config.STATE_FILE, "w"))
    f.write(textutils.serialise(state))
    f.close()
end

-- El agente conoce el set en uso desde que se carga este modulo
loadState()

-- ------------------------------------------------------------------ redstone

local function setPower(on)
    redstone.setOutput(SIDE, on)
end

-- ------------------------------------------------------------------ pico

-- Equipa el pico, ejecuta fn y lo vuelve a quitar (regresa al inventario).
-- La API de turtle no permite consultar que hay equipado, asi que mientras el pico
-- esta puesto se anota en el estado: si la ejecucion se interrumpe (Ctrl+T, descarga
-- del chunk), la siguiente recogida lo sabe y no lo busca en el inventario.
-- @return lo mismo que devuelva fn: ok, error
local function withPickaxe(state, fn)
    if not state.pickaxe_equipped then
        local slot = agent.inventory.findSlot(config.PICKAXE)
        if not slot then
            return false, "no hay " .. config.PICKAXE .. " en el inventario"
        end
        local ok, err = agent.tool.equipFromSlot(PICKAXE_SIDE, slot)
        if not ok then
            return false, "no se pudo equipar el pico: " .. tostring(err)
        end
        state.pickaxe_equipped = true
        saveState(state)
    end

    local pok, ok, err = pcall(fn)
    if not pok then ok, err = false, tostring(ok) end

    -- Desequipar necesita una ranura vacia donde dejar el pico
    local empty = agent.inventory.findEmptySlot()
    if empty then
        local removed, rerr = agent.tool.unequipIntoSlot(PICKAXE_SIDE, empty)
        if removed then
            state.pickaxe_equipped = nil
            saveState(state)
        else
            log("Aviso: no se pudo quitar el pico: %s", tostring(rerr))
        end
    else
        log("Aviso: inventario lleno, el pico queda equipado")
    end
    return ok, err
end

-- ------------------------------------------------------------------ API

--- Donde esta el set: "deployed" (en uso ahora), "inventory" (en la turtle, listo para
-- desplegar) o nil (no existe: ni desplegado ni en el inventario).
-- @param label string  label del peripheralset
-- @return string|nil
function M.locate(label)
    if loadState().deployed == label then return "deployed" end
    local set = config.SETS[label]
    if set and agent.inventory.findSlot(set.contraption, label) then return "inventory" end
    return nil
end

--- Despliega un set de perifericos.
-- Si el frente ya tiene el rail (o el rail + el assembler) de un intento anterior
-- incompleto, continua desde ahi.
-- @param label string|nil  label del peripheralset (por defecto config.DEFAULT_SET)
-- @return boolean, string|nil
function M.deploy(label)
    label = label or config.DEFAULT_SET
    local set = config.SETS[label]
    if not set then return false, "set desconocido: " .. tostring(label) end

    -- Un solo set a la vez (el registro de este modulo y el lease del agente deben coincidir)
    local state = loadState()
    local active = state.deployed or agent.peripheralSet
    if active then
        return false, ("ya hay un set desplegado: %s (recogelo antes)"):format(active)
    end

    -- Estado del frente: libre, o con los restos de un despliegue incompleto
    local stage = 0
    local frontBlock = agent.sensor.frontBlockName()
    if frontBlock then
        stage = STAGE_OF_BLOCK[frontBlock]
        if not stage then
            return false, "el frente no esta libre: " .. frontBlock
        end
    end

    -- Comprueba TODO el material antes de colocar nada
    local inventory = agent.inventory
    local missing
    if stage < 1 and not inventory.findSlot(config.RAIL) then missing = config.RAIL end
    if stage < 2 and not inventory.findSlot(config.CART_ASSEMBLER) then missing = config.CART_ASSEMBLER end
    if not inventory.findSlot(set.contraption, label) then
        missing = inventory.describe(set.contraption, label)
    end
    if missing then return false, "falta en el inventario: " .. missing end

    if stage < 1 then
        log("Colocando rail")
        local ok, err = agent.actuator.placeFromInventory(config.RAIL)
        if not ok then return false, "rail: " .. err end
    end

    if stage < 2 then
        log("Colocando cart assembler")
        local ok, err = agent.actuator.placeFromInventory(config.CART_ASSEMBLER)
        if not ok then return false, "cart assembler: " .. err end
    end

    -- Sin senal: el assembler esta apagado cuando el carro llega a el
    setPower(false)

    log("Colocando minecart contraption (%s)", label)
    local ok, err = agent.actuator.placeSet(set.contraption, label)
    if not ok then return false, "minecart contraption: " .. err end

    sleep(config.SETTLE_DELAY)

    state.deployed = label
    state.since = epoch("utc")
    saveState(state)
    return true
end

--- Recoge el set desplegado y deja el material de vuelta en el inventario.
-- Si algo falla, el set sigue marcado como desplegado y se puede reintentar.
-- @return boolean, string|nil
function M.collect()
    local state = loadState()
    if not state.deployed then
        return false, "no hay ningun set desplegado"
    end
    local set = config.SETS[state.deployed]
    if not set then
        return false, "el set desplegado ya no existe en config.SETS: " .. tostring(state.deployed)
    end

    -- Comprueba el material antes de tocar nada
    if not agent.inventory.findSlot(config.WRENCH) then
        return false, "falta en el inventario: " .. config.WRENCH
    end
    if not state.pickaxe_equipped and not agent.inventory.findSlot(config.PICKAXE) then
        return false, "falta en el inventario: " .. config.PICKAXE
    end

    -- El set esta delante de la turtle solo en y=0, r=0 (el ciclo del minecart packet la deja
    -- de espaldas a el)
    local aligned, aerr = agent.actuator.alignTo(0, 0)
    if not aligned then
        return false, "no se pudo alinear con el set: " .. tostring(aerr)
    end

    local label = state.deployed
    local before = agent.inventory.countOf(set.contraption, label)

    log("Redstone %s = true", SIDE)
    setPower(true)
    sleep(config.SETTLE_DELAY)

    local ok, err = withPickaxe(state, function()
        log("Cavando con el pico (%s)", PICKAXE_SIDE)
        local dug, derr = agent.actuator.digFront(PICKAXE_SIDE)
        if not dug then log("Aviso: dig: %s", tostring(derr)) end

        log("Usando el wrench")
        local placed, perr = agent.actuator.placeFromInventory(config.WRENCH)
        if not placed then return false, "wrench: " .. perr end
        return true
    end)
    if not ok then return false, err end

    -- El wrench debe haber devuelto el carro: comprueba que llego al inventario
    if agent.inventory.countOf(set.contraption, label) <= before then
        return false, "el wrench no devolvio el minecart contraption (el set sigue marcado como desplegado)"
    end

    state.deployed = nil
    state.since = nil
    saveState(state)
    local restored, rerr = agent.actuator.releaseSet()
    if not restored then
        log("Aviso: no se pudieron reequipar las herramientas: %s", tostring(rerr))
    end
    setPower(false)
    return true
end

--- Estado actual.
-- @return table { deployed, since, pickaxe_equipped, powered, front }
function M.status()
    local state = loadState()
    return {
        deployed = state.deployed,
        since = state.since,
        pickaxe_equipped = state.pickaxe_equipped == true,
        powered = redstone.getOutput(SIDE),
        front = agent.sensor.frontBlockName(),
    }
end

--- Olvida el estado guardado (set desplegado y pico equipado). Para cuando se
-- recogio el set a mano y la turtle quedo desincronizada.
function M.forget()
    saveState({})
    agent.actuator.releaseSet()
end

return M
