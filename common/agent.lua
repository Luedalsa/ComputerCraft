-- agent.lua
-- Agent: la frontera entre la logica del sistema y el nodo fisico (turtle, inventory
-- manager, ...). Es el UNICO modulo que toca las APIs `turtle` y `peripheral`; el resto
-- del codigo (deployer, pitp, cart_unloader, stock manager...) habla con el agente y
-- nunca con el hardware directamente. Es el patron adapter / anti-corruption layer de un
-- sistema distribuido: si cambia el nodo (otra version de CC:Tweaked, otro tipo de
-- actuador, un mock para pruebas), solo cambia este archivo.
--
-- Abstracciones:
--   agent.sensor         lecturas sin efectos (observa el entorno)
--   agent.actuator       acciones con efecto en el mundo (move, turn, place, dig, drop, craft),
--                        la alineacion con el marco de referencia (alignTo), el ciclo de vida
--                        del set (placeSet / adoptSet / releaseSet) y el ciclo fisico del
--                        minecart packet PITP (placeMinecartPacket / collectMinecartPacket)
--   agent.tool           herramientas equipables (pico, wrench...) por lado
--   agent.inventory      estado local del nodo: consultas (incluidos los minecart packet),
--                        snapshots, transferencias, cursor y buffer de items
--   agent.peripherals    service discovery: localiza endpoints (perifericos) por tipo
--   agent.peripheralSet  label del peripheralset en uso (string) o nil. Solo lectura: lo
--                        gobiernan actuator.placeSet / adoptSet / releaseSet
--   agent.pose           pose de la turtle en el marco del set: y, r (0..3), epoch y
--                        uncertain (solo lectura); agent.pose.resync(y, r) la re-sincroniza
--   agent.access         pasarelas (gateways) con temperatura: set, packet, itemBuffer y
--                        fluidBuffer
--   agent.panic          fallo irrecuperable del nodo (STUB)
--
-- Marco de referencia (dead reckoning): la turtle no puede preguntar donde esta, asi que el
-- agente lleva su pose (y, r) relativa al set en uso. Al colocar un set la pose es y=0, r=0
-- y empieza un epoch nuevo (una pose de un epoch viejo no significa nada en el nuevo). El
-- estado se guarda en `agent_state` con write-ahead: antes de mover o girar se anota la pose
-- de destino; si el nodo muere con la orden en vuelo, al arrancar la pose queda `uncertain`
-- (y todos los accesos fuera de servicio) hasta agent.pose.resync(y, r).
--
-- Accesos: un acceso es una pasarela hacia algo que la turtle solo alcanza en cierta pose.
-- Esta caliente (`hot`) si ahora se puede usar y fria (`cold`) si no; ambas propiedades se
-- calculan en cada lectura. heat() / cool() llevan el acceso a cada estado y devuelven
-- ok, error.
--   set          y=0, r=0 y sin herramientas en left/right      heat / cool
--   packet       y=0, r=2                                       heat (no se enfria)
--   itemBuffer   y=0 y un portable storage interface encima     heat / cool; pushToBuffer y
--                                                               pullFromBuffer exigen caliente
--   fluidBuffer  y=1 y un portable fluid interface encima       heat / cool
--
-- Fencing: con un set desplegado (lease activo) no se permite moverse en x ni z; con un
-- buffer caliente no se permite moverse en y. actuator.move devuelve false + el motivo.
--
-- Las partes de turtle (sensor, actuator, tool, inventory) solo funcionan en una turtle;
-- en otra computadora fallan con un error claro. peripherals y panic sirven en cualquier
-- computadora, por eso cart_unloader (inventory manager) tambien usa el agente.
--
-- Peripheral API: de `peripheral` se usa find() para descubrir endpoints por tipo (como en
-- service discovery) y, solo para el listado de diagnostico peripherals.listEndpoints(),
-- getNames() y getType(). Nunca se usa wrap, isPresent ni getMethods: fuera de find() no se
-- obtiene ni se consulta un endpoint por nombre o por lado.
--
-- Peripheralset: minecart contraption con un label (su nombre de item), p. ej.
-- "miau.peripheralset.stock_requester". Solo puede haber UNO en uso a la vez (exclusion
-- mutua sobre el frente de la turtle). agent.peripheralSet es el label del set en uso (el
-- lease); lo fija el agente al colocar o adoptar el set y deployer.lua lo reconcilia con su
-- propio registro.
--
-- Cursor: turtle.select es estado mutable compartido (como un registro global), asi que
-- cada accion del agente que lo necesita lo posiciona por si misma (select + accion) en
-- vez de depender de lo que dejo la operacion anterior.
--
-- Uso:
--   local agent = require("agent")
--   local slot = agent.inventory.findSlot("minecraft:rail")
--   local ok, err = agent.actuator.placeFromInventory("minecraft:rail")
--   local manager = agent.peripherals.discover("inventory_manager")
--   if agent.access.set.cold then agent.access.set.heat() end

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local turtleApi = rawget(_G, "turtle") -- nil si esta computadora no es una turtle

-- De peripheral solo se toman find() (discovery) y getNames()/getType() (listEndpoints)
local peripheralApi = rawget(_G, "peripheral") or {}
local peripheralFind = peripheralApi.find
local peripheralGetNames = peripheralApi.getNames
local peripheralGetType = peripheralApi.getType
assert(peripheralFind, "peripheral.find no disponible")

-- Global de ComputerCraft (se lee con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local fsApi = rawget(_G, "fs")
local textutilsApi = rawget(_G, "textutils")


local SLOT_COUNT = 16

-- Lado de la herramienta -> funcion de la turtle que equipa/desequipa ahi
local EQUIP_FUNCTION_BY_SIDE = {
    left = "equipLeft",
    right = "equipRight",
}

-- Archivo donde el agente guarda su estado durable (pose, set en uso, herramientas guardadas)
local STATE_FILE = "agent_state"

-- Lados con herramienta equipable, en el orden en que se guardan y se reequipan
local TOOL_SIDES = { "left", "right" }

-- Pasarelas de acceso (agent.access); se definen al final de este archivo
local access = {}

local agent = {
    SLOT_COUNT = SLOT_COUNT,
    sensor = {},
    actuator = {},
    tool = {},
    inventory = {},
    peripherals = {},
    access = access,
    -- Ademas: agent.pose (proxy de solo lectura) y agent.peripheralSet (propiedad de solo
    -- lectura); se definen mas abajo, junto al estado que los respalda.
}

local sensor, actuator, tool, inventory, peripherals =
    agent.sensor, agent.actuator, agent.tool, agent.inventory, agent.peripherals

--- API de la turtle; falla si este computador no es una turtle.
local function turtleNode()
    if not turtleApi then
        error("esta operacion requiere una turtle", 3)
    end
    return turtleApi
end

-- pitp_config y pitp_protocol se cargan en la primera llamada, no al cargar este modulo:
-- pitp_protocol requiere agent, asi que hacerlo arriba crearia un ciclo de require.
local function pitpModules()
    return require("pitp_config"), require("pitp_protocol")
end

--- Configuracion del protocolo PITP (pitp_config.lua), que da nombre a los items que la
-- turtle usa (rail, pico, wrench, PSI, PFI). Se carga en la primera llamada.
local function pitpConfig()
    return require("pitp_config")
end

-- ------------------------------------------------------------------ estado durable (pose y set)

-- Estado del agente: lo que la turtle recuerda de si misma porque el mundo no se lo dice.
--   y, r       altura y rotacion (0..3 giros a la derecha) respecto al origen del marco
--   epoch      contador de marcos: cada set colocado inaugura uno nuevo (como un term de
--              consenso: la pose de un epoch viejo no significa nada en el nuevo)
--   set        label del set en uso (el lease), o nil
--   uncertain  true si una orden de movimiento o giro pudo quedar a medias: la pose no es fiable
--   intent     write-ahead: pose a la que se va mientras la orden esta en vuelo
--   bare       { left|right = bool } ledger de lados sin herramienta; respaldo cuando la API
--              de la turtle no puede consultar lo equipado
--   stowed     { left|right = nombre } herramientas quitadas para calentar el acceso al set
local state = { y = 0, r = 0, epoch = 0, uncertain = false, bare = {}, stowed = {} }

--- Guarda el estado (checkpoint). Solo las turtles tienen pose.
local function persist()
    if not (turtleApi and fsApi and textutilsApi) then return end
    local file = fsApi.open(STATE_FILE, "w")
    if not file then return end
    file.write(textutilsApi.serialise(state))
    file.close()
end

local function isRotation(value)
    return type(value) == "number" and value >= 0 and value <= 3 and value % 1 == 0
end

--- Recupera el estado guardado. Una orden en vuelo al morir el nodo deja la pose incierta.
local function loadState()
    if not (turtleApi and fsApi and textutilsApi and fsApi.exists(STATE_FILE)) then return end
    local file = fsApi.open(STATE_FILE, "r")
    if not file then return end
    local data = textutilsApi.unserialise(file.readAll())
    file.close()
    if type(data) ~= "table" then return end

    if type(data.y) == "number" then state.y = data.y end
    if isRotation(data.r) then state.r = data.r end
    if type(data.epoch) == "number" then state.epoch = data.epoch end
    if type(data.set) == "string" then state.set = data.set end
    state.uncertain = data.uncertain == true
    for _, side in ipairs(TOOL_SIDES) do
        if type(data.bare) == "table" and type(data.bare[side]) == "boolean" then
            state.bare[side] = data.bare[side]
        end
        if type(data.stowed) == "table" and type(data.stowed[side]) == "string" then
            state.stowed[side] = data.stowed[side]
        end
    end
    if data.intent ~= nil then
        state.uncertain = true
        persist()
    end
end
loadState()

--- Ejecuta una orden de movimiento o giro de la turtle con write-ahead: anota la pose de
-- destino ANTES de ejecutar y la confirma DESPUES (la pose nunca va por delante del efecto
-- real). Si la orden se interrumpe (Ctrl+T) o el nodo muere, la pose queda incierta porque
-- no se sabe si la orden llego a ejecutarse.
-- @param newY number  y tras la orden
-- @param newR number  r tras la orden
-- @param perform function  la orden; devuelve ok, error
-- @return boolean, string|nil
local function commitTransition(newY, newR, perform)
    if state.uncertain then return perform() end

    state.intent = { y = newY, r = newR }
    persist()
    local completed, ok, err = pcall(perform)
    state.intent = nil
    if not completed then
        state.uncertain = true
        persist()
        error(ok, 0)
    end
    if ok then state.y, state.r = newY, newR end
    persist()
    return ok, err
end

--- Inaugura un marco de referencia nuevo: el set `label` esta delante de la turtle, que pasa
-- a estar en y=0, r=0. Es la unica forma de fijar agent.peripheralSet.
local function beginEpoch(label)
    state.set = label
    state.y, state.r = 0, 0
    state.epoch = state.epoch + 1
    state.uncertain = false
    state.intent = nil
    persist()
end

local poseMethods = {}

--- Declara la pose real de la turtle (para cuando la pose quedo incierta o la turtle se
-- movio a mano). No mueve nada.
-- @param y number  altura respecto al origen del marco (entero)
-- @param r number  giros a la derecha respecto al origen del marco (0..3)
function poseMethods.resync(y, r)
    if type(y) ~= "number" or y % 1 ~= 0 then error("y debe ser un entero", 2) end
    if not isRotation(r) then error("r debe ser 0, 1, 2 o 3", 2) end
    state.y, state.r = y, r
    state.uncertain = false
    state.intent = nil
    persist()
end

-- agent.pose: vista de solo lectura del estado (y, r, epoch, uncertain) y sus operaciones
rawset(agent, "pose", setmetatable({}, {
    __index = function(_, key)
        if key == "y" then return state.y end
        if key == "r" then return state.r end
        if key == "epoch" then return state.epoch end
        if key == "uncertain" then return state.uncertain end
        return poseMethods[key]
    end,
    __newindex = function()
        error("agent.pose es de solo lectura (usa agent.actuator.alignTo o agent.pose.resync)", 2)
    end,
}))

-- agent.peripheralSet: el label del set en uso, de solo lectura para el resto del codigo
setmetatable(agent, {
    __index = function(_, key)
        if key == "peripheralSet" then return state.set end
    end,
    __newindex = function(_, key, value)
        if key == "peripheralSet" then
            error("agent.peripheralSet es de solo lectura (usa agent.actuator.placeSet, adoptSet o releaseSet)", 2)
        end
        rawset(agent, key, value)
    end,
})

-- Fencing vertical: indica si algun buffer impide moverse en y. Se asigna al final del
-- archivo, cuando ya existen los accesos.
local buffersEngaged

-- ------------------------------------------------------------------ panic (STUB)

--- Panico del nodo: un contrato esencial no se puede cumplir y seguir seria peor que parar.
--
-- STUB: de momento solo detiene la ejecucion (fail-stop) con un error que lleva el motivo.
-- TODO: contencion real (dejar la turtle en un estado seguro, avisar al operador o al
-- resto del cluster, registrar el incidente).
--
-- @param reason string  codigo corto del motivo, p. ej. "peripheralset.missing"
-- @param detail string|nil  explicacion para el humano
function agent.panic(reason, detail)
    error(("PANIC [%s] %s"):format(tostring(reason), tostring(detail or "")), 0)
end

-- ------------------------------------------------------------------ sensor

--- Nombre del bloque que hay delante (nil si esta libre).
-- @return string|nil
function sensor.frontBlockName()
    local has, block = turtleNode().inspect()
    return has and block.name or nil
end

--- Nombre del bloque que hay encima (nil si esta libre).
-- @return string|nil
function sensor.upBlockName()
    local has, block = turtleNode().inspectUp()
    return has and block.name or nil
end

--- Nombre del bloque que hay debajo (nil si esta libre).
-- @return string|nil
function sensor.downBlockName()
    local has, block = turtleNode().inspectDown()
    return has and block.name or nil
end

-- Bloque que hay debajo con su estado (propiedades como `facing`), o nil si esta libre.
-- @return table|nil  { name = string, state = table }
function sensor.downBlock()
    local has, block = turtleNode().inspectDown()
    if not has then return nil end
    return { name = block.name, state = block.state or {} }
end

--- Combustible disponible, en movimientos. math.huge si el servidor no exige combustible.
-- @return number
function sensor.fuelLevel()
    local level = turtleNode().getFuelLevel()
    if level == "unlimited" then return math.huge end
    return level
end

-- ------------------------------------------------------------------ inventory

--- Texto legible de un item: "nombre" o "nombre (nombre visible)".
function inventory.describe(name, displayName)
    return displayName and ("%s (%s)"):format(name, displayName) or name
end

local function matches(detail, name, displayName)
    return detail ~= nil
        and detail.name == name
        and (displayName == nil or detail.displayName == displayName)
end

--- Primera ranura con el item (y, si se indica, ese nombre visible).
-- @return number|nil
function inventory.findSlot(name, displayName)
    local t = turtleNode()
    for slot = 1, SLOT_COUNT do
        if matches(t.getItemDetail(slot, displayName ~= nil), name, displayName) then
            return slot
        end
    end
    return nil
end

--- Cantidad total del item en todas las ranuras.
-- @return number
function inventory.countOf(name, displayName)
    local t = turtleNode()
    local total = 0
    for slot = 1, SLOT_COUNT do
        if matches(t.getItemDetail(slot, displayName ~= nil), name, displayName) then
            total = total + t.getItemCount(slot)
        end
    end
    return total
end

--- Primera ranura vacia.
-- @return number|nil
function inventory.findEmptySlot()
    local t = turtleNode()
    for slot = 1, SLOT_COUNT do
        if t.getItemCount(slot) == 0 then return slot end
    end
    return nil
end

--- Cantidad de ranuras vacias.
-- @return number
function inventory.emptySlotCount()
    local t = turtleNode()
    local n = 0
    for slot = 1, SLOT_COUNT do
        if t.getItemCount(slot) == 0 then n = n + 1 end
    end
    return n
end

--- Detalle de una ranura. Sin `detailed` incluye el hash NBT basico (`nbt`), que es lo
-- que usa PITP para identificar el minecart packet; con `detailed` incluye displayName...
-- @return table|nil
function inventory.detail(slot, detailed)
    return turtleNode().getItemDetail(slot, detailed)
end

--- Snapshot del inventario: { nombre = cantidad total } en este instante.
-- Comparar dos snapshots (antes/despues) da el delta confirmado, que es como pitp
-- verifica una entrega (el ack lo da el estado observado, no el mensaje enviado).
-- @return table
function inventory.snapshot()
    local t = turtleNode()
    local counts = {}
    for slot = 1, SLOT_COUNT do
        local detail = t.getItemDetail(slot)
        if detail then counts[detail.name] = (counts[detail.name] or 0) + detail.count end
    end
    return counts
end

--- Iterador perezoso sobre las ranuras ocupadas: for slot, detail in ... do
-- El detalle de cada ranura se lee al llegar a ella, asi que refleja los cambios
-- hechos por el cuerpo del bucle en ranuras anteriores.
function inventory.occupiedSlots()
    local t = turtleNode()
    local slot = 0
    return function()
        while slot < SLOT_COUNT do
            slot = slot + 1
            local detail = t.getItemDetail(slot)
            if detail then return slot, detail end
        end
        return nil
    end
end

local COLD_ITEM_BUFFER =
    "el buffer de items esta frio: calientalo antes con agent.access.itemBuffer.heat()"

--- Mueve el stack de la ranura `slot` de la turtle al buffer (portable storage interface).
-- Solo funciona con el acceso al buffer de items caliente (y=0 y un PSI encima).
-- @param slot number  ranura de la turtle a vaciar
-- @return boolean, string|nil  true si se movio todo, o false y el motivo
function inventory.pushToBuffer(slot)
    local t = turtleNode()
    if not access.itemBuffer.hot then return false, COLD_ITEM_BUFFER end

    local ok, derr = actuator.dropFromSlot(slot, "up")
    if not ok then
        inventory.resetCursor()
        return false, ("no se pudo soltar la ranura %d: %s"):format(slot, tostring(derr))
    end
    if t.getItemCount(slot) > 0 then
        inventory.resetCursor()
        return false, ("el portable storage interface no acepto todo (quedan %d en la ranura %d)")
            :format(t.getItemCount(slot), slot)
    end
    return true
end

--- Saca items del buffer (portable storage interface) al inventario de la turtle.
-- Solo funciona con el acceso al buffer de items caliente. Succiona desde el buffer hacia
-- `slot` / la ranura seleccionada / la primera libre.
-- @param count number|nil  cantidad maxima a sacar (nil = un stack completo, comportamiento de suck)
-- @param slot number|nil  ranura destino; si se omite, se mantiene la seleccionada
-- @return boolean, string|nil  true si se saco algo, o false y el motivo
function inventory.pullFromBuffer(count, slot)
    local t = turtleNode()
    if not access.itemBuffer.hot then return false, COLD_ITEM_BUFFER end
    if slot then t.select(slot) end

    local ok, serr = t.suckUp(count)
    if not ok then return false, tostring(serr or "no se pudo sacar items del buffer") end
    return true
end

--- Mueve hasta `count` items de la ranura `fromSlot` a `toSlot`.
-- La turtle solo apila si `toSlot` esta vacia o tiene el mismo item, asi que el numero
-- movido puede ser menor que `count`.
-- @param fromSlot number  ranura origen
-- @param toSlot number  ranura destino
-- @param count number|nil  maximo a mover (nil = todo el stack)
-- @return number, string|nil  items movidos, o 0 y el motivo si falla
function inventory.transfer(fromSlot, toSlot, count)
    local t = turtleNode()
    if fromSlot == toSlot then return 0 end

    local before = t.getItemCount(fromSlot)
    t.select(fromSlot)
    local ok, err = t.transferTo(toSlot, count)
    if not ok then return 0, tostring(err) end
    return before - t.getItemCount(fromSlot)
end

-- Memoria del flush: items que la turtle movio al buffer y de los que aun no se ha
-- recuperado todo, con la ranura de origen para devolverlos a su sitio. Nil si no hay
-- ningun flush pendiente de deshacer. Se acumula entre flush() consecutivos: unflush()
-- recupera todo lo movido desde la ultima recuperacion.
local flushedManifest = nil

--- Indica si el detalle leido del buffer corresponde a la entrada del manifiesto: mismo
-- item y, si se registraron, mismo nombre visible y mismo hash NBT (los minecart packet
-- se distinguen por su hash).
-- @param entry table  entrada de flushedManifest
-- @param detail table  detalle leido de la turtle
-- @return boolean
local function entryMatches(entry, detail)
    return entry.name == detail.name
        and (entry.displayName == nil or detail.displayName == nil
            or entry.displayName == detail.displayName)
        and (entry.nbt == nil or detail.nbt == nil or entry.nbt == detail.nbt)
end

--- Entradas del manifiesto a las que aun les falta el item leido.
-- @param manifest table
-- @param detail table
-- @return table  lista (vacia si el item no salio del flush)
local function pendingEntries(manifest, detail)
    local entries = {}
    for _, entry in ipairs(manifest) do
        if entry.count > 0 and entryMatches(entry, detail) then
            entries[#entries + 1] = entry
        end
    end
    return entries
end

--- Devuelve al buffer los items ajenos al flush que unflush() tuvo que apartar.
-- @param slots table  lista de ranuras ocupadas por esos items
-- @return boolean, string|nil
local function returnForeignToBuffer(slots)
    for _, slot in ipairs(slots) do
        if inventory.detail(slot) ~= nil then
            local ok, err = inventory.pushToBuffer(slot)
            if not ok then return false, err end
        end
    end
    return true
end

--- Vacia todo el inventario de la turtle en el buffer (portable storage interface).
-- Recuerda lo movido (item, cantidad y ranura de origen) para que inventory.unflush()
-- pueda recuperarlo.
-- @return boolean, string|nil  true si se vacio todo, o false y el motivo
function inventory.flush()
    local manifest = flushedManifest or {}
    for slot, _ in inventory.occupiedSlots() do
        local detail = inventory.detail(slot, true)
        local ok, err = inventory.pushToBuffer(slot)
        if not ok then
            flushedManifest = #manifest > 0 and manifest or nil
            inventory.resetCursor()
            return false, err
        end
        if detail then
            manifest[#manifest + 1] = {
                slot = slot,
                name = detail.name,
                displayName = detail.displayName,
                nbt = detail.nbt,
                count = detail.count,
            }
        end
    end
    flushedManifest = #manifest > 0 and manifest or nil
    inventory.resetCursor()
    return true
end

--- Deshace el flush: recupera del buffer los items que la turtle habia movido alli.
-- Saca stacks del buffer y los devuelve a su ranura de origen (o a otra libre si esa ya
-- esta ocupada). Los items que el buffer entrega y no salieron de un flush se apartan y se
-- devuelven al buffer al final, para no mezclarlos con los recuperados.
-- Si el buffer no contiene todo lo pendiente, recupera lo que haya y conserva el resto en
-- memoria para reintentarlo en otra llamada.
-- @return boolean, string|nil  true si se recupero todo, o false y el motivo
function inventory.unflush()
    if not flushedManifest then
        return false, "no hay ningun flush pendiente de deshacer"
    end

    local manifest = flushedManifest
    local pending = 0
    for _, entry in ipairs(manifest) do pending = pending + entry.count end
    if pending == 0 then
        flushedManifest = nil
        return true
    end

    local foreign = {} -- ranuras con items ajenos al flush, a devolver al buffer al final
    local function giveUp(reason)
        local ok, ferr = returnForeignToBuffer(foreign)
        if not ok then
            reason = reason
                .. (" (ademas, no se pudo devolver al buffer un item ajeno al flush: %s)")
                    :format(tostring(ferr))
        end
        return false, reason
    end

    -- Ranura donde dejar el proximo stack sacado del buffer. Se evitan las ranuras de
    -- origen pendientes: si el buffer entrega un item ajeno y lo ocupa, luego no podria
    -- devolverse a su sitio el item del flush que la necesita.
    local function stagingSlot()
        local t = turtleNode()
        local reserved, fallback = {}, nil
        for _, entry in ipairs(manifest) do
            if entry.count > 0 then reserved[entry.slot] = true end
        end
        for slot = 1, SLOT_COUNT do
            if t.getItemCount(slot) == 0 then
                if not reserved[slot] then return slot end
                fallback = fallback or slot
            end
        end
        return fallback
    end

    while pending > 0 do
        local staging = stagingSlot()
        if not staging then
            return giveUp(("no hay ranuras libres para recuperar %d item(s) del buffer"):format(pending))
        end

        local ok, err = inventory.pullFromBuffer(nil, staging)
        if not ok then
            return giveUp(("el buffer no devolvio los %d item(s) que faltan: %s")
                :format(pending, tostring(err)))
        end
        inventory.resetCursor()

        local detail = inventory.detail(staging, true)
        local entries = detail and pendingEntries(manifest, detail) or nil
        if not entries or #entries == 0 then
            -- Item ajeno: se aparta para seguir sacando y se devuelve al buffer al final.
            foreign[#foreign + 1] = staging
        else
            -- El stack sacado puede cubrir varias entradas (el buffer puede haber unido
            -- stacks del mismo item) e incluso sobrar; se reparte por cantidades.
            local left = detail.count
            for _, entry in ipairs(entries) do
                if left == 0 then break end
                local recovered = math.min(entry.count, left)
                entry.count = entry.count - recovered
                pending = pending - recovered
                left = left - recovered

                -- Se devuelve a su ranura original si sigue libre; si no, se queda donde cayo.
                local target = entry.slot
                if target ~= staging and turtleNode().getItemCount(target) == 0 then
                    inventory.transfer(staging, target, recovered)
                end
            end
        end
    end

    flushedManifest = nil
    local ok, err = returnForeignToBuffer(foreign)
    inventory.resetCursor()
    if not ok then
        return false, ("items recuperados, pero no se pudo devolver al buffer lo que no era del flush: %s")
            :format(tostring(err))
    end
    return true
end

--- Deja el cursor en la ranura 1 (posicion de reposo).
function inventory.resetCursor()
    turtleNode().select(1)
end

-- ------------------------------------------------------------------ minecart packet (PITP)

--- Ranura del inventario con un minecart packet (y, si se indica, con ese hash NBT).
-- Sin hash devuelve el primer minecart packet del protocolo.
-- @param hash string|nil
-- @param exclude table|nil  conjunto { [hash] = true } de carts que no hay que devolver
-- @return number|nil, table|nil  ranura y detalle
function inventory.findPacketSlot(hash, exclude)
    local _, protocol = pitpModules()
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail)
            and not (exclude and detail.nbt and exclude[detail.nbt])
            and (hash == nil or (detail.nbt and detail.nbt:lower() == hash:lower())) then
            return slot, detail
        end
    end
    return nil
end

--- Conjunto de hashes NBT de los minecarts packet que hay ahora en la turtle.
-- Sirve para distinguir el cart recien recogido de otros carts que ya estuvieran.
-- @return table  { [hash] = true }
function inventory.packetHashes()
    local _, protocol = pitpModules()
    local set = {}
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt then
            set[detail.nbt] = true
        end
    end
    return set
end

--- Busca un minecart packet que no estuviera antes (el recien recogido).
-- @param before table  resultado de inventory.packetHashes() antes de colocar el cart
-- @return number|nil, table|nil
function inventory.findNewPacket(before)
    local _, protocol = pitpModules()
    for slot = 1, SLOT_COUNT do
        local detail = inventory.detail(slot, true)
        if protocol.isPacket(detail) and detail.nbt and not before[detail.nbt] then
            return slot, detail
        end
    end
    return nil
end

-- ------------------------------------------------------------------ tool

--- Falla si `side` no es un lado valido para equipar ("left" o "right").
-- @param label string|nil  nombre de la opcion de configuracion, para el mensaje
function tool.assertValidSide(side, label)
    if not EQUIP_FUNCTION_BY_SIDE[side] then
        error(("%s debe ser 'left' o 'right' (recibido: %s)"):format(label or "side", tostring(side)), 2)
    end
end

--- Equipa / desequipa en `side` y mantiene el ledger de lados sin herramienta.
-- Con una ranura vacia seleccionada la orden desequipa: el item pasa a esa ranura.
local function equip(side, slot)
    local t = turtleNode()
    tool.assertValidSide(side, "side")
    t.select(slot)
    local unequipping = t.getItemCount(slot) == 0
    local ok, err = t[EQUIP_FUNCTION_BY_SIDE[side]]()
    if not ok and unequipping and tostring(err):lower():find("nothing to equip", 1, true) then
        ok, err = true, nil -- el lado ya estaba sin herramienta: el estado deseado ya se cumple
    end
    if ok then
        state.bare[side] = unequipping
        persist()
    end
    return ok, err
end

--- Equipa en `side` el item de la ranura `slot`.
-- @return boolean, string|nil
function tool.equipFromSlot(side, slot)
    return equip(side, slot)
end

--- Quita lo equipado en `side` y lo deja en la ranura `slot`, que debe estar vacia
-- (equipar con una ranura vacia seleccionada desequipa y devuelve el item al inventario).
-- @return boolean, string|nil
function tool.unequipIntoSlot(side, slot)
    return equip(side, slot)
end

--- Detalle de lo que hay equipado en `side` (nil si no hay nada o la API no lo soporta).
-- @return table|nil
function tool.equipped(side)
    local t = turtleNode()
    tool.assertValidSide(side, "side")
    local ok, detail
    if side == "left" then
        ok, detail = pcall(function() return t.getEquippedLeft() end)
    else
        ok, detail = pcall(function() return t.getEquippedRight() end)
    end
    return ok and detail or nil
end

-- ------------------------------------------------------------------ actuator

-- Lado -> funcion de la turtle que coloca/usar el item seleccionado en ese lado
local PLACE_FUNCTION_BY_SIDE = {
    front = "place",
    up = "placeUp",
    down = "placeDown",
}

-- Lado -> funcion de la turtle que suelta el stack seleccionado en ese lado
local DROP_FUNCTION_BY_SIDE = {
    front = "drop",
    up = "dropUp",
    down = "dropDown",
}

--- Gira la turtle 90 grados a la derecha (no consume combustible). Actualiza la rotacion r.
-- @return boolean, string|nil
function actuator.turnRight()
    local t = turtleNode()
    return commitTransition(state.y, (state.r + 1) % 4, t.turnRight)
end

--- Gira la turtle 90 grados a la izquierda (no consume combustible). Actualiza la rotacion r.
-- @return boolean, string|nil
function actuator.turnLeft()
    local t = turtleNode()
    return commitTransition(state.y, (state.r - 1) % 4, t.turnLeft)
end

-- Direccion de movimiento -> funcion de la turtle que mueve el nodo un bloque
local MOVE_FUNCTION_BY_DIRECTION = {
    forward = "forward",
    back = "back",
    up = "up",
    down = "down",
}

--- Mueve la turtle un bloque en `direction` (forward, back, up o down). No cava: si el
-- destino esta ocupado falla y la turtle no se mueve (el que llama decide si reintenta).
-- Consume 1 de combustible si el servidor lo exige.
-- Fencing: con un set desplegado no hay movimiento en x ni z (forward/back), y con un
-- buffer caliente no hay movimiento en y (up/down); en ambos casos devuelve false + el motivo.
-- @return boolean, string|nil
function actuator.move(direction)
    local fn = MOVE_FUNCTION_BY_DIRECTION[direction]
    if not fn then return false, "direccion invalida: " .. tostring(direction) end
    local t = turtleNode()

    local ok, err
    if direction == "up" or direction == "down" then
        if buffersEngaged() then
            return false, "movimiento en y prohibido: hay un buffer caliente "
                .. "(enfrialo antes con agent.access.itemBuffer.cool() o agent.access.fluidBuffer.cool())"
        end
        ok, err = commitTransition(state.y + (direction == "up" and 1 or -1), state.r, t[fn])
    else
        if state.set then
            return false, ("movimiento en x/z prohibido: hay un set desplegado (%s)"):format(state.set)
        end
        ok, err = t[fn]()
    end
    if not ok then return false, tostring(err) end
    return true
end

--- Cava el bloque de delante con la herramienta equipada en `toolSide`.
-- @return boolean, string|nil
function actuator.digFront(toolSide)
    local t = turtleNode()
    tool.assertValidSide(toolSide, "toolSide")
    return t.dig(toolSide)
end

--- Cava el bloque de arriba con la herramienta equipada en `toolSide`.
-- @return boolean, string|nil
function actuator.digUp(toolSide)
    local t = turtleNode()
    tool.assertValidSide(toolSide, "toolSide")
    return t.digUp(toolSide)
end

--- Ranura con el item, o nil y el error si no esta en el inventario.
-- @return number|nil, string|nil
local function slotOf(name, displayName)
    local slot = inventory.findSlot(name, displayName)
    if not slot and displayName ~= nil then
        -- displayName es opcional: si el detalle no lo informa, basta con el nombre
        slot = inventory.findSlot(name)
    end
    if not slot then
        return nil, "no hay " .. inventory.describe(name, displayName) .. " en el inventario"
    end
    return slot
end

--- Selecciona el item y lo coloca / usa en `side` (front, up o down).
-- @return boolean, string|nil
local function placeFromInventory(side, name, displayName)
    local t = turtleNode()
    local fn = PLACE_FUNCTION_BY_SIDE[side]
    if not fn then return false, "lado invalido: " .. tostring(side) end

    local slot, serr = slotOf(name, displayName)
    if not slot then return false, serr end
    t.select(slot)
    local ok, err = t[fn]()
    if not ok then return false, tostring(err) end
    return true
end

--- Selecciona la ranura `slot` y coloca / usa su item en `side` (front, up o down).
-- @return boolean, string|nil
function actuator.placeFromSlot(slot, side)
    local t = turtleNode()
    local fn = PLACE_FUNCTION_BY_SIDE[side or "front"]
    if not fn then return false, "lado invalido: " .. tostring(side) end
    t.select(slot)
    local ok, err = t[fn]()
    if not ok then return false, tostring(err) end
    return true
end

--- Selecciona el item y lo coloca / usa delante.
-- @return boolean, string|nil
function actuator.placeFromInventory(name, displayName)
    return placeFromInventory("front", name, displayName)
end

--- Selecciona el item y lo coloca / usa arriba.
-- @return boolean, string|nil
function actuator.placeUpFromInventory(name, displayName)
    return placeFromInventory("up", name, displayName)
end

--- Selecciona el item y lo coloca / usa abajo.
-- @return boolean, string|nil
function actuator.placeDownFromInventory(name, displayName)
    return placeFromInventory("down", name, displayName)
end

--- Coloca con precision el item `name` con placeBlock() de un automata core de Advanced
-- Peripherals (weak automata y derivados). A diferencia de place/placeUp/placeDown, la
-- orientacion del bloque no depende de hacia donde mira la turtle: la fijan las opciones.
-- Requiere un compass de Advanced Peripherals equipado en el otro lado.
--
-- placeBlock usa el item de la ranura seleccionada, por eso esta operacion vive aqui: el
-- cursor (turtle.select) y la llamada al endpoint tienen que ir juntos.
--
-- @param automataSelector  selector del endpoint del automata core (ver discover)
-- @param name string  item a colocar
-- @param options table  opciones de placeBlock:
--   x, y, z   desplazamiento en ejes del MUNDO (no relativos al rumbo), por defecto 0
--   anchor    direccion en la que "se apoya" el bloque; es la que el BlockPlaceContext
--             reporta como direccion de la mirada (getNearestLookingDirection)
--   front     direccion del frente (por defecto = anchor); top (por defecto "up")
--   Direcciones: absolutas (north, south, east, west, up, down) o relativas a la turtle
--   (front, back, left, right, top, bottom).
-- @param displayName string|nil
-- @return boolean, string|nil  true, o false y el error de placeBlock (p. ej.
--   COMPASS_NOT_EQUIPPED, OUT_OF_RANGE, CANNOT_PLACE, o un aviso de cooldown)
function actuator.placeBlockFromInventory(automataSelector, name, options, displayName)
    local t = turtleNode()
    local automata = peripherals.discover(automataSelector)
    if not automata then return false, "no hay automata core equipado" end

    local slot, serr = slotOf(name, displayName)
    if not slot then return false, serr end
    t.select(slot)
    local ok, err = automata.placeBlock(options or {})
    if not ok then return false, tostring(err) end
    return true
end

--- Suelta hacia abajo el stack entero de la ranura `slot`.
-- @return number  cantidad que NO cupo y sigue en la ranura (0 = todo entregado)
function actuator.dropBelow(slot)
    local t = turtleNode()
    t.select(slot)
    t.dropDown()
    return t.getItemCount(slot)
end

--- Suelta el stack de la ranura `slot` en `side` (front, back, left, right, up o down).
-- Para los lados que la turtle no tiene como funcion directa (back/left/right) gira,
-- suelta y vuelve a la orientacion original.
-- @return boolean, string|nil
function actuator.dropFromSlot(slot, side)
    local t = turtleNode()
    t.select(slot)

    if DROP_FUNCTION_BY_SIDE[side] then
        return t[DROP_FUNCTION_BY_SIDE[side]]()
    end

    if side == "back" then
        t.turnRight(); t.turnRight()
        local ok, err = t.drop()
        t.turnRight(); t.turnRight()
        return ok, err
    elseif side == "left" then
        t.turnLeft()
        local ok, err = t.drop()
        t.turnRight()
        return ok, err
    elseif side == "right" then
        t.turnRight()
        local ok, err = t.drop()
        t.turnLeft()
        return ok, err
    end

    return false, "lado invalido: " .. tostring(side)
end

--- Craftea con la rejilla 3x3 de la turtle hasta `limit` veces.
-- La turtle tiene 16 ranuras (4x4) y coloca la rejilla 3x3 en una ventana dentro de ellas;
-- las ranuras que quedan fuera de esa ventana deben estar vacias. Requiere una crafting
-- table equipada. El resultado aparece en `outputSlot` si se indica; si no, en la ranura
-- seleccionada y, si esta ocupada, en la siguiente libre.
-- @param limit number|nil  maximo de crafteos (nil = los que permita la rejilla)
-- @param outputSlot number|nil  ranura destino del resultado (debe estar vacia)
-- @return boolean, string|nil
function actuator.craft(limit, outputSlot)
    local t = turtleNode()
    if outputSlot then t.select(outputSlot) end
    local ok, err = t.craft(limit)
    if not ok then return false, tostring(err) end
    return true
end

-- ------------------------------------------------------------------ marco de referencia y sets

--- Indica si el lado no tiene herramienta equipada. Con getEquippedLeft / getEquippedRight
-- (CC:Tweaked reciente) se consulta al mundo; si la API no existe se usa el ledger
-- `state.bare`, que solo es cierto despues de que el agente haya equipado o desequipado ese
-- lado (hasta entonces se asume que hay algo equipado).
-- @return boolean
local function sideIsBare(side)
    local t = turtleNode()
    local getter
    if side == "left" then
        getter = t.getEquippedLeft
    elseif side == "right" then
        getter = t.getEquippedRight
    end
    if getter then
        local ok, detail = pcall(getter)
        if ok then return not detail end
    end
    return state.bare[side] == true
end

--- Quita las herramientas de ambos lados y anota cuales eran (para restoreTools). Cada
-- herramienta quitada queda en una ranura libre del inventario.
-- @return boolean, string|nil
local function stowTools()
    for _, side in ipairs(TOOL_SIDES) do
        if not sideIsBare(side) then
            local slot = inventory.findEmptySlot()
            if not slot then
                return false, ("no hay ranura libre donde guardar la herramienta de %s"):format(side)
            end
            local ok, err = tool.unequipIntoSlot(side, slot)
            if not ok then
                return false, ("no se pudo desequipar %s: %s"):format(side, tostring(err))
            end
            local removed = inventory.detail(slot)
            if removed then
                state.stowed[side] = removed.name
                persist()
            end
        end
    end
    return true
end

--- Vuelve a equipar las herramientas que stowTools quito, cada una en su lado.
-- @return boolean, string|nil
local function restoreTools()
    for _, side in ipairs(TOOL_SIDES) do
        local name = state.stowed[side]
        if name then
            local slot = inventory.findSlot(name)
            if not slot then
                return false, ("la herramienta guardada de %s (%s) ya no esta en el inventario")
                    :format(side, name)
            end
            local ok, err = tool.equipFromSlot(side, slot)
            if not ok then
                return false, ("no se pudo reequipar %s en %s: %s"):format(name, side, tostring(err))
            end
            state.stowed[side] = nil
            persist()
        end
    end
    return true
end

--- Ejecuta fn(toolSide) con el pico equipado y deja el lado como estaba: si habia otra
-- herramienta se vuelve a equipar, y si no, se quita el pico. Si el pico ya estaba equipado
-- se usa tal cual.
-- @param fn function  recibe el lado del pico y devuelve ok, error
-- @return boolean, string|nil  lo que devuelva fn, o false y el motivo si no hay pico
local function withPickaxe(fn)
    local config = pitpConfig()
    local side, pickaxe = config.PICKAXE_SIDE, config.PICKAXE
    tool.assertValidSide(side, "PICKAXE_SIDE")

    local current = tool.equipped(side)
    if current and current.name == pickaxe then return fn(side) end

    local slot = inventory.findSlot(pickaxe)
    if not slot then return false, "falta en el inventario: " .. pickaxe end
    local equipped, eerr = equip(side, slot)
    if not equipped then return false, "no se pudo equipar el pico: " .. tostring(eerr) end
    -- Lo que hubiera equipado en ese lado ha pasado a la ranura que dejo el pico
    local displaced = inventory.detail(slot)

    local completed, ok, err = pcall(fn, side)

    if displaced then
        local back = inventory.findSlot(displaced.name)
        if back then
            equip(side, back)
        else
            print("Aviso: no se encontro " .. displaced.name .. " para reequiparlo")
        end
    else
        local empty = inventory.findEmptySlot()
        if empty then
            equip(side, empty)
        else
            print("Aviso: inventario lleno, el pico queda equipado")
        end
    end

    if not completed then error(ok, 0) end
    return ok, err
end

--- Lleva la turtle a la pose (y, r) del marco del set: primero se mueve en y y luego gira.
-- Respeta el fencing de move (no se mueve en y con un buffer caliente). Pasar nil en un eje
-- lo deja como esta.
-- @param y number|nil  altura destino (entero)
-- @param r number|nil  rotacion destino (0..3)
-- @return boolean, string|nil
function actuator.alignTo(y, r)
    turtleNode()
    if y ~= nil and (type(y) ~= "number" or y % 1 ~= 0) then error("y debe ser un entero o nil", 2) end
    if r ~= nil and not isRotation(r) then error("r debe ser 0, 1, 2, 3 o nil", 2) end
    if state.uncertain then
        return false, "pose incierta (una orden de movimiento o giro quedo a medias): "
            .. "usa agent.pose.resync(y, r) cuando sepas donde esta la turtle"
    end

    if y ~= nil then
        local direction = y > state.y and "up" or "down"
        for _ = 1, math.abs(y - state.y) do
            local ok, err = actuator.move(direction)
            if not ok then
                return false, ("no se pudo llegar a y=%d (esta en y=%d): %s"):format(y, state.y, tostring(err))
            end
        end
    end

    if r ~= nil then
        local delta = (r - state.r) % 4
        if delta == 3 then
            local ok, err = actuator.turnLeft()
            if not ok then return false, "giro: " .. tostring(err) end
        else
            for _ = 1, delta do
                local ok, err = actuator.turnRight()
                if not ok then return false, "giro: " .. tostring(err) end
            end
        end
    end
    return true
end

--- Coloca el minecart contraption `contraption` (con el label `label`) delante de la turtle.
-- Es lo que inaugura el marco de referencia: la turtle pasa a estar en y=0, r=0 respecto al
-- set (epoch nuevo) y agent.peripheralSet pasa a ser `label` (el lease).
-- @param contraption string  item del carro (minecart contraption)
-- @param label string  label del peripheralset
-- @return boolean, string|nil
function actuator.placeSet(contraption, label)
    turtleNode()
    if state.set then
        return false, ("ya hay un set desplegado: %s"):format(state.set)
    end
    local ok, err = placeFromInventory("front", contraption, label)
    if not ok then return false, err end
    beginEpoch(label)
    return true
end

--- Reconciliacion: adopta como set en uso uno que ya estaba desplegado segun otro registro
-- durable (el de deployer.lua, de antes de que el agente guardara su estado). Se asume que
-- la turtle sigue en el origen del marco (y=0, r=0). No hace nada si el agente ya conoce
-- ese set.
-- @param label string  label del peripheralset
-- @return boolean
function actuator.adoptSet(label)
    turtleNode()
    if type(label) ~= "string" or label == "" then error("label de set invalido", 2) end
    if state.set == label then return true end
    beginEpoch(label)
    return true
end

--- Libera el set en uso (el lease termina): agent.peripheralSet pasa a nil, se acaba el
-- fencing horizontal y la turtle recupera las herramientas que se le quitaron para calentar
-- el acceso al set. Se llama cuando el set ya no esta en el mundo (o se da por perdido).
-- @return boolean, string|nil  false y el motivo si no se pudieron reequipar las herramientas
function actuator.releaseSet()
    local restored, err = true, nil
    if turtleApi then restored, err = restoreTools() end
    state.set = nil
    persist()
    return restored, err
end

-- ------------------------------------------------------------------ minecart packet (PITP)
--
-- Ciclo fisico del minecart packet, igual en el storage cluster y en la computadora
-- solicitante. Toda la interaccion con la turtle (giros, place, digUp, inventario) pasa
-- por el agente.
--
-- Colocar:
--   acceso al packet caliente (y=0, r=2: de espaldas al set) -> rail -> minecart con display
--   name -> acceso al buffer de items caliente (PSI encima)
-- Recoger:
--   acceso al packet caliente -> place() con wrench -> buffer de items frio (pico + digUp)
--
-- La turtle NO vuelve a su orientacion anterior: el acceso al packet no se enfria. El
-- siguiente acceso que lo necesite (p. ej. access.set.heat()) la gira de nuevo.

--- Indica si el nombre de bloque es un rail (normal, powered, detector o activator).
-- @param name string|nil
-- @return boolean
local function isRail(name)
    return type(name) == "string" and name:match("rail$") ~= nil
end

--- Recoge solo el cart (usa el wrench). La turtle ya mira al cart (acceso al packet
-- caliente). No toca el PSI de encima; eso lo hace el enfriado del buffer de items.
-- @return boolean, string|nil
local function pickUpMinecartPacket()
    local config = pitpConfig()
    local placed, perr = actuator.placeFromInventory(config.WRENCH)
    if not placed then return false, "wrench: " .. tostring(perr) end
    sleep(config.SETTLE_DELAY)
    return true
end

--- Coloca un minecart packet en el bloque del acceso al packet (y=0, r=2) y deja caliente
-- el acceso al buffer de items (PSI encima). Si hace falta, la turtle se mueve y gira antes.
-- @param hash string|nil  si se indica, coloca exactamente el cart con ese hash NBT
-- @return boolean, string|nil
function actuator.placeMinecartPacket(hash)
    local config = pitpConfig()

    local cartSlot = inventory.findPacketSlot(hash)
    if not cartSlot then
        if hash then
            return false, "no hay un minecart packet con el hash " .. hash .. " en el inventario"
        end
        return false, "falta en el inventario: " .. config.CART_DISPLAY_NAME
    end

    -- Primero la pose: lo que hay encima y delante depende de donde este la turtle
    local ok, err = access.packet.heat()
    if not ok then return false, "acceso al packet: " .. tostring(err) end

    -- El PSI va encima. Se reutiliza el que ya este colocado de un ciclo anterior; si no
    -- hay nada, hace falta en el inventario. Comprobarlo antes de colocar evita dejar el
    -- cart en el mundo y tener que recuperarlo.
    local up = sensor.upBlockName()
    if up ~= nil and up ~= config.PORTABLE_STORAGE_INTERFACE then
        return false, "el bloque de encima no esta libre: " .. tostring(up)
    end
    if up == nil and not inventory.findSlot(config.PORTABLE_STORAGE_INTERFACE) then
        return false, "falta en el inventario: " .. config.PORTABLE_STORAGE_INTERFACE
    end

    -- El rail se queda en el suelo al recoger el cart; en el siguiente pedido se reutiliza.
    local front = sensor.frontBlockName()
    if isRail(front) then
        -- ya hay via, no hace falta colocar otra
    elseif front ~= nil then
        return false, "el bloque de delante no esta libre: " .. tostring(front)
    else
        if not inventory.findSlot(config.RAIL) then
            return false, "falta en el inventario: " .. config.RAIL
        end
        ok, err = actuator.placeFromInventory(config.RAIL)
        if not ok then return false, "rail: " .. tostring(err) end
    end

    ok, err = actuator.placeFromSlot(cartSlot)
    if not ok then return false, "minecart: " .. tostring(err) end

    ok, err = access.itemBuffer.heat()
    if not ok then
        -- El cart ya esta colocado: recuperarlo para no dejar el puesto ocupado.
        pickUpMinecartPacket()
        return false, "buffer de items: " .. tostring(err)
    end

    sleep(config.SETTLE_DELAY)
    return true
end

--- Recoge el minecart packet colocado en el bloque del acceso al packet y enfria el buffer
-- de items (retira el PSI de encima).
-- @return boolean, string|nil
function actuator.collectMinecartPacket()
    local ok, err = access.packet.heat()
    if not ok then return false, "acceso al packet: " .. tostring(err) end

    local picked, perr = pickUpMinecartPacket()
    if not picked then return false, perr end

    local cooled, cerr = access.itemBuffer.cool()
    if not cooled then return false, tostring(cerr) end
    return true
end

-- ------------------------------------------------------------------ peripherals

--- Normaliza un selector de endpoint. Formas validas:
--   "inventory_manager"                          un tipo
--   { "Create_StockTicker", "stock_ticker" }     varios tipos candidatos (se prueban en orden;
--                                                sirve cuando el tipo varia segun la version)
--   { types = <tipo|lista>, name = "right" }     ademas, solo el que tenga ese nombre fisico
--                                                (lado o nombre de red) para desambiguar
-- @return table, string|nil  lista de tipos y nombre exigido
local function parseSelector(selector)
    local types, wantedName
    if type(selector) == "string" then
        types = { selector }
    elseif type(selector) == "table" then
        local spec = selector.types
        if spec == nil then spec = selector end
        types = type(spec) == "string" and { spec } or spec
        wantedName = selector.name
    end

    local valid = type(types) == "table" and #types > 0
    if valid then
        for _, ptype in ipairs(types) do
            if type(ptype) ~= "string" or ptype == "" then valid = false end
        end
    end
    if wantedName ~= nil and (type(wantedName) ~= "string" or wantedName == "") then valid = false end
    if not valid then
        error("selector de periferico invalido: se esperaba un tipo, una lista de tipos o { types = ..., name = ... }", 3)
    end
    return types, wantedName
end

--- Descubre el primer endpoint que cumple el selector (peripheral.find, por tipo exacto).
-- Se descubre en cada llamada, asi que tolera desconexiones y reconexiones.
-- @return table|nil, string|nil, string|nil  endpoint envuelto, nombre fisico y tipo con el que coincidio
function peripherals.discover(selector)
    local types, wantedName = parseSelector(selector)
    for _, ptype in ipairs(types) do
        local foundName
        -- find llama al filtro con (nombre, endpoint) por cada periferico de ese tipo
        local endpoint = peripheralFind(ptype, function(name)
            if wantedName and name ~= wantedName then return false end
            foundName = foundName or name
            return true
        end)
        if endpoint then return endpoint, foundName, ptype end
    end
    return nil
end

--- Descubre TODOS los endpoints que cumplen el selector (peripheral.find sobre cada tipo).
-- Util cuando varios perifericos del mismo tipo son validos a la vez (p. ej. un modem
-- cableado y otro inalambrico en la misma computadora). Sin duplicados por nombre fisico.
-- @return table  lista de { endpoint = table, name = string, type = string } (vacia si no hay)
function peripherals.discoverAll(selector)
    local types, wantedName = parseSelector(selector)
    local found, seen = {}, {}
    for _, ptype in ipairs(types) do
        -- find llama al filtro con (nombre, endpoint) por cada periferico de ese tipo
        peripheralFind(ptype, function(name, endpoint)
            if wantedName and name ~= wantedName then return false end
            if not seen[name] then
                seen[name] = true
                found[#found + 1] = { endpoint = endpoint, name = name, type = ptype }
            end
            return true
        end)
    end
    return found
end

--- Indica si hay ahora algun endpoint que cumple el selector.
-- @return boolean
function peripherals.isReachable(selector)
    return peripherals.discover(selector) ~= nil
end

--- Lista TODOS los endpoints visibles ahora, sin filtrar por tipo: el volcado completo del
-- registro de servicios, pensado para diagnostico (que ve realmente esta computadora).
-- Es una foto del instante: un endpoint que se desconecta entre getNames y getType se omite.
-- Solo lee nombres y tipos; no envuelve (wrap) ningun endpoint.
-- @return table  lista ordenada por nombre de { name = string, types = { string, ... } }
function peripherals.listEndpoints()
    assert(peripheralGetNames and peripheralGetType, "peripheral.getNames/getType no disponible")
    local endpoints = {}
    for _, name in ipairs(peripheralGetNames()) do
        local types = { peripheralGetType(name) }
        if #types > 0 then
            endpoints[#endpoints + 1] = { name = name, types = types }
        end
    end
    table.sort(endpoints, function(a, b) return a.name < b.name end)
    return endpoints
end

-- ------------------------------------------------------------------ accesos (gateways)
--
-- Ver la descripcion de agent.access al principio del archivo. `hot` y `cold` se calculan
-- en cada lectura a partir de la pose (que lleva el agente) y de lo que se observa en el
-- mundo; con la pose incierta ningun acceso esta caliente.

--- Crea una pasarela con las propiedades de solo lectura hot / cold y las operaciones que
-- tenga (heat, cool; una pasarela sin cool no se puede enfriar a proposito).
-- @param spec table  { isHot = function() -> boolean, heat = function|nil, cool = function|nil }
local function gateway(spec)
    return setmetatable({ heat = spec.heat, cool = spec.cool }, {
        __index = function(_, key)
            if key == "hot" then return spec.isHot() end
            if key == "cold" then return not spec.isHot() end
        end,
        __newindex = function()
            error("la temperatura de un acceso es de solo lectura: usa heat() o cool()", 2)
        end,
    })
end

--- La pose es y (y r, si se indica) y es fiable.
local function poseIs(y, r)
    return not state.uncertain and state.y == y and (r == nil or state.r == r)
end

--- Lleva la turtle a la altura `y` y deja un bloque `blockName` encima (lo reutiliza si ya
-- esta). No se mueve en y si hay otro buffer caliente: eso lo decide el fencing de move.
local function heatBuffer(y, blockName, label)
    local aligned, err = actuator.alignTo(y, nil)
    if not aligned then return false, err end

    local up = sensor.upBlockName()
    if up == blockName then return true end
    if up ~= nil then
        return false, ("el bloque de encima no esta libre: %s"):format(up)
    end

    local placed, perr = actuator.placeUpFromInventory(blockName)
    if not placed then return false, ("%s: %s"):format(label, tostring(perr)) end
    sleep(pitpConfig().SETTLE_DELAY)
    return true
end

--- Retira con el pico (digUp) el bloque `blockName` de encima. Si no hay nada encima el
-- buffer ya esta frio; si hay otra cosa no se toca.
local function coolBuffer(blockName, label)
    local up = sensor.upBlockName()
    if up == nil then return true end
    if up ~= blockName then
        return false, ("encima hay %s, no un %s"):format(up, label)
    end

    local dug, err = withPickaxe(function(toolSide)
        local ok, derr = actuator.digUp(toolSide)
        if not ok then return false, "digUp: " .. tostring(derr) end
        return true
    end)
    if not dug then return false, err end
    return true
end

-- Acceso al set: la turtle esta en y=0, r=0 (de cara al set) y sin herramientas en los
-- lados, que taparian los perifericos del set. heat() se alinea y guarda las herramientas;
-- cool() las reequipa (si la turtle no tenia herramientas no hay nada que reequipar y el
-- acceso solo se enfria moviendo la turtle).
access.set = gateway({
    isHot = function()
        return turtleApi ~= nil and state.set ~= nil and poseIs(0, 0)
            and sideIsBare("left") and sideIsBare("right")
    end,
    heat = function()
        if not state.set then return false, "no hay ningun set desplegado" end
        local aligned, err = actuator.alignTo(0, 0)
        if not aligned then return false, err end
        return stowTools()
    end,
    cool = function()
        return restoreTools()
    end,
})

-- Acceso al minecart packet: la turtle esta en y=0, r=2 (de espaldas al set). Solo se
-- calienta: se enfria al usar otro acceso que la mueva o la gire.
access.packet = gateway({
    isHot = function()
        return turtleApi ~= nil and poseIs(0, 2)
    end,
    heat = function()
        return actuator.alignTo(0, 2)
    end,
})

-- Acceso al buffer de items: y=0 y un portable storage interface encima. Habilita
-- inventory.pushToBuffer / pullFromBuffer.
access.itemBuffer = gateway({
    isHot = function()
        return turtleApi ~= nil and poseIs(0)
            and sensor.upBlockName() == pitpConfig().PORTABLE_STORAGE_INTERFACE
    end,
    heat = function()
        return heatBuffer(0, pitpConfig().PORTABLE_STORAGE_INTERFACE, "portable storage interface")
    end,
    cool = function()
        return coolBuffer(pitpConfig().PORTABLE_STORAGE_INTERFACE, "portable storage interface")
    end,
})

-- Acceso al buffer de fluidos: y=1 y un portable fluid interface encima.
access.fluidBuffer = gateway({
    isHot = function()
        return turtleApi ~= nil and poseIs(1)
            and sensor.upBlockName() == pitpConfig().PORTABLE_FLUID_INTERFACE
    end,
    heat = function()
        return heatBuffer(1, pitpConfig().PORTABLE_FLUID_INTERFACE, "portable fluid interface")
    end,
    cool = function()
        return coolBuffer(pitpConfig().PORTABLE_FLUID_INTERFACE, "portable fluid interface")
    end,
})

-- Fencing vertical de move: un buffer caliente impide moverse en y. Con la pose incierta no
-- se sabe si algun acceso esta caliente, asi que se decide por lo que hay encima.
buffersEngaged = function()
    if state.uncertain then
        local config = pitpConfig()
        local up = sensor.upBlockName()
        return up == config.PORTABLE_STORAGE_INTERFACE or up == config.PORTABLE_FLUID_INTERFACE
    end
    return access.itemBuffer.hot or access.fluidBuffer.hot
end

return agent
