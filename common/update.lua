-- update.lua
-- Descarga desde GitHub (via manifest.json, sin usar la API REST) solo lo que corresponde a esta computadora:
--   * el contenido de la carpeta indicada por su label (os.getComputerLabel),
--     donde los puntos son separadores: "miau.stock_manager" -> miau/stock_manager/
--   * el contenido de la carpeta common/
--   * los blueprints de miau/nbt/, que se guardan en nbt/ (replica de solo lectura:
--     printer.lua los lee para construir impresoras de perifericos)
-- Si el label no existe, es invalido o no corresponde a ninguna carpeta del
-- repositorio, solo se descarga common/.
-- Los archivos se escriben en la raiz de la computadora (o en el directorio
-- pasado como argumento), sin el prefijo de la carpeta, de modo que startup.lua,
-- los modulos y este mismo script queden juntos.
-- Si un archivo existe en ambas carpetas, gana el de la carpeta del label.
--
-- Cache local: tras una actualizacion correcta se guarda en .update_cache el sha de cada
-- archivo. En la siguiente solo se descargan los que cambiaron (o faltan / cambiaron de
-- tamano), el resto se omite.
--
-- Si falla cualquier descarga, NO se reinicia: primero se descarga y verifica
-- todo en memoria y solo despues se escriben los archivos, de modo que un fallo
-- de red no deja archivos truncados ni mezcla versiones.
--
-- Uso:
--   label set miau.stock_manager
--   update [directorio_destino]

local dest = ... or ""

local REPO = "Luedalsa/ComputerCraft"
local BRANCH = "master"
local COMMON = "common"
-- Carpeta de blueprints y prefijo que se quita al escribirla ("miau/nbt/x.nbt" -> "nbt/x.nbt")
local BLUEPRINTS, BLUEPRINTS_STRIP = "miau/nbt", "miau/"

local function get(url)
    local r, e = http.get(url, nil, true)
    if not r then error(url .. " -> " .. tostring(e), 0) end
    local ok, body = pcall(r.readAll)
    r.close()
    if not ok then error(url .. " -> " .. tostring(body), 0) end
    return body or ""
end

local CACHE_FILE = fs.combine(dest, ".update_cache")

--- Carga { [destino] = sha } de la ultima actualizacion correcta. Vacio si no existe o esta danado.
local function loadCache()
    if not fs.exists(CACHE_FILE) or fs.isDir(CACHE_FILE) then return {} end
    local f = fs.open(CACHE_FILE, "r")
    if not f then return {} end
    local data = textutils.unserialiseJSON(f.readAll() or "")
    f.close()
    if type(data) == "table" and type(data.files) == "table" then return data.files end
    return {}
end

--- Guarda { [destino] = sha } de los archivos del plan actual (descarta los que ya no existen).
local function saveCache(files)
    local map = {}
    for _, file in ipairs(files) do
        if file.sha then map[file.target] = file.sha end
    end
    local f = fs.open(CACHE_FILE, "w")
    if not f then return end
    f.write(textutils.serialiseJSON({ version = 1, files = map }))
    f.close()
end

--- Fase 1: obtiene la lista de archivos y descarga su contenido a memoria.
-- No escribe nada en disco. Lanza error si algo falla.
-- @return table  lista ordenada de { path, target, body }
local function fetchAll()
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

    -- Lista de archivos del repositorio: manifest.json (generado con tools/gen-manifest.mjs).
    -- Se baja de raw.githubusercontent.com, asi no gasta el limite de la API REST (60/h por IP).
    local manifest = textutils.unserialiseJSON(get("https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/manifest.json"))
    if type(manifest) ~= "table" or type(manifest.files) ~= "table" then error("manifest.json invalido", 0) end
    local tree = { tree = {} }
    for _, f in ipairs(manifest.files) do
        tree.tree[#tree.tree + 1] = { type = "blob", path = f.path, size = f.size, sha = f.sha }
    end

    --- Elementos del arbol (blobs) dentro de `dir`, y el prefijo a quitar.
    local function filesIn(dir)
        local prefix = dir .. "/"
        local list = {}
        for _, item in ipairs(tree.tree) do
            if item.type == "blob" and item.path:sub(1, #prefix) == prefix then
                list[#list + 1] = item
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
    local blueprints = filesIn(BLUEPRINTS)

    -- Plan: common, blueprints y la carpeta del label al final, para que esta gane.
    -- Se indexa por destino, asi un archivo repetido solo se descarga una vez.
    local plan, byTarget = {}, {}
    local function add(items, prefix)
        for _, item in ipairs(items) do
            local target = fs.combine(dest, item.path:sub(#prefix + 1))
            local entry = byTarget[target]
            if entry then
                entry.item = item
            else
                entry = { item = item, target = target }
                byTarget[target] = entry
                plan[#plan + 1] = entry
            end
        end
    end
    add(common, commonPrefix)
    add(blueprints, BLUEPRINTS_STRIP)
    add(own, ownPrefix)

    -- Descarga y verificacion
    local cache = loadCache()
    local files = {}
    for _, entry in ipairs(plan) do
        local path, sha, expected = entry.item.path, entry.item.sha, entry.item.size
        local unchanged = sha ~= nil and cache[entry.target] == sha
            and fs.exists(entry.target) and not fs.isDir(entry.target)
            and fs.getSize(entry.target) == expected
        if unchanged then
            -- sin body: writeAll lo omite
            files[#files + 1] = { path = path, target = entry.target, sha = sha }
            print("Sin cambios " .. path)
        else
            local body = get("https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/" .. path)
            if expected and #body ~= expected then
                error(path .. " -> descarga incompleta (" .. #body .. " de " .. expected .. " bytes)", 0)
            end
            files[#files + 1] = { path = path, target = entry.target, sha = sha, body = body }
            print("Descargado " .. path)
        end
    end
    return files
end

--- Fase 2: escribe en disco los archivos ya descargados. Lanza error si falla.
local function writeAll(files)
    for _, file in ipairs(files) do
        if file.body then
            local dir = fs.getDir(file.target)
            if dir ~= "" then fs.makeDir(dir) end
            local f, e = fs.open(file.target, "wb")
            if not f then error(file.target .. " -> " .. tostring(e), 0) end
            f.write(file.body)
            f.close()
            print("OK " .. file.path)
        end
    end
end

local ok, result = pcall(fetchAll)
if not ok then
    printError("Fallo la descarga: " .. tostring(result))
    printError("Actualizacion abortada: no se modifico ningun archivo y no se reinicia.")
    return
end

local wrote, err = pcall(writeAll, result)
if not wrote then
    printError("Fallo al escribir: " .. tostring(err))
    printError("Actualizacion abortada: no se reinicia (puede haber archivos a medio actualizar).")
    return
end

-- La cache solo se actualiza tras escribir todo; si falla, no es critico.
local saved, saveErr = pcall(saveCache, result)
if not saved then printError("Aviso: no se pudo guardar la cache: " .. tostring(saveErr)) end

os.reboot()
