extends SceneTree
## Writes the "two weeks in" sample save, unless it is already there.
const Lab = preload("res://scripts/lab.gd")
const Save = preload("res://scripts/save.gd")
const DIR := "user://sample-later/"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	if not Save.read(DIR + "lab.json").is_empty():
		quit()
		return
	var lab := Lab.new()
	lab.rng.seed = 7
	for k in Lab.SKILLS:
		lab.xp[k] = Lab.xp_for(47) + 900.0
	for t in ["veins1", "forge1", "band"]:
		lab.techs[t] = true
	for r in ["antenna", "prism"]:
		lab.relics[r] = true
	lab.slotted.append("antenna")
	var veins := []
	for i in 4:
		veins.append(lab.add_node("vein", Vector2(20, 200 + i * 200)))
	# the top forge sits level between its veins; the bottom one is too low to be in step
	var f1 := lab.add_node("forge", Vector2(420, 300))
	var f2 := lab.add_node("forge", Vector2(420, 800))
	var up := lab.add_node("uplink", Vector2(820, 500))
	lab.link(veins[0], f1)
	lab.link(veins[1], f1)
	lab.link(veins[2], f2)
	lab.link(veins[3], f2)
	lab.link(f1, up)
	lab.link(f2, up)
	lab.bought.vein = 2
	lab.bought.forge = 1
	lab.cells.mining = 5
	lab.cells.forging = 3
	lab.cells.uploading = 1
	lab.played = 14 * 86400.0
	for n in lab.nodes:
		n.made = 2.1e6 if n.kind == "vein" else 1.0e6
	lab.credits = 9.2e5
	Save.write(DIR + "lab.json", lab, Time.get_unix_time_from_system() - 8 * 3600)
	quit()
