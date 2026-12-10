-- startup.lua (common)
-- Lanzador comun: si hay un job_script.lua junto a este archivo, lo ejecuta en una
-- pestana de multishell (si multishell existe) y le reenvia los argumentos.
--
-- Lo usan las computadoras cuyo rol no trae un startup.lua propio: update.lua escribe
-- common/ primero y la carpeta del label despues, asi que el startup del rol, si lo
-- hay, reemplaza a este. Sin multishell el job corre en la shell normal.

local shell = _ENV["shell"]

assert(shell, "shell no disponible")

local JOB = "job_script.lua"

-- Sin job_script no hay nada que lanzar.
if not shell.resolveProgram(JOB) then
    return
end

if multishell then
    local tab = multishell.launch({ shell = shell }, JOB, ...)
    multishell.setTitle(tab, JOB)
    multishell.setFocus(tab)
else
    shell.run(JOB, ...)
end
