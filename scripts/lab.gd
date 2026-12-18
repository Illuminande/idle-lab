extends RefCounted
## Pure lab logic: machines, wires and the goods flowing between them. No drawing here,
## so the balance sim and tests can run it without a screen.

const KINDS := {
	"vein": {"name": "Data Vein", "in": "", "out": "data", "cost": 15.0,
		"info": "Mines 1 data every second."},
	"forge": {"name": "Chip Forge", "in": "data", "out": "chip", "cost": 40.0,
		"info": "Turns 2 data into 1 chip every 2s. Wire 2+ veins in for Resonance: 1.5x speed."},
	"uplink": {"name": "Uplink", "in": "chip", "out": "", "cost": 60.0,
		"info": "Uploads each chip for 10 credits. Wire 2+ forges in for Resonance: 2x credits."},
}
const ITEM_NAME := {"data": "Data", "chip": "Chips"}
const VEIN_TIME := 1.0
const FORGE_TIME := 2.0
const FORGE_NEED := 2
const CHIP_VALUE := 10.0
const BUF_CAP := 12
const PACKET_SPEED := 340.0
const COST_GROWTH := 1.6
const SCRAP_REFUND := 0.5
const NODE_SIZE := Vector2(250, 128)

var nodes: Array = []    # {id, kind, pos, buf, prog, rr}
var links: Array = []    # {id, a, b}
var packets: Array = []  # {link, t, len, item}
var credits := 0.0
var rate := 0.0
var bought := {"vein": 0, "forge": 0, "uplink": 0}
var events: Array = []   # for the view, cleared by it
var _next_id := 1
var _rate_acc := 0.0
var _rate_t := 0.0


func add_node(kind: String, pos: Vector2) -> Dictionary:
	var n := {"id": _next_id, "kind": kind, "pos": pos, "buf": 0, "prog": 0.0, "rr": 0}
	_next_id += 1
	nodes.append(n)
	return n


## "a Data Vein", "an Uplink".
static func a_name(kind: String) -> String:
	var nm: String = KINDS[kind].name
	return ("an " if nm[0] in "AEIOU" else "a ") + nm


func node_by_id(id: int):
	for n in nodes:
		if n.id == id:
			return n
	return null


func cost(kind: String) -> float:
	return round(KINDS[kind].cost * pow(COST_GROWTH, bought[kind]))


func buy(kind: String, pos: Vector2):
	var c := cost(kind)
	if credits < c:
		return null
	credits -= c
	bought[kind] += 1
	return add_node(kind, pos)


## Scrapping refunds half of what the last one of this kind cost.
func scrap(n: Dictionary) -> float:
	var refund := 0.0
	if bought[n.kind] > 0:
		bought[n.kind] -= 1
		refund = round(cost(n.kind) * SCRAP_REFUND)
		credits += refund
	var gone := []
	for l in links:
		if l.a == n.id or l.b == n.id:
			gone.append(l.id)
	for id in gone:
		unlink(id)
	nodes.erase(n)
	return refund


func out_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(NODE_SIZE.x, NODE_SIZE.y * 0.5)


func in_port(n: Dictionary) -> Vector2:
	return n.pos + Vector2(0, NODE_SIZE.y * 0.5)


## Returns "" when the wire is allowed, otherwise the reason it isn't.
func can_link(a: Dictionary, b: Dictionary) -> String:
	if a == b:
		return "A machine can't wire into itself."
	var out: String = KINDS[a.kind].out
	var want: String = KINDS[b.kind].in
	if out == "":
		return "Uplinks only take things in."
	if want == "":
		return "Veins don't take anything in."
	if out != want:
		return "%s can't go into %s." % [ITEM_NAME[out], a_name(b.kind)]
	for l in links:
		if l.a == a.id and l.b == b.id:
			return "Those are already wired."
	return ""


func link(a: Dictionary, b: Dictionary) -> Dictionary:
	var l := {"id": _next_id, "a": a.id, "b": b.id}
	_next_id += 1
	links.append(l)
	return l


func unlink(id: int) -> void:
	for i in range(links.size() - 1, -1, -1):
		if links[i].id == id:
			links.remove_at(i)
	for i in range(packets.size() - 1, -1, -1):
		if packets[i].link == id:
			packets.remove_at(i)


func link_by_id(id: int):
	for l in links:
		if l.id == id:
			return l
	return null


func feeders(n: Dictionary) -> int:
	var seen := {}
	for l in links:
		if l.b == n.id:
			seen[l.a] = true
	return seen.size()


## Resonance: a machine fed from two or more sources runs hotter. Capped at one step.
func combo(n: Dictionary) -> float:
	if feeders(n) < 2:
		return 1.0
	return 1.5 if n.kind == "forge" else 2.0 if n.kind == "uplink" else 1.0


func _in_flight(target_id: int) -> int:
	var c := 0
	for p in packets:
		var l = link_by_id(p.link)
		if l and l.b == target_id:
			c += 1
	return c


## Sends one item down the next wire (round robin) whose end still has room.
func _emit(n: Dictionary) -> bool:
	var outs := []
	for l in links:
		if l.a == n.id:
			outs.append(l)
	if outs.is_empty():
		return false
	for i in outs.size():
		var l: Dictionary = outs[(n.rr + i) % outs.size()]
		var b = node_by_id(l.b)
		if b.kind == "uplink" or b.buf + _in_flight(b.id) < BUF_CAP:
			n.rr = (n.rr + i + 1) % outs.size()
			var length: float = out_port(n).distance_to(in_port(b)) * 1.15 + 40.0
			packets.append({"link": l.id, "t": 0.0, "len": length, "item": KINDS[n.kind].out})
			return true
	return false


func step(dt: float) -> void:
	var gained := 0.0
	for n in nodes:
		match n.kind:
			"vein":
				n.prog += dt / VEIN_TIME
				if n.prog >= 1.0:
					if _emit(n):
						n.prog -= 1.0
					else:
						n.prog = 1.0
			"forge":
				if n.buf >= FORGE_NEED:
					n.prog += dt * combo(n) / FORGE_TIME
					if n.prog >= 1.0:
						if _emit(n):
							n.prog -= 1.0
							n.buf -= FORGE_NEED
						else:
							n.prog = 1.0
	for i in range(packets.size() - 1, -1, -1):
		var p: Dictionary = packets[i]
		p.t += dt * PACKET_SPEED / p.len
		if p.t < 1.0:
			continue
		packets.remove_at(i)
		var l = link_by_id(p.link)
		var b = node_by_id(l.b) if l else null
		if b == null:
			continue
		if b.kind == "uplink":
			var v := CHIP_VALUE * combo(b)
			credits += v
			gained += v
			events.append({"k": "credit", "id": b.id, "v": v})
		else:
			b.buf = mini(BUF_CAP, b.buf + 1)
	_rate_acc += gained
	_rate_t += dt
	if _rate_t >= 2.0:
		rate = lerpf(rate, _rate_acc / _rate_t, 0.6)
		_rate_acc = 0.0
		_rate_t = 0.0
