extends RefCounted
## A board a few days in, for trying things out. Never touches the player's own save.
const Lab = preload("res://scripts/lab.gd")
const WIRES := [["copper_mine", "smelter"], ["smelter", "market"], ["forest", "kiln"], ["forest", "carpenter"], ["farm", "mill"],
	["iron_mine", "iron_smelter"], ["kiln", "iron_smelter"], ["kiln", "bakery"], ["mill", "bakery"], ["bakery", "market"],
	["iron_smelter", "smithy"], ["carpenter", "smithy"], ["smithy", "merchant"], ["quarry", "mason"], ["smithy", "mason"],
	["mason", "merchant"], ["carpenter", "cooper"], ["iron_smelter", "cooper"], ["cooper", "brewery"], ["farm", "brewery"], ["brewery", "merchant"],
	["pond", "smokehouse"], ["kiln", "smokehouse"], ["smokehouse", "market"],
	["smelter", "store"], ["carpenter", "store"], ["quarry", "store"], ["iron_smelter", "store"], ["bakery", "store"], ["smithy", "store"], ["smithy", "hall"], ["pasture", "hall"], ["farm", "pasture"]]


static func board() -> Lab:
	var lab := Lab.new()
	lab.guide = -1
	lab.hall = 6
	var made := {}
	for w in WIRES:
		for k in w:
			if not made.has(k):
				made[k] = lab.add(k, Vector2.ZERO)
				made[k].tier = 4 if Lab.CARDS[k]["in"].is_empty() and not Lab.is_shop(k) else 3
		lab.link(made[w[0]], made[w[1]])
	lab.credits = 2.0e6
	lab.hall_work = 9000.0
	made.store.tier = 5
	var more: Dictionary = lab.add("store", Vector2.ZERO)   # a second one adds room to the same pile
	more.tier = 2
	lab.link(made.mason, more)
	lab.link(lab.add("export", Vector2.ZERO), made.market)   # sells what doesn't fit
	lab.stock = {"planks": 2400.0, "copper": 1900.0, "stone": 2100.0, "iron": 640.0, "bread": 380.0, "tools": 150.0}
	for r in ["nail", "acorn", "prism"]:
		lab.relics[r] = true
	for k in ["smithy", "brewery", "iron_mine"]:   # a few are being upgraded
		made[k].left = lab.time_to_build(made[k].tier) * 0.6
	lab.tidy()
	lab.solve()
	return lab


## The start of the mixed bags sample: a small town, with a net and a Deep Mine to find uses for.
static func bags() -> Lab:
	var lab := Lab.new()
	lab.guide = -1
	lab.hall = 5
	var at := func(kind: String, x: int, y: int, size: int) -> Dictionary:
		var n := lab.add(kind, Vector2(x * 150, y * 270))
		n.tier = size
		return n
	var forest: Dictionary = at.call("forest", 0, 0, 5)
	var ore: Dictionary = at.call("copper_mine", 1, 0, 5)
	var net: Dictionary = at.call("net", 3, 0, 2)
	var deep: Dictionary = at.call("deep_mine", 5, 0, 2)
	var saw: Dictionary = at.call("carpenter", 0, 1, 4)
	var forge: Dictionary = at.call("smelter", 1, 1, 4)
	var kiln: Dictionary = at.call("kiln", 2, 1, 3)
	var fish: Dictionary = at.call("sorter", 3, 1, 1)
	var rocks: Dictionary = at.call("sorter", 5, 1, 1)
	var smoke: Dictionary = at.call("smokehouse", 3, 2, 3)
	var store: Dictionary = at.call("store", 0, 2, 5)
	var hall_: Dictionary = at.call("hall", 1, 2, 1)
	var market: Dictionary = at.call("market", 3, 3, 4)
	for w in [[forest, saw], [forest, kiln], [ore, forge], [saw, store], [forge, store], [net, fish], [fish, smoke], [kiln, smoke], [smoke, market], [deep, rocks], [rocks, store]]:
		lab.link(w[0], w[1])
	lab.credits = 300000.0
	lab.stock = {"planks": 1500.0, "copper": 1500.0, "pot": 700.0, "iron": 600.0}
	lab.solve()
	return lab
