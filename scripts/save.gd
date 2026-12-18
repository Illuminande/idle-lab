extends RefCounted
## Reads and writes the save file. Writes go to a temp file first and the previous save
## is kept as .bak, so losing power mid-write can't wipe the game.


static func write(path: String, lab, now: float) -> bool:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"saved_at": now, "lab": lab.to_dict()}, "", true, true))
	var ok := f.get_error() == OK
	f.close()
	if not ok:
		return false
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, path + ".bak")
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


## The save as {saved_at, lab}, or {} when there is none that can be read.
static func read(path: String) -> Dictionary:
	for p in [path, path + ".bak"]:
		if not FileAccess.file_exists(p):
			continue
		var j := JSON.new()
		if j.parse(FileAccess.get_file_as_string(p)) != OK:
			continue
		var d = j.data
		if d is Dictionary and d.get("lab") is Dictionary and not d.lab.get("nodes", []).is_empty():
			return d
	return {}


static func erase(path: String) -> void:
	for p in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
