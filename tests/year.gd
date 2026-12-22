extends SceneTree
## Dev-only: plays a whole year the plain way: one of each card, everything linked, and
## upgrades for whatever holds the Town Hall or the pile back. Args: visits a day, most days
const Lab = preload("res://scripts/lab.gd")
var taps := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 4.0
	var days := float(a[1]) if a.size() > 1 else 500.0
	var lab = Lab.new()
	lab.rng.seed = 1
	lab.start()
	wire(lab)
	var t := 0.0
	var n := 0
	var sum := [0, 0, 0.0, 0.0, 0]
	var began_ms := Time.get_ticks_msec()
	while t < days * 86400.0 and lab.hall <= Lab.HALL.size():
		var was := taps
		var began := t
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
			print("%7s  hall %d (%d%%)  cards %d  sizes %d-%d, store %d | a visit: %.1f taps, %.1f min, next thing in %.1fh, empty %d of %d | %s" % [when(t), lab.hall, 100 * lab.hall_work / lab.hall_time() if lab.hall <= Lab.HALL.size() else 0, lab.nodes.size(), lab.nodes.reduce(func(m, x): return mini(m, x.tier) if x.kind != "hall" else m, 99), lab.nodes.reduce(func(m, x): return maxi(m, x.tier), 0), one(lab, "store").tier, float(sum[1]) / sum[0], sum[2] / sum[0], sum[3] / sum[0], sum[4], sum[0], lab.state(one(lab, "hall"))])
			sum = [0, 0, 0.0, 0.0, 0]
		var gap: float = 86400.0 / visits if t > 7200.0 else 1800.0
		lab.advance(gap)
		t += gap
		told(lab, t)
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
	for x in wanted(lab).slice(0, 4):
		least = minf(least, maxf(x.left, lab.wait_for(lab.up_cost(x))))
	for k in Lab.CARDS:
		if k != "export" and lab.open(k) and one(lab, k) == null:
			least = minf(least, lab.wait_for(lab.goods_for(k), lab.cost(k)))
	return least


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


func wire(lab) -> void:
	lab.links.clear()
	for n in lab.nodes:
		if n.kind in ["hall"] or Lab.is_sink(n.kind):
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
	var add := func(x): if x != null and x.kind != "hall" and not out.has(x): out.append(x)
	add.call(root(lab, one(lab, "hall")))
	var need := {}
	for n in lab.nodes:
		if n.kind != "hall" and n.left <= 0.0:
			var c: Dictionary = lab.up_cost(n)
			for g in c:
				need[g] = need.get(g, 0.0) + c[g]
	var st = one(lab, "store")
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
		if k != "export" and lab.open(k) and one(lab, k) == null and lab.buy(k, Vector2.ZERO) != null:
			wire(lab)
			taps += 3
	for i in 60:
		var did := false
		var list := wanted(lab)
		for j in list.size():
			var x: Dictionary = list[j]
			if x.left > 0.0:
				continue
			var c: Dictionary = lab.up_cost(x)
			# the pressing ones take what they need, the rest only what can be spared
			if j > 3 and c.keys().any(func(g): return c[g] > 0.4 * lab.stock.get(g, 0.0)):
				continue
			if lab.upgrade(x):
				taps += 1
				did = true
				break
		if not did:
			return
