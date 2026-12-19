extends SceneTree
## Dev-only: plays a whole year. A keen first evening, then a few visits a day.
## Args: visits-per-day, max-days, seed, matched|loose
const Lab = preload("res://scripts/lab.gd")
const Data = preload("res://scripts/data.gd")
const GOALS := {
	"forging": ["starblade", "crown", "armour", "sword", "gold", "tools", "silver", "steel", "iron", "copper"],
	"farming": ["pie", "salve", "cloak", "ale", "bread", "cloth", "flour", "planks"],
	"crafting": ["tapestry", "gargoyle", "cloak", "shield", "bow", "barrel", "cloth", "planks"],
	"cooking": ["elixir", "pie", "salve", "ale", "bread", "flour"],
	"scholarship": ["chart", "book", "parchment"],
	"delving": ["coffer4", "coffer3", "coffer2", "coffer1"],
}
var built_for := ""
var built_hands := 0
var rebuilds := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var visits := float(a[0]) if a.size() > 0 else 3.0
	var days := float(a[1]) if a.size() > 1 else 600.0
	var lab = Lab.new()
	lab.rng.seed = int(a[2]) if a.size() > 2 else 1
	lab.start()
	lab.matched = a.size() <= 3 or a[3] == "matched"
	for p in [[0, 2], [1, 2], [2, 3]]:
		lab.link(lab.nodes[p[0]], lab.nodes[p[1]])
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
			print("%7s  Lv %s  hands %d  buildings %d  %s/s  bank %s  insight %s (%s/s)  lore %d  relics %d  orders %d  rebuilds %d" % [when(t), "/".join(lv), lab.power_total(), lab.nodes.size(), short(lab.rate), short(lab.credits), short(lab.insight), short(lab.insight_rate), lab.lore.size(), lab.relics.size(), lab.orders_done, rebuilds])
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
	for c in Data.COFFERS:
		while lab.coffers[c] >= 1.0:
			lab.open_coffer(c)
	for s in Data.LORE:
		for i in [0, 4, 1, 5, 7, 2, 8, 6, 3, 9]:
			lab.learn(s + str(i))
	var best: Array = lab.relics.keys()
	best.sort_custom(func(x, y): return Data.RELICS[x].tier > Data.RELICS[y].tier)
	best = best.slice(0, lab.slot_count())
	if best != lab.slotted:
		lab.slotted = best.duplicate()
		lab.refresh_fx()
		lab._trim_power()
	while lab.credits > lab.cell_cost() * 4.0:
		lab.buy_cell()
	if lab.total_level() < 25:
		early(lab)
		return
	# what to aim for, one good a skill
	var goals := []
	for s in GOALS:
		if lab.skill_open(s):
			for item in GOALS[s]:
				if not goals.has(item) and lab.plan_block(lab.plan(item, 1.0)) == "":
					goals.append(item)
					break
	var key := ",".join(goals)
	if key == built_for and lab.power_total() < built_hands * 1.12 + 2:
		lab.share_hands()
		return
	rebuild(lab, goals, key)


func early(lab) -> void:
	for i in 20:
		var v: int = lab.count_tiers("vein")
		var f: int = lab.count_tiers("forge")
		var u: int = lab.count_tiers("uplink")
		if v + f + u >= lab.power_total():
			break
		var kind := "uplink" if u < f * 0.6 else "forge" if f < v * 0.7 else "vein"
		var n = lab.nodes.filter(func(x): return x.kind == kind)[0]
		if lab.upgrade(n) != "":
			break
	lab.share_hands()


## Pulls everything down and raises a line for each goal, hands split evenly.
func rebuild(lab, goals: Array, key: String) -> void:
	var keep: Dictionary = lab.to_dict()
	for n in lab.nodes.duplicate():
		lab.scrap(n)
	var ok := true
	var hands: int = lab.power_total()
	for g in goals.size():
		var item: String = goals[g]
		var share := float(hands - used(lab)) / (goals.size() - g)
		var lo := 0.0001
		var hi := 4000.0
		for i in 30:
			var mid := sqrt(lo * hi)
			if size_of(lab, item, mid) <= share:
				lo = mid
			else:
				hi = mid
		var shop := "library" if item in GOALS.scholarship and lab.kind_open("library") else "uplink"
		# afford what we can
		while lo > 0.0001 and lab.plan_cost(lab.plan(item, lo), lo, shop) > lab.credits:
			lo *= 0.7
		if lab.build_plan(item, lo, Vector2(0, g * 900), shop) != "":
			ok = false
			break
	if not ok and lab.nodes.size() < 4:
		lab.nodes.clear()
		lab.links.clear()
		lab._by_id.clear()
		lab.from_dict(keep)
		lab.orders = lab.orders.slice(0, 3)
		return
	rebuilds += 1
	built_for = key
	built_hands = hands
	lab.share_hands()


func used(lab) -> int:
	var c := 0
	for s in Lab.SKILLS:
		c += lab.want(s)
	return c


func size_of(lab, item: String, rate: float) -> int:
	var c := 0
	var rows: Array = lab.plan(item, rate)
	for w in rows:
		c += w.need
	return c + (0 if Data.COFFERS.has(item) else lab._stalls(rows, rate))
