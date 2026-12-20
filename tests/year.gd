extends SceneTree
## Dev-only: plays a whole year the plain way: buy what opens, wire it, upgrade what runs
## flat out. Args: visits a day, most days, seed
const Lab = preload("res://scripts/lab.gd")
var taps := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 3.0
	var days := float(a[1]) if a.size() > 1 else 600.0
	var lab = Lab.new()
	lab.rng.seed = int(a[2]) if a.size() > 2 else 1
	lab.start()
	wire(lab)
	var t := 0.0
	var done := {}
	var n := 0
	var sum := [0, 0.0, 0.0, 0]   # visits, taps, minutes and waits since the last line
	while t < days * 86400.0 and done.size() < Lab.SKILLS.size():
		# stay while the next thing is less than three minutes off, then come back later
		var was := taps
		var began := t
		var wait_ := 0.0
		while true:
			play(lab)
			wait_ = next_in(lab)
			if wait_ > 180.0 or t - began > 3600.0:
				break
			var dt := maxf(5.0, wait_)
			lab.advance(dt)
			t += dt
		n += 1
		sum = [sum[0] + 1, sum[1] + taps - was, sum[2] + (t - began) / 60.0, sum[3] + wait_ / 3600.0]
		var day := t / 86400.0
		if n <= 12 or (day < 8 and n % 3 == 0) or n % 90 == 0:
			print("%7s  Lv %s  cards %d  size %d  %s/s | a visit: %.1f upgrades or cards, %.1f min, then next thing in %.1fh | relics %d" % [when(t), "/".join(Lab.SKILLS.keys().map(func(k): return str(lab.level(k)))), lab.nodes.size(), lab.nodes.reduce(func(m, x): return maxi(m, x.tier), 0), short(lab.rate), float(sum[1]) / sum[0], sum[2] / sum[0], sum[3] / sum[0], lab.relics.size()])
			sum = [0, 0.0, 0.0, 0]
		var gap: float = 86400.0 / visits
		lab.advance(gap, 7200.0 if day > 3 else 600.0)
		t += gap
		for e in lab.events:
			if e.k == "level" and not e.new.is_empty():
				print("      opens %s at %s" % [", ".join(e.new), when(t)])
		lab.events.clear()
		for k in Lab.SKILLS:
			if lab.level(k) >= 99 and not done.has(k):
				done[k] = true
				print("  ** %s 99 at %s" % [k, when(t)])
	quit()


## Seconds until something worth buying can be bought.
func next_in(lab) -> float:
	if lab.dirty:
		lab.solve()
	var least := INF
	for x in lab.nodes:
		if lab.busy(x) > 0.95:
			least = minf(least, maxf(x.left, maxf(0.0, lab.up_cost(x) - lab.credits) / maxf(lab.rate, 0.01)))
	for k in Lab.CARDS:
		if lab.open(k) and lab.nodes.all(func(x): return x.kind != k):
			least = minf(least, maxf(0.0, lab.cost(k) - lab.credits) / maxf(lab.rate, 0.01))
	return least


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


## Every maker feeds the cards that use its goods, or the best shop when nobody does.
func wire(lab) -> void:
	lab.links.clear()
	var shops: Array = lab.nodes.filter(func(n): return Lab.is_shop(n.kind))
	for n in lab.nodes:
		if Lab.is_shop(n.kind):
			continue
		var users: Array = lab.nodes.filter(func(m): return Lab.CARDS[m.kind]["in"].has(Lab.CARDS[n.kind].out))   # each Forge stays on its ore
		for m in users if not users.is_empty() else shops:
			lab.link(n, m)
		# finished goods that others use as well are still worth selling
		if not users.is_empty() and Lab.ITEMS[Lab.CARDS[n.kind].out][1] >= 20.0:
			for m in shops:
				lab.link(n, m)


func play(lab) -> void:
	for k in Lab.CARDS:
		if lab.open(k) and lab.nodes.all(func(x): return x.kind != k) and lab.buy(k, Vector2.ZERO) != null:
			wire(lab)
			taps += 1
	for i in 60:
		if lab.dirty:
			lab.solve()
		var best = null
		for n in lab.nodes:
			# a full shop comes first, or the cheap goods find no room and their skill stands still
			var dear := 0.1 if Lab.is_shop(n.kind) else 1.0
			if n.left <= 0.0 and lab.busy(n) > 0.95 and n.tier < Lab.MAX_SIZE and (best == null or lab.up_cost(n) * dear < lab.up_cost(best) * (0.1 if Lab.is_shop(best.kind) else 1.0)):
				best = n
		if best == null or not lab.upgrade(best):
			break
		taps += 1


func short(v: float) -> String:
	return "%.1fe%d" % [v / pow(10, floorf(log(maxf(v, 1.0)) / log(10.0))), int(log(maxf(v, 1.0)) / log(10.0))]
