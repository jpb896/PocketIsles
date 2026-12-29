class_name World
extends Node3D
## Block storage, chunk building on background threads, collision and ray queries.

signal cell_changed(cell: Vector3i)

const W := 256 ## world width and depth in blocks (keep: indices are bit-packed)
const H := 64
const SEA := 20
const FLOOR := 8 ## sea bed height at the edge of the world
const CHUNKS := 1024 ## 16 x 4 x 16
const MAX_JOBS := 3
const MAX_LAMPS := 16

var data := PackedByteArray()
var classic := false ## "Classic quirks": 0.1.1 corners and underwater look
var _sea_underside: MeshInstance3D
var rots: Array[Dictionary] = [] ## per chunk: world index -> rotation (or filler direction)
var lamps: Array[Dictionary] = [] ## per chunk: world index -> true
var edits := {} ## world index -> id | rotation << 8; this is what gets saved
var track := false ## hosting: remember which cells changed, to send to guests
var dirty := {}
var signs := {} ## world index -> text; kept when a sign is removed, so undo restores it
var materials: Array[ShaderMaterial] = [] ## [solid, see-through]
var focus := Vector3(128, 24, 128) ## chunks nearest this point are built first
var ready_ratio := 0.0

var _nodes := {}
var _urgent := {}
var _waiting := {}
var _running := {}
var _done: Array = []
var _lock := Mutex.new()
var _writes: Array = [] ## queued [indices, values, undo batch] processed a slice per frame
var _write_at := 0
var _initial := 1


static func at(x: int, y: int, z: int) -> int:
	return y | (x << 6) | (z << 14)


static func cell_of(i: int) -> Vector3i:
	return Vector3i((i >> 6) & 255, i & 63, i >> 14)


static func chunk_of(i: int) -> int:
	return ((i >> 10) & 15) | ((i >> 18) << 4) | (((i & 63) >> 4) << 8)


static func inside(c: Vector3i) -> bool:
	return c.x >= 0 and c.z >= 0 and c.y >= 0 and c.x < W and c.z < W and c.y < H


func setup(new_data: PackedByteArray, mats: Array[ShaderMaterial]) -> void:
	data = new_data
	materials = mats
	for i in CHUNKS:
		rots.append({})
		lamps.append({})
		_waiting[i] = true
	_initial = CHUNKS
	_build_far_sea()


func load_edits(indices: PackedInt32Array, values: PackedInt32Array) -> void:
	for n in indices.size():
		var i := indices[n]
		if i < 0 or i >= data.size():
			continue
		var v := values[n]
		data[i] = v & 255
		edits[i] = v
		if v >> 8:
			rots[chunk_of(i)][i] = v >> 8
		if BlockDB.light[v & 255]:
			lamps[chunk_of(i)][i] = true


func get_id(x: int, y: int, z: int) -> int:
	if x < 0 or z < 0 or x >= W or z >= W:
		return 4 if y <= SEA else 0
	if y < 0:
		return 4
	return 0 if y >= H else data[y | (x << 6) | (z << 14)]


func id_at(c: Vector3i) -> int:
	return get_id(c.x, c.y, c.z)


func rot_at(c: Vector3i) -> int:
	if not inside(c):
		return 0
	var i := at(c.x, c.y, c.z)
	return rots[chunk_of(i)].get(i, 0)


## Model, collision and outline index for a block that is (or would be) at c.
func shape_for(c: Vector3i, id: int, rot: int) -> int:
	if BlockDB.kind[id] != BlockDB.MODEL:
		return 0
	if BlockDB.joins[id] == 0 or classic:
		return rot & 3
	return BlockDB.shape(id, rot, func(o: Vector3i) -> Array: return [id_at(c + o), rot_at(c + o)])


func shape_at(c: Vector3i) -> int:
	return shape_for(c, id_at(c), rot_at(c))


## Follows the hidden half of a bed or door back to the real block.
func owner_of(c: Vector3i) -> Vector3i:
	return c + BlockDB.DIRS[rot_at(c)] if id_at(c) == BlockDB.FILLER else c


# --- changing blocks ---------------------------------------------------------

## Writes one cell. If `batch` is an Array the old value is added to it for undo.
func write(i: int, value: int, batch: Variant = null) -> void:
	var id := value & 255
	var old := data[i]
	var ck := chunk_of(i)
	var old_value: int = old | (rots[ck].get(i, 0) << 8)
	if old_value == value:
		return
	if batch != null:
		batch.append(i)
		batch.append(old_value)
	data[i] = id
	edits[i] = value
	if track:
		dirty[i] = true
	if value >> 8:
		rots[ck][i] = value >> 8
	else:
		rots[ck].erase(i)
	var c := cell_of(i)
	var reach := 1
	if BlockDB.light[old] or BlockDB.light[id]:
		reach = 8
		if BlockDB.light[id]:
			lamps[ck][i] = true
		else:
			lamps[ck].erase(i)
	var x0 := maxi(c.x - reach, 0) >> 4
	var x1 := mini(c.x + reach, W - 1) >> 4
	var z0 := maxi(c.z - reach, 0) >> 4
	var z1 := mini(c.z + reach, W - 1) >> 4
	for cy in range(maxi(c.y - reach, 0) >> 4, (mini(c.y + reach, H - 1) >> 4) + 1):
		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				_urgent[cx | (cz << 4) | (cy << 8)] = true


func value_at(i: int) -> int:
	return data[i] | (rots[chunk_of(i)].get(i, 0) << 8)


static func clean_sign(text: String) -> String:
	var lines := text.split("\n").slice(0, 4)
	for i in lines.size():
		lines[i] = lines[i].replace("\t", " ").strip_escapes().left(15)
	return "\n".join(lines)


func is_sign(id: int) -> bool:
	return BlockDB.use[id] == "sign"


## The text of every sign still standing, for saving and for guests.
func sign_data() -> Dictionary:
	var out := {}
	for i: int in signs:
		if is_sign(data[i]) and signs[i].strip_edges() != "":
			out[str(i)] = signs[i]
	return out


## Can this block go here? Checks both cells of two-cell items.
func can_place(c: Vector3i, id: int, rot: int) -> bool:
	if not inside(c) or c.y == 0 or not BlockDB.replaceable[id_at(c)]:
		return false
	if BlockDB.needs_support[id] and not _supports(id_at(c + Vector3i.DOWN)):
		return false
	if id == BlockDB.id_of("wall_sign") and not _supports(id_at(c + BlockDB.SIDES[rot & 3])):
		return false
	var e := BlockDB.ext[id]
	if e != Vector3i.ZERO:
		var c2 := c + BlockDB.rotate_offset(e, rot)
		return inside(c2) and BlockDB.replaceable[id_at(c2)] == 1
	return true


func _supports(id: int) -> bool:
	return id == BlockDB.FILLER or (not is_sign(id) and not BlockDB.replaceable[id] and not BlockDB.needs_support[id])


func place(c: Vector3i, id: int, rot: int, batch: Variant) -> void:
	var directional := BlockDB.kind[id] == BlockDB.MODEL
	write(at(c.x, c.y, c.z), id | ((rot << 8) if directional else 0), batch)
	var e := BlockDB.ext[id]
	if e != Vector3i.ZERO:
		var off := BlockDB.rotate_offset(e, rot)
		var c2 := c + off
		write(at(c2.x, c2.y, c2.z), BlockDB.FILLER | (BlockDB.DIRS.find(-off) << 8), batch)
	cell_changed.emit(c)


func remove(c: Vector3i, batch: Variant) -> void:
	c = owner_of(c)
	if not inside(c) or c.y == 0:
		return
	var id := id_at(c)
	if id == 0:
		return
	var e := BlockDB.ext[id]
	if e != Vector3i.ZERO:
		var c2 := c + BlockDB.rotate_offset(e, rot_at(c))
		if id_at(c2) == BlockDB.FILLER:
			_empty(c2, id, batch)
	_empty(c, id, batch)
	cell_changed.emit(c)


## Clears a cell, lets the sea flow in, and pops off plants that stood on it.
func _empty(c: Vector3i, was: int, batch: Variant) -> void:
	var water := BlockDB.id_of("water")
	var fill := 0
	if c.y <= SEA and was != water:
		for d in 6:
			if d != 3 and id_at(c + BlockDB.DIRS[d]) == water:
				fill = water
				break
	write(at(c.x, c.y, c.z), fill, batch)
	var up := c + Vector3i.UP
	var above := id_at(up)
	if above > 1 and BlockDB.needs_support[above]:
		write(at(up.x, up.y, up.z), 0, batch)
	var wall_sign := BlockDB.id_of("wall_sign")
	for k in 4: # signs hanging on this block come down with it
		var n := c - BlockDB.SIDES[k]
		if inside(n) and id_at(n) == wall_sign and rot_at(n) == k:
			write(at(n.x, n.y, n.z), 0, batch)


## Swaps a door, lamp or gate between its two states without moving it.
func swap(c: Vector3i, new_id: int) -> void:
	write(at(c.x, c.y, c.z), new_id | (rot_at(c) << 8))
	cell_changed.emit(c)


## Big changes (explosions, undo) go through here so they never stall a frame.
func queue_removal(cells: Array[Vector3i], batch: Array) -> void:
	_writes.append([cells, null, batch])


func queue_restore(batch: Array) -> void:
	_writes.append([batch, true, null])


func busy_writing() -> bool:
	return not _writes.is_empty()


func finish_writes() -> void:
	while not _writes.is_empty():
		_run_writes(1000000)


func _run_writes(budget_us: int) -> void:
	var start := Time.get_ticks_usec()
	while not _writes.is_empty():
		var job: Array = _writes[0]
		var list: Array = job[0]
		while _write_at < list.size():
			if job[1] == null:
				remove(list[_write_at], job[2])
				_write_at += 1
			else:
				# undo walks backwards so the oldest value of a cell wins
				var k := list.size() - 2 - _write_at
				write(list[k], list[k + 1])
				_write_at += 2
			if _write_at % 16 == 0 and Time.get_ticks_usec() - start > budget_us:
				return
		_writes.pop_front()
		_write_at = 0


# --- chunk building ----------------------------------------------------------

func _process(_dt: float) -> void:
	_run_writes(2500)
	_collect(3000 if ready_ratio >= 1.0 else 12000)
	_dispatch()


func _dispatch() -> void:
	var sent := 0
	while _running.size() < MAX_JOBS and sent < 4:
		var ck := -1
		if not _urgent.is_empty():
			for k: int in _urgent:
				if not _running.has(k):
					ck = k
					break
			if ck >= 0:
				_urgent.erase(ck)
				_waiting.erase(ck)
		if ck < 0 and not _waiting.is_empty():
			var best := INF
			for k: int in _waiting:
				if _running.has(k):
					continue
				var dx := ((k & 15) << 4) + 8 - focus.x
				var dz := (((k >> 4) & 15) << 4) + 8 - focus.z
				var d := dx * dx + dz * dz
				if d < best:
					best = d
					ck = k
			_waiting.erase(ck)
			_initial = _waiting.size()
			ready_ratio = clampf((CHUNKS - _initial) / 420.0, 0.0, 1.0)
		if ck < 0:
			return
		var origin := Vector3i((ck & 15) << 4, (ck >> 8) << 4, ((ck >> 4) & 15) << 4)
		var snap := _snapshot(origin)
		if snap.is_empty():
			_apply(ck, [[], []])
			continue
		sent += 1
		_running[ck] = WorkerThreadPool.add_task(_job.bind(ck, snap, _rots_near(ck), _lamps_near(origin), origin), true)


func _rots_near(ck: int) -> Dictionary:
	var out := rots[ck].duplicate()
	var cx := ck & 15
	var cz := (ck >> 4) & 15
	for n: int in [ck - 1 if cx > 0 else -1, ck + 1 if cx < 15 else -1, ck - 16 if cz > 0 else -1, ck + 16 if cz < 15 else -1]:
		if n >= 0:
			out.merge(rots[n])
	return out


func _job(ck: int, snap: PackedByteArray, r: Dictionary, l: PackedVector3Array, origin: Vector3i) -> void:
	var m := Mesher.new()
	m.classic = classic
	m.build(snap, r, l, origin)
	var out := [ck, m.solid.arrays(), m.clear.arrays()]
	_lock.lock()
	_done.append(out)
	_lock.unlock()


func _collect(budget_us: int) -> void:
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < budget_us:
		_lock.lock()
		var r: Variant = _done.pop_front()
		_lock.unlock()
		if r == null:
			return
		WorkerThreadPool.wait_for_task_completion(_running[r[0]])
		_running.erase(r[0])
		_apply(r[0], [r[1], r[2]])


func _apply(ck: int, parts: Array) -> void:
	var node: MeshInstance3D = _nodes.get(ck)
	if parts[0].is_empty() and parts[1].is_empty():
		if node:
			node.queue_free()
			_nodes.erase(ck)
		return
	if node == null:
		node = MeshInstance3D.new()
		node.position = Vector3((ck & 15) << 4, (ck >> 8) << 4, ((ck >> 4) & 15) << 4)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_nodes[ck] = node
	node.mesh = Mesher.to_mesh(parts, materials)


## Copies a chunk plus a one-block border. Empty result = nothing to draw.
func _snapshot(o: Vector3i) -> PackedByteArray:
	var any := false
	for z in range(o.z, o.z + 16):
		var i := at(o.x, o.y, z)
		for x in 16:
			if data.slice(i, i + 16).count(0) != 16:
				any = true
				break
			i += 64
		if any:
			break
	if not any:
		return PackedByteArray()
	var outside := PackedByteArray()
	for y in range(o.y - 1, o.y + 17):
		outside.append(4 if y <= SEA else 0)
	var snap := PackedByteArray()
	for z in range(o.z - 1, o.z + 17):
		for x in range(o.x - 1, o.x + 17):
			if x < 0 or z < 0 or x >= W or z >= W:
				snap.append_array(outside)
				continue
			var i := (x << 6) | (z << 14)
			if o.y == 0:
				snap.append(4)
				snap.append_array(data.slice(i, i + 17))
			elif o.y + 16 >= H:
				snap.append_array(data.slice(i + o.y - 1, i + H))
				snap.append(0)
			else:
				snap.append_array(data.slice(i + o.y - 1, i + o.y + 17))
	return snap


func _lamps_near(o: Vector3i) -> PackedVector3Array:
	var found: Array = []
	var mid := Vector3(8, 8, 8)
	for cy in range(maxi((o.y >> 4) - 1, 0), mini((o.y >> 4) + 2, H >> 4)):
		for cz in range(maxi((o.z >> 4) - 1, 0), mini((o.z >> 4) + 2, W >> 4)):
			for cx in range(maxi((o.x >> 4) - 1, 0), mini((o.x >> 4) + 2, W >> 4)):
				for i: int in lamps[cx | (cz << 4) | (cy << 8)]:
					var c := cell_of(i)
					var p := Vector3(c - o) + Vector3(0.5, 0.5, 0.5)
					if BlockDB.ext[data[i]] == Vector3i.UP:
						p.y += 1.0
					var q := (p - mid).abs()
					if maxf(q.x, maxf(q.y, q.z)) < 8.0 + Mesher.LIGHT_RADIUS:
						found.append([p.distance_squared_to(mid), p])
	if found.size() > MAX_LAMPS:
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		found.resize(MAX_LAMPS)
	var out := PackedVector3Array()
	for f: Array in found:
		out.append(f[1])
	return out


## Sea and sea bed continuing past the playable area: two draw calls in total.
func _build_far_sea() -> void:
	for layer in 2:
		var s := Mesher.Surface.new()
		var id := BlockDB.id_of("water" if layer else "sand")
		var y := SEA + Mesher.WATER_TOP if layer else FLOOR + 1.0
		var tile := float(BlockDB.tile[id * 6])
		for cz in range(-12, 28):
			for cx in range(-12, 28):
				if cx >= 0 and cz >= 0 and cx < 16 and cz < 16:
					continue
				for k in 4:
					var p: Vector3 = Mesher.CORNERS[2][k]
					s.v.append(Vector3((cx + p.x) * 16.0, y, (cz + p.z) * 16.0))
					s.c.append(Color.WHITE)
					s.uv2.append(Vector2(tile, 0))
				s.uv.append_array([Vector2(0, 0), Vector2(16, 0), Vector2(16, 16), Vector2(0, 16)])
				s.quad(false)
		var node := MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays())
		mesh.surface_set_material(0, materials[layer])
		node.mesh = mesh
		add_child(node)
		if layer:
			_sea_underside = MeshInstance3D.new()
			_sea_underside.mesh = Mesher.to_mesh([s.reversed().arrays()], [materials[1]])
			_sea_underside.visible = not classic
			add_child(_sea_underside)


func shutdown() -> void:
	set_process(false)
	for id: int in _running.values():
		WorkerThreadPool.wait_for_task_completion(id)
	_running.clear()


## Switches the quirks on or off and rebuilds what is on screen.
func set_classic(on: bool) -> void:
	if on == classic:
		return
	classic = on
	_sea_underside.visible = not on
	for k: int in _nodes:
		_urgent[k] = true
	for k: int in _running:
		_urgent[k] = true


func underwater(p: Vector3) -> bool:
	var c := Vector3i(p.floor())
	if id_at(c) != BlockDB.id_of("water"):
		return false
	return p.y - c.y < Mesher.WATER_TOP or id_at(c + Vector3i.UP) == BlockDB.id_of("water")


# --- questions about the world -----------------------------------------------

## Collision boxes touching the given region, six floats per box.
func boxes_in(lo: Vector3, hi: Vector3) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for z in range(floori(lo.z), floori(hi.z) + 1):
		for x in range(floori(lo.x), floori(hi.x) + 1):
			for y in range(floori(lo.y), floori(hi.y) + 1):
				var id := get_id(x, y, z)
				if id == 0:
					continue
				var c := Vector3i(x, y, z)
				if id == BlockDB.FILLER:
					c = owner_of(c)
					id = id_at(c)
				var b: PackedFloat32Array = BlockDB.solids[id][shape_at(c)]
				for k in range(0, b.size(), 6):
					out.append_array([c.x + b[k], c.y + b[k + 1], c.z + b[k + 2], c.x + b[k + 3], c.y + b[k + 4], c.z + b[k + 5]])
	return out


func is_free(lo: Vector3, hi: Vector3) -> bool:
	var b := boxes_in(lo, hi)
	for k in range(0, b.size(), 6):
		if lo.x < b[k + 3] and hi.x > b[k] and lo.y < b[k + 4] and hi.y > b[k + 1] and lo.z < b[k + 5] and hi.z > b[k + 2]:
			return false
	return true


func in_water(p: Vector3) -> bool:
	return get_id(floori(p.x), floori(p.y), floori(p.z)) == BlockDB.id_of("water")


## Top of the walkable surface at or just below p, or -1 if there is a drop.
func ground_below(p: Vector3, depth := 3) -> float:
	var x := floori(p.x)
	var z := floori(p.z)
	var y := floori(p.y + 0.3)
	for i in depth + 1:
		var c := owner_of(Vector3i(x, y - i, z))
		var id := id_at(c)
		if id > 1:
			var b: PackedFloat32Array = BlockDB.solids[id][shape_at(c)]
			if not b.is_empty():
				return c.y + b[4]
	return -1.0


## Walks a ray through the grid. Returns {} or {cell, normal, spot, dist}:
## cell = the block hit, spot = the empty cell in front of it.
func raycast(from: Vector3, dir: Vector3, reach: float, hit_water := false) -> Dictionary:
	var c := Vector3i(from.floor())
	var step := Vector3i(dir.sign())
	var delta := Vector3(INF, INF, INF)
	var next := Vector3(INF, INF, INF)
	for a in 3:
		if absf(dir[a]) > 0.00001:
			delta[a] = absf(1.0 / dir[a])
			next[a] = ((c[a] + (1 if step[a] > 0 else 0)) - from[a]) / dir[a]
	var t := 0.0
	while t <= reach:
		var id := id_at(c) if c.y >= 0 and c.x >= 0 and c.z >= 0 and c.x < W and c.z < W else 0
		if id != 0 and (BlockDB.kind[id] != BlockDB.WATER or hit_water):
			var o := owner_of(c)
			var oid := id_at(o)
			var box: AABB = BlockDB.bounds[oid][shape_at(o)]
			var hit := _ray_box(from - Vector3(o), dir, box)
			if hit.w >= 0.0 and hit.w <= reach:
				var n := Vector3i(roundi(hit.x), roundi(hit.y), roundi(hit.z))
				var inside_cell := Vector3i((from + dir * hit.w - Vector3(n) * 0.01).floor())
				var spot := inside_cell + n
				if BlockDB.replaceable[oid]:
					spot = o
				return {"cell": o, "id": oid, "normal": n, "spot": spot, "dist": hit.w}
		var axis := next.min_axis_index()
		t = next[axis]
		next[axis] += delta[axis]
		c[axis] += step[axis]
	return {}


func _ray_box(from: Vector3, dir: Vector3, box: AABB) -> Vector4:
	var near := -INF
	var far := INF
	var axis := 0
	for a in 3:
		if absf(dir[a]) < 0.00001:
			if from[a] < box.position[a] or from[a] > box.end[a]:
				return Vector4(0, 0, 0, -1)
			continue
		var t0 := (box.position[a] - from[a]) / dir[a]
		var t1 := (box.end[a] - from[a]) / dir[a]
		if minf(t0, t1) > near:
			near = minf(t0, t1)
			axis = a
		far = minf(far, maxf(t0, t1))
	if near > far or far < 0.0 or near < 0.0:
		return Vector4(0, 0, 0, -1)
	var n := Vector3.ZERO
	n[axis] = -signf(dir[axis])
	return Vector4(n.x, n.y, n.z, near)


func draw_stats() -> int:
	return _nodes.size()
