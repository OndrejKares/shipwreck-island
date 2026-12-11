extends Node3D
## A build site: a see-through outline where a house will go.
## Bring it materials; when it has everything, the house pops up.
## Its front (-Z) is where the door goes, and where a sailor will stand.

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")

const GHOST_COLOR := Color(1.0, 0.957, 0.839)

var site_id := ""
var recipe_name := ""
var recipe: Dictionary
var size := Vector3(14, 1, 12)
var delivered := {} # material -> how many were brought
var built := false

var _ghost: MeshInstance3D
var _label: Label3D
var _pile: Node3D


## xform: the center of the outline slab.
func setup(id: String, xform: Transform3D, slab_size: Vector3, recipe_key: String, saved_delivered: Dictionary) -> void:
	site_id = id
	name = id
	transform = xform
	size = slab_size
	recipe_name = recipe_key
	recipe = Config.RECIPES[recipe_key]
	for material in saved_delivered:
		delivered[material] = int(saved_delivered[material])

	_ghost = Kit.part(self, size, Transform3D.IDENTITY, GHOST_COLOR, {"alpha": 0.45, "shadow": false, "name": "Ghost"})

	_pile = Node3D.new()
	_pile.position = Vector3(0, size.y / 2.0, 0)
	add_child(_pile)

	# Floating progress label, e.g. "Small house / Wood 4/10 / Cloth 0/2"
	_label = Label3D.new()
	_label.position = Vector3(0, 6, 0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 64
	_label.pixel_size = 0.018
	_label.outline_size = 14
	_label.outline_modulate = Color(0.16, 0.2, 0.18)
	_label.modulate = Color(1, 1, 1)
	_label.visibility_range_end = 90.0
	add_child(_label)

	_update()


func is_complete() -> bool:
	var needs: Dictionary = recipe.needs
	for material in needs:
		if delivered.get(material, 0) < needs[material]:
			return false
	return true


## How many more of a material this site wants (0 = has enough or doesn't need it).
func still_needs(material: String) -> int:
	var needs: Dictionary = recipe.needs
	return maxi(int(needs.get(material, 0)) - int(delivered.get(material, 0)), 0)


func needs_material(material: String) -> bool:
	return recipe.needs.has(material)


func add_material(material: String) -> void:
	delivered[material] = int(delivered.get(material, 0)) + 1
	_update()


## The spot in front of the door, where a sailor stands.
func stand_position() -> Vector3:
	return global_transform * Vector3(0, size.y / 2.0, -(size.z / 2.0 + Config.STAND_IN_FRONT_OF_HOUSE))


func prompt_position() -> Vector3:
	return global_position


func _update() -> void:
	var lines := PackedStringArray([recipe.display_name])
	var needs: Dictionary = recipe.needs
	for material in needs:
		lines.append("%s  %d / %d" % [material, delivered.get(material, 0), needs[material]])
	_label.text = "\n".join(lines)
	_rebuild_pile()


## A little pile on the site grows as you bring things, so you can see the progress.
func _rebuild_pile() -> void:
	for child in _pile.get_children():
		child.queue_free()
	var wood: int = delivered.get("Wood", 0)
	for i in wood:
		var layer := i / 5
		var slot := i % 5
		var color: Color = Config.MATERIALS.Wood.color
		Kit.part(_pile, Vector3(3, 0.5, 1), Kit.at(-3.2, 0.25 + layer * 0.5, -2.4 + slot * 1.15) * Kit.angles(0, PI / 2.0 * (layer % 2), 0),
			color if (i % 2 == 0) else color.lightened(0.1), {"solid": false})
	var cloth: int = delivered.get("Cloth", 0)
	for i in cloth:
		Kit.part(_pile, Vector3(1.6, 0.6, 1.6), Kit.at(3.5, 0.3 + i * 0.6, 0), Config.MATERIALS.Cloth.color, {"solid": false})


## Builds the house. from_save: no pop-up animation (it was already there).
func complete(from_save: bool) -> void:
	built = true
	_ghost.queue_free()
	_label.queue_free()
	_pile.queue_free()

	var house := _make_house()
	if from_save:
		return
	house.scale = Vector3(0.05, 0.05, 0.05)
	var tween := create_tween()
	tween.tween_property(house, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_confetti()


## A simple low-poly house made of parts, like the one on the game's icon.
func _make_house() -> Node3D:
	var house := Node3D.new()
	house.name = "House"
	house.position = Vector3(0, -size.y / 2.0, 0) # on the ground, where the slab was
	add_child(house)

	var width := size.x
	var depth := size.z
	var height := Config.HOUSE_HEIGHT
	var wood := Color8(176, 124, 78)
	var wood_dark := Color8(138, 92, 58)
	var roof := Color8(212, 95, 74)
	var roof_light := Color8(241, 230, 204)

	Kit.part(house, Vector3(width, height, depth), Kit.at(0, height / 2.0, 0), wood)
	# Log lines on the walls
	for y in [1.8, 3.6, 5.4]:
		Kit.part(house, Vector3(width + 0.1, 0.18, depth + 0.1), Kit.at(0, y, 0), wood_dark, {"solid": false})

	# Roof: two tilted slabs leaning on each other (an "A" shape seen from the front)
	var angle := deg_to_rad(30)
	var slab_length := (width / 2.0) / cos(angle) + 1.0
	var roof_rise := (width / 4.0) * tan(angle)
	var slab := Vector3(slab_length, 0.6, depth + 1.0)
	Kit.part(house, slab, Kit.at(-width / 4.0, height + roof_rise, 0) * Kit.angles(0, 0, angle), roof)
	Kit.part(house, slab, Kit.at(width / 4.0, height + roof_rise, 0) * Kit.angles(0, 0, -angle), roof)
	# A cream stripe along each slab
	var stripe := Vector3(slab_length * 0.3, 0.62, depth + 1.02)
	Kit.part(house, stripe, Kit.at(-width / 4.0, height + roof_rise, 0) * Kit.angles(0, 0, angle), roof_light, {"solid": false})
	Kit.part(house, stripe, Kit.at(width / 4.0, height + roof_rise, 0) * Kit.angles(0, 0, -angle), roof_light, {"solid": false})
	# Fill the triangle under the roof at the front and back
	var gable_height := (width / 2.0) * tan(angle)
	for z in [-depth / 2.0 + 0.3, depth / 2.0 - 0.3]:
		var kit := Kit.new()
		var left := Vector3(-width / 2.0, height, z)
		var right := Vector3(width / 2.0, height, z)
		var top := Vector3(0, height + gable_height, z)
		kit.tri(left, right, top, Vector3(0, 0, signf(z)), wood)
		kit.commit(house, "Gable")

	# Door and windows on the front face (-Z)
	Kit.part(house, Vector3(3, 5, 0.3), Kit.at(0, 2.5, -depth / 2.0 - 0.15), Color8(110, 74, 50))
	Kit.part(house, Vector3(0.3, 0.3, 0.2), Kit.at(1.0, 2.5, -depth / 2.0 - 0.35), Color8(242, 210, 130), {"solid": false})
	for side in [-1, 1]:
		Kit.part(house, Vector3(2, 2, 0.2), Kit.at(side * width / 3.2, 4.2, -depth / 2.0 - 0.1), Color8(255, 231, 168), {"glow": true, "solid": false})
	return house


func _confetti() -> void:
	var particles := CPUParticles3D.new()
	particles.position = Vector3(0, Config.HOUSE_HEIGHT + 2.0, 0)
	particles.amount = 80
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.lifetime = 2.2
	particles.direction = Vector3.UP
	particles.spread = 70.0
	particles.initial_velocity_min = 12.0
	particles.initial_velocity_max = 22.0
	particles.gravity = Vector3(0, -25, 0)
	var quad := BoxMesh.new()
	quad.size = Vector3(0.5, 0.5, 0.08)
	particles.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	particles.material_override = mat
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	colors.colors = PackedColorArray([Color8(212, 95, 74), Color8(255, 231, 168), Color8(126, 191, 106), Color8(60, 90, 140), Color8(241, 230, 204)])
	particles.color_initial_ramp = colors
	particles.angular_velocity_min = -360
	particles.angular_velocity_max = 360
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(3.0).timeout.connect(particles.queue_free)
