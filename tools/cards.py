"""Writes the tables in scripts/data.gd: python tools/cards.py
Prices follow from the level a card opens at, so a new card only needs a line here."""
import math, re

G = 1.2            # how much more a second of work is worth for each level
SKILL = {"M": "mining", "W": "crafting", "S": "forging", "F": "farming", "H": "fishing", "T": "uploading"}
# id, name, icon, skill, level, makes a second, takes, good, good's name, wire colour
CARDS = [
 ("copper_mine", "Copper Mine", "vein", "M", 1, 1, {}, "copper_ore", "copper ore", "#62b8a8"),
 ("clay_pit", "Clay Pit", "clay", "M", 6, 1, {}, "clay", "clay", "#c4846a"),
 ("iron_mine", "Iron Mine", "vein", "M", 10, 1, {}, "iron_ore", "iron ore", "#8fa9b8"),
 ("quarry", "Quarry", "quarry", "M", 17, 1, {}, "stone", "stone", "#a7a9ad"),
 ("salt_mine", "Salt Mine", "salt", "M", 24, 1, {}, "salt", "salt", "#d5dbe2"),
 ("silver_mine", "Silver Mine", "vein", "M", 37, 1, {}, "silver_ore", "silver ore", "#c3cdd8"),
 ("gold_mine", "Gold Mine", "vein", "M", 47, 1, {}, "gold_ore", "gold ore", "#d8c25a"),
 ("gem_mine", "Gem Mine", "gem", "M", 56, 0.5, {}, "gem", "gems", "#6fc8d8"),
 ("marble_quarry", "Marble Quarry", "quarry", "M", 64, 0.5, {}, "marble", "marble", "#e2dfe8"),
 ("star_mine", "Star Mine", "star", "M", 82, 0.5, {}, "star_ore", "star ore", "#a99be8"),
 ("forest", "Forest", "coppice", "W", 1, 1, {}, "logs", "logs", "#93b86a"),
 ("farm", "Farm", "field", "F", 1, 1, {}, "wheat", "wheat", "#d6c878"),
 ("flax_field", "Flax Field", "flower", "F", 12, 1, {}, "flax", "flax", "#92aee0"),
 ("herb_garden", "Herb Garden", "plant", "F", 39, 1, {}, "herbs", "herbs", "#86bd78"),
 ("vineyard", "Vineyard", "grapes", "F", 60, 1, {}, "grapes", "grapes", "#a678c8"),
 ("kiln", "Charcoal", "kiln", "W", 4, 1, {"logs": 2}, "charcoal", "charcoal", "#e0b050"),
 ("carpenter", "Carpenter", "carpenter", "W", 1, 1, {"logs": 2}, "planks", "planks", "#c08a5a"),
 ("papermaker", "Papermaker", "scribe", "W", 14, 0.5, {"logs": 3}, "paper", "paper", "#ddcfa8"),
 ("mill", "Mill", "mill", "F", 1, 1, {"wheat": 2}, "flour", "flour", "#d8ccae"),
 ("smelter", "Forge", "forge", "S", 1, 1, {"copper_ore": 2}, "copper", "copper bars", "#dd8a5c"),
 ("iron_smelter", "Forge", "forge", "S", 10, 0.5, {"iron_ore": 1, "charcoal": 1}, "iron", "iron bars", "#b9c0c8"),
 ("steelworks", "Steelworks", "bar", "S", 27, 0.25, {"iron": 2, "charcoal": 2}, "steel", "steel bars", "#8fa3b5"),
 ("silver_smelter", "Forge", "forge", "S", 38, 0.25, {"silver_ore": 2, "charcoal": 2}, "silver", "silver bars", "#d4dde6"),
 ("gold_smelter", "Forge", "forge", "S", 48, 0.25, {"gold_ore": 2, "charcoal": 2}, "gold", "gold bars", "#f0cf5a"),
 ("star_smelter", "Forge", "forge", "S", 83, 0.125, {"star_ore": 2, "steel": 2}, "star", "star bars", "#b6a8f2"),
 ("potter", "Potter", "pot", "S", 7, 0.5, {"clay": 1, "charcoal": 1}, "pot", "pots", "#cf7d58"),
 ("bakery", "Bakery", "bakery", "F", 8, 0.5, {"flour": 1, "charcoal": 1}, "bread", "bread", "#d99f63"),
 ("weaver", "Weaver", "loom", "F", 16, 0.5, {"flax": 2}, "cloth", "cloth", "#a9bde6"),
 ("pasture", "Pasture", "pasture", "F", 21, 0.5, {"wheat": 4}, "leather", "leather", "#b07a50"),
 ("dairy", "Dairy", "cheese", "F", 26, 0.5, {"wheat": 4, "salt": 1}, "cheese", "cheese", "#ecd06a"),
 ("smithy", "Smithy", "smithy", "S", 19, 0.25, {"iron": 1, "planks": 2}, "tools", "tools", "#7fa3d8"),
 ("cooper", "Barrels", "brewhouse", "W", 22, 0.25, {"planks": 3, "iron": 1}, "barrel", "barrels", "#a8744c"),
 ("brewery", "Brewery", "mug", "F", 31, 0.25, {"wheat": 4, "barrel": 1}, "ale", "ale", "#e3913c"),
 ("bowyer", "Bowyer", "bow", "W", 29, 0.25, {"planks": 2, "cloth": 1}, "bow", "bows", "#b99663"),
 ("mason", "Mason", "mason", "M", 31, 0.25, {"stone": 3, "tools": 1}, "statue", "statues", "#c9c3d6"),
 ("joiner", "Furniture", "chair", "W", 36, 0.25, {"planks": 4, "leather": 1}, "chair", "chairs", "#c98f5f"),
 ("swordsmith", "Swordsmith", "arms", "S", 34, 0.25, {"steel": 1, "leather": 1}, "sword", "swords", "#c5d2dc"),
 ("wainwright", "Wagons", "wagon", "W", 43, 0.125, {"planks": 6, "tools": 2}, "wagon", "wagons", "#b5654a"),
 ("kitchen", "Feast Hall", "tavern", "F", 45, 0.125, {"bread": 4, "ale": 1, "cheese": 2}, "feast", "feasts", "#d9738a"),
 ("apothecary", "Apothecary", "potion", "F", 52, 0.25, {"herbs": 3, "pot": 1}, "salve", "salves", "#9fcf9a"),
 ("engraver", "Silver Tea Sets", "cup", "S", 43, 0.25, {"silver": 1, "tools": 1}, "teaset", "tea sets", "#a8c4d8"),
 ("armourer", "Armourer", "shield", "S", 54, 0.125, {"steel": 3, "leather": 2}, "armour", "suits of armour", "#9aa9b8"),
 ("bookbinder", "Bookbinder", "book", "W", 50, 0.25, {"paper": 4, "leather": 1}, "book", "books", "#8fb0de"),
 ("shipwright", "Shipwright", "boat", "W", 58, 0.125, {"planks": 8, "cloth": 4, "tools": 1}, "boat", "boats", "#5f9fc0"),
 ("jeweller", "Jeweller", "ring", "S", 60, 0.125, {"gold": 1, "gem": 1}, "ring", "rings", "#b79be6"),
 ("luthier", "Lute Maker", "lute", "W", 67, 0.125, {"planks": 4, "silver": 1}, "lute", "lutes", "#d8a05a"),
 ("winery", "Winery", "bottle", "F", 66, 0.125, {"grapes": 4, "barrel": 1}, "wine", "wine", "#b0486a"),
 ("clockmaker", "Clockmaker", "clock", "S", 70, 0.125, {"silver": 2, "tools": 2}, "clock", "clocks", "#8fd0c0"),
 ("sculptor", "Sculptor", "bust", "M", 73, 0.125, {"marble": 2, "tools": 2}, "bust", "marble busts", "#f0eaf5"),
 ("tailor", "Royal Tailor", "robe", "F", 74, 0.125, {"cloth": 4, "gold": 1}, "robe", "robes", "#d87ab8"),
 ("crown_maker", "Crown Maker", "crown", "S", 77, 0.125, {"gold": 2, "gem": 2}, "crown", "crowns", "#ffd866"),
 ("galleon", "Galleons", "galleon", "W", 80, 0.0625, {"boat": 2, "armour": 1}, "galleon", "galleons", "#4f86c8"),
 ("banquet", "Royal Banquet", "banquet", "F", 85, 0.0625, {"feast": 2, "wine": 2}, "banquet", "banquets", "#f08a9a"),
 ("monument", "Monuments", "monument", "M", 91, 0.0625, {"bust": 2, "gold": 2}, "monument", "monuments", "#f5d9a0"),
 ("organ", "Organ Builder", "organ", "W", 92, 0.0625, {"lute": 2, "star": 1}, "organ", "organs", "#d8b878"),
 ("pond", "Fishing Pond", "fish", "H", 1, 1, {}, "fish", "fish", "#7db4dc"),
 ("crab_pots", "Crab Pots", "crab", "H", 13, 1, {}, "crab", "crabs", "#e08064"),
 ("oyster_bed", "Oyster Bed", "shell", "H", 28, 1, {}, "oyster", "oysters", "#b8b4c8"),
 ("squid_boats", "Squid Boats", "squid", "H", 46, 1, {}, "ink", "ink", "#7c82d0"),
 ("coral_reef", "Coral Reef", "coral", "H", 65, 0.5, {}, "coral", "coral", "#f08c90"),
 ("smokehouse", "Smokehouse", "smoke", "H", 5, 0.5, {"fish": 2, "charcoal": 1}, "smoked", "smoked fish", "#d8a468"),
 ("pie_shop", "Pie Shop", "pie", "H", 9, 0.5, {"fish": 2, "flour": 1}, "pie", "fish pies", "#e6c07a"),
 ("chowder", "Chowder House", "soup", "H", 18, 0.25, {"crab": 3, "pot": 1}, "chowder", "chowder", "#f0d8a8"),
 ("saltery", "Salted Fish", "brewhouse", "H", 24, 0.25, {"fish": 6, "salt": 1}, "salted", "salted fish", "#a8ccd8"),
 ("pearl_diver", "Pearl Diver", "pearl", "H", 35, 0.25, {"oyster": 4}, "pearl", "pearls", "#eee6f0"),
 ("mapmaker", "Sea Charts", "map", "H", 49, 0.25, {"paper": 3, "ink": 2}, "chart", "sea charts", "#d8c890"),
 ("necklaces", "Necklaces", "necklace", "H", 55, 0.125, {"pearl": 3, "silver": 1}, "necklace", "necklaces", "#d8c0f0"),
 ("coral_carver", "Coral Carver", "carving", "H", 72, 0.125, {"coral": 3, "tools": 2}, "carving", "coral carvings", "#f4a8a0"),
 ("sea_banquet", "Sea Banquet", "platter", "H", 81, 0.0625, {"crab": 8, "chowder": 4, "wine": 1}, "seafeast", "sea banquets", "#f0a070"),
 ("sea_shrine", "Sea Shrine", "shrine", "H", 92, 0.0625, {"carving": 2, "necklace": 1}, "shrine", "sea shrines", "#90d8e0"),
 ("starblade", "Starblades", "starblade", "S", 94, 0.0625, {"star": 1, "sword": 2}, "starblade", "starblades", "#c9bdff"),
]
# id, name, icon, level, goods a second, times the price
SHOPS = [("market", "Market", "uplink", 1, 1, 1.0), ("pedlar", "Pedlar", "cart", 15, 1, 1.25), ("merchant", "Merchant", "coffer", 30, 1, 1.6),
 ("harbour", "Harbour", "anchor", 46, 1, 2.0), ("palace", "Royal Court", "guildhall", 62, 1, 2.5), ("emperor", "Emperor", "throne", 80, 1, 3.5)]


# What a card is built and upgraded with: one thing to build from, and one that goes with its
# trade. The latest of each that the Town Hall opened before the card itself.
WALLS = ["planks", "stone", "marble"]
TRADE = {"M": ["copper", "iron", "tools", "steel", "silver", "gold", "clock", "star"],
 "S": ["copper", "iron", "tools", "steel", "silver", "gold", "clock", "star"],
 "W": ["copper", "iron", "cloth", "leather", "bow", "chair", "wagon", "gold", "ring", "lute", "crown", "star"],
 "F": ["copper", "pot", "cloth", "leather", "barrel", "chair", "salve", "wine", "robe", "banquet"],
 "H": ["copper", "pot", "cloth", "barrel", "pearl", "chart", "boat", "carving", "galleon"],
 "T": ["copper", "pot", "paper", "barrel", "statue", "wagon", "ring", "crown"]}


def band(lv): return 1 if lv == 1 else 2 + (lv - 2) // 4


def num(v, up=False):
    if v < 10: return float(round(v))
    e = 10 ** (math.floor(math.log10(v)) - 1)
    return float(round(v / e) * e)


def buy(lv):   # how many seconds of its own work a card costs
    return 15 if lv == 1 else min(15 * 1.4 ** (lv - 1), 9000)


price, cards, order = {}, [], []
bands = sorted({band(c[4]) for c in CARDS} | {band(c[3]) for c in SHOPS})
hall = lambda lv: bands.index(band(lv)) + 1   # the Town Hall level that opens it
made_at = {c[7]: hall(c[4]) for c in CARDS}


def mats(sk, lv):
    can = lambda g: made_at[g] < hall(lv) or hall(lv) == 1 == made_at[g]
    return "[%s]" % ", ".join('"%s"' % [g for g in chain if can(g)][-1] for chain in (WALLS, TRADE[sk]))


for c in CARDS:
    id_, name, icon, sk, lv, rate, take, out, label, col = c
    assert all(g in price for g in take), (id_, take)
    need = sum(price[g] * q for g, q in take.items())
    price[out] = max(num(G ** (lv - 1) / rate), num(need * 1.5) if take else 1.0)
    cost = num(price[out] * rate * buy(lv)) if lv > 1 else {"copper_mine": 15, "forest": 30, "farm": 30, "pond": 30, "carpenter": 60, "mill": 60, "smelter": 40}[id_]
    order.append('\t"%s": ["%s", %s, "%s"],' % (out, label, price[out], col))
    cards.append((list("MWSFHT").index(sk), lv, '\t"%s": {"name": "%s", "icon": "%s", "skill": "%s", "lv": %d, "hall": %d, "cost": %s, "mats": %s, "rate": %s, "in": {%s}, "out": "%s"},'
        % (id_, name, icon, SKILL[sk], lv, hall(lv), float(cost), mats(sk, lv), float(rate), ", ".join('"%s": %d' % i for i in take.items()), out)))
for id_, name, icon, lv, rate, pay in SHOPS:
    worth = num(10 * G ** (lv - 1))
    cards.append((5, lv, '\t"%s": {"name": "%s", "icon": "%s", "skill": "uploading", "lv": %d, "hall": %d, "cost": %s, "mats": %s, "rate": %s, "in": {}, "out": "", "pay": %s, "worth": %s},'
        % (id_, name, icon, lv, hall(lv), 60.0 if lv == 1 else num(worth / 4 * buy(lv)), mats("T", lv), float(rate), pay, worth)))
cards.append((5, 0, '\t"store": {"name": "Import", "icon": "brewhouse", "skill": "uploading", "lv": 1, "hall": 1, "cost": 50.0, "mats": ["planks", "copper"], "rate": 1.0, "in": {}, "out": ""},'))
cards.append((5, 0, '\t"export": {"name": "Export", "icon": "cart", "skill": "uploading", "lv": 1, "hall": 1, "cost": 50.0, "mats": [], "rate": 1.0, "in": {}, "out": ""},'))
cards.append((6, 0, '\t"hall": {"name": "Town Hall", "icon": "guildhall", "skill": "uploading", "lv": 1, "hall": 99, "cost": 0.0, "mats": [], "rate": 1.0, "in": {}, "out": ""},'))
cards.sort(key=lambda c: c[:2])
p = "scripts/data.gd"
s = open(p, encoding="utf8").read()
s = re.sub(r"(const ITEMS := \{\n).*?(\n\})", lambda m: m[1] + "\n".join(order) + m[2], s, count=1, flags=re.S)
s = re.sub(r"(const CARDS := \{\n).*?(\n\})", lambda m: m[1] + "\n".join(c[2] for c in cards) + m[2], s, count=1, flags=re.S)
open(p, "w", encoding="utf8", newline="\n").write(s)
icons = open("scripts/icons.gd", encoding="utf8").read()
print(len(cards), "cards. No icon for:", sorted({c[2] for c in CARDS + SHOPS if '"%s": [' % c[2] not in icons}))
