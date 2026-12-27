extends SceneTree
## Mixed bags and the Sorter.
const Lab = preload("res://scripts/lab.gd")
const Trial = preload("res://scripts/trial.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func near(a: float, b: float) -> bool:
	return absf(a - b) <= maxf(1e-3, absf(b) * 1e-3)


func put(g: Lab, kind: String, size := 1) -> Dictionary:
	var n := g.add(kind, Vector2(g.nodes.size() * 400, 0))
	n.tier = size
	return n


func _init() -> void:
	for b in Lab.BAGS:
		check(near(Lab.BAGS[b].parts.values().reduce(func(s, x): return s + x, 0.0), 1.0), "%s adds up" % b)
	var g := Lab.new()
	g.hall = 5
	var net := put(g, "net")
	var so := put(g, "sorter")
	var store := put(g, "store", 10)
	var pond := put(g, "pond")
	check(g.cant_link(so, store) != "" and g.cant_link(pond, so).contains("mixed bag"), "a Sorter wants a bag first")
	check(g.state(so).contains("Link a card that brings") and g.flags[so.id][1] == "no bags", "and says so")
	check(g.link(net, so) != null and so.bag == "catch", "the bag sets what it splits")
	var smoke := put(g, "smokehouse", 6)
	var coal := put(g, "kiln", 9)
	var wood := put(g, "forest", 12)
	var shop := put(g, "market", 12)
	g.link(wood, coal)
	g.link(coal, smoke)
	g.link(smoke, shop)
	check(g.link(so, smoke) != null, "it links to a card that uses a part")
	check(g.cant_link(so, put(g, "mill")).contains("doesn't use"), "but not to one that uses none")
	g.solve()
	var v: float = g.run[net.id]
	check(near(v, g.full[net.id]) and near(g.gets(smoke, "fish"), v * 0.5), "the fish get through")
	check(near(g.wasted(so).crab, v * 0.3) and near(g.wasted(so).logs, v * 0.2) and g.state(so).contains("Losing"), "the rest is lost: %s" % g.state(so))
	g.link(so, store)
	g.solve()
	check(near(g.into.crab, v * 0.3) and near(g.into.logs, v * 0.2) and g.into.get("fish", 0.0) < 1e-3 and g.wasted(so).is_empty(), "an Import takes what is left, cards first")
	g.stock.crab = g.holds()
	g.solve()
	check(near(g.wasted(so).crab, v * 0.3) and near(g.gets(smoke, "fish"), v * 0.5), "a full pile never stops the rest")
	g.stock.clear()
	# two parts to one card, and stone from another bag
	var deep := put(g, "deep_mine")
	var so2 := put(g, "sorter")
	check(g.cant_link(deep, so).contains("busy"), "one kind of bag each")
	g.link(deep, so2)
	var bake := put(g, "crab_bake")
	g.link(so, bake)
	g.link(so2, bake)
	var shop2 := put(g, "market", 12)
	g.link(bake, shop2)
	g.solve()
	check(near(g.run[bake.id], minf(g.full[bake.id], v * 0.1)) and near(g.gets(bake, "crab"), g.run[bake.id] * 3) and near(g.gets(bake, "logs"), g.run[bake.id]) and near(g.gets(bake, "stone"), g.run[bake.id]), "one recipe fed from two bags: %.3f" % g.run[bake.id])
	# forges
	var f1 := put(g, "smelter", 4)
	var f2 := put(g, "smelter", 4)
	g.link(so2, f1)
	g.link(so2, f2)
	check(g.ore_of(f1) == "copper_ore" and g.ore_of(f2) == "iron_ore", "each Forge gets an ore of its own")
	g.link(coal, f2)
	g.link(f1, store)
	g.link(f2, store)
	g.solve()
	check(g.run[f1.id] > 0.0 and g.run[f2.id] > 0.0, "and both work")
	for l in g.links:
		if l.a == so2.id and l.has("all") == false:
			check(near(g.carry[l.id], g.run[so2.id] * (0.5 if l.g == "copper_ore" else 0.3)), "all of the %s" % l.g)
	# nothing from nothing
	for n in [so, so2]:
		var parts: Dictionary = Lab.bag_parts(n)
		var out := {}
		for w in g.links.filter(func(l): return l.a == n.id):
			for x in g.sold.get(w.id, {w.get("g", ""): g.carry[w.id]}):
				out[x] = out.get(x, 0.0) + g.sold.get(w.id, {}).get(x, g.carry[w.id])
		check(parts.keys().all(func(x): return near(out.get(x, 0.0) + g.wasted(n).get(x, 0.0), g.run[n.id] * parts[x])), "what goes in comes out or is lost: %s" % out)
	# straps
	var twin := g.add("sorter", so.pos + Vector2(150, 0))
	g.moved()
	g.solve()
	check(g.row(so).size() == 2 and twin.bag == "catch", "a new Sorter beside one joins it")
	twin.pos = so2.pos + Vector2(150, 0)
	g.moved()
	g.solve()
	check(g.row(so2).size() == 1, "Sorters of different bags aren't strapped")
	# storage
	g.link(net, store)
	g.stock.catch = 500.0
	var ex := put(g, "export")
	var so3 := put(g, "sorter")
	check(g.link(ex, so3) != null and ex.good == "catch" and so3.bag == "catch", "bags come out of storage too")
	# rare finds
	g.rng.seed = 4
	g.advance(3600.0 * 24, 300.0)
	var finds: Array = g.events.filter(func(e): return e.k == "rare")
	var worth := 0.0
	for e in finds:
		worth += e.many * Lab.ITEMS[e.good][1]
	check(finds.size() > 3 and g.stock.get("pearl", 0.0) >= 1.0, "a day brings some rare finds: %d, worth %d" % [finds.size(), worth])
	# saves
	var h := Lab.new()
	h.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())))
	g.solve()
	h.solve()
	check(h.links.size() == g.links.size() and near(h.rate, g.rate) and h.node_by_id(so.id).bag == "catch", "a save keeps it all")
	g.sell(so)
	g.solve()
	check(not g.links.any(func(l): return so.id in [l.a, l.b]), "a sold Sorter takes its links along")
	g.tidy()
	# every good that comes out of a bag has two uses, and everything can be made in time
	var used := {}
	var made := {}
	for k in Lab.CARDS:
		var c: Dictionary = Lab.CARDS[k]
		for i in c["in"].keys() + c.mats:
			used.get_or_add(i, {})[k] = true
		if c.out != "":
			made[c.out] = mini(made.get(c.out, 99), c.hall)
			for p in Lab.BAGS.get(c.out, {}).get("parts", {}):
				made[p] = mini(made.get(p, 99), c.hall)
	var rank := Lab.ITEMS.keys()
	for bag in Lab.BAGS:
		for p in Lab.BAGS[bag].parts:
			check(Lab.ORES.has(p) or used.get(p, {}).size() >= 2, "%s has two uses: %s" % [p, used.get(p, {}).keys()])
			for k in used.get(p, {}):
				if Lab.CARDS[k]["in"].has(p):
					check(Lab.CARDS[k].out == "" or rank.find(bag) < rank.find(Lab.CARDS[k].out), "%s is sorted before %s" % [p, k])
	for k in Lab.CARDS:
		var c: Dictionary = Lab.CARDS[k]
		for i in c["in"].keys() + c.mats:
			if not (made.get(i, 99) <= c.hall):
				check(false, "%s needs %s before it can be made" % [k, i])
		if c.out != "" and not c["in"].is_empty():
			var costs := 0.0
			for i in c["in"]:
				costs += c["in"][i] * Lab.ITEMS[i][1]
				if rank.find(i) > rank.find(c.out):
					check(false, "%s comes after %s" % [i, c.out])
			var gives: float = Lab.ITEMS[c.out][1]
			if Lab.BAGS.has(c.out):
				gives = Lab.BAGS[c.out].parts.keys().reduce(func(s, p): return s + Lab.BAGS[c.out].parts[p] * Lab.ITEMS[p][1], 0.0)
			check(gives >= costs * 1.3, "%s is worth making: %d from %d" % [k, gives, costs])
	# the start: only the copper counts at first, and the old cards are gone from the tray
	var e := Lab.new()
	e.start()
	var by := func(k): return e.nodes.filter(func(n): return n.kind == k)[0]
	e.link(by.call("deep_mine"), by.call("sorter"))
	e.link(by.call("sorter"), by.call("smelter"))
	e.link(by.call("sorter"), by.call("market"))
	e.link(by.call("sorter"), by.call("store"))
	e.link(by.call("smelter"), by.call("market"))
	e.solve()
	check(e.gets(by.call("smelter"), "copper_ore") > 0.0 and e.wasted(by.call("sorter")).is_empty() and e.into.get("stone", 0.0) == 0.0 and e.rate < 2.0, "a new game sorts out just the copper: %.2f coins a second" % e.rate)
	e.hall = 5
	e.dirty = true
	e.solve()
	check(e.into.get("stone", 0.0) > 0.0 or e.sold.values().any(func(x): return x.has("stone")), "stone counts from level 5")
	e.credits = 1e9
	e.stock = {"planks": 1e6, "copper": 1e6}
	for k in Lab.Data.RETIRED:
		check(e.buy(k, Vector2(900, 900)) == null and not Lab.opens(Lab.CARDS[k].hall).has(k), "%s isn't built any more" % k)
	var mid := Lab.new()   # a tutorial that was under way
	mid.from_dict({"v": 13, "guide": 3, "nodes": [], "links": []})
	check(mid.guide == 4, "an old tutorial goes on where it was")
	var was := Lab.new()
	was.hall = 6
	put(was, "copper_mine", 3)
	was.link(was.nodes[0], put(was, "smelter", 3))
	was.link(was.nodes[1], put(was, "market", 3))
	put(was, "store", 5)
	was.stock = {"planks": 1e6, "copper": 1e6}
	was.solve()
	check(was.run[was.nodes[0].id] > 0.0 and was.upgrade(was.nodes[0]), "but the ones on the board work and grow")
	# the Trade Ship
	var s := Lab.new()
	s.hall = 13
	var ship := put(s, "trade_ship")
	var sort := put(s, "sorter")
	var bank := put(s, "store", 20)
	s.link(ship, sort)
	s.link(sort, bank)
	s.credits = 1.0e6
	s.solve()
	check(near(s.rate, -s.full[ship.id] * 2600.0), "cargo costs coins: %.0f a second" % s.rate)
	s.advance(3600.0)
	check(s.credits == 0.0 and s.broke, "with none left it waits, never below zero")
	s.solve()
	check(s.run[ship.id] == 0.0 and s.rate == 0.0 and s.state(ship).contains("coins") and s.flags[ship.id][1] == "no coins", "and says why: %s" % s.state(ship))
	var tap := put(s, "dress")
	s.link(sort, tap)
	s.solve()
	check(s.flags[sort.id][0] == "in" and s.state(tap) != "", "a Sorter behind a waiting ship is short: %s" % [s.flags[sort.id]])
	var paid: float = s.stock.silk * 0.0 + (s.stock.silk + s.stock.tea + s.stock.spice) * 2600.0
	check(absf(paid - 1.0e6) < 2.0e4, "it brought what was paid for: %.0f" % paid)
	s.credits = s.ship_wants() + 1.0
	s.advance(5.0)
	s.solve()
	check(not s.broke and s.run[ship.id] > 0.0, "it sails again")
	s.advance(86400.0 * 20)
	var t := Trial.bags()
	check(t.wasted(t.nodes[7]).has("crab") and t.nodes.all(func(n): return t.state(n) != ""), "the sample starts with something to solve")
	for n in t.nodes:
		print("  ", n.kind, " ", snappedf(t.run.get(n.id, 0.0) * 60, 0.1), "/min ", t.flags.get(n.id, []), " ", t.state(n))
	print("  coins a second ", t.rate)
	print("DONE fails=%d" % fails)
	quit(fails)
