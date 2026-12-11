extends RigidBody3D
## A loose item (a plank of wood or a bundle of cloth) that you can pick up.

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")

const ITEM_LAYER := 4

var material_name := ""
var safe_position := Vector3.ZERO # where to put it back if it ever falls out of the world


func setup(material: String, position_: Vector3) -> void:
	material_name = material
	name = material
	var info: Dictionary = Config.MATERIALS[material]
	var size: Vector3 = info.size
	var color: Color = info.color

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	add_child(shape)

	Kit.part(self, size, Transform3D.IDENTITY, color, {"solid": false})
	if material == "Wood":
		# Two darker lines so it reads as a plank
		for z in [-0.2, 0.2]:
			Kit.part(self, Vector3(size.x + 0.02, 0.06, 0.06), Kit.at(0, size.y / 2.0, z), color.darkened(0.25), {"solid": false})
	else:
		# A ribbon around the bundle
		Kit.part(self, Vector3(0.3, size.y + 0.04, size.z + 0.04), Transform3D.IDENTITY, Color8(212, 95, 74), {"solid": false})

	collision_layer = ITEM_LAYER
	collision_mask = Kit.WORLD_LAYER | ITEM_LAYER
	mass = 1.0
	# A small random turn so a pile of items doesn't look like a stack of clones
	transform = Transform3D(Basis(Vector3.UP, randf() * TAU), position_)
	safe_position = position_


func _physics_process(_delta: float) -> void:
	if not freeze and global_position.y < -30.0:
		global_position = safe_position + Vector3(0, 3, 0)
		linear_velocity = Vector3.ZERO
