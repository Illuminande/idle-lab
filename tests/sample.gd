extends SceneTree
## Dev-only: writes the works from trial.gd as a save. Args: <save file>
const Trial = preload("res://scripts/trial.gd")
const Save = preload("res://scripts/save.gd")


func _initialize() -> void:
	var lab = Trial.works()
	print("gold %.1f/s insight %.2f/s hands %d nodes %d cheer %.2f" % [lab.rate, lab.insight_rate, lab.power_total(), lab.nodes.size(), lab.cheer_bonus])
	Save.write(OS.get_cmdline_user_args()[0], lab, Time.get_unix_time_from_system())
	quit()
