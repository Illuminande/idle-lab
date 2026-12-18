extends RefCounted
## Pure lab logic: machines, wires and the goods flowing between them. No drawing here,
## so the balance sim and tests can run it without a screen.

const KINDS := {
	"vein": {"name": "Data Vein", "in": "", "out": "data", "cost": 15.0, "skill": "mining",
		"info": "Mines 1 data every second."},
	"forge": {"name": "Chip Forge", "in": "data", "out": "chip", "cost": 40.0, "skill": "forging",
		"info": "Turns 2 data into 1 chip every 2s. Wire 2+ veins in for Resonance: 1.5x speed."},
	"uplink": {"name": "Uplink", "in": "chip", "out": "", "cost": 60.0, "skill": "uploading",
		"info": "Uploads 1 chip a second for 10 credits. Wire 2+ forges in for Resonance: 2x credits."},
}
## One entry per skill. Adding a skill means adding it here plus a machine that uses it.
const SKILLS := {
	"mining": {"name": "Mining", "kind": "vein", "xp": 1.0},
	"forging": {"name": "Forging", "kind": "forge", "xp": 2.5},
	"uploading": {"name": "Uploading", "kind": "uplink", "xp": 2.5},
}
const MAX_LV := 99
const XP_BASE := 80.0        # xp from level 1 to 2
const XP_GROWTH := 1.17      # each level needs this much more than the last
const LV_SPEED := 0.01       # machines of a skill run 1% faster per level
const POWER_START := 5
const POWER_EVERY := 6       # +1 power cell per this many levels gained, all skills together
const OVERCLOCK_EFF := 0.5   # cells past one per machine count for half
const MAX_POWER_SPEED := 2.0
const ITEM_NAME := {"data": "Data", "chip": "Chips"}
const VEIN_TIME := 1.0
const FORGE_TIME := 2.0
const UPLINK_TIME := 1.0
const FORGE_NEED := 2
const CHIP_VALUE := 10.0
const BUF_CAP := 12
const PACKET_SPEED := 340.0
const COST_GROWTH := 2.0
const SCRAP_REFUND := 0.5
const NODE_SIZE := Vector2(250, 128)

var nodes: Array = []    # {id, kind, pos, buf, prog, rr}
var links: Array = []    # {id, a, b}
var packets: Array = []  # {link, to, t, len, item}
var xp := {}             # skill -> total xp
var cells := {}          # skill -> power cells assigned
var credits := 0.0
var rate := 0.0
var bought := {"vein": 0, "forge": 0, "uplink": 0}
var events: Array = []   # for the view, cleared by it
var _by_id := {}
var _next_id := 1
var _rate_acc := 0.0
var _rate_t := 0.0


func _init() -> void:
	for k in SKILLS:
		xp[k] = 0.0
		cells[k] = 0


## The opening lab: one of everything, unwired, with one spare power cell.
func start() -> void:
	add_node("vein", Vector2(30, 330))
	add_node("vein", Vector2(30, 600))
	add_node("forge", Vector2(420, 460))
	add_node("uplink", Vector2(220, 820))
	cells.mining = 2
	cells.forging = 1
	cells.uploading = 1


func add_node(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next_id, "kind": kind, "pos": pos, "buf": 0, "prog": 0.0, "rr": 0}
	_next_id += 1
	nodes.append(n)
	_by_id[n.id] = n
	return n


## "a Data Vein", "an Uplink".
static func a_name(kind: String) -> String:
	var nm: String = KINDS[kind].name
	return ("an " if nm[0] in "AEIOU" else "a ") + nm


func node_by_id(id: int):
	return _by_id.get(id)


func count(kind: String) -> int:
	var c := 0
	for n in nodes:
		if n.kind == kind:
			c += 1
	return c


# ---------------- skills ----------------

static func xp_for(lv: int) -> float:
	return round(XP_BASE * (pow(XP_GROWTH, lv - 1) - 1.0) / (XP_GROWTH - 1.0))


func level(skill: String) -> int:
	var lv := 1
	while lv < MAX_LV and xp[skill] >= xp_for(lv + 1):
		lv += 1
	return lv


## How far into the current level, 0..1.
func level_progress(skill: String) -> float:
	var lv := level(skill)
	if lv >= MAX_LV:
		return 1.0
	return clampf((xp[skill] - xp_for(lv)) / (xp_for(lv + 1) - xp_for(lv)), 0.0, 1.0)


func _gain_xp(skill: String, amount: float) -> void:
	var lv := level(skill)
	var p0 := power_total()
	xp[skill] += amount
	if xp[skill] >= xp_for(lv + 1) and lv < MAX_LV:
		events.append({"k": "level", "skill": skill, "lv": level(skill), "power": power_total() - p0})


# ---------------- power ----------------

func _levels_gained() -> int:
	var gained := 0
	for k in SKILLS:
		gained += level(k) - 1
	return gained


@warning_ignore("integer_division")
func power_total() -> int:
	return POWER_START + _levels_gained() / POWER_EVERY


func levels_to_power() -> int:
	return POWER_EVERY - _levels_gained() % POWER_EVERY


func power_spare() -> int:
	var used := 0
	for k in cells:
		used += cells[k]
	return power_total() - used


## The most cells a skill can use before extra ones do nothing.
func cell_cap(skill: String) -> int:
	return int(count(SKILLS[skill].kind) * (1.0 + (MAX_POWER_SPEED - 1.0) / OVERCLOCK_EFF))


## One cell per machine is full speed; fewer slows the skill, more overclocks it.
func power_speed(skill: String) -> float:
	var c := count(SKILLS[skill].kind)
	if c == 0:
		return 0.0
	var x: float = float(cells[skill]) / c
	return x if x <= 1.0 else minf(MAX_POWER_SPEED, 1.0 + (x - 1.0) * OVERCLOCK_EFF)


func speed(skill: String) -> float:
	return power_speed(skill) * (1.0 + LV_SPEED * (level(skill) - 1))


## Moves one cell in (+1) or out (-1). Returns "" or why it couldn't.
func shift_power(skill: String, by: int) -> String:
	if by > 0:
		if power_spare() <= 0:
			return "No spare power. Take a cell from another skill first."
		if cells[skill] >= cell_cap(skill):
			return "%s is already at full overclock." % SKILLS[skill].name
	elif cells[skill] <= 0:
		return "%s has no power to take." % SKILLS[skill].name
	cells[skill] += by
	return ""


# ---------------- building ----------------

## The first of a kind is free when you own none, so scrapping can't strand you.
func cost(kind: String) -> float:
	if count(kind) == 0:
		return 0.0
	return round(KINDS[kind].cost * pow(COST_GROWTH, bought[kind]))


func buy(kind: String, pos: Vector2):
	var c := cost(kind)
	if credits < c:
		return null
	credits -= c
	if c > 0:
		bought[kind] += 1
	var n := add_node(kind, pos)
	var sk: String = KINDS[kind].skill
	if power_spare() > 0 and power_speed(sk) < 1.0:
		cells[sk] += 1
	return n


## Scrapping refunds half of what the last one of this kind cost.
func scrap(n: Dictionary) -> float:
	var refund := 0.0
	if bought[n.kind] > 0:
		bought[n.kind] -= 1
		refund = round(KINDS[n.kind].cost * pow(COST_GROWTH, bought[n.kind]) * SCRAP_REFUND)
		credits += refund
	var gone := []
	for l in links:
		if l.a == n.id or l.b == n.id:
			gone.append(l.id)
	for id in gone:
		unlink(id)
	nodes.erase(n)
	_by_id.erase(n.id)
	var sk: String = KINDS[n.kind].skill
	cells[sk] = mini(cells[sk], cell_cap(sk))
	return refund


func out_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(NODE_SIZE.x, NODE_SIZE.y * 0.5)


func in_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(0, NODE_SIZE.y * 0.5)


## Returns "" when the wire is allowed, otherwise the reason it isn't.
func can_link(a: Dictionary, b: Dictionary) -> String:
	if a == b:
		return "A machine can't wire into itself."
	var out: String = KINDS[a.kind].out
	var want: String = KINDS[b.kind].in
	if out == "":
		return "Uplinks only take things in."
	if want == "":
		return "Veins don't take anything in."
	if out != want:
		return "%s can't go into %s." % [ITEM_NAME[out], a_name(b.kind)]
	for l in links:
		if l.a == a.id and l.b == b.id:
			return "Those are already wired."
	return ""


func link(a: Dictionary, b: Dictionary) -> Dictionary:
	var l := {"id": _next_id, "a": a.id, "b": b.id}
	_next_id += 1
	links.append(l)
	return l


func unlink(id: int) -> void:
	for i in range(links.size() - 1, -1, -1):
		if links[i].id == id:
			links.remove_at(i)
	for i in range(packets.size() - 1, -1, -1):
		if packets[i].link == id:
			packets.remove_at(i)


func link_by_id(id: int):
	for l in links:
		if l.id == id:
			return l
	return null


func feeders(n: Dictionary) -> int:
	var seen := {}
	for l in links:
		if l.b == n.id:
			seen[l.a] = true
	return seen.size()


## Resonance: a machine fed from two or more sources runs hotter. Capped at one step.
func combo(n: Dictionary) -> float:
	if feeders(n) < 2:
		return 1.0
	return 1.5 if n.kind == "forge" else 2.0 if n.kind == "uplink" else 1.0


func _in_flight(target_id: int) -> int:
	var c := 0
	for p in packets:
		if p.to == target_id:
			c += 1
	return c


## Sends one item down the next wire (round robin) whose end still has room.
func _emit(n: Dictionary) -> bool:
	var outs := []
	for l in links:
		if l.a == n.id:
			outs.append(l)
	if outs.is_empty():
		return false
	for i in outs.size():
		var l: Dictionary = outs[(n.rr + i) % outs.size()]
		var b = node_by_id(l.b)
		if b.buf + _in_flight(b.id) < BUF_CAP:
			n.rr = (n.rr + i + 1) % outs.size()
			var length: float = out_port(n).distance_to(in_port(b)) * 1.15 + 40.0
			packets.append({"link": l.id, "to": b.id, "t": 0.0, "len": length, "item": KINDS[n.kind].out})
			return true
	return false


func step(dt: float) -> void:
	var gained := 0.0
	var sp := {}
	for k in SKILLS:
		sp[k] = speed(k)
	for n in nodes:
		var sk: String = KINDS[n.kind].skill
		match n.kind:
			"vein":
				n.prog += dt * sp[sk] / VEIN_TIME
				while n.prog >= 1.0:
					if not _emit(n):
						n.prog = 1.0
						break
					n.prog -= 1.0
					_gain_xp(sk, SKILLS[sk].xp)
			"forge":
				if n.buf >= FORGE_NEED:
					n.prog += dt * sp[sk] * combo(n) / FORGE_TIME
				while n.prog >= 1.0 and n.buf >= FORGE_NEED:
					if not _emit(n):
						n.prog = 1.0
						break
					n.prog -= 1.0
					n.buf -= FORGE_NEED
					_gain_xp(sk, SKILLS[sk].xp)
			"uplink":
				if n.buf > 0:
					n.prog += dt * sp[sk] / UPLINK_TIME
				while n.prog >= 1.0 and n.buf > 0:
					n.prog -= 1.0
					n.buf -= 1
					var v := CHIP_VALUE * combo(n)
					credits += v
					gained += v
					events.append({"k": "credit", "id": n.id, "v": v})
					_gain_xp(sk, SKILLS[sk].xp)
	for i in range(packets.size() - 1, -1, -1):
		var p: Dictionary = packets[i]
		p.t += dt * PACKET_SPEED / p.len
		if p.t < 1.0:
			continue
		packets.remove_at(i)
		var b = node_by_id(p.to)
		if b:
			b.buf = mini(BUF_CAP, b.buf + 1)
	_rate_acc += gained
	_rate_t += dt
	if _rate_t >= 2.0:
		rate = lerpf(rate, _rate_acc / _rate_t, 0.6)
		_rate_acc = 0.0
		_rate_t = 0.0
