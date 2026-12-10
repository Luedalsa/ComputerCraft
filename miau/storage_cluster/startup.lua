-- startup.lua
-- Punto de entrada del storage cluster: ejecuta job_script (tareas "store" + servidor PITP).
--
-- Esta computadora/turtle vive junto al almacenamiento: atiende solicitudes por rednet,
-- llena y entrega minecart packets (server.lua) y vacia los que traen producciones.

local shell = _ENV["shell"]

assert(shell, "shell no disponible")
shell.run("job_script")
