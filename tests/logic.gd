extends SceneTree
## Rules and saves, without a screen.
const Lab = preload("res://scripts/lab.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func near(a: float, b: float) -> bool:
	return absf(a - b) <= 0.01 * maxf(absf(b), 0.01)


## The board games began with before the Mine brought up mixed ore.
func _plain(lab: Lab) -> void:
	lab.credits = 40.0
	for k in ["copper_mine", "smelter", "market", "store", "hall"]:
		lab.add(k, Vector2(lab.nodes.size() * 300, 3000))


## With two numbers it only runs those tangled boards, so that they can go side by side. All of them: 0 30.
func _init() -> void:
	var part := OS.get_cmdline_user_args()
	if part.size() == 2:
		_tangle(int(part[0]), int(part[1]))
		print("DONE fails=", fails)
		quit(fails)
		return
	var lab := Lab.new()
	_plain(lab)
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
	check(b.state(wood).contains("full speed") and b.state(iron).contains("doesn't need more") and b.state(smith).contains("upgrade the Old Forest"), "says what is holding it back")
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
	# the pile: cards come first, the rest is kept, and a full or empty one says so
	var p1 := Lab.new()
	var pf: Dictionary = p1.add("farm", Vector2.ZERO)
	var pm: Dictionary = p1.add("mill", Vector2.ZERO)
	var ps: Dictionary = p1.add("store", Vector2.ZERO)
	p1.link(pf, ps)
	p1.advance(50.0)
	check(near(p1.stock.wheat, 50.0) and p1.flags.get(pf.id, []).is_empty(), "wheat piles up")
	check(p1.cant_link(ps, p1.add("store", Vector2(900, 0))) != "", "a Storehouse needs no link to another")
	check(p1.link(ps, pm) != null and p1.store_goods(p1.links[1]) == ["wheat"] and p1.cant_link(ps, pm) != "", "a Storehouse sends the mill what it needs, once")
	p1.sell(p1.nodes[-1])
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
	_plain(th)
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
				made_.append_array(Lab.BAGS.get(Lab.CARDS[x].out, {}).get("parts", {}).keys())
		for x in Lab.Data.LEFT:
			for g in Lab.Data.LEFT[x]:
				if lv >= Lab.Data.LATER[g] and not g in made_:
					made_.append(g)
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
	check(fo.cost("smelter") == 40.0 and fo.cost("iron_smelter") == 40.0, "every Forge is the same card to buy")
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
	var f = lab.buy("woods", Vector2(500, 0))
	check(f != null and lab.credits == 970.0 and lab.cost("woods") == 30.0 and f.goods.is_empty(), "the first one takes only coins, and the next one costs as many")
	var need := lab.goods_for("woods")
	check(not need.is_empty() and lab.buy("woods", Vector2.ZERO) == null, "which takes goods too: %s" % [need])
	check(not lab.upgrade(f), "no goods, no upgrade")
	lab.stock = {"planks": 100.0, "copper": 100.0}
	var price := lab.up_cost(f)
	check(lab.upgrade(f) and lab.credits == 970.0 and near(lab.stock.planks, 100.0 - price.planks) and not lab.upgrade(f), "an upgrade takes goods and time: %s" % [price])
	lab.sell(f)
	check(lab.credits == 1000.0 and lab.stock.planks == 100.0, "an unused card gives everything back")
	var slow: Dictionary = lab.nodes[0]
	slow.tier = 5
	lab.stock = {"planks": 1.0e6, "copper": 1.0e6}
	check(lab.upgrade(slow), "a bigger one")
	var mid := Lab.new()
	mid.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict())))
	check(mid.nodes[0].left == Lab.build_time(5), "a half-built upgrade is saved")
	check(mid.away(Lab.build_time(5) + 5.0).built == 1 and mid.nodes[0].tier == 6, "and finishes while away")
	lab.step(10.0)
	var c := lab.credits
	var w := lab.worth(s)
	lab.sell(s)
	check(w == 20.0 and lab.credits == c + 20.0 and lab.links.size() == 1, "a used one gives half, and its wires go")
	# saves
	b.relics["egg"] = true
	b._fx.clear()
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
	check(Lab.copy_cost("forest", 3) == 240.0 and Lab.copy_cost("forest", 4) == 960.0, "what copies cost before is still known")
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
	# a Storehouse sells: only what doesn't fit, down to half, or everything
	var q := Lab.new()
	var qf: Dictionary = q.add("forest", Vector2.ZERO)
	var qs: Dictionary = q.add("store", Vector2.ZERO)
	var qm: Dictionary = q.add("market", Vector2.ZERO)
	var qx := qs
	q.link(qf, qs)
	q.link(qx, qm)
	check(qx.good == "all" and qx.keep == 1.0, "a Storehouse linked to a Market sells what doesn't fit")
	q.solve()
	check(q.rate == 0.0 and q.run[qf.id] > 0.0, "so nothing while there is room")
	q.advance(3600.0)
	q.solve()
	check(near(q.rate, 1.0) and near(q.stock.logs, 200.0) and q._good(q.links[1]) == "logs", "a full pile sells what comes in: %.2f a second" % q.rate)
	q.set_good(qx, "logs")
	check(q.links.size() == 2 and q.links[1].g == "logs", "another good keeps the link")
	q.set_keep(qx, 0.5)
	qm.tier = 5
	q.dirty = true
	q.advance(10.0)
	check(q.stock.logs > 100.0 and q.stock.logs < 180.0, "keep half sells down: %.1f" % q.stock.logs)
	var began := Time.get_ticks_msec()
	q.rng.seed = 1   # a relic found on the way would change the price
	q.advance(86400.0)
	check(near(q.stock.logs, 100.0) and near(q.rate, 1.0), "to half, and stays there: %.2f, %.2f a second" % [q.stock.logs, q.rate])
	var qc: Dictionary = q.add("carpenter", Vector2.ZERO)
	q.link(qs, qc)
	q.link(qc, qs)
	q.advance(30.0)
	check(q.stock.logs < 95.0 and q.carry[q.links[1].id] == 0.0, "a card may still take the kept half: %.1f" % q.stock.logs)
	q.advance(86400.0)
	check(q.stock.logs < 0.01 or q.stock.planks > 199.0, "and use it up")
	q.advance(86400.0)
	check(near(q.stock.logs, 100.0), "then it fills to half again: %.1f" % q.stock.logs)
	print("INFO three days took %d ms" % (Time.get_ticks_msec() - began))
	q.set_keep(qx, 0.0)
	q.set_good(qx, "all")
	q.advance(3600.0)
	check(q.stock.logs < 0.01 and q.stock.planks < 0.01, "all goods, all of it: %s" % [q.stock])
	check(q.links.filter(func(l): return l.a == qx.id).size() == 2, "and the Carpenter keeps its link")
	q.set_good(qx, "planks")
	q.set_keep(qx, 0.5)
	var q2 := Lab.new()
	q2.from_dict(JSON.parse_string(JSON.stringify(q.to_dict(), "", true, true)))
	q2.solve()
	q.solve()
	check(q2.node_by_id(qx.id).good == "planks" and q2.node_by_id(qx.id).keep == 0.5 and q2.links.size() == q.links.size() and near(q2.rate, q.rate), "what it sends is saved")
	q.credits = 500.0
	check(q.cost("store") == 50.0 and q.goods_for("store").is_empty(), "every Storehouse costs 50 coins and nothing else")
	# the Town Hall leaves the pile alone until it holds enough for the whole level
	var town := Lab.new()
	var towns: Dictionary = town.add("store", Vector2.ZERO)
	var townh: Dictionary = town.add("hall", Vector2.ZERO)
	var townx := towns
	town.link(townx, townh)
	check(town.hall_goods(town.links[0]).size() == 2, "a Storehouse brings the Town Hall all it wants")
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
	check(town.hall_on and town.stock.planks < 176.0 and town.stock.copper == 0.0, "with copper coming straight in, only the planks are waited for")
	town.links = town.links.filter(func(l): return l.b != townh.id or l.a == townx.id)
	town.link(townc, towns)
	town.advance(3600.0)
	check(town.hall == 2 and town.links.any(func(l): return l.a == townx.id), "and once enough has piled up it goes on by itself, and stays linked")
	town.hall = 3
	town.hall_work = 0.0
	town.dirty = true
	town.solve()
	check(town.state(townh).contains("upgrade a Storehouse"), "says when there is too little room")
	towns.tier = 5
	# one link brings a Forge its ore and its coal
	var fx := Lab.new()
	fx.hall = 8
	var fs: Dictionary = fx.add("store", Vector2.ZERO)
	fs.tier = 9
	fx.stock = {"copper_ore": 10.0, "iron_ore": 900.0, "charcoal": 900.0}
	var ff: Dictionary = fx.add("smelter", Vector2(0, 300))
	fx.link(ff, fs)
	check(fx.link(fs, ff) != null and ff.kind == "iron_smelter" and fx.ore_of(ff) == "iron_ore", "a Storehouse brings the Forge the ore there is most of")
	fx.solve()
	check(fx.links.size() == 2 and near(fx.run[ff.id], fx.full[ff.id]) and fx.off.charcoal > 0.0, "and the coal over the same link: %s" % fx.state(ff))
	var fk: Dictionary = fx.add("kiln", Vector2(300, 0))
	fx.link(fk, ff)
	fx.solve()
	check(fx.store_goods(fx.links[1]) == ["iron_ore"], "what another card brings it leaves to that one")
	var fy := Lab.new()
	fy.from_dict(JSON.parse_string(JSON.stringify(fx.to_dict())))
	fy.solve()
	check(fy.links.size() == 3 and near(fy.run[ff.id], fx.run[ff.id]) and fy.ore_of(fy.node_by_id(ff.id)) == "iron_ore", "a save keeps that")
	fx.set_good(fs, "copper_ore")
	fx.solve()
	check(fx.out_of(fs) == "copper_ore", "it can be set to one good")
	_straps()
	_limits()
	print("DONE fails=", fails)
	quit(fails)


func _straps() -> void:
	var g := Lab.new()
	g.hall = 4
	var farm: Dictionary = g.add("farm", Vector2(0, 0))
	var a: Dictionary = g.add("mill", Vector2(0, 270))
	var b: Dictionary = g.add("mill", Vector2(150, 270))
	var c: Dictionary = g.add("mill", Vector2(300, 270))
	var far: Dictionary = g.add("mill", Vector2(600, 270))
	var shop: Dictionary = g.add("market", Vector2(0, 540))
	farm.tier = 8
	shop.tier = 8
	b.tier = 3
	g.link(farm, a)
	g.link(b, shop)
	g.solve()
	check(g.row(a).size() == 3 and g.row(far).size() == 1, "copies side by side are strapped, one further off is not")
	check(near(g.busy(a), 1.0) and near(g.busy(b), 1.0) and near(g.busy(c), 1.0) and g.run[far.id] == 0.0, "one link in and one out runs the whole row")
	check(near(g.run[b.id], g.run[a.id] * 2.25) and near(g.gets(b, "wheat"), g.needs(b, "wheat")), "each does its part, by size")
	check(near(g.run[a.id] + g.run[b.id] + g.run[c.id], g.run[shop.id]), "and nothing is made up on the way")
	check(g.state(c).contains("full speed") and not g.flags.has(c.id), "a card without its own link says it works")
	check(g.cant_link(farm, c).contains("strapped") and g.link(c, shop) == null, "the same link twice is refused")
	farm.tier = 1
	g.dirty = true
	g.solve()
	check(near(g.gets(a, "wheat") + g.gets(b, "wheat") + g.gets(c, "wheat"), g.capacity(farm)) and [a, b, c].all(func(n): return g.flags[n.id][2] == "wheat") and near(g.flags[b.id][4], g.needs(b, "wheat")), "short of wheat, all of them say so")
	var whole: float = g.rate
	var g2 := Lab.new()
	g2.from_dict(JSON.parse_string(JSON.stringify(g.to_dict(), "", true, true)))
	g2.solve()
	check(near(g2.rate, whole) and g2.links.size() == 2, "a saved row goes on")
	g.sell(b)
	g.solve()
	check(g.links.size() == 2 and g.links.any(func(l): return l.a == a.id and l.b == shop.id), "selling the linked one hands its link on")
	check(g.row(a).size() == 1 and g.run.get(c.id, 0.0) == 0.0, "a gap ends the row")
	c.pos = Vector2(150, 270)
	g.moved()
	g.solve()
	check(g.row(a).size() == 2 and g.run[c.id] > 0.0, "moved against the other, it joins in")
	check(g.beside("mill", Vector2(330, 290)) == Vector2(300, 270) and g.beside("mill", Vector2(375, 290)) == Vector2.INF and g.beside("farm", Vector2(330, 290)) == Vector2.INF, "let go close by, it goes right beside a copy")
	# links from before the straps stay, and add nothing
	var d := g.to_dict()
	d.links.append({"id": 90, "a": c.id, "b": shop.id})
	var g3 := Lab.new()
	g3.from_dict(JSON.parse_string(JSON.stringify(d, "", true, true)))
	g3.solve()
	check(g3.links.size() == 3 and near(g3.rate, g.rate), "older links in a row stay, at the same pace: %.2f and %.2f" % [g3.rate, g.rate])
	# Forges
	var f := Lab.new()
	f.hall = 12
	var fe: Dictionary = f.add("iron_mine", Vector2(0, 0))
	var co: Dictionary = f.add("copper_mine", Vector2(300, 0))
	var x: Dictionary = f.add("smelter", Vector2(0, 270))
	var y: Dictionary = f.add("smelter", Vector2(150, 270))
	f.link(fe, x)
	f.solve()
	check(x.kind == "iron_smelter" and y.kind == "iron_smelter" and f.row(x).size() == 2 and f.cant_link(co, y).contains("busy"), "a strapped Forge smelts the same ore")
	var z: Dictionary = f.add("smelter", Vector2(600, 270))
	f.link(co, z)
	z.pos = Vector2(300, 270)
	f.moved()
	f.solve()
	check(f.row(x).size() == 2 and z.kind == "smelter" and f.ore_of(z) == "copper_ore", "Forges with other ores aren't strapped")
	var e1: Dictionary = f.add("store", Vector2(0, 540))
	var e2: Dictionary = f.add("store", Vector2(150, 540))
	check(f.row(e1).size() == 1 and f.row(e2).size() == 1, "nor are Storehouses, which can each send something else")
	# any board: strapping never makes more than the cards can do
	var off := []
	for seed_ in 40:
		var r := Lab.new()
		r.rng.seed = seed_
		r.hall = 24
		var ks := ["farm", "mill", "forest", "kiln", "bakery", "carpenter", "market", "store"]
		for i in ks.size():
			var at := 0
			for j in r.rng.randi_range(1, 4):
				r.add(ks[i], Vector2(at, i * 270)).tier = r.rng.randi_range(1, 6)
				at += 150 * r.rng.randi_range(1, 2)
		for n in r.nodes:
			for m in r.nodes:
				if r.rng.randf() < 0.3:
					r.link(n, m)
		r.solve()
		var made := {}
		var used := {}
		for n in r.nodes:
			if r.run.get(n.id, 0.0) > r.capacity(n) * 1.001 and not Lab.is_store(n.kind):
				off.append([seed_, n.kind, "does too much"])
			var out: String = Lab.CARDS[n.kind].out
			if out != "":
				made[out] = made.get(out, 0.0) + r.run[n.id]
			for t in r.takes(n):
				if absf(r.gets(n, t) - r.run[n.id] * r.takes(n)[t]) > maxf(r.gets(n, t), 0.05) * 0.001:
					off.append([seed_, n.kind, "gets", r.gets(n, t), "uses", r.run[n.id] * r.takes(n)[t]])
		for l in r.links:
			if Lab.is_store(r.node_by_id(l.a).kind):
				continue
			used[r._good(l)] = used.get(r._good(l), 0.0) + r.carry[l.id]
		for t in made:
			if absf(made[t] - used.get(t, 0.0)) > made[t] * 0.001 + 1e-6:
				off.append([seed_, t, "made", made[t], "sent", used.get(t, 0.0)])
	check(off.is_empty(), "40 random boards of rows add up: %s" % [off.slice(0, 6)])


func _tangle(from: int, to: int) -> void:
	# wires bring just what their cards use, even on a hopeless tangle
	for seed_ in range(from, to):
		var g := Lab.new()
		g.rng.seed = seed_
		g.hall = g.rng.randi_range(1, 24)
		for good in Lab.ITEMS:
			g.stock[good] = [0.0, 50.0, 1.0e9][g.rng.randi_range(0, 2)]
		for i in 12:
			var ex: Dictionary = g.add("store", Vector2.ZERO)
			ex.good = ["all", "all", Lab.ITEMS.keys()[g.rng.randi_range(0, Lab.ITEMS.size() - 1)]][g.rng.randi_range(0, 2)]
			ex.keep = [0.0, 0.5, 1.0][g.rng.randi_range(0, 2)]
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
				in_ += g.gets(n, i)
				var use: float = g.run[n.id] * g.takes(n)[i]
				if absf(in_ - use) > 0.001 * maxf(use, 0.05):
					check(false, "seed %d %s takes %.3f %s but uses %.3f" % [seed_, n.kind, in_, i, use])
		for n in g.nodes.filter(func(x): return Lab.is_mixed(x.kind) and g.row(x)[0].id == x.id):
			var out := {}
			for l in g.links.filter(func(x): return g.strapped(x.a, n.id)):
				if l.has("g"):
					out[l.g] = out.get(l.g, 0.0) + g.carry[l.id]
				for sg in g.sold.get(l.id, {}):
					out[sg] = out.get(sg, 0.0) + g.sold[l.id][sg]
			var bags: float = g.row(n).reduce(func(sum, m): return sum + g.run[m.id], 0.0)
			for part in Lab.bag_parts(n):
				if g.known(part) and absf(out.get(part, 0.0) + g.waste.get(n.id, {}).get(part, 0.0) - bags * Lab.bag_parts(n)[part]) > 0.003 * maxf(bags, 0.05):
					check(false, "seed %d a mixed bag's %s don't add up" % [seed_, part])
		var moved := {}
		for l in g.links:
			if Lab.is_mixed(g.node_by_id(l.a).kind):   # one link brings several goods
				for sg in g.sold.get(l.id, {}) if Lab.is_store(g.node_by_id(l.b).kind) else {}:
					moved[sg] = moved.get(sg, 0.0) + g.sold[l.id][sg]
				continue
			if Lab.is_store(g.node_by_id(l.b).kind):
				moved[g._good(l)] = moved.get(g._good(l), 0.0) + g.carry[l.id]
			if l.has("g"):
				moved[l.g] = moved.get(l.g, 0.0) - g.carry[l.id]
			for sg in g.sold.get(l.id, {}):   # sold from the pile at a Market
				moved[sg] = moved.get(sg, 0.0) - g.sold[l.id][sg]
		for n in g.nodes:   # what is left behind goes there by itself
			for good in Lab.Data.LEFT.get(n.kind, {}):
				if g.known(good):
					moved[good] = moved.get(good, 0.0) + g.run[n.id] * Lab.Data.LEFT[n.kind][good]
		for good in moved:
			var left_: bool = good in ["sawdust", "bran"]
			if left_ and (g.is_full(good) or absf(moved[good]) < 0.05):
				moved[good] = minf(0.0, moved[good]) if g.is_full(good) else 0.0
				if g.is_full(good) or absf(g.into.get(good, 0.0) - g.off.get(good, 0.0)) < 0.05:
					continue
			if not near(g.into.get(good, 0.0) - g.off.get(good, 0.0), moved[good]):
				check(false, "seed %d the pile of %s doesn't add up" % [seed_, good])
			if g.stock[good] == 0.0 and moved[good] < -0.001:
				check(false, "seed %d an empty pile of %s gives %.3f of %.3f" % [seed_, good, moved[good], g.off.get(good, 0.0)])
			if g.stock[good] == 1.0e9 and moved[good] > maxf(0.05 * g.into.get(good, 0.0), 0.2):
				check(false, "seed %d a full pile of %s takes %.3f of %.3f" % [seed_, good, moved[good], g.into.get(good, 0.0)])


func _limits() -> void:
	print("-- limits and rows")
	var g := Lab.new()
	var side := Vector2(Lab.SIZE.x + Lab.GRID, 0)
	g.add("store", Vector2(0, 3000)).tier = 40
	for k in Lab.ITEMS:
		g.stock[k] = 1.0e9
	var a := g.add("mill", Vector2.ZERO)
	var far := g.add("farm", Vector2(0, 900))
	check(g.limit(a) == 3 and g.limit(far) == 6 and g.limit(g.nodes[0]) == Lab.MAX_SIZE, "a limit for each card, none for a Storehouse")
	a.tier = 3
	check(not g.can_grow(a) and not g.upgrade(a), "a card stops at its limit")
	g.hall = 5
	check(g.can_grow(a) and g.limit(a) == 4, "the Town Hall raises it")
	g.hall = 1
	var b := g.add("mill", side)
	check(g.limit(a) == 5 and g.can_grow(a) and g.up_size(a) == 3 and g.up_who(a) == [b], "a small copy catches up first")
	var sum: float = Lab.up_price("mill", 1).values()[0] + Lab.up_price("mill", 2).values()[0]
	check(near(g.up_cost(a).values()[0], sum), "for all the goods in between")
	var had: float = g.stock[g.up_cost(a).keys()[0]]
	check(g.upgrade(a) and a.left == 0.0 and near(b.left, Lab.build_time(2)) and near(had - g.stock[Lab.CARDS.mill.mats[0]], sum) and not g.upgrade(b), "one at a time")
	var half := Lab.new()
	half.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())))
	half.advance(200.0)
	check(half.node_by_id(b.id).tier == 3 and half.node_by_id(b.id).left == 0.0, "a save keeps the size it is going to")
	g.advance(200.0)
	check(b.tier == 3 and g.up_who(b).size() == 2 and g.up_size(b) == 4 and near(g.up_cost(b).values()[0], 2.0 * Lab.up_price("mill", 3).values()[0]), "then both go up together, for twice the goods")
	check(g.upgrade(b) and a.left > 0.0 and b.left > 0.0, "with one tap")
	check(g.away(700.0).built == 2 and a.tier == 4 and b.tier == 4, "both are built while away")
	a.tier = 5
	b.tier = 5
	check(not g.can_grow(a), "two stop two sizes later")
	var c := g.add("mill", side * 2)
	var d := g.add("mill", side * 3)
	check(g.limit(a) == Lab.MAX_SIZE and g.up_who(a).size() == 2 and g.up_size(a) == 5, "four have no limit, but the small ones come first")
	c.tier = 5
	d.tier = 5
	check(g.can_grow(d) and g.up_size(d) == 6 and g.up_who(d).size() == 4, "and then they all grow")
	d.pos = Vector2(5000, 0)
	g.moved()
	d.tier = 9
	check(not g.can_grow(d) and near(g.capacity(d), Lab.CARDS.mill.rate * pow(Lab.GROW, 8)), "one past its limit keeps its size")
	check(g.cost("mill") == Lab.CARDS.mill.cost, "a copy costs what the first one did")
	g.hall = 5
	var early := g.hall_time()
	g.hall = 20
	check(early == Lab.HALL[4][0] * 3600.0 and near(g.hall_time(), Lab.HALL[19][0] * 3600.0 * Lab.HALL_SHORT), "later Town Hall levels are shorter")
