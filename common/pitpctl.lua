-- pitpctl.lua
-- Controla el protocolo PITP desde la turtle (ver pitp.lua y pitp_config.lua).
--
-- Uso:
--   pitpctl request <item> <cantidad> [<item> <cantidad> ...]
--                          pide items al almacenamiento y coloca el minecart packet.
--                          Para fluidos usa fluid:<nombre> y para energia `energy`:
--                          pitpctl request iron_ingot 64 fluid:minecraft:water 1000 energy 500
--   pitpctl deposit <item> <cantidad> [<item> <cantidad> ...]
--                          guarda en el almacenamiento el minecart packet que lleva la turtle
--                          (subasta una tarea "store"); los items indican su contenido
--   pitpctl store [filtro] guarda los items de la turtle (solo los que contengan el filtro)
--   pitpctl flush          saca el minecart del slot del jugador y espera a que llegue a la turtle
--   pitpctl inspect        muestra el item del slot del jugador y su hash NBT
--   pitpctl status         muestra el estado de los perifericos y del protocolo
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

--- Imprime una lista normalizada de { kind, name, count }
local function printEntries(entries)
    for _, entry in ipairs(entries) do
        if entry.kind == "energy" then
            print(("  energia x%d"):format(entry.count))
        else
            print(("  %s x%d (%s)"):format(tostring(entry.name), entry.count, entry.kind))
        end
    end
    if #entries == 0 then print("  (nada)") end
end

local function usage()
    print("Uso:")
    print("  pitpctl request <item> <cantidad> [<item> <cantidad> ...]")
    print("                   fluid:<fluido> <cantidad> / energy <cantidad>")
    print("  pitpctl deposit <item> <cantidad> [<item> <cantidad> ...]")
    print("  pitpctl store [filtro]")
    print("  pitpctl flush")
    print("  pitpctl inspect")
    print("  pitpctl status")
end

--- Convierte los argumentos `<item> <cantidad> ...` en una lista de { kind, name, count }.
-- @return table|nil, string|nil
local function parseEntries(name)
    if #args < 3 or (#args - 1) % 2 ~= 0 then
        return nil, ("Cada entrada necesita su cantidad: pitpctl %s <item> <cantidad> ..."):format(name)
    end

    local entries = {}
    for i = 2, #args, 2 do
        local token, countText = args[i], args[i + 1]
        local count = tonumber(countText)
        if not count then return nil, "Cantidad invalida para " .. token .. ": " .. countText end

        local kind, itemName = "item", token
        if token == "energy" then
            kind, itemName = "energy", nil
        elseif token:sub(1, 5) == "item:" then
            kind, itemName = "item", token:sub(6)
        elseif token:sub(1, 6) == "fluid:" then
            kind, itemName = "fluid", token:sub(7)
        end
        entries[#entries + 1] = { kind = kind, name = itemName, count = count }
    end
    return entries
end

if cmd == "request" then
    local entries, perr = parseEntries("request")
    if not entries then
        printError(perr)
        return
    end

    local ok, result, extra = pitp.request(entries)
    if ok then
        print("Pedido entregado:")
        printEntries(result)
        if extra and extra.hash then print("Hash NBT: " .. extra.hash) end
    else
        printError(result)
    end

elseif cmd == "deposit" then
    local entries, perr = parseEntries("deposit")
    if not entries then
        printError(perr)
        return
    end

    local ok, err = pitp.storeCart(entries)
    if ok then
        print("Minecart guardado en el almacenamiento")
    else
        printError(err)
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
        print(("El slot %d del jugador esta vacio"):format(config.PACKET_SLOT))
    else
        print(textutils.serialise(item))
        print("Hash NBT: " .. tostring(item.nbt or "(ninguno)"))
    end

elseif cmd == "status" then
    local s = pitp.status()
    local function yesno(v) return v and "si" or "no" end
    print("Modem: " .. yesno(s.modem))
    print("Inventory manager: " .. yesno(s.manager))
    if s.manager then
        print("Dueno de la memory card: " .. (s.owner and tostring(s.owner) or "(sin memory card o desconectado)"))
    end
    print(("Slot del jugador: %d   Contenedor: %s"):format(s.packet_slot, s.cart_direction))

else
    usage()
end
