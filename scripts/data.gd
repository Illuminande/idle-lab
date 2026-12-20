extends RefCounted
## The world as tables. Ids are in people's saves: forging is Smithing, uploading is
## Trading and crafting is Woodwork. They are old names that stay.

const SKILLS := {
	"mining": {"name": "Mining", "col": "#62b8a8"},
	"crafting": {"name": "Woodwork", "col": "#c08a5a"},
	"forging": {"name": "Smithing", "col": "#dd7d5c"},
	"farming": {"name": "Farming", "col": "#93b86a"},
	"uploading": {"name": "Trading", "col": "#e0b050"},
}

## name, coins each at the market, wire colour. In making order: nothing needs a good
## that comes later in this list, so wires can never run in a circle.
const ITEMS := {
	"copper_ore": ["copper ore", 1.0, "#62b8a8"],
	"iron_ore": ["iron ore", 5.0, "#8fa9b8"],
	"stone": ["stone", 8.0, "#a7a9ad"],
	"gold_ore": ["gold ore", 80.0, "#d8c25a"],
	"logs": ["logs", 1.0, "#93b86a"],
	"wheat": ["wheat", 1.0, "#d6c878"],
	"charcoal": ["charcoal", 4.0, "#e0b050"],
	"planks": ["planks", 5.0, "#c08a5a"],
	"flour": ["flour", 5.0, "#d8ccae"],
	"copper": ["copper bars", 6.0, "#dd8a5c"],
	"iron": ["iron bars", 24.0, "#b9c0c8"],
	"gold": ["gold bars", 400.0, "#f0cf5a"],
	"bread": ["bread", 26.0, "#d99f63"],
	"tools": ["tools", 100.0, "#7fa3d8"],
	"barrel": ["barrels", 90.0, "#a8744c"],
	"ale": ["ale", 260.0, "#e3913c"],
	"statue": ["statues", 420.0, "#c9c3d6"],
	"wagon": ["wagons", 700.0, "#b5654a"],
	"feast": ["feasts", 1100.0, "#d9738a"],
	"ring": ["rings", 1600.0, "#b79be6"],
}

## One card makes one thing. "in" is what one of "out" takes; "rate" is how many a second
## at size 1. Markets have "pay" instead and take any good.
const CARDS := {
	"copper_mine": {"name": "Copper Mine", "icon": "vein", "skill": "mining", "lv": 1, "cost": 15.0, "rate": 1.0, "in": {}, "out": "copper_ore"},
	"iron_mine": {"name": "Iron Mine", "icon": "vein", "skill": "mining", "lv": 10, "cost": 400.0, "rate": 0.5, "in": {}, "out": "iron_ore"},
	"quarry": {"name": "Quarry", "icon": "quarry", "skill": "mining", "lv": 20, "cost": 3000.0, "rate": 0.5, "in": {}, "out": "stone"},
	"mason": {"name": "Mason", "icon": "mason", "skill": "mining", "lv": 34, "cost": 40000.0, "rate": 0.125, "in": {"stone": 4, "tools": 1}, "out": "statue"},
	"gold_mine": {"name": "Gold Mine", "icon": "vein", "skill": "mining", "lv": 50, "cost": 250000.0, "rate": 0.25, "in": {}, "out": "gold_ore"},
	"forest": {"name": "Forest", "icon": "coppice", "skill": "crafting", "lv": 1, "cost": 30.0, "rate": 1.0, "in": {}, "out": "logs"},
	"carpenter": {"name": "Carpenter", "icon": "carpenter", "skill": "crafting", "lv": 1, "cost": 60.0, "rate": 0.5, "in": {"logs": 2}, "out": "planks"},
	"kiln": {"name": "Charcoal", "icon": "kiln", "skill": "crafting", "lv": 4, "cost": 150.0, "rate": 0.5, "in": {"logs": 2}, "out": "charcoal"},
	"cooper": {"name": "Barrels", "icon": "brewhouse", "skill": "crafting", "lv": 24, "cost": 6000.0, "rate": 0.25, "in": {"planks": 3, "iron": 1}, "out": "barrel"},
	"wainwright": {"name": "Wagons", "icon": "wagon", "skill": "crafting", "lv": 46, "cost": 120000.0, "rate": 0.125, "in": {"planks": 8, "tools": 2}, "out": "wagon"},
	"smelter": {"name": "Copper Smelter", "icon": "forge", "skill": "forging", "lv": 1, "cost": 40.0, "rate": 0.5, "in": {"copper_ore": 2}, "out": "copper"},
	"iron_smelter": {"name": "Iron Smelter", "icon": "forge", "skill": "forging", "lv": 10, "cost": 900.0, "rate": 0.5, "in": {"iron_ore": 1, "charcoal": 1}, "out": "iron"},
	"smithy": {"name": "Smithy", "icon": "smithy", "skill": "forging", "lv": 20, "cost": 4000.0, "rate": 0.25, "in": {"iron": 1, "planks": 2}, "out": "tools"},
	"gold_smelter": {"name": "Gold Smelter", "icon": "forge", "skill": "forging", "lv": 50, "cost": 300000.0, "rate": 0.125, "in": {"gold_ore": 2, "charcoal": 4}, "out": "gold"},
	"jeweller": {"name": "Jeweller", "icon": "gem", "skill": "forging", "lv": 62, "cost": 900000.0, "rate": 0.0625, "in": {"gold": 1, "tools": 2}, "out": "ring"},
	"farm": {"name": "Farm", "icon": "field", "skill": "farming", "lv": 1, "cost": 30.0, "rate": 1.0, "in": {}, "out": "wheat"},
	"mill": {"name": "Mill", "icon": "mill", "skill": "farming", "lv": 1, "cost": 80.0, "rate": 0.5, "in": {"wheat": 2}, "out": "flour"},
	"bakery": {"name": "Bakery", "icon": "bakery", "skill": "farming", "lv": 8, "cost": 500.0, "rate": 0.5, "in": {"flour": 1, "charcoal": 1}, "out": "bread"},
	"brewery": {"name": "Brewery", "icon": "potion", "skill": "farming", "lv": 28, "cost": 12000.0, "rate": 0.25, "in": {"wheat": 4, "barrel": 1}, "out": "ale"},
	"kitchen": {"name": "Feast Hall", "icon": "tavern", "skill": "farming", "lv": 48, "cost": 150000.0, "rate": 0.125, "in": {"bread": 8, "ale": 2}, "out": "feast"},
	"market": {"name": "Market", "icon": "uplink", "skill": "uploading", "lv": 1, "cost": 60.0, "rate": 1.0, "in": {}, "out": "", "pay": 1.0, "worth": 10.0},
	"merchant": {"name": "Merchant", "icon": "wagon", "skill": "uploading", "lv": 30, "cost": 15000.0, "rate": 0.5, "in": {}, "out": "", "pay": 1.5, "worth": 100.0},
	"palace": {"name": "Royal Court", "icon": "guildhall", "skill": "uploading", "lv": 58, "cost": 600000.0, "rate": 0.25, "in": {}, "out": "", "pay": 2.5, "worth": 800.0},
}

## Relics work from the moment they are found. tier 1 common .. 4 legendary. Effects:
## spd:<skill>, all, pay, xp, find. Each is a share, so 0.1 is 10%.
const TIER_NAME := ["", "Common", "Uncommon", "Rare", "Legendary"]
const TIER_COL := ["", "#a9adb5", "#93b86a", "#7fa3d8", "#e0b050"]
const RELICS := {
	"nail": ["Horseshoe Nail", 1, "spd:forging", 0.1], "acorn": ["Silver Acorn", 1, "spd:farming", 0.1],
	"spoon": ["Wooden Spoon", 1, "spd:farming", 0.1], "thimble": ["Brass Thimble", 1, "spd:crafting", 0.1],
	"lamp": ["Miner's Lamp", 1, "spd:mining", 0.1], "quill": ["Goose Quill", 1, "xp", 0.03],
	"purse": ["Patched Purse", 1, "pay", 0.05], "boots": ["Muddy Boots", 1, "spd:uploading", 0.1],
	"antenna": ["Echo Shell", 2, "xp", 0.05], "bell": ["Chapel Bell", 2, "all", 0.05],
	"scales": ["Crooked Scales", 2, "pay", 0.1], "cart": ["Cart With Five Wheels", 2, "spd:uploading", 0.2],
	"ring": ["Guild Ring", 2, "xp", 0.05], "map": ["Torn Map", 2, "find", 0.25],
	"seed": ["Seed That Hums", 2, "spd:farming", 0.25], "tongs": ["Giant's Tongs", 2, "spd:forging", 0.25],
	"candle": ["Candle That Won't Burn Down", 2, "xp", 0.05], "key": ["Key to Nothing", 2, "find", 0.25],
	"prism": ["Twinned Crystal", 3, "all", 0.1], "ember": ["Ember of the First Forge", 3, "spd:forging", 0.4],
	"pick": ["Pick of the Deep Folk", 3, "spd:mining", 0.4], "loom": ["Spider's Loom", 3, "spd:crafting", 0.4],
	"kettle": ["Witch's Kettle", 3, "spd:farming", 0.4], "book": ["Book Reading Itself", 3, "xp", 0.1],
	"banner": ["Banner of the Lost King", 3, "all", 0.1], "coin": ["Two-Headed Coin", 3, "pay", 0.2],
	"fuse": ["Bottled Storm", 4, "all", 0.25], "crown": ["Crown Nobody Claimed", 4, "pay", 0.5],
	"hourglass": ["Hourglass Running Up", 4, "xp", 0.2], "egg": ["Warm Egg", 4, "all", 0.2],
}

## Saves from before 2.0: what a building making this good (or, for the last few, the
## building itself) is called now.
const OLD := {"copper_ore": "copper_mine", "iron_ore": "iron_mine", "gold_ore": "gold_mine", "stone": "quarry", "logs": "forest",
	"wheat": "farm", "copper": "smelter", "iron": "iron_smelter", "gold": "gold_smelter", "charcoal": "kiln", "tools": "smithy",
	"planks": "carpenter", "barrel": "cooper", "statue": "mason", "flour": "mill", "bread": "bakery", "ale": "brewery",
	"vein": "copper_mine", "forge": "smelter", "uplink": "market"}
## What the buildings that are gone had cost.
const OLD_COST := {"vein": 15.0, "quarry": 900.0, "forge": 40.0, "smithy": 2500.0, "cottage": 120.0, "packer": 12000.0,
	"guildhall": 2.0e6, "hub": 150.0, "field": 80.0, "pasture": 3000.0, "carpenter": 200.0, "loom": 500.0, "mason": 1500.0,
	"polisher": 4000.0, "engraver": 2.0e5, "gilder": 4.0e7, "bakery": 400.0, "brewhouse": 1200.0, "tavern": 2000.0,
	"scribe": 1500.0, "library": 2500.0, "lodge": 25000.0}
