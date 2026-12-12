extends Node
## Little sound effects, made by the code when the game starts (no sound files):
## a pop when you pick something up, a thunk when it goes into a build, a bonk
## for the hammer, a happy jingle for a new tool or house, a splash for fishing,
## a zip for the magnet and a squawk for the parrot.

const RATE := 22050

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 6:
		var player := AudioStreamPlayer.new()
		player.volume_db = -6.0
		add_child(player)
		_players.append(player)
	_streams["pop"] = _make(0.12, func(t: float) -> float:
		return sin(TAU * (500.0 + 900.0 * t / 0.12) * t) * _fade(t, 0.12, 0.005))
	_streams["thunk"] = _make(0.18, func(t: float) -> float:
		return (sin(TAU * 140.0 * t) + 0.4 * randf_range(-1, 1) * exp(-t * 60.0)) * exp(-t * 22.0))
	_streams["bonk"] = _make(0.3, func(t: float) -> float:
		var f := 420.0 * exp(-t * 6.0) + 120.0
		return (sin(TAU * f * t) * 0.9 + 0.35 * randf_range(-1, 1) * exp(-t * 90.0)) * exp(-t * 11.0))
	_streams["jingle"] = _make(0.9, func(t: float) -> float:
		var notes := [523.25, 659.25, 783.99, 1046.5]
		var i := mini(int(t / 0.15), notes.size() - 1)
		var local := t - i * 0.15
		var f: float = notes[i]
		return (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * 0.6 * exp(-local * (6.0 if i < 3 else 3.0)))
	_streams["splash"] = _make(0.5, func(t: float) -> float:
		return randf_range(-1, 1) * 0.6 * _fade(t, 0.5, 0.02) * (0.5 + 0.5 * sin(TAU * 9.0 * t)))
	_streams["zip"] = _make(0.22, func(t: float) -> float:
		return sin(TAU * (300.0 + 2200.0 * t) * t) * 0.5 * _fade(t, 0.22, 0.01))
	_streams["squawk"] = _make(0.35, func(t: float) -> float:
		var f := 900.0 + 500.0 * sin(TAU * 18.0 * t)
		var tone := 1.0 if sin(TAU * f * t) > 0.0 else -1.0
		return tone * 0.35 * _fade(t, 0.35, 0.02) * (0.6 + 0.4 * sin(TAU * 6.0 * t)))


## Plays a sound by name ("pop", "thunk", "bonk", "jingle", "splash", "zip", "squawk").
func play(sound: String, pitch := 1.0) -> void:
	if not _streams.has(sound):
		return
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = _streams[sound]
	player.pitch_scale = pitch
	player.play()


static func _fade(t: float, length: float, attack: float) -> float:
	return clampf(t / attack, 0.0, 1.0) * clampf((length - t) / (length * 0.6), 0.0, 1.0)


func _make(seconds: float, wave: Callable) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var v: float = clampf(wave.call(float(i) / RATE), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream
