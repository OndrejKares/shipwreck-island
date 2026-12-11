extends Node3D
## The parrot. It lives on the little island and flies to another tree when
## you come close. After a few tries it gets tired and lands on the old stump,
## and you can catch it (press E next to it). Then it rides on your shoulder,
## and every now and then it flies off and brings something back for you.

signal gift(material: String, where: Vector3)

const Config = preload("res://scripts/config.gd")
const Tools = preload("res://scripts/tool_models.gd")

var caught := false
var escapes := 0

var _perches: Array = []
var _perch := 0
var _player: Node3D
var _model: Node3D
var _wings: Array[Node3D] = []
var _flying := false
var _on_trip := false
var _trip_timer := 0.0
var _carry: Node3D # the thing it brings back


func setup(perches: Array, player: Node3D, already_caught: bool) -> void:
	name = "Parrot"
	_perches = perches
	_player = player
	_model = Node3D.new()
	add_child(_model)
	Tools.parrot(_model)
	_model.scale = Vector3(0.9, 0.9, 0.9)
	_wings.append(_model.get_node("WingL"))
	_wings.append(_model.get_node("WingR"))
	caught = already_caught
	if caught:
		global_position = _shoulder()
	else:
		global_position = _perches[0]


func _shoulder() -> Vector3:
	var model: Node3D = _player.get("model")
	return model.global_transform * Vector3(1.35, 3.95, 0.1)


## Can you catch it right now? (It's sitting on the stump, tired.)
func catchable() -> bool:
	return not caught and not _flying and escapes >= Config.PARROT_ESCAPES


func _process(delta: float) -> void:
	var time := Time.get_ticks_msec() / 1000.0
	var flap := _flying or _on_trip
	for i in _wings.size():
		var side := -1.0 if i == 0 else 1.0
		_wings[i].rotation.z = side * (sin(time * 22.0) * 0.8 if flap else 0.15)

	if caught:
		if _flying or _on_trip:
			return
		global_position = global_position.lerp(_shoulder(), clampf(delta * 14.0, 0, 1))
		var model: Node3D = _player.get("model")
		rotation.y = lerp_angle(rotation.y, model.global_rotation.y, clampf(delta * 10.0, 0, 1))
		_model.position.y = absf(sin(time * 2.0)) * 0.08
		if _player.get("riding"):
			return
		_trip_timer += delta
		if _trip_timer >= Config.PARROT_TRIP_EVERY:
			_trip_timer = 0.0
			_go_on_trip()
		return

	if _flying:
		return
	# Wild: a little head bob, and off it goes when you come close
	_model.position.y = absf(sin(time * 3.0)) * 0.1
	_face(_player.global_position)
	var d := Vector2(_player.global_position.x - global_position.x, _player.global_position.z - global_position.z).length()
	if d < Config.PARROT_SCARE_DISTANCE and escapes < Config.PARROT_ESCAPES:
		escapes += 1
		_perch = (_perch + 1) % (_perches.size() - 1)
		if escapes >= Config.PARROT_ESCAPES:
			_perch = _perches.size() - 1 # the low stump: tired now
		_fly_to(_perches[_perch])
		_squawk()


func _face(point: Vector3) -> void:
	var to := point - global_position
	if Vector2(to.x, to.z).length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), 0.1)


func _fly_to(target: Vector3) -> void:
	_flying = true
	var start := global_position
	var to := target - start
	rotation.y = atan2(-to.x, -to.z)
	var seconds := clampf(to.length() / 14.0, 0.8, 2.5)
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		global_position = start.lerp(target, t) + Vector3(0, sin(t * PI) * 5.0, 0), 0.0, 1.0, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	_flying = false


func _squawk() -> void:
	var sounds = get_tree().get_first_node_in_group("sounds")
	if sounds:
		sounds.play("squawk", randf_range(0.9, 1.15))


## Caught! It hops onto your shoulder.
func catch() -> void:
	caught = true
	_trip_timer = Config.PARROT_TRIP_EVERY - 8.0 # its first present comes soon
	_squawk()
	_flying = true
	var start := global_position
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		global_position = start.lerp(_shoulder(), t) + Vector3(0, sin(t * PI) * 3.0, 0), 0.0, 1.0, 0.8)
	await tween.finished
	_flying = false


## Flies off over the sea, and comes back with something in its feet.
func _go_on_trip() -> void:
	_on_trip = true
	_squawk()
	var start := global_position
	var away := start + Vector3(randf_range(-30, 30), 25, randf_range(-30, 30))
	var tween := create_tween()
	tween.tween_property(self, "global_position", away, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void: visible = false)
	tween.tween_interval(4.0)
	await tween.finished

	var material: String = Config.PARROT_GIFTS[randi_range(0, Config.PARROT_GIFTS.size() - 1)]
	_carry = Node3D.new()
	_carry.position = Vector3(0, -0.6, 0)
	_carry.scale = Vector3(0.6, 0.6, 0.6)
	add_child(_carry)
	var Item = load("res://scripts/item.gd")
	Item.make_model(_carry, material)
	visible = true
	# Back to you, and drop the present just in front of you
	var come_back := create_tween()
	var from := global_position
	come_back.tween_method(func(t: float) -> void:
		var model: Node3D = _player.get("model")
		var in_front := model.global_transform * Vector3(2.0, 6.0, -5.0)
		global_position = from.lerp(in_front, t), 0.0, 1.0, 2.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await come_back.finished
	_carry.queue_free()
	_carry = null
	gift.emit(material, global_position + Vector3(0, -1.0, 0))
	_squawk()
	_on_trip = false
