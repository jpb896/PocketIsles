extends "res://tests/quickwins.gd"
## Two copies of the game on one machine: --host runs the server, the other joins it.
## They take turns through marker files in user://.
func flag(name: String) -> void:
	FileAccess.open("user://lan_" + name, FileAccess.WRITE).store_string("1")

func until(name: String) -> void:
	var t := Time.get_ticks_msec()
	while not FileAccess.file_exists("user://lan_" + name):
		if Time.get_ticks_msec() - t > 90000:
			check("waiting for " + name, false); quit(1); return
		await process_frame

func seconds(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < s * 1000.0:
		await process_frame

func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	if "--host" in OS.get_cmdline_user_args():
		await host_side()
	else:
		await guest_side()
	print("failures: ", fails)
	quit()

func spot_near(g: Game, dx: int, dy: int) -> Vector3i:
	var c := Vector3i(g.player.pos.floor()) + Vector3i(dx, dy, 3)
	return c

func host_side() -> void:
	for w in SaveManager.list_worlds(): SaveManager.delete_world(w.file)
	for f in DirAccess.get_files_at("user://"):
		if f.begins_with("lan_"): DirAccess.remove_absolute("user://" + f)
	main.open_world({"file": "lan", "name": "Shared", "type": 1, "seed": 5}); await loaded()
	var g: Game = main.game
	main.menus.settings.name = "Host"
	var before := spot_near(g, 3, 5)
	g.world.place(before, BlockDB.id_of("tnt"), 0, [])
	main._pause(); await press_button("Play together"); await shot("70_lan_off")
	check("server starts from the menu", await press_button("Turn server on") and main.net.is_host())
	await shot("71_lan_on")
	main._resume()
	flag("up")
	await until("joined")
	await seconds(0.5)
	g.player.third_person = false
	check("host sees the guest", main.net.peers.size() == 1 and main.net.names == ["Host", "Guest"], main.net.names)
	check("guest's avatar is shown", g.mobs.others.size() == 1)
	g.set_explore(true)
	flag("seen")
	await until("explore_seen")
	g.set_explore(false)
	flag("explore_off")
	await until("placed")
	await seconds(0.3)
	var spot: Vector3i = str_to_var(FileAccess.get_file_as_string("user://lan_spot"))
	check("guest's block reaches the host", g.world.id_at(spot) == BlockDB.id_of("brick"), g.world.id_at(spot))
	check("guest's block is not on the host's undo list", g._undo.is_empty())
	check("guest's animal reaches the host", g.mobs.list.size() == int(FileAccess.get_file_as_string("user://lan_count")))
	# the host steps out with the server left running
	g.meta.stay = true
	main.leave_world()
	await shot("72_away")
	check("server keeps running after the host leaves", main.game == g and g.away and main.net.is_host())
	flag("away")
	await until("away_built")
	await seconds(0.3)
	check("guest builds while the host is away", g.world.id_at(spot + Vector3i.UP) == BlockDB.id_of("planks"))
	main.save(true)
	var saved := SaveManager.load_world("lan")
	var at := World.at(spot.x, spot.y + 1, spot.z)
	check("it is in the host's save", saved.cells.has(float(at)))
	check("host can go back in", await press_button("Go back in") and not g.away and g.visible)
	main._pause(); main.leave_world()
	await seconds(0.3)
	check("stays up on a second leave", main.net.is_host())
	check("server turns off from the title screen", await press_button("Turn server off") and main.game == null and not main.net.is_host())
	flag("off")
	await until("done")

func guest_side() -> void:
	await until("up")
	main.menus.settings.name = "Guest"
	main.menus.show_join()
	var t := Time.get_ticks_msec()
	while main.net.rooms.is_empty() and Time.get_ticks_msec() - t < 8000: await process_frame
	check("game is found on the network", not main.net.rooms.is_empty(), main.net.rooms)
	await shot("73_join")
	main.menus.join_game.emit(main.net.rooms.keys()[0] if not main.net.rooms.is_empty() else "127.0.0.1")
	t = Time.get_ticks_msec()
	while (main.game == null or main._loading) and Time.get_ticks_msec() - t < 30000: await process_frame
	var g: Game = main.game
	check("guest gets the world", g != null and g.guest and g.meta.name == "Shared")
	await seconds(1.0)
	check("guest has the host's block", g.world.data.count(BlockDB.id_of("tnt")) == 1)
	check("guest sees the host and the animals", g.mobs.others.size() == 1 and g.mobs.list.size() > 0, g.mobs.list.size())
	var host_at: Vector3 = g.mobs.others[0].pos
	g.mobs.list.clear()
	g.player.pos = host_at + Vector3(0, 0, -3.5)
	g.player.yaw = PI
	g.player.pitch = -0.1
	await shot("76_sees_host")
	flag("joined")
	await until("seen")
	await seconds(0.5)
	check("guest follows the host's Explore switch", g.meta.explore)
	flag("explore_seen")
	await until("explore_off")
	await seconds(0.5)
	var spot := spot_near(g, -3, 6)
	g.net.ask("place", ["brick", spot, 0, 0.0])
	var n: int = g.mobs.list.size()
	g.net.ask("place", ["mob_cat", spot + Vector3i(2, 0, 0), 0, 0.0])
	await seconds(1.0)
	check("placed block comes back to the guest", g.world.id_at(spot) == BlockDB.id_of("brick"))
	check("new animal comes back to the guest", g.mobs.list.size() == n + 1, [n, g.mobs.list.size()])
	g.player.pos = Vector3(spot) + Vector3(0.5, 2, -2)
	await shot("74_guest")
	check("guest can't undo", not g.undo())
	FileAccess.open("user://lan_spot", FileAccess.WRITE).store_string(var_to_str(spot))
	FileAccess.open("user://lan_count", FileAccess.WRITE).store_string(str(n + 1))
	flag("placed")
	await until("away")
	await seconds(0.5)
	check("host's body disappears when away", g.mobs.others.is_empty())
	g.net.ask("place", ["planks", spot + Vector3i.UP, 0, 0.0])
	await seconds(0.5)
	g.net.ask("erase", [spot])
	await seconds(0.8)
	check("guest can mine while the host is away", g.world.id_at(spot) == 0 and g.mined.get("brick", 0) == 1, g.mined)
	flag("away_built")
	await until("off")
	await seconds(1.5)
	check("turning the server off sends guests out", main.game == null and main.net.mode == Net.Mode.OFF)
	await shot("75_disconnected")
	flag("done")
