extends RefCounted
## Little helpers for making low-poly shapes.
##
## Two ways to make things:
##  * part(): one box, cylinder or ball (like a Roblox Part), optionally solid.
##  * a MeshKit object: collects lots of flat-shaded triangles (ground, mountains,
##    tree tops) into one mesh, which is much faster to draw than many parts.

const WORLD_LAYER := 1 # physics layer for the ground and anything solid
const WALL_LAYER := 8 # invisible walls: they stop the player, but not the camera

static var _materials := {}
static var _vertex_material: StandardMaterial3D

var _st := SurfaceTool.new()
var count := 0


func _init() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


## Adds one flat triangle. `outward` is any direction pointing roughly away from
## the solid side; it decides which side is the front.
func tri(a: Vector3, b: Vector3, c: Vector3, outward: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-6:
		return
	# Godot draws triangles whose corners go clockwise (seen from the front)
	if n.dot(outward) > 0.0:
		var t := b
		b = c
		c = t
	else:
		n = -n
	n = n.normalized()
	for v in [a, b, c]:
		_st.set_color(color)
		_st.set_normal(n)
		_st.add_vertex(v)
	count += 1


## Turns the collected triangles into a MeshInstance3D under `parent`.
func commit(parent: Node, name: String, cast_shadow := true) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = _st.commit()
	instance.material_override = vertex_color_material()
	if not cast_shadow:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func vertex_color_material() -> StandardMaterial3D:
	if _vertex_material == null:
		_vertex_material = StandardMaterial3D.new()
		_vertex_material.vertex_color_use_as_albedo = true
		_vertex_material.vertex_color_is_srgb = true
		_vertex_material.roughness = 1.0
		_vertex_material.metallic_specular = 0.2
	return _vertex_material


## A plain colored material, shared between everything with the same look.
static func material(color: Color, glow := false, alpha := 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(false), glow, alpha]
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color, alpha)
	mat.roughness = 0.95
	mat.metallic_specular = 0.25
	if glow:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.6
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[key] = mat
	return mat


## Makes one part, like a Roblox Part.
##   size:  like Roblox. A cylinder lies along X (length = size.x), like in Roblox.
##   xform: where it goes (its center), relative to `parent`.
##   opts:  shape ("box", "cylinder", "ball"), solid (bool), shadow (bool),
##          glow (bool), alpha (0..1), name (String),
##          layer (physics layer when solid, WORLD_LAYER if not given)
static func part(parent: Node, size: Vector3, xform: Transform3D, color: Color, opts := {}) -> MeshInstance3D:
	var shape_name: String = opts.get("shape", "box")
	var instance := MeshInstance3D.new()
	instance.name = opts.get("name", "Part")
	var collision: Shape3D

	match shape_name:
		"cylinder":
			var radius := minf(size.y, size.z) / 2.0
			var mesh := CylinderMesh.new()
			mesh.top_radius = radius
			mesh.bottom_radius = radius
			mesh.height = size.x
			mesh.radial_segments = 10
			mesh.rings = 1
			instance.mesh = mesh
			# Godot's cylinder stands up (Y); turn it to lie along X like Roblox's.
			xform = xform * Transform3D(Basis(Vector3(0, 0, 1), -PI / 2.0), Vector3.ZERO)
			var cylinder := CylinderShape3D.new()
			cylinder.radius = radius
			cylinder.height = size.x
			collision = cylinder
		"ball":
			var radius := minf(size.x, minf(size.y, size.z)) / 2.0
			var mesh := SphereMesh.new()
			mesh.radius = radius
			mesh.height = radius * 2.0
			mesh.radial_segments = 10
			mesh.rings = 6
			instance.mesh = mesh
			var sphere := SphereShape3D.new()
			sphere.radius = radius
			collision = sphere
		_:
			var mesh := BoxMesh.new()
			mesh.size = size
			instance.mesh = mesh
			var box := BoxShape3D.new()
			box.size = size
			collision = box

	instance.transform = xform
	instance.material_override = material(color, opts.get("glow", false), opts.get("alpha", 1.0))
	if not opts.get("shadow", true):
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)

	if opts.get("solid", true):
		var body := StaticBody3D.new()
		body.collision_layer = opts.get("layer", WORLD_LAYER)
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		shape.shape = collision
		body.add_child(shape)
		instance.add_child(body)
	return instance


## An invisible solid box (walls, etc.).
static func solid_box(parent: Node, size: Vector3, position: Vector3, layer := WORLD_LAYER) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = position
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)


# Transform helpers that read like Roblox CFrames ------------------------------

## CFrame.new(x, y, z)
static func at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis(), Vector3(x, y, z))


## CFrame.Angles(rx, ry, rz) (radians)
static func angles(rx: float, ry: float, rz: float) -> Transform3D:
	var basis := Basis(Vector3(1, 0, 0), rx) * Basis(Vector3(0, 1, 0), ry) * Basis(Vector3(0, 0, 1), rz)
	return Transform3D(basis, Vector3.ZERO)


## CFrame.lookAt(position, target): the front (-Z) points at the target.
static func look_at(position: Vector3, target: Vector3) -> Transform3D:
	return Transform3D(Basis(), position).looking_at(target, Vector3.UP)
