extends RefCounted
## The rules: cards, wires, the pile of goods, the Town Hall and relics. No drawing here.
##
## Everything runs on steady rates. solve() works out how fast each card runs; time
## passing, on screen or away, multiplies those rates.

const Data = preload("res://scripts/data.gd")
const CARDS := Data.CARDS
const ITEMS := Data.ITEMS
const SKILLS := Data.SKILLS
const RELICS := Data.RELICS
const BAGS := Data.BAGS
const STUDIES := Data.STUDIES
const TOWNS := Data.TOWNS
const SHIP_READY := 600.0  # seconds of cargo to have coins for, before a ship without any sails again
const RARE := 0.08          # what the rare finds are worth, next to all else in the bags

const MAX_SIZE := 200
const COPY := 4.0            # each further card of a kind costs this much more
const COPY_EARLY := 2.0      # but the first few are easier, for some room to play
const COPY_EASY := 3
## How big a card can get at each Town Hall level. One that takes no goods gets RAW_MORE.
const LIMITS := [3, 3, 3, 3, 4, 4, 5, 6, 6, 7, 8, 9, 10, 11, 12, 14, 15, 16, 17, 18, 20, 21, 22, 24]
const RAW_MORE := 3
const ROW_MORE := 2          # and each copy strapped to it lets the whole row get this much bigger
const FULL_ROW := 4          # this many together have no limit
const GROW := 1.5           # what one upgrade does to a card's output
## An upgrade takes goods: as many as a card of the same size making them turns out in this
## many seconds. That climbs fast over the first sizes, and then slowly.
const WAIT := 12.0
const WAIT_EARLY := 2.0
const WAIT_LATE := 1.05
const WALL := 8              # the size where it turns
const NEW_GOODS := 0.25      # a new card's goods, as a share of what its coins stand for
const THRIFT := 0.1         # what a card takes less of at sizes 10, 20 and 30
static var _thrifty := {}
const HOLDS := 200.0         # of each good, in a size 1 Storehouse
## Seconds an upgrade takes to build, by size. The last one goes for every size after.
## This is the wall: start all you can, and come back when they are done.
const BUILD := [10, 30, 120, 600, 2700, 7200, 14400, 21600, 28800, 36000, 43200, 50400, 57600, 64800, 72000, 79200, 86400]
## The Town Hall takes goods like any other card, and grows while it gets them. For each
## level: hours to the next at full supply, then what it takes a minute.
## The later levels go faster than the hours below say: from level 6 on they shrink, to this part of them at 14.
const HALL_SHORT := 0.50
const HALL := [
	[0.05, {"planks": 24, "copper": 24}],
	[0.3, {"flour": 40, "smoked": 20}],
	[1, {"pot": 40, "bread": 40, "planks": 120}],
	[2, {"iron": 60, "pie": 60, "pot": 60}],
	[4, {"cloth": 100, "stone": 200, "paper": 80}],
	[8, {"tools": 60, "chowder": 60, "leather": 120}],
	[14, {"barrel": 80, "salted": 80, "bread": 250}],
	[24, {"steel": 100, "cheese": 200, "bow": 100}],
	[40, {"ale": 120, "statue": 120, "cloth": 500}],
	[55, {"sword": 150, "chair": 150, "pearl": 200}],
	[75, {"silver": 310, "herbs": 1200, "tools": 500}],
	[105, {"wagon": 230, "teaset": 470, "feast": 230}],
	[140, {"gold": 880, "chart": 880, "ale": 1200}],
	[180, {"book": 1500, "salve": 1500, "sword": 1700}],
	[220, {"armour": 1200, "necklace": 1200, "chair": 3400}],
	[260, {"boat": 2300, "ring": 2300, "salve": 5300}],
	[310, {"marble": 14000, "coral": 14000, "gold": 10000}],
	[360, {"wine": 6600, "lute": 6600, "feast": 7700}],
	[430, {"clock": 11000, "bust": 11000, "carving": 11000}],
	[510, {"robe": 19000, "crown": 19000, "book": 56000}],
	[590, {"galleon": 15000, "seafeast": 15000, "wine": 47000}],
	[680, {"star": 51000, "banquet": 25000, "clock": 73000}],
	[790, {"monument": 44000, "organ": 44000, "shrine": 44000}],
	[910, {"starblade": 82000, "galleon": 91000, "banquet": 91000}],
]
const HALL_SPEED := 0.08     # each Town Hall level makes every card this much faster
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
var queue: Array = []    # ids of cards to upgrade as soon as the goods are there, first come first served
var stock := {}          # good -> how many are in storage
var hall := 1            # the Town Hall's level
var hall_work := 0.0     # seconds of full supply towards the next
var relics := {}
var studies := {}        # the ones that are done
var study := ""          # the one under way
var study_left := 0.0    # and the seconds it still takes
var towns := {}          # town on the map -> its level
var gifts := 0           # from the king, still to pick
var credits := 0.0
var played := 0.0
var guide := 0           # step of the tutorial, -1 once over
var events: Array = []   # for the view, cleared by it
var rng := RandomNumberGenerator.new()

# worked out by solve()
var run := {}            # card id -> goods a second made (or sold)
var full := {}           # card id -> the most it could do
var hall_on := false     # the Town Hall is taking goods from the pile
var sold := {}           # link that brings more than one good -> good -> how many a second it brings
var _wl := []
var _gate := PackedByteArray()   # for each of those wires, how freely the pile gives. See _gate_of
var _floors := {}        # good -> how low a Storehouse that sells lets the pile go
var flags := {}          # card id -> ["in" or "out", a few words, the good, gets, needs], when something holds it back
var shorts := {}         # card id -> every good it can't get more of
var broke := false       # no coins for the Trade Ship. It waits until there are enough for a while
var waste := {}          # card with a mixed bag (the first of its row) -> good -> how many a second nobody takes
var carry := {}          # wire id -> goods a second
var rate := 0.0          # coins a second
var into := {}           # good -> how many a second go onto the pile
var off := {}            # good -> and how many come off it
var dirty := true
var _ins := {}           # the first card of a row -> the links that come in, as solve() found them
var _ins_ok := false

var _by_id := {}
var _next := 1
var _fx := {}
var _wants := {}
var _got := {}            # what gets() and has_input() found, until the next solve
var _rows := {}            # card id -> the cards strapped together with it, itself too, from the left


func _init() -> void:
	rng.randomize()


func start() -> void:
	credits = 40.0
	add("deep_mine", Vector2(0, 0))
	add("smelter", Vector2(0, 270))
	add("market", Vector2(0, 540))
	add("store", Vector2(180, 540))
	add("hall", Vector2(360, 540))


func add(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next, "kind": kind, "pos": pos, "tier": 1, "made": 0.0, "left": 0.0, "paid": CARDS[kind].cost, "goods": {}}
	if is_store(kind):
		n.good = "all"  # what it sends out: a good, or "all" for whatever the card at the other end needs
		n.keep = 1.0    # the part of the room it leaves filled when it sells to a shop
	_next += 1
	nodes.append(n)
	_by_id[n.id] = n
	_rows.clear()
	dirty = true
	return n


func node_by_id(id):
	return _by_id.get(id)


# ---------------- the Town Hall ----------------

static func is_hall(kind: String) -> bool:
	return kind == "hall"


## What one run of this card takes. For the Town Hall that is a second's worth.
func takes(n: Dictionary) -> Dictionary:
	if is_hall(n.kind):
		return hall_takes()
	var less := thrift(_low(n)) if not CARDS[n.kind]["in"].is_empty() else 0
	if less == 0:
		return CARDS[n.kind]["in"]
	var key: String = n.kind + str(less)
	if not _thrifty.has(key):
		_thrifty[key] = {}
		for g in CARDS[n.kind]["in"]:
			_thrifty[key][g] = CARDS[n.kind]["in"][g] * (1.0 - THRIFT * less)
	return _thrifty[key]


## Big cards waste less: how many times THRIFT this size saves on what it takes.
static func thrift(size: int) -> int:
	return clampi(size / 10, 0, 3)


func hall_takes() -> Dictionary:
	if hall > HALL.size():
		return {}
	if not _wants.has(hall):
		var w := {}
		for g in HALL[hall - 1][1]:
			w[g] = HALL[hall - 1][1][g] / 60.0
		_wants[hall] = w
	return _wants[hall]


func hall_time() -> float:
	return HALL[hall - 1][0] * 3600.0 * lerpf(1.0, HALL_SHORT, clampf((hall - 6) / 8.0, 0.0, 1.0)) if hall <= HALL.size() else INF


## The cards a level opens.
static func opens(lv: int) -> Array:
	return CARDS.keys().filter(func(k): return CARDS[k].hall == lv and not k in Data.RETIRED)


## Whether this good is picked out of a mixed bag by now.
func known(good: String) -> bool:
	return hall >= Data.LATER.get(good, 1)


func open(kind: String) -> bool:
	return hall >= CARDS[kind].hall


## What the Town Hall still needs from the pile to finish this level: good -> how many.
func hall_left() -> Dictionary:
	var out := {}
	for l in links:
		for g in hall_goods(l):
			out[g] = hall_takes()[g] * (hall_time() - hall_work)
	return out


## The goods this link brings the Town Hall from storage. A Storehouse that sends everything leaves out
## what a card already brings straight to it.
func hall_goods(l: Dictionary) -> Array:
	if not is_hall(_by_id[l.b].kind) or not is_store(_by_id[l.a].kind):
		return []
	if l.has("g"):
		return [l.g] if hall_takes().has(l.g) else []
	return hall_takes().keys().filter(func(g): return not links.any(func(x): return x.b == l.b and CARDS[_by_id[x.a].kind].out == g))


## The goods this link brings a card from storage: all it needs and has no other link for.
func store_goods(l: Dictionary) -> Array:
	var to: Dictionary = _by_id[l.b]
	var need := takes(to)
	var out := []
	for g in need:
		if is_forge(to.kind) and ORES.has(g):
			if l.get("ore", "") == g:
				out.append(g)
		else:
			out.append(g)
	for x in _links_in(to):
		if out.is_empty():
			break
		if x.id == l.id:
			continue
		var from: Dictionary = _by_id[x.a]
		if x.has("all") and not is_mixed(from.kind):
			if x.id < l.id:   # another Storehouse was first. A Forge's ore stays with the link that has it
				out = out.filter(func(g): return ORES.has(g) and is_forge(to.kind))
		elif x.has("all"):
			var parts: Dictionary = bag_parts(from)
			out = out.filter(func(g): return not (parts.has(g) and known(g)))
		else:
			out.erase(_good(x))
	return out


## What the Town Hall can have of a good.
func hall_has(good: String) -> float:
	return stock.get(good, 0.0)


## It leaves the pile alone until there is enough to finish the level.
func hall_waits() -> bool:
	return not hall_on and not hall_left().is_empty()


## Starts on the pile once it holds enough, and stops if much of that is spent on something else.
func _check_hall() -> void:
	var left := hall_left()
	var was := hall_on
	if hall_on:
		hall_on = not left.is_empty() and left.keys().all(func(g): return hall_has(g) >= left[g] * 0.9 - hall_takes()[g] * 60.0)
	else:
		hall_on = not left.is_empty() and left.keys().all(func(g): return hall_has(g) >= left[g] - 0.01)
	if hall_on != was:
		dirty = true


func _grow_hall() -> void:
	hall += 1
	hall_on = false
	hall_work = 0.0
	gifts += 1 if hall >= 3 else 0
	var fresh := []
	var ores := []
	for k in opens(hall):
		if is_forge(k):
			ores.append(ITEMS[ORES.find_key(k)][0])
		else:
			fresh.append(CARDS[k].name)
	var want := hall_takes()   # links with goods it is done with come off
	links = links.filter(func(l): return not is_hall(_by_id[l.b].kind) or (not parts_on(l).is_empty() if is_mixed(_by_id[l.a].kind) else l.has("all") or want.has(_good(l))))
	dirty = true
	events.append({"k": "hall", "lv": hall, "new": fresh, "ores": ores})


func fx(key: String) -> float:
	if _fx.is_empty():
		_fx[""] = 0.0
		for r in relics:
			_fx[RELICS[r][2]] = _fx.get(RELICS[r][2], 0.0) + RELICS[r][3]
		for t in studies:
			_fx[STUDIES[t][2]] = _fx.get(STUDIES[t][2], 0.0) + STUDIES[t][3]
		for t in towns:
			_fx[TOWNS[t][2]] = _fx.get(TOWNS[t][2], 0.0) + TOWNS[t][3] * towns[t]
	return _fx.get(key, 0.0)


static func relic_text(id: String) -> String:
	return fx_text(RELICS[id][2], RELICS[id][3])


static func fx_text(key: String, much: float) -> String:
	var pct := "%d%%" % roundi(much * 100)
	match key:
		"all": return "All cards run %s faster" % pct
		"pay": return "Goods sell for %s more" % pct
		"xp": return "Upgrades are built %s faster" % pct
		"find": return "Relics turn up %s more often" % pct
	return "%s runs %s faster" % [SKILLS[key.get_slice(":", 1)].name, pct]


# ---------------- library, towns and the king ----------------

## Two goods that Town Hall level took, and a part of how many. They are goods the player can make by then.
func _ask(level: int, part: float, turn := 0) -> Dictionary:
	var row_: Array = HALL[clampi(level, 2, HALL.size()) - 2]
	var secs: float = row_[0] * 3600.0 * lerpf(1.0, HALL_SHORT, clampf((level - 7) / 8.0, 0.0, 1.0))
	var ks: Array = row_[1].keys()
	var out := {}
	for i in mini(2, ks.size()):
		var g: String = ks[(i + turn) % ks.size()]
		out[g] = _neat(maxf(20.0, row_[1][g] / 60.0 * secs * part))
	return out


func study_cost(id: String) -> Dictionary:
	return _ask(STUDIES[id][1], 0.08, STUDIES.keys().find(id))


func study_time(id: String) -> float:
	return clampf(HALL[STUDIES[id][1] - 2][0] * 3600.0 * 0.15, 900.0, 86400.0)


func begin_study(id: String) -> bool:
	if study != "" or studies.has(id) or hall < STUDIES[id][1] or not has_goods(study_cost(id)):
		return false
	_spend(study_cost(id))
	study = id
	study_left = study_time(id)
	return true


## What a town wants for its next level, and the Town Hall level by which that can be made.
func town_asks(id: String) -> Dictionary:
	return _ask(town_hall(id), 0.12, TOWNS.keys().find(id) + towns.get(id, 0))


func town_hall(id: String) -> int:
	return mini(TOWNS[id][1] + towns.get(id, 0), HALL.size())


func can_send(id: String) -> bool:
	return towns.get(id, 0) < Data.TOWN_MAX and hall >= town_hall(id) and has_goods(town_asks(id))


func supply(id: String) -> bool:
	if not can_send(id):
		return false
	_spend(town_asks(id))
	towns[id] = towns.get(id, 0) + 1
	_fx.clear()
	dirty = true
	return true


## The king gives an hour of something, or more as levels take longer. All three are the same hours, so none is the wrong pick.
func gift_time() -> float:
	return clampf(hall_time() / 20.0, 1200.0, 28800.0) if hall <= HALL.size() else 28800.0


func take_gift(what: String) -> void:
	if gifts <= 0:
		return
	if dirty:
		solve()
	gifts -= 1
	var secs := gift_time()
	match what:
		"coins":
			credits += gift_coins()
		"goods":
			for g in into:
				stock[g] = maxf(stock.get(g, 0.0), minf(stock.get(g, 0.0) + into[g] * secs, holds()))
		"time":
			for n in nodes:
				if n.left > 0.0:
					n.left = maxf(0.002, n.left - secs)
			if study != "":
				study_left = maxf(0.002, study_left - secs)
	dirty = true


func gift_coins() -> float:
	return maxf(rate, 0.05 * hall) * gift_time()


# ---------------- buying and selling ----------------

static func is_forge(kind: String) -> bool:
	return kind in ORES.values()


## What a card counts as in the shop: every Forge is the same card.
static func sold_as(kind: String) -> String:
	return FORGE if is_forge(kind) else kind


func count(kind: String) -> int:
	return nodes.reduce(func(c, n): return c + (1 if sold_as(n.kind) == sold_as(kind) else 0), 0)


func cost(kind: String) -> float:
	return CARDS[sold_as(kind)].cost


## What a card cost before 3.6, when you already had this many. For saves that don't say.
static func copy_cost(kind: String, have: int) -> float:
	return CARDS[kind].cost * pow(COPY_EARLY, mini(have, COPY_EASY)) * pow(COPY, maxi(have - COPY_EASY, 0))


## The cards strapped together get bigger together: one upgrade takes them all a size up.
## A smaller one among them comes up to the others first, in one go.
func up_who(n: Dictionary) -> Array:
	var low := _low(n)
	return row(n).filter(func(m): return m.tier == low)


func up_size(n: Dictionary) -> int:
	var low := _low(n)
	var next := MAX_SIZE + 1
	for m in row(n):
		if m.tier > low:
			next = mini(next, m.tier)
	return next if next <= MAX_SIZE else low + 1


func _low(n: Dictionary) -> int:
	return row(n).reduce(func(least, m): return mini(least, m.tier), MAX_SIZE)


## The biggest this card can get now, with what is strapped to it.
func limit(n: Dictionary) -> int:
	var many := row(n).size()
	if is_sink(n.kind) or many >= FULL_ROW:
		return MAX_SIZE
	return LIMITS[mini(hall, LIMITS.size()) - 1] + (RAW_MORE if CARDS[n.kind]["in"].is_empty() else 0) + ROW_MORE * (many - 1)


func can_grow(n: Dictionary) -> bool:
	if is_hall(n.kind):
		return false
	return _low(n) < limit(n) or up_who(n).size() < row(n).size()


## The one in its row that takes longest to build, or null.
## The rows that could be upgraded right now, cheapest first.
func ready_up() -> Array:
	var out := nodes.filter(func(n): return row(n)[0].id == n.id and can_grow(n) and building(n) == null and has_goods(up_cost(n)))
	var costs := {}
	for n in out:
		var need := up_cost(n)
		costs[n.id] = need.keys().reduce(func(sum, g): return sum + need[g] * ITEMS[g][1], 0.0)
	out.sort_custom(func(a, b): return costs[a.id] < costs[b.id])
	return out


func upgrade_all() -> int:
	return ready_up().filter(func(n): return upgrade(n)).size()


func queued(n: Dictionary) -> bool:
	return queue.any(func(id): return strapped(id, n.id))


## Puts a card's next upgrade in the queue, or takes it out again.
func enqueue(n: Dictionary) -> void:
	if queued(n):
		queue = queue.filter(func(id): return not strapped(id, n.id))
	elif not is_hall(n.kind):
		queue.append(n.id)


## What each queued upgrade waits for. The ones ahead have first call on the goods.
func _queue_needs() -> Array:
	var out := []
	var kept := {}
	for id in queue:
		var n = _by_id.get(id)
		if n == null or not can_grow(n) or building(n) != null:
			continue
		var need := up_cost(n)
		if need.values().any(func(v): return v > holds() + 0.001):
			continue   # it needs more room first, and doesn't hold up the others
		for g in need:
			kept[g] = kept.get(g, 0.0) + need[g]
		var all := {}
		for g in need:
			all[g] = kept[g]
		out.append([n, all])
	return out


func _run_queue() -> void:
	queue = queue.filter(func(id): return _by_id.has(id))
	for e in _queue_needs():
		if has_goods(e[1]) and upgrade(e[0]):
			queue = queue.filter(func(id): return not strapped(id, e[0].id))
			_run_queue()
			return


func building(n: Dictionary):
	var best = null
	for m in row(n):
		if m.left > 0.0 and (best == null or m.left > best.left):
			best = m
	return best


func up_cost(n: Dictionary) -> Dictionary:
	var out := {}
	var many := up_who(n).size()
	var one := _up_goods(n.kind, _low(n), up_size(n))
	for g in one:
		out[g] = one[g] * many
	return out


static func _up_goods(kind: String, from: int, to: int) -> Dictionary:
	var out := {}
	for t in range(from, to):
		var c := up_price(kind, t)
		for g in c:
			out[g] = out.get(g, 0.0) + c[g]
	return out


## How many of a good one of its cards makes a second at size 1.
static func _pace(good: String) -> float:
	if _paces.is_empty():
		for k in CARDS:
			if CARDS[k].out != "":
				_paces[CARDS[k].out] = CARDS[k].rate
	return _paces[good]


static func _climb(size: int) -> float:
	return pow(GROW, size - 1) * pow(WAIT_EARLY, mini(size, WALL) - 1) * pow(WAIT_LATE, maxi(size - WALL, 0))


## 1234 -> 1300: two figures are enough.
static func _neat(v: float) -> float:
	if v < 20.0:
		return ceilf(v)
	var e := pow(10.0, floorf(log(v) / log(10.0)) - 1.0)
	return ceilf(v / e - 0.001) * e


## The goods it takes to go from this size to the next.
static func up_price(kind: String, size: int) -> Dictionary:
	var out := {}
	for g in CARDS[kind].mats:
		out[g] = _neat(_pace(g) * WAIT * _climb(size))
	return out


## And the goods for a new card. The very first cards take only coins.
func goods_for(kind: String) -> Dictionary:
	if is_store(kind):   # you may want a few, so they stay cheap
		return {}
	var k := sold_as(kind)
	var c: Dictionary = CARDS[k]
	if c.hall == 1 and count(k) == 0:
		return {}
	var out := {}
	var secs := clampf(15.0 * pow(1.4, c.lv - 1), 60.0, 9000.0) * NEW_GOODS
	for g in c.mats:
		out[g] = _neat(_pace(g) * secs)
	return out


func has_goods(need: Dictionary) -> bool:
	return need.keys().all(func(g): return stock.get(g, 0.0) >= need[g] - 0.001)


func _spend(need: Dictionary) -> void:
	for g in need:
		dirty = true
		stock[g] = maxf(0.0, stock.get(g, 0.0) - need[g])


## Seconds until there is enough of all this, or INF when something isn't coming in.
func wait_for(need: Dictionary, coins := 0.0) -> float:
	var t := 0.0 if credits >= coins else (coins - credits) / rate if rate > 0.0 else INF
	for g in need:
		var short: float = need[g] - stock.get(g, 0.0)
		if short > 0.001:
			var gain: float = into.get(g, 0.0) - off.get(g, 0.0)
			t = maxf(t, short / gain if gain > 1e-6 and need[g] <= holds() else INF)
	return t


func buy(kind: String, pos: Vector2):
	var c := cost(kind)
	var need := goods_for(kind)
	if not open(kind) or kind in Data.RETIRED or credits < c or not has_goods(need):
		return null
	credits -= c
	_spend(need)
	var n := add(kind, pos)
	n.paid = c
	n.goods = need
	return n


func upgrade(n: Dictionary) -> bool:
	if not can_grow(n) or building(n) != null or not has_goods(up_cost(n)):
		return false
	var need := up_cost(n)
	_spend(need)
	var who := up_who(n)
	var to := up_size(n)
	for m in who:
		for g in need:
			m.goods[g] = m.goods.get(g, 0.0) + need[g] / who.size()
		m.to = to
		m.left = time_to_build(to - 1)
	return true


func time_to_build(size: int) -> float:
	return build_time(size) / (1.0 + fx("xp"))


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


func goods_back(n: Dictionary) -> Dictionary:
	var out := {}
	for g in n.goods:
		out[g] = floorf(n.goods[g] * (BACK if n.made > 0.0 else 1.0))
	return out


func sell(n: Dictionary) -> float:
	var back := worth(n)
	credits += back
	var goods := goods_back(n)
	var mates := row(n).filter(func(m): return m.id != n.id)
	if not mates.is_empty():   # the cards strapped to it keep its links
		var heir: Dictionary = mates[0]
		for l in links:
			if n.id in [l.a, l.b]:
				var a: int = heir.id if l.a == n.id else l.a
				var b: int = heir.id if l.b == n.id else l.b
				if not links.any(func(x): return strapped(x.a, a) and strapped(x.b, b) and not n.id in [x.a, x.b]):
					l.a = a
					l.b = b
					l.id = _next
					_next += 1
	links = links.filter(func(l): return l.a != n.id and l.b != n.id)
	nodes.erase(n)
	_by_id.erase(n.id)
	_rows.clear()
	for g in goods:
		stock[g] = minf(stock.get(g, 0.0) + goods[g], maxf(holds(), stock.get(g, 0.0)))
	dirty = true
	return back


# ---------------- the pile ----------------

static func is_store(kind: String) -> bool:
	return kind == "store"


## Goods come out of the pile here.
## What a card gives, or "" when that depends on where the link goes.
static func out_of(n: Dictionary) -> String:
	return CARDS[n.kind].out if not is_store(n.kind) else n.good if n.good != "all" else ""


## Changes what a Storehouse sends. Links that make no sense any more come off.
func set_good(n: Dictionary, good: String) -> void:
	var to := links.filter(func(l): return l.a == n.id).map(func(l): return l.b)
	links = links.filter(func(l): return l.a != n.id)
	n.good = good
	for id in to:
		link(n, _by_id[id])
	dirty = true


func set_keep(n: Dictionary, keep: float) -> void:
	n.keep = keep
	dirty = true


## Takes any goods and makes none: shops and Storehouses.
static func is_sink(kind: String) -> bool:
	return is_shop(kind) or is_store(kind)


static func holds_at(size: int) -> float:
	return _neat(HOLDS * _climb(size))


## How many of each good fit, over all Storehouses.
func holds() -> float:
	return nodes.reduce(func(sum, n): return sum + (holds_at(n.tier) if is_store(n.kind) else 0.0), 0.0)


func is_full(good: String) -> bool:
	return stock.get(good, 0.0) >= holds() - 0.001


## What storage could still send this card: the first good it has no link for.
func _from_pile(b: Dictionary) -> String:
	if is_forge(b.kind) and ore_of(b) == "":
		var ores := ORES.keys().filter(func(o): return open(ORES[o]))   # the one there is most of
		return ores.reduce(func(a, o): return o if stock.get(o, 0.0) > stock.get(a, 0.0) else a, "copper_ore")
	for g in takes(b):
		if not has_input(b, g):
			return g
	return ""


# ---------------- mixed bags ----------------

## Some cards bring up a mixed bag. Every link out of one takes the goods its card can use,
## and a link to a Storehouse or a shop takes all that is left. What nobody takes is lost.
static func is_mixed(kind: String) -> bool:
	return CARDS.has(kind) and BAGS.has(CARDS[kind].out)


static func bag_parts(n: Dictionary) -> Dictionary:
	return BAGS[CARDS[n.kind].out].parts if is_mixed(n.kind) else {}


## The goods from this mixed bag a card can use. A Forge takes just the one ore.
func parts_for(a: Dictionary, b: Dictionary) -> Array:
	var all: Array = bag_parts(a).keys().filter(known)
	if is_sink(b.kind):
		return all
	if not is_forge(b.kind):
		return all.filter(func(g): return takes(b).has(g))
	var on := ore_of(b)
	if on != "":
		return [on] if on in all else []
	var ores := all.filter(func(g): return ORES.has(g) and open(ORES[g]))
	var fresh := ores.filter(func(g): return not links.any(func(l): return strapped(l.a, a.id) and l.get("g", "") == g))
	return (fresh if not fresh.is_empty() else ores).slice(0, 1)


func parts_on(l: Dictionary) -> Array:
	return [l.g] if l.has("g") else parts_for(_by_id[l.a], _by_id[l.b])


## What a card's row wastes of each good, this card's part of it.
func wasted(n: Dictionary) -> Dictionary:
	var out := {}
	var all: Dictionary = waste.get(row(n)[0].id, {})
	for g in all:
		out[g] = all[g] * share(n)
	return out


## The coins that send a waiting Trade Ship off again.
func ship_wants() -> float:
	var sum := 0.0
	for n in nodes:
		if CARDS[n.kind].has("coin"):
			sum += CARDS[n.kind].rate * pow(GROW, n.tier - 1) * speed(n.kind) * CARDS[n.kind].coin * SHIP_READY
	return sum


static func _round(v: float) -> String:
	var marks := ["", "K", "M", "B", "T", "Qa", "Qi"]
	var i := 0
	while v >= 1000.0 and i < marks.size() - 1:
		v /= 1000.0
		i += 1
	return "%d%s" % [ceili(v), marks[i]] if v >= 10.0 else "%.1f%s" % [v, marks[i]]


func _check_ship() -> void:
	var was := broke
	if broke:
		broke = credits < ship_wants()
	elif credits <= 0.0 and rate < 0.0:
		broke = true
	if broke != was:
		dirty = true


func _look_in_bags(dt: float) -> void:
	for n in nodes:
		if not is_mixed(n.kind) or run.get(n.id, 0.0) <= 0.0:
			continue
		var b: Dictionary = BAGS[CARDS[n.kind].out]
		if not b.has("rare"):
			continue
		if b.rare == "relic":
			if rng.randf() < 1.0 - exp(-dt / b.every) and relics.size() < RELICS.size():
				_any_relic()
			continue
		var worth_ := 0.0   # coins a second of rare finds
		for g in b.parts:
			worth_ += run[n.id] * b.parts[g] * ITEMS[g][1] * RARE if known(g) else 0.0
		var every := maxf(b.every, ITEMS[b.rare][1] / worth_)
		if rng.randf() < 1.0 - exp(-dt / every):
			var many := floorf(every * worth_ / ITEMS[b.rare][1] + 0.001)
			stock[b.rare] = maxf(stock.get(b.rare, 0.0), minf(stock.get(b.rare, 0.0) + many, holds()))
			dirty = true
			events.append({"k": "rare", "id": n.id, "good": b.rare, "many": many})


# ---------------- straps ----------------

## Copies set side by side are strapped together: they share what comes in and what goes out.
static func straps(kind: String) -> bool:
	return not is_store(kind) and not is_hall(kind)


func row(n: Dictionary) -> Array:
	if not _rows.has(n.id):
		_find_rows()
	return _rows.get(n.id, [n])


## Cards were moved, so other ones may be strapped now.
func moved() -> void:
	_rows.clear()
	dirty = true


func _find_rows() -> void:
	_rows.clear()
	var by := _by_spot()
	var beside := Vector2(SIZE.x + GRID, 0)
	for n in nodes:
		if _rows.has(n.id):
			continue
		if by.get(n.pos, {}).get("id") != n.id:
			_rows[n.id] = [n]
			continue
		if _alike(by.get(n.pos - beside, {}), n):
			continue   # it gets its row from the first card on the left
		var all := [n]
		while _alike(by.get(all[-1].pos + beside, {}), n):
			all.append(by[all[-1].pos + beside])
		for m in all:
			_rows[m.id] = all


static func _alike(a: Dictionary, b: Dictionary) -> bool:
	return a.get("kind") == b.kind


func _by_spot() -> Dictionary:
	var by := {}
	for n in nodes:
		if straps(n.kind):
			by[n.pos] = n
	return by


## A Forge without ore takes up the ore of the one it stands beside, so that they can be strapped.
func _match_forges() -> void:
	var by := _by_spot()
	for turn in nodes.size():
		var done := true
		for n in nodes:
			var m: Dictionary = by.get(n.pos + Vector2(SIZE.x + GRID, 0), {})
			if m.is_empty() or n.kind == m.kind or not is_forge(n.kind) or not is_forge(m.kind) or (ore_of(n) != "" and ore_of(m) != ""):
				continue
			var from: Dictionary = n if ore_of(m) == "" else m
			for x in row(m if ore_of(m) == "" else n).duplicate():
				_turn_forge(x, from.kind)
			_find_rows()
			done = false
			break
		if done:
			return


func strapped(a: int, b: int) -> bool:
	return a == b or (_by_id.has(a) and _by_id.has(b) and row(_by_id[a])[0].id == row(_by_id[b])[0].id)


## A card's part of what its row does.
func share(n: Dictionary) -> float:
	var all := row(n)
	if all.size() == 1:
		return 1.0
	var sum := 0.0
	for m in all:
		sum += capacity(m)
	return capacity(n) / maxf(sum, 1e-9)


## The spot right beside a copy, when a card is let go close to it. INF when there is none.
func beside(kind: String, near: Vector2, skip = null) -> Vector2:
	var best := Vector2.INF
	if straps(kind):
		for n in nodes:
			if (skip != null and n.id == skip.id) or sold_as(n.kind) != sold_as(kind):
				continue
			for x in [-SIZE.x - GRID, SIZE.x + GRID]:
				var at: Vector2 = n.pos + Vector2(x, 0)
				if at.distance_to(near) < 60.0 and (best == Vector2.INF or at.distance_to(near) < best.distance_to(near)) and _fits(at, skip):
					best = at
	return best


func _fits(at: Vector2, skip = null) -> bool:
	return not nodes.any(func(n): return (skip == null or n.id != skip.id) and Rect2(n.pos, SIZE).grow(GRID * 0.5).intersects(Rect2(at, SIZE)))


# ---------------- wires ----------------

static func is_shop(kind: String) -> bool:
	return CARDS[kind].has("pay")


## Why this link can't be, or "" when it can.
func cant_link(a: Dictionary, b: Dictionary, loading := false) -> String:
	if a.id == b.id or is_shop(a.kind) or is_hall(a.kind):
		return "That can't go there."
	if is_store(a.kind) and is_store(b.kind):
		return "Storehouses share what is in them already."
	var rows := not loading and (row(a).size() > 1 or row(b).size() > 1)
	for l in links:
		if l.a == a.id and l.b == b.id:
			if is_store(a.kind) and a.good == "all" and not is_sink(b.kind) and not is_hall(b.kind) and _from_pile(b) != "":
				continue   # it can bring more than it does
			return "Already linked."
		if rows and strapped(l.a, a.id) and strapped(l.b, b.id):
			return "Cards strapped together share their links, so this one is there already."
	var out := out_of(a)
	if is_mixed(a.kind) and not is_hall(b.kind):
		if not parts_for(a, b).is_empty():
			return ""
		if is_forge(b.kind) and ore_of(b) != "" and bag_parts(a).keys().any(func(g): return ORES.has(g)):
			return "This Forge is busy with %s. Build another Forge, or pull that link off first." % ITEMS[ore_of(b)][0]
		return "%s doesn't use anything from the %s." % [CARDS[b.kind].name, ITEMS[out][0]]
	if is_mixed(a.kind) and not parts_for(a, b).is_empty():
		return ""
	if is_store(a.kind) and out == "":
		if is_shop(b.kind) or (is_hall(b.kind) and not takes(b).is_empty()):
			return ""
		if takes(b).is_empty():
			return "The Town Hall needs nothing more." if is_hall(b.kind) else "%s doesn't need anything." % CARDS[b.kind].name
		return "" if _from_pile(b) != "" else "It already has a link for everything it takes."
	if is_sink(b.kind) or takes(b).has(out):
		return ""
	if is_hall(b.kind):
		return "The Town Hall wants %s now." % " and ".join(takes(b).keys().map(func(g): return ITEMS[g][0])) if not takes(b).is_empty() else "The Town Hall needs nothing more."
	if is_forge(b.kind):
		var on := ore_of(b)
		if ORES.has(out):
			var k: String = ORES[out]
			if not open(k):
				return "Smelting %s opens at Town Hall level %d." % [ITEMS[out][0], CARDS[k].hall]
			return "" if on == "" else "This Forge is busy with %s. Build another Forge, or pull that link off first." % ITEMS[on][0]
		return "Link an ore to the Forge first." if on == "" else "A Forge needs no %s for %s." % [ITEMS[out][0], ITEMS[on][0]]
	return "%s doesn't use %s." % [CARDS[b.kind].name, ITEMS[out][0]]


## The ore linked to a Forge, or "".
func ore_of(n: Dictionary) -> String:
	for l in _links_in(n):
		if l.has("all"):
			if l.has("ore"):
				return l.ore
		elif ORES.has(_good(l)):
			return _good(l)
	return ""


func link(a: Dictionary, b: Dictionary):
	if cant_link(a, b) != "":
		return null
	var had := ore_of(b) if is_forge(b.kind) else ""
	links = links.filter(func(l): return l.a != a.id or l.b != b.id)
	var out := out_of(a)
	if is_store(a.kind) and out == "" and is_forge(b.kind) and ore_of(b) == "":
		dirty = true
		out = had if had != "" else _from_pile(b)
	if is_mixed(a.kind) and is_forge(b.kind):
		out = parts_for(a, b)[0]
	if is_forge(b.kind) and ORES.has(out) and ORES[out] != b.kind:
		for m in row(b).duplicate():
			_turn_forge(m, ORES[out])
	var l := {"id": _next, "a": a.id, "b": b.id}
	if is_store(a.kind):
		if a.good == "all":
			l.all = true
			if ORES.has(out):
				l.ore = out
		else:
			l.g = out
	elif is_mixed(a.kind):
		if is_forge(b.kind):
			l.g = out
		else:
			l.all = true
	_next += 1
	links.append(l)
	dirty = true
	return l


## A Forge takes up another ore. Links that make no sense any more come off.
func _turn_forge(n: Dictionary, kind: String) -> void:
	n.kind = kind
	_rows.clear()
	var c: Dictionary = CARDS[kind]
	links = links.filter(func(l):
		if l.b == n.id:
			if l.has("all"):
				return c["in"].has(l.ore) if l.has("ore") else c["in"].size() > 1
			return c["in"].has(_good(l))
		if l.a == n.id:
			var to: String = _by_id[l.b].kind
			return is_sink(to) or takes(_by_id[l.b]).has(c.out)
		return true)
	events.append({"k": "forge", "id": n.id})


func unlink(id: int) -> void:
	links = links.filter(func(l): return l.id != id)
	dirty = true


# ---------------- rates ----------------

func speed(kind: String) -> float:
	return (1.0 + HALL_SPEED * (hall - 1)) * (1.0 + fx("spd:" + CARDS[kind].skill)) * (1.0 + fx("all"))


## The most a card can make or sell in a second.
func capacity(n: Dictionary) -> float:
	if is_hall(n.kind):
		return 1.0 if hall <= HALL.size() else 0.0
	if broke and CARDS[n.kind].has("coin"):
		return 0.0
	return CARDS[n.kind].rate * pow(GROW, n.tier - 1) * speed(n.kind)


static var _rank := {}
static var _paces := {}

## Nobody makes more than is taken, and what one card can't use goes to the others.
## Each round asks back up the wires, then sends goods down them. Cards and wires are
## numbered first: this runs on every change, so it has to be quick on a phone.
func solve() -> void:
	_check_hall()
	dirty = false
	_ins_ok = false
	_find_rows()
	_match_forges()
	_find_rows()
	_ins.clear()
	for l in links:
		_ins.get_or_add(_rows[l.b][0].id, []).append(l)
	_ins_ok = true
	var waits := hall_waits()
	if _rank.is_empty():
		for g in ITEMS:
			_rank[g] = _rank.size() * 2
		_rank[""] = 9999
	var order := nodes.filter(func(n): return _rows[n.id][0].id == n.id)   # one for each row, as strong as all its cards
	_wl.clear()         # the wires: a link that brings more than one good is one for each good
	_gate.clear()
	_floors.clear()
	var room_ := holds()
	var comes := {}     # the goods something brings to storage
	for n in nodes:
		for g in Data.LEFT.get(n.kind, {}):
			comes[g] = true
	for l in links:
		if is_store(_by_id[l.b].kind):
			for g in parts_on(l) if is_mixed(_by_id[l.a].kind) else [_good(l)]:
				comes[g] = true
	for l in links:
		var from: Dictionary = _by_id[l.a]
		if is_mixed(from.kind):
			for g in parts_on(l):
				_wl.append({"l": l, "g": g, "pile": false})
				_gate.append(0)
			continue
		if not is_store(from.kind):
			_wl.append({"l": l, "g": _good(l), "pile": false})
			_gate.append(0)
			continue
		var to_hall := is_hall(_by_id[l.b].kind)
		var to_shop := is_shop(_by_id[l.b].kind)
		var keep: float = from.keep if to_shop else 0.0   # cards and the Town Hall may use all there is
		for g in [l.g] if l.has("g") else hall_goods(l) if to_hall else ITEMS.keys() if to_shop else store_goods(l):
			var side := _side_of(g, keep * room_)
			var gate := 1 if side > 0 else 2 if side == 0 else 3
			if keep > 0.0 and keep < 1.0:
				_floors.get_or_add(g, {})[keep * room_] = true
			if l.has("all") and to_shop and (gate == 3 or (gate == 2 and keep == 0.0 and not comes.has(g))):
				continue   # nothing to sell of this one
			_wl.append({"l": l, "g": g, "pile": true})
			_gate.append(3 if to_hall and waits else gate)
	var piles := {}     # good -> the pile as a source, for links out of a Storehouse
	for e in _wl:
		if e.pile and not piles.has(e.g):
			piles[e.g] = {"id": "pile " + e.g, "kind": "pile", "good": e.g}
			order.append(piles[e.g])
	var places := {}
	for n in order:
		places[n.id] = _rank[n.good] + 1 if n.kind == "pile" else _rank[CARDS[n.kind].out]
	order.sort_custom(func(x, y): return places[x.id] < places[y.id])
	var count_ := order.size()
	var at := {}
	var cap := PackedFloat64Array()
	var ins := []       # card -> one list of wires for each good it takes (shops: one list, dearest first)
	var need := []      # card -> how many of each good one run takes
	var outs := []
	var shop := []
	var store := []
	full.clear()
	for i in count_:
		var n: Dictionary = order[i]
		at[n.id] = i
		var pile: bool = n.kind == "pile"
		store.append(not pile and is_store(n.kind))
		shop.append(not pile and is_shop(n.kind))
		cap.append(1.0e18 if pile else 0.0)
		for m in [] if pile else _rows[n.id]:
			at[m.id] = i
			full[m.id] = capacity(m)
			cap[i] += full[m.id]
		outs.append(PackedInt32Array())
		var want: Dictionary = {} if pile or shop[i] or store[i] else takes(n)
		ins.append([[]] if shop[i] or store[i] else want.keys().map(func(_g): return []))
		need.append(PackedFloat64Array(want.values()))
	var wires := _wl.size()
	var price := PackedFloat64Array()
	var good_on := []
	var last := PackedByteArray()      # 1 for wires to shops and Storehouses: cards come before them. 2 for the Town Hall
	var kept := {}      # good -> the wires that bring it to the pile
	for w in wires:
		var l: Dictionary = _wl[w].l
		var good: String = _wl[w].g
		var a: int = at["pile " + good] if _wl[w].pile else at[l.a]
		var b: int = at[l.b]
		good_on.append(good)
		price.append(ITEMS[good][1])
		last.append(1 if shop[b] or store[b] else 2 if order[b].kind == "hall" else 0)
		outs[a].append(w)
		ins[b][0 if shop[b] or store[b] else takes(order[b]).keys().find(good)].append(w)
		if store[b]:
			kept.get_or_add(good, []).append(w)
	for i in count_:
		if shop[i]:
			ins[i][0].sort_custom(func(x, y): return price[x] > price[y])
	var stuffed := {}
	for g in kept:
		stuffed[g] = is_full(g)
	var split := []     # card with a mixed bag -> good -> its wires. null for all other cards
	for i in count_:
		split.append(null)
		if is_mixed(order[i].kind):
			split[i] = {}
			for g in bag_parts(order[i]):
				split[i][g] = PackedInt32Array(Array(outs[i]).filter(func(w): return good_on[w] == g))
	var flow := PackedFloat64Array()   # goods a second on each wire
	var asks := PackedFloat64Array()   # and what its card could use
	flow.resize(wires)
	asks.resize(wires)
	var limit := []     # card -> for each good, the most its other goods allow
	for i in count_:
		var lim := PackedFloat64Array()
		lim.resize(need[i].size())
		lim.fill(INF)
		limit.append(lim)
	var drop := {}      # good -> how many a second are left behind by other work
	for k in ROUNDS:
		drop.clear()
		# early rounds ask for a little more than now, so a card's goods can grow together
		var slack := 1.0 + 0.5 * maxf(0.0, 1.0 - k / (ROUNDS - 6.0))
		for g in kept:   # a full pile only takes what goes out again
			var room := 1.0e18
			if stuffed[g]:
				room = 0.0
				if piles.has(g):
					for w in outs[at["pile " + g]]:
						room += asks[w]
			for w in kept[g]:
				asks[w] = room / kept[g].size()
		for i in range(count_ - 1, -1, -1):
			if store[i]:
				continue
			if shop[i]:
				var room := cap[i]
				for w in ins[i][0]:   # the dearest goods go first
					asks[w] = maxf(0.0, room) if _gate[w] != 3 else 0.0
					room -= flow[w]
				continue
			var want := 0.0
			if split[i] != null:   # as many bags as the good that is short takes
				want = _bags_for(order[i], split[i], asks)
			for w in outs[i] if split[i] == null else []:
				want += asks[w]
			want = cap[i] if order[i].kind == "hall" else minf(want, cap[i])
			for g in ins[i].size():
				var most: float = minf(want, limit[i][g]) * need[i][g]
				var sum := 0.0
				for w in ins[i][g]:
					sum += flow[w]
				for w in ins[i][g]:
					asks[w] = most * flow[w] / sum if sum > most else most - sum + flow[w]
					if _gate[w] == 3:
						asks[w] = 0.0
		for i in count_:
			if shop[i] or store[i]:
				continue
			if order[i].kind == "pile":
				var rest := PackedInt32Array()   # these only pass on what comes in and nobody else takes
				var spare: float = drop.get(order[i].good, 0.0)
				for w in kept.get(order[i].good, []):
					spare += flow[w]
				for w in outs[i]:
					if _gate[w] == 1:
						flow[w] = asks[w]
						spare -= flow[w]
					elif _gate[w] == 2:
						rest.append(w)
					else:
						flow[w] = 0.0
				if not rest.is_empty():
					_share(maxf(0.0, spare), rest, asks, flow, last)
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
			if split[i] != null:
				for g in split[i]:
					if not split[i][g].is_empty():
						_share(can * bag_parts(order[i])[g], split[i][g], asks, flow, last)
			elif not outs[i].is_empty():
				_share(can, outs[i], asks, flow, last)
				for g in Data.LEFT.get(order[i].kind, {}):
					if known(g):
						for w in outs[i]:
							drop[g] = drop.get(g, 0.0) + flow[w] * Data.LEFT[order[i].kind][g]
	# last, from the shops back: every wire carries just what its card uses
	# Cutting a card back changes what storage gets, so this repeats until the two agree.
	for again in 16:
		var cut := false
		carry.clear()
		_got.clear()
		run.clear()
		into.clear()
		off.clear()
		waste.clear()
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
			if store[i]:
				run[n.id] = 0.0
				for w in ins[i][0]:
					into[good_on[w]] = into.get(good_on[w], 0.0) + flow[w]
					run[n.id] += flow[w]
				continue
			var sent := 0.0
			for w in outs[i]:
				sent += flow[w]
			if split[i] != null:
				sent = _bags_for(n, split[i], flow)
				for g in split[i]:
					var lost: float = sent * bag_parts(n)[g]
					for w in split[i][g]:
						lost -= flow[w]
					if lost > sent * 0.002 and known(g):
						waste.get_or_add(n.id, {})[g] = lost
			if n.kind == "pile":
				off[n.good] = sent
				continue
			rate -= sent * CARDS[n.kind].get("coin", 0.0)
			if n.kind == "hall":
				sent = cap[i]
				for g in ins[i].size():
					var sum := 0.0
					for w in ins[i][g]:
						sum += flow[w]
					sent = minf(sent, sum / need[i][g])
			if n.kind != "hall":   # it can't make more than its goods allow, so what it sends shrinks too
				var most := sent
				for g in ins[i].size():
					var sum := 0.0
					for w in ins[i][g]:
						sum += flow[w]
					most = minf(most, sum / need[i][g])
				if most < sent * 0.9995 and sent > 1e-6:
					cut = true
					for w in outs[i]:
						flow[w] *= most / sent
					for g in waste.get(n.id, {}):
						waste[n.id][g] *= most / sent
					sent = most
			run[n.id] = sent
			for g in Data.LEFT.get(n.kind, {}):
				if known(g):
					into[g] = into.get(g, 0.0) + sent * Data.LEFT[n.kind][g]
			for g in ins[i].size():
				var sum := 0.0
				for w in ins[i][g]:
					sum += flow[w]
				var trim: float = minf(1.0, sent * need[i][g] / sum) if sum > 0.0 else 0.0
				for w in ins[i][g]:
					flow[w] *= trim
		for k in Data.LEFT:   # what is left behind and finds no room is gone
			for g in Data.LEFT[k]:
				if into.has(g) and is_full(g):
					into[g] = minf(into[g], off.get(g, 0.0))
		if again == 15:
			break
		var agree := not cut
		for g in piles:   # an empty pile gives no more than comes in
			var short: float = off.get(g, 0.0) - into.get(g, 0.0)
			if stock.get(g, 0.0) <= 0.001 and short > maxf(0.005 * off[g], 0.0005):
				agree = false
				for w in outs[at["pile " + g]]:
					flow[w] *= into.get(g, 0.0) / off[g]
		for g in kept:   # and a full one takes no more than goes out
			var over: float = into.get(g, 0.0) - off.get(g, 0.0)
			if stuffed[g] and over > maxf(0.005 * into[g], 0.0005):
				var sum := 0.0
				for w in kept[g]:
					sum += flow[w]
				agree = agree and sum <= 0.0
				for w in kept[g]:
					flow[w] *= clampf(1.0 - over / maxf(sum, 1e-12), 0.0, 1.0)
		if agree:
			break
	sold.clear()
	for l in links:
		carry[l.id] = 0.0
	for w in wires:
		var id: int = _wl[w].l.id
		carry[id] = carry.get(id, 0.0) + flow[w]
		if _wl[w].l.has("all") and flow[w] > 1e-9:
			sold.get_or_add(id, {})[good_on[w]] = flow[w]
	for i in count_:   # each card does its part of what the row does
		if order[i].kind != "pile" and _rows[order[i].id].size() > 1:
			var sum: float = run.get(order[i].id, 0.0)
			for m in _rows[order[i].id]:
				run[m.id] = sum * full[m.id] / maxf(cap[i], 1e-9)
	_got.clear()
	_find_limits(order, ins, outs, at, flow, last)
	for n in order:
		for m in _rows[n.id].slice(1) if n.kind != "pile" else []:
			if shorts.has(n.id):
				shorts[m.id] = shorts[n.id]
			if flags.has(n.id):
				flags[m.id] = flags[n.id].duplicate()
				if flags[m.id].size() > 4:
					var part: float = full[m.id] / maxf(full[n.id], 1e-9)
					flags[m.id][3] *= part
					flags[m.id][4] *= part


## How many bags it takes for what is on these wires.
static func _bags_for(n: Dictionary, by: Dictionary, on: PackedFloat64Array) -> float:
	var most := 0.0
	for g in by:
		var sum := 0.0
		for w in by[g]:
			sum += on[w]
		most = maxf(most, sum / bag_parts(n)[g])
	return most


## Shares `amount` over wires: cards first, then shops and Storehouses. Small asks are met in
## full and the rest is split evenly. The Town Hall counts as a card, but leaves the shops and
## Storehouses half, so the goods to build with keep coming.
static func _share(amount: float, out: PackedInt32Array, asks: PackedFloat64Array, flow: PackedFloat64Array, last: PackedByteArray) -> void:
	if out.size() == 1:
		flow[out[0]] = minf(amount, asks[out[0]])
		return
	var hall_ := -1
	var sinks := false
	for w in out:
		if last[w] == 2:
			hall_ = w
		sinks = sinks or last[w] == 1
	var all: float = asks[hall_] if hall_ >= 0 else 0.0
	if hall_ >= 0 and sinks:
		asks[hall_] = minf(all, amount * 0.5)
	for turn in 2:
		var mine := []
		var total := 0.0
		for w in out:
			if (last[w] == 1) == (turn == 1):
				mine.append(w)
				total += asks[w]
		if total <= amount:
			for w in mine:
				flow[w] = asks[w]
			amount -= total
			continue
		mine.sort_custom(func(x, y): return asks[x] < asks[y])
		for i in mine.size():
			var w: int = mine[i]
			flow[w] = minf(asks[w], amount / (mine.size() - i))
			amount -= flow[w]
	if hall_ >= 0:   # nobody else wants it
		asks[hall_] = all
		flow[hall_] += clampf(all - flow[hall_], 0.0, maxf(0.0, amount))


func _good(l: Dictionary) -> String:
	if l.has("all"):   # the good it brings most of now, or "" when it brings nothing
		var most := ""
		for g in sold.get(l.id, {}):
			if most == "" or sold[l.id][g] > sold[l.id][most]:
				most = g
		return most
	return l.g if l.has("g") else CARDS[_by_id[l.a].kind].out


## How freely the pile gives a good to a link that keeps this much of the room filled:
## 1 as much as is asked, 2 only what comes in and nobody else takes, 3 nothing.
func _gate_of(good: String, keep: float) -> int:
	var side := _side_of(good, keep * holds())
	return 1 if side > 0 else 2 if side == 0 else 3


## Is the pile over this mark, under it, or on it?
func _side_of(good: String, mark: float) -> int:
	var over: float = stock.get(good, 0.0) - mark
	return 0 if absf(over) <= maxf(0.0011, mark * 1e-9) else 1 if over > 0.0 else -1


## A Storehouse sends this good to a shop that can sell more.
func _selling(good: String) -> bool:
	for w in _wl.size():
		if _wl[w].g == good and _gate[w] in [1, 2] and is_shop(_by_id[_wl[w].l.b].kind) and busy(_by_id[_wl[w].l.b]) < FLAT_OUT:
			return true
	return false


## What holds each card back, followed along the wires to the card that really does it:
## first which cards could make more if asked, then, from the shops back, who wants more.
func _find_limits(order: Array, ins: Array, outs: Array, at: Dictionary, flow: PackedFloat64Array, last: PackedByteArray) -> void:
	flags.clear()
	shorts.clear()
	var can := []       # card -> it could make more if somebody took it
	var tight := []     # card -> the goods it can't get more of
	var more := func(w: int) -> bool:   # would this wire bring more if its card took more?
		var a: int = at["pile " + _wl[w].g] if _wl[w].pile else at[_wl[w].l.a]
		if can[a] or _gate[w] == 1:
			return true
		if _gate[w] == 3:
			return false
		if waste.get(order[a].id, {}).has(_wl[w].g):
			return true
		var sum := 0.0
		for v in outs[a]:
			sum += flow[v] if _wl[v].g == _wl[w].g else 0.0
		for v in outs[a]:
			if _wl[v].g == _wl[w].g and v != w and last[v] == 1 and flow[v] > 1e-6 and (last[w] != 2 or flow[w] < sum * 0.45):
				return true
		return false
	for i in order.size():
		var n: Dictionary = order[i]
		if n.kind == "pile":
			can.append(false)
			tight.append([])
			continue
		var t := []
		if not is_sink(n.kind):
			var want: Array = takes(n).keys()
			for g in want.size():
				if not Array(ins[i][g]).any(more):
					t.append(want[g])
		tight.append(t)
		shorts[n.id] = t
		can.append(t.is_empty() and busy(n) < FLAT_OUT and full.get(n.id, 0.0) > 0.0)
	var wants := []     # card -> something after it would take more
	wants.resize(order.size())
	for i in range(order.size() - 1, -1, -1):
		var n: Dictionary = order[i]
		if n.kind == "pile" or is_store(n.kind):
			wants[i] = true
			continue
		if is_shop(n.kind):
			wants[i] = busy(n) < FLAT_OUT
			if ins[i][0].is_empty():
				flags[n.id] = ["in", "needs goods", ""]
			elif not wants[i]:
				flags[n.id] = ["out", "shop full", ""]
			continue
		wants[i] = is_hall(n.kind) and not hall_waits()
		for w in outs[i]:
			var b: int = at[_wl[w].l.b]
			var to: Dictionary = order[b]
			if is_store(to.kind):
				wants[i] = wants[i] or not is_full(_wl[w].g) or _selling(_wl[w].g)
			elif wants[b] and (is_shop(to.kind) or (busy(to) < FLAT_OUT and _wl[w].g in tight[b])):
				wants[i] = true
		if broke and CARDS[n.kind].has("coin"):
			flags[n.id] = ["in", "no coins", ""]
		var want: Array = takes(n).keys()
		for g in want.size():
			if ins[i][g].is_empty() and not flags.has(n.id):
				flags[n.id] = ["in", "no " + ("ore" if is_forge(n.kind) and ORES.has(want[g]) else ITEMS[want[g]][0]), want[g]]
		if is_hall(n.kind) and hall_waits() and not flags.has(n.id):
			flags[n.id] = ["out", "saving up", ""]
		if flags.has(n.id):
			continue
		if outs[i].is_empty() and not is_hall(n.kind):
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
	return full.get(n.id, 0.0) * takes(n)[good]


func gets(n: Dictionary, good: String) -> float:
	var head: Dictionary = row(n)[0]
	var key: String = good + str(head.id)
	if dirty or not _got.has(key):   # drawn on every card in every frame, so it is looked up once
		var sum := 0.0
		for l in _links_in(n):
			if l.has("all"):
				sum += sold.get(l.id, {}).get(good, 0.0)
			elif _good(l) == good:
				sum += carry.get(l.id, 0.0)
		_got[key] = sum
	return _got[key] * share(n)


## The links that come in to a card or to one strapped to it.
func _links_in(n: Dictionary) -> Array:
	if _ins_ok and not dirty:
		return _ins.get(row(n)[0].id, [])
	var ids := {}
	for m in row(n):
		ids[m.id] = true
	return links.filter(func(l): return ids.has(l.b))


## Does this link carry the good, or would it?
func brings(l: Dictionary, good: String) -> bool:
	if is_mixed(_by_id[l.a].kind):
		return good in parts_on(l)
	if is_store(_by_id[l.b].kind):
		return _good(l) == good
	if not l.has("all"):
		return _good(l) == good
	return is_shop(_by_id[l.b].kind) or good in (hall_goods(l) if is_hall(_by_id[l.b].kind) else store_goods(l))


func has_input(n: Dictionary, good: String) -> bool:
	var key: String = "?" + good + str(row(n)[0].id)
	if dirty or not _got.has(key):
		_got[key] = _links_in(n).any(func(l): return brings(l, good))
	return _got[key]


## The card a shortage comes from: follows it back to one that is already doing all it can.
func culprit(n: Dictionary) -> Dictionary:
	var c := n
	while flags.has(c.id) and flags[c.id][0] == "in":
		var from := links.filter(func(l): return strapped(l.b, c.id) and brings(l, flags[c.id][2]))
		if from.is_empty() or is_store(_by_id[from[0].a].kind):
			break
		c = _by_id[from[0].a]
	return c


## The card that holds back the most others, and how many: [card, how many], or nothing.
func slowest() -> Array:
	if dirty:
		solve()
	var many := {}
	for n in nodes:
		if row(n)[0].id != n.id or not flags.has(n.id) or flags[n.id][0] != "in" or is_hall(n.kind) or not has_input(n, flags[n.id][2]):
			continue
		var c := culprit(n)
		if not flags.has(c.id) and not strapped(c.id, n.id):
			var head: int = row(c)[0].id
			many[head] = many.get(head, 0) + 1
	if many.is_empty():
		return []
	var most: int = many.keys().reduce(func(a, b): return b if many[b] > many[a] else a)
	return [_by_id[most], many[most]]


## What a card is up to, in plain words.
func state(n: Dictionary) -> String:
	if dirty:
		solve()
	var f: Array = flags.get(n.id, [])
	var pct := clampi(roundi(busy(n) * 100), 0, 99)
	if is_store(n.kind):
		var top: Array = stock.keys().filter(func(g): return into.has(g) and is_full(g)).map(func(g): return ITEMS[g][0])
		if not links.any(func(l): return l.b == n.id or l.a == n.id):
			return "Link cards to it to fill it. Drag from it to a card to send goods out."
		return "No room for more %s. Upgrade it to hold more, or link it to a Market." % " or ".join(top.slice(0, 3)) if not top.is_empty() else "There is room for more."
	if broke and CARDS[n.kind].has("coin"):
		return "Waiting in the harbour. It sails again once you have %s coins." % _round(ship_wants())
	var lost := wasted(n)
	if not lost.is_empty() and (f.is_empty() or f[0] == "out"):
		return "Losing %s a minute. Link it to a card that uses them, or to a Storehouse." % " and ".join(lost.keys().map(func(g): return "%d %s" % [maxi(1, roundi(lost[g] * 60.0)), ITEMS[g][0]]))
	if is_hall(n.kind) and takes(n).is_empty():
		return "As grand as it gets."
	if is_shop(n.kind):
		if not f.is_empty():
			return "Nothing to sell yet. Link a card to it." if f[0] == "in" else "Selling as much as it can. Upgrade it to sell more."
		return "It could sell more. Link more goods to it, or a Storehouse."
	if not f.is_empty() and f[0] == "in" and not has_input(n, f[2]):
		return "Stopped. Link a card that makes %s." % ("ore" if is_forge(n.kind) and ORES.has(f[2]) else ITEMS[f[2]][0])
	if not is_hall(n.kind) and not links.any(func(l): return strapped(l.a, n.id)):
		return "Stopped. Its %s have nowhere to go: link it to a card that uses them, a Storehouse or a shop." % ITEMS[CARDS[n.kind].out][0] if ITEMS[CARDS[n.kind].out][0].ends_with("s") else "Stopped. Its %s has nowhere to go: link it to a card that uses it, a Storehouse or a shop." % ITEMS[CARDS[n.kind].out][0]
	if is_hall(n.kind) and hall_waits() and (f.is_empty() or f[0] == "out"):
		var left := hall_left()
		var big: Array = left.keys().filter(func(g): return left[g] > holds() + 0.01)
		if not big.is_empty():
			return "Waiting. It needs more %s than you have room for: upgrade a Storehouse, or link a card straight to the Town Hall." % ITEMS[big[0]][0]
		return "Waiting. It starts once storage has all it needs for this level."
	if is_hall(n.kind) and busy(n) >= FLAT_OUT:
		return "It gets all it needs."
	if busy(n) >= FLAT_OUT:
		return "Working at full speed. %s to make more." % ("Upgrade it" if can_grow(n) else "Strap another one to it")
	if f.is_empty():
		return "Working at %d%% speed." % pct
	if f[0] == "in":
		var c := culprit(n)
		if flags.has(c.id) and links.any(func(l): return strapped(l.b, c.id) and is_store(_by_id[l.a].kind) and brings(l, flags[c.id][2])):
			var g: String = flags[c.id][2]
			return "Working at %d%% speed. Storage is out of %s: make more." % [pct, ITEMS[g][0]]
		var what: String = CARDS[c.kind].name
		return "Working at %d%% speed. To fix it, " % pct + ("see what the %s is missing." % what if flags.has(c.id) else ("upgrade the %s." if can_grow(c) else "strap another %s to the one you have.") % what)
	return "Working at %d%% speed. What it's linked to doesn't need more right now." % pct


# ---------------- time ----------------

func step(dt: float) -> void:
	if dirty:
		solve()
	played += dt
	credits = maxf(0.0, credits + rate * dt)
	for n in nodes:
		n.made += run.get(n.id, 0.0) * dt
		if n.left > 0.0:
			n.left -= dt
			if n.left <= 0.001:
				n.left = 0.0
				n.tier = maxi(n.tier + 1, n.get("to", 0))
				n.erase("to")
				dirty = true
				events.append({"k": "built", "id": n.id})
		if is_hall(n.kind) and hall <= HALL.size():
			hall_work += run.get(n.id, 0.0) * dt
			if hall_work >= hall_time() - 0.05:
				_grow_hall()
	var most := holds()
	for g in ITEMS:
		var gain: float = into.get(g, 0.0) - off.get(g, 0.0)
		if gain == 0.0:
			continue
		var was: float = stock.get(g, 0.0)
		stock[g] = clampf(was + gain * dt, 0.0, maxf(most, was))
		for mark in _floors.get(g, {}):   # stop on the mark a Storehouse keeps, not past it
			var before := signi(int(was > mark)) - signi(int(was < mark))
			var after := signi(int(stock[g] > mark)) - signi(int(stock[g] < mark))
			var near: bool = absf(was - mark) <= maxf(0.0011, mark * 1e-9)
			if before * after < 0 and not near:
				stock[g] = mark
			if near != (_side_of(g, mark) == 0):
				dirty = true
		if (stock[g] >= most - 0.001) != (was >= most - 0.001) or (stock[g] <= 0.001) != (was <= 0.001):
			dirty = true   # full or empty now: goods run differently
	if study != "":
		study_left -= dt
		if study_left <= 0.001:
			studies[study] = true
			events.append({"k": "study", "id": study})
			study = ""
			_fx.clear()
			dirty = true
	if not queue.is_empty():
		_run_queue()
	_check_hall()
	_check_ship()
	_look_in_bags(dt)
	_look_for_relic(dt)


func _look_for_relic(dt: float) -> void:
	var left := RELICS.keys().filter(func(r): return not relics.has(r))
	if left.is_empty() or not run.values().any(func(v): return v > 0.0):
		return
	var each: float = float(left.size()) / RELICS.size() / (FIND_DAYS * 86400.0) * (1.0 + fx("find"))
	if rng.randf() < 1.0 - exp(-each * dt):
		_any_relic()


## One that isn't found yet, more likely a common one.
func _any_relic() -> void:
	var left := RELICS.keys().filter(func(r): return not relics.has(r))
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
		dt = minf(dt, maxf(next_change(), 0.5))
		step(dt)
		left -= dt


## Seconds until a pile runs full or empty, or the Town Hall grows.
func next_change() -> float:
	if dirty:
		solve()
	var t := INF
	var most := holds()
	if rate < 0.0:
		t = credits / -rate if credits > 0.0 else 0.5
	elif broke and rate > 0.0:
		t = maxf(0.5, (ship_wants() - credits) / rate)
	for g in ITEMS:
		var gain: float = into.get(g, 0.0) - off.get(g, 0.0)
		var have: float = stock.get(g, 0.0)
		if gain > 1e-9 and have < most - 0.001:
			t = minf(t, (most - have) / gain)
		elif gain < -1e-9 and have > 0.001:
			t = minf(t, have / -gain)
		for mark in _floors.get(g, {}):
			if absf(gain) > 1e-9 and _side_of(g, mark) != 0 and (mark - have) / gain > 0.0:
				t = minf(t, (mark - have) / gain)
	if study != "":
		t = minf(t, maxf(study_left, 0.002))
	for e in _queue_needs() if not queue.is_empty() else []:
		var w := wait_for(e[1])
		if w > 0.01:
			t = minf(t, w)
	for n in nodes:
		if is_hall(n.kind) and run.get(n.id, 0.0) > 0.0:
			t = minf(t, (hall_time() - hall_work) / run[n.id])
	return t


## Work done while the game was closed.
func away(seconds: float) -> Dictionary:
	var before := credits
	var had := hall
	var pile := stock.duplicate()
	var old := relics.keys()
	var busy_now := nodes.filter(func(n): return n.left > 0.0)
	advance(clampf(seconds, 0.0, AWAY_MAX), 300.0)
	events.clear()
	var more := {}
	for g in stock:
		if stock[g] - pile.get(g, 0.0) >= 1.0:
			more[g] = stock[g] - pile.get(g, 0.0)
	return {"seconds": seconds, "credits": credits - before, "hall": hall - had, "goods": more, "built": busy_now.filter(func(n): return n.left <= 0.0).size(), "relics": relics.keys().filter(func(r): return not old.has(r))}


# ---------------- tidying ----------------

## Lays the cards out in rows, makers above users, each near what feeds it.
func tidy() -> void:
	var depth := {}
	var rows := {}
	var rank := ITEMS.keys()
	var order := nodes.duplicate()
	var place := func(n: Dictionary) -> float:
		return rank.find(CARDS[n.kind].out) if CARDS[n.kind].out != "" else 9999.0
	order.sort_custom(func(x, y): return place.call(x) < place.call(y))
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
	for n in order.filter(func(x): return is_store(x.kind) and not links.any(func(l): return l.b == x.id)):   # just above what it feeds
		var to := links.filter(func(l): return l.a == n.id).map(func(l): return depth[l.b])
		if not to.is_empty():
			depth[n.id] = maxi(0, to.min() - 1)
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
	var ns := nodes.map(func(n): return {"id": n.id, "kind": n.kind, "x": n.pos.x, "y": n.pos.y, "tier": n.tier, "made": n.made, "left": n.left, "to": n.get("to", 0), "paid": n.paid, "goods": n.goods, "good": n.get("good", ""), "keep": n.get("keep", 1.0)})
	return {"v": 17, "nodes": ns, "links": links.duplicate(true), "stock": stock.duplicate(), "hall": hall, "hall_work": hall_work, "hall_on": hall_on, "broke": broke, "relics": relics.keys(),
		"credits": credits, "played": played, "guide": guide, "next_id": _next, "queue": queue.duplicate(),
		"studies": studies.keys(), "study": study, "study_left": study_left, "towns": towns.duplicate(), "gifts": gifts}


func from_dict(d: Dictionary) -> void:
	var v := int(d.get("v", 1))
	if v in [5, 6]:   # only trials of this version wrote these
		start()
		return
	if v < 15:
		d = _without_sorters(d)
	credits = float(d.get("credits", 0.0))
	played = float(d.get("played", 0.0))
	guide = int(d.get("guide", -1)) if v >= 10 else -1
	if guide >= 1 and v == 14:   # a trial with one more step at the start
		guide -= 1
	hall = int(d.get("hall", 1))
	hall_work = float(d.get("hall_work", 0.0))
	hall_on = bool(d.get("hall_on", false))
	broke = bool(d.get("broke", false))
	for g in d.get("stock", {}):
		if ITEMS.has(g):
			stock[g] = float(d.stock[g])
	if v < 10:
		_hall_from_levels(d, v)
	for r in d.get("relics", []):
		if RELICS.has(r):
			relics[r] = true
	for t in d.get("studies", []):
		if STUDIES.has(t):
			studies[t] = true
	study = str(d.get("study", "")) if STUDIES.has(str(d.get("study", ""))) else ""
	study_left = float(d.get("study_left", 0.0))
	for t in d.get("towns", {}):
		if TOWNS.has(t):
			towns[t] = clampi(int(d.towns[t]), 0, Data.TOWN_MAX)
	gifts = int(d.get("gifts", 0))
	_fx.clear()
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
		if kind == "export":   # before 17 storage had an Import and an Export
			kind = "store"
		if not CARDS.has(kind):
			continue
		var m := {"id": int(n.id), "kind": kind, "pos": Vector2(n.x, n.y) if v >= 9 else Vector2(n.x, snappedf(n.y * 7.0 / 6.0, GRID)), "tier": clampi(tier, 1, MAX_SIZE), "made": float(n.get("made", 0.0)), "left": float(n.get("left", 0.0))}
		var paid := copy_cost(kind, seen.get(kind, 0))   # older saves don't say what a card has cost
		seen[kind] = seen.get(kind, 0) + 1
		for t in range(1, m.tier + (1 if m.left > 0.0 else 0)):
			paid += old_price(kind, t)
		m.paid = float(n.get("paid", paid))
		m.goods = n.get("goods", {})
		if m.left > 0.0:
			m.to = clampi(int(n.get("to", 0)), m.tier + 1, MAX_SIZE)
		if is_store(kind):
			m.good = str(n.get("good", "all")) if v >= 17 or n.kind == "export" else "all"
			if not ITEMS.has(m.good):
				m.good = "all"
			m.keep = float(n.get("keep", 1.0)) if v >= 17 or n.kind == "export" else 1.0
		nodes.append(m)
		_by_id[m.id] = m
		_next = maxi(_next, m.id + 1)
	_next = maxi(_next, int(d.get("next_id", 1)))
	queue = d.get("queue", []).map(func(id): return int(id)).filter(func(id): return _by_id.has(id))
	for l in d.get("links", []):
		_next = maxi(_next, int(l.id) + 1)
	for l in d.get("links", []):
		if _by_id.has(int(l.a)) and _by_id.has(int(l.b)) and is_store(_by_id[int(l.a)].kind):
			_load_store_link(l, d, v)
			continue
		if _by_id.has(int(l.a)) and _by_id.has(int(l.b)) and cant_link(_by_id[int(l.a)], _by_id[int(l.b)], true) == "":
			var fresh := {"id": int(l.id), "a": int(l.a), "b": int(l.b)}
			if l.has("g"):
				fresh.g = l.g
			if l.has("all") or (is_mixed(_by_id[int(l.a)].kind) and not l.has("g")):
				fresh.all = true
			links.append(fresh)
	for n in nodes if v < 17 else []:   # one that sold nothing starts out selling only what doesn't fit
		if is_store(n.kind) and not links.any(func(l): return l.a == n.id and is_shop(_by_id[l.b].kind)):
			n.keep = 1.0
	dirty = true
	if v < 10 and not nodes.is_empty():   # boards from before there was a pile
		var low: Vector2 = nodes[0].pos
		for n in nodes:
			low = Vector2(minf(low.x, n.pos.x), maxf(low.y, n.pos.y))
		add("store", low + Vector2(0, 270))
		add("hall", low + Vector2(180, 270))
		for g in ["planks", "copper"]:
			stock[g] = holds()
	if v < 5:
		if nodes.is_empty():
			start()
		tidy()


## Before 15 a Sorter split the mixed bags. What was linked to one now links straight to where
## the Sorter sent it, all that was spent on it comes back, and stored bags are split.
static func _without_sorters(old: Dictionary) -> Dictionary:
	var d := old.duplicate(true)
	if not d.has("stock"):
		d.stock = {}
	for bag in BAGS:
		for g in BAGS[bag].parts if d.stock.has(bag) else {}:
			d.stock[g] = float(d.stock.get(g, 0.0)) + float(d.stock[bag]) * BAGS[bag].parts[g]
		d.stock.erase(bag)
	var gone := {}      # Sorter -> the first one of its row
	for n in d.get("nodes", []):
		if n.kind == "sorter":
			gone[int(n.id)] = int(n.id)
			d.credits = float(d.get("credits", 0.0)) + float(n.get("paid", 0.0))
			for g in n.get("goods", {}):
				d.stock[g] = float(d.stock.get(g, 0.0)) + float(n.goods[g])
		elif n.kind == "export" and BAGS.has(str(n.get("good", ""))):
			n.good = ""
	var sorters: Array = d.get("nodes", []).filter(func(n): return n.kind == "sorter")
	for turn in sorters.size():
		for a in sorters:
			for b in sorters:
				if a.get("bag", "") == b.get("bag", "") and a.y == b.y and absf(a.x - b.x) == SIZE.x + GRID:
					gone[int(b.id)] = mini(gone[int(a.id)], gone[int(b.id)])
					gone[int(a.id)] = gone[int(b.id)]
	var kept := []
	var next := int(d.get("next_id", 1))
	for l in d.get("links", []):
		next = maxi(next, int(l.id) + 1)
		if not gone.has(int(l.a)) and not gone.has(int(l.b)) and not BAGS.has(str(l.get("g", ""))):
			kept.append(l)
	for l in d.get("links", []):
		for m in d.links if gone.has(int(l.b)) and not l.has("g") and not l.has("all") else []:
			if gone.has(int(m.a)) and gone[int(m.a)] == gone[int(l.b)] and not kept.any(func(x): return int(x.a) == int(l.a) and int(x.b) == int(m.b)):
				var straight: Dictionary = m.duplicate()
				straight.a = l.a
				straight.id = next
				next += 1
				kept.append(straight)
	d.next_id = next
	d.links = kept
	d.nodes = d.get("nodes", []).filter(func(n): return n.kind != "sorter")
	return d


## A link out of a Storehouse, from any save.
func _load_store_link(l: Dictionary, d: Dictionary, v: int) -> void:
	var a: Dictionary = _by_id[int(l.a)]
	var b: Dictionary = _by_id[int(l.b)]
	var fresh := {"id": int(l.id), "a": a.id, "b": b.id}
	if l.has("g"):
		fresh.g = l.g
	else:
		fresh.all = true
		if l.has("ore"):
			fresh.ore = l.ore
	if v < 11:
		if l.has("g") and is_hall(b.kind):   # linked for all it wants: it can go on that way at every level
			var given: Array = d.links.filter(func(x): return int(x.b) == b.id and x.has("g")).map(func(x): return x.g)
			if hall_takes().keys().all(func(g): return g in given):
				fresh.erase("g")
				fresh.all = true
		elif not l.has("g"):   # these were sold down to nothing, the rest only once storage was full
			for g in d.get("for_sale", []).filter(func(x): return ITEMS.has(x)):
				var at := nodes.filter(func(n): return is_store(n.kind) and n.good == g)
				var from: Dictionary = at[0] if not at.is_empty() else add("store", free_spot(b.pos + Vector2(-150, -120)))
				from.good = g
				from.keep = 0.0
				if at.is_empty():
					from.paid = 0.0
				link(from, b)
	if is_store(b.kind) or not (fresh.has("all") or is_shop(b.kind) or takes(b).has(fresh.g)):
		return
	if not links.any(func(x): return x.a == a.id and x.b == b.id and x.get("g", "") == fresh.get("g", "")):
		links.append(fresh)


## The nearest spot on the grid where a card fits.
## Where these cards can go together, as close to `by` from where they are (id -> place) as they fit.
func group_spot(from: Dictionary, by: Vector2) -> Vector2:
	var rest := nodes.filter(func(n): return not from.has(n.id))
	var off := by.snapped(Vector2(GRID, GRID))
	for ring in 60:
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var to := off + Vector2(x, y) * GRID
				if not from.values().any(func(p): return rest.any(func(n): return absf(n.pos.x - p.x - to.x) < SIZE.x + GRID * 0.5 and absf(n.pos.y - p.y - to.y) < SIZE.y + GRID * 0.5)):
					return to
	return Vector2.ZERO


func free_spot(near: Vector2, skip = null) -> Vector2:
	var c := near.snapped(Vector2(GRID, GRID))
	for ring in 60:
		var best = null
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var p := c + Vector2(x, y) * GRID
				if nodes.any(func(n): return n != skip and Rect2(n.pos, SIZE).grow(GRID * 0.5).intersects(Rect2(p, SIZE))):
					continue
				if best == null or p.distance_to(near) < best.distance_to(near):
					best = p
		if best != null:
			return best
	return c


## The price of a building that is gone, at what its size costs now.
static func old_worth(kind: String, tier: int) -> float:
	var c: float = Data.OLD_COST.get(kind, 0.0)
	var sum := c
	for t in range(1, tier):
		sum += c * 2.0 * pow(4.0, t - 1)
	return sum


## Skill levels are gone: the Town Hall starts where the two best of them had got to.
func _hall_from_levels(d: Dictionary, v: int) -> void:
	var lvs := []
	for k in d.get("xp", {}):
		var x := float(d.xp[k])
		lvs.append(old_level(x) if v < 5 else clampi(1 + floori(98.0 * pow(x / 9.0e8, 0.2) + 0.0001), 1, 99))
	lvs.sort()
	var best: float = (lvs[-1] + lvs[-2]) * 0.5 if lvs.size() > 1 else 1.0
	for k in CARDS:
		if CARDS[k].lv <= best and not is_hall(k):
			hall = maxi(hall, CARDS[k].hall)


## What an upgrade cost when it cost coins.
static func old_price(kind: String, size: int) -> float:
	var c: Dictionary = CARDS[kind]
	var each: float = c.rate * (ITEMS[c.out][1] if c.out != "" else c.get("worth", 10.0))
	return ceilf(each * pow(GROW, size - 1) * 12.0 * pow(2.6, mini(size, 8) - 1) * pow(1.03, maxi(size - 8, 0)))


## The level an old save's xp stood for.
static func old_level(total: float) -> int:
	var sum := 0.0
	var each := 110.0
	var lv := 1
	while lv < 99:
		sum += roundf(each)
		if total < sum:
			break
		lv += 1
		each *= 1.32 if lv <= 30 else 1.13
	return lv
