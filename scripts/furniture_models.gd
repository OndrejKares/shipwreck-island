extends RefCounted
## The look of the furniture you make at the workbench: bed, hammock, table,
## chair, lamp, sea chest and telescope. Nothing here is solid, so you can't
## get stuck on it inside a small house.
##
## Every model stands on y = 0 and faces -Z. Sizes match FURNITURE in config.gd.

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")

const WOOD := Color8(176, 124, 78)
const WOOD_DARK := Color8(138, 92, 58)
const WOOD_LIGHT := Color8(196, 148, 98)
const RED := Color8(212, 95, 74)
const CREAM := Color8(241, 230, 204)
const BLUE := Color8(70, 110, 170)
const GOLD := Color8(240, 196, 80)
const LIGHT := Color8(255, 231, 168)
const METAL := Color8(92, 100, 108)

const NO := {"solid": false}

## How high a sailor lies on a bed or hammock (the top of the mattress).
const LIE_HEIGHT := {"Bed": 1.4, "Hammock": 1.75}
const SEAT_HEIGHT := 1.3


static func make(parent: Node3D, furniture_name: String) -> Node3D:
	var root := Node3D.new()
	root.name = furniture_name
	parent.add_child(root)
	match furniture_name:
		"Bed":
			_bed(root)
		"Hammock":
			_hammock(root)
		"Table":
			_table(root)
		"Chair":
			_chair(root)
		"Lamp":
			_lamp(root)
		"Chest":
			_chest(root)
		"Telescope":
			_telescope(root)
	return root


## A wooden bed with a mattress, a pillow at the back (+Z) and a red blanket.
static func _bed(root: Node3D) -> void:
	Kit.part(root, Vector3(2.4, 0.6, 4.2), Kit.at(0, 0.6, 0), WOOD, NO)
	for x in [-1.0, 1.0]:
		for z in [-1.9, 1.9]:
			Kit.part(root, Vector3(0.35, 0.5, 0.35), Kit.at(x, 0.25, z), WOOD_DARK, NO)
	Kit.part(root, Vector3(2.4, 2.0, 0.35), Kit.at(0, 1.0, 2.1), WOOD_DARK, NO) # headboard
	Kit.part(root, Vector3(2.4, 1.2, 0.3), Kit.at(0, 0.6, -2.1), WOOD_DARK, NO) # footboard
	Kit.part(root, Vector3(2.2, 0.4, 4.0), Kit.at(0, 1.1, 0), CREAM, NO) # mattress
	Kit.part(root, Vector3(1.6, 0.35, 0.8), Kit.at(0, 1.45, 1.45), Color(1, 1, 1), NO) # pillow
	Kit.part(root, Vector3(2.3, 0.2, 2.6), Kit.at(0, 1.35, -0.6), RED, NO) # blanket
	Kit.part(root, Vector3(2.32, 0.22, 0.3), Kit.at(0, 1.36, 0.6), CREAM, NO)


## A striped cloth hammock between two posts, along Z.
static func _hammock(root: Node3D) -> void:
	for z in [-2.3, 2.3]:
		Kit.part(root, Vector3(0.35, 3.2, 0.35), Kit.at(0, 1.6, z), WOOD_DARK, NO)
		Kit.part(root, Vector3(0.9, 0.3, 0.9), Kit.at(0, 0.15, z), WOOD_DARK, NO)
	var rope: Color = Config.MATERIALS.Rope.color
	for z in [-1, 1]:
		Kit.part(root, Vector3(0.12, 1.6, 0.12), Kit.at(0, 2.2, z * 1.9) * Kit.angles(z * 0.6, 0, 0), rope, NO)
	# The sling sags in the middle: three pieces
	Kit.part(root, Vector3(1.8, 0.2, 1.4), Kit.at(0, 1.5, 0), CREAM, NO)
	for z in [-1, 1]:
		Kit.part(root, Vector3(1.6, 0.2, 1.3), Kit.at(0, 1.75, z * 1.25) * Kit.angles(-z * 0.35, 0, 0), RED if z < 0 else CREAM, NO)
	Kit.part(root, Vector3(1.82, 0.22, 0.3), Kit.at(0, 1.52, 0), RED, NO)


static func _table(root: Node3D) -> void:
	Kit.part(root, Vector3(3.2, 0.3, 2.4), Kit.at(0, 2.2, 0), WOOD_LIGHT, NO)
	for x in [-1.3, 1.3]:
		for z in [-0.9, 0.9]:
			Kit.part(root, Vector3(0.35, 2.1, 0.35), Kit.at(x, 1.05, z), WOOD_DARK, NO)
	# A cup and a plate, so it looks lived in
	Kit.part(root, Vector3(0.9, 0.1, 0.9), Kit.at(-0.6, 2.4, 0.2), CREAM, {"solid": false, "shape": "cylinder"})
	Kit.part(root, Vector3(0.5, 0.6, 0.5), Kit.at(0.8, 2.6, -0.2), BLUE, NO)


## A chair with its back at +Z, so the one sitting on it faces -Z.
static func _chair(root: Node3D) -> void:
	Kit.part(root, Vector3(1.5, 0.25, 1.5), Kit.at(0, 1.2, 0), WOOD_LIGHT, NO)
	for x in [-0.6, 0.6]:
		for z in [-0.6, 0.6]:
			Kit.part(root, Vector3(0.25, 1.2, 0.25), Kit.at(x, 0.6, z), WOOD_DARK, NO)
		Kit.part(root, Vector3(0.25, 1.5, 0.25), Kit.at(x, 2.0, 0.65), WOOD_DARK, NO)
	Kit.part(root, Vector3(1.5, 0.5, 0.2), Kit.at(0, 2.5, 0.65), RED, NO)


## A lamp on a post. Its light is a child named "Light" (switched off for ghosts).
static func _lamp(root: Node3D) -> void:
	Kit.part(root, Vector3(1.1, 0.3, 1.1), Kit.at(0, 0.15, 0), WOOD_DARK, NO)
	Kit.part(root, Vector3(0.25, 2.6, 0.25), Kit.at(0, 1.4, 0), WOOD, NO)
	var glass := Kit.part(root, Vector3(0.9, 0.9, 0.9), Kit.at(0, 3.0, 0), LIGHT, {"solid": false, "glow": true})
	Kit.part(root, Vector3(1.1, 0.2, 1.1), Kit.at(0, 3.5, 0), WOOD_DARK, NO)
	Kit.part(root, Vector3(1.1, 0.2, 1.1), Kit.at(0, 2.5, 0), WOOD_DARK, NO)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = LIGHT
	light.omni_range = 10
	light.light_energy = 1.0
	glass.add_child(light)


## A sea chest with rope handles and a gold lock at the front (-Z).
static func _chest(root: Node3D) -> void:
	Kit.part(root, Vector3(2.6, 1.3, 1.7), Kit.at(0, 0.65, 0), WOOD, NO)
	Kit.part(root, Vector3(2.6, 0.5, 1.75), Kit.at(0, 1.5, 0), WOOD_DARK, NO)
	for x in [-0.9, 0.9]:
		Kit.part(root, Vector3(0.25, 1.8, 1.8), Kit.at(x, 0.9, 0), Config.MATERIALS.Rope.color, NO)
	Kit.part(root, Vector3(0.5, 0.5, 0.15), Kit.at(0, 1.2, -0.9), GOLD, {"solid": false, "glow": true})


## A brass telescope on three legs, looking out to -Z.
static func _telescope(root: Node3D) -> void:
	for i in 3:
		var a := i * TAU / 3.0
		var foot := Vector3(sin(a) * 0.9, 0, cos(a) * 0.9)
		var top := Vector3(0, 2.2, 0)
		var mid := (foot + top) / 2.0
		var up := (top - foot).normalized()
		var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		Kit.part(root, Vector3(0.2, foot.distance_to(top), 0.2), Transform3D(Basis(side, up, side.cross(up)), mid), WOOD_DARK, NO)
	var tube := Kit.at(0, 2.6, -0.2) * Kit.angles(0.35, PI / 2.0, 0)
	Kit.part(root, Vector3(3.0, 0.5, 0.5), tube, GOLD, {"solid": false, "shape": "cylinder"})
	Kit.part(root, Vector3(0.4, 0.7, 0.7), tube * Kit.at(-1.4, 0, 0), METAL, {"solid": false, "shape": "cylinder"})
	Kit.part(root, Vector3(0.3, 0.3, 0.3), tube * Kit.at(1.6, 0, 0), Color8(140, 210, 240), {"solid": false, "shape": "cylinder", "glow": true})
