-- contractctl.lua
-- Publica a mano una tarea de crafting (los workers son job_script).
--
-- Uso:
--   contractctl post <item> [operaciones] [salida]
--     salida = unidades por crafteo (1); define lo que el worker guarda (task.produces).
--
-- Hace de employer manual: confirma el inicio y acepta el pre-final sin verificar el stock.

local Task = require("task")
local contractNet = require("contract_net")
local recipePlan = require("recipe_plan")
local protocol = require("pitp_protocol")

local args = { ... }
local command = args[1]

if command ~= "post" or not args[2] then
    print("Uso: contractctl post <item> [operaciones] [salida]")
    return
end

local hasRecipes, recipes = pcall(require, "recipes")
if not hasRecipes then error("falta recipes.lua (usa el label miau.producer)", 0) end

local opened, modemError = protocol.openModem()
if not opened then error(modemError, 0) end

local operations = math.max(1, math.floor(tonumber(args[3]) or 1))
local recipe = recipes.crafting[args[2]]
local output = math.max(1, math.floor(tonumber(args[4]) or 1))
local plan, planError = recipePlan.of("crafting", {
    item = args[2], recipe = recipe, operations = operations, output = output,
})
if not plan then error(planError, 0) end

local task = assert(Task.new({
    employerType = "manual",
    capability = "crafting",
    item = args[2],
    recipe = recipe,
    operations = operations,
    requires = plan.requires,
    produces = plan.produces,
}))
print("Convocando " .. task.id)
local ok, err, worker = contractNet.dispatch(task, {
    onStart = function(owner)
        print("Inicio confirmado para la computadora " .. owner)
        return true
    end,
    onTransfer = function(from, to)
        print(("Ownership cedido: %d -> %d"):format(from, to))
    end,
})
if ok then
    print("Completada por la computadora " .. worker)
else
    printError(("Fallo (worker %s): %s"):format(tostring(worker), tostring(err)))
end
