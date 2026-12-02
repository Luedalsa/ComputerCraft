local periph = require("peripherals")

periph.register("stock_ticker", "right")
periph.register("redstone_requester", "left")

local stock_ticker = assert(periph.get("stock_ticker"), "stock_ticker no esta conectado")
local redstone_requester = assert(periph.get("redstone_requester"), "redstone_requester no esta conectado")

-- Globales de ComputerCraft (se leen con rawget para evitar avisos del analizador)
local sleep = assert(rawget(_G, "sleep"), "sleep no disponible")
local epoch = assert(rawget(os, "epoch"), "os.epoch no disponible")

redstone_requester.setConfiguration("strict")

-- Configuración general
local GRID_SLOTS = 9
local FILLER = "minecraft:calcite"
local CHECK_INTERVAL = 10
local PENDING_TIMEOUT = 300
local MAX_BATCH = 64
local MAX_STACK = 64 -- máximo de items por slot del paquete
local DEBUG = true   -- avisa cuando falta un ingrediente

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
    ["create_iron_vaults:iron_vault_upgrade"] = {
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:iron_block",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "create_iron_vaults:vault_upgrade_base",
        [6] = "minecraft:iron_ingot",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:iron_block",
        [9] = "minecraft:iron_ingot",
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
    ["create:deployer"] = {
        [2] = "create:electron_tube",
        [5] = "create:andesite_casing",
        [8] = "create:brass_hand",
    },
    ["minecraft:comparator"] = {
        [2] = "minecraft:redstone_torch",
        [4] = "minecraft:redstone_torch",
        [5] = "minecraft:quartz",
        [6] = "minecraft:redstone_torch",
        [7] = "minecraft:stone",
        [8] = "minecraft:stone",
        [9] = "minecraft:stone",
    },
    ["minecraft:nether_bricks"] = {
        [1] = "minecraft:nether_brick",
        [2] = "minecraft:nether_brick",
        [4] = "minecraft:nether_brick",
        [5] = "minecraft:nether_brick",
    },
    ["minecraft:netherite_ingot"] = {
        [1] = "minecraft:netherite_scrap",
        [2] = "minecraft:netherite_scrap",
        [3] = "minecraft:netherite_scrap",
        [4] = "minecraft:netherite_scrap",
        [5] = "minecraft:gold_ingot",
        [6] = "minecraft:gold_ingot",
        [7] = "minecraft:gold_ingot",
        [8] = "minecraft:gold_ingot",
    },
}

local pressing_recipes = {
    ["create:copper_sheet"] = {
        ["minecraft:copper_ingot"] = 1
    },
    ["create:brass_sheet"] = {
        ["create:brass_ingot"] = 1
    }
}

local mixing_heat_recipes = {
    ["create:brass_ingot"] = {
        ["minecraft:copper_ingot"] = 1,
        ["create:zinc_ingot"] = 1
    }
}

-- Procesadores en bulk (NO ORDENADOS: [item_resultado] = { [ingrediente] = cantidad })
local seething_recipes = {}
local sanding_recipes  = {}
local washing_recipes  = {}
local haunting_recipes = {}
local smoking_recipes  = {}
local smelting_recipes = {
    ["minecraft:nether_brick"] = { ["minecraft:netherrack"] = 1 }
}

local crushing_recipes    = {
    ["minecraft:netherite_scrap"] = { ["minecraft:nether_bricks"] = 100 }
}

---------------------------------------------------------------------
-- PROCESADORES
---------------------------------------------------------------------
local function buildOrdered(recipe)
    local ingredients = {}
    for i = 1, GRID_SLOTS do
        if recipe[i] then
            ingredients[i] = { name = recipe[i], count = 1 }
        else
            -- El relleno nunca se multiplica
            ingredients[i] = { name = FILLER, count = 1, filler = true }
        end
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
    seething = { recipes = seething_recipes,    address = "miau.bulk.seething",    build = buildUnordered, ordered = false },
    sanding  = { recipes = sanding_recipes,     address = "miau.bulk.sanding",     build = buildUnordered, ordered = false },
    washing  = { recipes = washing_recipes,     address = "miau.bulk.washing",     build = buildUnordered, ordered = false },
    haunting = { recipes = haunting_recipes,    address = "miau.bulk.haunting",    build = buildUnordered, ordered = false },
    smoking  = { recipes = smoking_recipes,     address = "miau.bulk.smoking",     build = buildUnordered, ordered = false },
    smelting = { recipes = smelting_recipes,    address = "miau.bulk.smelting",    build = buildUnordered, ordered = false },
    crushing = { recipes = crushing_recipes,    address = "miau.crushing",    build = buildUnordered, ordered = false },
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
    ["minecraft:coarse_dirt"] = { min = 64, target = 64, output = 4 },
    ["minecraft:stone_hoe"]   = { min = 1, target = 1, output = 1 },
    ["create:brass_hand"]     = { min = 1, target = 1, output = 1 },
    ["create_iron_vaults:iron_vault_upgrade"]   = { min = 1, target = 1, output = 1 },
    ["create:brass_sheet"]    = { min = 4, target = 4, output = 1 },
    ["create:deployer"]       = { min = 1, target = 1, output = 1 },
    ["minecraft:comparator"]  = { min = 4, target = 4, output = 1 },
    ["minecraft:nether_brick"]= { min = 64, target = 64, output = 1 },
    ["minecraft:nether_bricks"]= { min = 128, target = 128, output = 1 },
    ["minecraft:netherite_scrap"]= { min = 8, target = 8, output = 1 },
    ["minecraft:netherite_ingot"]= { min = 4, target = 4, output = 1 },
}

---------------------------------------------------------------------
-- VALIDACIÓN E ÍNDICE (ítem -> procesador)
---------------------------------------------------------------------
local registry = {}

for _, proc in pairs(processors) do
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
local warned = {} -- evita repetir el aviso de "faltan ingredientes" cada ciclo

local function now()
    return epoch("utc") / 1000
end

local function getBaseIngredients(item)
    local proc = registry[item]
    return proc.build(proc.recipes[item])
end

-- Multiplica los ingredientes reales; el relleno conserva su cantidad
local function scaleIngredients(ingredients, times)
    local scaled = {}
    for i, ing in ipairs(ingredients) do
        scaled[i] = {
            name = ing.name,
            count = ing.filler and ing.count or ing.count * times,
            filler = ing.filler,
        }
    end
    return scaled
end

-- Máximo de operaciones por paquete sin pasar de un stack por slot (el relleno no cuenta)
local function maxTimesPerPackage(ingredients)
    local maxTimes = MAX_BATCH
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            maxTimes = math.min(maxTimes, math.floor(MAX_STACK / ing.count))
        end
    end
    return math.max(maxTimes, 1)
end

-- Cantidad total por operación de cada ingrediente real.
-- Suma los slots repetidos (ej. 4 slots de brass_sheet = 4 por operación).
local function ingredientDemand(ingredients)
    local demand = {}
    for _, ing in ipairs(ingredients) do
        if not ing.filler then
            demand[ing.name] = (demand[ing.name] or 0) + ing.count
        end
    end
    return demand
end

-- Operaciones que permite el stock disponible y el ingrediente que limita
local function maxTimesByStock(ingredients, stock)
    local maxTimes, limiting = math.huge, nil
    for name, perOp in pairs(ingredientDemand(ingredients)) do
        local possible = math.floor((stock[name] or 0) / perOp)
        if possible < maxTimes then
            maxTimes, limiting = possible, name
        end
    end
    return maxTimes, limiting
end

-- Envía UN solo paquete con los inputs ya multiplicados (sin contador)
local function request(item, times)
    local proc = registry[item]
    local scaled = scaleIngredients(getBaseIngredients(item), times)

    -- Tablas limpias {name, count}, sin el campo "filler".
    -- Crafting siempre tiene 9; pressing/mixing solo los que tengan.
    local stacks = {}
    for i = 1, #scaled do
        stacks[i] = { name = scaled[i].name, count = scaled[i].count }
    end

    redstone_requester.setAddress(proc.address)
    redstone_requester.setRequest(table.unpack(stacks, 1, #stacks))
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
            local base = getBaseIngredients(item)
            local missing = cfg.target - current
            local needed = math.ceil(missing / cfg.output)
            local byStock, limiting = maxTimesByStock(base, stock)
            local times = math.min(needed, maxTimesPerPackage(base), byStock)

            if times > 0 then
                warned[item] = nil
                print(("[%s] %s: %d/%d -> paquete x%d (+%d)"):format(
                    registry[item].address, item, current, cfg.target,
                    times, times * cfg.output))

                local ok = request(item, times)
                if ok ~= false then
                    pending[item] = { expected = current + times * cfg.output, time = t }
                else
                    print("Fallo al solicitar " .. item)
                end
            elseif DEBUG and not warned[item] then
                warned[item] = true
                print(("%s: faltan ingredientes (%s)"):format(item, tostring(limiting)))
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