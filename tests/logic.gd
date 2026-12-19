extends SceneTree
## Headless checks of the rules: rates, limits, saves, orders, coffers and the planner.
const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const Save = preload("res://scripts/save.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func works(levels := 99) -> Object:
	var lab = Lab.new()
	lab.rng.seed = 5
	for k in lab.xp:
		lab.xp[k] = Lab.xp_for(levels)
		lab._lv[k] = levels
	lab.refresh_fx()
	return lab


## Full hands, no level bonus: rates are then easy to work out by hand.
func put(lab, kind: String, recipe := "", tier := 1) -> Dictionary:
	var n = lab.add_node(kind, Vector2(lab.nodes.size() * 400, lab.nodes.size() * 37))
	if recipe != "":
		n.recipe = recipe
	n.tier = tier
	return n


func near(a: float, b: float) -> bool:
	return absf(a - b) <= maxf(0.002, absf(b) * 0.02)


func _initialize() -> void:
	# tables hang together
	var bad := []
	for r in Data.RECIPES:
		var rc: Dictionary = Data.RECIPES[r]
		if not Data.KINDS.has(rc.kind) or not (Data.ITEMS.has(rc.out) or Data.COFFERS.has(rc.out)):
			bad.append(r)
		var into := 0.0
		for i in rc.in:
			if not Data.ITEMS.has(i):
				bad.append(r)
			else:
				into += Data.ITEMS[i][1] * rc.in[i]
		if Data.ITEMS.has(rc.out) and Data.ITEMS[rc.out][1] <= into and r != "charcoal":
			bad.append("%s loses money" % r)
	for s in Data.PERKS:
		if Data.PERKS[s].size() != 10 or range(10).any(func(i): return Lab.perk_text(s + str(i)) == ""):
			bad.append(s)
	check(bad.is_empty(), "tables are sound %s" % [bad])
	print("INFO %d buildings, %d recipes, %d goods, %d perks, %d relics" % [Data.KINDS.size(), Data.RECIPES.size(), Data.ITEMS.size(), Data.PERKS.size() * 10, Data.RELICS.size()])

	# wants: real goods, never an ingredient of the same building, and somebody makes them
	bad = []
	for k in Data.KINDS:
		for w in Data.WANTS.get(k, []):
			if not Data.USE.has(w) or not Data.RECIPES.values().any(func(q): return q.out == w) or Data.RECIPES.values().any(func(q): return q.kind == k and (q.in.has(w) or q.out == w)):
				bad.append([k, w])
	for h in Data.HOMES:
		if Data.HOMES[h].in.size() != 4 or Data.HOMES[h].in.keys().any(func(g): return not Data.ITEMS.has(g)):
			bad.append(h)
	check(bad.is_empty(), "wants are sound %s" % [bad])

	# rates by hand, at level 1
	var a = Lab.new()
	var m1 := put(a, "vein")
	var f := put(a, "forge")
	var s := put(a, "uplink")
	a.link(m1, f)
	a.link(f, s)
	a.solve()
	check(near(a.run[m1.id], 1.0) and near(a.run[f.id], 0.5) and near(a.rate, 5.0), "one mine, one smelter: 5 gold/s (%.2f)" % a.rate)
	# a coppice next to both hands each its logs, with no line
	var wood := put(a, "coppice")
	wood.pos = Vector2(200, 160)
	a.dirty = true
	a.solve()
	check(a.lanes.size() == 2 and near(a.bonus(m1), 1.5) and near(a.bonus(f), 1.5) and near(a.rate, 7.5), "a coppice next door: both 1.5x, 7.5 gold/s (%.2f)" % a.rate)
	check(near(a.run[wood.id], 0.16), "it only cuts what they use (%.2f)" % a.run[wood.id])
	wood.pos = Vector2(5000, 5000)
	a.solve()
	check(a.lanes.is_empty() and near(a.rate, 5.0), "too far off, nothing is shared")
	# cottages pay better for each different good
	var town = Lab.new()
	var ct := put(town, "cottage", "small")
	var rates := []
	var i0 := 0
	for g in [["coppice", "logs"], ["field", "wheat"], ["vein", "copper_ore"]]:
		var q := put(town, g[0], g[1])
		q.pos = ct.pos + Vector2(0, 200) * (1 if i0 == 0 else -1) + (Vector2(300, 0) if i0 == 2 else Vector2.ZERO)
		i0 += 1
		town.solve()
		rates.append(town.rate)
	check(rates[1] > rates[0] * 2.5 and rates[2] == rates[1], "a second good more than doubles what a cottage pays (%s)" % [rates])
	# a full line leaves the rest for next door
	var full_ = works(50)
	var q1 := put(full_, "coppice", "logs", 4)
	var q2 := put(full_, "carpenter", "planks")
	var q3 := put(full_, "uplink", "", 6)
	var q4 := put(full_, "cottage", "small", 4)
	q4.pos = q1.pos + Vector2(0, 200)
	full_.link(q1, q2)
	full_.link(q2, q3)
	full_.solve()
	var all_logs: bool = full_.full[q1.id] * full_.make_yield(q1) > full_.need(q4, "logs") + 2.0 * full_.full[q2.id]
	check(all_logs and full_.met[q4.id].logs > 0.95, "what a full line leaves goes next door (%.2f)" % full_.met[q4.id].logs)

	# a ring of favours: tools to the mine whose iron made them
	var ring = works(50)
	var r1 := put(ring, "vein", "iron_ore")
	var r2 := put(ring, "smithy", "tools")
	r1.pos = Vector2.ZERO
	r2.pos = Vector2(300, 0)
	var r3 := put(ring, "forge", "iron")
	var r4 := put(ring, "vein", "coal")
	var r5 := put(ring, "carpenter", "planks")
	var r6 := put(ring, "coppice", "logs")
	var r7 := put(ring, "uplink")
	for p in [[r1, r3], [r4, r3], [r3, r2], [r6, r5], [r5, r2], [r2, r7]]:
		check(ring.can_link(p[0], p[1]) == "", "ring line")
		ring.link(p[0], p[1])
	ring.solve()
	check(ring.met[r1.id].tools > 0.95 and ring.rate > 0.0, "the smithy hands tools back to the mine that feeds it")
	check(ring.run.keys().all(func(id): return ring.run[id] <= ring.full[id] * 1.001), "and nothing runs past its limit")
	a.unlink(a.links[1].id)
	a.solve()
	check(a.rate == 0.0 and a.run[m1.id] == 0.0, "with no way out everything stops")

	# steel: coal shared between two smelters, iron the bottleneck
	var b = works(50)
	var ore := put(b, "vein", "iron_ore", 6)
	var coal := put(b, "vein", "coal", 6)
	var ir := put(b, "forge", "iron", 6)
	var st := put(b, "forge", "steel", 4)
	var sh := put(b, "uplink", "", 8)
	b.link(ore, ir)
	b.link(coal, ir)
	b.link(coal, st)
	b.link(ir, st)
	b.link(st, sh)
	b.solve()
	check(near(b.run[ir.id] * b.make_yield(ir), b.run[st.id] * 2.0), "steel eats the iron made (%.2f and %.2f)" % [b.run[ir.id], b.run[st.id]])
	check(near(b.run[ore.id], b.run[ir.id] * 2.0) and near(b.run[coal.id], b.run[ir.id] + b.run[st.id] * 2.0), "ore and coal dug match what is used")
	check(b.run.keys().all(func(id): return b.run[id] <= b.full[id] * 1.001), "nothing runs past its limit")

	# two smelters' worth in one building, and a lodge that only adds parties
	check(Lab.power("vein", 4) == 8.0 and Lab.power("lodge", 4) == 4.0, "a tier doubles")
	check(Lab.tier_for("vein", 8.0) == 4 and Lab.tier_for("vein", 8.1) == 5 and Lab.tier_for("vein", 0.2) == 1 and Lab.tier_for("lodge", 2.5) == 3, "tiers for a size")
	var gold0: float = b.credits
	b.credits = 1e9
	var bought = b.buy("quarry", Vector2(9000, 0))
	b.upgrade(bought)
	var paid: float = 1e9 - b.credits
	var back: float = b.scrap(bought)
	check(absf(back - paid * 0.5) < 2.0, "half of %.0f comes back" % paid)
	b.credits = gold0

	# marks, the order they go in, and who buys
	check(not Lab.accepts({"kind": "gilder", "recipe": ""}, "sword") and Lab.accepts({"kind": "gilder", "recipe": ""}, "sword|1"), "gilding needs polish")
	check(not Lab.accepts({"kind": "engraver", "recipe": ""}, "sword|5"), "no engraving over gold")
	check(not Lab.accepts({"kind": "polisher", "recipe": ""}, "sword|8"), "packed goods are done")
	check(Lab.accepts({"kind": "guildhall", "recipe": ""}, "sword|1") and not Lab.accepts({"kind": "guildhall", "recipe": ""}, "sword"), "the guildhall wants finished goods")
	check(near(Lab.split_key("sword|7")[2], 1500 * 1.6 * 2 * 3), "marks multiply value")

	# a circle is refused
	var h1 := put(b, "hub")
	var h2 := put(b, "hub")
	b.link(h1, h2)
	check(b.can_link(h2, h1) != "", "no lines in a circle (%s)" % b.can_link(h2, h1))
	check(b.can_link(ore, st) != "", "wrong goods refused (%s)" % b.can_link(ore, st))

	# cheer
	var c = works(50)
	var t := put(c, "tavern", "", 4)
	var ba := put(c, "bakery", "bread", 8)
	var mi := put(c, "mill", "flour", 8)
	var fi := put(c, "field", "wheat", 12)
	c.link(fi, mi)
	c.link(mi, ba)
	c.link(ba, t)
	c.solve()
	check(c.cheer_bonus > 0.1, "bread brings cheer (+%d%%)" % roundi(c.cheer_bonus * 100))

	# every good can be planned, built and sold at the rate asked for
	var worst := 1.0
	var worst_item := ""
	var slow := 0.0
	for item in Data.ITEMS:
		var p = works(90)
		p.credits = 1e30
		var err: String = p.build_plan(item, 20.0, Vector2.ZERO)
		if err != "":
			check(false, "plan for %s: %s" % [item, err])
			continue
		var t0 := Time.get_ticks_usec()
		p.solve()
		slow = maxf(slow, (Time.get_ticks_usec() - t0) / 1000.0)
		var ratio: float = p.sold.get(item, 0.0) * 3.0
		if ratio < worst:
			worst = ratio
			worst_item = item
	check(worst > 0.9, "every plan delivers (worst %s at %d%%)" % [worst_item, roundi(worst * 100)])
	print("INFO slowest solve %.1f ms" % slow)

	# one jump or many, the same gold
	var j1 = works(40)
	j1.credits = 1e30
	j1.build_plan("tools", 10.0, Vector2.ZERO)
	var j2 = Lab.new()
	j2.from_dict(JSON.parse_string(JSON.stringify(j1.to_dict(), "", true, true)))
	j1.credits = 0.0
	j2.credits = 0.0
	j1.advance(7200.0)
	for i in 7200:
		j2.step(1.0)
	check(near(j1.credits, j2.credits), "jumping ahead matches playing (%.0f, %.0f)" % [j1.credits, j2.credits])

	# coffers and orders
	var got := {}
	j1.coffers.coffer3 = 3000.0
	for i in 3000:
		var g = j1.open_coffer("coffer3")
		got[g.what] = got.get(g.what, 0) + 1
	check(got.size() == 5 and j1.relics.size() > 8, "coffers give everything on the list %s" % got)
	var o: Dictionary = j1.orders[0]
	o.got = o.need
	var c0: float = j1.credits
	j1.claim(0)
	check(j1.credits > c0 and j1.orders.size() == 3, "an order pays and a new one comes")

	# saves
	var path := "user://test_logic.json"
	Save.erase(path)
	check(Save.read(path).is_empty(), "no save reads as empty")
	check(Save.write(path, j1, 1000.5), "save written")
	var r = Lab.new()
	r.from_dict(Save.read(path).lab)
	check(JSON.stringify(r.to_dict()) == JSON.stringify(j1.to_dict()), "save loads back identical")
	Save.write(path, j1, 2000.0)
	var fa := FileAccess.open(path, FileAccess.WRITE)
	fa.store_string("{broken")
	fa.close()
	check(not Save.read(path).is_empty(), "a broken save falls back to the backup")
	Save.erase(path)
	var t1 := Time.get_ticks_msec()
	var away: Dictionary = r.offline(10 * 86400.0)
	check(away.counted == 86400.0, "ten days away counts as 24h")
	print("INFO 24h catch-up took %d ms" % (Time.get_ticks_msec() - t1))
	print("DONE fails=%d" % fails)
	quit(fails)
