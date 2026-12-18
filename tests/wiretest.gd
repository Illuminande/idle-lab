extends SceneTree
## Dev-only: drives the wiring prototype with fake touches, checks the results,
## and saves screenshots. Run off-screen: see tools/test.cmd.

var main
var fails := 0


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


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
	return n.pos - main.cam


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
	var out_of := func(n): return scr(n) + Vector2(NS.x, NS.y * 0.5)
	var mid_of := func(n): return scr(n) + NS * 0.5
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
	check(lab.combo(f) == 1.5, "forge resonance x1.5")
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
	check(main.sheet_open, "power panel opens")
	while lab.power_spare() > 0:
		tap(main.power_button(0, 1).get_center())
	check(lab.power_speed("mining") > 1.0, "mining overclocked to %.2f" % lab.power_speed("mining"))
	var cell0: int = lab.cells.uploading
	tap(main.power_button(2, 1).get_center())
	check(lab.cells.uploading == cell0, "no spare power refused (%s)" % main.toast)
	if out_dir != "":
		await shot(out_dir + "/02b_power.png")
	tap(main.power_button(0, -1).get_center())
	check(lab.power_spare() == 1, "took a cell back")
	for i in 5:
		tap(main.power_button(2, -1).get_center())
	check(lab.cells.uploading == 0, "cells never go below zero")
	var c1: float = lab.credits
	for i in 100:
		main._process(0.05)
	check(lab.credits == c1, "an unpowered uplink earns nothing")
	tap(main.power_button(2, 1).get_center())
	tap(Vector2(360, main.vs.y - 300))
	check(not main.sheet_open, "tapping outside closes the panel")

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
	tap(spot - main.cam)
	check(lab.links.size() == 2, "tapping a wire cuts it (%s)" % main.toast)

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
	print("DONE fails=%d" % fails)
	quit(1 if fails else 0)
