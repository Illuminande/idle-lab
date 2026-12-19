extends RefCounted
## The panels over the board: build, plan, orders, relics, skills, one building,
## menu, news and welcome back. Each draw rebuilds `hits`, the list of tappable areas, so
## drawing and tapping agree. Nothing scrolls: long lists are split into tabs.

const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const Look = preload("res://scripts/look.gd")
const RULE := Look.WELL
const PAD := 22.0
const RATES := [1, 2, 3, 5, 8, 12, 20, 30, 50, 80, 120, 200, 300, 500, 800, 1200, 2000, 5000, 12000, 30000]
const SHOPS := [["uplink", "Sell"], ["library", "Study"], ["tavern", "Feed"]]

var m                       # main.gd, which owns the canvas and the colours
var open := ""              # "", build, plan, orders, relics, skills, node, menu, news, away
var hits: Array = []        # {rect, act, arg}
var tab := "mining"         # skill shown in build
var relic := ""             # selected relic
var node_id := -1           # building shown
var plan_item := ""
var plan_rate := 5          # index into RATES
var plan_shop := "uplink"
var coffer := "coffer1"
var prize := {}             # what the last coffer held
var prize_t := 0.0
var away := {}              # summary for the welcome card
var after := ""             # panel to show once this one is closed
var sure_reset := false
var sure_remove := -1        # building whose Remove was tapped once


func _init(main) -> void:
	m = main


func show(which: String) -> void:
	open = "" if open == which else which
	sure_reset = false
	sure_remove = -1
	prize = {}


## Closes what is open and moves on to whatever is waiting behind it.
func close() -> void:
	open = after if after != open else ""
	after = ""


func height() -> float:
	match open:
		"build":
			return 186 + maxi(2, _build_rows().size()) * 136
		"plan":
			return minf(1130, 440 + m.lab.plan(plan_item, plan_per_min()).size() * 58) if plan_item != "" else 150 + ceilf(_plan_goods().size() / 7.0) * 124
		"orders":
			return 80 + 3 * 148 + 470
		"relics":
			return 90 + 6 * 128 + 190
		"skills":
			return 80 + m.lab.shown_skills().size() * 116 + 60
		"node":
			return _node_height()
		"menu":
			return 932
		"news":
			return 690
		"away":
			return 290 + 40.0 * _away_lines().size()
	return 0.0


func _node_height() -> float:
	var n = m.lab.node_by_id(node_id)
	if n == null:
		return 0.0
	var rs := Lab.recipes_of(n.kind).size()
	var h := 138.0 + (ceilf(rs / 3.0) * 86 + 8 if rs > 1 else 76.0)
	match Lab.KINDS[n.kind].mode:
		"craft":
			h += 50.0 * (Data.RECIPES[n.recipe].in.size() + 1) + 34
		"home":
			pass
		_:
			h += 30 + 50.0 * clampi(m.lab.got_in.get(n.id, {}).size(), 0, 4)
	return h + (74 + 44.0 * Lab.wants(n).size()) + (200 if not Lab.KINDS[n.kind].has("free") else 100)


func rect() -> Rect2:
	return Rect2(12, m.top + 8, m.vs.x - 24, minf(height(), m.vs.y - m.tray - m.top - 16 - m.guide_space()))


func tap(p: Vector2) -> void:
	for i in range(hits.size() - 1, -1, -1):
		if hits[i].rect.has_point(p):
			m.panel_action(hits[i].act, hits[i].arg)
			return
	if not rect().has_point(p):
		close()


func _hit(r: Rect2, act: String, arg = null) -> void:
	hits.append({"rect": r, "act": act, "arg": arg})


func _button(r: Rect2, label: String, act: String, arg = null, on := true, size := 22, col = null) -> void:
	var c: Color = col if col != null else m.GOLD
	m.draw_rect(r, c if on else Look.WELL)
	if label != "":
		m.big(Vector2(r.position.x + 10, r.get_center().y - size * 0.5), label, size, Look.INK if on else m.DIM, 1, r.size.x - 20)
	_hit(r, act, arg)


func _header(r: Rect2, title: String, right := "", right_col = null) -> void:
	m.big(r.position + Vector2(PAD, 20), title, 32, m.TEXT, 0, r.size.x * 0.62)
	if right != "":
		m.text(r.position + Vector2(PAD, 44), right, 21, right_col if right_col != null else m.DIM, 2, r.size.x - PAD * 2)


func _para(at: Vector2, t: String, size: int, col: Color, width: float) -> float:
	var lines: PackedStringArray = m.wrap_text(t, size, width)
	for i in lines.size():
		m.text(at + Vector2(0, i * size * 1.35), lines[i], size, col)
	return lines.size() * size * 1.35


## A good's icon on a dark round, in its own colour.
func _good(c: Vector2, key: String, r := 24.0, lit := true) -> void:
	m.draw_circle(c, r, Look.INK)
	var s := roundf(r / 6.0)
	m.icon(good_icon(key), c - Vector2(4, 4) * s, s, good_col(key) if lit else Look.WELL)


static func good_icon(key: String) -> String:
	var base: String = Lab.split_key(key)[0]
	return "coffer" if Data.COFFERS.has(base) else Data.ITEMS[base][4]


static func good_col(key: String) -> Color:
	var base: String = Lab.split_key(key)[0]
	return Color(Data.COFFERS[base].col if Data.COFFERS.has(base) else Data.ITEMS[base][3])


func draw() -> void:
	hits.clear()
	if open == "":
		return
	m.draw_rect(Rect2(0, m.top, m.vs.x, m.vs.y - m.top - m.tray), Color(Look.SHADE, 0.7))
	var r := rect()
	m.draw_style_box(m.boxes.sheet, r)
	match open:
		"build":
			_build(r)
		"plan":
			_plan(r)
		"orders":
			_orders(r)
		"relics":
			_relics(r)
		"skills":
			_skills(r)
		"node":
			_node(r)
		"menu":
			_menu(r)
		"news":
			_news(r)
		"away":
			_away(r)


## One square for each open skill and the next to come. Returns the y below them.
func _tabs(r: Rect2) -> float:
	var w := (r.size.x - PAD * 2 + 8) / Lab.SKILLS.size()
	var i := 0
	for k in m.lab.shown_skills():
		var b := Rect2(r.position.x + PAD + i * w, r.position.y + 76, w - 8, 70)
		var on: bool = m.lab.skill_open(k)
		var col := Color(Lab.SKILLS[k].col)
		m.draw_rect(b, col if tab == k else Look.WELL)
		m.icon(Lab.SKILLS[k].icon if on else "lock", b.get_center() - Vector2(16, 16), 4, Look.INK if tab == k else col if on else Look.SLAB.lightened(0.16))
		_hit(b, "tab", k)
		i += 1
	return r.position.y + 162


# ---------------- build ----------------

## What can be built in this skill, and the one after that.
func _build_rows() -> Array:
	var out := []
	for k in Lab.KINDS:
		if Lab.KINDS[k].skill == tab:
			out.append(k)
	out.sort_custom(func(a, b): return Lab.KINDS[a].lv < Lab.KINDS[b].lv)
	var n := out.filter(m.lab.kind_open).size()
	return out.slice(0, n + 1)


func _build(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Build: " + Lab.SKILLS[tab].name, "%s gold" % m.fmt(lab.credits), m.GOLD)
	var y := _tabs(r)
	var col := Color(Lab.SKILLS[tab].col)
	if not lab.skill_open(tab):
		m.big(Vector2(r.position.x + PAD, y + 40), "Not open yet", 28, m.TEXT)
		_para(Vector2(r.position.x + PAD, y + 110), "%s opens when your levels add up to %d. They add up to %d now." % [Lab.SKILLS[tab].name, Lab.SKILLS[tab].opens, lab.total_level()], 22, m.DIM, r.size.x - PAD * 2)
		return
	var rows := _build_rows()
	var h := minf(136, (r.end.y - y - 10) / rows.size())
	for k in rows:
		var kd: Dictionary = Lab.KINDS[k]
		var c := Rect2(r.position.x + PAD, y, r.size.x - PAD * 2, h)
		var ready: bool = lab.kind_open(k)
		var price: float = lab.cost(k)
		var ok: bool = ready and lab.credits >= price
		m.draw_rect(Rect2(c.position, Vector2(c.size.x, 3)), RULE)
		m.draw_circle(c.position + Vector2(40, h * 0.5), 32, col if ok else Look.WELL)
		m.icon(k if ready else "lock", c.position + Vector2(24, h * 0.5 - 16), 4, Look.INK if ok else m.DIM)
		m.big(c.position + Vector2(90, 18), kd.name, 24, m.TEXT if ready else m.DIM, 0, 330)
		if ready:
			m.big(c.position + Vector2(0, 18), m.fmt(price) if price > 0 else "free", 26, m.GOLD if ok else m.DIM, 2, c.size.x)
			_para(c.position + Vector2(90, 66), kd.info, 18, m.DIM, c.size.x - 96)
			_hit(c, "buy", k)
		else:
			m.text(c.position + Vector2(90, 66), "Opens at %s level %d." % [Lab.SKILLS[tab].name, kd.lv], 19, m.DIM)
		y += h


# ---------------- one building ----------------

func _node(r: Rect2) -> void:
	var lab = m.lab
	var n = lab.node_by_id(node_id)
	if n == null:
		open = ""
		return
	var kd: Dictionary = Lab.KINDS[n.kind]
	var x := r.position.x + PAD
	var w := r.size.x - PAD * 2
	_header(r, lab.title(n), "%s%s" % [Lab.SKILLS[kd.skill].name, " · ×%d" % Lab.power(n.kind, n.tier) if n.tier > 1 else ""], Color(Lab.SKILLS[kd.skill].col))
	var share: float = lab.run.get(n.id, 0.0) / maxf(1e-9, lab.full.get(n.id, 1.0))
	var why: String = lab.why.get(n.id, "")
	m.draw_rect(Rect2(x, r.position.y + 70, w, 10), Look.WELL)
	m.draw_rect(Rect2(x, r.position.y + 70, w * clampf(share, 0, 1), 10), Color(Lab.SKILLS[kd.skill].col))
	m.text(Vector2(x, r.position.y + 110), "Working at %d%%%s" % [roundi(share * 100), "." if why == "" else ", " + why.replace("low:", "short of") + "."], 21, m.TEXT if why == "" else m.GOLD)
	var y := r.position.y + 138
	var rs := Lab.recipes_of(n.kind)
	if rs.size() > 1:
		var cw := (w - 20) / 3.0
		for i in rs.size():
			var id: String = rs[i]
			@warning_ignore("integer_division")
			var c := Rect2(x + (i % 3) * (cw + 10), y + (i / 3) * 86, cw, 76)
			var ok: bool = lab.recipe_open(id)
			var now: bool = n.recipe == id
			m.draw_rect(c, m.GOLD if now else Look.WELL)
			_good(c.position + Vector2(34, 38), Data.RECIPES[id].out if n.kind != "cottage" else Lab.HOMES[id].in.keys()[-1], 24, ok)
			m.text(c.position + Vector2(66, 46), Lab.recipe_name(id) if ok else "level %d" % Lab.job(id).lv, 19, Look.INK if now else m.TEXT if ok else m.DIM, 0, cw - 70)
			_hit(c, "recipe", id)
		@warning_ignore("integer_division")
		y += ((rs.size() + 2) / 3) * 86 + 8
	else:
		y += _para(Vector2(x, y + 20), kd.info, 20, m.DIM, w) + 16
	# what goes in and out, a minute
	var lines := []
	var got: Dictionary = lab.got_in.get(n.id, {})
	if kd.mode == "craft":
		var rc: Dictionary = Data.RECIPES[n.recipe]
		for i in rc.in:
			lines.append([i, "%s of %s wanted" % [m.per(got.get(i, 0.0)), m.per(lab.full.get(n.id, 0.0) * rc.in[i])], "in"])
		lines.append([rc.out, m.per(lab.run.get(n.id, 0.0) * lab.make_yield(n)), "out"])
	elif kd.mode != "home":
		var keys := got.keys()
		keys.sort_custom(func(a, b): return got[a] > got[b])
		for key in keys.slice(0, 4):
			var note: String = m.per(got[key])
			match kd.mode:
				"market":
					note += ", %s gold each" % m.fmt(lab.pay_each(n, key), true)
				"study":
					note += " studied"
			lines.append([key, note, "in"])
		if kd.mode == "market":
			m.text(Vector2(x, y + 20), "Carries %s of weight a second." % m.fmt(lab.full.get(n.id, 0.0), true), 19, m.DIM)
			y += 30
		if n.kind == "library":
			m.text(Vector2(x, y + 20), "Every skill learns %d%% faster for it." % roundi(lab.learn_bonus * 100), 19, m.DIM)
			y += 30
		if n.kind == "tavern":
			m.text(Vector2(x, y + 20), "Cheer speeds up the works by %d%%." % roundi(lab.cheer_bonus * 100), 19, m.DIM)
			y += 30
	for l in lines:
		_good(Vector2(x + 22, y + 24), l[0], 20)
		m.text(Vector2(x + 54, y + 31), "%s %s" % ["Takes" if l[2] == "in" else "Makes", Lab.key_name(l[0]).to_lower()], 20, m.TEXT)
		m.text(Vector2(x, y + 31), l[1], 20, m.GOLD if l[2] == "out" else m.DIM, 2, w)
		y += 50
	if kd.mode == "craft" and n.kind != "lodge":
		var fans := []
		for k in Lab.KINDS:
			if lab.kind_open(k) and (Data.RECIPES[n.recipe].out in Data.WANTS.get(k, []) or k == "cottage" and Lab.HOMES.keys().any(func(q): return lab.recipe_open(q) and Lab.HOMES[q].in.has(Data.RECIPES[n.recipe].out))):
				fans.append(Lab.KINDS[k].name)
		m.text(Vector2(x, y + 20), "Good next to: %s." % ", ".join(fans) if not fans.is_empty() else "Nobody you know wants these next door.", 18, m.GOLD if not fans.is_empty() else m.DIM, 0, w)
		y += 34
	_wants(n, x, y + 12, w)
	var foot := r.end.y - 158
	var back := "full price, %s gold, back" % m.fmt(lab.refund(n)) if n.made <= 0.0 and n.tier == 1 else "%s gold back" % m.fmt(lab.refund(n))
	var sure: bool = sure_remove == n.id
	_button(Rect2(x, r.end.y - 76, w, 58), "Tap again to remove it" if sure else "Remove this building: " + back, "remove", n.id, sure, 20, m.BAD)
	if kd.has("free"):
		return
	var price: float = lab.grow_cost(n.kind, n.tier)
	var joined: Array = lab.line_of(n)
	var all: float = lab.line_cost(n)
	var word := "One more party" if n.kind == "lodge" else "Double it"
	m.text(Vector2(x, foot - 18), "A whole line doubled keeps pace with itself." if joined.size() > 1 else "Join it to others to grow a whole line at once.", 19, m.DIM)
	_button(Rect2(x, foot, w * 0.42, 70), "%s: %s" % [word, m.fmt(price)] if lab.can_grow(n) else "As big as it gets", "grow", n.id, lab.can_grow(n) and lab.credits >= price, 22)
	if joined.size() > 1:
		_button(Rect2(x + w * 0.42 + 10, foot, w * 0.58 - 10, 70), "Double all %d joined: %s" % [joined.size(), m.fmt(all)], "grow_line", n.id, lab.credits >= all, 22, Color("#79c7ba"))


## What it would like, who brings it, and what that is worth.
func _wants(n: Dictionary, x: float, y: float, w: float) -> void:
	var lab = m.lab
	var all: Dictionary = Lab.wants(n)
	if all.is_empty():
		return
	var home: bool = n.kind == "cottage"
	m.draw_rect(Rect2(x, y, w, 3), RULE)
	m.big(Vector2(x, y + 16), ("The more of these, the better they pay" if home else "Thriving" if lab.thriving(n) else "Would like, from next door"), 21, m.GOLD if lab.thriving(n) else m.TEXT)
	m.big(Vector2(x, y + 16), "x%s" % m.mult(lab.bonus(n)), 24, m.GOLD, 2, w)
	y += 50
	for item in all:
		var have: float = lab.met.get(n.id, {}).get(item, 0.0)
		_good(Vector2(x + 22, y + 24), item, 20, have > 0.0)
		m.text(Vector2(x + 54, y + 31), Lab.key_name(item), 20, m.TEXT if have > 0.0 else m.DIM)
		var from := ""
		for l in lab.lanes:
			if l.b == n.id and l.item == item and l.rate > 0.0:
				from = lab.title(lab.node_by_id(l.a))
		var say := ""
		if have >= 0.95:
			say = "from %s" % from if from != "" else "by line"
		elif have > 0.0:
			say = "only %d%% of what it needs" % roundi(have * 100)
		else:
			var r: String = lab.recipe_for(item)
			say = "set %s next to it" % Lab.a_name(Data.RECIPES[r].kind) if lab.recipe_open(r) else "nobody makes these yet"
		m.text(Vector2(x, y + 31), say, 20, m.GOLD if have >= 0.95 else m.DIM, 2, w)
		y += 44


# ---------------- the planner ----------------

func _plan_goods() -> Array:
	return (Data.ITEMS.keys() + Data.COFFERS.keys()).filter(func(i): return m.lab.recipe_open(m.lab.recipe_for(i)))


func _plan(r: Rect2) -> void:
	var lab = m.lab
	var x := r.position.x + PAD
	var w := r.size.x - PAD * 2
	if plan_item == "":
		_header(r, "Plan a good")
		m.text(Vector2(x, r.position.y + 84), "Pick what to make. The plan works out every building it takes.", 19, m.DIM)
		var all := _plan_goods()
		var cw := w / 7.0
		var rh := (r.size.y - 110) / ceilf(all.size() / 7.0)
		for i in all.size():
			@warning_ignore("integer_division")
			var c := Vector2(x + (i % 7 + 0.5) * cw, r.position.y + 104 + (i / 7 + 0.4) * rh)
			var ok: bool = lab.recipe_open(lab.recipe_for(all[i]))
			_good(c, all[i], 34, ok)
			var nm: String = Data.COFFERS[all[i]].name if Data.COFFERS.has(all[i]) else Data.ITEMS[all[i]][0]
			m.text(c + Vector2(-cw * 0.5 + 2, 54), nm.replace(" Coffer", ""), 15, m.TEXT if ok else m.DIM, 1, cw - 4)
			_hit(Rect2(c - Vector2(cw, rh) * 0.5, Vector2(cw, rh)), "plan_item", all[i])
		return
	var trip := Data.COFFERS.has(plan_item)
	var shop: String = "uplink" if trip or not lab.kind_open(plan_shop) else plan_shop
	if shop == "tavern" and not Data.CHEER.has(plan_item):
		shop = "uplink"
	var rate := plan_per_min()
	var rows: Array = lab.plan(plan_item, rate)
	m.draw_circle(r.position + Vector2(54, 50), 34, Look.INK)
	_good(r.position + Vector2(54, 50), plan_item, 32)
	m.big(r.position + Vector2(104, 34), Data.COFFERS[plan_item].name if trip else Data.ITEMS[plan_item][0], 30, m.TEXT, 0, 330)
	_button(Rect2(r.end.x - PAD - 170, r.position.y + 22, 170, 58), "Other good", "plan_item", "", true, 20, Color("#79c7ba"))
	var y := r.position.y + 104
	_button(Rect2(x, y, 84, 70), "-", "plan_rate", -1, plan_rate > 0, 34)
	_button(Rect2(x + w - 84, y, 84, 70), "+", "plan_rate", 1, plan_rate < RATES.size() - 1, 34)
	m.big(Vector2(x + 94, y + 20), "%d %s" % [RATES[plan_rate], "a day" if trip else "a minute"], 32, m.TEXT, 1, w - 188)
	y += 88
	if not trip:
		var sw := (w - 20) / 3.0
		for i in SHOPS.size():
			var s: Array = SHOPS[i]
			var can: bool = lab.kind_open(s[0]) and (s[0] != "tavern" or Data.CHEER.has(plan_item))
			_button(Rect2(x + i * (sw + 10), y, sw, 54), s[1], "plan_shop", s[0], shop == s[0], 20)
			if not can:
				m.icon("lock", Vector2(x + i * (sw + 10) + 14, y + 15), 3, m.DIM)
		y += 70
	var foot := r.end.y - 88
	var rh := minf(58, (foot - 60 - y) / rows.size())
	for q in rows:
		var rc: Dictionary = Data.RECIPES[q.recipe]
		var col := Color(Lab.SKILLS[Lab.KINDS[rc.kind].skill].col)
		m.draw_rect(Rect2(x, y, w, 2), RULE)
		_good(Vector2(x + 22 + q.depth * 10, y + rh * 0.5), rc.out, minf(20, rh * 0.45))
		m.text(Vector2(x + 52 + q.depth * 10, y + rh * 0.5 + 7), "%s%s%s" % [Lab.KINDS[rc.kind].name, " ×%d" % Lab.power(rc.kind, q.tier) if q.tier > 1 else "", ", " + Lab.recipe_name(q.recipe).to_lower() if Lab.recipes_of(rc.kind).size() > 1 else ""], 20, m.TEXT if lab.recipe_open(q.recipe) else m.BAD)
		m.text(Vector2(x + 330, y + rh * 0.5 + 7), m.per(q.runs * lab.make_yield({"kind": rc.kind})), 19, col, 2, 170)
		m.text(Vector2(x, y + rh * 0.5 + 7), "have ×%d" % Lab.power(rc.kind, q.have) if q.have > 0 else "new", 19, m.GOLD if q.have >= q.tier else m.DIM, 2, w)
		y += rh
	if not trip:
		var size: int = lab.shop_tier(rows, rate, shop)
		m.draw_rect(Rect2(x, y, w, 2), RULE)
		var each: float = Data.ITEMS[plan_item][1] * (1.0 + lab.fx("pay"))
		var yields := "%s gold a second" % m.fmt(each * rate / 60.0, true)
		if shop == "library":
			yields = "all skills learn %d%% faster" % roundi(lab.learning(lab.study + Lab.lesson(plan_item) * rate / 60.0) * 100)
		elif shop == "tavern":
			yields = "cheer for %d buildings" % int(rate / 60.0 * Data.CHEER[plan_item] * (1.0 + lab.fx("cheer")) / Lab.CHEER_EACH)
		m.text(Vector2(x, foot - 24), "%s%s: %s" % [Lab.KINDS[shop].name, " ×%d" % Lab.power(shop, size) if size > 1 else "", yields], 20, m.TEXT)
	var err: String = lab.plan_block(rows)
	var price: float = lab.plan_cost(rows, rate, shop)
	_button(Rect2(x, foot, w, 70), err if err != "" else "Build it all for %s" % m.fmt(price), "plan_build", shop, err == "" and lab.credits >= price, 24)


func plan_per_min() -> float:
	return RATES[plan_rate] / (1440.0 if Data.COFFERS.has(plan_item) else 1.0)


# ---------------- orders and coffers ----------------

func _orders(r: Rect2) -> void:
	var lab = m.lab
	var x := r.position.x + PAD
	var w := r.size.x - PAD * 2
	_header(r, "Orders", "%d filled" % lab.orders_done)
	var y := r.position.y + 74
	for i in lab.orders.size():
		var o: Dictionary = lab.orders[i]
		var done: bool = o.got >= o.need
		m.draw_rect(Rect2(x, y, w, 3), RULE)
		_good(Vector2(x + 34, y + 56), o.item, 32)
		m.big(Vector2(x + 82, y + 18), "%s %s" % [m.fmt(o.need), Data.ITEMS[o.item][0].to_lower()], 23, m.TEXT, 0, 320)
		m.draw_rect(Rect2(x + 82, y + 60, 320, 12), Look.WELL)
		m.draw_rect(Rect2(x + 82, y + 60, 320 * clampf(o.got / o.need, 0, 1), 12), m.GOLD)
		var selling: float = lab.sold.get(o.item, 0.0)
		var left := "Sell them at any market."
		if done:
			left = "Ready to hand over."
		elif selling > 0:
			left = "%s to go" % m.dur((o.need - o.got) / selling)
		m.text(Vector2(x + 82, y + 102), left, 19, m.DIM)
		m.text(Vector2(x + 82, y + 126), "Pays %s%s" % [m.fmt(o.gold), "" if o.coffer == "" else (" and an " if o.coffer == "coffer2" else " and a ") + Data.COFFERS[o.coffer].name.to_lower()], 19, m.GOLD)
		if done:
			_button(Rect2(x + w - 220, y + 28, 220, 80), "Collect", "claim", i, true, 24)
		else:
			if m._tab_open("plan"):
				_button(Rect2(x + w - 220, y + 20, 104, 48), "Plan", "plan_item", o.item, true, 19, Color("#79c7ba"))
			_button(Rect2(x + w - 108, y + 20, 108, 48), "Swap", "swap", i, false, 19)
		y += 148
	m.draw_rect(Rect2(x, y, w, 3), RULE)
	m.big(Vector2(x, y + 18), "Coffers", 28, m.TEXT)
	y += 62
	var cw := (w - 30) / 4.0
	var i := 0
	for id in Data.COFFERS:
		var c := Rect2(x + i * (cw + 10), y, cw, 132)
		var n: int = int(lab.coffers[id])
		m.draw_rect(c, Look.WELL)
		if coffer == id:
			m.draw_rect(c, m.GOLD, false, 4)
		m.icon("coffer", c.position + Vector2(cw * 0.5 - 28, 14), 7, Color(Data.COFFERS[id].col) if n > 0 or lab.opened[id] > 0 else Look.SLAB)
		m.big(c.position + Vector2(0, 80), str(n), 26, m.TEXT if n > 0 else m.DIM, 1, cw)
		m.text(c.position + Vector2(0, 126), Data.COFFERS[id].name.replace(" Coffer", ""), 16, m.DIM, 1, cw)
		_hit(c, "coffer", id)
		i += 1
	y += 146
	var foot := r.end.y - 84
	if not prize.is_empty() and prize.box == coffer:
		_prize(Rect2(x, y, w, foot - y - 8))
	else:
		# the whole list, so nobody has to guess
		var odds: Array = lab.odds(coffer)
		var say := []
		for j in odds.size():
			say.append("%s %s%%" % [_row_name(Data.COFFERS[coffer].table[j]), m.fmt(odds[j] * 100.0, true)])
		_para(Vector2(x, y + 20), ", ".join(say) + ".", 18, m.DIM, w)
	var have: int = int(lab.coffers[coffer])
	var one := w if have < 2 else w * 0.62
	if have >= 2:
		_button(Rect2(x + one + 10, foot, w - one - 10, 68), "Open all %d" % have, "open_all", coffer, true, 23, Color("#79c7ba"))
	_button(Rect2(x, foot, one, 68), "Open the %s" % Data.COFFERS[coffer].name.to_lower() if have > 0 else "Expeditions and orders bring coffers", "open", coffer, have > 0, 23)


func _row_name(row: Array) -> String:
	match row[1]:
		"gold":
			return "Gold" if row[2] <= 1.0 else "A heap of gold"
		"lesson":
			return "Old writings"
		"haste":
			return "High spirits"
	return "%s relic" % Data.TIER_NAME[row[2]]


## The prize flickers through other things before it settles.
func _prize(r: Rect2) -> void:
	var rolling := prize_t > 0.0
	var ic := "coffer"
	var col: Color = m.GOLD
	var title := ""
	var under := ""
	match prize.what:
		"gold":
			title = "%s gold" % m.fmt(prize.amount)
			under = "Straight into the chest."
		"lesson":
			ic = "book"
			col = Color(Lab.SKILLS[prize.id].col)
			title = "%s XP in %s" % [m.fmt(prize.amount), Lab.SKILLS[prize.id].name]
			under = "Old writings, still legible."
		"all":
			var parts := []
			if prize.lessons > 0:
				parts.append(plural(prize.lessons, "lesson"))
			if prize.haste > 0.0:
				parts.append("high spirits for %s" % m.dur(prize.haste))
			for id in prize.relics:
				parts.append(Data.RELICS[id].name)
			title = "%s gold" % m.fmt(prize.gold)
			under = "From %s%s." % [plural(prize.n, "coffer"), "" if parts.is_empty() else ", with " + ", ".join(parts)]
		"haste":
			ic = "flame"
			title = "High spirits"
			under = "Everything runs 50%% faster for %s." % m.dur(prize.amount)
		_:
			var d: Dictionary = Data.RELICS[prize.id]
			ic = d.icon
			col = Color(Data.TIER_COL[d.tier])
			title = d.name
			under = d.info if prize.what == "relic" else "You have one already. Sold for %s." % m.fmt(prize.amount)
	if rolling:
		var seen := ["gem", "book", "flame", "arms", "shell", "coffer", "potion"]
		ic = seen[int(prize_t * 14) % seen.size()]
		m.icon(ic, r.position + Vector2(10, r.size.y * 0.5 - 32), 8, Look.WELL.lightened(0.2))
		return
	m.draw_rect(r, Color(col, 0.16))
	m.icon(ic, r.position + Vector2(14, r.size.y * 0.5 - 32), 8, col)
	m.big(r.position + Vector2(98, r.size.y * 0.5 - 32), title, 26, col, 0, r.size.x - 110)
	_para(r.position + Vector2(98, r.size.y * 0.5 + 24), under, 19, m.TEXT, r.size.x - 110)


# ---------------- relics ----------------

func _relics(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Relics", "%d of %d found · %d of %d in use" % [lab.relics.size(), Lab.RELICS.size(), lab.slotted.size(), lab.slot_count()])
	var cw := (r.size.x - PAD * 2 - 40) / 5.0
	var foot := r.end.y - 88
	var rh := minf(128, (foot - 96 - r.position.y - 74) / 6.0)
	var i := 0
	var ids := Lab.RELICS.keys()
	ids.sort_custom(func(a, b): return Lab.RELICS[a].tier < Lab.RELICS[b].tier or (Lab.RELICS[a].tier == Lab.RELICS[b].tier and a < b))
	for id in ids:
		var d: Dictionary = Lab.RELICS[id]
		@warning_ignore("integer_division")
		var c := Rect2(r.position.x + PAD + (i % 5) * (cw + 10), r.position.y + 74 + (i / 5) * rh, cw, rh - 10)
		var have: bool = lab.relics.has(id)
		var col := Color(Data.TIER_COL[d.tier])
		m.draw_rect(c, m.GOLD if lab.using(id) else Look.WELL if have else Look.SLAB.darkened(0.2))
		m.draw_rect(Rect2(c.position.x, c.end.y - 5, cw, 5), col if have else Color(col, 0.35))
		m.icon(d.icon if have else "unknown", c.get_center() - Vector2(24, 26), 6, Look.INK if lab.using(id) else col if have else Look.WELL)
		if relic == id:
			m.draw_rect(c.grow(2), m.TEXT, false, 4)
		_hit(c, "relic_pick", id)
		i += 1
	var x := r.position.x + PAD
	if relic == "":
		_para(Vector2(x, foot - 60), "Found by chance while you work, and in coffers. Places to use them open at total level 120, 300, 500 and 700.", 20, m.DIM, r.size.x - PAD * 2)
		return
	var d: Dictionary = Lab.RELICS[relic]
	var have: bool = lab.relics.has(relic)
	m.big(Vector2(x, foot - 92), d.name if have else "Undiscovered", 25, Color(Data.TIER_COL[d.tier]), 0, 460)
	m.text(Vector2(x, foot - 72), Data.TIER_NAME[d.tier], 20, m.DIM, 2, r.size.x - PAD * 2)
	_para(Vector2(x, foot - 36), d.info if have else "Somewhere in a coffer." if not d.has("from") else "In a coffer, or by luck while %s works." % Lab.SKILLS[d.from].name.to_lower(), 20, m.DIM, r.size.x - PAD * 2)
	_button(Rect2(x, foot, r.size.x - PAD * 2, 70), "Put it away" if lab.using(relic) else "Use it", "relic", relic, have, 24)


# ---------------- skills ----------------

func _skills(r: Rect2) -> void:
	var lab = m.lab
	_header(r, "Skills", "total level %d" % lab.total_level())
	var x := r.position.x + PAD
	var w := r.size.x - PAD * 2
	var rows: Array = lab.shown_skills()
	var h := minf(116, (r.size.y - 130) / rows.size())
	var y := r.position.y + 74
	for k in rows:
		var col := Color(Lab.SKILLS[k].col)
		m.draw_rect(Rect2(x, y, w, 3), RULE)
		if not lab.skill_open(k):
			m.icon("lock", Vector2(x + 4, y + h * 0.5 - 12), 3, m.DIM)
			m.text(Vector2(x + 44, y + h * 0.5 + 8), "%s opens when your levels add up to %d." % [Lab.SKILLS[k].name, Lab.SKILLS[k].opens], 20, m.DIM)
			y += h
			continue
		m.big(Vector2(x, y + 16), "%s %d" % [Lab.SKILLS[k].name, lab.level(k)], 24, col, 0, 400)
		var left: float = Lab.xp_for(mini(99, lab.level(k) + 1)) - lab.xp[k]
		var xr: float = lab.xp_rate.get(k, 0.0)
		m.text(Vector2(x, y + 36), "finished" if lab.level(k) >= 99 else "nothing running" if xr <= 0.0 else "next level in %s" % m.dur(left / xr), 19, m.DIM, 2, w)
		m.draw_rect(Rect2(x, y + h * 0.5 - 4, w, 8), Look.WELL)
		m.draw_rect(Rect2(x, y + h * 0.5 - 4, w * lab.level_progress(k), 8), col)
		var p: String = lab.next_perk(k)
		if p != "":
			m.text(Vector2(x, y + h - 24), "Level %d: %s." % [Data.PERK_LV[int(p.right(1))], Lab.perk_text(p)], 19, m.TEXT, 0, w)
		y += h
	var extra := []
	if lab.learn_bonus > 0.004:
		extra.append("Study: all skills learn %d%% faster." % roundi(lab.learn_bonus * 100))
	if lab.cheer_bonus > 0.004:
		extra.append("Cheer: works run %d%% faster." % roundi(lab.cheer_bonus * 100))
	m.text(Vector2(x, r.end.y - 22), "Every working building teaches its own skill." if extra.is_empty() else " ".join(extra), 19, m.GOLD if not extra.is_empty() else m.DIM)


# ---------------- menu and welcome back ----------------

func _menu(r: Rect2) -> void:
	_header(r, "Menu", "%s of work · v%s" % [m.dur(m.lab.played), m.version()])
	var x := r.position.x + PAD
	var w := r.size.x - PAD * 2
	var y := r.position.y + 78
	_button(Rect2(x, y, w, 70), "Show me how it works", "guide_on", null, not m.testing, 23, Color("#79c7ba"))
	y += 92
	for l in ["Stand buildings side by side and they share what they make.",
			"Drag from a coloured point to join buildings further off.",
			"Tap a line to cut it, or pull its end off a building.",
			"To remove a building, tap it and press Remove.",
			"Work goes on while you're away, up to 24 hours."]:
		m.text(Vector2(x, y + 12), l, 20, m.DIM)
		y += 32
	y += 14
	m.draw_rect(Rect2(x, y, w, 3), RULE)
	m.big(Vector2(x, y + 20), "Test run", 26, m.TEXT)
	var bw := (w - 36) / 4.0
	if not m.testing:
		_para(Vector2(x, y + 74), "Speed through the year on a copy. Your real works are set aside and keep earning. Nothing from the copy is kept.", 20, m.DIM, w)
		var trial := OS.has_feature("trial")
		_button(Rect2(x, y + 170, w * 0.5 - 6 if trial else w, 74), "Start a test run", "test_on", null, true, 22)
		if trial:
			_button(Rect2(x + w * 0.5 + 6, y + 170, w * 0.5 - 6, 74), "See a grown village", "sample", null, true, 22, Color("#79c7ba"))
	else:
		m.text(Vector2(x, y + 74), "This is a copy. The real works are safe.", 20, m.GOLD)
		var i := 0
		for s in [1, 100, 1000, 10000]:
			_button(Rect2(x + i * (bw + 12), y + 92, bw, 70), "%dx" % s, "speed", s, m.speed_up != s, 22)
			i += 1
		i = 0
		for j in [["+1 hour", 3600.0], ["+1 day", 86400.0], ["+1 week", 604800.0], ["+30 days", 2592000.0]]:
			_button(Rect2(x + i * (bw + 12), y + 174, bw, 70), j[0], "jump", j[1], true, 21)
			i += 1
		_button(Rect2(x, y + 256, w, 74), "Back to my real works", "test_off", null, true, 24)
	var label := "Tap again to erase it all" if sure_reset else "Erase everything and start over"
	_button(Rect2(x, r.end.y - 92, w, 70), label, "reset", null, not m.testing, 22, m.BAD)


func _away_lines() -> Array:
	var out := []
	if away.is_empty():
		return out
	for k in away.levels:
		out.append(["%s went from %d to %d" % [Lab.SKILLS[k].name, away.levels[k][0], away.levels[k][1]], Color(Lab.SKILLS[k].col)])
	if away.coffers > 0:
		out.append(["%s came back" % plural(away.coffers, "coffer"), m.GOLD])
	if away.orders > 0:
		out.append(["%s ready to collect" % plural(away.orders, "order"), m.GOLD])
	for id in away.relics:
		out.append(["Relic found: %s" % Lab.RELICS[id].name, m.GOLD])
	if away.away > away.counted + 60:
		out.append(["Only the first 24 hours count.", m.DIM])
	return out


func _away(r: Rect2) -> void:
	_header(r, "While you were out")
	m.text(r.position + Vector2(PAD, 84), "%s of work." % m.dur(away.counted), 21, m.DIM)
	m.big(r.position + Vector2(PAD, 102), "+" + m.fmt(away.credits), 56, m.GOLD)
	var y := 196.0
	for l in _away_lines():
		m.text(r.position + Vector2(PAD, y), l[0], 23, l[1])
		y += 40
	_button(Rect2(r.position.x + PAD, r.end.y - 92, r.size.x - PAD * 2, 70), "Carry on", "close", null, true, 24)


## Shown once to works that were built before 1.5.
func _news(r: Rect2) -> void:
	_header(r, "Your works became a village")
	var y := r.position.y + 100
	for l in ["Harmony and paired lines are gone. Line length no longer matters.",
			"Every building wants three goods from the others. Set the right neighbour next to it and they share by themselves.",
			"Cottages buy four different goods, and pay better the more of them they get.",
			"New skills open much sooner.",
			"A day and a half of takings is in your chest, to settle in with."]:
		m.draw_rect(Rect2(r.position.x + PAD, y - 12, 10, 10), m.GOLD)
		y += _para(Vector2(r.position.x + PAD + 28, y), l, 22, m.TEXT, r.size.x - PAD * 2 - 28) + 24
	var w := r.size.x - PAD * 2
	_button(Rect2(r.position.x + PAD, r.end.y - 176, w, 74), "Show me how it works", "guide_on", null, true, 24)
	_button(Rect2(r.position.x + PAD, r.end.y - 92, w, 70), "I'll find my way", "close", null, false, 22)


static func plural(n: int, word: String, many := "") -> String:
	return "%d %s" % [n, word if n == 1 else many if many != "" else word + "s"]
