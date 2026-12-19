extends SceneTree
## Dev-only: plays a whole year. A keen first evening, then a few visits a day.
## Args: visits-per-day, max-days, seed, near|apart
const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const GOALS := {
	"forging": ["starblade", "crown", "armour", "sword", "gold", "tools", "silver", "steel", "iron"],
	"farming": ["pie", "salve", "cloak", "ale", "bread", "cloth", "flour", "planks"],
	"crafting": ["tapestry", "gargoyle", "cloak", "shield", "bow", "barrel", "cloth", "planks"],
	"cooking": ["elixir", "pie", "salve", "ale", "bread", "flour"],
	"scholarship": ["chart", "book", "parchment"],
	"delving": ["coffer4", "coffer3", "coffer2", "coffer1"],
}
var lines := {}      # skill -> [good, a building in its line]
var taps := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 3.0
	var days := float(a[1]) if a.size() > 1 else 600.0
	var lab = Lab.new()
	lab.rng.seed = int(a[2]) if a.size() > 2 else 1
	lab.start()
	lab.all_near = a.size() <= 3 or a[3] != "apart"
	lab.link(lab.nodes[0], lab.nodes[1])
	lab.link(lab.nodes[1], lab.nodes[2])
	lines["mining"] = ["copper", lab.nodes[1]]
	var marks := [60, 300, 600, 1800, 3600, 4 * 3600, 86400, 3 * 86400, 7 * 86400, 14 * 86400, 30 * 86400, 60 * 86400, 90 * 86400, 180 * 86400, 270 * 86400, 365 * 86400, 500 * 86400, 600 * 86400]
	var open := {}
	var t := 0.0
	var done := {}
	while t < days * 86400.0 and done.size() < 8:
		play(lab)
		var dt := 30.0 if t < 1800 else 120.0 if t < 7200 else 900.0 if t < 14400 else 86400.0 / visits
		if not marks.is_empty():
			dt = minf(dt, maxf(1.0, marks[0] - t))
		lab.advance(dt, 14400.0 if t > 3 * 86400 else 900.0)
		t += dt
		lab.events.clear()
		for k in Lab.SKILLS:
			if lab.skill_open(k) and not open.has(k):
				open[k] = true
				print("      %s opens  %s" % [k, when(t)])
			if lab.level(k) >= 99 and not done.has(k):
				done[k] = true
				print("  ** %s 99 at %s" % [k, when(t)])
		if not marks.is_empty() and t >= marks[0]:
			marks.pop_front()
			var lv := []
			for k in Lab.SKILLS:
				lv.append(str(lab.level(k)))
			var top := 0
			for n in lab.nodes:
				top = maxi(top, n.tier)
			print("%7s  Lv %s  buildings %d  tiers %d (top %d)  %s/s  bank %s  learn %d%%  relics %d  orders %d  taps %d" % [when(t), "/".join(lv), lab.nodes.size(), lab.mouths(), top, short(lab.rate), short(lab.credits), roundi(lab.learn_bonus * 100), lab.relics.size(), lab.orders_done, taps])
	quit()


func short(v: float) -> String:
	for u in [[1e15, "Q"], [1e12, "T"], [1e9, "B"], [1e6, "M"], [1e3, "K"]]:
		if v >= u[0]:
			return "%.2f%s" % [v / u[0], u[1]]
	return "%.1f" % v


func when(t: float) -> String:
	return "%.1fd" % (t / 86400) if t >= 86400 else "%dm" % int(t / 60)


func play(lab) -> void:
	for i in 3:
		if lab.orders[i].got >= lab.orders[i].need:
			lab.claim(i)
			taps += 1
	for c in Data.COFFERS:
		while lab.coffers[c] >= 1.0:
			lab.open_coffer(c)
	var best: Array = lab.relics.keys()
	best.sort_custom(func(x, y): return Data.RELICS[x].tier > Data.RELICS[y].tier)
	best = best.slice(0, lab.slot_count())
	if best != lab.slotted:
		lab.slotted = best.duplicate()
		lab.refresh_fx()
	# the coppice of the tutorial, then a cottage for the best people it can serve
	if lab.nodes.size() == 3 and lab.credits >= lab.cost("coppice"):
		lab.buy("coppice", Vector2(40, 640))
	if lab.kind_open("cottage"):
		if not lines.has("home"):
			if lab.credits > lab.cost("cottage") * 2:
				lines["home"] = ["small", lab.buy("cottage", Vector2(90000, 0))]
				taps += 3
		else:
			var home = lines["home"][1]
			var pick := ""
			var most := -1.0
			for h in Data.HOMES:
				if lab.recipe_open(h):
					home.recipe = h
					lab.solve()
					if lab.rate > most:
						most = lab.rate
						pick = h
			home.recipe = pick
			lab.dirty = true
	# a line for every skill, swapped for a better good when one opens
	for s in GOALS:
		if not lab.skill_open(s):
			continue
		for item in GOALS[s]:
			if lines.has(s) and lines[s][0] == item:
				break
			if lab.plan_block(lab.plan(item, 1.0 if not Data.COFFERS.has(item) else 1.0 / 720.0)) != "":
				continue
			raise(lab, s, item)
			break
	# then spend what is left on the line that is cheapest to double
	for i in 40:
		var pick = null
		for s in lines:
			var c: float = lab.line_cost(lines[s][1])
			if pick == null or c < pick[0]:
				pick = [c, lines[s][1]]
		if pick[0] > lab.credits or lab.line_of(pick[1]).is_empty():
			break
		lab.grow_line(pick[1])
		taps += 2


## Tears the old line down and raises the new one, as big as the purse allows.
func raise(lab, s: String, item: String) -> void:
	var old: Array = lab.line_of(lines[s][1]) if lines.has(s) else []
	var shop: String = "library" if s == "scholarship" and lab.kind_open("library") else "uplink"
	var back := 0.0
	var unit := 1.0 if not Data.COFFERS.has(item) else 1.0 / 720.0
	# what it would cost once the old one is sold
	for n in old:
		for t in range(1, n.tier):
			back += lab.grow_cost(n.kind, t) * 0.5
	var floor_: float = lab.plan_cost(lab.plan(item, unit), unit, shop)
	if floor_ > (lab.credits + back) * 0.7:
		return
	for n in old:
		lab.scrap(n)
	var r := unit
	while lab.plan_cost(lab.plan(item, r * 1.5), r * 1.5, shop) < lab.credits and lab.plan_block(lab.plan(item, r * 1.5)) == "":
		r *= 1.5
	var n0: int = lab.nodes.size()
	if lab.build_plan(item, r, Vector2(0, 3000), shop) == "":
		lines[s] = [item, lab.nodes[n0]]
	else:
		lines.erase(s)
	taps += 6
