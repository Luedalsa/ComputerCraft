# AGENT Instructions

El objetivo del proyecto es crear un sistema distribuido para producir items en un modpack de minecraft usando CC:Tweaked

# Documentación

https://wiki.createmod.net/users/
https://tweaked.cc/
https://docs.advanced-peripherals.de/0.8/
https://github.com/tiktop101/CC-DirectGPU-Mod

# Reglas de codigo

- Toda interaccion con la API `turtle` pasa por el agente (`common/agent.lua`): ningun otro modulo puede usar las funciones ni los parametros de la turtle (select, place, dig, equip, lados de herramienta, numero de ranuras...). Si falta una operacion, se anade al agente.
- Los perifericos tambien: ningun modulo fuera del agente usa `peripheral.*`, y el agente solo usa `peripheral.find()` para descubrir (nada de wrap, isPresent, getMethods...). Se descubren con `agent.peripherals.discover(selector)`. Unica excepcion: `agent.peripherals.listEndpoints()` (listado completo para diagnostico) usa `peripheral.getNames()` y `peripheral.getType()`, porque `find` exige un tipo y no puede enumerar.
- Un peripheralset es un minecart contraption con un label (su nombre de item), p. ej. `miau.peripheralset.stock_requester`. El set en uso es `agent.peripheralSet` (solo lectura: lo gobiernan `agent.actuator.placeSet`, `adoptSet` y `releaseSet`).
- El agente lleva la pose de la turtle (`agent.pose`: `y` y `r` relativos al set; al colocar un set es `y=0`, `r=0`) y nadie mueve ni gira la turtle fuera de `agent.actuator`. Los accesos (`agent.access.set`, `packet`, `itemBuffer`, `fluidBuffer`) tienen temperatura: `.hot` / `.cold`, `heat()` y `cool()`. Con un set desplegado no se mueve en x/z; con un buffer caliente no se mueve en y; `pushToBuffer` / `pullFromBuffer` exigen el buffer de items caliente.
