class_name Mesher
extends RefCounted
## Turns one 16x16x16 chunk into (at most) two meshes: solid and see-through.
## Runs on a worker thread, so it only reads the snapshot it was given.

const P := 18 ## chunk edge plus a one-block border for neighbours
const PP := 324
const STEP: Array[int] = [18, -18, 1, -1, 324, -324]
const SHADE: Array[float] = [0.76, 0.76, 1.0, 0.56, 0.87, 0.87]
const AO: Array[float] = [0.56, 0.71, 0.86, 1.0]
const CORNERS := [
	[Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)],
	[Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0, 1), Vector3(0, 0, 0)],
	[Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(0, 1, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 0)],
	[Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 0, 1), Vector3(0, 0, 1)],
	[Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(1, 0, 0)]]
const LIGHT_RADIUS := 7.5
const WATER_TOP := 0.88

static var _ao_off := PackedInt32Array() ## [face*12 + corner*3 + (side, side, diagonal)]


class Surface:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()

	func quad(flip: bool) -> void:
		var n := v.size() - 4
		if flip:
			idx.append_array([n + 1, n + 2, n + 3, n + 1, n + 3, n])
		else:
			idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])

	## The same surface seen from the other side.
	func reversed() -> Surface:
		var out := Surface.new()
		out.v = v
		out.c = c
		out.uv = uv
		out.uv2 = uv2
		for i in range(0, idx.size(), 3):
			out.idx.append_array([idx[i], idx[i + 2], idx[i + 1]])
		return out

	## Adds the back of the quad just made, so water shows from inside too.
	func back_face() -> void:
		var n := idx.size()
		for i: int in [n - 6, n - 3]:
			idx.append_array([idx[i], idx[i + 2], idx[i + 1]])

	func arrays() -> Array:
		if idx.is_empty():
			return []
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_INDEX] = idx
		return a


var solid := Surface.new()
var clear := Surface.new()
var lamps := PackedVector3Array()
var classic := false


static func setup() -> void:
	if not _ao_off.is_empty():
		return
	for f in 6:
		var axes: Array = [[1, 2], [1, 2], [0, 2], [0, 2], [0, 1], [0, 1]][f]
		for k in 4:
			var p: Vector3 = CORNERS[f][k]
			var off: Array[int] = []
			for a: int in axes:
				off.append((1 if p[a] > 0.5 else -1) * [18, 1, 324][a])
			_ao_off.append_array([off[0], off[1], off[0] + off[1]])


func _lamp(p: Vector3) -> float:
	var best := 0.0
	for l in lamps:
		best = maxf(best, 1.0 - p.distance_to(l) / LIGHT_RADIUS)
	return best


## snap: 18^3 block ids. rots: world index -> rotation. origin: chunk corner in blocks.
func build(snap: PackedByteArray, rots: Dictionary, lamp_list: PackedVector3Array, origin: Vector3i) -> void:
	lamps = lamp_list
	var lit := not lamps.is_empty()
	var opq := BlockDB.opaque
	var kinds := BlockDB.kind
	var water := {}
	var base := origin.y | (origin.x << 6) | (origin.z << 14)
	for z in 16:
		for x in 16:
			var i := 1 + (x + 1) * P + (z + 1) * PP - 1
			for y in 16:
				i += 1
				var id := snap[i]
				if id < 2:
					continue
				var k := kinds[id]
				if k == BlockDB.CUBE:
					for f in 6:
						var n := i + STEP[f]
						if opq[snap[n]] == 0:
							_cube_face(solid, snap, n, id, f, Vector3(x, y, z), lit, true)
				elif k == BlockDB.GLASS:
					for f in 6:
						var nid := snap[i + STEP[f]]
						if nid != id and opq[nid] == 0:
							_cube_face(clear, snap, 0, id, f, Vector3(x, y, z), lit, false)
				elif k == BlockDB.WATER:
					var top := snap[i + 1] != id
					if top:
						if not water.has(y):
							var mask := PackedByteArray()
							mask.resize(256)
							water[y] = mask
						water[y][x + z * 16] = 1
					for f: int in [0, 1, 4, 5]:
						var nid := snap[i + STEP[f]]
						if nid != id and opq[nid] == 0 and kinds[nid] != BlockDB.GLASS:
							_water_side(f, Vector3(x, y, z), WATER_TOP if top else 1.0)
				else:
					var cell := base + (y | (x << 6) | (z << 14))
					var shape: int = rots.get(cell, 0) & 3
					if BlockDB.joins[id] != 0 and not classic:
						shape = BlockDB.shape(id, shape, func(o: Vector3i) -> Array:
							return [snap[i + o.x * P + o.z * PP], rots.get(cell + (o.x << 6) + (o.z << 14), 0)])
					model(solid, id, shape, Vector3(x, y, z))
	for y: int in water:
		_water_tops(water[y], y)


func _cube_face(s: Surface, snap: PackedByteArray, n: int, id: int, f: int, at: Vector3, lit: bool, use_ao: bool) -> void:
	var corners: Array = CORNERS[f]
	var opq := BlockDB.opaque
	var col := BlockDB.tint[id] * SHADE[f]
	var g := BlockDB.glow[id]
	if g > 0.0:
		col = BlockDB.tint[id] * (0.85 + SHADE[f] * 0.15)
		use_ao = false
	var layer := float(BlockDB.tile[id * 6 + f])
	var a := [3, 3, 3, 3]
	if use_ao:
		var o := f * 12
		for k in 4:
			var s1 := opq[snap[n + _ao_off[o]]]
			var s2 := opq[snap[n + _ao_off[o + 1]]]
			a[k] = 0 if s1 + s2 == 2 else 3 - s1 - s2 - opq[snap[n + _ao_off[o + 2]]]
			o += 3
	for k in 4:
		var p: Vector3 = at + corners[k]
		s.v.append(p)
		s.c.append(col * AO[a[k]])
		s.uv2.append(Vector2(layer, g if g > 0.0 or not lit else _lamp(p)))
	s.uv.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	s.quad(a[0] + a[2] < a[1] + a[3])


func model(s: Surface, id: int, rot: int, at: Vector3) -> void:
	var here := 0.0
	if not lamps.is_empty():
		here = _lamp(at + Vector3(0.5, 0.5, 0.5))
	for b: Array in BlockDB.models[id][rot]:
		var lo: Vector3 = b[0]
		var size: Vector3 = b[1] - lo
		var glowing: bool = b[4] > 1.0
		var u2 := Vector2(b[3], 2.0 if glowing else here)
		for f in 6:
			if f == 3 and lo.y <= 0.0:
				continue
			var col: Color = b[2] * (1.0 if glowing else SHADE[f])
			for k in 4:
				s.v.append(at + lo + CORNERS[f][k] * size)
				s.c.append(col)
				s.uv2.append(u2)
			var w := size.z if f < 2 else size.x
			var h := size.z if f == 2 or f == 3 else size.y
			s.uv.append_array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
			s.quad(false)


func block(id: int, at := Vector3.ZERO) -> void:
	var k := BlockDB.kind[id]
	if k == BlockDB.MODEL:
		model(solid, id, 0, at)
		return
	var s := solid if k == BlockDB.CUBE else clear
	for f in 6:
		_cube_face(s, PackedByteArray(), 0, id, f, at, false, false)


func _water_side(f: int, at: Vector3, top: float) -> void:
	var id := BlockDB.id_of("water")
	for k in 4:
		var p: Vector3 = CORNERS[f][k]
		p.y *= top
		clear.v.append(at + p)
		clear.c.append(Color(0.8, 0.8, 0.8))
		clear.uv2.append(Vector2(BlockDB.tile[id * 6], 0))
	clear.uv.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	clear.quad(false)
	if not classic:
		clear.back_face()


## Merges neighbouring water tops into big rectangles: open sea is one quad per chunk.
func _water_tops(mask: PackedByteArray, y: int) -> void:
	var layer := float(BlockDB.tile[BlockDB.id_of("water") * 6])
	for z in 16:
		for x in 16:
			if mask[x + z * 16] == 0:
				continue
			var w := 1
			while x + w < 16 and mask[x + w + z * 16] == 1:
				w += 1
			var h := 1
			var ok := true
			while z + h < 16:
				for i in w:
					if mask[x + i + (z + h) * 16] == 0:
						ok = false
						break
				if not ok:
					break
				h += 1
			for j in h:
				for i in w:
					mask[x + i + (z + j) * 16] = 0
			var size := Vector3(w, 1, h)
			var at := Vector3(x, y - 1.0 + WATER_TOP, z)
			for k in 4:
				clear.v.append(at + CORNERS[2][k] * size)
				clear.c.append(Color.WHITE)
				clear.uv2.append(Vector2(layer, 0))
			clear.uv.append_array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
			clear.quad(false)
			if not classic:
				clear.back_face()


static func to_mesh(parts: Array, materials: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for i in parts.size():
		if not parts[i].is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[i])
			mesh.surface_set_material(mesh.get_surface_count() - 1, materials[i])
	return mesh
