extends "res://tests/quickwins.gd"
## The new blocks, shapes, farm things and food.
func run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame
	RenderingServer.render_loop_enabled = false
	main.menus.settings.detail = false
	main.open_world({"file": "blk", "name": "b", "type": 1, "seed": 8}); await loaded()
	main.menus.settings.auto_res = false
	var g: Game = main.game; var w: World = g.world; var p: Player = g.player
	g.mobs.list.clear()
	print("ids used: ", BlockDB.keys.size(), "  items: ", BlockDB.items.size())
	check("fits the one-byte limit", BlockDB.keys.size() <= 256)
	var b := Vector3i(128, floori(p.pos.y) + 3, 128)
	for x in range(-12, 13):
		for z in range(-16, 6):
			w.write(World.at(b.x + x, b.y - 1, b.z + z), BlockDB.id_of("grass"))
			for y in 8: w.write(World.at(b.x + x, b.y + y, b.z + z), 0)
	var new_from := BlockDB.items.size()
	var shown := ["brick_white", "brick_grey", "brick_black", "brick_dark_red", "brick_pale", "white_planks", "black_planks",
		"spruce_planks", "obsidian", "dark_marble", "roof_black", "glass_dark",
		"brick_white_stairs", "obsidian_slab", "pillar_wood", "pillar_marble", "window_wood", "window_white", "door_dark", "door_black", "fence_metal", "fireplace", "piano", "shelf",
		"farmland", "wheat", "carrot_crop", "scarecrow", "trough", "barrel", "crate", "well", "wheelbarrow",
		"apple", "bread", "cake", "pizza", "burger", "melon", "cookie", "ice_cream"]
	var placed := 0
	for n in shown.size():
		var key: String = shown[n]
		var c := b + Vector3i(-10 + (n % 12) * 2 - 1, 0, -13 + (n / 12) * 3)
		if BlockDB.item_by_key.has(key) and w.can_place(c, BlockDB.id_of(key), 0):
			w.place(c, BlockDB.id_of(key), 0, null); placed += 1
	check("every new block can be placed", placed == shown.size(), [placed, shown.size()])
	var extra := ["glass_red", "glass_orange", "glass_yellow", "glass_green", "glass_purple", "glass_black", "gold", "copper",
		"diamond", "emerald", "ruby", "amethyst", "mossy_cobble", "sandstone", "sandstone_slab", "sandstone_stairs",
		"teddy", "globe", "washer", "aquarium", "snowman", "festive_tree", "parasol", "lounger", "barbecue", "birdhouse",
		"tent", "fountain"]
	var put := 0
	for n in extra.size():
		var c := b + Vector3i(-9 + (n % 10) * 2, 0, 20 + (n / 10) * 3)
		for dz in range(-1, 2): w.write(World.at(c.x, c.y - 1, c.z + dz), BlockDB.id_of("grass"))
		for y in 3: w.write(World.at(c.x, c.y + y, c.z), 0)
		if BlockDB.item_by_key.has(extra[n]) and w.can_place(c, BlockDB.id_of(extra[n]), 0):
			w.place(c, BlockDB.id_of(extra[n]), 0, null); put += 1
	check("every extra block can be placed", put == extra.size(), [put, extra.size()])
	p.pos = Vector3(b) + Vector3(0.5, 4, 30.5); p.set_flying(true); p.yaw = 0; p.pitch = -0.45
	await settle(); await frames(5); await shot("72_extra_blocks")
	p.pos = Vector3(b) + Vector3(0.5, 3, 0.5); p.set_flying(true); p.yaw = 0; p.pitch = -0.45
	await settle(); await frames(5); await shot("70_new_blocks")
	p.set_flying(false)
	# eating
	var apple := b + Vector3i(0, 0, -2)
	w.place(apple, BlockDB.id_of("apple"), 0, null)
	p.pos = Vector3(b) + Vector3(0.5, 0, 0.5); p.vel = Vector3.ZERO; p.pitch = -0.62; await frames(4)
	check("aiming at the apple", g.aim(g.center_ray()).get("id") == BlockDB.id_of("apple"))
	g.meta.explore = true; g.use(g.center_ray())
	check("Explore keeps the food", w.id_at(apple) == BlockDB.id_of("apple"))
	g.meta.explore = false; g.use(g.center_ray())
	check("eating removes it", w.id_at(apple) == 0)
	g.undo()
	check("undo brings it back", w.id_at(apple) == BlockDB.id_of("apple"))
	for c: String in ["Shapes", "Food", "Blocks"]:
		main.menus.category = c; main.menus.show_bag(); await shot("71_bag_" + c)
	main._resume()
	main.leave_world(); SaveManager.delete_world("blk")
	print("failures: ", fails); quit(fails)
