-- pitpctl.lua
-- Controla el protocolo PITP desde la turtle (ver pitp.lua y pitp_config.lua).
--
-- Uso:
--   pitpctl request <item> <cantidad> [<item> <cantidad> ...] [--collect]
--                          pide items al almacenamiento; --collect recoge el set al terminar
--   pitpctl store [filtro] guarda los items de la turtle (solo los que contengan el filtro)
--   pitpctl flush          manda al hopper el paquete que haya en el slot del jugador
--   pitpctl inspect        muestra el item del slot del jugador y la direccion detectada
--   pitpctl status         muestra el estado de los perifericos
--
-- Los items sin namespace se toman como minecraft:  (iron_ingot = minecraft:iron_ingot)

local config = require("pitp_config")
local pitp = require("pitp")

local args = { ... }
local cmd = args[1]

--- Imprime { nombre = cantidad } ordenado por nombre
local function printCounts(counts)
    local names = {}
    for name in pairs(counts) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        print(("  %s x%d"):format(name, counts[name]))
    end
    if #names == 0 then print("  (nada)") end
end

local function usage()
    print("Uso:")
    print("  pitpctl request <item> <cantidad> [<item> <cantidad> ...] [--collect]")
    print("  pitpctl store [filtro]")
    print("  pitpctl flush")
    print("  pitpctl inspect")
    print("  pitpctl status")
end

if cmd == "request" then
    local items, collect = {}, false
    local rest = {}
    for i = 2, #args do
        if args[i] == "--collect" then
            collect = true
        else
            rest[#rest + 1] = args[i]
        end
    end
    if #rest == 0 or #rest % 2 ~= 0 then
        printError("Cada item necesita su cantidad: pitpctl request <item> <cantidad> ...")
        return
    end
    for i = 1, #rest, 2 do
        local count = tonumber(rest[i + 1])
        if not count then
            printError("Cantidad invalida para " .. rest[i] .. ": " .. rest[i + 1])
            return
        end
        items[#items + 1] = { name = rest[i], count = count }
    end

    local ok, result, warning = pitp.request(items, { collect = collect })
    if ok then
        print("Recibido:")
        printCounts(result)
        if warning then printError(warning) end
    else
        printError(result)
    end

elseif cmd == "store" then
    local ok, result, partial = pitp.store(args[2])
    if ok then
        print("Guardado:")
        printCounts(result)
    else
        printError(result)
        if partial and next(partial) then
            print("Guardado hasta el fallo:")
            printCounts(partial)
        end
    end

elseif cmd == "flush" then
    local ok, msg = pitp.flush()
    if ok then print(msg) else printError(msg) end

elseif cmd == "inspect" then
    local item, err = pitp.inspect()
    if err then
        printError(err)
    elseif not item then
        print(("El slot %d del jugador esta vacio"):format(config.PACKAGE_SLOT))
    else
        print(textutils.serialise(item))
        print("Direccion detectada: " .. (pitp.packageAddress(item) or "(ninguna)"))
    end

elseif cmd == "status" then
    local s = pitp.status()
    local function yesno(v) return v and "si" or "no" end
    print("Set desplegado: " .. (s.deployed or "ninguno"))
    print("Redstone requester: " .. yesno(s.requester))
    print("Stock ticker: " .. yesno(s.ticker))
    print("Inventory manager: " .. yesno(s.manager))
    if s.manager then
        print("Dueno de la memory card: " .. (s.owner and tostring(s.owner) or "(sin memory card o desconectado)"))
    end
    print(("Slot del jugador: %d   Hopper: %s"):format(config.PACKAGE_SLOT, config.HOPPER_DIRECTION))

else
    usage()
end
