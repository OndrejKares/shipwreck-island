extends Node3D
## A crew member. Waits by the campfire, then walks to a new house and waves.

const Config = preload("res://scripts/config.gd")
const Character = preload("res://scripts/character.gd")

var sailor_name := ""
var home_site_id := ""

var _island # the island builder, used to find the ground height
var _model: Character
var _target := Vector3.ZERO
var _walking := false
var _face_when_done := Vector3.ZERO


func setup(name_: String, island, position_: Vector3, look_toward: Vector3) -> void:
	sailor_name = name_
	name = name_
	_island = island

	_model = Character.new()
	add_child(_model)
	_model.build(Color8(60, 90, 140), Color8(244, 238, 222), Color8(246, 242, 230), true)

	var label := Label3D.new()
	label.text = name_
	label.position = Vector3(0, 7, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.016
	label.outline_size = 12
	label.outline_modulate = Color(0.16, 0.2, 0.18)
	label.visibility_range_end = 70.0
	add_child(label)

	place_at(position_, look_toward)


## Puts the sailor straight on a spot (used when loading a save).
func place_at(spot: Vector3, look_toward: Vector3) -> void:
	_walking = false
	position = Vector3(spot.x, _island.surface_height(spot.x, spot.z), spot.z)
	_face(look_toward)


## Walks to a spot in a straight line, then turns to `look_toward` and waves.
func walk_to(spot: Vector3, look_toward: Vector3) -> void:
	_target = spot
	_face_when_done = look_toward
	_walking = true
	_model.wave(1.5)


func _face(point: Vector3) -> void:
	var to := point - position
	if Vector2(to.x, to.z).length() > 0.01:
		rotation.y = atan2(-to.x, -to.z)


func _process(delta: float) -> void:
	if not _walking:
		_model.animate(delta, 0.0)
		return

	var to := Vector3(_target.x - position.x, 0, _target.z - position.z)
	var step := Config.CREW_WALK_SPEED * delta
	if to.length() <= step:
		place_at(_target, _face_when_done)
		_model.wave(4.0)
		_model.animate(delta, 0.0)
		return

	var direction := to.normalized()
	position += direction * step
	position.y = _island.surface_height(position.x, position.z)
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), clampf(delta * 8.0, 0, 1))
	_model.animate(delta, 0.7)
