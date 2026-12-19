extends RefCounted
## The world as tables: goods, recipes, buildings, skills, perks, relics and coffers.
## Ids are in people's saves. vein/forge/uplink and uploading are old names that stay.

## One entry per skill. "opens" is the total level that unlocks it.
const SKILLS := {
	"mining": {"name": "Mining", "col": "#79c7ba", "icon": "vein", "opens": 0},
	"forging": {"name": "Smithing", "col": "#e0976a", "icon": "smithy", "opens": 0},
	"uploading": {"name": "Trading", "col": "#e0cb8f", "icon": "uplink", "opens": 0},
	"farming": {"name": "Farming", "col": "#9cc07a", "icon": "field", "opens": 0},
	"crafting": {"name": "Crafting", "col": "#c9a27e", "icon": "carpenter", "opens": 12},
	"cooking": {"name": "Cooking", "col": "#d98f8f", "icon": "bakery", "opens": 20},
	"scholarship": {"name": "Scholarship", "col": "#8fb0de", "icon": "library", "opens": 60},
	"delving": {"name": "Delving", "col": "#ad9be0", "icon": "lodge", "opens": 110},
}

## name, value in gold, weight, colour, icon, how much study it is worth (0 = a little, from its value)
const ITEMS := {
	"copper_ore": ["Copper Ore", 1.0, 1.0, "#c58a63", "ore", 0.0],
	"coal": ["Coal", 2.0, 1.0, "#77716b", "ore", 0.0],
	"stone": ["Stone", 2.0, 3.0, "#a7a29a", "ore", 0.0],
	"iron_ore": ["Iron Ore", 4.0, 1.0, "#a98f86", "ore", 0.0],
	"silver_ore": ["Silver Ore", 40.0, 1.0, "#b9c4cc", "ore", 0.0],
	"gem": ["Gems", 400.0, 0.5, "#83c9d6", "gem", 0.0],
	"gold_ore": ["Gold Ore", 600.0, 1.0, "#d9b54e", "ore", 0.0],
	"star_ore": ["Star Ore", 8000.0, 1.0, "#a99be8", "ore", 0.0],
	"logs": ["Logs", 2.0, 2.0, "#a07a52", "plank", 0.0],
	"wheat": ["Wheat", 3.0, 1.0, "#d8c06a", "plant", 0.0],
	"flax": ["Flax", 8.0, 1.0, "#92aee0", "plant", 0.0],
	"herbs": ["Herbs", 30.0, 0.5, "#86bd78", "plant", 0.0],
	"wool": ["Wool", 60.0, 1.0, "#ddd6c8", "cloth", 0.0],
	"copper": ["Copper Bars", 10.0, 1.0, "#d69668", "bar", 0.0],
	"iron": ["Iron Bars", 45.0, 1.0, "#b3aaa2", "bar", 0.0],
	"steel": ["Steel", 240.0, 1.0, "#9fb0bd", "bar", 0.0],
	"silver": ["Silver Bars", 320.0, 1.0, "#cfd8de", "bar", 0.0],
	"gold": ["Gold Bars", 4000.0, 2.0, "#e2bd55", "bar", 0.0],
	"star": ["Star Metal", 60000.0, 1.0, "#b6a8f2", "bar", 0.0],
	"planks": ["Planks", 10.0, 1.0, "#c09a6b", "plank", 0.0],
	"barrel": ["Barrels", 160.0, 3.0, "#b0844f", "plank", 0.0],
	"bow": ["Bows", 260.0, 1.0, "#b99663", "arms", 0.0],
	"shield": ["Shields", 480.0, 2.0, "#8fa6c9", "arms", 0.0],
	"statue": ["Statues", 90.0, 4.0, "#bdb7ac", "gem", 0.0],
	"gargoyle": ["Gargoyles", 1700.0, 5.0, "#98a39b", "gem", 0.0],
	"cloth": ["Cloth", 50.0, 1.0, "#a9bde6", "cloth", 0.0],
	"cloak": ["Cloaks", 800.0, 1.0, "#c08597", "cloth", 0.0],
	"tapestry": ["Tapestries", 5200.0, 2.0, "#c9a3d0", "cloth", 0.0],
	"flour": ["Flour", 12.0, 1.0, "#e6dcc3", "plant", 0.0],
	"bread": ["Bread", 45.0, 0.5, "#d6a866", "food", 0.0],
	"pie": ["Pies", 700.0, 1.0, "#d98f5f", "food", 0.0],
	"ale": ["Ale", 60.0, 2.0, "#d3a03f", "potion", 0.0],
	"salve": ["Salves", 650.0, 0.5, "#9fcf9a", "potion", 0.0],
	"elixir": ["Elixirs", 12000.0, 0.5, "#e08fc0", "potion", 0.0],
	"tools": ["Tools", 170.0, 1.0, "#c0b6a6", "arms", 0.0],
	"sword": ["Swords", 1500.0, 1.0, "#c5d2dc", "arms", 0.0],
	"armour": ["Armour", 4200.0, 4.0, "#9aa9b8", "arms", 0.0],
	"crown": ["Crowns", 42000.0, 1.0, "#efcb5e", "gem", 0.0],
	"starblade": ["Starblades", 700000.0, 1.0, "#c9bdff", "arms", 0.0],
	"parchment": ["Parchment", 14.0, 0.5, "#ddcfa8", "book", 0.5],
	"book": ["Books", 130.0, 1.0, "#8fb0de", "book", 5.0],
	"chart": ["Star Charts", 2400.0, 0.5, "#7f95dd", "book", 60.0],
}

## kind: where it is made. "lv" is the level of that building's skill.
const RECIPES := {
	"copper_ore": {"kind": "vein", "lv": 1, "time": 1.0, "in": {}, "out": "copper_ore"},
	"coal": {"kind": "vein", "lv": 5, "time": 1.2, "in": {}, "out": "coal"},
	"iron_ore": {"kind": "vein", "lv": 10, "time": 1.5, "in": {}, "out": "iron_ore"},
	"silver_ore": {"kind": "vein", "lv": 30, "time": 2.5, "in": {}, "out": "silver_ore"},
	"gold_ore": {"kind": "vein", "lv": 50, "time": 4.0, "in": {}, "out": "gold_ore"},
	"star_ore": {"kind": "vein", "lv": 75, "time": 8.0, "in": {}, "out": "star_ore"},
	"stone": {"kind": "quarry", "lv": 15, "time": 1.5, "in": {}, "out": "stone"},
	"gem": {"kind": "quarry", "lv": 40, "time": 6.0, "in": {}, "out": "gem"},
	"logs": {"kind": "coppice", "lv": 1, "time": 1.5, "in": {}, "out": "logs"},
	"wheat": {"kind": "field", "lv": 1, "time": 1.5, "in": {}, "out": "wheat"},
	"flax": {"kind": "field", "lv": 10, "time": 2.0, "in": {}, "out": "flax"},
	"herbs": {"kind": "field", "lv": 25, "time": 3.0, "in": {}, "out": "herbs"},
	"wool": {"kind": "pasture", "lv": 18, "time": 3.0, "in": {"wheat": 1}, "out": "wool"},
	"copper": {"kind": "forge", "lv": 1, "time": 2.0, "in": {"copper_ore": 2}, "out": "copper"},
	"iron": {"kind": "forge", "lv": 10, "time": 3.0, "in": {"iron_ore": 2, "coal": 1}, "out": "iron"},
	"steel": {"kind": "forge", "lv": 25, "time": 4.0, "in": {"iron": 2, "coal": 2}, "out": "steel"},
	"silver": {"kind": "forge", "lv": 30, "time": 4.0, "in": {"silver_ore": 2, "coal": 1}, "out": "silver"},
	"gold": {"kind": "forge", "lv": 50, "time": 6.0, "in": {"gold_ore": 2, "coal": 2}, "out": "gold"},
	"star": {"kind": "forge", "lv": 75, "time": 10.0, "in": {"star_ore": 2, "steel": 1}, "out": "star"},
	"charcoal": {"kind": "kiln", "lv": 5, "time": 2.0, "in": {"logs": 2}, "out": "coal"},
	"tools": {"kind": "smithy", "lv": 15, "time": 4.0, "in": {"iron": 1, "planks": 1}, "out": "tools"},
	"sword": {"kind": "smithy", "lv": 30, "time": 6.0, "in": {"steel": 2, "planks": 1}, "out": "sword"},
	"armour": {"kind": "smithy", "lv": 45, "time": 9.0, "in": {"steel": 3, "cloth": 2}, "out": "armour"},
	"crown": {"kind": "smithy", "lv": 60, "time": 14.0, "in": {"gold": 2, "gem": 1}, "out": "crown"},
	"starblade": {"kind": "smithy", "lv": 85, "time": 25.0, "in": {"star": 2, "gem": 2}, "out": "starblade"},
	"planks": {"kind": "carpenter", "lv": 1, "time": 2.0, "in": {"logs": 2}, "out": "planks"},
	"barrel": {"kind": "carpenter", "lv": 8, "time": 4.0, "in": {"planks": 2, "iron": 1}, "out": "barrel"},
	"bow": {"kind": "carpenter", "lv": 16, "time": 5.0, "in": {"planks": 2, "cloth": 1}, "out": "bow"},
	"shield": {"kind": "carpenter", "lv": 24, "time": 6.0, "in": {"planks": 2, "iron": 3}, "out": "shield"},
	"statue": {"kind": "mason", "lv": 12, "time": 6.0, "in": {"stone": 4}, "out": "statue"},
	"gargoyle": {"kind": "mason", "lv": 35, "time": 10.0, "in": {"stone": 4, "silver": 1}, "out": "gargoyle"},
	"cloth": {"kind": "loom", "lv": 4, "time": 3.0, "in": {"flax": 2}, "out": "cloth"},
	"cloak": {"kind": "loom", "lv": 20, "time": 6.0, "in": {"cloth": 2, "wool": 2}, "out": "cloak"},
	"tapestry": {"kind": "loom", "lv": 42, "time": 12.0, "in": {"cloth": 3, "wool": 1, "silver": 1}, "out": "tapestry"},
	"flour": {"kind": "mill", "lv": 1, "time": 2.0, "in": {"wheat": 2}, "out": "flour"},
	"bread": {"kind": "bakery", "lv": 1, "time": 3.0, "in": {"flour": 2}, "out": "bread"},
	"pie": {"kind": "bakery", "lv": 28, "time": 7.0, "in": {"flour": 2, "herbs": 2}, "out": "pie"},
	"ale": {"kind": "brewhouse", "lv": 8, "time": 4.0, "in": {"wheat": 3}, "out": "ale"},
	"salve": {"kind": "brewhouse", "lv": 22, "time": 6.0, "in": {"herbs": 2, "ale": 1}, "out": "salve"},
	"elixir": {"kind": "brewhouse", "lv": 55, "time": 14.0, "in": {"herbs": 4, "gem": 1, "salve": 1}, "out": "elixir"},
	"parchment": {"kind": "scribe", "lv": 1, "time": 2.0, "in": {"logs": 1}, "out": "parchment"},
	"book": {"kind": "scribe", "lv": 5, "time": 5.0, "in": {"parchment": 3}, "out": "book"},
	"chart": {"kind": "scribe", "lv": 40, "time": 12.0, "in": {"parchment": 3, "silver": 1}, "out": "chart"},
	"ruin": {"kind": "lodge", "lv": 1, "time": 1800.0, "in": {"bread": 60, "tools": 20}, "out": "coffer1", "name": "Old Ruins"},
	"crypt": {"kind": "lodge", "lv": 20, "time": 4000.0, "in": {"bread": 80, "sword": 16, "salve": 16}, "out": "coffer2", "name": "The Crypt"},
	"keep": {"kind": "lodge", "lv": 45, "time": 9000.0, "in": {"pie": 60, "armour": 20, "elixir": 6}, "out": "coffer3", "name": "Sunken Keep"},
	"dragon": {"kind": "lodge", "lv": 75, "time": 20000.0, "in": {"starblade": 6, "elixir": 24, "pie": 60}, "out": "coffer4", "name": "Dragon's Hoard"},
}

## Who lives in a cottage, and what they buy there each second. Four different goods, and
## each one more that arrives makes them pay better for all of them.
const HOMES := {
	"small": {"name": "Smallholders", "kind": "cottage", "lv": 1, "in": {"logs": 0.2, "wheat": 0.2, "copper": 0.15, "planks": 0.15}},
	"town": {"name": "Townsfolk", "kind": "cottage", "lv": 10, "in": {"bread": 0.3, "ale": 0.15, "cloth": 0.1, "tools": 0.04}},
	"trade": {"name": "Merchants", "kind": "cottage", "lv": 20, "in": {"ale": 0.5, "barrel": 0.15, "statue": 0.25, "book": 0.2}},
	"gentry": {"name": "Gentry", "kind": "cottage", "lv": 35, "in": {"shield": 0.3, "cloak": 0.25, "salve": 0.3, "sword": 0.12}},
	"court": {"name": "The Court", "kind": "cottage", "lv": 60, "in": {"tapestry": 0.3, "elixir": 0.15, "chart": 0.6, "crown": 0.04}},
}

## What each building would like from the others. A neighbour that makes it hands it over.
## None of these is also an ingredient there, so there is no doubt what a good is for.
const WANTS := {
	"vein": ["logs", "bread", "tools"], "quarry": ["planks", "ale", "tools"],
	"forge": ["logs", "ale", "stone"], "kiln": ["stone", "bread", "tools"], "smithy": ["coal", "ale", "parchment"],
	"uplink": ["planks", "bread", "barrel"], "packer": ["planks", "cloth", "ale"], "guildhall": ["ale", "book", "cloak"],
	"field": ["planks", "bread", "tools"], "coppice": ["bread", "ale", "tools"], "pasture": ["planks", "herbs", "bread"],
	"carpenter": ["coal", "ale", "tools"], "loom": ["planks", "herbs", "bread"], "mason": ["planks", "ale", "tools"],
	"polisher": ["stone", "cloth", "ale"], "engraver": ["coal", "bread", "parchment"], "gilder": ["salve", "book", "pie"],
	"mill": ["planks", "stone", "ale"], "bakery": ["logs", "stone", "barrel"], "brewhouse": ["logs", "coal", "barrel"],
	"tavern": ["logs", "cloth", "barrel"], "scribe": ["coal", "cloth", "bread"], "library": ["planks", "coal", "cloth"],
	"lodge": ["cloth", "barrel", "book"],
}
## How much of a wanted good a plain building gets through in a second.
const USE := {"logs": 0.08, "stone": 0.06, "coal": 0.08, "planks": 0.04, "bread": 0.015, "ale": 0.012, "cloth": 0.012,
	"herbs": 0.02, "parchment": 0.04, "barrel": 0.005, "tools": 0.005, "book": 0.006, "cloak": 0.001, "salve": 0.001, "pie": 0.001}

## mode: craft (recipes), finish (marks goods that pass), hub, market, home, study, tavern.
## "lv" is the skill level that unlocks it; "cap" is how much it handles a second.
const KINDS := {
	"vein": {"name": "Mine", "mode": "craft", "skill": "mining", "lv": 1, "cost": 15.0, "body": "rock", "info": "Digs ore. Better seams open as Mining grows."},
	"quarry": {"name": "Quarry", "mode": "craft", "skill": "mining", "lv": 15, "cost": 900.0, "body": "rock", "info": "Cuts stone, and gems much later."},
	"forge": {"name": "Smelter", "mode": "craft", "skill": "forging", "lv": 1, "cost": 40.0, "body": "anvil", "info": "Melts ore into bars. Most metals want coal as well."},
	"kiln": {"name": "Charcoal Kiln", "mode": "craft", "skill": "forging", "lv": 5, "cost": 300.0, "body": "anvil", "info": "Turns logs into coal, so your mines can dig something better."},
	"smithy": {"name": "Smithy", "mode": "craft", "skill": "forging", "lv": 15, "cost": 2500.0, "body": "anvil", "info": "Hammers bars into tools, arms and crowns."},
	"uplink": {"name": "Market", "mode": "market", "skill": "uploading", "lv": 1, "cost": 60.0, "cap": 1.0, "pay": 1.0, "body": "gate", "info": "Sells anything, but only so much weight a second. Light, dear goods fill it best."},
	"cottage": {"name": "Cottage", "mode": "home", "skill": "uploading", "lv": 4, "cost": 120.0, "pay": 1.5, "body": "house", "info": "People. They buy four different goods, and pay more the more of them they get."},
	"packer": {"name": "Packing House", "mode": "finish", "skill": "uploading", "lv": 20, "cost": 12000.0, "cap": 0.8, "mod": 8, "body": "gate", "info": "Packs goods to half their weight. Nothing more can be done to them after."},
	"guildhall": {"name": "Guildhall", "mode": "market", "skill": "uploading", "lv": 40, "cost": 2.0e6, "cap": 0.7, "pay": 2.0, "finished": true, "body": "gate", "info": "Pays double, but only for goods that were polished, engraved or gilded."},
	"hub": {"name": "Crossroads", "mode": "hub", "skill": "uploading", "lv": 8, "cost": 150.0, "cap": 12.0, "body": "gate", "free": true, "info": "Joins and splits lines. Takes up to 8 in and 8 out."},
	"field": {"name": "Field", "mode": "craft", "skill": "farming", "lv": 1, "cost": 80.0, "body": "hedge", "info": "Grows wheat, flax and herbs."},
	"coppice": {"name": "Coppice", "mode": "craft", "skill": "farming", "lv": 1, "cost": 80.0, "body": "hedge", "info": "A wood cut in turns, so there are always logs."},
	"pasture": {"name": "Pasture", "mode": "craft", "skill": "farming", "lv": 18, "cost": 3000.0, "body": "hedge", "info": "Sheep. They eat wheat and give wool."},
	"carpenter": {"name": "Carpenter", "mode": "craft", "skill": "crafting", "lv": 1, "cost": 200.0, "body": "house", "info": "Saws planks and builds with them."},
	"loom": {"name": "Weaver", "mode": "craft", "skill": "crafting", "lv": 4, "cost": 500.0, "body": "house", "info": "Cloth, cloaks and tapestries."},
	"mason": {"name": "Mason", "mode": "craft", "skill": "crafting", "lv": 12, "cost": 1500.0, "body": "house", "info": "Carves stone. Heavy goods, so pack them or lose market room."},
	"polisher": {"name": "Polishing Wheel", "mode": "finish", "skill": "crafting", "lv": 10, "cost": 4000.0, "cap": 0.6, "mod": 1, "body": "house", "info": "Polished goods are worth 1.6x."},
	"engraver": {"name": "Engraver", "mode": "finish", "skill": "crafting", "lv": 30, "cost": 2.0e5, "cap": 0.4, "mod": 2, "body": "house", "info": "Engraved goods are worth 2x. Must be done before gilding."},
	"gilder": {"name": "Gilder", "mode": "finish", "skill": "crafting", "lv": 55, "cost": 4.0e7, "cap": 0.25, "mod": 4, "body": "house", "info": "Gilded goods are worth 3x but weigh half as much again. Only takes polished goods."},
	"mill": {"name": "Mill", "mode": "craft", "skill": "cooking", "lv": 1, "cost": 300.0, "body": "house", "info": "Grinds wheat into flour."},
	"bakery": {"name": "Bakery", "mode": "craft", "skill": "cooking", "lv": 1, "cost": 400.0, "body": "house", "info": "Bread and pies, for the tavern, the market or the road."},
	"brewhouse": {"name": "Brewhouse", "mode": "craft", "skill": "cooking", "lv": 8, "cost": 1200.0, "body": "house", "info": "Ale, salves and elixirs."},
	"tavern": {"name": "Tavern", "mode": "tavern", "skill": "cooking", "lv": 5, "cost": 2000.0, "cap": 0.5, "body": "house", "info": "Feeds your people. Cheer speeds up everything except farming and cooking."},
	"scribe": {"name": "Scribe", "mode": "craft", "skill": "scholarship", "lv": 1, "cost": 1500.0, "body": "house", "info": "Parchment, books and star charts."},
	"library": {"name": "Library", "mode": "study", "skill": "scholarship", "lv": 1, "cost": 2500.0, "cap": 0.3, "body": "gate", "info": "Studies goods, and every skill learns faster for it. Books teach the most."},
	"lodge": {"name": "Lodge", "mode": "craft", "skill": "delving", "lv": 1, "cost": 25000.0, "body": "gate", "info": "Sends people below with food and arms. They come back with sealed coffers."},
}
const CHEER := {"bread": 1.0, "ale": 1.5, "pie": 5.0, "elixir": 20.0}
const MODS := [[1, "Polished", 1.6, 1.0], [2, "Engraved", 2.0, 1.0], [4, "Gilded", 3.0, 1.5], [8, "Packed", 1.0, 0.5]]

## What levels bring, ten to a skill: the first at PERK_LV[0], and so on. Effects: spd, xp,
## cost, yield (by skill), pay, cap, insight, coffer, all, lines, cheer, four, find (whole works).
const PERK_LV := [5, 20, 45, 80, 12, 35, 65, 28, 55, 90]
const PERKS := {
	"mining": [["Softer Seams", "spd", 0.25], ["Pit Ponies", "spd", 0.3], ["Deep Shafts", "spd", 0.4], ["Bones of the Hill", "yield", 0.5], ["Timber Props", "cost", 0.85], ["Third Line", "lines", 1], ["Night Candles", "xp", 0.25], ["Canary Cages", "xp", 0.15], ["Ore Washing", "yield", 0.25], ["Dowsing Rods", "find", 0.5]],
	"forging": [["Bigger Bellows", "spd", 0.25], ["Hard Anvils", "spd", 0.3], ["Good Neighbours", "four", 1], ["Master's Mark", "yield", 0.5], ["Apprentices", "cost", 0.85], ["Slag Sorting", "yield", 0.25], ["Water Hammer", "spd", 0.5], ["Journeymen", "xp", 0.15], ["Trade Secrets", "xp", 0.25], ["White Heat", "spd", 0.6]],
	"uploading": [["Honest Scales", "pay", 0.2], ["Wider Stalls", "cap", 0.3], ["Second Gatehouse", "all", 0.1], ["Royal Charter", "pay", 0.6], ["Handcarts", "cap", 0.25], ["Letters of Credit", "pay", 0.25], ["Harbour Rights", "cap", 0.5], ["Haggling", "xp", 0.2], ["Banner Days", "pay", 0.3], ["Free City", "all", 0.25]],
	"farming": [["Crop Rotation", "spd", 0.25], ["Heavy Plough", "spd", 0.3], ["Windbreaks", "yield", 0.3], ["Full Barns", "yield", 0.5], ["Common Land", "cost", 0.85], ["Good Muck", "yield", 0.25], ["Ox Teams", "spd", 0.5], ["Almanac", "xp", 0.2], ["Seed Saving", "spd", 0.4], ["Harvest Home", "all", 0.15]],
	"crafting": [["Sharp Saws", "spd", 0.25], ["Treadle Lathe", "spd", 0.3], ["Pattern Books", "yield", 0.3], ["Guild of Crafts", "pay", 0.4], ["Offcuts", "cost", 0.85], ["Fine Grit", "spd", 0.35], ["Steady Hands", "yield", 0.4], ["Apprentice Pieces", "xp", 0.2], ["Workshop Songs", "spd", 0.4], ["Masterworks", "pay", 0.5]],
	"cooking": [["Stone Ovens", "spd", 0.25], ["Sourdough", "yield", 0.25], ["Long Tables", "cheer", 0.3], ["King's Feast", "cheer", 0.5], ["Shared Hearths", "cost", 0.85], ["Cellars", "spd", 0.35], ["Copper Stills", "yield", 0.4], ["Grandmother's Notes", "xp", 0.2], ["Minstrels", "cheer", 0.3], ["Open Kitchens", "all", 0.2]],
	"scholarship": [["Good Ink", "spd", 0.25], ["Reading Glasses", "insight", 0.3], ["Copyists", "spd", 0.4], ["The Great Index", "insight", 0.8], ["Borrowed Books", "cost", 0.85], ["Marginalia", "insight", 0.25], ["Travelling Scholars", "all", 0.1], ["Debates", "xp", 0.2], ["Star Tables", "insight", 0.5], ["University", "xp", 0.4]],
	"delving": [["Rope and Lanterns", "spd", 0.25], ["Old Maps", "spd", 0.3], ["Bigger Packs", "coffer", 0.25], ["Second Key", "coffer", 0.5], ["Pooled Supplies", "cost", 0.85], ["Field Surgeon", "spd", 0.4], ["Veterans", "spd", 0.5], ["Tall Tales", "xp", 0.25], ["Lucky Coins", "find", 0.5], ["Dragon Sense", "find", 1.0]],
}
## Lore bought before 1.3 -> the perk it became.
const OLD_LORE := {"veins1": "mining0", "taps": "mining5", "veins2": "mining2", "forge1": "forging0", "chorus": "forging2",
	"forge2": "forging6", "band": "uploading0", "core": "uploading2", "golden": "uploading3"}

## tier 1 common .. 4 legendary. "from": the skill that turns it up, or nothing for coffers only.
const RELICS := {
	"antenna": {"name": "Echo Shell", "tier": 2, "icon": "shell", "from": "uploading", "one_in": 6.0e5, "fx": {"teach": 0.2}, "info": "Trading also trains Mining and Smithing, for 20% of the XP."},
	"prism": {"name": "Twinned Crystal", "tier": 3, "icon": "gem", "from": "mining", "one_in": 3.0e7, "fx": {"join": 0.5}, "info": "Buildings with two or more wants met run another 0.5x faster."},
	"ember": {"name": "Ember of the First Forge", "tier": 3, "icon": "flame", "from": "forging", "one_in": 5.0e7, "fx": {"grow": 0.3}, "info": "Growing a building costs 30% less."},
	"fuse": {"name": "Bottled Storm", "tier": 4, "icon": "potion", "from": "mining", "one_in": 5.0e8, "fx": {"all": 0.4}, "info": "Everything runs 40% faster. Keep the cork in."},
	"nail": {"name": "Horseshoe Nail", "tier": 1, "icon": "arms", "fx": {"spd:forging": 0.1}, "info": "Smithing runs 10% faster."},
	"acorn": {"name": "Silver Acorn", "tier": 1, "icon": "plant", "fx": {"spd:farming": 0.1}, "info": "Farming runs 10% faster."},
	"spoon": {"name": "Wooden Spoon", "tier": 1, "icon": "food", "fx": {"spd:cooking": 0.1}, "info": "Cooking runs 10% faster."},
	"thimble": {"name": "Brass Thimble", "tier": 1, "icon": "cloth", "fx": {"spd:crafting": 0.1}, "info": "Crafting runs 10% faster."},
	"lamp": {"name": "Miner's Lamp", "tier": 1, "icon": "flame", "fx": {"spd:mining": 0.1}, "info": "Mining runs 10% faster."},
	"quill": {"name": "Goose Quill", "tier": 1, "icon": "book", "fx": {"spd:scholarship": 0.1}, "info": "Scholarship runs 10% faster."},
	"purse": {"name": "Patched Purse", "tier": 1, "icon": "coffer", "fx": {"pay": 0.05}, "info": "Goods sell for 5% more."},
	"boots": {"name": "Muddy Boots", "tier": 1, "icon": "cloth", "fx": {"spd:delving": 0.1}, "info": "Delving runs 10% faster."},
	"bell": {"name": "Chapel Bell", "tier": 2, "icon": "shell", "fx": {"cheer": 0.2}, "info": "20% more cheer."},
	"scales": {"name": "Crooked Scales", "tier": 2, "icon": "arms", "fx": {"pay": 0.15}, "info": "Goods sell for 15% more. Don't look too closely."},
	"cart": {"name": "Cart With Five Wheels", "tier": 2, "icon": "plank", "fx": {"cap": 0.2}, "info": "Markets carry 20% more weight."},
	"ring": {"name": "Guild Ring", "tier": 2, "icon": "gem", "fx": {"xp": 0.08}, "info": "8% more XP in every skill."},
	"map": {"name": "Torn Map", "tier": 2, "icon": "book", "fx": {"spd:delving": 0.3}, "info": "Delving runs 30% faster."},
	"seed": {"name": "Seed That Hums", "tier": 2, "icon": "plant", "fx": {"spd:farming": 0.3}, "info": "Farming runs 30% faster."},
	"tongs": {"name": "Giant's Tongs", "tier": 2, "icon": "arms", "fx": {"spd:forging": 0.3}, "info": "Smithing runs 30% faster."},
	"candle": {"name": "Candle That Won't Burn Down", "tier": 2, "icon": "flame", "fx": {"insight": 0.25}, "info": "Study teaches 25% more."},
	"key": {"name": "Key to Nothing", "tier": 2, "icon": "shell", "fx": {"find": 0.3}, "info": "Relics turn up 30% more often."},
	"pick": {"name": "Pick of the Deep Folk", "tier": 3, "icon": "arms", "fx": {"spd:mining": 0.5}, "info": "Mining runs 50% faster."},
	"loom": {"name": "Spider's Loom", "tier": 3, "icon": "cloth", "fx": {"spd:crafting": 0.5}, "info": "Crafting runs 50% faster."},
	"kettle": {"name": "Witch's Kettle", "tier": 3, "icon": "potion", "fx": {"spd:cooking": 0.5}, "info": "Cooking runs 50% faster."},
	"book": {"name": "Book Reading Itself", "tier": 3, "icon": "book", "fx": {"insight": 0.6}, "info": "Study teaches 60% more."},
	"banner": {"name": "Banner of the Lost King", "tier": 3, "icon": "cloth", "fx": {"all": 0.15}, "info": "Everything runs 15% faster."},
	"coin": {"name": "Two-Headed Coin", "tier": 3, "icon": "coffer", "fx": {"coffer": 0.4}, "info": "40% chance of a second coffer."},
	"crown": {"name": "Crown Nobody Claimed", "tier": 4, "icon": "gem", "fx": {"pay": 0.75}, "info": "Goods sell for 75% more."},
	"hourglass": {"name": "Hourglass Running Up", "tier": 4, "icon": "shell", "fx": {"xp": 0.3}, "info": "30% more XP in every skill."},
	"egg": {"name": "Warm Egg", "tier": 4, "icon": "flame", "fx": {"all": 0.25}, "info": "Everything runs 25% faster. It moves sometimes."},
}

## What a coffer holds: [weight, what, amount]. "worth" is the gold one is measured
## in, "lesson" how many seconds of work its old writings are worth.
const COFFERS := {
	"coffer1": {"name": "Muddy Coffer", "col": "#a07a52", "worth": 6.0e3, "lesson": 900.0, "table": [[40, "gold", 1.0], [22, "lesson", 1.0], [14, "gold", 5.0], [12, "haste", 600], [5, "relic", 1], [0.4, "relic", 2]]},
	"coffer2": {"name": "Iron Coffer", "col": "#9fb0bd", "worth": 8.0e4, "lesson": 1800.0, "table": [[32, "gold", 1.0], [22, "lesson", 1.0], [12, "gold", 6.0], [14, "haste", 1200], [3, "relic", 1], [2, "relic", 2], [0.2, "relic", 3]]},
	"coffer3": {"name": "Gilded Coffer", "col": "#e2bd55", "worth": 4.0e5, "lesson": 3600.0, "table": [[28, "gold", 1.0], [22, "lesson", 1.0], [12, "gold", 8.0], [14, "haste", 1800], [3, "relic", 2], [1, "relic", 3], [0.05, "relic", 4]]},
	"coffer4": {"name": "Dragon Coffer", "col": "#c97b8b", "worth": 9.0e6, "lesson": 7200.0, "table": [[24, "gold", 1.0], [20, "lesson", 1.0], [12, "gold", 12.0], [14, "haste", 3600], [2, "relic", 3], [0.3, "relic", 4]]},
}
const TIER_NAME := ["", "Common", "Uncommon", "Rare", "Legendary"]
const TIER_COL := ["", "#b5aa97", "#8fbf8a", "#8fb0de", "#e2a94f"]
