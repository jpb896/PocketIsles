class_name Hud
extends Control
## On-screen controls. Handles several fingers at once by itself, because normal
## buttons only react to the first finger. Also accepts keyboard and mouse on PC.

const SLOTS := 9
const TAP_TIME := 0.28
const TAP_MOVE := 14.0
const REPEAT := 0.17
const HOLD_TO_EMPTY := 0.6
const STICK := 78.0
const INK := Color(1, 1, 1, 0.95)
const PANEL := Color(0.09, 0.12, 0.2, 0.5)
const LIT := Color(0.18, 0.62, 0.98, 0.9)
const MOUSE := 100 ## pretend finger number for a desktop mouse

signal open_bag
signal open_menu
signal toggle_fullscreen
signal open_chat
signal open_emotes

var game: Game
var hotbar: Array = []
var slot := 0
var sensitivity := 1.0
var active := false
var pc := OS.has_feature("pc")
## Whether on-screen controls show. Follows whatever was used last on a computer.
var touch := not OS.has_feature("pc")

var _buttons := {} ## name -> [centre, radius]
var _bar := Rect2()
var _bag := Rect2()
var _fingers := {} ## index -> {role, start, at, time, moved}
var _hold := {} ## button name -> time until next repeat
var _stick_base := Vector2(170, 590)
var _stick_knob := Vector2.ZERO
var _note := ""
var _note_left := 0.0
var _tinted := false
var _captured := false
var _asleep := false
var _chat_shown := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(_layout)
	_layout()


func start(g: Game, saved_bar: Array, saved_slot: int) -> void:
	game = g
	hotbar = ["grass", "planks", "stone_brick", "glass", "door", "tree_oak", "n_cyan", "tnt", "mob_cat"]
	for i in mini(saved_bar.size(), SLOTS):
		if saved_bar[i] == "" or BlockDB.item_by_key.has(saved_bar[i]):
			hotbar[i] = saved_bar[i]
	slot = clampi(saved_slot, 0, SLOTS - 1)
	game.message.connect(toast)
	game.collected.connect(collect)
	game.player.fly_changed.connect(queue_redraw)
	set_active(true)
	if not touch:
		toast("Click to play")


func set_active(on: bool) -> void:
	active = on
	visible = on
	_fingers.clear()
	_hold.clear()
	_stick_knob = Vector2.ZERO
	if game:
		game.player.move = Vector2.ZERO
		game.player.jump_held = false
		game.player.down_held = false
	if not on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not touch:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_redraw()


## The item in the lit slot, or {} for an empty hand.
func held() -> Dictionary:
	return BlockDB.item_by_key.get(hotbar[slot], {})


func select(i: int) -> void:
	slot = posmod(i, SLOTS)
	toast(held().get("name", "Empty hand"))
	game.sfx.play("tap")


func put_in_slot(key: String) -> void:
	hotbar[slot] = key
	game.changed = true
	toast(held().name)


func empty_slot(i: int) -> void:
	hotbar[i] = ""
	game.changed = true
	queue_redraw()


func empty_all() -> void:
	for i in SLOTS:
		empty_slot(i)


## A dug-up item goes into a free slot, unless the hotbar already has it.
func collect(key: String) -> void:
	if not key in hotbar:
		var free := -1
		for i in SLOTS:
			# fill the hand last, so digging with an empty hand stays that way
			if hotbar[i] == "" and (free < 0 or free == slot):
				free = i
		if free >= 0:
			hotbar[free] = key
	toast("+1 %s (%d)" % [BlockDB.item_by_key[key].name, game.mined[key]])


func toast(text: String) -> void:
	_note = text
	_note_left = 1.6
	queue_redraw()


func _layout() -> void:
	var w := size.x
	var h := size.y
	_buttons = {
		"jump": [Vector2(w - 96, h - 118), 58.0],
		"place": [Vector2(w - 98, h - 262), 54.0],
		"break": [Vector2(w - 222, h - 190), 50.0],
		"down": [Vector2(w - 222, h - 74), 42.0],
		"rotate": [Vector2(w - 214, h - 306), 34.0],
		"fly": [Vector2(w - 66, h - 386), 38.0],
		"undo": [Vector2(w - 66, h - 476), 34.0],
		"camera": [Vector2(w - 66, 60), 34.0],
		"time": [Vector2(w - 148, 60), 34.0],
		"explore": [Vector2(w - 230, 60), 34.0],
		"chat": [Vector2(w - 312, 60), 34.0],
		"emote": [Vector2(w - 394, 60), 34.0],
		"menu": [Vector2(60, 60), 34.0]}
	var cell := 66.0
	var total := cell * SLOTS
	_bar = Rect2((w - total - 84.0) * 0.5 - 10.0, h - cell - 14.0, total, cell)
	_bag = Rect2(_bar.end.x + 12.0, _bar.position.y, 72.0, cell)
	_stick_base = Vector2(170, h - 170)
	queue_redraw()


# --- input -------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if not active or game.is_sleeping():
		return
	if e is InputEventScreenTouch:
		if e.pressed and not touch:
			touch = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			queue_redraw()
		if e.pressed:
			_press(e.index, e.position)
		else:
			_release(e.index, e.canceled)
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag:
		_drag(e.index, e.position, e.relative)
		get_viewport().set_input_as_handled()
	elif e.device != InputEvent.DEVICE_ID_EMULATION and (e is InputEventMouse or e is InputEventKey):
		if pc and touch and (e is InputEventKey or e is InputEventMouseButton):
			touch = false
			queue_redraw()
		_desktop(e)
		if e is InputEventKey:
			get_viewport().set_input_as_handled() # or Esc would reopen what it closed


func _shown(b: String) -> bool:
	if not touch:
		return false
	if b == "chat":
		return game.chat_allowed()
	if b == "emote":
		return game.emotes_allowed()
	if b == "down":
		return game.player.flying
	if b in ["place", "break"]:
		return game.meta.buttons and not game.meta.explore
	if game.guest and b in ["undo", "explore"]:
		return false
	if b in ["rotate", "undo"]:
		return not game.meta.explore
	return true


func _press(i: int, p: Vector2) -> void:
	if not game.meta.explore and _bar.grow(6).has_point(p):
		var n := clampi(int((p.x - _bar.position.x) / _bar.size.x * SLOTS), 0, SLOTS - 1)
		_fingers[i] = {"role": "slot", "slot": n, "start": p, "time": 0.0, "moved": false}
		select(n)
		return
	if not game.meta.explore and _bag.grow(8).has_point(p):
		game.sfx.play("tap")
		open_bag.emit()
		return
	for b: String in _buttons:
		if _shown(b) and p.distance_to(_buttons[b][0]) <= _buttons[b][1] + 9.0:
			# dragging off these keeps turning the camera, so one thumb can do both
			_fingers[i] = {"role": b, "start": p, "time": 0.0, "moved": true}
			_button_down(b)
			queue_redraw()
			return
	var stick := touch and p.x < size.x * 0.38 and p.y > size.y * 0.35
	if stick:
		for f: Dictionary in _fingers.values():
			if f.role == "stick":
				stick = false
	_fingers[i] = {"role": "stick" if stick else "look", "start": p, "time": 0.0, "moved": false, "erasing": false, "at": p, "dig": 0.0}
	if stick:
		_stick_base = p.clamp(Vector2(STICK + 20, 0), size - Vector2(0, STICK + 20))
		queue_redraw()


func _drag(i: int, p: Vector2, rel: Vector2) -> void:
	var f: Dictionary = _fingers.get(i, {})
	if f.is_empty() or f.role == "ui":
		return
	f.at = p
	if p.distance_to(f.start) > TAP_MOVE:
		f.moved = true
	if f.role == "stick":
		_stick_knob = (p - _stick_base).limit_length(STICK)
		queue_redraw()
	elif f.moved:
		game.player.look(rel * 0.0052 * sensitivity)


func _release(i: int, canceled: bool) -> void:
	var f: Dictionary = _fingers.get(i, {})
	_fingers.erase(i)
	if f.is_empty():
		return
	if f.role == "stick":
		_stick_knob = Vector2.ZERO
		_stick_base = Vector2(170, size.y - 170)
	if not f.moved and not canceled and f.time < TAP_TIME and f.role in ["stick", "look"]:
		tap(f.start)
	_hold.erase(f.role)
	queue_redraw()


## A quick tap uses whatever was touched; if it can't be used, it builds there.
func tap(p: Vector2) -> void:
	if game.player.emote: # the camera has swung round, so the first tap only ends it
		game.stop_emote()
		return
	var ray := game.screen_ray(p)
	if game.builds_on(held(), ray) and game.place(held(), ray):
		return
	if not game.use(ray):
		game.place(held(), ray)


func _button_down(b: String) -> void:
	if b in ["place", "break"]:
		game.stop_emote()
	match b:
		"chat":
			if game.chat_allowed():
				game.sfx.play("tap")
				open_chat.emit()
		"emote":
			if game.emotes_allowed():
				game.sfx.play("tap")
				open_emotes.emit()
		"place":
			if not game.place(held(), game.center_ray()):
				game.sfx.play("tap", 0.6)
			_hold[b] = 0.38
		"break":
			game.erase(game.center_ray(), held())
			_hold[b] = 0.38
		"fly":
			game.player.set_flying(not game.player.flying)
			toast("Flying" if game.player.flying else "Walking")
		"undo":
			game.undo()
		"rotate":
			game.spin = (game.spin + 1) % 4
			game.sfx.play("tap")
		"camera":
			game.player.third_person = not game.player.third_person
		"time":
			var next := (game.time_index + 1) % Game.TIMES.size()
			game.change_time(next)
			toast(Game.TIMES[next].name)
		"explore":
			if game.set_explore(not game.meta.explore):
				_hold.clear()
				toast("Explore: your builds are safe" if game.meta.explore else "Building")
				game.sfx.play("tap")
		"menu":
			game.sfx.play("tap")
			open_menu.emit()


func _desktop(e: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if e is InputEventMouseMotion:
		if captured:
			game.player.look(e.relative * 0.0026 * sensitivity)
		elif _fingers.has(MOUSE):
			_drag(MOUSE, e.position, e.relative)
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			select(slot - 1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			select(slot + 1)
		elif captured and e.button_index == MOUSE_BUTTON_LEFT and not game.meta.buttons:
			# hold to break at the crosshair, as a held finger would
			if e.pressed:
				_fingers[MOUSE] = {"role": "dig", "start": size * 0.5, "at": size * 0.5, "time": 0.0, "moved": false, "dig": 0.0}
			else:
				_fingers.erase(MOUSE)
		elif captured:
			var b: String = {MOUSE_BUTTON_LEFT: "break", MOUSE_BUTTON_RIGHT: "place"}.get(e.button_index, "")
			if b != "":
				if not e.pressed:
					_hold.erase(b)
				elif b == "place" and game.use(game.center_ray()):
					pass
				else:
					_button_down(b)
		elif pc and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			# clicks on the hotbar and bag work; anywhere else takes hold of the mouse
			var on_bar: bool = not game.meta.explore and (_bar.grow(6).has_point(e.position) or _bag.grow(8).has_point(e.position))
			if on_bar and e.button_index == MOUSE_BUTTON_LEFT:
				_press(MOUSE, e.position)
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed and not pc:
				_press(MOUSE, e.position)
			elif not e.pressed:
				_release(MOUSE, false)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode >= KEY_1 and e.keycode <= KEY_9:
			select(e.keycode - KEY_1)
		match e.keycode:
			KEY_F: _button_down("fly")
			KEY_Z: _button_down("undo")
			KEY_R: _button_down("rotate")
			KEY_V: _button_down("camera")
			KEY_T: _button_down("time")
			KEY_E:
				if not game.meta.explore:
					open_bag.emit()
			KEY_X: _button_down("explore")
			KEY_ENTER: _button_down("chat")
			KEY_B: _button_down("emote")
			KEY_Q:
				if not game.meta.explore:
					empty_slot(slot)
					toast("Slot emptied")
			KEY_F11: toggle_fullscreen.emit()
			KEY_ESCAPE:
				if captured and not pc:
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				else:
					open_menu.emit()


func _process(dt: float) -> void:
	if not active:
		return
	if game.is_sleeping():
		_asleep = true
		_fingers.clear()
		_hold.clear()
		_stick_knob = Vector2.ZERO
		game.player.jump_held = false
		game.player.down_held = false
		game.update_preview(held(), false)
		game.show_digging(null, 0.0)
		queue_redraw()
		return
	if _asleep:
		_asleep = false
		queue_redraw()
	var move := _stick_knob / STICK
	move = Vector2.ZERO if move.length() < 0.12 else move
	var jump := false
	var down := false
	for f: Dictionary in _fingers.values():
		f.time += dt
		jump = jump or f.role == "jump"
		down = down or f.role == "down"
		if f.role == "slot" and not f.moved and f.time > HOLD_TO_EMPTY:
			f.role = "ui"
			if hotbar[f.slot] != "":
				empty_slot(f.slot)
				toast("Slot emptied")
	var keys := Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var pl := game.player
	pl.move = (move + keys).limit_length(1.0)
	pl.jump_held = jump or Input.is_physical_key_pressed(KEY_SPACE)
	pl.down_held = down or Input.is_physical_key_pressed(KEY_SHIFT)
	for b: String in _hold:
		_hold[b] -= dt
		if _hold[b] <= 0.0:
			_hold[b] = REPEAT
			if b == "place":
				if held().get("type", "") == "block":
					game.place(held(), game.center_ray())
			else:
				game.erase(game.center_ray(), held())
	# with the Build button off, taps build under the finger, so no crosshair preview
	game.update_preview(held(), (game.meta.buttons or not touch) and not game.meta.explore and not game.player.emote)
	_dig(dt)
	if (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) != _captured:
		_captured = not _captured
		queue_redraw()
	var lines := _chat_lines().size()
	if lines != _chat_shown:
		_chat_shown = lines
		queue_redraw()
	if game.is_underwater() != _tinted:
		_tinted = game.is_underwater()
		queue_redraw()
	if _note_left > 0.0:
		_note_left -= dt
		if _note_left <= 0.0:
			queue_redraw()


## Holding a finger still on a block breaks it after the world's hold delay.
## Each new block needs the full delay again.
func _dig(dt: float) -> void:
	var cell: Variant = null
	var progress := 0.0
	for f: Dictionary in _fingers.values():
		if not f.role in ["look", "stick", "dig"] or f.moved or f.time <= TAP_TIME:
			continue
		var ray := game.screen_ray(f.at)
		var target := game.dig_target(ray, held())
		if target.is_empty():
			f.erase("target")
			f.dig = 0.0
			continue
		if not f.has("target"):
			f.target = target.id
			f.dig = f.time if not f.get("dug", false) else 0.0
		elif typeof(f.target) != typeof(target.id) or f.target != target.id:
			f.target = target.id
			f.dig = 0.0
		else:
			f.dig += dt
		if f.dig >= game.meta.hold:
			game.erase(ray, held())
			f.erase("target")
			f.dug = true
			f.dig = 0.0
		else:
			cell = target.cell
			progress = f.dig / game.meta.hold
	game.show_digging(cell, progress)


# --- drawing (only when something changes) -----------------------------------

func _draw() -> void:
	if not active:
		return
	if game.is_sleeping():
		var fade := game.sleep_fade()
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.08, fade))
		var f := get_theme_default_font()
		draw_string(f, size * 0.5 - Vector2(40, 0), "Zzz...", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color(1, 1, 1, fade))
		return
	if game.is_underwater():
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.32, 0.62, 0.22))
	if touch:
		draw_circle(_stick_base, STICK, Color(PANEL, 0.35), true, -1, true)
		draw_circle(_stick_base, STICK, Color(1, 1, 1, 0.35), false, 3.0, true)
		draw_circle(_stick_base + _stick_knob, 34.0, Color(1, 1, 1, 0.6), true, -1, true)
	else:
		_draw_keys()
	var c := size * 0.5
	var aim_dot: bool = not touch or game.meta.buttons or game.meta.explore or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	for d: Vector2 in ([Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN] if aim_dot else []):
		draw_line(c + d * 5, c + d * 14, Color(0, 0, 0, 0.45), 5.0)
		draw_line(c + d * 6, c + d * 13, INK, 2.5)
	var down := {}
	for f: Dictionary in _fingers.values():
		down[f.role] = true
	for b: String in _buttons:
		if not _shown(b):
			continue
		var p: Vector2 = _buttons[b][0]
		var r: float = _buttons[b][1]
		var lit: bool = down.has(b) or (b == "fly" and game.player.flying) or (b == "explore" and game.meta.explore)
		draw_circle(p, r, LIT if lit else PANEL, true, -1, true)
		draw_circle(p, r, Color(1, 1, 1, 0.45), false, 2.5, true)
		_glyph(b, p, r * 0.5)
	if not game.meta.explore:
		_draw_bar()
	var chat := _chat_lines()
	for i in chat.size():
		var f := get_theme_default_font()
		var line := "%s: %s" % [chat[i][0], chat[i][1]]
		var wide := f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_pill(Rect2(26, 112 + i * 36, wide + 24, 32), Color(PANEL, 0.65), 12)
		draw_string(f, Vector2(38, 135 + i * 36), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, INK)
	if _note_left > 0.0:
		var font := get_theme_default_font()
		var w := font.get_string_size(_note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		var box := Rect2(c.x - w * 0.5 - 20, _bar.position.y - 62, w + 40, 42)
		_pill(box, Color(PANEL, 0.75), 21)
		draw_string(font, Vector2(c.x - w * 0.5, box.position.y + 30), _note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)


## Up to five chat messages from the last ten seconds.
func _chat_lines() -> Array:
	if not game.chat_allowed():
		return []
	var now := Time.get_ticks_msec()
	return game.net.log.filter(func(l: Array) -> bool: return now - int(l[2]) < 10000).slice(-5)


## Reminders in place of the buttons when playing with keyboard and mouse.
func _draw_keys() -> void:
	var lines: Array[String] = []
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		lines.append("Click to play")
	lines.append("Explore (X to build)" if game.meta.explore else "Esc menu   E bag   X explore")
	if game.chat_allowed() or game.emotes_allowed():
		var keys: Array[String] = []
		if game.chat_allowed():
			keys.append("Enter chat")
		if game.emotes_allowed():
			keys.append("B emotes")
		lines.append("   ".join(keys))
	var font := get_theme_default_font()
	var y := 16.0
	for line in lines:
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_pill(Rect2(size.x - w - 44, y, w + 28, 34), PANEL, 17)
		draw_string(font, Vector2(size.x - w - 30, y + 24), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, INK)
		y += 42.0


func _draw_bar() -> void:
	_pill(_bar.grow(6), PANEL, 16)
	var cell := _bar.size.y
	for i in SLOTS:
		var r := Rect2(_bar.position + Vector2(i * cell, 0), Vector2(cell, cell)).grow(-3)
		_pill(r, LIT if i == slot else Color(1, 1, 1, 0.12), 12)
		if hotbar[i] == "":
			continue
		draw_texture_rect_region(IconBaker.texture, r.grow(-3), IconBaker.region(BlockDB.item_by_key[hotbar[i]].index))
	_pill(_bag.grow(6), PANEL, 16)
	_pill(_bag.grow(-1), Color(1, 0.72, 0.2, 0.95), 14)
	var o := _bag.get_center()
	for y in [-1, 1]:
		for x in [-1, 0, 1]:
			_pill(Rect2(o + Vector2(x * 18 - 7, y * 9 - 7), Vector2(14, 14)), Color(0.25, 0.16, 0.05), 4)


func _pill(r: Rect2, col: Color, radius: int) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(radius)
	draw_style_box(s, r)


func _glyph(b: String, p: Vector2, s: float) -> void:
	var w := maxf(4.0, s * 0.18)
	match b:
		"jump", "down":
			var d := -1.0 if b == "jump" else 1.0
			draw_polyline([p + Vector2(-s * 0.7, -d * s * 0.1), p + Vector2(0, d * s * 0.65), p + Vector2(s * 0.7, -d * s * 0.1)], INK, w, true)
			draw_line(p + Vector2(0, d * s * 0.6), p + Vector2(0, -d * s * 0.75), INK, w, true)
		"place":
			_cube(p, s * 0.85, LIT.lightened(0.35))
		"break":
			_cube(p, s * 0.85, Color("ff7a6b"))
			draw_line(p + Vector2(-s, -s) * 0.75, p + Vector2(s, s) * 0.75, INK, w, true)
			draw_line(p + Vector2(s, -s) * 0.75, p + Vector2(-s, s) * 0.75, INK, w, true)
		"rotate":
			draw_arc(p, s * 0.75, -0.6, 4.2, 24, INK, w, true)
			draw_colored_polygon([p + Vector2(s * 0.25, -s * 0.75), p + Vector2(s * 1.0, -s * 0.95), p + Vector2(s * 0.95, -s * 0.1)], INK)
		"undo":
			draw_arc(p + Vector2(0, s * 0.15), s * 0.65, -PI, 0.7, 20, INK, w, true)
			draw_colored_polygon([p + Vector2(-s * 1.1, s * 0.0), p + Vector2(-s * 0.2, s * 0.0), p + Vector2(-s * 0.65, s * 0.65)], INK)
		"fly":
			for side in [-1.0, 1.0]:
				draw_colored_polygon([p + Vector2(side * s * 0.15, s * 0.5), p + Vector2(side * s * 1.15, -s * 0.7),
					p + Vector2(side * s * 1.05, s * 0.05), p + Vector2(side * s * 0.6, s * 0.45)], INK)
		"camera":
			draw_circle(p + Vector2(0, -s * 0.4), s * 0.38, INK, true, -1, true)
			_pill(Rect2(p + Vector2(-s * 0.65, s * 0.1), Vector2(s * 1.3, s * 0.75)), INK, 7)
		"time":
			draw_circle(p, s * 0.42, INK, true, -1, true)
			for i in 8:
				var v := Vector2.from_angle(i * TAU / 8.0)
				draw_line(p + v * s * 0.62, p + v * s * 0.95, INK, w * 0.8, true)
		"explore":
			var eye: PackedVector2Array = []
			for i in 25:
				var a := i * TAU / 24.0
				eye.append(p + Vector2(cos(a) * s, sin(a) * s * 0.6))
			draw_polyline(eye, INK, w, true)
			draw_circle(p, s * 0.3, INK, true, -1, true)
		"chat":
			_pill(Rect2(p + Vector2(-s, -s * 0.75), Vector2(s * 2.0, s * 1.3)), INK, 9)
			draw_colored_polygon([p + Vector2(-s * 0.5, s * 0.45), p + Vector2(s * 0.05, s * 0.45), p + Vector2(-s * 0.65, s)], INK)
		"emote":
			draw_circle(p, s * 0.9, INK, false, w, true)
			for side in [-0.35, 0.35]:
				draw_circle(p + Vector2(side * s, -s * 0.25), s * 0.13, INK, true, -1, true)
			draw_arc(p + Vector2(0, s * 0.05), s * 0.45, 0.35, PI - 0.35, 12, INK, w, true)
		"menu":
			for y in [-0.55, 0.0, 0.55]:
				draw_line(p + Vector2(-s * 0.75, y * s), p + Vector2(s * 0.75, y * s), INK, w, true)


func _cube(p: Vector2, s: float, col: Color) -> void:
	var a := s * 0.87
	var h := s * 0.5
	draw_colored_polygon([p, p + Vector2(-a, -h), p + Vector2(0, -s), p + Vector2(a, -h)], col.lightened(0.35))
	draw_colored_polygon([p, p + Vector2(a, -h), p + Vector2(a, h), p + Vector2(0, s)], col.darkened(0.25))
	draw_colored_polygon([p, p + Vector2(0, s), p + Vector2(-a, h), p + Vector2(-a, -h)], col)
