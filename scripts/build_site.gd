extends Node3D
## A build site: a see-through slab where a house will go.
##
## Each house is built in steps (stages, see RECIPES in config.gd). The site only
## takes what the current step needs. Every thing you bring makes one more part
## of the house pop into place, and the next part waits as a see-through "ghost",
## so you can watch the house grow. Floating pictures above the site show what
## to bring next, so it works without reading.
##
## Its front (-Z) is where the door goes, and where a sailor will stand.
##
## A finished house can be walked into (the roof hides while you're inside so
## you can see), and it wants furniture from the workbench: see-through ghosts
## inside and floating pictures above the house show what still goes in.
## The sailor who lives there uses the bed, chair and so on (see sailor.gd).

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Item = preload("res://scripts/item.gd")
const Tools = preload("res://scripts/tool_models.gd")
const Furniture = preload("res://scripts/furniture_models.gd")

const GHOST_COLOR := Color(1.0, 0.957, 0.839)

const WOOD := Color8(176, 124, 78)
const WOOD_DARK := Color8(138, 92, 58)
const WOOD_LIGHT := Color8(196, 148, 98)
const ROOF := Color8(212, 95, 74)
const CREAM := Color8(241, 230, 204)
const WINDOW := Color8(255, 231, 168)
const DOOR := Color8(110, 74, 50)

# Inside the finished houses, in house coordinates (y = 0 is the ground, the
# door is at -Z):
#   box:       the inside, [lowest corner, highest corner] (for "is the player in here?")
#   route:     how a sailor walks in: [x, y, z, on_ground]; the last point is the middle
#   furniture: where each piece goes: [x, y, z, turn]
#   ladder:    (tower) where the player climbs: bottom, top, and where you land going down
const INSIDE := {
	"tent": {
		"box": [Vector3(-5.5, -1.0, -5.0), Vector3(5.5, 7.0, 5.0)],
		"route": [[0, 0, -8.5, true], [0, 0, -5.5, true], [0, 0, -1.2, true]],
		"furniture": {"Hammock": [-2.5, 0, 0.6, 0.0], "Chair": [2.1, 0, -1.6, 0.0], "Chest": [2.3, 0, 2.6, PI / 2.0]},
	},
	"cabin": {
		"box": [Vector3(-6.5, -1.0, -5.8), Vector3(6.5, 9.0, 5.8)],
		"route": [[0, 0, -10.5, true], [0, 0, -9.3, true], [0, 1.2, -5.2, false], [0, 1.2, -1.2, false]],
		"furniture": {"Bed": [-4.1, 1.2, 2.5, 0.0], "Table": [3.0, 1.2, 2.9, 0.0], "Chair": [3.0, 1.2, 0.7, PI], "Lamp": [-5.2, 1.2, -4.3, 0.0]},
	},
	"tower": {
		"box": [Vector3(-3.7, 6.6, -5.0), Vector3(3.7, 15.0, 3.7)],
		"route": [[0, 0, -9.0, true], [0, 0, -5.7, true], [0, 7.4, -5.7, false], [0, 7.4, -4.3, false], [0, 7.4, -1.2, false]],
		"furniture": {"Bed": [-2.0, 7.4, 1.0, 0.0], "Telescope": [2.0, 7.4, -0.2, -PI / 2.0], "Chair": [1.4, 7.4, 2.4, PI / 2.0]},
		"ladder": [Vector3(0, 0, -6.6), Vector3(0, 7.5, -2.0), Vector3(0, 0.3, -7.6)],
	},
}

var site_id := ""
var recipe_name := ""
var recipe: Dictionary
var size := Vector3(14, 1, 12)
var delivered := {} # material -> how many were brought in total
var built := false
var furniture: Array = [] # the furniture brought into this house

var _roof: Array = [] # roof parts, hidden while the player is inside
var _open := false
var _furniture_root: Node3D
var _furniture_models := {} # furniture name -> model inside the house
var _wish: Node3D # floating pictures of the furniture that still goes in

var _ghost: MeshInstance3D
var _label: Label3D
var _icons: Node3D
var _house: Node3D
var _height := 8.0 # how tall the finished house is (for the label and confetti)

# The house's parts, waiting to appear: "stage|material" -> Array of Node3D groups
var _slots := {}
var _shown := {} # "stage|material" -> how many groups are showing
var _solid := false # while building, parts are not solid (so you can't get stuck)
var _building_stage := 0 # used by the house shapes below


## xform: the center of the outline slab.
## recipe_key: a house from RECIPES in config.gd, or "Workshop".
func setup(id: String, xform: Transform3D, slab_size: Vector3, recipe_key: String, saved_delivered: Dictionary) -> void:
	site_id = id
	name = id
	transform = xform
	size = slab_size
	recipe_name = recipe_key
	recipe = Config.WORKSHOP_RECIPE if recipe_key == "Workshop" else Config.RECIPES[recipe_key]
	for material in saved_delivered:
		if Config.MATERIALS.has(material):
			delivered[material] = mini(int(saved_delivered[material]), total_needs(material))

	_ghost = Kit.part(self, size, Transform3D.IDENTITY, GHOST_COLOR, {"alpha": 0.45, "shadow": false, "name": "Ghost"})

	_house = _make_house(false)

	# Floating name and step, e.g. "Log cabin / Walls and windows"
	_label = Label3D.new()
	# Above the front edge, low enough to stay in view even for the tall tower
	var float_y := clampf(_height + 3.0, 10.0, 12.0)
	_label.position = Vector3(0, float_y + 3.2, -size.z / 2.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 64
	_label.pixel_size = 0.018
	_label.outline_size = 14
	_label.outline_modulate = Color(0.16, 0.2, 0.18)
	_label.modulate = Color(1, 1, 1)
	_label.visibility_range_end = 90.0
	add_child(_label)

	# Floating pictures of what to bring, e.g. a plank "x3" and a glass pane "x2"
	_icons = Node3D.new()
	_icons.name = "Needs"
	_icons.position = Vector3(0, float_y, -size.z / 2.0)
	add_child(_icons)

	_update(true)


# What the site needs --------------------------------------------------------------

func stages() -> Array:
	return recipe.stages


## How many of a material the whole house needs.
func total_needs(material: String) -> int:
	var total := 0
	for stage in recipe.stages:
		total += int(stage.needs.get(material, 0))
	return total


## How many of a material went into one stage so far.
func stage_delivered(stage_index: int, material: String) -> int:
	var before := 0
	for i in stage_index:
		before += int(recipe.stages[i].needs.get(material, 0))
	var need := int(recipe.stages[stage_index].needs.get(material, 0))
	return clampi(int(delivered.get(material, 0)) - before, 0, need)


func is_stage_done(stage_index: int) -> bool:
	var needs: Dictionary = recipe.stages[stage_index].needs
	for material in needs:
		if stage_delivered(stage_index, material) < int(needs[material]):
			return false
	return true


## The step being built now (stages().size() when the house is finished).
func current_stage() -> int:
	for i in recipe.stages.size():
		if not is_stage_done(i):
			return i
	return recipe.stages.size()


func current_stage_name() -> String:
	var i := current_stage()
	return recipe.stages[i].name if i < recipe.stages.size() else ""


func is_complete() -> bool:
	return current_stage() >= recipe.stages.size()


## How many more of a material the current step wants (0 = not now).
func still_needs(material: String) -> int:
	var i := current_stage()
	if i >= recipe.stages.size():
		return 0
	return maxi(int(recipe.stages[i].needs.get(material, 0)) - stage_delivered(i, material), 0)


## The materials the current step is still waiting for.
func wanted_now() -> Array:
	var wanted := []
	for material in Config.MATERIALS:
		if still_needs(material) > 0:
			wanted.append(material)
	return wanted


## Does any step of this house use this material?
func needs_material(material: String) -> bool:
	return total_needs(material) > 0


## A house, where a sailor moves in (the workshop is not).
func is_house() -> bool:
	return recipe_name != "Workshop"


## Adds one thing you brought. count: how much it counts (2 with the hammer),
## never more than the current step still wants.
func add_material(material: String, count := 1) -> void:
	delivered[material] = int(delivered.get(material, 0)) + mini(count, still_needs(material))
	_update(false)


## The spot in front of the door, where a sailor stands.
func stand_position() -> Vector3:
	return global_transform * Vector3(0, size.y / 2.0, -(size.z / 2.0 + Config.STAND_IN_FRONT_OF_HOUSE))


func prompt_position() -> Vector3:
	return global_position


# Inside the house: walking in, furniture, and the sailor's spots ------------------

func _inside() -> Dictionary:
	return INSIDE.get(recipe.get("model", ""), {})


## House coordinates (y = 0 on the ground) to world coordinates.
func house_point(local: Vector3) -> Vector3:
	return global_transform * (local + Vector3(0, -size.y / 2.0, 0))


## Is this point (in the world) inside the finished house?
func contains(point: Vector3) -> bool:
	var box: Array = _inside().get("box", [])
	if not built or box.is_empty():
		return false
	var local := global_transform.affine_inverse() * point + Vector3(0, size.y / 2.0, 0)
	var low: Vector3 = box[0]
	var high: Vector3 = box[1]
	return local.x > low.x and local.x < high.x and local.y > low.y and local.y < high.y and local.z > low.z and local.z < high.z


## Hides the roof while the player is inside, so the camera can see in.
func set_open(open: bool) -> void:
	if open == _open:
		return
	_open = open
	for node in _roof:
		if is_instance_valid(node):
			(node as Node3D).visible = not open


## The tower's ladder, in the world: [bottom, top (inside the room), landing when you go down].
## Empty for houses without a ladder.
func ladder() -> Array:
	var points := []
	for p in _inside().get("ladder", []):
		points.append(house_point(p))
	return points


## The player's way up or down the tower's ladder, in the world.
func ladder_path(up: bool) -> Array:
	var points := [Vector3(0, 0.2, -6.0), Vector3(0, 7.6, -6.0), Vector3(0, 7.6, -2.0)]
	if not up:
		points = [Vector3(0, 7.6, -2.0), Vector3(0, 7.6, -6.0), Vector3(0, 0.2, -6.0), Vector3(0, 0.2, -7.8)]
	var path := []
	for p in points:
		path.append(house_point(p))
	return path


## How a sailor walks in: [{p: Vector3, ground: bool}], from out front to the middle.
func route_in() -> Array:
	var route := []
	for r in _inside().get("route", []):
		route.append({"p": house_point(Vector3(r[0], r[1], r[2])), "ground": r[3]})
	return route


func furniture_list() -> Array:
	return Config.HOUSE_FURNITURE.get(recipe_name, [])


func has_furniture(furniture_name: String) -> bool:
	return furniture.has(furniture_name)


## Does this house want this piece of furniture now?
func wants_furniture(furniture_name: String) -> bool:
	return built and furniture_list().has(furniture_name) and not furniture.has(furniture_name)


## The furniture that still goes in, in order.
func missing_furniture() -> Array:
	if not built:
		return []
	var missing := []
	for f in furniture_list():
		if not furniture.has(f):
			missing.append(f)
	return missing


func is_furnished() -> bool:
	return built and missing_furniture().is_empty()


## Puts a piece of furniture in. instant: no pop (loading a save).
func add_furniture(furniture_name: String, instant := false) -> void:
	if not furniture_list().has(furniture_name) or furniture.has(furniture_name):
		return
	furniture.append(furniture_name)
	if built:
		_update_furniture(instant)


## A sailor's spot at a piece of furniture: {pos, yaw} (pos on the floor), or {}
## when it isn't in the house.
func furniture_spot(furniture_name: String) -> Dictionary:
	var spots: Dictionary = _inside().get("furniture", {})
	if not spots.has(furniture_name) or not furniture.has(furniture_name):
		return {}
	var f: Array = spots[furniture_name]
	var turn: float = f[3] + global_rotation.y
	return {"pos": house_point(Vector3(f[0], f[1], f[2])), "yaw": turn}


## The middle of the house, inside (where a sailor's way in ends).
func middle() -> Vector3:
	var route: Array = _inside().get("route", [])
	var r: Array = route[-1]
	return house_point(Vector3(r[0], r[1], r[2]))


func _update_furniture(instant: bool) -> void:
	var spots: Dictionary = _inside().get("furniture", {})
	for f in furniture_list():
		if not spots.has(f):
			continue
		var model: Node3D = _furniture_models.get(f)
		if model == null:
			model = Tools.make(_furniture_root, f)
			var spot: Array = spots[f]
			model.transform = Transform3D(Basis(Vector3.UP, spot[3]), Vector3(spot[0], spot[1], spot[2]))
			_furniture_models[f] = model
		if furniture.has(f):
			if model.get_meta("state", "") != "placed":
				Tools.set_look(model, "normal")
				if not instant:
					model.scale = Vector3(0.2, 0.2, 0.2)
					var tween := create_tween()
					tween.tween_property(model, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				model.set_meta("state", "placed")
		elif model.get_meta("state", "") != "ghost":
			# Still missing: a see-through ghost where it will go
			Tools.set_look(model, "ghost")
			model.set_meta("state", "ghost")

	# Floating pictures above the house of what still goes in
	for child in _wish.get_children():
		child.queue_free()
	var missing := missing_furniture()
	var spacing := 4.0
	var x := -spacing * (missing.size() - 1) / 2.0
	for f in missing:
		var holder := Node3D.new()
		holder.position = Vector3(x, 0, 0)
		_wish.add_child(holder)
		var spin := Node3D.new()
		spin.name = "Spin"
		spin.rotation = Vector3(deg_to_rad(20), 0, 0)
		holder.add_child(spin)
		var model := Tools.make(spin, f)
		var fit := 2.8 / Tools.model_size(f)
		model.scale = Vector3(fit, fit, fit)
		model.position = Vector3(0, -1.2, 0)
		Tools.no_shadows(model)
		for light in model.find_children("*", "OmniLight3D", true, false):
			(light as OmniLight3D).visible = false
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).visibility_range_end = 90.0
		x += spacing
	if not instant and missing.is_empty():
		_confetti()


# Showing the progress --------------------------------------------------------------

func _update(instant: bool) -> void:
	var now := current_stage()
	var stage_list: Array = recipe.stages
	_label.text = recipe.display_name
	if now < stage_list.size():
		_label.text += "\n%d / %d   %s" % [now + 1, stage_list.size(), stage_list[now].name]

	for s in stage_list.size():
		var needs: Dictionary = stage_list[s].needs
		for material in needs:
			var key := "%d|%s" % [s, material]
			var groups: Array = _slots.get(key, [])
			if groups.is_empty():
				continue
			var have := stage_delivered(s, material)
			var showing := ceili(float(have) * groups.size() / float(needs[material]))
			var before: int = _shown.get(key, 0)
			for k in groups.size():
				var group: Node3D = groups[k]
				if k < showing:
					_set_ghost(group, false)
					group.visible = true
					if not instant and k >= before:
						_pop(group)
				elif s == now and k == showing:
					# The next part waits as a see-through ghost
					_set_ghost(group, true)
					group.visible = true
				else:
					group.visible = false
			_shown[key] = showing
	_rebuild_icons()


func _pop(group: Node3D) -> void:
	group.scale = Vector3(0.2, 0.2, 0.2)
	var tween := create_tween()
	tween.tween_property(group, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_ghost(group: Node3D, ghost: bool) -> void:
	if group.get_meta("ghost", false) == ghost:
		return
	group.set_meta("ghost", ghost)
	for node in group.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.has_meta("look"):
			mesh.set_meta("look", mesh.material_override)
		mesh.material_override = Kit.material(GHOST_COLOR, false, 0.35) if ghost else mesh.get_meta("look")
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if ghost else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for light in group.find_children("*", "OmniLight3D", true, false):
		(light as OmniLight3D).visible = not ghost


## A row of little material models with "x2" next to each, above the site.
func _rebuild_icons() -> void:
	for child in _icons.get_children():
		child.queue_free()
	var wanted := wanted_now()
	var spacing := 4.2
	var x := -spacing * (wanted.size() - 1) / 2.0
	for material in wanted:
		var holder := Node3D.new()
		holder.position = Vector3(x - 0.8, 0, 0)
		holder.scale = Vector3(1.3, 1.3, 1.3)
		_icons.add_child(holder)
		var model := Node3D.new()
		model.name = "Spin"
		model.rotation = Vector3(deg_to_rad(25), 0, 0)
		holder.add_child(model)
		Item.make_model(model, material)
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var count := Label3D.new()
		count.text = "x%d" % still_needs(material)
		count.position = Vector3(x + 1.4, 0, 0)
		count.font_size = 72
		count.pixel_size = 0.02
		count.outline_size = 16
		count.outline_modulate = Color(0.16, 0.2, 0.18)
		count.no_depth_test = true
		count.visibility_range_end = 90.0
		_icons.add_child(count)
		x += spacing


func _process(delta: float) -> void:
	var icons := _icons if not built else _wish
	if icons == null or icons.get_child_count() == 0:
		return
	# The pictures turn to face the camera, and the models in them spin slowly
	var camera := get_viewport().get_camera_3d()
	if camera:
		var to_camera := camera.global_position - icons.global_position
		icons.global_rotation = Vector3(0, atan2(to_camera.x, to_camera.z), 0)
	for holder in icons.get_children():
		var spin := holder.get_node_or_null("Spin") as Node3D
		if spin:
			spin.rotate_y(delta * 1.2)


## Finishes the house. from_save: no celebration (it was already there).
func complete(from_save: bool) -> void:
	built = true
	_ghost.queue_free()
	_label.queue_free()
	_icons.queue_free()
	_icons = null
	_house.queue_free()

	# The finished house is rebuilt with solid walls
	var house := _make_house(true)
	if is_house():
		_furniture_root = Node3D.new()
		_furniture_root.name = "Furniture"
		_furniture_root.position = Vector3(0, -size.y / 2.0, 0)
		add_child(_furniture_root)
		_wish = Node3D.new()
		_wish.name = "Wishes"
		_wish.position = Vector3(0, clampf(_height + 3.0, 10.0, 12.0), -size.z / 2.0)
		add_child(_wish)
		_update_furniture(true)
	if from_save:
		return
	var tween := create_tween()
	tween.tween_property(house, "scale", Vector3(1.1, 1.15, 1.1), 0.18).set_ease(Tween.EASE_OUT)
	tween.tween_property(house, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_confetti()


# The house shapes ------------------------------------------------------------------
#
# Each shape is made of groups. A group is the part that appears for one
# delivered thing (one plank, one rope...). part() puts a piece into the group
# made by slot(stage, material). If a step needs more things than there are
# groups (or fewer), the groups are spread out over the deliveries.

func _make_house(solid: bool) -> Node3D:
	_solid = solid
	_slots = {}
	_shown = {}
	_roof = []
	var house := Node3D.new()
	house.name = "House"
	house.position = Vector3(0, -size.y / 2.0, 0) # on the ground, where the slab is
	add_child(house)
	match recipe.get("model", "cabin"):
		"tent":
			_height = _make_tent(house)
		"tower":
			_height = _make_tower(house)
		"workshop":
			_height = _make_workshop(house)
		_:
			_height = _make_cabin(house)

	for key in _slots:
		for group in _slots[key]:
			_center_group(group)
			if solid:
				group.visible = true
			else:
				group.visible = false
	return house


func slot(house: Node3D, stage: int, material: String) -> Node3D:
	var key := "%d|%s" % [stage, material]
	if not _slots.has(key):
		_slots[key] = []
	var group := Node3D.new()
	group.name = "Step%d_%s%d" % [stage + 1, material, _slots[key].size() + 1]
	house.add_child(group)
	_slots[key].append(group)
	return group


func part(group: Node3D, part_size: Vector3, xform: Transform3D, color: Color, opts := {}) -> MeshInstance3D:
	var o := opts.duplicate()
	if not _solid or o.get("glow", false):
		o["solid"] = false
	# Finished houses stop the player but not the camera, so the camera can
	# look into a house you walked into
	o["layer"] = Kit.WALL_LAYER
	return Kit.part(group, part_size, xform, color, o)


## A box stretched from point a to point b (a pole, a rope, a beam).
func beam(group: Node3D, a: Vector3, b: Vector3, thickness: float, color: Color, opts := {}) -> MeshInstance3D:
	return part(group, Vector3(thickness, a.distance_to(b), thickness), beam_xform(a, b), color, opts)


## A flat board from a to b, `width` wide (across) and `thick` thick.
func board(group: Node3D, a: Vector3, b: Vector3, width: float, thick: float, color: Color) -> MeshInstance3D:
	return part(group, Vector3(thick, a.distance_to(b), width), beam_xform(a, b), color)


static func beam_xform(a: Vector3, b: Vector3) -> Transform3D:
	var up := (b - a).normalized()
	var side := up.cross(Vector3.FORWARD) if absf(up.z) < 0.9 else up.cross(Vector3.RIGHT)
	side = side.normalized()
	var front := side.cross(up)
	return Transform3D(Basis(side, up, front), (a + b) / 2.0)


## Moves a group's origin to the middle of its parts, so it pops in from there.
func _center_group(group: Node3D) -> void:
	var sum := Vector3.ZERO
	var count := 0
	for child in group.get_children():
		if child is MeshInstance3D:
			var mesh := child as MeshInstance3D
			sum += mesh.transform * mesh.get_aabb().get_center()
			count += 1
	if count == 0:
		return
	var center := sum / count
	group.position += center
	for child in group.get_children():
		(child as Node3D).position -= center


## Sail tent: poles, then ropes, then striped sail cloth, then a lantern.
func _make_tent(house: Node3D) -> float:
	var ridge := 8.5
	var half_x := 5.5
	var half_z := 4.8
	# 1. Poles: two A-frames and the ridge pole on top
	for z in [-half_z, half_z]:
		var g := slot(house, 0, "Wood")
		beam(g, Vector3(-half_x, 0, z), Vector3(0.3, ridge + 0.5, z), 0.6, WOOD_DARK)
		beam(g, Vector3(half_x, 0, z), Vector3(-0.3, ridge + 0.5, z), 0.6, WOOD_DARK)
	var top := slot(house, 0, "Wood")
	part(top, Vector3(0.6, 0.6, half_z * 2.0 + 1.6), Kit.at(0, ridge, 0), WOOD)

	# 2. Ropes from the top of each A-frame down to pegs in the ground
	for z in [-half_z, half_z]:
		var g := slot(house, 1, "Rope")
		var peg_z: float = z + signf(z) * 2.4
		for x in [-3.5, 3.5]:
			beam(g, Vector3(0, ridge, z), Vector3(x, 0.3, peg_z), 0.16, Config.MATERIALS.Rope.color, {"solid": false})
			part(g, Vector3(0.4, 0.9, 0.4), Kit.at(x, 0.2, peg_z), WOOD_DARK, {"solid": false})

	# 3. Sail cloth: four panels, striped like a beach tent
	var angle := atan2(ridge, half_x)
	var slope := Vector2(half_x, ridge).length() + 0.4
	for z in [-half_z / 2.0, half_z / 2.0]:
		for side in [-1, 1]:
			var g := slot(house, 2, "Cloth")
			var a := Vector3(side * (half_x + 0.4), 0.2, z)
			var b := Vector3(side * 0.05, ridge + 0.35, z)
			_roof.append(board(g, a, b, half_z + 0.2, 0.2, CREAM))
			# Red stripes across the panel
			for t in [0.25, 0.6]:
				var p := a.lerp(b, t)
				_roof.append(part(g, Vector3(0.24, slope * 0.12, half_z + 0.24), Transform3D(beam_xform(a, b).basis, p), ROOF))
	# 4. A glowing lantern hanging under the ridge, at the front
	var lamp := slot(house, 3, "Glass")
	part(lamp, Vector3(0.12, 1.4, 0.12), Kit.at(0, ridge - 1.0, -half_z - 0.4), WOOD_DARK)
	var glass := part(lamp, Vector3(1.0, 1.3, 1.0), Kit.at(0, ridge - 2.2, -half_z - 0.4), WINDOW, {"glow": true})
	part(lamp, Vector3(1.3, 0.25, 1.3), Kit.at(0, ridge - 1.45, -half_z - 0.4), WOOD_DARK)
	var light := OmniLight3D.new()
	light.light_color = WINDOW
	light.omni_range = 12
	light.light_energy = 1.2
	glass.add_child(light)
	return ridge


## Log cabin: a plank floor, log walls with windows, then a red roof and a door.
func _make_cabin(house: Node3D) -> float:
	var width := size.x - 1.0
	var depth := size.z - 1.0
	var floor_y := 1.2
	var log_size := 1.0
	var layers := 7 # tall enough to walk in through the door
	var wall_top := floor_y + layers * log_size

	# 1. Floor: three wide planks
	for i in 3:
		var g := slot(house, 0, "Wood")
		var z := -depth / 2.0 + depth / 6.0 + i * depth / 3.0
		part(g, Vector3(width, 0.4, depth / 3.0 - 0.1), Kit.at(0, floor_y - 0.2, z), WOOD_LIGHT if i % 2 == 0 else WOOD)

	# 2. Walls: one ring of logs per plank, with gaps for the door and two windows
	var door_gap := [-1.6, 1.6]
	var window_y := [floor_y + 2.0, floor_y + 4.0]
	var windows := [[-5.0, -2.8], [2.8, 5.0]]
	for layer in layers:
		var g := slot(house, 1, "Wood")
		var y := floor_y + log_size / 2.0 + layer * log_size
		var color := WOOD if layer % 2 == 0 else WOOD_DARK
		var gaps := []
		if y < floor_y + 5.6:
			gaps.append(door_gap)
		if y > window_y[0] and y < window_y[1]:
			gaps.append_array(windows)
		# Front: split around the gaps
		for span in _spans(-width / 2.0, width / 2.0, gaps):
			part(g, Vector3(span[1] - span[0], log_size, log_size), Kit.at((span[0] + span[1]) / 2.0, y, -depth / 2.0), color, {"shape": "cylinder"})
		part(g, Vector3(width + 0.6, log_size, log_size), Kit.at(0, y, depth / 2.0), color, {"shape": "cylinder"})
		for x in [-width / 2.0, width / 2.0]:
			part(g, Vector3(depth + 0.6, log_size, log_size), Kit.at(x, y + 0.02, 0) * Kit.angles(0, PI / 2.0, 0), color, {"shape": "cylinder"})
	for w in windows:
		var g := slot(house, 1, "Glass")
		var x: float = (w[0] + w[1]) / 2.0
		part(g, Vector3(w[1] - w[0], window_y[1] - window_y[0], 0.2), Kit.at(x, (window_y[0] + window_y[1]) / 2.0, -depth / 2.0), WINDOW, {"glow": true})
		part(g, Vector3(0.2, window_y[1] - window_y[0], 0.3), Kit.at(x, (window_y[0] + window_y[1]) / 2.0, -depth / 2.0 - 0.05), WOOD_DARK)
		part(g, Vector3(w[1] - w[0] + 0.6, 0.3, 0.8), Kit.at(x, window_y[0] - 0.1, -depth / 2.0 - 0.3), WOOD_DARK)

	# 3. Roof: four red slabs (left/right, front/back), then the gables and door
	var roof_width := width + 1.0
	var angle := deg_to_rad(30)
	var slab_length := (roof_width / 2.0) / cos(angle) + 1.0
	var roof_rise := (roof_width / 4.0) * tan(angle)
	var half_depth := depth / 2.0 + 0.8
	var roof_groups := []
	for z in [-half_depth / 2.0, half_depth / 2.0]:
		for side in [-1, 1]:
			var g := slot(house, 2, "Wood")
			roof_groups.append(g)
			var xf := Kit.at(side * roof_width / 4.0, wall_top + roof_rise, z) * Kit.angles(0, 0, -side * angle)
			_roof.append(part(g, Vector3(slab_length, 0.6, half_depth), xf, ROOF))
			_roof.append(part(g, Vector3(slab_length * 0.3, 0.62, half_depth + 0.02), xf, CREAM, {"solid": false}))
	# Gables: the triangles under the roof, front and back
	var gable_height := (width / 2.0) * tan(angle)
	for i in 2:
		var z: float = [-depth / 2.0, depth / 2.0][i]
		var kit := Kit.new()
		kit.tri(Vector3(-width / 2.0, wall_top, z), Vector3(width / 2.0, wall_top, z), Vector3(0, wall_top + gable_height, z), Vector3(0, 0, signf(z)), WOOD)
		_roof.append(kit.commit(roof_groups[i * 2], "Gable"))
	# The door (standing open, so you can walk in) and a ramp up to the floor
	# come with the very last roof slab
	var last: Node3D = roof_groups[3]
	var door := Node3D.new()
	door.name = "Door"
	last.add_child(door)
	var hinge := Transform3D(Basis(Vector3.UP, deg_to_rad(100)), Vector3(1.6, floor_y + 2.7, -depth / 2.0 - 0.3))
	part(door, Vector3(3, 5.4, 0.3), hinge * Kit.at(-1.5, 0, 0), DOOR, {"solid": false})
	part(door, Vector3(0.35, 0.35, 0.2), hinge * Kit.at(-2.5, 0, -0.2), WINDOW, {"solid": false})
	var ramp_run := 3.4
	var ramp_tilt := atan2(floor_y, ramp_run)
	part(door, Vector3(3.4, 0.3, Vector2(ramp_run, floor_y).length() + 0.2),
		Kit.at(0, floor_y / 2.0 - 0.1, -depth / 2.0 - ramp_run / 2.0) * Kit.angles(-ramp_tilt, 0, 0), WOOD_DARK)
	return wall_top + gable_height


## Lookout tower: four legs, a floor with a rope ladder, a little room with
## windows, then a cloth roof with a flag on top.
func _make_tower(house: Node3D) -> float:
	var leg_half := 3.8
	var deck_y := 7.0
	var room := 7.2
	var room_h := 6.0 # tall enough to stand in

	# 1. Legs (each with a diagonal brace)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var g := slot(house, 0, "Wood")
		var x := corner.x * leg_half
		var z := corner.y * leg_half
		part(g, Vector3(0.9, deck_y + 0.4, 0.9), Kit.at(x, (deck_y + 0.4) / 2.0, z), WOOD_DARK)
		beam(g, Vector3(x, 1.0, z), Vector3(x * 0.1, deck_y - 0.6, z), 0.4, WOOD, {"solid": false})

	# 2. Floor (three planks) and a rope ladder at the front
	var deck := room + 2.6
	for i in 3:
		var g := slot(house, 1, "Wood")
		var x := -deck / 2.0 + deck / 6.0 + i * deck / 3.0
		part(g, Vector3(deck / 3.0 - 0.1, 0.5, deck), Kit.at(x, deck_y + 0.15, 0), WOOD_LIGHT if i % 2 == 0 else WOOD)
	var rope: Color = Config.MATERIALS.Rope.color
	var ladder_z := -deck / 2.0 - 0.2
	for half in 2:
		var g := slot(house, 1, "Rope")
		var y0 := 0.0 if half == 0 else deck_y / 2.0
		var y1 := deck_y / 2.0 if half == 0 else deck_y + 0.4
		for x in [-0.9, 0.9]:
			part(g, Vector3(0.15, y1 - y0, 0.15), Kit.at(x, (y0 + y1) / 2.0, ladder_z), rope, {"solid": false})
		var y := y0 + 0.5
		while y < y1 - 0.2:
			part(g, Vector3(1.8, 0.18, 0.3), Kit.at(0, y, ladder_z), WOOD_DARK, {"solid": false})
			y += 1.0

	# 3. Little room: four walls, two windows
	var floor_top := deck_y + 0.4
	var wall_y := floor_top + room_h / 2.0
	var walls := [
		[Vector3(room, room_h, 0.5), Vector3(0, wall_y, -room / 2.0)],
		[Vector3(0.5, room_h, room), Vector3(room / 2.0, wall_y, 0)],
		[Vector3(room, room_h, 0.5), Vector3(0, wall_y, room / 2.0)],
		[Vector3(0.5, room_h, room), Vector3(-room / 2.0, wall_y, 0)],
	]
	for i in walls.size():
		var g := slot(house, 2, "Wood")
		var w: Array = walls[i]
		if i == 0:
			# The front wall has a doorway in the middle
			var side_w := (room - 3.0) / 2.0
			for side in [-1, 1]:
				part(g, Vector3(side_w, room_h, 0.5), Kit.at(side * (1.5 + side_w / 2.0), wall_y, -room / 2.0), WOOD)
			part(g, Vector3(3.0, 0.4, 0.5), Kit.at(0, floor_top + room_h - 0.2, -room / 2.0), WOOD)
		else:
			part(g, w[0], Transform3D(Basis(), w[1]), WOOD if i % 2 == 0 else WOOD_LIGHT)
	for side in [-1, 1]:
		var g := slot(house, 2, "Glass")
		part(g, Vector3(0.3, 1.8, 2.4), Kit.at(side * (room / 2.0 + 0.15), wall_y + 0.3, 0), WINDOW, {"glow": true})
		part(g, Vector3(0.4, 0.25, 2.8), Kit.at(side * (room / 2.0 + 0.2), wall_y - 0.7, 0), WOOD_DARK)

	# 4. Roof: a striped cloth pyramid in two halves, then a flag on top
	var roof_base := floor_top + room_h
	var peak := Vector3(0, roof_base + 4.2, 0)
	var r := room / 2.0 + 0.9
	var corners := [Vector3(-r, roof_base, -r), Vector3(r, roof_base, -r), Vector3(r, roof_base, r), Vector3(-r, roof_base, r)]
	for half in 2:
		var g := slot(house, 3, "Cloth")
		var kit := Kit.new()
		for i in [half * 2, half * 2 + 1]:
			var a: Vector3 = corners[i]
			var b: Vector3 = corners[(i + 1) % 4]
			var outward := ((a + b) / 2.0 - Vector3(0, roof_base, 0)).normalized()
			kit.tri(a, b, peak, outward, ROOF if i % 2 == 0 else CREAM)
			kit.tri(b, a, peak, -outward, WOOD_DARK) # the underside
		_roof.append(kit.commit(g, "Roof"))
	var flag := slot(house, 3, "Cloth")
	part(flag, Vector3(0.25, 3.5, 0.25), Kit.at(0, peak.y + 1.5, 0), WOOD_DARK, {"solid": false})
	part(flag, Vector3(0.1, 1.4, 2.2), Kit.at(0, peak.y + 2.5, -1.2), ROOF, {"solid": false})
	return peak.y + 3.0


## Workshop: a workbench, four posts, then a roof tied on with rope and a sign
## with a hammer on it. The tools are made on the workbench (see workshop.gd).
func _make_workshop(house: Node3D) -> float:
	var bench_y := 3.4
	var post_x := size.x / 2.0 - 0.8
	var post_z := size.z / 2.0 - 0.8
	var post_h := 8.5

	# 1. Workbench: two pairs of legs, then the thick top with a vise
	for side in [-1, 1]:
		var g := slot(house, 0, "Wood")
		for z in [-1.2, 1.2]:
			part(g, Vector3(0.6, bench_y, 0.6), Kit.at(side * 3.4, bench_y / 2.0, z), WOOD_DARK)
		part(g, Vector3(0.4, 0.4, 2.6), Kit.at(side * 3.4, 1.0, 0), WOOD_DARK)
	var top := slot(house, 0, "Wood")
	part(top, Vector3(8.4, 0.6, 3.4), Kit.at(0, bench_y + 0.3, 0), WOOD_LIGHT)
	part(top, Vector3(7.4, 0.3, 2.8), Kit.at(0, 1.0, 0), WOOD, {"solid": false}) # shelf
	part(top, Vector3(0.9, 0.9, 0.9), Kit.at(3.6, bench_y + 0.9, -1.4), Config.MATERIALS.Glass.color.darkened(0.5)) # vise

	# 2. Posts: the front pair, then the back pair with beams along the top
	for z in [-post_z, post_z]:
		var g := slot(house, 1, "Wood")
		for x in [-post_x, post_x]:
			part(g, Vector3(0.8, post_h, 0.8), Kit.at(x, post_h / 2.0, z), WOOD_DARK)
		part(g, Vector3(post_x * 2.0 + 0.8, 0.6, 0.6), Kit.at(0, post_h - 0.3, z), WOOD)

	# 3. Roof: two slabs, then rope tied round the post tops, and a sign
	var rise := 2.4
	var slab := Vector2(post_x + 1.2, rise).length()
	var tilt := atan2(rise, post_x + 1.2)
	for side in [-1, 1]:
		var g := slot(house, 2, "Wood")
		var xf := Kit.at(side * (post_x + 1.2) / 2.0, post_h + rise / 2.0, 0) * Kit.angles(0, 0, -side * tilt)
		part(g, Vector3(slab, 0.5, post_z * 2.0 + 2.0), xf, ROOF)
		part(g, Vector3(slab * 0.3, 0.52, post_z * 2.0 + 2.02), xf, CREAM, {"solid": false})
	var ropes := slot(house, 2, "Rope")
	for x in [-post_x, post_x]:
		for z in [-post_z, post_z]:
			part(ropes, Vector3(1.0, 0.8, 1.0), Kit.at(x, post_h - 0.4, z), Config.MATERIALS.Rope.color, {"solid": false})
	# The sign: a hammer picture under the front beam
	part(ropes, Vector3(3.2, 1.5, 0.3), Kit.at(0, post_h - 1.4, -post_z - 0.2), CREAM, {"solid": false})
	part(ropes, Vector3(0.25, 1.2, 0.1), Kit.at(0.1, post_h - 1.5, -post_z - 0.4) * Kit.angles(0, 0, 0.6), WOOD_DARK, {"solid": false})
	part(ropes, Vector3(0.8, 0.4, 0.12), Kit.at(-0.25, post_h - 1.05, -post_z - 0.42) * Kit.angles(0, 0, 0.6), Color8(92, 100, 108), {"solid": false})
	return post_h + rise


## The parts of [from, to] left after cutting out the gaps ([a, b] pairs).
static func _spans(from: float, to: float, gaps: Array) -> Array:
	var spans := [[from, to]]
	for gap in gaps:
		var next := []
		for s in spans:
			if gap[1] <= s[0] or gap[0] >= s[1]:
				next.append(s)
				continue
			if gap[0] > s[0]:
				next.append([s[0], gap[0]])
			if gap[1] < s[1]:
				next.append([gap[1], s[1]])
		spans = next
	return spans


func _confetti() -> void:
	var particles := CPUParticles3D.new()
	particles.position = Vector3(0, _height + 2.0, 0)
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
