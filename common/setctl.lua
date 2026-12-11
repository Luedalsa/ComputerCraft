-- setctl.lua
-- Controla el set de perifericos desde la turtle.
--
-- Uso:
--   setctl deploy [label] despliega un peripheralset (por defecto config.DEFAULT_SET)
--   setctl collect        recoge el set desplegado
--   setctl status         muestra el estado, la pose y la temperatura de los accesos
--   setctl heat <acceso>  calienta un acceso: set, packet, items o fluids
--   setctl cool <acceso>  enfria un acceso: set, items o fluids (packet no se enfria)
--   setctl resync <y> <r> declara la pose real de la turtle (si quedo incierta)
--   setctl forget         olvida el estado guardado (si recogiste el set a mano)

local config = require("deployer_config")
local deployer = require("deployer")
local agent = require("agent")

local cmd, arg, arg2 = ...

-- Nombre corto del acceso -> pasarela del agente (en el orden en que se listan)
local ACCESS_NAMES = { "set", "packet", "items", "fluids" }
local ACCESS_BY_NAME = {
    set = agent.access.set,
    packet = agent.access.packet,
    items = agent.access.itemBuffer,
    fluids = agent.access.fluidBuffer,
}

local function setLabels()
    local labels = {}
    for label in pairs(config.SETS) do labels[#labels + 1] = label end
    table.sort(labels)
    return labels
end

local function temperature(gateway)
    return gateway.hot and "caliente" or "frio"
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
    local pose = agent.pose
    print(("Pose: y=%d r=%d (epoch %d)%s"):format(pose.y, pose.r, pose.epoch,
        pose.uncertain and " INCIERTA: usa setctl resync <y> <r>" or ""))
    local temperatures = {}
    for _, name in ipairs(ACCESS_NAMES) do
        temperatures[#temperatures + 1] = name .. "=" .. temperature(ACCESS_BY_NAME[name])
    end
    print("Accesos: " .. table.concat(temperatures, " "))
    print("Sets disponibles: " .. table.concat(setLabels(), ", "))

elseif cmd == "heat" or cmd == "cool" then
    local gateway = ACCESS_BY_NAME[arg]
    if not gateway then
        printError("acceso desconocido; usa: " .. table.concat(ACCESS_NAMES, ", "))
    elseif not gateway[cmd] then
        printError(("el acceso %s no tiene %s()"):format(arg, cmd))
    else
        local ok, err = gateway[cmd]()
        if ok then
            print(("Acceso %s: %s"):format(arg, temperature(gateway)))
        else
            printError(err)
        end
    end

elseif cmd == "resync" then
    local ok, err = pcall(agent.pose.resync, tonumber(arg), tonumber(arg2))
    if ok then
        print(("Pose declarada: y=%d r=%d"):format(agent.pose.y, agent.pose.r))
    else
        printError(err)
    end

elseif cmd == "forget" then
    deployer.forget()
    print("Estado olvidado")

else
    print("Uso:")
    print("  setctl deploy [label]")
    print("  setctl collect")
    print("  setctl status")
    print("  setctl heat <set|packet|items|fluids>")
    print("  setctl cool <set|items|fluids>")
    print("  setctl resync <y> <r>")
    print("  setctl forget")
    print("Sets: " .. table.concat(setLabels(), ", "))
end
