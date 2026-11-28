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
        { name="minecraft:calcite", count=1 },
        { name="minecraft:cobblestone", count=1 },
        { name="minecraft:calcite", count=1 },
        { name="minecraft:calcite", count=1 },
        { name="minecraft:cobblestone", count=1 },
        { name="minecraft:calcite", count=1 },
        { name="minecraft:calcite", count=1 },
        { name="minecraft:stick", count=1 }
    }
}

local function craft(item, amount)
    local recipe = crafts[item]

    if not recipe then
        error("No existe un crafteo para: " .. item)
    end

    redstone_requester.setRequest(amount or 1, table.unpack(recipe))
    redstone_requester.request()
end

craft("minecraft:stone_sword", 1)