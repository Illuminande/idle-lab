extends Node2D
## Idle Lab: the board, the skill strip and the power panel.
## Drag a machine to move it, drag from its glowing output port onto another machine
## to wire them, tap a wire to cut it, drag empty space to pan, drop a machine on the
## tray to scrap it. Tap the skill strip to share out power.

const Lab = preload("res://scripts/lab.gd")

const BAR_H := 140.0
const STRIP_H := 92.0
const TRAY_H := 230.0
const ROW_H := 128.0
const BTN := 84.0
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
const KIND_ORDER := ["vein", "forge", "uplink"]

## 8x8 pixel icons, drawn at 4x.
const ICONS := {
	"vein": ["...##...", "..#..#..", ".#.##.#.", "#.####.#", "#.#..#.#", ".#.##.#.", "..#..#..", "...##..."],
	"forge": [".#.#.#..", "#######.", "#.....#.", "#.###.##", "#.###.#.", "#.....##", "#######.", ".#.#.#.."],
	"uplink": ["#......#", ".#.##.#.", "..#..#..", "...##...", "...##...", "...##...", "..####..", ".######."],
}

var lab := Lab.new()
var font: Font
var cam := Vector2.ZERO
var vs := Vector2(720, 1560)
var clock := 0.0
var inset_top := 0.0       # camera cutout
var inset_bottom := 0.0    # gesture bar
var top := BAR_H + STRIP_H # where the board starts
var tray := TRAY_H         # height of the build tray
var sheet_open := false
var glow := {}             # skill -> seconds of level-up glow left

var mode := ""          # "", "node", "wire", "pan", "tray"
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
	lab.start()
	_layout()
	say("Drag from a glowing port onto another machine.", TEXT, 6.0)


func _box(bg: Color, border: Color, w: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(w)
	b.set_corner_radius_all(14)
	b.anti_aliasing = true
	return b


## Android's back button closes the power panel first, then the game.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if sheet_open:
			sheet_open = false
		else:
			get_tree().quit()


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
	for e in lab.events:
		if e.k == "credit":
			var n = lab.node_by_id(e.id)
			if n:
				pops.append({"pos": n.pos + Vector2(NS.x * 0.5, 0), "t": 0.0, "s": "+%d" % int(e.v)})
		elif e.k == "level":
			glow[e.skill] = 1.6
			var t := "%s level %d!" % [Lab.SKILLS[e.skill].name, e.lv]
			if e.power > 0:
				t += " You earned a power cell: tap the skills to place it."
			say(t, GOLD, 4.0 if e.power > 0 else 2.2)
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
		if e.pressed and touch_idx == -1:
			_press(e.index, p)
		elif not e.pressed and e.index == touch_idx:
			_release(p)
	elif e is InputEventScreenDrag and e.index == touch_idx:
		_drag(make_input_local(e).position)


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
	if sheet_open:
		mode = "sheet"
		return
	if p.y >= vs.y - tray:
		mode = "tray"
		return
	var wp := p + cam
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
				held.pos = p + cam + grab_off
		"pan":
			if moved:
				cam -= p - last
				cam = cam.clamp(Vector2(-500, -400), Vector2(500, 1000))
	last = p


func _release(p: Vector2) -> void:
	var wp := p + cam
	match mode:
		"strip":
			if not moved and p.y >= inset_top + BAR_H - 10:
				sheet_open = not sheet_open
		"sheet":
			if not moved:
				_tap_sheet(p)
		"tray":
			if not moved:
				var k = tray_button_at(p)
				if k:
					_buy(k)
		"wire":
			var t = node_at(wp)
			if t == null:
				t = in_port_at(wp)
			if t and t != held:
				var err: String = lab.can_link(held, t)
				if err != "":
					say(err, BAD)
					flash[t.id] = 0.6
				else:
					lab.link(held, t)
					say("Wired: %s → %s" % [Lab.KINDS[held.kind].name, Lab.KINDS[t.kind].name], ITEM_COL[Lab.KINDS[held.kind].out], 1.6)
			elif not moved:
				say("Drag from the port onto another machine.", DIM)
		"node":
			if not moved:
				say(Lab.KINDS[held.kind].info, TEXT, 4.0)
			elif p.y >= vs.y - tray:
				var nm: String = Lab.KINDS[held.kind].name
				var r := lab.scrap(held)
				say("Scrapped %s (+%d)." % [nm, int(r)], GOLD)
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


func _tap_sheet(p: Vector2) -> void:
	if not sheet_rect().has_point(p):
		sheet_open = false
		return
	var i := 0
	for k in Lab.SKILLS:
		for by in [-1, 1]:
			if power_button(i, by).has_point(p):
				var err := lab.shift_power(k, by)
				if err != "":
					say(err, BAD)
				return
		i += 1


func sheet_rect() -> Rect2:
	return Rect2(12, top + 8, vs.x - 24, 96 + Lab.SKILLS.size() * ROW_H + 66)


func power_button(i: int, by: int) -> Rect2:
	var r := sheet_rect()
	var y := r.position.y + 96 + i * ROW_H + (ROW_H - BTN) * 0.5
	return Rect2(r.end.x - 14 - BTN * (1 if by > 0 else 2) - (0 if by > 0 else 12), y, BTN, BTN)


## First grid spot near the middle of the screen that no machine overlaps.
func free_spot() -> Vector2:
	var centre := cam + Vector2(vs.x * 0.5, (top + vs.y - tray) * 0.5) - NS * 0.5
	for ring in 12:
		for dir in [Vector2.ZERO, Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1)]:
			var at: Vector2 = (centre + dir * ring * Vector2(130, 80)).snapped(Vector2(GRID, GRID))
			var r := Rect2(at - Vector2(20, 20), NS + Vector2(40, 40))
			var ok := true
			for n in lab.nodes:
				if r.intersects(Rect2(n.pos, NS)):
					ok = false
					break
			if ok:
				return at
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
		if Lab.KINDS[n.kind].out != "" and wp.distance_to(lab.out_port(n)) < PORT_HIT:
			return n
	return null


func in_port_at(wp: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		var n = lab.nodes[i]
		if Lab.KINDS[n.kind].in != "" and wp.distance_to(lab.in_port(n)) < PORT_HIT:
			return n
	return null


func wire_at(wp: Vector2):
	var best = null
	var best_d := WIRE_HIT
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
	return Rect2(15 + i * (w + 15), vs.y - tray + 26, w, 120)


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
	var o := Vector2(fposmod(-cam.x, 40.0), fposmod(-cam.y, 40.0))
	for x in range(0, int(vs.x / 40) + 2):
		for y in range(0, int(vs.y / 40) + 2):
			draw_rect(Rect2(o + Vector2(x * 40, y * 40), Vector2(2, 2)), DOT)

	for l in lab.links:
		var a = lab.node_by_id(l.a)
		var col: Color = ITEM_COL[Lab.KINDS[a.kind].out]
		_wire(lab.out_port(a) - cam, lab.in_port(lab.node_by_id(l.b)) - cam, col, 1.0)
	for p in lab.packets:
		var l = lab.link_by_id(p.link)
		var at := bez(lab.out_port(lab.node_by_id(l.a)), lab.in_port(lab.node_by_id(l.b)), p.t) - cam
		var col: Color = ITEM_COL[p.item]
		draw_circle(at, 14, Color(col, 0.18))
		draw_circle(at, 8, Color(col, 0.6))
		draw_circle(at, 4, col.lightened(0.7))

	if mode == "wire" and held:
		var from: Vector2 = lab.out_port(held) - cam
		var col: Color = ITEM_COL[Lab.KINDS[held.kind].out]
		var t = node_at(finger + cam)
		if t == null:
			t = in_port_at(finger + cam)
		var to := finger
		if t and t != held:
			if lab.can_link(held, t) != "":
				col = BAD
			else:
				to = lab.in_port(t) - cam
		_wire(from, to, col, 0.75)
		draw_circle(to, 9, Color(col, 0.6))

	for n in lab.nodes:
		_node(n)

	for p in pops:
		var a: float = 1.0 - p.t
		draw_string(font, p.pos - cam + Vector2(-30, -10 - p.t * 46), p.s, HORIZONTAL_ALIGNMENT_CENTER, 60, 26, Color(GOLD, a))

	_top_bar()
	_tray()
	if sheet_open:
		_sheet()
	if toast_t > 0 and toast != "":
		var a := clampf(toast_t / 0.4, 0, 1)
		var w := vs.x - 60
		var lines := _wrap(toast, 22, w - 40)
		var h := 22 + lines.size() * 30
		var r := Rect2(30, (sheet_rect().end.y if sheet_open else top) + 18, w, h)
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
	var r := Rect2(n.pos - cam, NS)
	var k: String = n.kind
	var col: Color = KIND_COL[k]
	var lifted: bool = held == n and mode == "node" and moved
	if lifted:
		r.position += Vector2(0, -4)
	draw_rect(Rect2(r.position + Vector2(4, 8), r.size), Color(0, 0, 0, 0.35))
	draw_style_box(boxes.bad if flash.has(n.id) else boxes[k], r)
	_icon(k, r.position + Vector2(18, 18), 4, col)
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

	var m := lab.combo(n)
	if m > 1.0:
		var txt := "RESONANCE x%s" % ("1.5" if m == 1.5 else str(int(m)))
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
	if ko != "":
		var p := r.position + Vector2(NS.x, NS.y * 0.5)
		var pulse := 0.0 if _has_out(n) else 0.5 + 0.5 * sin(clock * 5.0)
		draw_circle(p, PORT_R + 8 + pulse * 6, Color(ITEM_COL[ko], 0.12 + pulse * 0.15))
		draw_circle(p, PORT_R, ITEM_COL[ko])
		draw_circle(p, PORT_R - 6, ITEM_COL[ko].lightened(0.6))


func _has_out(n: Dictionary) -> bool:
	for l in lab.links:
		if l.a == n.id:
			return true
	return false


func _icon(k: String, at: Vector2, s: float, col: Color) -> void:
	var rows: Array = ICONS[k]
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == "#":
				draw_rect(Rect2(at + Vector2(x, y) * s, Vector2(s, s)), col)


func _top_bar() -> void:
	var y := inset_top
	draw_rect(Rect2(0, 0, vs.x, top), BAR)
	draw_line(Vector2(0, top), Vector2(vs.x, top), Color(GOLD, 0.35), 2)
	draw_string(font, Vector2(26, y + 40), "IDLE LAB", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(GOLD, 0.8))
	draw_string(font, Vector2(26, y + 40), "v" + str(ProjectSettings.get_setting("application/config/version", "")), HORIZONTAL_ALIGNMENT_RIGHT, vs.x - 52, 18, DIM)
	var d := Vector2(42, y + 94)
	draw_colored_polygon(PackedVector2Array([d + Vector2(0, -14), d + Vector2(12, 0), d + Vector2(0, 14), d + Vector2(-12, 0)]), GOLD)
	draw_string(font, Vector2(66, y + 112), fmt(lab.credits), HORIZONTAL_ALIGNMENT_LEFT, -1, 54, TEXT)
	draw_string(font, Vector2(26, y + 110), "+%s / s" % fmt(lab.rate, true), HORIZONTAL_ALIGNMENT_RIGHT, vs.x - 52, 28, GOLD)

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
		_icon(kind, r.position + Vector2(12, 14), 4, KIND_COL[kind])
		var lv := str(lab.level(k))
		if wide:
			draw_string(font, r.position + Vector2(54, 30), Lab.SKILLS[k].name, HORIZONTAL_ALIGNMENT_LEFT, w - 58, 18, DIM)
			draw_string(font, r.position + Vector2(54, 58), "Lv " + lv, HORIZONTAL_ALIGNMENT_LEFT, w - 58, 24, TEXT)
		else:
			draw_string(font, r.position + Vector2(0, 68), lv, HORIZONTAL_ALIGNMENT_CENTER, w, 20, TEXT)
		_bar(Rect2(r.position + Vector2(12, r.size.y - 14), Vector2(w - 24, 5)), lab.level_progress(k), KIND_COL[kind])
		i += 1
	var pr := Rect2(vs.x - 12 - pw, y + BAR_H - 8, pw, STRIP_H - 4)
	var spare := lab.power_spare()
	draw_style_box(boxes.badge if spare > 0 else boxes.btn, pr)
	draw_string(font, pr.position + Vector2(0, 30), "Power", HORIZONTAL_ALIGNMENT_CENTER, pw, 18, DIM)
	draw_string(font, pr.position + Vector2(0, 58), "%d / %d" % [lab.power_total() - spare, lab.power_total()], HORIZONTAL_ALIGNMENT_CENTER, pw, 24, GOLD if spare > 0 else TEXT)
	draw_string(font, pr.position + Vector2(0, 80), "%d spare" % spare if spare > 0 else "all used", HORIZONTAL_ALIGNMENT_CENTER, pw, 15, GOLD if spare > 0 else DIM)


func _bar(r: Rect2, f: float, col: Color) -> void:
	draw_rect(r, Color("#0a0d12"))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0, 1), r.size.y)), col)


## The power panel: each skill's level, speed and cells, with big - and + buttons.
func _sheet() -> void:
	draw_rect(Rect2(0, top, vs.x, vs.y - top), Color(0, 0, 0, 0.6))
	var r := sheet_rect()
	draw_style_box(boxes.sheet, r)
	var spare := lab.power_spare()
	draw_string(font, r.position + Vector2(22, 42), "Share out power", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, TEXT)
	draw_string(font, r.position + Vector2(22, 42), "%d spare of %d" % [spare, lab.power_total()], HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 44, 24, GOLD if spare > 0 else DIM)
	draw_string(font, r.position + Vector2(22, 74), "1 cell per machine is full speed. More overclocks it at half gain.", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 44, 18, DIM)
	var i := 0
	for k in Lab.SKILLS:
		var kind: String = Lab.SKILLS[k].kind
		var col: Color = KIND_COL[kind]
		var at := r.position + Vector2(22, 96 + i * ROW_H)
		draw_line(at, at + Vector2(r.size.x - 44, 0), Color("#1d2531"), 2)
		_icon(kind, at + Vector2(0, 18), 4, col)
		draw_string(font, at + Vector2(46, 36), "%s  Lv %d" % [Lab.SKILLS[k].name, lab.level(k)], HORIZONTAL_ALIGNMENT_LEFT, 300, 25, TEXT)
		var machines := lab.count(kind)
		var ps := lab.power_speed(k)
		draw_string(font, at + Vector2(46, 64), "%d cell%s · %d machine%s" % [lab.cells[k], "" if lab.cells[k] == 1 else "s", machines, "" if machines == 1 else "s"], HORIZONTAL_ALIGNMENT_LEFT, 300, 19, DIM)
		var lv := lab.level(k)
		var xp_text := "max level" if lv >= Lab.MAX_LV else "%s / %s xp" % [fmt(lab.xp[k] - Lab.xp_for(lv)), fmt(Lab.xp_for(lv + 1) - Lab.xp_for(lv))]
		_bar(Rect2(at + Vector2(46, 76), Vector2(330, 6)), lab.level_progress(k), col)
		draw_string(font, at + Vector2(46, 108), xp_text, HORIZONTAL_ALIGNMENT_LEFT, 300, 18, DIM)
		draw_string(font, at + Vector2(330, 40), "%d%%" % roundi(lab.speed(k) * 100), HORIZONTAL_ALIGNMENT_RIGHT, 130, 28, BAD if ps < 1.0 else GOLD if ps > 1.0 else TEXT)
		for by in [-1, 1]:
			var b := power_button(i, by)
			var ok: bool = lab.cells[k] > 0 if by < 0 else spare > 0 and lab.cells[k] < lab.cell_cap(k)
			draw_style_box(boxes.btn if ok else boxes.btn_off, b)
			var c := b.get_center()
			var bc := GOLD if ok else Color(DIM, 0.35)
			draw_line(c - Vector2(16, 0), c + Vector2(16, 0), bc, 5)
			if by > 0:
				draw_line(c - Vector2(0, 16), c + Vector2(0, 16), bc, 5)
		i += 1
	var to_go := lab.levels_to_power()
	draw_string(font, Vector2(r.position.x, r.end.y - 26), "Next power cell in %d level%s, any skill" % [to_go, "" if to_go == 1 else "s"], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20, GOLD)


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
		_icon(k, r.position + Vector2(r.size.x * 0.5 - 16, 14), 4, col)
		draw_string(font, r.position + Vector2(0, 74), Lab.KINDS[k].name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20, TEXT if ok else DIM)
		draw_string(font, r.position + Vector2(0, 104), fmt(c) if c > 0 else "free", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, GOLD if ok else Color(GOLD, 0.4))
	draw_string(font, Vector2(0, y0 + 186), "Tap a wire to cut it · drag empty space to pan", HORIZONTAL_ALIGNMENT_CENTER, vs.x, 18, DIM)


func _wrap(text: String, size: int, width: float) -> PackedStringArray:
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


static func fmt(v: float, dec := false) -> String:
	if v >= 1e6:
		return "%.2fM" % (v / 1e6)
	if v >= 1e4:
		return "%.1fK" % (v / 1e3)
	if dec:
		return "%.1f" % v
	return str(int(v))
