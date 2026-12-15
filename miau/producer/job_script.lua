-- job_script.lua
-- Worker del contract net: espera tareas de crafting y las ejecuta.
-- Lo lanza startup.lua (en una pestana de multishell si esta disponible).
--
-- Uso:
--   job_script                       atiende convocatorias
--   job_script <item> [crafteos] [salida]
--                                    fabrica una vez con recipes.lua, sin employer; `salida`
--                                    son las unidades por crafteo (1) y fija lo que se guarda
--
-- Por tarea: pide por PITP el manifiesto task.requires (lo calcula el employer con
-- recipe_plan.lua; PITP lo subasta entre los storage clusters como tarea "retrieve"),
-- coloca los ingredientes en la rejilla 3x3 de la turtle y craftea. Al terminar pasa el
-- resultado al minecart, recoge el cart y actua como employer: subasta una tarea "store"
-- (pitp.storeCart) con task.produces como contenido; al confirmar el inicio deja el cart en
-- el slot del jugador y el storage cluster elegido lo guarda. Cuando el almacenamiento
-- confirma, la tarea termina y el stock manager comprueba que el stock subio.
--
-- Cada celda de la receta recibe CRAFTS items, asi que el pedido escala igual. La rejilla se
-- sigue leyendo de task.recipe: el manifiesto dice QUE pedir, la receta DONDE va cada item.
--
-- La turtle tiene 16 ranuras (4x4) y la rejilla de crafteo es una ventana 3x3 dentro
-- de ellas. Se usa la ventana de arriba a la izquierda; las 7 ranuras que quedan fuera
-- deben estar vacias para que turtle.craft encuentre la receta, asi que solo se usan
-- como aparcamiento temporal (STAGING_SLOT), nunca como almacenamiento permanente.

local agent = require("agent")
local pitp = require("pitp")
local contractNet = require("contract_net")
local protocol = require("pitp_protocol")
local recipePlan = require("recipe_plan")

local args = { ... }

-- Tarea en curso; las fija produce()
local TARGET, CRAFTS

local CRAFTING_TABLE = "minecraft:crafting_table"

-- Posicion de la receta (1..9, como en la mesa de crafteo) -> ranura de la turtle.
-- Ventana 3x3 arriba a la izquierda de la cuadricula 4x4:
--   1 2 3 .        ranuras: 1  2  3  .
--   4 5 6 .                 5  6  7  .
--   7 8 9 .                 9 10 11  .
--   . . . .                 .  .  .  .
local RECIPE_SLOT = { 1, 2, 3, 5, 6, 7, 9, 10, 11 }

-- Ranuras fuera de la ventana 3x3: deben quedar vacias para craftear.
local STAGING_SLOT = 4

-- ------------------------------------------------------------------ receta

--- Normaliza la receta ordenada de recipes.crafting a celdas de la rejilla. Cada celda fija
-- su item preferido (primero de la lista de prioridad): es el que recipe_plan pide al
-- almacenamiento, que entrega exactamente esa entrada.
-- @param recipe table  [posicion 1..9] = item | lista de prioridad de items
-- @return table  lista ordenada de { slot = number, options = { item, ... }, item = string }
local function gridOf(recipe)
    local grid = {}
    for position, spec in pairs(recipe) do
        local slot = RECIPE_SLOT[position]
        assert(slot, ("%s: posicion %s fuera de la rejilla 3x3 (1..9)"):format(TARGET, tostring(position)))
        local options = type(spec) == "table" and spec or { spec }
        assert(#options > 0, ("%s: la posicion %d no tiene items"):format(TARGET, position))
        grid[#grid + 1] = { slot = slot, options = options, item = options[1] }
    end
    assert(#grid > 0, TARGET .. ": la receta esta vacia")
    table.sort(grid, function(a, b) return a.slot < b.slot end)
    return grid
end

-- ------------------------------------------------------------------ rejilla

--- Celdas a las que aun les falta el item indicado.
-- @return table  lista de celdas
local function waitingCells(grid, name, filled)
    local cells = {}
    for _, cell in ipairs(grid) do
        if cell.item == name and filled[cell.slot] < CRAFTS then
            cells[#cells + 1] = cell
        end
    end
    return cells
end

--- Indica si todas las celdas de la receta ya tienen sus CRAFTS items.
local function isComplete(grid, filled)
    for _, cell in ipairs(grid) do
        if filled[cell.slot] < CRAFTS then return false end
    end
    return true
end

--- Deja vacia la ranura de aparcamiento. Si tiene sobrantes, los devuelve al buffer:
-- cualquier item fuera de la ventana 3x3 impediria que turtle.craft encuentre la receta.
-- @return boolean, string|nil
local function clearStaging()
    if agent.inventory.detail(STAGING_SLOT) == nil then return true end
    local ok, err = agent.inventory.pushToBuffer(STAGING_SLOT)
    if not ok then
        return false, ("no se pudo devolver al buffer el sobrante de la ranura %d: %s")
            :format(STAGING_SLOT, tostring(err))
    end
    return true
end

--- Saca stacks del buffer y los reparte en las celdas de la rejilla hasta completarla.
-- @return boolean, string|nil
local function fillGrid(grid)
    local filled = {}
    for _, cell in ipairs(grid) do filled[cell.slot] = 0 end

    while not isComplete(grid, filled) do
        local ok, err = clearStaging()
        if not ok then return false, err end

        ok, err = agent.inventory.pullFromBuffer(nil, STAGING_SLOT)
        if not ok then
            return false, "no se pudo sacar del buffer: " .. tostring(err)
        end

        local detail = agent.inventory.detail(STAGING_SLOT)
        if not detail then
            return false, "el buffer no devolvio ningun item"
        end

        local cells = waitingCells(grid, detail.name, filled)
        if #cells == 0 then
            return false, ("el buffer devolvio %s, que no es un ingrediente de %s")
                :format(detail.name, TARGET)
        end

        for _, cell in ipairs(cells) do
            local missing = CRAFTS - filled[cell.slot]
            filled[cell.slot] = filled[cell.slot] + agent.inventory.transfer(STAGING_SLOT, cell.slot, missing)
        end
    end

    -- Puede quedar un sobrante si el almacen entrego mas de lo pedido: se devuelve al
    -- buffer para que la ventana 3x3 quede limpia antes de craftear.
    return clearStaging()
end

-- ------------------------------------------------------------------ programa

--- Fabrica `operations` veces la receta. Lanza error si algo falla.
-- @param requires table  manifiesto PITP de lo que hay que pedir (task.requires)
-- @param produces table  manifiesto de lo que queda en el minecart (task.produces)
local function produce(item, recipe, operations, requires, produces)
    TARGET, CRAFTS = item, operations
    local grid = gridOf(recipe)
    local request = requires
    print(("producer: %s x%d (%d item(s) en la receta)"):format(TARGET, CRAFTS, #request))

    -- La mesa se equipa ANTES de pedir y de vaciar el inventario: asi no ocupa una ranura
    -- durante el pedido ni acaba en el buffer. Si ya estaba equipada se deja como estaba.
    local equipped = agent.tool.equipped("right")
    local equippedByUs = false
    if not (equipped and equipped.name == CRAFTING_TABLE) then
        local tableSlot = agent.inventory.findSlot(CRAFTING_TABLE)
        if not tableSlot then
            error("falta " .. CRAFTING_TABLE .. " en el inventario y no esta equipada", 0)
        end
        local eok, eerr = agent.tool.equipFromSlot("right", tableSlot)
        if not eok then error("no se pudo equipar la mesa de crafteo: " .. tostring(eerr), 0) end
        equippedByUs = true
    end

    local ok, err = pitp.request(request)
    if not ok then
        error(("no se pudieron pedir los ingredientes de %s: %s"):format(TARGET, tostring(err)), 0)
    end

    ok, err = agent.inventory.flush()
    if not ok then error("no se pudo vaciar el inventario en el buffer: " .. tostring(err), 0) end

    ok, err = fillGrid(grid)
    if not ok then error(("no se pudo llenar la rejilla de %s: %s"):format(TARGET, tostring(err)), 0) end

    ok, err = agent.actuator.craft(CRAFTS, STAGING_SLOT)
    if not ok then error(("no se pudo craftear %s: %s"):format(TARGET, tostring(err)), 0) end
    print(("producer: %s x%d en la ranura %d"):format(TARGET, CRAFTS, STAGING_SLOT))

    if equippedByUs then
        local free = agent.inventory.findEmptySlot()
        if free then
            agent.tool.unequipIntoSlot("right", free)
        else
            print("producer: inventario lleno, la mesa de crafteo queda equipada")
        end
    end

    -- El resultado del crafteo va al minecart (buffer); despues se recoge el cart y se le
    -- entrega al jugador en el slot PITP.
    local pushed, perr = agent.inventory.pushToBuffer(STAGING_SLOT)
    if not pushed then error(("no se pudo pasar %s al minecart: %s"):format(TARGET, tostring(perr)), 0) end

    ok, err = agent.inventory.unflush()
    if not ok then error("no se pudo recuperar el inventario del buffer: " .. tostring(err), 0) end

    ok, err = agent.actuator.collectMinecartPacket()
    if not ok then error(("no se pudo recoger el minecart packet: %s"):format(tostring(err)), 0) end

    -- Guardado: subasta una tarea "store"; el cart se envia al slot del jugador al confirmar
    -- el inicio y termina cuando el ultimo storage cluster confirma el pre-final.
    ok, err = pitp.storeCart(produces)
    if not ok then error(("no se pudo guardar el minecart de %s: %s"):format(TARGET, tostring(err)), 0) end
    print("producer: minecart guardado en el almacen")
end

if args[1] then
    local recipe = require("recipes").crafting[args[1]]
    assert(recipe, ("recipes.crafting[%s] no existe"):format(args[1]))
    local operations = math.max(1, math.floor(tonumber(args[2]) or 1))
    local output = math.max(1, math.floor(tonumber(args[3]) or 1))
    -- Sin employer: el pedido se planifica aqui con el mismo modulo que usaria el employer.
    local plan = assert(recipePlan.of("crafting", {
        item = args[1], recipe = recipe, operations = operations, output = output,
    }))
    produce(args[1], recipe, operations, plan.requires, plan.produces)
    return
end

assert(protocol.openModem())

-- Fail-stop: tras un fallo la turtle puede quedar con items o un minecart a medias,
-- asi que deja de ofertar hasta que se revise y se reinicie.
local faulted = false

print("producer: esperando tareas...")
contractNet.serve({
    evaluate = function(task)
        if faulted or task.capability ~= "crafting" or not task.produces then return nil end
        -- Mas ranuras libres = menor costo
        return -agent.inventory.emptySlotCount()
    end,
    execute = function(task)
        if not task.produces then
            return false, "la tarea no declara produces: no se sabe que guardar"
        end
        local ok, err = pcall(produce, task.item, task.recipe, task.operations, task.requires, task.produces)
        if not ok then
            faulted = true
            printError(tostring(err))
            printError("producer: fuera de servicio; revisa la turtle y reiniciala")
        end
        return ok, not ok and tostring(err) or nil
    end,
    onFinal = function(task, final)
        if final and final.ok then
            print("producer: " .. task.item .. " confirmado por el stock manager")
        else
            printError(("producer: %s sin confirmar (%s)"):format(task.item, tostring(final and final.error)))
        end
    end,
})
