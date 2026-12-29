class_name Mobs
extends Node3D
## Animals and townspeople. Each species is one MultiMesh (one draw call), and the
## legs are animated in the shader. The player's own body uses the same system.

const MAX_MOBS := 80
const SPEED := {"cat": 1.8, "dog": 2.1, "sheep": 1.1, "cow": 0.9, "pig": 1.2, "chicken": 1.3, "bunny": 1.8, "penguin": 0.9, "person": 1.5}
const COATS := {
	"cat": ["ffffff", "ffb46a", "8a8f98", "4a4a52"], "dog": ["ffffff", "d9a066", "8a5f42", "55504c"],
	"sheep": ["ffffff", "ffffff", "8d8580", "ffc9de"], "cow": ["ffffff", "d8a888"], "pig": ["ffffff"],
	"chicken": ["ffffff", "e8b070"], "bunny": ["ffffff", "d8b48c", "a0a0a8"], "penguin": ["ffffff"], "person": ["ffffff", "ffe0c0", "c8e0ff"]}

var world: World
var material: ShaderMaterial
var list: Array[Dictionary] = []
var avatar := {} ## set by the player in third-person view
var others: Array = [] ## bodies of the other players
var watchers: Array = [] ## where they are, so animals near them stay lively
var puppet := false ## a guest's animals only follow the host's
var _next_uid := 1

var _mm := {}
var _frame := 0


func setup(w: World, mat: ShaderMaterial) -> void:
	world = w
	material = mat
	for type: String in SPEED:
		_make(type, MAX_MOBS)
	_make("avatar", Net.MAX_PLAYERS)


func _make(type: String, count: int) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = build_mesh(type, material)
	mm.instance_count = count
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.custom_aabb = AABB(Vector3(-20, -20, -20), Vector3(300, 140, 300))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_mm[type] = mm


func spawn(type: String, pos: Vector3, yaw := -1.0, coat := -1) -> bool:
	if list.size() >= MAX_MOBS or not SPEED.has(type):
		return false
	var a := randf() * TAU if yaw < 0.0 else yaw
	list.append({"uid": _next_uid, "type": type, "pos": pos, "yaw": a, "want": a, "vy": 0.0, "wait": randf() * 3.0, "walk": false,
		"phase": randf() * 6.0, "swing": 0.0, "coat": (randi() if coat < 0 else coat) % COATS[type].size(), "hop": 0.0})
	_next_uid += 1
	return true


func save_data() -> Array:
	var out := []
	for m in list:
		out.append([m.type, snappedf(m.pos.x, 0.01), snappedf(m.pos.y, 0.01), snappedf(m.pos.z, 0.01), snappedf(m.yaw, 0.01), m.coat])
	return out


func load_data(saved: Array) -> void:
	for m: Array in saved:
		spawn(m[0], Vector3(m[1], m[2], m[3]), m[4], int(m[5]))


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_frame += 1
	var counts := {}
	for i in list.size():
		var m := list[i]
		var far: bool = m.pos.distance_squared_to(world.focus) > 2500.0
		for w: Vector3 in watchers:
			far = far and m.pos.distance_squared_to(w) > 2500.0
		if puppet:
			var k := minf(1.0, dt * 14.0)
			m.pos = m.pos.lerp(m.to, k)
			m.yaw = lerp_angle(m.yaw, m.want, k)
		elif not far:
			_think(m, dt)
		elif (i + _frame) % 6 == 0:
			_think(m, minf(dt * 6.0, 0.1))
		_draw(m, counts, Color(COATS[m.type][m.coat]))
	if not avatar.is_empty():
		_draw(avatar, counts, Color.WHITE)
	for body: Dictionary in others:
		_draw(body, counts, Color.WHITE)
	for type: String in _mm:
		_mm[type].visible_instance_count = counts.get(type, 0)


func _draw(m: Dictionary, counts: Dictionary, color: Color) -> void:
	var n: int = counts.get(m.type, 0)
	counts[m.type] = n + 1
	var mm: MultiMesh = _mm[m.type]
	mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, m.yaw), m.pos))
	mm.set_instance_color(n, color)
	mm.set_instance_custom_data(n, Color(m.phase, m.swing, m.get("emote", 0), m.get("etime", 0.0)))


func _think(m: Dictionary, dt: float) -> void:
	m.wait -= dt
	if m.wait <= 0.0:
		m.walk = not m.walk or randf() < 0.3
		m.wait = randf_range(1.5, 5.0)
		if m.walk:
			m.want = m.yaw + randf_range(-1.8, 1.8)
	m.yaw = lerp_angle(m.yaw, m.want, minf(1.0, dt * 6.0))
	var pos: Vector3 = m.pos
	var ground := world.ground_below(pos, 4)
	var wet := world.in_water(pos + Vector3(0, 0.35, 0))
	if m.walk:
		var speed: float = SPEED[m.type]
		var dir := Vector3(sin(m.yaw), 0, cos(m.yaw))
		var ahead := pos + dir * 0.55
		var c := Vector3i(ahead.floor())
		c.y = floori(pos.y + 0.1)
		var id := world.id_at(world.owner_of(c))
		var blocked := false
		if id > 1 and not (BlockDB.solids[id][0] as PackedFloat32Array).is_empty():
			var top := world.ground_below(Vector3(ahead.x, c.y, ahead.z), 0)
			var headroom := world.is_free(Vector3(ahead.x - 0.2, c.y + 1.05, ahead.z - 0.2), Vector3(ahead.x + 0.2, c.y + 1.7, ahead.z + 0.2))
			if BlockDB.tall[id] or not headroom:
				blocked = true
			elif top > pos.y + 0.05 and m.vy <= 0.0 and pos.y - ground < 0.1:
				m.vy = 6.6
			blocked = blocked or (top > pos.y + 0.05)
		elif not wet and world.ground_below(ahead, 3) < 0.0:
			blocked = true
			m.want = m.yaw + PI
		if ahead.x < 2 or ahead.z < 2 or ahead.x > World.W - 2 or ahead.z > World.W - 2:
			blocked = true
			m.want = m.yaw + PI
		if blocked and m.vy <= 0.0:
			m.want = m.yaw + randf_range(1.0, 2.4)
			m.wait = 1.5
		elif not blocked:
			pos += dir * speed * dt
		m.phase = fmod(m.phase + dt * speed * 6.5, TAU)
		m.swing = lerpf(m.swing, 0.7, minf(1.0, dt * 8.0))
		if m.type == "bunny" and m.vy <= 0.0 and pos.y - ground < 0.05:
			m.vy = 3.2
	else:
		m.swing = lerpf(m.swing, 0.0, minf(1.0, dt * 8.0))
	if wet:
		m.vy = lerpf(m.vy, 1.4, minf(1.0, dt * 4.0))
	else:
		m.vy -= 22.0 * dt
	pos.y += m.vy * dt
	if m.vy <= 0.0:
		ground = world.ground_below(Vector3(pos.x, maxf(pos.y, m.pos.y), pos.z), 1)
		if ground >= 0.0 and pos.y < ground:
			pos.y = ground
			m.vy = 0.0
	pos.y = maxf(pos.y, 1.0)
	m.pos = pos


func index_of(uid: int) -> int:
	for i in list.size():
		if list[i].uid == uid:
			return i
	return -1


## Eight numbers per creature, sent to guests.
func net_state() -> PackedFloat32Array:
	var kinds := SPEED.keys()
	var out := PackedFloat32Array()
	for m in list:
		out.append_array([m.uid, kinds.find(m.type), m.pos.x, m.pos.y, m.pos.z, m.yaw, m.phase + 0.0, m.swing + m.coat * 10.0])
	return out


func apply_net(state: PackedFloat32Array) -> void:
	var kinds := SPEED.keys()
	var old := {}
	for m in list:
		old[m.uid] = m
	var fresh: Array[Dictionary] = []
	for k in range(0, state.size() - 7, 8):
		var uid := int(state[k])
		var type: String = kinds[clampi(int(state[k + 1]), 0, kinds.size() - 1)]
		var at := Vector3(state[k + 2], state[k + 3], state[k + 4])
		var coat := int((state[k + 7] + 5.0) / 10.0)
		var m: Dictionary = old.get(uid, {"uid": uid, "pos": at, "yaw": state[k + 5]})
		m.merge({"type": type, "to": at, "want": state[k + 5], "phase": state[k + 6],
			"swing": state[k + 7] - coat * 10.0, "coat": coat % COATS[type].size()}, true)
		fresh.append(m)
	list = fresh


## Nearest animal touched by a ray, as an index into `list`, or -1.
func pick(from: Vector3, dir: Vector3, reach: float) -> int:
	var best := -1
	var best_t := reach
	for i in list.size():
		var h := 1.8 if list[i].type == "person" else 0.9
		var p: Vector3 = list[i].pos + Vector3(0, h * 0.5, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and t < best_t:
			var q := from + dir * t - p
			if Vector2(q.x, q.z).length() < 0.5 and absf(q.y) < h * 0.5 + 0.1:
				best = i
				best_t = t
	return best


func pet(i: int) -> Vector3:
	var m := list[i]
	m.vy = 5.0
	m.walk = false
	m.wait = 1.5
	return m.pos + Vector3(0, 1.1, 0)


func blast(center: Vector3, radius: float) -> void:
	for m in list:
		var away: Vector3 = m.pos - center
		if away.length() < radius * 1.6:
			m.vy = 11.0
			m.want = atan2(away.x, away.z)
			m.walk = true
			m.wait = 3.0


# --- bodies ------------------------------------------------------------------

## Each part: [x0,y0,z0, x1,y1,z1 (sixteenths, centred on x and z), colour, swing].
static func parts(type: String) -> Array:
	var out := []
	var legs := func(x: float, z: float, w: float, h: float, col: String) -> void:
		out.append([-x - w, 0, z - w, -x + w, h, z + w, col, 1])
		out.append([x - w, 0, z - w, x + w, h, z + w, col, -1])
		out.append([-x - w, 0, -z - w, -x + w, h, -z + w, col, -1])
		out.append([x - w, 0, -z - w, x + w, h, -z + w, col, 1])
	match type:
		"cat":
			legs.call(1.8, 3.5, 0.9, 4, "f2f2f2")
			out.append_array([[-2.8, 4, -5, 2.8, 8.5, 5, "ffffff", 0], [-3, 6.5, 4, 3, 12, 9, "ffffff", 0],
				[-2.8, 12, 5, -1, 14, 6.5, "f5b8c4", 0], [1, 12, 5, 2.8, 14, 6.5, "f5b8c4", 0], [-0.7, 7, -9, 0.7, 13, -7.6, "ffffff", 0],
				[-0.7, 7, -8, 0.7, 8.4, -5, "ffffff", 0], [-2, 9, 9, -0.9, 10.2, 9.2, "2b2b30", 0], [0.9, 9, 9, 2, 10.2, 9.2, "2b2b30", 0],
				[-0.6, 7.7, 9, 0.6, 8.6, 9.5, "f58aa0", 0]])
		"dog":
			legs.call(2.2, 4.2, 1.1, 5, "f0e6da")
			out.append_array([[-3.3, 5, -6, 3.3, 10.5, 6, "ffffff", 0], [-3.4, 8.5, 5, 3.4, 15, 10.5, "ffffff", 0],
				[-1.6, 8.8, 10.5, 1.6, 11.2, 13, "f4ece2", 0], [-0.8, 10.4, 13, 0.8, 11.4, 13.4, "2b2b30", 0],
				[-4.6, 10, 6, -3.4, 15, 8.5, "8a5f42", 0], [3.4, 10, 6, 4.6, 15, 8.5, "8a5f42", 0],
				[-0.8, 9, -9, 0.8, 13, -5.6, "ffffff", 0], [-3.5, 8, 5, 3.5, 9.2, 6.2, "e2433b", 0],
				[-2.2, 12, 10.5, -1, 13.4, 10.7, "2b2b30", 0], [1, 12, 10.5, 2.2, 13.4, 10.7, "2b2b30", 0]])
		"sheep":
			legs.call(2.8, 4.2, 1.2, 5, "4b4540")
			out.append_array([[-5, 5, -7, 5, 14, 6, "ffffff", 0], [-2.8, 9, 5, 2.8, 15, 11, "4b4540", 0],
				[-3.2, 13, 5, 3.2, 16.5, 9, "ffffff", 0], [-2.3, 12, 11, -1.1, 13.2, 11.2, "ffffff", 0], [1.1, 12, 11, 2.3, 13.2, 11.2, "ffffff", 0]])
		"cow":
			legs.call(3.2, 6, 1.5, 7, "6b5648")
			out.append_array([[-5.5, 7, -9, 5.5, 17, 8, "f6f3ee", 0], [-5.7, 11, -5, -5.4, 16, 1, "4a3d36", 0], [5.4, 9, -2, 5.7, 14, 5, "4a3d36", 0],
				[-3, 16.9, -6, 3, 17.2, 0, "4a3d36", 0], [-3.6, 12, 7, 3.6, 20, 13, "f6f3ee", 0], [-3.7, 12, 13, 3.7, 15, 14, "f2a9b4", 0],
				[-5, 18, 9, -3.6, 21.5, 10.4, "e8dcc0", 0], [3.6, 18, 9, 5, 21.5, 10.4, "e8dcc0", 0],
				[-3, 17, 13, -1.8, 18.4, 13.2, "2b2b30", 0], [1.8, 17, 13, 3, 18.4, 13.2, "2b2b30", 0]])
		"pig":
			legs.call(2.6, 4.5, 1.3, 4, "e88fa2")
			out.append_array([[-4.6, 4, -7, 4.6, 12, 6, "f5a8b8", 0], [-3.6, 6, 5, 3.6, 13, 11, "f7b4c2", 0], [-1.8, 7.5, 11, 1.8, 10, 12.4, "e88fa2", 0],
				[-3.6, 13, 7, -1.8, 15, 8, "e88fa2", 0], [1.8, 13, 7, 3.6, 15, 8, "e88fa2", 0], [-0.6, 9, -8.6, 0.6, 10.4, -7, "e88fa2", 0],
				[-2.6, 10.5, 11, -1.5, 11.7, 11.2, "2b2b30", 0], [1.5, 10.5, 11, 2.6, 11.7, 11.2, "2b2b30", 0]])
		"chicken":
			out.append_array([[-1.8, 0, -0.5, -0.8, 3, 0.5, "f0a030", 1], [0.8, 0, -0.5, 1.8, 3, 0.5, "f0a030", -1],
				[-2.8, 3, -4, 2.8, 8, 3, "ffffff", 0], [-3.4, 4, -3, -2.8, 7, 2, "eeeae2", 0], [2.8, 4, -3, 3.4, 7, 2, "eeeae2", 0],
				[-1.6, 7, 1.5, 1.6, 12, 4.5, "ffffff", 0], [-0.8, 9, 4.5, 0.8, 10, 6, "f0a030", 0], [-0.5, 12, 1.8, 0.5, 13.4, 4.2, "e2433b", 0],
				[-1.7, 10.2, 3, -1.6, 11, 3.9, "2b2b30", 0], [1.6, 10.2, 3, 1.7, 11, 3.9, "2b2b30", 0], [-1.5, 6, -5.4, 1.5, 10, -4, "ffffff", 0]])
		"bunny":
			legs.call(1.4, 2.2, 0.8, 1.8, "f2ece4")
			out.append_array([[-2.2, 1.6, -3.4, 2.2, 6, 2.6, "ffffff", 0], [-1.9, 4.4, 1.4, 1.9, 8.4, 5, "ffffff", 0],
				[-1.6, 8.4, 2, -0.4, 13, 3, "f7ccd6", 0], [0.4, 8.4, 2, 1.6, 13, 3, "f7ccd6", 0], [-1, 3, -4.6, 1, 5, -3.4, "ffffff", 0],
				[-1.5, 6.2, 5, -0.7, 7.2, 5.1, "2b2b30", 0], [0.7, 6.2, 5, 1.5, 7.2, 5.1, "2b2b30", 0], [-0.4, 5.4, 5, 0.4, 6, 5.3, "f58aa0", 0]])
		"penguin":
			out.append_array([[-2.4, 0, -1, -0.4, 1.2, 3, "f0a030", 1], [0.4, 0, -1, 2.4, 1.2, 3, "f0a030", -1],
				[-3, 1, -2.6, 3, 10, 2.4, "2f3646", 0], [-2.3, 1.2, 2.4, 2.3, 9.4, 2.7, "ffffff", 0], [-2.5, 10, -2.2, 2.5, 14.4, 2.2, "2f3646", 0],
				[-1.8, 10.2, 2.2, 1.8, 13, 2.4, "ffffff", 0], [-0.7, 10.8, 2.4, 0.7, 11.8, 4, "f0a030", 0], [-4, 3, -1.2, -3, 9.5, 1.2, "252b38", -1],
				[3, 3, -1.2, 4, 9.5, 1.2, "252b38", 1], [-1.5, 12, 2.4, -0.7, 12.8, 2.5, "2b2b30", 0], [0.7, 12, 2.4, 1.5, 12.8, 2.5, "2b2b30", 0]])
		"person", "avatar":
			var shirt := "ff9f43" if type == "avatar" else "58a86b"
			var hair := "5a3825" if type == "avatar" else "2f2a2a"
			out.append_array([[-3.8, 0, -2, -0.2, 10, 2, "3f5f9e", 1], [0.2, 0, -2, 3.8, 10, 2, "3f5f9e", -1],
				[-4, 10, -2.2, 4, 20, 2.2, shirt, 0], [-7.2, 10, -1.8, -4, 20, 1.8, "f0c49b", -1], [4, 10, -1.8, 7.2, 20, 1.8, "f0c49b", 1],
				[-3.6, 20, -3.4, 3.6, 27, 3.4, "f0c49b", 0], [-3.9, 25, -3.7, 3.9, 28.2, 3.7, hair, 0], [-3.9, 21, -3.7, 3.9, 25, -1.4, hair, 0],
				[-2.2, 22.8, 3.4, -1, 24.4, 3.6, "2b2b30", 0], [1, 22.8, 3.4, 2.2, 24.4, 3.6, "2b2b30", 0], [-1.4, 21.2, 3.4, 1.4, 21.8, 3.6, "b5574f", 0]])
	return out


static func build_mesh(type: String, mat: Material) -> ArrayMesh:
	var s := Mesher.Surface.new()
	for p: Array in parts(type):
		var lo := Vector3(p[0], p[1], p[2]) / 16.0
		var size := Vector3(p[3], p[4], p[5]) / 16.0 - lo
		var col := Color(p[6])
		for f in 6:
			for k in 4:
				s.v.append(lo + Mesher.CORNERS[f][k] * size)
				s.c.append(col * Mesher.SHADE[f])
				s.uv.append(Vector2(lo.y + size.y, p[7]))
				s.uv2.append(Vector2(lo.z + size.z * 0.5, 0))
			s.quad(false)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays())
	mesh.surface_set_material(0, mat)
	return mesh
