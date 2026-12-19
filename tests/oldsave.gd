extends SceneTree
## Loads a save written by version 1.0.0 (tests/save_v1.json) and checks nothing is lost.
const Lab = preload("res://scripts/lab.gd")

func _init() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/save_v1.json"))
	d.nodes[0].name = "Patience"  # 1.1.0 saved names; they are ignored now
	d.nodes[0].made = 5.0
	var lab := Lab.new()
	lab.from_dict(d)
	var bad := 0
	for pair in [["credits", is_equal_approx(lab.credits, d.credits)], ["xp", Lab.SKILLS.keys().all(func(k): return is_equal_approx(lab.xp[k], d.xp[k]))],
			["machines", lab.nodes.size() == d.nodes.size()], ["wires", lab.links.size() == d.links.size()],
			["techs", lab.techs.size() == d.techs.size()], ["finds", lab.relics.size() == d.relics.size() and lab.slotted.size() == d.slotted.size()],
			["1.1.0 fields", lab.nodes[0].made == 5.0 and not lab.nodes[0].has("name")]]:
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
