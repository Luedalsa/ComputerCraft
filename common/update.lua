-- update.lua
-- Descarga desde GitHub solo lo que corresponde a esta computadora:
--   * el contenido de la carpeta indicada por su label (os.getComputerLabel),
--     donde los puntos son separadores: "miau.stock_manager" -> miau/stock_manager/
--   * el contenido de la carpeta common/
-- Si el label no existe, es invalido o no corresponde a ninguna carpeta del
-- repositorio, solo se descarga common/.
-- Los archivos se escriben en la raiz de la computadora (o en el directorio
-- pasado como argumento), sin el prefijo de la carpeta, de modo que startup.lua,
-- los modulos y este mismo script queden juntos.
-- Si un archivo existe en ambas carpetas, gana el de la carpeta del label.
--
-- Uso:
--   label set miau.stock_manager
--   update [directorio_destino]

local dest = ... or ""

local REPO = "Luedalsa/ComputerCraft"
local BRANCH = "master"
local COMMON = "common"

local function get(url)
    local r, e = http.get(url, nil, true)
    if not r then error(url .. " -> " .. tostring(e), 0) end
    local body = r.readAll()
    r.close()
    return body
end

-- Label -> carpeta del repositorio (nil si no hay una carpeta que usar)
local label = os.getComputerLabel()
local folder
if not label or label == "" then
    print("Aviso: sin label, solo se descarga " .. COMMON)
elseif label:find("[^%w_%.%-]") or label:find("%.%.") or label:sub(1, 1) == "." or label:sub(-1) == "." then
    print("Aviso: label invalido (" .. label .. "), solo se descarga " .. COMMON)
else
    folder = (label:gsub("%.", "/"))
end

-- Lista de archivos del repositorio
local tree = textutils.unserialiseJSON(get("https://api.github.com/repos/" .. REPO .. "/git/trees/" .. BRANCH .. "?recursive=1"))
if not tree or not tree.tree then error("Respuesta inesperada de la API", 0) end
if tree.truncated then print("Aviso: lista incompleta") end

--- Rutas (completas) de los archivos dentro de `dir`.
local function filesIn(dir)
    local prefix = dir .. "/"
    local list = {}
    for _, item in ipairs(tree.tree) do
        if item.type == "blob" and item.path:sub(1, #prefix) == prefix then
            list[#list + 1] = item.path
        end
    end
    return list, prefix
end

local own, ownPrefix = {}, ""
if folder then
    own, ownPrefix = filesIn(folder)
    if #own == 0 then
        print("Aviso: no existe '" .. folder .. "' en el repositorio, solo se descarga " .. COMMON)
    end
end
local common, commonPrefix = filesIn(COMMON)
if #own == 0 and #common == 0 then
    error("No hay nada que descargar", 0)
end

local function download(paths, prefix)
    for _, path in ipairs(paths) do
        local target = fs.combine(dest, path:sub(#prefix + 1))
        local dir = fs.getDir(target)
        if dir ~= "" then fs.makeDir(dir) end
        local f = assert(fs.open(target, "wb"))
        f.write(get("https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/" .. path))
        f.close()
        print("OK " .. path)
    end
end

-- common primero, para que la carpeta del label pueda sobrescribir
download(common, commonPrefix)
download(own, ownPrefix)

os.reboot()
