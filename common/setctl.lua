-- setctl.lua
-- Controla el set de perifericos desde la turtle.
--
-- Uso:
--   setctl deploy [label] despliega un peripheralset (por defecto config.DEFAULT_SET)
--   setctl collect        recoge el set desplegado
--   setctl status         muestra el estado
--   setctl forget         olvida el estado guardado (si recogiste el set a mano)

local config = require("deployer_config")
local deployer = require("deployer")

local cmd, arg = ...

local function setLabels()
    local labels = {}
    for label in pairs(config.SETS) do labels[#labels + 1] = label end
    table.sort(labels)
    return labels
end

if cmd == "deploy" then
    local label = arg or config.DEFAULT_SET
    local ok, err = deployer.deploy(label)
    if ok then
        print("Set desplegado: " .. label)
    else
        printError(err)
    end

elseif cmd == "collect" then
    local ok, err = deployer.collect()
    if ok then
        print("Set recogido")
    else
        printError(err)
    end

elseif cmd == "status" then
    local s = deployer.status()
    print("Set desplegado: " .. (s.deployed or "ninguno"))
    print("Frente: " .. (s.front or "libre"))
    print(("Redstone %s: %s"):format(config.REDSTONE_SIDE, s.powered and "activa" or "apagada"))
    if s.pickaxe_equipped then
        print("Aviso: el pico figura como equipado (ejecucion interrumpida)")
    end
    print("Sets disponibles: " .. table.concat(setLabels(), ", "))

elseif cmd == "forget" then
    deployer.forget()
    print("Estado olvidado")

else
    print("Uso:")
    print("  setctl deploy [label]")
    print("  setctl collect")
    print("  setctl status")
    print("  setctl forget")
    print("Sets: " .. table.concat(setLabels(), ", "))
end
