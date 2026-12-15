-- recipes.lua
-- GENERADO por tools/gen-catalog.mjs a partir de tools/want.json. No editar a mano:
-- los cambios se pierden al regenerar. Edita want.json y ejecuta: node tools/gen-catalog.mjs
--   crafting: ORDENADAS    -> [slot] = item | { lista de prioridad } (los vacios se llenan con relleno)
--   resto:    NO ORDENADAS -> [item_resultado] = { [ingrediente] = cantidad por operacion }
--   tag (#...): lista de prioridad; se usa el primer item que alcance y, si no, el siguiente:
--     crafting: [slot] = { "mod:a", "mod:b" }    resto: ["#tag"] = { count = n, items = { "mod:a", "mod:b" } }
--   infusing: como el resto, mas el item que aporta el infuse type (p. ej. polvo de redstone = 10 mB)
--   compacting: { output = n, items = { como el resto }, fluids = { [fluido] = mB por operacion } }

local crafting = {
    ["advancedperipherals:block_reader"] = { -- advancedperipherals:block_reader; #c:ingots/iron -> minecraft:iron_ingot; #c:storage_blocks/redstone -> minecraft:redstone_block; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:storage_blocks/redstone -> minecraft:redstone_block; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:redstone_block",
        [3] = "minecraft:iron_ingot",
        [4] = "computercraft:wired_modem_full",
        [5] = "advancedperipherals:peripheral_casing",
        [6] = "minecraft:observer",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:redstone_block",
        [9] = "minecraft:iron_ingot",
    },
    ["advancedperipherals:inventory_manager"] = { -- advancedperipherals:inventory_manager; #c:ingots/iron -> minecraft:iron_ingot; #c:chests -> minecraft:chest; #c:ingots/iron -> minecraft:iron_ingot; #c:chests -> minecraft:chest; #c:chests -> minecraft:chest; #c:ingots/iron -> minecraft:iron_ingot; #c:chests -> minecraft:chest; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:chest",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:chest",
        [5] = "advancedperipherals:peripheral_casing",
        [6] = "minecraft:chest",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:chest",
        [9] = "minecraft:iron_ingot",
    },
    ["advancedperipherals:memory_card"] = { -- advancedperipherals:memory_card; #c:ingots/iron -> minecraft:iron_ingot; #c:glass_blocks/cheap -> minecraft:glass > minecraft:white_stained_glass > minecraft:orange_stained_glass (+15); #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/gold -> minecraft:gold_ingot
        [1] = "minecraft:iron_ingot",
        [2] = { "minecraft:glass", "minecraft:white_stained_glass", "minecraft:orange_stained_glass", "minecraft:magenta_stained_glass", "minecraft:light_blue_stained_glass", "minecraft:yellow_stained_glass", "minecraft:lime_stained_glass", "minecraft:pink_stained_glass", "minecraft:gray_stained_glass", "minecraft:light_gray_stained_glass", "minecraft:cyan_stained_glass", "minecraft:purple_stained_glass", "minecraft:blue_stained_glass", "minecraft:brown_stained_glass", "minecraft:green_stained_glass", "minecraft:red_stained_glass", "minecraft:black_stained_glass", "aether:quicksoil_glass" },
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "minecraft:observer",
        [6] = "minecraft:iron_ingot",
        [8] = "minecraft:gold_ingot",
    },
    ["advancedperipherals:peripheral_casing"] = { -- advancedperipherals:peripheral_casing; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:storage_blocks/redstone -> minecraft:redstone_block; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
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
    ["computercraft:monitor_advanced"] = { -- manual
        [1] = "minecraft:gold_ingot",
        [2] = "minecraft:gold_ingot",
        [3] = "minecraft:gold_ingot",
        [4] = "minecraft:gold_ingot",
        [5] = "minecraft:glass_pane",
        [6] = "minecraft:gold_ingot",
        [7] = "minecraft:gold_ingot",
        [8] = "minecraft:gold_ingot",
        [9] = "minecraft:gold_ingot",
    },
    ["computercraft:turtle_advanced"] = { -- manual
        [1] = "minecraft:gold_ingot",
        [2] = "minecraft:gold_ingot",
        [3] = "minecraft:gold_ingot",
        [4] = "minecraft:gold_ingot",
        [5] = "computercraft:computer_advanced",
        [6] = "minecraft:gold_ingot",
        [7] = "minecraft:gold_ingot",
        [8] = "minecraft:chest",
        [9] = "minecraft:gold_ingot",
    },
    ["computercraft:wired_modem"] = { -- computercraft:wired_modem; #c:dusts/redstone -> minecraft:redstone
        [1] = "minecraft:stone",
        [2] = "minecraft:stone",
        [3] = "minecraft:stone",
        [4] = "minecraft:stone",
        [5] = "minecraft:redstone",
        [6] = "minecraft:stone",
        [7] = "minecraft:stone",
        [8] = "minecraft:stone",
        [9] = "minecraft:stone",
    },
    ["computercraft:wired_modem_full"] = { -- computercraft:wired_modem_full_from
        [1] = "computercraft:wired_modem",
    },
    ["computercraft:wireless_modem_advanced"] = { -- computercraft:wireless_modem_advanced; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot
        [1] = "minecraft:gold_ingot",
        [2] = "minecraft:gold_ingot",
        [3] = "minecraft:gold_ingot",
        [4] = "minecraft:gold_ingot",
        [5] = "minecraft:ender_eye",
        [6] = "minecraft:gold_ingot",
        [7] = "minecraft:gold_ingot",
        [8] = "minecraft:gold_ingot",
        [9] = "minecraft:gold_ingot",
    },
    ["create_iron_vaults:iron_vault_upgrade"] = { -- create_iron_vaults:iron_vault_upgrade_direct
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
    ["create_iron_vaults:vault_upgrade_base"] = { -- create_iron_vaults:vault_upgrade_base
        [2] = "create:brass_nugget",
        [4] = "create:brass_nugget",
        [5] = "create:andesite_alloy",
        [6] = "create:brass_nugget",
        [8] = "create:brass_nugget",
    },
    ["create_mobile_packages:bee_port"] = { -- create_mobile_packages:bee_port
        [1] = "create:andesite_alloy",
        [2] = "create:andesite_alloy",
        [3] = "create:andesite_alloy",
        [4] = "create:andesite_alloy",
        [5] = "create:transmitter",
        [6] = "create:andesite_alloy",
        [7] = "create:andesite_casing",
        [8] = "create:andesite_casing",
        [9] = "create:andesite_casing",
    },
    ["create:brass_funnel"] = { -- create:crafting/logistics/brass_funnel; #c:ingots/brass -> create:brass_ingot
        [2] = "create:electron_tube",
        [5] = "create:brass_ingot",
        [8] = "minecraft:dried_kelp",
    },
    ["create:brass_hand"] = { -- create:crafting/kinetics/brass_hand; #c:plates/brass -> create:brass_sheet; #c:plates/brass -> create:brass_sheet; #c:plates/brass -> create:brass_sheet; #c:plates/brass -> create:brass_sheet
        [2] = "create:andesite_alloy",
        [4] = "create:brass_sheet",
        [5] = "create:brass_sheet",
        [6] = "create:brass_sheet",
        [8] = "create:brass_sheet",
    },
    ["create:brass_nugget"] = { -- create:crafting/materials/brass_nugget_from_decompacting; #c:ingots/brass -> create:brass_ingot
        [1] = "create:brass_ingot",
    },
    ["create:cart_assembler"] = { -- create:crafting/kinetics/cart_assembler; #c:dusts/redstone -> minecraft:redstone; #minecraft:logs -> minecraft:dark_oak_log > minecraft:dark_oak_wood > minecraft:stripped_dark_oak_log (+71); #minecraft:logs -> minecraft:dark_oak_log > minecraft:dark_oak_wood > minecraft:stripped_dark_oak_log (+71)
        [1] = "create:andesite_alloy",
        [2] = "minecraft:redstone",
        [3] = "create:andesite_alloy",
        [4] = { "minecraft:dark_oak_log", "minecraft:dark_oak_wood", "minecraft:stripped_dark_oak_log", "minecraft:stripped_dark_oak_wood", "minecraft:oak_log", "minecraft:oak_wood", "minecraft:stripped_oak_log", "minecraft:stripped_oak_wood", "minecraft:acacia_log", "minecraft:acacia_wood", "minecraft:stripped_acacia_log", "minecraft:stripped_acacia_wood", "minecraft:birch_log", "minecraft:birch_wood", "minecraft:stripped_birch_log", "minecraft:stripped_birch_wood", "minecraft:jungle_log", "minecraft:jungle_wood", "minecraft:stripped_jungle_log", "minecraft:stripped_jungle_wood", "minecraft:spruce_log", "minecraft:spruce_wood", "minecraft:stripped_spruce_log", "minecraft:stripped_spruce_wood", "minecraft:mangrove_log", "minecraft:mangrove_wood", "minecraft:stripped_mangrove_log", "minecraft:stripped_mangrove_wood", "minecraft:cherry_log", "minecraft:cherry_wood", "minecraft:stripped_cherry_log", "minecraft:stripped_cherry_wood", "minecraft:pale_oak_log", "minecraft:pale_oak_wood", "minecraft:stripped_pale_oak_log", "minecraft:stripped_pale_oak_wood", "minecraft:poplar_log", "minecraft:poplar_wood", "minecraft:stripped_poplar_log", "minecraft:stripped_poplar_wood", "aether:skyroot_log", "aether:skyroot_wood", "aether:stripped_skyroot_log", "aether:stripped_skyroot_wood", "aether:golden_oak_log", "aether:golden_oak_wood", "ars_elemental:yellow_archwood_log", "ars_elemental:yellow_archwood", "ars_elemental:stripped_yellow_archwood", "ars_elemental:stripped_yellow_archwood_log", "ars_nouveau:red_archwood_log", "ars_nouveau:blue_archwood_log", "ars_nouveau:purple_archwood_log", "ars_nouveau:green_archwood_log", "ars_nouveau:red_archwood_wood", "ars_nouveau:blue_archwood_wood", "ars_nouveau:green_archwood_wood", "ars_nouveau:purple_archwood_wood", "ars_nouveau:stripped_blue_archwood_log", "ars_nouveau:stripped_blue_archwood_wood", "ars_nouveau:stripped_green_archwood_log", "ars_nouveau:stripped_green_archwood_wood", "ars_nouveau:stripped_red_archwood_log", "ars_nouveau:stripped_red_archwood_wood", "ars_nouveau:stripped_purple_archwood_log", "ars_nouveau:stripped_purple_archwood_wood", "minecraft:crimson_stem", "minecraft:stripped_crimson_stem", "minecraft:crimson_hyphae", "minecraft:stripped_crimson_hyphae", "minecraft:warped_stem", "minecraft:stripped_warped_stem", "minecraft:warped_hyphae", "minecraft:stripped_warped_hyphae" },
        [6] = { "minecraft:dark_oak_log", "minecraft:dark_oak_wood", "minecraft:stripped_dark_oak_log", "minecraft:stripped_dark_oak_wood", "minecraft:oak_log", "minecraft:oak_wood", "minecraft:stripped_oak_log", "minecraft:stripped_oak_wood", "minecraft:acacia_log", "minecraft:acacia_wood", "minecraft:stripped_acacia_log", "minecraft:stripped_acacia_wood", "minecraft:birch_log", "minecraft:birch_wood", "minecraft:stripped_birch_log", "minecraft:stripped_birch_wood", "minecraft:jungle_log", "minecraft:jungle_wood", "minecraft:stripped_jungle_log", "minecraft:stripped_jungle_wood", "minecraft:spruce_log", "minecraft:spruce_wood", "minecraft:stripped_spruce_log", "minecraft:stripped_spruce_wood", "minecraft:mangrove_log", "minecraft:mangrove_wood", "minecraft:stripped_mangrove_log", "minecraft:stripped_mangrove_wood", "minecraft:cherry_log", "minecraft:cherry_wood", "minecraft:stripped_cherry_log", "minecraft:stripped_cherry_wood", "minecraft:pale_oak_log", "minecraft:pale_oak_wood", "minecraft:stripped_pale_oak_log", "minecraft:stripped_pale_oak_wood", "minecraft:poplar_log", "minecraft:poplar_wood", "minecraft:stripped_poplar_log", "minecraft:stripped_poplar_wood", "aether:skyroot_log", "aether:skyroot_wood", "aether:stripped_skyroot_log", "aether:stripped_skyroot_wood", "aether:golden_oak_log", "aether:golden_oak_wood", "ars_elemental:yellow_archwood_log", "ars_elemental:yellow_archwood", "ars_elemental:stripped_yellow_archwood", "ars_elemental:stripped_yellow_archwood_log", "ars_nouveau:red_archwood_log", "ars_nouveau:blue_archwood_log", "ars_nouveau:purple_archwood_log", "ars_nouveau:green_archwood_log", "ars_nouveau:red_archwood_wood", "ars_nouveau:blue_archwood_wood", "ars_nouveau:green_archwood_wood", "ars_nouveau:purple_archwood_wood", "ars_nouveau:stripped_blue_archwood_log", "ars_nouveau:stripped_blue_archwood_wood", "ars_nouveau:stripped_green_archwood_log", "ars_nouveau:stripped_green_archwood_wood", "ars_nouveau:stripped_red_archwood_log", "ars_nouveau:stripped_red_archwood_wood", "ars_nouveau:stripped_purple_archwood_log", "ars_nouveau:stripped_purple_archwood_wood", "minecraft:crimson_stem", "minecraft:stripped_crimson_stem", "minecraft:crimson_hyphae", "minecraft:stripped_crimson_hyphae", "minecraft:warped_stem", "minecraft:stripped_warped_stem", "minecraft:warped_hyphae", "minecraft:stripped_warped_hyphae" },
    },
    ["create:chute"] = { -- create:crafting/kinetics/chute; #c:plates/iron -> create:iron_sheet; #c:ingots/iron -> minecraft:iron_ingot; #c:plates/iron -> create:iron_sheet
        [2] = "create:iron_sheet",
        [5] = "minecraft:iron_ingot",
        [8] = "create:iron_sheet",
    },
    ["create:cogwheel"] = { -- create:crafting/kinetics/cogwheel; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks
        [1] = "create:shaft",
        [2] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
    },
    ["create:deployer"] = { -- create:crafting/kinetics/deployer
        [2] = "create:electron_tube",
        [5] = "create:andesite_casing",
        [8] = "create:brass_hand",
    },
    ["create:depot"] = { -- create:crafting/kinetics/depot
        [1] = "create:andesite_alloy",
        [2] = "create:andesite_casing",
    },
    ["create:electron_tube"] = { -- create:crafting/materials/electron_tube; #c:plates/iron -> create:iron_sheet
        [2] = "create:polished_rose_quartz",
        [5] = "create:iron_sheet",
    },
    ["create:fluid_pipe"] = { -- create:crafting/kinetics/fluid_pipe; #c:plates/copper -> create:copper_sheet; #c:ingots/copper -> minecraft:copper_ingot; #c:plates/copper -> create:copper_sheet
        [4] = "create:copper_sheet",
        [5] = "minecraft:copper_ingot",
        [6] = "create:copper_sheet",
    },
    ["create:large_cogwheel"] = { -- create:crafting/kinetics/large_cogwheel; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks
        [1] = "create:shaft",
        [2] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [3] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
    },
    ["create:linear_chassis"] = { -- create:crafting/kinetics/linear_chassis; #minecraft:logs -> minecraft:dark_oak_log > minecraft:dark_oak_wood > minecraft:stripped_dark_oak_log (+71); #minecraft:logs -> minecraft:dark_oak_log > minecraft:dark_oak_wood > minecraft:stripped_dark_oak_log (+71); #minecraft:logs -> minecraft:dark_oak_log > minecraft:dark_oak_wood > minecraft:stripped_dark_oak_log (+71)
        [2] = "create:andesite_alloy",
        [4] = { "minecraft:dark_oak_log", "minecraft:dark_oak_wood", "minecraft:stripped_dark_oak_log", "minecraft:stripped_dark_oak_wood", "minecraft:oak_log", "minecraft:oak_wood", "minecraft:stripped_oak_log", "minecraft:stripped_oak_wood", "minecraft:acacia_log", "minecraft:acacia_wood", "minecraft:stripped_acacia_log", "minecraft:stripped_acacia_wood", "minecraft:birch_log", "minecraft:birch_wood", "minecraft:stripped_birch_log", "minecraft:stripped_birch_wood", "minecraft:jungle_log", "minecraft:jungle_wood", "minecraft:stripped_jungle_log", "minecraft:stripped_jungle_wood", "minecraft:spruce_log", "minecraft:spruce_wood", "minecraft:stripped_spruce_log", "minecraft:stripped_spruce_wood", "minecraft:mangrove_log", "minecraft:mangrove_wood", "minecraft:stripped_mangrove_log", "minecraft:stripped_mangrove_wood", "minecraft:cherry_log", "minecraft:cherry_wood", "minecraft:stripped_cherry_log", "minecraft:stripped_cherry_wood", "minecraft:pale_oak_log", "minecraft:pale_oak_wood", "minecraft:stripped_pale_oak_log", "minecraft:stripped_pale_oak_wood", "minecraft:poplar_log", "minecraft:poplar_wood", "minecraft:stripped_poplar_log", "minecraft:stripped_poplar_wood", "aether:skyroot_log", "aether:skyroot_wood", "aether:stripped_skyroot_log", "aether:stripped_skyroot_wood", "aether:golden_oak_log", "aether:golden_oak_wood", "ars_elemental:yellow_archwood_log", "ars_elemental:yellow_archwood", "ars_elemental:stripped_yellow_archwood", "ars_elemental:stripped_yellow_archwood_log", "ars_nouveau:red_archwood_log", "ars_nouveau:blue_archwood_log", "ars_nouveau:purple_archwood_log", "ars_nouveau:green_archwood_log", "ars_nouveau:red_archwood_wood", "ars_nouveau:blue_archwood_wood", "ars_nouveau:green_archwood_wood", "ars_nouveau:purple_archwood_wood", "ars_nouveau:stripped_blue_archwood_log", "ars_nouveau:stripped_blue_archwood_wood", "ars_nouveau:stripped_green_archwood_log", "ars_nouveau:stripped_green_archwood_wood", "ars_nouveau:stripped_red_archwood_log", "ars_nouveau:stripped_red_archwood_wood", "ars_nouveau:stripped_purple_archwood_log", "ars_nouveau:stripped_purple_archwood_wood", "minecraft:crimson_stem", "minecraft:stripped_crimson_stem", "minecraft:crimson_hyphae", "minecraft:stripped_crimson_hyphae", "minecraft:warped_stem", "minecraft:stripped_warped_stem", "minecraft:warped_hyphae", "minecraft:stripped_warped_hyphae" },
        [5] = { "minecraft:dark_oak_log", "minecraft:dark_oak_wood", "minecraft:stripped_dark_oak_log", "minecraft:stripped_dark_oak_wood", "minecraft:oak_log", "minecraft:oak_wood", "minecraft:stripped_oak_log", "minecraft:stripped_oak_wood", "minecraft:acacia_log", "minecraft:acacia_wood", "minecraft:stripped_acacia_log", "minecraft:stripped_acacia_wood", "minecraft:birch_log", "minecraft:birch_wood", "minecraft:stripped_birch_log", "minecraft:stripped_birch_wood", "minecraft:jungle_log", "minecraft:jungle_wood", "minecraft:stripped_jungle_log", "minecraft:stripped_jungle_wood", "minecraft:spruce_log", "minecraft:spruce_wood", "minecraft:stripped_spruce_log", "minecraft:stripped_spruce_wood", "minecraft:mangrove_log", "minecraft:mangrove_wood", "minecraft:stripped_mangrove_log", "minecraft:stripped_mangrove_wood", "minecraft:cherry_log", "minecraft:cherry_wood", "minecraft:stripped_cherry_log", "minecraft:stripped_cherry_wood", "minecraft:pale_oak_log", "minecraft:pale_oak_wood", "minecraft:stripped_pale_oak_log", "minecraft:stripped_pale_oak_wood", "minecraft:poplar_log", "minecraft:poplar_wood", "minecraft:stripped_poplar_log", "minecraft:stripped_poplar_wood", "aether:skyroot_log", "aether:skyroot_wood", "aether:stripped_skyroot_log", "aether:stripped_skyroot_wood", "aether:golden_oak_log", "aether:golden_oak_wood", "ars_elemental:yellow_archwood_log", "ars_elemental:yellow_archwood", "ars_elemental:stripped_yellow_archwood", "ars_elemental:stripped_yellow_archwood_log", "ars_nouveau:red_archwood_log", "ars_nouveau:blue_archwood_log", "ars_nouveau:purple_archwood_log", "ars_nouveau:green_archwood_log", "ars_nouveau:red_archwood_wood", "ars_nouveau:blue_archwood_wood", "ars_nouveau:green_archwood_wood", "ars_nouveau:purple_archwood_wood", "ars_nouveau:stripped_blue_archwood_log", "ars_nouveau:stripped_blue_archwood_wood", "ars_nouveau:stripped_green_archwood_log", "ars_nouveau:stripped_green_archwood_wood", "ars_nouveau:stripped_red_archwood_log", "ars_nouveau:stripped_red_archwood_wood", "ars_nouveau:stripped_purple_archwood_log", "ars_nouveau:stripped_purple_archwood_wood", "minecraft:crimson_stem", "minecraft:stripped_crimson_stem", "minecraft:crimson_hyphae", "minecraft:stripped_crimson_hyphae", "minecraft:warped_stem", "minecraft:stripped_warped_stem", "minecraft:warped_hyphae", "minecraft:stripped_warped_hyphae" },
        [6] = { "minecraft:dark_oak_log", "minecraft:dark_oak_wood", "minecraft:stripped_dark_oak_log", "minecraft:stripped_dark_oak_wood", "minecraft:oak_log", "minecraft:oak_wood", "minecraft:stripped_oak_log", "minecraft:stripped_oak_wood", "minecraft:acacia_log", "minecraft:acacia_wood", "minecraft:stripped_acacia_log", "minecraft:stripped_acacia_wood", "minecraft:birch_log", "minecraft:birch_wood", "minecraft:stripped_birch_log", "minecraft:stripped_birch_wood", "minecraft:jungle_log", "minecraft:jungle_wood", "minecraft:stripped_jungle_log", "minecraft:stripped_jungle_wood", "minecraft:spruce_log", "minecraft:spruce_wood", "minecraft:stripped_spruce_log", "minecraft:stripped_spruce_wood", "minecraft:mangrove_log", "minecraft:mangrove_wood", "minecraft:stripped_mangrove_log", "minecraft:stripped_mangrove_wood", "minecraft:cherry_log", "minecraft:cherry_wood", "minecraft:stripped_cherry_log", "minecraft:stripped_cherry_wood", "minecraft:pale_oak_log", "minecraft:pale_oak_wood", "minecraft:stripped_pale_oak_log", "minecraft:stripped_pale_oak_wood", "minecraft:poplar_log", "minecraft:poplar_wood", "minecraft:stripped_poplar_log", "minecraft:stripped_poplar_wood", "aether:skyroot_log", "aether:skyroot_wood", "aether:stripped_skyroot_log", "aether:stripped_skyroot_wood", "aether:golden_oak_log", "aether:golden_oak_wood", "ars_elemental:yellow_archwood_log", "ars_elemental:yellow_archwood", "ars_elemental:stripped_yellow_archwood", "ars_elemental:stripped_yellow_archwood_log", "ars_nouveau:red_archwood_log", "ars_nouveau:blue_archwood_log", "ars_nouveau:purple_archwood_log", "ars_nouveau:green_archwood_log", "ars_nouveau:red_archwood_wood", "ars_nouveau:blue_archwood_wood", "ars_nouveau:green_archwood_wood", "ars_nouveau:purple_archwood_wood", "ars_nouveau:stripped_blue_archwood_log", "ars_nouveau:stripped_blue_archwood_wood", "ars_nouveau:stripped_green_archwood_log", "ars_nouveau:stripped_green_archwood_wood", "ars_nouveau:stripped_red_archwood_log", "ars_nouveau:stripped_red_archwood_wood", "ars_nouveau:stripped_purple_archwood_log", "ars_nouveau:stripped_purple_archwood_wood", "minecraft:crimson_stem", "minecraft:stripped_crimson_stem", "minecraft:crimson_hyphae", "minecraft:stripped_crimson_hyphae", "minecraft:warped_stem", "minecraft:stripped_warped_stem", "minecraft:warped_hyphae", "minecraft:stripped_warped_hyphae" },
        [8] = "create:andesite_alloy",
    },
    ["create:mechanical_pump"] = { -- create:crafting/kinetics/mechanical_pump
        [1] = "create:cogwheel",
        [2] = "create:fluid_pipe",
    },
    ["create:portable_fluid_interface"] = { -- create:crafting/kinetics/portable_fluid_interface
        [1] = "create:copper_casing",
        [2] = "create:chute",
    },
    ["create:portable_storage_interface"] = { -- create:crafting/kinetics/portable_storage_interface
        [1] = "create:andesite_casing",
        [2] = "create:chute",
    },
    ["create:rose_quartz"] = { -- create:crafting/materials/rose_quartz; #c:gems/quartz -> minecraft:quartz; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone; #c:dusts/redstone -> minecraft:redstone
        [1] = "minecraft:quartz",
        [2] = "minecraft:redstone",
        [3] = "minecraft:redstone",
        [4] = "minecraft:redstone",
        [5] = "minecraft:redstone",
        [6] = "minecraft:redstone",
        [7] = "minecraft:redstone",
        [8] = "minecraft:redstone",
        [9] = "minecraft:redstone",
    },
    ["create:stock_link"] = { -- create:crafting/logistics/stock_link
        [2] = "create:transmitter",
        [5] = "create:item_vault",
    },
    ["create:stockpile_switch"] = { -- create:crafting/logistics/stockpile_switch
        [2] = "create:electron_tube",
        [5] = "create:brass_casing",
        [8] = "minecraft:comparator",
    },
    ["create:transmitter"] = { -- create:crafting/materials/transmitter; #c:plates/copper -> create:copper_sheet; #c:plates/copper -> create:copper_sheet; #c:plates/copper -> create:copper_sheet; #c:dusts/redstone -> minecraft:redstone
        [2] = "minecraft:lightning_rod",
        [4] = "create:copper_sheet",
        [5] = "create:copper_sheet",
        [6] = "create:copper_sheet",
        [8] = "minecraft:redstone",
    },
    ["create:wrench"] = { -- create:crafting/kinetics/wrench; #c:plates/gold -> create:golden_sheet; #c:plates/gold -> create:golden_sheet; #c:plates/gold -> create:golden_sheet; #c:rods/wooden -> minecraft:stick
        [1] = "create:golden_sheet",
        [2] = "create:golden_sheet",
        [4] = "create:golden_sheet",
        [5] = "create:cogwheel",
        [8] = "minecraft:stick",
    },
    ["mechanical_botany:mechanical_insolator"] = { -- mechanical_botany:mechanical_insolator; #minecraft:dirt -> minecraft:dirt > minecraft:grass_block > minecraft:podzol (+74)
        [2] = { "minecraft:dirt", "minecraft:grass_block", "minecraft:podzol", "minecraft:coarse_dirt", "minecraft:mycelium", "minecraft:rooted_dirt", "minecraft:moss_block", "minecraft:mud", "minecraft:muddy_mangrove_roots", "minecraft:pale_moss_block", "chipped:dirt_bricks", "chipped:dirt_mini_tiles", "chipped:dirt_pillar", "chipped:dirt_pillar_top", "chipped:dirt_scales", "chipped:angry_dirt", "chipped:blank_dirt_carving", "chipped:carved_dirt", "chipped:checkered_dirt_tiles", "chipped:cobbled_dirt", "chipped:cracked_dirt_bricks", "chipped:cracked_disordered_dirt_bricks", "chipped:cracked_flat_dirt_tiles", "chipped:creeper_dirt_carving", "chipped:crying_dirt", "chipped:cut_blank_dirt", "chipped:glad_dirt", "chipped:duh_dirt", "chipped:engraved_dirt", "chipped:eroded_dirt", "chipped:etched_dirt_bricks", "chipped:flat_dirt_tiles", "chipped:inlayed_dirt", "chipped:inscribed_dirt", "chipped:layed_dirt_bricks", "chipped:loded_dirt", "chipped:offset_dirt_bricks", "chipped:pillar_dirt_bricks", "chipped:prismal_dirt_remnants", "chipped:rough_dirt", "chipped:rounded_dirt_bricks", "chipped:runic_carved_dirt", "chipped:sad_dirt", "chipped:sanded_dirt", "chipped:small_dirt_bricks", "chipped:smooth_inlayed_dirt", "chipped:smooth_ringed_dirt", "chipped:smoothed_double_inlayed_dirt", "chipped:spider_dirt_carving", "chipped:spiraled_dirt", "chipped:stacked_dirt_bricks", "chipped:tiled_dirt", "chipped:tiny_dirt_bricks", "chipped:tiny_layered_dirt_bricks", "chipped:tiny_layered_dirt_slabs", "chipped:trodden_dirt", "chipped:unamused_dirt", "chipped:vertical_cut_dirt", "chipped:vertical_disordered_dirt_bricks", "chipped:weathered_dirt", "chipped:bordered_dirt", "chipped:brick_bordered_dirt", "chipped:cut_dirt_column", "chipped:edged_dirt_bricks", "chipped:overlapping_dirt_tiles", "chipped:polished_dirt", "chipped:smooth_dirt_column", "chipped:thick_inlayed_dirt", "chipped:tiled_dirt_column", "chipped:tiled_bordered_dirt", "chipped:tiny_brick_bordered_dirt", "chipped:curly_dirt_pillar", "chipped:fine_dirt_pillar", "chipped:ornate_dirt_pillar", "chipped:simple_dirt_pillar", "chipped:massive_dirt_bricks", "mechanical_botany:compost_block" },
        [5] = "create:copper_casing",
        [8] = "create:mechanical_pump",
    },
    ["mekanism:advanced_bin"] = { -- mekanism:bin/advanced; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #c:circuits/advanced -> mekanism:advanced_control_circuit; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:alloys/infused -> mekanism:alloy_infused; #mekanism:alloys/infused -> mekanism:alloy_infused; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5)
        [1] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [2] = "mekanism:advanced_control_circuit",
        [3] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [4] = "mekanism:alloy_infused",
        [5] = "mekanism:basic_bin",
        [6] = "mekanism:alloy_infused",
        [7] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [8] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [9] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
    },
    ["mekanism:advanced_logistical_transporter"] = { -- mekanism:transmitter/logistical_transporter/advanced; #mekanism:alloys/infused -> mekanism:alloy_infused
        [1] = "mekanism:basic_logistical_transporter",
        [2] = "mekanism:basic_logistical_transporter",
        [3] = "mekanism:basic_logistical_transporter",
        [4] = "mekanism:basic_logistical_transporter",
        [5] = "mekanism:alloy_infused",
        [6] = "mekanism:basic_logistical_transporter",
        [7] = "mekanism:basic_logistical_transporter",
        [8] = "mekanism:basic_logistical_transporter",
        [9] = "mekanism:basic_logistical_transporter",
    },
    ["mekanism:basic_bin"] = { -- mekanism:bin/basic; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #c:circuits/basic -> mekanism:basic_control_circuit; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:alloys/basic -> minecraft:redstone; #mekanism:alloys/basic -> minecraft:redstone; #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5); #mekanism:stone_crafting_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+5)
        [1] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [2] = "mekanism:basic_control_circuit",
        [3] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [4] = "minecraft:redstone",
        [6] = "minecraft:redstone",
        [7] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [8] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
        [9] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite", "aether:holystone" },
    },
    ["mekanism:basic_chemical_tank"] = { -- mekanism:chemical_tank/basic; #mekanism:alloys/basic -> minecraft:redstone; #c:ingots/osmium -> mekanism:ingot_osmium; #mekanism:alloys/basic -> minecraft:redstone; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium; #mekanism:alloys/basic -> minecraft:redstone; #c:ingots/osmium -> mekanism:ingot_osmium; #mekanism:alloys/basic -> minecraft:redstone
        [1] = "minecraft:redstone",
        [2] = "mekanism:ingot_osmium",
        [3] = "minecraft:redstone",
        [4] = "mekanism:ingot_osmium",
        [6] = "mekanism:ingot_osmium",
        [7] = "minecraft:redstone",
        [8] = "mekanism:ingot_osmium",
        [9] = "minecraft:redstone",
    },
    ["mekanism:basic_crushing_factory"] = { -- mekanism:factory/basic/crushing; #mekanism:alloys/basic -> minecraft:redstone; #c:circuits/basic -> mekanism:basic_control_circuit; #mekanism:alloys/basic -> minecraft:redstone; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #mekanism:alloys/basic -> minecraft:redstone; #c:circuits/basic -> mekanism:basic_control_circuit; #mekanism:alloys/basic -> minecraft:redstone
        [1] = "minecraft:redstone",
        [2] = "mekanism:basic_control_circuit",
        [3] = "minecraft:redstone",
        [4] = "minecraft:iron_ingot",
        [5] = "mekanism:crusher",
        [6] = "minecraft:iron_ingot",
        [7] = "minecraft:redstone",
        [8] = "mekanism:basic_control_circuit",
        [9] = "minecraft:redstone",
    },
    ["mekanism:basic_logistical_transporter"] = { -- mekanism:transmitter/logistical_transporter/basic; #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1); #c:circuits/basic -> mekanism:basic_control_circuit; #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1)
        [4] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
        [5] = "mekanism:basic_control_circuit",
        [6] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
    },
    ["mekanism:crusher"] = { -- mekanism:crusher; #c:dusts/redstone -> minecraft:redstone; #c:circuits/basic -> mekanism:basic_control_circuit; #c:dusts/redstone -> minecraft:redstone; #c:buckets/lava -> minecraft:lava_bucket; #c:buckets/lava -> minecraft:lava_bucket; #c:dusts/redstone -> minecraft:redstone; #c:circuits/basic -> mekanism:basic_control_circuit; #c:dusts/redstone -> minecraft:redstone
        [1] = "minecraft:redstone",
        [2] = "mekanism:basic_control_circuit",
        [3] = "minecraft:redstone",
        [4] = "minecraft:lava_bucket",
        [5] = "mekanism:steel_casing",
        [6] = "minecraft:lava_bucket",
        [7] = "minecraft:redstone",
        [8] = "mekanism:basic_control_circuit",
        [9] = "minecraft:redstone",
    },
    ["mekanism:energy_tablet"] = { -- mekanism:energy_tablet; #c:dusts/redstone -> minecraft:redstone; #c:ingots/gold -> minecraft:gold_ingot; #c:dusts/redstone -> minecraft:redstone; #mekanism:alloys/infused -> mekanism:alloy_infused; #c:ingots/gold -> minecraft:gold_ingot; #mekanism:alloys/infused -> mekanism:alloy_infused; #c:dusts/redstone -> minecraft:redstone; #c:ingots/gold -> minecraft:gold_ingot; #c:dusts/redstone -> minecraft:redstone
        [1] = "minecraft:redstone",
        [2] = "minecraft:gold_ingot",
        [3] = "minecraft:redstone",
        [4] = "mekanism:alloy_infused",
        [5] = "minecraft:gold_ingot",
        [6] = "mekanism:alloy_infused",
        [7] = "minecraft:redstone",
        [8] = "minecraft:gold_ingot",
        [9] = "minecraft:redstone",
    },
    ["mekanism:logistical_sorter"] = { -- mekanism:logistical_sorter; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:circuits/basic -> mekanism:basic_control_circuit; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:piston",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "mekanism:basic_control_circuit",
        [6] = "minecraft:iron_ingot",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:iron_ingot",
        [9] = "minecraft:iron_ingot",
    },
    ["mekanism:metallurgic_infuser"] = { -- mekanism:metallurgic_infuser; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:dusts/redstone -> minecraft:redstone; #c:ingots/osmium -> mekanism:ingot_osmium; #c:dusts/redstone -> minecraft:redstone; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:furnace",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:redstone",
        [5] = "mekanism:ingot_osmium",
        [6] = "minecraft:redstone",
        [7] = "minecraft:iron_ingot",
        [8] = "minecraft:furnace",
        [9] = "minecraft:iron_ingot",
    },
    ["mekanism:steel_casing"] = { -- mekanism:steel_casing; #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1); #c:glass_blocks/cheap -> minecraft:glass > minecraft:white_stained_glass > minecraft:orange_stained_glass (+15); #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1); #c:glass_blocks/cheap -> minecraft:glass > minecraft:white_stained_glass > minecraft:orange_stained_glass (+15); #c:ingots/osmium -> mekanism:ingot_osmium; #c:glass_blocks/cheap -> minecraft:glass > minecraft:white_stained_glass > minecraft:orange_stained_glass (+15); #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1); #c:glass_blocks/cheap -> minecraft:glass > minecraft:white_stained_glass > minecraft:orange_stained_glass (+15); #c:ingots/steel -> mekanism:ingot_steel > createbigcannons:steel_ingot > createnuclear:steel_ingot (+1)
        [1] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
        [2] = { "minecraft:glass", "minecraft:white_stained_glass", "minecraft:orange_stained_glass", "minecraft:magenta_stained_glass", "minecraft:light_blue_stained_glass", "minecraft:yellow_stained_glass", "minecraft:lime_stained_glass", "minecraft:pink_stained_glass", "minecraft:gray_stained_glass", "minecraft:light_gray_stained_glass", "minecraft:cyan_stained_glass", "minecraft:purple_stained_glass", "minecraft:blue_stained_glass", "minecraft:brown_stained_glass", "minecraft:green_stained_glass", "minecraft:red_stained_glass", "minecraft:black_stained_glass", "aether:quicksoil_glass" },
        [3] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
        [4] = { "minecraft:glass", "minecraft:white_stained_glass", "minecraft:orange_stained_glass", "minecraft:magenta_stained_glass", "minecraft:light_blue_stained_glass", "minecraft:yellow_stained_glass", "minecraft:lime_stained_glass", "minecraft:pink_stained_glass", "minecraft:gray_stained_glass", "minecraft:light_gray_stained_glass", "minecraft:cyan_stained_glass", "minecraft:purple_stained_glass", "minecraft:blue_stained_glass", "minecraft:brown_stained_glass", "minecraft:green_stained_glass", "minecraft:red_stained_glass", "minecraft:black_stained_glass", "aether:quicksoil_glass" },
        [5] = "mekanism:ingot_osmium",
        [6] = { "minecraft:glass", "minecraft:white_stained_glass", "minecraft:orange_stained_glass", "minecraft:magenta_stained_glass", "minecraft:light_blue_stained_glass", "minecraft:yellow_stained_glass", "minecraft:lime_stained_glass", "minecraft:pink_stained_glass", "minecraft:gray_stained_glass", "minecraft:light_gray_stained_glass", "minecraft:cyan_stained_glass", "minecraft:purple_stained_glass", "minecraft:blue_stained_glass", "minecraft:brown_stained_glass", "minecraft:green_stained_glass", "minecraft:red_stained_glass", "minecraft:black_stained_glass", "aether:quicksoil_glass" },
        [7] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
        [8] = { "minecraft:glass", "minecraft:white_stained_glass", "minecraft:orange_stained_glass", "minecraft:magenta_stained_glass", "minecraft:light_blue_stained_glass", "minecraft:yellow_stained_glass", "minecraft:lime_stained_glass", "minecraft:pink_stained_glass", "minecraft:gray_stained_glass", "minecraft:light_gray_stained_glass", "minecraft:cyan_stained_glass", "minecraft:purple_stained_glass", "minecraft:blue_stained_glass", "minecraft:brown_stained_glass", "minecraft:green_stained_glass", "minecraft:red_stained_glass", "minecraft:black_stained_glass", "aether:quicksoil_glass" },
        [9] = { "mekanism:ingot_steel", "createbigcannons:steel_ingot", "createnuclear:steel_ingot", "tfmg:steel_ingot" },
    },
    ["mekanismgenerators:solar_generator"] = { -- mekanismgenerators:generator/solar; #mekanism:alloys/infused -> mekanism:alloy_infused; #c:ingots/iron -> minecraft:iron_ingot; #mekanism:alloys/infused -> mekanism:alloy_infused; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium
        [1] = "mekanismgenerators:solar_panel",
        [2] = "mekanismgenerators:solar_panel",
        [3] = "mekanismgenerators:solar_panel",
        [4] = "mekanism:alloy_infused",
        [5] = "minecraft:iron_ingot",
        [6] = "mekanism:alloy_infused",
        [7] = "mekanism:ingot_osmium",
        [8] = "mekanism:energy_tablet",
        [9] = "mekanism:ingot_osmium",
    },
    ["mekanismgenerators:solar_panel"] = { -- mekanismgenerators:solar_panel; #c:glass_panes -> minecraft:glass_pane > aether:quicksoil_glass_pane > create:tiled_glass_pane (+33); #c:glass_panes -> minecraft:glass_pane > aether:quicksoil_glass_pane > create:tiled_glass_pane (+33); #c:glass_panes -> minecraft:glass_pane > aether:quicksoil_glass_pane > create:tiled_glass_pane (+33); #c:dusts/redstone -> minecraft:redstone; #mekanism:alloys/infused -> mekanism:alloy_infused; #c:dusts/redstone -> minecraft:redstone; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium
        [1] = { "minecraft:glass_pane", "aether:quicksoil_glass_pane", "create:tiled_glass_pane", "create:framed_glass_pane", "create:horizontal_framed_glass_pane", "create:vertical_framed_glass_pane", "minecraft:white_stained_glass_pane", "minecraft:orange_stained_glass_pane", "minecraft:magenta_stained_glass_pane", "minecraft:light_blue_stained_glass_pane", "minecraft:yellow_stained_glass_pane", "minecraft:lime_stained_glass_pane", "minecraft:pink_stained_glass_pane", "minecraft:gray_stained_glass_pane", "minecraft:light_gray_stained_glass_pane", "minecraft:cyan_stained_glass_pane", "minecraft:purple_stained_glass_pane", "minecraft:blue_stained_glass_pane", "minecraft:brown_stained_glass_pane", "minecraft:green_stained_glass_pane", "minecraft:red_stained_glass_pane", "minecraft:black_stained_glass_pane", "create:oak_window_pane", "create:spruce_window_pane", "create:birch_window_pane", "create:jungle_window_pane", "create:acacia_window_pane", "create:dark_oak_window_pane", "create:mangrove_window_pane", "create:crimson_window_pane", "create:warped_window_pane", "create:cherry_window_pane", "create:bamboo_window_pane", "create:ornate_iron_window_pane", "create:industrial_iron_window_pane", "create:weathered_iron_window_pane" },
        [2] = { "minecraft:glass_pane", "aether:quicksoil_glass_pane", "create:tiled_glass_pane", "create:framed_glass_pane", "create:horizontal_framed_glass_pane", "create:vertical_framed_glass_pane", "minecraft:white_stained_glass_pane", "minecraft:orange_stained_glass_pane", "minecraft:magenta_stained_glass_pane", "minecraft:light_blue_stained_glass_pane", "minecraft:yellow_stained_glass_pane", "minecraft:lime_stained_glass_pane", "minecraft:pink_stained_glass_pane", "minecraft:gray_stained_glass_pane", "minecraft:light_gray_stained_glass_pane", "minecraft:cyan_stained_glass_pane", "minecraft:purple_stained_glass_pane", "minecraft:blue_stained_glass_pane", "minecraft:brown_stained_glass_pane", "minecraft:green_stained_glass_pane", "minecraft:red_stained_glass_pane", "minecraft:black_stained_glass_pane", "create:oak_window_pane", "create:spruce_window_pane", "create:birch_window_pane", "create:jungle_window_pane", "create:acacia_window_pane", "create:dark_oak_window_pane", "create:mangrove_window_pane", "create:crimson_window_pane", "create:warped_window_pane", "create:cherry_window_pane", "create:bamboo_window_pane", "create:ornate_iron_window_pane", "create:industrial_iron_window_pane", "create:weathered_iron_window_pane" },
        [3] = { "minecraft:glass_pane", "aether:quicksoil_glass_pane", "create:tiled_glass_pane", "create:framed_glass_pane", "create:horizontal_framed_glass_pane", "create:vertical_framed_glass_pane", "minecraft:white_stained_glass_pane", "minecraft:orange_stained_glass_pane", "minecraft:magenta_stained_glass_pane", "minecraft:light_blue_stained_glass_pane", "minecraft:yellow_stained_glass_pane", "minecraft:lime_stained_glass_pane", "minecraft:pink_stained_glass_pane", "minecraft:gray_stained_glass_pane", "minecraft:light_gray_stained_glass_pane", "minecraft:cyan_stained_glass_pane", "minecraft:purple_stained_glass_pane", "minecraft:blue_stained_glass_pane", "minecraft:brown_stained_glass_pane", "minecraft:green_stained_glass_pane", "minecraft:red_stained_glass_pane", "minecraft:black_stained_glass_pane", "create:oak_window_pane", "create:spruce_window_pane", "create:birch_window_pane", "create:jungle_window_pane", "create:acacia_window_pane", "create:dark_oak_window_pane", "create:mangrove_window_pane", "create:crimson_window_pane", "create:warped_window_pane", "create:cherry_window_pane", "create:bamboo_window_pane", "create:ornate_iron_window_pane", "create:industrial_iron_window_pane", "create:weathered_iron_window_pane" },
        [4] = "minecraft:redstone",
        [5] = "mekanism:alloy_infused",
        [6] = "minecraft:redstone",
        [7] = "mekanism:ingot_osmium",
        [8] = "mekanism:ingot_osmium",
        [9] = "mekanism:ingot_osmium",
    },
    ["minecraft:bow"] = { -- minecraft:bow; #c:rods/wooden -> minecraft:stick; #c:strings -> minecraft:string; #c:rods/wooden -> minecraft:stick; #c:strings -> minecraft:string; #c:rods/wooden -> minecraft:stick; #c:strings -> minecraft:string
        [2] = "minecraft:stick",
        [3] = "minecraft:string",
        [4] = "minecraft:stick",
        [6] = "minecraft:string",
        [8] = "minecraft:stick",
        [9] = "minecraft:string",
    },
    ["minecraft:chest"] = { -- minecraft:chest; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks
        [1] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [2] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [3] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [4] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [6] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [7] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [8] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [9] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
    },
    ["minecraft:coarse_dirt"] = { -- minecraft:coarse_dirt
        [1] = "minecraft:dirt",
        [2] = "minecraft:gravel",
        [4] = "minecraft:gravel",
        [5] = "minecraft:dirt",
    },
    ["minecraft:comparator"] = { -- minecraft:comparator
        [2] = "minecraft:redstone_torch",
        [4] = "minecraft:redstone_torch",
        [5] = "minecraft:quartz",
        [6] = "minecraft:redstone_torch",
        [7] = "minecraft:stone",
        [8] = "minecraft:stone",
        [9] = "minecraft:stone",
    },
    ["minecraft:diamond_pickaxe"] = { -- minecraft:diamond_pickaxe; #c:gems/diamond -> minecraft:diamond; #c:gems/diamond -> minecraft:diamond; #c:gems/diamond -> minecraft:diamond; #c:rods/wooden -> minecraft:stick; #c:rods/wooden -> minecraft:stick
        [1] = "minecraft:diamond",
        [2] = "minecraft:diamond",
        [3] = "minecraft:diamond",
        [5] = "minecraft:stick",
        [8] = "minecraft:stick",
    },
    ["minecraft:dispenser"] = { -- minecraft:dispenser; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone
        [1] = "minecraft:cobblestone",
        [2] = "minecraft:cobblestone",
        [3] = "minecraft:cobblestone",
        [4] = "minecraft:cobblestone",
        [5] = "minecraft:bow",
        [6] = "minecraft:cobblestone",
        [7] = "minecraft:cobblestone",
        [8] = "minecraft:redstone",
        [9] = "minecraft:cobblestone",
    },
    ["minecraft:furnace"] = { -- minecraft:furnace; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone
        [1] = "minecraft:cobblestone",
        [2] = "minecraft:cobblestone",
        [3] = "minecraft:cobblestone",
        [4] = "minecraft:cobblestone",
        [6] = "minecraft:cobblestone",
        [7] = "minecraft:cobblestone",
        [8] = "minecraft:cobblestone",
        [9] = "minecraft:cobblestone",
    },
    ["minecraft:hopper"] = { -- minecraft:hopper; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; difference -> minecraft:chest > ars_nouveau:archwood_chest; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = { "minecraft:chest", "ars_nouveau:archwood_chest" },
        [6] = "minecraft:iron_ingot",
        [8] = "minecraft:iron_ingot",
    },
    ["minecraft:iron_bars"] = { -- minecraft:iron_bars; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [2] = "minecraft:iron_ingot",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "minecraft:iron_ingot",
        [6] = "minecraft:iron_ingot",
    },
    ["minecraft:minecart"] = { -- minecraft:minecart; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot; #c:ingots/iron -> minecraft:iron_ingot
        [1] = "minecraft:iron_ingot",
        [3] = "minecraft:iron_ingot",
        [4] = "minecraft:iron_ingot",
        [5] = "minecraft:iron_ingot",
        [6] = "minecraft:iron_ingot",
    },
    ["minecraft:name_tag"] = { -- create:crafting/appliances/name_tag; #c:dyes/black -> minecraft:black_dye; #c:strings -> minecraft:string
        [1] = "minecraft:black_dye",
        [2] = "minecraft:string",
        [3] = "create:cardboard",
    },
    ["minecraft:nether_bricks"] = { -- minecraft:nether_bricks
        [1] = "minecraft:nether_brick",
        [2] = "minecraft:nether_brick",
        [4] = "minecraft:nether_brick",
        [5] = "minecraft:nether_brick",
    },
    ["minecraft:netherite_ingot"] = { -- minecraft:netherite_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot; #c:ingots/gold -> minecraft:gold_ingot
        [1] = "minecraft:netherite_scrap",
        [2] = "minecraft:netherite_scrap",
        [3] = "minecraft:netherite_scrap",
        [4] = "minecraft:netherite_scrap",
        [5] = "minecraft:gold_ingot",
        [6] = "minecraft:gold_ingot",
        [7] = "minecraft:gold_ingot",
        [8] = "minecraft:gold_ingot",
    },
    ["minecraft:oak_sign"] = { -- minecraft:oak_sign; #c:rods/wooden -> minecraft:stick
        [1] = "minecraft:oak_planks",
        [2] = "minecraft:oak_planks",
        [3] = "minecraft:oak_planks",
        [4] = "minecraft:oak_planks",
        [5] = "minecraft:oak_planks",
        [6] = "minecraft:oak_planks",
        [8] = "minecraft:stick",
    },
    ["minecraft:observer"] = { -- minecraft:observer; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone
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
    ["minecraft:piston"] = { -- minecraft:piston; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:planks -> ars_nouveau:archwood_planks > minecraft:oak_planks; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone; #minecraft:stone_crafting_materials -> minecraft:cobblestone
        [1] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [2] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [3] = { "ars_nouveau:archwood_planks", "minecraft:oak_planks" },
        [4] = "minecraft:cobblestone",
        [5] = "minecraft:iron_ingot",
        [6] = "minecraft:cobblestone",
        [7] = "minecraft:cobblestone",
        [8] = "minecraft:redstone",
        [9] = "minecraft:cobblestone",
    },
    ["minecraft:rail"] = { -- mekanism:rails; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium; #c:rods/wooden -> minecraft:stick; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium; #c:ingots/osmium -> mekanism:ingot_osmium
        [1] = "mekanism:ingot_osmium",
        [3] = "mekanism:ingot_osmium",
        [4] = "mekanism:ingot_osmium",
        [5] = "minecraft:stick",
        [6] = "mekanism:ingot_osmium",
        [7] = "mekanism:ingot_osmium",
        [9] = "mekanism:ingot_osmium",
    },
    ["minecraft:redstone_block"] = { -- minecraft:redstone_block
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
    ["minecraft:stone_hoe"] = { -- minecraft:stone_hoe; #minecraft:stone_tool_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+4); #minecraft:stone_tool_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+4); #c:rods/wooden -> minecraft:stick; #c:rods/wooden -> minecraft:stick
        [1] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite" },
        [2] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite" },
        [5] = "minecraft:stick",
        [8] = "minecraft:stick",
    },
    ["minecraft:stone_sword"] = { -- minecraft:stone_sword; #minecraft:stone_tool_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+4); #minecraft:stone_tool_materials -> minecraft:cobblestone > minecraft:blackstone > minecraft:cobbled_deepslate (+4); #c:rods/wooden -> minecraft:stick
        [2] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite" },
        [5] = { "minecraft:cobblestone", "minecraft:blackstone", "minecraft:cobbled_deepslate", "minecraft:end_stone", "minecraft:diorite", "minecraft:andesite", "minecraft:granite" },
        [8] = "minecraft:stick",
    },
    ["sophisticatedbackpacks:upgrade_base"] = { -- sophisticatedbackpacks:upgrade_base; #c:strings -> minecraft:string; #c:ingots/iron -> minecraft:iron_ingot; #c:strings -> minecraft:string; #c:ingots/iron -> minecraft:iron_ingot; #c:leathers -> minecraft:leather > tfmg:synthetic_leather; #c:ingots/iron -> minecraft:iron_ingot; #c:strings -> minecraft:string; #c:ingots/iron -> minecraft:iron_ingot; #c:strings -> minecraft:string
        [1] = "minecraft:string",
        [2] = "minecraft:iron_ingot",
        [3] = "minecraft:string",
        [4] = "minecraft:iron_ingot",
        [5] = { "minecraft:leather", "tfmg:synthetic_leather" },
        [6] = "minecraft:iron_ingot",
        [7] = "minecraft:string",
        [8] = "minecraft:iron_ingot",
        [9] = "minecraft:string",
    },
    ["trading_floor:trading_depot"] = { -- trading_floor:trading_depot
        [4] = "create:electron_tube",
        [5] = "create:depot",
        [6] = "create:electron_tube",
    },
}

local pressing = {
    ["create:brass_sheet"] = { -- create:pressing/brass_ingot; #c:ingots/brass -> create:brass_ingot
        ["create:brass_ingot"] = 1,
    },
    ["create:copper_sheet"] = { -- create:pressing/copper_ingot; #c:ingots/copper -> minecraft:copper_ingot
        ["minecraft:copper_ingot"] = 1,
    },
}

local mixing = {
    ["create:brass_ingot"] = { -- create:mixing/brass_ingot; #c:ingots/copper -> minecraft:copper_ingot; #c:ingots/zinc -> create:zinc_ingot
        ["create:zinc_ingot"] = 1,
        ["minecraft:copper_ingot"] = 1,
    },
    ["mekanism:ingot_osmium"] = { -- create_mekanism_improvements:osmium_ingot
        ["minecraft:iron_ingot"] = 1,
        ["minecraft:lapis_lazuli"] = 2,
    },
    ["mekanism:ingot_steel"] = { -- manual
        ["createnuclear:coal_dust"] = 1,
        ["minecraft:iron_ingot"] = 1,
    },
}

local seething = {
}

local sanding = {
}

local washing = {
    ["minecraft:redstone"] = { -- manual
        ["create:crushed_raw_iron"] = 4,
    },
}

local haunting = {
    ["mekanism:ingot_lead"] = { -- create_mekanism_improvements:lead_ingot
        ["create:zinc_ingot"] = 1,
    },
    ["minecraft:blackstone"] = { -- create:haunting/blackstone; #c:cobblestones -> minecraft:cobblestone
        ["minecraft:cobblestone"] = 1,
    },
}

local smoking = {
}

local smelting = {
    ["minecraft:charcoal"] = { -- minecraft:charcoal; #minecraft:logs_that_burn -> ars_nouveau:red_archwood_log > minecraft:oak_log
        ["#minecraft:logs_that_burn"] = { count = 1, items = { "ars_nouveau:red_archwood_log", "minecraft:oak_log" } },
    },
    ["minecraft:nether_brick"] = { -- minecraft:nether_brick
        ["minecraft:netherrack"] = 1,
    },
}

local crushing = {
    ["createnuclear:coal_dust"] = { -- createnuclear:crushing/coal; #minecraft:coals -> minecraft:charcoal > minecraft:coal
        ["#minecraft:coals"] = { count = 1, items = { "minecraft:charcoal", "minecraft:coal" } },
    },
    ["minecraft:netherite_scrap"] = { -- manual
        ["minecraft:nether_bricks"] = 100,
    },
    ["minecraft:string"] = { -- create:crushing/wool; #minecraft:wool -> minecraft:white_wool
        ["minecraft:white_wool"] = 1,
    },
}

local mekanism_crushing = {
    ["mekanism:dust_diamond"] = { -- mekanism:processing/diamond/to_dust; #c:gems/diamond -> minecraft:diamond
        ["minecraft:diamond"] = 1,
    },
}

local sawing = {
    ["ars_nouveau:archwood_planks"] = { -- create:cutting/compat/ars_nouveau/stripped_red_archwood_log; compound -> ars_nouveau:stripped_red_archwood_log
        ["ars_nouveau:stripped_red_archwood_log"] = 1,
    },
    ["ars_nouveau:stripped_red_archwood_log"] = { -- manual
        ["ars_nouveau:red_archwood_log"] = 1,
    },
}

local infusing = {
    ["mekanism:advanced_control_circuit"] = { -- mekanism:control_circuit/infused_advanced; #c:circuits/basic -> mekanism:basic_control_circuit; infusion mekanism:redstone 60 mB = 6x minecraft:redstone [mekanism:chemical_conversion/redstone/from_dust]
        ["mekanism:basic_control_circuit"] = 1,
        ["minecraft:redstone"] = 6,
    },
    ["mekanism:alloy_infused"] = { -- mekanism:metallurgic_infusing/alloy/infused; #c:ingots/copper -> minecraft:copper_ingot; infusion mekanism:redstone 10 mB = 1x minecraft:redstone [mekanism:chemical_conversion/redstone/from_dust]
        ["minecraft:copper_ingot"] = 1,
        ["minecraft:redstone"] = 1,
    },
    ["mekanism:alloy_reinforced"] = { -- mekanism:metallurgic_infusing/alloy/reinforced; #mekanism:alloys/infused -> mekanism:alloy_infused; infusion mekanism:diamond 20 mB = 2x mekanism:dust_diamond [mekanism:chemical_conversion/diamond/from_dust]
        ["mekanism:alloy_infused"] = 1,
        ["mekanism:dust_diamond"] = 2,
    },
    ["mekanism:basic_control_circuit"] = { -- mekanism:control_circuit/basic; #c:ingots/osmium -> mekanism:ingot_osmium; infusion mekanism:redstone 20 mB = 2x minecraft:redstone [mekanism:chemical_conversion/redstone/from_dust]
        ["mekanism:ingot_osmium"] = 1,
        ["minecraft:redstone"] = 2,
    },
}

local compacting = {
    ["create:azurine"] = { -- manual
        output = 2,
        items = {
            ["create:zinc_nugget"] = 4,
            ["minecraft:gravel"] = 2,
        },
        fluids = {
            ["minecraft:water"] = 100,
        },
    },
}

return {
    crafting          = crafting,
    pressing          = pressing,
    mixing            = mixing,
    seething          = seething,
    sanding           = sanding,
    washing           = washing,
    haunting          = haunting,
    smoking           = smoking,
    smelting          = smelting,
    crushing          = crushing,
    mekanism_crushing = mekanism_crushing,
    sawing            = sawing,
    infusing          = infusing,
    compacting        = compacting,
}
