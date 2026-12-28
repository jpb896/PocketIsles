class_name Sfx
extends Node
## Small synthesised sounds, generated once at start-up.

const RATE := 22050

var enabled := true
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_make("place", 0.09, func(t: float, k: float) -> float: return (sin(t * 1900.0) * 0.6 + randf_range(-0.4, 0.4)) * k * k)
	_make("break", 0.16, func(t: float, k: float) -> float: return (randf_range(-1, 1) * 0.7 + sin(t * 700.0) * 0.4) * k * k)
	_make("tap", 0.05, func(t: float, k: float) -> float: return sin(t * 5200.0) * k * 0.5)
	_make("door", 0.18, func(t: float, k: float) -> float: return (sin(t * (500.0 + t * 1800.0)) + randf_range(-0.3, 0.3)) * k * 0.6)
	_make("boing", 0.35, func(t: float, k: float) -> float: return sin(t * 900.0 + 9.0 * sin(t * 24.0)) * k * 0.7)
	_make("fuse", 0.5, func(_t: float, k: float) -> float: return randf_range(-0.35, 0.35) * (0.4 + 0.6 * k))
	_make("boom", 0.9, func(t: float, k: float) -> float: return clampf((randf_range(-1, 1) * 0.8 + sin(t * 260.0 * (1.0 - t * 0.5)) * 0.9) * k * k * 1.3, -1, 1))
	_make("pop", 0.12, func(t: float, k: float) -> float: return sin(t * (1500.0 + t * 26000.0)) * k * 0.6)
	_make("note", 0.5, func(t: float, k: float) -> float: return (sin(t * 2764.6) + sin(t * 5529.2) * 0.3) * k * k * 0.6)
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)


func _make(key: String, length: float, wave: Callable) -> void:
	var n := int(length * RATE)
	var bytes := PackedByteArray()
	bytes.resize(n)
	for i in n:
		var v: float = wave.call(float(i) / RATE, 1.0 - float(i) / n)
		bytes.encode_s8(i, int(clampf(v, -1.0, 1.0) * 120.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = RATE
	s.data = bytes
	_sounds[key] = s


func play(key: String, pitch := 1.0) -> void:
	if not enabled:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[key]
	p.pitch_scale = pitch
	p.play()


## A short tune for speakers and music boxes.
func tune() -> void:
	for semitone: int in [0, 4, 7, 12, 7, 4, 9, 7]:
		play("note", pow(2.0, semitone / 12.0))
		await get_tree().create_timer(0.16).timeout
