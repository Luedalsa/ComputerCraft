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

agent.tool.equipFromSlot("right", agent.inventory.findSlot("minecraft:crafting_table"))

local ok, err = agent.inventory.flush()
if not ok then print(err) end

for i = 1, 3 do
    turtle.select(1)
    turtle.select(agent.inventory.findEmptySlot())
    agent.inventory.pullFromBuffer()
    i = turtle.getItemDetail().name
    if (i == "minecraft:redstone") then
        local c = turtle.getItemDetail().count / 4
        turtle.transferTo(2, c)
        turtle.transferTo(5, c)
        turtle.transferTo(7, c)
        turtle.transferTo(10, c)
    end
    if (i == "minecraft:iron_ingot") then
        local c = turtle.getItemDetail().count / 4
        turtle.transferTo(1, c)
        turtle.transferTo(3, c)
        turtle.transferTo(9, c)
        turtle.transferTo(11, c)
    end
    if (i == "minecraft:ender_eye") then
        local c = turtle.getItemDetail().count / 1
        turtle.transferTo(6, c)
    end
end

turtle.craft(64)

agent.tool.unequipIntoSlot("right", agent.inventory.findEmptySlot())