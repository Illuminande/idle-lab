extends RefCounted
## The panels that open over the board: mana, lore, relics, menu and welcome back.
## Each draw rebuilds `hits`, the list of tappable areas, so drawing and tapping agree.

const Lab = preload("res://scripts/lab.gd")
const ROW_H := 124.0
const BTN := 84.0
const Look = preload("res://scripts/look.gd")
const RULE := Look.WELL
const CHART_H := 600.0

var m                       # main.gd, which owns the canvas and the colours
var open := ""              # "", "power", "tech", "relics", "menu", "away"
var hits: Array = []        # {rect, act, arg}
var picked := ""            # selected tech
var away := {}              # summary for the welcome card
var sure_reset := false


func _init(main) -> void:
	m = main


func show(which: String) -> void:
	open = "" if open == which else which
	sure_reset = false


func height() -> float:
	match open:
		"power":
			return 96 + Lab.SKILLS.size() * ROW_H + 156
		"tech":
			return 80 + CHART_H + 64 + 210
		"relics":
			return 112 + Lab.RELICS.size() * 138 + 10
		"menu":
			return 832.0
		"away":
			return 286 + 40.0 * _away_lines().size()
	return 0.0


func rect() -> Rect2:
	return Rect2(12, m.top + 8, m.vs.x - 24, minf(height(), m.vs.y - m.tray - m.top - 16))


func tap(p: Vector2) -> void:
	for h in hits:
		if h.rect.has_point(p):
			m.panel_action(h.act, h.arg)
			return
	if not rect().has_point(p):
		open = ""


func _button(r: Rect2, label: String, act: String, arg = null, on := true, size := 22, col = null) -> void:
	var c: Color = col if col != null else m.GOLD
	m.draw_rect(r, c if on else Look.WELL)
	if label != "":
		m.big(Vector2(r.position.x + 12, r.get_center().y - size * 0.5), label, size, Look.INK if on else m.DIM, 1, r.size.x - 24)
	hits.append({"rect": r, "act": act, "arg": arg})


func _header(r: Rect2, title: String, right := "", right_col = null) -> void:
	m.big(r.position + Vector2(22, 20), title, 34, m.TEXT)
	if right != "":
		m.text(r.position + Vector2(22, 46), right, 22, right_col if right_col != null else m.DIM, 2, r.size.x - 44)


func draw() -> void:
	hits.clear()
	if open == "":
		return
	m.draw_rect(Rect2(0, m.top, m.vs.x, m.vs.y - m.top - m.tray), Color(Look.SHADE, 0.7))
	var r := rect()
	m.draw_style_box(m.boxes.sheet, r)
	match open:
		"power":
			_power(r)
		"tech":
			_tech(r)
		"relics":
			_relics(r)
		"menu":
			_menu(r)
		"away":
			_away(r)


func _power(r: Rect2) -> void:
	var lab = m.lab
	var spare: int = lab.power_spare()
	_header(r, "Mana", "%d spare of %d" % [spare, lab.power_total()], m.GOLD if spare > 0 else m.DIM)
	var gain := "full" if lab.using("ember") else "half"
	m.text(r.position + Vector2(22, 82), "Each building wants 1 mana. Extra mana overcharges it at %s gain." % gain, 19, m.DIM)
	var i := 0
	for k in Lab.SKILLS:
		var kind: String = Lab.SKILLS[k].kind
		var col: Color = m.KIND_COL[kind]
		var at := r.position + Vector2(22, 100 + i * ROW_H)
		m.draw_rect(Rect2(at, Vector2(r.size.x - 44, 3)), RULE)
		m.big(at + Vector2(0, 22), Lab.SKILLS[k].name, 24, col)
		var ps: float = lab.power_speed(k)
		m.big(at + Vector2(200, 22), "%d%%" % roundi(lab.speed(k) * 100), 24, m.BAD if ps < 1.0 else m.GOLD if ps > 1.0 else m.TEXT, 2, 250)
		# one square per building; mana beyond that stand taller
		var want: int = lab.count(kind)
		var have: int = lab.cells[k]
		var w := minf(30.0, 450.0 / maxi(1, maxi(want, have)))
		for j in maxi(want, have):
			var over: bool = j >= want
			var b := Rect2(at + Vector2(j * w, 62 if over else 74), Vector2(maxf(2.0, w - 4), 36 if over else 24))
			if j < have:
				m.draw_rect(b, m.GOLD if over else col)
			else:
				m.draw_rect(b, m.BAD, false, 2.0)
		for by in [-1, 1]:
			var b := Rect2(r.end.x - 22 - BTN - (0.0 if by > 0 else BTN + 12), at.y + 3 + (ROW_H - BTN) * 0.5, BTN, BTN)
			var ok: bool = lab.cells[k] > 0 if by < 0 else spare > 0 and lab.cells[k] < lab.cell_cap(k)
			_button(b, "", "power", [k, by], ok)
			var c := b.get_center()
			var bc: Color = Look.INK if ok else m.DIM
			m.draw_rect(Rect2(c - Vector2(18, 4), Vector2(36, 8)), bc)
			if by > 0:
				m.draw_rect(Rect2(c - Vector2(4, 18), Vector2(8, 36)), bc)
		i += 1
	var y := r.position.y + 100 + i * ROW_H
	var cost: float = lab.cell_cost()
	_button(Rect2(r.position.x + 22, y + 8, r.size.x - 44, 74), "Draw 1 more mana for %s" % m.fmt(cost), "cell", null, lab.credits >= cost, 26)
	m.text(Vector2(r.position.x, y + 120), "Free mana comes in %s, from any skill." % plural(lab.levels_to_power(), "level"), 20, m.DIM, 1, r.size.x)


## Levels 1 to 99 stand upright, one column per skill, filled with the stone's colours so far.
## Lore sits at the height where they open, so the gap you see is the gap to go.
func _tech(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Lore", "%d of %d" % [lab.techs.size(), Lab.TECHS.size()])
	var foot := r.position.y + 80 + CHART_H
	var w := (r.size.x - 44) / Lab.SKILLS.size()
	var step := CHART_H / Lab.MAX_LV
	var col_i := 0
	for sk in Lab.SKILLS:
		var col: Color = m.KIND_COL[Lab.SKILLS[sk].kind]
		var x := r.position.x + 22 + col_i * w
		var lv: int = lab.level(sk)
		m.draw_rect(Rect2(x, foot - CHART_H, 40, CHART_H), Look.WELL)
		for i in lv:
			m.draw_rect(Rect2(x, foot - (i + 1) * step, 40, step + 0.5), Look.film(i + 1))
		m.draw_rect(Rect2(x - 4, foot - lv * step - 3, 48, 5), m.TEXT)
		m.big(Vector2(x, foot + 14), "%d" % lv, 30, m.TEXT)
		m.text(Vector2(x + 48, foot + 40), Lab.SKILLS[sk].name, 19, col)
		for id in Lab.TECHS:
			var t: Dictionary = Lab.TECHS[id]
			if t.skill != sk:
				continue
			var y: float = foot - t.lv * step
			var have: bool = lab.techs.has(id)
			var ready: bool = lab.tech_block(id) == ""
			var c := Rect2(x + 52, y - 44, w - 62, 88)
			m.draw_rect(Rect2(x + 40, y - 2, 12, 4), m.GOLD if have or ready else m.DIM)
			if ready:
				m.draw_rect(c, m.GOLD)
			elif picked == id:
				m.draw_rect(c, Look.WELL)
			if picked == id:
				m.draw_rect(c.grow(-2), m.TEXT if not ready else Look.INK, false, 4)
			var ink: Color = Look.INK if ready else m.TEXT if have else m.DIM
			var lines: PackedStringArray = m.wrap_text(t.name, 20, c.size.x - 16)
			for j in lines.size():
				m.text(c.position + Vector2(10, 28 + j * 23), lines[j], 20, ink)
			var note: String = "learned" if have else m.fmt(t.cost) if lv >= t.lv else "level %d" % t.lv
			m.text(c.position + Vector2(10, 76), note, 18, ink if ready else m.GOLD if have else m.DIM)
			hits.append({"rect": c, "act": "pick", "arg": id})
		col_i += 1
	var y := foot + 64
	m.draw_rect(Rect2(r.position.x + 22, y, r.size.x - 44, 3), RULE)
	if picked == "":
		m.text(Vector2(r.position.x + 22, y + 46), "Tap one to read what it does.", 21, m.DIM)
		return
	var p: Dictionary = Lab.TECHS[picked]
	var why: String = lab.tech_block(picked)
	m.big(Vector2(r.position.x + 22, y + 18), p.name, 26, m.TEXT)
	m.big(Vector2(r.position.x + 22, y + 18), m.fmt(p.cost), 26, m.GOLD, 2, r.size.x - 44)
	var about: PackedStringArray = m.wrap_text(p.info, 20, r.size.x - 44)
	for i in about.size():
		m.text(Vector2(r.position.x + 22, y + 74 + i * 26), about[i], 20, m.DIM)
	_button(Rect2(r.position.x + 22, y + 122, r.size.x - 44, 70), "Learn it" if why == "" else why, "research", picked, why == "", 24)


func _relics(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Relics", "%d of %d in use" % [lab.slotted.size(), lab.slot_count()])
	var note := "Found by chance while you work. Tap one to set it on its pedestal."
	if lab.slot_count() < 2:
		note = "One pedestal. A second rises when your levels add up to %d (now %d)." % [Lab.SLOT2_LEVELS, lab.total_level()]
	m.text(r.position + Vector2(22, 82), note, 18, m.DIM)
	var i := 0
	for id in Lab.RELICS:
		var d: Dictionary = Lab.RELICS[id]
		var c := Rect2(r.position.x + 22, r.position.y + 100 + i * 138, r.size.x - 44, 130)
		var have: bool = lab.relics.has(id)
		var use: bool = lab.using(id)
		if use:
			m.draw_rect(c, m.GOLD)
		else:
			m.draw_rect(Rect2(c.position, Vector2(c.size.x, 3)), RULE)
		var ink: Color = Look.INK if use else m.TEXT if have else m.DIM
		m.icon(id if have else "unknown", c.position + Vector2(14, 33), 8, ink if have else Look.WELL)
		m.big(c.position + Vector2(96, 18), d.name if have else "Undiscovered", 22, ink, 0, c.size.x - 210)
		if have:
			m.text(c.position + Vector2(96, 36), "in use" if use else "use", 18, ink if use else m.GOLD, 2, c.size.x - 110)
		var body: String = d.info if have else "May be found by %s: 1 in %s each time." % [Lab.SKILLS[d.skill].name, m.fmt(d.one_in)]
		var lines: PackedStringArray = m.wrap_text(body, 19, c.size.x - 112)
		for j in lines.size():
			m.text(c.position + Vector2(96, 66 + j * 25), lines[j], 19, ink if use else m.DIM)
		hits.append({"rect": c, "act": "relic", "arg": id})
		i += 1


func _menu(r: Rect2) -> void:
	_header(r, "Menu", "%s in the lab · v%s" % [m.dur(m.lab.played), m.version()])
	var y := r.position.y + 78
	for l in ["Drag from a glowing point to another building to draw a ley line.",
			"Tap a line to cut it, or pull its end off a building.",
			"Two lines of equal length run in harmony, and that pays more.",
			"Move a building to see how long its lines are. Pinch to zoom.",
			"Tap a building to read about it. Drop it below to tear it down.",
			"Work goes on while you're away, up to 24 hours. Saved by itself."]:
		m.text(Vector2(r.position.x + 22, y + 12), l, 20, m.DIM)
		y += 32
	y += 14
	m.draw_rect(Rect2(r.position.x + 22, y, r.size.x - 44, 3), RULE)
	m.big(Vector2(r.position.x + 22, y + 20), "Test run", 26, m.TEXT)
	var w := (r.size.x - 44 - 36) / 4.0
	if not m.testing:
		var lines: PackedStringArray = m.wrap_text("Speed through the year on a copy of your lab. The real one is set aside and keeps earning. Nothing from the copy is kept.", 20, r.size.x - 44)
		for i in lines.size():
			m.text(Vector2(r.position.x + 22, y + 74 + i * 28), lines[i], 20, m.DIM)
		_button(Rect2(r.position.x + 22, y + 170, r.size.x - 44, 74), "Start a test run", "test_on", null, true, 24)
	else:
		m.text(Vector2(r.position.x + 22, y + 74), "This is a copy. The real lab is safe.", 20, m.GOLD)
		var i := 0
		for s in [1, 100, 1000, 10000]:
			_button(Rect2(r.position.x + 22 + i * (w + 12), y + 92, w, 70), "%dx" % s, "speed", s, m.speed_up != s, 22)
			i += 1
		i = 0
		for j in [["+1 hour", 3600.0], ["+1 day", 86400.0], ["+1 week", 604800.0], ["+30 days", 2592000.0]]:
			_button(Rect2(r.position.x + 22 + i * (w + 12), y + 174, w, 70), j[0], "jump", j[1], true, 21)
			i += 1
		_button(Rect2(r.position.x + 22, y + 256, r.size.x - 44, 74), "Back to my real lab", "test_off", null, true, 24)
	var label := "Tap again to erase it all" if sure_reset else "Erase my lab and start over"
	_button(Rect2(r.position.x + 22, r.end.y - 92, r.size.x - 44, 70), label, "reset", null, not m.testing, 22, m.BAD)


func _away_lines() -> Array:
	var out := []
	if away.is_empty():
		return out
	for k in away.levels:
		out.append(["%s went from %d to %d" % [Lab.SKILLS[k].name, away.levels[k][0], away.levels[k][1]], m.KIND_COL[Lab.SKILLS[k].kind]])
	if away.power > 0:
		out.append(["%s more to place" % plural(away.power, "mana", "mana"), m.TEXT])
	for id in away.relics:
		out.append(["Relic found: %s" % Lab.RELICS[id].name, m.GOLD])
	if away.away > away.counted + 60:
		out.append(["Only the first 24 hours count.", m.DIM])
	return out


func _away(r: Rect2) -> void:
	_header(r, "While you were out")
	m.text(r.position + Vector2(22, 84), "%s of work." % m.dur(away.counted), 21, m.DIM)
	m.big(r.position + Vector2(22, 102), "+" + m.fmt(away.credits), 56, m.GOLD)
	var y := 196.0
	for l in _away_lines():
		m.text(r.position + Vector2(22, y), l[0], 23, l[1])
		y += 40
	_button(Rect2(r.position.x + 22, r.end.y - 92, r.size.x - 44, 70), "Carry on", "close", null, true, 24)


static func plural(n: int, word: String, many := "") -> String:
	return "%d %s" % [n, word if n == 1 else many if many != "" else word + "s"]
