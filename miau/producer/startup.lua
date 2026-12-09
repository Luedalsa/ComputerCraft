---
--- Created by luedalsa
--- DateTime: 12/9/26 1:27 PM
---

pitp = require("pitp")
pitp.request({
    { kind = "item", name = "minecraft:iron_ingot", count = 10 },
    { kind = "fluid", name = "water", count = 1000 },
    { kind = "energy", count = 5000 }
})