-- pitp_protocol.lua
-- Utilidades comunes del protocolo PITP sobre rednet: apertura del modem, envio de la
-- solicitud, espera de la respuesta y validacion/normalizacion de la lista pedida.
-- No toca la turtle directamente (todo pasa por agent.lua) ni decide como se mueven
-- los items: eso lo hacen pitp.lua (lado solicitante) y storage_cluster/server.lua.

local config = require("pitp_config")
local agent = require("agent")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")
local computerId = assert(rawget(os, "getComputerID"), "os.getComputerID no disponible")
local rednet = assert(rawget(_G, "rednet"), "rednet no disponible")

local M = {}

M.REQUEST = "pitp.request"
M.RESPONSE = "pitp.response"

local function now()
    return epoch("utc") / 1000
end

local seeded = false

--- Identificador unico de solicitud (para emparejar la respuesta con su peticion).
-- @return string
function M.newRequestId()
    if not seeded then
        math.randomseed(epoch("utc") + computerId() * 7919)
        seeded = true
    end
    return ("%d-%d-%06d"):format(computerId(), epoch("utc"), math.random(0, 999999))
end

--- Abre TODOS los modems visibles para rednet (cableados e inalambricos). Una computadora
-- puede tener un wired modem para ver el vault/PSI y otro inalambrico para hablar con los
-- solicitantes; abrir solo el primero que aparezca puede dejar el servicio inalcanzable.
-- Se puede llamar varias veces: los que ya estan abiertos no se vuelven a abrir.
-- @return boolean, string|nil  ok + nombres fisicos abiertos separados por coma, o false + error
function M.openModem()
    local found = agent.peripherals.discoverAll(config.PERIPHERAL_TYPES.modem)
    if #found == 0 then return false, "no se encontro ningun modem" end

    local opened, lastErr = {}, nil
    for _, modem in ipairs(found) do
        local name = modem.name
        if rednet.isOpen and rednet.isOpen(name) then
            opened[#opened + 1] = name
        else
            -- rednet.open no devuelve nada: lanza excepcion si el modem no se puede abrir.
            local called, err = pcall(rednet.open, name)
            -- Otra parte del programa pudo abrirlo ya; eso no es un fallo para nosotros.
            if called or tostring(err):lower():find("already open", 1, true) then
                opened[#opened + 1] = name
            else
                lastErr = "rednet.open(" .. tostring(name) .. "): " .. tostring(err)
            end
        end
    end

    if #opened == 0 then return false, lastErr end
    return true, table.concat(opened, ",")
end

--- Envia un mensaje al storage: a su hostname si esta configurado y localizable, o por
-- difusion. Devuelve ok + destinatario (id o nil si fue difusion).
-- @param message table
-- @return boolean, number|nil, string|nil
function M.sendRequest(message)
    local hostname = config.STORAGE_HOSTNAME
    if hostname and hostname ~= "" then
        local ok, target = pcall(rednet.lookup, config.PROTOCOL, hostname)
        if ok and target then
            local sent, err = rednet.send(target, message, config.PROTOCOL)
            if not sent then return false, nil, "rednet.send: " .. tostring(err) end
            return true, target
        end
        print(("Aviso: no se encontro '%s' en rednet; se difunde la solicitud"):format(hostname))
    end

    local sent, err = rednet.broadcast(message, config.PROTOCOL)
    if not sent then return false, nil, "rednet.broadcast: " .. tostring(err) end
    return true, nil
end

--- Espera la respuesta (`pitp.response`) con el id indicado.
-- @param id string
-- @param timeout number|nil  segundos (por defecto config.REQUEST_TIMEOUT)
-- @return table|nil, string|nil  respuesta, o nil + error
function M.receiveResponse(id, timeout)
    local deadline = now() + (timeout or config.REQUEST_TIMEOUT)
    while now() < deadline do
        local _sender, message = rednet.receive(config.PROTOCOL, config.POLL_INTERVAL)
        if type(message) == "table"
            and message.type == M.RESPONSE
            and message.id == id then
            return message
        end
    end
    return nil, "tiempo agotado esperando la respuesta del storage"
end

local VALID_KINDS = {
    item = true,
    fluid = true,
    energy = true,
}

--- Normaliza y agrupa la lista pedida. Acepta entradas:
--   { kind = "item",  name = "mod:item",  count = n }  (kind por defecto "item")
--   { kind = "fluid", name = "mod:fluid", count = n }
--   { kind = "energy",                    count = n }
-- Tambien acepta `type` en lugar de `kind` y `amount` en lugar de `count`.
-- Los nombres sin namespace se toman como minecraft:.
-- @return table|nil, string|nil  lista de { kind, name, count } sin repetidos
function M.normalizeEntries(entries)
    if type(entries) ~= "table" or #entries == 0 then
        return nil, "la solicitud esta vacia"
    end

    local totals, order = {}, {}
    for _, entry in ipairs(entries) do
        if type(entry) ~= "table" then return nil, "hay una entrada que no es una tabla" end

        local kind = entry.kind or entry.type or "item"
        if not VALID_KINDS[kind] then
            return nil, "tipo desconocido en la solicitud: " .. tostring(kind)
        end

        local count = tonumber(entry.count or entry.amount)
        if not count or count < 1 or count ~= math.floor(count) then
            return nil, ("cantidad invalida para %s"):format(tostring(entry.name or kind))
        end

        local name
        if kind ~= "energy" then
            name = entry.name
            if type(name) ~= "string" or name == "" then
                return nil, ("falta el nombre de un %s en la solicitud"):format(kind)
            end
            if not name:find(":", 1, true) then name = "minecraft:" .. name end
        end

        local key = kind .. ":" .. (name or "")
        if not totals[key] then
            totals[key] = { kind = kind, name = name, count = 0 }
            order[#order + 1] = key
        end
        totals[key].count = totals[key].count + count
    end

    local list = {}
    for _, key in ipairs(order) do list[#list + 1] = totals[key] end
    return list
end

--- Indica si el nombre de registro es uno de los candidatos de minecart packet.
-- @param name string|nil
-- @return boolean
function M.isPacketName(name)
    for _, candidate in ipairs(config.CART_ITEMS) do
        if name == candidate then return true end
    end
    return false
end

--- Quita los corchetes que Advanced Peripherals anade al nombre visible de los items con
-- nombre personalizado. Su list() usa getDisplayName() (toHoverableText en 1.21), que
-- devuelve "[nombre]", mientras que CC:T (turtle.getItemDetail) devuelve "nombre".
-- @param name string|nil
-- @return string|nil
local function plainDisplayName(name)
    if type(name) ~= "string" then return name end
    local inner = name:match("^%[(.*)%]$")
    return inner or name
end

--- Indica si el item es un minecart packet. La identidad principal es el display name;
-- el nombre de registro solo se usa como respaldo cuando el detalle no trae displayName.
-- @param item table|nil
-- @return boolean
function M.isPacket(item)
    if type(item) ~= "table" then return false end
    if item.displayName ~= nil then
        -- Se normalizan los dos lados para que config.CART_DISPLAY_NAME funcione igual
        -- escrito con o sin corchetes.
        return plainDisplayName(item.displayName)
            == plainDisplayName(config.CART_DISPLAY_NAME)
    end
    return M.isPacketName(item.name)
end

--- Compara dos hashes NBT (sin distinguir mayusculas/minusculas).
-- @return boolean
function M.sameHash(a, b)
    if a == nil or b == nil then return false end
    return tostring(a):lower() == tostring(b):lower()
end

return M
