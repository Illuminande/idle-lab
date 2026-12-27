extends SceneTree
## Drives the game with made-up touches and saves pictures. Run through tools/test.sh.
const Save = preload("res://scripts/save.gd")
const Trial = preload("res://scripts/trial.gd")
const DIR := "user://uitest/"  # never the real save
var m
var fails := 0
var out := ""


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	Save.erase(DIR + "lab.json")
	out = OS.get_cmdline_user_args()[0]
	m = load("res://main.tscn").instantiate()
	m.save_dir = DIR
	root.add_child(m)
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func touch(p: Vector2, down: bool, i := 0) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = p
	e.pressed = down
	m._input(e)


func slide(p: Vector2, i := 0) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = p
	m._input(e)


func tap(p: Vector2) -> void:
	touch(p, true)
	touch(p, false)
	await wait()


func drag(a: Vector2, b: Vector2, pic := "") -> void:
	touch(a, true)
	for i in range(1, 9):
		slide(a.lerp(b, i / 8.0))
		await process_frame
	if pic != "":
		await shot(pic)
	touch(b, false)
	await wait()


func wait() -> void:
	for i in 3:
		await process_frame


func shot(title: String) -> void:
	await wait()
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, title])


func press(what: String, arg = null) -> void:
	await wait()
	for h in m.hits:
		if h.act == what and h.arg == arg:
			await tap(h.rect.get_center())
			return
	check(false, "there is a button for %s %s" % [what, arg])


func tray(kind: String) -> Vector2:
	m.tray_skill = m.CARDS[kind].skill
	var i: int = m.tray_kinds().find(kind)
	m.tray_x = clampf(i * 132.0 - 150.0, 0.0, m.tray_max())
	return Vector2(76 + i * 132.0 - m.tray_x, m.low() + 180)


func mid(n) -> Vector2:
	return m.screen(n.pos + m.CARD * 0.5)


func run() -> void:
	await wait()
	var lab = m.lab
	var mine = m.first("deep_mine")
	var smelt = m.first("smelter")
	var shop = m.first("market")
	await shot("1_start")
	await drag(m.screen(m.out_port(mine)), mid(shop))
	check(lab.links.size() == 1, "ore can go to the market")
	await shot("1b_linked")
	await drag(m.screen(m.paths[lab.links[0].id][-1]), Vector2(600, 900))
	check(lab.links.is_empty(), "pulling the end of a link off removes it")
	await drag(m.screen(m.out_port(mine)), mid(smelt), "2_wiring")
	check(m.wired("deep_mine", "smelter") and lab.guide == 1, "step 1: mine to smelter")
	await drag(m.screen(m.out_port(smelt)), mid(mine))
	check(lab.links.size() == 1 and m.toast.contains("doesn't use"), "a wire that makes no sense is refused")
	await drag(m.screen(m.out_port(smelt)), mid(shop))
	check(lab.guide == 2, "step 2: smelter to market")
	lab.advance(40.0)
	check(lab.credits > 25.0, "coins come in")
	await drag(tray("woods"), Vector2(560, 500), "5_new")
	var forest = m.first("woods")
	check(forest != null and lab.guide == 3, "step 3: a card comes up from the tray")
	lab.advance(60.0)
	await drag(tray("carpenter"), Vector2(560, 760))
	var saw = m.first("carpenter")
	check(saw != null, "and a second one")
	await shot("3_two")
	m.fit()
	await wait()
	await drag(m.screen(m.out_port(forest)), mid(saw))
	check(lab.guide == 4, "step 4: forest to carpenter")
	await shot("4_store")
	await drag(m.screen(m.out_port(saw)), mid(m.first("store")))
	await drag(m.screen(m.out_port(smelt)), mid(m.first("store")))
	check(lab.guide == 5, "step 5: both to the Import")
	lab.advance(60.0)
	check(lab.stock.planks > 12.0 and lab.stock.copper > 12.0, "goods pile up: %s" % lab.stock)
	await tap(mid(mine))
	check(m.chosen == mine.id, "a tap opens the card")
	await shot("3_card")
	await press("up")
	check(mine.left > 9.0 and mine.tier == 1 and lab.guide == 6, "step 6: an upgrade starts building")
	await shot("3b_building")
	lab.advance(11.0)
	check(mine.tier == 2 and mine.left == 0.0, "and is done a moment later")
	await press("close")
	lab.credits = 500.0
	var hall = m.first("hall")
	await drag(m.screen(m.out_port(saw)), mid(hall))
	await drag(m.screen(m.out_port(smelt)), mid(hall))
	check(lab.guide == -1, "step 7: both to the Town Hall")
	await shot("4_tray")
	await tap(mid(hall))
	await shot("4c_hall")
	await press("close")
	await press("tab", "goods")
	await shot("4d_goods")
	await press("tab", "")
	lab.hall_work = lab.hall_time() - 0.01
	for i in 30:
		await process_frame
	check(lab.hall == 2 and m.notice.size() > 2, "the Town Hall grows: %s" % [m.notice])
	await shot("4e_grown")
	await press("ok")
	lab.unlink(lab.links.filter(func(x): return x.a == forest.id)[0].id)
	await press("skill", "uploading")
	m.tray_x = m.tray_max()
	await wait()
	await drag(tray("store"), Vector2(200, 480))
	var ex = lab.nodes[-1]
	check(ex != null, "a Storehouse comes up from the tray")
	m.fit()
	await wait()
	await drag(m.screen(m.out_port(ex)), mid(saw))
	check(lab.links[-1].a == ex.id and lab.store_goods(lab.links[-1]) == ["logs"], "dragged to the carpenter, it sends logs")
	await tap(mid(ex))
	await shot("4f_export")
	await press("pick")
	await shot("4g_pick")
	check(m.hits.all(func(h): return h.act != "good" or not m.Lab.BAGS.has(h.arg)) and m.hits.any(func(h): return h.act == "good" and h.arg == "logs"), "only goods that can be stored are listed")
	await press("good", "planks")
	check(ex.good == "planks" and m.page == "" and m.chosen == ex.id and not m.wired("store", "carpenter"), "picking another good takes off the link that made no sense")
	await press("keep", 0.5)
	check(ex.keep == 0.5, "and it can keep half")
	await press("close")
	m.fit()
	await wait()
	await drag(m.screen(m.out_port(ex)), mid(shop))
	check(m.wired("store", "market"), "then it goes to the Market")
	await shot("4h_selling")
	lab.sell(ex)
	await press("skill", "crafting")
	await drag(mid(hall), m.sell_box().get_center())
	check(m.first("hall") != null, "the Town Hall can't be sold")
	var was: Vector2 = forest.pos
	await drag(mid(forest), mid(forest) + Vector2(0, 280))
	check(forest.pos != was and fposmod(forest.pos.x, 30.0) == 0.0, "cards move and keep to the grid")
	await drag(mid(forest), mid(smelt))
	check(not Rect2(forest.pos, m.CARD).intersects(Rect2(smelt.pos, m.CARD)), "cards never lie on top of each other")
	# a copy let go near its twin goes right beside it, and shares its links
	var twin: Dictionary = lab.add("woods", m.free_spot(forest.pos + Vector2(0, 700)))
	m.fit()
	await wait()
	var grip: Vector2 = Vector2(0, -20) * m.zoom
	await drag(mid(twin) + grip, m.screen(forest.pos + Vector2(-170, 25) + m.CARD * 0.5) + grip, "5b_strap")
	check(twin.pos == forest.pos - Vector2(150, 0) and lab.row(forest).size() == 2 and m.toast.contains("Strapped"), "a copy straps on beside its twin: %s %s" % [twin.pos, forest.pos])
	lab.solve()
	check(lab.run[twin.id] > 0.0 or lab.run[forest.id] == 0.0, "and works through the other's links")
	await shot("5c_strapped")
	forest.tier = 3
	twin.tier = 1
	var pile: Dictionary = lab.stock.duplicate()
	lab.stock.planks = 150.0
	lab.stock.copper = 150.0
	m.toast_t = 0.0
	await tap(mid(twin))
	await shot("5d_small")
	await press("up")
	check(twin.left > 0.0 and forest.left == 0.0 and twin.to == 3, "a small one catches up with its row")
	twin.left = 0.0
	twin.tier = 3
	lab.stock.planks = 2000.0
	lab.stock.copper = 2000.0
	await shot("5e_row")
	await press("up")
	check(twin.left > 0.0 and forest.left > 0.0, "one tap upgrades the whole row")
	await shot("5f_building")
	for n in [twin, forest]:
		n.left = 0.0
		n.tier = 8
	lab.hall = 1
	await shot("5g_limit")
	check(not m.hits.any(func(h): return h.act == "up"), "and at the limit there is nothing to tap")
	lab.hall = 2
	twin.tier = 1
	forest.tier = 1
	lab.stock = pile
	await press("close")
	lab.sell(twin)
	m.fit()
	await wait()
	await tap(tray("mill"))
	check(m.tray_tip == "mill", "tapping the tray explains the card")
	await drag(tray("quarry"), Vector2(360, 500))
	check(m.first("quarry") == null and m.toast.contains("level 5"), "a locked card stays put")
	await press("skill", "forging")
	check(m.tray_tip == "" and m.tray_kinds()[0] == "smelter", "the tray shows one skill at a time")
	await shot("4b_smithing")
	await drag(Vector2(500, m.low() + 180), Vector2(200, m.low() + 185))
	check(m.tray_x > 200.0, "the tray scrolls")
	var had: float = lab.credits
	await drag(mid(forest), m.sell_box().get_center(), "6_selling")
	check(m.first("woods") == null and lab.credits >= had + 15.0, "dropping a card on Sell sells it")
	lab.sell(saw)
	lab.buy("woods", Vector2(360, 0))
	m.fit()
	await tap(mid(m.first("woods")))
	await press("sell")
	check(m.first("woods") != null, "one press of the sell button doesn't sell")
	await press("sell")
	check(m.first("woods") == null, "the second does")
	lab.links = lab.links.filter(func(x): return x.a == mine.id)
	await wait()
	var l: Dictionary = lab.links[0]
	var pts: PackedVector2Array = m.paths[l.id]
	await tap(m.screen((pts[-1] + pts[-2]) * 0.5))
	check(m.picked == l.id, "a tap picks a wire")
	await press("cut")
	check(not lab.links.has(l), "and its button removes it")
	lab.link(mine, smelt)
	var z: float = m.zoom
	touch(Vector2(100, 300), true)
	touch(Vector2(200, 300), true, 1)
	slide(Vector2(140, 300), 1)
	touch(Vector2(140, 300), false, 1)
	touch(Vector2(100, 300), false)
	check(m.zoom < z and m.mode == "", "pinching zooms")
	await press("fit")
	# undo, the queue, upgrade all and moving a group
	m.toast_t = 0.0
	var mark: int = lab.links.size()
	await drag(m.screen(m.out_port(mine)), mid(shop))
	check(lab.links.size() == mark + 1, "one more link")
	await press("undo")
	lab = m.lab
	check(lab.links.size() == mark, "undo takes it off again")
	mine = m.first("deep_mine")
	smelt = m.first("smelter")
	shop = m.first("market")
	var stood: Vector2 = shop.pos
	await drag(mid(shop), mid(shop) + Vector2(150, 60))
	check(m.first("market").pos != stood, "a card is moved")
	await press("undo")
	lab = m.lab
	check(m.first("market").pos == stood, "and undo puts it back")
	mine = m.first("deep_mine")
	var coins: float = lab.credits
	await drag(mid(mine), m.sell_box().get_center())
	check(m.first("deep_mine") == null, "a card is sold")
	await press("undo")
	lab = m.lab
	mine = m.first("deep_mine")
	check(mine != null and absf(lab.credits - coins) < 10.0, "and undo brings it back")
	lab.stock.clear()
	await tap(mid(mine))
	await press("up")
	check(lab.queued(mine), "without the goods the button queues the upgrade")
	await shot("8_queued")
	await press("close")
	m.fit()
	for k in ["planks", "copper"]:
		lab.stock[k] = 2000.0
	lab.queue.clear()
	m.ready_t = 0.0
	await shot("8b_all")
	await press("up_all")
	check(lab.nodes.filter(func(n): return n.left > 0.0).size() > 1, "one tap upgrades all")
	var all := {}
	for n in lab.nodes:
		all[n.id] = n.pos
	await press("tab", "menu")
	await shot("8c_menu")
	await press("lasso")
	await drag(Vector2(12, m.top() + 12), Vector2(m.vs.x - 12, m.low() - 90), "8d_box")
	check(m.group.size() > 2, "a box picks cards: %d" % m.group.size())
	var some: int = m.group.keys()[0]
	await drag(mid(lab.node_by_id(some)), mid(lab.node_by_id(some)) + Vector2(60, 90) * m.zoom)
	var by: Vector2 = lab.node_by_id(some).pos - all[some]
	check(by != Vector2.ZERO and m.group.keys().all(func(id): return lab.node_by_id(id).pos - all[id] == by), "and they move together: %s" % by)
	await shot("8e_group")
	m.group = {}
	# the library, the map and the king's gift
	var keep := JSON.stringify(lab.to_dict())
	lab.hall = 15
	lab.dirty = true
	for n in lab.nodes:
		if n.kind == "store":
			n.tier = 45
	m.ready_t = 0.0
	lab.stock = lab.study_cost("crops")
	for x in lab.town_asks("oak"):
		lab.stock[x] = lab.town_asks("oak")[x]
	await shot("9a_tabs")
	await press("tab", "menu")
	await shot("9b_menu")
	await press("tab", "library")
	await press("study", "crops")
	check(lab.study == "crops", "a tap begins a study")
	await shot("9c_library")
	await press("tab", "kingdom")
	await press("town", "oak")
	await shot("9d_map")
	await press("send", "oak")
	check(lab.towns.get("oak", 0) == 1, "and another sends goods to a town")
	m.toast_t = 0.0
	await shot("9e_sent")
	await press("tab", "")
	lab.gifts = 1
	for i in 40:
		await process_frame
	check(m.asking == "gift", "the king's gift asks for a pick")
	await shot("9f_gift")
	await press("gift", "coins")
	check(lab.gifts == 0 and m.notice.is_empty(), "and gives it")
	m.stamped(mine.id)
	mine.tier = 10
	smelt.tier = 20
	shop.tier = 30
	m.said.clear()
	for sky in [["day", 12, 6], ["night", 22, 6]]:
		m.ground.look_up({"year": 2026, "month": 6, "day": 1, "hour": sky[1], "minute": 0})
		m.ground.sky = "rain" if sky[0] == "day" else "leaves"
		await shot("9g_%s" % sky[0])
	m.ground.next_sky = 0.0
	m.lab = m.Lab.new()
	m.lab.from_dict(JSON.parse_string(keep))
	lab = m.lab
	m.save_game()
	m.lab = Trial.board()
	m.testing = true
	m.fit()
	m.toast_t = 0.0
	await shot("7_big")
	var clash := 0
	for id in m.paths:
		var p: PackedVector2Array = m.paths[id]
		for i in range(1, p.size()):
			for n in m.lab.nodes:
				if Rect2(p[i - 1], Vector2.ZERO).expand(p[i]).grow(1).intersects(Rect2(n.pos, m.CARD).grow(-8)):
					clash += 1
	var sides := {}
	for ln in m.lab.links:
		var e: Vector2 = m.paths[ln.id][-1] - m.lab.node_by_id(ln.b).pos
		sides["top" if e.y < 1 else "bottom" if e.y > m.CARD.y - 1 else "side"] = true
	check(sides.size() > 1, "links go in from more than one side: %s" % [sides.keys()])
	var smoke = m.first("smithy")
	m.chosen = smoke.id
	await shot("7b_panel")
	m.chosen = m.first("store").id
	await shot("7f_store")
	m.chosen = m.first("hall").id
	await shot("7g_hall")
	m.chosen = null
	seed(4)   # a board laid out by hand: every card nudged somewhere else
	var neat := {}
	for n in m.lab.nodes:
		neat[n.id] = n.pos
		n.pos = m.free_spot(n.pos * Vector2(1.5, 1.0) + Vector2(randf_range(-160, 160), randf_range(-170, 170)), n)
	m.fit()
	await shot("7d_messy")
	m.zoom_to(1.0, Vector2(330, 430), Vector2(360, 600))
	await shot("7e_messy")
	m.fit()
	var bad := 0
	var bends := 0
	for id in m.paths:
		bends += m.paths[id].size() - 2
		for i in range(1, m.paths[id].size()):
			for n in m.lab.nodes:
				if Rect2(m.paths[id][i - 1], Vector2.ZERO).expand(m.paths[id][i]).grow(1).intersects(Rect2(n.pos, m.CARD).grow(-8)):
					bad += 1
	check(bad == 0, "nor on a messy one: %d, with %.1f corners a link" % [bad, bends / float(m.paths.size())])
	for n in m.lab.nodes:
		n.pos = neat[n.id]
	m.zoom_to(1.0, Vector2(360, 500), Vector2(360, 600))
	await shot("7c_close")
	m.fit()
	await wait()
	var t0 := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	print("INFO frame: %.1f ms, work %.1f ms" % [(Time.get_ticks_usec() - t0) / 60000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	var began := Time.get_ticks_usec()
	for i in 5:
		m.paths_key = 0
		m.laid = {}
		m.lay_wires()
	print("INFO laying every link: %.1f ms" % ((Time.get_ticks_usec() - began) / 5000.0))
	check(clash == 0, "no wire runs behind a card on the tidy board: %d" % clash)
	for p in ["goods", "menu", "relics"]:   # relics hang under the menu
		await press("tab", p)
		await shot("8_" + p)
	await press("tab", "menu")
	await press("mine")
	check(m.lab.hall == 2 and not m.testing, "back on my own board")
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/save_v1.json"))
	var f := FileAccess.open(DIR + "lab.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"saved_at": Time.get_unix_time_from_system() - 7200.0, "lab": old}))
	f.close()
	m.load_game()
	m.toast_t = 0.0
	await shot("9_oldsave")
	check(not m.notice.is_empty(), "an old save gets the news")
	await press("ok")
	check(m.notice.is_empty() and m.lab.hall > 5, "and starts with a Town Hall as far along")
	await press("tab", "menu")
	await press("tab", "settings")
	await shot("10a_settings")
	for k in m.SETTINGS:
		var was_ = m.opt(k[0])
		await press("set", k[0])
		check(m.opt(k[0]) != was_, "%s can be changed" % k[1])
	await shot("10b_changed")
	m.opts = {}
	m._read_opts()
	check(m.opt("rate") == 1 and not m.opt("night") and m.opt("awake"), "settings are kept")
	for k in m.SETTINGS:
		for i in 2 if k[0] == "rate" else 1:
			await press("set", k[0])
	var line_: String = m.backup()
	var back_: Dictionary = m.from_backup("  " + line_ + "\n")
	check(back_.lab.nodes.size() == m.lab.nodes.size() and m.from_backup("hello").is_empty() and m.from_backup(line_.left(200)).is_empty(), "a backup can be read back, and nonsense can't: %d letters" % line_.length())
	var coins_: float = m.lab.credits
	m.lab.credits = 0.0
	m.restoring = back_
	m.act("restore_yes")
	await wait()
	check(m.lab.credits >= coins_ * 0.999 and m.lab.nodes.size() == back_.lab.nodes.size(), "and it brings the game back")
	m.notice = []
	m.asking = ""
	await press("tab", "menu")
	await press("tab", "settings")
	await press("erase")
	await shot("10_erase")
	await press("ok")
	check(m.lab.hall > 5 and m.asking == "", "erasing asks first, and no means no")
	await press("erase")
	await press("erase_yes")
	check(m.lab.hall == 1 and m.lab.nodes.size() == 5 and m.lab.guide == 0 and m.lab.credits < 45.0, "yes starts over")
	m.load_game()
	check(m.lab.nodes.size() == 5 and m.lab.relics.is_empty(), "and it stays erased")
	await shot("11_fresh")
	await press("tab", "")
	await shot("12_skip")
	await drag(m.screen(m.out_port(m.first("deep_mine"))), mid(m.first("smelter")))
	check(m.lab.guide == 1, "the new game has its tutorial")
	await shot("12b_skip")
	await press("skip")
	check(m.lab.guide == -1 and not m.hits.any(func(h): return h.act == "skip"), "the tutorial can be skipped")
	await shot("13_skipped")
	if not m.past.is_empty():
		await press("undo")
	check(m.lab.guide == -1 and m.lab.links.is_empty(), "undo doesn't bring it back")
	m.save_game()
	m.load_game()
	check(m.lab.guide == -1, "and it stays skipped")
	print("DONE fails=", fails)
	quit(fails)
