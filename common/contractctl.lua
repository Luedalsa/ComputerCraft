-- contractctl.lua
-- Publica a mano una tarea de crafting (los workers son job_script).
--
-- Uso:
--   contractctl post <item> [operaciones]

local Task = require("task")
local contractNet = require("contract_net")
local protocol = require("pitp_protocol")

local args = { ... }
local command = args[1]

if command ~= "post" or not args[2] then
    print("Uso: contractctl post <item> [operaciones]")
    return
end

local hasRecipes, recipes = pcall(require, "recipes")
if not hasRecipes then error("falta recipes.lua (usa el label miau.producer)", 0) end

local opened, modemError = protocol.openModem()
if not opened then error(modemError, 0) end

local task = assert(Task.new({
    employerType = "manual",
    kind = "crafting",
    item = args[2],
    recipe = recipes.crafting[args[2]],
    operations = tonumber(args[3]),
}))
print("Convocando " .. task.id)
local ok, err, worker = contractNet.dispatch(task)
if ok then
    print("Completada por la computadora " .. worker)
else
    printError(("Fallo (worker %s): %s"):format(tostring(worker), tostring(err)))
end
