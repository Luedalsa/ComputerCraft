-- blueprint.lua
-- Carga una estructura de Minecraft (.nbt de structure block, gzip) y la reduce a lo
-- unico que necesita la impresora: el conjunto de celdas ocupadas (no aire). Es el
-- "estado deseado" (desired state) que la turtle reconcilia contra el mundo.
--
-- Formato de entrada (structure block / Create schematic): raiz con
--   size     = { sx, sy, sz }
--   blocks   = { { pos = { x, y, z }, state = indice en la paleta }, ... }
--   palette  = { { Name = "mod:bloque", Properties = {...} }, ... }   (o palettes[1])
-- Las coordenadas son relativas a la esquina minima: 0 <= x < sx, etc.
--
-- Uso:
--   local blueprint = require("blueprint")
--   local bp = blueprint.load("nbt/miau_packet_cart.nbt")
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

--- Lee, descomprime y decodifica un .nbt de estructura.
-- @param path string
-- @param opts table|nil  se pasa a inflate (p. ej. { onProgress = fn })
-- @return table  blueprint (ver fromStructure)
function blueprint.load(path, opts)
    if not fs.exists(path) or fs.isDir(path) then fail(path, "no existe el archivo") end
    local f = fs.open(path, "rb")
    if not f then fail(path, "no se pudo abrir") end
    local data = f.readAll() or ""
    f.close()

    local raw = inflate.decompress(data, opts)
    local root = nbt.decode(raw)
    return blueprint.fromStructure(root, fs.getName(path))
end

--- Indica si la celda (x, y, z) esta ocupada (no aire) en el blueprint.
-- @return boolean
function blueprint.isOccupied(bp, x, y, z)
    return bp.occupied[cellKey(x, y, z)] == true
end

return blueprint
