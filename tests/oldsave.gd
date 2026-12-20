extends SceneTree
## Saves written by 1.0.0 and 1.5.0 load, and nothing earned is lost.
const Lab = preload("res://scripts/lab.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func _init() -> void:
	for file in ["save_v1", "save_v4"]:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/%s.json" % file))
		var lab := Lab.new()
		lab.from_dict(d)
		lab.solve()
		var was := {}
		for k in d.xp:
			was[k] = Lab.old_level(d.xp[k])
		check(Lab.SKILLS.keys().all(func(k): return lab.level(k) >= was.get(k, 1)) and lab.level("farming") >= was.get("cooking", 1), file + ": levels kept %s" % str(was))
		check(lab.credits >= d.credits, file + ": coins kept, %d to %d" % [d.credits, lab.credits])
		check(d.relics.all(func(r): return lab.relics.has(r)), file + ": relics kept")
		check(lab.rate > 0.0 and lab.nodes.size() >= 3, file + ": %d of %d cards, %d of %d wires, %.1f coins a second" % [lab.nodes.size(), d.nodes.size(), lab.links.size(), d.links.size(), lab.rate])
		var again := Lab.new()
		again.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict())))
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
	print("DONE fails=", fails)
	quit(fails)
