extends SceneTree
## Dev-only: plays a whole year. A keen first evening, then a few visits a day.
## Args: visits-per-day, max-days, seed
const Lab = preload("res://scripts/lab.gd")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 3.0
	var days := float(a[1]) if a.size() > 1 else 600.0
	var lab = Lab.new()
	lab.rng.seed = int(a[2]) if a.size() > 2 else 1
	lab.start()
	lab.matched = a.size() <= 3 or a[3] == "matched"
	var marks := [60, 300, 600, 1800, 3600, 4 * 3600, 86400, 3 * 86400, 7 * 86400, 14 * 86400, 30 * 86400, 60 * 86400, 90 * 86400, 180 * 86400, 270 * 86400, 365 * 86400]
	var seen := {}
	var t := 0.0
	var full := {}
	while t < days * 86400.0 and full.size() < 3:
		play(lab)
		var dt := 20.0 if t < 1800 else 120.0 if t < 7200 else 86400.0 / visits
		if not marks.is_empty():
			dt = minf(dt, maxf(1.0, marks[0] - t))
		lab.advance(dt, 14400.0 if t > 3 * 86400 else 300.0)
		t += dt
		for e in lab.events:
			if e.k == "relic":
				print("      relic %s  %s" % [e.id, when(t)])
		lab.events.clear()
		for k in lab.techs:
			if not seen.has(k):
				seen[k] = true
				print("      tech %s  %s" % [k, when(t)])
		for k in lab.xp:
			if lab.level(k) >= 99 and not full.has(k):
				full[k] = true
				print("  ** %s 99 at %s" % [k, when(t)])
		if not marks.is_empty() and t >= marks[0]:
			marks.pop_front()
			print("%7s  Lv %d/%d/%d  power %d  machines %d/%d/%d  %s cr/s  bank %s" % [when(t), lab.level("mining"), lab.level("forging"), lab.level("uploading"), lab.power_total(), lab.count("vein"), lab.count("forge"), lab.count("uplink"), short(lab.rate), short(lab.credits)])
	quit()


func short(v: float) -> String:
	for u in [[1e12, "T"], [1e9, "B"], [1e6, "M"], [1e3, "K"]]:
		if v >= u[0]:
			return "%.2f%s" % [v / u[0], u[1]]
	return "%.1f" % v


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


func play(lab) -> void:
	for k in Lab.TECHS:
		lab.research(k)
	for r in ["prism", "antenna", "ember", "fuse"]:
		if lab.relics.has(r) and not lab.using(r) and lab.slotted.size() < lab.slot_count():
			lab.toggle_relic(r)
	while lab.credits > lab.cell_cost() * 1.5 and not Lab.TECHS.keys().any(func(k): return lab.tech_block(k) == "Not enough credits yet." and Lab.TECHS[k].cost < lab.cell_cost() * 10):
		lab.buy_cell()
	for i in 60:
		var best := ""
		# cheapest machine that keeps roughly 2 veins : 1 forge : 0.6 uplinks
		var v: int = lab.count("vein")
		var f: int = lab.count("forge")
		var u: int = lab.count("uplink")
		best = "uplink" if u < f * 0.6 else "forge" if f < v * 0.5 else "vein"
		# save up for a tech that is otherwise ready
		var hold := 0.0
		for k in Lab.TECHS:
			if lab.tech_block(k) == "Not enough credits yet.":
				hold = Lab.TECHS[k].cost
		if lab.credits < lab.cost(best) or (hold > 0 and lab.cost(best) > hold * 0.1):
			break
		if v + f + u > lab.power_total():
			break
		lab.buy(best, Vector2.ZERO)
	rewire(lab)
	for k in lab.cells:
		lab.cells[k] = 0
	while lab.power_spare() > 0:
		var worst := ""
		for k in lab.cells:
			if lab.cells[k] < lab.cell_cap(k) and (worst == "" or lab.power_speed(k) < lab.power_speed(worst)):
				worst = k
		if worst == "":
			break
		lab.cells[worst] += 1


func rewire(lab) -> void:
	lab.links.clear()
	lab.packets.clear()
	for pair in [["vein", "forge"], ["forge", "uplink"]]:
		var ends: Array = lab.nodes.filter(func(n): return n.kind == pair[1])
		var fed := {}
		for e in ends:
			fed[e.id] = {}
		for k in lab.out_max():
			for n in lab.nodes:
				if n.kind != pair[0]:
					continue
				var pick = null
				for e in ends:
					if fed[e.id].has(n.id) or fed[e.id].size() >= Lab.IN_MAX:
						continue
					if pick == null or fed[e.id].size() < fed[pick.id].size():
						pick = e
				if pick:
					fed[pick.id][n.id] = true
					lab.link(n, pick)
