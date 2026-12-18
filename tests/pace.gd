extends SceneTree
## Dev-only: a simple always-on player, to see early pacing. Args: hours
const Lab = preload("res://scripts/lab.gd")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var hours := float(a[0]) if a.size() > 0 else 1.0
	var lab = Lab.new()
	lab.start()
	var n = lab.nodes
	lab.link(n[0], n[2])
	lab.link(n[1], n[2])
	lab.link(n[2], n[3])
	var marks := [60, 180, 300, 600, 1800, 3600, 7200, 14400, 28800]
	var t := 0.0
	var next := 0.0
	while t < hours * 3600.0:
		lab.step(0.1)
		lab.events.clear()
		t += 0.1
		if t >= next:
			next += 30.0
			_play(lab)
		if not marks.is_empty() and t >= marks[0]:
			_report(lab, marks.pop_front())
	quit()


## Buys a whole line (2 veins, forge, shared uplink) when affordable, spreads power evenly.
func _play(lab) -> void:
	while true:
		var veins: int = lab.count("vein")
		var forges: int = lab.count("forge")
		var kind := "vein" if veins < forges * 2 else "forge"
		if lab.count("uplink") * 2 < forges:
			kind = "uplink"
		if lab.credits < lab.cost(kind):
			break
		var m = lab.buy(kind, Vector2(0, 0))
		match kind:
			"forge":
				for u in lab.nodes:
					if u.kind == "uplink" and lab.feeders(u) < 2:
						lab.link(m, u)
						break
			"vein":
				for f in lab.nodes:
					if f.kind == "forge" and lab.feeders(f) < 2:
						lab.link(m, f)
						break
			"uplink":
				for f in lab.nodes:
					if f.kind == "forge" and not lab.links.any(func(l): return l.a == f.id):
						lab.link(f, m)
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


func _report(lab, t: int) -> void:
	print("%5dm  Lv %d/%d/%d  power %d  machines %d/%d/%d  %.1f cr/s  bank %d" % [t / 60, lab.level("mining"), lab.level("forging"), lab.level("uploading"), lab.power_total(), lab.count("vein"), lab.count("forge"), lab.count("uplink"), lab.rate, lab.credits])
