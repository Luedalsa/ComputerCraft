
---
--- Created by luedalsa
--- DateTime: 11/21/26 11:27 AM
---

local periph = require("peripherals")

periph.register("stock_ticker", "right")
periph.register("redstone_requester", "left")

local stock_ticker = periph.get("stock_ticker")
local redstone_requester = periph.get("redstone_requester")

redstone_requester.setConfiguration("strict")
redstone_requester.setAddress("miau.crafting")

-- Recetas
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

-- Configuración de stock
local limits = {
    ["minecraft:stone_sword"] = {
        min = 1,       -- Stock mínimo
        target = 1,   -- Stock que queremos alcanzar
        output = 1     -- Ítems obtenidos por crafteo
    },

    ["create:fluid_pipe"] = {
        min = 16,
        target = 64,
        output = 1
    }
}

-- Tiempo mínimo entre solicitudes del mismo ítem
local cooldown = 60

local lastRequest = {}

local function craft(item, amount, count)
    local recipe = crafts[item]

    if not recipe then
        error("No existe un crafteo para: " .. item)
    end

    local ingredients = {}

    for i = 1, 8 do
        ingredients[i] = {
            name = recipe[i] or "minecraft:calcite",
            count = count or 1
        }
    end

    redstone_requester.setRequest(
        amount or 1,
        table.unpack(ingredients, 1, 8)
    )

    redstone_requester.request()

    print("Solicitado: " .. item .. " x" .. (amount or 1))
end

-- Obtener stock en formato diccionario
local function getStock()
    local stock = {}

    for _, item in ipairs(stock_ticker.stock()) do
        stock[item.name] = item.count
    end

    return stock
end

-- Comprobar y reponer stock
local function checkStock()
    local stock = getStock()
    local now = os.clock()

    for item, config in pairs(limits) do
        local current = stock[item] or 0

        if current < config.min then
            local last = lastRequest[item] or 0

            if now - last >= cooldown then
                local missing = config.target - current
                local amount = math.ceil(missing / config.output)

                if amount > 0 then
                    print(item .. ": " .. current .. "/" .. config.target)

                    craft(item, amount, 1)
                    lastRequest[item] = now
                end
            end
        end
    end
end

-- Bucle principal
while true do
    checkStock()
    sleep(10)
end
