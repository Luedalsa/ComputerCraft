-- startup.lua
-- Punto de entrada del storage cluster: ejecuta el servidor PITP.
--
-- Esta computadora/turtle vive junto al almacenamiento: atiende solicitudes por rednet,
-- llena y entrega minecart packets (ver server.lua).

local shell = _ENV["shell"]

assert(shell, "shell no disponible")
shell.run("server")
