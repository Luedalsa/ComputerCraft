-- printerctl.lua
-- CLI de printer.lua: construye impresoras de perifericos desde los blueprints (.nbt).
--
-- Uso:
--   printerctl list               blueprints disponibles en el repositorio (via GitHub)
--   printerctl plan <blueprint>   muestra capas, ruta y material sin mover la turtle
--   printerctl build <blueprint>  construye (la turtle debe estar en config.START)
--                                 si hay una construccion interrumpida, la retoma
--   printerctl status             construccion en curso (checkpoint)
--   printerctl forget             olvida el checkpoint (empezar de cero)

local config = require("printer_config")
local printer = require("printer")

local cmd, name = ...

local function usage()
    print("Uso:")
    print("  printerctl list")
    print("  printerctl plan <blueprint>")
    print("  printerctl build <blueprint>")
    print("  printerctl status")
    print("  printerctl forget")
end

--- Dibuja cada capa vista desde arriba: filas = z, columnas = x ('#' ocupado, '.' aire).
local function printLayers(bp)
    for y = bp.size.y - 1, 0, -1 do
        print(("capa y=%d"):format(y))
        for z = 0, bp.size.z - 1 do
            local row = {}
            for x = 0, bp.size.x - 1 do
                local occupied = bp.occupied[x .. "," .. y .. "," .. z]
                row[#row + 1] = occupied and "#" or "."
            end
            print("  " .. table.concat(row))
        end
    end
end

if cmd == "list" then
    local names = printer.list()
    if #names == 0 then
        print("No hay blueprints disponibles en " .. config.BLUEPRINT_DIR)
    end
    for _, n in ipairs(names) do print("  " .. n) end

elseif cmd == "status" then
    local state = printer.checkpoint()
    if state then
        print(("En curso: %s, %d/%d pasos"):format(tostring(state.blueprint), state.completed, state.total or 0))
    else
        print("No hay ninguna construccion en curso")
    end

elseif cmd == "forget" then
    printer.forget()
    print("Checkpoint borrado")

elseif (cmd == "plan" or cmd == "build") and name then
    if cmd == "plan" then
        local ok, bp = pcall(printer.load, name)
        if not ok then printError(bp) return end
        local plan, err = printer.plan(bp)
        if not plan then printError(err) return end
        print(("%s: %dx%dx%d, %d deployers"):format(bp.name, bp.size.x, bp.size.y, bp.size.z, #plan.steps))
        print(("Deployers con facing=%s via placeBlock, ~%d movimientos, combustible >= %d")
            :format(config.DEPLOYER_FACING, plan.moves, plan.moves + config.FUEL_MARGIN))
        printLayers(bp)
    else
        local ok, result = printer.build(name)
        if ok then
            print(("Listo: %d colocados, %d ya estaban, %d movimientos")
                :format(result.placed, result.skipped, result.moves))
        else
            printError(result)
        end
    end

else
    usage()
end
