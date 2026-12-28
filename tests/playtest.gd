extends SceneTree
## Automated check: godot --script res://tests/playtest.gd -- <screenshot folder>
var out := "/tmp/shots"
var fails := 0
var main: Node

func check(what: String, ok: bool, extra: Variant = "") -> void:
	print(("PASS  " if ok else "FAIL  ") + what + ("  " + str(extra) if str(extra) != "" else ""))
	if not ok: fails += 1

func frames(n: int) -> void:
	for i in n: await process_frame

func secs(s: float) -> void:
	await create_timer(s).timeout

func shot(name: String) -> void:
	# drawing is off between shots to save time; needs --fixed-fps 60
	RenderingServer.render_loop_enabled = true
	await frames(5)
	await RenderingServer.frame_post_draw
	RenderingServer.render_loop_enabled = false
	root.get_texture().get_image().save_jpg(out + "/" + name + ".jpg", 0.9)

func touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i; e.position = root.get_final_transform() * p; e.pressed = down
	Input.parse_input_event(e)

func drag(i: int, p: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i; e.position = root.get_final_transform() * p; e.relative = rel
	Input.parse_input_event(e)

func tap(p: Vector2) -> void:
	touch(5, p, true); await frames(1); touch(5, p, false); await frames(3)

func settle() -> void:
	for i in 20000:
		await process_frame
		OS.delay_msec(1)
		var w: World = main.game.world
		if w._urgent.is_empty() and w._running.is_empty() and not w.busy_writing(): return

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	run()

func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	await shot("01_title")
	IconBaker.texture.get_image().save_png(out + "/icons.png")
	main.menus.show_new_world(); await shot("02_new")
	RenderingServer.render_loop_enabled = false
	var t0 := Time.get_ticks_msec()
	main.open_world({"file": "test1", "name": "Test isle", "type": 0, "seed": 4242})
	while main._loading: await process_frame
	print("load ms ", Time.get_ticks_msec() - t0)
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player; var hud: Hud = main.hud
	await secs(1.0)
	check("player stands on ground", p.on_floor, p.pos)
	await shot("03_spawn")
	# pad for tests
	var base := Vector3i(128, floori(p.pos.y), 128)
	for x in range(-9, 10):
		for z in range(-9, 10):
			for y in range(0, 8):
				var c := base + Vector3i(x, y, z)
				if w.id_at(c) != 0: w.write(World.at(c.x, c.y, c.z), 0)
			var b := base + Vector3i(x, -1, z)
			w.write(World.at(b.x, b.y, b.z), BlockDB.id_of("grass"))
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.5
	g.mobs.list.clear()
	await frames(5)
	# joystick + look at the same time
	var z0 := p.pos.z
	touch(0, Vector2(170, 600), true); await frames(1)
	drag(0, Vector2(170, 520), Vector2(0, -80))
	touch(1, Vector2(800, 300), true); await frames(1)
	drag(1, Vector2(840, 300), Vector2(40, 0))
	await secs(0.5)
	touch(0, Vector2(170, 520), false); touch(1, Vector2(840, 300), false); await frames(2)
	check("stick walks forward", p.pos.z < z0 - 0.8, z0 - p.pos.z)
	check("second finger turns camera", p.yaw < -0.1, p.yaw)
	check("stick released", p.move == Vector2.ZERO)
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.5
	await frames(3)
	# place / break buttons
	hud.select(1)
	var hit := g.aim(g.center_ray())
	await tap(hud._buttons.place[0])
	check("place button builds", w.id_at(hit.spot) == BlockDB.id_of("planks"), hit.spot)
	await tap(hud._buttons.break[0])
	check("clear button removes", w.id_at(hit.spot) == 0)
	await tap(hud._buttons.undo[0])
	check("undo restores", w.id_at(hit.spot) == BlockDB.id_of("planks"))
	await tap(hud._buttons.undo[0])
	check("undo twice", w.id_at(hit.spot) == 0)
	# tap at a world point
	var sp := Vector2(700, 420); var h2 := g.aim(g.screen_ray(sp))
	await tap(sp)
	check("tap builds at finger", w.id_at(h2.spot) == BlockDB.id_of("planks"), h2.spot)
	touch(3, sp, true); await secs(0.7); touch(3, sp, false); await frames(2)
	check("long press clears", w.id_at(h2.spot) == 0)
	var n0 := w.edits.size()
	# jump
	touch(2, hud._buttons.jump[0], true); await secs(0.2)
	check("jump", p.pos.y > base.y + 0.5, p.pos.y - base.y)
	touch(2, hud._buttons.jump[0], false); await secs(0.8)
	# collision
	for y in 3: w.place(base + Vector3i(0, y, -3), BlockDB.id_of("stone"), 0, null)
	p.move = Vector2(0, -1); hud.set_process(false)
	await secs(1.0)
	check("wall stops player", absf(p.pos.z - (base.z - 2 + 0.3)) < 0.02, p.pos.z - base.z)
	w.remove(base + Vector3i(0, 1, -3), null); w.remove(base + Vector3i(0, 2, -3), null)
	await secs(1.2)
	check("auto-jump over one block", p.pos.z < base.z - 3.5, p.pos.z - base.z)
	w.remove(base + Vector3i(0, 0, -3), null)
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO
	p.auto_jump = false
	w.place(base + Vector3i(0, 0, -2), BlockDB.id_of("planks_stairs"), 0, null)
	w.place(base + Vector3i(0, 0, -3), BlockDB.id_of("stone"), 0, null)
	await secs(0.9)
	check("walks up stairs without jumping", p.pos.y > base.y + 0.9 , p.pos - Vector3(base))
	p.auto_jump = true; p.move = Vector2.ZERO
	w.remove(base + Vector3i(0, 0, -2), null); w.remove(base + Vector3i(0, 0, -3), null)
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; hud.set_process(true)
	# door
	var door := base + Vector3i(0, 0, -3)
	for r in 4:
		var bed := base + Vector3i(-5 + r * 3, 0, 5)
		var ok := w.can_place(bed, BlockDB.id_of("bed"), r)
		w.place(bed, BlockDB.id_of("bed"), r, null)
		var other := bed + BlockDB.rotate_offset(Vector3i(0, 0, -1), r)
		check("bed rot %d two cells" % r, ok and w.id_at(other) == 1 and w.owner_of(other) == bed)
		w.remove(other, null)
		check("bed rot %d removed from either half" % r, w.id_at(bed) == 0 and w.id_at(other) == 0)
	w.place(door, BlockDB.id_of("door"), 0, null)
	p.pitch = -0.1; await frames(3)
	check("door blocks", not w.is_free(Vector3(door) + Vector3(0.3, 0, 0), Vector3(door) + Vector3(0.7, 1.8, 1)))
	await tap(Vector2(640, 384))
	check("tap opens door", w.id_at(door) == BlockDB.id_of("door_open"))
	check("open door is passable", w.is_free(Vector3(door) + Vector3(0.3, 0, 0), Vector3(door) + Vector3(0.9, 1.8, 1)))
	w.remove(door, null)
	# bounce pad
	w.place(base, BlockDB.id_of("bounce"), 0, null); p.pos = Vector3(base) + Vector3(0.5, 2, 0.5); p.vel = Vector3.ZERO
	var top := 0.0
	for i in 90: await process_frame; top = maxf(top, p.pos.y - base.y)
	check("bounce pad", top > 3.5, top)
	w.remove(base, null)
	# fly
	await tap(hud._buttons.fly[0])
	touch(2, hud._buttons.jump[0], true); await secs(0.7); touch(2, hud._buttons.jump[0], false); await secs(0.4)
	var fy := p.pos.y; await secs(0.4)
	check("fly up and hover", p.flying and fy > base.y + 4 and absf(p.pos.y - fy) < 0.2, fy - base.y)
	# every block builds + every item can be placed
	var bad := []
	for id in range(2, BlockDB.keys.size()):
		for r in 4:
			var m := Mesher.new(); m.block(id)
			if m.solid.v.is_empty() and m.clear.v.is_empty(): bad.append(BlockDB.keys[id])
		var u := BlockDB.use[id]
		if u.begins_with("swap:") and not BlockDB.by_key.has(u.substr(5)): bad.append(u)
	check("all %d blocks have models" % BlockDB.keys.size(), bad.is_empty(), bad)
	# TNT and undo
	await settle()
	var before := w.data.duplicate()
	var tnt := base + Vector3i(4, 0, -5)
	w.place(tnt, BlockDB.id_of("tnt"), 0, null); w.place(tnt + Vector3i(2, 0, 0), BlockDB.id_of("mega_tnt"), 0, null)
	var with_tnt := w.data.duplicate()
	var batch := []; g._remember(batch); g.ignite(tnt, batch, 0.4)
	await secs(0.55); await shot("04_boom")
	await secs(2.5); await settle()
	check("TNT chain digs a crater", with_tnt != w.data and batch.size() > 800, batch.size() / 2)
	p.pos = Vector3(base) + Vector3(-4, 7, 6); p.yaw = -0.7; p.pitch = -0.6; await shot("05_crater")
	g.undo(); await settle()
	check("undo repairs the crater exactly", w.data == with_tnt)
	w.remove(tnt, null); w.remove(tnt + Vector3i(2, 0, 0), null)
	# mobs
	for k: String in Mobs.SPEED: g.mobs.spawn(k, Vector3(base) + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6)))
	await secs(4.0)
	var sunk := []
	for m in g.mobs.list:
		if m.pos.y < base.y - 6 or not w.is_free(m.pos + Vector3(-0.05, 0.1, -0.05), m.pos + Vector3(0.05, 0.3, 0.05)): sunk.append([m.type, m.pos])
	check("animals stay above ground", sunk.is_empty(), sunk)
	# save / load
	w.place(base + Vector3i(2, 0, 2), BlockDB.id_of("floor_lamp"), 1, null)
	hud.put_in_slot("sofa")
	var snap := w.data.duplicate(); var ne := w.edits.size(); var nm := g.mobs.list.size()
	main.leave_world(); await frames(5)
	check("world is listed", SaveManager.list_worlds().any(func(i: Dictionary) -> bool: return i.file == "test1"))
	main.open_world(SaveManager.load_world("test1"))
	while main._loading: await process_frame
	g = main.game; w = g.world; p = g.player
	check("reload gives identical world", w.data == snap, ne)
	check("reload keeps animals, flying, hotbar", g.mobs.list.size() == nm and p.flying and hud.hotbar[hud.slot] == "sofa")
	check("reload keeps rotation", w.rot_at(base + Vector3i(2, 0, 2)) == 1)
	print("save size KB ", FileAccess.get_file_as_bytes(SaveManager.DIR + "/test1.json").size() / 1024)
	await v011(base)
	await scene(base)
	print("failures: ", fails)
	main.leave_world(); SaveManager.delete_world("test1")
	quit(fails)

func press_button(text: String) -> bool:
	await frames(3)
	for b: Button in main.menus.find_children("*", "Button", true, false):
		if b.text == text and not b.is_queued_for_deletion() and b.is_visible_in_tree():
			await tap(b.get_global_rect().get_center())
			return true
	return false

## New in 0.1.1: emptying the hotbar, placing stone from the bag, and mining.
func v011(base: Vector3i) -> void:
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player; var hud: Hud = main.hud
	var stone := BlockDB.id_of("stone")
	for x in range(-2, 3):
		for z in range(-4, 3):
			for y in 4: w.write(World.at(base.x + x, base.y + y, base.z + z), 0)
			w.write(World.at(base.x + x, base.y - 1, base.z + z), BlockDB.id_of("grass"))
	p.flying = false; p.third_person = false; g.mobs.list.clear()
	p.pos = Vector3(base) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.6
	g.mined.clear(); await frames(5)
	# pick Stone with real taps, then build it
	hud.select(0)
	await tap(hud._bag.get_center())
	main.menus.category = "Blocks"; main.menus.show_bag()
	check("Stone is in the Blocks tab", await press_button("Stone"))
	check("tapping it fills the slot", hud.hotbar[0] == "stone", hud.hotbar[0])
	await frames(3)
	var spot: Vector3i = g.aim(g.center_ray()).spot
	await tap(hud._buttons.place[0])
	check("stone can be placed", w.id_at(spot) == stone)
	w.write(World.at(spot.x, spot.y, spot.z), 0)
	# empty the bar
	await tap(hud._bag.get_center())
	await press_button("Empty slot")
	check("Empty slot button", hud.hotbar[0] == "" and hud.hotbar[1] != "")
	await press_button("Empty all")
	check("Empty all button", hud.hotbar.count("") == 9)
	await shot("14_empty_bag")
	await press_button("Close"); await frames(3)
	var n := w.edits.size()
	var before := w.data.duplicate()
	await tap(hud._buttons.place[0]); await tap(Vector2(700, 420))
	check("empty hand builds nothing", w.data == before)
	# mine underground stone
	var ground := base + Vector3i(0, -1, -2)
	w.write(World.at(ground.x, ground.y, ground.z), stone)
	p.pitch = atan2(-2.1, 2.0); await frames(3)
	var target: Vector3i = g.aim(g.center_ray()).cell
	var key := BlockDB.item_for(w.id_at(target))
	await tap(hud._buttons.break[0])
	check("mining counts the block", g.mined.get(key, 0) == 1, g.mined)
	check("mined item goes to a slot other than the hand", key in hud.hotbar and hud.held().is_empty(), hud.hotbar)
	await tap(hud._buttons.undo[0])
	check("undo takes the count back", not g.mined.has(key))
	await tap(hud._buttons.break[0])
	# full bar: still counted, nothing overwritten
	for i in 9: hud.hotbar[i] = "grass" if i else "planks"
	g._collect("sand", [1, 0])
	check("full hotbar is left alone", not "sand" in hud.hotbar and g.mined.sand == 1)
	check("mined variants map to the bag item", BlockDB.item_for(BlockDB.id_of("door_open")) == "door" and BlockDB.item_for(BlockDB.id_of("tv_off")) == "tv")
	# hold a slot to empty it
	var at: Vector2 = hud._bar.position + Vector2(33, 33)
	touch(4, at, true); await secs(0.9); touch(4, at, false); await frames(2)
	check("holding a slot empties it", hud.hotbar[0] == "" and hud.hotbar[1] == "grass")
	# save and reload
	main.leave_world(); await frames(5)
	main.open_world(SaveManager.load_world("test1"))
	while main._loading: await process_frame
	g = main.game
	check("empty slots and mined list survive reload", hud.hotbar[0] == "" and g.mined.get("sand", 0) == 1 and g.mined.has(key), [hud.hotbar, g.mined])
	await tap(hud._bag.get_center())
	main.menus.category = "Mined"; main.menus.show_bag(); await shot("15_mined")
	await press_button("Remove items"); await press_button("Sand x1")
	check("remove one mined item", not g.mined.has("sand") and g.mined.has(key))
	await press_button("Clear list")
	check("clear mined list", g.mined.is_empty())
	await press_button("Close")
	# a 0.1.0 save has no mined list
	var old := SaveManager.load_world("test1"); old.erase("mined")
	main.leave_world(); await frames(3); main.open_world(old)
	while main._loading: await process_frame
	check("0.1.0 save opens", main.game.mined.is_empty())

func scene(b: Vector3i) -> void:
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player
	var put := func(x: int, y: int, z: int, k: String, r := 0) -> void: w.place(b + Vector3i(x, y, z), BlockDB.id_of(k), r, null)
	for x in range(-4, 5):
		for z in range(-8, -1):
			put.call(x, -1, z, "pale_planks")
			for y in 4:
				if x in [-4, 4] or z == -8 or (z == -2 and not (x == 0 and y < 2)):
					put.call(x, y, z, "glass" if y in [1, 2] and (absi(x) in [2, 3] or z == -5) else "brick")
	for s in 5:
		for x in range(-5, 6):
			for z in [-9 + s, -1 - s]:
				put.call(x, 4 + s, z, "roof_blue")
	put.call(0, 0, -2, "door")
	for i in [["sofa", -2, -7], ["tv", 1, -6], ["floor_lamp", -3, -7], ["fridge", 3, -7], ["oven", 2, -7]]: put.call(i[1], 0, i[2], i[0])
	for i in [[-6, "street_lamp"], [6, "street_lamp"], [-3, "flower_red"], [-2, "flower_yellow"], [2, "flower_blue"], [3, "flower_pink"], [5, "mailbox"], [-5, "bench"], [7,"n_pink"],[8,"n_cyan"]]: put.call(i[0], 0, 0, i[1])
	for x in range(-9, 10): put.call(x, 0, 4, "fence_white") if x != 0 else put.call(x, 0, 4, "gate")
	p.flying = true; p.vel = Vector3.ZERO; p.pos = Vector3(b) + Vector3(8, 4, 10); p.yaw = 0.62; p.pitch = -0.28
	await settle(); await shot("06_house")
	var fpsd := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("draws ", fpsd, " prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	g.set_time(2); await shot("07_night"); g.set_time(1); await shot("08_sunset"); g.set_time(0)
	p.third_person = true; p.pos = Vector3(b) + Vector3(0.5, 0, 2.5); p.flying = false; p.yaw = 0.4; p.pitch = -0.2; await secs(0.4); await shot("09_third"); p.third_person = false
	main._pause(); await shot("10_pause"); main._resume()
	main.hud.set_active(false); 
	for c: String in BlockDB.CATEGORIES: main.menus.category = c; main.menus.show_bag(); await shot("11_bag_" + c)
	main.menus.show_settings(main.menus.show_title); await shot("12_settings")
	main._resume()
	p.flying = true; p.pos = Vector3(b) + Vector3(0, 28, 60); p.yaw = 0; p.pitch = -0.45; await secs(0.3); await shot("13_far")
