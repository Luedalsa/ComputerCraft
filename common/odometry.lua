-- odometry.lua
-- Navegacion por dead reckoning: la turtle no tiene GPS, asi que lleva su pose (posicion y
-- rumbo) contando sus propios movimientos en un marco de referencia local (el de la
-- estructura que esta imprimiendo). La pose solo se actualiza DESPUES de que el agente
-- confirma el movimiento: el estado registrado nunca va por delante del efecto real.
--
-- Marco de referencia: el de los .nbt de estructura (x, y, z relativos a su esquina
-- minima). Rumbos: "+x", "+z", "-x", "-z". Girar a la derecha avanza en ese orden
-- (visto desde arriba, en sentido horario: este -> sur -> oeste -> norte en Minecraft).
--
-- Los movimientos no cavan: si algo bloquea el paso se reintenta (puede ser una entidad
-- que pasa) y, si sigue bloqueado, se devuelve el error sin mover la pose.
--
-- Uso:
--   local odometry = require("odometry")
--   local nav = odometry.new({ x = -1, y = 0, z = 0, heading = "+x" })
--   local ok, err = nav:moveTo({ x = 0, y = 1, z = 0 }, "yxz")
--   print(odometry.format(nav:pose()))

local agent = require("agent")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")

local odometry = {}

-- Indice de rumbo -> vector unitario en el plano XZ
local HEADINGS = {
    [0] = { name = "+x", dx = 1, dz = 0 },
    [1] = { name = "+z", dx = 0, dz = 1 },
    [2] = { name = "-x", dx = -1, dz = 0 },
    [3] = { name = "-z", dx = 0, dz = -1 },
}
local HEADING_INDEX = { ["+x"] = 0, ["+z"] = 1, ["-x"] = 2, ["-z"] = 3 }

local DEFAULT_RETRIES = 5
local DEFAULT_RETRY_DELAY = 0.5

--- Distancia Manhattan entre dos posiciones (movimientos minimos sin obstaculos).
function odometry.distance(a, b)
    return math.abs(a.x - b.x) + math.abs(a.y - b.y) + math.abs(a.z - b.z)
end

--- Texto legible de una pose o posicion.
function odometry.format(p)
    local text = ("(%d, %d, %d)"):format(p.x, p.y, p.z)
    if p.heading then text = text .. " " .. p.heading end
    return text
end

local Navigator = {}
Navigator.__index = Navigator

--- Crea un navegador con la pose inicial.
-- @param pose table  { x, y, z, heading = "+x"|"+z"|"-x"|"-z" }
-- @param opts table|nil  { retries = n, retryDelay = s, onMove = function(pose) }
function odometry.new(pose, opts)
    local heading = HEADING_INDEX[pose.heading]
    if not heading then
        error("rumbo invalido: " .. tostring(pose.heading) .. " (usa +x, +z, -x o -z)", 2)
    end
    opts = opts or {}
    return setmetatable({
        x = pose.x, y = pose.y, z = pose.z,
        heading = heading,
        retries = opts.retries or DEFAULT_RETRIES,
        retryDelay = opts.retryDelay or DEFAULT_RETRY_DELAY,
        onMove = opts.onMove,
        moves = 0, -- movimientos confirmados (para contabilidad de combustible)
    }, Navigator)
end

--- Pose actual (copia).
function Navigator:pose()
    return { x = self.x, y = self.y, z = self.z, heading = HEADINGS[self.heading].name }
end

--- Gira hacia el rumbo indicado por el camino mas corto.
-- @return boolean, string|nil
function Navigator:turnTo(headingName)
    local target = HEADING_INDEX[headingName]
    if not target then return false, "rumbo invalido: " .. tostring(headingName) end
    local delta = (target - self.heading) % 4
    if delta == 3 then
        local ok, err = agent.actuator.turnLeft()
        if not ok then return false, "giro: " .. tostring(err) end
        self.heading = target
        return true
    end
    for _ = 1, delta do
        local ok, err = agent.actuator.turnRight()
        if not ok then return false, "giro: " .. tostring(err) end
        self.heading = (self.heading + 1) % 4
    end
    return true
end

--- Un movimiento de un bloque con reintentos; actualiza la pose solo si se confirma.
-- @param direction string  "forward" | "up" | "down"
local function step(self, direction)
    local lastErr
    for attempt = 1, self.retries do
        local ok, err = agent.actuator.move(direction)
        if ok then
            if direction == "up" then
                self.y = self.y + 1
            elseif direction == "down" then
                self.y = self.y - 1
            else
                local h = HEADINGS[self.heading]
                self.x, self.z = self.x + h.dx, self.z + h.dz
            end
            self.moves = self.moves + 1
            if self.onMove then self.onMove(self:pose()) end
            return true
        end
        lastErr = err
        if attempt < self.retries then sleep(self.retryDelay) end
    end
    return false, ("movimiento %s bloqueado en %s: %s"):format(direction, odometry.format(self:pose()), tostring(lastErr))
end

--- Mueve a lo largo de un eje hasta la coordenada `value`.
local function moveAxis(self, axis, value)
    while self[axis] ~= value do
        local ok, err
        if axis == "y" then
            ok, err = step(self, value > self.y and "up" or "down")
        else
            local positive = value > self[axis]
            local ok2, terr = self:turnTo((positive and "+" or "-") .. axis)
            if not ok2 then return false, terr end
            ok, err = step(self, "forward")
        end
        if not ok then return false, err end
    end
    return true
end

--- Va a la posicion `target` recorriendo los ejes en el orden de `axisOrder`
-- (p. ej. "yxz": primero vertical, luego x, luego z). El orden importa: decide por que
-- celdas pasa la turtle, y el que llama lo elige para no atravesar lo ya construido.
-- @return boolean, string|nil
function Navigator:moveTo(target, axisOrder)
    for axis in (axisOrder or "yxz"):gmatch(".") do
        local ok, err = moveAxis(self, axis, target[axis])
        if not ok then return false, err end
    end
    return true
end

return odometry
