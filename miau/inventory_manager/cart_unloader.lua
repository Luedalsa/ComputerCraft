-- cart_unloader.lua
-- Mete en el slot PITP del jugador el minecart packet que llega al contenedor de la
-- derecha del inventory manager.
--
-- Protocolo PITP (ver common/pitp_config.lua): el storage cluster llena un minecart y lo
-- suelta en la cadena que termina en ese contenedor. Aqui se importa de uno en uno al
-- slot PACKET_SLOT del jugador, que es donde la computadora solicitante lo espera.
-- Mientras ese slot esta ocupado no se importa nada mas.
--
-- El contenedor no genera eventos en ComputerCraft, asi que se revisa cada
-- CART_POLL_INTERVAL segundos.
--
-- Uso: lo arranca startup.lua (o ejecutar `cart_unloader` a mano).

local agent = require("agent")
local config = require("config")
local pitp = require("pitp_config")
local protocol = require("pitp_protocol")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local warned_foreign = nil -- nombre del item no-minecart que ocupa el slot PITP
local cart_since = nil     -- desde cuando (ms) hay un minecart en el slot PITP
local warned_stale = false

--- Item que hay ahora en el slot PITP del jugador (nil si esta libre).
local function itemInPacketSlot(manager)
    -- Advanced Peripherals 0.8: list() devuelve un mapa slot -> item (el item no lleva "slot")
    return manager.list()[pitp.PACKET_SLOT]
end

local function isCart(item)
    return protocol.isPacket(item)
end

--- Importa UN minecart desde CART_SOURCE al slot PITP. Prueba los nombres de registro
-- conocidos porque el paquete puede ser un minecart normal o un minecart contraption de
-- Create; la identidad real la da el display name.
-- @return number  cantidad movida (0 si no hay minecarts)
local function importCart(manager)
    for _, name in ipairs(pitp.CART_ITEMS) do
        local filter = {
            name = name,
            toSlot = pitp.PACKET_SLOT,
            count = 1,
        }
        local ok, moved = pcall(manager.importItem, config.CART_SOURCE, filter)
        if ok and (tonumber(moved) or 0) > 0 then return tonumber(moved) end
    end
    return 0
end

--- Controla el slot PITP.
-- @return boolean  true si hay que esperar (slot ocupado) y no se debe importar nada
local function slotBusy(manager)
    local occupant = itemInPacketSlot(manager)
    if not occupant then
        warned_foreign, cart_since, warned_stale = nil, nil, false
        return false
    end

    if not isCart(occupant) then
        -- Algo que no es un minecart packet ocupa el slot: no se puede usar para PITP
        local label = tostring(occupant.displayName or occupant.name)
        if warned_foreign ~= label then
            print(("Aviso: el slot %d del jugador tiene %s; libera ese slot para PITP")
                :format(pitp.PACKET_SLOT, label))
            warned_foreign = label
        end
        return true
    end

    -- Pedido PITP en curso: se espera a que la computadora solicitante recoja el cart
    cart_since = cart_since or epoch("utc")
    if not warned_stale and (epoch("utc") - cart_since) / 1000 > config.STALE_CART_WARNING then
        print(("Aviso: hay un minecart en el slot %d desde hace mas de %d s; si nadie lo recoge, usa 'pitpctl flush' en una turtle")
            :format(pitp.PACKET_SLOT, config.STALE_CART_WARNING))
        warned_stale = true
    end
    return true
end

--- Un ciclo: intenta pasar un minecart del contenedor de la derecha al jugador.
-- @return number  cantidad de items movidos
local function drain()
    -- Se busca en cada ciclo para tolerar desconexiones/reconexiones
    local manager = agent.peripherals.discover(pitp.PERIPHERAL_TYPES.manager)
    if not manager then
        error("no se encontro el periferico inventory_manager", 0)
    end

    -- getOwner devuelve nil si no hay memory card o el dueno esta desconectado
    if not manager.getOwner() then
        return 0
    end

    if slotBusy(manager) then
        return 0
    end

    local moved = importCart(manager)

    if moved > 0 then
        local occupant = itemInPacketSlot(manager)
        if occupant and not isCart(occupant) then
            print(("Aviso: se movio %s al slot %d, pero no es un %s")
                :format(tostring(occupant.displayName or occupant.name), pitp.PACKET_SLOT,
                    pitp.CART_DISPLAY_NAME))
        else
            print(("Minecart packet -> slot %d del jugador"):format(pitp.PACKET_SLOT))
        end
    end

    return moved
end

print(("cart_unloader activo (origen: %s, slot PITP: %d)"):format(config.CART_SOURCE, pitp.PACKET_SLOT))

while true do
    local run_ok, run_err = pcall(drain)
    if not run_ok then
        print("Error: " .. tostring(run_err))
        sleep(config.CHECK_INTERVAL) -- espera mas si algo falla (ej. periferico desconectado)
    else
        sleep(config.CART_POLL_INTERVAL)
    end
end
