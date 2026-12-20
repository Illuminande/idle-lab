extends RefCounted
## The rules: cards, wires, coins, skills and relics. No drawing here.
##
## Everything runs on steady rates. solve() works out how fast each card runs; time
## passing, on screen or away, multiplies those rates.

const Data = preload("res://scripts/data.gd")
const CARDS := Data.CARDS
const ITEMS := Data.ITEMS
const SKILLS := Data.SKILLS
const RELICS := Data.RELICS

const MAX_LV := 99
const MAX_SIZE := 200
const LV_SPEED := 0.02       # a skill's cards run 2% faster for every level
const COPY := 4.0            # each further card of a kind costs this much more
const COPY_EARLY := 2.0      # but the first few are easier, for some room to play
const COPY_EASY := 3
const GROW := 1.5           # what one upgrade does to a card's output
## An upgrade's price is the seconds of the card's own work it takes to earn. That climbs
## fast over the first sizes, which makes the wall, and then slowly.
const WAIT := 12.0
const WAIT_EARLY := 2.6
const WAIT_LATE := 1.03
const WALL := 8              # the size where it turns
const XP_CARD := 0.45        # xp a second from a busy level 1 card
const XP_LV := 0.005         # what each level a card needs adds to that, as a share
const XP_SIZE := 0.06        # and each upgrade
## Seconds an upgrade takes to build, by size. The last one goes for every size after.
## This is the wall: start all you can, and come back when they are done.
const BUILD := [10, 30, 120, 600, 2700, 7200, 14400, 21600, 28800, 36000, 43200, 50400, 57600, 64800, 72000, 79200, 86400]
const XP_99 := 9.0e8
const XP_CURVE := 5.0
const BACK := 0.5            # what a used card sells for
const AWAY_MAX := 86400.0
const FIND_DAYS := 2.5       # days of work to the first relic. Later ones are slower
const ROUNDS := 32
const FLAT_OUT := 0.96      # busier than this counts as working all it can
## The Forge is one card on screen. Which of these it is follows from the ore linked to it.
const FORGE := "smelter"
const ORES := {"copper_ore": "smelter", "iron_ore": "iron_smelter", "silver_ore": "silver_smelter", "gold_ore": "gold_smelter", "star_ore": "star_smelter"}
const SIZE := Vector2(120, 188)
const GRID := 30.0

var nodes: Array = []    # {id, kind, pos, tier, made, left, paid}. left: seconds until an upgrade is built
var links: Array = []    # {id, a, b}
var xp := {}
var relics := {}
var credits := 0.0
var played := 0.0
var guide := 0           # step of the tutorial, -1 once over
var events: Array = []   # for the view, cleared by it
var rng := RandomNumberGenerator.new()

# worked out by solve()
var run := {}            # card id -> goods a second made (or sold)
var full := {}           # card id -> the most it could do
var flags := {}          # card id -> ["in" or "out", a few words, the good, gets, needs], when something holds it back
var shorts := {}         # card id -> every good it can't get more of
var carry := {}          # wire id -> goods a second
var rate := 0.0          # coins a second
var xp_rate := {}
var dirty := true

var _by_id := {}
var _next := 1
var _lv := {}
var _fx := {}


func _init() -> void:
	rng.randomize()
	for k in SKILLS:
		xp[k] = 0.0
		_lv[k] = 1


func start() -> void:
	add("copper_mine", Vector2(0, 0))
	add("smelter", Vector2(180, 270))
	add("market", Vector2(0, 540))


func add(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next, "kind": kind, "pos": pos, "tier": 1, "made": 0.0, "left": 0.0, "paid": CARDS[kind].cost}
	_next += 1
	nodes.append(n)
	_by_id[n.id] = n
	dirty = true
	return n


func node_by_id(id):
	return _by_id.get(id)


# ---------------- levels ----------------

## Total xp a level takes. A power curve: each level takes longer than the last, but the
## late ones are still days apart, not months.
static func xp_for(lv: int) -> float:
	var up := clampi(lv, 1, MAX_LV) - 1
	return floorf(maxf(XP_99 * pow(up / 98.0, XP_CURVE), up * 5.0))   # the curve alone starts at nothing


func level(skill: String) -> int:
	return _lv[skill]


func total_level() -> int:
	var t := 0
	for k in SKILLS:
		t += _lv[k]
	return t


## How far into the current level, 0..1.
func progress(skill: String) -> float:
	var lv: int = _lv[skill]
	if lv >= MAX_LV:
		return 1.0
	return clampf((xp[skill] - xp_for(lv)) / (xp_for(lv + 1) - xp_for(lv)), 0.0, 1.0)


func _relevel(skill: String) -> void:
	var lv := 1
	while lv < MAX_LV and xp[skill] >= xp_for(lv + 1):
		lv += 1
	_lv[skill] = lv


func _learn(skill: String, amount: float) -> void:
	xp[skill] += amount
	var was: int = _lv[skill]
	_relevel(skill)
	if _lv[skill] > was:
		dirty = true
		var fresh := []
		var ores := []
		for k in CARDS:
			if CARDS[k].skill == skill and CARDS[k].lv > was and CARDS[k].lv <= _lv[skill]:
				if is_forge(k):
					ores.append(ITEMS[ORES.find_key(k)][0])
				else:
					fresh.append(CARDS[k].name)
		events.append({"k": "level", "skill": skill, "lv": _lv[skill], "new": fresh, "ores": ores})


func open(kind: String) -> bool:
	return _lv[CARDS[kind].skill] >= CARDS[kind].lv


## The next card a skill brings, or "".
func next_card(skill: String) -> String:
	for k in CARDS:
		if CARDS[k].skill == skill and not open(k):
			return k
	return ""


func fx(key: String) -> float:
	if _fx.is_empty() and not relics.is_empty():
		for r in relics:
			_fx[RELICS[r][2]] = _fx.get(RELICS[r][2], 0.0) + RELICS[r][3]
	return _fx.get(key, 0.0)


static func relic_text(id: String) -> String:
	var r: Array = RELICS[id]
	var pct := "%d%%" % roundi(r[3] * 100)
	match r[2]:
		"all": return "All cards run %s faster" % pct
		"pay": return "Goods sell for %s more" % pct
		"xp": return "%s more XP" % pct
		"find": return "Relics turn up %s more often" % pct
	return "%s runs %s faster" % [SKILLS[r[2].get_slice(":", 1)].name, pct]


# ---------------- buying and selling ----------------

static func is_forge(kind: String) -> bool:
	return kind in ORES.values()


## What a card counts as in the shop: every Forge is the same card.
static func sold_as(kind: String) -> String:
	return FORGE if is_forge(kind) else kind


func count(kind: String) -> int:
	return nodes.reduce(func(c, n): return c + (1 if sold_as(n.kind) == sold_as(kind) else 0), 0)


func cost(kind: String) -> float:
	return copy_cost(sold_as(kind), count(kind))


## The price when you already have this many.
static func copy_cost(kind: String, have: int) -> float:
	return CARDS[kind].cost * pow(COPY_EARLY, mini(have, COPY_EASY)) * pow(COPY, maxi(have - COPY_EASY, 0))


func up_cost(n: Dictionary) -> float:
	return up_price(n.kind, n.tier)


## The price of going from this size to the next.
static func up_price(kind: String, size: int) -> float:
	var c: Dictionary = CARDS[kind]
	var worth_: float = c.rate * (ITEMS[c.out][1] if c.out != "" else c.worth)
	return ceilf(worth_ * pow(GROW, size - 1) * WAIT * pow(WAIT_EARLY, mini(size, WALL) - 1) * pow(WAIT_LATE, maxi(size - WALL, 0)))


func buy(kind: String, pos: Vector2):
	var c := cost(kind)
	if not open(kind) or credits < c:
		return null
	credits -= c
	var n := add(kind, pos)
	n.paid = c
	return n


func upgrade(n: Dictionary) -> bool:
	if n.tier >= MAX_SIZE or n.left > 0.0 or credits < up_cost(n):
		return false
	credits -= up_cost(n)
	n.paid += up_cost(n)
	n.left = build_time(n.tier)
	return true


static func build_time(size: int) -> float:
	return float(BUILD[mini(size, BUILD.size()) - 1])


## Seconds until the next upgrade is built, or 0 when none is on the way.
func next_built() -> float:
	var least := 0.0
	for n in nodes:
		if n.left > 0.0 and (least == 0.0 or n.left < least):
			least = n.left
	return least


## Everything back for a card that never worked, half for one that did.
func worth(n: Dictionary) -> float:
	return floorf(n.paid * (BACK if n.made > 0.0 else 1.0))


func sell(n: Dictionary) -> float:
	var back := worth(n)
	credits += back
	links = links.filter(func(l): return l.a != n.id and l.b != n.id)
	nodes.erase(n)
	_by_id.erase(n.id)
	dirty = true
	return back


# ---------------- wires ----------------

static func is_shop(kind: String) -> bool:
	return CARDS[kind].has("pay")


## Why this link can't be, or "" when it can.
func cant_link(a: Dictionary, b: Dictionary) -> String:
	if a.id == b.id or is_shop(a.kind):
		return "That can't go there."
	for l in links:
		if l.a == a.id and l.b == b.id:
			return "Already linked."
	var out: String = CARDS[a.kind].out
	if is_shop(b.kind) or CARDS[b.kind]["in"].has(out):
		return ""
	if is_forge(b.kind):
		var on := ore_of(b)
		if ORES.has(out):
			var k: String = ORES[out]
			if not open(k):
				return "Smelting %s needs %s level %d." % [ITEMS[out][0], SKILLS[CARDS[k].skill].name, CARDS[k].lv]
			return "" if on == "" else "This Forge is busy with %s. Build another Forge, or pull that link off first." % ITEMS[on][0]
		return "Link an ore to the Forge first." if on == "" else "A Forge needs no %s for %s." % [ITEMS[out][0], ITEMS[on][0]]
	return "%s doesn't use %s." % [CARDS[b.kind].name, ITEMS[out][0]]


## The ore linked to a Forge, or "".
func ore_of(n: Dictionary) -> String:
	for l in links:
		if l.b == n.id and ORES.has(_good(l)):
			return _good(l)
	return ""


func link(a: Dictionary, b: Dictionary):
	if cant_link(a, b) != "":
		return null
	var out: String = CARDS[a.kind].out
	if is_forge(b.kind) and ORES.has(out) and ORES[out] != b.kind:
		_turn_forge(b, ORES[out])
	var l := {"id": _next, "a": a.id, "b": b.id}
	_next += 1
	links.append(l)
	dirty = true
	return l


## A Forge takes up another ore. Links that make no sense any more come off.
func _turn_forge(n: Dictionary, kind: String) -> void:
	n.kind = kind
	var c: Dictionary = CARDS[kind]
	links = links.filter(func(l):
		if l.b == n.id:
			return c["in"].has(_good(l))
		if l.a == n.id:
			var to: String = _by_id[l.b].kind
			return is_shop(to) or CARDS[to]["in"].has(c.out)
		return true)
	events.append({"k": "forge", "id": n.id})


func unlink(id: int) -> void:
	links = links.filter(func(l): return l.id != id)
	dirty = true


# ---------------- rates ----------------

func speed(kind: String) -> float:
	var s: String = CARDS[kind].skill
	return (1.0 + LV_SPEED * (_lv[s] - 1)) * (1.0 + fx("spd:" + s)) * (1.0 + fx("all"))


## The most a card can make or sell in a second.
func capacity(n: Dictionary) -> float:
	return CARDS[n.kind].rate * pow(GROW, n.tier - 1) * speed(n.kind)


static var _rank := {}

## Nobody makes more than is taken, and what one card can't use goes to the others.
## Each round asks back up the wires, then sends goods down them. Cards and wires are
## numbered first: this runs on every change, so it has to be quick on a phone.
func solve() -> void:
	dirty = false
	if _rank.is_empty():
		for g in ITEMS:
			_rank[g] = _rank.size()
		_rank[""] = 999
	var order := nodes.duplicate()
	order.sort_custom(func(x, y): return _rank[CARDS[x.kind].out] < _rank[CARDS[y.kind].out])
	var count_ := order.size()
	var at := {}
	var cap := PackedFloat64Array()
	var ins := []       # card -> one list of wires for each good it takes (shops: one list, dearest first)
	var need := []      # card -> how many of each good one run takes
	var outs := []
	var shop := []
	full.clear()
	for i in count_:
		var n: Dictionary = order[i]
		at[n.id] = i
		cap.append(capacity(n))
		full[n.id] = cap[i]
		shop.append(is_shop(n.kind))
		outs.append(PackedInt32Array())
		var lists := [[]]
		if not shop[i]:
			lists = CARDS[n.kind]["in"].keys().map(func(_g): return [])
		ins.append(lists)
		need.append(PackedFloat64Array(CARDS[n.kind]["in"].values()))
	var wires := links.size()
	var price := PackedFloat64Array()
	for w in wires:
		var l: Dictionary = links[w]
		var a: int = at[l.a]
		var b: int = at[l.b]
		var good: String = CARDS[order[a].kind].out
		price.append(ITEMS[good][1])
		outs[a].append(w)
		ins[b][0 if shop[b] else CARDS[order[b].kind]["in"].keys().find(good)].append(w)
	for i in count_:
		if shop[i]:
			ins[i][0].sort_custom(func(x, y): return price[x] > price[y])
	var flow := PackedFloat64Array()   # goods a second on each wire
	var asks := PackedFloat64Array()   # and what its card could use
	flow.resize(wires)
	asks.resize(wires)
	var made := cap.duplicate()
	var limit := []     # card -> for each good, the most its other goods allow
	for i in count_:
		var lim := PackedFloat64Array()
		lim.resize(need[i].size())
		lim.fill(INF)
		limit.append(lim)
	for k in ROUNDS:
		# early rounds ask for a little more than now, so a card's goods can grow together
		var slack := 1.0 + 0.5 * maxf(0.0, 1.0 - k / (ROUNDS - 6.0))
		for i in range(count_ - 1, -1, -1):
			if shop[i]:
				var room := cap[i]
				for w in ins[i][0]:   # the dearest goods go first
					asks[w] = maxf(0.0, room)
					room -= flow[w]
				continue
			var want := 0.0
			for w in outs[i]:
				want += asks[w]
			want = minf(want, cap[i])
			for g in ins[i].size():
				var most: float = minf(want, limit[i][g]) * need[i][g]
				var sum := 0.0
				for w in ins[i][g]:
					sum += flow[w]
				for w in ins[i][g]:
					asks[w] = most * flow[w] / sum if sum > most else most - sum + flow[w]
		for i in count_:
			if shop[i]:
				continue
			var can := cap[i]
			var goods: int = ins[i].size()
			var bring := PackedFloat64Array()
			for g in goods:
				var sum := 0.0
				for w in ins[i][g]:
					sum += flow[w]
				bring.append(sum / need[i][g])
				can = minf(can, bring[g])
			for g in goods:
				var lim := INF
				for h in goods:
					if h != g:
						lim = minf(lim, maxf(bring[h] * slack, cap[i] * 0.02 if slack > 1.0 else 0.0))
				limit[i][g] = lim
			made[i] = can
			_share(can, outs[i], asks, flow)
	# last, from the shops back: every wire carries just what its card uses
	carry.clear()
	run.clear()
	rate = 0.0
	for i in range(count_ - 1, -1, -1):
		var n: Dictionary = order[i]
		if shop[i]:
			var left := cap[i]
			for w in ins[i][0]:
				flow[w] = minf(left, flow[w])
				left -= flow[w]
				rate += flow[w] * price[w] * CARDS[n.kind].pay * (1.0 + fx("pay"))
			run[n.id] = cap[i] - left
			continue
		var sent := 0.0
		for w in outs[i]:
			sent += flow[w]
		run[n.id] = sent
		for g in ins[i].size():
			var sum := 0.0
			for w in ins[i][g]:
				sum += flow[w]
			var trim: float = minf(1.0, sent * need[i][g] / sum) if sum > 0.0 else 0.0
			for w in ins[i][g]:
				flow[w] *= trim
	for w in wires:
		carry[links[w].id] = flow[w]
	_find_limits(order, ins, outs, at)
	xp_rate.clear()
	for n in nodes:
		var c: Dictionary = CARDS[n.kind]
		var each: float = XP_CARD * (1.0 + XP_LV * (c.lv - 1)) * (1.0 + XP_SIZE * (n.tier - 1))
		xp_rate[c.skill] = xp_rate.get(c.skill, 0.0) + each * busy(n) * (1.0 + fx("xp"))


## Shares `amount` over wires so that small asks are met in full and the rest is split evenly.
static func _share(amount: float, out: PackedInt32Array, asks: PackedFloat64Array, flow: PackedFloat64Array) -> void:
	var many := out.size()
	if many == 1:
		flow[out[0]] = minf(amount, asks[out[0]])
		return
	var total := 0.0
	for w in out:
		total += asks[w]
	if total <= amount:
		for w in out:
			flow[w] = asks[w]
		return
	var by_size := Array(out)
	by_size.sort_custom(func(x, y): return asks[x] < asks[y])
	for i in many:
		var w: int = by_size[i]
		flow[w] = minf(asks[w], amount / (many - i))
		amount -= flow[w]


func _good(l: Dictionary) -> String:
	return CARDS[_by_id[l.a].kind].out


## What holds each card back, followed along the wires to the card that really does it:
## first which cards could make more if asked, then, from the shops back, who wants more.
func _find_limits(order: Array, ins: Array, outs: Array, at: Dictionary) -> void:
	flags.clear()
	shorts.clear()
	var can := []       # card -> it could make more if somebody took it
	var tight := []     # card -> the goods it can't get more of
	for i in order.size():
		var n: Dictionary = order[i]
		var t := []
		if not is_shop(n.kind):
			var takes: Array = CARDS[n.kind]["in"].keys()
			for g in takes.size():
				if not Array(ins[i][g]).any(func(w): return can[at[links[w].a]]):
					t.append(takes[g])
		tight.append(t)
		shorts[n.id] = t
		can.append(t.is_empty() and busy(n) < FLAT_OUT)
	var wants := []     # card -> something after it would take more
	wants.resize(order.size())
	for i in range(order.size() - 1, -1, -1):
		var n: Dictionary = order[i]
		if is_shop(n.kind):
			wants[i] = busy(n) < FLAT_OUT
			if ins[i][0].is_empty():
				flags[n.id] = ["in", "needs goods", ""]
			elif not wants[i]:
				flags[n.id] = ["out", "shop full", ""]
			continue
		wants[i] = false
		for w in outs[i]:
			var b: int = at[links[w].b]
			var to: Dictionary = order[b]
			if wants[b] and (is_shop(to.kind) or (busy(to) < FLAT_OUT and CARDS[n.kind].out in tight[b])):
				wants[i] = true
		var takes: Array = CARDS[n.kind]["in"].keys()
		for g in takes.size():
			if ins[i][g].is_empty() and not flags.has(n.id):
				flags[n.id] = ["in", "no " + ("ore" if is_forge(n.kind) and ORES.has(takes[g]) else ITEMS[takes[g]][0]), takes[g]]
		if flags.has(n.id):
			continue
		if outs[i].is_empty():
			flags[n.id] = ["out", "no link out", ""]
		elif busy(n) < FLAT_OUT:
			if not wants[i]:
				flags[n.id] = ["out", "output full", ""]
			elif not tight[i].is_empty():
				flags[n.id] = ["in", "ore" if is_forge(n.kind) and ORES.has(tight[i][0]) else ITEMS[tight[i][0]][0], tight[i][0], gets(n, tight[i][0]), needs(n, tight[i][0])]


func busy(n: Dictionary) -> float:
	return clampf(run.get(n.id, 0.0) / maxf(full.get(n.id, 1.0), 1e-9), 0.0, 1.0)


## Goods a second a card takes at full speed, and what it takes now.
func needs(n: Dictionary, good: String) -> float:
	return full.get(n.id, 0.0) * CARDS[n.kind]["in"][good]


func gets(n: Dictionary, good: String) -> float:
	var sum := 0.0
	for l in links:
		if l.b == n.id and _good(l) == good:
			sum += carry.get(l.id, 0.0)
	return sum


func has_input(n: Dictionary, good: String) -> bool:
	return links.any(func(l): return l.b == n.id and _good(l) == good)


## The card a shortage comes from: follows it back to one that is already doing all it can.
func culprit(n: Dictionary) -> Dictionary:
	var c := n
	while flags.has(c.id) and flags[c.id][0] == "in":
		var from := links.filter(func(l): return l.b == c.id and _good(l) == flags[c.id][2])
		if from.is_empty():
			break
		c = _by_id[from[0].a]
	return c


## What a card is up to, in plain words.
func state(n: Dictionary) -> String:
	if dirty:
		solve()
	var f: Array = flags.get(n.id, [])
	var pct := clampi(roundi(busy(n) * 100), 0, 99)
	if is_shop(n.kind):
		if not f.is_empty():
			return "Nothing to sell yet. Link a card to it." if f[0] == "in" else "Selling as much as it can. Upgrade it to sell more."
		return "It could sell more. Link more goods to it."
	if not f.is_empty() and f[0] == "in" and not has_input(n, f[2]):
		return "Stopped. Link a card that makes %s." % ("ore" if is_forge(n.kind) and ORES.has(f[2]) else ITEMS[f[2]][0])
	if not links.any(func(l): return l.a == n.id):
		return "Stopped. Its %s have nowhere to go: link it to a card that uses them, or a shop." % ITEMS[CARDS[n.kind].out][0] if ITEMS[CARDS[n.kind].out][0].ends_with("s") else "Stopped. Its %s has nowhere to go: link it to a card that uses it, or a shop." % ITEMS[CARDS[n.kind].out][0]
	if busy(n) >= FLAT_OUT:
		return "Working at full speed. Upgrade it to make more."
	if f.is_empty():
		return "Working at %d%% speed." % pct
	if f[0] == "in":
		var c := culprit(n)
		var what: String = CARDS[c.kind].name
		return "Working at %d%% speed. To fix it, " % pct + ("see what the %s is missing." % what if flags.has(c.id) else "upgrade the %s or add another." % what)
	return "Working at %d%% speed. What it's linked to doesn't need more right now." % pct


# ---------------- time ----------------

func step(dt: float) -> void:
	if dirty:
		solve()
	played += dt
	credits += rate * dt
	for n in nodes:
		n.made += run.get(n.id, 0.0) * dt
		if n.left > 0.0:
			n.left -= dt
			if n.left <= 0.001:
				n.left = 0.0
				n.tier += 1
				dirty = true
				events.append({"k": "built", "id": n.id})
	for k in xp_rate:
		if xp_rate[k] > 0.0:
			_learn(k, xp_rate[k] * dt)
	_look_for_relic(dt)


func _look_for_relic(dt: float) -> void:
	var left := RELICS.keys().filter(func(r): return not relics.has(r))
	if left.is_empty() or rate <= 0.0:
		return
	var each: float = float(left.size()) / RELICS.size() / (FIND_DAYS * 86400.0) * (1.0 + fx("find"))
	if rng.randf() >= 1.0 - exp(-each * dt):
		return
	var sum := 0.0
	for r in left:
		sum += pow(0.4, RELICS[r][1])
	var roll := rng.randf() * sum
	for r in left:
		roll -= pow(0.4, RELICS[r][1])
		if roll <= 0.0:
			find(r)
			return


func find(r: String) -> void:
	relics[r] = true
	_fx.clear()
	dirty = true
	events.append({"k": "relic", "id": r})


func advance(seconds: float, longest := 600.0) -> void:
	var left := seconds
	while left > 0.0:
		var dt := minf(left, longest)
		if next_built() > 0.0:
			dt = minf(dt, next_built())
		step(dt)
		left -= dt


## Work done while the game was closed.
func away(seconds: float) -> Dictionary:
	var before := credits
	var had := _lv.duplicate()
	var old := relics.keys()
	var sizes := nodes.reduce(func(c, n): return c + n.tier, 0) as int
	advance(clampf(seconds, 0.0, AWAY_MAX), 300.0)
	events.clear()
	var ups := []
	for k in SKILLS:
		if _lv[k] > had[k]:
			ups.append([k, _lv[k]])
	return {"seconds": seconds, "credits": credits - before, "levels": ups, "built": nodes.reduce(func(c, n): return c + n.tier, 0) - sizes, "relics": relics.keys().filter(func(r): return not old.has(r))}


# ---------------- tidying ----------------

## Lays the cards out in rows, makers above users, each near what feeds it.
func tidy() -> void:
	var depth := {}
	var rows := {}
	var rank := ITEMS.keys()
	var order := nodes.duplicate()
	order.sort_custom(func(x, y): return rank.find(CARDS[x.kind].out) < rank.find(CARDS[y.kind].out) if not is_shop(x.kind) and not is_shop(y.kind) else is_shop(y.kind) and not is_shop(x.kind))
	for n in order:
		var d := 0
		for l in links:
			if l.b == n.id:
				d = maxi(d, depth.get(l.a, 0) + 1)
		depth[n.id] = d
	# a maker stands just above its first user, so wires stay short
	for i in range(order.size() - 1, -1, -1):
		var low := 999
		for l in links:
			if l.a == order[i].id:
				low = mini(low, depth[l.b] - 1)
		if low < 999:
			depth[order[i].id] = maxi(depth[order[i].id], low)
	for n in order:
		rows.get_or_add(depth[n.id], []).append(n)
	var step_x := SIZE.x + GRID
	var at := {}
	for pass_ in 4:
		var keys := rows.keys()
		keys.sort()
		if pass_ % 2 == 1:
			keys.reverse()
		for d in keys:
			var want := {}
			for n in rows[d]:
				var s := 0.0
				var c := 0
				for l in links:
					var o = l.a if l.b == n.id else l.b if l.a == n.id else null
					if o != null and at.has(o):
						s += at[o]
						c += 1
				want[n.id] = s / c if c > 0 else at.get(n.id, 0.0)
			rows[d].sort_custom(func(x, y): return want[x.id] < want[y.id] if want[x.id] != want[y.id] else x.id < y.id)
			for i in rows[d].size():
				at[rows[d][i].id] = (i - (rows[d].size() - 1) * 0.5) * step_x
	for n in nodes:
		n.pos = (Vector2(at[n.id], depth[n.id] * 270.0)).snapped(Vector2(GRID, GRID))


# ---------------- saves ----------------

func to_dict() -> Dictionary:
	var ns := nodes.map(func(n): return {"id": n.id, "kind": n.kind, "x": n.pos.x, "y": n.pos.y, "tier": n.tier, "made": n.made, "left": n.left, "paid": n.paid})
	return {"v": 9, "nodes": ns, "links": links.duplicate(true), "xp": xp.duplicate(), "relics": relics.keys(),
		"credits": credits, "played": played, "guide": guide, "next_id": _next}


func from_dict(d: Dictionary) -> void:
	var v := int(d.get("v", 1))
	if v in [5, 6]:   # only trials of this version wrote these
		start()
		return
	credits = float(d.get("credits", 0.0))
	played = float(d.get("played", 0.0))
	guide = int(d.get("guide", -1)) if v >= 7 else -1
	if v < 5:
		_from_old(d)
	else:
		for k in SKILLS:
			xp[k] = float(d.get("xp", {}).get(k, 0.0))
	for k in SKILLS:
		_relevel(k)
	for r in d.get("relics", []):
		if RELICS.has(r):
			relics[r] = true
	var seen := {}
	for n in d.get("nodes", []):   # cards grew taller in 9, so older boards spread out a little
		var kind: String = n.kind
		var tier := int(n.get("tier", 1))
		if v < 5:
			kind = Data.OLD.get(str(n.get("recipe", "")), Data.OLD.get(kind, "")) if str(n.get("recipe", "")) != "" else Data.OLD.get(kind, "")
			if str(n.get("recipe", "")) != "" and not Data.OLD.has(n.recipe):
				kind = ""
			if v < 3 and tier > 1:   # a size used to add one building's work, now it doubles
				tier = 1 + ceili(log(tier) / log(2.0))
			if kind == "":
				credits += old_worth(str(n.kind), tier)
			tier = 1 + ceili((tier - 1) * log(2.0) / log(GROW))   # and now it adds half
		if not CARDS.has(kind):
			continue
		var m := {"id": int(n.id), "kind": kind, "pos": Vector2(n.x, n.y) if v >= 9 else Vector2(n.x, snappedf(n.y * 7.0 / 6.0, GRID)), "tier": clampi(tier, 1, MAX_SIZE), "made": float(n.get("made", 0.0)), "left": float(n.get("left", 0.0))}
		var paid := copy_cost(kind, seen.get(kind, 0))   # older saves don't say what a card has cost
		seen[kind] = seen.get(kind, 0) + 1
		for t in range(1, m.tier + (1 if m.left > 0.0 else 0)):
			paid += up_price(kind, t)
		m.paid = float(n.get("paid", paid))
		nodes.append(m)
		_by_id[m.id] = m
		_next = maxi(_next, m.id + 1)
	for l in d.get("links", []):
		_next = maxi(_next, int(l.id) + 1)
		if _by_id.has(int(l.a)) and _by_id.has(int(l.b)) and cant_link(_by_id[int(l.a)], _by_id[int(l.b)]) == "":
			links.append({"id": int(l.id), "a": int(l.a), "b": int(l.b)})
	_next = maxi(_next, int(d.get("next_id", 1)))
	dirty = true
	if v < 5:
		if nodes.is_empty():
			start()
		tidy()


## The price of a building that is gone, at what its size costs now.
static func old_worth(kind: String, tier: int) -> float:
	var c: float = Data.OLD_COST.get(kind, 0.0)
	var sum := c
	for t in range(1, tier):
		sum += c * 2.0 * pow(4.0, t - 1)
	return sum


## Levels are kept. Where two skills became one the higher counts, and the two that are
## gone pay out in coins.
func _from_old(d: Dictionary) -> void:
	var was := {}
	for k in d.get("xp", {}):
		was[k] = old_level(float(d.xp[k]))
	for k in SKILLS:
		xp[k] = xp_for(was.get(k, 1))
	xp["farming"] = maxf(xp["farming"], xp_for(was.get("cooking", 1)))
	for k in ["scholarship", "delving"]:
		if was.get(k, 1) > 1:
			credits += floorf(100.0 * pow(1.15, was[k]))


## The level an old save's xp stood for.
static func old_level(total: float) -> int:
	var sum := 0.0
	var each := 110.0
	var lv := 1
	while lv < MAX_LV:
		sum += roundf(each)
		if total < sum:
			break
		lv += 1
		each *= 1.32 if lv <= 30 else 1.13
	return lv
