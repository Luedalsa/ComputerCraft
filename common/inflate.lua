-- inflate.lua
-- Descompresor DEFLATE (RFC 1951) en Lua puro, con los envoltorios gzip (RFC 1952) y
-- zlib (RFC 1950). Solo descomprime: es lo que hace falta para leer los .nbt de
-- estructuras, que Minecraft guarda en gzip. Basado en el disenio de puff.c (zlib):
-- Huffman canonico decodificado bit a bit, sin tablas de busqueda.
--
-- No usa string.unpack ni bit32 (solo aritmetica), asi no depende de que version de
-- Cobalt traiga CC:Tweaked. No verifica el CRC32 / Adler-32 del final: el transporte ya
-- se verifica con el tamano del manifest y el NBT mal formado falla al decodificarse.
--
-- Uso:
--   local inflate = require("inflate")
--   local raw = inflate.decompress(data)        -- detecta gzip / zlib / sin comprimir
--   local raw = inflate.gunzip(data)
--   local raw = inflate.inflateRaw(data, 1)     -- DEFLATE sin envoltorio desde el byte 1
--
-- Opcion `onProgress`: funcion llamada cada ~32 KB de salida. Sirve para ceder el turno
-- (os.queueEvent + os.pullEvent) con archivos grandes y evitar "Too long without yielding".

local byte, char = string.byte, string.char
local unpack = table.unpack or rawget(_G, "unpack")

local inflate = {}

local PROGRESS_EVERY = 32768

-- Tablas de RFC 1951 3.2.5 (indice Lua = simbolo - 257 + 1 para longitudes, simbolo + 1 para distancias)
local LENGTH_BASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                      35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LENGTH_EXTRA = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                       3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DIST_BASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                    257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                    8193, 12289, 16385, 24577 }
local DIST_EXTRA = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                     7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }

-- Orden en que llegan las longitudes del codigo de longitudes (bloques dinamicos)
local CODE_LENGTH_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local MAX_BITS = 15

local function fail(msg)
    error("inflate: " .. msg, 0)
end

-- ------------------------------------------------------------------ lector de bits

--- Lector de bits LSB-first sobre `data` empezando en el byte `start`.
local function newBitReader(data, start)
    local pos, buffer, count = start, 0, 0

    local function bits(n)
        while count < n do
            local b = byte(data, pos)
            if not b then fail("datos truncados") end
            buffer = buffer + b * 2 ^ count
            pos = pos + 1
            count = count + 8
        end
        local scale = 2 ^ n
        local value = buffer % scale
        buffer = (buffer - value) / scale
        count = count - n
        return value
    end

    -- Descarta los bits que quedan del byte actual (bloques sin comprimir)
    local function alignToByte()
        bits(count % 8)
    end

    return bits, alignToByte
end

-- ------------------------------------------------------------------ Huffman

--- Construye un codigo Huffman canonico a partir de las longitudes (indexadas desde 0).
local function buildHuffman(lengths, n)
    local count = {}
    for len = 0, MAX_BITS do count[len] = 0 end
    for symbol = 0, n - 1 do
        local len = lengths[symbol] or 0
        count[len] = count[len] + 1
    end

    local offset = { [1] = 0 }
    for len = 1, MAX_BITS - 1 do
        offset[len + 1] = offset[len] + count[len]
    end

    local symbols = {}
    for symbol = 0, n - 1 do
        local len = lengths[symbol] or 0
        if len ~= 0 then
            symbols[offset[len]] = symbol
            offset[len] = offset[len] + 1
        end
    end
    return { count = count, symbols = symbols }
end

--- Decodifica un simbolo leyendo bit a bit (puff.c: decode()).
local function decodeSymbol(huffman, bits)
    local code, first, index = 0, 0, 0
    local count = huffman.count
    for len = 1, MAX_BITS do
        code = code + bits(1)
        local c = count[len]
        if code - c < first then
            return huffman.symbols[index + (code - first)]
        end
        index = index + c
        first = (first + c) * 2
        code = code * 2
    end
    fail("codigo Huffman invalido")
end

local fixedLiteral, fixedDistance

local function fixedCodes()
    if not fixedLiteral then
        local lengths = {}
        for s = 0, 143 do lengths[s] = 8 end
        for s = 144, 255 do lengths[s] = 9 end
        for s = 256, 279 do lengths[s] = 7 end
        for s = 280, 287 do lengths[s] = 8 end
        fixedLiteral = buildHuffman(lengths, 288)

        local dist = {}
        for s = 0, 29 do dist[s] = 5 end
        fixedDistance = buildHuffman(dist, 30)
    end
    return fixedLiteral, fixedDistance
end

local function dynamicCodes(bits)
    local nLiteral = bits(5) + 257
    local nDistance = bits(5) + 1
    local nCodeLength = bits(4) + 4
    if nLiteral > 286 or nDistance > 30 then fail("bloque dinamico invalido") end

    local clLengths = {}
    for i = 1, 19 do clLengths[CODE_LENGTH_ORDER[i]] = 0 end
    for i = 1, nCodeLength do clLengths[CODE_LENGTH_ORDER[i]] = bits(3) end
    local clCode = buildHuffman(clLengths, 19)

    local lengths, index, total = {}, 0, nLiteral + nDistance
    while index < total do
        local symbol = decodeSymbol(clCode, bits)
        if symbol < 16 then
            lengths[index] = symbol
            index = index + 1
        else
            local value, repeatCount = 0, 0
            if symbol == 16 then
                if index == 0 then fail("repeticion sin longitud previa") end
                value = lengths[index - 1]
                repeatCount = 3 + bits(2)
            elseif symbol == 17 then
                repeatCount = 3 + bits(3)
            else
                repeatCount = 11 + bits(7)
            end
            if index + repeatCount > total then fail("demasiadas longitudes") end
            for _ = 1, repeatCount do
                lengths[index] = value
                index = index + 1
            end
        end
    end
    if (lengths[256] or 0) == 0 then fail("falta el codigo de fin de bloque") end

    local distLengths = {}
    for i = 0, nDistance - 1 do distLengths[i] = lengths[nLiteral + i] end
    return buildHuffman(lengths, nLiteral), buildHuffman(distLengths, nDistance)
end

-- ------------------------------------------------------------------ salida

local function outputToString(out)
    local parts, CHUNK = {}, 4096
    for i = 1, #out, CHUNK do
        parts[#parts + 1] = char(unpack(out, i, math.min(i + CHUNK - 1, #out)))
    end
    return table.concat(parts)
end

-- ------------------------------------------------------------------ API

--- Descomprime un flujo DEFLATE sin envoltorio.
-- @param data string
-- @param start number|nil  byte donde empieza el flujo (por defecto 1)
-- @param opts table|nil  { onProgress = function(bytesOut) }
-- @return string
function inflate.inflateRaw(data, start, opts)
    local onProgress = opts and opts.onProgress
    local bits, alignToByte = newBitReader(data, start or 1)
    local out, n, nextProgress = {}, 0, PROGRESS_EVERY

    repeat
        local last = bits(1) == 1
        local blockType = bits(2)

        if blockType == 0 then
            -- Bloque sin comprimir: LEN, NLEN y los bytes tal cual
            alignToByte()
            local len, nlen = bits(16), bits(16)
            if len + nlen ~= 65535 then fail("bloque sin comprimir corrupto") end
            for _ = 1, len do
                n = n + 1
                out[n] = bits(8)
            end
        elseif blockType == 1 or blockType == 2 then
            local literal, distance
            if blockType == 1 then
                literal, distance = fixedCodes()
            else
                literal, distance = dynamicCodes(bits)
            end

            while true do
                local symbol = decodeSymbol(literal, bits)
                if symbol < 256 then
                    n = n + 1
                    out[n] = symbol
                elseif symbol == 256 then
                    break
                else
                    symbol = symbol - 256
                    if symbol > 29 then fail("longitud invalida") end
                    local length = LENGTH_BASE[symbol] + bits(LENGTH_EXTRA[symbol])
                    local d = decodeSymbol(distance, bits) + 1
                    if d > 30 then fail("distancia invalida") end
                    local dist = DIST_BASE[d] + bits(DIST_EXTRA[d])
                    if dist > n then fail("distancia fuera de la ventana") end
                    for _ = 1, length do
                        n = n + 1
                        out[n] = out[n - dist]
                    end
                end
            end
        else
            fail("tipo de bloque invalido")
        end

        if onProgress and n >= nextProgress then
            onProgress(n)
            nextProgress = n + PROGRESS_EVERY
        end
    until last

    return outputToString(out)
end

-- Banderas del encabezado gzip
local FHCRC, FEXTRA, FNAME, FCOMMENT = 2, 4, 8, 16

local function hasFlag(flags, flag)
    return math.floor(flags / flag) % 2 == 1
end

--- Descomprime un archivo gzip (un solo miembro).
-- @return string
function inflate.gunzip(data, opts)
    local id1, id2, method, flags = byte(data, 1, 4)
    if id1 ~= 0x1f or id2 ~= 0x8b then fail("no es gzip") end
    if method ~= 8 then fail("metodo de compresion no soportado: " .. tostring(method)) end

    local pos = 11 -- 10 bytes de encabezado fijo
    if hasFlag(flags, FEXTRA) then
        local lo, hi = byte(data, pos, pos + 1)
        pos = pos + 2 + lo + hi * 256
    end
    if hasFlag(flags, FNAME) then pos = assert(data:find("\0", pos, true), "gzip: FNAME sin terminar") + 1 end
    if hasFlag(flags, FCOMMENT) then pos = assert(data:find("\0", pos, true), "gzip: FCOMMENT sin terminar") + 1 end
    if hasFlag(flags, FHCRC) then pos = pos + 2 end

    return inflate.inflateRaw(data, pos, opts)
end

--- Descomprime un flujo zlib.
-- @return string
function inflate.unzlib(data, opts)
    local cmf, flg = byte(data, 1, 2)
    if not cmf or cmf % 16 ~= 8 or (cmf * 256 + flg) % 31 ~= 0 then fail("no es zlib") end
    if hasFlag(flg, 32) then fail("zlib con diccionario predefinido no soportado") end
    return inflate.inflateRaw(data, 3, opts)
end

--- Detecta el envoltorio y descomprime. Si no reconoce gzip ni zlib devuelve los datos
-- tal cual (un NBT sin comprimir empieza con el tag 10, TAG_Compound).
-- @return string, string  datos y formato detectado ("gzip" | "zlib" | "raw")
function inflate.decompress(data, opts)
    local b1, b2 = byte(data, 1, 2)
    if b1 == 0x1f and b2 == 0x8b then
        return inflate.gunzip(data, opts), "gzip"
    end
    if b1 and b2 and b1 % 16 == 8 and (b1 * 256 + b2) % 31 == 0 then
        return inflate.unzlib(data, opts), "zlib"
    end
    return data, "raw"
end

return inflate
