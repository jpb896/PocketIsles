class_name Menus
extends Control
## Title screen, inventory, pause menu and settings.

signal play_world(data: Dictionary)
signal delete_world(file: String)
signal resume
signal quit_to_title
signal picked(key: String)
signal setting_changed
signal quirks_changed(on: bool)
signal server_switched(on: bool)
signal return_to_server
signal join_game(address: String)
signal stop_joining

const VIEW := [64, 96, 128, 176]
const RES := [50, 60, 70, 85, 100]
const MINED := "Mined"

var settings := {"view": 96, "res": 70, "auto_res": true, "sens": 1.0, "sound": true, "auto_jump": true, "stats": true, "full": false, "detail": false, "name": "Player"}
var category: String = BlockDB.CATEGORIES[0]
var hud: Hud
var removing := false ## Mined tab: tapping an item throws it away
var net: Net
var page := "" ## the screen that is up, so it can be redrawn when players change

var _screen: Control
var _after_settings := Callable()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = _make_theme()


static func box(col: Color, radius := 16, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	t.set_stylebox("normal", "Button", box(Color("2f6fd6")))
	t.set_stylebox("hover", "Button", box(Color("3a7ce6")))
	t.set_stylebox("pressed", "Button", box(Color("2458b0")))
	t.set_stylebox("disabled", "Button", box(Color("4a5266")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PanelContainer", box(Color(0.1, 0.13, 0.21, 0.97), 24, 24))
	t.set_stylebox("normal", "LineEdit", box(Color("1c2436"), 14))
	t.set_stylebox("focus", "LineEdit", box(Color("26314a"), 14))
	t.set_constant("separation", "VBoxContainer", 12)
	t.set_constant("separation", "HBoxContainer", 12)
	return t


func is_open() -> bool:
	return _screen != null


func close() -> void:
	page = ""
	if _screen:
		_screen.queue_free()
		_screen = null


func _open(shade: Color) -> Control:
	close()
	_screen = ColorRect.new()
	_screen.color = shade
	_screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_screen)
	return _screen


func _panel(width: float, height := 0.0) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_screen.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(width, height)
	center.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	return v


func _button(parent: Node, text: String, action: Callable, color := Color.TRANSPARENT) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 60
	b.focus_mode = FOCUS_NONE
	if color.a > 0.0:
		b.add_theme_stylebox_override("normal", box(color))
		b.add_theme_stylebox_override("hover", box(color.lightened(0.08)))
		b.add_theme_stylebox_override("pressed", box(color.darkened(0.15)))
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _label(parent: Node, text: String, font_size := 24, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


# --- title -------------------------------------------------------------------

func show_title() -> void:
	if net.is_host():
		_show_server_running()
		return
	if net.mode != Net.Mode.OFF:
		net.stop()
	_open(Color("5cb0ea"))
	page = "title"
	var g := Gradient.new()
	g.set_color(0, Color("3f8fe0"))
	g.set_color(1, Color("c9ecfa"))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	gt.width = 8
	gt.height = 256
	var bg := TextureRect.new()
	bg.texture = gt
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_screen.add_child(bg)
	var decor := ["tree_oak", "mob_sheep", "tnt", "sofa", "mob_cat", "tree_cherry"]
	var spots := [Vector2(0.09, 0.62), Vector2(0.14, 0.27), Vector2(0.05, 0.88), Vector2(0.93, 0.8), Vector2(0.87, 0.26), Vector2(0.92, 0.52)]
	for i in decor.size():
		var t := TextureRect.new()
		t.texture = IconBaker.icon(BlockDB.item_by_key[decor[i]].index)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.size = Vector2(150, 150)
		t.set_anchors_preset(PRESET_TOP_LEFT)
		t.position = get_viewport_rect().size * spots[i] - Vector2(75, 75)
		_screen.add_child(t)
	var v := _panel(760, 600)
	var title := _label(v, "Pocket Isles", 52)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(rows)
	var worlds := SaveManager.list_worlds()
	if worlds.is_empty():
		_label(rows, "No worlds yet. Create one to start building.", 24, Color("b8c6e0"))
	for w in worlds:
		var row := HBoxContainer.new()
		rows.add_child(row)
		var b := _button(row, "%s\n%s, %s changes" % [w.name, Terrain.TYPES[int(w.type)], int(w.get("blocks", 0))], func() -> void:
			var d := SaveManager.load_world(w.file)
			if d.is_empty():
				show_message("Couldn't open this world", "The save file can't be read.", show_title)
			else:
				play_world.emit(d))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 84
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.mouse_filter = MOUSE_FILTER_PASS
		_button(row, "Copy", func() -> void:
			if SaveManager.duplicate_world(w.file) == "":
				show_message("Couldn't copy this world", "The save file can't be read or written.", show_title)
			else:
				show_title(), Color("44506b"))
		_button(row, "Delete", func() -> void: _confirm_delete(w), Color("5a3a48"))
	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	_button(bottom, "New world", show_new_world, Color("2f9e5b")).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(bottom, "Join a game", show_join, Color("2f6fd6"))
	_button(bottom, "Settings", func() -> void: show_settings(show_title), Color("44506b"))
	if hud.pc:
		_button(bottom, "Quit", func() -> void: get_tree().quit(), Color("5a3a48"))


func _name_row(parent: Node) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, "Your name").size_flags_horizontal = SIZE_EXPAND_FILL
	var edit := LineEdit.new()
	edit.name = "PlayerName"
	edit.text = settings.name
	edit.max_length = 16
	edit.custom_minimum_size = Vector2(300, 54)
	edit.select_all_on_focus = true
	edit.text_changed.connect(func(t: String) -> void:
		settings.name = t.strip_edges() if t.strip_edges() else "Player"
		setting_changed.emit())
	row.add_child(edit)


func show_join() -> void:
	net.browse()
	_open(Color("3f8fe0"))
	page = "join"
	var v := _panel(720)
	_label(v, "Join a game", 36)
	_name_row(v)
	var rooms := VBoxContainer.new()
	rooms.name = "Rooms"
	v.add_child(rooms)
	list_rooms()
	var row := HBoxContainer.new()
	v.add_child(row)
	var address := LineEdit.new()
	address.name = "Address"
	address.placeholder_text = "Or type the host's address"
	address.custom_minimum_size.y = 60
	address.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(address)
	_button(row, "Join", func() -> void: join_game.emit(address.text.strip_edges()), Color("2f9e5b"))
	_button(v, "Back", show_title, Color("44506b"))


## Only the list is redrawn, so typing isn't interrupted.
func list_rooms() -> void:
	var rooms: VBoxContainer = _screen.find_child("Rooms", true, false)
	for c in rooms.get_children():
		c.queue_free()
	if net.rooms.is_empty():
		_label(rooms, "Looking for games on this Wi-Fi...", 22, Color("b8c6e0"))
	for a: String in net.rooms:
		var r: Dictionary = net.rooms[a]
		_button(rooms, "%s   (%d/%d)" % [r.name, r.players, Net.MAX_PLAYERS], func() -> void: join_game.emit(a), Color("2f9e5b"))


func show_connecting() -> void:
	_open(Color("3f8fe0"))
	page = "connecting"
	var v := _panel(560)
	_label(v, "Connecting...", 32)
	_button(v, "Cancel", func() -> void: stop_joining.emit(), Color("44506b"))


## Kept to the top of the screen, clear of an on-screen keyboard.
func _top_panel(width: float) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	center.offset_top = 12
	_screen.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size.x = width
	p.add_theme_stylebox_override("panel", box(Color(0.1, 0.13, 0.21, 0.97), 18, 14))
	center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	return v


func show_chat() -> void:
	_open(Color(0, 0, 0, 0.2))
	page = "chat"
	var v := _top_panel(900)
	var history := VBoxContainer.new()
	history.name = "History"
	history.add_theme_constant_override("separation", 0)
	v.add_child(history)
	list_chat()
	var row := HBoxContainer.new()
	v.add_child(row)
	var line := LineEdit.new()
	line.name = "Say"
	line.placeholder_text = "Say something"
	line.max_length = 80
	line.custom_minimum_size.y = 54
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(line)
	var send := func() -> void:
		hud.game.say(line.text)
		resume.emit()
	line.text_submitted.connect(func(_t: String) -> void: send.call())
	_button(row, "Send", send, Color("2f9e5b"))
	_button(row, "Close", func() -> void: resume.emit(), Color("5a3a48"))
	line.grab_focus.call_deferred()


func list_chat() -> void:
	var history: VBoxContainer = _screen.find_child("History", true, false)
	for c in history.get_children():
		c.queue_free()
	for l: Array in net.log.slice(-6):
		_label(history, "%s: %s" % [l[0], l[1]], 20, Color("dbe5f7")).clip_text = true


func show_emotes() -> void:
	_open(Color(0, 0, 0, 0.15))
	page = "emotes"
	var v := _top_panel(760)
	var row := HBoxContainer.new()
	v.add_child(row)
	for i in Game.EMOTES.size():
		_button(row, Game.EMOTES[i], func() -> void:
			resume.emit()
			hud.game.play_emote(i + 1)).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(row, "Close", func() -> void: resume.emit(), Color("5a3a48"))


## Four lines, saved as they are typed so nothing is lost however it closes.
func show_sign(cell: Vector3i) -> void:
	_open(Color(0, 0, 0, 0.2))
	page = "sign"
	var v := _top_panel(520)
	var top := HBoxContainer.new()
	v.add_child(top)
	_label(top, "Write on the sign").size_flags_horizontal = SIZE_EXPAND_FILL
	_button(top, "Done", func() -> void: resume.emit(), Color("2f9e5b")).custom_minimum_size = Vector2(120, 46)
	var old := hud.game.sign_text(cell).split("\n")
	var edits: Array[LineEdit] = []
	var write := func(_t: String) -> void:
		hud.game.set_sign(cell, "\n".join(edits.map(func(e: LineEdit) -> String: return e.text)))
	for i in 4:
		var e := LineEdit.new()
		e.name = "Line%d" % i
		e.text = old[i] if i < old.size() else ""
		e.max_length = 15
		e.alignment = HORIZONTAL_ALIGNMENT_CENTER
		e.custom_minimum_size.y = 46
		e.placeholder_text = "Line %d" % (i + 1)
		e.add_theme_stylebox_override("normal", box(Color("2a3550"), 10, 8))
		e.add_theme_stylebox_override("focus", box(Color("3a4a70"), 10, 8))
		e.text_changed.connect(write)
		v.add_child(e)
		edits.append(e)
	for i in 4:
		edits[i].text_submitted.connect(func(_t: String) -> void:
			if i < 3:
				edits[i + 1].grab_focus()
			else:
				resume.emit())
	edits[0].grab_focus.call_deferred()


## The title screen while this device is still running a server.
func _show_server_running() -> void:
	_open(Color("3f8fe0"))
	page = "away"
	var v := _panel(720)
	_label(v, "Your server is still running", 36)
	_label(v, "%s: %d playing" % [hud.game.meta.name, net.names.size() - 1], 24, Color("b8c6e0"))
	_label(v, "Keep Pocket Isles open and on screen, or the others will freeze.", 20, Color("b8c6e0"))
	_button(v, "Go back in", func() -> void: return_to_server.emit(), Color("2f9e5b"))
	_button(v, "Turn server off", func() -> void: server_switched.emit(false), Color("c0433c"))
	_button(v, "Settings", func() -> void: show_settings(show_title), Color("44506b"))


## The host's LAN controls, from the pause menu.
func show_lan(world_name: String) -> void:
	_open(Color(0, 0, 0, 0.4))
	page = "lan"
	var meta: Dictionary = hud.game.meta
	var v := _panel(720)
	_label(v, "Play together", 34)
	var on := net.is_host()
	if on:
		var addresses := ", ".join(Net.lan_addresses())
		_label(v, "Server on. Others choose Join a game.", 24, Color("7ee2a0"))
		_label(v, "Address: " + (addresses if addresses else "not found, check the Wi-Fi"), 22, Color("b8c6e0"))
		_label(v, "Playing: " + ", ".join(net.names), 22, Color("b8c6e0")).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		_name_row(v)
		_label(v, "Up to %d players on the same Wi-Fi." % Net.MAX_PLAYERS, 22, Color("b8c6e0"))
	_world_choice(v, "Keep running when I leave", "stay", [false, true])
	_label(v, "On: Save and leave takes you out, and the others play on.", 20, Color("b8c6e0"))
	_world_choice(v, "Chat", "chat", [true, false])
	_world_choice(v, "Emotes", "emotes", [true, false])
	_button(v, "Turn server off" if on else "Turn server on", func() -> void: server_switched.emit(not on),
		Color("c0433c" if on else "2f9e5b"))
	_button(v, "Back", show_pause.bind(world_name), Color("44506b"))


func show_new_world() -> void:
	_open(Color("3f8fe0"))
	var v := _panel(720)
	_label(v, "New world", 36)
	var edit := LineEdit.new()
	edit.text = "My world %d" % (SaveManager.list_worlds().size() + 1)
	edit.max_length = 30
	edit.custom_minimum_size.y = 60
	edit.select_all_on_focus = true
	v.add_child(edit)
	_label(v, "Landscape", 22, Color("b8c6e0"))
	var row := HBoxContainer.new()
	v.add_child(row)
	var chosen := [0]
	var group := []
	var paint := func() -> void:
		for i in group.size():
			group[i].add_theme_stylebox_override("normal", box(Color("2f6fd6") if i == chosen[0] else Color("39435c")))
	for i in Terrain.TYPES.size():
		var b := _button(row, Terrain.TYPES[i], func() -> void:
			chosen[0] = i
			paint.call())
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		group.append(b)
	paint.call()
	_label(v, "Seed", 22, Color("b8c6e0"))
	var seed_row := HBoxContainer.new()
	v.add_child(seed_row)
	var seed_edit := LineEdit.new()
	seed_edit.name = "Seed"
	seed_edit.placeholder_text = "Leave empty for a random world"
	seed_edit.max_length = 40
	seed_edit.custom_minimum_size.y = 60
	seed_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	seed_row.add_child(seed_edit)
	# a pasted code such as "Flat:123" also picks its landscape
	var follow := func(text: String) -> void:
		chosen[0] = Terrain.read_seed(text if ":" in text else "", chosen[0]).type
		paint.call()
	seed_edit.text_changed.connect(follow)
	_button(seed_row, "Paste", func() -> void:
		seed_edit.text = DisplayServer.clipboard_get().strip_edges().left(40)
		follow.call(seed_edit.text), Color("44506b"))
	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	_button(bottom, "Back", show_title, Color("44506b"))
	_button(bottom, "Create world", func() -> void:
		var title := edit.text.strip_edges()
		var picked_seed := Terrain.read_seed(seed_edit.text, chosen[0])
		play_world.emit({"file": SaveManager.new_file_id(), "name": title if title else "My world",
			"type": picked_seed.type, "seed": picked_seed.seed}), Color("2f9e5b")).size_flags_horizontal = SIZE_EXPAND_FILL


func _confirm_delete(w: Dictionary) -> void:
	_open(Color("3f8fe0"))
	var v := _panel(620)
	_label(v, "Delete \"%s\"?" % w.name, 32)
	_label(v, "This can't be undone.", 24, Color("b8c6e0"))
	var row := HBoxContainer.new()
	v.add_child(row)
	_button(row, "Keep it", show_title, Color("44506b")).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(row, "Delete world", func() -> void:
		delete_world.emit(w.file)
		show_title(), Color("c0433c")).size_flags_horizontal = SIZE_EXPAND_FILL


func show_message(title: String, text: String, next: Callable) -> void:
	_open(Color("3f8fe0"))
	var v := _panel(620)
	_label(v, title, 32)
	_label(v, text, 24, Color("b8c6e0"))
	_button(v, "OK", next)


func show_loading(world_name: String) -> ProgressBar:
	_open(Color("3f8fe0"))
	var v := _panel(560)
	_label(v, world_name, 32)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.001
	bar.show_percentage = false
	bar.custom_minimum_size.y = 24
	bar.add_theme_stylebox_override("background", box(Color("1c2436"), 12, 0))
	bar.add_theme_stylebox_override("fill", box(Color("4fd07f"), 12, 0))
	v.add_child(bar)
	return bar


# --- in game -----------------------------------------------------------------

func show_bag() -> void:
	_open(Color(0, 0, 0, 0.35))
	var v := _panel(1100, 730)
	var tabs := HBoxContainer.new()
	v.add_child(tabs)
	for c: String in BlockDB.CATEGORIES + [MINED]:
		var b := _button(tabs, c, func() -> void:
			category = c
			removing = false
			show_bag(), Color("2f6fd6") if c == category else Color("39435c"))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(tabs, "Close", func() -> void: resume.emit(), Color("5a3a48"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	v.add_child(scroll)
	var mined: Dictionary = hud.game.mined
	if category == MINED and mined.is_empty():
		_label(scroll, "Nothing mined yet. Blocks you clear by hand are listed here.", 24, Color("b8c6e0"))
	else:
		var grid := GridContainer.new()
		grid.columns = 8
		grid.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		scroll.add_child(grid)
		for it in BlockDB.items:
			if category == MINED:
				if mined.has(it.key):
					_item_button(grid, it, "%s x%d" % [it.name, mined[it.key]])
			elif it.cat == category:
				_item_button(grid, it, it.name)
	if category == MINED and not mined.is_empty():
		var tools := HBoxContainer.new()
		v.add_child(tools)
		_button(tools, "Tap an item to remove it" if removing else "Remove items", func() -> void:
			removing = not removing
			show_bag(), Color("c0433c") if removing else Color("44506b")).size_flags_horizontal = SIZE_EXPAND_FILL
		_button(tools, "Clear list", func() -> void:
			mined.clear()
			removing = false
			hud.game.changed = true
			show_bag(), Color("5a3a48"))
	_bag_hotbar(v)


func _item_button(grid: GridContainer, it: Dictionary, text: String) -> void:
	var b := _button(grid, text, func() -> void:
		if category == MINED and removing:
			hud.game.mined.erase(it.key)
			hud.game.changed = true
			show_bag()
		else:
			picked.emit(it.key), Color("26304a"))
	for state: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(state, box(Color("3a7ce6") if state == "pressed" else Color("26304a"), 14, 6))
	b.icon = IconBaker.icon(it.index)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_constant_override("icon_max_width", 80)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART # "Dark red brick stairs" needs two lines
	b.clip_text = true
	b.add_theme_constant_override("line_spacing", -2)
	b.add_theme_constant_override("icon_max_width", 72)
	b.custom_minimum_size = Vector2(118, 140)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.mouse_filter = MOUSE_FILTER_PASS


## The hotbar inside the bag: choose a slot to fill, or empty it.
func _bag_hotbar(parent: Node) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	for i in Hud.SLOTS:
		var b := _button(row, "", func() -> void:
			hud.slot = i
			show_bag())
		var col := Color("2e9efa") if i == hud.slot else Color("39435c")
		for state: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(state, box(col, 12, 4))
		b.custom_minimum_size = Vector2(68, 68)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if hud.hotbar[i] != "":
			b.icon = IconBaker.icon(BlockDB.item_by_key[hud.hotbar[i]].index)
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(gap)
	_button(row, "Empty slot", func() -> void:
		hud.empty_slot(hud.slot)
		show_bag(), Color("5a3a48")).name = "EmptySlot"
	_button(row, "Empty all", func() -> void:
		hud.empty_all()
		show_bag(), Color("5a3a48")).name = "EmptyAll"


func show_world_settings(world_name: String) -> void:
	_open(Color(0, 0, 0, 0.4))
	var v := _panel(720)
	_label(v, "World settings", 34)
	var meta: Dictionary = hud.game.meta
	var code := Terrain.seed_code(meta.type, meta.seed)
	var row := HBoxContainer.new()
	v.add_child(row)
	_label(row, "Seed   " + code).size_flags_horizontal = SIZE_EXPAND_FILL
	var copy := _button(row, "Copy seed", func() -> void: pass, Color("2f6fd6"))
	copy.custom_minimum_size.x = 190
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(code)
		copy.text = "Copied")
	_label(v, "The seed recreates the landscape, not what you've built.", 20, Color("b8c6e0"))
	_world_choice(v, "Hold time to break", "hold", [0.5, 1.0, 2.0, 3.0], "%.1f s")
	_world_choice(v, "Crack animation", "cracks", [false, true])
	_world_choice(v, "Build and Clear buttons" if hud.touch else "Left click breaks instantly", "buttons", [true, false])
	if hud.game.guest:
		_button(v, "Back", show_pause.bind(world_name))
		return
	_world_choice(v, "Emotes when playing alone", "emotes_solo", [false, true])
	var quirks := HBoxContainer.new()
	v.add_child(quirks)
	_label(quirks, "Classic quirks").size_flags_horizontal = SIZE_EXPAND_FILL
	var toggle := _button(quirks, "On" if meta.quirks else "Off", func() -> void: pass, Color("39435c"))
	toggle.name = "Quirks"
	toggle.custom_minimum_size = Vector2(190, 54)
	toggle.pressed.connect(func() -> void:
		quirks_changed.emit(not meta.quirks)
		toggle.text = "On" if meta.quirks else "Off")
	_label(v, "Brings back 0.1.1's unjoined corners and underwater look.", 20, Color("b8c6e0"))
	_button(v, "Back", show_pause.bind(world_name))


## Like _choice, for a setting that belongs to the open world.
func _world_choice(parent: Node, title: String, key: String, values: Array, format := "") -> void:
	var meta: Dictionary = hud.game.meta
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, title).size_flags_horizontal = SIZE_EXPAND_FILL
	var show_value := func() -> String:
		if meta[key] is bool:
			return "On" if meta[key] else "Off"
		return format % meta[key]
	var b := _button(row, show_value.call(), func() -> void: pass, Color("39435c"))
	b.name = key
	b.custom_minimum_size = Vector2(190, 54)
	b.pressed.connect(func() -> void:
		meta[key] = values[(values.find(meta[key]) + 1) % values.size()]
		b.text = show_value.call()
		hud.game.changed = true)


func show_pause(world_name: String) -> void:
	_open(Color(0, 0, 0, 0.4))
	page = "pause"
	var v := _panel(520)
	_label(v, world_name, 34)
	_button(v, "Keep building", func() -> void: resume.emit(), Color("2f9e5b"))
	_button(v, "How to play", _show_help.bind(world_name), Color("44506b"))
	_button(v, "World settings", show_world_settings.bind(world_name), Color("44506b"))
	_button(v, "Settings", func() -> void: show_settings(show_pause.bind(world_name)), Color("44506b"))
	if not hud.game.guest:
		_button(v, "Play together", show_lan.bind(world_name), Color("2f6fd6"))
	_button(v, "Leave game" if hud.game.guest else "Save and leave", func() -> void: quit_to_title.emit())


func _show_help(world_name: String) -> void:
	_open(Color(0, 0, 0, 0.4))
	var v := _panel(860)
	_label(v, "How to play", 34)
	var lines := ["Click to play. WASD moves, the mouse looks, Space jumps, Shift flies down.",
			"Left click breaks, right click builds or uses what you're looking at.",
			"Number keys or the wheel pick a slot, Q empties it, E opens the bag.",
			"F fly   Z undo   R turn   V camera   T time of day   X Explore",
			"Esc pauses and frees the mouse. F11 toggles full screen."]
	if hud.touch:
		lines = ["Left thumb: move.  Right side: drag to look around.",
			"Tap the world to build there. Hold your finger still on a block to break it.",
			"The eye button is Explore: walk around your builds without changing them.",
			"The big buttons build and clear at the crosshair. Hold them to keep going.",
			"Tap doors, lamps, beds, seats, speakers and animals to use them.",
			"Tap TNT to light it. Undo puts everything back. Tap a sign to write on it.",
			"The orange button opens the bag. What you pick goes in the lit slot.",
			"Hold a hotbar slot to empty it, or use Empty slot and Empty all in the bag.",
			"Blocks you clear by hand are mined: see the Mined tab in the bag.",
			"Hold Water and clear to scoop water out."]
	for line: String in lines:
		_label(v, line, 22, Color("dbe5f7")).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, "Back", show_pause.bind(world_name))


func show_settings(back: Callable) -> void:
	_after_settings = back
	_open(Color("3f8fe0") if back == show_title else Color(0, 0, 0, 0.4))
	var v := _panel(720)
	_label(v, "Settings", 34)
	_choice(v, "View distance", "view", VIEW, "%d blocks")
	_choice(v, "3D resolution", "res", RES, "%d%%")
	_choice(v, "Lower resolution if it slows down", "auto_res", [true, false])
	_choice(v, "Look speed", "sens", [0.6, 0.8, 1.0, 1.3, 1.6], "%.1fx")
	_choice(v, "Auto-jump", "auto_jump", [true, false])
	_choice(v, "Sound", "sound", [true, false])
	_choice(v, "Show frame rate", "stats", [true, false])
	_choice(v, "Detailed textures", "detail", [false, true])
	if hud.pc:
		_choice(v, "Full screen (F11)", "full", [false, true])
	_button(v, "Done", func() -> void: _after_settings.call())
	# enough rows now that they need to sit closer to fit the screen
	v.add_theme_constant_override("separation", 6)
	for b: Button in v.find_children("*", "Button", true, false):
		for state: Array in [["normal", "39435c"], ["hover", "454f6b"], ["pressed", "2c3447"]]:
			b.add_theme_stylebox_override(state[0], box(Color(state[1] if b.text != "Done" else "2f6fd6"), 14, 8))


func _choice(parent: Node, title: String, key: String, values: Array, format := "") -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, title).size_flags_horizontal = SIZE_EXPAND_FILL
	var show_value := func() -> String:
		var cur: Variant = settings[key]
		if cur is bool:
			return "On" if cur else "Off"
		return format % cur
	var b := _button(row, show_value.call(), func() -> void: pass, Color("39435c"))
	b.custom_minimum_size = Vector2(190, 54)
	b.pressed.connect(func() -> void:
		var i := 0
		for k in values.size():
			if is_equal_approx(float(values[k]), float(settings[key])):
				i = k
		settings[key] = values[(i + 1) % values.size()]
		b.text = show_value.call()
		setting_changed.emit())
