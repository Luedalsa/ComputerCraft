local periph = require("peripherals")

periph.register("stock_ticker", "right")
periph.register("redstone_requester", "left")

local stock_ticker = periph.get("stock_ticker")
local redstone_requester = periph.get("redstone_requester")

redstone_requester.setConfiguration("strict")

-- Configuración general
local GRID_SLOTS = 9
local FILLER = "minecraft:calcite"
local CHECK_INTERVAL = 10
local PENDING_TIMEOUT = 300
local MAX_BATCH = 16

---------------------------------------------------------------------
-- RECETAS
-- crafting_recipes: ORDENADAS  -> [slot] = item (los vacíos se llenan con calcita)
-- resto:            NO ORDENADAS -> [item] = cantidad por operación
---------------------------------------------------------------------
local crafting_recipes = {
    ["minecraft:stone_sword"] = {
        [2] = "minecraft:cobblestone",
        [5] = "minecraft:cobblestone",
        [8] = "minecraft:stick"
    },
    ["create:fluid_pipe"] = {
        [4] = "create:copper_sheet",
        [5] = "minecraft:copper_ingot",
        [6] = "create:copper_sheet"
    },
    ["create:brass_nugget"] = {
        [1] = "create:brass_ingot",
    },
    ["create_iron_vaults:vault_upgrade_base"] = {
        [2] = "create:brass_nugget",
        [4] = "create:brass_nugget",
        [5] = "create:andesite_alloy",
        [6] = "create:brass_nugget",
        [8] = "create:brass_nugget",
    },
    ["minecraft:coarse_dirt"] = {
        [1] = "minecraft:dirt",
        [2] = "minecraft:gravel",
        [4] = "minecraft:gravel",
        [5] = "minecraft:dirt",
    },
    ["minecraft:stone_hoe"] = {
        [1] = "minecraft:cobblestone",
        [2] = "minecraft:cobblestone",
        [5] = "minecraft:stick",
        [8] = "minecraft:stick",
    },
    ["create:brass_hand"] = {
        [2] = "create:andesite_alloy",
        [4] = "create:brass_sheet",
        [5] = "create:brass_sheet",
        [6] = "create:brass_sheet",
        [8] = "create:brass_sheet",
    },
}

local pressing_recipes = {
    ["create:copper_sheet"] = {
        ["minecraft:copper_ingot"] = 1
    }
}

local mixing_heat_recipes = {
    ["create:brass_ingot"] = {
        ["minecraft:copper_ingot"] = 1,
        ["create:zinc_ingot"] = 1
    }
}

---------------------------------------------------------------------
-- PROCESADORES
---------------------------------------------------------------------
local function buildOrdered(recipe)
    local ingredients = {}
    for i = 1, GRID_SLOTS do
        ingredients[i] = { name = recipe[i] or FILLER, count = 1 }
    end
    return ingredients
end

local function buildUnordered(recipe)
    local names = {}
    for name in pairs(recipe) do names[#names + 1] = name end
    table.sort(names) -- orden estable entre ciclos

    local ingredients = {}
    for _, name in ipairs(names) do
        ingredients[#ingredients + 1] = { name = name, count = recipe[name] }
    end
    return ingredients
end

local processors = {
    crafting = { recipes = crafting_recipes,    address = "miau.crafting",    build = buildOrdered,   ordered = true  },
    pressing = { recipes = pressing_recipes,    address = "miau.pressing",    build = buildUnordered, ordered = false },
    mixing   = { recipes = mixing_heat_recipes, address = "miau.mixing.heat", build = buildUnordered, ordered = false },
}

---------------------------------------------------------------------
-- STOCK OBJETIVO
---------------------------------------------------------------------
local limits = {
    ["minecraft:stone_sword"] = { min = 1,  target = 1,  output = 1 },
    ["create:fluid_pipe"]     = { min = 64, target = 64, output = 4 },
    ["create:copper_sheet"]   = { min = 64, target = 64, output = 1 },
    ["create:brass_ingot"]    = { min = 64, target = 64, output = 2 },
    ["create_iron_vaults:vault_upgrade_base"]    = { min = 64, target = 64, output = 2 },
    ["create:brass_nugget"]   = { min = 64, target = 64, output = 9 },
    ["minecraft:coarse_dirt"] = { min = 4, target = 4, output = 4 },
    ["minecraft:stone_hoe"]   = { min = 1, target = 1, output = 1 },
    ["create:brass_hand"]     = { min = 1, target = 1, output = 1 },
}

---------------------------------------------------------------------
-- VALIDACIÓN E ÍNDICE (ítem -> procesador)
---------------------------------------------------------------------
local registry = {}

for procName, proc in pairs(processors) do
    for item, recipe in pairs(proc.recipes) do
        assert(not registry[item], "Receta duplicada en varios tipos: " .. item)

        if proc.ordered then
            for slot, name in pairs(recipe) do
                assert(type(slot) == "number" and slot >= 1 and slot <= GRID_SLOTS,
                    ("Slot inválido %s en %s"):format(tostring(slot), item))
                assert(type(name) == "string", "Ingrediente inválido en " .. item)
            end
        else
            local n = 0
            for name, count in pairs(recipe) do
                assert(type(count) == "number" and count > 0,
                    ("Cantidad inválida de %s en %s"):format(name, item))
                n = n + 1
            end
            assert(n > 0 and n <= GRID_SLOTS, "Número de ingredientes inválido en " .. item)
        end

        registry[item] = proc
    end
end

for item in pairs(limits) do
    assert(registry[item], "Falta receta para: " .. item)
end

---------------------------------------------------------------------
-- LÓGICA
---------------------------------------------------------------------
local pending = {}

local function now()
    return os.epoch("utc") / 1000
end

local function request(item, times)
    local proc = registry[item]
    local ingredients = proc.build(proc.recipes[item])

    redstone_requester.setAddress(proc.address)
    redstone_requester.setRequest(times, table.unpack(ingredients, 1, #ingredients))
    return redstone_requester.request()
end

local function getStock()
    local stock = {}
    for _, entry in ipairs(stock_ticker.stock()) do
        stock[entry.name] = (stock[entry.name] or 0) + entry.count
    end
    return stock
end

local function checkStock()
    local stock = getStock()
    local t = now()

    for item, cfg in pairs(limits) do
        local current = stock[item] or 0
        local p = pending[item]

        if p and (current >= p.expected or t - p.time >= PENDING_TIMEOUT) then
            pending[item] = nil
            p = nil
        end

        if not p and current < cfg.min then
            local missing = cfg.target - current
            local times = math.min(math.ceil(missing / cfg.output), MAX_BATCH)

            if times > 0 then
                print(("[%s] %s: %d/%d -> x%d"):format(
                    registry[item].address, item, current, cfg.target, times))

                local ok = request(item, times)
                if ok ~= false then
                    pending[item] = { expected = current + times * cfg.output, time = t }
                else
                    print("Fallo al solicitar " .. item)
                end
            end
        end
    end
end

while true do
    local ok, err = pcall(checkStock)
    if not ok then
        print("Error: " .. tostring(err))
    end
    sleep(CHECK_INTERVAL)
end