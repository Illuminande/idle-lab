extends Node2D
## Idle Lab: the board, the skill strip and the power panel.
## Drag a machine to move it, drag from its glowing output port onto another machine
## to wire them, tap a wire to cut it, drag empty space to pan, drop a machine on the
## tray to scrap it. Tap the skill strip to share out power.

const Lab = preload("res://scripts/lab.gd")
const Save = preload("res://scripts/save.gd")
const Panels = preload("res://scripts/panels.gd")

const BAR_H := 140.0
const STRIP_H := 92.0
const TRAY_H := 230.0
const ZOOM_MIN := 0.3
const ZOOM_MAX := 1.4
const AUTOSAVE := 10.0
const NAV := [["power", "Power"], ["tech", "Tech"], ["relics", "Relics"], ["menu", "Menu"]]
const NS := Lab.NODE_SIZE
const PORT_R := 14.0
const PORT_HIT := 48.0
const WIRE_HIT := 26.0
const GRID := 20.0
const TAP_MOVE := 14.0

const BG := Color("#0b0e13")
const BAR := Color("#0d1118")
const PANEL := Color("#141a24")
const DOT := Color("#18202c")
const TEXT := Color("#d9e2ee")
const DIM := Color("#7d8a9c")
const GOLD := Color("#e8c26a")
const BAD := Color("#ff6b6b")
const ITEM_COL := {"data": Color("#4fd8ff"), "chip": Color("#ffa94d")}
const KIND_COL := {"vein": Color("#4fd8ff"), "forge": Color("#ffa94d"), "uplink": Color("#e8c26a")}
const COMBO := ["", "RESONANCE", "CHORUS"]
const KIND_ORDER := ["vein", "forge", "uplink"]

## 8x8 pixel icons, drawn at 4x.
const ICONS := {
	"vein": ["...##...", "..#..#..", ".#.##.#.", "#.####.#", "#.#..#.#", ".#.##.#.", "..#..#..", "...##..."],
	"forge": [".#.#.#..", "#######.", "#.....#.", "#.###.##", "#.###.#.", "#.....##", "#######.", ".#.#.#.."],
	"uplink": ["#......#", ".#.##.#.", "..#..#..", "...##...", "...##...", "...##...", "..####..", ".######."],
	"antenna": ["#..#..#.", ".#.#.#..", "..###...", "...#....", "...#....", "...#....", "..###...", ".#####.."],
	"prism": ["...##...", "..#.##..", "..#.##..", ".#..###.", ".#..###.", "#...####", "#...####", "########"],
	"ember": ["...#....", "..##.#..", ".####.#.", ".##.###.", "###..##.", "##....##", ".##..##.", "..####.."],
	"fuse": ["..####..", ".#....#.", "#..#...#", "#.##...#", "#..##..#", "#...#..#", ".#....#.", "..####.."],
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
var grab_off := Vector2.ZERO
var moved := false

var toast := ""
var toast_t := 0.0
var toast_col := TEXT
var pops: Array = []    # {pos, t, s}
var flash := {}         # node id -> seconds of red flash left
var boxes := {}


func _ready() -> void:
	font = ThemeDB.fallback_font
	for k in KIND_COL:
		boxes[k] = _box(PANEL, KIND_COL[k].darkened(0.35), 2)
	boxes["bad"] = _box(PANEL, BAD, 3)
	boxes["btn"] = _box(Color("#151b25"), Color("#2a3546"), 2)
	boxes["btn_off"] = _box(Color("#10141b"), Color("#1d2531"), 2)
	boxes["toast"] = _box(Color("#000000cc"), Color("#2a3546"), 1)
	boxes["badge"] = _box(Color("#2a2110"), GOLD, 1)
	boxes["sheet"] = _box(Color("#10151d"), Color("#2a3546"), 2)
	get_tree().quit_on_go_back = false
	_layout()
	load_game()

func _box(bg: Color, border: Color, w: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(w)
	b.set_corner_radius_all(14)
	b.anti_aliasing = true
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
		say("Couldn't save the game. Is the storage full?", BAD, 5.0)


func load_game() -> void:
	lab = Lab.new()
	var d: Dictionary = Save.read(save_path())
	if d.is_empty():
		lab.start()
		say("Drag from a glowing port onto another machine.", TEXT, 6.0)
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
				say("One more power cell. Place it with a + button.", GOLD)
			else:
				err = "Need %s credits for another cell." % fmt(lab.cell_cost())
		"pick":
			panels.picked = arg
		"research":
			err = lab.research(arg)
			if err == "":
				say("Researched %s." % Lab.TECHS[arg].name, GOLD)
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
			inset_top = clampf(safe.position.y * k, 0, 120)
			inset_bottom = clampf((win.y - safe.end.y) * k, 0, 80)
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
			var t := "%s level %d!" % [Lab.SKILLS[e.skill].name, e.lv]
			if e.power > 0:
				t += " You earned a power cell: open Power to place it."
			if e.slot:
				t += " A second relic slot is open."
			say(t, GOLD, 4.0 if e.power > 0 or e.slot else 2.2)
		elif e.k == "relic":
			say("Relic found: %s! Slot it from the Relics panel." % Lab.RELICS[e.id].name, GOLD, 8.0)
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
	if mode == "node" and held and moved:
		held.pos = held.pos.snapped(Vector2(GRID, GRID))
	held = null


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
	var wp := world(p)
	var n = port_at(wp)
	if n:
		mode = "wire"
		held = n
		return
	n = node_at(wp)
	if n:
		mode = "node"
		held = n
		grab_off = n.pos - wp
		lab.nodes.erase(n)
		lab.nodes.append(n)  # bring to front
		return
	mode = "pan"


func _drag(p: Vector2) -> void:
	finger = p
	if p.distance_to(press_pos) > TAP_MOVE:
		moved = true
	match mode:
		"node":
			if moved:
				held.pos = world(p) + grab_off
		"pan":
			if moved:
				cam -= (p - last) / zoom
				_clamp_cam()
	last = p


func _release(p: Vector2) -> void:
	var wp := world(p)
	match mode:
		"strip":
			if not moved and p.y >= inset_top + BAR_H - 10:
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
				else:
					var before: int = lab.combo_tier(t)
					lab.link(held, t)
					var tier: int = lab.combo_tier(t)
					if tier > before:
						var what := "This forge runs %sx." if t.kind == "forge" else "Chips here pay %sx."
						say("%s! %s" % [COMBO[tier].capitalize(), what % mult(lab.combo(t))], GOLD, 3.0)
					else:
						say("Wired: %s → %s" % [Lab.KINDS[held.kind].name, Lab.KINDS[t.kind].name], ITEM_COL[Lab.KINDS[held.kind].out], 1.6)
			elif not moved:
				say("Drag from the port onto another machine.", DIM)
		"node":
			if not moved:
				say(Lab.KINDS[held.kind].info, TEXT, 4.0)
			elif p.y >= vs.y - tray:
				var nm: String = Lab.KINDS[held.kind].name
				var r: float = lab.scrap(held)
				say("Scrapped %s (+%s)." % [nm, fmt(r)], GOLD)
			else:
				held.pos = held.pos.snapped(Vector2(GRID, GRID))
		"pan":
			if not moved:
				var id = wire_at(wp)
				if id != null:
					lab.unlink(id)
					say("Wire cut.", DIM, 1.4)
	mode = ""
	held = null
	touch_idx = -1


func _buy(kind: String) -> void:
	var c := lab.cost(kind)
	if lab.credits < c:
		say("Need %s credits for %s." % [fmt(c), Lab.a_name(kind)], BAD)
		return
	var n = lab.buy(kind, free_spot())
	flash.erase(n.id)
	var sk: String = Lab.KINDS[kind].skill
	var pw := lab.power_speed(sk)
	if pw < 1.0:
		say("Built %s, but power is short: %s runs at %d%%." % [Lab.a_name(kind), Lab.SKILLS[sk].name, roundi(pw * 100)], BAD, 4.0)
	else:
		say("Built %s. Tap it to see what it does." % Lab.a_name(kind), KIND_COL[kind], 2.4)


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


func wire_at(wp: Vector2):
	var best = null
	var best_d := WIRE_HIT / zoom
	for l in lab.links:
		var pts := wire_points(l)
		for i in range(pts.size() - 1):
			var d := wp.distance_to(Geometry2D.get_closest_point_to_segment(wp, pts[i], pts[i + 1]))
			if d < best_d:
				best_d = d
				best = l.id
	return best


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

static func bez(p0: Vector2, p3: Vector2, t: float) -> Vector2:
	var d: float = max(90.0, absf(p3.x - p0.x) * 0.5)
	var p1 := p0 + Vector2(d, 0)
	var p2 := p3 - Vector2(d, 0)
	var u := 1.0 - t
	return u * u * u * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t * p3


static func curve(p0: Vector2, p3: Vector2, n := 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		pts.append(bez(p0, p3, float(i) / n))
	return pts


func wire_points(l: Dictionary) -> PackedVector2Array:
	return curve(lab.out_port(lab.node_by_id(l.a)), lab.in_port(lab.node_by_id(l.b)))


# ---------------- drawing ----------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), BG)
	var gap := 40.0 * zoom * (1.0 if zoom > 0.6 else 2.0)
	var o := Vector2(fposmod(-cam.x * zoom, gap), fposmod(-cam.y * zoom, gap))
	for x in range(0, int(vs.x / gap) + 1):
		for y in range(0, int(vs.y / gap) + 1):
			draw_rect(Rect2(o + Vector2(x, y) * gap, Vector2(2, 2)), DOT)

	# the board itself is drawn in world space
	draw_set_transform(-cam * zoom, 0.0, Vector2(zoom, zoom))
	var by_id := {}
	for l in lab.links:
		by_id[l.id] = l
		var a = lab.node_by_id(l.a)
		var col: Color = ITEM_COL[Lab.KINDS[a.kind].out]
		_wire(lab.out_port(a), lab.in_port(lab.node_by_id(l.b)), col, 1.0)
	for p in lab.packets:
		var l: Dictionary = by_id[p.link]
		var at := bez(lab.out_port(lab.node_by_id(l.a)), lab.in_port(lab.node_by_id(l.b)), p.t)
		var col: Color = ITEM_COL[p.item]
		draw_circle(at, 14, Color(col, 0.18))
		draw_circle(at, 8, Color(col, 0.6))
		draw_circle(at, 4, col.lightened(0.7))

	if mode == "wire" and held:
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
		_wire(from, to, col, 0.75)
		draw_circle(to, 9, Color(col, 0.6))

	for n in lab.nodes:
		_node(n)

	for p in pops:
		var a: float = 1.0 - p.t
		draw_string(font, p.pos + Vector2(-30, -10 - p.t * 46), p.s, HORIZONTAL_ALIGNMENT_CENTER, 60, 26, Color(GOLD, a))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_fit_button()
	_top_bar()
	_tray()
	panels.draw()
	if toast_t > 0 and toast != "":
		var a := clampf(toast_t / 0.4, 0, 1)
		var w := vs.x - 60
		var lines := wrap_text(toast, 22, w - 40)
		var h := 22 + lines.size() * 30
		var y: float = panels.rect().end.y + 14 if panels.open != "" else top + 18.0
		var r := Rect2(30, minf(y, vs.y - tray - h - 12), w, h)
		var b: StyleBoxFlat = boxes.toast
		draw_style_box(b, r)
		for i in lines.size():
			draw_string(font, r.position + Vector2(20, 38 + i * 30), lines[i], HORIZONTAL_ALIGNMENT_LEFT, w - 40, 22, Color(toast_col, a))


func _wire(a: Vector2, b: Vector2, col: Color, alpha: float) -> void:
	var pts := curve(a, b)
	draw_polyline(pts, Color(col, 0.10 * alpha), 16, true)
	draw_polyline(pts, Color(col, 0.22 * alpha), 8, true)
	draw_polyline(pts, Color(col.lightened(0.25), 0.95 * alpha), 3, true)


func _node(n: Dictionary) -> void:
	var r := Rect2(n.pos, NS)
	var k: String = n.kind
	var col: Color = KIND_COL[k]
	var lifted: bool = held != null and held.id == n.id and mode == "node" and moved
	if lifted:
		r.position += Vector2(0, -4)
	draw_rect(Rect2(r.position + Vector2(4, 8), r.size), Color(0, 0, 0, 0.35))
	draw_style_box(boxes.bad if flash.has(n.id) else boxes[k], r)
	icon(k, r.position + Vector2(18, 18), 4, col)
	draw_string(font, r.position + Vector2(62, 46), Lab.KINDS[k].name, HORIZONTAL_ALIGNMENT_LEFT, NS.x - 72, 27, TEXT)

	var status := ""
	var fill := 0.0
	match k:
		"vein":
			status = "%s data / s" % fmt(lab.speed("mining"), true) if _has_out(n) else "idle - wire me out"
			fill = n.prog
		"forge":
			status = "data %d/%d · %d%%" % [n.buf, Lab.BUF_CAP, roundi(lab.speed("forging") * lab.combo(n) * 100)]
			fill = n.prog
		"uplink":
			status = "chips %d/%d · %d%%" % [n.buf, Lab.BUF_CAP, roundi(lab.speed("uploading") * 100)]
			fill = n.prog
	var dead := lab.power_speed(Lab.KINDS[k].skill) <= 0.0
	if dead:
		status = "no power"
	draw_string(font, r.position + Vector2(18, 94), status, HORIZONTAL_ALIGNMENT_LEFT, NS.x - 34, 22, BAD if dead else DIM)
	var bar := Rect2(r.position + Vector2(16, r.size.y - 16), Vector2(r.size.x - 32, 4))
	draw_rect(bar, Color("#0a0d12"))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(fill, 0, 1), bar.size.y)), col)

	var tier: int = lab.combo_tier(n)
	if tier > 0:
		var txt := "%s x%s" % [COMBO[tier], mult(lab.combo(n))]
		var br := Rect2(r.position + Vector2(r.size.x - 196, -18), Vector2(188, 30))
		var b: StyleBoxFlat = boxes.badge
		b.shadow_color = Color(GOLD, 0.25 + 0.2 * sin(clock * 4.0))
		b.shadow_size = 6
		draw_style_box(b, br)
		draw_string(font, br.position + Vector2(0, 21), txt, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 16, GOLD)

	var ki: String = Lab.KINDS[k].in
	var ko: String = Lab.KINDS[k].out
	if ki != "":
		var p := r.position + Vector2(0, NS.y * 0.5)
		draw_circle(p, PORT_R + 2, BG)
		draw_arc(p, PORT_R, 0, TAU, 24, ITEM_COL[ki], 3, true)
		text(p + Vector2(-56, 38), "%d/%d" % [lab.feeders(n), Lab.IN_MAX], 16, DIM, 2, 48)
	if ko != "":
		var p := r.position + Vector2(NS.x, NS.y * 0.5)
		var pulse := 0.0 if _has_out(n) else 0.5 + 0.5 * sin(clock * 5.0)
		draw_circle(p, PORT_R + 8 + pulse * 6, Color(ITEM_COL[ko], 0.12 + pulse * 0.15))
		draw_circle(p, PORT_R, ITEM_COL[ko])
		draw_circle(p, PORT_R - 6, ITEM_COL[ko].lightened(0.6))
		text(p + Vector2(8, 38), "%d/%d" % [lab.outs(n), lab.out_max()], 16, DIM)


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


## align: 0 left, 1 centre, 2 right (the last two need a width).
func text(at: Vector2, t: String, size: int, col: Color, align := 0, width := -1.0) -> void:
	draw_string(font, at, t, [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align], width, size, col)


func _fit_button() -> void:
	var r := fit_button()
	draw_style_box(boxes.btn, r)
	var c := r.get_center()
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			var at := c + Vector2(sx, sy) * 15
			draw_line(at, at - Vector2(sx * 10, 0), DIM, 3)
			draw_line(at, at - Vector2(0, sy * 10), DIM, 3)


func _top_bar() -> void:
	var y := inset_top
	draw_rect(Rect2(0, 0, vs.x, top), BAR)
	draw_line(Vector2(0, top), Vector2(vs.x, top), Color(BAD if testing else GOLD, 0.35), 2)
	text(Vector2(26, y + 40), "IDLE LAB", 20, Color(GOLD, 0.8))
	if testing:
		text(Vector2(26, y + 40), "TEST %dx · %s" % [speed_up, dur(lab.played)], 20, BAD, 2, vs.x - 52)
	var d := Vector2(42, y + 94)
	draw_colored_polygon(PackedVector2Array([d + Vector2(0, -14), d + Vector2(12, 0), d + Vector2(0, 14), d + Vector2(-12, 0)]), GOLD)
	text(Vector2(66, y + 112), fmt(lab.credits), 54, TEXT)
	text(Vector2(26, y + 110), "+%s / s" % fmt(lab.rate, true), 28, GOLD, 2, vs.x - 52)

	# skill strip: one tile per skill plus the power tile; narrow enough to hold 8 skills
	var n := Lab.SKILLS.size()
	var pw := 118.0
	var w := (vs.x - 24 - pw - 8.0 * n) / n
	var wide := w > 130.0
	var i := 0
	for k in Lab.SKILLS:
		var kind: String = Lab.SKILLS[k].kind
		var r := Rect2(12 + i * (w + 8), y + BAR_H - 8, w, STRIP_H - 4)
		draw_style_box(boxes.btn, r)
		if glow.has(k):
			draw_rect(r.grow(-3), Color(GOLD, 0.30 * glow[k] / 1.6))
		icon(kind, r.position + Vector2(12, 14), 4, KIND_COL[kind])
		var lv := str(lab.level(k))
		if wide:
			draw_string(font, r.position + Vector2(54, 30), Lab.SKILLS[k].name, HORIZONTAL_ALIGNMENT_LEFT, w - 58, 18, DIM)
			draw_string(font, r.position + Vector2(54, 58), "Lv " + lv, HORIZONTAL_ALIGNMENT_LEFT, w - 58, 24, TEXT)
		else:
			draw_string(font, r.position + Vector2(0, 68), lv, HORIZONTAL_ALIGNMENT_CENTER, w, 20, TEXT)
		bar(Rect2(r.position + Vector2(12, r.size.y - 14), Vector2(w - 24, 5)), lab.level_progress(k), KIND_COL[kind])
		i += 1
	var pr := Rect2(vs.x - 12 - pw, y + BAR_H - 8, pw, STRIP_H - 4)
	var spare := lab.power_spare()
	draw_style_box(boxes.badge if spare > 0 else boxes.btn, pr)
	draw_string(font, pr.position + Vector2(0, 30), "Power", HORIZONTAL_ALIGNMENT_CENTER, pw, 18, DIM)
	draw_string(font, pr.position + Vector2(0, 58), "%d / %d" % [lab.power_total() - spare, lab.power_total()], HORIZONTAL_ALIGNMENT_CENTER, pw, 24, GOLD if spare > 0 else TEXT)
	draw_string(font, pr.position + Vector2(0, 80), "%d spare" % spare if spare > 0 else "all used", HORIZONTAL_ALIGNMENT_CENTER, pw, 15, GOLD if spare > 0 else DIM)


func bar(r: Rect2, f: float, col: Color) -> void:
	draw_rect(r, Color("#0a0d12"))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0, 1), r.size.y)), col)


func _tray() -> void:
	var y0 := vs.y - tray
	draw_rect(Rect2(0, y0, vs.x, tray), BAR)
	draw_line(Vector2(0, y0), Vector2(vs.x, y0), Color("#263142"), 2)
	if mode == "node" and held and moved:
		var over := finger.y >= y0
		draw_rect(Rect2(0, y0, vs.x, tray), Color(BAD, 0.22 if over else 0.08))
		draw_string(font, Vector2(0, y0 + 110), "Drop here to scrap (half refund)", HORIZONTAL_ALIGNMENT_CENTER, vs.x, 26, BAD if over else DIM)
		return
	for i in KIND_ORDER.size():
		var k: String = KIND_ORDER[i]
		var r := button_rect(i)
		var c := lab.cost(k)
		var ok := lab.credits >= c
		draw_style_box(boxes.btn if ok else boxes.btn_off, r)
		var col: Color = KIND_COL[k] if ok else Color(KIND_COL[k], 0.35)
		icon(k, r.position + Vector2(r.size.x * 0.5 - 16, 14), 4, col)
		draw_string(font, r.position + Vector2(0, 74), Lab.KINDS[k].name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20, TEXT if ok else DIM)
		draw_string(font, r.position + Vector2(0, 104), fmt(c) if c > 0 else "free", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, GOLD if ok else Color(GOLD, 0.4))
	for i in NAV.size():
		var r := nav_rect(i)
		var id: String = NAV[i][0]
		draw_style_box(boxes.badge if panels.open == id else boxes.btn, r)
		text(Vector2(r.position.x, r.get_center().y + 8), NAV[i][1], 22, GOLD if panels.open == id else TEXT, 1, r.size.x)
		if _wants_look(id):
			draw_circle(Vector2(r.end.x - 14, r.position.y + 14), 6, GOLD)


## A gold dot on a tab that has something to do.
func _wants_look(id: String) -> bool:
	match id:
		"power":
			return lab.power_spare() > 0 or lab.credits >= lab.cell_cost()
		"tech":
			return Lab.TECHS.keys().any(func(k): return lab.tech_block(k) == "")
		"relics":
			return lab.slotted.size() < mini(lab.slot_count(), lab.relics.size())
	return false


func wrap_text(text: String, size: int, width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for w in text.split(" "):
		var t := w if line == "" else line + " " + w
		if font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width and line != "":
			out.append(line)
			line = w
		else:
			line = t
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
