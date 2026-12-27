extends SceneTree
## Dev-only: plays to the end the plain way: everything linked, a row of up to 4 of each card,
## and upgrades for whatever holds the Town Hall or the pile back. Args: visits a day, most days
const Lab = preload("res://scripts/lab.gd")
var taps := 0
var held := false
var holds_n := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 4.0
	var days := float(a[1]) if a.size() > 1 else 500.0
	var lab = Lab.new()
	lab.rng.seed = 1
	lab.start()
	for n in lab.nodes:
		n.pos = Vector2(0, 270 * Lab.CARDS.keys().find(n.kind))
	lab.moved()
	wire(lab)
	var t := 0.0
	var n := 0
	var sum := [0, 0, 0.0, 0.0, 0]
	var began_ms := Time.get_ticks_msec()
	while t < days * 86400.0 and lab.hall <= Lab.HALL.size():
		var was := taps
		var began := t
		if held:
			held = false
			wire(lab)
		var wait_ := 0.0
		# stay while the next thing is less than two minutes off, then come back later
		while true:
			play(lab)
			wait_ = next_in(lab)
			if wait_ > 120.0 or t - began > 2400.0:
				break
			var dt := maxf(5.0, wait_)
			lab.advance(dt)
			t += dt
			told(lab, t)
		n += 1
		sum = [sum[0] + 1, sum[1] + taps - was, sum[2] + (t - began) / 60.0, sum[3] + minf(wait_, 86400.0) / 3600.0, sum[4] + (1 if taps == was else 0)]
		if n <= 8 or (t < 8 * 86400.0 and n % 4 == 0) or n % 120 == 0:
			print("%7s  hall %d (%d%%)  cards %d  (most of one: %s)  sizes %d-%d, store %d | a visit: %.1f taps, %.1f min, next thing in %.1fh, empty %d of %d | %s" % [when(t), lab.hall, 100 * lab.hall_work / lab.hall_time() if lab.hall <= Lab.HALL.size() else 0, lab.nodes.size(), most_of(lab), lab.nodes.reduce(func(m, x): return mini(m, x.tier) if x.kind != "hall" else m, 99), lab.nodes.reduce(func(m, x): return maxi(m, x.tier), 0), one(lab, "store").tier, float(sum[1]) / sum[0], sum[2] / sum[0], sum[3] / sum[0], sum[4], sum[0], lab.state(one(lab, "hall"))])
			sum = [0, 0, 0.0, 0.0, 0]
		spare(lab)
		for k in Lab.STUDIES:
			lab.begin_study(k)
		for k in Lab.TOWNS:
			lab.supply(k)
		while lab.gifts > 0:
			lab.take_gift(["coins", "goods", "time"][lab.gifts % 3])
		var gap: float = 86400.0 / visits if t > 7200.0 else 1800.0
		lab.advance(gap)
		t += gap
		told(lab, t)
	print("pile first %d times" % holds_n)
	print("took %d s" % ((Time.get_ticks_msec() - began_ms) / 1000.0))
	quit()


func told(lab, t: float) -> void:
	for e in lab.events:
		if e.k == "hall":
			print("   ** Town Hall %d at %s" % [e.lv, when(t)])
			wire(lab)
	lab.events.clear()


func one(lab, kind: String):
	for n in lab.nodes:
		if n.kind == kind:
			return n
	return null


## Seconds until something worth buying can be bought.
func next_in(lab) -> float:
	if lab.dirty:
		lab.solve()
	var least := INF
	var first := wanted(lab).slice(0, 4)
	for j in first.size():
		var x: Dictionary = first[j]
		var nc := next_cost(lab, x, j)
		if lab.building(x) != null or not nc.is_empty():
			least = minf(least, maxf(lab.building(x).left if lab.building(x) != null else 0.0, lab.wait_for(nc, 0.0 if lab.can_grow(x) else lab.cost(x.kind))))
	for k in Lab.CARDS:
		if not k in ["export"] + Lab.Data.RETIRED and lab.open(k) and one(lab, k) == null:
			least = minf(least, lab.wait_for(lab.goods_for(k), lab.cost(k)))
	return least


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


func wire(lab) -> void:
	lab.links.clear()
	for g in ["sawdust", "bran"]:
		if lab.nodes.any(func(m): return m.kind != "hall" and lab.takes(m).has(g)) and not lab.nodes.any(func(m): return Lab.is_export(m.kind) and m.good == g):
			var x: Dictionary = lab.add("export", Vector2(-3000 - 300 * lab.nodes.size(), 0))
			x.good = g
	for n in lab.nodes:
		if n.kind in ["hall"] or Lab.is_sink(n.kind):
			continue
		if Lab.is_export(n.kind):   # leftovers go back out to the cards that use them
			for m in lab.nodes:
				if lab.takes(m).has(n.good) and m.kind != "hall":
					lab.link(n, m)
			continue
		if Lab.is_mixed(n.kind):
			for m in lab.nodes:
				if not Lab.is_shop(m.kind) and (not Lab.is_forge(m.kind) or Lab.CARDS[m.kind]["in"].keys().any(func(g): return Lab.bag_parts(n).has(g))):
					lab.link(n, m)
			continue
		for m in lab.nodes:
			if Lab.is_sink(m.kind) or lab.takes(m).has(Lab.CARDS[n.kind].out):   # each Forge stays on its ore
				lab.link(n, m)
	lab.dirty = true


## Cards worth upgrading, the most pressing first.
func wanted(lab) -> Array:
	if lab.dirty:
		lab.solve()
	var out := []
	var add := func(x): if x != null and x.kind != "hall" and not out.has(lab.row(x)[0]): out.append(lab.row(x)[0])
	add.call(root(lab, one(lab, "hall")))
	var need := {}
	for n in lab.nodes:
		if n.kind != "hall" and lab.row(n)[0].id == n.id and lab.building(n) == null:
			var c := next_cost(lab, n, 1)
			for g in c:
				need[g] = need.get(g, 0.0) + c[g]
	var st = one(lab, "store")
	for n in lab.nodes:   # room for whatever is next
		if n.kind != "hall" and next_cost(lab, n, 0).values().any(func(v): return v > lab.holds() * 0.9):
			add.call(st)
			break
	for g in need:
		if need[g] * 0.4 > lab.holds():
			add.call(st)
	var slow := need.keys()
	slow.sort_custom(func(x, y): return need[x] / maxf(lab.into.get(x, 0.0), 0.001) > need[y] / maxf(lab.into.get(y, 0.0), 0.001))
	for g in slow.slice(0, 3):
		for k in Lab.CARDS:
			if Lab.CARDS[k].out == g:
				var m = one(lab, k)
				if m != null:
					add.call(root(lab, m) if lab.busy(m) < Lab.FLAT_OUT else m)
	for n in lab.nodes:
		if n.kind != "hall" and lab.busy(n) >= Lab.FLAT_OUT:
			add.call(n)
	return out


## The card at the bottom of a shortage.
func root(lab, n):
	return lab.culprit(n)


func play(lab) -> void:
	for k in Lab.CARDS:
		if not k in ["export"] + Lab.Data.RETIRED and lab.open(k) and one(lab, k) == null and lab.buy(k, Vector2(0, 270 * Lab.CARDS.keys().find(k))) != null:
			wire(lab)
			taps += 3
	for i in 60:
		var did := false
		var list := wanted(lab)
		for j in list.size():
			var x: Dictionary = list[j]
			if lab.building(x) != null:
				continue
			var c := next_cost(lab, x, j)
			if c.is_empty() or not lab.has_goods(c) or (not lab.can_grow(x) and lab.credits < lab.cost(x.kind)):
				continue
			if j > 3 and c.keys().any(func(g): return c[g] > 0.4 * lab.stock.get(g, 0.0)):
				continue
			did = lab.upgrade(x) if lab.can_grow(x) else lab.buy(x.kind, lab.row(x)[-1].pos + Vector2(Lab.SIZE.x + Lab.GRID, 0)) != null
			if did:
				taps += 1
			if did:
				break
		if not did:
			return


## What the next step for this row takes: upgrades up to the limit, then a copy.
func next_cost(lab, x: Dictionary, j: int) -> Dictionary:
	if lab.can_grow(x):
		return lab.up_cost(x)
	if j < 4 and not content(lab) and lab.row(x).size() < Lab.FULL_ROW:
		return lab.goods_for(x.kind)
	return {}


func most_of(lab) -> String:
	var c := {}
	var all := 0
	for n in lab.nodes:
		c[n.kind] = c.get(n.kind, 0) + 1
		all += 1
	var k := c.keys()
	k.sort_custom(func(p, q): return c[p] > c[q])
	return "all %d, %s %d, %s %d" % [all, k[0], c[k[0]], k[1], c[k[1]]]


## What a player does when the pile gets none of a good it needs: the makers of it feed
## only the pile until the next visit.
func spare(lab) -> void:
	if content(lab):
		return
	var first := wanted(lab).slice(0, 4)
	for j in first.size():
		var c := next_cost(lab, first[j], j)
		for g in c:
			if lab.stock.get(g, 0.0) < c[g] and lab.into.get(g, 0.0) * 86400.0 < c[g]:
				for l in lab.links.duplicate():
					if lab._good(l) == g and not lab.nodes.any(func(m): return m.id == l.b and Lab.is_sink(m.kind)):
						lab.links.erase(l)
						held = true
	if held:
		holds_n += 1
		lab.dirty = true


## The Town Hall gets all it needs, so there is no call for more cards.
func content(lab) -> bool:
	if lab.dirty:
		lab.solve()
	return lab.busy(one(lab, "hall")) >= Lab.FLAT_OUT
