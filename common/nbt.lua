-- nbt.lua
-- Decodificador de NBT binario de Java Edition (big-endian) a tablas Lua. Solo lectura.
-- Es un deserializador de un formato de cable (wire format), como Protocol Buffers: el
-- esquema va en el propio flujo (cada valor lleva su tag).
--
-- Representacion en Lua (se pierde el tipo exacto del tag; para leer estructuras basta):
--   Byte, Short, Int, Long, Float, Double  -> number
--   String                                 -> string (bytes MUTF-8 tal cual)
--   Byte_Array, Int_Array, Long_Array, List -> tabla secuencia (1..n)
--   Compound                               -> tabla con claves string
-- Los Long de mas de 2^53 pierden precision (Lua de CC usa doubles).
--
-- No usa string.unpack (depende de la version de Cobalt): todo se arma con string.byte.
-- Los datos deben llegar descomprimidos: ver inflate.lua.
--
-- Uso:
--   local nbt = require("nbt")
--   local root, rootName = nbt.decode(rawBytes)

local byte, sub = string.byte, string.sub

local nbt = {}

local TAG_END, TAG_BYTE, TAG_SHORT, TAG_INT, TAG_LONG = 0, 1, 2, 3, 4
local TAG_FLOAT, TAG_DOUBLE, TAG_BYTE_ARRAY, TAG_STRING = 5, 6, 7, 8
local TAG_LIST, TAG_COMPOUND, TAG_INT_ARRAY, TAG_LONG_ARRAY = 9, 10, 11, 12

-- Proteccion ante datos maliciosos o corruptos (como el limite de profundidad de Minecraft)
local MAX_DEPTH = 512

local function fail(msg, pos)
    error(("nbt: %s (byte %d)"):format(msg, pos), 0)
end

--- Lector secuencial sobre un string de bytes.
local function newReader(data)
    local r = { pos = 1 }

    local function take(n)
        local p = r.pos
        if p + n - 1 > #data then fail("datos truncados", p) end
        r.pos = p + n
        return p
    end

    function r.u8()
        return byte(data, take(1))
    end

    --- Entero sin signo big-endian de `n` bytes (n <= 6 para no perder precision).
    function r.unsigned(n)
        local p = take(n)
        local value = 0
        for i = p, p + n - 1 do value = value * 256 + byte(data, i) end
        return value
    end

    --- Entero con signo (complemento a dos) de `n` bytes.
    function r.signed(n)
        local value = r.unsigned(n)
        local range = 2 ^ (8 * n)
        if value >= range / 2 then value = value - range end
        return value
    end

    --- Long de 8 bytes con signo (precision de double).
    function r.long()
        local hi = r.signed(4)
        local lo = r.unsigned(4)
        return hi * 4294967296 + lo
    end

    --- IEEE 754 de `expBits` bits de exponente y `mantBits` de mantisa.
    function r.float(totalBytes, expBits, mantBits)
        local p = take(totalBytes)
        local b1 = byte(data, p)
        local sign = b1 >= 128 and -1 or 1

        -- Bits como numero sin signo (hasta 64 bits: se separa en exponente y mantisa)
        local mantissa, exponent = 0, 0
        local bitIndex = 0 -- 0 = bit mas significativo despues del signo
        for i = p, p + totalBytes - 1 do
            local b = byte(data, i)
            for k = 7, 0, -1 do
                local bit = math.floor(b / 2 ^ k) % 2
                if i ~= p or k ~= 7 then
                    if bitIndex < expBits then
                        exponent = exponent * 2 + bit
                    else
                        mantissa = mantissa * 2 + bit
                    end
                    bitIndex = bitIndex + 1
                end
            end
        end

        local bias = 2 ^ (expBits - 1) - 1
        local maxExponent = 2 ^ expBits - 1
        if exponent == 0 then
            if mantissa == 0 then return sign * 0 end
            return sign * mantissa * 2 ^ (1 - bias - mantBits) -- subnormal
        elseif exponent == maxExponent then
            if mantissa == 0 then return sign * math.huge end
            return 0 / 0 -- NaN
        end
        return sign * (1 + mantissa / 2 ^ mantBits) * 2 ^ (exponent - bias)
    end

    function r.string()
        local len = r.unsigned(2)
        local p = take(len)
        return sub(data, p, p + len - 1)
    end

    function r.done()
        return r.pos > #data
    end

    return r
end

local readPayload

local function readArray(r, count, readOne)
    if count < 0 then fail("longitud negativa", r.pos) end
    local list = {}
    for i = 1, count do list[i] = readOne() end
    return list
end

--- Lee el contenido (payload) de un tag de tipo `tagType`.
readPayload = function(r, tagType, depth)
    if depth > MAX_DEPTH then fail("anidamiento demasiado profundo", r.pos) end

    if tagType == TAG_BYTE then
        return r.signed(1)
    elseif tagType == TAG_SHORT then
        return r.signed(2)
    elseif tagType == TAG_INT then
        return r.signed(4)
    elseif tagType == TAG_LONG then
        return r.long()
    elseif tagType == TAG_FLOAT then
        return r.float(4, 8, 23)
    elseif tagType == TAG_DOUBLE then
        return r.float(8, 11, 52)
    elseif tagType == TAG_BYTE_ARRAY then
        return readArray(r, r.signed(4), function() return r.signed(1) end)
    elseif tagType == TAG_STRING then
        return r.string()
    elseif tagType == TAG_LIST then
        local elementType = r.u8()
        return readArray(r, r.signed(4), function() return readPayload(r, elementType, depth + 1) end)
    elseif tagType == TAG_COMPOUND then
        local compound = {}
        while true do
            local childType = r.u8()
            if childType == TAG_END then return compound end
            local name = r.string()
            compound[name] = readPayload(r, childType, depth + 1)
        end
    elseif tagType == TAG_INT_ARRAY then
        return readArray(r, r.signed(4), function() return r.signed(4) end)
    elseif tagType == TAG_LONG_ARRAY then
        return readArray(r, r.signed(4), r.long)
    end
    fail("tag desconocido " .. tostring(tagType), r.pos)
end

--- Decodifica un NBT binario sin comprimir con raiz nombrada (formato de archivo).
-- @param data string
-- @return table, string  raiz (compound) y su nombre (normalmente "")
function nbt.decode(data)
    local r = newReader(data)
    local rootType = r.u8()
    if rootType ~= TAG_COMPOUND then fail("la raiz no es TAG_Compound", 1) end
    local name = r.string()
    return readPayload(r, rootType, 0), name
end

return nbt
