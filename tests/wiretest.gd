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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var bt := Time.get_ticks_usec()
	for i in 20:
		await process_frame
	print("INFO first screen: %.1f ms a frame, drawing code %.1f" % [(Time.get_ticks_usec() - bt) / 20000.0, main.draw_ms])
	var v1 = lab.nodes[0]
	var f = lab.nodes[1]
	var u = lab.nodes[2]
	var out_of := func(n): return main.screen(n.pos + Vector2(NS.x, NS.y * 0.5))
	var mid_of := func(n): return main.screen(n.pos + NS * 0.5)
	var out_dir: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""

	if out_dir != "":
		await shot(out_dir + "/01_start.png")

	# the tutorial, start to end, doing what it says
	check(lab.guide == 0 and main.nav().size() == 2, "a new works starts with the tutorial and two tabs")
	drag(out_of.call(v1), mid_of.call(f))
	main._process(0.02)
	check(lab.guide == 1 and lab.links.size() == 1, "step 1: joined the Mine")
	if out_dir != "":
		await shot(out_dir + "/g1.png")
	drag(out_of.call(f), mid_of.call(u))
	main._process(0.02)
	check(lab.guide == 2, "step 2: joined the Market")
	for i in 100:
		main._process(0.05)
	check(lab.credits > 15, "gold comes in (%.0f)" % lab.credits)
	tap(main.nav_rect(0).get_center())
	if out_dir != "":
		await shot(out_dir + "/g2.png")
	await press("buy", "vein")
	for i in 10:
		main._process(0.05)
	var v2 = lab.nodes[-1]
	check(lab.guide == 3 and v2.kind == "vein", "step 3: a second Mine (%s)" % v2.pos)
	if out_dir != "":
		await shot(out_dir + "/g3.png")
	drag(out_of.call(v2), out_of.call(v1))
	check(lab.links.size() == 2, "mine -> mine refused (%s)" % main.toast)
	drag(out_of.call(v2), scr(f) + Vector2(4, NS.y * 0.5))
	main._process(0.02)
	check(lab.guide == 4 and lab.combo(f) == 1.5, "step 4: two lines, x1.5")
	if out_dir != "":
		await shot(out_dir + "/g4.png")
	# halfway through a drag it already sits on the grid
	var spot2: Vector2 = main.screen(main._guide_spot() + NS * 0.5)
	touch(mid_of.call(v2), true)
	slide(0, mid_of.call(v2) + Vector2(33, 27))
	slide(0, spot2 + Vector2(9, -11))
	check(v2.pos == main._guide_spot(), "it snaps to the cell under the finger")
	if out_dir != "":
		await shot(out_dir + "/g4b.png")
	touch(spot2 + Vector2(9, -11), false)
	main._process(0.02)
	check(lab.in_step(f) and lab.combo(f) == 2.0 and lab.guide == 5, "step 5: harmony, x2 (%s)" % main.toast)
	if out_dir != "":
		await shot(out_dir + "/g5.png")
	tap(mid_of.call(f))
	main._process(0.02)
	check(lab.guide == 6, "step 6: looked inside")
	if out_dir != "":
		await shot(out_dir + "/g6.png")
	tap(Vector2(700, main.top + 2))
	main._process(0.02)
	check(lab.guide == 7, "step 7: closed it")
	if out_dir != "":
		await shot(out_dir + "/g7.png")
	tap(Vector2(100, main.top - 40))
	main._process(0.02)
	check(lab.guide == 8 and main.nav().size() == 3, "step 8: skills seen, Orders appears")
	if out_dir != "":
		await shot(out_dir + "/g8.png")
	tap(main.nav_rect(1).get_center())
	main._process(0.02)
	check(lab.guide == 9 and main.panels.open == "orders", "step 9: orders")
	if out_dir != "":
		await shot(out_dir + "/g9.png")
	tap(main._guide_button().get_center())
	check(lab.guide == -1, "done")
	main.panels.open = ""
	main._process(0.02)
	check(lab.links.size() == 3 and lab.rate > 9.0, "it all earns %.1f/s" % lab.rate)
	# duplicate refused
	drag(out_of.call(v1), mid_of.call(f))
	check(lab.links.size() == 3, "duplicate refused (%s)" % main.toast)
	# dropped on top of another, it slides off
	var home: Vector2 = v2.pos
	drag(mid_of.call(v2), mid_of.call(f))
	check(not main._taken(v2.pos, v2) and v2.pos.distance_to(f.pos) < 400, "dropped on another it lands beside it %s" % v2.pos)
	v2.pos = home
	lab.dirty = true

	# move a machine and check it snapped
	var before: Vector2 = u.pos
	drag(mid_of.call(u), mid_of.call(u) + Vector2(83, 41))
	check(u.pos != before and fmod(u.pos.x, 40.0) == 0.0 and fmod(u.pos.y, 40.0) == 0.0, "uplink moved and snapped to %s" % u.pos)

	# run 30 seconds of lab time
	for i in 600:
		main._process(0.05)
	check(lab.credits > 100, "credits flowed: %.0f, rate %.1f/s" % [lab.credits, lab.rate])
	if out_dir != "":
		await shot(out_dir + "/02_wired.png")

	# skills: working earns xp and levels
	for i in 2400:
		main._process(0.05)
	check(lab.level("mining") > 1, "mining levelled up to %d" % lab.level("mining"))
	check(lab.xp.forging > 0 and lab.xp.uploading > 0, "forging and uploading earned xp")

	# power panel: open from the strip, move cells, refuse when none are spare
	tap(Vector2(100, main.top - 40))
	check(main.panels.open == "skills", "skills panel opens")
	if out_dir != "":
		await shot(out_dir + "/02b_skills.png")
	tap(Vector2(360, main.vs.y - main.tray - 20))
	check(main.panels.open == "", "tapping outside closes the panel")

	# buy a mine from the build list
	lab.credits = max(lab.credits, 5000)
	var n0: int = lab.nodes.size()
	tap(main.nav_rect(0).get_center())
	await press("tab", "mining")
	if out_dir != "":
		await shot(out_dir + "/02d_build.png")
	await press("buy", "vein")
	check(lab.nodes.size() == n0 + 1 and main.panels.open == "", "bought a mine (%s)" % main.toast)
	# tap it open, change what it digs, make it bigger
	tap(mid_of.call(lab.nodes[-1]))
	check(main.panels.open == "node", "tapping a building opens it")
	await press("recipe", "coal")
	check(lab.nodes[-1].recipe == "copper_ore", "locked seam refused (%s)" % main.toast)
	var full0: float = lab.full[lab.nodes[-1].id]
	await press("grow", lab.nodes[-1].id)
	lab.solve()
	check(lab.nodes[-1].tier == 2 and is_equal_approx(lab.full[lab.nodes[-1].id], full0 * 2.0), "grown: twice the work")
	# a fresh one goes back for its full price, after a second tap
	var price1: float = lab.cost("uplink")
	main._buy("uplink")
	var wrong = lab.nodes[-1]
	tap(mid_of.call(wrong))
	await press("remove", wrong.id)
	check(lab.node_by_id(wrong.id) != null, "one tap on Remove asks again")
	if out_dir != "":
		await shot(out_dir + "/02f_remove.png")
	await press("remove", wrong.id)
	check(lab.node_by_id(wrong.id) == null and main.toast.contains("+%d gold" % price1) and main.panels.open == "", "the second removes it, paid back in full (%s)" % main.toast)
	main.panels.open = "node"
	main.panels.node_id = f.id
	var r0: float = lab.rate
	lab.credits = 1.0e5
	await press("grow_line", f.id)
	lab.solve()
	check(absf(lab.rate / r0 - 2.0) < 0.05 and v1.tier == 2 and u.tier == 2, "the whole line doubled: %.1f to %.1f" % [r0, lab.rate])
	if out_dir != "":
		await shot(out_dir + "/02e_node.png")
	main.panels.open = ""

	# tap the middle of the forge -> uplink wire to cut it
	var l = lab.links.filter(func(x): return x.a == f.id)[0]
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
	check(lab.links.size() == before_links and lab.credits > before_c + 5000, "reopened with %.0f more credits" % (lab.credits - before_c))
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

	# perks come with levels
	lab.xp.mining = 0.0
	lab._lv.mining = 4
	lab._relevel("mining")
	lab.refresh_fx()
	check(lab.fx("spd:mining") == 0.0, "no perk at mining 4")
	lab._gain_xp("mining", Lab.xp_for(5))
	main._process(0.02)
	check(lab.fx("spd:mining") == 0.25, "mining 5 brings one (%s)" % main.toast)
	for k in ["mining", "forging", "uploading"]:
		lab._gain_xp(k, Lab.xp_for(8))
	main.look_t = 0.0
	main._process(0.02)
	check(main.nav().any(func(x): return x[0] == "plan"), "the planner opens (%s)" % main.toast)

	# plan copper and have it built
	main.panels.open = ""
	tap(main.nav_rect(1).get_center())
	if out_dir != "":
		await shot(out_dir + "/05b_goods.png")
	await press("plan_item", "copper")
	await press("plan_rate", 1)
	if out_dir != "":
		await shot(out_dir + "/05c_plan.png")
	var n1: int = lab.nodes.size()
	lab.credits = 1.0e8
	await press("plan_build", "uplink")
	check(lab.nodes.size() > n1 and main.panels.open == "", "the plan was built: %d more" % (lab.nodes.size() - n1))
	if out_dir != "":
		await shot(out_dir + "/05d_built.png")

	# orders and coffers
	tap(main.nav_rect(2).get_center())
	lab.orders[0].got = lab.orders[0].need
	lab.orders[0].coffer = "coffer1"
	var cf: float = lab.coffers.coffer1
	await press("claim", 0)
	check(lab.coffers.coffer1 == cf + 1.0, "an order paid a coffer")
	await press("open", "coffer1")
	check(lab.opened.coffer1 == 1 and not main.panels.prize.is_empty(), "opened it: %s" % main.panels.prize)
	main.panels.prize_t = 0.0
	if out_dir != "":
		await shot(out_dir + "/05e_orders.png")
	main.panels.open = ""

	# test mode leaves the real lab alone
	tap(main.nav_rect(main.nav().size() - 1).get_center())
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
	main.panel_action("guide_on", null)
	main._process(0.02)
	check(main.practice and main.lab.guide == 0 and main.lab.nodes.size() == 3, "the tutorial runs again on a works of its own")
	tap(main._guide_button().get_center())
	check(not main.practice and main.lab.nodes.size() > 4, "skipping it goes back")
	lab = main.lab
	lab.coffers.coffer2 = 5.0
	main.panels.coffer = "coffer2"
	main.panels.open = "orders"
	await press("open_all", "coffer2")
	check(lab.coffers.coffer2 < 1.0 and main.panels.prize.n == 5, "opened all five %s" % main.panels.prize)
	main.panels.open = ""

	main.panel_action("sample", null)
	check(main.testing and main.lab.nodes.size() > 25, "the two-week works opens")
	main.panel_action("test_off", null)
	check(not main.testing and main.lab.nodes.size() < 16, "and closes again")
	lab = main.lab

	# relics
	main.panels.open = ""
	lab.slotted = []
	lab.relics = {"prism": true, "fuse": true}
	tap(main.nav_rect(3).get_center())
	await press("relic_pick", "prism")
	await press("relic", "prism")
	check(lab.using("prism"), "slotted the prism")
	await press("relic_pick", "fuse")
	await press("relic", "fuse")
	check(lab.slotted == ["fuse"], "one slot swaps")
	if out_dir != "":
		await shot(out_dir + "/07_relics.png")

	# a big late-game lab
	main.panels.open = ""
	for k in Lab.SKILLS:
		lab._gain_xp(k, 4.0e8)
	lab.refresh_fx()
	lab.credits = 1.0e30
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
			if a.kind != b2.kind and lab.can_link(a, b2) == "":
				lab.link(a, b2)
	main.panels.plan_item = "armour"
	main.panels.plan_rate = 8
	for p in [["armour", 30.0], ["cloak", 40.0], ["pie", 40.0]]:
		print("INFO plan ", p, lab.build_plan(p[0], p[1], Vector2(3000, lab.nodes.size() * 60)))
	main.fit()
	main.toast_t = 0.0
	var t0 := Time.get_ticks_usec()
	for i in 200:
		main._process(0.016)
	print("INFO big lab logic: %.2f ms a frame" % ((Time.get_ticks_usec() - t0) / 200000.0))
	main.toast_t = 0.0
	if out_dir != "":
		await shot(out_dir + "/08_big.png")

	Engine.max_fps = 0
	for z in [0.2, 0.45, 0.8]:
		main.zoom = z
		main.cam = Vector2(0, 0)
		for i in 3:
			await process_frame
		t0 = Time.get_ticks_usec()
		for i in 20:
			main.awake = 5.0
			Engine.max_fps = 0
			await process_frame
		print("INFO zoom %.2f: frame %.1f ms, drawing code %.1f" % [z, (Time.get_ticks_usec() - t0) / 20000.0, main.draw_ms])
	main.fit()
	t0 = Time.get_ticks_usec()
	for i in 20:
		main.queue_redraw()
		await process_frame
	print("INFO big works frame with drawing: %.1f ms, drawing alone %.1f, %d buildings" % [(Time.get_ticks_usec() - t0) / 20000.0, main.draw_ms, lab.nodes.size()])
	if out_dir != "":
		for tabs in [["build", "cooking"], ["build", "delving"], ["plan", ""], ["skills", ""], ["orders", ""]]:
			main.panels.open = tabs[0]
			if tabs[1] != "":
				main.panels.tab = tabs[1]
			await shot(out_dir + "/09_%s%s.png" % tabs)
	main.panels.open = ""

	# erase needs two taps
	tap(main.nav_rect(main.nav().size() - 1).get_center())
	await press("reset")
	check(main.lab.nodes.size() > 10, "one tap doesn't erase")
	await press("reset")
	check(main.lab.nodes.size() == 3 and main.lab.guide == 0 and main.lab.credits == 0, "second tap starts over")
	Save.erase(DIR + "lab.json")
	print("DONE fails=%d" % fails)
	quit(1 if fails else 0)
