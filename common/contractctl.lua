-- contractctl.lua
-- Prueba manual del contract net.
--
-- Uso:
--   contractctl work                        esta turtle atiende convocatorias
--   contractctl post <item> [operaciones]   publica una tarea de crafting y espera

local Task = require("task")
local contractNet = require("contract_net")
local agent = require("agent")
local protocol = require("pitp_protocol")

local args = { ... }
local command = args[1]

if command ~= "work" and not (command == "post" and args[2]) then
    print("Uso: contractctl work | post <item> [operaciones]")
    return
end

local hasRecipes, recipes = pcall(require, "recipes")
if not hasRecipes then error("falta recipes.lua (usa el label miau.producer)", 0) end

local opened, modemError = protocol.openModem()
if not opened then error(modemError, 0) end

if command == "post" then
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
    return
end

print("Esperando convocatorias...")
contractNet.serve({
    evaluate = function(task)
        if task.kind ~= "crafting" or not recipes.crafting[task.item]
            or not shell.resolveProgram("job_script") then
            return nil
        end
        -- Falla si no es una turtle. Mas ranuras libres = menor costo.
        local isTurtle, free = pcall(agent.inventory.emptySlotCount)
        return isTurtle and -free or nil
    end,
    execute = function(task)
        print(("Ejecutando %s x%d"):format(task.item, task.operations))
        -- job_script usa su propio catalogo, no task.recipe.
        local ok = shell.run("job_script", task.item, tostring(task.operations))
        return ok, not ok and "job_script fallo" or nil
    end,
})
