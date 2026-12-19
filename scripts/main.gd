extends Node2D
## Idle Lab: the board, the skill strip and the tabs.
## Drag a building to move it, drag from its glowing point onto another building to join
## them, tap a line to cut it, tap a building to open it, drag empty space to pan, drop a
## building on the tabs to remove it.

const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const Icons = preload("res://scripts/icons.gd")
const Trial = preload("res://scripts/trial.gd")
const Save = preload("res://scripts/save.gd")
const Look = preload("res://scripts/look.gd")
const Panels = preload("res://scripts/panels.gd")

const BAR_H := 98.0
const STRIP_H := 122.0
const TRAY_H := 128.0
const ZOOM_MIN := 0.12
const ZOOM_MAX := 1.4
const AUTOSAVE := 10.0
const NAV := [["build", "Build", "t_build"], ["plan", "Plan", "t_plan"], ["orders", "Orders", "t_orders"], ["relics", "Relics", "gem"], ["menu", "Menu", "t_menu"]]
const NS := Lab.NODE_SIZE
const PORT_R := 14.0
const PORT_HIT := 48.0
const WIRE_HIT := 46.0
const CUT_R := 46.0
const GRID := 40.0
const ROOF := 40.0         # room a building keeps above it for its roof
const LAND := 0.2          # seconds a building takes to drop into place
const PLAN_AT := 12        # total level that brings the planner
const GUIDE_H := 132.0
## The tutorial. _guide_done() says when each step is over, _guide_mark() draws the pointer.
const GUIDE := [
	"This Mine digs copper ore. Drag from its glowing point onto the Smelter.",
	"The Smelter makes bars. Drag from its point onto the Market to sell them.",
	"Gold is coming in. Open Build, pick Farming, and raise a Coppice.",
	"The Mine wants logs, and so does the Smelter. Drag the Coppice onto the outline, next to them both.",
	"Neighbours share by themselves, and both work half as fast again. Tap the Smelter to see what else it wants.",
	"Meet all three wants and it thrives. You can also double it here. Tap outside when you have seen it.",
	"Work earns levels, and levels bring new buildings and bonuses by themselves. Tap the rings at the top.",
	"People order goods and pay extra, often with a coffer. Open Orders.",
	"Cottages come at Trading 4. They buy four different goods, so every trade in the village ends up needing the others."]
const TAP_MOVE := 20.0
const COATS := [Color("#b98d74"), Color("#8aa394"), Color("#b5a582"), Color("#8e93b0"), Color("#b08a98"), Color("#a3a08f")]

const TEXT := Look.TEXT
const DIM := Look.DIM
const GOLD := Look.GOLD
const BAD := Look.BAD

## A sheet of the board that keeps its picture until told to draw again.
class Layer extends Node2D:
	var paint: Callable
	var key := []

	func _init(how: Callable) -> void:
		paint = how

	func _draw() -> void:
		paint.call(self)


var board := Node2D.new()       # moves and scales with the camera, behind everything drawn here
var lines := Layer.new(_lines)
var goods := Layer.new(_goods)
var ground := Layer.new(_floor)
var sheets := {}                # building id -> its Layer
var lab := Lab.new()
var font: Font
var cam := Vector2.ZERO      # world point at the top left of the screen
var zoom := 1.0
var panels := Panels.new(self)
var vs := Vector2(720, 1560)
var clock := 0.0
var inset_top := 0.0       # camera cutout
var inset_bottom := 0.0    # gesture bar
var top := BAR_H + STRIP_H # where the board starts
var tray := TRAY_H         # height of the build tray
var touches := {}          # finger index -> screen position
var save_dir := "user://"  # tests point this somewhere else
var save_t := 0.0
var paused_at := 0.0
var testing := false       # on a throwaway copy of the lab
var speed_up := 1
var glow := {}             # skill -> seconds of level-up glow left

var mode := ""          # "", "node", "wire", "pan", "tray", "strip", "guide", "panel", "fit", "pinch", "done"
var touch_idx := -1
var press_pos := Vector2.ZERO
var last := Vector2.ZERO
var finger := Vector2.ZERO
var held = null
var picked = null          # id of the line showing its cut button
var picked_at := Vector2.ZERO  # world point it was tapped at
var pulled := {}           # {a, b} of a line whose end has been pulled off
var grab_off := Vector2.ZERO
var moved := false

var toast := ""
var toast_t := 0.0
var toast_col := TEXT
var pops: Array = []    # {pos, t, s}
var flash := {}         # node id -> seconds of red flash left
var boxes := {}
var seen := {}            # what the board shows, worked out once per change of rates
var seen_stamp := -1
var seen_lab = null
var was_lifting := false
var seen_at := Vector2.ZERO  # where the building being dragged was then
var seen_round := 0       # goes up whenever `seen` is worked out again
var pop_t := 0.0
var trodden: Array = []   # paths between neighbours, followed live while one is dragged
var ways := {}            # line id -> its path, goods and colours
var advice := ""
var marks := {}           # tabs with something to do
var look_t := 0.0         # seconds until advice and marks are looked at again
var awake := 2.0
var icon_tex := {}
var landing := {}         # building id -> seconds until it hits the ground
var puffs: Array = []     # {pos, t}
var shake := 0.0
var practice := false     # the tutorial, on a works of its own
var tabs_seen := {}
var tabs_lab = null
var draw_ms := 0.0         # how long the last draw took, for the tests
var was_met := {}          # what each building paid or ran at when the current drag began


func _ready() -> void:
	font = ThemeDB.fallback_font
	ground.show_behind_parent = true
	add_child(ground)
	board.show_behind_parent = true
	add_child(board)
	board.add_child(lines)
	board.add_child(goods)
	boxes["sheet"] = _box(Look.SLAB)
	boxes["btn"] = _box(Look.WELL)
	boxes["btn_off"] = _box(Color("#271f11"))
	boxes["toast"] = _box(Look.WELL)
	boxes["badge"] = _box(GOLD)
	get_tree().quit_on_go_back = false
	_layout()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--saves="):  # the PC samples keep their own save
			save_dir = "user://%s/" % arg.trim_prefix("--saves=")
			DirAccess.make_dir_recursive_absolute(save_dir)
	load_game()


func _box(bg: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	return b


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back: close the panel, then the game
			if panels.open != "":
				panels.close()
			else:
				save_game()
				get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED:
			save_game()
			paused_at = now()
		NOTIFICATION_APPLICATION_RESUMED:
			if paused_at > 0.0 and not testing:
				_catch_up(now() - paused_at)
			paused_at = 0.0
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_game()


# ---------------- saving, time away, test mode ----------------

static func now() -> float:
	return Time.get_unix_time_from_system()


func save_path() -> String:
	return save_dir + "lab.json"


func save_game() -> void:
	save_t = 0.0
	if testing or not is_node_ready():
		return
	if not Save.write(save_path(), lab, now()):
		say("The lab couldn't be saved. Is the phone full?", BAD, 5.0)


func load_game() -> void:
	lab = Lab.new()
	var d: Dictionary = Save.read(save_path())
	if d.is_empty():
		lab.start()
		fit(lab.nodes + [{"pos": Vector2(40, 640)}])
		return
	lab.from_dict(d.lab)
	_catch_up(now() - float(d.get("saved_at", now())))
	if int(d.lab.get("v", 1)) < 4:
		if panels.open == "away":
			panels.after = "news"
		else:
			panels.open = "news"


func _catch_up(seconds: float) -> void:
	if seconds < 1.0:
		return
	var got: Dictionary = lab.offline(seconds)
	save_game()
	if seconds >= 60.0 and (got.credits > 0 or not got.levels.is_empty()):
		panels.away = got
		panels.open = "away"


func start_test() -> void:
	save_game()
	var copy = Lab.new()
	copy.from_dict(lab.to_dict())
	lab = copy
	testing = true
	speed_up = 1


func end_test() -> void:
	testing = false
	practice = false
	speed_up = 1
	panels.open = ""
	toast_t = 0.0
	load_game()


func panel_action(act: String, arg) -> void:
	var err := ""
	match act:
		"close":
			panels.close()
		"guide_on":
			start_test()
			practice = true
			lab = Lab.new()
			lab.start()
			panels.open = ""
			fit(lab.nodes + [{"pos": Vector2(40, 640)}])
		"tab":
			panels.tab = arg
		"buy":
			_buy(arg)
		"recipe":
			var n = lab.node_by_id(panels.node_id)
			if n and n.recipe != arg:
				var had: int = lab.links.size()
				err = lab.set_recipe(n, arg)
				if err == "" and lab.links.size() < had:
					say("%s now. Lines it had no use for were cut." % Lab.recipe_name(arg), GOLD, 4.0)
		"remove":
			if panels.sure_remove != arg:
				panels.sure_remove = arg
			else:
				var gone = lab.node_by_id(arg)
				var nm: String = lab.title(gone)
				panels.open = ""
				panels.sure_remove = -1
				picked = null
				say("%s removed (+%s gold)." % [nm, fmt(lab.scrap(gone))], GOLD)
				save_game()
		"grow":
			err = lab.upgrade(lab.node_by_id(arg))
			if err == "":
				landing[arg] = LAND * 0.5
		"grow_line":
			var line: Array = lab.line_of(lab.node_by_id(arg))
			err = lab.grow_line(lab.node_by_id(arg))
			if err == "":
				for i in line.size():
					landing[line[i].id] = LAND * 0.5 + i * 0.04
				say("The whole line does twice the work.", GOLD)
				save_game()
		"plan_item":
			panels.open = "plan"
			panels.plan_item = arg
		"plan_rate":
			panels.plan_rate = clampi(panels.plan_rate + arg, 0, Panels.RATES.size() - 1)
		"plan_shop":
			if lab.kind_open(arg) and (arg != "tavern" or Data.CHEER.has(panels.plan_item)):
				panels.plan_shop = arg
			else:
				err = "%s can't take this yet." % Lab.KINDS[arg].name
		"plan_build":
			var at := Vector2.ZERO
			for n in lab.nodes:
				at = Vector2(minf(at.x, n.pos.x), maxf(at.y, n.pos.y + 230)) if n != lab.nodes[0] else Vector2(n.pos.x, n.pos.y + 230)
			at = at.snapped(Vector2(GRID, GRID))
			var before: int = lab.nodes.size()
			err = lab.build_plan(panels.plan_item, panels.plan_per_min(), at, arg)
			if err == "":
				panels.open = ""
				fit(lab.nodes.slice(before))
				for i in range(before, lab.nodes.size()):
					landing[lab.nodes[i].id] = LAND + (i - before) * 0.07
				say("Built and joined. Now give them good neighbours.", GOLD, 5.0)
				save_game()
		"claim":
			var o: Dictionary = lab.claim(arg)
			if not o.is_empty():
				say("%s gold%s." % [fmt(o.gold), "" if o.coffer == "" else (" and an " if o.coffer == "coffer2" else " and a ") + Data.COFFERS[o.coffer].name.to_lower()], GOLD)
				save_game()
		"swap":
			lab.swap_order(arg)
		"coffer":
			panels.coffer = arg
			panels.prize = {}
		"open":
			var got: Dictionary = lab.open_coffer(arg)
			if not got.is_empty():
				got["box"] = arg
				panels.prize = got
				panels.prize_t = 0.7
				save_game()
		"open_all":
			panels.prize = lab.open_all(arg)
			panels.prize["box"] = arg
			panels.prize_t = 0.7
			save_game()
		"relic_pick":
			panels.relic = arg
		"relic":
			err = lab.toggle_relic(arg)
		"test_on":
			start_test()
		"sample":
			start_test()
			lab = Trial.works()
			panels.open = ""
			fit()
			say("A grown village. Menu takes you back to your own.", GOLD, 6.0)
		"test_off":
			end_test()
		"speed":
			speed_up = arg
		"jump":
			lab.advance(arg, 3600.0 if arg > 100000.0 else 300.0)
			say("Skipped ahead %s." % dur(arg), GOLD)
		"reset":
			if testing:
				err = "End the test first."
			elif not panels.sure_reset:
				panels.sure_reset = true
			else:
				Save.erase(save_path())
				panels.open = ""
				load_game()
				save_game()
	if err != "":
		say(err, BAD)


## Keeps the bars clear of the camera cutout and the gesture bar.
func _layout() -> void:
	vs = get_viewport_rect().size
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		if win.y > 0 and safe.size.y > 0:
			var k := vs.y / win.y
			inset_top = clampf(safe.position.y * k, 0, 180)
			# a three-button bar is about 100 tall at this scale
			inset_bottom = clampf((win.y - safe.end.y) * k, 0, 180)
	top = inset_top + BAR_H + STRIP_H
	tray = TRAY_H + inset_bottom


func say(text: String, col := TEXT, t := 2.6) -> void:
	toast = text
	toast_col = col
	toast_t = t


func _process(delta: float) -> void:
	clock += delta
	# smooth while you touch it, easy on the battery while you only watch
	awake -= delta
	Engine.max_fps = 60 if awake > 0.0 else 30
	_layout()
	lab.step(minf(delta, 0.25))
	if testing and speed_up > 1:
		lab.advance(minf(delta, 0.25) * (speed_up - 1))
	save_t += delta
	if save_t >= AUTOSAVE:
		save_game()
	for e in lab.events:
		if e.k == "level":
			glow[e.skill] = 1.6
			var t := "%s is level %d." % [Lab.SKILLS[e.skill].name, e.lv]
			if not e.new.is_empty():
				t += " New: %s." % ", ".join(e.new)
			for id in e.perks:
				t += " %s: %s." % [Lab.perk_name(id), Lab.perk_text(id)]
			if e.slot:
				t += " Another place for a relic is open."
			say(t, GOLD, 5.0 if not e.perks.is_empty() or e.slot or not e.new.is_empty() else 2.2)
		elif e.k == "relic":
			say("Relic found: %s. It is waiting in Relics." % Lab.RELICS[e.id].name, GOLD, 8.0)
			save_game()
		elif e.k == "order":
			say("The order of %s is filled. Collect it in Orders." % Data.ITEMS[e.item][0].to_lower(), GOLD, 5.0)
		elif e.k == "coffer":
			say("An expedition is back with %s %s." % ["an" if e.id == "coffer2" else "a", Data.COFFERS[e.id].name.to_lower()], GOLD, 5.0)
	lab.events.clear()
	for i in range(pops.size() - 1, -1, -1):
		pops[i].t += delta
		if pops[i].t > 1.0:
			pops.remove_at(i)
	_tick_landing(delta)
	_tick_guide()
	panels.prize_t -= delta
	look_t -= delta
	if look_t <= 0.0:
		look_t = 0.4
		advice = _advice()
		for x in NAV:
			marks[x[0]] = _wants_look(x[0])
		_tell_new_tabs()
	pop_t += delta
	if pop_t >= 1.5 and zoom > 0.4:
		for n in lab.nodes:
			if Lab.KINDS[n.kind].mode in ["market", "home"] and pops.size() < 12:
				var v := 0.0
				for key in lab.got_in.get(n.id, {}):
					v += lab.got_in[n.id][key] * lab.pay_each(n, key)
				if v > 0.0:
					pops.append({"pos": n.pos + Vector2(NS.x * 0.5, 0), "t": 0.0, "s": "+" + fmt(v * pop_t, true)})
		pop_t = 0.0
	for id in flash.keys():
		flash[id] -= delta
		if flash[id] <= 0:
			flash.erase(id)
	for k in glow.keys():
		glow[k] -= delta
		if glow[k] <= 0:
			glow.erase(k)
	toast_t -= delta
	_lay()
	queue_redraw()


# ---------------- weight ----------------

func _buzz(ms: int) -> void:
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


## Buildings come down one after another. Each hits with a thump, a shake and some dust.
func _tick_landing(delta: float) -> void:
	shake = maxf(0.0, shake - delta)
	for id in landing.keys():
		landing[id] -= delta
		if landing[id] <= 0.0:
			landing.erase(id)
			var n = lab.node_by_id(id)
			if n:
				shake = 0.16
				puffs.append({"pos": n.pos + Vector2(NS.x * 0.5, NS.y), "t": 0.0})
				_buzz(28)
	for i in range(puffs.size() - 1, -1, -1):
		puffs[i].t += delta * 2.4
		if puffs[i].t >= 1.0:
			puffs.remove_at(i)


# ---------------- the tutorial ----------------

func guide_space() -> float:
	return GUIDE_H + 14.0 if lab.guide >= 0 else 0.0


func _guide_card() -> Rect2:
	return Rect2(12, vs.y - tray - GUIDE_H - 8, vs.x - 24, GUIDE_H)


func _guide_button() -> Rect2:
	var r := _guide_card()
	return Rect2(r.end.x - 124, r.end.y - 58, 112, 48)


func _first(kind: String):
	var out = null
	for n in lab.nodes:
		if n.kind == kind and (out == null or n.id < out.id):
			out = n
	return out


func _guide_done(step: int) -> bool:
	var f = _first("forge")
	match step:
		0: return f != null and lab.feeders(f) > 0
		1: return lab.links.any(func(l): return lab.node_by_id(l.a).kind == "forge" and lab.node_by_id(l.b).kind == "uplink")
		2: return lab.count("coppice") > 0
		3: return mode != "node" and f != null and lab.lanes.any(func(l): return l.b == f.id) and lab.lanes.any(func(l): return lab.node_by_id(l.b).kind == "vein")
		4: return panels.open == "node"
		5: return panels.open != "node"
		6: return panels.open == "skills"
		7: return panels.open == "orders"
	return false


func _tick_guide() -> void:
	if lab.guide < 0:
		return
	while lab.guide < GUIDE.size() - 1 and _guide_done(lab.guide):
		lab.guide += 1
		_buzz(15)


func end_guide() -> void:
	if practice:
		end_test()
		say("Back at your own works.", GOLD)
		return
	lab.guide = -1
	save_game()


## The free place nearest to the coppice that is next to both the mine and the smelter.
func _guide_spot():
	var f = _first("forge")
	var a = _first("vein")
	var c = _first("coppice")
	var mid: Vector2 = ((a.pos + f.pos) * 0.5 + Vector2(-160, 120)).snapped(Vector2(GRID, GRID))
	var best = null
	for x in range(-10, 11):
		for y in range(-10, 11):
			var at := mid + Vector2(x, y) * GRID
			if (best == null or at.distance_to(mid) < best.distance_to(mid)) and not _taken(at, c) and Lab.beside({"pos": at}, a) and Lab.beside({"pos": at}, f):
				best = at
	return best


## Points at what to touch next. Works out where that is from what is on the board.
func _guide_mark() -> void:
	var f = _first("forge")
	var u = _first("uplink")
	if f == null or u == null or _first("vein") == null:
		return
	var board_free: bool = panels.open == ""
	match lab.guide:
		0:
			if board_free:
				_ghost(screen(lab.out_port(_first("vein"))), screen(lab.in_port(f)))
		1:
			if board_free:
				_ghost(screen(lab.out_port(f)), screen(lab.in_port(u)))
		2:
			if board_free:
				_ring(nav_rect(0))
			elif panels.open == "build":
				for h in panels.hits:
					if h.act == "tab" and h.arg == "farming" and panels.tab != "farming" or h.act == "buy" and h.arg == "coppice":
						_ring(h.rect)
		3:
			var spot = _guide_spot()
			var c = _first("coppice")
			if board_free and c and spot != null:
				var r := Rect2(screen(spot), NS * zoom)
				draw_rect(r, Color(GOLD, 0.12 + 0.1 * absf(sin(clock * 3.0))))
				draw_rect(r, GOLD, false, 4.0)
				if mode != "node":
					_ghost(screen(c.pos + NS * 0.5), r.get_center())
		4:
			if board_free:
				_ring(Rect2(screen(f.pos), NS * zoom))
		6:
			_ring(Rect2(16, top - 124, 3 * (vs.x - 32) / Lab.SKILLS.size(), 112))
		7:
			for i in nav().size():
				if nav()[i][0] == "orders":
					_ring(nav_rect(i))


func _ring(r: Rect2) -> void:
	draw_rect(r.grow(4 + 5 * absf(sin(clock * 4.0))), GOLD, false, 5.0)


## A fingertip that keeps showing the drag.
func _ghost(a: Vector2, b: Vector2) -> void:
	if mode != "" and mode != "done":
		return
	var t := fmod(clock, 1.8) / 1.3
	var at := a.lerp(b, smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0)))
	draw_line(a, at, Color(GOLD, 0.8), 5.0)
	draw_circle(at, 26, Color(TEXT, 0.35))
	draw_circle(at, 15, TEXT)


func _guide_draw() -> void:
	if lab.guide < 0 or panels.open in ["away", "news"]:
		return
	_guide_mark()
	var r := _guide_card()
	draw_rect(r, Look.WELL)
	draw_rect(Rect2(r.position, Vector2(8, r.size.y)), GOLD)
	var t: String = GUIDE[lab.guide]
	if lab.guide == 2 and lab.credits < lab.cost("coppice"):
		t = "Gold is coming in. A Coppice costs %s, so give it a moment." % fmt(lab.cost("coppice"))
	var rows := wrap_text(t, 22, r.size.x - 48)
	for i in rows.size():
		text(r.position + Vector2(28, 34 + i * 29), rows[i], 22, TEXT)
	text(Vector2(r.position.x + 28, r.end.y - 18), "%d of %d" % [lab.guide + 1, GUIDE.size()], 18, DIM)
	var b := _guide_button()
	var last_one: bool = lab.guide == GUIDE.size() - 1
	if last_one:
		draw_rect(b, GOLD)
	big(Vector2(b.position.x, b.position.y + 14), "Done" if last_one else "Skip", 21, Look.INK if last_one else DIM, 1, b.size.x)


# ---------------- tabs ----------------

## Only the tabs that are of use yet.
func nav() -> Array:
	return NAV.filter(func(x): return _tab_open(x[0]))


func _tab_open(id: String) -> bool:
	match id:
		"plan":
			return lab.guide < 0 and lab.total_level() >= PLAN_AT
		"orders":
			return lab.guide < 0 or lab.guide >= 7
		"relics":
			return not lab.relics.is_empty()
	return true


func _tell_new_tabs() -> void:
	var now_open := {}
	for x in nav():
		now_open[x[0]] = true
	if tabs_lab == lab and now_open.has("plan") and not tabs_seen.has("plan"):
		say("Plan is open. Pick a good, and it builds every step of it for you.", GOLD, 7.0)
	tabs_seen = now_open
	tabs_lab = lab


# ---------------- input ----------------

func _input(e: InputEvent) -> void:
	awake = 2.0
	if e is InputEventScreenTouch:
		var p: Vector2 = make_input_local(e).position
		if e.pressed:
			touches[e.index] = p
			if touches.size() == 2 and mode in ["", "node", "wire", "pan", "done"] and panels.open == "" and p.y > top and p.y < vs.y - tray:
				_drop_held()
				mode = "pinch"
			elif touches.size() == 1:
				_press(e.index, p)
		else:
			touches.erase(e.index)
			if mode in ["pinch", "done"]:
				mode = "" if touches.is_empty() else "done"  # the finger left over does nothing
				touch_idx = -1
			elif e.index == touch_idx:
				_release(p)
	elif e is InputEventScreenDrag:
		var p: Vector2 = make_input_local(e).position
		if mode == "pinch" and touches.size() >= 2 and touches.has(e.index):
			var ks := touches.keys()
			var a0: Vector2 = touches[ks[0]]
			var b0: Vector2 = touches[ks[1]]
			touches[e.index] = p
			var a1: Vector2 = touches[ks[0]]
			var b1: Vector2 = touches[ks[1]]
			_zoom_to(zoom * a1.distance_to(b1) / maxf(1.0, a0.distance_to(b0)), (a0 + b0) * 0.5, (a1 + b1) * 0.5)
		else:
			if touches.has(e.index):
				touches[e.index] = p
			if e.index == touch_idx:
				_drag(p)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var p: Vector2 = make_input_local(e).position
		_zoom_to(zoom * (1.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.9), p, p)


## World position of a screen point.
func world(p: Vector2) -> Vector2:
	return p / zoom + cam


## Screen position of a world point.
func screen(w: Vector2) -> Vector2:
	return (w - cam) * zoom


## Zooms so that whatever was under `from` ends up under `to`.
func _zoom_to(z: float, from: Vector2, to: Vector2) -> void:
	var w := world(from)
	zoom = clampf(z, ZOOM_MIN, ZOOM_MAX)
	cam = w - to / zoom
	_clamp_cam()


func _clamp_cam() -> void:
	cam = cam.clamp(Vector2(-6000, -6000), Vector2(14000, 60000))


## Zooms and centres so every machine is in view.
func fit(some: Array = lab.nodes) -> void:
	if some.is_empty():
		return
	var r := Rect2(some[0].pos, NS)
	for n in some:
		r = r.merge(Rect2(n.pos, NS))
	r = r.grow(50)
	var area := Rect2(0, top, vs.x, vs.y - top - tray)
	zoom = clampf(minf(area.size.x / r.size.x, area.size.y / r.size.y), ZOOM_MIN, 1.0)
	cam = r.get_center() - area.get_center() / zoom
	_clamp_cam()


func fit_button() -> Rect2:
	return Rect2(vs.x - 84, vs.y - tray - 84 - guide_space(), 68, 68)


func _drop_held() -> void:
	_put_back()
	if mode == "node" and held and moved:
		held.pos = held.pos.snapped(Vector2(GRID, GRID))
		lab.dirty = true
	held = null


## A pulled line that found no new home goes back where it was.
func _put_back() -> void:
	if pulled.is_empty():
		return
	var a = lab.node_by_id(pulled.a)
	var b = lab.node_by_id(pulled.b)
	if a and b and lab.can_link(a, b) == "":
		lab.link(a, b)
	pulled = {}


func cut_button() -> Vector2:
	var at := screen(picked_at) - Vector2(0, CUT_R + 44)
	return at.clamp(Vector2(CUT_R + 10, top + CUT_R + 10), Vector2(vs.x - CUT_R - 10, vs.y - tray - CUT_R - 10))


func _cut(id: int) -> void:
	lab.unlink(id)
	picked = null
	say("Line cut.", DIM, 1.4)


func _press(idx: int, p: Vector2) -> void:
	touch_idx = idx
	press_pos = p
	last = p
	finger = p
	moved = false
	held = null
	if lab.guide >= 0 and not panels.open in ["away", "news"] and _guide_card().has_point(p):
		mode = "guide"
		return
	if p.y < top:
		mode = "strip"
		return
	if p.y >= vs.y - tray:
		mode = "tray"
		return
	if panels.open != "":
		mode = "panel"
		return
	if fit_button().has_point(p):
		mode = "fit"
		return
	if picked != null:
		if p.distance_to(cut_button()) < CUT_R + 10:
			mode = "cut"
			return
	var wp := world(p)
	var n = port_at(wp)
	if n:
		mode = "wire"
		held = n
		return
	n = in_port_at(wp)
	if n and lab.feeders(n) > 0 and wp.x < n.pos.x + 22:
		mode = "pull"  # the end of a line: drag it off, or tap it
		held = n
		return
	n = node_at(wp)
	if n:
		mode = "node"
		held = n
		grab_off = n.pos - wp
		was_met.clear()
		for q in lab.nodes:
			was_met[q.id] = lab.bonus(q)
		lab.nodes.erase(n)
		lab.nodes.append(n)  # bring to front
		if sheets.has(n.id):
			board.move_child(sheets[n.id], -1)
		return
	mode = "pan"


func _drag(p: Vector2) -> void:
	finger = p
	if p.distance_to(press_pos) > TAP_MOVE:
		moved = true
	match mode:
		"pull":
			if moved:
				var l = _line_into(held)
				pulled = {"a": l.a, "b": l.b}
				lab.unlink(l.id)
				held = lab.node_by_id(l.a)
				picked = null
				mode = "wire"
		"node":
			if moved:
				# it jumps from cell to cell under the finger
				var at: Vector2 = (world(p) + grab_off).snapped(Vector2(GRID, GRID))
				if at != held.pos:
					held.pos = at
					_buzz(6)
		"pan":
			if moved:
				cam -= (p - last) / zoom
				_clamp_cam()
	last = p


## The line a pull takes: the picked one if it ends here, else the newest.
func _line_into(n: Dictionary) -> Dictionary:
	var out := {}
	for l in lab.links:
		if l.b == n.id:
			out = l
			if l.id == picked:
				break
	return out


func _release(p: Vector2) -> void:
	var wp := world(p)
	if not moved and mode != "pan" and mode != "pull" and mode != "cut":
		picked = null
	match mode:
		"cut":
			if picked != null and p.distance_to(cut_button()) < CUT_R + 24:
				_cut(picked)
		"guide":
			if not moved and _guide_button().grow(8).has_point(p):
				end_guide()
		"strip":
			if not moved and p.y >= inset_top + BAR_H:
				panels.show("skills")
		"panel":
			if not moved:
				panels.tap(p)
		"fit":
			if not moved:
				fit()
		"tray":
			if not moved:
				var tabs := nav()
				for i in tabs.size():
					if nav_rect(i).has_point(p):
						panels.show(tabs[i][0])
						break
		"wire":
			var t = node_at(wp)
			if t == null:
				t = in_port_at(wp)
			if t and t.id != held.id:
				var err: String = lab.can_link(held, t)
				if err != "":
					say(err, BAD)
					flash[t.id] = 0.6
					_put_back()
				else:
					pulled = {}
					lab.link(held, t)
					say("%s now feeds %s." % [lab.title(held), lab.title(t)], _out_col(held), 1.6)
			elif not pulled.is_empty():
				say("Line cut.", DIM, 1.4)
			elif not moved:
				say("Drag from the glowing point onto another building.", DIM)
		"node":
			if not moved:
				panels.node_id = held.id
				panels.sure_remove = -1
				panels.open = "node"
			elif p.y >= vs.y - tray:
				var nm: String = lab.title(held)
				var r: float = lab.scrap(held)
				say("%s torn down (+%s gold)." % [nm, fmt(r)], GOLD)
			else:
				if _taken(held.pos, held):  # never on top of another
					held.pos = free_spot(held.pos, Vector2(GRID, GRID), held)
				landing[held.id] = LAND * 0.3
				lab.dirty = true
				var joined: bool = _join_beside(held)
				lab.solve()
				_say_neighbours(joined)
		"pan", "pull":
			if not moved:
				_pick(wp)
	pulled = {}
	mode = ""
	held = null
	touch_idx = -1


## A building with no lines yet, set down beside one that trades with it, joins up by itself.
func _join_beside(n: Dictionary) -> bool:
	if lab.links.any(func(l): return l.a == n.id or l.b == n.id):
		return false
	var did := false
	for q in lab.nodes.duplicate():
		if not Lab.beside(n, q):
			continue
		for p in [[n, q], [q, n]]:
			if Lab.KINDS[p[0].kind].mode == "craft" and Lab.KINDS[p[1].kind].mode == "craft" and Data.RECIPES[p[1].recipe].in.has(Data.RECIPES[p[0].recipe].out) and lab.can_link(p[0], p[1]) == "":
				lab.link(p[0], p[1])
				did = true
	return did


## After a move: who is better off for it.
func _say_neighbours(joined: bool) -> void:
	var up := []
	for n in lab.nodes:
		if lab.bonus(n) > was_met.get(n.id, 1.0) + 0.01:
			up.append(n)
	if up.is_empty():
		if joined:
			say("%s joined up with its neighbour." % lab.title(held), GOLD)
		return
	up.sort_custom(func(a, b): return lab.bonus(a) / was_met.get(a.id, 1.0) > lab.bonus(b) / was_met.get(b.id, 1.0))
	var names := up.slice(0, 3).map(func(n): return "%s x%s" % [lab.title(n), mult(lab.bonus(n))])
	say("%s: %s." % ["Good neighbours" if not lab.thriving(up[0]) else "Thriving", ", ".join(names)], GOLD, 4.0)
	_buzz(20)


func _buy(kind: String) -> void:
	var c := lab.cost(kind)
	if lab.credits < c:
		say("You need %s gold for %s." % [fmt(c), Lab.a_name(kind)], BAD)
		return
	var taught: bool = lab.guide == 2 and kind == "coppice"
	# the tutorial has you move this one yourself, so it starts out of reach
	var n = lab.buy(kind, free_spot(Vector2(80, 1080)) if taught else free_spot())
	if n == null:
		return
	if taught:
		fit()
	panels.open = ""
	landing[n.id] = LAND
	if Lab.has_out(n) or kind in ["uplink", "guildhall", "library", "tavern", "cottage"]:
		say("%s stands. Join it, or set it beside those it trades with." % lab.title(n), Color(Lab.SKILLS[Lab.KINDS[kind].skill].col), 2.8)


func _taken(at: Vector2, skip = null) -> bool:
	var r := Rect2(at, NS).grow_individual(0, ROOF, 0, ROOF)
	return lab.nodes.any(func(n): return n != skip and r.intersects(Rect2(n.pos, NS)))


## The open spot nearest to a place, the middle of the screen if none is given.
func free_spot(near = null, pace := Vector2(80, 80), skip = null) -> Vector2:
	var centre: Vector2 = near if near != null else world(Vector2(vs.x * 0.5, (top + vs.y - tray - guide_space()) * 0.5)) - NS * 0.5
	for ring in 40:
		var best = null
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var at: Vector2 = (centre + Vector2(x, y) * pace).snapped(Vector2(GRID, GRID))
				if best != null and at.distance_to(centre) >= best.distance_to(centre):
					continue
				if not _taken(at, skip):
					best = at
		if best != null:
			return best
	return centre.snapped(Vector2(GRID, GRID))


# ---------------- hit tests (world space) ----------------

func node_at(wp: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		if Rect2(lab.nodes[i].pos, NS).has_point(wp):
			return lab.nodes[i]
	return null


func port_at(wp: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		var n = lab.nodes[i]
		if Lab.has_out(n) and wp.distance_to(lab.out_port(n)) < minf(PORT_HIT / zoom, 76.0):
			return n
	return null


func in_port_at(wp: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		var n = lab.nodes[i]
		if Lab.has_in(n) and wp.distance_to(lab.in_port(n)) < minf(PORT_HIT / zoom, 76.0):
			return n
	return null


## Lines near a point, nearest first.
func wires_at(wp: Vector2) -> Array:
	var near := []
	for l in lab.links:
		var pts := wire_points(l)
		var d := INF
		for i in range(pts.size() - 1):
			d = minf(d, wp.distance_to(Geometry2D.get_closest_point_to_segment(wp, pts[i], pts[i + 1])))
		if d < WIRE_HIT / zoom:
			near.append([d, l.id])
	near.sort_custom(func(a, b): return a[0] < b[0])
	return near.map(func(x): return x[1])


## Picks the line under a tap. Tapping again where lines run together picks the next one.
func _pick(wp: Vector2) -> void:
	var near := wires_at(wp)
	if near.is_empty():
		picked = null
		return
	picked = near[(near.find(picked) + 1) % near.size()]
	picked_at = wp


func nav_rect(i: int) -> Rect2:
	var many := nav().size()
	var w := (vs.x - 30.0 - 10.0 * (many - 1)) / many
	return Rect2(15 + i * (w + 10), vs.y - tray + 12, w, 104)


# ---------------- wires ----------------

func wire_points(l: Dictionary) -> PackedVector2Array:
	return Look.trace(lab.out_port(lab.node_by_id(l.a)), lab.in_port(lab.node_by_id(l.b)), Lab.STUB)


# ---------------- drawing ----------------

func _draw() -> void:
	var began := Time.get_ticks_usec()
	_paint()
	draw_ms = (Time.get_ticks_usec() - began) / 1000.0


## Brings the board's layers up to date, redrawing only those that changed.
func _lay() -> void:
	_see()
	var band := 0 if zoom <= 0.3 else 1 if zoom <= 0.4 else 2 if zoom < 0.5 else 3
	board.position = -cam * zoom + (Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake * 40.0 if shake > 0.0 else Vector2.ZERO)
	board.scale = Vector2(zoom, zoom)
	var lift: bool = mode == "node" and moved
	if ground.key != [cam, zoom, vs, lift]:
		ground.key = [cam, zoom, vs, lift]
		ground.queue_redraw()
	if lines.key != [seen_round, band]:
		lines.key = [seen_round, band]
		lines.queue_redraw()
	goods.visible = zoom > 0.28
	if goods.visible:
		goods.queue_redraw()
	var here := {}
	for n in lab.nodes:
		here[n.id] = true
		if not sheets.has(n.id):
			sheets[n.id] = Layer.new(_node.bind(n.id))
			board.add_child(sheets[n.id])
		var sheet: Layer = sheets[n.id]
		var v: Dictionary = seen[n.id]
		var lifted: bool = held != null and held.id == n.id and mode == "node" and moved
		var up: float = landing.get(n.id, 0.0) / LAND  # 1 high above the floor, 0 down
		var big_ := 1.0 + 0.45 * minf(up, 1.0) * minf(up, 1.0)
		sheet.visible = up <= 1.0
		sheet.scale = Vector2(big_, big_)
		sheet.position = n.pos - NS * (big_ - 1.0) * 0.5 - (Vector2(0, 50) * up if up > 0.0 else Vector2.ZERO)
		var key := [lab.stamp, band, mode == "wire", lifted, flash.has(n.id), v.note, v.title, n.recipe, n.tier, lab.get_instance_id()]
		if sheet.key != key:
			sheet.key = key
			sheet.queue_redraw()
	if sheets.size() > here.size():
		for id in sheets.keys():
			if not here.has(id):
				sheets[id].queue_free()
				sheets.erase(id)


func _lines(g: CanvasItem) -> void:
	var thin := 1.0 / clampf(zoom / 0.4, 0.5, 1.0)
	for id in ways:
		g.draw_polyline(ways[id].pts, Look.PATH, 30.0)
	for l in trodden:
		var e := lane_ends(l)
		g.draw_line(e[0], e[1], Look.PATH, 44.0)
		var mid: Vector2 = (e[0] + e[1]) * 0.5
		g.draw_circle(mid, 19, GOLD if l.rate > 0.0 else Look.WELL)
		g.draw_circle(mid, 16, Look.INK)
		icon_on(g, Panels.good_icon(l.item), mid - Vector2(10, 10), 2.5, Panels.good_col(l.item))
	for id in ways:
		g.draw_polyline(ways[id].pts, Look.INK, 9.0 * thin, zoom > 0.4)
	for l in lab.links:
		if not ways.has(l.id) or not seen.has(l.b):
			continue
		# lines into a thriving building are lit; idle ones go dull
		var way: Dictionary = ways[l.id]
		var col: Color = way.col
		var lit: bool = seen[l.b].step
		if way.total < 1e-6:
			col = col.lerp(Look.WELL, 0.65)
		g.draw_polyline(way.pts, col if lit else col.darkened(0.22), (5.0 if lit else 3.5) * thin, zoom > 0.4)


## Goods on the move, closer together the more there are.
func _goods(g: CanvasItem) -> void:
	var view := Rect2(cam, vs / zoom).grow(60)
	for id in ways:
		var way: Dictionary = ways[id]
		if way.total < 1e-6 or not view.intersects(way.box):
			continue
		for i in way.count:
			var at := Look.along(way.pts, fposmod(clock * 95.0 / way.long + float(i) / way.count, 1.0))
			var back := Look.along(way.pts, fposmod(clock * 95.0 / way.long + float(i) / way.count - 0.01, 1.0)).x > at.x + 0.1
			_walker(g, at, i + id, way.cols[i % way.cols.size()], back)
	for l in trodden:
		if l.rate > 0.0:
			var e := lane_ends(l)
			if not view.has_point(e[0]):
				continue
			var t := fposmod(clock * 0.45 + l.a * 0.37 + l.b * 0.21, 2.0)
			var home: bool = t > 1.0
			_walker(g, e[0].lerp(e[1], t if not home else 2.0 - t), l.a, Panels.good_col(l.item).lightened(0.35) if not home else Color.TRANSPARENT, (e[1].x < e[0].x) != home)
	if zoom > 0.4:
		for n in lab.nodes:
			var from := Look.chimney(Lab.KINDS[n.kind].body, NS.x)
			if from == Vector2.INF or lab.run.get(n.id, 0.0) <= 0.0 or landing.has(n.id) or not view.has_point(n.pos):
				continue
			for i in 3:
				var t := fposmod(clock * 0.35 + i / 3.0 + n.id * 0.17, 1.0)
				g.draw_circle(n.pos + from + Vector2(sin((t + n.id) * 5.0) * 6.0 + t * 14.0, -t * 44.0), 5.0 + t * 8.0, Color(DIM, 0.22 * (1.0 - t)))


## Someone on foot with a bundle.
func _walker(g: CanvasItem, at: Vector2, who: int, bundle: Color, left := false) -> void:
	var step := int(clock * 6.0 + who) % 2
	var coat: Color = COATS[posmod(who, COATS.size())]
	icon_on(g, "walk1" if step == 0 else "walk2", at - Vector2(14, 34), 4.0, coat)
	if bundle.a > 0.0:
		g.draw_rect(Rect2(at + Vector2(4 if left else -18, -28), Vector2(14, 14)), bundle)


## The two ends of the short path between neighbours.
func lane_ends(l: Dictionary) -> Array:
	var a := Rect2(lab.node_by_id(l.a).pos, NS)
	var b := Rect2(lab.node_by_id(l.b).pos, NS)
	var out := [Vector2.ZERO, Vector2.ZERO]
	for i in 2:  # across, then down
		var lo := maxf(a.position[i], b.position[i])
		var hi := minf(a.end[i], b.end[i])
		if hi >= lo:
			out[0][i] = (lo + hi) * 0.5
			out[1][i] = (lo + hi) * 0.5
		else:
			out[0][i] = hi if a.position[i] < b.position[i] else lo
			out[1][i] = lo if a.position[i] < b.position[i] else hi
	return out


func _paint() -> void:
	_see()
	draw_set_transform(-cam * zoom, 0.0, Vector2(zoom, zoom))
	if picked != null:
		if ways.has(picked):
			draw_polyline(ways[picked].pts, TEXT, 8.0 / minf(zoom, 1.0), true)
		else:
			picked = null
	if mode == "wire" and held:
		_loose_wire()

	for n in lab.nodes:
		if Lab.has_out(n) and seen[n.id].outs == 0:  # still waiting for a line
			var wait := 0.5 + 0.5 * sin(clock * 5.0)
			draw_circle(lab.out_port(n), PORT_R + 4 + wait * 8, Look.INK)
			draw_circle(lab.out_port(n), PORT_R - 1 + wait * 5, seen[n.id].col)
	if held and mode == "node" and moved:
		_reach()

	for d in puffs:
		for i in 8:
			var side := (i - 3.5) / 3.5
			var at: Vector2 = d.pos + Vector2(side * (NS.x * 0.5 + 60 * d.t), -14 * d.t * (2 - absf(side)))
			draw_rect(Rect2(at - Vector2(7, 7) * (1.0 - d.t), Vector2(14, 14) * (1.0 - d.t)), Color(DIM, 0.7 * (1.0 - d.t)))
	for p in pops:
		var a: float = 1.0 - p.t
		Look.big(self, p.pos + Vector2(-60, -34 - p.t * 46), p.s, 26, Color(GOLD, a), 1, 120)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if picked != null and mode in ["", "cut", "done"]:
		var at := cut_button()
		draw_circle(at, CUT_R + 4, Look.INK)
		draw_circle(at, CUT_R, BAD)
		big(at - Vector2(CUT_R, 13), "Cut", 26, Look.INK, 1, CUT_R * 2)
	_fit_button()
	if panels.open == "" and mode in ["", "pan"] and lab.guide < 0:
		_hint()
	_top_bar()
	_tray()
	panels.draw()
	_guide_draw()
	if toast_t > 0 and toast != "":
		_toast()


## Gathers what the board needs to know about each building. Only redone after a change.
func _see() -> void:
	if lab.dirty:
		lab.solve()
	var lifting: bool = mode == "node" and moved
	if seen_lab == lab and seen_stamp == lab.stamp and seen.size() == lab.nodes.size() and ways.size() == lab.links.size() and lifting == was_lifting and (not lifting or held.pos == seen_at):
		return
	seen_stamp = lab.stamp
	seen_lab = lab
	was_lifting = lifting
	seen_at = held.pos if lifting else Vector2.ZERO
	seen_round += 1
	seen = {}
	var counts := {}
	var order := lab.nodes.duplicate()
	order.sort_custom(func(a, b): return a.id < b.id)
	for n in order:
		counts[n.kind] = counts.get(n.kind, 0) + 1
		seen[n.id] = {"title": "%s %s" % [Lab.KINDS[n.kind].name, Lab.roman(counts[n.kind])], "outs": 0, "step": lab.thriving(n), "col": DIM, "note": ""}
		if lab.bonus(n) > 1.04:
			seen[n.id].note = "%sx%s" % ["thriving " if lab.thriving(n) else "", mult(lab.bonus(n))]
		var o: Array = lab.offers(n)
		if not o.is_empty():
			seen[n.id].col = Panels.good_col(o[0])
	trodden = lab.lanes
	if lifting:  # what it would share from here
		trodden = lab.find_lanes()
		for l in trodden:
			l.rate = 1.0
	for l in trodden:
		seen[l.a].outs += 1
	ways = {}
	for l in lab.links:
		seen[l.a].outs += 1
		var pts := wire_points(l)
		var box := Rect2(pts[0], Vector2.ZERO)
		for q in pts:
			box = box.expand(q)
		var flow: Dictionary = lab.carry.get(l.id, {})
		var total := 0.0
		var most := ""
		var cols := []
		for key in flow:
			total += flow[key]
			cols.append(Panels.good_col(key).lightened(0.35))
			if most == "" or flow[key] > flow[most]:
				most = key
		var ln: float = maxf(60.0, lab.wire_len(l))
		ways[l.id] = {"pts": pts, "box": box.grow(1), "total": total, "cols": cols, "long": ln, "count": clampi(ceili(sqrt(total) * ln / 190.0), 1, 6),
			"col": Panels.good_col(most) if most != "" else _out_col(lab.node_by_id(l.a))}


func _out_col(n: Dictionary) -> Color:
	return seen[n.id].col if seen.has(n.id) else DIM


## One line of advice, for whatever most needs doing.
func _advice() -> String:
	if lab.orders.any(func(o): return o.got >= o.need):
		return "An order is filled. Collect it in Orders."
	for k in Lab.SKILLS:
		if lab.skill_open(k) and not lab.nodes.any(func(n): return Lab.KINDS[n.kind].skill == k):
			return "%s is open. Raise its first building%s." % [Lab.SKILLS[k].name, ", or let Plan do it" if _tab_open("plan") else ""]
	var looked := {}
	for n in lab.nodes:
		if Lab.KINDS[n.kind].mode != "market" or looked.has(n.id) or lab.feeders(n) == 0:
			continue
		for q in lab.line_of(n):
			looked[q.id] = true
		if lab.credits >= lab.line_cost(n):
			return "You can double the line into %s. Tap it." % lab.title(n)
	return ""


func _hint() -> void:
	var t := advice
	if t != "":
		var w: float = font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 36
		var r := Rect2(16, vs.y - tray - 58, minf(w, vs.x - 116), 42)
		draw_rect(r, Look.SLAB)
		text(r.position + Vector2(18, 28), t, 20, TEXT, 0, r.size.x - 24)


## Dark grass with a few tufts. The cells that buildings snap to show while you drag.
func _floor(g: CanvasItem) -> void:
	g.draw_rect(Rect2(Vector2.ZERO, vs), Look.ROOM)
	if zoom < 0.4:
		return  # too fine to see from up here
	var view := Rect2(cam, vs / zoom)
	if mode == "node" and moved:
		var x := snappedf(view.position.x, GRID)
		while x < view.end.x:
			g.draw_line(Vector2((x - cam.x) * zoom, 0), Vector2((x - cam.x) * zoom, vs.y), Color(Look.JOINT, 0.8), 1.5)
			x += GRID
		var y := snappedf(view.position.y, GRID)
		while y < view.end.y:
			g.draw_line(Vector2(0, (y - cam.y) * zoom), Vector2(vs.x, (y - cam.y) * zoom), Color(Look.JOINT, 0.8), 1.5)
			y += GRID
	for cy in range(floori(view.position.y / 110.0), ceili(view.end.y / 110.0)):
		for cx in range(floori(view.position.x / 110.0), ceili(view.end.x / 110.0)):
			var h := hash(Vector2i(cx, cy))
			var at := (Vector2(cx * 110.0 + h % 90, cy * 110.0 + (h >> 8) % 90) - cam) * zoom
			var s := (5.0 + (h >> 16) % 4) * zoom
			if h % 7 == 0:
				g.draw_circle(at, s, Look.JOINT.lightened(0.05))
				continue
			for b in [-1.0, 0.0, 1.0]:
				g.draw_line(at + Vector2(b * s * 0.8, 0), at + Vector2(b * s * 1.5, -s * (2.0 - absf(b) * 0.6)), Look.JOINT, 2.5 * zoom)


func _loose_wire() -> void:
	var from: Vector2 = lab.out_port(held)
	var col := _out_col(held)
	var t = node_at(world(finger))
	if t == null:
		t = in_port_at(world(finger))
	var to := world(finger)
	if t and t.id != held.id:
		if lab.can_link(held, t) != "":
			col = BAD
		else:
			to = lab.in_port(t)
	var pts := Look.trace(from, to, Lab.STUB)
	draw_polyline(pts, Look.INK, 11.0, true)
	draw_polyline(pts, col, 4.5, true)
	draw_circle(to, 12, Look.INK)
	draw_circle(to, 7, col)


## While you move a building: a glow round everyone it would share with from here.
func _reach() -> void:
	var lit := {}
	for l in trodden:
		if l.a == held.id:
			lit[l.b] = true
		elif l.b == held.id:
			lit[l.a] = true
	for id in lit:
		draw_rect(Rect2(lab.node_by_id(id).pos, NS).grow(8), GOLD, false, 5.0)
	# and, dimly, whoever it could
	for n in lab.nodes:
		if n.id != held.id and not lit.has(n.id) and (Lab.helps(held, n) or Lab.helps(n, held)):
			draw_rect(Rect2(n.pos, NS).grow(8), Color(GOLD, 0.35), false, 3.0)


func _node(g: CanvasItem, id: int) -> void:
	var n = lab.node_by_id(id)
	if n == null or not seen.has(id):
		return
	var r := Rect2(Vector2.ZERO, NS)
	var kd: Dictionary = Lab.KINDS[n.kind]
	var sk: String = kd.skill
	var col := Color(Lab.SKILLS[sk].col)
	var v: Dictionary = seen[n.id]
	var lifted: bool = held != null and held.id == n.id and mode == "node" and moved
	if zoom > 0.3:
		g.draw_colored_polygon(Look.body(kd.body, Rect2(r.position + (Vector2(14, 18) if lifted else Vector2(7, 9)), NS)), Look.SHADE)
	var shape := Look.body(kd.body, r)
	Look.crown(g, kd.body, NS.x, col, lab.run.get(n.id, 0.0) > 0.0)
	if kd.body in ["house", "anvil", "gate"]:
		g.draw_rect(Rect2(0, 12, NS.x, NS.y - 12), Look.SLAB)
	else:
		g.draw_colored_polygon(shape, Look.SLAB)
	if flash.has(n.id):
		shape.append(shape[0])
		g.draw_polyline(shape, BAD, 5, true)

	# the ring shows how much of what it could do it is doing
	var run: float = lab.run.get(n.id, 0.0)
	var full: float = lab.full.get(n.id, 0.0)
	var why: String = lab.why.get(n.id, "")
	var film := col if run > 0.0 else col.lerp(Look.INK, 0.6)
	var c := r.position + Vector2(56, 64)
	if zoom > 0.4:
		Look.stone(g, c, 32, film, run / full if full > 0.0 else 0.0, col, Look.WELL)
	else:
		g.draw_circle(c, 36, film)
	icon_on(g, n.kind, c - Vector2(16, 16), 4, Look.INK)

	var x := r.position.x + 102
	var w := NS.x - 120.0
	if zoom < 0.5:
		Look.big(g, Vector2(x, r.position.y + 46), kd.name, 34, TEXT, 0, w)
	else:
		Look.big(g, Vector2(x, r.position.y + 26), v.title, 20, TEXT, 0, w)
		var line := ""
		if kd.mode == "craft":
			var out: String = Data.RECIPES[n.recipe].out
			g.draw_circle(Vector2(x + 10, r.position.y + 67), 13, Look.INK)
			icon_on(g, Panels.good_icon(out), Vector2(x + 2, r.position.y + 59), 2, Panels.good_col(out))
			line = per(run * lab.make_yield(n))
			text_on(g, Vector2(x + 30, r.position.y + 74), line, 19, DIM)
		elif kd.mode == "home":
			text_on(g, Vector2(x, r.position.y + 74), Lab.recipe_name(n.recipe), 19, DIM, 0, w)
		else:
			text_on(g, Vector2(x, r.position.y + 74), "%s/s%s" % [fmt(run, true), " weight" if kd.mode == "market" else ""], 19, DIM)
		text_on(g, Vector2(x, r.position.y + 102), why if why != "" else "full tilt", 17, BAD if why == "not joined" or why.begins_with("needs") else GOLD if why != "" else DIM, 0, w)
	if n.tier > 1:
		var t := "×%d" % Lab.power(n.kind, n.tier)
		var tw := Look.big_width(t, 18) + 14
		g.draw_rect(Rect2(r.position.x + 56 - tw * 0.5, r.position.y + 98, tw, 28), Look.INK)
		Look.big(g, Vector2(r.position.x + 56 - tw * 0.5, r.position.y + 103), t, 18, GOLD, 1, tw)

	if v.note != "" and zoom < 0.5:
		# too small to read: a gold edge means it thrives
		if v.step:
			g.draw_rect(Rect2(Vector2(24, -6), Vector2(NS.x - 48, 14)), GOLD)
	elif v.note != "":
		var bw := Look.big_width(v.note, 17) + 20
		var br := Rect2(8, -18, bw, 30)
		g.draw_rect(br, GOLD if v.step else Look.INK)
		Look.big(g, br.position + Vector2(10, 7), v.note, 17, Look.INK if v.step else GOLD)
	if zoom >= 0.4:
		# its wants hang from the eaves: bright when someone brings them
		var m: Dictionary = lab.met.get(n.id, {})
		var i := 0
		for item in Lab.wants(n):
			var at := Vector2(NS.x - 30 - (Lab.wants(n).size() - 1 - i) * 38, NS.y + 2)
			var ok: bool = m.get(item, 0.0) >= 0.95
			g.draw_circle(at, 18, GOLD if ok else Look.WELL)
			g.draw_circle(at, 15, Look.INK)
			icon_on(g, Panels.good_icon(item), at - Vector2(8, 8), 2, Panels.good_col(item) if ok else Look.WELL.lightened(0.16))
			i += 1

	if Lab.has_in(n):
		var p: Vector2 = Vector2(0, NS.y * 0.5)
		g.draw_circle(p, PORT_R + 4, Look.INK)
		g.draw_circle(p, PORT_R - 1, DIM)
		g.draw_circle(p, PORT_R - 6, Look.INK)
		if mode == "wire":
			text_on(g, p + Vector2(-58, 40), "%d/%d" % [lab.feeders(n), lab.in_max(n)], 17, DIM, 2, 50)
	if Lab.has_out(n):
		var p: Vector2 = Vector2(NS.x, NS.y * 0.5)
		g.draw_circle(p, PORT_R + 4, Look.INK)
		g.draw_circle(p, PORT_R - 1, v.col)
		if mode == "wire":
			text_on(g, p + Vector2(10, 40), "%d/%d" % [lab.outs(n), lab.out_max(n)], 17, DIM)


func icon(k: String, at: Vector2, s: float, col: Color) -> void:
	icon_on(self, k, at, s, col)


func icon_on(g: CanvasItem, k: String, at: Vector2, s: float, col: Color) -> void:
	if not icon_tex.has(k):
		# one picture each, drawn big enough to stay crisp
		var im := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		im.fill(Color(1, 1, 1, 0))
		var rows: Array = Icons.ICONS[k]
		for y in rows.size():
			for x in rows[y].length():
				if rows[y][x] == "#":
					im.set_pixel(x, y, Color.WHITE)
		im.resize(64, 64, Image.INTERPOLATE_NEAREST)
		icon_tex[k] = ImageTexture.create_from_image(im)
	g.draw_texture_rect(icon_tex[k], Rect2(at, Vector2(8, 8) * s), false, col)


func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


## Small print. align: 0 left, 1 centre, 2 right (the last two need a width).
func text(at: Vector2, t: String, size: int, col: Color, align := 0, width := -1.0) -> void:
	text_on(self, at, t, size, col, align, width)


func text_on(g: CanvasItem, at: Vector2, t: String, size: int, col: Color, align := 0, width := -1.0) -> void:
	g.draw_string(font, at, t, [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align], width, size, col)


func big(at: Vector2, t: String, h: float, col: Color, align := 0, width := 0.0) -> void:
	Look.big(self, at, t, h, col, align, width)


func _fit_button() -> void:
	var r := fit_button()
	draw_rect(r, Look.SLAB)
	var c := r.get_center()
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			var at := c + Vector2(sx, sy) * 16
			draw_line(at, at - Vector2(sx * 11, 0), TEXT, 4)
			draw_line(at, at - Vector2(0, sy * 11), TEXT, 4)


func _top_bar() -> void:
	var y := inset_top
	draw_rect(Rect2(0, 0, vs.x, top), Look.ROOM)
	draw_rect(Rect2(0, top - 6, vs.x, 6), GOLD if practice else BAD if testing else Look.JOINT)
	var rate := "+%s/s" % fmt(lab.rate, true)
	var rw := Look.big_width(rate, 30)
	big(Vector2(26, y + 20), fmt(lab.credits), 66, TEXT, 0, vs.x - 52 - rw - 30)
	big(Vector2(26, y + 56), rate, 30, GOLD, 2, vs.x - 52)
	if testing:
		text(Vector2(26, y + 42), "practice" if practice else "TEST %dx · %s" % [speed_up, dur(lab.played)], 20, GOLD if practice else BAD, 2, vs.x - 52)

	# one stone per skill: the ring is the way to the next level
	var w := (vs.x - 32.0) / Lab.SKILLS.size()
	var i := 0
	for k in lab.shown_skills():
		var c := Vector2(16 + (i + 0.5) * w, y + 136)
		var col := Color(Lab.SKILLS[k].col)
		if glow.has(k):
			draw_circle(c, 38 + 22 * (1.0 - glow[k] / 1.6), Color(TEXT, 0.8 * glow[k] / 1.6))
		if lab.skill_open(k):
			Look.stone(self, c, 27, col, lab.level_progress(k), col, Look.WELL)
			icon(Lab.SKILLS[k].icon, c - Vector2(16, 16), 4, Look.INK)
			big(Vector2(c.x - w * 0.5, y + 180), str(lab.level(k)), 24, TEXT, 1, w)
		else:
			draw_circle(c, 27, Look.SLAB)
			icon("lock", c - Vector2(12, 12), 3, Look.WELL.lightened(0.2))
			big(Vector2(c.x - w * 0.5, y + 182), "at %d" % Lab.SKILLS[k].opens, 17, DIM, 1, w)
		i += 1


func _tray() -> void:
	var y0 := vs.y - tray
	draw_rect(Rect2(0, y0, vs.x, tray), Look.SLAB)
	if mode == "node" and held and moved:
		var over := finger.y >= y0
		if over:
			draw_rect(Rect2(0, y0, vs.x, tray), BAD)
		big(Vector2(0, y0 + 24), "Remove %s" % seen[held.id].title, 32, Look.INK if over else TEXT, 1, vs.x)
		text(Vector2(0, y0 + 92), "Drop it here to remove it.", 21, Look.INK if over else DIM, 1, vs.x)
		return
	var tabs := nav()
	for i in tabs.size():
		var r := nav_rect(i)
		var id: String = tabs[i][0]
		var now_open: bool = panels.open == id
		if now_open:
			draw_rect(r, GOLD)
		icon(tabs[i][2], Vector2(r.get_center().x - 16, r.position.y + 16), 4, Look.INK if now_open else TEXT)
		big(Vector2(r.position.x, r.position.y + 62), tabs[i][1], 20, Look.INK if now_open else TEXT, 1, r.size.x)
		if not now_open and marks.get(id, false):
			draw_rect(Rect2(r.position.x + r.size.x * 0.5 - 22, r.end.y - 12, 44, 5), GOLD)


## Marks a tab that has something to do.
func _wants_look(id: String) -> bool:
	match id:
		"orders":
			return lab.orders.any(func(o): return o.got >= o.need) or lab.coffers.values().any(func(c): return c >= 1.0)
		"relics":
			return lab.slotted.size() < mini(lab.slot_count(), lab.relics.size())
	return false


func _toast() -> void:
	var a := clampf(toast_t / 0.4, 0, 1)
	var w := vs.x - 52
	var lines := wrap_text(toast, 22, w - 52)
	var h := 26.0 + lines.size() * 30
	var y: float = panels.rect().end.y + 10 if panels.open != "" else top + 16.0
	if y > vs.y - tray - guide_space() - h - 12:
		y = top + 4.0  # no room below a tall panel, so over its title
	var r := Rect2(26, y, w, h)
	draw_rect(r, Color(Look.WELL.lightened(0.06), a))
	draw_rect(Rect2(r.position, Vector2(10, h)), Color(toast_col, a))
	for i in lines.size():
		text(r.position + Vector2(28, 35 + i * 30), lines[i], 22, Color(TEXT, a))


func wrap_text(t: String, size: int, width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for w in t.split(" "):
		var longer := w if line == "" else line + " " + w
		if font.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width and line != "":
			out.append(line)
			line = w
		else:
			line = longer
	if line != "":
		out.append(line)
	return out


## A rate in whatever span reads best.
static func per(v: float) -> String:
	if v <= 0.0:
		return "0/min"
	if v * 60.0 >= 1.0:
		return "%s/min" % fmt(v * 60.0, v * 60.0 < 100.0)
	return "%s/hour" % fmt(v * 3600.0, true) if v * 3600.0 >= 1.0 else "%s/day" % fmt(v * 86400.0, true)


static func mult(v: float) -> String:
	return str(int(v)) if v == floorf(v) else "%.1f" % v


@warning_ignore("integer_division")
static func dur(sec: float) -> String:
	var t := int(sec)
	if t >= 86400:
		return "%dd %dh" % [t / 86400, t % 86400 / 3600]
	if t >= 3600:
		return "%dh %dm" % [t / 3600, t % 3600 / 60]
	return "%dm" % (t / 60) if t >= 60 else "%ds" % t


static func fmt(v: float, dec := false) -> String:
	for u in [[1e15, 1e15, "Q"], [1e12, 1e12, "T"], [1e9, 1e9, "B"], [1e6, 1e6, "M"], [1e4, 1e3, "K"]]:
		if v >= u[0]:
			return "%.1f%s" % [v / u[1], u[2]]
	if dec:
		return "%.1f" % v
	return str(int(v))
