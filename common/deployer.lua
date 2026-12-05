-- deployer.lua
-- Despliega y recoge un set de perifericos (stock ticker + redstone requester)
-- montado en un minecart contraption de Create, usando una turtle.
-- Vive en common/: lo tienen todas las turtles del sistema (setctl.lua es su CLI).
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
-- Solo puede haber UN set desplegado a la vez: se guarda en config.STATE_FILE.
--
-- Uso:
--   local deployer = require("deployer")
--   local ok, err = deployer.deploy("stock_requester")
--   local ok, err = deployer.collect()
--   local info = deployer.status()

local config = require("deployer_config")

assert(turtle, "deployer.lua debe ejecutarse en una turtle")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local SLOTS = 16
local SIDE = config.REDSTONE_SIDE
local PICKAXE_SIDE = config.PICKAXE_SIDE
assert(PICKAXE_SIDE == "left" or PICKAXE_SIDE == "right", "PICKAXE_SIDE debe ser 'left' o 'right'")

-- equipLeft/equipRight equipan el item de la ranura seleccionada (o, con la ranura
-- vacia, quitan lo equipado y lo devuelven al inventario)
local equip = PICKAXE_SIDE == "left" and turtle.equipLeft or turtle.equipRight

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

-- { deployed = id|nil, since = ms|nil, pickaxe_equipped = true|nil }
local function loadState()
    if not fs.exists(config.STATE_FILE) then return {} end
    local f = fs.open(config.STATE_FILE, "r")
    if not f then return {} end
    local data = textutils.unserialise(f.readAll())
    f.close()
    return type(data) == "table" and data or {}
end

local function saveState(state)
    local f = assert(fs.open(config.STATE_FILE, "w"))
    f.write(textutils.serialise(state))
    f.close()
end

-- ------------------------------------------------------------------ inventario

local function describe(name, displayName)
    return displayName and ("%s (%s)"):format(name, displayName) or name
end

local function matches(detail, name, displayName)
    return detail ~= nil
        and detail.name == name
        and (displayName == nil or detail.displayName == displayName)
end

-- Primera ranura con el item (y, si se indica, ese nombre visible)
local function findSlot(name, displayName)
    for slot = 1, SLOTS do
        if matches(turtle.getItemDetail(slot, displayName ~= nil), name, displayName) then
            return slot
        end
    end
    return nil
end

local function countItem(name, displayName)
    local total = 0
    for slot = 1, SLOTS do
        if matches(turtle.getItemDetail(slot, displayName ~= nil), name, displayName) then
            total = total + turtle.getItemCount(slot)
        end
    end
    return total
end

local function findEmptySlot()
    for slot = 1, SLOTS do
        if turtle.getItemCount(slot) == 0 then return slot end
    end
    return nil
end

-- Selecciona el item y lo coloca / usa delante (turtle.place). Devuelve ok, error
local function placeItem(name, displayName)
    local slot = findSlot(name, displayName)
    if not slot then
        return false, "no hay " .. describe(name, displayName) .. " en el inventario"
    end
    turtle.select(slot)
    local ok, err = turtle.place()
    if not ok then return false, tostring(err) end
    return true
end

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
        local slot = findSlot(config.PICKAXE)
        if not slot then
            return false, "no hay " .. config.PICKAXE .. " en el inventario"
        end
        turtle.select(slot)
        local ok, err = equip()
        if not ok then
            return false, "no se pudo equipar el pico: " .. tostring(err)
        end
        state.pickaxe_equipped = true
        saveState(state)
    end

    local pok, ok, err = pcall(fn)
    if not pok then ok, err = false, tostring(ok) end

    -- Con una ranura vacia seleccionada, equip quita el pico y lo deja en esa ranura
    local empty = findEmptySlot()
    if empty then
        turtle.select(empty)
        local removed, rerr = equip()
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

--- Despliega un set de perifericos.
-- Si el frente ya tiene el rail (o el rail + el assembler) de un intento anterior
-- incompleto, continua desde ahi.
-- @param setId string|nil  id de config.SETS (por defecto config.DEFAULT_SET)
-- @return boolean, string|nil
function M.deploy(setId)
    setId = setId or config.DEFAULT_SET
    local set = config.SETS[setId]
    if not set then return false, "set desconocido: " .. tostring(setId) end

    -- Un solo set a la vez
    local state = loadState()
    if state.deployed then
        return false, ("ya hay un set desplegado: %s (recogelo antes)"):format(state.deployed)
    end

    -- Estado del frente: libre, o con los restos de un despliegue incompleto
    local stage = 0
    local has, block = turtle.inspect()
    if has then
        stage = STAGE_OF_BLOCK[block.name]
        if not stage then
            return false, "el frente no esta libre: " .. tostring(block.name)
        end
    end

    -- Comprueba TODO el material antes de colocar nada
    local missing
    if stage < 1 and not findSlot(config.RAIL) then missing = config.RAIL end
    if stage < 2 and not findSlot(config.CART_ASSEMBLER) then missing = config.CART_ASSEMBLER end
    if not findSlot(set.contraption, set.display_name) then
        missing = describe(set.contraption, set.display_name)
    end
    if missing then return false, "falta en el inventario: " .. missing end

    if stage < 1 then
        log("Colocando rail")
        local ok, err = placeItem(config.RAIL)
        if not ok then return false, "rail: " .. err end
    end

    if stage < 2 then
        log("Colocando cart assembler")
        local ok, err = placeItem(config.CART_ASSEMBLER)
        if not ok then return false, "cart assembler: " .. err end
    end

    -- Sin senal: el assembler esta apagado cuando el carro llega a el
    setPower(false)

    log("Colocando minecart contraption (%s)", set.label or setId)
    local ok, err = placeItem(set.contraption, set.display_name)
    if not ok then return false, "minecart contraption: " .. err end

    sleep(config.SETTLE_DELAY)

    state.deployed = setId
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
    if not findSlot(config.WRENCH) then
        return false, "falta en el inventario: " .. config.WRENCH
    end
    if not state.pickaxe_equipped and not findSlot(config.PICKAXE) then
        return false, "falta en el inventario: " .. config.PICKAXE
    end

    local before = countItem(set.contraption, set.display_name)

    log("Redstone %s = true", SIDE)
    setPower(true)
    sleep(config.SETTLE_DELAY)

    local ok, err = withPickaxe(state, function()
        log("Cavando con el pico (%s)", PICKAXE_SIDE)
        local dug, derr = turtle.dig(PICKAXE_SIDE)
        if not dug then log("Aviso: dig: %s", tostring(derr)) end

        log("Usando el wrench")
        local placed, perr = placeItem(config.WRENCH)
        if not placed then return false, "wrench: " .. perr end
        return true
    end)
    if not ok then return false, err end

    -- El wrench debe haber devuelto el carro: comprueba que llego al inventario
    if countItem(set.contraption, set.display_name) <= before then
        return false, "el wrench no devolvio el minecart contraption (el set sigue marcado como desplegado)"
    end

    state.deployed = nil
    state.since = nil
    saveState(state)
    setPower(false)
    return true
end

--- Estado actual.
-- @return table { deployed, since, pickaxe_equipped, powered, front }
function M.status()
    local state = loadState()
    local has, block = turtle.inspect()
    return {
        deployed = state.deployed,
        since = state.since,
        pickaxe_equipped = state.pickaxe_equipped == true,
        powered = redstone.getOutput(SIDE),
        front = has and block.name or nil,
    }
end

--- Olvida el estado guardado (set desplegado y pico equipado). Para cuando se
-- recogio el set a mano y la turtle quedo desincronizada.
function M.forget()
    saveState({})
end

return M
