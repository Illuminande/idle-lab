extends Node2D
## Idle Lab: the board, the skill strip and the tabs.
## Drag a building to move it, drag from its glowing point onto another building to join
## them, tap a line to cut it, tap a building to open it, drag empty space to pan, drop a
## building on the tabs to tear it down. Tap the skill strip to share out hands.

const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const Icons = preload("res://scripts/icons.gd")
const Trial = preload("res://scripts/trial.gd")
const Save = preload("res://scripts/save.gd")
const Look = preload("res://scripts/look.gd")
const Panels = preload("res://scripts/panels.gd")

const BAR_H := 98.0
const STRIP_H := 148.0
const TRAY_H := 128.0
const ZOOM_MIN := 0.12
const ZOOM_MAX := 1.4
const AUTOSAVE := 10.0
const NAV := [["build", "Build", "t_build"], ["plan", "Plan", "t_plan"], ["lore", "Lore", "book"], ["orders", "Orders", "t_orders"], ["relics", "Relics", "gem"], ["menu", "Menu", "t_menu"]]
const NS := Lab.NODE_SIZE
const PORT_R := 14.0
const PORT_HIT := 48.0
const WIRE_HIT := 46.0
const CUT_R := 46.0
const GRID := 20.0
const TAP_MOVE := 20.0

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

var mode := ""          # "", "node", "wire", "pan", "tray", "strip", "panel", "fit", "pinch", "done"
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
var seen_round := 0       # goes up whenever `seen` is worked out again
var pop_t := 0.0
var ways := {}            # line id -> its path, goods and colours
var advice := ""
var marks := {}           # tabs with something to do
var look_t := 0.0         # seconds until advice and marks are looked at again
var awake := 2.0
var icon_tex := {}
var draw_ms := 0.0         # how long the last draw took, for the tests
var was_in_step := {}   # machines already in step when the current drag began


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
				panels.open = ""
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
		return
	lab.from_dict(d.lab)
	_catch_up(now() - float(d.get("saved_at", now())))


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
	speed_up = 1
	panels.open = ""
	toast_t = 0.0
	load_game()


func panel_action(act: String, arg) -> void:
	var err := ""
	match act:
		"close":
			panels.open = ""
		"power":
			err = lab.shift_power(arg[0], arg[1])
		"share":
			lab.share_hands()
			say("Every hand has work, as evenly as it goes.", GOLD)
		"cell":
			if lab.buy_cell():
				say("One more hand. Place it with a + button.", GOLD)
			else:
				err = "You need %s gold to hire another hand." % fmt(lab.cell_cost())
		"tab":
			panels.tab = arg
			panels.picked = ""
		"pick":
			panels.picked = arg
		"learn":
			err = lab.learn(arg)
			if err == "":
				say("You have learned %s." % Lab.lore_of(arg)[0], GOLD)
				save_game()
		"buy":
			_buy(arg)
		"recipe":
			var n = lab.node_by_id(panels.node_id)
			if n and n.recipe != arg:
				var had: int = lab.links.size()
				err = lab.set_recipe(n, arg)
				if err == "" and lab.links.size() < had:
					say("%s now. Lines it had no use for were cut." % Lab.recipe_name(arg), GOLD, 4.0)
		"grow":
			err = lab.upgrade(lab.node_by_id(arg))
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
				say("Built and joined. Even out its line lengths for harmony.", GOLD, 5.0)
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
			say("A works two weeks in. Menu takes you back to your own.", GOLD, 6.0)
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
				cam = Vector2.ZERO
				zoom = 1.0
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
			if e.power > 0:
				t += " %s more." % Panels.plural(e.power, "hand")
			if e.slot:
				t += " Another place for a relic is open."
			say(t, GOLD, 4.0 if e.power > 0 or e.slot or not e.new.is_empty() else 2.2)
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
	panels.prize_t -= delta
	look_t -= delta
	if look_t <= 0.0:
		look_t = 0.4
		advice = _advice()
		for x in NAV:
			marks[x[0]] = _wants_look(x[0])
	pop_t += delta
	if pop_t >= 1.5 and zoom > 0.4:
		for n in lab.nodes:
			if Lab.KINDS[n.kind].mode == "market" and pops.size() < 12:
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
	return Rect2(vs.x - 84, vs.y - tray - 84, 68, 68)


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
		was_in_step.clear()
		for q in lab.nodes:
			if lab.in_step(q):
				was_in_step[q.id] = true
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
				held.pos = world(p) + grab_off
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
				for i in NAV.size():
					if nav_rect(i).has_point(p):
						panels.show(NAV[i][0])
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
					var before: float = lab.combo(t)
					lab.link(held, t)
					if lab.combo(t) > before:
						say(combo_line(t), GOLD, 4.0)
					else:
						say("%s now feeds %s." % [lab.title(held), lab.title(t)], _out_col(held), 1.6)
			elif not pulled.is_empty():
				say("Line cut.", DIM, 1.4)
			elif not moved:
				say("Drag from the glowing point onto another building.", DIM)
		"node":
			if not moved:
				panels.node_id = held.id
				panels.open = "node"
			elif p.y >= vs.y - tray:
				var nm: String = lab.title(held)
				var r: float = lab.scrap(held)
				say("%s torn down (+%s gold)." % [nm, fmt(r)], GOLD)
			else:
				held.pos = held.pos.snapped(Vector2(GRID, GRID))
				lab.dirty = true
				_say_if_matched()
		"pan", "pull":
			if not moved:
				_pick(wp)
	pulled = {}
	mode = ""
	held = null
	touch_idx = -1


## After a move: say so when the machine, or one it feeds, has just come into step.
func _say_if_matched() -> void:
	for n in lab.nodes:
		if lab.in_step(n) and not was_in_step.has(n.id):
			say(combo_line(n), GOLD, 4.0)
			return


func combo_line(n: Dictionary) -> String:
	var m := mult(lab.combo(n))
	var gain := "runs %sx" % m if Lab.KINDS[n.kind].mode == "craft" else "pays %sx" % m
	if lab.in_step(n):
		return "In harmony: every line into %s arrives as one. It %s." % [lab.title(n), gain]
	return "%s %s. Match its line lengths for more: they are %d apart." % [lab.title(n), gain, roundi(lab.spread(n))]


func _buy(kind: String) -> void:
	var c := lab.cost(kind)
	if lab.credits < c:
		say("You need %s gold for %s." % [fmt(c), Lab.a_name(kind)], BAD)
		return
	var n = lab.buy(kind, free_spot())
	if n == null:
		return
	panels.open = ""
	var sk: String = Lab.KINDS[kind].skill
	var pw := lab.power_speed(sk)
	if pw < 1.0 and not Lab.KINDS[kind].has("free"):
		say("%s stands, but hands are short: %s runs at %d%%." % [lab.title(n), Lab.SKILLS[sk].name, roundi(pw * 100)], BAD, 4.0)
	else:
		say("%s stands ready. Tap it to choose its work." % lab.title(n), Color(Lab.SKILLS[sk].col), 2.8)


## The open spot nearest the middle of the screen.
func free_spot() -> Vector2:
	var centre := world(Vector2(vs.x * 0.5, (top + vs.y - tray) * 0.5)) - NS * 0.5
	for ring in 40:
		var best = null
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var at: Vector2 = (centre + Vector2(x * 150, y * 90)).snapped(Vector2(GRID, GRID))
				var r := Rect2(at, NS).grow(20)
				if lab.nodes.any(func(n): return r.intersects(Rect2(n.pos, NS))):
					continue
				if best == null or at.distance_to(centre) < best.distance_to(centre):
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
	var w := (vs.x - 30.0 - 10.0 * (NAV.size() - 1)) / NAV.size()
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
	board.position = -cam * zoom
	board.scale = Vector2(zoom, zoom)
	if ground.key != [cam, zoom, vs]:
		ground.key = [cam, zoom, vs]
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
		sheet.position = n.pos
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
		g.draw_polyline(ways[id].pts, Look.INK, 11.0 * thin, zoom > 0.4)
	for l in lab.links:
		if not ways.has(l.id) or not seen.has(l.b):
			continue
		# lines in harmony are lit end to end; idle ones go dull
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
			g.draw_rect(Rect2(at - Vector2(9, 9), Vector2(18, 18)), way.cols[i % way.cols.size()])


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
	if held and (mode == "wire" or (mode == "node" and moved)):
		_lengths()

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
	if panels.open == "" and mode in ["", "pan"]:
		_hint()
	_top_bar()
	_tray()
	panels.draw()
	if toast_t > 0 and toast != "":
		_toast()


## Gathers what the board needs to know about each building. Only redone after a change.
func _see() -> void:
	if lab.dirty:
		lab.solve()
	var lifting: bool = mode == "node" and moved
	if seen_lab == lab and seen_stamp == lab.stamp and seen.size() == lab.nodes.size() and ways.size() == lab.links.size() and not lifting and not was_lifting:
		return
	seen_stamp = lab.stamp
	seen_lab = lab
	was_lifting = lifting
	seen_round += 1
	seen = {}
	var counts := {}
	var order := lab.nodes.duplicate()
	order.sort_custom(func(a, b): return a.id < b.id)
	for n in order:
		counts[n.kind] = counts.get(n.kind, 0) + 1
		seen[n.id] = {"title": "%s %s" % [Lab.KINDS[n.kind].name, Lab.roman(counts[n.kind])], "outs": 0, "step": lab.in_step(n), "tier": lab.combo_tier(n), "col": DIM, "note": ""}
		if seen[n.id].tier > 0:
			seen[n.id].note = "%s x%s" % [lab.combo_name(n), mult(lab.combo(n))]
			if not seen[n.id].step:
				seen[n.id].note += "  %d off" % roundi(lab.spread(n))
		var o: Array = lab.offers(n)
		if not o.is_empty():
			seen[n.id].col = Panels.good_col(o[0])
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
	var t := ""
	var fed := func(kind: String) -> int:
		var most := 0
		for n in lab.nodes:
			if n.kind == kind:
				most = maxi(most, lab.feeders(n))
		return most
	if fed.call("forge") == 0 and lab.total_level() < 12:
		t = "Drag from a Mine's glowing point onto the Smelter."
	elif fed.call("uplink") == 0 and lab.total_level() < 12:
		t = "Now drag from the Smelter to the Market."
	elif fed.call("forge") == 1 and lab.total_level() < 12:
		t = "Join the second Mine too. Two lines in make the Smelter run faster."
	elif lab.orders.any(func(o): return o.got >= o.need):
		t = "An order is filled. Collect it in Orders."
	elif lab.power_spare() > 0 and Lab.SKILLS.keys().any(func(k): return lab.cells[k] < lab.want(k)):
		t = "You have %s. Tap the skills above to share them out." % Panels.plural(lab.power_spare(), "spare hand")
	elif lab.nodes.size() == 4 and lab.credits >= lab.cost("vein"):
		t = "You can afford a building. Open Build."
	else:
		for k in Lab.SKILLS:
			if lab.skill_open(k) and Lab.SKILLS[k].opens > 0 and lab.want(k) == 0:
				t = "%s is open. Raise its first building, or let Plan work one out." % Lab.SKILLS[k].name
				break
	return t


func _hint() -> void:
	var t := advice
	if t != "":
		var w: float = font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 36
		var r := Rect2(16, vs.y - tray - 58, minf(w, vs.x - 116), 42)
		draw_rect(r, Look.SLAB)
		text(r.position + Vector2(18, 28), t, 20, TEXT, 0, r.size.x - 24)


## Flagstones, laid in courses with the joints staggered. Fixed to the world, so they pan.
func _floor(g: CanvasItem) -> void:
	g.draw_rect(Rect2(Vector2.ZERO, vs), Look.ROOM)
	if zoom < 0.4:
		return  # too fine to see from up here
	var view := Rect2(cam, vs / zoom)
	var row := floori(view.position.y / 140.0)
	while row * 140.0 < view.end.y:
		var y0 := (row * 140.0 - cam.y) * zoom
		g.draw_line(Vector2(0, y0), Vector2(vs.x, y0), Look.JOINT, 3.0)
		var off := 130.0 if posmod(row, 2) == 1 else 0.0
		var i := floori((view.position.x - off) / 260.0)
		while i * 260.0 + off < view.end.x:
			# no two flagstones are quite the same width
			var x0 := (i * 260.0 + off + posmod(i * 37 + row * 53, 60) - 30 - cam.x) * zoom
			g.draw_line(Vector2(x0, y0), Vector2(x0, y0 + 140.0 * zoom), Look.JOINT, 3.0)
			i += 1
		row += 1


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


## While you move or wire a machine, the wires that matter show how long they are.
func _lengths() -> void:
	var ends := {}
	if mode == "node":
		ends[held.id] = true
		for l in lab.links:
			if l.a == held.id:
				ends[l.b] = true
	else:
		var t = node_at(world(finger))
		if t == null:
			t = in_port_at(world(finger))
		if t and t.id != held.id and lab.can_link(held, t) == "":
			ends[t.id] = true
			_plate(Look.along(Look.trace(lab.out_port(held), lab.in_port(t), Lab.STUB), 0.5), str(roundi(Lab.trace_len(lab.out_port(held), lab.in_port(t)))), false)
	for l in lab.links:
		if ends.has(l.b):
			_plate(Look.along(wire_points(l), 0.5), str(roundi(lab.wire_len(l))), lab.in_step(lab.node_by_id(l.b)))


func _plate(at: Vector2, t: String, good: bool) -> void:
	var k := clampf(1.0 / zoom, 1.0, 2.0)
	var h := 20.0 * k
	var w := Look.big_width(t, h) + 18.0 * k
	draw_rect(Rect2(at - Vector2(w, h + 14 * k) * 0.5, Vector2(w, h + 14 * k)), GOLD if good else Look.SLAB)
	Look.big(self, at - Vector2(w * 0.5, h * 0.5), t, h, Look.INK if good else TEXT, 1, w)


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
		else:
			text_on(g, Vector2(x, r.position.y + 74), "%s/s%s" % [fmt(run, true), " weight" if kd.mode == "market" else ""], 19, DIM)
		text_on(g, Vector2(x, r.position.y + 102), why if why != "" else "full tilt", 17, BAD if why in ["no hands", "not joined"] or why.begins_with("needs") else GOLD if why != "" else DIM, 0, w)
	if n.tier > 1:
		var t := "×%d" % n.tier
		var tw := Look.big_width(t, 18) + 14
		g.draw_rect(Rect2(r.position.x + 56 - tw * 0.5, r.position.y + 98, tw, 28), Look.INK)
		Look.big(g, Vector2(r.position.x + 56 - tw * 0.5, r.position.y + 103), t, 18, GOLD, 1, tw)

	if v.tier > 0 and zoom < 0.5:
		# too small to read: a gold edge means harmony
		if v.step:
			g.draw_rect(Rect2(r.position + Vector2(24, -16), Vector2(NS.x - 48, 16)), GOLD)
	elif v.tier > 0:
		var good: bool = v.step
		var t: String = v.note
		var bw := Look.big_width(t, 17) + 22
		var br := Rect2(r.position.x + 24, r.position.y - 20, bw, 33)
		g.draw_rect(br, Look.SLAB)
		g.draw_rect(br.grow(-3), GOLD if good else Look.SLAB)
		Look.big(g, br.position + Vector2(11, 8), t, 17, Look.INK if good else GOLD)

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
	draw_rect(Rect2(0, top - 6, vs.x, 6), BAD if testing else Look.JOINT)
	var rate := "+%s/s" % fmt(lab.rate, true)
	var rw := Look.big_width(rate, 30)
	big(Vector2(26, y + 20), fmt(lab.credits), 66, TEXT, 0, vs.x - 52 - rw - 30)
	big(Vector2(26, y + 56), rate, 30, GOLD, 2, vs.x - 52)
	if testing:
		text(Vector2(26, y + 42), "TEST %dx · %s" % [speed_up, dur(lab.played)], 20, BAD, 2, vs.x - 52)

	# one stone per skill: the ring is the way to the next level
	var w := (vs.x - 32.0) / Lab.SKILLS.size()
	var i := 0
	for k in Lab.SKILLS:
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
	_cells(Rect2(26, y + 213, vs.x - 52, 20))


## Everyone who works here, one block each, coloured by the skill they are on.
func _cells(r: Rect2) -> void:
	draw_rect(r.grow(4), Look.SLAB)
	big(r.position + Vector2(6, 3), "HANDS", 14, TEXT)
	var total: int = maxi(1, lab.power_total())
	var x0 := r.position.x + 76
	var w := minf(30.0, (r.end.x - x0) / total)
	var gap := 3.0 if w > 8.0 else 1.0 if w > 3.0 else 0.0
	var i := 0
	for k in Lab.SKILLS:
		for j in lab.cells[k]:
			draw_rect(Rect2(x0 + i * w, r.position.y + 2, w - gap, r.size.y - 4), Color(Lab.SKILLS[k].col))
			i += 1
	if i < total:
		var blink := 0.35 + 0.45 * absf(sin(clock * 2.0))
		draw_rect(Rect2(x0 + i * w, r.position.y + 2, (total - i) * w - gap, r.size.y - 4), Color(TEXT, blink), false, 2.0)


func _tray() -> void:
	var y0 := vs.y - tray
	draw_rect(Rect2(0, y0, vs.x, tray), Look.SLAB)
	if mode == "node" and held and moved:
		var over := finger.y >= y0
		if over:
			draw_rect(Rect2(0, y0, vs.x, tray), BAD)
		big(Vector2(0, y0 + 24), "Tear down %s" % seen[held.id].title, 32, Look.INK if over else TEXT, 1, vs.x)
		text(Vector2(0, y0 + 92), "Drop it here. Half its price comes back.", 21, Look.INK if over else DIM, 1, vs.x)
		return
	for i in NAV.size():
		var r := nav_rect(i)
		var id: String = NAV[i][0]
		var now_open: bool = panels.open == id
		if now_open:
			draw_rect(r, GOLD)
		icon(NAV[i][2], Vector2(r.get_center().x - 16, r.position.y + 16), 4, Look.INK if now_open else TEXT)
		big(Vector2(r.position.x, r.position.y + 62), NAV[i][1], 20, Look.INK if now_open else TEXT, 1, r.size.x)
		if not now_open and marks.get(id, false):
			draw_rect(Rect2(r.position.x + r.size.x * 0.5 - 22, r.end.y - 12, 44, 5), GOLD)


## Marks a tab that has something to do.
func _wants_look(id: String) -> bool:
	match id:
		"lore":
			return Data.LORE.keys().any(func(k): return range(10).any(func(i): return lab.lore_block(k + str(i)) == ""))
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
	if y > vs.y - tray - h - 12:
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
