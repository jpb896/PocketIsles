class_name Player
extends Node3D
## Walking, swimming, flying and the camera. Collision is checked directly
## against the block grid, which is far cheaper than a physics engine here.

const HALF := 0.3
const HEIGHT := 1.75
const EYE := 1.6
const WALK := 5.2
const FLY := 13.0
const GRAVITY := 26.0
const JUMP := 8.7

signal bounced
signal fly_changed

var world: World
var camera: Camera3D
var pos := Vector3(128, 40, 128)
var vel := Vector3.ZERO
var yaw := 0.0
var pitch := -0.2
var flying := false
var third_person := false
var on_floor := false
var seated := false
var lying: Variant = null ## where the head is while sleeping
var auto_jump := true
var shake := 0.0
var emote := 0 ## 0 none, 1 wave, 2 cheer, 3 dance, 4 bow
var emote_time := 0.0
const EMOTE_LENGTH := [0.0, 2.5, 2.5, 12.0, 1.8]
# written by the HUD every frame
var move := Vector2.ZERO
var jump_held := false
var down_held := false

var _step_offset := 0.0
var _boost := 0.0
var _phase := 0.0
var _swing := 0.0


func setup(w: World) -> void:
	world = w
	camera = Camera3D.new()
	camera.fov = 72.0
	camera.near = 0.08
	add_child(camera)
	camera.make_current()


func look(delta: Vector2) -> void:
	yaw = wrapf(yaw - delta.x, -PI, PI)
	pitch = clampf(pitch - delta.y, -1.54, 1.54)


func set_flying(on: bool) -> void:
	flying = on
	seated = false
	vel.y = 3.0 if on else 0.0
	fly_changed.emit()


## Only the camera moves, so the player gets up where they were standing.
func lie(head: Vector3) -> void:
	lying = head
	move = Vector2.ZERO
	vel = Vector3.ZERO


func sit(at: Vector3, facing: float) -> void:
	pos = at
	vel = Vector3.ZERO
	seated = true
	if flying:
		flying = false
		fly_changed.emit()
	yaw = facing


func body_overlaps(lo: Vector3, hi: Vector3) -> bool:
	return pos.x - HALF < hi.x and pos.x + HALF > lo.x and pos.z - HALF < hi.z and pos.z + HALF > lo.z \
		and pos.y < hi.y and pos.y + HEIGHT > lo.y


## Lifts the player out if something was built or restored around them.
func unstick() -> void:
	for i in World.H * 2:
		if _free(pos):
			return
		pos.y += 0.5


func _free(p: Vector3) -> bool:
	return world.is_free(p - Vector3(HALF, 0, HALF), p + Vector3(HALF, HEIGHT, HALF))


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	if lying != null:
		camera.basis = Basis.from_euler(Vector3(1.15, yaw, 0))
		camera.position = lying
		return
	if seated:
		if move.length() > 0.3 or jump_held:
			seated = false
			unstick()
			if jump_held:
				vel.y = 4.0
	else:
		_move(dt)
	world.focus = pos
	if emote:
		emote_time += dt
		if emote_time > EMOTE_LENGTH[emote] or move.length() > 0.3 or jump_held:
			emote = 0
	_update_camera(dt)


func _move(dt: float) -> void:
	var wet := world.in_water(pos + Vector3(0, 0.7, 0))
	var speed := FLY if flying else (WALK * 0.7 if wet else WALK)
	_boost = maxf(0.0, _boost - dt)
	if _boost > 0.0:
		speed *= 2.4
	var wish := Basis(Vector3.UP, yaw) * Vector3(move.x, 0, move.y) * speed
	var grip := 1.0 - exp(-dt * (10.0 if on_floor or flying else 5.0))
	vel.x = lerpf(vel.x, wish.x, grip)
	vel.z = lerpf(vel.z, wish.z, grip)
	if flying:
		vel.y = lerpf(vel.y, (float(jump_held) - float(down_held)) * 10.0, 1.0 - exp(-dt * 10.0))
	elif wet:
		vel.y = lerpf(vel.y, 4.2 if jump_held else -1.6, 1.0 - exp(-dt * 5.0))
		if jump_held and not world.in_water(pos + Vector3(0, 1.1, 0)):
			vel.y = maxf(vel.y, 6.5)
	else:
		vel.y = maxf(vel.y - GRAVITY * dt, -45.0)
		if jump_held and on_floor:
			vel.y = JUMP
	var falling := vel.y
	var steps := ceili(vel.length() * dt / 0.4)
	on_floor = false
	for i in maxi(steps, 1):
		_slide(vel * dt / maxi(steps, 1))
	if on_floor:
		_land(falling)
	pos.x = clampf(pos.x, 1.0, World.W - 1.0)
	pos.z = clampf(pos.z, 1.0, World.W - 1.0)
	pos.y = minf(pos.y, World.H + 30.0)
	if pos.y < -5.0:
		pos.y = World.H


func _slide(d: Vector3) -> void:
	if _axis(1, d.y):
		if d.y < 0.0:
			on_floor = true
		vel.y = 0.0
	var before := pos
	var hit_x := _axis(0, d.x)
	var hit_z := _axis(2, d.z)
	if not (hit_x or hit_z):
		return
	var after := pos
	if not flying and (on_floor or absf(vel.y) < 0.5):
		# slabs and stairs: try the same move half a block higher
		pos = before + Vector3(0, 0.56, 0)
		if _free(pos):
			var hx := _axis(0, d.x)
			var hz := _axis(2, d.z)
			if (hit_x and not hx) or (hit_z and not hz):
				_axis(1, -0.56)
				on_floor = true
				_step_offset = clampf(_step_offset + pos.y - before.y, 0.0, 0.8)
				return
		pos = after
		if auto_jump and on_floor and move.length() > 0.4:
			var ahead := Vector3(signf(d.x) if hit_x else 0.0, 0, signf(d.z) if hit_z else 0.0) * 0.2
			if _free(after + Vector3(0, 1.1, 0)) and _free(after + ahead + Vector3(0, 1.1, 0)):
				vel.y = JUMP
				return
	if hit_x:
		vel.x = 0.0
	if hit_z:
		vel.z = 0.0


func _axis(a: int, amount: float) -> bool:
	if amount == 0.0:
		return false
	pos[a] += amount
	var half := Vector3(HALF, 0, HALF)
	var lo := pos - half
	var hi := pos + half + Vector3(0, HEIGHT, 0)
	var b := world.boxes_in(lo, hi)
	var hit := false
	for k in range(0, b.size(), 6):
		if lo.x < b[k + 3] and hi.x > b[k] and lo.y < b[k + 4] and hi.y > b[k + 1] and lo.z < b[k + 5] and hi.z > b[k + 2]:
			hit = true
			if amount > 0.0:
				pos[a] = b[k + a] - (HEIGHT if a == 1 else HALF) - 0.001
			else:
				pos[a] = b[k + 3 + a] + (0.0 if a == 1 else HALF) + 0.001
			lo = pos - half
			hi = pos + half + Vector3(0, HEIGHT, 0)
	return hit


func _land(falling: float) -> void:
	var id := world.id_at(Vector3i((pos - Vector3(0, 0.1, 0)).floor()))
	match BlockDB.keys[id]:
		"bounce":
			vel.y = maxf(14.0, minf(-falling * 0.9, 20.0))
			bounced.emit()
		"super_bounce":
			vel.y = 26.0
			bounced.emit()
		"speed":
			_boost = 1.2


func _update_camera(dt: float) -> void:
	_step_offset = lerpf(_step_offset, 0.0, minf(1.0, dt * 14.0))
	shake = maxf(0.0, shake - dt * 1.6)
	var eye := pos + Vector3(0, (0.95 if seated else EYE) - _step_offset, 0)
	# while emoting the camera turns round to watch from the front
	camera.basis = Basis.from_euler(Vector3(-0.15, yaw + PI, 0) if emote else Vector3(pitch, yaw, 0))
	if third_person or emote:
		var back := camera.basis.z
		var from := eye + Vector3(0, 0.3, 0)
		var hit := world.raycast(from, back, 5.0)
		eye = from + back * (maxf(hit.dist - 0.3, 0.2) if hit else 4.7)
	if shake > 0.0:
		eye += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * shake * 0.3
	camera.position = eye


## What the Mobs system needs to draw the player's own body.
func avatar_state(dt: float) -> Dictionary:
	var state := body_state(dt)
	return state if (third_person or emote) and lying == null else {}


## The player's own body, also used by other players' screens. Call once a frame.
func body_state(dt: float) -> Dictionary:
	var flat := Vector2(vel.x, vel.z).length()
	_phase = fmod(_phase + dt * minf(flat, 8.0) * 2.2, TAU)
	_swing = lerpf(_swing, 0.0 if flying or seated else clampf(flat / 5.0, 0.0, 0.9), minf(1.0, dt * 10.0))
	return {"type": "avatar", "pos": pos - Vector3(0, 0.55 if seated else 0.0, 0), "yaw": yaw + PI, "phase": _phase, "swing": _swing, "emote": emote, "etime": emote_time}
