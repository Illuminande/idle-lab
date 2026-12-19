extends SceneTree
## Dev-only: drives the wiring prototype with fake touches, checks the results,
## and saves screenshots. Run off-screen: see tools/test.cmd.

const Save = preload("res://scripts/save.gd")
const Lab = preload("res://scripts/lab.gd")
const DIR := "user://uitest/"  # never the real save
var main
var fails := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	Save.erase(DIR + "lab.json")
	_boot()
	_run.call_deferred()


func _boot() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_dir = DIR
	root.add_child(main)


## Taps a panel button the way a finger would: wherever the last draw put it.
func press(act: String, arg = null) -> bool:
	main.queue_redraw()
	await process_frame
	await process_frame
	for h in main.panels.hits:
		if h.act == act and h.arg == arg:
			tap(h.rect.get_center())
			return true
	print("FAIL no button %s %s" % [act, arg])
	fails += 1
	return false


func finger(idx: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = p
	e.pressed = down
	main._input(e)


func slide(idx: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = p
	main._input(e)


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func touch(p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = p
	e.pressed = down
	main._input(e)


func drag(a: Vector2, b: Vector2, steps := 8) -> void:
	touch(a, true)
	for i in range(1, steps + 1):
		var e := InputEventScreenDrag.new()
		e.index = 0
		e.position = a.lerp(b, float(i) / steps)
		main._input(e)
	touch(b, false)


func tap(p: Vector2) -> void:
	touch(p, true)
	touch(p, false)


func scr(n) -> Vector2:
	return main.screen(n.pos)


func shot(path: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)


func _run() -> void:
	for i in 5:
		await process_frame
	var lab = main.lab
	var NS: Vector2 = lab.NODE_SIZE
	var v1 = lab.nodes[0]
	var v2 = lab.nodes[1]
	var f = lab.nodes[2]
	var u = lab.nodes[3]
	var out_of := func(n): return main.screen(n.pos + Vector2(NS.x, NS.y * 0.5))
	var mid_of := func(n): return main.screen(n.pos + NS * 0.5)
	var out_dir: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""

	if out_dir != "":
		await shot(out_dir + "/01_start.png")

	# wrong wire: vein into vein is refused
	drag(out_of.call(v1), mid_of.call(v2))
	check(lab.links.size() == 0, "vein -> vein refused (%s)" % main.toast)
	# wire both veins into the forge, and the forge into the uplink
	drag(out_of.call(v1), mid_of.call(f))
	drag(out_of.call(v2), scr(f) + Vector2(4, NS.y * 0.5))
	drag(out_of.call(f), mid_of.call(u))
	check(lab.links.size() == 3, "three wires made (%d)" % lab.links.size())
	check(lab.combo(f) == 1.5 and not lab.in_step(f), "two wires, %d apart: forge x1.5" % lab.spread(f))
	drag(mid_of.call(f), mid_of.call(f) - Vector2(0, 95))
	check(lab.in_step(f) and lab.combo(f) == 2.0, "moved into step: x2 (%s)" % main.toast)
	# duplicate refused
	drag(out_of.call(v1), mid_of.call(f))
	check(lab.links.size() == 3, "duplicate refused (%s)" % main.toast)

	# move a machine and check it snapped
	var before: Vector2 = u.pos
	drag(mid_of.call(u), mid_of.call(u) + Vector2(63, 41))
	check(u.pos != before and fmod(u.pos.x, 20.0) == 0.0 and fmod(u.pos.y, 20.0) == 0.0, "uplink moved and snapped to %s" % u.pos)

	# run 30 seconds of lab time
	for i in 600:
		main._process(0.05)
	check(lab.credits > 100, "credits flowed: %.0f, rate %.1f/s" % [lab.credits, lab.rate])
	if out_dir != "":
		await shot(out_dir + "/02_wired.png")

	# skills: working earns xp and levels
	for i in 600:
		main._process(0.05)
	check(lab.level("mining") > 1, "mining levelled up to %d" % lab.level("mining"))
	check(lab.xp.forging > 0 and lab.xp.uploading > 0, "forging and uploading earned xp")

	# power panel: open from the strip, move cells, refuse when none are spare
	tap(Vector2(100, main.top - 40))
	check(main.panels.open == "power", "power panel opens")
	while lab.power_spare() > 0:
		if not await press("power", ["mining", 1]):
			break
	check(lab.power_speed("mining") > 1.0, "mining overclocked to %.2f" % lab.power_speed("mining"))
	var cell0: int = lab.cells.uploading
	await press("power", ["uploading", 1])
	check(lab.cells.uploading == cell0, "no spare power refused (%s)" % main.toast)
	if out_dir != "":
		await shot(out_dir + "/02b_power.png")
	await press("power", ["mining", -1])
	check(lab.power_spare() == 1, "took a cell back")
	for i in 5:
		await press("power", ["uploading", -1])
	check(lab.cells.uploading == 0, "cells never go below zero")
	var c1: float = lab.credits
	for i in 100:
		main._process(0.05)
	check(lab.credits == c1, "an unpowered uplink earns nothing")
	await press("power", ["uploading", 1])
	lab.credits = 25000.0
	var pw0: int = lab.power_total()
	await press("cell")
	check(lab.power_total() == pw0 + 1 and lab.credits < 10000, "bought a power cell")
	tap(Vector2(360, main.vs.y - main.tray - 20))
	check(main.panels.open == "", "tapping outside closes the panel")

	# buy a vein from the tray, then wire it into the forge
	lab.credits = max(lab.credits, 200)
	var n0: int = lab.nodes.size()
	tap(main.button_rect(0).get_center())
	check(lab.nodes.size() == n0 + 1, "bought a vein from the tray (%s)" % main.toast)

	# tap the middle of the forge -> uplink wire to cut it
	var l = lab.links[2]
	var pts: PackedVector2Array = main.wire_points(l)
	var spot: Vector2 = pts[pts.size() / 2]
	for q in pts:
		if main.node_at(q) == null and main.port_at(q) == null and main.in_port_at(q) == null:
			spot = q
			break
	# a thumb's width off the line still finds it
	tap(main.screen(spot) + Vector2(0, 34))
	check(lab.links.size() == 3 and main.picked != null, "tapping near a line picks it")
	await shot(out_dir + "/02c_cut.png")
	tap(main.cut_button())
	check(lab.links.size() == 2 and main.picked == null, "the cut button cuts it (%s)" % main.toast)

	# pull a line's end off: dropped back it stays, dropped on the floor it is cut
	var pl: Dictionary = lab.links[0]
	var into = lab.node_by_id(pl.b)
	var grab: Vector2 = main.screen(lab.in_port(into))
	var src: int = pl.a
	drag(grab, grab + Vector2(30, 30))
	check(lab.links.size() == 2, "a small tug puts the line back")
	tap(grab)
	check(lab.links.size() == 2 and main.picked != null, "tapping the end picks the line")
	tap(main.cut_button())
	check(lab.links.size() == 1, "cut from the end")
	lab.link(lab.node_by_id(src), into)
	var sum0: int = lab.links.size()
	drag(grab, main.screen(Vector2(40, 1010)))
	check(lab.links.size() == sum0 - 1, "pulled off and dropped: line gone (%s)" % main.toast)
	lab.link(lab.node_by_id(src), into)

	# pan the board
	var cam0: Vector2 = main.cam
	drag(Vector2(600, 1200), Vector2(500, 1100))
	check(main.cam != cam0, "pan moved camera to %s" % main.cam)
	drag(Vector2(500, 1100), Vector2(600, 1200))

	# drag the new vein onto the tray to scrap it
	var nv = lab.nodes[lab.nodes.size() - 1]
	var c0: float = lab.credits
	drag(mid_of.call(nv), Vector2(360, main.vs.y - 100))
	check(lab.nodes.size() == n0 and lab.credits > c0, "scrapped on the tray (%s)" % main.toast)

	# rewire forge -> uplink for the final picture
	drag(out_of.call(f), mid_of.call(u))
	for i in 80:
		main._process(0.05)
	if out_dir != "":
		await shot(out_dir + "/03_final.png")

	# pinch zoom keeps the point between the fingers still
	var mid := Vector2(360, 1000)
	var w0: Vector2 = main.world(mid)
	finger(0, mid - Vector2(0, 200), true)
	finger(1, mid + Vector2(0, 200), true)
	slide(0, mid - Vector2(0, 100))
	slide(1, mid + Vector2(0, 100))
	check(absf(main.zoom - 0.5) < 0.01 and main.world(mid).distance_to(w0) < 3.0, "pinched to %.2f" % main.zoom)
	finger(1, mid, false)
	var cam1: Vector2 = main.cam
	slide(0, mid + Vector2(0, 200))
	check(main.cam == cam1, "the finger left over doesn't pan")
	finger(0, mid, false)
	var w1: Vector2 = u.pos
	drag(mid_of.call(u) , mid_of.call(u) + Vector2(50, 0))
	check(absf(u.pos.x - w1.x - 100) < 21, "dragging works while zoomed out")
	tap(main.fit_button().get_center())
	var all_in := true
	for n in lab.nodes:
		all_in = all_in and main.screen(n.pos).y > main.top and main.screen(n.pos + NS).y < main.vs.y - main.tray
	check(all_in, "fit shows every machine")

	# save, close, reopen three hours later
	main.save_game()
	var d: Dictionary = Save.read(DIR + "lab.json")
	var before_c: float = lab.credits
	var before_links: int = lab.links.size()
	main.queue_free()
	await process_frame
	var f2 := FileAccess.open(DIR + "lab.json", FileAccess.WRITE)
	d.saved_at = d.saved_at - 3 * 3600.0
	f2.store_string(JSON.stringify(d))
	f2.close()
	_boot()
	await process_frame
	lab = main.lab
	check(lab.links.size() == before_links and lab.credits > before_c + 10000, "reopened with %.0f more credits" % (lab.credits - before_c))
	check(main.panels.open == "away", "welcome back card shows")
	if out_dir != "":
		await shot(out_dir + "/04_away.png")
	await press("close")
	check(main.panels.open == "", "welcome card closes")

	# the phone put to sleep and woken
	var c2: float = lab.credits
	main._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	main.paused_at -= 600.0
	main._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(lab.credits > c2, "waking the phone pays for the time asleep")
	main.panels.open = ""

	# tech: buy one, refuse one
	tap(main.nav_rect(1).get_center())
	lab.credits = 1.0e6
	await press("pick", "veins1")
	await press("research", "veins1")
	check(lab.techs.has("veins1"), "researched Deep Veins at mining %d" % lab.level("mining"))
	await press("pick", "chorus")
	if out_dir != "":
		await shot(out_dir + "/05_tech.png")
	await press("research", "chorus")
	check(not lab.techs.has("chorus"), "locked tech refused (%s)" % main.toast)

	# test mode leaves the real lab alone
	tap(main.nav_rect(3).get_center())
	var real_c: float = lab.credits
	var real_xp: float = lab.xp.mining
	await press("test_on")
	check(main.testing and main.lab != lab, "test run uses a copy")
	await press("jump", 2592000.0)
	await press("speed", 10000)
	for i in 20:
		main._process(0.05)
	check(main.lab.played > 2592000.0 + 9000, "test clock at %s" % main.dur(main.lab.played))
	if out_dir != "":
		await shot(out_dir + "/06_test.png")
	await press("test_off")
	check(not main.testing and absf(main.lab.xp.mining - real_xp) < 200 and absf(main.lab.credits - real_c) < 5000, "the real lab came back unchanged")
	lab = main.lab

	# relics
	main.panels.open = ""
	tap(main.nav_rect(2).get_center())
	lab.relics = {"prism": true, "fuse": true}
	await press("relic", "prism")
	check(lab.using("prism"), "slotted the prism")
	await press("relic", "fuse")
	check(lab.slotted == ["fuse"], "one slot swaps")
	if out_dir != "":
		await shot(out_dir + "/07_relics.png")

	# a big late-game lab
	main.panels.open = ""
	for k in Lab.TECHS:
		lab.techs[k] = true
	for k in lab.xp:
		lab._gain_xp(k, 4.0e8)
	lab.credits = 1.0e12
	for i in 28:
		main._buy("vein")
	for i in 14:
		main._buy("forge")
	for i in 8:
		main._buy("uplink")
	var over := 0
	for a in lab.nodes:
		for b2 in lab.nodes:
			if a.id < b2.id and Rect2(a.pos, NS).intersects(Rect2(b2.pos, NS)):
				over += 1
	check(over == 0, "%d machines placed without overlapping" % lab.nodes.size())
	for a in lab.nodes:
		for b2 in lab.nodes:
			if lab.can_link(a, b2) == "":
				lab.link(a, b2)
	for k in lab.cells:
		while lab.power_speed(k) < 1.0 and lab.shift_power(k, 1) == "":
			pass
	main.fit()
	main.toast_t = 0.0
	var t0 := Time.get_ticks_usec()
	for i in 200:
		main._process(0.016)
	print("INFO big lab logic: %.2f ms a frame" % ((Time.get_ticks_usec() - t0) / 200000.0))
	main.toast_t = 0.0
	if out_dir != "":
		await shot(out_dir + "/08_big.png")

	# erase needs two taps
	tap(main.nav_rect(3).get_center())
	await press("reset")
	check(main.lab.nodes.size() > 10, "one tap doesn't erase")
	await press("reset")
	check(main.lab.nodes.size() == 4 and main.lab.credits == 0, "second tap starts over")
	Save.erase(DIR + "lab.json")
	print("DONE fails=%d" % fails)
	quit(1 if fails else 0)
