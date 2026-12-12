extends RefCounted
## The look of the tools (wheelbarrow, hammer, magnet, fishing rod, raft), the
## parrot, the treasure chest a new tool pops out of, and the little pictures
## on the workshop's picture board. Nothing here is solid; it's all looks.
##
## Every model stands on y = 0 and faces -Z, like the characters.

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Furniture = preload("res://scripts/furniture_models.gd")

const WOOD := Color8(176, 124, 78)
const WOOD_DARK := Color8(138, 92, 58)
const WOOD_LIGHT := Color8(196, 148, 98)
const METAL := Color8(150, 158, 166)
const METAL_DARK := Color8(92, 100, 108)
const RED := Color8(212, 95, 74)
const CREAM := Color8(241, 230, 204)
const GOLD := Color8(240, 196, 80)
const SHADOW := Color8(46, 52, 50) # locked pictures on the board
const GHOST := Color(1.0, 0.957, 0.839)

const NO := {"solid": false}


## A tool, the parrot, or a piece of furniture (see furniture_models.gd).
static func make(parent: Node3D, tool_name: String) -> Node3D:
	if Config.FURNITURE.has(tool_name):
		return Furniture.make(parent, tool_name)
	var root := Node3D.new()
	root.name = tool_name
	parent.add_child(root)
	match tool_name:
		"Wheelbarrow":
			_wheelbarrow(root)
		"Hammer":
			_hammer(root)
		"Magnet":
			_magnet(root)
		"FishingRod":
			_fishing_rod(root)
		"Raft":
			_raft(root)
		"Parrot":
			parrot(root)
	return root


## How big a model is, so pictures can be scaled to fit (largest side).
static func model_size(tool_name: String) -> float:
	if Config.FURNITURE.has(tool_name):
		var size: Vector3 = Config.FURNITURE[tool_name].size
		return maxf(size.x, maxf(size.y, size.z))
	match tool_name:
		"Raft":
			return 8.0
		"Wheelbarrow":
			return 4.6
		"FishingRod":
			return 4.8
		_:
			return 3.0


static func _wheelbarrow(root: Node3D) -> void:
	# The tub, with darker inside, a wheel at the front and two handles at the back
	Kit.part(root, Vector3(2.8, 1.1, 3.0), Kit.at(0, 1.75, -0.2), WOOD_LIGHT, NO)
	Kit.part(root, Vector3(2.3, 0.1, 2.5), Kit.at(0, 2.31, -0.2), WOOD_DARK, NO)
	Kit.part(root, Vector3(2.9, 0.2, 0.2), Kit.at(0, 2.3, -1.7), WOOD_DARK, NO)
	Kit.part(root, Vector3(0.5, 1.5, 1.5), Kit.at(0, 0.75, -2.0), METAL_DARK, {"solid": false, "shape": "cylinder"})
	Kit.part(root, Vector3(0.55, 0.6, 0.6), Kit.at(0, 0.75, -2.0), RED, {"solid": false, "shape": "cylinder"})
	for side in [-1, 1]:
		Kit.part(root, Vector3(0.25, 0.25, 4.6), Kit.at(side * 1.1, 1.45, 0.3) * Kit.angles(-0.15, 0, 0), WOOD_DARK, NO)
		Kit.part(root, Vector3(0.3, 0.3, 0.6), Kit.at(side * 1.1, 1.75, 2.45), RED, NO) # grips
		Kit.part(root, Vector3(0.25, 1.1, 0.25), Kit.at(side * 0.9, 0.6, 0.9), WOOD_DARK, NO) # legs


## Where things sit in the wheelbarrow's tub (local to the wheelbarrow).
static func wheelbarrow_slot(index: int) -> Vector3:
	return Vector3(0, 2.6 + index * 0.75, -0.2)


static func _hammer(root: Node3D) -> void:
	Kit.part(root, Vector3(0.35, 2.6, 0.35), Kit.at(0, 1.3, 0), WOOD_LIGHT, NO)
	Kit.part(root, Vector3(0.4, 0.5, 0.4), Kit.at(0, 0.3, 0), RED, NO) # grip
	Kit.part(root, Vector3(1.6, 0.7, 0.7), Kit.at(0, 2.7, 0), METAL_DARK, NO)
	Kit.part(root, Vector3(0.3, 0.8, 0.8), Kit.at(0.85, 2.7, 0), METAL, NO)


static func _magnet(root: Node3D) -> void:
	# A red U with shiny tips
	Kit.part(root, Vector3(2.2, 0.7, 0.7), Kit.at(0, 0.35, 0), RED, NO)
	for side in [-1, 1]:
		Kit.part(root, Vector3(0.7, 1.7, 0.7), Kit.at(side * 0.75, 1.35, 0), RED, NO)
		Kit.part(root, Vector3(0.72, 0.55, 0.72), Kit.at(side * 0.75, 2.45, 0), METAL, {"solid": false, "glow": true})


static func _fishing_rod(root: Node3D) -> void:
	var tip := Vector3(0, 4.4, -1.8)
	Kit.part(root, Vector3(0.22, Vector3.ZERO.distance_to(tip), 0.22), _beam(Vector3.ZERO, tip), WOOD_LIGHT, NO)
	Kit.part(root, Vector3(0.3, 0.6, 0.6), Kit.at(0.25, 0.8, -0.33), METAL_DARK, {"solid": false, "shape": "cylinder"})
	Kit.part(root, Vector3(0.05, 2.2, 0.05), Kit.at(0, tip.y - 1.1, tip.z), CREAM, NO) # line
	Kit.part(root, Vector3(0.6, 0.6, 0.6), Kit.at(0, tip.y - 2.4, tip.z), RED, {"solid": false, "shape": "ball"})
	Kit.part(root, Vector3(0.62, 0.25, 0.62), Kit.at(0, tip.y - 2.25, tip.z), CREAM, NO)


static func _raft(root: Node3D) -> void:
	# Five logs side by side, tied with rope, with a little mast and a striped sail
	for i in 5:
		var x := -2.0 + i
		Kit.part(root, Vector3(7, 0.9, 0.9), Kit.at(x, 0.45, 0) * Kit.angles(0, PI / 2.0, 0), WOOD if i % 2 == 0 else WOOD_DARK, {"solid": false, "shape": "cylinder"})
	for z in [-2.6, 2.6]:
		Kit.part(root, Vector3(5.2, 0.25, 0.3), Kit.at(0, 0.85, z), Config.MATERIALS.Rope.color, NO)
	Kit.part(root, Vector3(0.3, 5.5, 0.3), Kit.at(0, 3.4, 0.6), WOOD_DARK, NO)
	Kit.part(root, Vector3(3.6, 3.2, 0.12), Kit.at(0, 4.0, 0.75), CREAM, NO)
	Kit.part(root, Vector3(3.62, 0.6, 0.14), Kit.at(0, 4.4, 0.75), RED, NO)
	Kit.part(root, Vector3(0.1, 0.8, 1.2), Kit.at(0, 6.3, 0.1), RED, NO) # pennant


## The parrot: green body, red head, yellow beak, blue-tipped wings and a long tail.
## Its wings are named WingL and WingR so they can flap.
static func parrot(root: Node3D) -> void:
	var green := Color8(86, 176, 92)
	var blue := Color8(70, 120, 200)
	var yellow := Color8(250, 204, 70)
	Kit.part(root, Vector3(1.1, 1.4, 1.1), Kit.at(0, 1.0, 0) * Kit.angles(0.35, 0, 0), green, {"solid": false, "shape": "ball"})
	Kit.part(root, Vector3(0.9, 0.9, 0.9), Kit.at(0, 1.85, -0.25), RED, {"solid": false, "shape": "ball"})
	Kit.part(root, Vector3(0.3, 0.35, 0.45), Kit.at(0, 1.75, -0.75) * Kit.angles(0.5, 0, 0), yellow, NO)
	for side in [-1, 1]:
		Kit.part(root, Vector3(0.14, 0.14, 0.05), Kit.at(side * 0.3, 1.95, -0.66), Color8(30, 30, 30), NO)
		Kit.part(root, Vector3(0.2, 0.3, 0.2), Kit.at(side * 0.22, 0.25, 0), yellow, NO) # feet
		var wing := Node3D.new()
		wing.name = "WingL" if side < 0 else "WingR"
		wing.position = Vector3(side * 0.5, 1.3, 0)
		root.add_child(wing)
		Kit.part(wing, Vector3(0.9, 0.2, 1.2), Kit.at(side * 0.45, 0, 0.1), green, NO)
		Kit.part(wing, Vector3(0.5, 0.22, 0.9), Kit.at(side * 0.95, 0, 0.25), blue, NO)
	Kit.part(root, Vector3(0.3, 0.15, 1.4), Kit.at(-0.12, 0.55, 0.85) * Kit.angles(-0.7, 0, 0), RED, NO)
	Kit.part(root, Vector3(0.3, 0.15, 1.2), Kit.at(0.15, 0.6, 0.8) * Kit.angles(-0.6, 0, 0), blue, NO)


## A treasure chest whose lid (named Lid) can swing open.
static func chest(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "Chest"
	parent.add_child(root)
	Kit.part(root, Vector3(3.2, 1.8, 2.2), Kit.at(0, 0.9, 0), WOOD, NO)
	for x in [-1.1, 1.1]:
		Kit.part(root, Vector3(0.3, 1.85, 2.3), Kit.at(x, 0.92, 0), GOLD, NO)
	var lid := Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0, 1.8, 1.1) # hinge at the back
	root.add_child(lid)
	Kit.part(lid, Vector3(3.2, 0.7, 2.2), Kit.at(0, 0.35, -1.1), WOOD_DARK, NO)
	Kit.part(lid, Vector3(0.6, 0.7, 0.2), Kit.at(0, 0.0, -2.25), GOLD, {"solid": false, "glow": true})
	return root


## A tiny house (cream walls, red roof): the board uses it to show
## how many houses unlock a row of tools.
static func house_icon(parent: Node3D, position: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = position
	parent.add_child(root)
	Kit.part(root, Vector3(1.0, 0.8, 0.3), Kit.at(0, 0.4, 0), CREAM, NO)
	Kit.part(root, Vector3(0.82, 0.82, 0.32), Kit.at(0, 0.8, 0) * Kit.angles(0, 0, PI / 4.0), RED, NO)
	Kit.part(root, Vector3(0.3, 0.45, 0.34), Kit.at(0, 0.22, 0), WOOD_DARK, NO)
	return root


## A flat golden star, standing up (faces -Z).
static func star(parent: Node3D, position: Vector3, radius: float) -> MeshInstance3D:
	var kit := Kit.new()
	var points := []
	for i in 10:
		var r := radius if i % 2 == 0 else radius * 0.45
		var a := PI / 2.0 + i * TAU / 10.0
		points.append(Vector3(cos(a) * r, sin(a) * r, 0))
	for i in 10:
		kit.tri(Vector3.ZERO, points[i], points[(i + 1) % 10], Vector3(0, 0, -1), GOLD)
		kit.tri(Vector3.ZERO, points[i], points[(i + 1) % 10], Vector3(0, 0, 1), GOLD)
	var mesh := kit.commit(parent, "Star", false)
	mesh.position = position
	return mesh


## Shows a model normally ("normal"), as a see-through ghost ("ghost"), as a
## glowing golden ghost ("magic", the tool being made on the workbench), or as
## a dark shadow ("shadow", for things you can't make yet).
static func set_look(model: Node, look: String) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.has_meta("look"):
			mesh.set_meta("look", mesh.material_override)
		match look:
			"ghost":
				mesh.material_override = Kit.material(GHOST, false, 0.35)
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"magic":
				mesh.material_override = Kit.material(Color8(250, 170, 50), true, 0.7)
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"shadow":
				mesh.material_override = Kit.material(SHADOW)
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_:
				mesh.material_override = mesh.get_meta("look")
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Lamps only shine when they're real, not as a ghost or a shadow
	for light in model.find_children("*", "OmniLight3D", true, false):
		(light as OmniLight3D).visible = look == "normal"


static func no_shadows(model: Node) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _beam(a: Vector3, b: Vector3) -> Transform3D:
	var up := (b - a).normalized()
	var side := up.cross(Vector3.FORWARD) if absf(up.z) < 0.9 else up.cross(Vector3.RIGHT)
	side = side.normalized()
	var front := side.cross(up)
	return Transform3D(Basis(side, up, front), (a + b) / 2.0)
