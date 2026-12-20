extends SceneTree
## Dev-only: how long working out the rates takes, and how much goods go to waste, with
## every card on the board and each wired to every user.
const Lab = preload("res://scripts/lab.gd")


func _init() -> void:
	for rounds in [1]:
		var worst := 0.0
		var ms := 0.0
		var many := 0
		for seed_ in 12:
			var g := Lab.new()
			g.rng.seed = seed_
			for id in Lab.CARDS:
				g.add(id, Vector2.ZERO).tier = g.rng.randi_range(1, 14)
			for x in g.nodes:
				for y in g.nodes:
					g.link(x, y)
			var t := Time.get_ticks_usec()
			g.solve()
			ms += (Time.get_ticks_usec() - t) / 1000.0
			many = g.links.size()
			var in_ := 0.0
			var waste := 0.0
			for n in g.nodes:
				for i in Lab.CARDS[n.kind]["in"]:
					var got := 0.0
					for l in g.links:
						if l.b == n.id and g._good(l) == i:
							got += g.carry[l.id]
					in_ += got * Lab.ITEMS[i][1]
					waste += (got - g.run[n.id] * Lab.CARDS[n.kind]["in"][i]) * Lab.ITEMS[i][1]
			worst = maxf(worst, waste / maxf(in_, 1e-9))
			print("rate %.1f waste %.1f%%" % [g.rate, 100.0 * waste / maxf(in_, 1e-9)])
		print("%d wires, %.1f ms each, worst waste %.1f%%" % [many, ms / 12, worst * 100])
	quit()
