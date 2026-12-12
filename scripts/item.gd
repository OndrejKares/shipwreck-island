extends RigidBody3D
## A loose item (a plank, a cloth bundle, a coil of rope or a glass pane, or a
## piece of furniture from the workbench) that you can pick up.

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Furniture = preload("res://scripts/furniture_models.gd")

const ITEM_LAYER := 4

var material_name := ""
var safe_position := Vector3.ZERO # where to put it back if it ever falls out of the world
var keep_away_from_magnet := false # true when the player put it down on purpose


func setup(material: String, position_: Vector3) -> void:
	material_name = material
	name = material
	var size: Vector3
	if is_furniture():
		# Furniture shrinks a little while it's loose or carried, so it fits in your hands
		var scale_ := Config.FURNITURE_CARRY_SCALE
		size = Config.FURNITURE[material].size * scale_
		var holder := Node3D.new()
		holder.position = Vector3(0, -size.y / 2.0, 0)
		holder.scale = Vector3(scale_, scale_, scale_)
		add_child(holder)
		Furniture.make(holder, material)
	else:
		size = Config.MATERIALS[material].size
		make_model(self, material)

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	add_child(shape)

	collision_layer = ITEM_LAYER
	collision_mask = Kit.WORLD_LAYER | ITEM_LAYER | Kit.WALL_LAYER
	mass = 1.0
	# A small random turn so a pile of items doesn't look like a stack of clones
	transform = Transform3D(Basis(Vector3.UP, randf() * TAU), position_)
	safe_position = position_


func is_furniture() -> bool:
	return Config.FURNITURE.has(material_name)


func _physics_process(_delta: float) -> void:
	if not freeze and global_position.y < -30.0:
		global_position = safe_position + Vector3(0, 3, 0)
		linear_velocity = Vector3.ZERO


## Adds the look of one material under `parent` (no physics). Also used for the
## little floating pictures above a build site that show what it needs.
static func make_model(parent: Node3D, material: String) -> void:
	var info: Dictionary = Config.MATERIALS[material]
	var size: Vector3 = info.size
	var color: Color = info.color
	match material:
		"Wood":
			Kit.part(parent, size, Transform3D.IDENTITY, color, {"solid": false})
			# Two darker lines so it reads as a plank
			for z in [-0.2, 0.2]:
				Kit.part(parent, Vector3(size.x + 0.02, 0.06, 0.06), Kit.at(0, size.y / 2.0, z), color.darkened(0.25), {"solid": false})
		"Cloth":
			Kit.part(parent, size, Transform3D.IDENTITY, color, {"solid": false})
			# A ribbon around the bundle
			Kit.part(parent, Vector3(0.3, size.y + 0.04, size.z + 0.04), Transform3D.IDENTITY, Color8(212, 95, 74), {"solid": false})
		"Rope":
			# A coil: two rings on top of each other
			for i in 2:
				var ring := MeshInstance3D.new()
				var torus := TorusMesh.new()
				torus.inner_radius = 0.38 - i * 0.04
				torus.outer_radius = 0.9 - i * 0.08
				torus.rings = 16
				torus.ring_segments = 8
				ring.mesh = torus
				ring.position = Vector3(0, -0.18 + i * 0.36, 0)
				ring.material_override = Kit.material(color if i == 0 else color.lightened(0.12))
				parent.add_child(ring)
		"Glass":
			# A shiny blue pane in a thin wooden frame
			Kit.part(parent, size, Transform3D.IDENTITY, Config.MATERIALS.Wood.color.darkened(0.15), {"solid": false})
			Kit.part(parent, Vector3(size.x - 0.3, size.y + 0.04, size.z - 0.3), Transform3D.IDENTITY, color, {"solid": false, "glow": true})
			Kit.part(parent, Vector3(0.18, size.y + 0.08, size.z - 0.5), Kit.at(-0.25, 0, 0) * Kit.angles(0, 0.6, 0), Color(1, 1, 1), {"solid": false, "glow": true})
		_:
			Kit.part(parent, size, Transform3D.IDENTITY, color, {"solid": false})
