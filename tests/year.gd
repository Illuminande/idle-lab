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
	var marks := [120, 600, 1800, 3600, 4 * 3600, 86400, 3 * 86400, 7 * 86400, 14 * 86400, 30 * 86400, 60 * 86400, 120 * 86400, 180 * 86400, 270 * 86400, 365 * 86400, 500 * 86400]
	var t := 0.0
	var done := {}
	while t < days * 86400.0 and done.size() < 5:
		play(lab)
		var dt := 20.0 if t < 1800 else 120.0 if t < 7200 else 86400.0 / visits
		lab.advance(dt, 7200.0 if t > 3 * 86400 else 600.0)
		t += dt
		for e in lab.events:
			if e.k == "level" and not e.new.is_empty() and t < 60 * 86400:
				print("      opens %s at %s" % [", ".join(e.new), when(t)])
		lab.events.clear()
		for k in Lab.SKILLS:
			if lab.level(k) >= 99 and not done.has(k):
				done[k] = true
				print("  ** %s 99 at %s" % [k, when(t)])
		if not marks.is_empty() and t >= marks[0]:
			marks.pop_front()
			print("%7s  Lv %s  cards %d  top size %d  %s/s  bank %s  relics %d  taps %d" % [when(t), "/".join(Lab.SKILLS.keys().map(func(k): return str(lab.level(k)))), lab.nodes.size(), lab.nodes.reduce(func(m, n): return maxi(m, n.tier), 0), short(lab.rate), short(lab.credits), lab.relics.size(), taps])
	quit()


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


## Every maker feeds the cards that use its goods, or the best shop when nobody does.
func wire(lab) -> void:
	lab.links.clear()
	var shops: Array = lab.nodes.filter(func(n): return Lab.is_shop(n.kind))
	for n in lab.nodes:
		if Lab.is_shop(n.kind):
			continue
		var users: Array = lab.nodes.filter(func(m): return not Lab.is_shop(m.kind) and lab.cant_link(n, m) == "")
		for m in users if not users.is_empty() else shops:
			lab.link(n, m)
		# finished goods that others use as well are still worth selling
		if not users.is_empty() and Lab.ITEMS[Lab.CARDS[n.kind].out][1] >= 20.0:
			for m in shops:
				lab.link(n, m)


func play(lab) -> void:
	for k in Lab.CARDS:
		if lab.open(k) and lab.count(k) == 0 and lab.buy(k, Vector2.ZERO) != null:
			wire(lab)
			taps += 3
	for i in 60:
		lab.solve()
		var best = null
		for n in lab.nodes:
			if lab.busy(n) > 0.95 and n.tier < Lab.MAX_SIZE and (best == null or lab.up_cost(n) < lab.up_cost(best)):
				best = n
		if best == null or not lab.upgrade(best):
			break
		taps += 2


func short(v: float) -> String:
	return "%.1fe%d" % [v / pow(10, floorf(log(maxf(v, 1.0)) / log(10.0))), int(log(maxf(v, 1.0)) / log(10.0))]
