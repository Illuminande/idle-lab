extends Node2D
## The land under the cards. Each card changes what lies around it: trees by a Forest, wheat by
## a Farm, reeds by a Pond. It is laid out when cards move or grow, and only shifted after that.

const Lab = preload("res://scripts/lab.gd")
const CELL := 70.0
const WILD := 700.0          # how far bare land goes on past the last card
const GROWS := 0.7           # seconds a new plant takes to come up
const SHADER := "shader_type canvas_item;
void vertex() { VERTEX.x += sin(TIME * 1.4 + VERTEX.x * 0.011 + VERTEX.y * 0.007) * (1.0 - UV.y) * 3.5; }"

## The paper: grain and stains that stay put, and the shade of clouds that pass over it.
const PAPER := "shader_type canvas_item;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec4 col : source_color;
varying vec2 at;
void vertex() { at = VERTEX; }
void fragment() {
	float fine = texture(grain, at / 620.0).r * 0.5 + texture(grain, at.yx / 210.0).r * 0.5 - 0.5;
	float stain = texture(grain, at / 2900.0 + 0.3).r - 0.5;
	vec2 wind = vec2(TIME * 0.009, TIME * 0.005);
	float cloud = texture(grain, at / 5200.0 - wind).r * 0.6 + texture(grain, at / 3300.0 - wind * 1.7).r * 0.4;
	float shade = 1.0 + fine * 0.10 + stain * 0.06 - smoothstep(0.42, 0.72, cloud) * 0.07;
	COLOR = vec4(col.rgb * shade, 1.0);
}"

const PICS := {
	"tree": ["...##...", "..####..", ".######.", "########", "########", ".######.", "...##...", "...##..."],
	"pine": ["...##...", "..####..", "...##...", ".######.", "..####..", "########", "...##...", "...##..."],
	"stump": ["........", "........", "........", "..####..", ".##..##.", ".######.", ".######.", "##.##.##"],
	"bush": ["........", "........", "........", "..##.#..", ".######.", "########", "########", ".######."],
	"wheat": [".#..#..#", "########", ".#..#..#", "########", ".#..#..#", ".#..#..#", ".#..#..#", ".#..#..#"],
	"tuft": ["........", "........", "........", "........", "#...#..#", ".#..#.#.", ".##.#.#.", "..####.."],
	"flower": ["........", "..#.....", ".###..#.", "..#..###", "..#...#.", "..##.##.", "...###..", "...#...."],
	"sheep": ["........", "..####..", ".######.", "########", "#######.", ".#####..", ".#..#...", ".#..#..."],
	"rock": ["........", "........", "...##...", "..####..", ".######.", ".#######", "########", "########"],
	"crystal": ["...#....", "..##..#.", "..##.##.", "#.##.##.", "####.##.", ".######.", ".######.", "..####.."],
	"pebbles": ["........", "........", "........", ".##.....", ".##..##.", ".....##.", "##......", "##..#..."],
	"coal": ["........", "........", "........", "...#....", "..###...", ".#####..", "####.##.", "########"],
	"bricks": ["........", "........", "........", "...###..", "...###..", "........", "###.###.", "###.###."],
	"ripple": ["........", "........", ".####...", "#....#..", "....####", "...#....", ".###....", "........"],
	"reed": [".#......", ".#...#..", ".#...#..", ".#.#.#..", "..##.#..", "..##.#..", "...###..", "...##..."],
	"lily": ["........", "........", "........", "........", ".####...", "######..", "###..#..", ".####..."],
	"cobble": ["........", "........", ".###.##.", ".###.##.", "........", "##.###..", "##.###..", "........"],
	"crate": ["........", "........", "#######.", "#.#.#.#.", "#######.", "#.#.#.#.", "#######.", "........"],
	"lamp": ["..###...", "..#.#...", "..###...", "...#....", "...#....", "...#....", "...#....", "..###..."],
}
const SWAYS := ["tree", "pine", "bush", "wheat", "tuft", "flower", "reed"]
const AROUND := {
	"mining": ["rock", "crystal", "pebbles", "rock", "pebbles"],
	"crafting": ["tree", "pine", "tree", "stump", "bush", "pine"],
	"forging": ["coal", "bricks", "coal", "pebbles"],
	"farming": ["wheat", "tuft", "wheat", "flower"],
	"fishing": ["ripple", "reed", "ripple", "lily"],
	"uploading": ["cobble", "crate", "cobble", "lamp"],
}
const OF_KIND := {
	"pasture": ["sheep", "tuft", "sheep", "tuft"], "dairy": ["sheep", "tuft", "flower"], "herb_garden": ["flower", "bush", "flower"],
	"flax_field": ["flower", "tuft"], "vineyard": ["bush", "tuft"], "quarry": ["rock", "bricks", "rock"], "marble_quarry": ["rock", "bricks", "rock"],
}
const GREEN := ["tree", "pine", "bush", "reed", "lily"]
const BARE := ["tuft", "pebbles", "tuft", "flower"]

var board
var dots: Callable           # picture rows -> which dots are on
var tex := {}
var glow_tex: GradientTexture2D
var paper := Node2D.new()
var plants := Node2D.new()   # what the wind moves
var things := []             # [picture, middle of its foot, size, colour, when it came up]
var born := {}               # cell -> [picture, when]
var key := 0
var next_look := 0.0
var young := 0.0
var laying := false
var shown := true
var clock := 0.0


func _init(b, pic: Callable) -> void:
	board = b
	dots = pic
	show_behind_parent = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var grad := Gradient.new()
	grad.set_color(0, Color.WHITE)
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.5, Color(1, 1, 1, 0.5))
	glow_tex = GradientTexture2D.new()
	glow_tex.gradient = grad
	glow_tex.fill = GradientTexture2D.FILL_RADIAL
	glow_tex.fill_from = Vector2(0.5, 0.5)
	glow_tex.fill_to = Vector2(1.0, 0.5)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	var im := noise.get_seamless_image(256, 256)
	im.generate_mipmaps()
	var old := ShaderMaterial.new()
	old.shader = Shader.new()
	old.shader.code = PAPER
	old.set_shader_parameter("grain", ImageTexture.create_from_image(im))
	old.set_shader_parameter("col", b.LAND)
	paper.material = old
	paper.show_behind_parent = true
	paper.draw.connect(func(): paper.draw_rect(Rect2(-12000, -12000, 32000, 34000), Color.WHITE))
	add_child(paper)
	var wind := ShaderMaterial.new()
	wind.shader = Shader.new()
	wind.shader.code = SHADER
	plants.material = wind
	plants.draw.connect(func(): _lay(plants, true))
	add_child(plants)


func follow(delta: float) -> void:
	clock += delta
	var at: Vector2 = -board.cam * board.zoom
	if board.page != "":      # only the paper on the other pages
		at = Vector2.ZERO
	if shown != (board.page == ""):
		shown = board.page == ""
		plants.visible = shown
		queue_redraw()
	position = at
	scale = Vector2(board.zoom, board.zoom)
	if clock >= next_look and not laying and not (board.mode in ["card", "new", "group"]):
		next_look = clock + 0.3
		var k: int = board.lab.get_instance_id()
		for n in board.lab.nodes:
			k = (k * 31 + hash(n.pos) + hash(n.kind) + n.tier / 6) & 0x7fffffffffff
		if k != key:
			var fresh: bool = key == 0 or things.is_empty()
			key = k
			_plan(fresh)
	if young > 0.0:
		young -= delta
		queue_redraw()
		plants.queue_redraw()


static func _roll(x: int, y: int, salt: int) -> float:
	var h := (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float((h ^ (h >> 16)) % 10007) / 10007.0


## A big board takes a while to go through, so it is done a little each frame.
func _plan(at_once: bool) -> void:
	laying = true
	var began := Time.get_ticks_usec()
	var near := {}     # cell -> [how close, card]
	var area := Rect2()
	for n in board.lab.nodes.duplicate():
		if not at_once and Time.get_ticks_usec() - began > 2000:
			await get_tree().process_frame
			began = Time.get_ticks_usec()
		var r := Rect2(n.pos, Lab.SIZE)
		area = r if area.size == Vector2.ZERO else area.merge(r)
		var reach := minf(210.0 + n.tier * 8.0, 330.0)
		var a := Vector2i(((r.position - Vector2(reach, reach)) / CELL).floor())
		var b := Vector2i(((r.end + Vector2(reach, reach)) / CELL).ceil())
		for x in range(a.x, b.x):
			for y in range(a.y, b.y):
				var p := Vector2(x + 0.5, y + 0.5) * CELL
				var off := (p - r.get_center()).abs() - r.size * 0.5
				var close := 1.0 - (off.max(Vector2.ZERO)).length() / reach
				if close <= 0.0:
					continue
				close += _roll(x, y, n.id) * 0.2   # so that two kinds of land run into each other
				var c := Vector2i(x, y)
				if not near.has(c) or near[c][0] < close:
					near[c] = [close, n]
	var now := {}
	var all := []
	area = area.grow(WILD if area.size != Vector2.ZERO else 0.0)
	for x in range(floori(area.position.x / CELL), ceili(area.end.x / CELL)):
		if not at_once and Time.get_ticks_usec() - began > 2000:
			await get_tree().process_frame
			began = Time.get_ticks_usec()
		for y in range(floori(area.position.y / CELL), ceili(area.end.y / CELL)):
			var c := Vector2i(x, y)
			var luck := _roll(x, y, 1)
			var pic := ""
			var col := Color("#5d5138")
			var close := 0.0
			if near.has(c):
				close = clampf(near[c][0], 0.0, 1.0)
				if luck < 0.1 + close * 0.5:
					var n: Dictionary = near[c][1]
					var skill: String = Lab.CARDS[n.kind].skill
					var some: Array = OF_KIND.get(n.kind, AROUND[skill])
					pic = some[int(_roll(x, y, 2) * some.size())]
					col = (Color("#83a866") if pic in GREEN else Color(Lab.SKILLS[skill].col)).lerp(board.INK, 0.5)
			elif luck < 0.1:
				pic = BARE[int(_roll(x, y, 2) * BARE.size())]
			if pic == "":
				continue
			var at := Vector2(x + 0.15 + _roll(x, y, 3) * 0.7, y + 0.3 + _roll(x, y, 4) * 0.7) * CELL
			var since: float = -9.0 if at_once else born[c][1] if born.has(c) and born[c][0] == pic else clock + _roll(x, y, 6) * 0.35
			now[c] = [pic, since]
			all.append([pic, at, (24.0 + _roll(x, y, 5) * 16.0) * (0.85 + close * 0.35), Color(col, 0.07 + close * 0.09), since])
	all.sort_custom(func(p, q): return p[0] < q[0])   # one picture after another draws fastest
	born = now
	things = all
	laying = false
	young = GROWS + 0.5
	queue_redraw()
	plants.queue_redraw()


## One colour and see-through, so it stays as faint as it is told to be.
func flat(rows: Array) -> ImageTexture:
	var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	im.fill(Color(1, 1, 1, 0))
	for at in dots.call(rows):
		im.set_pixelv(at, Color.WHITE)
	im.resize(64, 64, Image.INTERPOLATE_NEAREST)
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)


func _draw() -> void:
	if not shown:
		return
	for n in board.lab.nodes:
		var mid: Vector2 = n.pos + Lab.SIZE * 0.5
		draw_texture_rect(glow_tex, Rect2(mid - Vector2(290, 290), Vector2(580, 580)), false, Color(Color(Lab.SKILLS[Lab.CARDS[n.kind].skill].col).darkened(0.3), 0.05))
	_lay(self, false)


func _lay(on: Node2D, sways: bool) -> void:
	for t in things:
		if (t[0] in SWAYS) != sways:
			continue
		if not tex.has(t[0]):
			tex[t[0]] = flat(PICS[t[0]])
		var up := clampf((clock - t[4]) / GROWS, 0.0, 1.0)
		if up <= 0.0:
			continue
		var s: float = t[2] * (board.pop(up) if up < 1.0 else 1.0)
		on.draw_texture_rect(tex[t[0]], Rect2(t[1] - Vector2(s * 0.5, s), Vector2(s, s)), false, t[3])
