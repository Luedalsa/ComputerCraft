---
--- Created by luedalsa
--- DateTime: 12/10/26 4:28 PM
--- Imprime un miau.packet.minecart

print("I'm a printer!")

agent = require("agent")

agent.actuator.placeFromInventory("minecraft:rail")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:cart_assembler")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:minecart_contraption")

redstone.setOutput("front", true)

os.sleep(1) -- FIXME temp fix
agent.actuator.placeUpFromInventory("create:portable_storage_interface")
os.sleep(1) -- FIXME temp fix
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:linear_chassis"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("minecraft:barrel"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:portable_storage_interface"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:portable_fluid_interface"))
agent.inventory.pushToBuffer(agent.inventory.findSlot("create:fluid_tank"))

agent.actuator.digUp("right")

os.sleep(1) -- FIXME temp fix

redstone.setOutput("front", false)
os.sleep(1) -- FIXME temp fix
-- Esta es la parte donde los deployers se ensamblan y colocan los bloques del pattern schematic para construir el periférico a partir del plano
redstone.setOutput("front", true)
os.sleep(1) -- FIXME temp fix
agent.actuator.digFront("right")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:wrench")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("minecraft:rail")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:cart_assembler")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("minecraft:minecart")
os.sleep(1) -- FIXME temp fix
agent.actuator.digFront("right")
os.sleep(1) -- FIXME temp fix
agent.actuator.placeFromInventory("create:wrench")