extends "res://tests/playtest.gd"
## Seeds, world copies, underwater view and Classic quirks.
func press_button(text: String) -> bool:
	await frames(3)
	for b: Button in main.menus.find_children("*", "Button", true, false):
		if b.text == text and not b.is_queued_for_deletion() and b.is_visible_in_tree():
			await tap(b.get_global_rect().get_center())
			return true
	return false

func loaded() -> void:
	while main._loading: await process_frame

func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	for w in SaveManager.list_worlds(): SaveManager.delete_world(w.file)
	check("seed code round trip", Terrain.read_seed(Terrain.seed_code(2, 4821), 0) == {"type": 2, "seed": 4821})
	check("plain number keeps the chosen landscape", Terrain.read_seed(" 77 ", 1) == {"type": 1, "seed": 77})
	check("words give the same seed each time", Terrain.read_seed("cat island", 0) == Terrain.read_seed("cat island", 0))
	check("empty box is random", Terrain.read_seed("", 0).seed != Terrain.read_seed("", 0).seed)
	# create a world by typing a code
	main.menus.show_new_world()
	var box: LineEdit = main.menus.find_child("Seed", true, false)
	box.text = "snowy peaks:31337"
	await shot("30_new")
	await press_button("Create world"); await frames(3); await loaded()
	var g: Game = main.game
	check("typed seed and landscape are used", g.meta.type == 2 and g.meta.seed == 31337, g.meta)
	check("same seed, same land", Terrain.generate(2, 31337) == Terrain.generate(2, 31337))
	main._pause(); await press_button("World settings"); await shot("31_world_settings")
	check("Copy seed button", await press_button("Copy seed"))
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		check("seed is on the clipboard", DisplayServer.clipboard_get() == "Snowy peaks:31337", DisplayServer.clipboard_get())
	main._resume()
	# a pool to dive into, with a fence corner beside it
	var w: World = g.world; var p: Player = g.player
	g.mobs.list.clear()
	var b := Vector3i(128, 30, 128)
	for x in range(-8, 9):
		for z in range(-8, 9):
			for y in range(-6, 12): w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
			w.write(World.at(b.x + x, b.y - 6, b.z + z), BlockDB.id_of("sand"))
			if absi(x) <= 4 and absi(z) <= 4:
				for y in range(-5, 0): w.write(World.at(b.x + x, b.y + y, b.z + z), BlockDB.id_of("water"))
			else:
				for y in range(-5, 0): w.write(World.at(b.x + x, b.y + y, b.z + z), BlockDB.id_of("stone_brick"))
	for c in [[6, -6, 0], [7, -6, 0], [6, -5, 1]]: w.place(b + Vector3i(c[0], 0, c[1]), BlockDB.id_of("fence"), c[2], null)
	var corner := b + Vector3i(6, 0, -6)
	p.flying = true; p.vel = Vector3.ZERO; p.pos = Vector3(b) + Vector3(0.5, -4.5, 0.5); p.yaw = 0; p.pitch = 0.6
	await settle(); await secs(0.3); await settle()
	check("camera under water is detected", g.is_underwater())
	var normal := w.shape_at(corner)
	# what is actually drawn: the vertices of the built chunk inside the corner's cell
	var drawn := func() -> Array:
		var ck := World.chunk_of(World.at(corner.x, corner.y, corner.z))
		var node: MeshInstance3D = w._nodes[ck]
		var out := []
		for v: Vector3 in node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var q := v + node.position - Vector3(corner)
			if q.x >= 0 and q.x <= 1 and q.z >= 0 and q.z <= 1 and q.y > 0.01 and q.y <= 1:
				out.append(q.snapped(Vector3.ONE * 0.001))
		out.sort()
		return out
	var joined_look: Array = drawn.call()
	await shot("32_under")
	main._pause(); await press_button("World settings")
	var q: Button = main.menus.find_child("Quirks", true, false)
	await tap(q.get_global_rect().get_center()); await frames(3)
	check("quirks button", q.text == "On")
	main._resume(); await secs(0.3); await settle(); await shot("33_under_classic")
	check("classic: old underwater look", not g.is_underwater() and g.meta.quirks)
	check("classic: corners unjoined", normal >= 4 and w.shape_at(corner) < 4, [normal, w.shape_at(corner)])
	var classic_look: Array = drawn.call()
	check("classic: corner is DRAWN unjoined", classic_look != joined_look, [joined_look.size(), classic_look.size()])
	g.set_quirks(false); await secs(0.3); await settle()
	check("switching off draws the joined corner again", drawn.call() == joined_look)
	check("switching off joins them again", w.shape_at(corner) == normal and g.is_underwater())
	p.pos.y = b.y + 3; await secs(0.2)
	check("back above water", not g.is_underwater())
	# the setting is saved, and copies are independent
	g.set_quirks(true); var data := w.data.duplicate()
	main.leave_world(); await frames(3)
	var original: String = SaveManager.list_worlds()[0].file
	await shot("34_title")
	check("Copy button", await press_button("Copy"))
	var list := SaveManager.list_worlds()
	check("copy is listed", list.size() == 2 and list.any(func(i: Dictionary) -> bool: return i.name.ends_with("(copy)")), list)
	var copy_id: String = list.filter(func(i: Dictionary) -> bool: return i.file != original)[0].file
	main.open_world(SaveManager.load_world(copy_id)); await loaded()
	check("copy matches the original", main.game.world.data == data and main.game.meta.quirks and main.game.meta.seed == 31337)
	main.game.world.write(World.at(b.x, b.y + 2, b.z), BlockDB.id_of("brick"))
	main.leave_world(); await frames(3)
	main.open_world(SaveManager.load_world(original)); await loaded()
	check("changing the copy leaves the original alone", main.game.world.data == data)
	main.leave_world(); await frames(3)
	var old := SaveManager.load_world(original); old.erase("quirks")
	main.open_world(old); await loaded()
	check("older saves open with quirks off", not main.game.meta.quirks)
	main.leave_world()
	for i in SaveManager.list_worlds(): SaveManager.delete_world(i.file)
	print("failures: ", fails); quit(fails)
