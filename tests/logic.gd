extends SceneTree
## Rules and saves, without a screen.
const Lab = preload("res://scripts/lab.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func near(a: float, b: float) -> bool:
	return absf(a - b) <= 0.01 * maxf(absf(b), 0.01)


func _init() -> void:
	var lab := Lab.new()
	lab.start()
	var m: Dictionary = lab.nodes[0]
	var s: Dictionary = lab.nodes[1]
	var k: Dictionary = lab.nodes[2]
	lab.solve()
	check(lab.rate == 0.0 and lab.state(m).contains("nowhere to go"), "nothing runs unwired")
	check(lab.cant_link(m, s) == "" and lab.cant_link(s, m) != "" and lab.cant_link(k, s) != "" and lab.cant_link(m, m) != "", "only wires that make sense")
	lab.link(m, s)
	check(lab.cant_link(m, s) != "", "no double wires")
	lab.link(s, k)
	lab.solve()
	check(near(lab.rate, 1.5) and near(lab.run[m.id], 1.0) and near(lab.run[s.id], 0.5), "mine, smelter, market")
	# the market sells the dearest first, and there is room left for some ore
	lab.link(m, k)
	lab.solve()
	check(near(lab.run[k.id], 0.75) or lab.run[k.id] <= 1.0, "market holds")
	# two inputs, one of them shared
	var b := Lab.new()
	var iron: Dictionary = b.add("iron_mine", Vector2.ZERO)
	var wood: Dictionary = b.add("forest", Vector2.ZERO)
	var kiln: Dictionary = b.add("kiln", Vector2.ZERO)
	var car: Dictionary = b.add("carpenter", Vector2.ZERO)
	var smelt: Dictionary = b.add("iron_smelter", Vector2.ZERO)
	var smith: Dictionary = b.add("smithy", Vector2.ZERO)
	var shop: Dictionary = b.add("market", Vector2.ZERO)
	for p in [[iron, smelt], [wood, kiln], [wood, car], [kiln, smelt], [smelt, smith], [car, smith], [smith, shop]]:
		check(b.link(p[0], p[1]) != null, "%s to %s" % [p[0].kind, p[1].kind])
	b.solve()
	# 1 log a second. A tool takes 1 charcoal (2 logs) and 2 planks (4 logs): 1/6 a second
	print("INFO tools ", b.run[smith.id], " iron ", b.run[smelt.id], " kiln ", b.run[kiln.id], " wood ", b.run[wood.id], " | ", b.state(smith), " | ", b.state(iron))
	check(b.run[smith.id] > 0.16 and b.run[smith.id] < 0.168, "shared logs split to suit the smithy")
	check(near(b.run[smelt.id], b.run[smith.id]) and near(b.run[iron.id], b.run[smith.id]), "nobody makes more than is taken")
	check(b.state(wood).contains("full speed") and b.state(iron).contains("doesn't need more") and b.state(smith).contains("upgrade the Forest"), "says what is holding it back")
	check(not b.flags.has(wood.id) and b.flags[iron.id][0] == "out" and b.flags[smelt.id][2] == "charcoal" and b.flags[kiln.id][2] == "logs", "labels follow the shortage back to the forest: %s" % [b.flags])
	check(b.flags[smith.id][0] == "in", "a starved card says so: %s" % [b.flags[smith.id]])
	wood.tier = 2
	b.solve()
	check(near(b.run[smith.id], 0.25), "a bigger forest fills the smithy")
	var two: Dictionary = b.add("forest", Vector2.ZERO)
	wood.tier = 1
	b.link(two, car)
	b.solve()
	check(b.run[smith.id] > 0.24, "two forests feed one carpenter: %.3f" % b.run[smith.id])
	# wires bring just what their cards use, even on a hopeless tangle
	for seed_ in 30:
		var g := Lab.new()
		g.rng.seed = seed_
		for id in Lab.CARDS:
			for i in g.rng.randi_range(1, 2):
				g.add(id, Vector2.ZERO).tier = g.rng.randi_range(1, 4)
		for x in g.nodes:
			for y in g.nodes:
				if g.rng.randf() < 0.6:
					g.link(x, y)
		g.solve()
		for n in g.nodes:
			var out := 0.0
			for l in g.links:
				if l.a == n.id:
					out += g.carry[l.id]
			if not Lab.is_shop(n.kind) and (out > g.run[n.id] * 1.001 + 1e-6 or out > g.full[n.id] * 1.001):
				check(false, "seed %d %s sends more than it makes" % [seed_, n.kind])
			for i in Lab.CARDS[n.kind]["in"]:
				var in_ := 0.0
				for l in g.links:
					if l.b == n.id and Lab.CARDS[g.node_by_id(l.a).kind].out == i:
						in_ += g.carry[l.id]
				var use: float = g.run[n.id] * Lab.CARDS[n.kind]["in"][i]
				if absf(in_ - use) > 0.001 * maxf(use, 0.05):
					check(false, "seed %d %s takes %.3f %s but uses %.3f" % [seed_, n.kind, in_, i, use])
	var f2 := Lab.new()
	var farm: Dictionary = f2.add("farm", Vector2.ZERO)
	var mill: Dictionary = f2.add("mill", Vector2.ZERO)
	var sh: Dictionary = f2.add("market", Vector2.ZERO)
	f2.link(farm, mill)
	f2.link(mill, sh)
	f2.solve()
	check(f2.flags[mill.id][2] == "wheat" and near(f2.flags[mill.id][3] * 2, f2.flags[mill.id][4]) and not f2.flags.has(farm.id), "one farm is not enough for a mill")
	f2.link(f2.add("farm", Vector2.ZERO), mill)
	f2.solve()
	check(not f2.flags.has(mill.id) and near(f2.run[mill.id], 1.0), "two farms keep it busy")
	# the smokehouse from the screenshot: two ponds on one input both count
	var sm := Lab.new()
	var bits := {}
	for x in [["forest", 9], ["kiln", 8], ["smokehouse", 6], ["market", 9]]:
		bits[x[0]] = sm.add(x[0], Vector2.ZERO)
		bits[x[0]].tier = x[1]
	for x in [["forest", "kiln"], ["kiln", "smokehouse"], ["smokehouse", "market"]]:
		sm.link(bits[x[0]], bits[x[1]])
	var ponds := []
	for i in 2:
		ponds.append(sm.add("pond", Vector2.ZERO))
		ponds[i].tier = 3
		sm.link(ponds[i], bits.smokehouse)
	sm.solve()
	var fl: Array = sm.flags[bits.smokehouse.id]
	check(fl[2] == "fish" and near(fl[3], sm.run[ponds[0].id] + sm.run[ponds[1].id]) and near(fl[3], sm.full[ponds[0].id] * 2) and fl[4] > fl[3], "two ponds add up: gets %.0f of %.0f" % [fl[3] * 60, fl[4] * 60])
	# one Forge for every ore
	var fo := Lab.new()
	fo.credits = 1.0e6
	fo.xp.forging = Lab.xp_for(12)
	fo._relevel("forging")
	var forge = fo.buy("smelter", Vector2.ZERO)
	check(fo.cost("smelter") == 80.0 and fo.cost("iron_smelter") == 80.0, "every Forge is the same card to buy")
	var cu: Dictionary = fo.add("copper_mine", Vector2.ZERO)
	var fe: Dictionary = fo.add("iron_mine", Vector2.ZERO)
	var ag: Dictionary = fo.add("silver_mine", Vector2.ZERO)
	var co: Dictionary = fo.add("kiln", Vector2.ZERO)
	var ma: Dictionary = fo.add("market", Vector2.ZERO)
	check(fo.cant_link(co, forge).contains("ore"), "charcoal waits for an ore")
	fo.link(cu, forge)
	fo.link(forge, ma)
	check(fo.cant_link(fe, forge).contains("another Forge"), "one ore at a time")
	fo.unlink(fo.links[0].id)
	check(fo.cant_link(ag, forge).contains("level 38"), "silver has to be learnt first")
	var spent: float = forge.paid
	check(fo.link(fe, forge) != null and forge.kind == "iron_smelter" and fo.links.size() == 2 and fo.worth(forge) == spent, "linking iron makes it smelt iron, for the same resale price")
	check(fo.link(co, forge) != null, "and then it takes charcoal")
	fo.unlink(fo.links.filter(func(l): return l.a == fe.id)[0].id)
	fo.link(cu, forge)
	check(forge.kind == "smelter" and not fo.links.any(func(l): return l.a == co.id), "back to copper, and the charcoal link comes off")
	# money
	lab.credits = 1000.0
	var early = lab.buy("iron_mine", Vector2.ZERO)
	check(early == null, "locked cards can't be bought")
	var f = lab.buy("forest", Vector2(500, 0))
	check(f != null and lab.credits == 970.0 and lab.cost("forest") == 60.0, "buying, and the next one costs more")
	var price := lab.up_cost(f)
	check(lab.upgrade(f) and lab.credits == 970.0 - price and not lab.upgrade(f), "an upgrade is paid for and takes time")
	lab.sell(f)
	check(lab.credits == 1000.0, "an unused card gives everything back")
	var slow: Dictionary = lab.nodes[0]
	slow.tier = 6
	lab.credits += 1.0e6
	check(lab.upgrade(slow), "a bigger one")
	var mid := Lab.new()
	mid.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict())))
	check(mid.nodes[0].left == Lab.build_time(6), "a half-built upgrade is saved")
	check(mid.away(Lab.build_time(6) + 5.0).built == 1 and mid.nodes[0].tier == 7, "and finishes while away")
	lab.step(10.0)
	var c := lab.credits
	var w := lab.worth(s)
	lab.sell(s)
	check(w == 20.0 and lab.credits == c + 20.0 and lab.links.size() == 1, "a used one gives half, and its wires go")
	# levels
	check(Lab.xp_for(2) < 100.0 and Lab.xp_for(99) == Lab.XP_99, "xp table: %d, %d" % [Lab.xp_for(2), Lab.xp_for(99)])
	var e := Lab.new()
	e._learn("mining", Lab.xp_for(20))
	check(e.level("mining") == 20 and e.events[0].new == ["Clay Pit", "Iron Mine", "Quarry"], "levels open cards")
	# saves
	b.relics["egg"] = true
	b.credits = 55.0
	var r := Lab.new()
	r.from_dict(JSON.parse_string(JSON.stringify(b.to_dict())))
	b.dirty = true
	b.solve()
	r.solve()
	print("INFO ", r.nodes.size(), b.nodes.size(), r.links.size(), b.links.size(), " ", r.rate, " ", b.rate)
	check(r.nodes.size() == b.nodes.size() and r.links.size() == b.links.size() and r.credits == 55.0 and absf(r.rate / b.rate - 1.0) < 0.02 and r.relics.has("egg"), "save and load")
	var bare: Dictionary = JSON.parse_string(JSON.stringify(b.to_dict()))
	bare.xp.erase("fishing")
	var before := Lab.new()
	before.from_dict(bare)
	check(before.nodes.all(func(x): return x.paid > 0.0) and before.level("fishing") == 1 and before.open("pond") and before.nodes.size() == b.nodes.size(), "a 2.0 save gets Fishing at level 1")
	check(Lab.copy_cost("forest", 3) == 240.0 and Lab.copy_cost("forest", 4) == 960.0, "the first copies are cheap")
	var got := r.away(7200.0)
	check(got.credits > 0.0 and near(got.credits, r.credits - 55.0), "time away pays")
	r.tidy()
	var clash := 0
	for x in r.nodes:
		for y in r.nodes:
			if x.id < y.id and Rect2(x.pos, Lab.SIZE).intersects(Rect2(y.pos, Lab.SIZE)):
				clash += 1
	for l in r.links:
		if r.node_by_id(l.a).pos.y >= r.node_by_id(l.b).pos.y:
			clash += 1
	check(clash == 0, "tidying leaves no overlaps and runs downhill")
	print("DONE fails=", fails)
	quit(fails)
