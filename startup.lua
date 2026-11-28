---
--- Created by luedalsa
--- DateTime: 11/21/26 11:27 AM
---

local periph = require("peripherals")

periph.register("stock_ticker", "right")
periph.register("redstone_requester", "left")

local stock_ticker = periph.get("stock_ticker")
print(stock_ticker.stock())

local redstone_requester = periph.get("redstone_requester")
redstone_requester.setConfiguration("strict")
redstone_requester.setAddress("miau.crafting")

local crafts = {
    ["minecraft:stone_sword"] = {
        [2] = "minecraft:cobblestone",
        [5] = "minecraft:cobblestone",
        [8] = "minecraft:stick"
    },
    ["create:fluid_pipe"] = {
        [4] = "create:copper_sheet",
        [5] = "minecraft:copper_ingot",
        [6] = "create:copper_sheet",
    }
}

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

    redstone_requester.setRequest(amount or 1, table.unpack(ingredients, 1, 8))
    redstone_requester.request()
end

craft("create:fluid_pipe")