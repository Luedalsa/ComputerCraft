-- autocrafter.lua
-- Logica de decision: compara stock contra limites y pide lo que falta.
-- Mantiene el estado (pedidos pendientes y avisos) sin depender de perifericos
-- directamente: recibe todo por inyeccion.
--
-- Uso:
--   local crafter = autocrafter.new{
--       stock_ticker = ...,  -- periferico con :stock()
--       request      = ...,  -- function(item, times, picks) -> ok
--       now          = ...,  -- function() -> segundos
--   }
--   crafter.check()

local config = require("config")
local ingredients = require("ingredients")
local inventory = require("inventory")
local limits = require("limits")
local registry = require("registry")

local PENDING_TIMEOUT = config.PENDING_TIMEOUT
local GRID_SLOTS = config.GRID_SLOTS
local DEBUG = config.DEBUG

local M = {}

function M.new(deps)
    local stock_ticker = assert(deps.stock_ticker, "falta stock_ticker")
    local request = assert(deps.request, "falta request")
    local now = assert(deps.now, "falta now")

    local pending = {}
    local warned = {} -- evita repetir el aviso de "faltan ingredientes" cada ciclo

    local function check()
        -- Lee el stock y aprende los maxCount antes de calcular paquetes
        local stock = inventory.read(stock_ticker)
        local t = now()

        for item, cfg in pairs(limits) do
            local current = stock[item] or 0
            local p = pending[item]

            if p and (current >= p.expected or t - p.time >= PENDING_TIMEOUT) then
                pending[item] = nil
                p = nil
            end

            if not p and current < cfg.min then
                local base = ingredients.getBase(item)
                local missing = cfg.target - current
                local needed = math.ceil(missing / cfg.output)
                local byStock, limiting = ingredients.maxTimesByStock(base, stock)
                local perPackage = ingredients.maxTimesPerPackage(item, base)
                local times = math.min(needed, perPackage, byStock)

                -- Elige el item de cada tag segun su lista de prioridad y el stock
                local picks
                if times > 0 then
                    picks, limiting = ingredients.resolve(base, stock, times)
                    if not picks then times = 0 end
                end

                if times > 0 then
                    warned[item] = nil
                    print(("[%s] %s: %d/%d -> paquete x%d (+%d)"):format(
                        registry[item].address, item, current, cfg.target,
                        times, times * cfg.output))

                    -- Avisa cuando un tag no usa su primera opcion (respaldo)
                    for _, g in ipairs(ingredients.groups(base)) do
                        if g.options and picks[g.key] ~= g.options[1] then
                            print(("  %s -> %s"):format(g.label, picks[g.key]))
                        end
                    end

                    local ok = request(item, times, picks)
                    if ok ~= false then
                        pending[item] = { expected = current + times * cfg.output, time = t }
                    else
                        print("Fallo al solicitar " .. item)
                    end
                elseif DEBUG and not warned[item] then
                    warned[item] = true
                    if perPackage == 0 then
                        print(("%s: una operacion no cabe en %d slots"):format(item, GRID_SLOTS))
                    else
                        print(("%s: faltan ingredientes (%s)"):format(item, tostring(limiting)))
                    end
                end
            end
        end
    end

    return { check = check }
end

return M
