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
const DIM := Color("#aea595")
const GOLD := Color("#e0b050")
const BAD := Color("#e58a70")

const BAR_H := 92.0
const NAV_H := 104.0
const TRAY_H := 346.0
const TRAY_CARDS := 140.0     # how far down the tray its cards start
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

var page := ""               # "", "relics", "menu"
var chosen = null            # id of the card whose panel is open
var sure := false            # sell was pressed once
var picking = null           # id of the Storehouse that is getting another good
var opts := {}               # what is set on the Settings page. See opt()
var notice := []             # lines of a message box, or nothing
var picked = null            # id of the wire showing its remove button
var picked_at := Vector2.ZERO
var hits: Array = []         # {rect, act, arg}: buttons as last drawn
var toast := ""
var toast_t := 0.0
var toast_col := TEXT
var toast_age := 0.0
var fresh := {}              # cards that just opened, until the player has seen them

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
var group := {}              # id -> where it stood: cards that are moved together
var lasso_next := false      # the next drag on the board draws a box
var still := 0.0             # seconds the finger has been down
var past := []               # the board before each of the last things that were done, for undo
var pulled := false          # the link in hand came off a card
var paths := {}              # wire id -> its corners
var curves := {}             # wire id -> the same with round corners, for drawing
var paths_key := 0
var laid_for = null
var laid := {}               # card id -> where it stood when the links were last laid


func stamped(_id: int) -> void:
	pass


func act(_what: String, _arg = null) -> void:
	pass


## Call this before something changes, so it can be taken back.
func remember(what: String) -> void:
	past.append({"what": what, "lab": lab.to_dict().duplicate(true), "played": lab.played, "luck": lab.rng.state, "of": lab})
	if past.size() > 20:
		past.pop_front()


## The board as it was before the last thing, with the time since then played again.
func undo() -> void:
	if past.is_empty():
		return
	var was: Dictionary = past.pop_back()
	var gone: float = lab.played - was.played
	var back := Lab.new()
	back.from_dict(was.lab)
	back.rng.state = was.luck
	if lab.guide < 0:
		back.guide = -1   # a tutorial that is over stays over
	back.advance(clampf(gone, 0.0, 86400.0), 60.0)
	back.events.clear()
	for p in past:
		p.of = back
	lab = back
	chosen = null
	picked = null
	group = {}
	say("Undone: %s." % was.what, TEXT)


func say(t: String, col := TEXT, secs := 2.6) -> void:
	toast = t
	toast_col = col
	toast_t = secs
	toast_age = 0.0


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
	return lab._good(l)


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
		return {"n": on, "out": true} if sends(on) and w.y > on.pos.y + CARD.y - tall else {}
	for n in lab.nodes:
		if sends(n) and Rect2(n.pos + Vector2(10, CARD.y), Vector2(CARD.x - 20, 30)).has_point(w):
			return {"n": n, "out": true}
	return {}


## Can links go out of this card?
static func sends(n: Dictionary) -> bool:
	return not Lab.is_shop(n.kind) and not Lab.is_hall(n.kind)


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
func free_spot(near: Vector2, skip = null, kind := "") -> Vector2:
	var by: Vector2 = lab.beside(kind if skip == null else skip.kind, near, skip) if kind != "" or skip != null else Vector2.INF
	return lab.free_spot(near, skip) if by == Vector2.INF else by


# ---------------- wires ----------------

## Links leave and enter on whichever side is handiest, run straight where cards line up,
## and otherwise turn as little as they can without running behind a card.
func lay_wires() -> void:
	if laid_for != lab:   # another board
		laid_for = lab
		laid = {}
		paths = {}
		curves = {}
		paths_key = 0
	if mode == "group" and moved:
		return   # they find their new way once the cards land
	var dragging: bool = mode == "card" and moved
	var key := hash([lab.nodes.map(func(n): return [n.id, n.pos]), lab.links.map(func(l): return l.id), dragging])
	if key == paths_key:
		return
	paths_key = key
	# only links near a card that came, went or moved look for a new way: the rest stay put
	var spots := []
	var now := {}
	for n in lab.nodes:
		if dragging and n.id == held.id:
			if laid.has(n.id):
				now[n.id] = laid[n.id]   # it counts as moved once it lands
			continue
		now[n.id] = n.pos
		if laid.get(n.id) != n.pos:
			spots.append(Rect2(n.pos, CARD).grow(30))
			if laid.has(n.id):
				spots.append(Rect2(laid[n.id], CARD).grow(30))
	for id in laid:
		if not now.has(id):
			spots.append(Rect2(laid[id], CARD).grow(30))
	laid = now
	var old := paths
	paths = {}
	var todo := []
	for l in lab.links:
		var keep: bool = old.has(l.id) and not (dragging and (l.a == held.id or l.b == held.id))
		if keep:
			var r := Rect2(old[l.id][0], Vector2.ZERO)
			for p in old[l.id]:
				r = r.expand(p)
			keep = not spots.any(func(s): return s.intersects(r.grow(1)))
		if keep:
			paths[l.id] = old[l.id]
		else:
			todo.append(l)
	# the closest pairs go first, so they get the straight lines
	var far := {}
	for l in todo:
		far[l.id] = lab.node_by_id(l.a).pos.distance_squared_to(lab.node_by_id(l.b).pos)
	todo.sort_custom(func(x, y): return far[x.id] < far[y.id] if far[x.id] != far[y.id] else x.id < y.id)
	for l in todo:
		curves.erase(l.id)
		paths[l.id] = route(Rect2(lab.node_by_id(l.a).pos, CARD), Rect2(lab.node_by_id(l.b).pos, CARD), l.a, l.get("g", ""))


## The best way from one card to another. `from` is the id of the card it leaves, or -1 for
## a link still in the hand, which nothing gets in the way of. `good` is set for a link out of a Storehouse.
func route(a: Rect2, b: Rect2, from := -1, good := "") -> PackedVector2Array:
	var best := [INF, PackedVector2Array(), 1.0]   # the last is how much cheaper a shared line can get
	var walls := []      # cards that could be in the way
	var others := []     # links that were here first: [corners, does it leave the same card, its boxes]
	if from >= 0:
		var area := a.merge(b).grow(260)
		for n in lab.nodes:
			var r := Rect2(n.pos, CARD)
			if area.intersects(r):
				walls.append(r.grow(-3 if r == a or r == b else 8))
		for l in lab.links:
			if paths.has(l.id):
				var rects := []
				for j in range(1, paths[l.id].size()):
					rects.append(Rect2(paths[l.id][j - 1], Vector2.ZERO).expand(paths[l.id][j]).grow(0.5))
				var mine: bool = l.a == from and l.get("g", "") == good
				if mine:
					best[2] = 0.4
				elif not rects.any(func(q): return area.intersects(q)):
					continue
				others.append([paths[l.id], mine, rects])
	# straight, where the two face each other
	var lo := maxf(a.position.x, b.position.x) + 16.0
	var hi := minf(a.end.x, b.end.x) - 16.0
	var down := b.position.y >= a.end.y
	if lo <= hi and (down or b.end.y <= a.position.y):
		for x in [clampf(a.get_center().x, lo, hi), clampf(b.get_center().x, lo, hi), lo, hi]:
			_weigh([Vector2(x, a.end.y if down else a.position.y), Vector2(x, b.position.y if down else b.end.y)], 0.0 if down else 40.0, best, walls, others)
	lo = maxf(a.position.y, b.position.y) + 22.0
	hi = minf(a.end.y, b.end.y) - 22.0
	var right := b.position.x >= a.end.x
	if lo <= hi and (right or b.end.x <= a.position.x):
		for y in [clampf(a.get_center().y, lo, hi), clampf(b.get_center().y, lo, hi), lo, hi]:
			_weigh([Vector2(a.end.x if right else a.position.x, y), Vector2(b.position.x if right else b.end.x, y)], 0.0, best, walls, others)
	# one, two or four corners
	var xs := _lanes(a, b, walls, 0)
	var ys := _lanes(a, b, walls, 1)
	for o in others:
		if o[1]:
			for i in range(1, o[0].size() - 1):
				xs.append(o[0][i].x)
				ys.append(o[0][i].y)
	for step in 3:   # simple ways first; more lanes only while it still runs behind a card
		var hard := step > 0
		if hard and best[0] < 2000.0:
			break
		for s in [Vector2.DOWN, Vector2.RIGHT, Vector2.LEFT, Vector2.UP]:
			var p := _side(a, s, 0.0)
			for e in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
				var extra := (0.0 if s == Vector2.DOWN else 60.0 if s == Vector2.UP else 20.0) + (70.0 if e == Vector2.DOWN else 0.0)
				for shift in [0.0, -24.0, 24.0] if b.size.x > 0.0 and not hard else [0.0]:
					_ways(p, s, _side(b, e, shift), e, xs, ys, extra + absf(shift) * 0.4, step, best, walls, others)
	return best[1]


static func _side(r: Rect2, way: Vector2, shift: float) -> Vector2:
	return r.get_center() + way * r.size * 0.5 + Vector2(absf(way.y), absf(way.x)) * shift


## Where a link could run between cards: halfway, just outside either card, and past
## whatever stands around them.
static func _lanes(a: Rect2, b: Rect2, walls: Array, axis: int) -> Array:
	var out := [(a.end[axis] + b.position[axis]) * 0.5, (b.end[axis] + a.position[axis]) * 0.5]
	for r in [a, b]:
		out.append_array([r.position[axis] - 20.0, r.end[axis] + 20.0])
	for r in walls:
		out.append_array([r.position[axis] - 8.0, r.end[axis] + 8.0])
	var kept := []
	for v in out:
		if not kept.any(func(k): return absf(k - v) < 5.0):
			kept.append(v)
	return kept


## Tries every way from p, leaving along s, to q, going in on side e.
func _ways(p: Vector2, s: Vector2, q: Vector2, e: Vector2, xs: Array, ys: Array, extra: float, step: int, best: Array, walls: Array, others: Array) -> void:
	var hard := step > 0
	var up_out := s.x == 0.0
	var up_in := e.x == 0.0
	var clear := func(v: float, at: Vector2, way: Vector2) -> bool:   # this lane is out in front of that side
		return (v - at.y) * way.y >= 12.0 if way.x == 0.0 else (v - at.x) * way.x >= 12.0
	if not hard:
		if up_out != up_in:
			var c := Vector2(p.x, q.y) if up_out else Vector2(q.x, p.y)
			if clear.call(c.y if up_out else c.x, p, s) and clear.call(c.x if up_out else c.y, q, e):
				_weigh([p, c, q], extra, best, walls, others)
		else:
			for v in ys if up_out else xs:
				if clear.call(v, p, s) and clear.call(v, q, e):
					_weigh([p, Vector2(p.x, v), Vector2(q.x, v), q] if up_out else [p, Vector2(v, p.y), Vector2(v, q.y), q], extra, best, walls, others)
		return
	var first := (ys if up_out else xs).filter(func(v): return clear.call(v, p, s))
	var last := (ys if up_in else xs).filter(func(v): return clear.call(v, q, e))
	first.sort_custom(func(u, v): return absf(u - (p.y if up_out else p.x)) < absf(v - (p.y if up_out else p.x)))
	last.sort_custom(func(u, v): return absf(u - (q.y if up_in else q.x)) < absf(v - (q.y if up_in else q.x)))
	var mids := (xs if up_out else ys).duplicate()   # the lanes nearest the two ends
	var mid: float = (p.x + q.x) * 0.5 if up_out else (p.y + q.y) * 0.5
	mids.sort_custom(func(u, v): return absf(u - mid) < absf(v - mid))
	mids = mids.slice(0, 10 if step < 2 else 24)
	var ends := 2 if step < 2 else 5
	for v in first.slice(0, ends):
		for w in last.slice(0, ends):
			if up_out != up_in:
				_weigh([p, Vector2(p.x, v), Vector2(w, v), Vector2(w, q.y), q] if up_out else [p, Vector2(v, p.y), Vector2(v, w), Vector2(q.x, w), q], extra, best, walls, others)
			else:
				for m in mids:
					_weigh([p, Vector2(p.x, v), Vector2(m, v), Vector2(m, w), Vector2(q.x, w), q] if up_out else [p, Vector2(v, p.y), Vector2(v, m), Vector2(w, m), Vector2(w, q.y), q], extra, best, walls, others)


## Keeps the way in `best` if it beats it. Length counts, each corner counts like 70 more,
## and running behind a card or along another link counts for much more.
func _weigh(w: Array, extra: float, best: Array, walls: Array, others: Array) -> void:
	var bad := extra + 70.0 * (w.size() - 2)
	for i in range(1, w.size()):
		bad += absf(w[i].x - w[i - 1].x) + absf(w[i].y - w[i - 1].y)
	if best[2] * bad >= best[0]:   # not even running along another link all the way would save it
		return
	var segs := []
	for i in range(1, w.size()):
		segs.append(Rect2(w[i - 1], Vector2.ZERO).expand(w[i]).grow(0.5))
	var along := 0.0
	for s: Rect2 in segs:
		along += s.size.x + s.size.y
		for r: Rect2 in walls:
			if r.intersects(s):
				bad += 2000.0
	if bad - 0.6 * along >= best[0]:
		return
	for o in others:   # links out of the same card do well to run together, and badly side by side
		if not o[1]:
			continue
		for t: Rect2 in o[2]:
			for s in segs:
				var on: Rect2 = s.intersection(t)
				var near: Rect2 = s.grow(12.0).intersection(t)
				if maxf(on.size.x, on.size.y) > 2.0 and minf(on.size.x, on.size.y) > 0.9:
					bad -= maxf(on.size.x, on.size.y) * 0.6
				elif maxf(near.size.x, near.size.y) > 26.0:
					bad += 100.0
	if bad >= best[0]:
		return
	for o in others:
		if o[1]:
			continue
		var p: PackedVector2Array = o[0]
		if (p[-1].distance_to(w[-1]) < 14.0 or p[-1].distance_to(w[0]) < 14.0 or p[0].distance_to(w[-1]) < 14.0):
			bad += 90.0
		for t: Rect2 in o[2]:
			for s in segs:
				var near: Rect2 = s.grow(6.0).intersection(t)
				if near.has_area():
					if maxf(near.size.x, near.size.y) > 18.0:
						bad += 160.0
					else:
						bad += 12.0
		if bad >= best[0]:
			return
	best[0] = bad
	best[1] = PackedVector2Array(w)


## A path with its corners rounded. It runs on a little way under the card it goes into.
static func curve(w: PackedVector2Array) -> PackedVector2Array:
	var pts := w.duplicate()
	pts[0] -= (pts[1] - pts[0]).normalized() * 10.0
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
	return CARDS.keys().filter(func(k): return CARDS[k].skill == tray_skill and not k in Lab.Data.RETIRED and Lab.sold_as(k) == k and not Lab.is_hall(k))


func tray_max() -> float:
	return maxf(0.0, tray_kinds().size() * (CARD.x + 12) + 20 - (vs.x - SELL_W))


func tray_kind(p: Vector2) -> String:
	var i := floori((p.x - 16 + tray_x) / (CARD.x + 12))
	var ks := tray_kinds()
	return ks[i] if p.x < vs.x - SELL_W and i >= 0 and i < ks.size() else ""


func missing(_need: Dictionary, _coins := 0.0) -> String:   # main.gd has the words
	return ""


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
			elif touches.size() == 2 and mode in ["card", "wire", "pull", "pan", "group", "lasso"]:
				if mode == "group":
					_put_back()
				if mode == "card":   # what was being dragged goes back
					held.pos = held_from
					lab.moved()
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
	still = 0.0
	pulled = false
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
			mode = "group" if group.has(n.id) else "card"
			for id in group:
				group[id] = lab.node_by_id(id).pos
			held = n
			held_from = n.pos
			grab = world(p) - n.pos
		else:
			mode = "lasso" if lasso_next else "pan"
			lasso_next = false
			grab = world(p)


func _put_back() -> void:
	for id in group:
		lab.node_by_id(id).pos = group[id]
	lab.moved()


## A finger that rests on the bare board starts a box around cards.
func _rest(dt: float) -> void:
	still += dt
	if mode == "pan" and not moved and still > 0.4:
		mode = "lasso"
		_buzz()
		say("Drag a box around the cards to move.", TEXT)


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
		"group":
			chosen = null
			picked = null
			for id in group:
				lab.node_by_id(id).pos = group[id] + world(p) - grab - held_from
		"pull":   # the end of a wire comes off in your hand
			for l in lab.links:
				if l.id == int(grab.x):
					held = lab.node_by_id(l.a)
					mode = "wire"
					pulled = true
					remember("link taken off")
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
	fresh.erase(k)
	if not lab.open(k):
		say("%s opens at Town Hall level %d." % [CARDS[k].name, CARDS[k].hall], TEXT)
	elif lab.credits < lab.cost(k) or not lab.has_goods(lab.goods_for(k)):
		tray_tip = k
		say("You need %s for that." % missing(lab.goods_for(k), lab.cost(k)), BAD)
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
				group = {}
		"lasso":
			var r := Rect2(grab, Vector2.ZERO).expand(world(p))
			group = {}
			for n in lab.nodes:
				if r.intersects(Rect2(n.pos, CARD)) and moved:
					group[n.id] = n.pos
			if not group.is_empty():
				say("Drag any of them to move all %d." % group.size() if group.size() > 1 else "Just one card. Drag it.", TEXT)
				_buzz()
		"group":
			if not moved:
				group = {}
				_choose(held)
			elif p.y >= low():
				_put_back()
			else:
				var by: Vector2 = held.pos - held_from
				for id in group:
					lab.node_by_id(id).pos = group[id]
				var to: Vector2 = lab.group_spot(group, by)
				if to != Vector2.ZERO:
					remember("cards moved")
					for id in group:
						lab.node_by_id(id).pos = group[id] + to
				lab.moved()
				_buzz()
		"card":
			if not moved:
				_choose(held)
			elif sell_box().has_point(p):
				held.pos = held_from
				lab.moved()
				if Lab.is_hall(held.kind):
					say("The Town Hall stays.", TEXT)
				else:
					remember("%s sold" % CARDS[held.kind].name)
					say("Sold for %s coins%s." % [fmt(lab.sell(held)), " and goods" if not held.goods.is_empty() else ""], GOLD)
			elif p.y >= low():
				held.pos = held_from
				lab.moved()
			else:
				var was: int = lab.row(held).size() if held.pos == held_from else 1
				var spot := free_spot(held.pos, held)
				if spot != held_from:
					held.pos = held_from
					remember("%s moved" % CARDS[held.kind].name)
				held.pos = spot
				_buzz()
				lab.moved()
				if held.pos != held_from:
					_told_strap(held, was)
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
						if not pulled:
							remember("link made")
						lab.link(held, to)
						_buzz()
		"pull":
			var l = wire_at(p) if card_at(world(p)) == null else null
			if l:   # a short link is all end: a tap on it is still a tap on the link
				picked = l.id if picked != l.id else null
				chosen = null
			else:
				_choose(lab.node_by_id(lab.links.filter(func(l): return l.id == int(grab.x))[0].b))
		"tray":
			if not moved and tray_kind(p) != "":
				tray_tip = "" if tray_tip == tray_kind(p) else tray_kind(p)
		"new":
			if p.y < low():
				remember("%s built" % CARDS[held_kind].name)
				var fresh = lab.buy(held_kind, free_spot(world(p) - CARD * Vector2(0.5, 0.75), null, held_kind))
				if fresh != null:
					tray_tip = ""
					stamped(fresh.id)
					_buzz()
					_told_strap(fresh, 1)
				else:
					past.pop_back()
	held = null


func _told_strap(n: Dictionary, was: int) -> void:
	if lab.row(n).size() > was:
		var more := "They share their links now."
		if lab.up_who(n).size() < lab.row(n).size():
			more = "Tap one to bring it up to size %d." % lab.up_size(n)
		elif lab.row(n).size() == Lab.FULL_ROW:
			more = "A full row has no size limit."
		say("Strapped together. " + more, TEXT)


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


## Is this set on the Settings page? Everything but keeping the screen on starts that way.
func opt(k: String):
	return opts.get(k, {"awake": false, "rate": 0}.get(k, true))


func _buzz() -> void:
	if OS.has_feature("mobile") and opt("buzz"):
		Input.vibrate_handheld(12)
