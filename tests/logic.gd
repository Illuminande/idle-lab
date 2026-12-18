extends SceneTree
## Dev-only: checks the fast-forward maths against the animated sim, and save round trips.
const Lab = preload("res://scripts/lab.gd")
const Save = preload("res://scripts/save.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func lab_of(v: int, f: int, u: int, power: Array, seed_i: int):
	var lab = Lab.new()
	seed(seed_i)
	for i in v: lab.add_node("vein", Vector2(0, i * 160))
	for i in f: lab.add_node("forge", Vector2(350, i * 160))
	for i in u: lab.add_node("uplink", Vector2(700, i * 160))
	for a in lab.nodes:
		for k in 30:
			var b = lab.nodes[randi() % lab.nodes.size()]
			if lab.can_link(a, b) == "": lab.link(a, b)
	lab.cells = {"mining": power[0], "forging": power[1], "uploading": power[2]}
	return lab


func _initialize() -> void:
	for c in [[2, 1, 1, [2, 1, 1]], [6, 3, 1, [6, 3, 1]], [8, 3, 2, [4, 3, 2]], [4, 5, 2, [8, 5, 1]], [10, 6, 1, [10, 6, 1]]]:
		var a = lab_of(c[0], c[1], c[2], c[3], 7 + c[0])
		var b = lab_of(c[0], c[1], c[2], c[3], 7 + c[0])
		for i in 1200: a.step(0.05)  # warm up so buffers are settled
		for lab in [a, b]:
			lab.credits = 0.0
			for k in lab.xp:
				lab.xp[k] = 0.0
				lab._lv[k] = 1
		for i in 24000: a.step(0.05)
		b.advance(1200.0)
		var worst := 0.0
		for k in a.xp: worst = maxf(worst, absf(a.xp[k] - b.xp[k]) / maxf(50.0, a.xp[k]))
		worst = maxf(worst, absf(a.credits - b.credits) / maxf(50.0, a.credits))
		check(worst < 0.06, "%s animated %.0f cr vs jumped %.0f cr, worst gap %.1f%%" % [c, a.credits, b.credits, worst * 100])

	# save round trip
	var p := "user://test_logic.json"
	Save.erase(p)
	check(Save.read(p).is_empty(), "no save reads as empty")
	var s = lab_of(5, 3, 2, [5, 3, 2], 3)
	s.advance(5000.0)
	s.techs["veins1"] = true
	s.relics["prism"] = true
	s.toggle_relic("prism")
	check(Save.write(p, s, 1000.5), "save written")
	var r = Lab.new()
	r.from_dict(Save.read(p).lab)
	check(JSON.stringify(r.to_dict()) == JSON.stringify(s.to_dict()), "save loads back identical")
	check(r.level("mining") == s.level("mining") and is_equal_approx(r.credit_rate(r.flow()), s.credit_rate(s.flow())), "same levels and income after loading")
	Save.write(p, s, 2000.0)
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	check(Save.read(p).get("saved_at", 0) == 1000.5, "a broken save falls back to the backup")
	Save.erase(p)

	# offline cap, backwards clock
	var o = lab_of(2, 1, 1, [2, 1, 1], 9)
	check(o.offline(-500).credits == 0, "a clock set backwards gives nothing")
	var t0 := Time.get_ticks_msec()
	var res: Dictionary = o.offline(10 * 86400.0)
	check(res.counted == 86400.0, "ten days away counts as 24h")
	print("INFO 24h catch-up took %d ms" % (Time.get_ticks_msec() - t0))

	# relics and power
	var q = Lab.new()
	q.start()
	check(q.toggle_relic("fuse") != "", "can't slot a relic you don't have")
	q.relics = {"fuse": true, "ember": true}
	q.toggle_relic("fuse")
	q.credits = 1e9
	for i in 9: q.buy("vein", Vector2.ZERO)
	while q.shift_power("mining", 1) == "": pass
	q.toggle_relic("ember")
	check(q.power_spare() >= 0 and q.slotted == ["ember"], "swapping out the fuse gives its cells back")
	check(q.research("chorus") != "", "tech needs its parent")
	for n in q.nodes.duplicate(): q.scrap(n)
	q.credits = 0
	check(q.buy("vein", Vector2.ZERO) != null, "an empty lab can rebuild for free")
	print("DONE fails=%d" % fails)
	quit(1 if fails else 0)
