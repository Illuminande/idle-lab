extends SceneTree
## Dev-only: pictures of the sample village. Args: <folder>
var m


func shot(path: String) -> void:
	m.toast_t = 0.0
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)


func _initialize() -> void:
	m = load("res://main.tscn").instantiate()
	DirAccess.make_dir_recursive_absolute("user://village/")
	m.save_dir = "user://village/"
	root.add_child(m)
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	for i in 5:
		await process_frame
	m.panel_action("sample", null)
	for n in m.lab.nodes:
		print("%-18s %-14s x%.2f run %.3f/%.3f %s met %s" % [m.lab.title(n), n.recipe, m.lab.bonus(n), m.lab.run[n.id], m.lab.full[n.id], m.lab.why[n.id], m.lab.met.get(n.id, {})])
	print("rate ", m.lab.rate, " lanes ", m.lab.lanes.size())
	await shot(out + "/v_fit.png")
	m.zoom = 0.72
	m.cam = Vector2(-40, -380)
	await shot(out + "/v_mid.png")
	m.panels.open = "node"
	for i in [1, 5, 14]:
		m.panels.node_id = m.lab.nodes[i].id
		await shot(out + "/v_node%d.png" % i)
	m.panels.open = "build"
	m.panels.tab = "uploading"
	await shot(out + "/v_build.png")
	m.panels.open = "news"
	await shot(out + "/v_news.png")
	quit()
