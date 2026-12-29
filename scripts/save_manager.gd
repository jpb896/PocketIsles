class_name SaveManager
## Worlds are JSON files in the app's private storage (user://worlds).
## Only changes from the generated landscape are stored, so files stay small.

const DIR := "user://worlds"
const SETTINGS := "user://settings.json"
const FORMAT := 1

static var _task := -1


static func list_worlds() -> Array[Dictionary]:
	DirAccess.make_dir_recursive_absolute(DIR)
	var out: Array[Dictionary] = []
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".info"):
			var info := _read(DIR + "/" + f)
			if not info.is_empty() and FileAccess.file_exists(DIR + "/%s.json" % info.get("file", "")):
				out.append(info)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.get("saved", 0) > b.get("saved", 0))
	return out


static func new_file_id() -> String:
	return "w%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]


static func load_world(file: String) -> Dictionary:
	wait()
	var d := _read(DIR + "/%s.json" % file)
	if d.is_empty():
		d = _read(DIR + "/%s.json.bak" % file)
	return d


## Copies a saved world under a new name. Returns the new file id, or "" on failure.
static func duplicate_world(file: String) -> String:
	var d := load_world(file)
	if d.is_empty():
		return ""
	var id := new_file_id()
	while FileAccess.file_exists(DIR + "/%s.json" % id):
		id = new_file_id()
	d["file"] = id
	d["name"] = (d.get("name", "My world") as String).left(23) + " (copy)"
	d["saved"] = int(Time.get_unix_time_from_system())
	if not _write(DIR + "/%s.json" % id, d):
		return ""
	_write(DIR + "/%s.info" % id, {"file": id, "name": d.name, "type": d.type, "saved": d.saved,
		"blocks": (d.get("cells", []) as Array).size()})
	return id


static func delete_world(file: String) -> void:
	wait()
	for e: String in [".json", ".json.bak", ".info"]:
		if FileAccess.file_exists(DIR + "/" + file + e):
			DirAccess.remove_absolute(DIR + "/" + file + e)


## meta must hold file, name, type and seed. Set `now` when the app is closing.
static func save_world(meta: Dictionary, world: World, now := false) -> void:
	wait()
	world.finish_writes()
	var d := meta.duplicate()
	d["format"] = FORMAT
	d["saved"] = int(Time.get_unix_time_from_system())
	d["palette"] = BlockDB.keys.duplicate()
	d["signs"] = world.sign_data()
	# copied here on the main thread, turned into text on a worker
	var cells := PackedInt32Array(world.edits.keys())
	var values := PackedInt32Array(world.edits.values())
	if now:
		_write_world(d, cells, values)
	else:
		_task = WorkerThreadPool.add_task(_write_world.bind(d, cells, values))


static func wait() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func _write_world(d: Dictionary, cells: PackedInt32Array, values: PackedInt32Array) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	d["cells"] = Array(cells)
	d["values"] = Array(values)
	var path := DIR + "/%s.json" % d.file
	if not _write(path + ".tmp", d):
		return
	# keep the previous save until the new one is safely on disk
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, path + ".bak")
	DirAccess.rename_absolute(path + ".tmp", path)
	_write(DIR + "/%s.info" % d.file, {"file": d.file, "name": d.name, "type": d.type, "saved": d.saved, "blocks": cells.size()})


## Applies saved changes, translating block numbers if the catalogue has changed since.
static func apply(d: Dictionary, world: World) -> void:
	var remap := PackedInt32Array()
	for key: String in d.get("palette", []):
		remap.append(BlockDB.by_key.get(key, 0))
	var values := PackedInt32Array()
	for v: float in d.get("values", []):
		var n := int(v)
		var id := remap[n & 255] if (n & 255) < remap.size() else 0
		values.append(id | (n & ~255) if id else 0)
	world.load_edits(PackedInt32Array(d.get("cells", [])), values)
	var texts: Dictionary = d.get("signs", {})
	for k: String in texts:
		var i := k.to_int()
		if i >= 0 and i < world.data.size():
			world.signs[i] = World.clean_sign(str(texts[k]))


static func load_settings() -> Dictionary:
	return _read(SETTINGS)


static func save_settings(s: Dictionary) -> void:
	_write(SETTINGS, s)


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


static func _write(path: String, d: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Could not write %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	var ok := f.store_string(JSON.stringify(d))
	f.close()
	return ok
