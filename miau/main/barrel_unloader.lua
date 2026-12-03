-- barrel_unloader.lua
-- Vacia el barril que esta sobre el inventory manager hacia el inventario del
-- jugador cada vez que recibe items.
--
-- Los barriles no generan eventos en ComputerCraft, asi que se revisa cada
-- BARREL_POLL_INTERVAL segundos. importItem con filtro vacio mueve todo lo que
-- haya en el barril (count por defecto: ilimitado), hasta donde quepa.
--
-- Uso: ejecutar `barrel_unloader` (o en una pestana de multishell, aparte de startup).

local config = require("config")
local periph = require("peripherals")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")

local ok, err = periph.registerType("inventory_manager", "inventory_manager", true)
assert(ok, err)

local was_blocked = false -- evita repetir el mismo aviso en cada ciclo

--- Un ciclo: intenta pasar todo el contenido del barril al jugador.
-- @return number  cantidad de items movidos
local function drain()
    local manager, merr = periph.get("inventory_manager")
    if not manager then
        error(merr, 0)
    end

    -- getOwner devuelve nil si no hay memory card o el dueno esta desconectado
    if not manager.getOwner() then
        return 0
    end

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

print("barrel_unloader activo (barril: " .. config.BARREL_DIRECTION .. ")")

while true do
    local run_ok, run_err = pcall(drain)
    if not run_ok then
        print("Error: " .. tostring(run_err))
        sleep(config.CHECK_INTERVAL) -- espera mas si algo falla (ej. periferico desconectado)
    else
        sleep(config.BARREL_POLL_INTERVAL)
    end
end
