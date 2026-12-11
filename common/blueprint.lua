-- blueprint.lua
-- Carga una estructura de Minecraft (.nbt de structure block, gzip) y la reduce a lo
-- unico que necesita la impresora: el conjunto de celdas ocupadas (no aire). Es el
-- "estado deseado" (desired state) que la turtle reconcilia contra el mundo.
--
-- El .nbt se pide al repositorio en GitHub (raw.githubusercontent.com) en cada carga y se
-- descompone en memoria: los blueprints nunca se guardan en la turtle.
--
-- Formato de entrada (structure block / Create schematic): raiz con
--   size     = { sx, sy, sz }
--   blocks   = { { pos = { x, y, z }, state = indice en la paleta }, ... }
--   palette  = { { Name = "mod:bloque", Properties = {...} }, ... }   (o palettes[1])
-- Las coordenadas son relativas a la esquina minima: 0 <= x < sx, etc.
--
-- Uso:
--   local blueprint = require("blueprint")
--   local bp = blueprint.load("miau/nbt/miau_packet_cart.nbt")
--   print(bp.size.x, bp.size.y, bp.size.z, #bp.cells)
--   if blueprint.isOccupied(bp, 0, 1, 0) then ... end

local inflate = require("inflate")
local nbt = require("nbt")

local blueprint = {}

-- Bloques que cuentan como "vacio". structure_void marca celdas que la estructura no
-- toca; para la impresora es lo mismo que aire.
blueprint.AIR_BLOCKS = {
    ["minecraft:air"] = true,
    ["minecraft:cave_air"] = true,
    ["minecraft:void_air"] = true,
    ["minecraft:structure_void"] = true,
}

local function cellKey(x, y, z)
    return x .. "," .. y .. "," .. z
end

local function fail(name, msg)
    error(("blueprint %s: %s"):format(tostring(name), msg), 0)
end

local function isInteger(v)
    return type(v) == "number" and v == math.floor(v)
end

--- Construye el blueprint a partir de la raiz NBT ya decodificada.
-- @param root table  compound raiz de la estructura
-- @param name string  nombre para mensajes
-- @return table  { name, size = {x,y,z}, cells = { {x,y,z}, ... }, occupied = set }
function blueprint.fromStructure(root, name)
    local size = root.size
    if type(size) ~= "table" or not (isInteger(size[1]) and isInteger(size[2]) and isInteger(size[3])) then
        fail(name, "falta 'size' o no son tres enteros")
    end

    -- Las estructuras con variantes aleatorias traen 'palettes'; se usa la primera
    local palette = root.palette or (type(root.palettes) == "table" and root.palettes[1])
    if type(palette) ~= "table" then fail(name, "falta 'palette'") end
    if type(root.blocks) ~= "table" then fail(name, "falta 'blocks'") end

    local bp = {
        name = name,
        size = { x = size[1], y = size[2], z = size[3] },
        cells = {},
        occupied = {},
    }

    for i, block in ipairs(root.blocks) do
        local pos, state = block.pos, block.state
        if type(pos) ~= "table" or not isInteger(state) then
            fail(name, ("bloque %d sin 'pos' o 'state'"):format(i))
        end
        local entry = palette[state + 1] -- state es un indice desde 0
        if type(entry) ~= "table" or type(entry.Name) ~= "string" then
            fail(name, ("bloque %d: state %d fuera de la paleta"):format(i, state))
        end

        if not blueprint.AIR_BLOCKS[entry.Name] then
            local x, y, z = pos[1], pos[2], pos[3]
            if x < 0 or y < 0 or z < 0 or x >= bp.size.x or y >= bp.size.y or z >= bp.size.z then
                fail(name, ("bloque %d fuera de 'size': %s"):format(i, cellKey(x, y, z)))
            end
            local key = cellKey(x, y, z)
            if not bp.occupied[key] then
                bp.occupied[key] = true
                bp.cells[#bp.cells + 1] = { x = x, y = y, z = z }
            end
        end
    end

    return bp
end

local REPO = "Luedalsa/ComputerCraft"

-- Version instalada: update.lua guarda el commit y la rama junto a este modulo.
local _, modulePath = ...
local MODULE_DIR = fs.getDir(modulePath or "")

local function readState(name)
    local file = fs.combine(MODULE_DIR, name)
    local f = fs.exists(file) and fs.open(file, "r")
    if not f then return nil end
    local value = (f.readAll() or ""):match("^%s*(.-)%s*$")
    f.close()
    return value ~= "" and value or nil
end

-- El commit fija el mismo snapshot que el codigo instalado; la rama es el respaldo.
local function installedRef()
    return readState(".update_commit") or readState(".update_branch") or "master"
end

-- URL del blob en GitHub: raw (sin gastar el limite de la API REST).
function blueprint.rawUrl(path)
    return "https://raw.githubusercontent.com/" .. REPO .. "/" .. installedRef() .. "/" .. path
end

local function get(url)
    local r, e = http.get(url, nil, true)
    if not r then error(url .. " -> " .. tostring(e), 0) end
    local ok, body = pcall(r.readAll)
    r.close()
    if not ok then error(url .. " -> " .. tostring(body), 0) end
    return body or ""
end

--- Lista los blueprints (.nbt de estructura) disponibles en el repositorio, leyendo el
-- manifest.json desde raw. Los nombres no incluyen la extension.
-- @param folder string  carpeta del repo con los .nbt (p. ej. "miau/nbt")
-- @return table  lista ordenada de nombres
function blueprint.list(folder)
    local manifest = textutils.unserialiseJSON(get(blueprint.rawUrl("manifest.json")))
    if type(manifest) ~= "table" or type(manifest.files) ~= "table" then error("manifest.json invalido", 0) end
    local prefix = folder .. "/"
    local names = {}
    for _, f in ipairs(manifest.files) do
        local path = f.path or ""
        if path:sub(1, #prefix) == prefix and path:sub(-4) == ".nbt" then
            names[#names + 1] = path:sub(#prefix + 1, -5)
        end
    end
    table.sort(names)
    return names
end

--- Lee, descomprime y decodifica un .nbt de estructura descargado desde GitHub raw.
-- El contenido se baja en memoria (http.get + readAll): los .nbt no se guardan en ninguna
-- parte de la turtle.
-- @param path string  ruta del .nbt en el repositorio (p. ej. "miau/nbt/miau_packet_cart.nbt")
-- @param opts table|nil  se pasa a inflate (p. ej. { onProgress = fn })
-- @return table  blueprint (ver fromStructure)
function blueprint.load(path, opts)
    local body = get(blueprint.rawUrl(path))
    local raw = inflate.decompress(body, opts)
    local root = nbt.decode(raw)
    return blueprint.fromStructure(root, fs.getName(path))
end

--- Indica si la celda (x, y, z) esta ocupada (no aire) en el blueprint.
-- @return boolean
function blueprint.isOccupied(bp, x, y, z)
    return bp.occupied[cellKey(x, y, z)] == true
end

return blueprint
