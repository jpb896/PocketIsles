class_name Terrain
## Builds the starting landscape from a seed. The same seed always gives the same
## world, so save files only need to store what the player changed.

const TYPES := ["Islands", "Flat", "Snowy peaks"]


## The text players copy and share, for example "Islands:482913".
static func seed_code(type: int, world_seed: int) -> String:
	return "%s:%d" % [TYPES[type], world_seed]


## Reads what was typed in the seed box: a code, a number, any words, or nothing
## (random). Returns {type, seed}; type stays `fallback` unless a code names one.
static func read_seed(text: String, fallback: int) -> Dictionary:
	var type := fallback
	var s := text.strip_edges()
	var colon := s.rfind(":")
	if colon >= 0:
		for i in TYPES.size():
			if TYPES[i].to_lower() == s.left(colon).strip_edges().to_lower():
				type = i
				s = s.substr(colon + 1).strip_edges()
				break
	if s == "":
		return {"type": type, "seed": randi() % 1000000}
	if s.is_valid_int() and s.length() <= 9:
		return {"type": type, "seed": s.to_int()}
	return {"type": type, "seed": s.hash() % 1000000000}


static func generate(type: int, world_seed: int) -> PackedByteArray:
	var W := World.W
	var H := World.H
	var SEA := World.SEA
	var g := BlockDB.id_of("grass")
	var d := BlockDB.id_of("dirt")
	var st := BlockDB.id_of("stone")
	var sa := BlockDB.id_of("sand")
	var wa := BlockDB.id_of("water")
	var sn := BlockDB.id_of("snow")
	var noise := FastNoiseLite.new()
	noise.seed = world_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.011
	noise.fractal_octaves = 4
	var heights := PackedInt32Array()
	heights.resize(W * W)
	var data := PackedByteArray()
	var cache := {}
	var half := W * 0.5
	for z in W:
		for x in W:
			var h := SEA + 2
			if type != 1:
				var dist := Vector2(x - half, z - half).length() / half
				var n := noise.get_noise_2d(x, z)
				var home := maxf(0.0, 1.0 - dist * 2.6)
				var f := n * 20.0 + home * 9.0 - 1.5
				if type == 2:
					f = n * 34.0 + home * 12.0 + 3.0
				if home > 0.35 and type == 0:
					f = lerpf(f, 3.0, minf(1.0, (home - 0.35) * 3.0)) # flat ground to build on
				var edge := clampf((1.0 - dist) * 5.0, 0.0, 1.0)
				h = int(lerpf(World.FLOOR, clampf(SEA + f, World.FLOOR, H - 14), edge))
			heights[x + z * W] = h
			var top := g
			if type != 1 and h <= SEA + 1:
				top = sa
			elif type == 2 and h > SEA + 8:
				top = sn
			elif h > SEA + 14:
				top = st
			var ck := h * 256 + top
			if not cache.has(ck):
				var col := PackedByteArray()
				col.resize(H)
				for y in H:
					if y < h - 3:
						col[y] = st
					elif y < h:
						col[y] = sa if top == sa else (st if top == st else d)
					elif y == h:
						col[y] = top
					elif y <= SEA:
						col[y] = wa
				cache[ck] = col
			data.append_array(cache[ck])
	_decorate(data, heights, type, world_seed)
	return data


static func _decorate(data: PackedByteArray, heights: PackedInt32Array, type: int, world_seed: int) -> void:
	var W := World.W
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 1
	var plants: Array[int] = []
	for k: String in ["flower_red", "flower_yellow", "flower_blue", "flower_pink", "flower_white", "tuft", "tuft", "tuft", "tuft"]:
		plants.append(BlockDB.id_of(k))
	var grass := BlockDB.id_of("grass")
	var sand := BlockDB.id_of("sand")
	for i in (5200 if type != 1 else 1200):
		var x := rng.randi_range(4, W - 5)
		var z := rng.randi_range(4, W - 5)
		var roll := rng.randf()
		var y := heights[x + z * W]
		var ground := data[World.at(x, y, z)]
		var clear_zone := Vector2(x - W * 0.5, z - W * 0.5).length() < 11.0
		var above := World.at(x, y + 1, z)
		if data[above] != 0:
			continue
		if ground == grass:
			if roll < 0.17 and type != 1 and not clear_zone:
				var kind := "pine" if type == 2 else ("cherry" if roll < 0.02 else "oak")
				_stamp(data, x, y + 1, z, tree(kind, rng))
			elif roll > 0.3:
				data[above] = plants[rng.randi() % plants.size()]
		elif ground == sand and y == World.SEA + 1 and roll < 0.05:
			_stamp(data, x, y + 1, z, tree("palm", rng))
		elif type == 2 and roll < 0.12:
			_stamp(data, x, y + 1, z, tree("pine", rng))


static func _stamp(data: PackedByteArray, x: int, y: int, z: int, cells: Array) -> void:
	for c: Array in cells:
		var o: Vector3i = c[0]
		var i := World.at(x + o.x, y + o.y, z + o.z)
		if y + o.y < World.H and BlockDB.replaceable[data[i]] == 1:
			data[i] = c[1]


## A tree as a list of [offset, block id].
static func tree(kind: String, rng: RandomNumberGenerator) -> Array:
	var out := []
	var log_id := BlockDB.id_of("log")
	var leaf := BlockDB.id_of({"oak": "leaves", "pine": "pine_leaves", "palm": "leaves", "cherry": "blossom"}[kind])
	var h := rng.randi_range(4, 6)
	if kind == "pine":
		h = rng.randi_range(6, 8)
	elif kind == "palm":
		h = rng.randi_range(5, 7)
	for y in h:
		out.append([Vector3i(0, y, 0), log_id])
	if kind == "pine":
		for y in range(2, h + 2):
			var r := 2 if (h - y) % 2 == 0 and y < h - 1 else 1
			if y >= h + 1:
				r = 0
			for x in range(-r, r + 1):
				for z in range(-r, r + 1):
					if absi(x) + absi(z) <= r + (1 if r == 2 else 0) and (y >= h or x != 0 or z != 0):
						out.append([Vector3i(x, y, z), leaf])
	elif kind == "palm":
		out.append([Vector3i(0, h, 0), leaf])
		for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			out.append([d + Vector3i(0, h, 0), leaf])
			out.append([d * 2 + Vector3i(0, h, 0), leaf])
			out.append([d * 3 + Vector3i(0, h - 1, 0), leaf])
	else:
		for y in range(h - 2, h + 2):
			var r := 2 if y < h else 1
			for x in range(-r, r + 1):
				for z in range(-r, r + 1):
					if absi(x) == r and absi(z) == r and (r == 1 and y > h or r == 2 and rng.randf() < 0.6):
						continue
					if y >= h or x != 0 or z != 0:
						out.append([Vector3i(x, y, z), leaf])
	return out
