extends "res://tests/quickwins.gd"
## Sleeping in a bed, and the Detailed textures setting.
func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	main.menus.settings.detail = false
	main.open_world({"file": "sleep", "name": "s", "type": 0, "seed": 8}); await loaded()
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player
	g.mobs.list.clear()
	var b := Vector3i(128, floori(p.pos.y) + 3, 128)
	for x in range(-7, 8):
		for z in range(-7, 8):
			w.write(World.at(b.x + x, b.y - 1, b.z + z), BlockDB.id_of("grass"))
			for y in 6: w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
	var show := ["grass", "dirt", "stone", "cobble", "planks", "brick", "stone_brick", "sand", "log", "leaves", "glass", "marble", "books", "snow"]
	var i := 0
	for key: String in show:
		if BlockDB.item_by_key.has(key) and BlockDB.item_by_key[key].type == "block":
			w.write(World.at(b.x - 4 + (i % 7) * 1, b.y + (i / 7), b.z - 6), BlockDB.item_by_key[key].id); i += 1
	for x in range(2, 6):
		for z in range(-3, 0): w.write(World.at(b.x + x, b.y - 1, b.z + z), BlockDB.id_of("water"))
	p.pos = Vector3(b) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.25
	await settle(); await frames(5); await shot("60_classic")
	main.menus.settings.detail = true; main._apply_settings(); await frames(3)
	check("detailed textures are 32 px", main._mats[0].get_shader_parameter("tiles").get_width() == 32)
	await shot("61_detailed")
	check("same layers in both", TileFactory.build(true).get_layers() == TileFactory.build().get_layers())
	main._pause(); main.menus.show_settings(main.menus.show_pause.bind("s")); await shot("62_settings"); main._resume()
	var bed := b + Vector3i(0, 0, -2)
	w.place(bed, BlockDB.id_of("bed"), 0, null); p.pitch = -0.6; await frames(3)
	var stood := p.pos
	g.set_time(2); g.use(g.center_ray())
	check("lies down", g.is_sleeping() and p.lying != null)
	await secs(1.5); await shot("63_asleep")
	check("screen is dark mid-sleep", g.sleep_fade() > 0.9, g.sleep_fade())
	await tap(Vector2(640, 384)); await secs(2.0)
	check("wakes in the morning where they stood", not g.is_sleeping() and g.time_index == 0 and p.lying == null and p.pos.distance_to(stood) < 0.1, [g.time_index, p.pos])
	g.use(g.center_ray()); await secs(3.3)
	check("a daytime nap wakes at night", g.time_index == 2)
	main.menus.settings.detail = false; main._apply_settings()
	check("classic comes back", main._mats[0].get_shader_parameter("tiles").get_width() == 16)
	main.leave_world(); SaveManager.delete_world("sleep")
	print("failures: ", fails); quit(fails)
