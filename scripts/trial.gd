extends RefCounted
## A works about two weeks in, for trying things out. Never touches the player's own save.
const Lab = preload("res://scripts/lab.gd")


## What stands where, in cells 320 by 200: [column, row, building, what it makes, size].
const PLAN := [
	[0, 0, "vein", "copper_ore", 3], [1, 0, "coppice", "logs", 3], [2, 0, "carpenter", "planks", 3], [3, 0, "field", "wheat", 4],
	[0, 1, "forge", "copper", 3], [1, 1, "cottage", "small", 2], [2, 1, "uplink", "", 3], [3, 1, "mill", "flour", 3],
	[0, 2, "quarry", "stone", 3], [1, 2, "brewhouse", "ale", 3], [2, 2, "tavern", "", 2], [3, 2, "bakery", "bread", 3],
	[0, 3, "vein", "iron_ore", 3], [1, 3, "smithy", "tools", 3], [2, 3, "cottage", "town", 3], [3, 3, "loom", "cloth", 3],
	[0, 4, "forge", "iron", 3], [1, 4, "vein", "coal", 3], [2, 4, "scribe", "parchment", 2], [3, 4, "field", "flax", 3],
]
const LINES := [[0, 4], [4, 6], [1, 2], [2, 6], [3, 7], [7, 11], [11, 10], [3, 9], [9, 10], [12, 16], [17, 16], [16, 13], [2, 13], [13, 6], [19, 15], [15, 6], [1, 18]]


static func works() -> Lab:
	var lab := Lab.new()
	lab.guide = -1
	for k in lab.xp:
		lab.xp[k] = Lab.xp_for(24) * 1.1
		lab._relevel(k)
	lab.refresh_fx()
	for p in PLAN:
		var n := lab.add_node(p[2], Vector2(p[0] * 320, p[1] * 200 + [0, 80, 40, 120][p[0]]))
		n.tier = p[4]
		if p[3] != "":
			n.recipe = p[3]
	for l in LINES:
		lab._join(lab.nodes[l[0]], lab.nodes[l[1]])
	lab.credits = 4.0e4
	for r in ["antenna", "ember"]:
		lab.relics[r] = true
	lab.coffers.coffer1 = 3.0
	lab.coffers.coffer2 = 1.0
	lab.orders.clear()
	lab.fill_orders()
	lab.orders[0].got = lab.orders[0].need
	lab.solve()
	return lab
