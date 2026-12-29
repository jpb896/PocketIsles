class_name BlockDB
## The catalogue: every block, prop and creature in the game.
## To add your own, copy a line in _define() and give it a new key.
## Models are lists of boxes measured in sixteenths of a block; the front faces +Z.

const AIR := 0
const FILLER := 1 ## invisible second half of two-cell things such as beds and doors

const CUBE := 0
const GLASS := 1
const WATER := 2
const MODEL := 3

const CATEGORIES := ["Blocks", "Shapes", "Furniture", "Nature", "Food", "Fun", "Mobs"]

## Blocks whose shape depends on their neighbours.
const STAIRS := 1
const FENCE := 2
const GATE := 3

## Quarter turns in order: -Z, -X, +Z, +X. A model at rotation r has its back towards SIDES[r].
const SIDES: Array[Vector3i] = [Vector3i(0, 0, -1), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 0)]

const DIRS: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
	Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

static var keys: Array[String] = []
static var names: Array[String] = []
static var kind := PackedByteArray()
static var opaque := PackedByteArray()
static var replaceable := PackedByteArray()
static var needs_support := PackedByteArray()
static var tall := PackedByteArray()
static var joins := PackedByteArray()
static var light := PackedByteArray()
static var glow := PackedFloat32Array()
static var tint: Array[Color] = []
static var tile := PackedInt32Array() ## six layers per block, in DIRS order
static var ext: Array[Vector3i] = []
static var use: Array[String] = []
static var models: Array = [] ## [id][rotation] -> Array of [min, max, colour, layer, glow]
static var solids: Array = [] ## [id][rotation] -> collision boxes, six floats each
static var bounds: Array = [] ## [id][rotation] -> AABB used for tapping and the outline
static var by_key := {}
static var items: Array[Dictionary] = []
static var item_by_key := {}


static func id_of(key: String) -> int:
	return by_key[key]


static func setup() -> void:
	if not keys.is_empty():
		return
	_define()


## The bag item you get for digging up this block, or "" for none.
static func item_for(id: int) -> String:
	var key := keys[id].trim_suffix("_open").trim_suffix("_off")
	if key == "wall_sign":
		key = "sign"
	return key if item_by_key.has(key) else ""


static func rotate_offset(o: Vector3i, rot: int) -> Vector3i:
	for i in rot:
		o = Vector3i(o.z, o.y, -o.x)
	return o


## Which entry of models / solids / bounds to use for a block. `neighbour` takes an
## offset and returns [id, rotation]. Only stairs and fences ever differ from `rot`.
static func shape(id: int, rot: int, neighbour: Callable) -> int:
	rot &= 3
	if joins[id] == STAIRS:
		return _stair_shape(rot, neighbour)
	if joins[id] == FENCE:
		return _fence_shape(rot, neighbour)
	return rot


## Corner stairs are entries 4 + rot * 4 + (outer left, outer right, inner left, inner right).
static func _stair_shape(rot: int, neighbour: Callable) -> int:
	var back: Array = neighbour.call(SIDES[rot])
	if joins[back[0]] == STAIRS:
		var turn: int = (back[1] - rot) & 3
		if turn & 1 and not _same_stair(neighbour.call(-SIDES[back[1] & 3]), rot):
			return 4 + rot * 4 + (0 if turn == 1 else 1)
	var front: Array = neighbour.call(-SIDES[rot])
	if joins[front[0]] == STAIRS:
		var turn: int = (front[1] - rot) & 3
		if turn & 1 and not _same_stair(neighbour.call(SIDES[front[1] & 3]), rot):
			return 4 + rot * 4 + (2 if turn == 1 else 3)
	return rot


static func _same_stair(n: Array, rot: int) -> bool:
	return joins[n[0]] == STAIRS and n[1] & 3 == rot


## A straight fence is entry 0 (along X) or 1 (along Z); junctions are 4 + side bits.
static func _fence_shape(rot: int, neighbour: Callable) -> int:
	var mask := 0
	for k in 4:
		var n: Array = neighbour.call(SIDES[k])
		# gates only join along their own line
		if joins[n[0]] == FENCE or (joins[n[0]] == GATE and (n[1] ^ k) & 1):
			mask |= 1 << k
	if mask == 0:
		return rot
	if mask & 0b0101 == 0:
		return 0
	if mask & 0b1010 == 0:
		return 1
	return 4 + mask


static func _box(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float,
		color := "ffffff", tile_name := "plain", glowing := false) -> Array:
	return [Vector3(x0, y0, z0) / 16.0, Vector3(x1, y1, z1) / 16.0,
		Color(color), TileFactory.layer(tile_name), 2.0 if glowing else 0.0]


static func _spin(b: Array, rot: int) -> Array:
	var a: Vector3 = b[0]
	var c: Vector3 = b[1]
	for i in rot:
		var na := Vector3(a.z, a.y, 1.0 - c.x)
		var nc := Vector3(c.z, c.y, 1.0 - a.x)
		a = na
		c = nc
	return [a, c, b[2], b[3], b[4]]


static func _add(key: String, title: String, cat: String, o: Dictionary = {}) -> int:
	var id := keys.size()
	assert(id < 256)
	keys.append(key)
	names.append(title)
	by_key[key] = id
	var is_model := o.has("boxes")
	var k: int = MODEL if is_model else o.get("kind", CUBE)
	kind.append(k)
	opaque.append(1 if k == CUBE and id > FILLER else 0)
	replaceable.append(1 if o.get("repl", false) or k == WATER or id == AIR else 0)
	needs_support.append(1 if o.get("support", false) else 0)
	tall.append(1 if o.get("tall", false) else 0)
	light.append(1 if o.get("light", false) else 0)
	joins.append(o.get("connect", 0))
	glow.append(2.0 if o.get("glow", false) else 0.0)
	tint.append(Color(o.get("tint", "ffffff") as String))
	ext.append(o.get("ext", Vector3i.ZERO))
	use.append(o.get("use", ""))
	var t: Variant = o.get("tile", "plain")
	for f in 6:
		if t is Array:
			tile.append(TileFactory.layer(t[1] if f == 2 else (t[2] if f == 3 else t[0])))
		else:
			tile.append(TileFactory.layer(t))
	var m := []
	var s := []
	var bd := []
	for rot in 4:
		var boxes := []
		var lo := Vector3.ZERO
		var hi := Vector3.ONE
		if is_model:
			lo = Vector3(9, 9, 9)
			hi = Vector3(-9, -9, -9)
			for b: Array in o.boxes:
				var r := _spin(b, rot)
				boxes.append(r)
				lo = lo.min(r[0])
				hi = hi.max(r[1])
		m.append(boxes)
		bd.append(AABB(lo, hi - lo))
		var col := PackedFloat32Array()
		var mode: Variant = o.get("solid", id > FILLER and k != WATER)
		if mode is Array:
			for b: Array in mode:
				var r := _spin(b, rot)
				col.append_array([r[0].x, r[0].y, r[0].z, r[1].x, r[1].y, r[1].z])
		elif mode:
			col.append_array([lo.x, lo.y, lo.z, hi.x, hi.y, hi.z])
		s.append(col)
	for extra: Array in _extra_shapes(o):
		var lo := Vector3(9, 9, 9)
		var hi := Vector3(-9, -9, -9)
		var col := PackedFloat32Array()
		for b: Array in extra:
			lo = lo.min(b[0])
			hi = hi.max(b[1])
			var top: float = maxf(b[1].y, 1.0) if o.connect == FENCE else b[1].y
			col.append_array([b[0].x, b[0].y, b[0].z, b[1].x, top, b[1].z])
		m.append(extra)
		s.append(col)
		bd.append(AABB(lo, hi - lo))
	models.append(m)
	solids.append(s)
	bounds.append(bd)
	if cat != "":
		_item(key, title, cat, "block", id)
	return id


static func _extra_shapes(o: Dictionary) -> Array:
	var out := []
	if o.get("connect", 0) == STAIRS:
		var low: Array = o.boxes[0]
		var tile_name: String = TileFactory.NAMES[low[3]]
		var col: String = (low[2] as Color).to_html(false)
		var step := func(x0: float, z0: float, x1: float, z1: float) -> Array:
			return _box(x0, 8, z0, x1, 16, z1, col, tile_name)
		for rot in 4:
			for upper: Array in [[step.call(0, 0, 8, 8)], [step.call(8, 0, 16, 8)],
					[step.call(0, 0, 16, 8), step.call(0, 8, 8, 16)], [step.call(0, 0, 16, 8), step.call(8, 8, 16, 16)]]:
				var boxes := [_spin(low, rot)]
				for b: Array in upper:
					boxes.append(_spin(b, rot))
				out.append(boxes)
	elif o.get("connect", 0) == FENCE:
		# a centre post, plus rails and a picket towards each neighbour
		var col: String = o.post
		var arm := [_box(6.5, 4, 0, 9.5, 7, 6.5, col), _box(6.5, 10, 0, 9.5, 13, 6.5, col), _box(6.5, 0, 1, 9.5, 16, 4, col)]
		for mask in 16:
			var boxes := [_box(6.5, 0, 6.5, 9.5, 16, 9.5, col)]
			for k in 4:
				if mask & (1 << k):
					for b: Array in arm:
						boxes.append(_spin(b, k))
			out.append(boxes)
	return out


static func _shapes(key: String, title: String, tile_name: String, color: String) -> void:
	var low := _box(0, 0, 0, 16, 8, 16, color, tile_name)
	var back := _box(0, 8, 0, 16, 16, 8, color, tile_name)
	_add(key + "_slab", title + " slab", "Shapes", {"boxes": [low]})
	_add(key + "_stairs", title + " stairs", "Shapes", {"boxes": [low, back], "solid": [low, back], "connect": STAIRS})


static func _crop(stalk: String, head: String, height: int) -> Array:
	var out := []
	for x: int in [2, 7, 12]:
		for z: int in [2, 7, 12]:
			var h: int = height - (x * 3 + z) % 4
			out.append(_box(x + 0.4, 0, z + 0.4, x + 1.6, h - 3, z + 1.6, stalk))
			out.append(_box(x, h - 3, z, x + 2, h, z + 2, head))
	return out


static func _food(key: String, title: String, boxes: Array) -> void:
	_add(key, title, "Food", {"solid": false, "support": true, "use": "eat", "boxes": boxes})


static func _item(key: String, title: String, cat: String, type: String, id := 0) -> void:
	var it := {"key": key, "name": title, "cat": cat, "type": type, "id": id, "index": items.size()}
	items.append(it)
	item_by_key[key] = it


static func _define() -> void:
	_add("air", "Air", "")
	_add("filler", "", "")
	var B := "Blocks"
	_add("grass", "Grass", B, {"tile": ["grass_side", "grass_top", "dirt"]})
	_add("dirt", "Dirt", B, {"tile": "dirt"})
	_add("stone", "Stone", B, {"tile": "stone"})
	_add("cobble", "Cobblestone", B, {"tile": "cobble"})
	_add("sand", "Sand", B, {"tile": "sand"})
	_add("gravel", "Gravel", B, {"tile": "gravel"})
	_add("planks", "Wood planks", B, {"tile": "planks"})
	_add("dark_planks", "Dark planks", B, {"tile": "planks", "tint": "8d6a55"})
	_add("pale_planks", "Pale planks", B, {"tile": "planks", "tint": "fff0dc"})
	_add("log", "Log", B, {"tile": ["log_side", "log_top", "log_top"]})
	_add("brick", "Bricks", B, {"tile": "brick"})
	_add("stone_brick", "Stone bricks", B, {"tile": "stone_brick"})
	_add("marble", "Marble", B, {"tile": "marble"})
	_add("tiles", "Floor tiles", B, {"tile": "checker"})
	_add("metal", "Metal", B, {"tile": "metal", "tint": "c3cad3"})
	_add("asphalt", "Road", B, {"tile": "asphalt"})
	_add("roof_red", "Red roof", B, {"tile": "roof", "tint": "d0564a"})
	_add("roof_blue", "Blue roof", B, {"tile": "roof", "tint": "4f7fc0"})
	_add("snow", "Snow", B, {"tile": "snow"})
	_add("ice", "Ice", B, {"tile": "ice"})
	_add("glass", "Glass", B, {"tile": "glass", "kind": GLASS})
	_add("glass_blue", "Blue glass", B, {"tile": "glass", "kind": GLASS, "tint": "5aa8ff"})
	_add("glass_pink", "Pink glass", B, {"tile": "glass", "kind": GLASS, "tint": "ff8ac4"})
	_add("water", "Water", B, {"tile": "water", "kind": WATER})
	for s: Array in [["planks", "Wood", "planks", "ffffff"], ["stone", "Stone", "stone_brick", "ffffff"],
			["white", "White", "plain", "f4f4f4"], ["roof", "Roof", "roof", "d0564a"]]:
		var low := _box(0, 0, 0, 16, 8, 16, s[3], s[2])
		var back := _box(0, 8, 0, 16, 16, 8, s[3], s[2])
		_add(s[0] + "_slab", s[1] + " slab", "Shapes", {"boxes": [low]})
		_add(s[0] + "_stairs", s[1] + " stairs", "Shapes", {"boxes": [low, back], "solid": [low, back], "connect": STAIRS})
	# newer materials: a full block, then a slab and stairs of each
	for c: Array in [["brick_white", "White brick", "brick_plain", "f2efe8"], ["brick_grey", "Grey brick", "brick_plain", "9a9ea6"],
			["brick_black", "Black brick", "brick_plain", "3a3c43"], ["brick_dark_red", "Dark red brick", "brick_plain", "9c2f2a"],
			["brick_pale", "Pale brick", "brick_plain", "f1c9a0"], ["white_planks", "White plank", "planks_plain", "f3f1ec"],
			["black_planks", "Black plank", "planks_plain", "3c3a3c"], ["spruce_planks", "Spruce plank", "planks_plain", "8b6a4f"],
			["obsidian", "Obsidian", "obsidian", "ffffff"], ["dark_marble", "Dark marble", "marble", "4c515c"],
			["roof_black", "Black roof", "roof", "3a3d45"]]:
		_add(c[0], c[1] + ("s" if c[1].ends_with("brick") or c[1].ends_with("plank") else ""), B, {"tile": c[2], "tint": c[3]})
		_shapes(c[0], c[1], c[2], c[3])
	for c: Array in [["brick", "Brick", "brick", "ffffff"], ["cobble", "Cobblestone", "cobble", "ffffff"],
			["marble", "Marble", "marble", "ffffff"], ["dark_wood", "Dark wood", "planks", "8d6a55"],
			["pale_wood", "Pale wood", "planks", "fff0dc"], ["roof_blue", "Blue roof", "roof", "4f7fc0"]]:
		_shapes(c[0], c[1], c[2], c[3])
	for c: Array in [["wood", "Wood", "log_side", "ffffff"], ["stone", "Stone", "stone_brick", "ffffff"],
			["marble", "Marble", "marble", "ffffff"], ["dark", "Dark marble", "marble", "4c515c"]]:
		_add("pillar_" + c[0], c[1] + " pillar", "Shapes", {"boxes": [_box(3, 0, 3, 13, 2, 13, c[3], c[2]),
			_box(4.5, 2, 4.5, 11.5, 14, 11.5, c[3], c[2]), _box(3, 14, 3, 13, 16, 13, c[3], c[2])],
			"solid": [_box(3, 0, 3, 13, 16, 13)]})
	for c: Array in [["wood", "Wood window", "8a5d38"], ["white", "White window", "f4f4f4"]]:
		_add("window_" + c[0], c[1], "Shapes", {"boxes": [_box(0, 0, 6.5, 16, 2, 9.5, c[2]), _box(0, 14, 6.5, 16, 16, 9.5, c[2]),
			_box(0, 2, 6.5, 2, 14, 9.5, c[2]), _box(14, 2, 6.5, 16, 14, 9.5, c[2]),
			_box(7.4, 2, 7.3, 8.6, 14, 8.7, c[2]), _box(2, 7.4, 7.3, 14, 8.6, 8.7, c[2])],
			"solid": [_box(0, 0, 6.5, 16, 16, 9.5)]})
	_add("glass_dark", "Dark glass", B, {"tile": "glass", "kind": GLASS, "tint": "4a5060"})
	for c: Array in [["white", "White", "f4f4f4"], ["grey", "Grey", "9ba1aa"], ["black", "Black", "2b2d33"],
			["red", "Red", "d9443c"], ["orange", "Orange", "f08a34"], ["yellow", "Yellow", "f7cf46"],
			["green", "Green", "4fae54"], ["cyan", "Cyan", "3fbfc4"], ["blue", "Blue", "3b6fd4"],
			["purple", "Purple", "8a55c8"], ["pink", "Pink", "f28fb8"], ["brown", "Brown", "85593a"]]:
		_add("c_" + c[0], c[1] + " block", B, {"tint": c[2]})
	for c: Array in [["white", "White", "ffffff"], ["red", "Red", "ff4a4a"], ["orange", "Orange", "ff9a3c"],
			["yellow", "Yellow", "ffe84a"], ["green", "Green", "4dff7a"], ["cyan", "Cyan", "4af0ff"],
			["blue", "Blue", "4a86ff"], ["pink", "Pink", "ff62d0"]]:
		_add("n_" + c[0], c[1] + " neon", B, {"tint": c[2], "glow": true, "light": true})

	for c: Array in [["red", "Red", "ff4a4a"], ["orange", "Orange", "ff9a3c"], ["yellow", "Yellow", "ffe84a"],
			["green", "Green", "55d870"], ["purple", "Purple", "a66ae8"], ["black", "Black", "26282e"]]:
		_add("glass_" + c[0], c[1] + " glass", B, {"tile": "glass", "kind": GLASS, "tint": c[2]})
	_add("gold", "Gold block", B, {"tile": "metal", "tint": "ffd23e"})
	_add("copper", "Copper block", B, {"tile": "metal", "tint": "e0875a"})
	for c: Array in [["diamond", "Diamond", "7ee8ec"], ["emerald", "Emerald", "3fd77a"], ["ruby", "Ruby", "ee4a62"],
			["amethyst", "Amethyst", "b07cf0"]]:
		_add(c[0], c[1] + " block", B, {"tile": "gem", "tint": c[2]})
	_add("mossy_cobble", "Mossy cobblestone", B, {"tile": "cobble", "tint": "a8c496"})
	_add("sandstone", "Sandstone", B, {"tile": "sandstone"})
	_shapes("sandstone", "Sandstone", "sandstone", "ffffff")

	var F := "Furniture"
	var wood := "b98552"
	# one bag item: it becomes the wall kind when placed against the side of a block
	_add("sign", "Sign", F, {"solid": false, "support": true, "use": "sign", "boxes": [
		_box(7.25, 0, 7.25, 8.75, 8, 8.75, wood, "planks"), _box(0, 8, 7, 16, 16, 9, "e0b078")]})
	_add("wall_sign", "Sign", "", {"solid": false, "use": "sign", "boxes": [
		_box(0, 4, 0, 16, 12, 1.5, "e0b078")]})
	_add("bed", "Bed", F, {"ext": Vector3i(0, 0, -1), "use": "sleep", "boxes": [
		_box(1, 0, -15, 15, 5, 15, wood, "planks"), _box(1, 5, -15, 15, 8, 15, "ffffff"),
		_box(0.5, 5.5, -6, 15.5, 9, 15.5, "4a86d8"), _box(3, 8, -14, 13, 10, -8, "fdfdfd"),
		_box(0, 0, -16, 16, 14, -15, wood, "planks")]})
	_add("chair", "Chair", F, {"use": "sit", "boxes": [_box(3, 7, 3, 13, 9, 13, wood, "planks"),
		_box(3, 9, 3, 13, 18, 4.5, wood, "planks"), _box(3, 0, 3, 5, 7, 5, wood), _box(11, 0, 3, 13, 7, 5, wood),
		_box(3, 0, 11, 5, 7, 13, wood), _box(11, 0, 11, 13, 7, 13, wood)], "solid": [_box(3, 0, 3, 13, 9, 13)]})
	_add("sofa", "Sofa", F, {"use": "sit", "boxes": [_box(0, 1, 1, 16, 8, 16, "e0705c"),
		_box(0, 8, 1, 16, 16, 5, "d1604d"), _box(1, 8, 5, 15, 9.5, 15, "ee8a76")], "solid": [_box(0, 0, 1, 16, 9, 16)]})
	_add("armchair", "Armchair", F, {"use": "sit", "boxes": [_box(0, 1, 1, 16, 8, 16, "4a9d8f"),
		_box(0, 8, 1, 16, 17, 5, "3f8a7e"), _box(0, 8, 5, 3, 12, 16, "3f8a7e"), _box(13, 8, 5, 16, 12, 16, "3f8a7e")],
		"solid": [_box(0, 0, 1, 16, 9, 16)]})
	_add("stool", "Stool", F, {"use": "sit", "boxes": [_box(4, 8, 4, 12, 10, 12, "e2574c"), _box(7, 0, 7, 9, 8, 9, "b8bec6"),
		_box(5, 0, 5, 11, 1, 11, "b8bec6")]})
	_add("table", "Table", F, {"boxes": [_box(0, 13, 0, 16, 15, 16, wood, "planks"), _box(1, 0, 1, 3, 13, 3, wood),
		_box(13, 0, 1, 15, 13, 3, wood), _box(1, 0, 13, 3, 13, 15, wood), _box(13, 0, 13, 15, 13, 15, wood)]})
	_add("desk", "Desk", F, {"boxes": [_box(0, 12, 1, 16, 14, 15, "f2f2f2"), _box(1, 0, 2, 6, 12, 14, "dfe3e8"),
		_box(2, 8, 14, 5, 9, 14.5, "888888"), _box(2, 4, 14, 5, 5, 14.5, "888888"), _box(13, 0, 2, 15, 12, 14, "dfe3e8")]})
	_add("bookshelf", "Bookshelf", F, {"tile": ["books", "planks", "planks"]})
	_add("wardrobe", "Wardrobe", F, {"ext": Vector3i(0, 1, 0), "boxes": [_box(0, 0, 3, 16, 31, 15, wood, "planks"),
		_box(1, 2, 15, 7.5, 30, 15.6, "d6a56f"), _box(8.5, 2, 15, 15, 30, 15.6, "d6a56f"),
		_box(6, 14, 15.6, 7, 17, 16, "5a3b24"), _box(9, 14, 15.6, 10, 17, 16, "5a3b24")]})
	for on: bool in [true, false]:
		var sfx := "" if on else "_off"
		var cat := F if on else ""
		var shade := "fff1c4" if on else "b9b29a"
		_add("floor_lamp" + sfx, "Floor lamp", cat, {"ext": Vector3i(0, 1, 0), "light": on,
			"use": "swap:floor_lamp" + ("_off" if on else ""), "boxes": [_box(5, 0, 5, 11, 1, 11, "44474f"),
			_box(7.4, 1, 7.4, 8.6, 20, 8.6, "44474f"), _box(4, 19, 4, 12, 27, 12, shade, "plain", on)]})
		_add("table_lamp" + sfx, "Table lamp", cat, {"light": on, "use": "swap:table_lamp" + ("_off" if on else ""),
			"boxes": [_box(6, 0, 6, 10, 1.5, 10, "5b8bd6"), _box(7.3, 1.5, 7.3, 8.7, 6, 8.7, "5b8bd6"),
			_box(4.5, 6, 4.5, 11.5, 12, 11.5, shade, "plain", on)]})
		_add("ceiling_light" + sfx, "Ceiling light", cat, {"light": on, "use": "swap:ceiling_light" + ("_off" if on else ""),
			"boxes": [_box(3, 14, 3, 13, 16, 13, "e8e8e8"), _box(4, 12.5, 4, 12, 14, 12, shade, "plain", on)]})
		_add("tv" + sfx, "TV", cat, {"use": "swap:tv" + ("_off" if on else ""), "boxes": [
			_box(0, 3, 7, 16, 14, 9, "24262c"), _box(1, 4, 9, 15, 13, 9.3, "5cc4ff" if on else "3a3e48", "plain", on),
			_box(2, 5, 9.3, 7, 8, 9.5, "7ee08a" if on else "3a3e48", "plain", on),
			_box(4, 0, 6, 12, 1, 10, "24262c"), _box(7, 1, 7, 9, 3, 9, "24262c")]})
	_add("computer", "Computer", F, {"boxes": [_box(2, 4, 5, 14, 13, 6.5, "2d3038"),
		_box(3, 5, 6.5, 13, 12, 6.8, "86f0c8", "plain", true), _box(7, 1, 5, 9, 4, 6.5, "2d3038"),
		_box(5, 0, 4, 11, 1, 8, "2d3038"), _box(2.5, 0, 10, 11, 1, 14, "eceff3"), _box(12.5, 0, 11, 14.5, 1, 14, "eceff3")]})
	_add("speaker", "Speaker", F, {"use": "music", "boxes": [_box(3, 0, 4, 13, 16, 13, "33363e"),
		_box(5, 2, 13, 11, 8, 13.4, "8b919c"), _box(6, 10, 13, 10, 14, 13.4, "8b919c")]})
	_add("fridge", "Fridge", F, {"ext": Vector3i(0, 1, 0), "boxes": [_box(1, 0, 1, 15, 29, 14, "eef2f5"),
		_box(1, 0.5, 14, 15, 17, 15, "e2e8ec"), _box(1, 18, 14, 15, 28.5, 15, "e2e8ec"),
		_box(3, 9, 15, 4, 16, 15.8, "8a929b"), _box(3, 19, 15, 4, 24, 15.8, "8a929b")]})
	_add("oven", "Oven", F, {"boxes": [_box(0, 0, 0, 16, 15, 15, "dfe3e7"), _box(0, 15, 0, 16, 16, 15, "2e3037"),
		_box(2, 2, 15, 14, 10, 15.6, "2e3037"), _box(3, 11, 15, 13, 12, 16, "8a929b"),
		_box(2, 16, 2, 7, 16.3, 7, "d9563f"), _box(9, 16, 8, 14, 16.3, 13, "5a5d66")]})
	_add("counter", "Counter", F, {"boxes": [_box(0, 0, 0, 16, 14, 14, "f4f1ea"), _box(0, 14, 0, 16, 16, 16, "6b5a4c", "marble"),
		_box(1, 2, 14, 7.5, 13, 14.6, "e4ded2"), _box(8.5, 2, 14, 15, 13, 14.6, "e4ded2")]})
	_add("sink", "Sink", F, {"boxes": [_box(0, 0, 0, 16, 13, 14, "f4f1ea"), _box(0, 13, 0, 16, 16, 3, "c9ced4"),
		_box(0, 13, 12, 16, 16, 16, "c9ced4"), _box(0, 13, 3, 2, 16, 12, "c9ced4"), _box(14, 13, 3, 16, 16, 12, "c9ced4"),
		_box(2, 13, 3, 14, 14, 12, "5ab4e8"), _box(7.4, 16, 1, 8.6, 21, 2.2, "8a929b"), _box(7.4, 20, 2.2, 8.6, 21, 7, "8a929b")]})
	_add("microwave", "Microwave", F, {"boxes": [_box(1, 0, 3, 15, 9, 13, "d9dee3"), _box(2, 1, 13, 10.5, 8, 13.4, "2e3037"),
		_box(11.5, 5, 13, 14, 7, 13.4, "6ef08c", "plain", true)]})
	_add("toilet", "Toilet", F, {"use": "sit", "boxes": [_box(4, 0, 5, 12, 5, 13, "ffffff"), _box(3, 5, 4, 13, 7.5, 15, "ffffff"),
		_box(3, 7, 1, 13, 15, 4.5, "f2f5f7"), _box(4.5, 7.5, 6, 11.5, 7.8, 13, "7cc4ec")], "solid": [_box(3, 0, 1, 13, 8, 15)]})
	_add("bathtub", "Bathtub", F, {"ext": Vector3i(0, 0, -1), "boxes": [_box(1, 0, -15, 15, 4, 15, "ffffff"),
		_box(1, 4, -15, 3, 10, 15, "ffffff"), _box(13, 4, -15, 15, 10, 15, "ffffff"), _box(3, 4, -15, 13, 10, -13, "ffffff"),
		_box(3, 4, 13, 13, 10, 15, "ffffff"), _box(3, 4, -13, 13, 8, 13, "78c8f0"), _box(7, 10, -15, 9, 14, -13, "8a929b")]})
	for r: Array in [["red", "Red", "c94a4a", "f0d8b0"], ["blue", "Blue", "3f6bb5", "dbe6f7"]]:
		_add("rug_" + r[0], r[1] + " rug", F, {"solid": false, "support": true, "boxes": [_box(0, 0, 0, 16, 0.8, 16, r[2]),
			_box(2, 0.8, 2, 14, 1.0, 14, r[3]), _box(4, 1.0, 4, 12, 1.2, 12, r[2])]})
	_add("painting", "Painting", F, {"solid": false, "boxes": [_box(1, 3, 0, 15, 14, 1, "6e4a2c"),
		_box(2, 4, 1, 14, 13, 1.2, "8fd0f0"), _box(2, 4, 1.2, 14, 7, 1.4, "5fae5a"), _box(10, 9, 1.2, 12.5, 11.5, 1.4, "ffd84a"),
		_box(4, 6, 1.4, 8, 9, 1.5, "e2574c")]})
	_add("clock", "Wall clock", F, {"solid": false, "boxes": [_box(3, 3, 0, 13, 13, 1, "3a3d45"), _box(4, 4, 1, 12, 12, 1.2, "ffffff"),
		_box(7.6, 8, 1.2, 8.4, 11, 1.4, "222222"), _box(8, 7.6, 1.2, 10.5, 8.4, 1.4, "222222")]})
	_add("pot_plant", "Pot plant", F, {"boxes": [_box(5, 0, 5, 11, 5, 11, "c86f48"), _box(7.4, 5, 7.4, 8.6, 9, 8.6, "4f7f3a"),
		_box(4, 8, 4, 12, 14, 12, "ffffff", "leaves"), _box(6, 14, 6, 10, 16, 10, "ffffff", "leaves")]})

	_add("fireplace", "Fireplace", F, {"light": true, "boxes": [_box(0, 0, 0, 16, 16, 4, "ffffff", "brick"),
		_box(0, 0, 4, 3, 12, 12, "ffffff", "brick"), _box(13, 0, 4, 16, 12, 12, "ffffff", "brick"),
		_box(0, 12, 4, 16, 16, 13, "6b5a4c", "marble"), _box(3, 0, 4, 13, 1, 12, "2e3037"),
		_box(5, 1, 6, 11, 3, 10, "ffffff", "log_side"), _box(6, 3, 6.5, 10, 7, 9.5, "ff8a2a", "plain", true),
		_box(7, 7, 7, 9, 10, 9, "ffd84a", "plain", true)]})
	_add("piano", "Piano", F, {"use": "music", "boxes": [_box(0, 0, 1, 16, 15, 8, "25262c"), _box(0, 7, 8, 16, 9, 13, "25262c"),
		_box(1, 9, 8.5, 15, 9.6, 12.5, "fafafa"), _box(3, 9.6, 8.5, 4, 10.1, 11, "111111"), _box(6, 9.6, 8.5, 7, 10.1, 11, "111111"),
		_box(10, 9.6, 8.5, 11, 10.1, 11, "111111"), _box(12, 9.6, 8.5, 13, 10.1, 11, "111111"),
		_box(1, 0, 11, 2.5, 7, 13, "25262c"), _box(13.5, 0, 11, 15, 7, 13, "25262c")]})
	_add("shelf", "Wall shelf", F, {"solid": false, "boxes": [_box(1, 7, 0, 15, 8.5, 6, "b98552", "planks"),
		_box(2, 8.5, 1, 5, 13, 4, "c94a4a"), _box(5.2, 8.5, 1, 7, 12, 4, "4a7fc9"), _box(10, 8.5, 1.5, 13, 11, 4.5, "e8e0d0")]})

	_add("teddy", "Teddy bear", F, {"boxes": [_box(5, 0, 6, 11, 7, 11, "b9804c"), _box(4.5, 7, 5.5, 11.5, 13, 11.5, "b9804c"),
		_box(4, 12, 7, 6, 15, 9, "a06c3c"), _box(10, 12, 7, 12, 15, 9, "a06c3c"), _box(6.5, 8, 11.5, 9.5, 10, 12.5, "f0d8b0"),
		_box(6, 10.5, 11.5, 7, 11.5, 11.8, "222222"), _box(9, 10.5, 11.5, 10, 11.5, 11.8, "222222"),
		_box(3, 3, 8, 5, 7, 10, "a06c3c"), _box(11, 3, 8, 13, 7, 10, "a06c3c"),
		_box(4, 0, 10, 7, 2.5, 14, "a06c3c"), _box(9, 0, 10, 12, 2.5, 14, "a06c3c")]})
	_add("globe", "Globe", F, {"boxes": [_box(5, 0, 5, 11, 1, 11, "8a5d38"), _box(7.4, 1, 7.4, 8.6, 4, 8.6, "8a5d38"),
		_box(4.5, 4, 4.5, 11.5, 11, 11.5, "3f8fe0"), _box(5.5, 7, 11.5, 8.5, 10, 11.8, "5fae5a"),
		_box(11.5, 5, 6, 11.8, 8, 9, "5fae5a"), _box(6, 11, 6, 9, 11.3, 9, "5fae5a")]})
	_add("washer", "Washing machine", F, {"boxes": [_box(1, 0, 1, 15, 15, 14, "eef2f5"), _box(4, 3, 14, 12, 11, 14.6, "8a929b"),
		_box(5, 4, 14.6, 11, 10, 15, "78c8f0"), _box(2, 12, 14, 7, 14, 14.4, "c9ced4"), _box(11, 12, 14, 13, 14, 14.6, "4a86d8")]})
	_add("aquarium", "Aquarium", F, {"light": true, "boxes": [_box(1, 0, 3, 15, 2, 13, "33363e"), _box(1, 2, 3, 15, 3, 13, "e8d490"),
		_box(1, 3, 3, 15, 11, 4, "5ab4e8"), _box(1, 2, 12, 2, 12, 13, "33363e"), _box(14, 2, 12, 15, 12, 13, "33363e"),
		_box(3, 6, 7, 6, 8, 9, "f08a34", "plain", true), _box(9, 8, 8, 12, 10, 10, "f7cf46", "plain", true),
		_box(12, 3, 6, 13, 8, 7, "3f8f3a"), _box(1, 11, 3, 15, 12, 4, "33363e")]})

	var N := "Nature"
	for t: Array in [["oak", "Oak tree"], ["pine", "Pine tree"], ["palm", "Palm tree"], ["cherry", "Cherry tree"]]:
		_item("tree_" + t[0], t[1], N, "tree")
	_add("leaves", "Leaves", N, {"tile": "leaves"})
	_add("pine_leaves", "Pine leaves", N, {"tile": "leaves", "tint": "6f9c86"})
	_add("blossom", "Blossom", N, {"tile": "blossom"})
	_add("bush", "Bush", N, {"boxes": [_box(1, 0, 1, 15, 11, 15, "ffffff", "leaves"), _box(3, 11, 3, 13, 14, 13, "ffffff", "leaves")]})
	for f: Array in [["red", "Poppy", "e5443c"], ["yellow", "Daffodil", "ffd23e"], ["blue", "Cornflower", "4f7cf0"],
			["pink", "Tulip", "f588b6"], ["white", "Daisy", "ffffff"]]:
		_add("flower_" + f[0], f[1], N, {"solid": false, "repl": true, "support": true, "boxes": [
			_box(7.4, 0, 7.4, 8.6, 8, 8.6, "4f9a3e"), _box(5.5, 8, 5.5, 10.5, 10.5, 10.5, f[2]),
			_box(7, 10.5, 7, 9, 11, 9, "ffb52e"), _box(8.6, 3, 7.5, 11, 4, 8.5, "4f9a3e")]})
	_add("tuft", "Tall grass", N, {"solid": false, "repl": true, "support": true, "boxes": [
		_box(3, 0, 5, 4.2, 8, 6.2, "62b045"), _box(7, 0, 9, 8.2, 11, 10.2, "57a23c"), _box(11, 0, 4, 12.2, 9, 5.2, "6cbc4d"),
		_box(10, 0, 11, 11.2, 7, 12.2, "62b045"), _box(5, 0, 12, 6.2, 6, 13.2, "6cbc4d")]})
	_add("mushroom", "Mushroom", N, {"solid": false, "support": true, "boxes": [_box(6.5, 0, 6.5, 9.5, 5, 9.5, "f3ead8"),
		_box(4, 5, 4, 12, 9, 12, "dc3b34"), _box(5, 9, 5, 7, 9.3, 7, "ffffff"), _box(9, 9, 9, 11, 9.3, 11, "ffffff")]})
	_add("cactus", "Cactus", N, {"boxes": [_box(3, 0, 3, 13, 16, 13, "ffffff", "cactus")]})
	_add("rock", "Rock", N, {"boxes": [_box(2, 0, 3, 14, 7, 13, "ffffff", "stone"), _box(4, 7, 5, 11, 10, 12, "ffffff", "stone")]})
	_add("pumpkin", "Pumpkin", N, {"boxes": [_box(1, 0, 1, 15, 13, 15, "ffffff", "pumpkin"), _box(7, 13, 7, 9, 16, 9, "5b7a35")]})
	_add("hay", "Hay bale", N, {"tile": "hay"})
	_add("path", "Path", N, {"tile": ["dirt", "gravel", "dirt"]})
	_add("cobble_path", "Cobble path", N, {"solid": false, "support": true, "boxes": [_box(1, 0, 1, 7, 1, 6, "ffffff", "stone"),
		_box(9, 0, 2, 15, 1, 8, "ffffff", "stone"), _box(2, 0, 8, 8, 1, 14, "ffffff", "stone"), _box(10, 0, 10, 15, 1, 15, "ffffff", "stone")]})
	for w: Array in [["fence", "Wood fence", wood], ["fence_white", "White fence", "f7f7f7"], ["fence_metal", "Metal fence", "3c4048"]]:
		_add(w[0], w[1], N, {"tall": true, "connect": FENCE, "post": w[2], "solid": [_box(0, 0, 6, 16, 16, 10)], "boxes": [_box(1, 0, 6.5, 4, 16, 9.5, w[2]),
			_box(12, 0, 6.5, 15, 16, 9.5, w[2]), _box(0, 4, 7.3, 16, 7, 8.7, w[2]), _box(0, 10, 7.3, 16, 13, 8.7, w[2])]})
	_add("gate", "Garden gate", N, {"tall": true, "use": "swap:gate_open", "connect": GATE, "boxes": [_box(0, 1, 7, 16, 4, 9, wood),
		_box(0, 11, 7, 16, 14, 9, wood), _box(0, 1, 6.8, 2.5, 15, 9.2, wood), _box(13.5, 1, 6.8, 16, 15, 9.2, wood),
		_box(6.5, 4, 7, 9.5, 11, 9, wood)]})
	_add("gate_open", "Garden gate", "", {"use": "swap:gate", "solid": false, "connect": GATE, "boxes": [_box(0, 1, 0, 2, 4, 8, wood),
		_box(0, 11, 0, 2, 14, 8, wood), _box(0, 1, 0, 2, 15, 2.5, wood)]})
	_add("street_lamp", "Street lamp", N, {"ext": Vector3i(0, 1, 0), "light": true, "boxes": [_box(5, 0, 5, 11, 2, 11, "30343d"),
		_box(7, 2, 7, 9, 24, 9, "30343d"), _box(5, 24, 5, 11, 30, 11, "fff0b8", "plain", true), _box(4, 30, 4, 12, 32, 12, "30343d")]})
	_add("bench", "Park bench", N, {"use": "sit", "boxes": [_box(0, 6, 4, 16, 8, 13, wood, "planks"), _box(0, 9, 3, 16, 15, 4.5, wood, "planks"),
		_box(1, 0, 4, 3, 6, 13, "44474f"), _box(13, 0, 4, 15, 6, 13, "44474f")], "solid": [_box(0, 0, 3, 16, 8, 13)]})
	_add("mailbox", "Mailbox", N, {"boxes": [_box(7, 0, 7, 9, 9, 9, "7a5434"), _box(4.5, 9, 3, 11.5, 15, 13, "3f74cf"),
		_box(11.5, 12, 9, 12.2, 16, 10, "e2433b")]})
	_add("lantern", "Lantern", N, {"light": true, "boxes": [_box(5, 0, 5, 11, 1, 11, "3a3d45"), _box(5.5, 1, 5.5, 10.5, 8, 10.5, "ffd27a", "plain", true),
		_box(5, 8, 5, 11, 9.5, 11, "3a3d45"), _box(7, 9.5, 7, 9, 11, 9, "3a3d45")]})
	_add("campfire", "Campfire", N, {"light": true, "solid": false, "boxes": [_box(1, 0, 6, 15, 3, 10, "ffffff", "log_side"),
		_box(6, 0, 1, 10, 3, 15, "ffffff", "log_side"), _box(5, 3, 5, 11, 8, 11, "ff8a2a", "plain", true),
		_box(6.5, 8, 6.5, 9.5, 12, 9.5, "ffd84a", "plain", true)]})

	_add("farmland", "Farmland", N, {"tile": ["dirt", "planks_plain", "dirt"], "tint": "8a6247"})
	_add("wheat", "Wheat", N, {"solid": false, "support": true, "boxes": _crop("d9b84a", "f0d46a", 13)})
	_add("carrot_crop", "Carrot patch", N, {"solid": false, "support": true, "boxes": [
		_box(3, 0, 3, 5.5, 2, 5.5, "f08a34"), _box(10, 0, 4, 12.5, 2, 6.5, "f08a34"), _box(5, 0, 10, 7.5, 2, 12.5, "f08a34"),
		_box(3.6, 2, 3.6, 4.9, 7, 4.9, "4f9a3e"), _box(10.6, 2, 4.6, 11.9, 6, 5.9, "57a23c"), _box(5.6, 2, 10.6, 6.9, 8, 11.9, "62b045")]})
	_add("scarecrow", "Scarecrow", N, {"ext": Vector3i(0, 1, 0), "boxes": [_box(7, 0, 7, 9, 14, 9, "7a5434"),
		_box(4, 12, 6, 12, 22, 10, "c0473c"), _box(0, 18, 7, 16, 20, 9, "7a5434"), _box(5, 22, 5, 11, 28, 11, "e3bf4f", "hay"),
		_box(6, 24.5, 11, 7, 25.5, 11.3, "222222"), _box(9, 24.5, 11, 10, 25.5, 11.3, "222222"),
		_box(3, 28, 3, 13, 29, 13, "8a5d38"), _box(5, 29, 5, 11, 32, 11, "8a5d38")], "solid": [_box(4, 0, 6, 12, 28, 10)]})
	_add("trough", "Feed trough", N, {"boxes": [_box(0, 3, 3, 16, 5, 13, "8a5d38", "planks"), _box(0, 5, 3, 16, 9, 4.5, "8a5d38", "planks"),
		_box(0, 5, 11.5, 16, 9, 13, "8a5d38", "planks"), _box(0, 5, 4.5, 1.5, 9, 11.5, "8a5d38"), _box(14.5, 5, 4.5, 16, 9, 11.5, "8a5d38"),
		_box(1.5, 5, 4.5, 14.5, 7, 11.5, "e3bf4f", "hay"), _box(1, 0, 4, 3, 3, 12, "5a3b24"), _box(13, 0, 4, 15, 3, 12, "5a3b24")]})
	_add("barrel", "Barrel", N, {"boxes": [_box(3, 0, 3, 13, 16, 13, "a9744a", "planks"), _box(2.5, 3, 2.5, 13.5, 4.5, 13.5, "5a5d66"),
		_box(2.5, 11.5, 2.5, 13.5, 13, 13.5, "5a5d66")]})
	_add("crate", "Crate", N, {"boxes": [_box(1, 0, 1, 15, 14, 15, "d0a066", "planks"), _box(0.7, 0, 0.7, 3, 14.2, 3, "8a5d38"),
		_box(13, 0, 0.7, 15.3, 14.2, 3, "8a5d38"), _box(0.7, 0, 13, 3, 14.2, 15.3, "8a5d38"), _box(13, 0, 13, 15.3, 14.2, 15.3, "8a5d38")]})
	_add("well", "Water well", N, {"ext": Vector3i(0, 1, 0), "boxes": [_box(1, 0, 1, 15, 9, 4, "ffffff", "cobble"),
		_box(1, 0, 12, 15, 9, 15, "ffffff", "cobble"), _box(1, 0, 4, 4, 9, 12, "ffffff", "cobble"), _box(12, 0, 4, 15, 9, 12, "ffffff", "cobble"),
		_box(4, 0, 4, 12, 6, 12, "3f9fe0"), _box(1.5, 9, 7, 3, 26, 9, "7a5434"), _box(13, 9, 7, 14.5, 26, 9, "7a5434"),
		_box(0, 26, 2, 16, 29, 14, "d0564a", "roof"), _box(2, 29, 5, 14, 31, 11, "d0564a", "roof")],
		"solid": [_box(1, 0, 1, 15, 10, 15)]})
	_add("wheelbarrow", "Wheelbarrow", N, {"boxes": [_box(3, 5, 3, 13, 7, 13, "3f74cf"), _box(3, 7, 3, 4.5, 11, 13, "3f74cf"),
		_box(11.5, 7, 3, 13, 11, 13, "3f74cf"), _box(4.5, 7, 11.5, 11.5, 11, 13, "3f74cf"), _box(4.5, 7, 3, 11.5, 11, 4.5, "3f74cf"),
		_box(6.5, 0, 11, 9.5, 5, 15, "2b2d33"), _box(3.5, 0, 3, 5, 5, 4.5, "7a5434"), _box(11, 0, 3, 12.5, 5, 4.5, "7a5434"),
		_box(3.5, 8, 0, 5, 9, 3, "7a5434"), _box(11, 8, 0, 12.5, 9, 3, "7a5434")]})

	_add("snowman", "Snowman", N, {"ext": Vector3i(0, 1, 0), "boxes": [_box(2, 0, 2, 14, 11, 14, "fbfdff", "snow"),
		_box(3.5, 11, 3.5, 12.5, 19, 12.5, "fbfdff", "snow"), _box(4.5, 19, 4.5, 11.5, 26, 11.5, "fbfdff", "snow"),
		_box(5.5, 23, 11.5, 6.5, 24, 11.8, "222222"), _box(9.5, 23, 11.5, 10.5, 24, 11.8, "222222"),
		_box(7.3, 21.5, 11.5, 8.7, 22.8, 14.5, "f08a34"), _box(3.2, 18, 3.2, 12.8, 20, 12.8, "d9443c"),
		_box(3.5, 26, 3.5, 12.5, 27, 12.5, "25262c"), _box(5, 27, 5, 11, 32, 11, "25262c")]})
	_add("festive_tree", "Festive tree", N, {"ext": Vector3i(0, 1, 0), "light": true, "boxes": [_box(6.5, 0, 6.5, 9.5, 5, 9.5, "7a5434"),
		_box(1, 5, 1, 15, 11, 15, "3f8f4a", "leaves"), _box(3, 11, 3, 13, 18, 13, "3f8f4a", "leaves"),
		_box(5, 18, 5, 11, 25, 11, "3f8f4a", "leaves"), _box(7, 25, 7, 9, 29, 9, "ffd84a", "plain", true),
		_box(2.5, 7, 15, 4.5, 9, 15.6, "ee4a62", "plain", true), _box(11, 8, 15, 13, 10, 15.6, "4ac8ff", "plain", true),
		_box(6, 13, 13, 8, 15, 13.6, "ffd84a", "plain", true), _box(9, 20, 11, 11, 22, 11.6, "ee4a62", "plain", true),
		_box(15, 7, 5, 15.6, 9, 7, "ffd84a", "plain", true), _box(0.4, 8, 9, 1, 10, 11, "ee4a62", "plain", true)]})
	_add("parasol", "Parasol", N, {"ext": Vector3i(0, 1, 0), "boxes": [_box(5, 0, 5, 11, 1, 11, "c9ced4"),
		_box(7.3, 1, 7.3, 8.7, 27, 8.7, "c9ced4"), _box(-2, 25, -2, 18, 27, 18, "ee5a4a"), _box(1, 27, 1, 15, 29, 15, "f7f4ee"),
		_box(5, 29, 5, 11, 31, 11, "ee5a4a")], "solid": [_box(6, 0, 6, 10, 27, 10)]})
	_add("lounger", "Sun lounger", N, {"use": "sit", "boxes": [_box(2, 4, 1, 14, 6, 16, "f7f4ee"), _box(2, 6, 1, 14, 13, 3.5, "4ac8ff"),
		_box(2.5, 6, 5, 13.5, 6.8, 15, "4ac8ff"), _box(2, 0, 2, 4, 4, 4, "b98552"), _box(12, 0, 2, 14, 4, 4, "b98552"),
		_box(2, 0, 13, 4, 4, 15, "b98552"), _box(12, 0, 13, 14, 4, 15, "b98552")], "solid": [_box(2, 0, 1, 14, 6, 16)]})
	_add("barbecue", "Barbecue", N, {"boxes": [_box(2, 8, 3, 14, 13, 13, "2e3037"), _box(3, 13, 4, 13, 13.6, 12, "8a929b"),
		_box(4, 13.6, 5, 7, 15, 11, "a0522d"), _box(9, 13.6, 5, 12, 15, 11, "a0522d"), _box(3, 0, 4, 4.5, 8, 5.5, "5a5d66"),
		_box(11.5, 0, 4, 13, 8, 5.5, "5a5d66"), _box(3, 0, 10.5, 4.5, 8, 12, "5a5d66"), _box(11.5, 0, 10.5, 13, 8, 12, "5a5d66")]})
	_add("birdhouse", "Bird house", N, {"boxes": [_box(7, 0, 7, 9, 9, 9, "7a5434"), _box(4, 9, 4, 12, 16, 12, "f4d9a0", "planks"),
		_box(6.5, 11, 12, 9.5, 14, 12.3, "3a2a1c"), _box(3, 16, 3, 13, 18, 13, "d0564a", "roof"), _box(5, 18, 3, 11, 20, 13, "d0564a", "roof")]})
	_add("tent", "Tent", N, {"solid": false, "boxes": [_box(0, 0, 0, 2, 5, 16, "4fae54"), _box(14, 0, 0, 16, 5, 16, "4fae54"),
		_box(2, 4, 0, 4, 9, 16, "4fae54"), _box(12, 4, 0, 14, 9, 16, "4fae54"), _box(4, 8, 0, 6, 12, 16, "4fae54"),
		_box(10, 8, 0, 12, 12, 16, "4fae54"), _box(6, 11, 0, 10, 14, 16, "3f8e44"), _box(2, 0, 0, 14, 4, 1, "3f8e44"),
		_box(4, 4, 0, 12, 8, 1, "3f8e44"), _box(2, 0, 1, 14, 0.6, 15, "e2574c")]})
	_add("fountain", "Fountain", N, {"use": "music", "boxes": [_box(0, 0, 0, 16, 5, 3, "ffffff", "marble"),
		_box(0, 0, 13, 16, 5, 16, "ffffff", "marble"), _box(0, 0, 3, 3, 5, 13, "ffffff", "marble"), _box(13, 0, 3, 16, 5, 13, "ffffff", "marble"),
		_box(3, 0, 3, 13, 3, 13, "3f9fe0"), _box(6.5, 3, 6.5, 9.5, 11, 9.5, "ffffff", "marble"), _box(4, 11, 4, 12, 12.5, 12, "ffffff", "marble"),
		_box(7, 12.5, 7, 9, 16, 9, "8fd4f5"), _box(4, 5, 7.5, 5, 11, 8.5, "8fd4f5"), _box(11, 5, 7.5, 12, 11, 8.5, "8fd4f5")]})

	# food, just for fun: tap it to eat it
	var plate := _box(2, 0, 2, 14, 1, 14, "f4f4f4")
	_food("apple", "Apple", [_box(5.5, 0, 5.5, 10.5, 5, 10.5, "d9342b"), _box(7.5, 5, 7.5, 8.5, 7, 8.5, "6e4a2c"),
		_box(8.5, 5.5, 7.5, 11, 6.3, 8.5, "4f9a3e")])
	_food("bread", "Bread", [_box(2.5, 0, 5, 13.5, 4, 11, "c98a45"), _box(3, 4, 5.5, 13, 5.5, 10.5, "dca45a"),
		_box(4.5, 5.5, 5.5, 5.5, 5.8, 10.5, "a96d32"), _box(8, 5.5, 5.5, 9, 5.8, 10.5, "a96d32")])
	_food("cake", "Cake", [plate, _box(3, 1, 3, 13, 6, 13, "f2d09a"), _box(3, 6, 3, 13, 8, 13, "f7a8c9"),
		_box(7, 8, 7, 9, 10, 9, "d9342b"), _box(4.5, 8, 4.5, 5.5, 11, 5.5, "ffffff"), _box(4.6, 11, 4.6, 5.4, 12, 5.4, "ffd84a")])
	_food("pizza", "Pizza", [plate, _box(2.5, 1, 2.5, 13.5, 2, 13.5, "d99a4e"), _box(3.5, 2, 3.5, 12.5, 2.6, 12.5, "f6cf58"),
		_box(4.5, 2.6, 4.5, 6.5, 3, 6.5, "c0392b"), _box(9, 2.6, 5, 11, 3, 7, "c0392b"), _box(5.5, 2.6, 9, 7.5, 3, 11, "c0392b"),
		_box(10, 2.6, 10, 11.5, 3, 11.5, "4f9a3e")])
	_food("burger", "Burger", [plate, _box(4, 1, 4, 12, 3, 12, "d9984c"), _box(3.5, 3, 3.5, 12.5, 4, 12.5, "62b045"),
		_box(4, 4, 4, 12, 6, 12, "6e3f28"), _box(3.8, 6, 3.8, 12.2, 6.7, 12.2, "f7c531"), _box(4, 6.7, 4, 12, 9.5, 12, "e0a355")])
	_food("melon", "Watermelon slice", [_box(2, 0, 6, 14, 1.5, 10, "3f8f3a"), _box(2.5, 1.5, 6, 13.5, 2.5, 10, "e8f5d8"),
		_box(3, 2.5, 6, 13, 5, 10, "ef5058"), _box(5, 5, 6, 11, 7, 10, "ef5058"), _box(6, 4, 10, 6.8, 4.8, 10.2, "222222"),
		_box(9, 3.5, 10, 9.8, 4.3, 10.2, "222222")])
	_food("cookie", "Cookie", [_box(4.5, 0, 4.5, 11.5, 1.6, 11.5, "cf9552"), _box(6, 1.6, 6, 7, 2, 7, "4a2d1c"),
		_box(9, 1.6, 7, 10, 2, 8, "4a2d1c"), _box(7, 1.6, 9.5, 8, 2, 10.5, "4a2d1c")])
	_food("ice_cream", "Ice cream", [_box(6.5, 0, 6.5, 9.5, 3, 9.5, "d9a455"), _box(5.8, 3, 5.8, 10.2, 6, 10.2, "d9a455"),
		_box(5, 6, 5, 11, 10, 11, "f7a8c9"), _box(6, 10, 6, 10, 13, 10, "fff1d6"), _box(7.3, 13, 7.3, 8.7, 14.4, 8.7, "d9342b")])

	var G := "Fun"
	_add("tnt", "TNT", G, {"tile": ["tnt_side", "tnt_top", "tnt_top"], "use": "tnt"})
	_add("mega_tnt", "Mega TNT", G, {"tile": ["tnt_side", "tnt_top", "tnt_top"], "tint": "c79bff", "use": "tnt"})
	_add("bounce", "Bounce pad", G, {"tile": ["metal", "pad", "metal"], "tint": "58e070"})
	_add("super_bounce", "Super bounce", G, {"tile": ["metal", "pad", "metal"], "tint": "ff62c8"})
	_add("speed", "Speed pad", G, {"tile": ["metal", "pad", "metal"], "tint": "4ac8ff"})
	for d: Array in [["door", "Wood door", "c8965a", "8a5d38"], ["door_white", "White door", "f6f6f6", "b9c4cf"], ["door_red", "Red door", "d0483f", "8f2f2a"],
			["door_dark", "Dark wood door", "6f4a30", "4f3322"], ["door_black", "Black door", "33353c", "1f2025"]]:
		_add(d[0], d[1], G, {"ext": Vector3i(0, 1, 0), "tall": true, "use": "swap:" + d[0] + "_open", "boxes": [
			_box(0, 0, 6.5, 16, 32, 9.5, d[2]), _box(3, 18, 6.2, 13, 28, 9.8, d[3]), _box(3, 4, 6.2, 13, 14, 9.8, d[3]),
			_box(13, 15, 5.7, 14.5, 16.5, 10.3, "ffd257")]})
		_add(d[0] + "_open", d[1], "", {"ext": Vector3i(0, 1, 0), "tall": true, "use": "swap:" + d[0], "boxes": [
			_box(0, 0, 0, 3, 32, 16, d[2]), _box(-0.3, 18, 3, 3.3, 28, 13, d[3]), _box(-0.3, 4, 3, 3.3, 14, 13, d[3]),
			_box(-0.8, 15, 13, 3.8, 16.5, 14.5, "ffd257")]})
	_add("confetti", "Party box", G, {"tile": "confetti", "use": "confetti"})
	_add("music_box", "Music box", G, {"tile": ["planks", "pad", "planks"], "tint": "d9b0ff", "use": "music"})
	for m: Array in [["cat", "Cat"], ["dog", "Dog"], ["sheep", "Sheep"], ["cow", "Cow"], ["pig", "Pig"],
			["chicken", "Chicken"], ["bunny", "Bunny"], ["penguin", "Penguin"], ["person", "Villager"]]:
		_item("mob_" + m[0], m[1], "Mobs", "mob")
