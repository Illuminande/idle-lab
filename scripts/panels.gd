extends RefCounted
## The panels that open over the board: power, tech, relics, menu and welcome back.
## Each draw rebuilds `hits`, the list of tappable areas, so drawing and tapping agree.

const Lab = preload("res://scripts/lab.gd")
const ROW_H := 124.0
const BTN := 84.0
const RULE := Color("#1d2531")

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
			return 96 + Lab.SKILLS.size() * ROW_H + 150
		"tech":
			return 820.0
		"relics":
			return 112 + Lab.RELICS.size() * 138 + 10
		"menu":
			return 800.0
		"away":
			return 270 + 40.0 * _away_lines().size()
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
	m.draw_style_box(m.boxes.btn if on else m.boxes.btn_off, r)
	var c: Color = col if col != null else m.GOLD
	m.text(Vector2(r.position.x, r.get_center().y + size * 0.36), label, size, c if on else Color(m.DIM, 0.7), 1, r.size.x)
	hits.append({"rect": r, "act": act, "arg": arg})


func _header(r: Rect2, title: String, right := "", right_col = null) -> void:
	m.text(r.position + Vector2(22, 42), title, 28, m.TEXT)
	if right != "":
		m.text(r.position + Vector2(22, 42), right, 22, right_col if right_col != null else m.DIM, 2, r.size.x - 44)


func draw() -> void:
	hits.clear()
	if open == "":
		return
	m.draw_rect(Rect2(0, m.top, m.vs.x, m.vs.y - m.top - m.tray), Color(0, 0, 0, 0.6))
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
	_header(r, "Share out power", "%d spare of %d" % [spare, lab.power_total()], m.GOLD if spare > 0 else m.DIM)
	var gain := "full" if lab.using("ember") else "half"
	m.text(r.position + Vector2(22, 74), "1 cell per machine is full speed. More overclocks it at %s gain." % gain, 18, m.DIM)
	var i := 0
	for k in Lab.SKILLS:
		var kind: String = Lab.SKILLS[k].kind
		var col: Color = m.KIND_COL[kind]
		var at := r.position + Vector2(22, 96 + i * ROW_H)
		m.draw_line(at, at + Vector2(r.size.x - 44, 0), RULE, 2)
		m.icon(kind, at + Vector2(0, 18), 4, col)
		var lv: int = lab.level(k)
		m.text(at + Vector2(46, 36), "%s  Lv %d" % [Lab.SKILLS[k].name, lv], 25, m.TEXT)
		m.text(at + Vector2(46, 64), "%s · %s" % [plural(lab.cells[k], "cell"), plural(lab.count(kind), "machine")], 19, m.DIM)
		var need := "max level"
		if lv < Lab.MAX_LV:
			need = "%s / %s xp" % [m.fmt(lab.xp[k] - Lab.xp_for(lv)), m.fmt(Lab.xp_for(lv + 1) - Lab.xp_for(lv))]
		m.bar(Rect2(at + Vector2(46, 76), Vector2(330, 6)), lab.level_progress(k), col)
		m.text(at + Vector2(46, 108), need, 18, m.DIM)
		var ps: float = lab.power_speed(k)
		m.text(at + Vector2(330, 40), "%d%%" % roundi(lab.speed(k) * 100), 28, m.BAD if ps < 1.0 else m.GOLD if ps > 1.0 else m.TEXT, 2, 130)
		for by in [-1, 1]:
			var b := Rect2(r.end.x - 14 - BTN - (0.0 if by > 0 else BTN + 12), at.y + (ROW_H - BTN) * 0.5, BTN, BTN)
			var ok: bool = lab.cells[k] > 0 if by < 0 else spare > 0 and lab.cells[k] < lab.cell_cap(k)
			_button(b, "", "power", [k, by], ok)
			var c := b.get_center()
			var bc: Color = m.GOLD if ok else Color(m.DIM, 0.35)
			m.draw_line(c - Vector2(16, 0), c + Vector2(16, 0), bc, 5)
			if by > 0:
				m.draw_line(c - Vector2(0, 16), c + Vector2(0, 16), bc, 5)
		i += 1
	var y := r.position.y + 96 + i * ROW_H
	m.draw_line(Vector2(r.position.x + 22, y), Vector2(r.end.x - 22, y), RULE, 2)
	var cost: float = lab.cell_cost()
	_button(Rect2(r.position.x + 22, y + 16, r.size.x - 44, 74), "Buy a power cell · %s credits" % m.fmt(cost), "cell", null, lab.credits >= cost, 24)
	m.text(Vector2(r.position.x, y + 124), "Next free cell in %s, any skill" % plural(lab.levels_to_power(), "level"), 20, m.DIM, 1, r.size.x)


func _tech(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Tech tree", "%d / %d" % [lab.techs.size(), Lab.TECHS.size()])
	var w := (r.size.x - 44 - 24) / 3.0
	var h := 150.0
	var col_i := 0
	for sk in Lab.SKILLS:
		var row := 0
		var col: Color = m.KIND_COL[Lab.SKILLS[sk].kind]
		var x := r.position.x + 22 + col_i * (w + 12)
		for id in Lab.TECHS:
			var t: Dictionary = Lab.TECHS[id]
			if t.skill != sk:
				continue
			var c := Rect2(x, r.position.y + 70 + row * (h + 22), w, h)
			var have: bool = lab.techs.has(id)
			var ready: bool = lab.tech_block(id) == ""
			if row > 0:
				m.draw_line(Vector2(c.get_center().x, c.position.y - 22), Vector2(c.get_center().x, c.position.y), Color(col, 0.9 if lab.techs.has(t.needs) else 0.25), 4)
			m.draw_style_box(m.boxes.badge if have or ready else m.boxes.btn, c)
			if picked == id:
				m.draw_rect(c.grow(-2), m.TEXT, false, 3)
			var alpha := 1.0 if have or ready else 0.55
			m.icon(Lab.SKILLS[sk].kind, c.position + Vector2(w * 0.5 - 16, 14), 4, Color(col, alpha))
			m.text(Vector2(c.position.x, c.position.y + 76), t.name, 21, Color(m.TEXT, alpha), 1, w)
			var line: String = "%s cr" % m.fmt(t.cost)
			if have:
				line = "done"
			elif lab.level(sk) < t.lv:
				line = "%s Lv %d" % [Lab.SKILLS[sk].name, t.lv]
			m.text(Vector2(c.position.x, c.position.y + 108), line, 18, m.GOLD if have or ready else m.DIM, 1, w)
			if ready:
				m.text(Vector2(c.position.x, c.position.y + 134), "ready", 17, m.GOLD, 1, w)
			hits.append({"rect": c, "act": "pick", "arg": id})
			row += 1
		col_i += 1
	var y := r.position.y + 70 + 3 * (h + 22) + 8
	if picked == "":
		m.text(Vector2(r.position.x, y + 60), "Tap a tech to see what it does.", 22, m.DIM, 1, r.size.x)
		return
	var p: Dictionary = Lab.TECHS[picked]
	var why: String = lab.tech_block(picked)
	m.text(Vector2(r.position.x + 22, y + 30), p.name, 26, m.TEXT)
	m.text(Vector2(r.position.x + 22, y + 30), "%s credits" % m.fmt(p.cost), 22, m.GOLD, 2, r.size.x - 44)
	var lines: PackedStringArray = m.wrap_text(p.info, 21, r.size.x - 44)
	for i in lines.size():
		m.text(Vector2(r.position.x + 22, y + 64 + i * 28), lines[i], 21, m.DIM)
	_button(Rect2(r.position.x + 22, y + 128, r.size.x - 44, 74), "Research" if why == "" else why, "research", picked, why == "", 24)


func _relics(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Relics", "%d / %d slots used" % [lab.slotted.size(), lab.slot_count()])
	var note := "Rare finds while your machines work. Tap one to slot it."
	if lab.slot_count() < 2:
		note = "Rare finds. A second slot opens at total level %d (now %d)." % [Lab.SLOT2_LEVELS, lab.total_level()]
	m.text(r.position + Vector2(22, 76), note, 18, m.DIM)
	var i := 0
	for id in Lab.RELICS:
		var d: Dictionary = Lab.RELICS[id]
		var c := Rect2(r.position.x + 22, r.position.y + 100 + i * 138, r.size.x - 44, 126)
		var have: bool = lab.relics.has(id)
		var use: bool = lab.using(id)
		m.draw_style_box(m.boxes.badge if use else m.boxes.btn if have else m.boxes.btn_off, c)
		m.icon(id if have else "unknown", c.position + Vector2(18, 38), 6, m.GOLD if have else Color(m.DIM, 0.4))
		m.text(c.position + Vector2(84, 38), d.name if have else "Not found yet", 25, m.TEXT if have else m.DIM)
		if have:
			m.text(c.position + Vector2(84, 38), "slotted" if use else "tap to slot", 18, m.GOLD if use else m.DIM, 2, c.size.x - 104)
		var body: String = d.info if have else "Turns up while %s works. Chance: 1 in %s per item." % [Lab.SKILLS[d.skill].name, m.fmt(d.one_in)]
		var lines: PackedStringArray = m.wrap_text(body, 19, c.size.x - 104)
		for j in lines.size():
			m.text(c.position + Vector2(84, 70 + j * 26), lines[j], 19, m.DIM)
		hits.append({"rect": c, "act": "relic", "arg": id})
		i += 1


func _menu(r: Rect2) -> void:
	_header(r, "Menu", "v" + m.version())
	var y := r.position.y + 72
	for l in ["Drag from a glowing port to wire machines. Tap a wire to cut it.",
			"Pinch to zoom, drag empty space to pan.",
			"Tap a machine for info. Drop it on the bottom bar to scrap it.",
			"The lab keeps working while the game is closed, up to 24 hours.",
			"It saves by itself. Time in the lab: %s." % m.dur(m.lab.played)]:
		m.text(Vector2(r.position.x + 22, y + 12), l, 20, m.DIM)
		y += 32
	y += 14
	m.draw_line(Vector2(r.position.x + 22, y), Vector2(r.end.x - 22, y), RULE, 2)
	m.text(Vector2(r.position.x + 22, y + 40), "Test mode", 26, m.TEXT)
	var w := (r.size.x - 44 - 36) / 4.0
	if not m.testing:
		var lines: PackedStringArray = m.wrap_text("Try the year at high speed on a copy of your lab. Your real save is set aside and keeps earning. Nothing from the test is kept.", 20, r.size.x - 44)
		for i in lines.size():
			m.text(Vector2(r.position.x + 22, y + 74 + i * 28), lines[i], 20, m.DIM)
		_button(Rect2(r.position.x + 22, y + 170, r.size.x - 44, 74), "Start a test run", "test_on", null, true, 24)
	else:
		m.text(Vector2(r.position.x + 22, y + 74), "Running on a copy. Your real lab is safe.", 20, m.GOLD)
		var i := 0
		for s in [1, 100, 1000, 10000]:
			_button(Rect2(r.position.x + 22 + i * (w + 12), y + 92, w, 70), "%dx" % s, "speed", s, m.speed_up != s, 22)
			i += 1
		i = 0
		for j in [["+1 hour", 3600.0], ["+1 day", 86400.0], ["+1 week", 604800.0], ["+30 days", 2592000.0]]:
			_button(Rect2(r.position.x + 22 + i * (w + 12), y + 174, w, 70), j[0], "jump", j[1], true, 21)
			i += 1
		_button(Rect2(r.position.x + 22, y + 256, r.size.x - 44, 74), "End test, back to my real lab", "test_off", null, true, 24)
	var label := "Tap again to erase everything" if sure_reset else "Erase my lab and start over"
	_button(Rect2(r.position.x + 22, r.end.y - 92, r.size.x - 44, 70), label, "reset", null, not m.testing, 22, m.BAD)


func _away_lines() -> Array:
	var out := []
	if away.is_empty():
		return out
	for k in away.levels:
		out.append(["%s level %d → %d" % [Lab.SKILLS[k].name, away.levels[k][0], away.levels[k][1]], m.KIND_COL[Lab.SKILLS[k].kind]])
	if away.power > 0:
		out.append(["+%s" % plural(away.power, "power cell"), m.TEXT])
	for id in away.relics:
		out.append(["Relic found: %s!" % Lab.RELICS[id].name, m.GOLD])
	if away.away > away.counted + 60:
		out.append(["Only the first 24 hours count.", m.DIM])
	return out


func _away(r: Rect2) -> void:
	_header(r, "Welcome back")
	m.text(r.position + Vector2(22, 78), "The lab ran for %s without you." % m.dur(away.counted), 21, m.DIM)
	m.text(r.position + Vector2(22, 134), "+%s credits" % m.fmt(away.credits), 38, m.GOLD)
	var y := 182.0
	for l in _away_lines():
		m.text(r.position + Vector2(22, y), l[0], 23, l[1])
		y += 40
	_button(Rect2(r.position.x + 22, r.end.y - 92, r.size.x - 44, 70), "Back to work", "close", null, true, 24)


static func plural(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]
