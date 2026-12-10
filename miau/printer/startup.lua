---
--- Created by luedalsa
--- DateTime: 12/10/26 4:28 PM
---

print("I'm a printer!")

agent = require("agent")

redstone.setOutput("front", true)

os.sleep(1) -- FIXME temp fix
agent.actuator.placeUpFromInventory("create:portable_storage_interface")
os.sleep(1) -- FIXME temp fix
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:linear_chassis"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("minecraft:barrel"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:portable_storage_interface"))

agent.actuator.digUp("right")

os.sleep(1) -- FIXME temp fix

redstone.setOutput("front", false)
os.sleep(1) -- FIXME temp fix
redstone.setOutput("front", true)
os.sleep(1) -- FIXME temp fix
agent.actuator.digFront("right")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:wrench")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("minecraft:minecart")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:wrench")
os.sleep(1) -- FIXME temp fix