---
--- Created by luedalsa
--- DateTime: 12/9/26 1:27 PM
---

agent = require("agent")
pitp = require("pitp")
pitp.request({
    { kind = "item", name = "minecraft:iron_ingot", count = 4 },
    { kind = "item", name = "minecraft:redstone", count = 4 },
    { kind = "item", name = "minecraft:ender_eye", count = 1 },
})

local ok, err = agent.inventory.flush()
if not ok then print(err) end

turtle.select(1)
agent.inventory.pullFromBuffer()
turtle.transferTo(4, 64)
turtle.select(1)
agent.inventory.pullFromBuffer()
turtle.transferTo(8, 64)
turtle.select(1)
agent.inventory.pullFromBuffer()
turtle.transferTo(12, 64)