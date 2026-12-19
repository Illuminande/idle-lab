extends Node2D
## Idle Lab: the floor, the skill strip and the build tray.
## Drag a building to move it, drag from its glowing point onto another building to join
## them with a ley line, tap a line to cut it, drag empty space to pan, drop a building on
## the tray to tear it down. Tap the skill strip to share out mana.

const Lab = preload("res://scripts/lab.gd")
const Save = preload("res://scripts/save.gd")
const Look = preload("res://scripts/look.gd")
const Panels = preload("res://scripts/panels.gd")

const BAR_H := 98.0
const STRIP_H := 148.0
const TRAY_H := 230.0
const ZOOM_MIN := 0.3
const ZOOM_MAX := 1.4
const AUTOSAVE := 10.0
const NAV := [["power", "Mana"], ["tech", "Lore"], ["relics", "Relics"], ["menu", "Menu"]]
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
const ITEM_COL := {"data": Color("#79c7ba"), "chip": Color("#ad9be0")}
const KIND_COL := {"vein": Color("#79c7ba"), "forge": Color("#ad9be0"), "uplink": Color("#e0cb8f")}
const KIND_ORDER := ["vein", "forge", "uplink"]

## 8x8 pixel icons, drawn at 4x.
const ICONS := {
	"vein": ["...##...", "..####..", ".##.###.", ".##.###.", ".##.###.", ".##.###.", "..####..", "...##..."],
	"forge": ["#######.", "########", ".######.", "...###..", "...###..", "..#####.", ".#######", "........"],
	"uplink": ["..####..", ".######.", "##....##", "#..##..#", "#.####.#", "#..##..#", "#......#", "##....##"],
	"antenna": [".####...", "#....#..", "#.##..#.", "#.#.#.#.", "#.#...#.", "#..###.#", ".#.....#", "..#####."],
	"prism": [".#....#.", "###..###", "###..###", "########", "########", "###..###", "###..###", ".#....#."],
	"ember": ["...#....", "..##.#..", ".####.#.", ".##.###.", "###..##.", "##....##", ".##..##.", "..####.."],
	"fuse": ["..####..", "...##...", "..#..#..", ".#..#.#.", "#..##..#", "#...##.#", "#..#...#", ".######."],
	"unknown": ["..####..", ".##..##.", ".....##.", "....##..", "...##...", "........", "...##...", "...##..."],
}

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
var titles := {}          # building id -> "Forge III", rebuilt each draw
var was_in_step := {}   # machines already in step when the current drag began


func _ready() -> void:
	font = ThemeDB.fallback_font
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
		say("Drag from a glowing point onto another building to join them.", TEXT, 6.0)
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
		"cell":
			if lab.buy_cell():
				say("One more mana. Place it with a + button.", GOLD)
			else:
				err = "You need %s gold to draw more mana." % fmt(lab.cell_cost())
		"pick":
			panels.picked = arg
		"research":
			err = lab.research(arg)
			if err == "":
				say("You have learned %s." % Lab.TECHS[arg].name, GOLD)
				save_game()
		"relic":
			err = lab.toggle_relic(arg)
		"test_on":
			start_test()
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
	_layout()
	lab.step(minf(delta, 0.25))
	if testing and speed_up > 1:
		lab.advance(minf(delta, 0.25) * (speed_up - 1))
	save_t += delta
	if save_t >= AUTOSAVE:
		save_game()
	for e in lab.events:
		if e.k == "credit":
			var n = lab.node_by_id(e.id)
			if n and pops.size() < 24:
				pops.append({"pos": n.pos + Vector2(NS.x * 0.5, 0), "t": 0.0, "s": "+" + fmt(e.v)})
		elif e.k == "level":
			glow[e.skill] = 1.6
			var t := "%s is level %d." % [Lab.SKILLS[e.skill].name, e.lv]
			if e.power > 0:
				t += " That brings 1 mana."
			if e.slot:
				t += " A second relic slot is open."
			say(t, GOLD, 4.0 if e.power > 0 or e.slot else 2.2)
		elif e.k == "relic":
			say("Relic found: %s. It is waiting in Relics." % Lab.RELICS[e.id].name, GOLD, 8.0)
			save_game()
	lab.events.clear()
	for i in range(pops.size() - 1, -1, -1):
		pops[i].t += delta
		if pops[i].t > 1.0:
			pops.remove_at(i)
	for id in flash.keys():
		flash[id] -= delta
		if flash[id] <= 0:
			flash.erase(id)
	for k in glow.keys():
		glow[k] -= delta
		if glow[k] <= 0:
			glow.erase(k)
	toast_t -= delta
	queue_redraw()


# ---------------- input ----------------

func _input(e: InputEvent) -> void:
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
	cam = cam.clamp(Vector2(-3000, -3000), Vector2(3000, 4000))


## Zooms and centres so every machine is in view.
func fit() -> void:
	if lab.nodes.is_empty():
		return
	var r := Rect2(lab.nodes[0].pos, NS)
	for n in lab.nodes:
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
				panels.show("power")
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
				var k = tray_button_at(p)
				if k:
					_buy(k)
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
						say("%s now feeds %s." % [lab.title(held), lab.title(t)], ITEM_COL[Lab.KINDS[held.kind].out], 1.6)
			elif not pulled.is_empty():
				say("Line cut.", DIM, 1.4)
			elif not moved:
				say("Drag from the glowing point onto another building.", DIM)
		"node":
			if not moved:
				say(about(held), TEXT, 5.0)
			elif p.y >= vs.y - tray:
				var nm: String = lab.title(held)
				var r: float = lab.scrap(held)
				say("%s torn down (+%s gold)." % [nm, fmt(r)], GOLD)
			else:
				held.pos = held.pos.snapped(Vector2(GRID, GRID))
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
	var gain := "runs %sx" % m if n.kind == "forge" else "pays %sx" % m
	if lab.in_step(n):
		return "In harmony: every line into %s arrives as one. It %s." % [lab.title(n), gain]
	return "%s %s. Match its line lengths for more: they are %d apart." % [lab.title(n), gain, roundi(lab.spread(n))]


func about(n: Dictionary) -> String:
	var did: String = {"vein": "crystals dug", "forge": "runes forged", "uplink": "runes sent"}[n.kind]
	return "%s. %s %s so far. %s" % [lab.title(n), fmt(n.made), did, Lab.KINDS[n.kind].info]


func _buy(kind: String) -> void:
	var c := lab.cost(kind)
	if lab.credits < c:
		say("You need %s gold for %s." % [fmt(c), Lab.a_name(kind)], BAD)
		return
	var n = lab.buy(kind, free_spot())
	flash.erase(n.id)
	var sk: String = Lab.KINDS[kind].skill
	var pw := lab.power_speed(sk)
	if pw < 1.0:
		say("%s stands, but mana is short: %s runs at %d%%." % [lab.title(n), Lab.SKILLS[sk].name, roundi(pw * 100)], BAD, 4.0)
	else:
		say("%s stands ready. Draw it a line." % lab.title(n), KIND_COL[kind], 2.4)


## The open spot nearest the middle of the screen.
func free_spot() -> Vector2:
	var centre := world(Vector2(vs.x * 0.5, (top + vs.y - tray) * 0.5)) - NS * 0.5
	for ring in 14:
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
		if Lab.KINDS[n.kind].out != "" and wp.distance_to(lab.out_port(n)) < minf(PORT_HIT / zoom, 76.0):
			return n
	return null


func in_port_at(wp: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		var n = lab.nodes[i]
		if Lab.KINDS[n.kind].in != "" and wp.distance_to(lab.in_port(n)) < minf(PORT_HIT / zoom, 76.0):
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


func tray_button_at(p: Vector2):
	for i in KIND_ORDER.size():
		if button_rect(i).has_point(p):
			return KIND_ORDER[i]
	return null


func button_rect(i: int) -> Rect2:
	var w := (vs.x - 60.0) / 3.0
	return Rect2(15 + i * (w + 15), vs.y - tray + 14, w, 120)


func nav_rect(i: int) -> Rect2:
	var w := (vs.x - 30.0 - 10.0 * (NAV.size() - 1)) / NAV.size()
	return Rect2(15 + i * (w + 10), vs.y - tray + 146, w, 68)


# ---------------- wires ----------------

func wire_points(l: Dictionary) -> PackedVector2Array:
	return Look.trace(lab.out_port(lab.node_by_id(l.a)), lab.in_port(lab.node_by_id(l.b)), Lab.STUB)


# ---------------- drawing ----------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Look.ROOM)
	_floor()

	# the board itself is drawn in world space
	draw_set_transform(-cam * zoom, 0.0, Vector2(zoom, zoom))
	titles.clear()
	var counts := {}
	for n in lab.nodes:
		counts[n.kind] = counts.get(n.kind, 0) + 1
		titles[n.id] = "%s %s" % [Lab.KINDS[n.kind].short, Lab.roman(counts[n.kind])]
	var paths := {}
	var cols := {}
	var synced := {}
	for n in lab.nodes:
		if lab.in_step(n):
			synced[n.id] = true
	for l in lab.links:
		var a = lab.node_by_id(l.a)
		cols[l.id] = ITEM_COL[Lab.KINDS[a.kind].out]
		paths[l.id] = wire_points(l)
		draw_polyline(paths[l.id], Look.INK, 11.0, true)
	for l in lab.links:
		# lines in harmony are lit end to end; the rest only carry a thin thread
		var lit: bool = synced.has(l.b)
		draw_polyline(paths[l.id], cols[l.id] if lit else cols[l.id].darkened(0.22), 5.0 if lit else 3.5, true)
	for p in lab.packets:
		if paths.has(p.link):
			var at := Look.along(paths[p.link], p.t)
			# crystals travel as slivers, runes as little tiles
			var gem: bool = p.item == "data"
			for q in [[4.0, Look.INK], [0.0, cols[p.link].lightened(0.45)]]:
				var e: float = q[0]
				if gem:
					draw_colored_polygon(PackedVector2Array([at - Vector2(0, 12 + e), at + Vector2(7 + e, 0), at + Vector2(0, 12 + e), at - Vector2(7 + e, 0)]), q[1])
				else:
					draw_rect(Rect2(at - Vector2(7 + e, 7 + e), Vector2(14 + e * 2, 14 + e * 2)), q[1])

	if picked != null:
		if paths.has(picked):
			draw_polyline(paths[picked], TEXT, 8.0 / minf(zoom, 1.0), true)
		else:
			picked = null
	if mode == "wire" and held:
		_loose_wire()

	for n in lab.nodes:
		_node(n)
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
	_top_bar()
	_tray()
	panels.draw()
	if toast_t > 0 and toast != "":
		_toast()


## Flagstones, laid in courses with the joints staggered. Fixed to the world, so they pan.
func _floor() -> void:
	var view := Rect2(cam, vs / zoom)
	var row := floori(view.position.y / 140.0)
	while row * 140.0 < view.end.y:
		var y0 := (row * 140.0 - cam.y) * zoom
		draw_line(Vector2(0, y0), Vector2(vs.x, y0), Look.JOINT, 3.0)
		var off := 130.0 if posmod(row, 2) == 1 else 0.0
		var i := floori((view.position.x - off) / 260.0)
		while i * 260.0 + off < view.end.x:
			# no two flagstones are quite the same width
			var x0 := (i * 260.0 + off + posmod(i * 37 + row * 53, 60) - 30 - cam.x) * zoom
			draw_line(Vector2(x0, y0), Vector2(x0, y0 + 140.0 * zoom), Look.JOINT, 3.0)
			i += 1
		row += 1


func _loose_wire() -> void:
	var from: Vector2 = lab.out_port(held)
	var col: Color = ITEM_COL[Lab.KINDS[held.kind].out]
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


func _node(n: Dictionary) -> void:
	var r := Rect2(n.pos, NS)
	var k: String = n.kind
	var sk: String = Lab.KINDS[k].skill
	var col: Color = KIND_COL[k]
	var lifted: bool = held != null and held.id == n.id and mode == "node" and moved
	draw_colored_polygon(Look.body(k, Rect2(r.position + (Vector2(14, 18) if lifted else Vector2(7, 9)), NS)), Look.SHADE)
	var shape := Look.body(k, r)
	draw_colored_polygon(shape, Look.SLAB)
	if flash.has(n.id):
		shape.append(shape[0])
		draw_polyline(shape, BAD, 5, true)

	var power: float = lab.power_speed(sk)
	var film := Look.film(lab.level(sk) + lab.level_progress(sk))
	if power <= 0.0:
		film = film.lerp(Look.INK, 0.6)
	var c := r.position + Vector2(64, 68)
	Look.stone(self, c, 34, film, n.prog, col, Look.WELL)
	icon(k, c - Vector2(16, 16), 4, Look.on(film))

	var x := r.position.x + 116
	var tier: int = lab.combo_tier(n)
	if zoom < 0.5:
		Look.big(self, Vector2(x, r.position.y + 46), titles[n.id], 40, TEXT, 0, 112)
	else:
		Look.big(self, Vector2(x, r.position.y + 32), titles[n.id], 24, TEXT, 0, 112)
		var speed: float = lab.speed(sk)
		var line := ""
		match k:
			"vein":
				line = "%s/s" % fmt(speed, true) if _has_out(n) else "not joined"
			"forge":
				line = "runs %d%%" % roundi(speed * lab.combo(n) * 100)
			"uplink":
				line = "%s a rune" % fmt(lab.chip_value(n))
		if power <= 0.0:
			line = "no mana"
		text(Vector2(x, r.position.y + 80), line, 20, BAD if power <= 0.0 else DIM)
		if k == "vein":
			text(Vector2(x, r.position.y + 104), "%s dug" % fmt(n.made), 18, DIM)
		else:
			# what is waiting inside, one block each
			for i in Lab.BUF_CAP:
				draw_rect(Rect2(x + i * 9, r.position.y + 92, 6, 12), ITEM_COL[Lab.KINDS[k].in] if i < n.buf else Look.WELL)

	if tier > 0 and zoom < 0.5:
		# too small to read: a gold edge means harmony
		if lab.in_step(n):
			draw_rect(Rect2(r.position + Vector2(24, -16), Vector2(NS.x - 48, 16)), GOLD)
	elif tier > 0:
		var good: bool = lab.in_step(n)
		var t := "%s x%s" % [lab.combo_name(n), mult(lab.combo(n))]
		if not good:
			t += "  %d off" % roundi(lab.spread(n))
		var w := Look.big_width(t, 17) + 22
		var br := Rect2(r.position.x + 24, r.position.y - 20, w, 33)
		draw_rect(br, Look.SLAB)
		draw_rect(br.grow(-3), GOLD if good else Look.SLAB)
		Look.big(self, br.position + Vector2(11, 8), t, 17, Look.INK if good else GOLD)

	var ki: String = Lab.KINDS[k].in
	var ko: String = Lab.KINDS[k].out
	if ki != "":
		var p: Vector2 = lab.in_port(n)
		draw_circle(p, PORT_R + 4, Look.INK)
		draw_circle(p, PORT_R - 1, ITEM_COL[ki])
		draw_circle(p, PORT_R - 6, Look.INK)
		if mode == "wire":
			text(p + Vector2(-58, 40), "%d/%d" % [lab.feeders(n), Lab.IN_MAX], 17, DIM, 2, 50)
	if ko != "":
		var p: Vector2 = lab.out_port(n)
		var wait := 0.0 if _has_out(n) else 0.5 + 0.5 * sin(clock * 5.0)
		draw_circle(p, PORT_R + 4 + wait * 8, Look.INK)
		draw_circle(p, PORT_R - 1 + wait * 5, ITEM_COL[ko])
		if mode == "wire":
			text(p + Vector2(10, 40), "%d/%d" % [lab.outs(n), lab.out_max()], 17, DIM)


func _has_out(n: Dictionary) -> bool:
	for l in lab.links:
		if l.a == n.id:
			return true
	return false


func icon(k: String, at: Vector2, s: float, col: Color) -> void:
	var rows: Array = ICONS[k]
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == "#":
				draw_rect(Rect2(at + Vector2(x, y) * s, Vector2(s, s)), col)


func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


## Small print. align: 0 left, 1 centre, 2 right (the last two need a width).
func text(at: Vector2, t: String, size: int, col: Color, align := 0, width := -1.0) -> void:
	draw_string(font, at, t, [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align], width, size, col)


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

	# one rune stone per skill: its colour is the level, the ring is the way to the next
	var n := Lab.SKILLS.size()
	var w := (vs.x - 40.0) / n
	var r := minf(38.0, w * 0.5 - 10.0)
	var i := 0
	for k in Lab.SKILLS:
		var kind: String = Lab.SKILLS[k].kind
		var c := Vector2(20 + i * w + r + 14, y + 152)
		var f: float = lab.level_progress(k)
		var film := Look.film(lab.level(k) + f)
		if glow.has(k):
			draw_circle(c, r + 10 + 26 * (1.0 - glow[k] / 1.6), Color(TEXT, 0.8 * glow[k] / 1.6))
		draw_circle(c, r + 11, Look.SLAB)
		Look.stone(self, c, r, film, f, KIND_COL[kind], Look.WELL)
		big(c - Vector2(r, 16), str(lab.level(k)), 32, Look.on(film), 1, r * 2)
		if w > 150.0:
			big(c + Vector2(r + 20, -22), Lab.SKILLS[k].name, 19, TEXT, 0, w - r * 2 - 40)
			var need := "finished"
			if lab.level(k) < Lab.MAX_LV:
				need = "%s to go" % fmt(maxf(1.0, Lab.xp_for(lab.level(k) + 1) - lab.xp[k]))
			text(c + Vector2(r + 20, 20), need, 18, DIM)
		i += 1
	_cells(Rect2(26, y + 208, vs.x - 52, 24))


## The shared mana, one block each, coloured by the skill using it.
func _cells(r: Rect2) -> void:
	draw_rect(r.grow(4), Look.SLAB)
	big(r.position + Vector2(8, 5), "MANA", 14, TEXT)
	var total: int = lab.power_total()
	var x0 := r.position.x + 76
	var w := minf(30.0, (r.end.x - x0) / total)
	var i := 0
	for k in Lab.SKILLS:
		for j in lab.cells[k]:
			draw_rect(Rect2(x0 + i * w, r.position.y + 3, maxf(2.0, w - 3), r.size.y - 6), KIND_COL[Lab.SKILLS[k].kind])
			i += 1
	var blink := 0.55 + 0.45 * sin(clock * 4.0)
	while i < total:
		draw_rect(Rect2(x0 + i * w, r.position.y + 3, maxf(2.0, w - 3), r.size.y - 6), Color(TEXT, blink), false, 2.0)
		i += 1


func _tray() -> void:
	var y0 := vs.y - tray
	draw_rect(Rect2(0, y0, vs.x, tray), Look.SLAB)
	if mode == "node" and held and moved:
		var over := finger.y >= y0
		if over:
			draw_rect(Rect2(0, y0, vs.x, tray), BAD)
		big(Vector2(0, y0 + 70), "Tear down %s" % lab.title(held), 40, Look.INK if over else TEXT, 1, vs.x)
		text(Vector2(0, y0 + 148), "Drop it here. Half its price comes back.", 22, Look.INK if over else DIM, 1, vs.x)
		return
	for i in KIND_ORDER.size():
		var k: String = KIND_ORDER[i]
		var r := button_rect(i)
		var c := lab.cost(k)
		var ok := lab.credits >= c
		if i > 0:
			draw_rect(Rect2(r.position.x - 9, r.position.y + 10, 3, r.size.y - 20), Look.WELL)
		var at := r.position + Vector2(40, 60)
		draw_circle(at, 31, KIND_COL[k] if ok else Look.WELL)
		icon(k, at - Vector2(16, 16), 4, Look.INK)
		big(r.position + Vector2(84, 34), fmt(c) if c > 0 else "free", 32, GOLD if ok else DIM, 0, r.size.x - 88)
		text(r.position + Vector2(84, 92), Lab.KINDS[k].name, 19, TEXT if ok else DIM)
	for i in NAV.size():
		var r := nav_rect(i)
		var id: String = NAV[i][0]
		var now_open: bool = panels.open == id
		if now_open:
			draw_rect(r, GOLD)
		big(Vector2(r.position.x, r.position.y + 22), NAV[i][1], 24, Look.INK if now_open else TEXT, 1, r.size.x)
		if not now_open and _wants_look(id):
			draw_rect(Rect2(r.position.x + r.size.x * 0.5 - 22, r.end.y - 12, 44, 5), GOLD)


## Marks a tab that has something to do.
func _wants_look(id: String) -> bool:
	match id:
		"power":
			return lab.power_spare() > 0 or lab.credits >= lab.cell_cost()
		"tech":
			return Lab.TECHS.keys().any(func(k): return lab.tech_block(k) == "")
		"relics":
			return lab.slotted.size() < mini(lab.slot_count(), lab.relics.size())
	return false


func _toast() -> void:
	var a := clampf(toast_t / 0.4, 0, 1)
	var w := vs.x - 52
	var lines := wrap_text(toast, 22, w - 52)
	var h := 26.0 + lines.size() * 30
	var y: float = panels.rect().end.y + 10 if panels.open != "" else top + 16.0
	var r := Rect2(26, minf(y, vs.y - tray - h - 12), w, h)
	draw_rect(r, Color(Look.WELL, a))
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
