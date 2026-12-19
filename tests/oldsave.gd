extends SceneTree
## Loads a save written by version 1.0.0 (tests/save_v1.json) and checks nothing is lost.
const Lab = preload("res://scripts/lab.gd")

func _again(lab) -> bool:
	var d: Dictionary = JSON.parse_string(JSON.stringify(lab.to_dict()))
	var b := Lab.new()
	b.from_dict(d)
	return d.v == 4 and absf(b.credits - lab.credits) < 1.0


func _init() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/save_v1.json"))
	d.nodes[0].name = "Patience"  # 1.1.0 saved names; they are ignored now
	d.nodes[0].made = 5.0
	var lab := Lab.new()
	lab.from_dict(d)
	var bad := 0
	for pair in [["credits", lab.credits >= d.credits], ["xp", d.xp.keys().all(func(k): return is_equal_approx(lab.xp[k], d.xp[k]))],
			["machines", lab.nodes.size() == d.nodes.size()], ["wires", lab.links.size() == d.links.size()],
			["techs", d.techs.all(func(t): return lab.has_perk(Lab.Data.OLD_LORE.get(t, t)))], ["finds", lab.relics.size() == d.relics.size() and lab.slotted.size() == d.slotted.size()],
			["1.1.0 fields", lab.nodes[0].made == 5.0 and not lab.nodes[0].has("name")]]:
		print("PASS " if pair[1] else "FAIL ", pair[0])
		bad += 0 if pair[1] else 1
	# a 1.3.0 works: tiers, hands and lore turn into something no worse
	var d3 := d.duplicate(true)
	d3.v = 2
	d3.erase("techs")
	for n in d3.nodes:
		n.tier = 5
	d3.merge({"cells_bought": 3, "insight": 100.0, "lore": ["mining0", "forging9"]}, true)
	var l3 := Lab.new()
	l3.from_dict(d3)
	for pair in [["tiers no weaker", l3.nodes.all(func(n): return Lab.power(n.kind, n.tier) >= 5.0)], ["hands paid back", l3.credits >= d.credits + 130000.0],
			["early lore kept", l3.has_perk("forging9") and l3.kept.size() == 1], ["no tutorial forced", l3.guide == -1], ["saves as 4, gift only once", _again(l3)]]:
		print("PASS " if pair[1] else "FAIL ", pair[0])
		bad += 0 if pair[1] else 1
	var before := lab.credits
	lab.advance(3600, 60)
	if lab.credits <= before:
		bad += 1
	var again := Lab.new()
	again.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict())))
	if not is_equal_approx(again.nodes[0].made, lab.nodes[0].made):
		bad += 1
	print("DONE fails=", bad)
	quit(bad)
