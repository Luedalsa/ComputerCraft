-- recipe_plan.lua
-- Planificador de recetas (lado del employer): convierte una receta en los manifiestos que
-- viajan en la Task, para que el worker no tenga que interpretar el formato del catalogo.
--
--   requires   que sacar del almacenamiento (pedido PITP)
--   produces   que debe quedar al terminar (nil si no se conoce la cantidad de salida)
--
-- Hay un planificador por capability (la categoria de la receta). Para anadir una categoria
-- basta registrarla en PLANNERS; ni task.lua ni contract_net.lua cambian.
--
-- Modulo puro (solo usa manifest.lua): lo cargan employers y workers por igual.
--
-- Uso:
--   local plan, err = recipePlan.of("crafting", {
--       item = "minecraft:comparator", recipe = recipes.crafting["minecraft:comparator"],
--       operations = 4, output = 1,
--   })
--   Task.new({ ..., requires = plan.requires, produces = plan.produces })

local manifest = require("manifest")

local M = {}

local GRID_SLOTS = 9 -- ranuras de la mesa de crafteo

local function isCount(value)
    return type(value) == "number" and value >= 1 and value == math.floor(value)
end

local function produced(item, count)
    return { { kind = "item", name = item, count = count } }
end

-- Cada planificador recibe el spec y devuelve requires, produces  (o nil + error).
local PLANNERS = {}

--- crafting: receta ordenada [posicion 1..9] = item | lista de prioridad de items.
-- Se pide el item preferido (primero de la lista) de cada celda, `operations` veces.
-- `spec.output` (unidades por operacion) es opcional: sin el no se declara `produces`.
function PLANNERS.crafting(spec)
    local requires = {}
    for position, ingredient in pairs(spec.recipe) do
        if not isCount(position) or position > GRID_SLOTS then
            return nil, ("posicion %s fuera de la rejilla (1..%d)"):format(tostring(position), GRID_SLOTS)
        end
        local options = type(ingredient) == "table" and ingredient or { ingredient }
        local preferred = options[1]
        if type(preferred) ~= "string" or preferred == "" then
            return nil, ("la posicion %d no tiene items"):format(position)
        end
        requires[#requires + 1] = { kind = "item", name = preferred, count = spec.operations }
    end
    if #requires == 0 then return nil, "la receta esta vacia" end

    local produces
    if spec.output ~= nil then
        if not isCount(spec.output) then return nil, "output debe ser un entero >= 1" end
        produces = produced(spec.item, spec.output * spec.operations)
    end
    return requires, produces
end

--- Agrega a `requires` una entrada por cada { nombre = cantidad } de `byName`, escalada por
-- el numero de operaciones.
-- @return boolean, string|nil
local function addEntries(requires, kind, byName, operations)
    if byName == nil then return true end
    if type(byName) ~= "table" then return false, ("recipe.%ss debe ser una tabla"):format(kind) end

    for name, amount in pairs(byName) do
        if type(name) ~= "string" or not isCount(amount) then
            return false, ("recipe.%ss: entrada invalida (%s = %s)"):format(kind, tostring(name), tostring(amount))
        end
        requires[#requires + 1] = { kind = kind, name = name, count = amount * operations }
    end
    return true
end

--- compacting: receta { items = { [item] = n }, fluids = { [fluido] = mB }, output = n }.
-- `output` es obligatorio: el worker espera exactamente output * operations unidades.
function PLANNERS.compacting(spec)
    local recipe = spec.recipe
    if not isCount(recipe.output) then return nil, "recipe.output debe ser un entero >= 1" end

    local requires = {}
    local ok, err = addEntries(requires, "item", recipe.items, spec.operations)
    if not ok then return nil, err end
    ok, err = addEntries(requires, "fluid", recipe.fluids, spec.operations)
    if not ok then return nil, err end
    if #requires == 0 then return nil, "la receta no tiene ingredientes" end

    return requires, produced(spec.item, recipe.output * spec.operations)
end

--- Indica si hay un planificador para la capability.
function M.supports(capability)
    return PLANNERS[capability] ~= nil
end

--- Planifica una receta.
-- @param capability string  categoria de la receta ("crafting", "compacting", ...)
-- @param spec table
--   item        string       item a producir
--   recipe      table        receta del catalogo
--   operations  number       veces que se ejecuta la receta
--   output      number|nil   unidades por operacion (solo crafting; en compacting va en la receta)
-- @return table|nil, string|nil  { requires, produces|nil } en forma canonica, o nil + error
function M.of(capability, spec)
    local planner = PLANNERS[capability]
    if not planner then
        return nil, ("recipe_plan: no hay planificador para '%s'"):format(tostring(capability))
    end
    if type(spec) ~= "table" or type(spec.item) ~= "string" or spec.item == "" then
        return nil, "recipe_plan: falta el item"
    end
    if type(spec.recipe) ~= "table" then
        return nil, ("recipe_plan: no hay receta de %s para %s"):format(capability, spec.item)
    end
    if not isCount(spec.operations) then
        return nil, "recipe_plan: operations debe ser un entero >= 1"
    end

    local requires, produces = planner(spec)
    if not requires then
        return nil, ("recipe_plan: %s (%s): %s"):format(spec.item, capability, tostring(produces))
    end

    local plan = {}
    local err
    plan.requires, err = manifest.normalize(requires)
    if not plan.requires then return nil, "recipe_plan: requires: " .. err end
    manifest.sort(plan.requires)

    if produces then
        plan.produces, err = manifest.normalize(produces)
        if not plan.produces then return nil, "recipe_plan: produces: " .. err end
        manifest.sort(plan.produces)
    end
    return plan
end

return M
