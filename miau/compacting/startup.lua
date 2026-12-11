---
--- Created by luedalsa
--- DateTime: 12/11/26 9:56 AM
---

agent = require("agent")

basin = agent.peripherals.discover("create:basin")
psi = agent.peripherals.discover("create:portable_storage_interface")
psi.pushItems(basin.name, 1, 1, 1)