extends SceneTree
## Saves written by 1.0.0, 1.5.0 and 2.3.2 load, and nothing earned is lost.
const Lab = preload("res://scripts/lab.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func _init() -> void:
	for file in ["save_v1", "save_v4", "save_v9"]:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/%s.json" % file))
		var lab := Lab.new()
		lab.from_dict(d)
		lab.solve()
		check(lab.hall > 5 and lab.count("hall") == 1 and lab.count("store") == 1, file + ": Town Hall at level %d, with an Import" % lab.hall)
		check(lab.credits >= d.credits, file + ": coins kept, %d to %d" % [d.credits, lab.credits])
		check(d.relics.all(func(r): return lab.relics.has(r)), file + ": relics kept")
		check(lab.rate > 0.0 and lab.nodes.size() >= 3, file + ": %d of %d cards, %d of %d wires, %.1f coins a second" % [lab.nodes.size(), d.nodes.size(), lab.links.size(), d.links.size(), lab.rate])
		var again := Lab.new()
		again.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict(), "", true, true)))
		again.solve()
		check(again.credits == lab.credits and is_equal_approx(again.rate, lab.rate), file + ": and saves the new way")
	# boards from before cards grew taller: packed as tight as they could be
	var b := Lab.new()
	for x in 5:
		for y in range(-4, 5):
			b.add("forest", Vector2(x * 150, y * 180 + x * 30))
	var d: Dictionary = b.to_dict()
	d.v = 8
	b = Lab.new()
	b.from_dict(d)
	var hit := 0
	for p in b.nodes:
		for q in b.nodes:
			if p.id < q.id and Rect2(p.pos, Lab.SIZE).intersects(Rect2(q.pos, Lab.SIZE)):
				hit += 1
	var again := Lab.new()
	again.from_dict(b.to_dict())
	print("PASS" if hit == 0 and again.nodes[7].pos == b.nodes[7].pos else "FAIL", " taller cards don't overlap on an older board: ", hit)
	if hit > 0 or again.nodes[7].pos != b.nodes[7].pos:
		fails += 1
	# 3.3.0: links out of a Storehouse start at Exports now
	var d33: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/save_v10.json"))
	var n33 := Lab.new()
	n33.from_dict(d33)
	n33.solve()
	print("INFO ", n33.nodes.filter(func(n): return Lab.is_export(n.kind)).map(func(n): return [n.good, n.keep, n33.links.filter(func(l): return l.a == n.id).map(func(l): return n33.node_by_id(l.b).kind)]))
	check(absf(n33.rate - d33.was_rate) < 0.01 * d33.was_rate, "save_v10: earns what it did, %.2f and %.2f" % [d33.was_rate, n33.rate])
	check(Lab.ITEMS.keys().all(func(g): return g in ["sawdust", "bran"] or absf(n33.into.get(g, 0.0) - n33.off.get(g, 0.0) - d33.was_gain.get(g, 0.0)) < 0.01), "save_v10: storage fills as it did")
	check(n33.credits == d33.credits and n33.stock.planks == d33.stock.planks and d33.nodes.all(func(n): return n33.node_by_id(int(n.id)).tier == int(n.tier)), "save_v10: nothing lost")
	check(d33.links.all(func(l): return n33.links.any(func(x): return x.b == int(l.b) and (x.a == int(l.a) or (x.has("all") and not l.has("g")) or n33.brings(x, str(l.get("g", "-")))))) and n33.links.all(func(l): return n33.links.filter(func(x): return x.id == l.id).size() == 1), "save_v10: every link has its place")
	var lap := 0
	for p in n33.nodes:
		for q in n33.nodes:
			if p.id < q.id and Rect2(p.pos, Lab.SIZE).intersects(Rect2(q.pos, Lab.SIZE)):
				lap += 1
	check(lap == 0, "save_v10: no card lies on another")
	print("DONE fails=", fails)
	quit(fails)
