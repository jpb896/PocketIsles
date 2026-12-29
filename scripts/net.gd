class_name Net
extends Node
## Play together over the same Wi-Fi. No socket is opened until the player turns
## the server on or opens "Join a game", and nothing leaves the local network.
##
## The host's device holds the only real world and saves it. Guests ask for changes
## and mirror the results, so the server can carry on while the host is away.
## Room finding is the same two-way scheme as in Egg Snatch.

const PORT := 24577
const BEACON_PORT := 24578
const MAX_PLAYERS := 4
const PROTOCOL := 2 ## raise this when the messages below change
const MAGIC := "POCKETISLES"
const RATE := 1.0 / 15.0
const ROOM_TIMEOUT := 4.0

enum Mode {OFF, BROWSING, HOST, JOINING, CLIENT}

signal rooms_changed
signal players_changed
signal chatted
signal welcomed(data: Dictionary)
signal failed(reason: String)
signal ended(reason: String)

var mode := Mode.OFF
var game: Game
var rooms := {} ## address -> {name, players, seen}
var my_name := "Player"
var peers := {} ## host only: peer id -> {name, pos, yaw, phase, swing}
var names: Array = [] ## everyone in the game, for the menus
var log: Array = [] ## recent chat, as [name, text, when]

var _beacon: PacketPeerUDP
var _wait := 0.0
var _send := 0.0
var _join_left := 0.0
var _backlog: Array = [] ## block changes that arrived while the world was loading


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(func() -> void:
		_c_hello.rpc_id(1, PROTOCOL, _catalogue(), my_name))
	multiplayer.connection_failed.connect(func() -> void:
		_fail("Couldn't reach that game. Check both devices are on the same Wi-Fi."))
	multiplayer.server_disconnected.connect(func() -> void:
		if mode == Mode.JOINING:
			_fail("The host closed the connection.")
		elif mode == Mode.CLIENT:
			stop()
			ended.emit("The server was turned off, or the connection was lost."))


static func _catalogue() -> int:
	return str(BlockDB.keys).hash()


func is_host() -> bool:
	return mode == Mode.HOST


# --- starting and stopping ---------------------------------------------------

func host(who: String) -> bool:
	stop()
	my_name = who
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	game.net = self
	game.world.dirty.clear()
	game.world.track = true
	_open_beacon(false)
	_update_names()
	return true


func browse() -> void:
	stop()
	rooms.clear()
	mode = Mode.BROWSING
	_open_beacon(true)


func join(address: String, who: String) -> void:
	stop()
	my_name = who
	var peer := ENetMultiplayerPeer.new()
	if address == "" or peer.create_client(address, PORT) != OK:
		_fail("That address doesn't work.")
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.JOINING
	_join_left = 8.0


func stop() -> void:
	_close_beacon()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		if mode == Mode.HOST:
			for id: int in peers:
				multiplayer.multiplayer_peer.disconnect_peer(id)
			multiplayer.multiplayer_peer.host.flush()
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if game and mode == Mode.HOST:
		game.world.track = false
		game.world.dirty.clear()
		game.others_from([])
		game.net = null
	mode = Mode.OFF
	peers.clear()
	names.clear()
	log.clear()
	_backlog.clear()


func _fail(reason: String) -> void:
	stop()
	failed.emit(reason)


## Hands the guest's freshly built world over to the network.
func attach(g: Game) -> void:
	game = g
	if mode == Mode.CLIENT:
		g.net = self
		for part: Array in _backlog:
			g.apply_blocks(part[0], part[1])
		_backlog.clear()


# --- finding rooms -----------------------------------------------------------

func _open_beacon(client: bool) -> void:
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	if _beacon.bind(BEACON_PORT) != OK:
		# another copy of the game on this machine has it; asking still works from any port
		_beacon.close()
		_beacon.set_broadcast_enabled(true)
		if _beacon.bind(0) != OK and not client:
			push_warning("Rooms can't be announced on this device; players can still join by address.")
	_wait = 0.0


func _close_beacon() -> void:
	if _beacon:
		_beacon.close()
		_beacon = null


static func lan_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and (a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and int(a.get_slice(".", 1)) in range(16, 32))):
			out.append(a)
	return out


func _broadcast(message: Array) -> void:
	var data := JSON.stringify(message).to_utf8_buffer()
	var targets := ["255.255.255.255", "127.0.0.1"]
	for a in lan_addresses():
		targets.append(a.substr(0, a.rfind(".")) + ".255")
	for t: String in targets:
		if _beacon.set_dest_address(t, BEACON_PORT) == OK:
			_beacon.put_packet(data)


func _room_message() -> Array:
	return [MAGIC, PROTOCOL, "room", "%s's %s" % [my_name, game.meta.name], peers.size() + 1]


func _poll_beacon(dt: float) -> void:
	_wait -= dt
	if _wait <= 0.0:
		_wait = 1.0
		_broadcast(_room_message() if mode == Mode.HOST else [MAGIC, PROTOCOL, "ask"])
	for i in 32:
		if _beacon == null or _beacon.get_available_packet_count() == 0:
			break
		var data := _beacon.get_packet()
		var from := _beacon.get_packet_ip()
		var port := _beacon.get_packet_port()
		if data.size() > 512 or data.is_empty():
			continue
		var json := JSON.new()
		if json.parse(data.get_string_from_utf8()) != OK or not json.data is Array:
			continue
		var m: Array = json.data
		if m.size() < 3 or not m[0] is String or m[0] != MAGIC or not m[1] is float or int(m[1]) != PROTOCOL or not m[2] is String:
			continue
		if m[2] == "ask" and mode == Mode.HOST:
			_beacon.set_dest_address(from, port)
			_beacon.put_packet(JSON.stringify(_room_message()).to_utf8_buffer())
		elif m[2] == "room" and mode == Mode.BROWSING and m.size() >= 5 and m[3] is String and m[4] is float:
			_add_room(from, (m[3] as String).left(48), clampi(int(m[4]), 1, MAX_PLAYERS))
	if mode == Mode.BROWSING:
		for a: String in rooms.keys():
			rooms[a].seen += dt
			if rooms[a].seen > ROOM_TIMEOUT:
				rooms.erase(a)
				rooms_changed.emit()


func _add_room(address: String, who: String, players: int) -> void:
	var mine := lan_addresses()
	if (address == "127.0.0.1" or address in mine) and not mine.is_empty():
		address = mine[0] # the same game heard twice on one computer
	var old: Dictionary = rooms.get(address, {})
	rooms[address] = {"name": who, "players": players, "seen": 0.0}
	if old.get("name") != who or old.get("players") != players:
		rooms_changed.emit()


func _process(dt: float) -> void:
	if _beacon:
		_poll_beacon(dt)
	if mode == Mode.JOINING:
		_join_left -= dt
		if _join_left <= 0.0:
			_fail("No answer from that game. Check both devices are on the same Wi-Fi.")
	if game == null or not (mode == Mode.HOST or mode == Mode.CLIENT):
		return
	_send -= dt
	if _send > 0.0:
		return
	_send = RATE
	if mode == Mode.CLIENT:
		var s := game.body()
		_c_state.rpc_id(1, s.pos, s.yaw, s.phase, s.swing, s.emote, s.etime)
		return
	_flush_blocks()
	if peers.is_empty():
		return
	var players := []
	if not game.away:
		var me := game.body()
		players.append([1, my_name, me.pos, me.yaw, me.phase, me.swing, me.emote, me.etime])
	for id: int in peers:
		var p: Dictionary = peers[id]
		players.append([id, p.name, p.pos, p.yaw, p.phase, p.swing, p.emote if game.meta.emotes else 0, p.etime])
	var shown := []
	for p: Array in players:
		if p[0] != 1:
			shown.append(p)
	game.others_from(shown)
	var mobs := game.mobs.net_state()
	for id: int in peers:
		_s_state.rpc_id(id, game.time_index, bool(game.meta.explore), bool(game.meta.quirks),
			bool(game.meta.chat), bool(game.meta.emotes), players, mobs)


# --- host to guests ----------------------------------------------------------

func _flush_blocks() -> void:
	var w := game.world
	if w.dirty.is_empty():
		return
	var cells := PackedInt32Array(w.dirty.keys())
	var values := PackedInt32Array()
	for i in cells:
		values.append(w.value_at(i))
	w.dirty.clear()
	for id: int in peers:
		_s_blocks.rpc_id(id, cells, values)


## Calls one of the _s_ functions on every guest.
func tell_all(method: StringName, args: Array, except := 0) -> void:
	if mode != Mode.HOST:
		return
	for id: int in peers:
		if id != except:
			callv("rpc_id", [id, method] + args)


func tell(id: int, method: StringName, args: Array) -> void:
	if mode == Mode.HOST and peers.has(id):
		callv("rpc_id", [id, method] + args)


func _update_names() -> void:
	names = [my_name]
	for id: int in peers:
		names.append(peers[id].name)
	tell_all(&"_s_names", [names])
	players_changed.emit()


func _peer_left(id: int) -> void:
	if mode == Mode.HOST and peers.has(id):
		var who: String = peers[id].name
		peers.erase(id)
		if game:
			game.message.emit("%s left" % who)
			if peers.is_empty():
				game.others_from([])
		_update_names()


func _welcome(id: int, who: String) -> void:
	_flush_blocks() # everyone else first; the newcomer gets the whole world
	var w := game.world
	var data := {"palette": BlockDB.keys, "cells": w.edits.keys(), "values": w.edits.values(), "signs": w.sign_data()}
	var raw := var_to_bytes(data)
	var info := {"name": game.meta.name, "type": game.meta.type, "seed": game.meta.seed,
		"quirks": game.meta.quirks, "explore": game.meta.explore, "chat": game.meta.chat, "emotes": game.meta.emotes, "time": game.time_index,
		"player": {"x": game.player.pos.x, "y": game.player.pos.y, "z": game.player.pos.z, "yaw": game.player.yaw}}
	_s_welcome.rpc_id(id, info, raw.compress(FileAccess.COMPRESSION_DEFLATE), raw.size())
	peers[id] = {"name": who, "pos": game.player.pos, "yaw": 0.0, "phase": 0.0, "swing": 0.0, "emote": 0, "etime": 0.0}
	game.message.emit("%s joined" % who)
	_update_names()


@rpc("authority", "call_remote", "reliable")
func _s_welcome(info: Dictionary, packed: PackedByteArray, size: int) -> void:
	if mode != Mode.JOINING or size <= 0 or size > 64 << 20:
		return
	var data: Variant = bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_DEFLATE))
	if not data is Dictionary:
		_fail("The world didn't arrive properly. Try again.")
		return
	mode = Mode.CLIENT
	_close_beacon()
	info.merge(data)
	info.merge({"file": "", "guest": true, "mobs": []})
	welcomed.emit(info)


@rpc("authority", "call_remote", "reliable")
func _s_refuse(reason: String) -> void:
	if mode == Mode.JOINING:
		_fail(reason)


@rpc("authority", "call_remote", "reliable")
func _s_names(list: Array) -> void:
	names = list
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _s_blocks(cells: PackedInt32Array, values: PackedInt32Array) -> void:
	if game and game.net:
		game.apply_blocks(cells, values)
	else:
		_backlog.append([cells, values])


@rpc("authority", "call_remote", "unreliable_ordered")
func _s_state(time: int, explore: bool, quirks: bool, chat: bool, emotes: bool, players: Array, mobs: PackedFloat32Array) -> void:
	if mode != Mode.CLIENT or game == null or game.net == null:
		return
	game.follow(time, explore, quirks, chat, emotes)
	var me := multiplayer.get_unique_id()
	game.others_from(players.filter(func(p: Array) -> bool: return p[0] != me))
	game.mobs.apply_net(mobs)


@rpc("authority", "call_remote", "reliable")
func _s_event(kind: String, args: Array) -> void:
	if game and game.net:
		game.net_event(kind, args)


# --- chat --------------------------------------------------------------------

## Host: put a line in everyone's chat.
func post(who: String, text: String) -> void:
	text = text.strip_escapes().strip_edges().left(80)
	if mode == Mode.HOST and text != "":
		_add_line(who, text)
		tell_all(&"_s_chat", [who, text])


func _add_line(who: String, text: String) -> void:
	log.append([who, text, Time.get_ticks_msec()])
	if log.size() > 30:
		log.pop_front()
	chatted.emit()


@rpc("authority", "call_remote", "reliable")
func _s_chat(who: String, text: String) -> void:
	_add_line(who, text)


# --- guests to host ----------------------------------------------------------

## A guest asking the host to change something.
func ask(action: String, args: Array) -> void:
	if mode == Mode.CLIENT:
		_c_do.rpc_id(1, action, args)


@rpc("any_peer", "call_remote", "reliable")
func _c_hello(protocol: int, catalogue: int, who: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or game == null or peers.has(id):
		return
	if protocol != PROTOCOL or catalogue != _catalogue():
		_s_refuse.rpc_id(id, "The host has a different version of Pocket Isles. Update both devices.")
	elif peers.size() >= MAX_PLAYERS - 1:
		_s_refuse.rpc_id(id, "That game is full.")
	else:
		who = who.strip_edges().left(16)
		_welcome(id, who if who else "Player")


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _c_state(pos: Vector3, yaw: float, phase: float, swing: float, emote: int, etime: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode == Mode.HOST and peers.has(id) and pos.is_finite():
		peers[id].merge({"pos": pos, "yaw": yaw, "phase": phase, "swing": swing,
			"emote": clampi(emote, 0, Game.EMOTES.size()), "etime": etime}, true)


@rpc("any_peer", "call_remote", "reliable")
func _c_do(action: String, args: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode == Mode.HOST and game and peers.has(id):
		game.guest_action(id, action, args)
