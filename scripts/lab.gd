extends RefCounted
## Pure lab logic: machines, wires, skills, power, tech and relics. No drawing here,
## so the balance sim and tests can run it without a screen.
##
## Time moves two ways: step() animates every packet, advance() jumps ahead using the
## steady flow rates (offline gains, test speed-up, the year sim).

const KINDS := {
	"vein": {"name": "Data Vein", "in": "", "out": "data", "cost": 15.0, "skill": "mining",
		"info": "Digs 1 data a second."},
	"forge": {"name": "Chip Forge", "in": "data", "out": "chip", "cost": 40.0, "skill": "forging",
		"info": "Presses 2 data into 1 chip every 2s. Feed it from two veins, then match the wire lengths."},
	"uplink": {"name": "Uplink", "in": "chip", "out": "", "cost": 60.0, "skill": "uploading",
		"info": "Sells 1 chip a second. Feed it from two forges, then match the wire lengths."},
}
## One entry per skill. Adding a skill means adding it here plus a machine that uses it.
const SKILLS := {
	"mining": {"name": "Mining", "kind": "vein", "xp": 1.0},
	"forging": {"name": "Forging", "kind": "forge", "xp": 2.0},
	"uploading": {"name": "Uploading", "kind": "uplink", "xp": 2.4},
}
## Three branches of three. Each needs the one before it, a skill level and credits.
const TECHS := {
	"veins1": {"name": "Softer Seams", "skill": "mining", "lv": 10, "cost": 2.0e3, "needs": "",
		"info": "Data Veins mine 25% faster."},
	"taps": {"name": "Third Port", "skill": "mining", "lv": 35, "cost": 4.0e5, "needs": "veins1",
		"info": "Every machine can have 3 wires out instead of 2. Time to rewire."},
	"veins2": {"name": "Night Shift", "skill": "mining", "lv": 75, "cost": 4.0e8, "needs": "taps",
		"info": "Data Veins mine another 50% faster."},
	"forge1": {"name": "Clean Shoes", "skill": "forging", "lv": 10, "cost": 3.0e3, "needs": "",
		"info": "Chip Forges work 25% faster."},
	"chorus": {"name": "Room for Four", "skill": "forging", "lv": 35, "cost": 6.0e5, "needs": "forge1",
		"info": "Four wires into one machine now count for more than two. Forges run 2.5x, uplinks pay 3x."},
	"forge2": {"name": "Thinner Lines", "skill": "forging", "lv": 75, "cost": 6.0e8, "needs": "chorus",
		"info": "Chip Forges work another 50% faster."},
	"band": {"name": "Repeat Buyers", "skill": "uploading", "lv": 10, "cost": 4.0e3, "needs": "",
		"info": "Chips sell for 25% more."},
	"core": {"name": "Second Meter", "skill": "uploading", "lv": 35, "cost": 8.0e5, "needs": "band",
		"info": "5 more power cells to share out."},
	"golden": {"name": "Paid Up Front", "skill": "uploading", "lv": 75, "cost": 8.0e8, "needs": "core",
		"info": "Chips sell for double."},
}
## Found once each, while that skill works. "one_in" is the chance per item made.
const RELICS := {
	"antenna": {"name": "Missed Call", "skill": "uploading", "one_in": 6.0e5,
		"info": "It rings once and hangs up, so the others call back. Uploading also trains Mining and Forging, for 20% of the XP."},
	"prism": {"name": "Choir Practice", "skill": "mining", "one_in": 3.0e7,
		"info": "Forges fed by two or more wires run another 0.5x faster."},
	"ember": {"name": "Borrowed Extension Lead", "skill": "forging", "one_in": 5.0e7,
		"info": "Overclocking gives full gain instead of half."},
	"fuse": {"name": "I Pass My Neighbour", "skill": "mining", "one_in": 5.0e8,
		"info": "A very small, very loud generator. 8 more power cells."},
}
## Every machine gets a name of its own, so you can tell who is holding up the line.
const NAMES := ["Patience", "Sunday", "Blessing", "Godspower", "Comfort", "Monday", "Precious", "Goodluck",
	"Mercy", "Innocent", "Friday", "Charity", "Emeka", "Peace", "Lucky", "Ngozi", "Wisdom", "Joy", "Tunde",
	"Favour", "Moses", "Bukola", "Endurance", "Gift", "Segun", "Faith", "Saturday", "Amaka", "Justice",
	"Hope", "Ifeanyi", "Promise", "Queen", "Bassey", "Happiness", "Kelechi", "Victory", "Aisha", "Prosper",
	"Glory", "Musa", "Beauty", "Chidi", "Marvellous", "Yetunde", "Success", "Efe", "Grace", "Osaze",
	"Miracle", "Halima", "Destiny", "Uche", "Thankgod", "Folake", "Praise", "Danjuma", "Loveth", "Obinna",
	"Testimony", "Zainab", "Courage", "Kemi", "Onome"]
const ITEM_NAME := {"data": "Data", "chip": "Chips"}

const MAX_LV := 99
const XP_BASE := 80.0        # xp from level 1 to 2
const XP_EARLY := 1.25       # each level needs this much more than the last...
const XP_LATE := 1.128       # ...and this much once past XP_TURN, for a steadier long haul
const XP_TURN := 30
const LV_SPEED := 0.01       # machines of a skill run 1% faster per level
const POWER_START := 5
const POWER_EVERY := 6       # +1 power cell per this many levels gained, all skills together
const CELL_COST := 2.0e4     # the first bought cell; each one after costs more
const CELL_GROWTH := 1.7
const OVERCLOCK_EFF := 0.5   # cells past one per machine count for half
const MAX_POWER_SPEED := 2.0
const SLOT2_LEVELS := 120    # total level that opens the second relic slot

const VEIN_TIME := 1.0
const FORGE_TIME := 2.0
const UPLINK_TIME := 1.0
const FORGE_NEED := 2
const CHIP_VALUE := 10.0
const BUF_CAP := 12
const IN_MAX := 4
const STEP_GAP := 20.0      # wires this close in length land together
const STUB := 34.0           # straight run where a wire leaves or enters
const PACKET_SPEED := 340.0
const COST_GROWTH := 2.0
const SCRAP_REFUND := 0.5
const OFFLINE_CAP := 86400.0
const NODE_SIZE := Vector2(250, 128)

var nodes: Array = []    # {id, kind, pos, buf, prog, rr}
var links: Array = []    # {id, a, b}
var packets: Array = []  # {link, to, t, len, item}
var xp := {}             # skill -> total xp
var cells := {}          # skill -> power cells assigned
var cells_bought := 0
var techs := {}          # tech id -> true
var relics := {}         # relic id -> true once found
var slotted: Array = []  # relic ids in use
var credits := 0.0
var rate := 0.0          # credits per second at the current wiring
var played := 0.0        # seconds of lab time, offline included
var bought := {"vein": 0, "forge": 0, "uplink": 0}
var events: Array = []   # for the view, cleared by it
var rng := RandomNumberGenerator.new()
var matched := false     # the year sim has no layout, so it can call every wire matched
var _lv := {}
var _by_id := {}
var _next_id := 1
var _rate_t := 0.0

static var _xp_table := PackedFloat64Array()


func _init() -> void:
	rng.randomize()
	for k in SKILLS:
		xp[k] = 0.0
		cells[k] = 0
		_lv[k] = 1


## The opening lab: one of everything, unwired, with one spare power cell.
func start() -> void:
	add_node("vein", Vector2(30, 330))
	add_node("vein", Vector2(30, 600))
	add_node("forge", Vector2(420, 560))
	add_node("uplink", Vector2(220, 820))
	cells.mining = 2
	cells.forging = 1
	cells.uploading = 1


func add_node(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next_id, "kind": kind, "pos": pos, "buf": 0, "prog": 0.0, "rr": 0, "name": _new_name(), "made": 0.0}
	_next_id += 1
	nodes.append(n)
	_by_id[n.id] = n
	return n


## A name nobody in the lab has yet.
func _new_name() -> String:
	var free := NAMES.filter(func(x): return not nodes.any(func(n): return n.name == x))
	return (free if not free.is_empty() else NAMES)[rng.randi() % (free.size() if not free.is_empty() else NAMES.size())]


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
	if _xp_table.is_empty():
		_xp_table.resize(MAX_LV + 1)
		var need := XP_BASE
		for i in range(2, MAX_LV + 1):
			_xp_table[i] = _xp_table[i - 1] + round(need)
			need *= XP_EARLY if i <= XP_TURN else XP_LATE
	return _xp_table[clampi(lv, 1, MAX_LV)]


func level(skill: String) -> int:
	return _lv[skill]


func total_level() -> int:
	var t := 0
	for k in _lv:
		t += _lv[k]
	return t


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
		var p0 := power_total()
		var s0 := slot_count()
		_relevel(skill)
		events.append({"k": "level", "skill": skill, "lv": _lv[skill], "power": power_total() - p0, "slot": slot_count() > s0})


## Work done by a skill: xp, the skill link relic, and a chance at that skill's relics.
func _work(skill: String, items: float) -> void:
	var gain: float = items * SKILLS[skill].xp
	_gain_xp(skill, gain)
	if skill == "uploading" and using("antenna"):
		for k in SKILLS:
			if k != skill:
				_gain_xp(k, gain * 0.2)
	for r in RELICS:
		if RELICS[r].skill == skill and not relics.has(r):
			if rng.randf() < 1.0 - exp(-items / RELICS[r].one_in):
				relics[r] = true
				events.append({"k": "relic", "id": r})


# ---------------- tech and relics ----------------

## "" when the tech can be bought now, otherwise what is missing.
func tech_block(id: String) -> String:
	var t: Dictionary = TECHS[id]
	if techs.has(id):
		return "Already researched."
	if t.needs != "" and not techs.has(t.needs):
		return "Research %s first." % TECHS[t.needs].name
	if level(t.skill) < t.lv:
		return "Needs %s level %d." % [SKILLS[t.skill].name, t.lv]
	if credits < t.cost:
		return "Not enough credits yet."
	return ""


func research(id: String) -> String:
	var err := tech_block(id)
	if err == "":
		credits -= TECHS[id].cost
		techs[id] = true
	return err


func slot_count() -> int:
	return 2 if total_level() >= SLOT2_LEVELS else 1


func using(relic: String) -> bool:
	return slotted.has(relic)


## Slots a relic or takes it out. With one slot it swaps. Returns "" or why not.
func toggle_relic(id: String) -> String:
	if not relics.has(id):
		return "You haven't found this one yet."
	if using(id):
		slotted.erase(id)
	else:
		if slotted.size() >= slot_count():
			if slot_count() > 1:
				return "Both slots are full. Take one out first."
			slotted.clear()
		slotted.append(id)
	_trim_power()
	return ""


# ---------------- power ----------------

func _levels_gained() -> int:
	return total_level() - SKILLS.size()


@warning_ignore("integer_division")
func power_total() -> int:
	return POWER_START + cells_bought + _levels_gained() / POWER_EVERY + (5 if techs.has("core") else 0) + (8 if using("fuse") else 0)


func cell_cost() -> float:
	return round(CELL_COST * pow(CELL_GROWTH, cells_bought))


func buy_cell() -> bool:
	if credits < cell_cost():
		return false
	credits -= cell_cost()
	cells_bought += 1
	return true


func levels_to_power() -> int:
	return POWER_EVERY - _levels_gained() % POWER_EVERY


func power_spare() -> int:
	var used := 0
	for k in cells:
		used += cells[k]
	return power_total() - used


func _overclock_eff() -> float:
	return 1.0 if using("ember") else OVERCLOCK_EFF


## The most cells a skill can use before extra ones do nothing.
func cell_cap(skill: String) -> int:
	return int(count(SKILLS[skill].kind) * (1.0 + (MAX_POWER_SPEED - 1.0) / _overclock_eff()))


## Takes back cells that no longer fit after a relic swap or a scrapped machine.
func _trim_power() -> void:
	for k in cells:
		cells[k] = mini(cells[k], cell_cap(k))
	while power_spare() < 0:
		var most := ""
		for k in cells:
			if most == "" or cells[k] > cells[most]:
				most = k
		cells[most] -= 1


## One cell per machine is full speed; fewer slows the skill, more overclocks it.
func power_speed(skill: String) -> float:
	var c := count(SKILLS[skill].kind)
	if c == 0:
		return 0.0
	var x: float = float(cells[skill]) / c
	return x if x <= 1.0 else minf(MAX_POWER_SPEED, 1.0 + (x - 1.0) * _overclock_eff())


func speed(skill: String) -> float:
	var m := 1.0
	match skill:
		"mining":
			m = (1.25 if techs.has("veins1") else 1.0) * (1.5 if techs.has("veins2") else 1.0)
		"forging":
			m = (1.25 if techs.has("forge1") else 1.0) * (1.5 if techs.has("forge2") else 1.0)
	return power_speed(skill) * (1.0 + LV_SPEED * (level(skill) - 1)) * m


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
	_trim_power()
	return refund


# ---------------- wires ----------------

func out_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(NODE_SIZE.x, NODE_SIZE.y * 0.5)


func in_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(0, NODE_SIZE.y * 0.5)


## "a Data Vein", "an Uplink".
static func a_name(kind: String) -> String:
	var nm: String = KINDS[kind].name
	return ("an " if nm[0] in "AEIOU" else "a ") + nm


func out_max() -> int:
	return 3 if techs.has("taps") else 2


func outs(n: Dictionary) -> int:
	var c := 0
	for l in links:
		if l.a == n.id:
			c += 1
	return c


func feeders(n: Dictionary) -> int:
	var c := 0
	for l in links:
		if l.b == n.id:
			c += 1
	return c


## Returns "" when the wire is allowed, otherwise the reason it isn't.
func can_link(a: Dictionary, b: Dictionary) -> String:
	if a.id == b.id:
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
	if outs(a) >= out_max():
		return "Only %d wires out of each machine. Tap one to cut it." % out_max()
	if feeders(b) >= IN_MAX:
		return "Only %d wires into each machine. Tap one to cut it." % IN_MAX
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


## 0 = nothing, 1 = two or more wires in, 2 = four wires in (needs the tech).
func combo_tier(n: Dictionary) -> int:
	var f := feeders(n)
	if f >= 4 and techs.has("chorus"):
		return 2
	return 1 if f >= 2 else 0


## Length of a wire as it is drawn: straight, one 45 degree run, straight.
static func trace_len(a: Vector2, b: Vector2) -> float:
	var d := (b - a - Vector2(STUB * 2.0, 0)).abs()
	return STUB * 2.0 + maxf(d.x, d.y) + minf(d.x, d.y) * (sqrt(2.0) - 1.0)


func wire_len(l: Dictionary) -> float:
	return trace_len(out_port(_by_id[l.a]), in_port(_by_id[l.b]))


## How far apart the longest and shortest wires into a machine are. -1 with fewer than two.
func spread(n: Dictionary) -> float:
	var lo := INF
	var hi := -INF
	var c := 0
	for l in links:
		if l.b == n.id:
			var d := wire_len(l)
			lo = minf(lo, d)
			hi = maxf(hi, d)
			c += 1
	return hi - lo if c >= 2 else -1.0


## Wires of matching length deliver together, the way traces are matched on a circuit board.
func in_step(n: Dictionary) -> bool:
	if matched:
		return feeders(n) >= 2
	var s := spread(n)
	return s >= 0.0 and s <= STEP_GAP


func combo(n: Dictionary) -> float:
	var t := combo_tier(n)
	if t == 0:
		return 1.0
	if n.kind == "forge":
		return (2.5 if t == 2 else 1.5) + (0.5 if in_step(n) else 0.0) + (0.5 if using("prism") else 0.0)
	return (3.0 if t == 2 else 2.0) + (1.0 if in_step(n) else 0.0)


## "", "pair", "in step", "four", "four in step".
func combo_name(n: Dictionary) -> String:
	var t := combo_tier(n)
	if t == 0:
		return ""
	if in_step(n):
		return "four in step" if t == 2 else "in step"
	return "four" if t == 2 else "pair"


func chip_value(uplink: Dictionary) -> float:
	return CHIP_VALUE * combo(uplink) * (1.25 if techs.has("band") else 1.0) * (2.0 if techs.has("golden") else 1.0)


# ---------------- time, animated ----------------

func _in_flight(target_id: int) -> int:
	var c := 0
	for p in packets:
		if p.to == target_id:
			c += 1
	return c


## Sends one item down the next wire (round robin) whose end still has room.
func _emit(n: Dictionary) -> bool:
	var mine := []
	for l in links:
		if l.a == n.id:
			mine.append(l)
	for i in mine.size():
		var l: Dictionary = mine[(n.rr + i) % mine.size()]
		var b = node_by_id(l.b)
		if b.buf + _in_flight(b.id) < BUF_CAP:
			n.rr = (n.rr + i + 1) % mine.size()
			packets.append({"link": l.id, "to": b.id, "t": 0.0, "len": wire_len(l), "item": KINDS[n.kind].out})
			return true
	return false


func step(dt: float) -> void:
	played += dt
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
					n.made += 1.0
					_work(sk, 1.0)
			"forge":
				if n.buf >= FORGE_NEED:
					n.prog += dt * sp[sk] * combo(n) / FORGE_TIME
				while n.prog >= 1.0 and n.buf >= FORGE_NEED:
					if not _emit(n):
						n.prog = 1.0
						break
					n.prog -= 1.0
					n.buf -= FORGE_NEED
					n.made += 1.0
					_work(sk, 1.0)
			"uplink":
				if n.buf > 0:
					n.prog += dt * sp[sk] / UPLINK_TIME
				while n.prog >= 1.0 and n.buf > 0:
					n.prog -= 1.0
					n.buf -= 1
					n.made += 1.0
					var v := chip_value(n)
					credits += v
					events.append({"k": "credit", "id": n.id, "v": v})
					_work(sk, 1.0)
	for i in range(packets.size() - 1, -1, -1):
		var p: Dictionary = packets[i]
		p.t += dt * PACKET_SPEED / p.len
		if p.t < 1.0:
			continue
		packets.remove_at(i)
		var b = node_by_id(p.to)
		if b:
			b.buf = mini(BUF_CAP, b.buf + 1)
	_rate_t -= dt
	if _rate_t <= 0.0:
		_rate_t = 0.5
		rate = credit_rate(flow())


# ---------------- time, jumped ----------------

## Shares each source's supply over its wires, skipping ends that are full, the way
## _emit does. Returns {in: {sink: amount}, out: {source: amount}}.
func _pour(supply: Dictionary, room: Dictionary) -> Dictionary:
	var ends := {}
	for l in links:
		if supply.has(l.a) and room.has(l.b):
			if not ends.has(l.a):
				ends[l.a] = []
			ends[l.a].append(l.b)
	var left := supply.duplicate()
	var space := room.duplicate()
	var got := {}
	var sent := {}
	for s in supply:
		sent[s] = 0.0
	for r in room:
		got[r] = 0.0
	for pass_i in 16:
		var offers := []
		var want := {}
		for s in ends:
			if left[s] <= 1e-6:
				continue
			var open := []
			for e in ends[s]:
				if space[e] > 1e-6:
					open.append(e)
			for e in open:
				var share: float = left[s] / open.size()
				offers.append([s, e, share])
				want[e] = want.get(e, 0.0) + share
		if offers.is_empty():
			break
		var before := space.duplicate()
		for o in offers:
			var take: float = o[2] * minf(1.0, before[o[1]] / want[o[1]])
			left[o[0]] -= take
			space[o[1]] -= take
			sent[o[0]] += take
			got[o[1]] += take
	return {"in": got, "out": sent}


## Steady items per second for every machine: node id -> rate.
func flow() -> Dictionary:
	var veins := {}
	var forge_cap := {}
	var uplink_cap := {}
	var sm := speed("mining") / VEIN_TIME
	var sf := speed("forging") / FORGE_TIME
	var su := speed("uploading") / UPLINK_TIME
	for n in nodes:
		match n.kind:
			"vein":
				veins[n.id] = sm
			"forge":
				forge_cap[n.id] = sf * combo(n)
			"uplink":
				uplink_cap[n.id] = su
	var room := {}
	for f in forge_cap:
		room[f] = forge_cap[f] * FORGE_NEED
	var fed: Dictionary = _pour(veins, room).in
	var chips := {}
	for f in forge_cap:
		chips[f] = minf(forge_cap[f], fed[f] / FORGE_NEED)
	var up := _pour(chips, uplink_cap)
	for f in forge_cap:
		room[f] = up.out[f] * FORGE_NEED
	var r: Dictionary = _pour(veins, room).out
	r.merge(up.out)
	r.merge(up.in)
	return r


func credit_rate(f: Dictionary) -> float:
	var c := 0.0
	for n in nodes:
		if n.kind == "uplink":
			c += f[n.id] * chip_value(n)
	return c


## Jumps ahead. Rates are refreshed as levels rise, so long jumps stay honest.
func advance(seconds: float, longest := 300.0) -> void:
	var left := seconds
	var chunk := clampf(seconds / 200.0, 1.0, 300.0) if longest <= 300.0 else longest
	while left > 0.0:
		var dt := minf(left, chunk)
		left -= dt
		played += dt
		var f := flow()
		rate = credit_rate(f)
		credits += rate * dt
		var made := {}
		for k in SKILLS:
			made[k] = 0.0
		for n in nodes:
			made[KINDS[n.kind].skill] += f[n.id]
			n.made += f[n.id] * dt
		for k in SKILLS:
			if made[k] > 0.0:
				_work(k, made[k] * dt)


## Applies time away, capped. Returns a summary for the welcome-back card.
func offline(seconds: float) -> Dictionary:
	var t := clampf(seconds, 0.0, OFFLINE_CAP)
	var c0 := credits
	var lv0 := _lv.duplicate()
	var p0 := power_total()
	var had := relics.keys()
	advance(t)
	events.clear()
	var ups := {}
	for k in SKILLS:
		if _lv[k] > lv0[k]:
			ups[k] = [lv0[k], _lv[k]]
	return {"away": seconds, "counted": t, "credits": credits - c0, "levels": ups,
		"power": power_total() - p0, "relics": relics.keys().filter(func(r): return not had.has(r))}


# ---------------- saving ----------------

func to_dict() -> Dictionary:
	var ns := []
	for n in nodes:
		ns.append({"id": n.id, "kind": n.kind, "x": n.pos.x, "y": n.pos.y, "buf": n.buf, "prog": n.prog, "name": n.name, "made": n.made})
	return {"v": 1, "nodes": ns, "links": links.duplicate(true), "xp": xp.duplicate(), "cells": cells.duplicate(),
		"techs": techs.keys(), "relics": relics.keys(), "slotted": slotted.duplicate(), "credits": credits,
		"played": played, "bought": bought.duplicate(), "cells_bought": cells_bought, "next_id": _next_id}


## Fills a fresh lab from a save. Unknown machines, skills or relics are skipped.
## JSON turns every number into a float, so whole numbers are cast back.
func from_dict(d: Dictionary) -> void:
	for n in d.get("nodes", []):
		if KINDS.has(n.kind):
			var m := {"id": int(n.id), "kind": n.kind, "pos": Vector2(n.x, n.y), "buf": int(n.buf), "prog": float(n.prog), "rr": 0, "name": "", "made": float(n.get("made", 0.0))}
			m.name = str(n.get("name", _new_name()))  # saves from 1.0 have no names
			nodes.append(m)
			_by_id[m.id] = m
	for l in d.get("links", []):
		if _by_id.has(int(l.a)) and _by_id.has(int(l.b)):
			links.append({"id": int(l.id), "a": int(l.a), "b": int(l.b)})
	for k in SKILLS:
		xp[k] = float(d.get("xp", {}).get(k, 0.0))
		cells[k] = int(d.get("cells", {}).get(k, 0))
		_relevel(k)
	for t in d.get("techs", []):
		if TECHS.has(t):
			techs[t] = true
	for r in d.get("relics", []):
		if RELICS.has(r):
			relics[r] = true
	for r in d.get("slotted", []):
		if relics.has(r):
			slotted.append(r)
	for k in bought:
		bought[k] = int(d.get("bought", {}).get(k, 0))
	cells_bought = int(d.get("cells_bought", 0))
	credits = float(d.get("credits", 0.0))
	played = float(d.get("played", 0.0))
	_next_id = int(d.get("next_id", 1))
	for n in nodes:
		_next_id = maxi(_next_id, n.id + 1)
	for l in links:
		_next_id = maxi(_next_id, l.id + 1)
	_trim_power()
