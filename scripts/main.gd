extends Node
## Starting point: loads settings, shows menus, opens and closes worlds.

const AUTOSAVE := 45.0

var menus: Menus
var hud: Hud
var sfx: Sfx
var game: Game
var stats: Label
var net: Net
var _dropped := "" ## why a guest was cut off while still loading

var _mats: Array[ShaderMaterial] = []
var _mob_mat: ShaderMaterial
var _save_in := AUTOSAVE
var _stat_in := 0.0
var _scale := 0.7
var _slow_for := 0.0
var _loading := false


func _ready() -> void:
	randomize()
	BlockDB.setup()
	Mesher.setup()
	var tiles := TileFactory.build()
	for path: String in ["res://shaders/block.gdshader", "res://shaders/block_blend.gdshader"]:
		var m := ShaderMaterial.new()
		m.shader = load(path)
		m.set_shader_parameter("tiles", tiles)
		_mats.append(m)
	_mats[1].set_shader_parameter("water_layer", float(TileFactory.layer("water")))
	_mob_mat = ShaderMaterial.new()
	_mob_mat.shader = load("res://shaders/mob.gdshader")
	sfx = Sfx.new()
	add_child(sfx)
	var baker := IconBaker.new()
	add_child(baker)
	await baker.bake(_mats, _mob_mat)
	baker.queue_free()

	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	hud.visible = false
	ui.add_child(hud)
	stats = Label.new()
	stats.position = Vector2(112, 40)
	stats.add_theme_font_size_override("font_size", 18)
	stats.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	stats.add_theme_constant_override("outline_size", 5)
	stats.visible = false
	ui.add_child(stats)
	net = Net.new()
	net.name = "Net" # must be the same path on every device
	add_child(net)
	menus = Menus.new()
	menus.hud = hud
	menus.net = net
	ui.add_child(menus)
	if hud.pc: # computers can afford full resolution by default
		menus.settings.res = 100
		get_window().mode = Window.MODE_MAXIMIZED
		get_window().min_size = Vector2i(960, 600)
	menus.settings.merge(SaveManager.load_settings(), true)
	hud.toggle_fullscreen.connect(_toggle_fullscreen)
	menus.play_world.connect(open_world)
	menus.delete_world.connect(SaveManager.delete_world)
	menus.resume.connect(_resume)
	menus.quit_to_title.connect(leave_world)
	menus.server_switched.connect(_switch_server)
	menus.return_to_server.connect(_return_to_server)
	menus.join_game.connect(func(address: String) -> void:
		menus.show_connecting()
		net.join(address, menus.settings.name))
	menus.stop_joining.connect(menus.show_title)
	net.welcomed.connect(func(data: Dictionary) -> void:
		data["hotbar"] = menus.settings.get("lan_bar", [])
		open_world(data))
	net.rooms_changed.connect(func() -> void:
		if menus.page == "join":
			menus.list_rooms())
	net.players_changed.connect(func() -> void:
		if menus.page == "away":
			menus.show_title()
		elif menus.page == "lan":
			menus.show_lan(game.meta.name))
	net.failed.connect(func(reason: String) -> void:
		menus.show_message("Couldn't join", reason, menus.show_title))
	net.ended.connect(_disconnected)
	menus.setting_changed.connect(_apply_settings)
	menus.quirks_changed.connect(func(on: bool) -> void: game.set_quirks(on))
	menus.picked.connect(func(key: String) -> void:
		hud.put_in_slot(key)
		sfx.play("tap")
		_resume())
	hud.open_bag.connect(func() -> void:
		hud.set_active(false)
		menus.show_bag())
	hud.open_menu.connect(_pause)
	hud.open_chat.connect(func() -> void:
		hud.set_active(false)
		menus.show_chat(), CONNECT_DEFERRED)
	hud.open_emotes.connect(func() -> void:
		hud.set_active(false)
		menus.show_emotes(), CONNECT_DEFERRED)
	net.chatted.connect(func() -> void:
		if menus.page == "chat":
			menus.list_chat())
	_apply_settings()
	menus.show_title()


func open_world(data: Dictionary) -> void:
	if _loading:
		return
	_loading = true
	var bar := menus.show_loading(data.name)
	await get_tree().process_frame
	await get_tree().process_frame
	game = Game.new()
	add_child(game)
	game.setup(data, _mats, _mob_mat, sfx)
	net.attach(game)
	game.edit_sign.connect(func(cell: Vector3i) -> void:
		hud.set_active(false)
		menus.show_sign(cell), CONNECT_DEFERRED)
	game.player.set_process(false)
	game.mobs.set_process(false)
	_apply_settings()
	while game.world.ready_ratio < 1.0:
		bar.value = game.world.ready_ratio
		await get_tree().process_frame
	game.player.set_process(true)
	game.mobs.set_process(true)
	menus.close()
	hud.start(game, data.get("hotbar", []), int(data.get("slot", 0)))
	_save_in = AUTOSAVE
	_loading = false
	_apply_settings()
	if _dropped:
		var reason := _dropped
		_dropped = ""
		_disconnected(reason)


func leave_world() -> void:
	if net.is_host() and game.meta.stay:
		save()
		hud.set_active(false)
		game.set_away(true)
		sfx.enabled = false
		stats.visible = false
		menus.show_title()
		return
	save()
	_close_world()
	menus.show_title()


func _close_world() -> void:
	if game.guest:
		menus.settings["lan_bar"] = hud.hotbar.duplicate()
		SaveManager.save_settings(menus.settings)
	net.stop()
	hud.set_active(false)
	hud.game = null
	stats.visible = false
	get_viewport().disable_3d = false
	game.world.shutdown()
	game.queue_free()
	game = null
	net.game = null
	SaveManager.wait()
	sfx.enabled = menus.settings.sound


func _switch_server(on: bool) -> void:
	if on:
		net.game = game
		if not net.host(menus.settings.name):
			menus.show_message("Couldn't start the server", "Another copy of the game may already be running one.",
				menus.show_lan.bind(game.meta.name))
			return
		menus.show_lan(game.meta.name)
	elif game.away:
		save()
		_close_world()
		menus.show_title()
	else:
		net.stop()
		menus.show_lan(game.meta.name)


func _return_to_server() -> void:
	game.set_away(false)
	menus.close()
	_apply_settings()
	hud.set_active(true)


func _disconnected(reason: String) -> void:
	if _loading:
		_dropped = reason
		return
	if game and game.guest:
		_close_world()
	menus.show_message("Disconnected", reason, menus.show_title)


func save(now := false) -> void:
	if game and not _loading and not game.guest:
		SaveManager.save_world(game.save_data(hud.hotbar, hud.slot), game.world, now)
		game.changed = false
		_save_in = AUTOSAVE


func _pause() -> void:
	hud.set_active(false)
	menus.show_pause(game.meta.name)


func _resume() -> void:
	menus.close()
	hud.set_active(true)


func _toggle_fullscreen() -> void:
	menus.settings.full = not menus.settings.full
	_apply_settings()


## Esc and E close whatever is open over the world.
func _unhandled_input(e: InputEvent) -> void:
	if not (hud and hud.pc) or not e is InputEventKey or not e.pressed or e.echo:
		return
	if e.keycode == KEY_F11:
		_toggle_fullscreen()
	elif game and not _loading and not game.away and menus.is_open() and e.keycode in [KEY_ESCAPE, KEY_E]:
		_resume()
		get_viewport().set_input_as_handled()


func _apply_settings() -> void:
	var s := menus.settings
	if hud.pc:
		var full := get_window().mode == Window.MODE_FULLSCREEN
		if full != s.full:
			get_window().mode = Window.MODE_FULLSCREEN if s.full else Window.MODE_MAXIMIZED
	_scale = s.res / 100.0
	get_viewport().scaling_3d_scale = _scale
	sfx.enabled = s.sound and not (game and game.away)
	var tiles := TileFactory.build(s.detail)
	for mat in _mats:
		mat.set_shader_parameter("tiles", tiles)
	_mats[1].set_shader_parameter("fancy", s.detail)
	if game:
		game.set_textures(tiles)
	hud.sensitivity = s.sens
	stats.visible = s.stats and game != null and not game.away
	if game:
		game.set_view_distance(s.view)
		game.player.auto_jump = s.auto_jump
	SaveManager.save_settings(s)


func _process(dt: float) -> void:
	if game == null or _loading:
		return
	_save_in -= dt
	if _save_in <= 0.0:
		_save_in = AUTOSAVE
		if game.changed:
			save()
	_stat_in -= dt
	if _stat_in > 0.0:
		return
	_stat_in = 0.5
	var fps := Engine.get_frames_per_second()
	if stats.visible:
		stats.text = "%d FPS   %d draw calls   %dk triangles   %d%% res   %d MB" % [fps,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			roundi(get_viewport().scaling_3d_scale * 100.0),
			(OS.get_static_memory_usage() + RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576]
	if menus.settings.auto_res:
		_slow_for = _slow_for + 0.5 if fps < 56.0 else 0.0
		if _slow_for >= 2.0 and _scale > 0.5:
			_slow_for = 0.0
			_scale = maxf(0.5, _scale - 0.05)
			get_viewport().scaling_3d_scale = _scale


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			save(true)
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			# switching windows pauses, so no key or button stays stuck down
			if hud and hud.pc and hud.active:
				_pause()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_back()


func _back() -> void:
	if _loading or menus == null:
		return
	if game == null:
		if menus.page == "title":
			get_tree().quit()
		else:
			menus.show_title()
	elif game.away:
		if menus.page != "away":
			menus.show_title()
	elif menus.is_open():
		_resume()
	else:
		_pause()
