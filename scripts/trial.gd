extends RefCounted
## A board a few days in, for trying things out. Never touches the player's own save.
const Lab = preload("res://scripts/lab.gd")
const WIRES := [["copper_mine", "smelter"], ["smelter", "market"], ["forest", "kiln"], ["forest", "carpenter"], ["farm", "mill"],
	["iron_mine", "iron_smelter"], ["kiln", "iron_smelter"], ["kiln", "bakery"], ["mill", "bakery"], ["bakery", "market"],
	["iron_smelter", "smithy"], ["carpenter", "smithy"], ["smithy", "merchant"], ["quarry", "mason"], ["smithy", "mason"],
	["mason", "merchant"], ["carpenter", "cooper"], ["iron_smelter", "cooper"], ["cooper", "brewery"], ["farm", "brewery"], ["brewery", "merchant"],
	["pond", "smokehouse"], ["kiln", "smokehouse"], ["smokehouse", "market"]]


static func board() -> Lab:
	var lab := Lab.new()
	lab.guide = -1
	for k in Lab.SKILLS:
		lab.xp[k] = Lab.xp_for(38)
		lab._relevel(k)
	var made := {}
	for w in WIRES:
		for k in w:
			if not made.has(k):
				made[k] = lab.add(k, Vector2.ZERO)
				made[k].tier = 4 if Lab.CARDS[k]["in"].is_empty() and not Lab.is_shop(k) else 3
		lab.link(made[w[0]], made[w[1]])
	lab.credits = 2.0e6
	for r in ["nail", "acorn", "prism"]:
		lab.relics[r] = true
	for k in ["smithy", "brewery", "iron_mine"]:   # a few are being upgraded
		made[k].left = Lab.build_time(made[k].tier) * 0.6
	lab.tidy()
	lab.solve()
	return lab
