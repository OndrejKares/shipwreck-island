extends Node3D
## The main game script. It builds the island, loads the save, and runs the
## game: taking the wreck apart, carrying things, building houses, and the crew.
## (In the Roblox version this was spread over the server "services".)

const Config = preload("res://scripts/config.gd")
const IslandBuilder = preload("res://scripts/island_builder.gd")
const Player = preload("res://scripts/player.gd")
const Item = preload("res://scripts/item.gd")
const BuildSite = preload("res://scripts/build_site.gd")
const Sailor = preload("res://scripts/sailor.gd")
const Hud = preload("res://scripts/hud.gd")
const SaveGame = preload("res://scripts/save_game.gd")

var island: IslandBuilder
var player: Player
var hud: Hud
var items_root: Node3D
var pieces := {} # wreck pieces still standing: id -> {id, name, material, amount, node, main}
var removed_ids := {} # wreck pieces taken apart: id -> true
var sites := {} # id -> BuildSite
var crew: Array[Sailor] = []
var saved_homes := {} # site id -> sailor name, from the save file

var _hold_time := 0.0
var _hold_key := ""
var _need_release := false
var _autosave_timer := 0.0
var _starting_over := false


func _ready() -> void:
	_setup_input()
	get_tree().set_auto_accept_quit(false) # save before the window closes
	var data := SaveGame.load_data()

	island = IslandBuilder.new()
	island.build(self)

	items_root = Node3D.new()
	items_root.name = "Items"
	add_child(items_root)

	hud = Hud.new()
	add_child(hud)
	hud.drop_pressed.connect(_drop)
	hud.quit_pressed.connect(_save_and_quit)
	hud.new_island_confirmed.connect(_start_over)

	# Wreck pieces (the ones taken apart in an earlier game are removed)
	for id in data.get("removed_pieces", []):
		removed_ids[str(id)] = true
	for entry in island.wreck_pieces:
		if removed_ids.has(entry.id):
			entry.node.queue_free()
		else:
			pieces[entry.id] = entry

	# The crew wait by the campfire
	saved_homes = data.get("crew", {})
	for i in Config.CREW_NAMES.size():
		var sailor := Sailor.new()
		add_child(sailor)
		sailor.setup(Config.CREW_NAMES[i], island, island.crew_start + Vector3((i + 1) * 4, 0, 0), island.camp_center)
		crew.append(sailor)

	# Build sites
	# Saves from before the houses were built in steps (version 1) only had one
	# kind of house; what was brought to an unfinished site is put back next to it.
	var old_save := not data.is_empty() and int(data.get("version", 1)) < 2
	var refunds := []
	var saved_sites: Dictionary = data.get("sites", {})
	for i in island.site_transforms.size():
		var id := "Site%d" % (i + 1)
		var saved: Dictionary = saved_sites.get(id, {})
		var delivered: Dictionary = saved.get("delivered", {})
		if old_save and not saved.get("built", false):
			for material in delivered:
				for n in int(delivered[material]):
					refunds.append([material, island.site_transforms[i]])
			delivered = {}
		var site := BuildSite.new()
		add_child(site)
		var house: String = Config.SITE_HOUSES[i % Config.SITE_HOUSES.size()]
		site.setup(id, island.site_transforms[i], IslandBuilder.BUILD_SITE_SIZE, house, delivered)
		sites[id] = site
		if saved.get("built", false) or site.is_complete():
			_complete_site(site, true)

	# Items lying around (a little higher than saved, so they never start inside the ground)
	for entry in data.get("items", []):
		_spawn_item(entry.material, Vector3(entry.x, entry.y + 1.0, entry.z))
	for refund in refunds:
		var xform: Transform3D = refund[1]
		var spot := xform * Vector3(randf_range(-5, 5), 2.0 + randf() * 2.0, -IslandBuilder.BUILD_SITE_SIZE.z / 2.0 - 3.0)
		_spawn_item(refund[0], spot)

	player = Player.new()
	player.name = "Player"
	player.spawn_transform = island.spawn_transform
	add_child(player)

	hud.set_carrying("")
	_update_houses()
	if data.is_empty():
		hud.notify("Take the shipwreck apart and build houses for the crew!", 7.0)
	elif old_save:
		hud.notify("New: every house is different now, and the wreck has rope and glass!", 7.0)
	else:
		hud.notify("Welcome back to Shipwreck Island!")


# Controls -----------------------------------------------------------------------

func _setup_input() -> void:
	_add_action("move_left", [KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]])
	_add_action("move_right", [KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]])
	_add_action("move_forward", [KEY_W, KEY_UP], [], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add_action("move_back", [KEY_S, KEY_DOWN], [], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add_action("look_left", [], [], [[JOY_AXIS_RIGHT_X, -1.0]])
	_add_action("look_right", [], [], [[JOY_AXIS_RIGHT_X, 1.0]])
	_add_action("look_up", [], [], [[JOY_AXIS_RIGHT_Y, -1.0]])
	_add_action("look_down", [], [], [[JOY_AXIS_RIGHT_Y, 1.0]])
	_add_action("jump", [KEY_SPACE], [JOY_BUTTON_A], [])
	_add_action("interact", [KEY_E, KEY_ENTER], [JOY_BUTTON_X], [])
	_add_action("drop", [KEY_G], [JOY_BUTTON_B], [])
	_add_action("menu", [KEY_ESCAPE], [JOY_BUTTON_START], [])
	_add_action("toggle_help", [KEY_F1], [], [])
	_add_action("fullscreen", [KEY_F11], [], [])


func _add_action(action: String, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action, 0.3)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key # same key spot on every keyboard layout
		InputMap.action_add_event(action, event)
	for button in buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		InputMap.action_add_event(action, event)
	for axis in axes:
		var event := InputEventJoypadMotion.new()
		event.axis = axis[0]
		event.axis_value = axis[1]
		InputMap.action_add_event(action, event)


# Every frame: what can the player do right here? -------------------------------

func _process(delta: float) -> void:
	_autosave_timer += delta
	if _autosave_timer >= Config.AUTOSAVE_SECONDS:
		_autosave_timer = 0.0
		_save()

	if Input.is_action_just_pressed("drop"):
		_drop()

	var pressed := Input.is_action_pressed("interact")
	if not pressed:
		_need_release = false

	var target := _find_target()
	if target.is_empty():
		hud.hide_prompt()
		_hold_time = 0.0
		return
	if target.key != _hold_key:
		_hold_key = target.key
		_hold_time = 0.0

	match target.kind:
		"piece":
			var entry: Dictionary = target.entry
			var duration: float = Config.BASE_HOLD_TIME + Config.HOLD_TIME_PER_ITEM * entry.amount
			if pressed and not _need_release:
				_hold_time += delta
				if _hold_time >= duration:
					_hold_time = 0.0
					_need_release = true
					_dismantle(entry)
					hud.hide_prompt()
					return
			else:
				_hold_time = 0.0
			hud.show_prompt("E   Take apart:  %d %s" % [entry.amount, entry.material], _hold_time / duration)
		"item":
			var item: Item = target.item
			hud.show_prompt("E   Pick up %s" % item.material_name, -1.0)
			if Input.is_action_just_pressed("interact"):
				_pick_up(item)
		"site":
			var site: BuildSite = target.site
			var carrying := player.carried_material()
			if carrying != "" and site.still_needs(carrying) > 0:
				hud.show_prompt("E   Add %s to the %s" % [carrying, site.recipe.display_name.to_lower()], -1.0)
			else:
				hud.show_prompt("%s needs:  %s" % [site.recipe.display_name, _needs_text(site)], -1.0)
			if Input.is_action_just_pressed("interact"):
				_deliver(site)


## The closest thing the player can use. When carrying something, a build site wins.
func _find_target() -> Dictionary:
	var center := player.global_position + Vector3(0, 2.7, 0)
	var best := {}
	var best_distance := INF

	if player.carried_material() != "":
		for site in sites.values():
			var d := center.distance_to(site.prompt_position())
			if not site.built and d <= Config.BUILD_DISTANCE and d < best_distance:
				best = {"kind": "site", "site": site, "key": site.site_id}
				best_distance = d
		if not best.is_empty():
			return best

	for child in items_root.get_children():
		var item := child as Item
		if item == null or item.is_queued_for_deletion():
			continue
		var d := center.distance_to(item.global_position)
		if d <= Config.PICKUP_DISTANCE and d < best_distance:
			best = {"kind": "item", "item": item, "key": "item%d" % item.get_instance_id()}
			best_distance = d

	for entry in pieces.values():
		var main: Node3D = entry.main
		var d := center.distance_to(main.global_position)
		if d <= Config.DISMANTLE_DISTANCE and d < best_distance:
			best = {"kind": "piece", "entry": entry, "key": entry.id}
			best_distance = d

	for site in sites.values():
		var d := center.distance_to(site.prompt_position())
		if not site.built and d <= Config.BUILD_DISTANCE and d < best_distance:
			best = {"kind": "site", "site": site, "key": site.site_id}
			best_distance = d
	return best


# Taking the wreck apart -----------------------------------------------------------

func _dismantle(entry: Dictionary) -> void:
	pieces.erase(entry.id)
	removed_ids[entry.id] = true
	var node: Node3D = entry.node
	var position_: Vector3 = (entry.main as Node3D).global_position
	var material: String = entry.material
	var amount: int = entry.amount

	# Shrink away, then drop the items where it was
	var drop_items := func() -> void:
		for i in amount:
			var jitter := Vector3(randf_range(-1.5, 1.5), 1.0 + randf(), randf_range(-1.5, 1.5))
			_spawn_item(material, position_ + jitter)
	var tween := create_tween()
	tween.tween_property(node, "scale", Vector3(0.05, 0.05, 0.05), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(node.queue_free)
	tween.tween_callback(drop_items)


func _spawn_item(material: String, position_: Vector3) -> void:
	if not Config.MATERIALS.has(material):
		push_warning("Unknown material: %s" % material)
		return
	var item := Item.new()
	item.setup(material, position_)
	items_root.add_child(item)


# Carrying ------------------------------------------------------------------------------

func _pick_up(item: Item) -> void:
	if player.carried != null:
		hud.notify("Your hands are full. Bring it to a build site, or press G to drop it.")
		return
	player.pick_up(item)
	hud.set_carrying(item.material_name)


func _drop() -> void:
	if player.carried == null:
		return
	player.drop(items_root)
	hud.set_carrying("")


# Building ------------------------------------------------------------------------------

func _deliver(site: BuildSite) -> void:
	if site.built:
		return
	var material := player.carried_material()
	if material == "":
		hud.notify("Bring materials from the wreck to build this.")
		return
	if not site.needs_material(material):
		hud.notify("The %s doesn't use %s. It needs %s." % [site.recipe.display_name.to_lower(), material, _needs_text(site)])
		return
	if site.still_needs(material) <= 0:
		hud.notify("Not yet! First the %s needs %s." % [site.recipe.display_name.to_lower(), _needs_text(site)])
		return

	var stage_before := site.current_stage()
	player.take_carried()
	hud.set_carrying("")
	site.add_material(material)
	if site.is_complete():
		_complete_site(site, false)
		_save()
	elif site.current_stage() != stage_before:
		hud.notify("Well done! Next: %s" % site.current_stage_name().to_lower(), 4.0)


## "3 Wood, 2 Glass": what a site's current step still wants.
func _needs_text(site: BuildSite) -> String:
	var parts := PackedStringArray()
	for material in site.wanted_now():
		parts.append("%d %s" % [site.still_needs(material), material])
	return ", ".join(parts)


func _complete_site(site: BuildSite, from_save: bool) -> void:
	site.complete(from_save)
	_update_houses()

	# Prefer the sailor who lived here in the save, otherwise the first one without a home
	var saved_name: String = saved_homes.get(site.site_id, "")
	var member: Sailor = null
	for sailor in crew:
		if sailor.home_site_id == "" and (saved_name == "" or sailor.sailor_name == saved_name):
			member = sailor
			break
	if member == null:
		for sailor in crew:
			if sailor.home_site_id == "":
				member = sailor
				break
	if member == null:
		return # more houses than crew

	member.home_site_id = site.site_id
	var stand := site.stand_position()
	var away := stand + (stand - site.global_position) * Vector3(1, 0, 1)
	if from_save:
		member.place_at(stand, away)
	else:
		# If the player is standing where the house just appeared, step them out front
		var local := site.global_transform.affine_inverse() * player.global_position
		if absf(local.x) < site.size.x / 2.0 + 1.5 and absf(local.z) < site.size.z / 2.0 + 1.5:
			player.global_position = stand + (away - stand).normalized() * 5.0 + Vector3(0, 1, 0)
		member.walk_to(stand, away)
		hud.notify("Hooray! %s is moving into the new house!" % member.sailor_name, 5.0)


func _update_houses() -> void:
	var built := 0
	for site in sites.values():
		if site.built:
			built += 1
	hud.set_houses(built, sites.size())


# Saving -------------------------------------------------------------------------------

func _save() -> void:
	if _starting_over or player == null:
		return
	var items := []
	var add_item := func(material: String, p: Vector3) -> void:
		items.append({"material": material, "x": snappedf(p.x, 0.1), "y": snappedf(p.y, 0.1), "z": snappedf(p.z, 0.1)})
	for child in items_root.get_children():
		var item := child as Item
		if item and not item.is_queued_for_deletion():
			add_item.call(item.material_name, item.global_position)
	if player.carried != null:
		# Whatever you're holding is put down where you stand
		add_item.call(player.carried_material(), player.global_position + Vector3(0, 2, 0))

	var site_data := {}
	for site in sites.values():
		site_data[site.site_id] = {"delivered": site.delivered, "built": site.built}
	var homes := {}
	for sailor in crew:
		if sailor.home_site_id != "":
			homes[sailor.home_site_id] = sailor.sailor_name

	SaveGame.save_data({
		"removed_pieces": removed_ids.keys(),
		"sites": site_data,
		"crew": homes,
		"items": items,
	})


func _save_and_quit() -> void:
	_save()
	get_tree().quit()


func _start_over() -> void:
	_starting_over = true
	SaveGame.delete_save()
	get_tree().paused = false
	get_tree().reload_current_scene()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_and_quit()
