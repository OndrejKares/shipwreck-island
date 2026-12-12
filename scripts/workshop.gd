extends Node3D
## The workshop's workbench and its picture board.
##
## The workshop itself is built like a house (a BuildSite with the "Workshop"
## recipe). Once it stands, the workbench makes tools, one at a time, in the
## order of TOOL_ORDER in config.gd, and furniture for the houses that stand
## (HOUSE_FURNITURE). When it can make both, it takes turns: a tool, then a
## piece of furniture. The next thing waits on the bench as a glowing golden
## ghost, with floating pictures of what to bring. When everything is there, a
## treasure chest pops up, the thing jumps out with confetti and flies to you.
##
## The picture board next to it shows every tool: a dark shadow while it's
## locked (the little houses next to the row show how many houses unlock it),
## see-through when you can make it, and in color with a gold star once it's yours.

signal tool_given(tool_name: String)
signal furniture_made(furniture_name: String)

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const Item = preload("res://scripts/item.gd")
const Tools = preload("res://scripts/tool_models.gd")

const BENCH_TOP := 3.5 # height of the workbench top above the slab's center
const BOARD_ROWS := [["Wheelbarrow", "Hammer"], ["Magnet", "FishingRod"], ["Raft", "Parrot"]]

var built := false
var crafted: Array = [] # tool names
var delivered := {} # material -> how many went into the thing being made
var houses_done := 0
var parrot_caught := false
var busy := false # a chest is opening
var making := "" # the tool or furniture on the bench now ("" = nothing)
var last_kind := "" # "tool" or "furniture": what was made last (they take turns)
var furniture_wanted: Array = [] # furniture the houses still need (set by main.gd)
var can_choose := false # main.gd sets this once the save is loaded

var size := Vector3(14, 1, 12)
var _bench_tool: Node3D
var _bench_tool_name := ""
var _icons: Node3D
var _label: Label3D
var _board: Node3D
var _board_pictures := {} # tool name -> {model, star}
var _board_houses := [] # per row: Array of house icons


func setup(xform: Transform3D, slab_size: Vector3) -> void:
	name = "Workbench"
	transform = xform
	size = slab_size

	_label = Label3D.new()
	_label.position = Vector3(0, 15.0, -size.z / 2.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 64
	_label.pixel_size = 0.018
	_label.outline_size = 14
	_label.outline_modulate = Color(0.16, 0.2, 0.18)
	_label.visibility_range_end = 90.0
	add_child(_label)

	_icons = Node3D.new()
	_icons.name = "Needs"
	_icons.position = Vector3(0, 12.0, -size.z / 2.0)
	add_child(_icons)

	_build_board()


# What the workbench is making ----------------------------------------------------

func is_unlocked(tool_name: String) -> bool:
	return houses_done >= int(Config.TOOLS[tool_name].houses)


## The first tool you can make now ("" if none is unlocked).
func available_tool() -> String:
	if not built:
		return ""
	for tool_name in Config.TOOL_ORDER:
		if not crafted.has(tool_name):
			return tool_name if is_unlocked(tool_name) else ""
	return ""


## The tool or furniture being made now ("" if nothing can be made right now).
func current_item() -> String:
	return making if built else ""


## The tool being made now ("" if it's furniture or nothing).
func current_tool() -> String:
	var item := current_item()
	return item if Config.TOOLS.has(item) else ""


func is_furniture(item: String) -> bool:
	return Config.FURNITURE.has(item)


func display_name(item: String) -> String:
	if Config.TOOLS.has(item):
		return Config.TOOLS[item].display_name
	if Config.FURNITURE.has(item):
		return Config.FURNITURE[item].display_name
	return item


func _still_makeable(item: String) -> bool:
	if Config.TOOLS.has(item):
		return not crafted.has(item) and is_unlocked(item)
	return furniture_wanted.has(item)


## Picks what to make next when the bench is free: a tool and a piece of
## furniture take turns.
func _choose() -> void:
	if busy or not can_choose or not built:
		return
	if making != "" and _still_makeable(making):
		return
	if making != "":
		delivered = {} # (can't happen in a normal game)
	var tool_name := available_tool()
	var furniture_name: String = furniture_wanted[0] if not furniture_wanted.is_empty() else ""
	if tool_name != "" and furniture_name != "":
		making = furniture_name if last_kind == "tool" else tool_name
	else:
		making = tool_name if tool_name != "" else furniture_name


## The next tool not made yet, locked or not ("" when all are made).
func next_tool() -> String:
	for tool_name in Config.TOOL_ORDER:
		if not crafted.has(tool_name):
			return tool_name
	return ""


func needs() -> Dictionary:
	var item := current_item()
	if Config.TOOLS.has(item):
		return Config.TOOLS[item].needs
	if Config.FURNITURE.has(item):
		return Config.FURNITURE[item].needs
	return {}


func still_needs(material: String) -> int:
	if busy:
		return 0
	return maxi(int(needs().get(material, 0)) - int(delivered.get(material, 0)), 0)


func wanted_now() -> Array:
	var wanted := []
	for material in Config.MATERIALS:
		if still_needs(material) > 0:
			wanted.append(material)
	return wanted


func uses_material(material: String) -> bool:
	return needs().has(material)


func is_done() -> bool:
	if current_item() == "":
		return false
	for material in needs():
		if still_needs(material) > 0:
			return false
	return true


## Adds one thing you brought (count: 2 with the hammer). Returns true when
## the tool is finished (call finish() then).
func add_material(material: String, count := 1) -> bool:
	delivered[material] = int(delivered.get(material, 0)) + mini(count, still_needs(material))
	if _bench_tool:
		_bench_tool.scale = Vector3.ONE * _bench_scale() * 0.8
		var tween := create_tween()
		tween.tween_property(_bench_tool, "scale", Vector3.ONE * _bench_scale(), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var done := is_done()
	refresh()
	return done


## The tools made, counting one that is just popping out of its chest.
func crafted_for_save() -> Array:
	var list := crafted.duplicate()
	if busy and current_tool() != "" and not list.has(current_tool()):
		list.append(current_tool())
	return list


## Furniture that is just popping out of its chest ("" if none), so a save
## in the middle of it doesn't lose it.
func furniture_popping() -> String:
	return making if busy and is_furniture(making) else ""


func prompt_position() -> Vector3:
	return global_transform * Vector3(0, BENCH_TOP, 0)


## The house count, the tools made and the parrot changed: update the looks.
func refresh() -> void:
	_choose()
	_update_board()
	_update_bench()


# The workbench ---------------------------------------------------------------------

func _bench_scale() -> float:
	return 3.2 / Tools.model_size(_bench_tool_name)


func _update_bench() -> void:
	var tool_name := current_item() if not busy else ""
	if tool_name != _bench_tool_name:
		if _bench_tool:
			_bench_tool.queue_free()
			_bench_tool = null
		_bench_tool_name = tool_name
		if tool_name != "":
			_bench_tool = Tools.make(self, tool_name)
			_bench_tool.position = Vector3(0, BENCH_TOP, 0)
			_bench_tool.scale = Vector3.ONE * _bench_scale()
			Tools.set_look(_bench_tool, "magic")

	for child in _icons.get_children():
		child.queue_free()
	_label.visible = false
	if not built or busy:
		return
	if tool_name != "":
		_label.text = display_name(tool_name)
		_label.visible = true
		var wanted := wanted_now()
		var x := -4.2 * (wanted.size() - 1) / 2.0
		for material in wanted:
			_add_icon(x, func(holder: Node3D) -> void: Item.make_model(holder, material), still_needs(material))
			x += 4.2
	elif next_tool() != "" and available_tool() == "":
		# Locked: show how many houses unlock the next tool
		var houses := int(Config.TOOLS[next_tool()].houses)
		_add_icon(0, func(holder: Node3D) -> void:
			var icon := Tools.house_icon(holder, Vector3(0, -0.6, 0))
			icon.scale = Vector3(1.8, 1.8, 1.8), houses)


func _add_icon(x: float, make: Callable, count: int) -> void:
	var holder := Node3D.new()
	holder.position = Vector3(x - 0.8, 0, 0)
	holder.scale = Vector3(1.3, 1.3, 1.3)
	_icons.add_child(holder)
	var model := Node3D.new()
	model.name = "Spin"
	model.rotation = Vector3(deg_to_rad(25), 0, 0)
	holder.add_child(model)
	make.call(model)
	Tools.no_shadows(model)
	var label := Label3D.new()
	label.text = "x%d" % count
	label.position = Vector3(x + 1.4, 0, 0)
	label.font_size = 72
	label.pixel_size = 0.02
	label.outline_size = 16
	label.outline_modulate = Color(0.16, 0.2, 0.18)
	label.no_depth_test = true
	label.visibility_range_end = 90.0
	_icons.add_child(label)


func _process(delta: float) -> void:
	if _bench_tool:
		_bench_tool.rotate_y(delta * 0.8)
	var camera := get_viewport().get_camera_3d()
	if camera and _icons.get_child_count() > 0:
		var to_camera := camera.global_position - _icons.global_position
		_icons.global_rotation = Vector3(0, atan2(to_camera.x, to_camera.z), 0)
		for holder in _icons.get_children():
			var spin := holder.get_node_or_null("Spin") as Node3D
			if spin:
				spin.rotate_y(delta * 1.2)


## The tool is finished: a chest pops up on the bench, opens, and the tool
## jumps out with confetti, then flies to `fly_to` (the player, or the pier for
## the raft). tool_given is emitted when it gets there.
func finish(fly_to: Node3D, sounds) -> void:
	var tool_name := current_item()
	busy = true
	delivered = {}
	refresh()

	var chest := Tools.chest(self)
	chest.position = Vector3(0, BENCH_TOP, 0)
	chest.scale = Vector3(0.1, 0.1, 0.1)
	var lid: Node3D = chest.get_node("Lid")
	var tween := create_tween()
	tween.tween_property(chest, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.3)
	tween.tween_property(lid, "rotation:x", -1.9, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tween.finished

	var model := Tools.make(self, tool_name)
	model.position = Vector3(0, BENCH_TOP + 1.0, 0)
	var big := 4.5 / Tools.model_size(tool_name)
	model.scale = Vector3.ONE * big * 0.2
	_confetti(Vector3(0, BENCH_TOP + 3.0, 0))
	if sounds:
		sounds.play("jingle")
	tween = create_tween().set_parallel()
	tween.tween_property(model, "position:y", BENCH_TOP + 3.0, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(model, "scale", Vector3.ONE * big, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(model, "rotation:y", TAU * 1.5, 1.2)
	await tween.finished

	# Off it flies to its new owner
	var start := model.global_position
	var flight := create_tween().set_parallel()
	flight.tween_method(func(t: float) -> void:
		if is_instance_valid(fly_to):
			var target := fly_to.global_position + Vector3(0, 3, 0)
			model.global_position = start.lerp(target, t) + Vector3(0, sin(t * PI) * 6.0, 0), 0.0, 1.0, 0.9)
	flight.tween_property(model, "scale", Vector3.ONE * big * 0.3, 0.9)
	flight.tween_property(chest, "scale", Vector3(0.05, 0.05, 0.05), 0.4).set_delay(0.3)
	await flight.finished
	model.queue_free()
	chest.queue_free()

	busy = false
	making = ""
	if is_furniture(tool_name):
		last_kind = "furniture"
		furniture_made.emit(tool_name) # main.gd puts it in your hands, then updates furniture_wanted
		refresh()
		return
	last_kind = "tool"
	crafted.append(tool_name)
	refresh()
	tool_given.emit(tool_name)


func _confetti(at: Vector3) -> void:
	var particles := CPUParticles3D.new()
	particles.position = at
	particles.amount = 70
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.lifetime = 2.0
	particles.direction = Vector3.UP
	particles.spread = 60.0
	particles.initial_velocity_min = 10.0
	particles.initial_velocity_max = 18.0
	particles.gravity = Vector3(0, -25, 0)
	var quad := BoxMesh.new()
	quad.size = Vector3(0.45, 0.45, 0.08)
	particles.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	particles.material_override = mat
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	colors.colors = PackedColorArray([Color8(212, 95, 74), Color8(255, 231, 168), Color8(126, 191, 106), Color8(60, 90, 140), Color8(240, 196, 80)])
	particles.color_initial_ramp = colors
	particles.angular_velocity_min = -360
	particles.angular_velocity_max = 360
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(3.0).timeout.connect(particles.queue_free)


# The picture board -------------------------------------------------------------------

func _build_board() -> void:
	_board = Node3D.new()
	_board.name = "PictureBoard"
	# Beside the workshop, at the front, turned a little toward the path
	_board.transform = Kit.at(size.x / 2.0 + 5.5, -size.y / 2.0, -size.z / 2.0 + 1.0) * Kit.angles(0, deg_to_rad(-20), 0)
	add_child(_board)
	var wood := Color8(138, 92, 58)
	var width := 10.0
	var height := 10.5
	var bottom := 1.5
	for x in [-width / 2.0 + 0.4, width / 2.0 - 0.4]:
		Kit.part(_board, Vector3(0.7, bottom + height + 0.6, 0.7), Kit.at(x, (bottom + height + 0.6) / 2.0, 0.4), wood)
	Kit.part(_board, Vector3(width, height, 0.4), Kit.at(0, bottom + height / 2.0, 0), Color8(214, 186, 140))
	Kit.part(_board, Vector3(width + 0.6, 0.5, 0.7), Kit.at(0, bottom + height + 0.2, 0), Color8(212, 95, 74))

	for row in BOARD_ROWS.size():
		var y := bottom + height - 1.8 - row * 3.4
		Kit.part(_board, Vector3(width - 0.6, 0.15, 0.2), Kit.at(0, y - 1.4, -0.25), wood, {"solid": false})
		# Little houses: how many houses unlock this row
		var houses := []
		for k in row + 1:
			var icon := Tools.house_icon(_board, Vector3(-width / 2.0 + 0.9 + k * 0.0, y - 1.1 + k * 1.05, -0.35))
			icon.scale = Vector3(0.9, 0.9, 0.9)
			houses.append(icon)
		_board_houses.append(houses)
		for col in BOARD_ROWS[row].size():
			var tool_name: String = BOARD_ROWS[row][col]
			var holder := Node3D.new()
			holder.position = Vector3(-1.2 + col * 3.9, y - 1.2, -0.4)
			_board.add_child(holder)
			var model := Tools.make(holder, tool_name)
			model.scale = Vector3.ONE * (2.4 / Tools.model_size(tool_name))
			var turn: float = {"Parrot": 20, "Raft": 70, "FishingRod": 80, "Magnet": 0}.get(tool_name, 35)
			model.rotation = Vector3(deg_to_rad(15), deg_to_rad(turn), 0)
			Tools.no_shadows(model)
			var star := Tools.star(holder, Vector3(1.4, 2.1, -0.1), 0.55)
			_board_pictures[tool_name] = {"model": model, "star": star}
	_update_board()


func _update_board() -> void:
	for row in BOARD_ROWS.size():
		var unlocked := houses_done >= row + 1
		for icon in _board_houses[row]:
			Tools.set_look(icon, "normal" if unlocked else "shadow")
	for tool_name in _board_pictures:
		var picture: Dictionary = _board_pictures[tool_name]
		var have := parrot_caught if tool_name == "Parrot" else crafted.has(tool_name)
		var can_make := false if tool_name == "Parrot" else is_unlocked(tool_name)
		if tool_name == "Parrot":
			can_make = crafted.has("Raft") # you can go and catch it
		Tools.set_look(picture.model, "normal" if have else ("ghost" if can_make else "shadow"))
		(picture.star as Node3D).visible = have
