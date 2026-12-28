extends "res://tests/playtest.gd"
## Builds fence and stair corners, checks their shapes and takes pictures.
func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	main.open_world({"file": "corners", "name": "c", "type": 1, "seed": 5})
	while main._loading: await process_frame
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player
	g.mobs.list.clear()
	var b := Vector3i(128, floori(p.pos.y), 128)
	for x in range(-14, 15):
		for z in range(-14, 15):
			for y in 5: w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
	var put := func(x: int, y: int, z: int, k: String, r: int) -> void:
		w.place(b + Vector3i(x, y, z), BlockDB.id_of(k), r, null)
	# rectangle of fence, placed the way a player would: rails along each side
	for x in range(-7, -1):
		put.call(x, 0, -4, "fence", 0); put.call(x, 0, 1, "fence", 0)
	for z in range(-3, 1):
		put.call(-7, 0, z, "fence", 1); put.call(-2, 0, z, "fence", 1)
	put.call(-5, 0, 1, "gate", 0)
	for z in range(-6, -4): put.call(-4, 0, z, "fence", 1) # T junction
	# hip roof ring: rot r puts the high side towards -Z, -X, +Z, +X
	for x in range(2, 7):
		put.call(x, 0, 1, "roof_stairs", 0); put.call(x, 0, -4, "roof_stairs", 2)
	for z in range(-3, 1):
		put.call(1, 0, z, "roof_stairs", 3); put.call(7, 0, z, "roof_stairs", 1)
	for c in [[1, 1], [7, 1]]: put.call(c[0], 0, c[1], "roof_stairs", 0)
	for c in [[1, -4], [7, -4]]: put.call(c[0], 0, c[1], "roof_stairs", 2)
	# inside corner (L-shaped run)
	for x in range(9, 12): put.call(x, 0, -3, "white_stairs", 0)
	for z in range(-2, 1): put.call(9, 0, z, "white_stairs", 1)
	p.flying = true; p.vel = Vector3.ZERO; p.pos = Vector3(b) + Vector3(2, 6, 6); p.yaw = 0; p.pitch = -0.68
	main.hud.visible = false
	await settle(); await shot("corners")
	if w.has_method("shape_at"):
		await checks(b)
	print("failures: ", fails)
	main.leave_world(); SaveManager.delete_world("corners"); quit(fails)

func checks(b: Vector3i) -> void:
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player
	var shape := func(x: int, z: int) -> int: return w.shape_at(b + Vector3i(x, 0, z))
	# fence corners: bits are -Z 1, -X 2, +Z 4, +X 8
	check("fence corners", shape.call(-7, -4) == 4 + 12 and shape.call(-2, -4) == 4 + 6 and shape.call(-7, 1) == 4 + 9 and shape.call(-2, 1) == 4 + 3,
		[shape.call(-7, -4), shape.call(-2, -4), shape.call(-7, 1), shape.call(-2, 1)])
	check("fence T junction", shape.call(-4, -4) == 4 + 11, shape.call(-4, -4))
	check("straight fence keeps its look", shape.call(-6, -4) == 0 and shape.call(-7, -2) == 1)
	check("fence meets gate", shape.call(-6, 1) == 0 and shape.call(-4, 1) == 0)
	var outer := 0
	for c in [[1, 1], [7, 1], [1, -4], [7, -4]]:
		var s: int = shape.call(c[0], c[1])
		if s >= 4 and (s - 4) % 4 < 2: outer += 1
	check("all four roof corners are outer corners", outer == 4, outer)
	check("straight roof stays straight", shape.call(4, 1) == 0 and shape.call(4, -4) == 2)
	var inner: int = shape.call(9, -3)
	check("L-shaped run makes an inner corner", inner >= 4 and (inner - 4) % 4 >= 2, inner)
	# geometry: at each outer corner the raised quarter faces the middle of the ring
	var good := 0
	for c in [[1, 1, 1, -1], [7, 1, -1, -1], [1, -4, 1, 1], [7, -4, -1, 1]]:
		var cell := b + Vector3i(c[0], 0, c[1])
		var boxes: Array = BlockDB.models[w.id_at(cell)][w.shape_at(cell)]
		var mid: Vector3 = (boxes[1][0] + boxes[1][1]) * 0.5
		if boxes.size() == 2 and signf(mid.x - 0.5) == c[2] and signf(mid.z - 0.5) == c[3]: good += 1
	check("raised quarters point inwards", good == 4, good)
	# every rotation of an inner and outer corner against its neighbours
	var st := BlockDB.id_of("roof_stairs"); var bad := []
	for rot in 4:
		for side in [1, 3]:
			for kind in ["outer", "inner"]:
				var other: int = (rot + side) & 3
				var at: Vector3i = BlockDB.SIDES[rot] if kind == "outer" else -BlockDB.SIDES[rot]
				var s := BlockDB.shape(st, rot, func(o: Vector3i) -> Array: return [st, other] if o == at else [0, 0])
				var raised := []
				for bx: Array in BlockDB.models[st][s].slice(1): raised.append((bx[0] + bx[1]) * 0.5 - Vector3(0.5, 0.75, 0.5))
				var toward := Vector3(BlockDB.SIDES[other])
				var ok := s >= 4 and raised.any(func(v: Vector3) -> bool: return v.dot(toward) > 0.1)
				if kind == "outer": ok = ok and raised.size() == 1 and raised[0].dot(Vector3(BlockDB.SIDES[rot])) > 0.1
				else: ok = ok and raised.size() == 2
				if not ok: bad.append([rot, other, kind, s])
	check("corners correct at every rotation", bad.is_empty(), bad)
	check("fence corner blocks movement", not w.is_free(Vector3(b) + Vector3(-7 + 0.45, 0.2, -4 + 0.8), Vector3(b) + Vector3(-7 + 0.55, 0.8, -4 + 0.95)))
	# breaking a neighbour straightens the corner again, and undo brings it back
	var batch := []
	w.remove(b + Vector3i(-7, 0, -3), batch)
	check("removing a neighbour straightens the fence", shape.call(-7, -4) == 0, shape.call(-7, -4))
	w.queue_restore(batch); w.finish_writes()
	check("restoring brings the corner back", shape.call(-7, -4) == 16)
	# a corner whose other half is in the next chunk (x = 143 | 144)
	var here := b + Vector3i(16, 0, 12)
	var there := here + Vector3i(-1, 0, 0)
	w.place(here, st, 1, null); w.place(there, st, 2, null)
	await settle()
	var org := Vector3i((here.x >> 4) << 4, (here.y >> 4) << 4, (here.z >> 4) << 4)
	var ck := (org.x >> 4) | ((org.z >> 4) << 4) | ((org.y >> 4) << 8)
	var high := func(rots: Dictionary) -> int:
		var m := Mesher.new(); m.build(w._snapshot(org), rots, PackedVector3Array(), org)
		var n := 0
		for v in m.solid.v:
			var q := v + Vector3(org)
			if q.x >= here.x and q.x <= here.x + 0.5 and q.z > here.z + 0.6 and q.z <= here.z + 1 and q.y == here.y + 1: n += 1
		return n
	check("test pair sits across a chunk edge", (here.x >> 4) != (there.x >> 4) and w.shape_at(here) >= 4)
	check("mesh matches collision across a chunk edge", high.call(w._rots_near(ck)) != high.call(w.rots[ck]))
	p.pos = Vector3(b) + Vector3(-3, 4, 5); p.yaw = 0.25; p.pitch = -0.62; await shot("corners_fence")
	p.pos = Vector3(b) + Vector3(8, 4, 5); p.yaw = 0.3; p.pitch = -0.62; await shot("corners_stairs")
