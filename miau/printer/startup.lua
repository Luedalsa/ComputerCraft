---
--- Created by luedalsa
--- DateTime: 12/10/26 4:28 PM
---

print("I'm a printer!")

agent = require("agent")

redstone.setOutput("front", true)

agent.inventory.placeFromInventory("up", "create:portable_storage_interface")
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:linear_chassis"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("minecraft:barrel"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:portable_storage_interface"))


redstone.setOutput("front", false)
redstone.setOutput("front", true)