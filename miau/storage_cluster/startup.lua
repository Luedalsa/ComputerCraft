-- startup.lua
-- Punto de entrada del inventory manager: ejecuta el descargador del barril.
--
-- Esta computadora (label miau.inventory_manager) solo se ocupa del inventario:
-- vaciar el barril hacia el jugador. No ejecuta tareas del stock manager.

local shell = _ENV["shell"]

assert(shell, "shell no disponible")
shell.run("barrel_unloader")
