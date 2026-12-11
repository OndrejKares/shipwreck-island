extends Node3D
## The raft. Once it's made it waits at the end of the pier; step close and
## press E to sail to the little island, and from there back home again.
## While it sails, the player stands on it and can't walk off.

signal arrived(at_island: bool)

const Config = preload("res://scripts/config.gd")
const Tools = preload("res://scripts/tool_models.gd")
const Kit = preload("res://scripts/mesh_kit.gd")

var at_island := false
var sailing := false

var _home: Transform3D
var _away: Transform3D
var _home_stand: Vector3
var _away_stand: Vector3
var _model: Node3D
var _arrow: Node3D # a bouncing arrow over a new raft, so it's easy to find


func setup(home: Transform3D, away: Transform3D, home_stand: Vector3, away_stand: Vector3) -> void:
	name = "Raft"
	_home = home
	_away = away
	_home_stand = home_stand
	_away_stand = away_stand
	transform = home
	_model = Tools.make(self, "Raft")


## Shows a bouncing arrow over the raft until you first sail it.
func show_arrow() -> void:
	_arrow = Node3D.new()
	add_child(_arrow)
	var gold := Color8(240, 196, 80)
	Kit.part(_arrow, Vector3(1.0, 2.4, 1.0), Kit.at(0, 1.6, 0), gold, {"solid": false, "glow": true})
	var kit := Kit.new()
	var tip := Vector3(0, -0.6, 0)
	var ring := []
	for i in 4:
		var a := i * TAU / 4.0 + PI / 4.0
		ring.append(Vector3(cos(a) * 1.4, 0.5, sin(a) * 1.4))
	for i in 4:
		kit.tri(tip, ring[i], ring[(i + 1) % 4], (ring[i] + ring[(i + 1) % 4]) / 2.0 - Vector3(0, 0.5, 0), gold)
		kit.tri(Vector3(0, 0.5, 0), ring[i], ring[(i + 1) % 4], Vector3.UP, gold)
	kit.commit(_arrow, "Tip", false)
	_arrow.position.y = 9.0


func _process(_delta: float) -> void:
	var time := Time.get_ticks_msec() / 1000.0
	if not sailing:
		_model.position.y = sin(time * 1.5) * 0.15
		_model.rotation.z = sin(time * 1.1) * 0.03
	if _arrow:
		_arrow.position.y = 9.0 + absf(sin(time * 3.0)) * 1.5
		_arrow.rotate_y(_delta * 2.0)


## Where you stand to get on (the end of the pier or the dock).
func boarding_spot() -> Vector3:
	return _away_stand if at_island else _home_stand


func deck_position() -> Vector3:
	return global_transform * Vector3(0, 1.0, 1.2)


## Sails across with the player standing on it.
func sail(player: Node3D) -> void:
	if sailing:
		return
	sailing = true
	if _arrow:
		_arrow.queue_free()
		_arrow = null
	player.set("riding", true)
	var from := global_transform
	var to := _home if at_island else _away
	# Face where we're going, then bob across the water
	var heading := Basis.looking_at(Vector3(to.origin.x - from.origin.x, 0, to.origin.z - from.origin.z), Vector3.UP)
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		var p := from.origin.lerp(to.origin, t)
		p.y += sin(t * PI * 8.0) * 0.3
		global_transform = Transform3D(from.basis.slerp(heading, clampf(t * 8.0, 0, 1)), p)
		player.global_position = deck_position() - Vector3(0, 1.0, 0)
		player.get("model").global_rotation.y = global_rotation.y, 0.0, 1.0, Config.RAFT_SAIL_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	global_transform = to
	at_island = not at_island
	player.global_position = boarding_spot()
	player.set("velocity", Vector3.ZERO)
	player.set("riding", false)
	sailing = false
	arrived.emit(at_island)
