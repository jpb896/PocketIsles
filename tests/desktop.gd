extends "res://tests/quickwins.gd"
## Keyboard and mouse play on a computer.
func key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code; e.physical_keycode = code; e.pressed = down
		Input.parse_input_event(e)
		await frames(3)

func click(button: MouseButton, down: bool, at := Vector2(640, 384)) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button; e.pressed = down; e.position = at; e.global_position = at
	Input.parse_input_event(e)
	await frames(3)

func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	main.open_world({"file": "desk", "name": "d", "type": 1, "seed": 8}); await loaded()
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player; var hud: Hud = main.hud
	g.mobs.list.clear()
	var b := Vector3i(128, floori(p.pos.y), 128)
	for x in range(-6, 7):
		for z in range(-6, 7):
			for y in 5: w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
	p.pos = Vector3(b) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.6
	await settle(); await frames(5)
	check("no touch buttons on a computer", hud.pc and not hud.touch and not hud._shown("jump") and not hud._shown("menu"))
	var captured := func() -> bool: return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	check("mouse is taken in the world", captured.call())
	await shot("50_desktop")
	var cell: Vector3i = g.aim(g.center_ray()).cell
	var was := w.id_at(cell)
	await click(MOUSE_BUTTON_LEFT, true); await click(MOUSE_BUTTON_LEFT, false)
	check("left click breaks", w.id_at(cell) != was)
	await key(KEY_Z)
	check("Z undoes", w.id_at(cell) == was)
	var spot: Vector3i = g.aim(g.center_ray()).spot
	await click(MOUSE_BUTTON_RIGHT, true); await click(MOUSE_BUTTON_RIGHT, false)
	check("right click builds", w.id_at(spot) != 0)
	await key(KEY_Z)
	g.meta.buttons = false; g.meta.cracks = true
	await click(MOUSE_BUTTON_LEFT, true); await secs(0.6)
	check("hold delay with cracks", w.id_at(cell) == was and g._crack.visible)
	await secs(0.7); await click(MOUSE_BUTTON_LEFT, false)
	check("held click breaks", w.id_at(cell) != was)
	await key(KEY_Z)
	await click(MOUSE_BUTTON_LEFT, true); await click(MOUSE_BUTTON_LEFT, false)
	check("quick click keeps the block", w.id_at(cell) == was and w.id_at(spot) == 0)
	g.meta.buttons = true
	await key(KEY_3); await key(KEY_Q)
	check("number picks, Q empties", hud.slot == 2 and hud.hotbar[2] == "")
	await key(KEY_ESCAPE)
	check("Esc pauses and frees the mouse", main.menus.is_open() and not captured.call())
	await shot("51_pause")
	await key(KEY_ESCAPE)
	check("Esc resumes", not main.menus.is_open() and captured.call())
	await key(KEY_E)
	check("E opens the bag", main.menus.is_open())
	await key(KEY_E)
	check("E closes it", not main.menus.is_open())
	await key(KEY_F11)
	check("F11 asks for full screen", main.menus.settings.full)
	await key(KEY_F11)
	await tap(Vector2(900, 300)); await frames(3)
	check("a touch brings the buttons back", hud.touch and hud._shown("jump") and not captured.call())
	await key(KEY_F); await key(KEY_F)
	check("a key hides them again", not hud.touch)
	main.leave_world(); SaveManager.delete_world("desk")
	print("failures: ", fails); quit(fails)
