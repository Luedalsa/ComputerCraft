local periph = require("peripherals")

periph.register("stock_ticker", "right")
periph.register("redstone_requester", "left")

local stock_ticker = periph.get("stock_ticker")
local redstone_requester = periph.get("redstone_requester")

redstone_requester.setConfiguration("strict")
redstone_requester.setAddress("miau.crafting")

local GRID_SLOTS = 9
local FILLER = "minecraft:calcite"
local CHECK_INTERVAL = 10
local PENDING_TIMEOUT = 300   -- segundos antes de dar por perdido un pedido
local MAX_BATCH = 16          -- máximo de crafteos por solicitud

local crafts = {
    ["minecraft:stone_sword"] = {
        [2] = "minecraft:cobblestone",
        [5] = "minecraft:cobblestone",
        [8] = "minecraft:stick"
    },
    ["create:fluid_pipe"] = {
        [4] = "create:copper_sheet",
        [5] = "minecraft:copper_ingot",
        [6] = "create:copper_sheet"
    }
}

local limits = {
    ["minecraft:stone_sword"] = { min = 1,  target = 1,  output = 1 },
    ["create:fluid_pipe"]     = { min = 16, target = 64, output = 4 } -- verificar
}

-- Validación al inicio
for item in pairs(limits) do
    assert(crafts[item], "Falta receta para: " .. item)
end

local pending = {}  -- [item] = { expected = n, time = t }

local function now()
    return os.epoch("utc") / 1000
end

local function craft(item, times)
    local recipe = crafts[item]
    local ingredients = {}

    for i = 1, GRID_SLOTS do
        ingredients[i] = { name = recipe[i] or FILLER, count = 1 }
    end

    redstone_requester.setRequest(times, table.unpack(ingredients, 1, GRID_SLOTS))
    return redstone_requester.request()
end

local function getStock()
    local stock = {}
    for _, entry in ipairs(stock_ticker.stock()) do
        stock[entry.name] = (stock[entry.name] or 0) + entry.count
    end
    return stock
end

local function checkStock()
    local stock = getStock()
    local t = now()

    for item, cfg in pairs(limits) do
        local current = stock[item] or 0
        local p = pending[item]

        -- Limpiar pedido pendiente si ya se cumplió o expiró
        if p and (current >= p.expected or t - p.time >= PENDING_TIMEOUT) then
            pending[item] = nil
            p = nil
        end

        if not p and current < cfg.min then
            local missing = cfg.target - current
            local times = math.min(math.ceil(missing / cfg.output), MAX_BATCH)

            if times > 0 then
                print(("%s: %d/%d -> pidiendo x%d"):format(item, current, cfg.target, times))

                local ok = craft(item, times)
                if ok ~= false then
                    pending[item] = { expected = current + times * cfg.output, time = t }
                else
                    print("Fallo al solicitar " .. item)
                end
            end
        end
    end
end

while true do
    local ok, err = pcall(checkStock)
    if not ok then
        print("Error: " .. tostring(err))
    end
    sleep(CHECK_INTERVAL)
end