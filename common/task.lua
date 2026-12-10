-- task.lua
-- Unidad de trabajo que un employer (coordinador) asigna a un worker.
--
-- Una Task describe QUE hay que hacer y bajo que condiciones; no guarda estado de
-- ejecucion (progreso, resultado), que pertenece a quien la ejecuta. Es autocontenida:
-- incluye la receta, asi el worker no depende de tener el mismo catalogo que el employer.
--
-- rednet copia las tablas sin metatabla: se envia task:toMessage() y se reconstruye con
-- Task.fromMessage(), que vuelve a validar lo recibido.
--
-- Uso:
--   local task = assert(Task.new({
--       employerType = "stock_manager",
--       kind = "crafting",
--       item = "minecraft:comparator",
--       recipe = recipes.crafting["minecraft:comparator"],
--       operations = 4,
--   }))
--   rednet.send(workerId, task:toMessage(), protocol)

local Task = {}
Task.__index = Task

local DEFAULT_LEASE_SECONDS = 300

local sequence = 0

--- Copia profunda, para que la Task no comparta tablas con el catalogo ni con el mensaje.
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end

local function isText(value)
    return type(value) == "string" and value ~= ""
end

local function isInteger(value, min)
    return type(value) == "number" and value == math.floor(value) and value >= min
end

--- Identificador unico entre computadoras y reinicios.
local function newId(employerId, createdAt)
    sequence = sequence + 1
    return ("%d-%.0f-%d"):format(employerId, createdAt, sequence)
end

-- Propiedades de una Task: { nombre, validador, requisito para el mensaje de error }
local SCHEMA = {
    { "id",            isText,                                        "texto" },
    { "employerId",    function(v) return isInteger(v, 0) end,        "id de computadora" },
    { "employerType",  isText,                                        "texto" },
    { "term",          function(v) return isInteger(v, 1) end,        "entero >= 1" },
    { "kind",          isText,                                        "texto" },
    { "item",          function(v, f) return isText(v) or (v == nil and f.kind == "store") end, "texto" },
    { "recipe",        function(v, f)
        return (type(v) == "table" and next(v) ~= nil) or (v == nil and f.kind == "store")
    end, "tabla no vacia" },
    { "cartHash",      function(v, f) return isText(v) or (v == nil and f.kind ~= "store") end, "hash NBT" },
    { "operations",    function(v) return isInteger(v, 1) end,        "entero >= 1" },
    { "peripheralSet", function(v) return v == nil or isText(v) end,  "texto o nil" },
    { "priority",      function(v) return isInteger(v, 0) end,        "entero >= 0" },
    { "leaseSeconds",  function(v) return isInteger(v, 1) end,        "entero >= 1" },
    { "createdAt",     function(v) return type(v) == "number" end,    "numero" },
}

--- Valida y construye la instancia a partir de una tabla con todas las propiedades.
local function build(fields)
    local self = {}
    for _, property in ipairs(SCHEMA) do
        local name, isValid, requirement = property[1], property[2], property[3]
        local value = fields[name]
        if not isValid(value, fields) then
            return nil, ("task: '%s' invalido (se esperaba %s)"):format(name, requirement)
        end
        self[name] = copy(value)
    end
    return setmetatable(self, Task)
end

--- Crea una Task nueva (lado del employer).
-- @param fields table
--   employerType  string       tipo de employer, p. ej. "stock_manager"
--   kind          string       categoria de la receta (p. ej. "crafting") o "store"
--   item          string       item a producir (no en "store")
--   recipe        table        receta de recipes[kind][item] (no en "store")
--   cartHash      string       hash NBT del minecart a guardar (solo "store")
--   operations    number|nil   veces que se ejecuta la receta (1)
--   peripheralSet string|nil   label del peripheralset necesario
--   priority      number|nil   mayor = mas urgente (0)
--   term          number|nil   epoca del employer; sirve como fencing token (1)
--   leaseSeconds  number|nil   plazo del worker antes de que se pueda reasignar (300)
-- id, employerId y createdAt se generan solos.
-- @return Task|nil, string|nil
function Task.new(fields)
    local values = copy(fields)
    values.employerId = os.getComputerID()
    values.createdAt = os.epoch("utc")
    values.id = newId(values.employerId, values.createdAt)
    values.operations = values.operations or 1
    values.priority = values.priority or 0
    values.term = values.term or 1
    values.leaseSeconds = values.leaseSeconds or DEFAULT_LEASE_SECONDS
    return build(values)
end

--- Reconstruye una Task recibida por rednet (lado del worker). Conserva id y createdAt.
-- @return Task|nil, string|nil
function Task.fromMessage(message)
    if type(message) ~= "table" then
        return nil, "task: el mensaje no es una tabla"
    end
    return build(message)
end

--- Tabla plana, sin metatabla, lista para enviarse por rednet.
function Task:toMessage()
    local message = {}
    for _, property in ipairs(SCHEMA) do
        message[property[1]] = copy(self[property[1]])
    end
    return message
end

return Task
