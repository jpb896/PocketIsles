extends "res://tests/quickwins.gd"
## Explore, hold-to-break, cracks and hidden Build/Clear buttons.
func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	main.open_world({"file": "modes", "name": "m", "type": 1, "seed": 8}); await loaded()
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player; var hud: Hud = main.hud
	g.mobs.list.clear()
	var b := Vector3i(128, floori(p.pos.y), 128)
	for x in range(-6, 7):
		for z in range(-6, 7):
			for y in 5: w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
	p.pos = Vector3(b) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.6
	await settle(); await frames(5)
	var mid := Vector2(640, 384)
	check("defaults", g.meta.hold == 1.0 and g.meta.buttons and not g.meta.cracks and not g.meta.explore)
	var cell: Vector3i = g.aim(g.center_ray()).cell
	var was := w.id_at(cell)
	touch(3, mid, true); await secs(0.7)
	check("not broken before the hold time", w.id_at(cell) == was)
	check("no cracks when off", not g._crack.visible and g._outline.visible)
	await secs(0.5); touch(3, mid, false); await frames(2)
	check("broken after 1 s", w.id_at(cell) != was)
	g.undo()
	g.meta.cracks = true; g.meta.hold = 2.0
	touch(3, mid, true); await secs(1.2)
	check("build preview hidden while breaking", not g._ghost.visible)
	check("cracks build up", g._crack.visible and g._crack.mesh == g._crack_meshes[2])
	await shot("40_cracks")
	touch(3, mid, false); await frames(3)
	check("letting go resets and keeps the block", not g._crack.visible and w.id_at(cell) == was)
	touch(3, mid, true); await secs(2.2)
	var second := g.aim(g.center_ray()).cell as Vector3i
	await secs(1.0)
	check("next block needs the full time again", w.id_at(cell) != was and second != cell and w.id_at(second) != 0)
	touch(3, mid, false); await frames(3)
	g.undo()
	# Explore
	await tap(hud._buttons.explore[0]); await frames(3)
	check("eye button turns Explore on", g.meta.explore)
	var data := w.data.duplicate()
	var place_at: Vector2 = hud._buttons.place[0]
	await tap(place_at); await tap(mid); await tap(hud._buttons.undo[0])
	touch(3, mid, true); await secs(2.5); touch(3, mid, false); await frames(3)
	check("nothing changes in Explore", w.data == data and not g.undo() and not g.place(hud.held(), g.center_ray()) and not g.erase(g.center_ray(), {}))
	var door := b + Vector3i(0, 0, -2)
	w.place(door, BlockDB.id_of("door"), 0, null); p.pitch = -0.15; await frames(3)
	await tap(mid)
	check("doors still work", w.id_at(door) == BlockDB.id_of("door_open"))
	w.remove(door, null)
	var tnt := b + Vector3i(0, 0, -2)
	w.place(tnt, BlockDB.id_of("tnt"), 0, null); p.pitch = -0.5; await frames(3)
	await tap(mid)
	check("TNT stays put", w.id_at(tnt) == BlockDB.id_of("tnt") and g._primed.is_empty())
	w.remove(tnt, null)
	await shot("41_explore")
	await tap(hud._buttons.explore[0])
	check("eye button turns it off", not g.meta.explore)
	# buttons hidden
	main._pause(); await press_button("World settings"); await shot("42_settings")
	var sw: Button = main.menus.find_child("buttons", true, false)
	sw.pressed.emit()
	check("buttons switch", sw.text == "Off")
	main._resume(); await frames(3)
	check("buttons off", not g.meta.buttons and not hud._shown("place") and not hud._shown("break"))
	var table := b + Vector3i(0, 0, -2)
	w.place(table, BlockDB.id_of("sofa"), 0, null); p.pitch = -0.55; await frames(3)
	hud.select(1)
	var hit := g.aim(g.center_ray())
	check("aiming at the sofa", hit.id == BlockDB.id_of("sofa"), hit)
	await tap(mid)
	check("block in hand builds on furniture", w.id_at(hit.spot) == BlockDB.id_of("planks") and not p.seated)
	g.undo(); hud.hotbar[1] = ""; await frames(2)
	await tap(mid)
	check("empty hand uses it", p.seated)
	p.seated = false
	g.meta.hold = 3.0; g.meta.explore = true
	main.leave_world(); await frames(3)
	main.open_world(SaveManager.load_world("modes")); await loaded()
	var m: Dictionary = main.game.meta
	check("world settings are saved", m.hold == 3.0 and m.cracks and not m.buttons and m.explore, m)
	main.leave_world(); SaveManager.delete_world("modes")
	print("failures: ", fails); quit(fails)
