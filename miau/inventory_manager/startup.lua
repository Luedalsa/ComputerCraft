-- startup.lua
-- Punto de entrada del inventory manager: ejecuta el cargador de minecart packets.
--
-- Esta computadora (label miau.inventory_manager) solo se ocupa del inventario:
-- mover el minecart que llega a su derecha al slot 18 del jugador. No ejecuta tareas
-- del stock manager.

local shell = _ENV["shell"]

assert(shell, "shell no disponible")
shell.run("cart_unloader")
