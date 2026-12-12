extends CharacterBody3D
## The player: walks, jumps, carries things (one in the hands, or three in the
## wheelbarrow), wears the tools they made, and owns the camera.
##
## Controls (set up in main.gd):
##   WASD / arrow keys / left stick   walk
##   Space / A button                 jump
##   drag with the mouse / right stick turn the camera, mouse wheel zooms

const Config = preload("res://scripts/config.gd")
const Character = preload("res://scripts/character.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Item = preload("res://scripts/item.gd")
const Tools = preload("res://scripts/tool_models.gd")

const PLAYER_LAYER := 2
const ITEM_LAYER := 4

var model: Character
var hold_point: Node3D
var carried: Array[Item] = [] # the last one is on top
var capacity := 1
var spawn_transform := Transform3D.IDENTITY
var riding := false # on the raft: the raft moves the player, no walking
var climbing := false # on the tower's ladder (main.gd moves the player)
var indoors := false # inside a house: the camera looks down from higher up

var _gear: Node3D # the tools the player wears
var _barrow: Node3D
var _swing_time := 0.0

var _pivot: Node3D
var _spring: SpringArm3D
var _yaw := 0.0
var _pitch := deg_to_rad(-22.0)
var _distance := 26.0
var _indoor_blend := 0.0


func _ready() -> void:
	collision_layer = PLAYER_LAYER
	collision_mask = Kit.WORLD_LAYER | Kit.WALL_LAYER
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 1.0

	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 1.1
	capsule.height = 5.4
	shape.shape = capsule
	shape.position.y = 2.7
	add_child(shape)

	model = Character.new()
	model.name = "Model"
	add_child(model)
	model.build(Color8(212, 95, 74), Color8(60, 90, 140), Color8(255, 233, 184), false)

	# Where a carried item sits: in front of the chest
	hold_point = Node3D.new()
	hold_point.position = Vector3(0, 3.0, -2.0)
	model.add_child(hold_point)
	_gear = Node3D.new()
	_gear.name = "Gear"
	model.add_child(_gear)

	# Camera: a pivot that follows the player, a spring arm that stops the
	# camera going into hills, and the camera at the end of the arm.
	_pivot = Node3D.new()
	_pivot.top_level = true
	add_child(_pivot)
	_spring = SpringArm3D.new()
	_spring.collision_mask = Kit.WORLD_LAYER
	var ball := SphereShape3D.new()
	ball.radius = 0.6
	_spring.shape = ball
	_spring.spring_length = _distance
	_spring.add_excluded_object(get_rid())
	_pivot.add_child(_spring)
	var camera := Camera3D.new()
	camera.fov = 65
	camera.far = 4000
	camera.current = true
	_spring.add_child(camera)

	respawn()


func respawn() -> void:
	global_transform = Transform3D(Basis(), spawn_transform.origin)
	velocity = Vector3.ZERO
	var facing := spawn_transform.basis.get_euler().y
	model.rotation.y = facing
	_yaw = facing
	_pivot.global_position = global_position + Vector3(0, 3.5, 0)


func _physics_process(delta: float) -> void:
	if riding or climbing:
		velocity = Vector3.ZERO
		model.animate(delta, 0.0)
		model.hold_arms_out(not carried.is_empty() or _barrow != null, 0.9 if _barrow else 1.3)
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := Basis(Vector3.UP, _yaw) * Vector3(input.x, 0, input.y)
	if direction.length() > 1.0:
		direction = direction.normalized()

	velocity.x = direction.x * Config.WALK_SPEED
	velocity.z = direction.z * Config.WALK_SPEED
	if is_on_floor():
		if Input.is_action_just_pressed("jump"):
			velocity.y = Config.JUMP_SPEED
	else:
		velocity.y -= Config.GRAVITY * delta
	move_and_slide()

	if direction.length() > 0.1:
		var target_yaw := atan2(-direction.x, -direction.z)
		model.rotation.y = lerp_angle(model.rotation.y, target_yaw, clampf(delta * 12.0, 0, 1))

	var speed := Vector2(velocity.x, velocity.z).length() / Config.WALK_SPEED
	model.animate(delta, speed if is_on_floor() else 0.3)
	model.hold_arms_out(not carried.is_empty() or _barrow != null, 0.9 if _barrow else 1.3)
	if _swing_time > 0.0:
		# Swinging the hammer (the right arm goes up and down)
		_swing_time -= delta
		model.swing_arm(_swing_time)

	# Fell off the world somehow? Back to the start.
	if global_position.y < -40.0:
		respawn()


func _process(delta: float) -> void:
	# Controller right stick turns the camera
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	_yaw -= look.x * 2.5 * delta
	_pitch = clampf(_pitch - look.y * 1.8 * delta, deg_to_rad(-70), deg_to_rad(-4))

	var target := global_position + Vector3(0, 3.5, 0)
	_pivot.global_position = _pivot.global_position.lerp(target, clampf(delta * 10.0, 0, 1))
	# Inside a house (its roof hides) the camera looks down from higher up and
	# comes a bit closer, so the walls don't get in the way
	_indoor_blend = move_toward(_indoor_blend, 1.0 if indoors else 0.0, delta * 2.0)
	var pitch := lerpf(_pitch, minf(_pitch, deg_to_rad(-55)), _indoor_blend)
	var distance := lerpf(_distance, minf(_distance, 22.0), _indoor_blend)
	_pivot.rotation = Vector3(pitch, _yaw, 0)
	_spring.spring_length = lerpf(_spring.spring_length, distance, clampf(delta * 8.0, 0, 1))


func _unhandled_input(event: InputEvent) -> void:
	# Drag with any mouse button to turn the camera
	var motion := event as InputEventMouseMotion
	if motion and motion.button_mask != 0:
		_yaw -= motion.relative.x * 0.006
		_pitch = clampf(_pitch - motion.relative.y * 0.005, deg_to_rad(-70), deg_to_rad(-4))
		return
	var button := event as InputEventMouseButton
	if button and button.pressed:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(_distance - 2.0, 10.0)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(_distance + 2.0, 55.0)


# Carrying ---------------------------------------------------------------------

## The material on top (the one you'd hand over first), or "".
func carried_material() -> String:
	return carried[-1].material_name if not carried.is_empty() else ""


func carried_materials() -> Array:
	var list := []
	for item in carried:
		list.append(item.material_name)
	return list


func can_carry_more() -> bool:
	return carried.size() < capacity


func pick_up(item: Item) -> void:
	carried.append(item)
	item.freeze = true
	item.collision_layer = 0
	item.collision_mask = 0
	item.keep_away_from_magnet = false
	item.reparent(hold_point if _barrow == null else _barrow, false)
	_place_carried()


func _place_carried() -> void:
	for i in carried.size():
		var item := carried[i]
		if _barrow != null:
			item.transform = Transform3D(Basis(Vector3.UP, i * 0.7), Tools.wheelbarrow_slot(i))
		else:
			item.transform = Transform3D(Basis(), Vector3(0, i * 0.8, 0))


## Puts the top thing down on the ground in front of the player.
func drop(items_root: Node3D) -> void:
	if carried.is_empty():
		return
	var item: Item = carried.pop_back()
	var forward := -model.global_transform.basis.z
	item.reparent(items_root, false)
	item.global_transform = Transform3D(Basis(Vector3.UP, randf() * TAU), global_position + forward * (3.0 if _barrow == null else 6.0) + Vector3(-forward.z, 0, forward.x) * carried.size() * 1.5 + Vector3(0, 2.5, 0))
	item.collision_layer = ITEM_LAYER
	item.collision_mask = Kit.WORLD_LAYER | ITEM_LAYER | Kit.WALL_LAYER
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.freeze = false
	item.keep_away_from_magnet = true # you put it there on purpose


## Removes one carried thing of this material for good (it went into a build).
func take_carried(material: String) -> bool:
	for i in range(carried.size() - 1, -1, -1):
		if carried[i].material_name == material:
			carried[i].queue_free()
			carried.remove_at(i)
			_place_carried()
			return true
	return false


# Tools -------------------------------------------------------------------------

## Shows the tools the player has made: a wheelbarrow to push, a hammer on the
## belt, the magnet on the other side, the fishing rod on the back.
func set_tools(tools: Array) -> void:
	for child in _gear.get_children():
		child.queue_free()
	_barrow = null
	capacity = Config.WHEELBARROW_CAPACITY if tools.has("Wheelbarrow") else 1
	if tools.has("Wheelbarrow"):
		_barrow = Tools.make(_gear, "Wheelbarrow")
		_barrow.position = Vector3(0, 0.5, -3.3)
		_barrow.rotation.x = -0.25
		Tools.no_shadows(_barrow)
	if tools.has("Hammer"):
		var hammer := Tools.make(_gear, "Hammer")
		hammer.transform = Transform3D(Basis(Vector3(0, 0, 1), 0.3).scaled(Vector3(0.6, 0.6, 0.6)), Vector3(1.05, 1.1, 0.2))
	if tools.has("Magnet"):
		var magnet := Tools.make(_gear, "Magnet")
		magnet.transform = Transform3D(Basis(Vector3(0, 0, 1), PI).scaled(Vector3(0.4, 0.4, 0.4)), Vector3(-1.05, 2.4, 0.1))
	if tools.has("FishingRod"):
		var rod := Tools.make(_gear, "FishingRod")
		rod.transform = Transform3D(Basis(Vector3(0, 0, 1), 0.5).scaled(Vector3(0.8, 0.8, 0.8)), Vector3(0.4, 1.4, 0.75))
	for item in carried:
		item.reparent(hold_point if _barrow == null else _barrow, false)
	_place_carried()


## Where carried things sit, for the magnet to fly them to.
func carry_target() -> Vector3:
	if _barrow != null:
		return _barrow.global_transform * Tools.wheelbarrow_slot(carried.size())
	return hold_point.global_position + Vector3(0, carried.size() * 0.8, 0)


func swing_hammer() -> void:
	_swing_time = 0.5
