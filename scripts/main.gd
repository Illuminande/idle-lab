extends "res://scripts/board.gd"
## The game on screen: time, saving, the first steps, and all the drawing.

const Icons = preload("res://scripts/icons.gd")
const Save = preload("res://scripts/save.gd")
const Trial = preload("res://scripts/trial.gd")

const Ground = preload("res://scripts/ground.gd")

const BG := Color("#1c1b1a")
const SHEET := Color("#292521")
const FACE := Color("#37312a")
const LINE := Color("#4d453a")
const FULL := Color("#8dbcec")   # the label of a card whose goods have nowhere to go
const PAPER := Color("#decda7")
const INK := Color("#33281c")
const LAND := Color("#ae9d7b")   # the old paper the board lies on, darker than the cards
const SOFT := Color("#665338")
const WAX := Color("#a8362a")
const HONEY := Color("#7a5310")  # gold, for words on paper
const SEA := Color("#365a86")
const SMOKY := ["kiln", "smokehouse", "bakery", "pie_shop", "tart", "kitchen", "brewery", "chowder", "soup", "stew", "crab_bake", "omelette", "custard", "muffin", "smoked_cheese"]
const TABS := [["", "Cards", "cards"], ["goods", "Goods", "coffer"], ["menu", "Menu", "menu"]]
const GUIDE := ["Drag from the bottom of the Mine to the Forge. The Forge takes the copper ore.",
	"Now from the bottom of the Forge to the Market. That brings in coins for new cards.",
	"Drag a Forest up from the tray.",
	"Then a Carpenter. Link the Forest to it.",
	"Link the Forge and the Carpenter to the Storehouse. What they make goes into storage.",
	"Tap a card and upgrade it. That takes goods out of storage.",
	"Link the Forge and the Carpenter to the Town Hall. Each level it grows opens new cards."]

var font: Font
var bold: FontVariation
var icon_tex := {}
var boxes := {}
var fits := {}              # words -> the size they fit at
var said := {}              # card id -> its rows, worked out again a few times a second
var said_t := 0.0
var said_for := []
var source := {}             # good -> the picture that stands for it
var glow := {}               # card id -> seconds it still shines for having grown
var clock := 0.0
var save_dir := "user://"    # tests point this somewhere else
var save_t := 0.0
var paused_at := 0.0
var testing := false         # on a throwaway board
var fast := 1
var ground: Ground
var can_up := 0              # upgrades there are goods for
var ready_t := 0.0
var can_study := false
var can_send := false
var town := ""              # the one picked on the kingdom map
var stamps := {}            # card id -> seconds since it was built or grew
var on_board := false       # what is drawn now moves with the board
var notice_was := []
var notice_age := 0.0
var restoring := {}         # the backup it asks about
var asking := ""            # what the message box wants a yes for


func _ready() -> void:
	font = ThemeDB.fallback_font
	bold = FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = 0.5
	for k in CARDS:
		if CARDS[k].out != "":
			source[CARDS[k].out] = "bar" if Lab.is_forge(k) else CARDS[k].icon
	for g in Lab.BAGS:
		source[g] = "sack"
	source.merge(Lab.Data.PICS)
	ground = Ground.new(self, smooth)
	add_child(ground)
	get_tree().quit_on_go_back = false
	RenderingServer.set_default_clear_color(BG)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--saves="):
			save_dir = "user://%s/" % arg.trim_prefix("--saves=")
			DirAccess.make_dir_recursive_absolute(save_dir)
	_layout()
	_read_opts()
	load_game()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if not notice.is_empty():
				notice = []
				asking = ""
			elif chosen != null or page != "":
				chosen = null
				picking = null
				page = ""
			else:
				save_game()
				get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED:
			save_game()
			paused_at = now()
		NOTIFICATION_APPLICATION_RESUMED:
			if paused_at > 0.0 and not testing:
				_catch_up(now() - paused_at)
			paused_at = 0.0
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_game()


# ---------------- settings ----------------

## What the switches on the Settings page do.
const SETTINGS := [["night", "Day and night", "The board gets dark in the evening"], ["weather", "Weather", "Rain, snow and leaves"],
	["village", "Village and plants", "Faint drawings around your cards"], ["walkers", "People on the links", "They carry the goods"],
	["smoke", "Smoke and sparks", "From cards at work"], ["all", "Upgrade all button", "Over the cards at the bottom"],
	["ask", "Ask before selling", "Sell takes a second tap"], ["buzz", "Vibration", "A short one when you link or build"],
	["awake", "Keep the screen on", "While the game is open"], ["rate", "Movement", ""]]
const RATES := [["Normal", "Slows down while you only watch"], ["Smooth", "Always smooth. Uses more battery"], ["Battery saver", "Always slower"]]
const BACKUP := "IDLELAB1:"


func _read_opts() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_dir + "settings.json")) if FileAccess.file_exists(save_dir + "settings.json") else {}
	opts = d if d is Dictionary else {}
	opts.rate = clampi(int(opt("rate")), 0, RATES.size() - 1)
	_use_opts()


func _use_opts() -> void:
	DisplayServer.screen_set_keep_on(opt("awake"))
	if ground:
		ground.next_sky = 0.0
		ground.look_up(Time.get_datetime_dict_from_system())
		ground.queue_redraw()
		ground.plants.queue_redraw()


func set_opt(k: String) -> void:
	opts[k] = (opt(k) + 1) % RATES.size() if k == "rate" else not opt(k)
	var f := FileAccess.open(save_dir + "settings.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(opts))
	_use_opts()


## The whole game as a line of text, to keep somewhere or take to another phone.
func backup() -> String:
	var raw := JSON.stringify({"saved_at": now(), "lab": lab.to_dict()}, "", true, true).to_utf8_buffer()
	return BACKUP + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_GZIP))


## What such a line holds, or {} when it isn't one.
static func from_backup(words: String) -> Dictionary:
	words = words.strip_edges()
	if not words.begins_with(BACKUP):
		return {}
	var raw := Marshalls.base64_to_raw(words.trim_prefix(BACKUP))
	if raw.size() < 20 or raw[0] != 31 or raw[1] != 139:
		return {}
	var j := JSON.new()
	if j.parse(raw.decompress_dynamic(20000000, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()) != OK:
		return {}
	var d = j.data
	return d if d is Dictionary and d.get("lab") is Dictionary and d.lab.get("nodes") is Array and not d.lab.nodes.is_empty() else {}


# ---------------- saving and time away ----------------

static func now() -> float:
	return Time.get_unix_time_from_system()


func save_game() -> void:
	save_t = 0.0
	if not testing and is_node_ready() and not Save.write(save_dir + save_name(), lab, now()):
		say("The game couldn't be saved. Is the phone full?", BAD, 5.0)


const NEW_IN_13 := ["net", "crab_bake", "river_pan", "glassworks", "barnyard", "cloak", "wild_forest", "hourglass", "cake", "lantern",
	"trade_ship", "milk_tea", "tapestry", "dress", "stew", "tea_party", "crater", "star_lamp"]


const MAP_FROM := 10         # the Town Hall level that opens the kingdom map
const NEW_IN_16 := ["henhouse", "muffin", "omelette", "doll", "pillow", "smoked_cheese", "custard", "beehive", "candle", "quill", "letter"]
const NEW_IN_15 := ["deep_mine", "woods", "net", "tart", "soup", "jam", "toast"]


## A sample keeps its own board, apart from any older sample's.
static func save_name() -> String:
	return "mixed.json" if OS.has_feature("trial") else "lab.json"


func load_game() -> void:
	lab = Lab.new()
	var d: Dictionary = Save.read(save_dir + save_name())
	if OS.has_feature("trial") and int(d.get("lab", {}).get("v", 10)) < 10:   # a sample starts fresh
		d = {}
	if d.is_empty() and OS.has_feature("sample"):
		lab = Trial.bags()
		notice = ["Mixed bags", "A Fishing Net and a Mine bring up a few goods at once.",
			"Drag from one to any card that uses something in the bag. It works out which goods to send.",
			"Red numbers are goods that go to waste. Find a use for them.", "Try building a Crab Bake. It needs something from both."]
	elif d.is_empty():
		lab.start()
	else:
		lab.from_dict(d.lab)
		_catch_up(now() - float(d.get("saved_at", now())))
		if int(d.lab.get("v", 1)) < 10:
			notice = ([] if notice.is_empty() else notice + ["* * *"]) + ["What's new", "Cards linked to a Storehouse fill your storage, and you build and upgrade with those goods.",
				"Skill levels are gone. The Town Hall takes goods to grow, and each level opens new cards. Yours starts at level %d." % lab.hall]
		if int(d.lab.get("v", 1)) < 17:
			var was: int = int(d.lab.get("v", 1))
			notice = ([] if notice.is_empty() else notice + ["* * *"]) + ["What's new"]
			if was >= 11:
				notice.append("Imports and Exports are Storehouses now. Goods go in and out of the same card. Link one to a card and it brings all that card needs.")
			if was < 15:
				notice.append("The new Mine, Forest and Fishing Net bring up a few goods at once. Link one to any card that uses something in it. Red numbers go to waste.")
				if d.lab.get("nodes", []).any(func(n): return n.kind == "sorter"):
					notice.append("Sorters are gone. Their links go straight to your cards now, and all you spent on them came back.")
			notice.append("Queue an upgrade before you have the goods, and it starts by itself. The round arrow undoes the last thing.")
			notice.append("Hold an empty spot, then drag a box to move several cards.")
			notice.append("Carpenters leave sawdust and Mills leave bran in storage.")
			notice.append("The Library and Settings are in the Menu." + (" The Map has towns to supply." if lab.hall >= MAP_FROM else ""))
			for k in NEW_IN_13 + NEW_IN_15 + NEW_IN_16:
				if lab.open(k) and (was < 13 or (k in NEW_IN_15 and was < 15) or (k in NEW_IN_16 and was < 16)):
					fresh[k] = true
		if int(d.lab.get("v", 1)) < 12:
			notice = ([] if notice.is_empty() else notice + ["* * *"]) + ["Rows", "Cards have a size limit now. It goes up as the Town Hall grows.",
				"Strap a copy to a card and the whole row can get 2 sizes bigger. 4 together have no limit.",
				"One tap upgrades the whole row. A copy always costs the same coins as the first.", "Cards already past the limit keep their size, and the Town Hall grows faster."]
	fit()


func _catch_up(seconds: float) -> void:
	if seconds < 1.0:
		return
	var got: Dictionary = lab.away(seconds)
	save_game()
	if seconds < 60.0 or (got.credits <= 0.0 and got.goods.is_empty() and got.hall == 0):
		return
	notice = ["While you were away"]
	if got.hall > 0:
		notice.append_array(["The Town Hall grew to level %d" % lab.hall])
		notice.append_array(hall_opens(lab.hall - got.hall + 1, lab.hall))
		notice.append(hall_wants())
	if got.credits > 0.0:
		notice.append("+%s coins" % fmt(got.credits))
	var most: Array = got.goods.keys()
	most.sort_custom(func(a, b): return got.goods[a] > got.goods[b])
	if not most.is_empty():
		notice.append("+" + ", ".join(most.slice(0, 5).map(func(g): return "%s %s" % [fmt(floorf(got.goods[g])), ITEMS[g][0]])) + (" and %d more kinds of goods" % (most.size() - 5) if most.size() > 5 else ""))
	if got.built > 0:
		notice.append("%d upgrade%s finished building" % [got.built, "" if got.built == 1 else "s"])
	var slow: Array = lab.slowest()
	if not slow.is_empty():
		notice.append("Slowest card: %s, size %d. It holds back %s." % [CARDS[slow[0].kind].name, slow[0].tier, "1 card" if slow[1] == 1 else "%d cards" % slow[1]])
	for r in got.relics:
		notice.append("Relic found: %s" % Lab.RELICS[r][0])


# ---------------- every frame ----------------

func _layout() -> void:
	vs = get_viewport_rect().size
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		if win.y > 0 and safe.size.y > 0:
			var k := vs.y / win.y
			inset_top = clampf(safe.position.y * k, 0, 180)
			inset_bottom = clampf((win.y - safe.end.y) * k, 0, 180)


func _process(delta: float) -> void:
	clock += delta
	awake -= delta
	_rest(delta)
	if not past.is_empty() and past[-1].of != lab:
		past.clear()   # another board
	group = group if group.keys().all(func(id): return lab.node_by_id(id) != null) else {}
	Engine.max_fps = 60 if opt("rate") == 1 or (awake > 0.0 and opt("rate") == 0) else 30   # easy on the battery while you only watch
	_layout()
	lab.step(minf(delta, 0.25))
	if testing and fast > 1:
		lab.advance(minf(delta, 0.25) * (fast - 1), 60.0)
	for e in lab.events:
		if e.k == "hall":
			notice = ([] if notice.is_empty() else notice + ["* * *"]) + ["Town Hall level %d" % e.lv] + hall_opens(e.lv, e.lv) + [hall_wants()]
			_buzz()
		elif e.k == "relic":
			say("Relic found: %s. %s." % [Lab.RELICS[e.id][0], Lab.relic_text(e.id)], GOLD, 8.0)
		elif e.k == "forge":
			var takes: Array = CARDS[lab.node_by_id(e.id).kind]["in"].keys()
			say("This Forge now smelts %s." % ITEMS[takes[0]][0] + (" It needs %s too." % ITEMS[takes[1]][0] if takes.size() > 1 else ""), GOLD, 5.0)
		elif e.k == "rare":
			var many: String = "1 %s" % ITEMS[e.good][0].trim_suffix("s") if e.many < 2.0 else "%s %s" % [fmt(e.many), ITEMS[e.good][0]]
			say("The %s found %s!" % [CARDS[lab.node_by_id(e.id).kind].name, many], GOLD, 6.0)
			glow[e.id] = 1.0
			_buzz()
		elif e.k == "built":
			glow[e.id] = 1.0
			stamps[e.id] = 0.0
		elif e.k == "study":
			say("Study done: %s. %s." % [Lab.STUDIES[e.id][0], Lab.fx_text(Lab.STUDIES[e.id][2], Lab.STUDIES[e.id][3])], GOLD, 8.0)
			_buzz()
	lab.events.clear()
	for id in glow.keys():
		glow[id] -= delta
		if glow[id] <= 0.0:
			glow.erase(id)
	for id in stamps.keys():
		stamps[id] += delta
		if stamps[id] > 2.2:
			stamps.erase(id)
	if notice.is_empty() and lab.gifts > 0 and page == "" and mode == "" and chosen == null:
		notice = ["A gift from the king", "Pick one. Each is worth %s of your town's work." % span(lab.gift_time())]
		asking = "gift"
	_guide_on()
	toast_t -= delta
	toast_age += delta
	notice_age += delta
	if notice != notice_was:
		notice_was = notice.duplicate()
		notice_age = 0.0
	ground.follow(delta)
	save_t += delta
	if save_t >= 10.0:
		save_game()
	queue_redraw()


## The same for the message box: the new cards themselves, to look at.
func hall_opens(from: int, to: int) -> Array:
	var cards := []
	var ores := []
	for lv in range(from, to + 1):
		for k in Lab.opens(lv):
			if Lab.is_forge(k):
				ores.append(ITEMS[Lab.ORES.find_key(k)][0])
			else:
				cards.append(k)
				fresh[k] = true
	var out := []
	if not cards.is_empty():
		out.append("%d new card%s to build" % [cards.size(), "" if cards.size() == 1 else "s"])
		out.append({"cards": cards.slice(-10)})
	if not ores.is_empty():
		out.append("The Forge can now smelt %s." % listed(ores))
	var parts := Lab.Data.LATER.keys().filter(func(g): return not Lab.Data.LEFT.values().any(func(x): return x.has(g)) and Lab.Data.LATER[g] > from - 1 and Lab.Data.LATER[g] <= to)
	if not parts.is_empty():
		out.append("Mixed bags have %s in them now." % listed(parts.map(func(g): return ITEMS[g][0])))
	for lv in range(from, to + 1):
		out += _extra_news(lv)
	return out


func _extra_news(lv: int) -> Array:
	var out := []
	for k in Lab.Data.LEFT:
		for g in Lab.Data.LEFT[k]:
			if Lab.Data.LATER[g] == lv:
				out.append("%ss now leave %s in storage." % [CARDS[k].name, ITEMS[g][0]])
	if Lab.STUDIES.values().any(func(s): return s[1] == lv):
		out.append("New study in the Library%s." % (", in the Menu" if lv == 4 else ""))
	var found := Lab.TOWNS.values().filter(func(t): return t[1] == lv)
	if not found.is_empty():
		out.append("%s is on the Map now%s." % [found[0][0], ". Send it goods and it helps you back" if lv == MAP_FROM else ""])
	return out


## What a Town Hall level brings.
func hall_news(lv: int) -> Array:
	var cards := Lab.opens(lv)
	var ores := cards.filter(func(k): return Lab.is_forge(k)).map(func(k): return ITEMS[Lab.ORES.find_key(k)][0])
	var fresh := cards.filter(func(k): return not Lab.is_forge(k)).map(func(k): return CARDS[k].name)
	var out := []
	if not fresh.is_empty():
		out.append("New card%s: %s" % ["" if fresh.size() == 1 else "s", ", ".join(fresh)])
	if not ores.is_empty():
		out.append("The Forge can now smelt %s." % ", ".join(ores))
	var parts := Lab.Data.LATER.keys().filter(func(g): return not Lab.Data.LEFT.values().any(func(x): return x.has(g)) and Lab.Data.LATER[g] == lv)
	if not parts.is_empty():
		out.append("Mixed bags have %s in them now." % listed(parts.map(func(g): return ITEMS[g][0])))
	return out


func hall_wants() -> String:
	var want: Dictionary = lab.hall_takes()
	if want.is_empty():
		return "It is as grand as it gets. You built it all."
	return "Now it wants %s a minute." % listed(want.keys().map(func(g): return "%s %s" % [fmt(roundf(want[g] * 60)), ITEMS[g][0]]))


## "a, b and c"
static func listed(words: Array) -> String:
	return words[0] if words.size() == 1 else ", ".join(words.slice(0, -1)) + " and " + words[-1]


## The goods still missing, in words.
func missing(need: Dictionary, coins := 0.0) -> String:
	var out := []
	if lab.credits < coins:
		out.append("%s more coins" % fmt(ceilf(coins - lab.credits)))
	for g in need:
		var short: float = need[g] - lab.stock.get(g, 0.0)
		if short > 0.001:
			out.append("%s more %s" % [fmt(ceilf(short)), ITEMS[g][0]])
	return listed(out) if not out.is_empty() else "nothing"


## When there will be enough, or why there won't.
func until(need: Dictionary, coins := 0.0) -> String:
	if need.values().any(func(v): return v > lab.holds()):
		return "More than you have room for"
	var t: float = lab.wait_for(need, coins)
	if t < INF:
		return "Enough in %s" % span(t)
	for g in need:
		if lab.stock.get(g, 0.0) < need[g] - 0.001 and lab.into.get(g, 0.0) <= lab.off.get(g, 0.0):
			return "No %s coming in" % ITEMS[g][0]
	return "No coins coming in"


## Goods as pictures with have/need, side by side. Red where there are too few.
func bill(at: Vector2, width: float, need: Dictionary, size: int, on_paper := false) -> void:
	var w := width / maxf(1.0, need.size())
	var i := 0
	for g in need:
		var have: float = floorf(lab.stock.get(g, 0.0))
		var ok: bool = have >= need[g]
		var p := at + Vector2(w * i, 0)
		icon(source[g], p + Vector2(0, -size * 0.95), size + 4, dye(g) if on_paper else Color(ITEMS[g][2]))
		text(p + Vector2(size + 10, 0), "%s/%s %s" % [fmt(have), fmt(need[g]), ITEMS[g][0]], size, (INK if ok else WAX) if on_paper else TEXT if ok else BAD, 0, w - size - 20)
		i += 1


func first(kind: String):
	for n in lab.nodes:
		if n.kind == kind:
			return n
	return null


func wired(a: String, b: String) -> bool:
	return lab.links.any(func(l): return lab.node_by_id(l.a).kind == a and lab.node_by_id(l.b).kind == b)


func _guide_on() -> void:
	while lab.guide >= 0:
		var done := false
		match lab.guide:
			0: done = wired("deep_mine", "smelter") or wired("copper_mine", "smelter")
			1: done = wired("smelter", "market")
			2: done = first("woods") != null or first("forest") != null
			3: done = wired("woods", "carpenter") or wired("forest", "carpenter")
			4: done = wired("smelter", "store") and wired("carpenter", "store")
			5: done = lab.nodes.any(func(n): return n.tier > 1 or n.left > 0.0)
			6: done = wired("smelter", "hall") and wired("carpenter", "hall")
		if lab.guide == 2 and tray_skill == "mining":
			tray_skill = "crafting"
		if not done:
			return
		lab.guide += 1
		if lab.guide >= GUIDE.size():
			lab.guide = -1
			say("That's all there is to it.", GOLD, 3.0)


func stamped(id: int) -> void:
	stamps[id] = 0.0


func act(what: String, arg = null) -> void:
	match what:
		"tab":
			page = arg
			picking = null
			chosen = null
			picked = null
		"skill":
			for k in tray_kinds():
				if tray_skill != arg:
					fresh.erase(k)
			tray_skill = arg
			tray_x = 0.0
			tray_tip = ""
		"ok":
			if notice.any(func(t): return t is Dictionary):   # the new cards are what the tray shows next
				tray_skill = CARDS[fresh.keys()[0]].skill if not fresh.is_empty() else tray_skill
				tray_x = 0.0
				tray_tip = ""
			notice = []
			asking = ""
		"set":
			set_opt(arg)
			_buzz()
		"copy":
			DisplayServer.clipboard_set(backup())
			say("Backup copied. Paste it somewhere safe, like a note.", GOLD, 5.0)
		"restore":
			restoring = from_backup(DisplayServer.clipboard_get())
			if restoring.is_empty():
				say("Copy your backup text first, then tap here.", BAD, 5.0)
			else:
				asking = "restore"
				notice = ["Use this backup?", "It is from %s ago, at Town Hall level %d." % [span(maxf(0.0, now() - float(restoring.get("saved_at", now())))), int(restoring.lab.get("hall", 1))], "It takes the place of the game you have now."]
		"restore_yes":
			var back := Lab.new()
			back.from_dict(restoring.lab)
			Save.write(save_dir + save_name(), back, minf(now(), float(restoring.get("saved_at", now()))))
			restoring = {}
			notice = []
			asking = ""
			page = ""
			chosen = null
			picked = null
			glow.clear()
			fresh.clear()
			load_game()
			say("Your backup is back.", GOLD)
		"erase":
			asking = "erase"
			notice = ["Erase all progress?", "Your cards, goods, coins, Town Hall and relics all go, and you start again from the first mine.", "This can't be undone."]
		"erase_yes":
			Save.erase(save_dir + save_name())
			notice = []
			asking = ""
			page = ""
			chosen = null
			picked = null
			tray_skill = "mining"
			tray_tip = ""
			tray_x = 0.0
			glow.clear()
			fresh.clear()
			load_game()
			save_game()
			say("A fresh start.", GOLD)
		"close":
			chosen = null
		"fit":
			fit()
		"pick":
			picking = chosen
			page = "goods"
		"good":
			lab.set_good(lab.node_by_id(picking), arg)
			picking = null
			page = ""
			said.clear()
			_buzz()
		"keep":
			lab.set_keep(lab.node_by_id(chosen), arg)
			said.clear()
			_buzz()
		"gift":
			lab.take_gift(arg)
			notice = []
			asking = ""
			say("The king's gift is yours.", GOLD)
			_buzz()
		"study":
			if lab.begin_study(arg):
				past.clear()
				_buzz()
			else:
				say("You need %s." % missing(lab.study_cost(arg)) if lab.study == "" else "One study at a time.", BAD)
		"town":
			town = arg
		"send":
			if lab.supply(arg):
				past.clear()
				say("%s grew. %s." % [Lab.TOWNS[arg][0], Lab.fx_text(Lab.TOWNS[arg][2], Lab.TOWNS[arg][3])], GOLD, 5.0)
				_buzz()
			else:
				say("You need %s." % missing(lab.town_asks(arg)), BAD)
		"skip":
			lab.guide = -1
			say("Tutorial skipped.", TEXT)
			save_game()
		"undo":
			undo()
			_buzz()
		"lasso":
			page = ""
			lasso_next = true
			say("Drag a box around the cards to move.", TEXT, 4.0)
		"up_all":
			remember("upgrades started")
			var many: int = lab.upgrade_all()
			say("%d upgrade%s started." % [many, "" if many == 1 else "s"], GOLD)
			_buzz()
		"cut":
			remember("link removed")
			lab.unlink(picked)
			picked = null
		"up":
			sure = false
			var n: Dictionary = lab.node_by_id(chosen)
			remember("%s upgrade" % CARDS[n.kind].name)
			if not lab.upgrade(n):
				lab.enqueue(n)
			_buzz()
		"sell":
			if sure or not opt("ask"):
				sure = false
				var n: Dictionary = lab.node_by_id(chosen)
				chosen = null
				remember("%s sold" % CARDS[n.kind].name)
				say("Sold for %s." % fmt(lab.sell(n)), GOLD)
			else:
				sure = true
		"tidy":
			remember("tidy up")
			lab.tidy()
			page = ""
			fit()
		"big":
			save_game()
			lab = Trial.board()
			testing = true
			page = ""
			fit()
		"fast":
			if not testing:   # on a copy, so your own board keeps its honest time
				save_game()
				var copy := Lab.new()
				copy.from_dict(JSON.parse_string(JSON.stringify(lab.to_dict())))
				lab = copy
				testing = true
			fast = 60 if fast == 1 else 1
			page = ""
		"mine":
			testing = false
			fast = 1
			page = ""
			load_game()


# ---------------- drawing ----------------

func text(at: Vector2, t: String, size: int, col: Color, align := 0, width := -1.0, strong := false) -> void:
	var f: Font = bold if strong else font
	if width > 0.0:   # shrink to fit rather than cut off
		var key := [t, size, width, strong]
		if not fits.has(key):
			if fits.size() > 3000:
				fits.clear()
			var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			fits[key] = size if w <= width else maxi(9, floori(size * width / w))
		size = fits[key]
	draw_string(f, at, t, [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align], width, size, col)


func fold(t: String, size: int, width: float) -> Array:
	var out := [""]
	for w in t.split(" "):
		var next: String = w if out[-1] == "" else out[-1] + " " + w
		if out[-1] != "" and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
			out.append(w)
		else:
			out[-1] = next
	return out


func icon(k: String, at: Vector2, s: float, col: Color) -> void:
	var key := [k, col.to_rgba32() | 255]
	if not icon_tex.has(key):
		var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		im.fill(Color(col, 0.0))
		shade(im, Icons.ICONS[k], Vector2i.ZERO, Color(col, 1.0))
		im.resize(64, 64, Image.INTERPOLATE_NEAREST)
		im.generate_mipmaps()
		icon_tex[key] = ImageTexture.create_from_image(im)
	draw_texture_rect(icon_tex[key], Rect2(at, Vector2(s, s)), false, Color(1, 1, 1, col.a))


## Puts a picture's dots into an image: one colour, with a lit edge and a shaded one.
static func shade(im: Image, rows: Array, at: Vector2i, col: Color) -> void:
	var tones := {"o": col.lightened(0.28), "#": col, "x": col.darkened(0.3)}
	for y in rows.size():
		for x in rows[y].length():
			if tones.has(rows[y][x]):
				im.set_pixel(at.x + x, at.y + y, tones[rows[y][x]])


## Twice as many dots, with the steps in slanted lines filled in (the old Scale2x way).
static func smooth(rows: Array) -> Dictionary:
	var dot := func(x: int, y: int) -> bool: return y >= 0 and y < rows.size() and x >= 0 and x < rows[y].length() and rows[y][x] == "#"
	var out := {}
	for y in 8:
		for x in 8:
			var me: bool = dot.call(x, y)
			var a: bool = dot.call(x, y - 1)
			var b: bool = dot.call(x + 1, y)
			var c: bool = dot.call(x - 1, y)
			var d: bool = dot.call(x, y + 1)
			var four := [a if c == a and c != d and a != b else me, b if a == b and a != c and b != d else me,
				c if d == c and d != b and c != a else me, d if b == d and b != a and d != c else me]
			for i in 4:
				if four[i]:
					out[Vector2i(x * 2 + i % 2, y * 2 + i / 2)] = true
	return out


## 8000 -> "2h 13m"
static func span(secs: float) -> String:
	var t := ceili(secs)
	if t < 60:
		return "%ds" % t
	if t < 3600:
		return "%dm %02ds" % [floori(t / 60.0), t % 60] if t < 600 else "%dm" % ceili(t / 60.0)
	return "%dh %02dm" % [floori(t / 3600.0), floori((t % 3600) / 60.0)]


func button(r: Rect2, what: String, arg = null) -> void:
	hits.append({"rect": r, "act": what, "arg": arg})


static func tint(kind: String) -> Color:
	return Color(ITEMS[CARDS[kind].out][2]) if CARDS[kind].out != "" else Color("#d9b86a") if Lab.is_store(kind) else Color(Lab.SKILLS.uploading.col)


## A rounded box, kept so each look is only made once.
func box(r: Rect2, col: Color, edge := Color.TRANSPARENT, thick := 0, round_ := 11, flat_top := false) -> void:
	var key := [col, edge, thick, round_, flat_top]
	if not boxes.has(key):
		var b := StyleBoxFlat.new()
		b.bg_color = col
		b.border_color = edge
		b.set_border_width_all(thick)
		b.set_corner_radius_all(round_)
		if flat_top:
			b.corner_radius_top_left = 0
			b.corner_radius_top_right = 0
		b.draw_center = col.a > 0.0
		boxes[key] = b
	draw_style_box(boxes[key], r)


## A good's own colour, dark enough for paper.
static func dye(good: String) -> Color:
	var c := Color(ITEMS[good][2])
	return Color.from_hsv(c.h, minf(1.0, c.s * 1.3), minf(c.v, 0.5))


## A strip of paper like the cards are made of. Everything to press or read is on one.
func slip(r: Rect2, col := PAPER, round_ := 10) -> void:
	var key := ["slip", col, round_]
	if not boxes.has(key):
		var b := StyleBoxFlat.new()
		b.bg_color = col
		b.border_color = col.darkened(0.3)
		b.border_width_bottom = 4
		b.set_corner_radius_all(round_)
		b.corner_detail = 5
		b.shadow_color = Color(0, 0, 0, 0.35)
		b.shadow_size = 5
		b.shadow_offset = Vector2(0, 4)
		boxes[key] = b
	draw_style_box(boxes[key], r)


## 0 to 1, a little past it, and back: how things pop up.
static func pop(t: float) -> float:
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + 2.2 * x * x * x + 1.2 * x * x


## Draws what follows bigger or smaller around a point. Vector2.ONE and no shift puts it back.
func swell(c: Vector2, s: float, lean := 0.0) -> void:
	draw_set_transform(c - (c * s).rotated(lean), lean, Vector2(s, s))


## What a shop sells now: [good, coins a second], the best first.
func sales(n: Dictionary) -> Array:
	var sum := {}
	for l in lab.links:
		if lab.strapped(l.b, n.id):
			var each: Dictionary = lab.sold.get(l.id, {}) if l.has("all") else {good_of(l): lab.carry.get(l.id, 0.0)}
			for g in each:
				sum[g] = sum.get(g, 0.0) + each[g] * ITEMS[g][1] * CARDS[n.kind].pay * (1.0 + lab.fx("pay")) * lab.share(n)
	var out := sum.keys().map(func(g): return [g, sum[g]])
	out.sort_custom(func(x, y): return x[1] > y[1])
	return out


func earns(n: Dictionary) -> float:
	return sales(n).reduce(func(s, x): return s + x[1], 0.0)


## What the rows on a card say: [picture, words, number, colour].
func card_rows(kind: String, flag: Array, n: Dictionary, open_forge: bool) -> Array:
	var rows := []
	var c: Dictionary = CARDS[kind]
	if Lab.is_shop(kind):
		var sold := sales(n) if not n.is_empty() else []
		for x in sold.slice(0, 3 if sold.size() < 4 else 2):
			rows.append([x[0], "", "+%s/s" % fmt(x[1]), TEXT])
		if sold.size() > 3:
			rows.append(["", "and %d more" % (sold.size() - 2), "", DIM])
		if rows.is_empty():
			rows.append(["", "sells any goods", "", DIM])
	elif Lab.is_store(kind) and not n.is_empty() and n.good != "all":   # it only sends this one
		rows.append([n.good, "", fmt(floorf(lab.stock.get(n.good, 0.0))), FULL if lab.is_full(n.good) else TEXT])
		rows.append(["", "sends this", "", DIM])
	elif Lab.is_store(kind):
		var most := lab.stock.keys().filter(func(g): return lab.stock[g] >= 1.0)
		most.sort_custom(func(x, y): return lab.stock[x] > lab.stock[y])
		for g in most.slice(0, 3 if most.size() < 4 else 2) if not n.is_empty() else []:
			rows.append([g, "", fmt(floorf(lab.stock[g])), FULL if lab.is_full(g) else TEXT])
		if most.size() > 3 and not n.is_empty():
			rows.append(["", "and %d more" % (most.size() - 2), "", DIM])
		if rows.is_empty():
			rows.append(["", "keeps any goods", "", DIM])
	elif Lab.is_hall(kind):
		var left: Dictionary = lab.hall_left() if not n.is_empty() and lab.hall_waits() else {}
		for g in lab.hall_takes() if not n.is_empty() else []:
			if left.has(g):   # saving up: what the pile has of what the level takes
				var have: float = lab.hall_has(g)
				rows.append([g, "", "%s/%s" % [fmt(floorf(have)), fmt(ceilf(left[g]))], TEXT if have >= left[g] - 0.01 else BAD])
				continue
			var short: bool = not lab.has_input(n, g) or (lab.gets(n, g) < lab.needs(n, g) * Lab.FLAT_OUT)
			rows.append([g, "", "%s/%s" % [fmt(roundf(lab.gets(n, g) * 60)), fmt(roundf(lab.needs(n, g) * 60))], BAD if short else TEXT])
	elif Lab.is_mixed(kind) and not n.is_empty():   # what it brings, and in red what nobody takes
		var lost := lab.wasted(n)
		for g in Lab.bag_parts(n):
			var all: float = lab.run.get(n.id, 0.0) * Lab.bag_parts(n)[g]
			if not lab.known(g):   # nothing uses it yet
				rows.append([g, "", "hall %d" % Lab.Data.LATER[g], DIM])
				continue
			rows.append([g, "", "%s/%s" % [fmt(roundf((all - lost[g]) * 60)), fmt(roundf(all * 60))] if lost.has(g) else "+%s" % fmt(roundf(all * 60)), BAD if lost.has(g) else TEXT])
	elif Lab.BAGS.has(c.out) and (c.has("coin") or not c["in"].is_empty()):
		for g in c["in"]:   # what it takes, and then all it gives in one row
			rows.append([g, "%d" % c["in"][g], ITEMS[g][0], TEXT])
		if c.has("coin"):
			rows.append(["", "%s coins each" % fmt(c.coin), "", TEXT])
		rows.append(["", "@" + c.out, "", TEXT])
	elif Lab.BAGS.has(c.out):
		for g in Lab.BAGS[c.out].parts:
			rows.append([g, "", "%d%%" % roundi(Lab.BAGS[c.out].parts[g] * 100), TEXT])
	elif open_forge:
		rows.append(["", "smelts any ore", "", DIM])
	elif c["in"].is_empty():
		rows.append(["", "sells for %s" % fmt(ITEMS[c.out][1]), "", TEXT])
	else:
		for g in c["in"]:
			if n.is_empty():
				rows.append([g, "%d" % c["in"][g], ITEMS[g][0], TEXT])
			else:
				var short: bool = not lab.has_input(n, g) or (not flag.is_empty() and flag[0] == "in" and g in lab.shorts.get(n.id, []) and lab.busy(n) < Lab.FLAT_OUT)
				rows.append([g, "%d" % c["in"][g], "%s/%s" % [fmt(roundf(lab.gets(n, g) * 60)), fmt(roundf(lab.needs(n, g) * 60))], BAD if short else TEXT])
	return rows


## One card, drawn the same on the board and in the tray: its name, a picture on its skill's
## colour, a row for each thing it takes, and a strip with what comes out. The strip's edge
## fills as the card gets busier. `n` is the card itself when it stands on the board.
func card(at: Vector2, kind: String, line: String, line_col: Color, dim := false, busy := -1.0, flag := [], n := {}, held := false) -> void:
	var c: Dictionary = CARDS[kind]
	var fade := 0.7 if dim else 1.0
	var ink := Color(Lab.SKILLS[c.skill].col)
	ink = Color.from_hsv(ink.h, minf(1.0, ink.s * 1.25), 0.46)
	var paper := PAPER.lerp(BG, 0.42) if dim else PAPER
	var open_forge: bool = Lab.is_forge(kind) and (n.is_empty() or lab.ore_of(n) == "")
	var id: Variant = kind if n.is_empty() else n.id
	if not said.has(id):
		said[id] = card_rows(kind, flag, n, open_forge)
	var rows: Array = said[id]
	var key := [paper, held]
	if not boxes.has(key):
		var b := StyleBoxFlat.new()
		b.bg_color = paper
		b.border_color = paper.darkened(0.3)
		b.border_width_bottom = 4
		b.set_corner_radius_all(11)
		b.corner_detail = 5
		b.shadow_color = Color(0, 0, 0, 0.3 if held else 0.42)
		b.shadow_size = 16 if held else 7
		b.shadow_offset = Vector2(0, 26 if held else 7)
		boxes[key] = b
	draw_style_box(boxes[key], Rect2(at, CARD))
	var edge := [ink, fade]
	if not boxes.has(edge):
		var b := StyleBoxFlat.new()
		b.border_color = Color(ink, fade)
		b.set_border_width_all(2)
		b.set_corner_radius_all(7)
		b.corner_detail = 3
		b.draw_center = false
		boxes[edge] = b
	draw_style_box(boxes[edge], Rect2(at + Vector2(4, 4), CARD - Vector2(8, 11)))
	var rank: int = 0 if n.is_empty() else n.tier / 10 if not Lab.is_hall(kind) else lab.hall / 6
	if rank > 0:   # finer paper: gilt corners, then a gilt line, then studs on the sides
		var gilt := Color(HONEY, fade)
		var a := at + Vector2(6, 6)
		var z := at + CARD - Vector2(6, 9)
		for q in [[a, Vector2(1, 1)], [Vector2(z.x, a.y), Vector2(-1, 1)], [Vector2(a.x, z.y), Vector2(1, -1)], [z, Vector2(-1, -1)]]:
			draw_colored_polygon(PackedVector2Array([q[0], q[0] + Vector2(11 * q[1].x, 0), q[0] + Vector2(0, 11 * q[1].y)]), gilt)
		if rank > 1:
			draw_rect(Rect2(at + Vector2(1.5, 1.5), CARD - Vector2(3, 7)), gilt, false, 2.0)
		if rank > 2:
			for x in [at.x + 5, at.x + CARD.x - 5]:
				draw_colored_polygon(PackedVector2Array([Vector2(x, at.y + 84), Vector2(x + 6, at.y + 92), Vector2(x, at.y + 100), Vector2(x - 6, at.y + 92)]), gilt)
	text(at + Vector2(9, 25), c.name, 17, Color(INK, fade), 1, CARD.x - 18, true)
	var art := Rect2(at + Vector2(8, 31), Vector2(CARD.x - 16, CARD.y - FOOT - 35 - rows.size() * 20))
	var head := 0.0 if flag.is_empty() else 24.0
	var big := minf(64.0 if n.is_empty() else 48.0, art.size.y - head - 4.0)
	var pic := Vector2(art.get_center().x - big * 0.5, art.end.y - 2 - big if head > 0 or art.size.y < 72 else art.get_center().y - big * 0.5 + 2)
	var works: bool = busy > 0.01 and n.get("left", 0.0) <= 0.0 and on_board
	if works:
		var beat := clock * 2.5 + at.x
		var mid := pic + Vector2(big, big) * 0.5
		var lean := 0.0
		var shift := Vector2.ZERO
		match c.skill:   # each trade moves its own way
			"mining", "crafting": lean = maxf(0.0, sin(beat * 1.6)) * 0.16
			"forging": shift.y = -absf(sin(beat * 1.8)) * 3.5
			"farming": lean = sin(beat) * 0.07
			"fishing": shift = Vector2(sin(beat * 0.7) * 2.0, cos(beat * 1.4) * 1.8)
			_: shift.y = -absf(sin(beat)) * 2.0
		draw_set_transform_matrix(Transform2D(0.0, Vector2(zoom, zoom), 0.0, -cam * zoom) * Transform2D(lean, mid + shift) * Transform2D(0.0, -mid))
	var sends: String = n.get("good", "")
	icon(source[sends] if ITEMS.has(sends) else c.icon, pic, big, Color(ink, fade))
	if c.icon == "vein":   # a lump of what this mine digs up, since the mines share a picture
		icon("clay", pic + Vector2(big * 0.58, big * 0.56), big * 0.46, Color(dye(c.out), fade))
	if works:
		draw_set_transform(-cam * zoom, 0.0, Vector2(zoom, zoom))
	if not flag.is_empty():
		draw_rect(Rect2(art.position, Vector2(art.size.x, 23)), WAX if flag[0] == "in" else SEA)
		text(art.position + Vector2(4, 17), flag[1] if flag.size() < 5 else "low on %s" % flag[1], 16, Color("#fff6e4"), 1, art.size.x - 8, true)
	if not n.is_empty():
		text(Vector2(art.position.x + 3, art.end.y - 4), "level" if Lab.is_hall(kind) else "size", 12, Color(SOFT, fade))
		text(Vector2(art.position.x + 4, art.end.y - 4), str(lab.hall if Lab.is_hall(kind) else n.tier), 17, Color(INK, fade), 2, art.size.x - 7, true)
		if not Lab.is_hall(kind) and not Lab.is_store(kind):   # how much of the time it works
			text(Vector2(art.position.x + 3, art.end.y - 19), "%d%%" % roundi(lab.busy(n) * 100), 12, Color(INK if lab.busy(n) >= Lab.FLAT_OUT else SOFT, fade))
	var y := art.end.y
	draw_rect(Rect2(at.x + 12, y, CARD.x - 24, 1), Color(ink, 0.5 * fade))
	y += 1
	for r in rows:
		var say_col := Color(WAX if r[3] == BAD else SEA if r[3] == FULL else SOFT if r[3] == DIM else INK, fade)
		if r[0] != "":
			var number: bool = r[2] != "" and r[1] != ""
			if number:
				text(Vector2(at.x + 11, y + 16), r[1], 15, Color(INK, fade), 0, 14, true)
			icon(source[r[0]], Vector2(at.x + (24 if number else 11), y + 2), 18, Color(dye(r[0]), fade))
			text(Vector2(at.x + 44, y + 16), r[2], 15, say_col, 2, CARD.x - 55, r[3] == BAD)
		elif r[1].begins_with("@"):   # a picture for each good in the bag
			var parts: Array = Lab.BAGS[r[1].substr(1)].parts.keys()
			for i in parts.size():
				icon(source[parts[i]], Vector2(at.x + CARD.x * 0.5 + (i - parts.size() * 0.5) * 30.0 + 6, y + 2), 18, Color(dye(parts[i]), fade))
		else:
			text(Vector2(at.x + 9, y + 16), r[1], 14, say_col, 1, CARD.x - 18)
		y += 20
	var foot := at + Vector2(12, CARD.y - FOOT - 1)
	draw_rect(Rect2(foot, Vector2(CARD.x - 24, 3)), Color(INK, 0.18 * fade))
	if n.get("left", 0.0) > 0.0:
		draw_rect(Rect2(foot, Vector2((CARD.x - 24) * clampf(1.0 - n.left / lab.time_to_build(n.get("to", n.tier + 1) - 1), 0.0, 1.0), 3)), WAX)
		text(at + Vector2(9, CARD.y - FOOT + 12), "size %d in %s" % [n.get("to", n.tier + 1), span(n.left)], 13, WAX, 1, CARD.x - 18)
	else:
		if busy > 0.01:
			draw_rect(Rect2(foot, Vector2((CARD.x - 24) * busy, 3)), ink)
		var next: bool = not n.is_empty() and not lab.queue.is_empty() and lab.queued(n)
		text(at + Vector2(9, CARD.y - FOOT + 12), "size %d queued" % (n.tier + 1) if next else foot_word(kind, open_forge, n), 12, Color(WAX if next else SOFT, fade), 1, CARD.x - 18)
	text(at + Vector2(9, CARD.y - FOOT + 27), line, 16, Color(SOFT if line_col == DIM else INK, fade), 1, CARD.x - 18, true)


## The goods themselves, moving along a link, each with a dark rim so it stands out.
func parcels(pts: PackedVector2Array, from: float, gap: float, good: String, col: Color) -> void:
	var key := "parcel " + good
	if not icon_tex.has(key):
		var im := Image.create(20, 20, false, Image.FORMAT_RGBA8)
		im.fill(Color(INK, 0.0))
		var rows: Array = Icons.ICONS[source[good]]
		for y in 16:
			for x in 16:
				if rows[y][x] != ".":
					im.fill_rect(Rect2i(x, y, 5, 5), INK)
		shade(im, rows, Vector2i(2, 2), col)
		im.resize(80, 80, Image.INTERPOLATE_NEAREST)
		icon_tex[key] = ImageTexture.create_from_image(im)
	var seen := Rect2(cam, vs / zoom).grow(20)
	var left := from
	for i in range(1, pts.size()):
		var s := pts[i - 1].distance_to(pts[i])
		if s < 0.01:
			continue
		while left <= s:
			var at := pts[i - 1].lerp(pts[i], left / s)
			if seen.has_point(at):
				draw_texture_rect(icon_tex[key], Rect2(at - Vector2(10, 10), Vector2(20, 20)), false)
			left += gap
		left -= s


## People who walk along under some of the goods.
func carriers(pts: PackedVector2Array, from: float) -> void:
	if not icon_tex.has("walk0"):
		for f in 2:
			var im := Image.create(8, 12, false, Image.FORMAT_RGBA8)
			im.fill(Color(INK, 0.0))
			var rows: Array = [["..###...", "..###...", ".#####..", "#.###.#.", "..###...", "..###...", ".##.##..", ".#...##."], ["..###...", "..###...", ".#####..", ".#####..", "..###...", "..###...", "..###...", "..##...."]][f]
			for y in 8:
				for x in 8:
					if rows[y][x] == "#":
						im.set_pixel(x, y + 2, INK)
			im.resize(64, 96, Image.INTERPOLATE_NEAREST)
			icon_tex["walk%d" % f] = ImageTexture.create_from_image(im)
	var seen := Rect2(cam, vs / zoom).grow(20)
	var left := from
	for i in range(1, pts.size()):
		var s := pts[i - 1].distance_to(pts[i])
		if s < 0.01:
			continue
		while left <= s:
			var at := pts[i - 1].lerp(pts[i], left / s)
			if seen.has_point(at):
				draw_texture_rect(icon_tex["walk%d" % (int(clock * 5.0 + i) % 2)], Rect2(at + Vector2(-8, 5), Vector2(16, 24)), false)
			left += 360.0
		left -= s


## Copies set side by side are strapped together. See Lab.row().
func straps() -> void:
	for a in lab.nodes:
		var all: Array = lab.row(a)
		if all[0].id != a.id:
			continue
		var ink := Color(Lab.SKILLS[CARDS[a.kind].skill].col).darkened(0.15)
		for i in range(1, all.size()):
			if all[i].pos != all[i - 1].pos + Vector2(CARD.x + Lab.GRID, 0):
				continue   # one of them is in the player's hand
			for y in [52.0, 126.0]:
				var r := Rect2(all[i - 1].pos + Vector2(CARD.x - 5, y), Vector2(Lab.GRID + 10, 12))
				draw_rect(Rect2(r.position + Vector2(0, 4), r.size), Color(0, 0, 0, 0.4))
				draw_rect(r, ink)


func foot_word(kind: String, open_forge: bool, n: Dictionary) -> String:
	if Lab.is_shop(kind):
		return "coins"
	if Lab.is_store(kind):
		return "room, shared" if lab.nodes.filter(func(m): return Lab.is_store(m.kind)).size() > 1 else "room for each"
	if Lab.is_hall(kind):
		return "to level %d" % (lab.hall + 1) if not lab.hall_takes().is_empty() else "finished"
	return "bars" if open_forge else ITEMS[CARDS[kind].out][0]


## The big words at the foot of a card on the board.
func foot_line(n: Dictionary) -> String:
	if Lab.is_shop(n.kind):
		return "+%s/s" % fmt(earns(n))
	if Lab.is_store(n.kind):
		return fmt(lab.holds())
	if Lab.is_hall(n.kind):
		if lab.hall_takes().is_empty():
			return "level %d" % lab.hall
		var speed: float = lab.run.get(n.id, 0.0)
		return span((lab.hall_time() - lab.hall_work) / speed) if speed > 0.001 else "waiting" if lab.hall_waits() else "no goods"
	return "%s/min" % fmt(lab.run.get(n.id, 0.0) * 60.0)


## How full the edge of its strip is.
func foot_fill(n: Dictionary) -> float:
	if Lab.is_hall(n.kind):
		return lab.hall_work / lab.hall_time() if not lab.hall_takes().is_empty() else 1.0
	if Lab.is_store(n.kind):
		return clampf(lab.stock.values().max() / lab.holds(), 0.0, 1.0) if not lab.stock.is_empty() else 0.0
	return lab.busy(n)


## The gold edge of a card that is chosen or can take a wire.
func ring(r: Rect2) -> void:
	box(r.grow(6), Color.TRANSPARENT, Color(INK, 0.55), 7, 15)
	box(r.grow(4), Color.TRANSPARENT, GOLD, 4, 14)


func _draw() -> void:
	hits.clear()
	if clock > said_t or clock < said_t - 1.0 or said_for != [lab, lab.links.size(), lab.nodes.size()]:
		said.clear()
		said_t = clock + 0.25
		said_for = [lab, lab.links.size(), lab.nodes.size()]
	lay_wires()
	if page == "":
		_board()
		if chosen != null and lab.node_by_id(chosen) != null:
			_panel()
		else:
			_tray()
		_over()
	else:
		match page:
			"goods": _goods()
			"relics": _relics()
			"library": _library()
			"kingdom": _kingdom()
			"menu": _menu()
			"settings": _settings()
	_bar()
	_nav()
	_toast()
	if not notice.is_empty():
		_notice()


func _board() -> void:
	draw_set_transform(-cam * zoom, 0.0, Vector2(zoom, zoom))
	if mode in ["card", "new", "group"] and moved:
		var g := Lab.GRID * 2.0
		var a := world(Vector2.ZERO).snapped(Vector2(g, g))
		var b := world(vs)
		for i in int((b.x - a.x) / g) + 1:
			for j in int((b.y - a.y) / g) + 1:
				draw_rect(Rect2(a + Vector2(i, j) * g - Vector2(1.5, 1.5), Vector2(3, 3)), Color(INK, 0.35))
	ground.weather(self)
	for l in lab.links:
		var pts: PackedVector2Array = paths.get(l.id, PackedVector2Array())
		if pts.size() < 2:
			continue
		var col := Color(ITEMS[good_of(l)][2]) if good_of(l) != "" else GOLD
		var line := dye(good_of(l)) if good_of(l) != "" else HONEY
		var flow: float = lab.carry.get(l.id, 0.0)
		if picked == l.id:
			draw_polyline(curves.get(l.id, pts), PAPER, 13.0, true)
		if not curves.has(l.id):
			curves[l.id] = curve(pts)
		if zoom > 0.3:   # an inked edge
			draw_polyline(curves[l.id], Color(INK, 0.55 if flow > 0.0 else 0.22), 7.5, true)
		draw_polyline(curves[l.id], line.lerp(LAND, 0.12 if flow > 0.0 else 0.55), 4.5, true)
		if flow > 0.0 and zoom > 0.5 and opt("walkers"):
			carriers(curves[l.id], fposmod(clock * 60.0, 360.0))
		if flow > 0.0:
			if good_of(l) != "":
				var mix: Array = lab.sold[l.id].keys() if lab.sold.has(l.id) and not Lab.is_shop(lab.node_by_id(l.b).kind) else [good_of(l)]
				for i in mix.size():   # a link from a mixed bag shows all it carries, one after another
					var gap := 120.0 if mix.size() == 1 else 90.0
					parcels(curves[l.id], fposmod(clock * 60.0 + i * gap, gap * mix.size()), gap * mix.size(), mix[i], Color(ITEMS[mix[i]][2]).lightened(0.25))
			else:
				arrows(curves[l.id], fposmod(clock * 60.0, 56.0), 56.0, INK)
	var seen := Rect2(cam, vs / zoom).grow(20)
	if zoom > 0.35:
		motes(seen.grow(60))
	on_board = true
	for n in lab.nodes:
		if seen.intersects(Rect2(n.pos, CARD)):
			_node(n)
	on_board = false
	straps()
	for id in stamps:   # a wax seal comes down on a card that was built
		var n = lab.node_by_id(id)
		if n == null:
			continue
		var t: float = stamps[id]
		var s := lerpf(2.6, 1.0, clampf(t / 0.18, 0.0, 1.0)) if t < 0.18 else 1.0 + 0.08 * sin(minf((t - 0.18) * 18.0, PI))
		var a := clampf(t / 0.12, 0.0, 1.0) * clampf((2.2 - t) / 0.5, 0.0, 1.0)
		var c: Vector2 = n.pos + Vector2(CARD.x - 14, 16)
		draw_circle(c + Vector2(0, 3), 21 * s, Color(0, 0, 0, 0.3 * a))
		draw_circle(c, 21 * s, Color(WAX, a))
		draw_arc(c, 16 * s, 0, TAU, 28, Color(WAX.darkened(0.3), a), 2.0, true)
		text(c + Vector2(-20, 7), str(n.tier), 19, Color("#f3dcae", a), 1, 40, true)
	if mode == "wire" and moved:
		var to = wire_target(finger) if finger.y < low() else null
		var good := Lab.out_of(held)
		if Lab.is_store(held.kind) and held.good == "all" and to and not Lab.is_shop(to.kind) and not Lab.is_hall(to.kind) and lab.cant_link(held, to) == "":
			good = lab._from_pile(to)
		if Lab.is_mixed(held.kind) and to and lab.cant_link(held, to) == "":
			good = lab.parts_for(held, to)[0]
		var col := dye(good) if good != "" else INK
		var goal := Rect2(to.pos, CARD) if to and lab.cant_link(held, to) == "" else Rect2(world(finger), Vector2.ZERO)
		var pts := route(Rect2(held.pos, CARD), goal, held.id if goal.size.x > 0.0 else -1)
		if pts.size() > 1:
			draw_polyline(curve(pts), col, 5.0, true)
	for id in group:
		ring(Rect2(lab.node_by_id(id).pos, CARD))
	if mode == "lasso" and moved:
		box(Rect2(grab, Vector2.ZERO).expand(world(finger)), Color(GOLD, 0.15), WAX, 4)
	if mode == "new" and finger.y < low():
		ring(Rect2(free_spot(world(finger) - CARD * Vector2(0.5, 0.75), null, held_kind), CARD))
	draw_set_transform(Vector2.ZERO)


## Specks that drift up from cards at work: sparks, bubbles, chaff. Idle cards have none.
func motes(seen: Rect2) -> void:
	if not opt("smoke"):
		return
	for n in lab.nodes:
		if lab.run.get(n.id, 0.0) <= 0.0 or not seen.has_point(n.pos + CARD * 0.5):
			continue
		var col := tint(n.kind).lerp(INK, 0.45)
		if CARDS[n.kind].skill == "forging" or n.kind in SMOKY:   # smoke, and sparks from a fire
			for i in 3:
				var t := fposmod(clock * 0.3 + n.id * 0.31 + i * 0.333, 1.0)
				draw_circle(n.pos + Vector2(CARD.x * 0.62 + sin(t * 4.0 + n.id) * 9.0 + t * 14.0, 2 - t * 62.0), 5.0 + t * 9.0, Color("#5b5349", 0.26 * (1.0 - t)))
			if n.kind in SMOKY:
				continue
			col = Color("#c65a1c")
		for i in 3:
			var t := fposmod(clock * (0.22 + 0.04 * i) + n.id * 0.37 + i * 0.29, 1.0)
			var x := fposmod(n.id * 0.61 + i * 0.27 + floorf(clock * (0.22 + 0.04 * i) + n.id * 0.37 + i * 0.29) * 0.43, 1.0)
			var at: Vector2 = n.pos + Vector2(8 + x * (CARD.x - 16) + sin(t * 6.0 + i) * 7.0, 4 - t * 58.0)
			var s := 6.0 - t * 3.0
			draw_rect(Rect2(at - Vector2(s, s) * 0.5, Vector2(s, s)), Color(col, 0.4 * (1.0 - t)))


func _node(n: Dictionary) -> void:
	var aim: bool = mode == "wire" and moved and held != n
	var takes: bool = aim and lab.cant_link(held, n) == ""
	var r: float = lab.run.get(n.id, 0.0)
	var flag: Array = lab.flags.get(n.id, [])
	card(n.pos, n.kind, foot_line(n), TEXT if r > 0.0 or Lab.is_store(n.kind) else DIM, aim and not takes, foot_fill(n), flag, n)
	if glow.has(n.id):
		box(Rect2(n.pos, CARD).grow(10.0 * (1.0 - glow[n.id])), Color.TRANSPARENT, WAX, 4, 14)
	if takes or chosen == n.id:
		ring(Rect2(n.pos, CARD))


## Things that float over the board: the steps, the remove button, the view button.
func _over() -> void:
	if picked != null and lab.links.any(func(l): return l.id == picked):
		var c := (screen(picked_at) - Vector2(0, 60)).clamp(Vector2(90, top() + 40), Vector2(vs.x - 90, low() - 40))
		var r := Rect2(c - Vector2(85, 30), Vector2(170, 60))
		slip(r, WAX)
		text(Vector2(r.position.x, c.y + 8), "Remove link", 22, PAPER, 1, r.size.x, true)
		button(r, "cut")
	if mode == "new":
		draw_set_transform(finger - Vector2(0, CARD.y * 0.25), -0.06, Vector2(1.06, 1.06))
		card(-CARD * 0.5, held_kind, fmt(lab.cost(held_kind)), GOLD, false, -1.0, [], {}, true)
		draw_set_transform(Vector2.ZERO)
	if mode in ["", "button"]:
		var f := Rect2(vs.x - 76, low() - 76, 60, 60)
		slip(f)
		for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var q: Vector2 = f.get_center() + s * 14
			draw_polyline(PackedVector2Array([q - Vector2(s.x * 10, 0), q, q - Vector2(0, s.y * 10)]), INK, 3.0)
		button(f, "fit")
		if not past.is_empty():
			var u := Rect2(vs.x - 146, low() - 76, 60, 60)
			slip(u)
			var c := u.get_center() + Vector2(2, 3)
			draw_arc(c, 13, -PI * 0.85, PI * 0.6, 20, INK, 3.5, true)
			var tip := c + Vector2.from_angle(-PI * 0.85) * 13
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-9, -3), tip + Vector2(8, -4), tip + Vector2(-2, 10)]), INK)
			button(u, "undo")
		if clock >= ready_t or ready_t > clock + 1.0:
			ready_t = clock + 0.5
			can_up = lab.ready_up().size()
			can_study = lab.study == "" and Lab.STUDIES.keys().any(func(k): return not lab.studies.has(k) and lab.hall >= Lab.STUDIES[k][1] and lab.has_goods(lab.study_cost(k)))
			can_send = Lab.TOWNS.keys().any(func(k): return lab.can_send(k))
		if can_up > 1 and chosen == null and opt("all"):
			var a := Rect2(16, low() - 76, 190, 60)
			slip(a, GOLD)
			text(a.position + Vector2(8, 38), "Upgrade all %d" % can_up, 23, INK, 1, a.size.x - 16, true)
			button(a, "up_all")
	if lab.guide >= 0:
		_guide()


func _guide() -> void:
	slip(Rect2(16, top() + 12, vs.x - 32, 92))
	draw_rect(Rect2(28, top() + 28, 4, 56), WAX)
	var rows := fold(GUIDE[lab.guide], 25, vs.x - 80)
	for i in rows.size():
		text(Vector2(40, top() + 67 - (rows.size() - 1) * 16 + i * 32), rows[i], 25, INK)
	if mode in ["", "button"]:
		var s := Rect2(vs.x - 206, top() + 112, 190, 60)
		slip(s)
		text(Vector2(s.position.x, s.position.y + 38), "Skip tutorial", 23, INK, 1, s.size.x, true)
		button(s, "skip")
	if mode != "":
		return
	var a := Vector2.INF
	var b := Vector2.INF
	match lab.guide:
		0, 1:
			var x = first(["deep_mine", "smelter"][lab.guide])
			var y = first(["smelter", "market"][lab.guide])
			if x and y:
				a = screen(out_port(x) - Vector2(0, FOOT * 0.5))
				b = screen(y.pos + CARD * 0.5)
				draw_rect(Rect2(screen(x.pos + Vector2(0, CARD.y - FOOT)), Vector2(CARD.x, FOOT) * zoom).grow(4 + 2 * sin(clock * 5.0)), WAX, false, 4.0)
		2, 3:
			var kind: String = "woods" if lab.guide == 2 else "carpenter"
			var from = first("woods") if first("woods") != null else first("forest")
			if first(kind) != null and from != null:
				a = screen(out_port(from) - Vector2(0, FOOT * 0.5))
				b = screen(first(kind).pos + CARD * 0.5)
			elif lab.credits >= lab.cost(kind) and chosen == null and tray_skill == "crafting":
				a = Vector2(16 + tray_kinds().find(kind) * (CARD.x + 12) - tray_x + CARD.x * 0.5, low() + TRAY_CARDS + 40)
				b = Vector2(a.x, low() - 160)
		4, 6:
			var goal := "store" if lab.guide == 4 else "hall"
			for k in ["carpenter", "smelter"]:
				if first(k) and first(goal) and not wired(k, goal):
					a = screen(out_port(first(k)) - Vector2(0, FOOT * 0.5))
					b = screen(first(goal).pos + CARD * 0.5)
		5:
			if chosen == null:
				for n in lab.nodes:
					if lab.can_grow(n) and lab.building(n) == null and lab.has_goods(lab.up_cost(n)):
						draw_rect(Rect2(screen(n.pos), CARD * zoom).grow(6 + 4 * sin(clock * 5.0)), WAX, false, 4.0)
	if a != Vector2.INF:
		var t := fposmod(clock * 0.6, 1.0)
		var d := (b - a).normalized()
		draw_dashed_line(a, b, Color(WAX, 0.6), 3.0, 10.0)
		var at := a.lerp(b, smoothstep(0.0, 0.8, t))
		draw_colored_polygon(PackedVector2Array([at + d * 20, at - d * 14 + d.orthogonal() * 17, at - d * 14 - d.orthogonal() * 17]), Color(WAX, 1.0 - smoothstep(0.85, 1.0, t)))


func _bar() -> void:
	draw_rect(Rect2(0, 0, vs.x, top()), SHEET)
	draw_rect(Rect2(0, top() - 3, vs.x, 3), LINE)
	text(Vector2(24, inset_top + 62), fmt(floorf(lab.credits)), 46, TEXT, 0, -1, true)
	var next := lab.next_built()
	text(Vector2(24, inset_top + (44 if next > 0.0 else 58)), "+%s/s" % fmt(lab.rate), 28, GOLD, 2, vs.x - 48)
	if next > 0.0:
		text(Vector2(24, inset_top + 74), "next upgrade done in %s" % span(next), 19, DIM, 2, vs.x - 48)
	if testing:
		text(Vector2(0, inset_top + 24), "Trying things out%s" % (", 60x speed" if fast > 1 else ""), 18, BAD, 1, vs.x)


func _nav() -> void:
	draw_rect(Rect2(0, nav_y(), vs.x, vs.y - nav_y()), SHEET)
	draw_rect(Rect2(0, nav_y(), vs.x, 2), LINE)
	var tabs := TABS.duplicate()
	if lab.hall >= MAP_FROM:
		tabs.insert(2, ["kingdom", "Map", "map"])
	var w := (vs.x - 16) / tabs.size()
	for i in tabs.size():
		var r := Rect2(8 + i * w + 5, nav_y() + 11, w - 10, NAV_H - 22)
		var on: bool = page == tabs[i][0] or (page in ["relics", "library", "settings"] and tabs[i][0] == "menu")
		if on:
			slip(r)
		else:
			box(r, FACE)
		var wide := 44.0 + bold.get_string_size(tabs[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 29).x
		var x := r.get_center().x - wide * 0.5
		icon(tabs[i][2], Vector2(x, r.get_center().y - 17), 34, INK if on else DIM)
		text(Vector2(x + 44, r.get_center().y + 10), tabs[i][1], 29, INK if on else DIM, 0, -1, true)
		button(Rect2(8 + i * w, nav_y(), w, NAV_H), "tab", tabs[i][0])
		if (tabs[i][0] == "menu" and can_study) or (tabs[i][0] == "kingdom" and can_send):
			draw_circle(r.position + Vector2(r.size.x - 10, 9), 9.0 + sin(clock * 4.0), WAX)


## "Turns 1 iron ore and 1 charcoal into 1 iron bars."
static func recipe(kind: String) -> String:
	var c: Dictionary = CARDS[kind]
	if c.has("pay"):
		return "Sells any goods, the most valuable first%s." % ("" if c.pay == 1.0 else ", for %s times the normal price" % c.pay)
	if kind == "store":
		return "Stores goods to build and upgrade with, and sends them to cards you link it to. All Storehouses share."
	if kind == "hall":
		return "Grows while it gets these goods. Each level opens cards, and makes every card 8% faster."
	if Lab.BAGS.has(c.out):
		var parts: Dictionary = Lab.BAGS[c.out].parts
		var cost_ := " and ".join(c["in"].keys().map(func(g): return "%d %s" % [c["in"][g], ITEMS[g][0]])) if not c.has("coin") else "%s coins" % fmt(c.coin)
		return "Brings %s%s. Link it to cards that use any of it." % [", ".join(parts.keys().map(func(g): return "%d%% %s" % [roundi(parts[g] * 100), ITEMS[g][0]])), "" if cost_ == "" else ", for %s each" % cost_]
	if c["in"].is_empty():
		return "Makes %s." % ITEMS[c.out][0]
	var rest := ""
	for g in Lab.Data.LEFT.get(kind, {}):
		rest = " Also leaves %s in storage." % ITEMS[g][0]
	return "Turns %s into 1 %s.%s" % [" and ".join(c["in"].keys().map(func(g): return "%d %s" % [c["in"][g], ITEMS[g][0].trim_suffix("s") if c["in"][g] == 1 else ITEMS[g][0]])), ITEMS[c.out][0].trim_suffix("s"), rest]


func _tray() -> void:
	var y := low()
	draw_rect(Rect2(0, y, vs.x, TRAY_H), SHEET)
	var w := vs.x / Lab.SKILLS.size()
	for i in Lab.SKILLS.size():
		var k: String = Lab.SKILLS.keys()[i]
		var on := k == tray_skill
		var r := Rect2(i * w + 3, y + 5, w - 6, 60)
		var col := Color(Lab.SKILLS[k].col)
		if on:
			slip(r, PAPER, 8)
		else:
			box(r, FACE, Color.TRANSPARENT, 0, 8)
		draw_rect(Rect2(r.position + Vector2(9, 9), Vector2(r.size.x - 18, 5)), Color(col.darkened(0.25) if on else col, 1.0 if on else 0.6))
		text(r.position + Vector2(4, 43), Lab.SKILLS[k].name, 21, INK if on else DIM, 1, r.size.x - 8, on)
		if fresh.keys().any(func(f): return CARDS[f].skill == k):
			draw_circle(r.position + Vector2(r.size.x - 9, 7), 9.0 + sin(clock * 4.0), WAX)
		button(Rect2(i * w, y, w, 68), "skill", k)
	var tip := "Drag a card up to build it. Tap one to see what it does."
	if tray_tip != "":
		tip = "%s: %s" % [CARDS[tray_tip].name, "Smelts whatever ore you link to it, one kind at a time." if tray_tip == Lab.FORGE else recipe(tray_tip)]
	text(Vector2(18, y + 94), tip, 21, TEXT if tray_tip != "" else DIM, 0, vs.x - 36)
	if tray_tip == "":
		text(Vector2(18, y + 124), "New ones open as the Town Hall grows.", 21, DIM, 0, vs.x - 36)
	elif not lab.open(tray_tip):
		text(Vector2(18, y + 124), "Opens at Town Hall level %d." % CARDS[tray_tip].hall, 21, GOLD, 0, vs.x - 36)
	else:
		var c: float = lab.cost(tray_tip)
		var need: Dictionary = lab.goods_for(tray_tip)
		text(Vector2(18, y + 124), "%s coins" % fmt(c), 21, TEXT if lab.credits >= c else BAD, 0, 180)
		bill(Vector2(200, y + 124), vs.x - 220, need, 21)
	var ks := tray_kinds()
	for i in ks.size():
		var at := Vector2(16 + i * (CARD.x + 12) - tray_x, y + TRAY_CARDS)
		if at.x < -CARD.x or at.x > vs.x:
			continue
		if lab.open(ks[i]):
			card(at, ks[i], fmt(lab.cost(ks[i])), GOLD if lab.credits >= lab.cost(ks[i]) and lab.has_goods(lab.goods_for(ks[i])) else DIM, mode == "new" and held_kind == ks[i])
		else:
			card(at, ks[i], "hall %d" % CARDS[ks[i]].hall, TEXT, true)
		if tray_tip == ks[i]:
			ring(Rect2(at, CARD))
		if fresh.has(ks[i]):   # just opened
			var tag := Rect2(at + Vector2(CARD.x - 50, -12), Vector2(56, 27))
			swell(tag.get_center(), 1.0 + 0.06 * sin(clock * 4.0), 0.1)
			box(tag, WAX, Color.TRANSPARENT, 0, 6)
			text(tag.position + Vector2(3, 20), "new", 18, PAPER, 1, tag.size.x - 6, true)
			swell(Vector2.ZERO, 1.0)
	var s := sell_box()
	draw_rect(Rect2(s.position.x, y + TRAY_CARDS - 8, s.size.x, TRAY_H - TRAY_CARDS + 8), SHEET)
	var slot := Rect2(s.position.x + 8, y + TRAY_CARDS, s.size.x - 24, CARD.y)
	var ready: bool = mode == "card" and moved and not Lab.is_hall(held.kind)
	var over: bool = ready and s.has_point(finger)
	box(slot, GOLD if over else Color.TRANSPARENT, GOLD if ready else LINE, 3)
	text(slot.position + Vector2(4, 74), "Sell", 24, BG if over else TEXT if ready else DIM, 1, slot.size.x - 8, true)
	text(slot.position + Vector2(4, 104), "+" + fmt(lab.worth(held)) if ready else "drop here", 18, BG if over else GOLD if ready else DIM, 1, slot.size.x - 8)
	if mode == "card" and moved and finger.y >= y and not over:   # the card in hand stays in sight over the tray
		card(finger - CARD * 0.5, held.kind, "", GOLD)


func _panel() -> void:
	var n: Dictionary = lab.node_by_id(chosen)
	var y := low()
	draw_rect(Rect2(0, y, vs.x, PANEL_H), SHEET)
	draw_rect(Rect2(0, y, vs.x, 5), Color(Lab.SKILLS[CARDS[n.kind].skill].col))
	card(Vector2(24, y + 24), n.kind, foot_line(n), TEXT, false, foot_fill(n), lab.flags.get(n.id, []), n)
	text(Vector2(168, y + 62), CARDS[n.kind].name, 32, TEXT, 0, vs.x - 270, true)
	var lines := []
	var what := "Smelts whatever ore you link to it, one kind at a time." if Lab.is_forge(n.kind) and lab.ore_of(n) == "" else recipe(n.kind)
	if CARDS[n.kind].out != "" and not Lab.is_mixed(n.kind):
		what += " Sells for %s each." % fmt(ITEMS[CARDS[n.kind].out][1])
	var less := Lab.thrift(lab._low(n))
	if less > 0 and not CARDS[n.kind]["in"].is_empty():
		what += " At this size it takes %d%% less." % (less * 10)
	for t in fold(what, 21, vs.x - 192):
		lines.append([t, TEXT])
	if not (Lab.is_forge(n.kind) and lab.ore_of(n) == ""):
		var left: Dictionary = lab.hall_left() if Lab.is_hall(n.kind) and lab.hall_waits() else {}
		for g in lab.takes(n):
			var good: String = ITEMS[g][0].left(1).to_upper() + ITEMS[g][0].substr(1)
			var got: String = fmt(roundf(lab.gets(n, g) * 60))
			var need: String = fmt(roundf(lab.needs(n, g) * 60))
			if not lab.has_input(n, g):
				lines.append(["%s: not linked, needs %s/min" % [good, need], BAD])
			elif left.has(g):
				var have: float = lab.hall_has(g)
				lines.append(["%s: %s of %s stored" % [good, fmt(floorf(have)), fmt(ceilf(left[g]))], DIM if have >= left[g] - 0.01 else BAD])
			elif lab.busy(n) >= Lab.FLAT_OUT:
				lines.append(["%s: gets the %s/min it needs" % [good, need], DIM])
			elif g in lab.shorts.get(n.id, []):
				lines.append(["%s: needs %s/min, gets %s/min" % [good, need, got], BAD])
			else:
				lines.append(["%s: uses %s/min, and more is ready" % [good, got], DIM])
	for t in fold(lab.state(n), 21, vs.x - 192):
		lines.append([t, DIM if not lab.flags.has(n.id) else BAD if lab.flags[n.id][0] == "in" else FULL])
	for i in lines.size():
		text(Vector2(168, y + 98 + i * 27), lines[i][0], 21, lines[i][1], 0, vs.x - 192)
	var x := Rect2(vs.x - 84, y + 18, 66, 66)
	for s in [Vector2(12, 12), Vector2(12, -12)]:
		draw_line(x.get_center() - s, x.get_center() + s, DIM, 4.0)
	button(x, "close")
	if Lab.is_store(n.kind):
		_store_foot(y, n)
	if Lab.is_hall(n.kind):
		_hall_foot(Rect2(24, y + 308, vs.x - 48, 102), n)
		return
	var up := Rect2(24, y + 308, vs.x - 254, 102)
	var busy = lab.building(n)
	if busy != null:
		slip(up)
		text(up.position + Vector2(10, 44), "Building size %d" % busy.get("to", busy.tier + 1), 28, INK, 1, up.size.x - 20, true)
		text(up.position + Vector2(10, 78), "done in %s. %s" % [span(busy.left), "The next is queued" if lab.queued(n) else "Tap to queue the next"], 22, WAX, 1, up.size.x - 20)
		button(up, "up")
	elif lab.can_grow(n):
		var who: Array = lab.up_who(n)
		var all: int = lab.row(n).size()
		var to: int = lab.up_size(n)
		var top: int = lab.limit(n)
		var need: Dictionary = lab.up_cost(n)
		var can: bool = lab.has_goods(need)
		var waits: bool = lab.queued(n)
		var late: bool = need.values().any(func(v): return v > lab.holds())
		slip(up, GOLD if can else PAPER if waits else PAPER.lerp(SHEET, 0.18))
		text(up.position + Vector2(10, 34), ("Bring %s up to size %d" % ["the small one" if who.size() == 1 else "%d small ones" % who.size(), to] if who.size() < all else ("Upgrade to size %d" % to if all == 1 else "Upgrade all %d to size %d" % [all, to]) + (" of %d" % top if top < Lab.MAX_SIZE else "")), 26, INK if can else SOFT, 1, up.size.x - 20, true)
		bill(up.position + Vector2(14, 63), up.size.x - 20, need, 20, true)
		var gain := "Room grows to %s" % fmt(lab.holds() + who.size() * (Lab.holds_at(to) - Lab.holds_at(who[0].tier))) if Lab.is_store(n.kind) else "Catches up with the row" if who.size() < all else "%s 50%% more%s" % ["Sells" if Lab.is_shop(n.kind) else "Makes", ", takes 10% less" if Lab.thrift(to) > Lab.thrift(who[0].tier) and not CARDS[n.kind]["in"].is_empty() else ""]
		text(up.position + Vector2(10, 90), "%s. Takes %s" % [gain, span(lab.time_to_build(to - 1))] if can else ("Queued. %s" if waits else "%s. Tap to queue it") % until(need) if not late else until(need), 20, INK if can else WAX if waits else SOFT, 1, up.size.x - 20)
		button(up, "up")
	else:
		slip(up)
		if lab.row(n).size() >= Lab.FULL_ROW:
			text(up.position + Vector2(10, 60), "As big as it gets", 26, SOFT, 1, up.size.x - 20)
		else:
			text(up.position + Vector2(10, 34), "Size %d is the limit for now" % lab.limit(n), 26, INK, 1, up.size.x - 20, true)
			text(up.position + Vector2(10, 63), "Strap another %s to it" % CARDS[n.kind].name, 20, HONEY, 1, up.size.x - 20)
			text(up.position + Vector2(10, 90), "or grow the Town Hall", 20, SOFT, 1, up.size.x - 20)
	_sell_button(y, n)


## What a Storehouse sends to cards, and how much it leaves when it sells to a shop.
func _store_foot(y: float, n: Dictionary) -> void:
	var w := (vs.x - 60) * 0.5
	var any: bool = n.good == "all"
	var r := Rect2(24, y + 226, w, 70)
	slip(r)
	text(r.position + Vector2(14, 27), "Sends out", 18, SOFT)
	text(r.position + Vector2(0, 27), "Change", 18, HONEY, 2, w - 14, true)
	if not any:
		icon(source[n.good], r.position + Vector2(12, 34), 28, dye(n.good))
	text(r.position + Vector2(14 if any else 48, 56), "what cards need" if any else ITEMS[n.good][0], 23, INK, 0, w - 62, true)
	button(r, "pick")
	var s := Rect2(36 + w, y + 226, w, 70)
	slip(s)
	text(s.position + Vector2(14, 27), "Sells to shops", 18, SOFT)
	text(s.position + Vector2(0, 27), "Change", 18, HONEY, 2, w - 14, true)
	text(s.position + Vector2(14, 56), "all it has" if n.keep == 0.0 else "down to half full" if n.keep < 1.0 else "only when full", 23, INK, 0, w - 28, true)
	button(s, "keep", {1.0: 0.5, 0.5: 0.0}.get(n.keep, 1.0))


func _sell_button(y: float, n: Dictionary) -> void:
	var sl := Rect2(vs.x - 214, y + 308, 190, 102)
	slip(sl, WAX if sure else PAPER)
	text(sl.position + Vector2(8, 44), "Sure?" if sure else "Sell", 28, PAPER if sure else INK, 1, sl.size.x - 16, true)
	text(sl.position + Vector2(8, 78), "+" + fmt(lab.worth(n)), 21, PAPER if sure else SOFT, 1, sl.size.x - 16)
	button(sl, "sell")


## Where other cards have a button, the Town Hall shows how far it is.
func _hall_foot(r: Rect2, n: Dictionary) -> void:
	slip(r)
	if lab.hall_takes().is_empty():
		text(r.position + Vector2(10, 60), "The finest Town Hall there is", 26, HONEY, 1, r.size.x - 20, true)
		return
	draw_rect(Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, 10)), Color(INK, 0.2))
	draw_rect(Rect2(r.position + Vector2(14, 14), Vector2((r.size.x - 28) * foot_fill(n), 10)), WAX)
	var speed: float = lab.run.get(n.id, 0.0)
	text(r.position + Vector2(14, 56), "Level %d in %s" % [lab.hall + 1, span((lab.hall_time() - lab.hall_work) / speed)] if speed > 0.001 else "Level %d, once your storage is ready" % (lab.hall + 1) if lab.hall_waits() else "Level %d, once it gets its goods" % (lab.hall + 1), 26, INK, 0, r.size.x - 28, true)
	text(r.position + Vector2(14, 86), " ".join(hall_news(lab.hall + 1)) if lab.hall < Lab.HALL.size() else "The last level", 20, SOFT, 0, r.size.x - 28)


# ---------------- pages ----------------

func _goods() -> void:
	var y := top() + 50
	var asks: bool = picking != null and lab.node_by_id(picking) != null
	text(Vector2(24, y), "What should this send out?" if asks else "Your storage", 30, INK, 0, -1, true)
	text(Vector2(24, y + 36), "Tap one." if asks else "Room for %s of each. Upgrade a Storehouse, or build another, for more." % fmt(lab.holds()), 22, INK, 0, vs.x - 48)
	y += 62
	var ks := ITEMS.keys().filter(func(g): return lab.stock.get(g, 0.0) >= 1.0 or lab.into.get(g, 0.0) > 0.0 or lab.off.get(g, 0.0) > 0.0 or (asks and not Lab.BAGS.has(g) and lab.known(g) and lab.nodes.any(func(n): return CARDS[n.kind].out == g or Lab.bag_parts(n).has(g))))
	if asks:
		ks.push_front("all")
	if ks.is_empty():
		text(Vector2(24, y + 40), "Nothing yet. Link cards to a Storehouse.", 24, INK, 0, vs.x - 48)
		return
	var h := minf(88.0, (nav_y() - y - 10) / ceilf(ks.size() / 2.0))
	var w := (vs.x - 50) * 0.5
	var most: float = maxf(1.0, lab.holds())
	for i in ks.size():
		var g: String = ks[i]
		var at := Vector2(20 + (i % 2) * (w + 10), y + floori(i / 2.0) * h)
		var r := Rect2(at, Vector2(w, h - 6))
		if asks:
			button(r, "good", g)
		if g == "all":
			slip(r)
			text(at + Vector2(16, h * 0.4), "What cards need", 20, INK, 0, w - 32, true)
			text(at + Vector2(16, h * 0.76), "any goods, to any card", 18, SOFT, 0, w - 32)
			continue
		var have: float = lab.stock.get(g, 0.0)
		var gain: float = (lab.into.get(g, 0.0) - lab.off.get(g, 0.0)) * 60.0
		var col := dye(g)
		slip(r, PAPER, 7)
		draw_rect(Rect2(at + Vector2(8, h - 17), Vector2(w - 16, 4)), Color(INK, 0.15))
		draw_rect(Rect2(at + Vector2(8, h - 17), Vector2((w - 16) * clampf(have / most, 0.0, 1.0), 4)), col)
		var big := minf(40.0, h - 22)
		icon(source[g], at + Vector2(10, (h - 16 - big) * 0.5), big, col)
		var left := at.x + big + 22
		var wide := w - big - 32
		if h >= 56:
			text(Vector2(left, at.y + h * 0.4), ITEMS[g][0], 20, INK, 0, wide * 0.6)
			text(Vector2(left, at.y + h * 0.4), fmt(floorf(have)), 22, INK, 2, wide, true)
			text(Vector2(left, at.y + h * 0.7), "full" if lab.is_full(g) and gain >= 0.0 else "%s%s/min" % ["+" if gain >= 0.0 else "-", fmt(absf(gain))], 18, SEA if lab.is_full(g) else WAX if gain < 0.0 else SOFT, 2, wide)
		else:
			text(Vector2(left, at.y + h * 0.5), ITEMS[g][0], 17, INK, 0, wide * 0.5)
			text(Vector2(left, at.y + h * 0.5), "%s  %s" % [fmt(floorf(have)), "full" if lab.is_full(g) and gain >= 0.0 else ("+" if gain >= 0.0 else "-") + fmt(absf(gain))], 17, SEA if lab.is_full(g) else INK, 2, wide)


func _relics() -> void:
	var y := top() + 50
	text(Vector2(24, y), "Found %d of %d" % [lab.relics.size(), Lab.RELICS.size()], 30, INK, 0, -1, true)
	text(Vector2(24, y + 36), "Working cards turn one up now and then. They help by themselves.", 22, INK, 0, vs.x - 48)
	y += 62
	var h := minf(84.0, (nav_y() - y - 10) / ceilf(Lab.RELICS.size() / 2.0))
	var w := (vs.x - 50) * 0.5
	var ks := Lab.RELICS.keys()
	ks.sort_custom(func(a, b): return Lab.RELICS[a][1] < Lab.RELICS[b][1])
	for i in ks.size():
		var r: Array = Lab.RELICS[ks[i]]
		var at := Vector2(20 + (i % 2) * (w + 10), y + floori(i / 2.0) * h)
		var has: bool = lab.relics.has(ks[i])
		if has:
			slip(Rect2(at, Vector2(w, h - 8)), PAPER, 7)
		else:
			box(Rect2(at, Vector2(w, h - 8)), Color(INK, 0.16), Color.TRANSPARENT, 0, 7)
		draw_rect(Rect2(at + Vector2(8, 9), Vector2(4, h - 28)), Color(Color(Data.TIER_COL[r[1]]).darkened(0.25 if has else 0.0), 1.0 if has else 0.35))
		text(at + Vector2(18, h * 0.4), r[0] if has else Data.TIER_NAME[r[1]], 21, INK if has else Color(INK, 0.6), 0, w - 28)
		text(at + Vector2(18, h * 0.74), Lab.relic_text(ks[i]) if has else "Not found yet", 18, SOFT if has else Color(INK, 0.45), 0, w - 28)


## Studies take goods and time, one after another, and help for good.
func _library() -> void:
	var y := top() + 50
	text(Vector2(24, y), "Library", 30, INK, 0, -1, true)
	text(Vector2(24, y + 36), "Tap a study to begin it. One at a time, with goods from storage.", 22, INK, 0, vs.x - 48)
	y += 58
	var ks := Lab.STUDIES.keys()
	var h := minf(92.0, (nav_y() - y - 8) / ks.size())
	for k in ks:
		var s: Array = Lab.STUDIES[k]
		var r := Rect2(20, y, vs.x - 40, h - 6)
		y += h
		var done: bool = lab.studies.has(k)
		var shut: bool = lab.hall < s[1]
		if shut:
			box(r, Color(INK, 0.16), Color.TRANSPARENT, 0, 7)
		else:
			slip(r, PAPER if not done else PAPER.lerp(LAND, 0.6), 7)
		var a := 0.6 if shut else 1.0
		text(r.position + Vector2(16, h * 0.4), s[0], 22, Color(INK, a), 0, 300, true)
		text(r.position + Vector2(16, h * 0.74), Lab.fx_text(s[2], s[3]), 17, Color(SOFT if not shut else INK, a), 0, 300)
		if shut or done:
			text(r.position + Vector2(300, h * 0.56), "Done" if done else "Town Hall %d" % s[1], 20, HONEY if done else Color(INK, a), 2, r.size.x - 316, done)
		elif lab.study == k:
			var part: float = 1.0 - lab.study_left / lab.study_time(k)
			text(r.position + Vector2(320, h * 0.42), "%s left" % span(lab.study_left), 20, WAX, 2, r.size.x - 336, true)
			draw_rect(Rect2(r.position + Vector2(340, h * 0.6), Vector2(r.size.x - 356, 6)), Color(INK, 0.15))
			draw_rect(Rect2(r.position + Vector2(340, h * 0.6), Vector2((r.size.x - 356) * part, 6)), WAX)
		else:
			bill(r.position + Vector2(320, h * 0.42), r.size.x - 330, lab.study_cost(k), 17, true)
			text(r.position + Vector2(320, h * 0.76), "takes %s" % span(lab.study_time(k)), 17, SOFT, 0, r.size.x - 336)
			button(r, "study", k)


## The kingdom: towns that want goods now and then. There is no hurry, and what they give stays.
func _kingdom() -> void:
	var y := top() + 50
	text(Vector2(24, y), "The kingdom", 30, INK, 0, -1, true)
	text(Vector2(24, y + 36), "Send towns goods and they help you for good. There is no hurry.", 22, INK, 0, vs.x - 48)
	y += 56
	var foot := 214.0
	var r := Rect2(20, y, vs.x - 40, nav_y() - y - foot - 22)
	slip(r, PAPER.lerp(LAND, 0.35), 10)
	box(r.grow(-9), Color.TRANSPARENT, Color(HONEY, 0.5), 2, 6)
	var spot := func(p: Vector2) -> Vector2: return r.position + Vector2(20, 40) + p * (r.size - Vector2(40, 100))
	var home: Vector2 = spot.call(Vector2(0.5, 0.92))
	for i in 70:   # woods, hills and water, always in the same places
		var p := Vector2(Ground._roll(i, 3, 11), Ground._roll(i, 5, 12))
		if Lab.TOWNS.values().any(func(t): return (t[4] - p).length() < 0.09) or (p - Vector2(0.5, 0.92)).length() < 0.12:
			continue
		var pic: String = ["ripple", "ripple", "lily"][i % 3] if p.x + p.y * 0.3 > 1.05 else ["pine", "tree", "pine", "bush"][i % 4] if p.x < 0.45 else ["rock", "rock", "tuft", "pebbles"][i % 4]
		draw_texture_rect(ground.picture(pic), Rect2(spot.call(p) - Vector2(15, 26), Vector2(30, 30)), false, Color(INK, 0.22))
	for k in Lab.TOWNS:
		if lab.hall >= Lab.TOWNS[k][1]:
			var to: Vector2 = spot.call(Lab.TOWNS[k][4])
			var mid := (home + to) * 0.5 + Vector2((to.y - home.y) * 0.12, 0)
			var n := int(home.distance_to(to) / 14.0)
			for i in n:
				var t := float(i) / n
				draw_circle(home.lerp(mid, t).lerp(mid.lerp(to, t), t), 2.5, Color(INK, 0.45))
			if lab.towns.get(k, 0) > 0:   # a cart on its way there and back
				var t := pingpong(clock * 0.05 + Lab.TOWNS[k][4].x, 1.0)
				icon("wagon", home.lerp(mid, t).lerp(mid.lerp(to, t), t) - Vector2(14, 20), 28, INK)
	icon("guildhall", home - Vector2(32, 36), 64, dye("wheat").darkened(0.2))
	text(home + Vector2(-100, 46), "Your town", 18, INK, 1, 200, true)
	for k in Lab.TOWNS:
		var t: Array = Lab.TOWNS[k]
		var at: Vector2 = spot.call(t[4])
		if lab.hall < t[1]:   # not found yet
			for i in 5:
				var c := at + Vector2.from_angle(i * 1.26 + clock * 0.03) * 34.0
				draw_texture_rect(ground.glow_tex, Rect2(c - Vector2(70, 46), Vector2(140, 92)), false, Color("#efe4c8", 0.75))
			text(at + Vector2(-90, 6), "Town Hall %d" % t[1], 17, Color(INK, 0.6), 1, 180)
			continue
		var lv: int = lab.towns.get(k, 0)
		if town == k:
			draw_circle(at, 46, Color(GOLD, 0.45))
		icon(t[5], at - Vector2(28, 32), 56, Color(Lab.SKILLS[t[2].get_slice(":", 1)].col).darkened(0.45) if ":" in t[2] else HONEY)
		text(at + Vector2(-100, 44), t[0], 18, INK, 1, 200, true)
		for i in Lab.Data.TOWN_MAX:
			draw_circle(at + Vector2((i - 1.5) * 15.0, 56), 5.0, WAX if i < lv else Color(INK, 0.25))
		if lab.can_send(k):
			draw_circle(at + Vector2(30, -28), 9.0 + sin(clock * 4.0), WAX)
		button(Rect2(at - Vector2(60, 50), Vector2(120, 120)), "town", k)
	var b := Rect2(20, r.end.y + 12, vs.x - 40, foot)
	slip(b)
	if town == "" or lab.hall < Lab.TOWNS[town][1]:
		text(b.position + Vector2(20, 112), "Tap a town to see what it wants.", 24, SOFT, 1, b.size.x - 40)
		return
	var t: Array = Lab.TOWNS[town]
	var lv: int = lab.towns.get(town, 0)
	text(b.position + Vector2(20, 42), t[0], 28, INK, 0, 400, true)
	text(b.position + Vector2(20, 72), Lab.fx_text(t[2], t[3] * lv) + " so far" if lv > 0 else "Each time: " + Lab.fx_text(t[2], t[3]), 20, SOFT, 0, b.size.x - 40)
	text(b.position + Vector2(20, 42), "%d of %d" % [lv, Lab.Data.TOWN_MAX], 22, SOFT, 2, b.size.x - 40)
	if lv >= Lab.Data.TOWN_MAX:
		text(b.position + Vector2(20, 140), "It has all it could wish for.", 24, HONEY, 1, b.size.x - 40)
		return
	if lab.hall < lab.town_hall(town):
		text(b.position + Vector2(20, 140), "Its next wish comes at Town Hall level %d." % lab.town_hall(town), 24, SOFT, 1, b.size.x - 40)
		return
	var need: Dictionary = lab.town_asks(town)
	var can: bool = lab.can_send(town)
	bill(b.position + Vector2(20, 108), b.size.x - 30, need, 20, true)
	var s := Rect2(b.position + Vector2(16, 126), Vector2(b.size.x - 32, 70))
	slip(s, GOLD if can else PAPER.lerp(SHEET, 0.18))
	text(s.position + Vector2(10, 45), "Send them" if can else until(need), 25, INK if can else SOFT, 1, s.size.x - 20, true)
	button(s, "send", town)


func _menu() -> void:
	var y := top() + 30
	var rows := [["Tidy up", "Lays your cards out in neat rows", "tidy"], ["Move several cards", "Draw a box around them. Holding the board works too", "lasso"]]
	if testing:
		rows = [["Back to my own board", "Nothing here is kept", "mine"], ["Tidy up", "Lays the cards out in neat rows", "tidy"],
			["60x speed: %s" % ("on" if fast > 1 else "off"), "Only while trying things out", "fast"]]
	elif OS.has_feature("trial"):
		rows += [["See a bigger board", "A few days in. Yours is kept safe", "big"], ["Try 60x speed", "On a copy of your board", "fast"]]
	if lab.hall >= 4:
		var open_: int = Lab.STUDIES.keys().filter(func(k): return not lab.studies.has(k) and lab.hall >= Lab.STUDIES[k][1]).size()
		rows.append(["Library", "Studying %s, %s left" % [Lab.STUDIES[lab.study][0], span(lab.study_left)] if lab.study != "" else "%d to study" % open_ if open_ > 0 else "All read for now", "library"])
	rows.append(["Relics", "Found %d of %d. They help by themselves" % [lab.relics.size(), Lab.RELICS.size()], "relics"])
	rows.append(["Settings", "Looks, battery, backups and starting over", "settings"])
	for r in rows:
		var b := Rect2(20, y, vs.x - 40, 112)
		slip(b)
		text(Vector2(48, y + 50), r[0], 29, INK, 0, vs.x - 96, true)
		text(Vector2(48, y + 84), r[1], 22, SOFT, 0, vs.x - 96)
		if r[2] == "library" and can_study:
			draw_circle(b.position + Vector2(b.size.x - 26, 30), 9.0 + sin(clock * 4.0), WAX)
		if r[2] in ["relics", "library", "settings"]:
			button(b, "tab", r[2])
		else:
			button(b, r[2])
		y += 128
	text(Vector2(0, nav_y() - 30), "Idle Lab %s" % ProjectSettings.get_setting("application/config/version", ""), 20, INK, 1, vs.x)


func _settings() -> void:
	var y := top() + 50
	text(Vector2(24, y), "Settings", 30, INK, 0, -1, true)
	y += 22
	var more := [] if testing else [["Copy backup", "The whole game as text", "copy"], ["Use a backup", "From text you copied", "restore"], ["Erase progress", "Start again from nothing", "erase"]]
	var h := minf(92.0, (nav_y() - y - 12.0) / (SETTINGS.size() + (2 if not testing else 0)))
	for s in SETTINGS:
		var r := Rect2(20, y, vs.x - 40, h - 8)
		var on = opt(s[0])
		slip(r)
		text(r.position + Vector2(24, h * 0.40), s[1], 25, INK, 0, r.size.x - 220, true)
		text(r.position + Vector2(24, h * 0.74), s[2] if s[0] != "rate" else RATES[on][1], 19, SOFT, 0, r.size.x - 200)
		if s[0] == "rate":
			text(r.position + Vector2(0, h * 0.55), RATES[on][0], 23, HONEY, 2, r.size.x - 24, true)
		else:   # a switch
			var k := Rect2(r.end.x - 100, r.get_center().y - 19, 76, 38)
			box(k, GOLD if on else Color(INK, 0.22), Color.TRANSPARENT, 0, 19)
			draw_circle(Vector2(k.end.x - 19 if on else k.position.x + 19, k.get_center().y), 15.0, PAPER if on else SOFT)
		button(r, "set", s[0])
		y += h
	for i in more.size():
		var half := (vs.x - 50) * 0.5
		var r := Rect2(20 + i * (half + 10), y, half, h - 8) if i < 2 else Rect2(20, y + h, vs.x - 40, h - 8)
		slip(r)
		text(r.position + Vector2(20, h * 0.40), more[i][0], 25, WAX if i == 2 else INK, 0, r.size.x - 40, true)
		text(r.position + Vector2(20, h * 0.74), more[i][1], 19, SOFT, 0, r.size.x - 40)
		button(r, more[i][2])


func _toast() -> void:
	if toast_t <= 0.0:
		return
	var rows := fold(toast, 25, vs.x - 100)
	var h := 30.0 + rows.size() * 34.0
	var y := (low() if page == "" else nav_y()) - h - 90.0
	var r := Rect2(24, y, vs.x - 48, h)
	swell(Vector2(r.get_center().x, r.end.y), pop(toast_age / 0.3) * clampf(toast_t / 0.12, 0.0, 1.0))
	slip(r)
	draw_rect(Rect2(36, y + 14, 4, h - 30), WAX if toast_col == BAD else HONEY if toast_col == GOLD else SOFT)
	for i in rows.size():
		text(Vector2(56, y + 40 + i * 34), rows[i], 25, WAX if toast_col == BAD else HONEY if toast_col == GOLD else INK)
	swell(Vector2.ZERO, 1.0)


func _notice() -> void:
	hits.clear()
	draw_rect(Rect2(0, 0, vs.x, vs.y), Color(0, 0, 0, 0.6 * clampf(notice_age / 0.2, 0.0, 1.0)))
	var grew: bool = notice[0].begins_with("Town Hall level")
	var rows := []      # words, or a Dictionary with cards
	var h := 226.0 + (34.0 if grew else 0.0) + (178.0 if asking == "gift" else 0.0)
	for i in range(1, notice.size()):
		if notice[i] is Dictionary:
			var many: int = notice[i].cards.size()
			var each := 0.95 if many < 5 else 0.8
			var tall := ceilf(many / (4.0 if many < 5 else 5.0)) * (CARD.y * each + 14.0) + 18.0
			rows.append({"cards": notice[i].cards, "size": each, "tall": tall})
			h += tall + 40.0
			continue
		var part := fold(notice[i], 26, vs.x - 160)
		rows.append_array(part + [""])
		h += part.size() * 34.0 + 14.0
	var r := Rect2(40, (vs.y - h) * 0.5, vs.x - 80, h)
	var s := pop(notice_age / 0.35)
	swell(r.get_center(), s)
	slip(r, PAPER, 14)
	box(r.grow_individual(-7, -7, -7, -11), Color.TRANSPARENT, Color(HONEY, 0.55), 2, 9)
	var y := r.position.y
	if grew:   # a wax seal on the top edge
		var c := Vector2(r.get_center().x, y + 6)
		draw_circle(c + Vector2(0, 4), 46, Color(0, 0, 0, 0.25))
		draw_circle(c, 46, WAX)
		draw_arc(c, 38, 0, TAU, 40, WAX.darkened(0.3), 3.0, true)
		icon("guildhall", c - Vector2(25, 26), 50, Color("#f3dcae"))
		y += 34
	text(Vector2(r.position.x + 40, y + 66), notice[0], 34, INK, 1 if grew else 0, r.size.x - 80, true)
	y += 118
	var nth := 0
	for t in rows:
		if t is Dictionary:
			box(Rect2(r.position.x + 22, y - 24, r.size.x - 44, t.tall), LAND)
			var line := 4 if t.cards.size() < 5 else 5
			var step: Vector2 = CARD * t.size + Vector2(12, 14)
			for i in t.cards.size():
				var here: int = mini(line, t.cards.size() - i / line * line)
				var c := Vector2(r.get_center().x + (i % line - (here - 1) * 0.5) * step.x, y - 8 + (i / line + 0.5) * step.y)
				var up := (notice_age - 0.3 - nth * 0.12) / 0.3   # one after another
				nth += 1
				if up <= 0.0:
					continue
				var big: float = pop(up) * t.size
				draw_set_transform(c * s + r.get_center() * (1.0 - s), (1.0 - clampf(up, 0.0, 1.0)) * 0.25, Vector2(big, big))
				card(-CARD * 0.5, t.cards[i], fmt(lab.cost(t.cards[i])), TEXT)
				if up < 1.4:
					ring(Rect2(-CARD * 0.5, CARD).grow(up * 5.0))
			swell(r.get_center(), s)
			y += t.tall + 40.0
			continue
		text(Vector2(80, y), t, 26, HONEY if t.begins_with("+") else INK, 0, r.size.x - 80)
		y += 34 if t != "" else 14
	var b := Rect2(r.position.x + 40, r.end.y - 102, r.size.x - 80, 66)
	if asking == "gift":
		var ks := [["coins", "Coins", "+%s" % fmt(lab.gift_coins())], ["goods", "Goods", "what your storage gets in %s" % span(lab.gift_time())], ["time", "Builders", "%s off every upgrade and study" % span(lab.gift_time())]]
		for i in 3:
			var g := Rect2(b.position - Vector2(0, (2 - i) * 84), Vector2(b.size.x, 74))
			slip(g, GOLD)
			text(g.position + Vector2(20, 46), ks[i][1], 26, INK, 0, -1, true)
			text(g.position + Vector2(20, 46), ks[i][2], 21, INK, 2, g.size.x - 40)
			button(g, "gift", ks[i][0])
		swell(Vector2.ZERO, 1.0)
		return
	if asking != "":
		b.size.x = (b.size.x - 20) * 0.5
		var yes := Rect2(b.end.x + 20, b.position.y, b.size.x, b.size.y)
		slip(yes, WAX)
		text(Vector2(yes.position.x, yes.position.y + 42), "Erase" if asking == "erase" else "Use it", 27, PAPER, 1, yes.size.x, true)
		button(yes, asking + "_yes")
	slip(b, GOLD)
	text(Vector2(b.position.x, b.position.y + 42), "OK" if asking == "" else "Keep playing", 27, INK, 1, b.size.x, true)
	swell(Vector2.ZERO, 1.0)
	button(b, "ok")
