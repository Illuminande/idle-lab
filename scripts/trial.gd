extends RefCounted
## A works about two weeks in, for trying things out. Never touches the player's own save.
const Lab = preload("res://scripts/lab.gd")


static func works() -> Lab:
	var lab := Lab.new()
	for k in lab.xp:
		lab.xp[k] = Lab.xp_for(52) * 1.1
		lab._relevel(k)
	for s in Lab.SKILLS:
		for i in [0, 1, 2, 4]:
			lab.lore[s + str(i)] = true
	lab.refresh_fx()
	lab.cells_bought = 12
	lab.credits = 1e14
	var y := 0.0
	for p in [["tools", 20.0, "uplink"], ["bread", 40.0, "tavern"], ["barrel", 12.0, "uplink"], ["book", 6.0, "library"], ["coffer1", 6.0 / 1440.0, "uplink"]]:
		lab.build_plan(p[0], p[1], Vector2(0, y), p[2])
		for n in lab.nodes:
			y = maxf(y, n.pos.y + 260)
	lab.credits = 6.4e6
	lab.insight = 2.1e5
	for r in ["antenna", "prism", "ember"]:
		lab.relics[r] = true
	lab.coffers.coffer1 = 3.0
	lab.coffers.coffer2 = 1.0
	lab.share_hands()
	lab.orders.clear()
	lab.fill_orders()
	lab.orders[0].got = lab.orders[0].need
	lab.solve()
	return lab
