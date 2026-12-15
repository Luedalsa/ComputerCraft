-- pitp_protocol.lua
-- Utilidades comunes del protocolo PITP: apertura del modem y deteccion de minecart
-- packets. La lista pedida es un manifiesto (manifest.lua). La coordinacion entre nodos son
-- tareas de contract_net (ver pitp.lua y storage_cluster/job_script.lua).
-- No toca la turtle directamente (todo pasa por agent.lua) ni decide como se mueven
-- los items: eso lo hacen pitp.lua (lado solicitante) y storage_cluster/cluster.lua.

local config = require("pitp_config")
local agent = require("agent")
local manifest = require("manifest")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local rednet = assert(rawget(_G, "rednet"), "rednet no disponible")

local M = {}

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

--- Normaliza y agrupa la lista pedida (ver manifest.lua para el formato). Se conserva aqui
-- porque es el vocabulario del protocolo PITP.
-- @return table|nil, string|nil  lista de { kind, name, count } sin repetidos
M.normalizeEntries = manifest.normalize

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
