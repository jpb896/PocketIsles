class_name Game
extends Node3D
## One running world: ties together blocks, player, animals, TNT and time of day.

const REACH := 8.0
const UNDO_LIMIT := 80
const FUSE := 2.2

signal message(text: String)
signal collected(key: String)
signal edit_sign(cell: Vector3i)

const EMOTES := ["Wave", "Cheer", "Dance", "Bow"]
const SIGN_RANGE := 24.0
const SIGN_LABELS := 24 ## each shown sign costs a draw call, so only the nearest

var meta := {}
var world := World.new()
var player := Player.new()
var mobs := Mobs.new()
var sfx: Sfx
var time_index := 0
var spin := 0 ## extra quarter turns from the Rotate button
var changed := false
var mined := {} ## item key -> how many have been dug up in this world
var net: Net = null ## set while playing together
var guest := false ## this world mirrors someone else's
var away := false ## hosting, but the host has stepped out
var _others := {} ## peer id -> body shown on screen
var _body := {}
var _sleep_to := 0
var _signs: Array[Label3D] = []
var _signs_in := 0.0
var _said := {} ## peer id -> when they last spoke

var _mats: Array[ShaderMaterial] = []
var _mob_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _sky: Node3D
var _clouds: MeshInstance3D
var _undo: Array = []
var _mined_steps: Array = [] ## [undo batch, item key], so undo takes the count back
var _primed: Array[Dictionary] = []
var _tnt_mesh := {}
var _outline: MeshInstance3D
var _ghost: MeshInstance3D
var _ghost_mat: ShaderMaterial
var _line_mat: StandardMaterial3D
var _ghost_item := -1
var _underwater := false
const SLEEP := 3.0
var sleep_time := -1.0
var _crack: MeshInstance3D
var _crack_meshes: Array[ArrayMesh] = []
var _view := 96.0
var _ghost_shape := 0
var _bursts: Array[CPUParticles3D] = []
var _next_burst := 0

const TIMES := [
	{"name": "Day", "day": "ffffff", "fog": "bfe3f7", "top": "3f8fe0", "cloud": "ffffff", "orb": "fff3b8", "stars": 0.0},
	{"name": "Sunset", "day": "ffc79c", "fog": "ffb98a", "top": "6a5fb5", "cloud": "ffd9c4", "orb": "ff8f4a", "stars": 0.0},
	{"name": "Night", "day": "5a6b9c", "fog": "1c2747", "top": "0a1026", "cloud": "39466e", "orb": "eef2ff", "stars": 1.0}]


func setup(data: Dictionary, block_mats: Array[ShaderMaterial], mob_mat: ShaderMaterial, sounds: Sfx) -> void:
	meta = {"file": data.file, "name": data.name, "type": int(data.type), "seed": int(data.seed),
		"quirks": bool(data.get("quirks", false)),
		"explore": bool(data.get("explore", false)), "hold": float(data.get("hold", 1.0)),
		"cracks": bool(data.get("cracks", false)), "buttons": bool(data.get("buttons", true)),
		"stay": bool(data.get("stay", false)),
		"chat": bool(data.get("chat", true)), "emotes": bool(data.get("emotes", true)),
		"emotes_solo": bool(data.get("emotes_solo", false))}
	guest = bool(data.get("guest", false))
	sfx = sounds
	_mats = block_mats
	_mob_mat = mob_mat
	var fresh := not data.has("cells")
	var saved_mined: Dictionary = data.get("mined", {})
	for k: String in saved_mined:
		if BlockDB.item_by_key.has(k):
			mined[k] = int(saved_mined[k])
	add_child(world)
	world.classic = meta.quirks
	world.setup(Terrain.generate(meta.type, meta.seed), _mats)
	SaveManager.apply(data, world)
	add_child(player)
	player.setup(world)
	player.bounced.connect(func() -> void: sfx.play("boing"))
	add_child(mobs)
	mobs.setup(world, _mob_mat)
	mobs.puppet = guest
	_build_sky()
	_build_preview()
	_build_cracks()
	_build_bursts()
	if fresh:
		player.pos = Vector3(128.5, world.ground_below(Vector3(128.5, World.H - 1, 128.5), World.H) + 0.01, 128.5)
		player.unstick()
		_first_animals()
		changed = true
	else:
		var p: Dictionary = data.get("player", {})
		player.pos = Vector3(p.get("x", 128.5), p.get("y", 40.0), p.get("z", 128.5))
		player.yaw = p.get("yaw", 0.0)
		player.pitch = p.get("pitch", -0.2)
		player.flying = p.get("fly", false)
		player.third_person = p.get("third", false)
		player.unstick()
		mobs.load_data(data.get("mobs", []))
		time_index = int(data.get("time", 0)) % TIMES.size()
	world.focus = player.pos
	set_time(time_index)


func save_data(hotbar: Array, slot: int) -> Dictionary:
	var d := meta.duplicate()
	d["player"] = {"x": player.pos.x, "y": player.pos.y, "z": player.pos.z, "yaw": player.yaw, "pitch": player.pitch,
		"fly": player.flying, "third": player.third_person}
	d["mobs"] = mobs.save_data()
	d["time"] = time_index
	d["hotbar"] = hotbar
	d["slot"] = slot
	d["mined"] = mined.duplicate()
	return d


func _first_animals() -> void:
	var kinds := ["sheep", "sheep", "cow", "pig", "chicken", "chicken", "bunny", "dog", "cat"]
	if meta.type == 2:
		kinds = ["penguin", "penguin", "penguin", "bunny", "sheep", "dog"]
	for k: String in kinds:
		for attempt in 12:
			var x := 128.5 + randi_range(-16, 16)
			var z := 128.5 + randi_range(-16, 16)
			var y := world.ground_below(Vector3(x, World.H - 1, z), World.H)
			if y > World.SEA + 1 and y < World.SEA + 14 and not world.in_water(Vector3(x, y + 0.2, z)):
				mobs.spawn(k, Vector3(x, y, z))
				break


func set_view_distance(d: float) -> void:
	_view = d
	player.camera.far = d
	_sky.scale = Vector3.ONE * d * 0.96
	_apply_atmosphere()


## Lie down, fade out, wake up in the morning (or at night, after a daytime nap).
func sleep(bed: Vector3i) -> void:
	if sleep_time >= 0.0:
		return
	sleep_time = 0.0
	_sleep_to = 0 if time_index > 0 else 2 # decided now, so two sleepers agree
	player.lie(Vector3(bed) + Vector3(0.5, 0.85, 0.5))


func is_sleeping() -> bool:
	return sleep_time >= 0.0


## How dark the screen is while sleeping, 0 to 1.
func sleep_fade() -> float:
	if sleep_time < 0.0:
		return 0.0
	return clampf((SLEEP * 0.5 - absf(sleep_time - SLEEP * 0.5) - 0.3) / 0.8, 0.0, 1.0)


func _run_sleep(dt: float) -> void:
	if sleep_time < 0.0:
		return
	var before := sleep_time
	sleep_time += dt
	if before < SLEEP * 0.5 and sleep_time >= SLEEP * 0.5:
		change_time(_sleep_to)
		message.emit("Good morning!" if _sleep_to == 0 else "Good evening!")
	if sleep_time >= SLEEP:
		sleep_time = -1.0
		player.lying = null


func set_time(i: int) -> void:
	time_index = i
	_apply_atmosphere()


## A player changing the time, as opposed to set_time which only draws it.
func change_time(i: int) -> void:
	if guest:
		net.ask("time", [i])
	else:
		set_time(i)
		changed = true


func set_quirks(on: bool) -> void:
	meta.quirks = on
	world.set_classic(on)
	player.unstick()
	changed = true


func is_underwater() -> bool:
	return _underwater


## Sky, daylight and fog, which close in and turn blue under water.
func _apply_atmosphere() -> void:
	var t: Dictionary = TIMES[time_index]
	var fog := Color(t.fog)
	var top := Color(t.top)
	var fog_end := _view
	if _underwater:
		fog = Color("1f6fb0") * Color(t.day)
		top = fog
		fog_end = 26.0
	for m in [_mats[0], _mats[1], _mob_mat, _ghost_mat]:
		m.set_shader_parameter("day", Color(t.day))
		m.set_shader_parameter("fog_color", fog)
		m.set_shader_parameter("fog_end", fog_end)
	_sky_mat.set_shader_parameter("fog_color", fog)
	_sky_mat.set_shader_parameter("sky_top", top)
	_sky_mat.set_shader_parameter("cloud", fog if _underwater else Color(t.cloud))
	_sky_mat.set_shader_parameter("orb", fog if _underwater else Color(t.orb))
	_sky_mat.set_shader_parameter("stars", 0.0 if _underwater else t.stars)


func _process(dt: float) -> void:
	_body = player.body_state(dt)
	mobs.avatar = _body if (player.third_person or player.emote) and player.lying == null and not away else {}
	_signs_in -= dt
	if _signs_in <= 0.0:
		_signs_in = 0.2
		_update_signs()
	_move_others(dt)
	_sky.position = player.camera.position
	_clouds.rotation.y += dt * 0.004
	_run_fuses(dt)
	if not away:
		_run_sleep(dt)
	var under := not world.classic and world.underwater(player.camera.position)
	if under != _underwater:
		_underwater = under
		_apply_atmosphere()


# --- player actions ----------------------------------------------------------

func center_ray() -> Array:
	var cam := player.camera
	var dir := -cam.global_basis.z
	return [cam.position, dir]


func screen_ray(p: Vector2) -> Array:
	return [player.camera.position, player.camera.project_ray_normal(p)]


func aim(ray: Array, water := false) -> Dictionary:
	var extra := 0.0
	var from: Vector3 = ray[0]
	if player.third_person:
		# start level with the player so nothing behind them is picked
		extra = maxf(0.0, (player.pos + Vector3(0, 1.4, 0) - from).dot(ray[1]) - 0.5)
	return world.raycast(from + ray[1] * extra, ray[1], REACH, water)


func rotation_for(_item: Dictionary) -> int:
	return posmod(roundi(player.yaw / (PI * 0.5)) + spin, 4)


func place(item: Dictionary, ray: Array) -> bool:
	if meta.explore or item.is_empty():
		return false
	var hit := aim(ray)
	if hit.is_empty():
		return false
	var spot: Vector3i = hit.spot
	var rot := rotation_for(item)
	if item.key == "sign":
		var side: Array = _sign_side(hit, rot)
		item = side[0]
		rot = side[1]
	if guest:
		if item.type == "block" and not (world.can_place(spot, item.id, rot) and _clear_of_player(spot, item.id, rot)):
			return false
		net.ask("place", [item.key, spot, rot, player.yaw])
		sfx.play("pop" if item.type == "mob" else "place", randf_range(0.9, 1.1))
		if item.type == "block" and world.is_sign(item.id):
			set_sign(spot, "", false)
			edit_sign.emit(spot)
		return true
	if not _place_at(item, spot, rot, player.yaw, true):
		return false
	if item.type == "block" and world.is_sign(item.id):
		edit_sign.emit(spot)
	return true


## The sign item and facing for this hit: hung on a wall, or standing on a post.
func _sign_side(hit: Dictionary, rot: int) -> Array:
	var normal: Vector3i = hit.normal
	if normal.y == 0 and hit.spot != hit.cell:
		return [_wall_sign(), BlockDB.SIDES.find(-normal)]
	return [BlockDB.item_by_key["sign"], rot]


static func _wall_sign() -> Dictionary:
	return {"key": "wall_sign", "type": "block", "id": BlockDB.id_of("wall_sign"), "index": -2}


## `mine` is false when a guest is building: no undo step, sound or message here.
func _place_at(item: Dictionary, spot: Vector3i, rot: int, facing: float, mine: bool) -> bool:
	if item.type == "mob":
		if not World.inside(spot):
			return false
		var at := Vector3(spot) + Vector3(0.5, 0.02, 0.5)
		if not mobs.spawn(item.key.trim_prefix("mob_"), at, facing):
			if mine:
				message.emit("That's the limit of %d creatures in one world" % Mobs.MAX_MOBS)
			return false
		_after_place("pop", mine)
		return true
	if item.type == "tree":
		return _plant(item, spot, mine)
	if not world.can_place(spot, item.id, rot):
		if spot.y >= World.H and mine:
			message.emit("This is the height limit")
		return false
	if not _clear_of_player(spot, item.id, rot):
		return false
	var batch := []
	world.place(spot, item.id, rot, batch)
	if world.is_sign(item.id):
		set_sign(spot, "") # a new sign starts blank
	if mine:
		_remember(batch)
	player.unstick()
	_after_place("place", mine)
	return true


## Whether any player is standing in this space.
func _occupied(lo: Vector3, hi: Vector3) -> bool:
	if not away and player.body_overlaps(lo, hi):
		return true
	for o: Dictionary in _others.values():
		var p: Vector3 = o.to
		if p.x - Player.HALF < hi.x and p.x + Player.HALF > lo.x and p.z - Player.HALF < hi.z \
				and p.z + Player.HALF > lo.z and p.y < hi.y and p.y + Player.HEIGHT > lo.y:
			return true
	return false


func _clear_of_player(spot: Vector3i, id: int, rot: int) -> bool:
	var b: PackedFloat32Array = BlockDB.solids[id][world.shape_for(spot, id, rot)]
	for k in range(0, b.size(), 6):
		if _occupied(Vector3(spot) + Vector3(b[k], b[k + 1], b[k + 2]), Vector3(spot) + Vector3(b[k + 3], b[k + 4], b[k + 5])):
			return false
	return true


func _plant(item: Dictionary, spot: Vector3i, mine: bool) -> bool:
	if not World.inside(spot) or _occupied(Vector3(spot), Vector3(spot) + Vector3(1, 6, 1)):
		return false
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var batch := []
	for c: Array in Terrain.tree(item.key.trim_prefix("tree_"), rng):
		var p: Vector3i = spot + c[0]
		if World.inside(p) and BlockDB.replaceable[world.id_at(p)] and _clear_of_player(p, c[1], 0):
			world.write(World.at(p.x, p.y, p.z), c[1], batch)
	if batch.is_empty():
		return false
	if mine:
		_remember(batch)
	_after_place("place", mine)
	return true


func _after_place(sound: String, mine: bool) -> void:
	if mine:
		sfx.play(sound, randf_range(0.9, 1.1))
	changed = true


func erase(ray: Array, item: Dictionary) -> bool:
	if meta.explore:
		return false
	var water: bool = item.get("key", "") == "water"
	var hit := aim(ray, water)
	var i := mobs.pick(ray[0], ray[1], minf(hit.get("dist", REACH), REACH) + (5.0 if player.third_person else 0.0))
	if i >= 0:
		burst(mobs.list[i].pos + Vector3(0, 0.5, 0), Color.WHITE, 10)
		if guest:
			net.ask("unmob", [mobs.list[i].uid])
		else:
			mobs.list.remove_at(i)
			changed = true
		sfx.play("pop")
		return true
	if hit.is_empty() or hit.cell.y == 0:
		return false
	burst(Vector3(hit.cell) + Vector3(0.5, 0.5, 0.5), _color_of(hit.id), 8)
	if guest:
		net.ask("erase", [hit.cell])
	else:
		var batch := []
		world.remove(hit.cell, batch)
		_remember(batch)
		_collect(BlockDB.item_for(hit.id), batch)
		changed = true
	sfx.play("break", randf_range(0.9, 1.15))
	return true


func _collect(key: String, batch: Array) -> void:
	if key == "" or batch.is_empty():
		return
	mined[key] = mined.get(key, 0) + 1
	_mined_steps.append([batch, key])
	if _mined_steps.size() > UNDO_LIMIT:
		_mined_steps.pop_front()
	collected.emit(key)


func _uncollect(batch: Array) -> void:
	for i in range(_mined_steps.size() - 1, -1, -1):
		if is_same(_mined_steps[i][0], batch):
			var key: String = _mined_steps[i][1]
			_mined_steps.remove_at(i)
			if mined.has(key):
				mined[key] -= 1
				if mined[key] <= 0:
					mined.erase(key)


func _color_of(id: int) -> Color:
	if BlockDB.kind[id] == BlockDB.MODEL:
		var b: Array = BlockDB.models[id][0][0]
		return b[2] * _tile_color(b[3])
	return BlockDB.tint[id] * _tile_color(BlockDB.tile[id * 6])


func _tile_color(layer: int) -> Color:
	var c := TileFactory._pixel(TileFactory.NAMES[layer], 6, 9, 0.5, 0.4)
	c.a = 1.0
	return c


## Doors, lamps, seats, TNT, pets... Returns false if there was nothing to use.
func use(ray: Array) -> bool:
	var hit := aim(ray)
	var i := mobs.pick(ray[0], ray[1], minf(hit.get("dist", REACH), REACH) + (5.0 if player.third_person else 0.0))
	if i >= 0:
		if guest:
			net.ask("pet", [mobs.list[i].uid])
			burst(mobs.list[i].pos + Vector3(0, 1.1, 0), Color("ff6b8a"), 6)
		else:
			burst(mobs.pet(i), Color("ff6b8a"), 6)
		sfx.play("pop", 1.3)
		return true
	if hit.is_empty():
		return false
	var c: Vector3i = hit.cell
	var action := BlockDB.use[hit.id]
	if action == "sign":
		if not meta.explore: # in Explore signs are just for reading
			edit_sign.emit(c)
		return true
	if action.begins_with("swap:"):
		if guest:
			net.ask("use", [c])
		else:
			world.swap(c, BlockDB.id_of(action.trim_prefix("swap:")))
			player.unstick()
			changed = true
		sfx.play("door")
		return true
	match action:
		"tnt":
			if meta.explore:
				message.emit("TNT is off in Explore")
				return true
			if guest:
				net.ask("use", [c])
				sfx.play("fuse")
			else:
				var batch := []
				_remember(batch)
				ignite(c, batch, FUSE)
			return true
		"sit":
			var b: PackedFloat32Array = BlockDB.solids[hit.id][world.rot_at(c)]
			player.sit(Vector3(c.x + 0.5, c.y + b[4], c.z + 0.5), world.rot_at(c) * PI * 0.5 + PI)
			return true
		"sleep":
			sleep(world.owner_of(c))
			return true
		"music":
			_effect("music", c)
			_share("music", c)
			return true
		"eat":
			burst(Vector3(c) + Vector3(0.5, 0.3, 0.5), _color_of(hit.id), 8)
			sfx.play("pop", 0.8)
			message.emit("Yum!")
			if meta.explore: # in Explore the food stays for next time
				pass
			elif guest:
				net.ask("use", [c])
			else:
				var bite := []
				world.remove(c, bite)
				_remember(bite)
				changed = true
			return true
		"confetti":
			_effect("confetti", c)
			_share("confetti", c)
			return true
	return false


## Speakers and party poppers, which everyone should see and hear.
func _effect(kind: String, c: Vector3i) -> void:
	if away:
		return
	if kind == "music":
		burst(Vector3(c) + Vector3(0.5, 1.2, 0.5), Color("b98cff"), 8)
	else:
		for col: String in ["ff5a5a", "ffd84a", "4dd68a", "4aa8ff", "d98cff"]:
			burst(Vector3(c) + Vector3(0.5, 1.2, 0.5), Color(col), 12)
		sfx.play("pop")
	sfx.tune()


func _share(kind: String, c: Vector3i) -> void:
	if guest:
		net.ask("fx", [kind, c])
	elif net:
		net.tell_all(&"_s_event", [kind, [c]])


## Explore is for trying out builds: nothing can be placed, broken or blown up.
func set_explore(on: bool) -> bool:
	if guest:
		message.emit("Only the host can switch Explore")
		return false
	if on and not _primed.is_empty():
		message.emit("Wait for the TNT first")
		return false
	meta.explore = on
	changed = true
	return true


## True when tapping this should build against it instead of using it. Only with
## the Build button off, a block or tree in hand, and furniture or a seat tapped.
func builds_on(item: Dictionary, ray: Array) -> bool:
	if meta.buttons or meta.explore or item.is_empty() or item.type == "mob":
		return false
	var hit := aim(ray)
	if hit.is_empty() or mobs.pick(ray[0], ray[1], minf(hit.dist, REACH)) >= 0:
		return false
	var key := BlockDB.item_for(hit.id)
	if BlockDB.use[hit.id] == "sign":
		return false
	return BlockDB.use[hit.id] == "sit" or (key != "" and BlockDB.item_by_key[key].cat == "Furniture")


## What holding a finger here would break: {} or {id, cell}; cell is null for a creature.
func dig_target(ray: Array, item: Dictionary) -> Dictionary:
	if meta.explore:
		return {}
	var hit := aim(ray, item.get("key", "") == "water")
	var i := mobs.pick(ray[0], ray[1], minf(hit.get("dist", REACH), REACH) + (5.0 if player.third_person else 0.0))
	if i >= 0:
		return {"id": "mob%d" % i, "cell": null}
	if hit.is_empty() or hit.cell.y == 0:
		return {}
	return {"id": hit.cell, "cell": hit.cell}


## Outlines the block being held and, if asked, cracks it. progress runs 0 to 1.
func show_digging(cell: Variant, progress: float) -> void:
	_crack.visible = false
	if cell == null:
		return
	var box: AABB = BlockDB.bounds[world.id_at(cell)][world.shape_at(cell)]
	_ghost.visible = false
	_outline.visible = true
	_outline.transform = Transform3D(Basis.from_scale(box.size), Vector3(cell) + box.position)
	_line_mat.albedo_color = Color.WHITE
	if not meta.cracks:
		return
	_crack.visible = true
	_crack.mesh = _crack_meshes[clampi(int(progress * 4.0), 0, 3)]
	_crack.transform = Transform3D(Basis.from_scale(box.size * 1.006), Vector3(cell) + box.position - box.size * 0.003)


func _build_cracks() -> void:
	for stage in 4:
		var s := Mesher.Surface.new()
		var layer := float(TileFactory.layer("crack%d" % (stage + 1)))
		for f in 6:
			for k in 4:
				s.v.append(Mesher.CORNERS[f][k])
				s.c.append(Color.WHITE)
				s.uv2.append(Vector2(layer, 0))
			s.uv.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
			s.quad(false)
		_crack_meshes.append(Mesher.to_mesh([s.arrays()], [_mats[1]]))
	_crack = MeshInstance3D.new()
	_crack.visible = false
	add_child(_crack)


# --- undo --------------------------------------------------------------------

func _remember(batch: Array) -> void:
	_undo.append(batch)
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()


func undo() -> bool:
	if guest:
		message.emit("Only the host can undo")
		return false
	if meta.explore or world.busy_writing():
		return false
	if _undo.is_empty():
		message.emit("Nothing to undo")
		return false
	var batch: Array = _undo.pop_back()
	_uncollect(batch)
	for k in range(_primed.size() - 1, -1, -1): # also puts out fuses lit by that step
		if is_same(_primed[k].batch, batch):
			_primed[k].node.queue_free()
			_primed.remove_at(k)
	world.queue_restore(batch)
	if batch.size() < 400:
		world.finish_writes()
	player.unstick()
	sfx.play("tap")
	changed = true
	return true


# --- TNT ---------------------------------------------------------------------

func ignite(c: Vector3i, batch: Array, fuse: float) -> void:
	var id := world.id_at(c)
	if BlockDB.use[id] != "tnt":
		return
	world.write(World.at(c.x, c.y, c.z), 0, batch)
	_show_fuse(c, id, fuse, batch)
	if net:
		net.tell_all(&"_s_event", ["fuse", [c, id, fuse]])
	changed = true


## The flashing block that stands in for lit TNT.
func _show_fuse(c: Vector3i, id: int, fuse: float, batch: Array) -> void:
	if not _tnt_mesh.has(id):
		var m := Mesher.new()
		m.block(id, Vector3(-0.5, -0.5, -0.5))
		_tnt_mesh[id] = Mesher.to_mesh([m.solid.arrays(), []], _mats)
	var node := MeshInstance3D.new()
	node.mesh = _tnt_mesh[id]
	node.position = Vector3(c) + Vector3(0.5, 0.5, 0.5)
	add_child(node)
	_primed.append({"cell": c, "left": fuse, "power": 7 if BlockDB.keys[id] == "mega_tnt" else 4, "node": node, "batch": batch})
	if fuse > 1.0:
		sfx.play("fuse")


func _run_fuses(dt: float) -> void:
	var boomed := false
	for k in range(_primed.size() - 1, -1, -1):
		var p := _primed[k]
		p.left -= dt
		p.node.scale = Vector3.ONE * (1.02 + 0.08 * absf(sin(p.left * 9.0)))
		# one explosion per frame, and never while the last crater is still being dug
		if guest: # the host does the exploding
			if p.left <= 0.0:
				p.node.queue_free()
				_primed.remove_at(k)
		elif p.left <= 0.0 and not boomed and not world.busy_writing():
			boomed = true
			_primed.remove_at(k)
			p.node.queue_free()
			_explode(p)


func _explode(p: Dictionary) -> void:
	var r: int = p.power
	var c: Vector3i = p.cell
	var found: Array = []
	for z in range(-r, r + 1):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var d := Vector3(x, y, z).length()
				if d > r or d > r - 1.2 and randf() < 0.45:
					continue
				var q := c + Vector3i(x, y, z)
				if q.y < 1 or not World.inside(q):
					continue
				var id := world.id_at(q)
				if id == 0 or BlockDB.kind[id] == BlockDB.WATER:
					continue
				if BlockDB.use[id] == "tnt":
					ignite(q, p.batch, randf_range(0.15, 0.6))
				else:
					found.append([d, q])
	# outside first, so the sea can flow inwards
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var cells: Array[Vector3i] = []
	for f: Array in found:
		cells.append(f[1])
	world.queue_removal(cells, p.batch)
	mobs.blast(Vector3(c) + Vector3(0.5, 0.5, 0.5), r)
	_blast_effects(c, r)
	if net:
		net.tell_all(&"_s_event", ["boom", [c, r]])


## Sparks, noise, and being thrown about.
func _blast_effects(c: Vector3i, r: int) -> void:
	if away:
		return
	var at := Vector3(c) + Vector3(0.5, 0.5, 0.5)
	burst(at, Color("ffb347"), 24, r * 2.2)
	burst(at, Color("6b6b70"), 24, r * 1.6)
	sfx.play("boom", 0.75 if r > 5 else 1.0)
	var away_from := player.pos + Vector3(0, 1, 0) - at
	if away_from.length() < r * 2.0:
		player.shake = 1.0
		if not player.flying:
			player.seated = false
			player.vel += away_from.normalized() * (r * 2.0 - away_from.length()) * 2.0 + Vector3(0, 5, 0)
	else:
		player.shake = maxf(player.shake, clampf(1.0 - away_from.length() / 50.0, 0.0, 0.6))


# --- playing together --------------------------------------------------------

func body() -> Dictionary:
	if _body.is_empty():
		_body = player.body_state(0.0)
	return _body


## Host: do what a guest asked for, after checking it makes sense.
func guest_action(peer: int, action: String, args: Array) -> void:
	var cell := Vector3i.ZERO
	if action in ["erase", "use"]:
		if args.size() != 1 or not args[0] is Vector3i or not World.inside(args[0]):
			return
		cell = args[0]
		if world.id_at(cell) == 0:
			return
	match action:
		"say":
			var now := Time.get_ticks_msec()
			if meta.chat and args.size() == 1 and args[0] is String and now - int(_said.get(peer, -1000)) >= 500:
				_said[peer] = now
				net.post(net.peers[peer].name, args[0])
		"sign":
			if not meta.explore and args.size() == 2 and args[0] is Vector3i and args[1] is String \
					and World.inside(args[0]) and world.is_sign(world.id_at(args[0])):
				set_sign(args[0], args[1])
		"place":
			if args.size() == 4 and args[0] is String and args[0] == "wall_sign":
				if not meta.explore and args[1] is Vector3i and args[2] is int:
					_place_at(_wall_sign(), args[1], posmod(args[2], 4), 0.0, false)
				return
			if meta.explore or args.size() != 4 or not args[0] is String or not args[1] is Vector3i \
					or not args[2] is int or not args[3] is float or not BlockDB.item_by_key.has(args[0]):
				return
			_place_at(BlockDB.item_by_key[args[0]], args[1], posmod(args[2], 4), args[3], false)
		"erase":
			if meta.explore or cell.y == 0:
				return
			var key := BlockDB.item_for(world.id_at(cell))
			world.remove(cell, [])
			changed = true
			if key != "":
				net.tell(peer, &"_s_event", ["got", [key]])
		"use":
			var what: String = BlockDB.use[world.id_at(cell)]
			if what.begins_with("swap:"):
				world.swap(cell, BlockDB.id_of(what.trim_prefix("swap:")))
				player.unstick()
				changed = true
			elif what == "tnt" and not meta.explore:
				ignite(cell, [], FUSE)
			elif what == "eat" and not meta.explore:
				world.remove(cell, [])
				changed = true
		"pet", "unmob":
			if args.size() != 1 or not args[0] is int:
				return
			var i := mobs.index_of(args[0])
			if i < 0:
				return
			if action == "pet":
				mobs.pet(i)
			elif not meta.explore:
				mobs.list.remove_at(i)
				changed = true
		"time":
			if args.size() == 1 and args[0] is int and args[0] >= 0 and args[0] < TIMES.size():
				change_time(args[0])
		"fx":
			if args.size() == 2 and args[0] in ["music", "confetti"] and args[1] is Vector3i:
				_effect(args[0], args[1])
				net.tell_all(&"_s_event", [args[0], [args[1]]], peer)


# --- signs, chat and emotes --------------------------------------------------

func sign_text(c: Vector3i) -> String:
	return world.signs.get(World.at(c.x, c.y, c.z), "")


## Writes a sign. `share` sends it on to the other players.
func set_sign(c: Vector3i, text: String, share := true) -> void:
	text = World.clean_sign(text)
	world.signs[World.at(c.x, c.y, c.z)] = text
	_signs_in = 0.0
	if guest:
		if share:
			net.ask("sign", [c, text])
	else:
		changed = true
		if net and share:
			net.tell_all(&"_s_event", ["sign", [c, text]])


## Text is only drawn for the signs closest to the camera.
func _update_signs() -> void:
	var found: Array = []
	if not away:
		var eye := player.camera.position
		for i: int in world.signs:
			if world.signs[i].strip_edges() == "" or not world.is_sign(world.data[i]):
				continue
			var d := eye.distance_squared_to(Vector3(World.cell_of(i)) + Vector3(0.5, 0.5, 0.5))
			if d < SIGN_RANGE * SIGN_RANGE:
				found.append([d, i])
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		found.resize(mini(found.size(), SIGN_LABELS))
	while _signs.size() < found.size():
		var label := Label3D.new()
		label.double_sided = false
		label.outline_size = 0
		label.font_size = 32
		label.line_spacing = -6.0
		label.modulate = Color("2a1a0c")
		add_child(label)
		_signs.append(label)
	for n in _signs.size():
		var label := _signs[n]
		label.visible = n < found.size()
		if not label.visible:
			continue
		var i: int = found[n][1]
		var c := World.cell_of(i)
		var turn := world.rot_at(c) * PI * 0.5
		var front := Basis(Vector3.UP, turn) * Vector3(0, 0, 1)
		var wall := world.data[i] == BlockDB.id_of("wall_sign")
		label.position = Vector3(c) + Vector3(0.5, 0.5 if wall else 0.75, 0.5) + front * (-0.4 if wall else 0.07)
		label.rotation.y = turn
		if label.text != world.signs[i]:
			label.text = world.signs[i]
			var wide := ThemeDB.fallback_font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, 32).x
			label.pixel_size = minf(0.003, 0.92 / maxf(wide, 1.0))


func chat_allowed() -> bool:
	return net != null and bool(meta.chat)


func emotes_allowed() -> bool:
	return bool(meta.emotes) if net else bool(meta.emotes_solo)


func play_emote(which: int) -> void:
	if not emotes_allowed() or which < 1 or which > EMOTES.size() or player.seated or player.lying != null:
		return
	player.emote = which
	player.emote_time = 0.0


func stop_emote() -> void:
	player.emote = 0


func say(text: String) -> void:
	if not chat_allowed():
		return
	if guest:
		net.ask("say", [text])
	else:
		net.post(net.my_name, text)


## Guest: something happened on the host that isn't just a block changing.
func net_event(kind: String, args: Array) -> void:
	match kind:
		"fuse":
			_show_fuse(args[0], args[1], args[2], [])
		"boom":
			_blast_effects(args[0], args[1])
		"music", "confetti":
			_effect(kind, args[0])
		"sign":
			set_sign(args[0], args[1], false)
		"got":
			var key: String = args[0]
			if BlockDB.item_by_key.has(key):
				mined[key] = mined.get(key, 0) + 1
				collected.emit(key)


func apply_blocks(cells: PackedInt32Array, values: PackedInt32Array) -> void:
	for n in mini(cells.size(), values.size()):
		if cells[n] >= 0 and cells[n] < world.data.size():
			world.write(cells[n], values[n])
	player.unstick()


## Guest: keep up with the host's time of day and world switches.
func follow(time: int, explore: bool, quirks: bool, chat: bool, emotes: bool) -> void:
	meta.chat = chat
	meta.emotes = emotes
	if not emotes:
		stop_emote()
	if time != time_index:
		set_time(posmod(time, TIMES.size()))
	if explore != bool(meta.explore):
		meta.explore = explore
		message.emit("Explore: the host has paused building" if explore else "Building")
	if quirks != meta.quirks:
		set_quirks(quirks)


## Takes [id, name, pos, yaw, phase, swing, emote, emote time] for every other player.
func others_from(players: Array) -> void:
	var seen := {}
	for p: Array in players:
		var id: int = p[0]
		seen[id] = true
		if not _others.has(id):
			var tag := Label3D.new()
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.font_size = 48
			tag.outline_size = 12
			tag.pixel_size = 0.005
			add_child(tag)
			_others[id] = {"type": "avatar", "pos": p[2], "yaw": p[3], "tag": tag}
		_others[id].merge({"to": p[2], "turn": p[3], "phase": p[4], "swing": p[5], "emote": p[6], "etime": p[7]}, true)
		_others[id].tag.text = p[1]
	for id: int in _others.keys():
		if not seen.has(id):
			_others[id].tag.queue_free()
			_others.erase(id)
	mobs.others = _others.values()
	mobs.watchers = mobs.others.map(func(o: Dictionary) -> Vector3: return o.to)


func _move_others(dt: float) -> void:
	var k := minf(1.0, dt * 14.0)
	for o: Dictionary in _others.values():
		o.pos = o.pos.lerp(o.to, k)
		o.yaw = lerp_angle(o.yaw, o.turn, k)
		o.tag.position = o.pos + Vector3(0, 2.1, 0)


## The host stepping out while the server carries on, or coming back.
func set_away(on: bool) -> void:
	away = on
	visible = not on
	player.set_process(not on)
	player.move = Vector2.ZERO
	player.jump_held = false
	sleep_time = -1.0
	player.lying = null
	_body = {}
	if not on:
		player.unstick()
	get_viewport().disable_3d = on


# --- visuals -----------------------------------------------------------------

func _build_bursts() -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.16
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	cube.material = mat
	for i in 8:
		var p := CPUParticles3D.new()
		p.mesh = cube
		p.emitting = false
		p.one_shot = true
		p.explosiveness = 1.0
		p.lifetime = 0.7
		p.direction = Vector3.UP
		p.spread = 180.0
		p.gravity = Vector3(0, -14, 0)
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.2
		add_child(p)
		_bursts.append(p)


func burst(at: Vector3, color: Color, amount: int, force := 3.5) -> void:
	var p := _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % _bursts.size()
	if p.amount != amount:
		p.amount = amount
	p.position = at
	p.color = color
	p.initial_velocity_min = force * 0.4
	p.initial_velocity_max = force
	p.restart()
	p.emitting = true


func _build_preview() -> void:
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var m := Mesher.new()
	# a wire cube made of thin bars, so it stays visible at any resolution
	var t := 0.018
	for a in 3:
		for u in 2:
			for v in 2:
				var lo := Vector3(-t, -t, -t)
				var hi := Vector3(t, t, t)
				hi[a] += 1.0
				lo[(a + 1) % 3] += u
				hi[(a + 1) % 3] += u
				lo[(a + 2) % 3] += v
				hi[(a + 2) % 3] += v
				for f in 6:
					for k in 4:
						m.solid.v.append(lo + Mesher.CORNERS[f][k] * (hi - lo))
						m.solid.c.append(Color.WHITE)
						m.solid.uv.append(Vector2.ZERO)
						m.solid.uv2.append(Vector2.ZERO)
					m.solid.quad(false)
	_outline = MeshInstance3D.new()
	_outline.mesh = Mesher.to_mesh([m.solid.arrays()], [_line_mat])
	_outline.visible = false
	add_child(_outline)
	_ghost_mat = _mats[1].duplicate()
	_ghost_mat.set_shader_parameter("ghost", Color(1, 1, 1, 0.55))
	_ghost = MeshInstance3D.new()
	_ghost.visible = false
	add_child(_ghost)


## Shows where the held item would go: see-through copy plus an outline that is
## white when it fits and red when it does not.
func update_preview(item: Dictionary, show: bool) -> void:
	var hit := aim(center_ray()) if show else {}
	_outline.visible = not hit.is_empty()
	_ghost.visible = _outline.visible and not item.is_empty()
	if hit.is_empty():
		return
	if item.is_empty(): # empty hand: outline the block that would be dug
		var target: AABB = BlockDB.bounds[hit.id][world.shape_at(hit.cell)]
		_outline.transform = Transform3D(Basis.from_scale(target.size), Vector3(hit.cell) + target.position)
		_line_mat.albedo_color = Color.WHITE
		return
	var spot: Vector3i = hit.spot
	var rot := rotation_for(item) if item.type == "block" else 0
	if item.key == "sign":
		var side: Array = _sign_side(hit, rot)
		item = side[0]
		rot = side[1]
	if _ghost_item != item.index:
		_ghost_item = item.index
		if item.type == "block":
			var m := Mesher.new()
			m.block(item.id, Vector3(-0.5, 0, -0.5))
			_ghost.mesh = Mesher.to_mesh([m.solid.arrays(), m.clear.arrays()], [_ghost_mat, _ghost_mat])
		else:
			_ghost.mesh = null
		_ghost_shape = 0
	var ok := World.inside(spot)
	var box := AABB(Vector3.ZERO, Vector3.ONE)
	if item.type == "block":
		ok = world.can_place(spot, item.id, rot) and _clear_of_player(spot, item.id, rot)
		var turn := rot if BlockDB.kind[item.id] == BlockDB.MODEL else 0
		if BlockDB.joins[item.id] != 0:
			# show the corner the piece would form; that model is already turned
			var shape := world.shape_for(spot, item.id, rot)
			if shape != _ghost_shape or _ghost.mesh == null:
				_ghost_shape = shape
				var m := Mesher.new()
				m.model(m.solid, item.id, shape, Vector3(-0.5, 0, -0.5))
				_ghost.mesh = Mesher.to_mesh([m.solid.arrays()], [_ghost_mat])
			_ghost.transform = Transform3D(Basis.IDENTITY, Vector3(spot) + Vector3(0.5, 0, 0.5))
			box = BlockDB.bounds[item.id][shape]
		else:
			_ghost.transform = Transform3D(Basis(Vector3.UP, turn * PI * 0.5), Vector3(spot) + Vector3(0.5, 0, 0.5))
			box = BlockDB.bounds[item.id][turn]
	elif item.type == "tree":
		box.size.y = 5.0
	_outline.transform = Transform3D(Basis.from_scale(box.size), Vector3(spot) + box.position)
	_line_mat.albedo_color = Color.WHITE if ok else Color("ff4038")
	_ghost_mat.set_shader_parameter("ghost", Color(1, 1, 1, 0.55) if ok else Color(1, 0.35, 0.3, 0.45))


## Swaps the textures the placement preview uses; the world materials are shared.
func set_textures(tiles: Texture2DArray) -> void:
	_ghost_mat.set_shader_parameter("tiles", tiles)


func _build_sky() -> void:
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://shaders/sky.gdshader")
	_sky = Node3D.new()
	add_child(_sky)
	var dome := Mesher.Surface.new()
	var rings := [-0.35, 0.0, 0.12, 0.28, 0.5, 0.8, 1.2, PI * 0.5]
	for r in rings.size() - 1:
		for s in 20:
			for c: Array in [[r + 1, s], [r + 1, s + 1], [r, s + 1], [r, s]]:
				var a: float = c[1] * TAU / 20.0
				var e: float = rings[c[0]]
				dome.v.append(Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e)))
				dome.uv2.append(Vector2.ZERO)
				dome.uv.append(Vector2.ZERO)
				dome.c.append(Color.WHITE)
			dome.quad(false)
	_sky.add_child(_sky_part(dome))
	var fluff := Mesher.Surface.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 22:
		var a := rng.randf() * TAU
		var e := rng.randf_range(0.22, 0.85)
		for j in 3:
			_sky_quad(fluff, a + rng.randf_range(-0.09, 0.09), e + rng.randf_range(-0.02, 0.02), rng.randf_range(0.07, 0.15), rng.randf_range(0.02, 0.035), 1.0, 0.97 - j * 0.002)
	_clouds = _sky_part(fluff)
	_sky.add_child(_clouds)
	var lights := Mesher.Surface.new()
	_sky_quad(lights, 0.9, 0.62, 0.06, 0.06, 2.0, 0.985)
	for i in 90:
		var size := rng.randf_range(0.004, 0.008)
		_sky_quad(lights, rng.randf() * TAU, rng.randf_range(0.1, 1.45), size, size, 3.0, 0.98)
	_sky.add_child(_sky_part(lights))


func _sky_part(s: Mesher.Surface) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = Mesher.to_mesh([s.arrays()], [_sky_mat])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _sky_quad(s: Mesher.Surface, a: float, e: float, w: float, h: float, code: float, radius: float) -> void:
	var out := Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e))
	var right := out.cross(Vector3.UP).normalized()
	var up := right.cross(out).normalized()
	for c: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		s.v.append((out + right * c.x * w + up * c.y * h) * radius)
		s.uv.append(Vector2.ZERO)
		s.uv2.append(Vector2(code, 0))
		s.c.append(Color.WHITE)
	s.quad(false)
