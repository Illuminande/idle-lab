extends RefCounted
## The works: buildings, lines, skills, perks, relics, orders and coffers. No drawing
## here, so the balance sim and the tests can run it without a screen.
##
## Everything runs on steady rates. solve() works out how much each building and line
## carries a second; time passing, on screen or away, just multiplies those rates.

const Data = preload("res://scripts/data.gd")
const KINDS := Data.KINDS
const SKILLS := Data.SKILLS
const ITEMS := Data.ITEMS
const HOMES := Data.HOMES
const RECIPES := Data.RECIPES
const RELICS := Data.RELICS

const MAX_LV := 99
const XP_BASE := 110.0       # xp from level 1 to 2
const XP_EARLY := 1.32       # each level needs this much more than the last...
const XP_LATE := 1.13        # ...and this much once past XP_TURN, for a steadier long haul
const XP_TURN := 30
## Evens out skills that get less done in the same time.
const XP_SHARE := {"uploading": 2.2, "farming": 1.4, "crafting": 1.4, "scholarship": 1.3}
const PRACTICE := 0.17       # sets the pace of the whole year
const BEGINNER := 20         # below this level a skill learns up to 4 times as fast
const LV_SPEED := 0.01       # a skill's buildings run 1% faster per level
const SLOT_LEVELS := [0, 120, 300, 500, 700]  # total level that opens each relic place
const NEW_GROWTH := 3.0      # each further building of a kind costs this much more
const GROW_COST := 15.0      # each tier costs this much more than the last, and doubles the building
const SCRAP_REFUND := 0.5
const OFFLINE_CAP := 86400.0
const NODE_SIZE := Vector2(250, 128)
const IN_MAX := 5
const HUB_LINES := 8
const NEAR := 90.0           # buildings with a gap no wider than this are neighbours
const NEXT_DOOR := 0.5      # the share neighbours can count on, however much the lines would take
const EACH := 0.5            # what one want met adds to the pace of a building
const STUB := 34.0           # straight run where a line leaves or enters
const MAX_TIER := 20
const STARTERS := ["vein", "forge", "uplink"]
const CHEER_EACH := 0.02     # cheer a second that each tier in the works wants
const CHEER_MAX := 0.5
const LEARN := 0.04          # what a library adds to all XP, for every tenfold of study
const HASTE := 1.5
const HASTE_MAX := 14400.0
const ORDERS := 3
const FINE := ["barrel", "bow", "shield", "statue", "gargoyle", "cloak", "tapestry", "tools", "sword", "armour", "crown", "starblade", "book", "chart"]

var nodes: Array = []    # {id, kind, pos, recipe, tier, made}
var links: Array = []    # {id, a, b}
var xp := {}             # skill -> total xp
var kept := {}           # perks an old save bought before its levels would give them ("mining0")
var guide := 0           # step of the tutorial, -1 once it is over
var relics := {}         # relic id -> true once found
var slotted: Array = []  # relic ids in use
var credits := 0.0       # gold
var played := 0.0        # seconds of work, time away included
var coffers := {}        # coffer id -> how many, with a fraction on the way
var opened := {}         # coffer id -> how many opened
var orders: Array = []   # {item, need, got, gold, coffer}
var orders_done := 0
var haste := 0.0         # seconds of high spirits left
var events: Array = []   # for the view, cleared by it
var rng := RandomNumberGenerator.new()
var all_near := false    # the year sim has no layout, so it can call everyone a neighbour

# what solve() found
var run := {}            # building id -> runs (or goods) a second
var full := {}           # building id -> the most it could do
var why := {}            # building id -> what holds it back, "" when nothing does
var got_in := {}         # building id -> {good: rate} used
var carry := {}          # line id -> {key: rate}
var lanes: Array = []    # {a, b, item, rate}: what neighbours hand each other
var met := {}            # building id -> {good: share of that want, 0..1}
var rate := 0.0          # gold a second
var study := 0.0         # what the libraries take in
var learn_bonus := 0.0   # and what it adds to all XP
var cheer := 0.0
var cheer_bonus := 0.0
var xp_rate := {}
var sold := {}           # good -> rate sold
var dirty := true
var stamp := 0            # goes up with every solve

var _lv := {}
var _by_id := {}
var _next_id := 1
var _fx := {}
static var _xp_table := PackedFloat64Array()
static var _keys := {}
static var _wants := {}


func _init() -> void:
	rng.randomize()
	for k in SKILLS:
		xp[k] = 0.0
		_lv[k] = 1
	for k in Data.COFFERS:
		coffers[k] = 0.0
		opened[k] = 0
	refresh_fx()
	fill_orders()


## The opening works: one of each, not joined.
func start() -> void:
	add_node("vein", Vector2(40, 320))
	add_node("forge", Vector2(360, 480))
	add_node("uplink", Vector2(200, 840))


func add_node(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next_id, "kind": kind, "pos": pos, "recipe": "", "tier": 1, "made": 0.0}
	var rs := recipes_of(kind)
	if not rs.is_empty():
		n.recipe = rs[0]
	_next_id += 1
	nodes.append(n)
	_by_id[n.id] = n
	dirty = true
	return n


func count(kind: String) -> int:
	return nodes.filter(func(n): return n.kind == kind).size()


## Every tier in the works added up: the mouths a tavern has to feed.
func mouths() -> int:
	var c := 0
	for n in nodes:
		c += n.tier
	return c


## How many plain buildings a building is worth. Every tier doubles it. Lodges send one
## more party instead, or coffers would bury you.
static func power(kind: String, tier: int) -> float:
	return float(tier) if kind == "lodge" else pow(2.0, tier - 1)


static func tier_for(kind: String, units: float) -> int:
	return maxi(1, ceili(units - 0.001) if kind == "lodge" else ceili(log(maxf(1.0, units - 0.001)) / log(2.0)) + 1)


func node_by_id(id: int):
	return _by_id.get(id)


## "Mine III": buildings of a kind are counted in the order they were built.
func title(n: Dictionary) -> String:
	var i := 0
	for q in nodes:
		if q.kind == n.kind:
			i += 1
			if q.id == n.id:
				break
	return "%s %s" % [KINDS[n.kind].name, roman(i)]


static func roman(n: int) -> String:
	var out := ""
	for p in [[100, "C"], [90, "XC"], [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]:
		while n >= p[0]:
			out += p[1]
			n -= p[0]
	return out


## "a Mine", "an Engraver".
static func a_name(kind: String) -> String:
	var nm: String = KINDS[kind].name
	return ("an " if nm[0] in "AEIOU" else "a ") + nm


# ---------------- goods ----------------

## A key is a good plus its marks: "sword" or "sword|3" (polished and engraved).
static func split_key(key: String) -> Array:
	if not _keys.has(key):
		var p := key.split("|")
		var bits := int(p[1]) if p.size() > 1 else 0
		var v := 0.0
		var w := 1.0
		if ITEMS.has(p[0]):
			v = ITEMS[p[0]][1]
			w = ITEMS[p[0]][2]
		for m in Data.MODS:
			if bits & int(m[0]):
				v *= m[2]
				w *= m[3]
		_keys[key] = [p[0], bits, v, w]
	return _keys[key]


static func join_key(base: String, bits: int) -> String:
	return base if bits == 0 else "%s|%d" % [base, bits]


static func key_name(key: String) -> String:
	var k := split_key(key)
	if Data.COFFERS.has(k[0]):
		return Data.COFFERS[k[0]].name + "s"
	var out := ""
	for m in Data.MODS:
		if k[1] & int(m[0]):
			out += m[1] + " "
	return out + ITEMS[k[0]][0]


static func lesson(key: String) -> float:
	var k := split_key(key)
	var base: float = ITEMS[k[0]][5]
	return (base if base > 0.0 else 0.05 * sqrt(ITEMS[k[0]][1])) * sqrt(k[2] / ITEMS[k[0]][1])


# ---------------- skills ----------------

static func xp_for(lv: int) -> float:
	if _xp_table.is_empty():
		_xp_table.resize(MAX_LV + 1)
		var need := XP_BASE
		for i in range(2, MAX_LV + 1):
			_xp_table[i] = _xp_table[i - 1] + round(need)
			need *= XP_EARLY if i <= XP_TURN else XP_LATE
	return _xp_table[clampi(lv, 1, MAX_LV)]


func level(skill: String) -> int:
	return _lv[skill]


## Every skill's level added up. Locked skills count as 0.
func total_level() -> int:
	var t := 0
	for k in _lv:
		if _lv[k] > 1 or SKILLS[k].opens == 0:
			t += _lv[k]
	return t


## The open skills and the next one to come. The rest stay out of sight.
func shown_skills() -> Array:
	var out := []
	for k in SKILLS:
		out.append(k)
		if not skill_open(k):
			break
	return out


func skill_open(skill: String) -> bool:
	return _lv[skill] > 1 or total_level() >= SKILLS[skill].opens


func kind_open(kind: String) -> bool:
	return skill_open(KINDS[kind].skill) and level(KINDS[kind].skill) >= KINDS[kind].lv


## A recipe, or the people in a cottage.
static func job(id: String) -> Dictionary:
	return HOMES[id] if HOMES.has(id) else RECIPES[id]


func recipe_open(id: String) -> bool:
	return kind_open(job(id).kind) and level(KINDS[job(id).kind].skill) >= job(id).lv


static func recipes_of(kind: String) -> Array:
	return HOMES.keys() if kind == "cottage" else RECIPES.keys().filter(func(r): return RECIPES[r].kind == kind)


static func recipe_name(id: String) -> String:
	return HOMES[id].name if HOMES.has(id) else RECIPES[id].get("name", key_name(RECIPES[id].out))


func set_recipe(n: Dictionary, id: String) -> String:
	if not recipe_open(id):
		return "Needs %s level %d." % [SKILLS[KINDS[n.kind].skill].name, job(id).lv]
	n.recipe = id
	# lines that no longer carry anything useful are dropped
	for l in links.duplicate():
		if (l.a == n.id or l.b == n.id) and not _useful(_by_id[l.a], _by_id[l.b]):
			unlink(l.id)
	dirty = true
	return ""


## How far into the current level, 0..1.
func level_progress(skill: String) -> float:
	var lv := level(skill)
	if lv >= MAX_LV:
		return 1.0
	return clampf((xp[skill] - xp_for(lv)) / (xp_for(lv + 1) - xp_for(lv)), 0.0, 1.0)


func _relevel(skill: String) -> void:
	while _lv[skill] < MAX_LV and xp[skill] >= xp_for(_lv[skill] + 1):
		_lv[skill] += 1


func _gain_xp(skill: String, amount: float) -> void:
	xp[skill] += amount
	if _lv[skill] < MAX_LV and xp[skill] >= xp_for(_lv[skill] + 1):
		var s0 := slot_count()
		var lv0: int = _lv[skill]
		var k0 := KINDS.keys().filter(kind_open)
		var r0 := RECIPES.keys().filter(recipe_open)
		var h0 := HOMES.keys().filter(recipe_open)
		_relevel(skill)
		var fresh := []
		for k in KINDS:
			if kind_open(k) and not k0.has(k):
				fresh.append(KINDS[k].name)
		for r in RECIPES:
			if recipe_open(r) and not r0.has(r) and k0.has(RECIPES[r].kind):
				fresh.append(recipe_name(r))
		for h in HOMES:
			if recipe_open(h) and not h0.has(h) and k0.has("cottage"):
				fresh.append(recipe_name(h))
		var perks := []
		for i in Data.PERK_LV.size():
			if Data.PERK_LV[i] > lv0 and Data.PERK_LV[i] <= _lv[skill]:
				perks.append(skill + str(i))
		if not perks.is_empty():
			refresh_fx()
		events.append({"k": "level", "skill": skill, "lv": _lv[skill], "perks": perks, "slot": slot_count() > s0, "new": fresh})
		dirty = true


# ---------------- effects: perks and relics ----------------

func has_perk(id: String) -> bool:
	return kept.has(id) or level(perk_skill(id)) >= Data.PERK_LV[int(id.right(1))]


func refresh_fx() -> void:
	_fx = {}
	for sk in SKILLS:
		for i in Data.PERK_LV.size():
			if not has_perk(sk + str(i)):
				continue
			var e: Array = Data.PERKS[sk][i]
			var key: String = e[1]
			if key == "cost":
				_fx["cost:" + sk] = _fx.get("cost:" + sk, 1.0) * e[2]
				continue
			if key in ["spd", "yield", "xp"]:
				key += ":" + sk
			_fx[key] = _fx.get(key, 0.0) + e[2]
	for r in slotted:
		for k in RELICS[r].fx:
			_fx[k] = _fx.get(k, 0.0) + RELICS[r].fx[k]
	dirty = true


func fx(key: String) -> float:
	return _fx.get(key, 0.0)


static func perk_skill(id: String) -> String:
	return id.left(-1)


static func perk_name(id: String) -> String:
	return Data.PERKS[perk_skill(id)][int(id.right(1))][0]


static func perk_text(id: String) -> String:
	var e: Array = Data.PERKS[perk_skill(id)][int(id.right(1))]
	var sk: String = SKILLS[perk_skill(id)].name
	var pc := "%d%%" % roundi(e[2] * 100)
	match e[1]:
		"spd": return "%s runs %s faster" % [sk, pc]
		"yield": return "%s makes %s more from the same goods" % [sk, pc]
		"xp": return "%s earns %s more XP" % [sk, pc]
		"cost": return "%s buildings cost %d%% less" % [sk, roundi((1.0 - e[2]) * 100)]
		"pay": return "everything sells for %s more" % pc
		"cap": return "markets carry %s more weight" % pc
		"insight": return "study teaches %s more" % pc
		"coffer": return "%s chance of a second coffer" % pc
		"all": return "everything runs %s faster" % pc
		"lines": return "one more line out of every building"
		"cheer": return "%s more cheer from food and drink" % pc
		"four": return "thriving buildings do better still"
		"find": return "relics turn up %s more often" % pc
	return ""


## The next perk a skill will bring, "" when it has them all.
func next_perk(skill: String) -> String:
	var best := -1
	for i in Data.PERK_LV.size():
		if not has_perk(skill + str(i)) and (best < 0 or Data.PERK_LV[i] < Data.PERK_LV[best]):
			best = i
	return "" if best < 0 else skill + str(best)


func slot_count() -> int:
	var t := total_level()
	return SLOT_LEVELS.filter(func(x): return t >= x).size()


func using(relic: String) -> bool:
	return slotted.has(relic)


func toggle_relic(id: String) -> String:
	if not relics.has(id):
		return "You haven't found this one yet."
	if slotted.has(id):
		slotted.erase(id)
	else:
		if slotted.size() >= slot_count():
			if slot_count() > 1:
				return "Every place is taken. Put one away first."
			slotted.clear()
		slotted.append(id)
	refresh_fx()
	return ""


# ---------------- speed ----------------

func speed(skill: String) -> float:
	var s := (1.0 + LV_SPEED * (level(skill) - 1)) * (1.0 + fx("spd:" + skill)) * (1.0 + fx("all"))
	if not skill in ["farming", "cooking"]:
		s *= 1.0 + cheer_bonus
	return s * (HASTE if haste > 0.0 else 1.0)


# ---------------- building ----------------

## Price of one more. `ahead` counts buildings a plan has in mind but hasn't raised yet.
func cost(kind: String, ahead := 0) -> float:
	var have := count(kind) + ahead
	if kind in STARTERS:
		# the first of these is free, so a lost works can always start again
		if have == 0:
			return 0.0
		have -= 1
	var g := 1.6 if KINDS[kind].has("free") else NEW_GROWTH
	return floorf(KINDS[kind].cost * pow(g, have) * _fx.get("cost:" + str(KINDS[kind].skill), 1.0))


## Price of the tier after `tier`.
func grow_cost(kind: String, tier: int) -> float:
	return floorf(KINDS[kind].cost * pow(GROW_COST, tier) * _fx.get("cost:" + str(KINDS[kind].skill), 1.0) * (1.0 - fx("grow")))


static func can_grow(n: Dictionary) -> bool:
	return n.tier < MAX_TIER and not KINDS[n.kind].has("free")


func buy(kind: String, pos: Vector2):
	if credits < cost(kind) or not kind_open(kind):
		return null
	credits -= cost(kind)
	return add_node(kind, pos)


func upgrade(n: Dictionary) -> String:
	if not can_grow(n):
		return "It can't grow any bigger."
	if credits < grow_cost(n.kind, n.tier):
		return "Not enough gold yet."
	credits -= grow_cost(n.kind, n.tier)
	n.tier += 1
	dirty = true
	return ""


## Everything joined to a building, directly or through others, itself included.
func line_of(n: Dictionary) -> Array:
	var near := {}
	for l in links:
		near.get_or_add(l.a, []).append(l.b)
		near.get_or_add(l.b, []).append(l.a)
	var todo := [n.id]
	var found := {}
	while not todo.is_empty():
		var x: int = todo.pop_back()
		if found.has(x):
			continue
		found[x] = true
		todo.append_array(near.get(x, []))
	return found.keys().map(func(id): return _by_id[id]).filter(can_grow)


func line_cost(n: Dictionary) -> float:
	var c := 0.0
	for q in line_of(n):
		c += grow_cost(q.kind, q.tier)
	return c


func grow_line(n: Dictionary) -> String:
	if credits < line_cost(n):
		return "Not enough gold yet."
	for q in line_of(n):
		upgrade(q)
	return ""


## What tearing it down brings: half, or all of it if it never did any work.
func refund(n: Dictionary) -> float:
	var back := cost(n.kind, -1)
	for t in range(1, n.tier):
		back += grow_cost(n.kind, t)
	return back if n.made <= 0.0 and n.tier == 1 else floorf(back * SCRAP_REFUND)


func scrap(n: Dictionary) -> float:
	var back := refund(n)
	for l in links.duplicate():
		if l.a == n.id or l.b == n.id:
			unlink(l.id)
	nodes.erase(n)
	_by_id.erase(n.id)
	credits += back
	dirty = true
	return back


# ---------------- lines ----------------

func out_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(NODE_SIZE.x, NODE_SIZE.y * 0.5)


func in_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(0, NODE_SIZE.y * 0.5)


static func has_out(n: Dictionary) -> bool:
	return KINDS[n.kind].mode in ["finish", "hub"] or (KINDS[n.kind].mode == "craft" and n.kind != "lodge")


## What a building would like from the others -> how much a second, each plain building's worth.
static func wants(n: Dictionary) -> Dictionary:
	if n.kind == "cottage":
		return HOMES[n.recipe].in
	if not _wants.has(n.kind):
		var w := {}
		for g in Data.WANTS.get(n.kind, []):
			w[g] = Data.USE[g]
		_wants[n.kind] = w
	return _wants[n.kind]


static func has_in(n: Dictionary) -> bool:
	return KINDS[n.kind].mode != "craft" or not RECIPES[n.recipe].in.is_empty() or not wants(n).is_empty()


func out_max(n = null) -> int:
	if n != null and n.kind == "hub":
		return HUB_LINES
	return 3 + int(fx("lines"))


func in_max(n: Dictionary) -> int:
	return HUB_LINES if n.kind == "hub" else IN_MAX


func outs(n: Dictionary) -> int:
	return links.filter(func(l): return l.a == n.id).size()


func feeders(n: Dictionary) -> int:
	return links.filter(func(l): return l.b == n.id).size()


static func accepts(n: Dictionary, key: String) -> bool:
	var k := split_key(key)
	if not ITEMS.has(k[0]):
		return false
	var bits: int = k[1]
	match KINDS[n.kind].mode:
		"craft":
			return bits == 0 and (RECIPES[n.recipe].in.has(k[0]) or wants(n).has(k[0]))
		"home":
			return bits == 0 and wants(n).has(k[0])
		"finish":
			match int(KINDS[n.kind].mod):
				1: return FINE.has(k[0]) and not bits & 13
				2: return FINE.has(k[0]) and not bits & 14
				4: return FINE.has(k[0]) and bits & 1 and not bits & 12
				_: return not bits & 8
		"market":
			return not KINDS[n.kind].has("finished") or bits & 7
		"tavern":
			return bits == 0 and Data.CHEER.has(k[0])
	return true


## Everything that could come out of a building with the lines it has now.
func offers(n: Dictionary, depth := 0) -> Array:
	if KINDS[n.kind].mode == "craft":
		return [RECIPES[n.recipe].out]
	if not has_out(n) or depth > 30:
		return []
	var out := []
	for l in links:
		if l.b == n.id:
			for key in offers(_by_id[l.a], depth + 1):
				if accepts(n, key):
					var made := _through(n, key)
					if not out.has(made):
						out.append(made)
	return out


static func _through(n: Dictionary, key: String) -> String:
	if KINDS[n.kind].mode != "finish":
		return key
	var k := split_key(key)
	return join_key(k[0], k[1] | int(KINDS[n.kind].mod))


func _useful(a: Dictionary, b: Dictionary) -> bool:
	var o := offers(a)
	return o.is_empty() or o.any(func(key): return accepts(b, key))


func _reaches(from: int, to: int) -> bool:
	var todo := [from]
	var seen := {}
	while not todo.is_empty():
		var x: int = todo.pop_back()
		if x == to:
			return true
		if seen.has(x):
			continue
		seen[x] = true
		for l in links:
			if l.a == x:
				todo.append(l.b)
	return false


## "" when a can feed b, otherwise why not.
func can_link(a: Dictionary, b: Dictionary) -> String:
	if a.id == b.id:
		return "A line can't loop back on itself."
	if not has_out(a):
		return "Nothing is sent on from %s." % a_name(a.kind)
	if not has_in(b):
		return "%s doesn't take anything in." % KINDS[b.kind].name
	for l in links:
		if l.a == a.id and l.b == b.id:
			return "Those two are already joined."
	if not _useful(a, b):
		var o := offers(a)
		if o.any(func(key): return wants(b).has(key)):
			return "Stand them side by side instead. Neighbours share."
		if KINDS[b.kind].mode == "finish" and KINDS[b.kind].mod == 4:
			return "Gilding needs polished goods."
		if KINDS[b.kind].has("finished"):
			return "The Guildhall only takes goods that were polished, engraved or gilded."
		return "%s has no use for %s." % [KINDS[b.kind].name, key_name(o[0])]
	if _reaches(b.id, a.id):
		return "Stand them side by side instead. Neighbours share." if offers(a).any(func(key): return wants(b).has(key)) else "That would send goods round in a circle."
	if outs(a) >= out_max(a):
		return "Only %d lines out of here. Cut one, or use a Crossroads." % out_max(a)
	if feeders(b) >= in_max(b):
		return "Only %d lines into here. Cut one, or use a Crossroads." % in_max(b)
	return ""


func link(a: Dictionary, b: Dictionary) -> Dictionary:
	var l := {"id": _next_id, "a": a.id, "b": b.id}
	_next_id += 1
	links.append(l)
	dirty = true
	return l


func unlink(id: int) -> void:
	links = links.filter(func(l): return l.id != id)
	dirty = true


func link_by_id(id: int):
	for l in links:
		if l.id == id:
			return l
	return null


# ---------------- neighbours ----------------

static func beside(a: Dictionary, b: Dictionary) -> bool:
	return Rect2(a.pos, NODE_SIZE).grow(NEAR).intersects(Rect2(b.pos, NODE_SIZE))


## True when a makes something b would like.
static func helps(a: Dictionary, b: Dictionary) -> bool:
	return a.id != b.id and KINDS[a.kind].mode == "craft" and a.kind != "lodge" and wants(b).has(RECIPES[a.recipe].out)


## Who hands what to whom, wherever everyone stands right now.
func find_lanes() -> Array:
	var out := []
	var by_line := {}
	for l in links:
		by_line[Vector2i(l.a, l.b)] = true
	for a in nodes:
		for b in nodes:
			if helps(a, b) and (all_near or beside(a, b)):
				# a line already brings it, unless that line is there to sell or study it
				if by_line.has(Vector2i(a.id, b.id)) and KINDS[b.kind].mode in ["craft", "home"]:
					continue
				out.append({"a": a.id, "b": b.id, "item": RECIPES[a.recipe].out, "rate": 0.0})
	return out


## Every want met. Cottages count all four goods.
func thriving(n: Dictionary) -> bool:
	var m: Dictionary = met.get(n.id, {})
	return not m.is_empty() and m.values().all(func(v): return v >= 0.95)


## What the neighbours make of a building: its pace, or what it pays.
func bonus(n: Dictionary) -> float:
	var sum := 0.0
	var whole := 0
	for v in met.get(n.id, {}).values():
		sum += v
		whole += 1 if v >= 0.95 else 0
	var more := fx("four") > 0.0 and thriving(n)
	match KINDS[n.kind].mode:
		"hub":
			return 1.0
		"home":
			return pow(1.5, maxf(0.0, sum - 1.0)) * (1.25 if more else 1.0)
		"market":
			return 1.0 + sum + (1.0 if more else 0.0)
	return 1.0 + EACH * sum + (0.5 if thriving(n) else 0.0) + (0.5 if more else 0.0) + (fx("join") if whole >= 2 else 0.0)


func wire_len(l: Dictionary) -> float:
	var d := (in_port(_by_id[l.b]) - out_port(_by_id[l.a]) - Vector2(STUB * 2.0, 0)).abs()
	return STUB * 2.0 + maxf(d.x, d.y) + minf(d.x, d.y) * (sqrt(2.0) - 1.0)


# ---------------- rates ----------------

func _order() -> Array:
	var waits := {}
	var next := {}
	for n in nodes:
		waits[n.id] = 0
		next[n.id] = []
	for l in links:
		waits[l.b] += 1
		next[l.a].append(l.b)
	var ready := waits.keys().filter(func(id): return waits[id] == 0)
	var out := []
	while not ready.is_empty():
		var id = ready.pop_back()
		out.append(_by_id[id])
		for b in next[id]:
			waits[b] -= 1
			if waits[b] == 0:
				ready.append(b)
	return out


func make_yield(n: Dictionary) -> float:
	return 1.0 + (fx("yield:" + KINDS[n.kind].skill) if n.kind != "lodge" else fx("coffer"))


## Works out every rate. Goods are dealt forward along the lines, then whatever could not
## be used is taken back, and buildings that came up short ask for less next time round.
func solve() -> void:
	dirty = false
	stamp += 1
	lanes = find_lanes()
	_pass()
	var served := 0.0
	for n in nodes:
		if n.kind == "tavern":
			for key in got_in[n.id]:
				served += got_in[n.id][key] * Data.CHEER[key]
	cheer = served * (1.0 + fx("cheer"))
	var b := CHEER_MAX * minf(1.0, cheer / (CHEER_EACH * maxi(1, mouths()))) * (1.0 + fx("cheer") * 0.5)
	if not is_equal_approx(b, cheer_bonus):
		cheer_bonus = b
		_pass()
	_tally()


func _pass() -> void:
	var order := _order()
	var outl := {}
	var lim := {}
	var sp := {}
	for k in SKILLS:
		sp[k] = speed(k)
	full = {}
	met = {}
	var fav := {}       # id -> {good: rate} handed over by neighbours the round before
	var gives := {}     # id -> its lanes
	for l in lanes:
		gives.get_or_add(l.a, []).append(l)
	for n in order:
		outl[n.id] = []
		var kd: Dictionary = KINDS[n.kind]
		var c: float = 1.0 if kd.has("free") else power(n.kind, n.tier) * sp[kd.skill]
		if kd.mode == "craft":
			c /= RECIPES[n.recipe].time
		elif kd.mode != "home":
			c *= kd.cap * (1.0 + fx("cap") if kd.mode == "market" else 1.0)
		full[n.id] = c
		lim[n.id] = c
	for l in links:
		outl[l.a].append(l)
	var rounds := 1 if links.is_empty() and lanes.is_empty() else 14
	for turn in rounds:
		var got := {}     # id -> {key: rate}
		var load_ := {}   # id -> items (or weight) taken so far, for buildings with one shared limit
		var boost := {}
		var fresh := {}   # what neighbours hand over this round
		var handed := {}  # id -> how much of its own make went next door
		carry = {}
		run = {}
		for l in lanes:
			l.rate = 0.0
		for n in order:
			got[n.id] = {}
			load_[n.id] = 0.0
			fresh[n.id] = {}
		# forward
		for n in order:
			var mode: String = KINDS[n.kind].mode
			var push := {}
			if not mode in ["home", "market", "hub"]:
				met[n.id] = _met(n, got[n.id] if mode == "craft" else {}, fav.get(n.id, {}))
				boost[n.id] = bonus(n)
			if mode == "craft":
				var rc: Dictionary = RECIPES[n.recipe]
				var r: float = full[n.id] * boost[n.id]
				for i in rc.in:
					r = minf(r, got[n.id].get(i, 0.0) / rc.in[i])
				run[n.id] = r
				push[rc.out] = r * make_yield(n)
				if gives.has(n.id):
					handed[n.id] = _hand_over(push[rc.out] * (1.0 if outl[n.id].is_empty() else NEXT_DOOR), gives[n.id], got, fresh)
					push[rc.out] -= handed[n.id]
			elif mode in ["finish", "hub"]:
				for key in got[n.id]:
					push[_through(n, key)] = push.get(_through(n, key), 0.0) + got[n.id][key]
			for key in push:
				var over := _deal(push[key], key, outl[n.id], got, load_, lim)
				if gives.has(n.id) and over > 1e-9:  # the lines are full, so the rest goes next door
					handed[n.id] += _hand_over(over, gives[n.id], got, fresh)
		# backward
		var used := {}    # id -> {key: share of what arrived that was used}
		for oi in range(order.size() - 1, -1, -1):
			var n: Dictionary = order[oi]
			var mode: String = KINDS[n.kind].mode
			var sent := {}
			var took := {}
			for l in outl[n.id]:
				if carry.has(l.id):
					for key in carry[l.id]:
						sent[key] = sent.get(key, 0.0) + carry[l.id][key]
						carry[l.id][key] *= used[l.b].get(key, 1.0)
						took[key] = took.get(key, 0.0) + carry[l.id][key]
			used[n.id] = {}
			if mode == "craft":
				var rc: Dictionary = RECIPES[n.recipe]
				var r: float = run[n.id]
				if n.kind != "lodge":
					r = minf(r, (took.get(rc.out, 0.0) + handed.get(n.id, 0.0)) / make_yield(n))
				run[n.id] = r
				for key in got[n.id]:
					if rc.in.has(key):
						used[n.id][key] = clampf(r * rc.in[key] / maxf(1e-12, got[n.id][key]), 0.0, 1.0)
			elif mode in ["finish", "hub"]:
				var t := 0.0
				for key in got[n.id]:
					var nk := _through(n, key)
					var offered := 0.0
					for k2 in got[n.id]:
						if _through(n, k2) == nk:
							offered += got[n.id][k2]
					var share := clampf(took.get(nk, 0.0) / maxf(1e-12, offered), 0.0, 1.0)
					used[n.id][key] = share
					t += got[n.id][key] * share
				run[n.id] = t
			elif mode == "home":
				met[n.id] = _met(n, got[n.id], {})
				run[n.id] = full[n.id] * met[n.id].values().reduce(func(x, y): return x + y, 0.0) / met[n.id].size()
			else:
				run[n.id] = load_[n.id]
			for key in got[n.id]:
				got[n.id][key] *= used[n.id].get(key, 1.0)
			var most: float = full[n.id] * boost.get(n.id, 1.0)
			var floor_ := 0.05 if turn < rounds - 4 else 0.0
			lim[n.id] = minf(most, maxf(run[n.id] * (1.2 if turn < rounds - 4 else 1.001), most * floor_))
			if turn == rounds - 1:
				full[n.id] = most
		got_in = got
		fav = fresh
	for n in nodes:
		if KINDS[n.kind].mode != "home":
			met[n.id] = _met(n, got_in[n.id] if KINDS[n.kind].mode == "craft" else {}, fav[n.id])
	_explain(outl)


## How much of a wanted good a building of this size gets through in a second.
func need(n: Dictionary, item: String) -> float:
	return wants(n)[item] * (full[n.id] if n.kind == "cottage" else power(n.kind, n.tier))


func _met(n: Dictionary, by_line: Dictionary, by_hand: Dictionary) -> Dictionary:
	var out := {}
	for g in wants(n):
		out[g] = minf(1.0, (by_line.get(g, 0.0) + by_hand.get(g, 0.0)) / need(n, g))
	return out


## Neighbours take what they need of what is set aside for them. Returns how much that was.
func _hand_over(amount: float, to: Array, got: Dictionary, fresh: Dictionary) -> float:
	var left := amount
	var open := to
	for turn in 4:
		if left <= 1e-9 or open.is_empty():
			break
		var share := left / open.size()
		var still := []
		for l in open:
			var b: Dictionary = _by_id[l.b]
			var box: Dictionary = got[b.id] if b.kind == "cottage" else fresh[b.id]
			var room: float = need(b, l.item) - box.get(l.item, 0.0)
			var take := clampf(share, 0.0, maxf(0.0, room))
			left -= take
			l.rate += take
			box[l.item] = box.get(l.item, 0.0) + take
			if room > share:
				still.append(l)
		open = still
	return amount - left


## Shares goods out among the lines. Returns what none of them had room for.
func _deal(amount: float, key: String, out_links: Array, got: Dictionary, load_: Dictionary, lim: Dictionary) -> float:
	var left := amount
	var k := split_key(key)
	var open := out_links.filter(func(l): return accepts(_by_id[l.b], key))
	for turn in 4:
		if left <= 1e-9 or open.is_empty():
			break
		var share := left / open.size()
		var still := []
		for l in open:
			var b: Dictionary = _by_id[l.b]
			var mode: String = KINDS[b.kind].mode
			var room := 0.0
			if mode == "craft":
				var most: float = RECIPES[b.recipe].in[k[0]] * lim[b.id] if RECIPES[b.recipe].in.has(k[0]) else need(b, k[0])
				room = most - got[b.id].get(key, 0.0)
			elif mode == "home":
				room = need(b, k[0]) - got[b.id].get(key, 0.0)
			elif mode == "market":
				room = (lim[b.id] - load_[b.id]) / k[3]
			else:
				room = lim[b.id] - load_[b.id]
			var take := clampf(share, 0.0, maxf(0.0, room))
			if take > 0.0:
				left -= take
				got[b.id][key] = got[b.id].get(key, 0.0) + take
				load_[b.id] += take * (k[3] if mode == "market" else 1.0)
				if not carry.has(l.id):
					carry[l.id] = {}
				carry[l.id][key] = carry[l.id].get(key, 0.0) + take
			if room > share:
				still.append(l)
		open = still
	return left


func _explain(outl: Dictionary) -> void:
	why = {}
	for n in nodes:
		var kd: Dictionary = KINDS[n.kind]
		var w := ""
		if run[n.id] < full[n.id] * 0.97 or full[n.id] <= 0.0:
			if has_out(n) and outl[n.id].is_empty() and not lanes.any(func(l): return l.a == n.id):
				w = "not joined"
			elif kd.mode == "craft" and outl[n.id].is_empty() and RECIPES[n.recipe].in.is_empty():
				w = "helping out"
			elif kd.mode == "home":
				for g in met[n.id]:
					if met[n.id][g] < 0.95:
						w = "wants " + str(ITEMS[g][0]).to_lower()
						break
			else:
				if kd.mode == "craft":
					var least := INF
					for i in RECIPES[n.recipe].in:
						var f: float = got_in[n.id].get(i, 0.0) / (RECIPES[n.recipe].in[i] * full[n.id])
						if not _arrives(n, i):
							f = -1.0
						if f < least:
							least = f
							w = ("needs " if f < 0.0 else "low: ") + str(ITEMS[i][0]).to_lower()
					if w.begins_with("low") and _backed(n, outl):
						w = "backed up"
					if w == "":
						w = "backed up"
				else:
					w = "room for more" if feeders(n) > 0 else "no goods in"
		why[n.id] = w


func _arrives(n: Dictionary, item: String) -> bool:
	for l in links:
		if l.b == n.id and offers(_by_id[l.a]).has(item):
			return true
	return false


## True when everything a building feeds is already at its limit.
func _backed(n: Dictionary, outl: Dictionary) -> bool:
	if not has_out(n):
		return false
	for l in outl[n.id]:
		if run[l.b] < full[l.b] * 0.97:
			return false
	return true


func pay_each(n: Dictionary, key: String) -> float:
	return split_key(key)[2] * KINDS[n.kind].pay * bonus(n) * (1.0 + fx("pay"))


func _tally() -> void:
	rate = 0.0
	study = 0.0
	sold = {}
	xp_rate = {}
	for k in SKILLS:
		xp_rate[k] = 0.0
	for n in nodes:
		var kd: Dictionary = KINDS[n.kind]
		var gain := 0.0
		match kd.mode:
			"craft":
				gain = run[n.id] * RECIPES[n.recipe].time * (1.0 + RECIPES[n.recipe].lv / 20.0)
			"market":
				for key in got_in[n.id]:
					var r: float = got_in[n.id][key]
					var k := split_key(key)
					rate += r * pay_each(n, key)
					sold[k[0]] = sold.get(k[0], 0.0) + r
					gain += r * k[3] / kd.cap * (1.0 + log(k[2]) / 3.0)
			"home":
				for key in got_in[n.id]:
					rate += got_in[n.id][key] * pay_each(n, key)
					sold[key] = sold.get(key, 0.0) + got_in[n.id][key]
				gain = run[n.id] * (1.0 + HOMES[n.recipe].lv / 20.0)
			"study":
				for key in got_in[n.id]:
					study += got_in[n.id][key] * lesson(key)
					gain += got_in[n.id][key] / kd.cap * (1.0 + log(split_key(key)[2]) / 4.0)
			"finish":
				for key in got_in[n.id]:
					gain += got_in[n.id][key] / kd.cap * (1.0 + log(split_key(key)[2]) / 4.0)
			"tavern":
				for key in got_in[n.id]:
					gain += got_in[n.id][key] / kd.cap * (1.0 + Data.CHEER[key] * 0.4)
		# output doubles with a tier, practice comes slower
		gain *= sqrt(n.tier) / power(n.kind, n.tier)
		xp_rate[kd.skill] += gain * PRACTICE * XP_SHARE.get(kd.skill, 1.0)
	learn_bonus = learning(study)
	for k in xp_rate:
		xp_rate[k] *= lerpf(4.0, 1.0, minf(1.0, level(k) / float(BEGINNER)))
		xp_rate[k] *= 1.0 + fx("xp") + fx("xp:" + k) + learn_bonus
	var teach := fx("teach")
	if teach > 0.0:
		for k in ["mining", "forging"]:
			xp_rate[k] += xp_rate.uploading * teach


## What that much study adds to the XP of every skill.
func learning(amount: float) -> float:
	return LEARN * log(1.0 + amount * 10.0) / log(10.0) * (1.0 + fx("insight"))


# ---------------- time ----------------

func step(dt: float) -> void:
	if dirty:
		solve()
	_accrue(dt)


func _accrue(dt: float) -> void:
	played += dt
	credits += rate * dt
	if haste > 0.0:
		haste = maxf(0.0, haste - dt)
		if haste == 0.0:
			dirty = true
	for n in nodes:
		var r: float = run.get(n.id, 0.0)
		if r <= 0.0:
			continue
		n.made += r * dt * (make_yield(n) if KINDS[n.kind].mode == "craft" else 1.0)
		if n.kind == "lodge":
			var c: String = RECIPES[n.recipe].out
			var before := int(coffers[c])
			coffers[c] += r * dt * make_yield(n)
			if int(coffers[c]) > before:
				events.append({"k": "coffer", "id": c})
	for o in orders:
		if o.got < o.need and sold.has(o.item):
			o.got = minf(o.need, o.got + sold[o.item] * dt)
			if o.got >= o.need:
				events.append({"k": "order", "item": o.item})
	for k in SKILLS:
		if xp_rate.get(k, 0.0) > 0.0:
			_gain_xp(k, xp_rate[k] * dt)
	for r in RELICS:
		if RELICS[r].has("from") and not relics.has(r):
			var work: float = xp_rate.get(RELICS[r].from, 0.0) * dt * (1.0 + fx("find"))
			if rng.randf() < 1.0 - exp(-work / RELICS[r].one_in):
				_find(r)


func _find(r: String) -> void:
	relics[r] = true
	events.append({"k": "relic", "id": r})


## Jumps ahead. Rates are refreshed as levels rise, so long jumps stay honest.
func advance(seconds: float, longest := 900.0) -> void:
	var left := seconds
	# the year sim asks for long strides; play never does
	var chunk := clampf(seconds / 100.0, 1.0, longest) if longest <= 900.0 else longest
	while left > 1e-6:
		if dirty:
			solve()
		var dt := minf(left, chunk)
		if haste > 0.0:
			dt = minf(dt, haste)
		left -= dt
		_accrue(dt)


## Applies time away, capped. Returns a summary for the welcome-back card.
func offline(seconds: float) -> Dictionary:
	var t := clampf(seconds, 0.0, OFFLINE_CAP)
	var c0 := credits
	var lv0 := _lv.duplicate()
	var had := relics.keys()
	var b0 := _coffer_count()
	advance(t)
	events.clear()
	var ups := {}
	for k in SKILLS:
		if _lv[k] > lv0[k]:
			ups[k] = [lv0[k], _lv[k]]
	return {"away": seconds, "counted": t, "credits": credits - c0, "levels": ups, "coffers": _coffer_count() - b0,
		"orders": orders.filter(func(o): return o.got >= o.need).size(),
		"relics": relics.keys().filter(func(r): return not had.has(r))}


# ---------------- orders and coffers ----------------

func fill_orders() -> void:
	while orders.size() < ORDERS:
		orders.append(_new_order())


func _new_order() -> Dictionary:
	var can := []
	for r in RECIPES:
		var rc: Dictionary = RECIPES[r]
		if recipe_open(r) and not rc.in.is_empty() and rc.kind != "lodge" and r != "charcoal" and not orders.any(func(o): return o.item == rc.out) and _can_make(rc.out):
			can.append(r)
	# lean towards what was opened lately
	can.sort_custom(func(a, b): return ITEMS[RECIPES[a].out][1] < ITEMS[RECIPES[b].out][1])
	var id: String = "copper" if can.is_empty() else can[int(can.size() * sqrt(rng.randf()) * 0.999)]
	var rc: Dictionary = RECIPES[id]
	var need: float = rng.randf_range(400, 1400) / rc.time * (1.0 + total_level() / 80.0)
	need = maxf(need, sold.get(rc.out, 0.0) * rng.randf_range(900, 2700))
	need = maxf(5.0, snappedf(need, maxf(5.0, pow(10.0, floorf(log(need) / log(10.0)) - 1.0))))
	if orders_done == 0 and orders.is_empty():
		need = 40.0  # the very first one is done within minutes
	var c := ""
	if rng.randf() < 0.45 or orders_done < 3:
		c = "coffer3" if total_level() > 420 and rng.randf() < 0.15 else "coffer2" if total_level() > 180 and rng.randf() < 0.3 else "coffer1"
	return {"item": rc.out, "need": need, "got": 0.0, "gold": floorf(need * ITEMS[rc.out][1] * rng.randf_range(0.6, 1.4)), "coffer": c}


## True when every step towards a good is open.
func _can_make(item: String, depth := 0) -> bool:
	if depth > 12:
		return false
	for r in RECIPES:
		if RECIPES[r].out == item and recipe_open(r):
			if RECIPES[r].in.keys().all(func(i): return _can_make(i, depth + 1)):
				return true
	return false


func claim(i: int) -> Dictionary:
	var o: Dictionary = orders[i]
	if o.got < o.need:
		return {}
	credits += o.gold
	if o.coffer != "":
		coffers[o.coffer] += 1.0
	orders_done += 1
	orders.remove_at(i)
	orders.insert(i, _new_order())
	return o


func swap_order(i: int) -> void:
	orders.remove_at(i)
	orders.insert(i, _new_order())


func _coffer_count() -> int:
	var t := 0
	for k in coffers:
		t += int(coffers[k])
	return t


func odds(id: String) -> Array:
	var total := 0.0
	var out := []
	for row in Data.COFFERS[id].table:
		var w: float = row[0] * (1.0 + fx("find") if row[1] == "relic" else 1.0)
		out.append(w)
		total += w
	return out.map(func(w): return w / total)


## Opens one. Returns {what, amount, id} or {} when there is none.
func open_coffer(id: String) -> Dictionary:
	if coffers[id] < 1.0:
		return {}
	coffers[id] -= 1.0
	opened[id] += 1
	var p := odds(id)
	var x := rng.randf()
	var i := 0
	while i < p.size() - 1 and x > p[i]:
		x -= p[i]
		i += 1
	var box: Dictionary = Data.COFFERS[id]
	var row: Array = box.table[i]
	match row[1]:
		"lesson":
			var busy := SKILLS.keys().filter(func(k): return xp_rate.get(k, 0.0) > 0.0 and level(k) < MAX_LV)
			if not busy.is_empty():
				var sk: String = busy[rng.randi() % busy.size()]
				var s: float = box.lesson * xp_rate[sk] * rng.randf_range(0.6, 1.4)
				_gain_xp(sk, s)
				return {"what": "lesson", "amount": s, "id": sk}
		"haste":
			haste = minf(HASTE_MAX, haste + row[2])
			dirty = true
			return {"what": "haste", "amount": float(row[2])}
	if row[1] != "relic":
		var g: float = box.worth * (row[2] if row[1] == "gold" else 1.0) * rng.randf_range(0.6, 1.4)
		credits += g
		return {"what": "gold", "amount": g}
	var of_tier := RELICS.keys().filter(func(r): return RELICS[r].tier == row[2])
	var r: String = of_tier[rng.randi() % of_tier.size()]
	if relics.has(r):
		var g: float = box.worth * 3.0 * row[2]
		credits += g
		return {"what": "again", "amount": g, "id": r}
	relics[r] = true
	return {"what": "relic", "amount": 1.0, "id": r}


## Opens every one of a kind and adds up what was inside.
func open_all(id: String) -> Dictionary:
	var sum := {"what": "all", "n": 0, "gold": 0.0, "lessons": 0, "haste": 0.0, "relics": []}
	while coffers[id] >= 1.0:
		var got := open_coffer(id)
		sum.n += 1
		match got.what:
			"gold", "again":
				sum.gold += got.amount
			"lesson":
				sum.lessons += 1
			"haste":
				sum.haste += got.amount
			"relic":
				sum.relics.append(got.id)
	return sum


# ---------------- the planner ----------------

func recipe_for(item: String) -> String:
	var best := ""
	for r in RECIPES:
		if RECIPES[r].out == item and (best == "" or (not recipe_open(best) and recipe_open(r))):
			best = r
	return best


## What it takes to make `per_min` of a good each minute at today's speeds.
## Returns rows {recipe, runs, tier, have, depth}, the good itself first.
func plan(item: String, per_min: float) -> Array:
	var runs := {}
	var depth := {}
	_plan_into(item, per_min / 60.0, 0, runs, depth)
	var rows := []
	for r in runs:
		var kind: String = RECIPES[r].kind
		var each: float = speed(KINDS[kind].skill) / RECIPES[r].time
		var have := 0
		for n in nodes:
			if n.recipe == r:
				have = maxi(have, n.tier)
		rows.append({"recipe": r, "runs": runs[r], "tier": tier_for(kind, runs[r] / each), "have": have, "depth": depth[r]})
	rows.sort_custom(func(a, b): return a.depth < b.depth)
	return rows


func _plan_into(item: String, per_s: float, d: int, runs: Dictionary, depth: Dictionary) -> void:
	var r := recipe_for(item)
	if r == "" or d > 12:
		return
	var x := per_s / (1.0 + fx("yield:" + KINDS[RECIPES[r].kind].skill))
	runs[r] = runs.get(r, 0.0) + x
	depth[r] = maxi(depth.get(r, 0), d)
	for i in RECIPES[r].in:
		_plan_into(i, x * RECIPES[r].in[i], d + 1, runs, depth)


func plan_block(rows: Array) -> String:
	for w in rows:
		if not recipe_open(w.recipe):
			var kd: Dictionary = KINDS[RECIPES[w.recipe].kind]
			return "%s needs %s level %d." % [recipe_name(w.recipe), SKILLS[kd.skill].name, maxi(RECIPES[w.recipe].lv, kd.lv)]
		if w.tier > MAX_TIER:
			return "Too much for one works. Ask for less."
	return ""


## Price of raising the whole plan from scratch, its market included.
func plan_cost(rows: Array, per_min: float, shop := "uplink") -> float:
	var all := rows.map(func(w): return [RECIPES[w.recipe].kind, w.tier])
	if not Data.COFFERS.has(RECIPES[rows[0].recipe].out):
		all.append([shop, shop_tier(rows, per_min, shop)])
	var seen := {}
	var total := 0.0
	for a in all:
		total += cost(a[0], seen.get(a[0], 0))
		seen[a[0]] = seen.get(a[0], 0) + 1
		for t in range(1, a[1]):
			total += grow_cost(a[0], t)
	return total


## How big a market (or library, or tavern) has to be to take it all.
func shop_tier(rows: Array, per_min: float, shop := "uplink") -> int:
	var w: float = split_key(RECIPES[rows[0].recipe].out)[3] if shop == "uplink" else 1.0
	var each: float = KINDS[shop].cap * speed(KINDS[shop].skill) * (1.0 + fx("cap") if shop == "uplink" else 1.0)
	return tier_for(shop, per_min / 60.0 * w / each)


## Raises the plan in columns, left to right, and joins it up. Evening out the lines is
## left to the player.
func build_plan(item: String, per_min: float, at: Vector2, shop := "uplink") -> String:
	var rows := plan(item, per_min)
	var err := plan_block(rows)
	if err != "":
		return err
	if credits < plan_cost(rows, per_min, shop):
		return "Not enough gold yet."
	var deep := 0
	for w in rows:
		deep = maxi(deep, w.depth)
	var tall := {}
	var placed := {}
	var tier := shop_tier(rows, per_min, shop)
	for w in rows:
		placed[w.recipe] = _raise(RECIPES[w.recipe].kind, w.tier, w.recipe, at, deep - w.depth, tall)
	for w in rows:
		for i in RECIPES[w.recipe].in:
			_join(placed[recipe_for(i)], placed[w.recipe])
	if not Data.COFFERS.has(item):
		_join(placed[rows[0].recipe], _raise(shop, tier, "", at, deep + 1, tall))
	return ""


func _raise(kind: String, tier: int, recipe: String, at: Vector2, col: int, tall: Dictionary) -> Dictionary:
	credits -= cost(kind)
	var n := add_node(kind, at + Vector2(col * 400, tall.get(col, 0.0)))
	tall[col] = tall.get(col, 0.0) + 200.0
	if recipe != "":
		n.recipe = recipe
	while n.tier < tier:
		credits -= grow_cost(kind, n.tier)
		n.tier += 1
	return n


func _join(a: Dictionary, b: Dictionary) -> void:
	if can_link(a, b) == "":
		link(a, b)


# ---------------- saving ----------------

func to_dict() -> Dictionary:
	var ns := []
	for n in nodes:
		ns.append({"id": n.id, "kind": n.kind, "x": n.pos.x, "y": n.pos.y, "recipe": n.recipe, "tier": n.tier, "made": n.made})
	return {"v": 4, "nodes": ns, "links": links.duplicate(true), "xp": xp.duplicate(),
		"kept": kept.keys(), "guide": guide, "relics": relics.keys(), "slotted": slotted.duplicate(), "credits": credits,
		"played": played, "next_id": _next_id, "haste": haste,
		"coffers": coffers.duplicate(), "opened": opened.duplicate(), "orders": orders.duplicate(true), "orders_done": orders_done}


## Fills a fresh works from a save. Anything unknown is skipped.
## JSON turns every number into a float, so whole numbers are cast back.
func from_dict(d: Dictionary) -> void:
	var old := int(d.get("v", 1)) < 3
	for n in d.get("nodes", []):
		if KINDS.has(n.kind):
			var m := {"id": int(n.id), "kind": n.kind, "pos": Vector2(n.x, n.y), "recipe": str(n.get("recipe", "")), "tier": int(n.get("tier", 1)), "made": float(n.get("made", 0.0))}
			var rs := recipes_of(n.kind)
			if not rs.has(m.recipe):
				m.recipe = rs[0] if not rs.is_empty() else ""
			if old and m.tier > 1:  # a tier used to add one building's work, now it doubles
				m.tier = tier_for("", m.tier)
			nodes.append(m)
			_by_id[m.id] = m
	for l in d.get("links", []):
		if _by_id.has(int(l.a)) and _by_id.has(int(l.b)):
			links.append({"id": int(l.id), "a": int(l.a), "b": int(l.b)})
	for k in SKILLS:
		xp[k] = float(d.get("xp", {}).get(k, 0.0))
		_relevel(k)
	credits = float(d.get("credits", 0.0))
	guide = int(d.get("guide", -1))
	if int(d.get("v", 1)) < 4 and guide > 1:
		guide = -1  # the old tutorial went another way from here
	for t in d.get("kept", []) + d.get("lore", []) + d.get("techs", []):
		var id: String = Data.OLD_LORE.get(t, t)
		if Data.PERKS.has(perk_skill(id)) and not has_perk(id):
			kept[id] = true
	if old:
		credits += _refund(d)
	for r in d.get("relics", []):
		if RELICS.has(r):
			relics[r] = true
	for r in d.get("slotted", []):
		if relics.has(r):
			slotted.append(r)
	for k in coffers:
		coffers[k] = float(d.get("coffers", {}).get(k, 0.0))
		opened[k] = int(d.get("opened", {}).get(k, 0))
	orders.clear()
	for o in d.get("orders", []):
		if ITEMS.has(o.item):
			orders.append({"item": o.item, "need": float(o.need), "got": float(o.got), "gold": float(o.gold), "coffer": str(o.coffer)})
	orders_done = int(d.get("orders_done", 0))
	haste = float(d.get("haste", 0.0))
	played = float(d.get("played", 0.0))
	_next_id = int(d.get("next_id", 1))
	for n in nodes:
		_next_id = maxi(_next_id, n.id + 1)
	for l in links:
		_next_id = maxi(_next_id, l.id + 1)
	refresh_fx()
	fill_orders()
	if int(d.get("v", 1)) < 4:
		# paired lines are gone: a day and a half of takings to settle in with
		solve()
		credits += floorf(rate * 129600.0)


## Gold back for what 1.4 took away: hired hands, lore that levels now give, and insight.
func _refund(d: Dictionary) -> float:
	var back := float(d.get("insight", 0.0)) * 10.0
	for i in int(d.get("cells_bought", 0)):
		back += 2.0e4 * pow(1.9, i)
	for id in d.get("lore", []):
		if Data.PERKS.has(perk_skill(id)) and not kept.has(id):
			back += 600.0 * pow(10.0, Data.PERK_LV[int(id.right(1))] / 9.0)
	return floorf(back)
