# AGENT Instructions

El objetivo del proyecto es crear un sistema distribuido para producir items en un modpack de minecraft usando CC:Tweaked

# Documentación

https://wiki.createmod.net/users/
https://tweaked.cc/
https://docs.advanced-peripherals.de/0.8/
https://github.com/tiktop101/CC-DirectGPU-Mod
# Reglas de codigo

- Toda interaccion con la API `turtle` pasa por el agente (`common/agent.lua`): ningun otro modulo puede usar las funciones ni los parametros de la turtle (select, place, dig, equip, lados de herramienta, numero de ranuras...). Si falta una operacion, se anade al agente.
