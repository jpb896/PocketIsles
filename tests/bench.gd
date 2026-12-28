extends "res://tests/playtest.gd"
## Measures CPU cost per frame under load (drawing switched off) and draw calls.
func wall(n: int) -> float:
	var t := Time.get_ticks_usec()
	for i in n: await process_frame
	return (Time.get_ticks_usec() - t) / 1000.0 / n

func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	print("empty ms/frame ", await wall(200))
	for type in [1, 2]:
		main.open_world({"file": "b%d" % type, "name": "b", "type": type, "seed": 99})
		while main._loading: await process_frame
		main.menus.settings.auto_res = false
		var g: Game = main.game; var p: Player = g.player
		await settle(); await secs(1); await shot("20_type%d" % type)
		if type == 1:
			print("idle game ms/frame ", await wall(300))
			var b := Vector3i(p.pos.floor())
			for i in 80: g.mobs.spawn(Mobs.SPEED.keys()[i % 9], p.pos + Vector3(randf_range(-20, 20), 0.5, randf_range(-20, 20)))
			main.hud.set_process(false); p.move = Vector2(0.3, -1)
			print("80 creatures + walking ms/frame ", await wall(300))
			p.move = Vector2.ZERO; main.hud.set_process(true)
			# a block of 60 TNT
			var bt := []
			var o := Vector3i(p.pos.floor()) + Vector3i(6, 0, 0)
			for x in 5: for y in 3: for z in 4: g.world.place(o + Vector3i(x * 3, y, z * 3), BlockDB.id_of("tnt"), 0, bt)
			await settle()
			g.ignite(o, [], 0.1)
			var worst := 0.0; var sum := 0.0
			for i in 240:
				var t := Time.get_ticks_usec(); await process_frame
				var ms := (Time.get_ticks_usec() - t) / 1000.0; worst = maxf(worst, ms); sum += ms
				if i == 20: p.yaw = -1.5; p.pitch = -0.1; await shot("21_tnt")
			print("60 TNT chain: avg ", sum / 240, " worst ", worst)
			await settle()
			# dense city: 90 towers
			var ids := ["brick", "glass", "c_blue", "marble", "metal", "n_yellow"]
			for i in 100:
				var c := Vector3i(60 + (i % 10) * 14, 23, 60 + (i / 10) * 14)
				var h := 12 + (i * 7) % 24
				for y in h: for x in 8: for z in 8:
					if x in [0, 7] or z in [0, 7]: g.world.write(World.at(c.x + x, c.y + y, c.z + z), BlockDB.id_of("glass" if y % 3 == 1 and x % 3 != 0 else ids[i % 5]))
			await settle()
			p.flying = true; p.pos = Vector3(128, 45, 200); p.vel = Vector3.ZERO; p.yaw = 0; p.pitch = -0.35; await secs(0.2)
			await shot("22_city")
			for hud_on in [true, false]:
				main.hud.visible = hud_on
				RenderingServer.render_loop_enabled = true; await frames(4)
				print("city draws hud=", hud_on, " ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
				RenderingServer.render_loop_enabled = false
			main.hud.visible = true
			var t2 := Time.get_ticks_msec(); SaveManager.save_world(g.save_data([], 0), g.world); print("save main-thread ms ", Time.get_ticks_msec() - t2, " edits ", g.world.edits.size()); SaveManager.wait()
			print("save KB ", FileAccess.get_file_as_bytes(SaveManager.DIR + "/b1.json").size() / 1024, " mem MB ", OS.get_static_memory_usage() / 1048576, " vram ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
			var m0 := Time.get_ticks_usec(); var ck := 0
			for k in range(256 + 80, 256 + 112):
				var org := Vector3i((k & 15) << 4, 16, ((k >> 4) & 15) << 4)
				var s := g.world._snapshot(org); var me := Mesher.new(); me.build(s, {}, PackedVector3Array(), org); ck += 1
			print("mesh ms/chunk ", (Time.get_ticks_usec() - m0) / 1000.0 / ck)
		main.leave_world(); SaveManager.delete_world("b%d" % type); await frames(3)
	quit()
