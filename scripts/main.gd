extends Node2D
## Idle Lab, build step 1: the wiring prototype.
## Drag a machine to move it, drag from its glowing output port onto another machine
## to wire them, tap a wire to cut it, drag empty space to pan, drop a machine on the
## tray to scrap it.

const Lab = preload("res://scripts/lab.gd")

const TOP := 150.0
const TRAY := 230.0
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
	lab.add_node("vein", Vector2(30, 250))
	lab.add_node("vein", Vector2(30, 560))
	lab.add_node("forge", Vector2(420, 400))
	lab.add_node("uplink", Vector2(220, 780))
	say("Drag from a glowing port onto another machine.", TEXT, 6.0)


func _box(bg: Color, border: Color, w: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(w)
	b.set_corner_radius_all(14)
	b.anti_aliasing = true
	return b


func say(text: String, col := TEXT, t := 2.6) -> void:
	toast = text
	toast_col = col
	toast_t = t


func _process(delta: float) -> void:
	clock += delta
	vs = get_viewport_rect().size
	lab.step(delta)
	for e in lab.events:
		if e.k == "credit":
			var n = lab.node_by_id(e.id)
			if n:
				pops.append({"pos": n.pos + Vector2(NS.x * 0.5, 0), "t": 0.0, "s": "+%d" % int(e.v)})
	lab.events.clear()
	for i in range(pops.size() - 1, -1, -1):
		pops[i].t += delta
		if pops[i].t > 1.0:
			pops.remove_at(i)
	for id in flash.keys():
		flash[id] -= delta
		if flash[id] <= 0:
			flash.erase(id)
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
	if p.y >= vs.y - TRAY:
		mode = "tray"
		return
	if p.y < TOP:
		mode = ""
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
			elif p.y >= vs.y - TRAY:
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
		say("Need %s credits for a %s." % [fmt(c), Lab.KINDS[kind].name], BAD)
		return
	var n = lab.buy(kind, free_spot())
	say("Built a %s. Tap it to see what it does." % Lab.KINDS[kind].name, KIND_COL[kind], 2.4)
	flash.erase(n.id)


## First grid spot near the middle of the screen that no machine overlaps.
func free_spot() -> Vector2:
	var centre := cam + Vector2(vs.x * 0.5, (TOP + vs.y - TRAY) * 0.5) - NS * 0.5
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
	return Rect2(15 + i * (w + 15), vs.y - TRAY + 26, w, 120)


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
	if toast_t > 0 and toast != "":
		var a := clampf(toast_t / 0.4, 0, 1)
		var w := vs.x - 60
		var lines := _wrap(toast, 22, w - 40)
		var h := 22 + lines.size() * 30
		var r := Rect2(30, TOP + 18, w, h)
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
			status = "1 data / s" if _has_out(n) else "idle - wire me out"
			fill = n.prog
		"forge":
			status = "data %d/%d" % [n.buf, Lab.BUF_CAP]
			fill = n.prog
		"uplink":
			var c := lab.feeders(n)
			status = "%d forge%s in" % [c, "" if c == 1 else "s"]
			fill = 0.0
	draw_string(font, r.position + Vector2(18, 94), status, HORIZONTAL_ALIGNMENT_LEFT, NS.x - 34, 22, DIM)
	if k != "uplink":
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
	draw_rect(Rect2(0, 0, vs.x, TOP), BAR)
	draw_line(Vector2(0, TOP), Vector2(vs.x, TOP), Color(GOLD, 0.35), 2)
	draw_string(font, Vector2(26, 46), "IDLE LAB", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(GOLD, 0.8))
	draw_string(font, Vector2(26, 46), "step 1 · wiring prototype", HORIZONTAL_ALIGNMENT_RIGHT, vs.x - 52, 18, DIM)
	var d := Vector2(42, 102)
	draw_colored_polygon(PackedVector2Array([d + Vector2(0, -14), d + Vector2(12, 0), d + Vector2(0, 14), d + Vector2(-12, 0)]), GOLD)
	draw_string(font, Vector2(66, 120), fmt(lab.credits), HORIZONTAL_ALIGNMENT_LEFT, -1, 54, TEXT)
	draw_string(font, Vector2(26, 118), "+%s / s" % fmt(lab.rate, true), HORIZONTAL_ALIGNMENT_RIGHT, vs.x - 52, 28, GOLD)


func _tray() -> void:
	var y0 := vs.y - TRAY
	draw_rect(Rect2(0, y0, vs.x, TRAY), BAR)
	draw_line(Vector2(0, y0), Vector2(vs.x, y0), Color("#263142"), 2)
	if mode == "node" and held and moved:
		var over := finger.y >= y0
		draw_rect(Rect2(0, y0, vs.x, TRAY), Color(BAD, 0.22 if over else 0.08))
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
		draw_string(font, r.position + Vector2(0, 104), fmt(c), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, GOLD if ok else Color(GOLD, 0.4))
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
