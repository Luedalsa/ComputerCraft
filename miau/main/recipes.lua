-- recipes.lua
-- Datos puros: todas las recetas, agrupadas por tipo de procesador.
--   crafting: ORDENADAS    -> [slot] = item (los vacios se llenan con relleno)
--   resto:    NO ORDENADAS -> [item_resultado] = { [ingrediente] = cantidad por operacion }

local crafting = {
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
    ["minecraft:iron_bars"] = {
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:iron_ingot",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "minecraft:iron_ingot",
        [6] = "minecraft:iron_ingot",
    },
    ["minecraft:redstone_block"] = {
        [1] = "minecraft:redstone",
        [2] = "minecraft:redstone",
        [3] = "minecraft:redstone",
        [4] = "minecraft:redstone",
        [5] = "minecraft:redstone",
        [6] = "minecraft:redstone",
        [7] = "minecraft:redstone",
        [8] = "minecraft:redstone",
        [9] = "minecraft:redstone",
    },
    ["advancedperipherals:peripheral_casing"] = {
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:iron_bars",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_bars",
        [5] = "minecraft:redstone_block",
        [6] = "minecraft:iron_bars",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:iron_bars",
        [9] = "minecraft:iron_ingot",
    },
    ["minecraft:chest"] = {
        [1] = "ars_nouveau:archwood_planks",
        [2] = "ars_nouveau:archwood_planks",
        [3] = "ars_nouveau:archwood_planks",
        [4] = "ars_nouveau:archwood_planks",
        [6] = "ars_nouveau:archwood_planks",
        [7] = "ars_nouveau:archwood_planks",
        [8] = "ars_nouveau:archwood_planks",
        [9] = "ars_nouveau:archwood_planks",
    },
    ["minecraft:observer"] = {
        [1] = "minecraft:cobblestone",
        [2] = "minecraft:cobblestone",
        [3] = "minecraft:cobblestone",
        [4] = "minecraft:redstone",
        [5] = "minecraft:redstone",
        [6] = "minecraft:quartz",
        [7] = "minecraft:cobblestone",
        [8] = "minecraft:cobblestone",
        [9] = "minecraft:cobblestone",
    },
    ["advancedperipherals:memory_card"] = {
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:glass",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "minecraft:observer",
        [6] = "minecraft:iron_ingot",
        [8] = "minecraft:gold_ingot",
    },
    ["advancedperipherals:inventory_manager"] = {
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:chest",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:chest",
        [5] = "advancedperipherals:peripheral_casing",
        [6] = "minecraft:chest",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:chest",
        [9] = "minecraft:iron_ingot",
    }
}

local pressing = {
    ["create:copper_sheet"] = {
        ["minecraft:copper_ingot"] = 1
    },
    ["create:brass_sheet"] = {
        ["create:brass_ingot"] = 1
    }
}

local mixing = {
    ["create:brass_ingot"] = {
        ["minecraft:copper_ingot"] = 1,
        ["create:zinc_ingot"] = 1
    }
}

local washing = {
    ["minecraft:redstone"] = { ["create:crushed_raw_iron"] = 4 },
}

local smelting = {
    ["minecraft:nether_brick"] = { ["minecraft:netherrack"] = 1 },
    ["minecraft:charcoal"] = { ["ars_nouveau:red_archwood_log"] = 1 }
}

local crushing = {
    ["minecraft:netherite_scrap"] = { ["minecraft:nether_bricks"] = 100 },
    ["minecraft:string"] = { ["minecraft:white_wool"] = 1 },
}

local sawing = {
    ["ars_nouveau:stripped_red_archwood_log"] = { ["ars_nouveau:red_archwood_log"] = 1 },
    ["ars_nouveau:archwood_planks"] = { ["ars_nouveau:stripped_red_archwood_log"] = 1 },
}

return {
    crafting = crafting,
    pressing = pressing,
    mixing   = mixing,
    seething = {},
    sanding  = {},
    washing  = washing,
    haunting = {},
    smoking  = {},
    smelting = smelting,
    crushing = crushing,
    sawing = sawing,
}
