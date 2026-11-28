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

redstone_requester.setCraftingRequest(
    1, -- number of crafts we want
    "minecraft:calcite",
    "minecraft:cobblestone",
    "minecraft:calcite",
    "minecraft:calcite",
    "minecraft:cobblestone",
    "minecraft:calcite",
    "minecraft:calcite",
    "minecraft:stick"
)
redstone_requester.request()