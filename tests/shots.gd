extends SceneTree
## Dev-only: pictures of a save. Args: <save file> <folder>
const Save = preload("res://scripts/save.gd")
var m


func shot(path: String) -> void:
	m.toast_t = 0.0
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)


func _initialize() -> void:
	m = load("res://main.tscn").instantiate()
	DirAccess.make_dir_recursive_absolute("user://shots/")
	m.save_dir = "user://shots/"
	DirAccess.copy_absolute(ProjectSettings.globalize_path(OS.get_cmdline_user_args()[0]), ProjectSettings.globalize_path("user://shots/lab.json"))
	root.add_child(m)
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[1]
	for i in 5:
		await process_frame
	if m.panels.open == "away":
		await shot(out + "/a_away.png")
		m.panels.close()
		await shot(out + "/a_news.png")
	m.panels.open = ""
	m.fit()
	await shot(out + "/a_fit.png")
	m.zoom = 0.6
	m.cam = Vector2(-40, -200)
	await shot(out + "/a_mid.png")
	for p in ["build", "plan", "orders", "relics", "skills"]:
		m.panels.open = p
		m.panels.tab = "crafting"
		m.panels.plan_item = "pie"
		await shot(out + "/a_%s.png" % p)
	m.panels.open = "node"
	for n in m.lab.nodes:
		if n.kind == "smithy":
			m.panels.node_id = n.id
	await shot(out + "/a_node.png")
	for n in m.lab.nodes:
		if n.kind == "uplink":
			m.panels.node_id = n.id
	await shot(out + "/a_market.png")
	quit()
