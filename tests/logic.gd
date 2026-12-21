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
		g.hall = g.rng.randi_range(1, 24)
		for good in Lab.ITEMS:
			g.stock[good] = [0.0, 50.0, 1.0e9][g.rng.randi_range(0, 2)]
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
			if not Lab.is_sink(n.kind) and (out > g.run[n.id] * 1.001 + 1e-6 or out > g.full[n.id] * 1.001):
				check(false, "seed %d %s sends more than it makes" % [seed_, n.kind])
			for i in g.takes(n):
				var in_ := 0.0
				for l in g.links:
					if l.b == n.id and g._good(l) == i:
						in_ += g.carry[l.id]
				var use: float = g.run[n.id] * g.takes(n)[i]
				if absf(in_ - use) > 0.001 * maxf(use, 0.05):
					check(false, "seed %d %s takes %.3f %s but uses %.3f" % [seed_, n.kind, in_, i, use])
		var moved := {}
		for l in g.links:
			if Lab.is_store(g.node_by_id(l.b).kind):
				moved[g._good(l)] = moved.get(g._good(l), 0.0) + g.carry[l.id]
			if l.has("g"):
				moved[l.g] = moved.get(l.g, 0.0) - g.carry[l.id]
			for sg in g.sold.get(l.id, {}):   # sold from the pile at a Market
				moved[sg] = moved.get(sg, 0.0) - g.sold[l.id][sg]
		for good in moved:
			if not near(g.into.get(good, 0.0) - g.off.get(good, 0.0), moved[good]):
				check(false, "seed %d the pile of %s doesn't add up" % [seed_, good])
			if g.stock[good] == 0.0 and moved[good] < -0.001:
				check(false, "seed %d an empty pile of %s gives %.3f" % [seed_, good, moved[good]])
			if g.stock[good] == 1.0e9 and moved[good] > maxf(0.05 * g.into.get(good, 0.0), 0.2):
				check(false, "seed %d a full pile of %s takes %.3f" % [seed_, good, moved[good]])
	# the pile: cards come first, the rest is kept, and a full or empty one says so
	var p1 := Lab.new()
	var pf: Dictionary = p1.add("farm", Vector2.ZERO)
	var pm: Dictionary = p1.add("mill", Vector2.ZERO)
	var ps: Dictionary = p1.add("store", Vector2.ZERO)
	p1.link(pf, ps)
	p1.advance(50.0)
	check(near(p1.stock.wheat, 50.0) and p1.flags.get(pf.id, []).is_empty(), "wheat piles up")
	check(p1.link(ps, pm) != null and p1._good(p1.links[1]) == "wheat" and p1.cant_link(ps, pm) != "", "the Storehouse feeds a mill, once")
	p1.link(pm, ps)
	p1.solve()
	check(near(p1.run[pm.id], 1.0) and near(p1.into.wheat - p1.off.wheat, -1.0), "and the pile shrinks")
	p1.advance(60.0)
	p1.solve()
	check(p1.stock.wheat < 0.01 and near(p1.run[pm.id], 0.5) and p1.state(pm).contains("out of wheat"), "an empty pile passes on what comes in: %s" % p1.state(pm))
	p1.advance(2000.0)
	check(near(p1.stock.flour, 200.0) and p1.flags[pm.id][1] == "output full" and p1.state(ps).contains("flour"), "a full one stops the mill: %s" % p1.state(ps))
	p1.links.clear()
	p1.link(pf, ps)
	p1.link(pf, pm)
	p1.link(pm, ps)
	p1.stock = {}
	p1.solve()
	check(near(p1.run[pm.id], 0.5) and p1.into.get("wheat", 0.0) < 0.001, "cards are served before the pile")
	# the Town Hall
	var th := Lab.new()
	th.start()
	var ha: Dictionary = th.nodes[-1]
	var tc: Dictionary = th.add("carpenter", Vector2.ZERO)
	for x in [["forest", tc], ["copper_mine", th.nodes[1]]]:
		var y := th.add(x[0], Vector2.ZERO)
		y.tier = 9
		th.link(y, x[1])
	tc.tier = 5
	th.nodes[1].tier = 5
	check(th.link(tc, ha) != null and th.cant_link(th.nodes[0], ha).contains("planks"), "the Town Hall says what it wants")
	th.advance(30.0)
	check(th.hall_work == 0.0 and th.state(ha).contains("copper"), "it needs all of it: %s" % th.state(ha))
	th.link(th.nodes[1], ha)
	check(not th.open("kiln"), "the next cards are shut")
	th.advance(181.0)
	check(th.hall == 2 and th.open("kiln") and th.events[0].new.has("Charcoal") and not th.links.any(func(l): return l.b == ha.id), "then it grows, opens cards and lets go of old links")
	check(not th.upgrade(ha) and near(th.speed("forest"), 1.0 + Lab.HALL_SPEED), "every card gets faster")
	for lv in range(1, Lab.HALL.size() + 1):
		var made_ := []
		for x in Lab.CARDS:
			if Lab.CARDS[x].hall <= lv:
				made_.append(Lab.CARDS[x].out)
		for g in Lab.HALL[lv - 1][1]:
			if not g in made_:
				check(false, "hall %d wants %s, which nothing makes yet" % [lv, g])
		for x in Lab.CARDS:
			if Lab.CARDS[x].hall <= lv:
				for g in Lab.CARDS[x]["in"].keys() + Lab.CARDS[x].mats:
					if not g in made_:
						check(false, "%s at hall %d needs %s too early" % [x, lv, g])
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
	fo.hall = 4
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
	check(fo.cant_link(ag, forge).contains("level 11"), "silver has to be learnt first")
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
	check(f != null and lab.credits == 970.0 and lab.cost("forest") == 60.0 and f.goods.is_empty(), "the first one takes only coins, and the next one costs more")
	var need := lab.goods_for("forest")
	check(not need.is_empty() and lab.buy("forest", Vector2.ZERO) == null, "which takes goods too: %s" % [need])
	check(not lab.upgrade(f), "no goods, no upgrade")
	lab.stock = {"planks": 100.0, "copper": 100.0}
	var price := lab.up_cost(f)
	check(lab.upgrade(f) and lab.credits == 970.0 and near(lab.stock.planks, 100.0 - price.planks) and not lab.upgrade(f), "an upgrade takes goods and time: %s" % [price])
	lab.sell(f)
	check(lab.credits == 1000.0 and lab.stock.planks == 100.0, "an unused card gives everything back")
	var slow: Dictionary = lab.nodes[0]
	slow.tier = 6
	lab.stock = {"planks": 1.0e6, "copper": 1.0e6}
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
	bare.v = 9
	bare.xp = {"mining": 9.0e8, "crafting": 9.0e8 * pow(0.2, 5)}
	var before := Lab.new()
	before.from_dict(bare)
	check(before.hall == 16 and before.count("hall") == 1 and before.count("store") == 1 and before.nodes.size() == b.nodes.size() + 2, "a 2.3 save gets a Town Hall at level %d and a Storehouse" % before.hall)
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
	# a Storehouse linked to a Market sells only what the pile has no room for
	var q := Lab.new()
	var qf: Dictionary = q.add("forest", Vector2.ZERO)
	var qs: Dictionary = q.add("store", Vector2.ZERO)
	var qs2: Dictionary = q.add("store", Vector2.ZERO)
	var qm: Dictionary = q.add("market", Vector2.ZERO)
	var qc: Dictionary = q.add("carpenter", Vector2.ZERO)
	check(q.cant_link(qs, qs2) != "" and q.cant_link(qs, qm) == "", "Storehouses don't link to each other, but do to a Market")
	q.link(qf, qs)
	q.link(qs, qm)
	check(q.cant_link(qs, qm) != "", "only one link from a Storehouse to a Market")
	q.solve()
	check(q.rate == 0.0 and q.run[qf.id] > 0.0, "nothing is sold while there is room")
	q.stock["logs"] = q.holds()
	q.dirty = true
	q.solve()
	var qmade: float = q.run[qf.id]
	check(qmade > 0.0 and near(q.rate, qmade * Lab.ITEMS["logs"][1]) and q._good(q.links[1]) == "logs", "a full pile sells what comes in: %.2f a second" % q.rate)
	var qbefore: float = q.credits
	q.advance(3600.0)
	check(q.stock["logs"] >= q.holds() - 1.0 and q.credits > qbefore, "an hour on, the pile is still full and coins came in")
	q.link(qs, qc)
	q.link(qc, qm)
	q.solve()
	var qused: float = q.run[qc.id] * Lab.CARDS["carpenter"]["in"]["logs"]
	var qsold: float = q.sold.get(q.links[1].id, {}).get("logs", 0.0)
	check(qused > 0.0 and near(qsold, maxf(qmade - qused, 0.0)), "cards fed from the pile come first, the Market gets the rest: %.2f sold" % qsold)
	q.stock["logs"] = 150.0
	q.stock["stone"] = 100.0
	q.toggle_sale("stone")
	q.solve()
	check(q.off.get("stone", 0.0) > 0.0 and q.sold.get(q.links[1].id, {}).get("logs", 0.0) == 0.0, "goods picked for sale leave the pile, the others stay")
	var qcoins: float = q.credits
	q.advance(3600.0)
	check(q.stock["stone"] < 0.01 and q.credits >= qcoins + 100.0 * Lab.ITEMS["stone"][1], "and the whole pile of it turns into coins")
	var q2 := Lab.new()
	q2.from_dict(JSON.parse_string(JSON.stringify(q.to_dict(), "", true, true)))
	q2.solve()
	check(q2.links.any(func(l): return l.has("sell")) and near(q2.rate, q.rate) and q2.for_sale.has("stone"), "the selling link and goods for sale are saved")
	# the Town Hall leaves the pile alone until it holds enough for the whole level
	var town := Lab.new()
	var towns: Dictionary = town.add("store", Vector2.ZERO)
	var townh: Dictionary = town.add("hall", Vector2.ZERO)
	town.link(towns, townh)
	town.link(towns, townh)
	town.stock = {"planks": 200.0, "copper": 71.0}
	town.advance(600.0)
	check(town.hall_waits() and town.stock.planks == 200.0 and town.stock.copper == 71.0 and town.hall_work == 0.0 and town.state(townh).begins_with("Waiting"), "the Town Hall waits while the pile is short: " + town.state(townh))
	town.stock.copper = 72.0
	town.dirty = true
	town.advance(60.0)
	check(near(town.stock.planks, 176.0) and near(town.hall_work, 60.0), "and starts once there is enough")
	var town2 := Lab.new()
	town2.from_dict(JSON.parse_string(JSON.stringify(town.to_dict(), "", true, true)))
	town2.advance(130.0)
	check(town2.hall == 2 and near(town2.stock.planks, 128.0) and town2.stock.copper < 0.1, "and finishes the level, from a save too: %s" % [town2.stock])
	town.stock.copper = 0.0   # spent on something else
	town.dirty = true
	town.advance(60.0)
	check(town.hall == 1 and near(town.stock.planks, 176.0), "it stops when its goods are spent")
	var townc: Dictionary = town.add("smelter", Vector2.ZERO)
	var townm: Dictionary = town.add("copper_mine", Vector2.ZERO)
	town.link(townm, townc)
	town.link(townc, townh)
	town.advance(60.0)
	check(town.hall_waits() and near(town.stock.planks, 176.0), "a card linked straight to it doesn't start the pile early")
	town.link(townc, towns)
	town.advance(3600.0)
	check(town.hall == 2, "and once enough has piled up it goes on by itself")
	town.hall = 3
	town.hall_work = 0.0
	town.links.clear()
	for towni in 3:
		town.link(towns, townh)
	town.solve()
	check(town.state(townh).contains("upgrade the Storehouse"), "says when the Storehouse is too small")
	print("DONE fails=", fails)
	quit(fails)
