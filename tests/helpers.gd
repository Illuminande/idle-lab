extends SceneTree
## Upgrade all, the queue, undo, moving a group, thrifty sizes and the slowest card.
const Lab = preload("res://scripts/lab.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func town() -> Lab:
	var g := Lab.new()
	g.start()
	g.guide = -1
	g.hall = 12
	return g


func _init() -> void:
	var g := town()
	var by := func(k): return g.nodes.filter(func(n): return n.kind == k)[0]
	var mine: Dictionary = by.call("deep_mine")
	var forge: Dictionary = by.call("smelter")
	var shop: Dictionary = by.call("market")
	var store: Dictionary = by.call("store")
	g.link(mine, forge)
	g.link(forge, store)
	# the queue
	g.enqueue(forge)
	g.enqueue(mine)
	check(g.queued(forge) and g.queue.size() == 2, "two upgrades wait")
	g.advance(30.0)
	check(forge.left == 0.0 and forge.tier == 1, "nothing starts without the goods")
	var need := g.up_cost(forge)
	var need2 := g.up_cost(mine)
	for x in need2:
		g.stock[x] = need2[x]
	for x in need:
		g.stock[x] = maxf(g.stock.get(x, 0.0), need[x])
	g.advance(1.0)
	check(forge.left > 0.0 and g.queue == [mine.id] and mine.left == 0.0, "the first in the queue gets the goods")
	for x in need2:
		g.stock[x] = need2[x] + 1.0
	g.advance(1.0)
	check(mine.left > 0.0 and g.queue.is_empty(), "then the second")
	g.enqueue(shop)
	g.enqueue(shop)
	check(g.queue.is_empty(), "a second tap takes it out again")
	g.enqueue(store)
	var h := Lab.new()
	h.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())))
	check(h.queue == [store.id], "a save keeps the queue")
	g.queue.clear()
	# while away, it starts at the right time and doesn't take small steps forever
	g.stock = {"planks": 1000.0}
	g.nodes.filter(func(n): return n.kind == "store")[0].tier = 6
	g.advance(200.0)
	g.stock.copper = 0.0
	g.enqueue(forge)
	var was := Time.get_ticks_msec()
	g.away(36000.0)
	check(forge.tier == 3 and Time.get_ticks_msec() - was < 3000, "it works while you are away: size %d" % forge.tier)
	# upgrade all
	g.stock = {"planks": 5000.0, "copper": 5000.0}
	var ready := g.ready_up().size()
	check(ready >= 4 and g.upgrade_all() >= 3 and g.ready_up().is_empty(), "upgrade all starts what it can: %d" % ready)
	# thrift
	var t := Lab.new()
	t.hall = 20
	var f := t.add("carpenter", Vector2.ZERO)
	var w := t.add("forest", Vector2(0, 300))
	var m := t.add("market", Vector2(300, 300))
	w.tier = 20
	m.tier = 20
	t.link(w, f)
	t.link(f, m)
	for size in [9, 10, 20, 30, 60]:
		f.tier = size
		w.tier = 62
		t.dirty = true
		t.solve()
		var want: float = 2.0 * (1.0 - 0.1 * clampi(size / 10, 0, 3))
		check(absf(t.gets(f, "logs") / t.run[f.id] - want) < 0.001, "size %d takes %.1f logs each" % [size, want])
	# the slowest card
	var s := Lab.new()
	s.hall = 8
	var farm := s.add("farm", Vector2.ZERO)
	var mill := s.add("mill", Vector2(0, 300))
	var bake := s.add("bakery", Vector2(0, 600))
	var out := s.add("market", Vector2(0, 900))
	for n in [mill, bake, out]:
		n.tier = 9
	s.link(farm, mill)
	s.link(mill, out)
	check(s.slowest().size() == 2 and s.slowest()[0].id == farm.id, "the slowest card is the Farm: %s" % [s.slowest()])
	# a group finds room
	var from := {farm.id: farm.pos, mill.id: mill.pos}
	var to := s.group_spot(from, Vector2(0, 310))
	farm.pos += to
	mill.pos += to
	check(to != Vector2.ZERO and s.nodes.all(func(a): return s.nodes.all(func(b): return a == b or not Rect2(a.pos, Lab.SIZE).intersects(Rect2(b.pos, Lab.SIZE)))), "a group lands where nothing is: %s" % to)
	print("DONE fails=%d" % fails)
	quit(fails)
