extends "res://tests/quickwins.gd"
## Signs and emotes in a solo world.
func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	for w in SaveManager.list_worlds(): SaveManager.delete_world(w.file)
	main.open_world({"file": "soc", "name": "s", "type": 1, "seed": 3}); await loaded()
	var g: Game = main.game; var p: Player = g.player; var w: World = g.world
	g.mobs.list.clear()
	var base := Vector3i(p.pos.floor())
	for x in range(-4, 5):
		for z in range(-8, 2):
			for y in range(0, 5): w.write(World.at(base.x + x, base.y + y, base.z + z), 0)
			w.write(World.at(base.x + x, base.y - 1, base.z + z), BlockDB.id_of("grass"))
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.yaw = 0.0; p.pitch = 0.0
	await frames(30)
	var item: Dictionary = BlockDB.item_by_key["sign"]
	var eye := p.pos + Vector3(0, 1.6, 0)
	var ray := func(to: Vector3) -> Array: return [eye, (to - eye).normalized()]
	# standing sign on the ground
	var floor_spot := base + Vector3i(-1, 0, -3)
	check("standing sign placed", g.place(item, ray.call(Vector3(floor_spot) + Vector3(0.5, -0.01, 0.5))) and w.id_at(floor_spot) == BlockDB.id_of("sign"))
	await frames(5)
	check("editor opens after placing", main.menus.page == "sign", main.menus.page)
	var line: LineEdit = main.menus.find_child("Line0", true, false)
	line.text = "Welcome to"; line.text_changed.emit(line.text)
	var two: LineEdit = main.menus.find_child("Line1", true, false)
	two.text = "Pocket Isles!"; two.text_changed.emit(two.text)
	await shot("80_sign_editor")
	main._resume()
	check("text is stored", g.sign_text(floor_spot) == "Welcome to\nPocket Isles!\n\n", g.sign_text(floor_spot))
	# wall sign on the side of a post
	var wall := base + Vector3i(1, 1, -4)
	w.write(World.at(wall.x, wall.y, wall.z), BlockDB.id_of("brick"))
	w.write(World.at(wall.x, wall.y - 1, wall.z), BlockDB.id_of("brick"))
	var hung := wall + Vector3i(0, 0, 1)
	check("wall sign hangs on the side", g.place(item, ray.call(Vector3(wall) + Vector3(0.5, 0.5, 0.99))) and w.id_at(hung) == BlockDB.id_of("wall_sign"), w.id_at(hung))
	await frames(3); main._resume()
	g.set_sign(hung, "Brick house\nno cats\nallowed\n(except Tom)")
	p.pitch = -0.2
	await frames(30); await shot("81_signs")
	check("both signs show text", g._signs.filter(func(l: Label3D) -> bool: return l.visible).size() == 2)
	check("tapping a sign opens it", g.use(ray.call(Vector3(hung) + Vector3(0.5, 0.5, 0.05))))
	await frames(3); check("editor again", main.menus.page == "sign"); main._resume()
	main.save(true)
	g.erase(ray.call(Vector3(wall) + Vector3(0.95, 0.1, 0.99)), {})
	check("wall sign drops with its wall", w.id_at(wall) == 0 and w.id_at(hung) == 0, [w.id_at(wall), w.id_at(hung)])
	g.undo()
	check("undo brings back sign and text", w.id_at(hung) == BlockDB.id_of("wall_sign") and g.sign_text(hung).begins_with("Brick"))
	g.set_explore(true)
	g.use(ray.call(Vector3(hung) + Vector3(0.5, 0.5, 0.05))); await frames(3)
	check("no editing in Explore", main.menus.page != "sign")
	g.set_explore(false)
	# emotes are opt-in alone
	check("emotes off alone by default", not g.emotes_allowed())
	g.meta.emotes_solo = true
	p.yaw = 0.0
	for i in 4:
		g.play_emote(i + 1)
		await secs(0.9)
		check("emote %d shows the player" % (i + 1), g.mobs.avatar.get("emote") == i + 1)
		await shot("82_emote%d" % (i + 1))
	g.play_emote(3); main.hud.set_active(false) # the HUD would overwrite the stick
	p.move = Vector2(0, -1); await frames(3)
	check("moving ends an emote", p.emote == 0)
	p.move = Vector2.ZERO
	main.leave_world()
	main.open_world(SaveManager.load_world("soc")); await loaded()
	g = main.game
	check("signs survive reload", g.sign_text(floor_spot).begins_with("Welcome") and g.sign_text(hung).ends_with("(except Tom)") and g.world.id_at(hung) == BlockDB.id_of("wall_sign"))
	main.leave_world()
	print("failures: ", fails)
	quit()
