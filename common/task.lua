-- task.lua
-- Unidad de trabajo que un employer (coordinador) asigna a un worker.
--
-- Una Task describe QUE hay que hacer y bajo que condiciones; no guarda estado de
-- ejecucion (progreso, resultado), que pertenece a quien la ejecuta. Es autocontenida:
-- incluye la receta y los manifiestos de lo que hay que pedir y producir, asi el worker
-- no depende de tener el mismo catalogo que el employer.
--
-- Estructura (como un mensaje con sobre y cuerpo):
--   envelope  campos comunes a toda tarea: schemaVersion, id, employerId, employerType,
--             term, capability, priority, leaseSeconds, createdAt, peripheralSet, reportTo.
--   payload   campos propios de la capability, segun el esquema registrado con
--             Task.definePayload():
--               retrieve  requires (que sacar del almacenamiento), visited
--               store     contents (que lleva el minecart a guardar), visited
--             y cualquier otra capability es una categoria de receta y usa el payload de
--             receta: item, recipe, operations, requires y produces.
--
--   capability  que sabe hacer el worker que la atiende (el worker la compara en evaluate).
--   requires    manifiesto PITP (ver manifest.lua) de lo que se saca del almacenamiento.
--   produces    manifiesto de lo que debe quedar al terminar (opcional).
--   contents    manifiesto de lo que hay en el minecart que se entrega para guardar.
--   visited     ids de los storage clusters por los que ya paso la orden (evita ciclos).
--   reportTo    { employerId, taskId }: a quien responde el worker cuando la tarea es una
--               cesion de ownership (el cluster B contesta al solicitante original, no al
--               cluster A que lo subasto). Ver contract_net.handoff.
--   schemaVersion versiona el formato del mensaje: durante una actualizacion pueden convivir
--             employers y workers de versiones distintas, y la version permite rechazar lo
--             que no se entiende en vez de ejecutarlo a medias.
--
-- rednet copia las tablas sin metatabla: se envia task:toMessage() y se reconstruye con
-- Task.fromMessage(), que vuelve a validar lo recibido.
--
-- Uso:
--   local plan = assert(recipePlan.of("crafting", {
--       item = "minecraft:comparator", recipe = recipes.crafting["minecraft:comparator"],
--       operations = 4, output = 1,
--   }))
--   local task = assert(Task.new({
--       employerType = "stock_manager",
--       capability = "crafting",
--       item = "minecraft:comparator",
--       recipe = recipes.crafting["minecraft:comparator"],
--       operations = 4,
--       requires = plan.requires,
--       produces = plan.produces,
--   }))
--   rednet.send(workerId, task:toMessage(), protocol)

local manifest = require("manifest")

local Task = {}
Task.__index = Task

local SCHEMA_VERSION = 1
Task.SCHEMA_VERSION = SCHEMA_VERSION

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

local function integerAtLeast(min)
    return function(value) return isInteger(value, min) end
end

local function optional(isValid)
    return function(value, fields) return value == nil or isValid(value, fields) end
end

local function isNonEmptyTable(value)
    return type(value) == "table" and next(value) ~= nil
end

local function isManifest(value)
    return manifest.isValid(value)
end

local function isIdList(value)
    if type(value) ~= "table" then return false end
    for _, id in ipairs(value) do
        if not isInteger(id, 0) then return false end
    end
    return true
end

local function isReportTo(value)
    return type(value) == "table" and isInteger(value.employerId, 0) and isText(value.taskId)
end

--- Identificador unico entre computadoras y reinicios.
local function newId(employerId, createdAt)
    sequence = sequence + 1
    return ("%d-%.0f-%d"):format(employerId, createdAt, sequence)
end

-- Cada propiedad: { nombre, validador(valor, campos), requisito para el error, valor por defecto }
-- El valor por defecto solo lo aplica Task.new; Task.fromMessage exige el mensaje completo.

local ENVELOPE = {
    { "schemaVersion", function(v) return v == SCHEMA_VERSION end, "version " .. SCHEMA_VERSION, SCHEMA_VERSION },
    { "id",            isText,                                      "texto" },
    { "employerId",    integerAtLeast(0),                           "id de computadora" },
    { "employerType",  isText,                                      "texto" },
    { "term",          integerAtLeast(1),                           "entero >= 1", 1 },
    { "capability",    isText,                                      "texto" },
    { "peripheralSet", optional(isText),                            "texto o nil" },
    { "reportTo",      optional(isReportTo),                        "{ employerId, taskId } o nil" },
    { "priority",      integerAtLeast(0),                           "entero >= 0", 0 },
    { "leaseSeconds",  integerAtLeast(1),                           "entero >= 1", DEFAULT_LEASE_SECONDS },
    { "createdAt",     function(v) return type(v) == "number" end,  "numero" },
}

-- Payload de las capabilities que son categorias de receta (la mayoria).
local RECIPE_PAYLOAD = {
    { "item",       isText,                    "texto" },
    { "recipe",     isNonEmptyTable,           "tabla no vacia" },
    { "operations", integerAtLeast(1),         "entero >= 1", 1 },
    { "requires",   isManifest,                "manifiesto { kind, name, count }" },
    { "produces",   optional(isManifest),      "manifiesto { kind, name, count } o nil" },
}

-- Payloads de las capabilities con forma propia.
local PAYLOADS = {
    -- Sacar del almacenamiento lo indicado (la turtle no conoce ningun hash: el ultimo
    -- cluster de la cadena devuelve el del minecart como pre-final).
    retrieve = {
        { "requires", isManifest,           "manifiesto { kind, name, count }" },
        { "visited",  optional(isIdList),   "lista de ids de computadora o nil" },
    },
    -- Guardar el contenido de un minecart. El hash NBT del cart no viaja en la tarea: el
    -- solicitante lo manda al confirmar el inicio, para no ocupar el slot del jugador
    -- mientras dura la subasta. `contents` sirve a los clusters para ofertar.
    store = {
        { "contents", isManifest,           "manifiesto { kind, name, count }" },
        { "visited",  optional(isIdList),   "lista de ids de computadora o nil" },
    },
}

--- Registra el esquema del payload de una capability. Sin registro se usa el de receta.
-- @param capability string
-- @param schema table  lista de { nombre, validador, requisito [, defecto] }
function Task.definePayload(capability, schema)
    assert(isText(capability), "task.definePayload: capability invalida")
    assert(type(schema) == "table", "task.definePayload: schema invalido")
    PAYLOADS[capability] = schema
end

local function payloadOf(capability)
    return PAYLOADS[capability] or RECIPE_PAYLOAD
end

--- Valida `fields` contra el esquema y copia cada propiedad a `self`.
-- @return string|nil  mensaje de error
local function readProperties(self, fields, schema)
    for _, property in ipairs(schema) do
        local name, isValid, requirement = property[1], property[2], property[3]
        local value = fields[name]
        if not isValid(value, fields) then
            return ("task: '%s' invalido (se esperaba %s)"):format(name, requirement)
        end
        self[name] = copy(value)
    end
end

--- Valida y construye la instancia a partir de una tabla con todas las propiedades.
local function build(fields)
    local self = {}
    -- El envelope va primero: de el sale la capability que elige el payload.
    local err = readProperties(self, fields, ENVELOPE)
    if err then return nil, err end
    err = readProperties(self, fields, payloadOf(self.capability))
    if err then return nil, err end
    return setmetatable(self, Task)
end

local function applyDefaults(values, schema)
    for _, property in ipairs(schema) do
        local name, default = property[1], property[4]
        if values[name] == nil and default ~= nil then values[name] = copy(default) end
    end
end

--- Crea una Task nueva (lado del employer).
-- @param fields table
--   employerType  string       tipo de employer, p. ej. "stock_manager"
--   capability    string       "store" o la categoria de la receta (p. ej. "crafting")
--   peripheralSet string|nil   label del peripheralset necesario
--   priority      number|nil   mayor = mas urgente (0)
--   term          number|nil   epoca del employer; sirve como fencing token (1)
--   leaseSeconds  number|nil   plazo del worker antes de que se pueda reasignar (300)
--   reportTo      table|nil    { employerId, taskId } si la tarea cede el ownership de otra
--   payload "retrieve":
--     requires    table        manifiesto de lo que se pide al almacenamiento
--     visited     table|nil    ids de los clusters por los que ya paso la orden
--   payload "store":
--     contents    table        manifiesto de lo que lleva el minecart a guardar
--     visited     table|nil    ids de los clusters por los que ya paso el cart
--   payload de receta:
--     item        string       item a producir
--     recipe      table        receta del catalogo
--     operations  number|nil   veces que se ejecuta la receta (1)
--     requires    table        manifiesto de lo que se pide al almacenamiento (ver recipe_plan.lua)
--     produces    table|nil    manifiesto de lo que debe quedar al terminar
-- schemaVersion, id, employerId y createdAt se generan solos. Los manifiestos admiten los
-- alias de manifest.normalize (type/amount) y se guardan en forma canonica.
-- @return Task|nil, string|nil
function Task.new(fields)
    local values = copy(fields)
    values.schemaVersion = SCHEMA_VERSION
    values.employerId = os.getComputerID()
    values.createdAt = os.epoch("utc")
    values.id = newId(values.employerId, values.createdAt)

    applyDefaults(values, ENVELOPE)
    if isText(values.capability) then applyDefaults(values, payloadOf(values.capability)) end

    for _, name in ipairs({ "requires", "produces", "contents" }) do
        if values[name] ~= nil then
            local list, err = manifest.normalize(values[name])
            if not list then return nil, ("task: '%s' invalido (%s)"):format(name, err) end
            values[name] = list
        end
    end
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
    for _, schema in ipairs({ ENVELOPE, payloadOf(self.capability) }) do
        for _, property in ipairs(schema) do
            message[property[1]] = copy(self[property[1]])
        end
    end
    return message
end

return Task
