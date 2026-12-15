-- manifest.lua
-- Manifiesto de recursos: lista de { kind, name, count } que describe QUE se mueve entre el
-- almacenamiento distribuido y un worker (items, fluidos, energia). Es el vocabulario comun de
-- PITP (pitp_protocol / pitp / storage_cluster) y de las tareas (task.lua: requires/produces).
--
-- Modulo puro: sin turtle, sin perifericos y sin rednet. Por eso lo puede cargar cualquier
-- computadora (task.lua llega a todas) sin arrastrar al agente.
--
--   { kind = "item",   name = "mod:item",   count = n }
--   { kind = "fluid",  name = "mod:fluid",  count = mB }
--   { kind = "energy",                      count = n }
--
-- Forma canonica: sin repetidos, nombres con namespace, cantidades enteras >= 1.

local M = {}

local VALID_KINDS = {
    item = true,
    fluid = true,
    energy = true,
}

local function isCount(value)
    return type(value) == "number" and value >= 1 and value == math.floor(value)
end

--- Normaliza y agrupa una lista. Acepta entradas:
--   { kind = "item",  name = "mod:item",  count = n }  (kind por defecto "item")
--   { kind = "fluid", name = "mod:fluid", count = n }
--   { kind = "energy",                    count = n }
-- Tambien acepta `type` en lugar de `kind` y `amount` en lugar de `count`.
-- Los nombres sin namespace se toman como minecraft:.
-- @return table|nil, string|nil  lista de { kind, name, count } sin repetidos, o nil + error
function M.normalize(entries)
    if type(entries) ~= "table" or #entries == 0 then
        return nil, "la solicitud esta vacia"
    end

    local totals, order = {}, {}
    for _, entry in ipairs(entries) do
        if type(entry) ~= "table" then return nil, "hay una entrada que no es una tabla" end

        local kind = entry.kind or entry.type or "item"
        if not VALID_KINDS[kind] then
            return nil, "tipo desconocido en la solicitud: " .. tostring(kind)
        end

        local count = tonumber(entry.count or entry.amount)
        if not count or not isCount(count) then
            return nil, ("cantidad invalida para %s"):format(tostring(entry.name or kind))
        end

        local name
        if kind ~= "energy" then
            name = entry.name
            if type(name) ~= "string" or name == "" then
                return nil, ("falta el nombre de un %s en la solicitud"):format(kind)
            end
            if not name:find(":", 1, true) then name = "minecraft:" .. name end
        end

        local key = kind .. ":" .. (name or "")
        if not totals[key] then
            totals[key] = { kind = kind, name = name, count = 0 }
            order[#order + 1] = key
        end
        totals[key].count = totals[key].count + count
    end

    local list = {}
    for _, key in ipairs(order) do list[#list + 1] = totals[key] end
    return list
end

--- Indica si `list` ya esta en forma canonica (la que produce normalize, sin alias).
-- Es la validacion estricta del lado que RECIBE un manifiesto por rednet.
-- @return boolean
function M.isValid(list)
    if type(list) ~= "table" or #list == 0 then return false end

    local seen = {}
    for _, entry in ipairs(list) do
        if type(entry) ~= "table" or not VALID_KINDS[entry.kind] or not isCount(entry.count) then
            return false
        end

        local name = entry.name
        if entry.kind == "energy" then
            if name ~= nil then return false end
        elseif type(name) ~= "string" or name == "" or not name:find(":", 1, true) then
            return false
        end

        local key = entry.kind .. ":" .. (name or "")
        if seen[key] then return false end
        seen[key] = true
    end
    return true
end

--- Ordena la lista por kind y nombre (orden estable entre computadoras y ciclos).
-- @return table  la misma lista
function M.sort(list)
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then return a.kind < b.kind end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

--- Indica si el manifiesto tiene alguna entrada del kind indicado.
-- @param list table|nil
-- @return boolean
function M.has(list, kind)
    for _, entry in ipairs(list or {}) do
        if entry.kind == kind then return true end
    end
    return false
end

--- Cantidad total de un recurso (0 si no esta o si no hay manifiesto).
-- @param list table|nil
-- @param name string|nil  nil para "energy"
-- @return number
function M.amountOf(list, kind, name)
    local total = 0
    for _, entry in ipairs(list or {}) do
        if entry.kind == kind and entry.name == name then total = total + entry.count end
    end
    return total
end

return M
