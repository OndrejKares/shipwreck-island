extends CharacterBody3D
## The player: walks, jumps, carries one item at a time, and owns the camera.
##
## Controls (set up in main.gd):
##   WASD / arrow keys / left stick   walk
##   Space / A button                 jump
##   drag with the mouse / right stick turn the camera, mouse wheel zooms

const Config = preload("res://scripts/config.gd")
const Character = preload("res://scripts/character.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Item = preload("res://scripts/item.gd")

const PLAYER_LAYER := 2
const ITEM_LAYER := 4

var model: Character
var hold_point: Node3D
var carried: Item = null
var spawn_transform := Transform3D.IDENTITY

var _pivot: Node3D
var _spring: SpringArm3D
var _yaw := 0.0
var _pitch := deg_to_rad(-22.0)
var _distance := 26.0


func _ready() -> void:
	collision_layer = PLAYER_LAYER
	collision_mask = Kit.WORLD_LAYER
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
	model.hold_arms_out(carried != null)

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
	_pivot.rotation = Vector3(_pitch, _yaw, 0)
	_spring.spring_length = lerpf(_spring.spring_length, _distance, clampf(delta * 8.0, 0, 1))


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

func carried_material() -> String:
	return carried.material_name if carried else ""


func pick_up(item: Item) -> void:
	carried = item
	item.freeze = true
	item.collision_layer = 0
	item.collision_mask = 0
	item.reparent(hold_point, false)
	item.transform = Transform3D.IDENTITY


## Puts the held item down on the ground in front of the player.
func drop(items_root: Node3D) -> void:
	if carried == null:
		return
	var item := carried
	carried = null
	var forward := -model.global_transform.basis.z
	item.reparent(items_root, false)
	item.global_transform = Transform3D(Basis(Vector3.UP, randf() * TAU), global_position + forward * 3.0 + Vector3(0, 2.5, 0))
	item.collision_layer = ITEM_LAYER
	item.collision_mask = Kit.WORLD_LAYER | ITEM_LAYER
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.freeze = false


## Removes the held item for good (it went into a building). Returns its material.
func take_carried() -> String:
	if carried == null:
		return ""
	var material := carried_material()
	carried.queue_free()
	carried = null
	return material
