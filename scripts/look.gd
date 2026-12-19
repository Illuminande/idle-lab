extends RefCounted
## Colours, lettering and shapes.
##
## A chip lab on the night shift: the floor is nearly dark and its amber safe light is
## kept for things you can press or have earned.
## Wafers take the colour a real one shows as its oxide film thickens.

const ROOM := Color("#16130f")
const JOINT := Color("#221d17")   # gaps and holes in the floor tiles
const SHADE := Color("#0d0b09")
const INK := Color("#15110c")     # lettering on light colours, sleeves around wires
const SLAB := Color("#2a241d")    # machines, panels and the tray
const WELL := Color("#3b332a")    # empty slots and grooves on a slab
const TEXT := Color("#e4dac8")
const DIM := Color("#a1947f")
const GOLD := Color("#d9ab58")
const BAD := Color("#e07a5f")

## Film thickness in nanometres -> colour. A level is worth 5 nm.
const FILM := [[0, "#8f959b"], [50, "#b89b72"], [70, "#8a5a33"], [100, "#5b2266"], [120, "#2a48b8"],
	[150, "#7db7d9"], [170, "#c9d48b"], [200, "#e3c25a"], [250, "#ee9152"], [270, "#b5406e"],
	[300, "#5a3fc0"], [320, "#2e86b5"], [340, "#6fc79a"], [360, "#a9cf5c"], [390, "#e8d64b"],
	[410, "#f2b070"], [430, "#f08fa8"], [460, "#c0408f"], [480, "#6b46c9"], [500, "#3aa6b0"]]

static var _face: FontVariation


static func film(level: float) -> Color:
	var nm := clampf(level, 0.0, 99.0) * 5.0
	for i in range(1, FILM.size()):
		if nm <= FILM[i][0]:
			var f: float = (nm - FILM[i - 1][0]) / (FILM[i][0] - FILM[i - 1][0])
			return _soft(Color(FILM[i - 1][1]).lerp(Color(FILM[i][1]), f))
	return _soft(Color(FILM[-1][1]))


## Real film colours glare on a dark screen, so take some of the punch out.
static func _soft(c: Color) -> Color:
	return c.lerp(Color("#6b6053"), 0.28)


## Ink or light lettering, whichever reads on this colour.
static func on(c: Color) -> Color:
	return INK if c.get_luminance() > 0.4 else TEXT


## The heading face: the normal font, a little heavier and narrower.
static func face() -> FontVariation:
	if _face == null:
		_face = FontVariation.new()
		_face.base_font = ThemeDB.fallback_font
		_face.variation_embolden = 0.55
		_face.variation_transform = Transform2D(Vector2(0.93, 0), Vector2(0, 1), Vector2.ZERO)
	return _face


## `h` is the height of a capital letter.
static func _size(h: float) -> int:
	return roundi(h * 1.22)


static func big_width(t: String, h: float) -> float:
	return face().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, _size(h)).x


## Headings and numbers. `at` is the top left; align 0 left, 1 centre, 2 right inside width.
## Shrinks when the text is wider than `width`.
static func big(c: CanvasItem, at: Vector2, t: String, h: float, col: Color, align := 0, width := 0.0) -> void:
	var size := _size(h)
	var w := big_width(t, h)
	if width > 0.0 and w > width:
		size = maxi(8, floori(size * width / w))
		w = face().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := at.x + (0.0 if align == 0 else (width - w) * (0.5 if align == 1 else 1.0))
	c.draw_string(face(), Vector2(x, at.y + h * 0.5 + size * 0.357), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## The machine bodies: a bitten-off block, a chamber with cut corners, a stepped mast.
static func body(kind: String, r: Rect2) -> PackedVector2Array:
	var p := r.position
	var w := r.size.x
	var h := r.size.y
	var pts := []
	match kind:
		"vein":
			pts = [[0, 0], [w, 0], [w, h], [0, h], [0, h * 0.86], [14, h * 0.78], [0, h * 0.70], [0, h * 0.58], [14, h * 0.5], [0, h * 0.42], [0, h * 0.30], [14, h * 0.22], [0, h * 0.14]]
		"forge":
			pts = [[24, 0], [w - 24, 0], [w, 24], [w, h - 24], [w - 24, h], [24, h], [0, h - 24], [0, 24]]
		_:
			pts = [[0, 22], [w - 72, 22], [w - 72, 11], [w - 36, 11], [w - 36, 0], [w, 0], [w, h], [0, h]]
	var out := PackedVector2Array()
	for q in pts:
		out.append(p + Vector2(q[0], q[1]))
	return out


## A wafer with its flat edge at the bottom, and a ring that fills clockwise.
static func wafer(c: CanvasItem, at: Vector2, r: float, film_col: Color, f: float, ring: Color, groove: Color) -> void:
	var pts := PackedVector2Array()
	for i in 37:
		var a := PI * 0.5 + 0.42 + (TAU - 0.84) * i / 36.0
		pts.append(at + Vector2(cos(a), sin(a)) * r)
	c.draw_colored_polygon(pts, film_col)
	# the film is thinner at the rim, so the edge shows an earlier colour
	c.draw_arc(at, r - 2.5, PI * 0.5 + 0.42, PI * 2.5 - 0.42, 36, film_col.darkened(0.22), 3.0, true)
	c.draw_arc(at, r + 6, 0, TAU, 40, groove, 5.0, true)
	if f > 0.005:
		c.draw_arc(at, r + 6, -PI * 0.5, -PI * 0.5 + TAU * clampf(f, 0, 1), 40, ring, 5.0, true)


## A circuit trace: straight out, one 45 degree run, straight in. Its length is what
## Lab.trace_len works out, so wires that look matched are matched.
static func trace(a: Vector2, b: Vector2, stub: float) -> PackedVector2Array:
	var p := a + Vector2(stub, 0)
	var q := b - Vector2(stub, 0)
	var d := q - p
	var m := minf(absf(d.x), absf(d.y))
	var diag := Vector2(signf(d.x), signf(d.y)) * m
	var rest := d - diag
	var out := PackedVector2Array([a])
	for pt in [p, p + rest * 0.5, p + rest * 0.5 + diag, q, b]:
		if out[-1].distance_to(pt) > 0.01:
			out.append(pt)
	return out


## The point a fraction of the way along a path.
static func along(pts: PackedVector2Array, f: float) -> Vector2:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	var left := clampf(f, 0, 1) * total
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if left <= seg:
			return pts[i - 1].lerp(pts[i], left / maxf(seg, 0.001))
		left -= seg
	return pts[-1]
