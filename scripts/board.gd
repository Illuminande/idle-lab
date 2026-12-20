extends Node2D
## The board: where things are, how wires run, and every touch. main.gd draws it.
##
## The board has its own coordinates. screen() and world() go between the two.

const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const CARDS := Data.CARDS
const ITEMS := Data.ITEMS
const CARD := Lab.SIZE

const TEXT := Color("#e6e1d6")
const DIM := Color("#a0a5ae")
const GOLD := Color("#e0b050")
const BAD := Color("#e58a70")

const BAR_H := 92.0
const NAV_H := 84.0
const TRAY_H := 306.0
const TRAY_CARDS := 100.0     # how far down the tray its cards start
const PANEL_H := 430.0
const SELL_W := 132.0
const FOOT := 38.0           # the strip at the bottom of a card: links are dragged out of it
const HIT := 46.0            # how close a finger has to come to the end of a link
const TAP := 18.0            # a press that moves less than this is a tap

var lab := Lab.new()
var vs := Vector2(720, 1560)
var inset_top := 0.0
var inset_bottom := 0.0
var cam := Vector2.ZERO      # board point at the top left of the screen
var zoom := 1.0
var awake := 2.0

var page := ""               # "", "skills", "relics", "menu"
var chosen = null            # id of the card whose panel is open
var sure := false            # sell was pressed once
var notice := []             # lines of a message box, or nothing
var picked = null            # id of the wire showing its remove button
var picked_at := Vector2.ZERO
var hits: Array = []         # {rect, act, arg}: buttons as last drawn
var toast := ""
var toast_t := 0.0
var toast_col := TEXT

var mode := ""               # "", "card", "wire", "pull", "pan", "tray", "new", "button", "pinch", "done"
var finger_id := -1
var touches := {}
var press_at := Vector2.ZERO
var finger := Vector2.ZERO
var moved := false
var held = null              # card being moved, or the one a wire starts at
var held_from := Vector2.ZERO
var held_kind := ""          # card being dragged up from the tray
var grab := Vector2.ZERO
var tray_x := 0.0
var tray_skill := "mining"
var tray_tip := ""
var paths := {}              # wire id -> its corners
var curves := {}             # wire id -> the same with round corners, for drawing
var paths_key := 0


func act(_what: String, _arg = null) -> void:
	pass


func say(t: String, col := TEXT, secs := 2.6) -> void:
	toast = t
	toast_col = col
	toast_t = secs


## 1234567 -> "1.23M"
static func fmt(v: float) -> String:
	if v < 1000.0:
		return str(floori(v)) if v >= 100.0 or is_equal_approx(v, roundf(v)) else "%.1f" % v
	for u in [[1e21, "Sx"], [1e18, "Qi"], [1e15, "Qa"], [1e12, "T"], [1e9, "B"], [1e6, "M"], [1e3, "K"]]:
		if v >= u[0]:
			var x: float = v / u[0]
			var d := 2 if x < 10 else 1 if x < 100 else 0
			return str(floorf(x * pow(10, d)) / pow(10, d)).trim_suffix(".0") + u[1]
	return ""


# ---------------- geometry ----------------

func top() -> float:
	return inset_top + BAR_H


func nav_y() -> float:
	return vs.y - inset_bottom - NAV_H


## Where the tray or the open card's panel starts.
func low() -> float:
	return nav_y() - (PANEL_H if chosen != null else TRAY_H)


func world(p: Vector2) -> Vector2:
	return p / zoom + cam


func screen(w: Vector2) -> Vector2:
	return (w - cam) * zoom


func zoom_to(z: float, from: Vector2, to: Vector2) -> void:
	var w := world(from)
	zoom = clampf(z, 0.2, 1.6)
	cam = (w - to / zoom).clamp(Vector2(-8000, -8000), Vector2(8000, 12000))


func fit() -> void:
	if lab.nodes.is_empty():
		return
	var r := Rect2(lab.nodes[0].pos, CARD)
	for n in lab.nodes:
		r = r.merge(Rect2(n.pos, CARD))
	r = r.grow(36)
	var area := Rect2(0, top(), vs.x, nav_y() - TRAY_H - top())
	zoom = clampf(minf(area.size.x / r.size.x, area.size.y / r.size.y), 0.2, 1.15)
	cam = r.get_center() - area.get_center() / zoom


func out_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(CARD.x * 0.5, CARD.y)


func good_of(l: Dictionary) -> String:
	return CARDS[lab.node_by_id(l.a).kind].out


func card_at(w: Vector2):
	for i in range(lab.nodes.size() - 1, -1, -1):
		if Rect2(lab.nodes[i].pos, CARD).has_point(w):
			return lab.nodes[i]
	return null


## What a finger is on: {n, out} for the foot of a card, {n, wire} for the end of a link, or {}.
func port_at(p: Vector2) -> Dictionary:
	var w := world(p)
	var on = card_at(w)
	var best := {}
	var near := minf(HIT, 60.0 * zoom)
	if on:
		near = minf(near, 24.0)
	for l in lab.links:
		if paths.has(l.id):
			var d := screen(paths[l.id][-1]).distance_to(p)
			if d < near:
				near = d
				best = {"n": lab.node_by_id(l.b), "wire": l}
	if not best.is_empty():
		return best
	var tall := clampf(44.0 / zoom, FOOT, CARD.y * 0.35)   # easier to hit when zoomed out
	if on:
		return {"n": on, "out": true} if not Lab.is_shop(on.kind) and w.y > on.pos.y + CARD.y - tall else {}
	for n in lab.nodes:
		if not Lab.is_shop(n.kind) and Rect2(n.pos + Vector2(10, CARD.y), Vector2(CARD.x - 20, 30)).has_point(w):
			return {"n": n, "out": true}
	return {}


func wire_at(p: Vector2):
	var best = null
	var near := 26.0
	for l in lab.links:
		var pts: PackedVector2Array = paths.get(l.id, PackedVector2Array())
		for i in range(1, pts.size()):
			var q := Geometry2D.get_closest_point_to_segment(world(p), pts[i - 1], pts[i])
			if screen(q).distance_to(p) < near:
				near = screen(q).distance_to(p)
				best = l
				picked_at = q
	return best


## The nearest spot on the grid where a card fits.
func free_spot(near: Vector2, skip = null) -> Vector2:
	var g := Lab.GRID
	var c := near.snapped(Vector2(g, g))
	for ring in 60:
		var best = null
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var p := c + Vector2(x, y) * g
				if lab.nodes.any(func(n): return n != skip and Rect2(n.pos, CARD).grow(g * 0.5).intersects(Rect2(p, CARD))):
					continue
				if best == null or p.distance_to(near) < best.distance_to(near):
					best = p
		if best != null:
			return best
	return c


# ---------------- wires ----------------

## Links run straight with square corners, go in at whichever side is handiest, and keep
## off other cards and other links where they can.
func lay_wires() -> void:
	var dragging: bool = mode == "card" and moved
	var key := hash([lab.nodes.map(func(n): return [n.id, n.pos]), lab.links.map(func(l): return l.id), dragging])
	if key == paths_key:
		return
	paths_key = key
	# a card in the hand only takes its own links along: the rest settle when it lands
	var todo: Array = lab.links.filter(func(l): return not dragging or not paths.has(l.id) or l.a == held.id or l.b == held.id)
	var old := paths
	paths = {}
	if dragging:
		for l in lab.links:
			if not todo.has(l):
				paths[l.id] = old[l.id]
	for l in todo:
		var to: Dictionary = lab.node_by_id(l.b)
		var mates: Array = lab.links.filter(func(m): return m.b == l.b)
		mates.sort_custom(func(x, y): return lab.node_by_id(x.a).pos.x < lab.node_by_id(y.a).pos.x)
		curves.erase(l.id)
		paths[l.id] = route(out_port(lab.node_by_id(l.a)), to.pos, (mates.find(l) + 1.0) / (mates.size() + 1.0), ITEMS.keys().find(good_of(l)), l.a)


## From the foot of a card at `a` into the card standing at `b`. `t` is how far along a side it goes in,
## so links into one card don't land on the same spot.
func route(a: Vector2, b: Vector2, t: float, lane: int, from := -1) -> PackedVector2Array:
	var off := ((lane * 3) % 7 - 3) * 6.0   # keeps goods that share a gap apart
	var end := Vector2(b.x + CARD.x * t, b.y)
	var y1 := a.y + 41.0 + off
	var y2 := end.y - 41.0 + off
	var gap := end.y - a.y
	var ways := []
	if gap > 40.0:
		if gap < 110.0:   # cards in neighbouring rows share one gap
			y1 = (a.y + end.y) * 0.5 + off * clampf((gap - 40.0) / 30.0, 0.0, 1.0)
			y2 = y1
		ways = [[a, Vector2(a.x, y1), Vector2(end.x, y1), end], [a, Vector2(a.x, y2), Vector2(end.x, y2), end]]
		if absf(a.x - end.x) < 10.0 or (a.x > b.x + 14.0 and a.x < b.x + CARD.x - 14.0):
			ways.append([a, Vector2(a.x, b.y)])
	var side_y := b.y + 34.0 + (CARD.y - 74.0) * t
	for s in [-1.0, 1.0]:
		var edge := Vector2(b.x if s < 0 else b.x + CARD.x, side_y)
		var x: float = edge.x + s * (19.0 + off * 0.3)
		if (a.x - edge.x) * s > 22.0 and side_y > a.y + 10.0:
			ways.append([a, Vector2(a.x, side_y), edge])
		ways.append([a, Vector2(a.x, y1), Vector2(x, y1), Vector2(x, side_y), edge])
		ways.append([a, Vector2(a.x, y1), Vector2(x, y1), Vector2(x, y2), Vector2(end.x, y2), end])
	var under := Vector2(end.x, b.y + CARD.y)
	var y3 := maxf(a.y, under.y) + 41.0 + off
	ways.append([a, Vector2(a.x, y3), Vector2(under.x, y3), under])
	var best := [INF, PackedVector2Array()]
	for w in ways:
		_weigh(w, best, from)
	if best[0] >= 10.0:   # something stands in the way: go round
		for i in 12:
			for s in [-1, 1]:
				var x: float = (a.x if i % 2 == 0 else end.x) + s * (90.0 + 45.0 * floorf(i / 2.0)) + off
				_weigh([a, Vector2(a.x, y1), Vector2(x, y1), Vector2(x, y2), Vector2(end.x, y2), end], best, from)
				_weigh([a, Vector2(a.x, y1), Vector2(x, y1), Vector2(x, y3), Vector2(under.x, y3), under], best, from)
	return best[1]


## Keeps the path in `best` if it beats it: short, few corners, clear of cards and links.
func _weigh(w: Array, best: Array, from: int) -> void:
	var bad := 0.0
	for i in range(1, w.size()):
		bad += w[i - 1].distance_to(w[i]) * 0.001 + 0.05
	if bad >= best[0]:
		return
	for i in range(1, w.size()):
		var seg := Rect2(w[i - 1], Vector2.ZERO).expand(w[i]).grow(3)
		for n in lab.nodes:
			if seg.intersects(Rect2(n.pos, CARD).grow(-6)):
				bad += 10.0
		if bad >= best[0]:
			return
		for l in lab.links:
			if l.a == from or not paths.has(l.id):   # links out of one card may share a lane
				continue
			var p: PackedVector2Array = paths[l.id]
			for j in range(1, p.size()):
				var both := seg.intersection(Rect2(p[j - 1], Vector2.ZERO).expand(p[j]).grow(3))
				if maxf(both.size.x, both.size.y) > 16.0:
					bad += 0.25
	if bad < best[0]:
		best[0] = bad
		best[1] = PackedVector2Array(w)


## A path with its corners rounded. It runs on a little way under the card it goes into.
static func curve(w: PackedVector2Array) -> PackedVector2Array:
	var pts := w.duplicate()
	pts[-1] += (pts[-1] - pts[-2]).normalized() * 16.0
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size() - 1):
		var r := minf(16.0, minf(pts[i].distance_to(pts[i - 1]), pts[i].distance_to(pts[i + 1])) * 0.5)
		var from := pts[i].move_toward(pts[i - 1], r)
		var to := pts[i].move_toward(pts[i + 1], r)
		for k in 7:
			var t := k / 6.0
			out.append(from.lerp(pts[i], t).lerp(pts[i].lerp(to, t), t))
	out.append(pts[-1])
	return out


## Small arrowheads `gap` apart all along a path, the first at `from`.
func arrows(pts: PackedVector2Array, from: float, gap: float, col: Color) -> void:
	var left := from
	for i in range(1, pts.size()):
		var s := pts[i - 1].distance_to(pts[i])
		if s < 0.01:
			continue
		var d := (pts[i] - pts[i - 1]) / s
		var side := d.orthogonal() * 7.5
		while left <= s:
			var at := pts[i - 1] + d * left
			draw_colored_polygon(PackedVector2Array([at + d * 9.0, at - d * 6.0 + side, at - d * 6.0 - side]), col)
			left += gap
		left -= s


# ---------------- the tray ----------------

## The cards of the skill the tray is showing, in the order they open.
func tray_kinds() -> Array:
	return CARDS.keys().filter(func(k): return CARDS[k].skill == tray_skill and Lab.sold_as(k) == k)


func tray_max() -> float:
	return maxf(0.0, tray_kinds().size() * (CARD.x + 12) + 20 - (vs.x - SELL_W))


func tray_kind(p: Vector2) -> String:
	var i := floori((p.x - 16 + tray_x) / (CARD.x + 12))
	var ks := tray_kinds()
	return ks[i] if p.x < vs.x - SELL_W and i >= 0 and i < ks.size() else ""


func sell_box() -> Rect2:
	return Rect2(vs.x - SELL_W, nav_y() - TRAY_H, SELL_W, TRAY_H)


# ---------------- touch ----------------

func _input(e: InputEvent) -> void:
	awake = 2.0
	if e is InputEventScreenTouch:
		var p: Vector2 = make_input_local(e).position
		if e.pressed:
			touches[e.index] = p
			if touches.size() == 1:
				finger_id = e.index
				_press(p)
			elif touches.size() == 2 and mode in ["card", "wire", "pull", "pan"]:
				if mode == "card":   # what was being dragged goes back
					held.pos = held_from
				held = null
				mode = "pinch"
		else:
			touches.erase(e.index)
			if mode in ["pinch", "done"]:
				mode = "done" if not touches.is_empty() else ""
			elif e.index == finger_id:
				_release(p)
				mode = "done" if not touches.is_empty() else ""
	elif e is InputEventScreenDrag and touches.has(e.index):
		var p: Vector2 = make_input_local(e).position
		if mode == "pinch" and touches.size() >= 2:
			var ks := touches.keys()
			var a0: Vector2 = touches[ks[0]]
			var b0: Vector2 = touches[ks[1]]
			touches[e.index] = p
			var a1: Vector2 = touches[ks[0]]
			var b1: Vector2 = touches[ks[1]]
			zoom_to(zoom * a1.distance_to(b1) / maxf(1.0, a0.distance_to(b0)), (a0 + b0) * 0.5, (a1 + b1) * 0.5)
		else:
			touches[e.index] = p
			if e.index == finger_id:
				_drag(p)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var p: Vector2 = make_input_local(e).position
		zoom_to(zoom * (1.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.9), p, p)


func _press(p: Vector2) -> void:
	press_at = p
	finger = p
	moved = false
	held = null
	mode = "done"
	for h in hits:
		if h.rect.has_point(p):
			mode = "button"
			return
	if not notice.is_empty() or page != "" or p.y < top():
		return
	if p.y >= low():
		if chosen == null and p.y < nav_y():
			mode = "tray"
			grab = Vector2(tray_x, 0)
		return
	var port := port_at(p)
	if port.has("out"):
		mode = "wire"
		held = port.n
	elif port.has("wire"):
		mode = "pull"
		grab = Vector2(port.wire.id, 0)
	else:
		var n = card_at(world(p))
		if n:
			mode = "card"
			held = n
			held_from = n.pos
			grab = world(p) - n.pos
		else:
			mode = "pan"
			grab = world(p)


func _drag(p: Vector2) -> void:
	finger = p
	if not moved and p.distance_to(press_at) < TAP:
		return
	var began := not moved
	moved = true
	match mode:
		"pan":
			cam = grab - p / zoom
		"card":
			if began:
				chosen = null
				picked = null
			held.pos = world(p) - grab
		"pull":   # the end of a wire comes off in your hand
			for l in lab.links:
				if l.id == int(grab.x):
					held = lab.node_by_id(l.a)
					mode = "wire"
					lab.unlink(l.id)
					return
		"tray":
			var d := p - press_at
			if began and d.y < -absf(d.x) * 0.7:
				_lift(tray_kind(press_at))
			else:
				tray_x = clampf(grab.x - d.x, 0.0, tray_max())


## A card leaves the tray, if it can be built.
func _lift(k: String) -> void:
	mode = "done"
	if k == "":
		return
	if not lab.open(k):
		say("%s opens at %s level %d." % [CARDS[k].name, Lab.SKILLS[CARDS[k].skill].name, CARDS[k].lv], TEXT)
	elif lab.credits < lab.cost(k):
		say("%s costs %s. You have %s." % [CARDS[k].name, fmt(lab.cost(k)), fmt(floorf(lab.credits))], BAD)
	else:
		mode = "new"
		held_kind = k


func _release(p: Vector2) -> void:
	match mode:
		"button":
			for h in hits:
				if h.rect.has_point(p) and h.rect.has_point(press_at):
					act(h.act, h.arg)
					break
		"pan":
			if not moved:
				var l = wire_at(p)
				picked = l.id if l and picked != l.id else null
				chosen = null
		"card":
			if not moved:
				_choose(held)
			elif sell_box().has_point(p):
				held.pos = held_from
				say("Sold for %s." % fmt(lab.sell(held)), GOLD)
			elif p.y >= low():
				held.pos = held_from
			else:
				held.pos = free_spot(held.pos, held)
				_buzz()
		"wire":
			if not moved:
				if Rect2(held.pos, CARD).has_point(world(p)):
					_choose(held)
				else:
					say("Drag from here to another card.", TEXT)
			elif p.y < low():
				var to = wire_target(p)
				if to:
					var no := lab.cant_link(held, to)
					if no != "":
						say(no, BAD)
					else:
						lab.link(held, to)
						_buzz()
		"pull":
			_choose(lab.node_by_id(lab.links.filter(func(l): return l.id == int(grab.x))[0].b))
		"tray":
			if not moved and tray_kind(p) != "":
				tray_tip = "" if tray_tip == tray_kind(p) else tray_kind(p)
		"new":
			if p.y < low() and lab.buy(held_kind, free_spot(world(p) - CARD * Vector2(0.5, 0.75))) != null:
				tray_tip = ""
				_buzz()
	held = null


func _choose(n: Dictionary) -> void:
	chosen = n.id
	sure = false
	picked = null


## The card a wire would go to: the one under the finger, or the nearest that can take it.
func wire_target(p: Vector2):
	var on = card_at(world(p))
	if on:
		return on if on != held else null
	var best = null
	var near := 60.0 / zoom
	for n in lab.nodes:
		var d: float = world(p).distance_to(world(p).clamp(n.pos, n.pos + CARD))
		if d < near and lab.cant_link(held, n) == "":
			near = d
			best = n
	return best


func _buzz() -> void:
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(12)
