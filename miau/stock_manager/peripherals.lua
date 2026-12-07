-- peripherals.lua
-- Registro compartido de perifericos: id (string) -> selector de periferico.
-- Es el service registry del stock manager; el descubrimiento lo hace el agente
-- (agent.peripherals.discover, que solo usa peripheral.find).
--
-- Un selector es lo que entiende el agente: un tipo ("inventory_manager"), una lista de
-- tipos candidatos, o { types = ..., name = "right" } para exigir ademas el lado / nombre
-- de red (ver agent.lua).
--
-- Uso:
--   local periph = require("peripherals")
--   periph.register("almacen", "minecraft:chest")
--   periph.register("stock_ticker", { types = { "Create_StockTicker" }, name = "right" })
--   local ticker = periph.get("stock_ticker")
--
-- El registro vive en _G, asi que todos los scripts que hagan require
-- (aunque sean programas distintos o pestanas de multishell) ven los mismos ids.

local agent = require("agent")

local REGISTRY_KEY = "__peripherals_registry"

local registry = rawget(_G, REGISTRY_KEY)
if not registry then
    registry = {}
    rawset(_G, REGISTRY_KEY, registry)
end

local M = {}

local function checkId(id)
    if type(id) ~= "string" or id == "" then
        error("el id debe ser un string no vacio", 3)
    end
end

--- Registra un periferico bajo un id. Debe haber uno conectado ahora que cumpla el selector.
-- @param id string  identificador unico (ej. "stock_ticker")
-- @param selector string|table  tipo, lista de tipos o { types = ..., name = ... }
-- @param overwrite boolean  permite reemplazar un id ya existente (por defecto false)
-- @return boolean, string|nil
function M.register(id, selector, overwrite)
    checkId(id)

    local ok, endpoint, name, ptype = pcall(agent.peripherals.discover, selector)
    if not ok then
        return false, tostring(endpoint)
    end
    if not endpoint then
        return false, "no hay ningun periferico conectado que cumpla el selector de '" .. id .. "'"
    end
    if registry[id] and not overwrite then
        return false, "el id '" .. id .. "' ya esta registrado"
    end

    registry[id] = { selector = selector, name = name, type = ptype }
    return true
end

--- Devuelve el periferico envuelto asociado al id.
-- Se descubre de nuevo en cada llamada, asi que es seguro si el periferico
-- se desconecto y reconecto.
-- @return table|nil, string|nil
function M.get(id)
    checkId(id)
    local entry = registry[id]
    if not entry then
        return nil, "id no registrado: '" .. id .. "'"
    end
    local obj = agent.peripherals.discover(entry.selector)
    if not obj then
        return nil, "el periferico de '" .. id .. "' no esta conectado"
    end
    return obj
end

--- Igual que get, pero lanza error si no se puede obtener.
function M.require(id)
    local obj, err = M.get(id)
    if not obj then error(err, 2) end
    return obj
end

--- Indica si el id esta registrado.
function M.has(id)
    checkId(id)
    return registry[id] ~= nil
end

--- Indica si el id esta registrado y su periferico esta conectado ahora.
function M.isConnected(id)
    checkId(id)
    local entry = registry[id]
    return entry ~= nil and agent.peripherals.isReachable(entry.selector)
end

--- Nombre fisico (lado o nombre de red) con el que se registro el id.
function M.getName(id)
    checkId(id)
    local entry = registry[id]
    return entry and entry.name or nil
end

--- Tipo con el que coincidio el periferico al registrarlo.
function M.getType(id)
    checkId(id)
    local entry = registry[id]
    return entry and entry.type or nil
end

--- Elimina un id del registro.
function M.remove(id)
    checkId(id)
    local existed = registry[id] ~= nil
    registry[id] = nil
    return existed
end

--- Lista ordenada de todos los ids registrados.
function M.ids()
    local list = {}
    for id in pairs(registry) do list[#list + 1] = id end
    table.sort(list)
    return list
end

--- Vacia todo el registro.
function M.clear()
    for id in pairs(registry) do registry[id] = nil end
end

return M
