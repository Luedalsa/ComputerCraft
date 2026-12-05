-- setctl.lua
-- Controla el set de perifericos desde la turtle.
--
-- Uso:
--   setctl deploy [set]   despliega un set (por defecto config.DEFAULT_SET)
--   setctl collect        recoge el set desplegado
--   setctl status         muestra el estado
--   setctl forget         olvida el estado guardado (si recogiste el set a mano)

local config = require("deployer_config")
local deployer = require("deployer")

local cmd, arg = ...

local function setIds()
    local ids = {}
    for id in pairs(config.SETS) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

if cmd == "deploy" then
    local setId = arg or config.DEFAULT_SET
    local ok, err = deployer.deploy(setId)
    if ok then
        print("Set desplegado: " .. setId)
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
    print("Sets disponibles: " .. table.concat(setIds(), ", "))

elseif cmd == "forget" then
    deployer.forget()
    print("Estado olvidado")

else
    print("Uso:")
    print("  setctl deploy [set]")
    print("  setctl collect")
    print("  setctl status")
    print("  setctl forget")
    print("Sets: " .. table.concat(setIds(), ", "))
end
