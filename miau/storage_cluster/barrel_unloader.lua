-- barrel_unloader.lua
-- Vacia el barril que esta sobre el inventory manager hacia el inventario del
-- jugador cada vez que recibe items.
--
-- Protocolo PITP (ver common/pitp_config.lua): los paquetes del barril no se
-- importan sueltos, sino de uno en uno al slot PACKAGE_SLOT del jugador, que es
-- donde la turtle que los pidio los espera. Mientras ese slot esta ocupado no se
-- importa nada mas, para que ningun otro paquete se cuele en un slot cualquiera.
--
-- Los barriles no generan eventos en ComputerCraft, asi que se revisa cada
-- BARREL_POLL_INTERVAL segundos. importItem con filtro vacio mueve todo lo que
-- haya en el barril (count por defecto: ilimitado), hasta donde quepa.
--
-- Uso: lo arranca startup.lua (o ejecutar `barrel_unloader` a mano).

local agent = require("agent")
local config = require("config")
local pitp = require("pitp_config")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

local was_blocked = false -- evita repetir el mismo aviso en cada ciclo
local warned_foreign = nil -- nombre del item no-paquete que ocupa el slot PITP (ya avisado)
local package_since = nil  -- desde cuando (ms) hay un paquete en el slot PITP
local warned_stale = false

--- Item que hay ahora en el slot PITP del jugador (nil si esta libre).
local function itemInPackageSlot(manager)
    -- Advanced Peripherals 0.8: list() devuelve un mapa slot -> item (el item no lleva "slot")
    return manager.list()[pitp.PACKAGE_SLOT]
end

local function isPackage(item)
    return type(item.name) == "string" and item.name:find(pitp.PACKAGE_NAME_MATCH, 1, true) ~= nil
end

--- Pasa UN paquete del barril al slot PITP, probando los filtros de pitp_config en orden.
-- @return number  cantidad movida (0 si no hay paquetes en el barril)
local function importPackage(manager)
    for _, base in ipairs(pitp.PACKAGE_FILTERS) do
        local filter = {}
        for key, value in pairs(base) do filter[key] = value end
        filter.toSlot = pitp.PACKAGE_SLOT
        filter.count = 1
        -- pcall: un filtro que esta version no entienda no debe tumbar el ciclo
        local ok, moved = pcall(manager.importItem, config.BARREL_DIRECTION, filter)
        moved = ok and tonumber(moved) or 0
        if moved > 0 then return moved end
    end
    return 0
end

--- Controla el slot PITP.
-- @return boolean  true si hay que esperar (slot ocupado) y no se debe importar nada
local function slotBusy(manager)
    local occupant = itemInPackageSlot(manager)
    if not occupant then
        warned_foreign, package_since, warned_stale = nil, nil, false
        return false
    end

    if not isPackage(occupant) then
        -- Algo que no es un paquete ocupa el slot: no se puede usar para PITP hasta que se libere
        if warned_foreign ~= occupant.name then
            print(("Aviso: el slot %d del jugador tiene %s; libera ese slot para PITP")
                :format(pitp.PACKAGE_SLOT, tostring(occupant.name)))
            warned_foreign = occupant.name
        end
        return true
    end

    -- Pedido PITP en curso: se espera a que la turtle recoja el paquete
    package_since = package_since or epoch("utc")
    if not warned_stale and (epoch("utc") - package_since) / 1000 > config.STALE_PACKAGE_WARNING then
        print(("Aviso: hay un paquete en el slot %d desde hace mas de %d s; si nadie lo recoge, usa 'pitpctl flush' en una turtle")
            :format(pitp.PACKAGE_SLOT, config.STALE_PACKAGE_WARNING))
        warned_stale = true
    end
    return true
end

--- Un ciclo: intenta pasar el contenido del barril al jugador.
-- @return number  cantidad de items movidos
local function drain()
    -- Se busca en cada ciclo para tolerar desconexiones/reconexiones
    local manager = agent.peripherals.discover("inventory_manager")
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

    -- Slot PITP libre: un paquete (si hay) va ahi
    local packages = importPackage(manager)
    if packages > 0 then
        print(("Paquete -> slot %d del jugador"):format(pitp.PACKAGE_SLOT))
        was_blocked = false
        return packages
    end

    -- Sin paquetes en el barril: el resto de items como siempre
    local moved = manager.importItem(config.BARREL_DIRECTION, {})

    if moved > 0 then
        print(("Barril -> jugador: %d item(s)"):format(moved))
        was_blocked = false
    elseif not was_blocked and manager.getEmptySlots() == 0 then
        print("Inventario del jugador lleno; el barril se vaciara cuando haya espacio")
        was_blocked = true
    end

    return moved
end

print("barrel_unloader activo (barril: " .. config.BARREL_DIRECTION .. ", slot PITP: " .. pitp.PACKAGE_SLOT .. ")")

while true do
    local run_ok, run_err = pcall(drain)
    if not run_ok then
        print("Error: " .. tostring(run_err))
        sleep(config.CHECK_INTERVAL) -- espera mas si algo falla (ej. periferico desconectado)
    else
        sleep(config.BARREL_POLL_INTERVAL)
    end
end
