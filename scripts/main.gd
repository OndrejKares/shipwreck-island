extends Node3D
## The main game script. It builds the island, loads the save, and runs the
## game: taking the wreck apart, carrying things, building houses, the crew
## and their day, the workshop's tools (wheelbarrow, hammer, magnet, fishing
## rod, raft) and furniture for the houses, and the parrot.
## (In the Roblox version this was spread over the server "services".)

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const IslandBuilder = preload("res://scripts/island_builder.gd")
const Player = preload("res://scripts/player.gd")
const Item = preload("res://scripts/item.gd")
const BuildSite = preload("res://scripts/build_site.gd")
const Sailor = preload("res://scripts/sailor.gd")
const Hud = preload("res://scripts/hud.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Workshop = preload("res://scripts/workshop.gd")
const SeaLoot = preload("res://scripts/sea_loot.gd")
const Parrot = preload("res://scripts/parrot.gd")
const Raft = preload("res://scripts/raft.gd")
const Sounds = preload("res://scripts/sounds.gd")
const Tools = preload("res://scripts/tool_models.gd")

var island: IslandBuilder
var player: Player
var hud: Hud
var items_root: Node3D
var pieces := {} # wreck pieces still standing: id -> {id, name, material, amount, node, main}
var removed_ids := {} # wreck pieces taken apart: id -> true
var sites := {} # id -> BuildSite (the houses and the workshop)
var workbench: Workshop
var sea_loot: SeaLoot
var parrot: Parrot
var raft: Raft
var sounds: Sounds
var crew: Array[Sailor] = []
var saved_homes := {} # site id -> sailor name, from the save file
var places := {} # where the crew go during the day (see sailor.gd)
var day_time := Config.NEW_DAY_TIME # 0..1: morning, day, evening, night

var _hold_time := 0.0
var _hold_key := ""
var _need_release := false
var _autosave_timer := 0.0
var _starting_over := false
var _magnet_busy := false
var _fishing := false


func _ready() -> void:
	_setup_input()
	get_tree().set_auto_accept_quit(false) # save before the window closes
	var data := SaveGame.load_data()

	sounds = Sounds.new()
	sounds.name = "Sounds"
	sounds.add_to_group("sounds")
	add_child(sounds)

	island = IslandBuilder.new()
	island.build(self)
	if data.has("time"):
		day_time = fposmod(float(data.time), 1.0)
	_make_places()
	_update_daylight()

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
		sailor.setup(Config.CREW_NAMES[i], island, island.crew_start + Vector3((i + 1) * 4, 0, 0), island.camp_center, i)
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
			for furniture_name in saved.get("furniture", []):
				site.add_furniture(str(furniture_name), true)

	# The workshop: built like a house, then its workbench makes the tools
	var tools_data: Dictionary = data.get("tools", {})
	workbench = Workshop.new()
	add_child(workbench)
	workbench.setup(island.workshop_transform, IslandBuilder.BUILD_SITE_SIZE)
	for tool_name in tools_data.get("crafted", []):
		if Config.TOOLS.has(tool_name) and not workbench.crafted.has(tool_name):
			workbench.crafted.append(tool_name)
	var bench_delivered: Dictionary = tools_data.get("delivered", {})
	for material in bench_delivered:
		if Config.MATERIALS.has(material):
			workbench.delivered[material] = int(bench_delivered[material])
	workbench.parrot_caught = bool(data.get("parrot", false))
	workbench.houses_done = _houses_built()
	var saved_making := str(tools_data.get("making", ""))
	if Config.TOOLS.has(saved_making) or Config.FURNITURE.has(saved_making):
		workbench.making = saved_making
	workbench.last_kind = str(tools_data.get("last_kind", ""))
	workbench.tool_given.connect(_on_tool_given)
	workbench.furniture_made.connect(_on_furniture_made)
	var saved_workshop: Dictionary = saved_sites.get("Workshop", {})
	var workshop_site := BuildSite.new()
	add_child(workshop_site)
	workshop_site.setup("Workshop", island.workshop_transform, IslandBuilder.BUILD_SITE_SIZE, "Workshop", saved_workshop.get("delivered", {}))
	sites["Workshop"] = workshop_site
	if saved_workshop.get("built", false) or workshop_site.is_complete():
		_complete_site(workshop_site, true)
	workbench.refresh()

	# Items lying around (a little higher than saved, so they never start inside the ground)
	for entry in data.get("items", []):
		var loaded := _spawn_item(entry.material, Vector3(entry.x, entry.y + 1.0, entry.z))
		if loaded:
			loaded.keep_away_from_magnet = bool(entry.get("keep", false))
	for refund in refunds:
		var xform: Transform3D = refund[1]
		var spot := xform * Vector3(randf_range(-5, 5), 2.0 + randf() * 2.0, -IslandBuilder.BUILD_SITE_SIZE.z / 2.0 - 3.0)
		_spawn_item(refund[0], spot)

	player = Player.new()
	player.name = "Player"
	player.spawn_transform = island.spawn_transform
	add_child(player)
	player.set_tools(workbench.crafted)

	# Things floating in the sea, the raft (once it's made) and the parrot
	sea_loot = SeaLoot.new()
	add_child(sea_loot)
	sea_loot.washed_ashore.connect(_on_washed_ashore)
	if workbench.crafted.has("Raft"):
		_make_raft(false)
	parrot = Parrot.new()
	add_child(parrot)
	parrot.setup(island.parrot_perches, player, workbench.parrot_caught)
	parrot.gift.connect(_on_parrot_gift)

	hud.set_carrying([])
	# Now that everything is loaded, the workbench can choose what to make
	workbench.can_choose = true
	_update_furniture()
	_update_houses()
	if data.is_empty():
		hud.notify("Take the shipwreck apart and build houses for the crew!", 7.0)
	elif old_save:
		hud.notify("New: every house is different now, and the wreck has rope and glass!", 7.0)
	elif int(data.get("version", 1)) < 3:
		hud.notify("New: build the workshop by the camp, and make tools!", 7.0)
	elif int(data.get("version", 1)) < 4:
		hud.notify("New: walk into the houses, and make furniture for them at the workshop!", 7.0)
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

	day_time = fposmod(day_time + delta / Config.DAY_SECONDS, 1.0)
	_update_daylight()
	_update_indoors()

	if Input.is_action_just_pressed("drop"):
		_drop()
	_run_magnet()

	var pressed := Input.is_action_pressed("interact")
	if not pressed:
		_need_release = false

	var target := _find_target() if not player.riding and not player.climbing else {}
	if target.is_empty():
		hud.hide_prompt()
		_hold_time = 0.0
		return
	if target.key != _hold_key:
		_hold_key = target.key
		_hold_time = 0.0
	var use := Input.is_action_just_pressed("interact")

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
			if use:
				_pick_up(item)
		"site":
			var site: BuildSite = target.site
			var wanted := _first_wanted(site)
			if wanted != "":
				hud.show_prompt("E   Add %s to the %s" % [wanted, site.recipe.display_name.to_lower()], -1.0)
			else:
				hud.show_prompt("%s needs:  %s" % [site.recipe.display_name, _needs_text(site)], -1.0)
			if use:
				_deliver(site)
		"home":
			var site: BuildSite = target.site
			var furniture_name := _first_furniture_for(site)
			hud.show_prompt("E   Put the %s in %s's house" % [workbench.display_name(furniture_name).to_lower(), _owner_name(site)], -1.0)
			if use:
				_deliver_furniture(site)
		"ladder":
			hud.show_prompt("E   Climb up" if target.up else "E   Climb down", -1.0)
			if use:
				hud.hide_prompt()
				_climb(target.site, target.up)
		"bench":
			var wanted := _first_wanted(workbench)
			var making := workbench.current_item()
			if wanted != "":
				hud.show_prompt("E   Add %s to the %s" % [wanted, workbench.display_name(making).to_lower()], -1.0)
			elif workbench.busy:
				hud.hide_prompt()
			elif making != "":
				hud.show_prompt("%s needs:  %s" % [workbench.display_name(making), _needs_text(workbench)], -1.0)
			elif workbench.next_tool() != "":
				var houses := int(Config.TOOLS[workbench.next_tool()].houses)
				hud.show_prompt("Build %d %s for the next tool" % [houses, "house" if houses == 1 else "houses"], -1.0)
			else:
				hud.show_prompt("You made all the tools!", -1.0)
			if use and wanted != "":
				_deliver(workbench)
		"float":
			hud.show_prompt("E   Fish it out", -1.0)
			if use:
				_fish(target.float)
		"raft":
			hud.show_prompt("E   Sail home" if raft.at_island else "E   Sail to the little island", -1.0)
			if use:
				hud.hide_prompt()
				raft.sail(player)
		"parrot":
			hud.show_prompt("E   Catch the parrot", -1.0)
			if use:
				_catch_parrot()


## The closest thing the player can use. A build site or the workbench that
## wants something you carry wins.
func _find_target() -> Dictionary:
	var center := player.global_position + Vector3(0, 2.7, 0)
	var candidates := [] # [distance, target]

	if not player.carried.is_empty():
		for site in sites.values():
			var d := center.distance_to(site.prompt_position())
			if not site.built and d <= Config.BUILD_DISTANCE and _first_wanted(site) != "":
				candidates.append([d, {"kind": "site", "site": site, "key": site.site_id}])
			elif site.built and d <= Config.BUILD_DISTANCE and _first_furniture_for(site) != "":
				candidates.append([d, {"kind": "home", "site": site, "key": "home" + site.site_id}])
		var bench_d := center.distance_to(workbench.prompt_position())
		if workbench.built and bench_d <= Config.BUILD_DISTANCE and _first_wanted(workbench) != "":
			candidates.append([bench_d, {"kind": "bench", "key": "bench"}])
		if not candidates.is_empty():
			return _closest(candidates)

	if raft and not raft.sailing:
		var d := minf(center.distance_to(raft.boarding_spot()), center.distance_to(raft.global_position))
		if d <= 9.0:
			return {"kind": "raft", "key": "raft"}
	if parrot and parrot.catchable():
		var d := center.distance_to(parrot.global_position)
		if d <= 9.0:
			return {"kind": "parrot", "key": "parrot"}
	# The tower's ladder: at its foot, or just inside the little room at the top
	for site in sites.values():
		var ladder: Array = site.ladder() if site.built else []
		if ladder.is_empty():
			continue
		if player.global_position.distance_to(ladder[0]) <= 4.0:
			return {"kind": "ladder", "site": site, "up": true, "key": "ladder_up"}
		if player.global_position.distance_to(ladder[1]) <= 3.0:
			return {"kind": "ladder", "site": site, "up": false, "key": "ladder_down"}

	for child in items_root.get_children():
		var item := child as Item
		if item == null or item.is_queued_for_deletion() or item.freeze:
			continue
		var d := center.distance_to(item.global_position)
		if d <= Config.PICKUP_DISTANCE:
			candidates.append([d, {"kind": "item", "item": item, "key": "item%d" % item.get_instance_id()}])

	for entry in pieces.values():
		var main: Node3D = entry.main
		var d := center.distance_to(main.global_position)
		if d <= Config.DISMANTLE_DISTANCE:
			candidates.append([d, {"kind": "piece", "entry": entry, "key": entry.id}])

	for site in sites.values():
		var d := center.distance_to(site.prompt_position())
		if not site.built and d <= Config.BUILD_DISTANCE:
			candidates.append([d, {"kind": "site", "site": site, "key": site.site_id}])
	if workbench.built:
		var d := center.distance_to(workbench.prompt_position())
		if d <= Config.BUILD_DISTANCE:
			candidates.append([d, {"kind": "bench", "key": "bench"}])

	if not candidates.is_empty():
		return _closest(candidates)
	if _has_tool("FishingRod") and not _fishing:
		var f := sea_loot.nearest(player.global_position, Config.FISHING_RANGE)
		if not f.is_empty():
			return {"kind": "float", "float": f, "key": "float"}
	return {}


## The target with the smallest distance from a list of [distance, target].
static func _closest(candidates: Array) -> Dictionary:
	var best: Array = candidates[0]
	for c in candidates:
		if c[0] < best[0]:
			best = c
	return best[1]


## The first thing you carry (from the top) that goes into this house.
func _first_furniture_for(site: BuildSite) -> String:
	if not site.is_house() or not site.built:
		return ""
	var carried := player.carried_materials()
	for i in range(carried.size() - 1, -1, -1):
		if site.wants_furniture(carried[i]):
			return carried[i]
	return ""


func _has_tool(tool_name: String) -> bool:
	return workbench.crafted.has(tool_name)


## The first thing you carry (from the top) that a site or the workbench wants now.
func _first_wanted(target) -> String:
	var carried := player.carried_materials()
	for i in range(carried.size() - 1, -1, -1):
		if target.still_needs(carried[i]) > 0:
			return carried[i]
	return ""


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
	sounds.play("pop", 0.7)


func _spawn_item(material: String, position_: Vector3) -> Item:
	if not Config.MATERIALS.has(material) and not Config.FURNITURE.has(material):
		push_warning("Unknown material: %s" % material)
		return null
	var item := Item.new()
	item.setup(material, position_)
	items_root.add_child(item)
	return item


## Things that drifted to the beach break open there.
func _on_washed_ashore(contents: Array, where: Vector3) -> void:
	var ground := island.surface_height(where.x, where.z)
	for i in contents.size():
		_spawn_item(contents[i], Vector3(where.x + i * 2.0 - 1.0, ground + 2.0 + i, where.z))


# Carrying ------------------------------------------------------------------------------

func _pick_up(item: Item) -> void:
	if not player.can_carry_more():
		if _has_tool("Wheelbarrow"):
			hud.notify("Your wheelbarrow is full. Bring it to a build site, or press G to drop one.")
		else:
			hud.notify("Your hands are full. Bring it to a build site, or press G to drop it.")
		return
	player.pick_up(item)
	sounds.play("pop")
	hud.set_carrying(player.carried_materials())


func _drop() -> void:
	if player.carried.is_empty():
		return
	player.drop(items_root)
	hud.set_carrying(player.carried_materials())


## The magnet: loose things nearby fly into your hands (or the wheelbarrow),
## one after another, while there's room. Things you put down yourself stay put.
func _run_magnet() -> void:
	if _magnet_busy or not _has_tool("Magnet") or player.riding or player.climbing or not player.can_carry_more():
		return
	var best: Item = null
	var best_d := Config.MAGNET_RANGE
	for child in items_root.get_children():
		var item := child as Item
		if item == null or item.is_queued_for_deletion() or item.freeze or item.keep_away_from_magnet:
			continue
		var d := player.global_position.distance_to(item.global_position)
		if d < best_d:
			best = item
			best_d = d
	if best == null:
		return
	_magnet_busy = true
	best.freeze = true
	best.collision_layer = 0
	best.collision_mask = 0
	sounds.play("zip")
	var start := best.global_position
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		if is_instance_valid(best):
			best.global_position = start.lerp(player.carry_target(), t * t), 0.0, 1.0, 0.45)
	await tween.finished
	_magnet_busy = false
	if not is_instance_valid(best):
		return
	if player.can_carry_more() and not player.riding and not player.climbing:
		player.pick_up(best)
		hud.set_carrying(player.carried_materials())
	else:
		best.collision_layer = Item.ITEM_LAYER
		best.collision_mask = Kit.WORLD_LAYER | Item.ITEM_LAYER | Kit.WALL_LAYER
		best.freeze = false


## The fishing rod: a line flies out to a floating barrel or crate, and it's
## reeled in to the beach where it breaks open.
func _fish(f: Dictionary) -> void:
	_fishing = true
	player.swing_hammer()
	sounds.play("splash")
	var line := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 1)
	line.mesh = mesh
	line.material_override = Kit.material(Color8(241, 230, 204))
	add_child(line)
	var node: Node3D = f.node
	var update_line := func() -> void:
		if not is_instance_valid(node) or not is_instance_valid(line):
			return
		var a := player.global_position + Vector3(0, 5.5, 0)
		var b := node.global_position
		line.global_transform = Transform3D(Basis.looking_at(b - a, Vector3.UP).scaled(Vector3(1, 1, a.distance_to(b))), (a + b) / 2.0)
	var follow := func() -> void: update_line.call()
	get_tree().process_frame.connect(follow)
	var forward := -player.model.global_transform.basis.z
	var land := player.global_position + forward * 4.0
	sea_loot.reel_in(f, land, func(contents: Array) -> void:
		get_tree().process_frame.disconnect(follow)
		line.queue_free()
		sounds.play("pop")
		for i in contents.size():
			_spawn_item(contents[i], land + Vector3(i * 2.0 - 1.0, 2.0 + i, 0))
		_fishing = false)


# Building ------------------------------------------------------------------------------

## Hands over everything you carry that the site (or the workbench) wants now.
## With the hammer every thing counts twice.
func _deliver(target) -> void:
	if target is BuildSite and target.built:
		return
	if player.carried.is_empty():
		hud.notify("Bring materials from the wreck to build this.")
		return
	if _first_wanted(target) == "":
		var material := player.carried_material()
		var label: String = target.recipe.display_name.to_lower() if target is BuildSite else "workbench"
		if target is BuildSite and not target.needs_material(material):
			hud.notify("The %s doesn't use %s. It needs %s." % [label, material, _needs_text(target)])
		else:
			hud.notify("Not yet! First the %s needs %s." % [label, _needs_text(target)])
		return

	var count := Config.HAMMER_COUNTS if _has_tool("Hammer") else 1
	var stage_before: int = target.current_stage() if target is BuildSite else 0
	var finished_tool := false
	var given := 0
	while true:
		var material := _first_wanted(target)
		if material == "":
			break
		player.take_carried(material)
		given += 1
		if target is BuildSite:
			target.add_material(material, count)
			if target.is_complete():
				break
		else:
			if target.add_material(material, count):
				finished_tool = true
				break
	hud.set_carrying(player.carried_materials())

	if count > 1:
		_bonk(target.prompt_position() + Vector3(0, 4.0, 0), given)
	else:
		sounds.play("thunk")

	if target is BuildSite:
		if target.is_complete():
			_complete_site(target, false)
			_save()
		elif target.current_stage() != stage_before:
			hud.notify("Well done! Next: %s" % target.current_stage_name().to_lower(), 4.0)
	elif finished_tool:
		var fly_to: Node3D = player
		if workbench.current_tool() == "Raft":
			fly_to = Node3D.new()
			add_child(fly_to)
			fly_to.global_position = island.raft_home.origin
			get_tree().create_timer(6.0).timeout.connect(fly_to.queue_free)
		workbench.finish(fly_to, sounds)


## The hammer: a big hammer pops up and bonks the build, once per thing.
func _bonk(at: Vector3, times: int) -> void:
	player.swing_hammer()
	var hammer := Tools.make(self, "Hammer")
	Tools.no_shadows(hammer)
	hammer.global_position = at
	hammer.look_at(player.global_position * Vector3(1, 0, 1) + Vector3(0, at.y, 0), Vector3.UP)
	hammer.scale = Vector3(1.4, 1.4, 1.4)
	var tween := create_tween()
	for i in clampi(times, 1, 3):
		tween.tween_property(hammer, "rotation:x", 0.9, 0.12)
		tween.tween_callback(func() -> void: sounds.play("bonk", randf_range(0.9, 1.1)))
		tween.tween_property(hammer, "rotation:x", -0.5, 0.14)
	tween.tween_property(hammer, "scale", Vector3(0.05, 0.05, 0.05), 0.2)
	tween.tween_callback(hammer.queue_free)


## "3 Wood, 2 Glass": what a site or the workbench still wants.
func _needs_text(target) -> String:
	var parts := PackedStringArray()
	for material in target.wanted_now():
		parts.append("%d %s" % [target.still_needs(material), material])
	return ", ".join(parts)


func _complete_site(site: BuildSite, from_save: bool) -> void:
	site.complete(from_save)
	if not site.is_house():
		# The workshop: no one moves in, its workbench starts making tools
		var front := site.stand_position()
		places["workshop"] = {"route": _path_to_camp() + [front], "face": site.global_position, "spread": 3.0}
		if workbench:
			workbench.built = true
			workbench.refresh()
		if not from_save:
			sounds.play("jingle")
			if workbench.current_item() != "":
				hud.notify("The workshop is ready! Bring things to the workbench to make tools and furniture.", 6.0)
			else:
				hud.notify("The workshop is ready! Build a house to unlock the first tools.", 6.0)
		return

	var unlocked_before := workbench.available_tool() if workbench else ""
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
	places["home:" + site.site_id] = {"route": [_plaza(), stand], "face": site.global_position, "spread": 3.5}
	member.move_in(site, places, _get_day_time, not from_save)
	if not from_save:
		# If the player is standing where the house just appeared, step them out front
		var local := site.global_transform.affine_inverse() * player.global_position
		if absf(local.x) < site.size.x / 2.0 + 1.5 and absf(local.z) < site.size.z / 2.0 + 1.5:
			player.global_position = stand + (away - stand).normalized() * 5.0 + Vector3(0, 1, 0)
		sounds.play("jingle")
		hud.notify("Hooray! %s is moving into the new house!" % member.sailor_name, 5.0)
		_update_furniture()
		if workbench and workbench.available_tool() != "" and workbench.available_tool() != unlocked_before:
			get_tree().create_timer(5.5).timeout.connect(func() -> void:
				if workbench.built:
					hud.notify("New tools to make at the workshop!", 5.0)
				else:
					hud.notify("New tools! Build the workshop by the camp to make them.", 6.0))
		elif workbench and workbench.built:
			get_tree().create_timer(5.5).timeout.connect(func() -> void:
				hud.notify("Make furniture for %s's house at the workshop!" % member.sailor_name, 5.0))


func _houses_built() -> int:
	var built := 0
	for site in sites.values():
		if site.built and site.is_house():
			built += 1
	return built


func _update_houses() -> void:
	var total := 0
	for site in sites.values():
		if site.is_house():
			total += 1
	hud.set_houses(_houses_built(), total)
	if workbench:
		workbench.houses_done = _houses_built()
		workbench.refresh()
		hud.set_tools(workbench.crafted.size() + (1 if workbench.parrot_caught else 0), Config.TOOL_ORDER.size() + 1)


# Tools, the raft and the parrot -------------------------------------------------------

func _on_tool_given(tool_name: String) -> void:
	player.set_tools(workbench.crafted)
	hud.set_carrying(player.carried_materials())
	sounds.play("pop", 1.3)
	_update_houses()
	match tool_name:
		"Wheelbarrow":
			hud.notify("A wheelbarrow! Now you can carry 3 things at once.", 6.0)
		"Hammer":
			hud.notify("A hammer! Every thing you bring counts twice now.", 6.0)
		"Magnet":
			hud.notify("A magnet! Loose things fly to you by themselves.", 6.0)
		"FishingRod":
			hud.notify("A fishing rod! Go to the beach and fish out the floating barrels.", 6.0)
		"Raft":
			_make_raft(true)
			hud.notify("A raft! It waits at the end of the pier. Sail to the little island!", 7.0)
	_save()


func _make_raft(is_new: bool) -> void:
	raft = Raft.new()
	add_child(raft)
	raft.setup(island.raft_home, island.raft_away, island.pier_stand, island.isle_stand)
	raft.arrived.connect(func(at_island: bool) -> void:
		if at_island and not parrot.caught:
			hud.notify("Look, a parrot! Can you catch it?", 5.0))
	if is_new:
		raft.show_arrow()


func _catch_parrot() -> void:
	parrot.catch()
	workbench.parrot_caught = true
	workbench.refresh()
	_update_houses()
	sounds.play("jingle")
	hud.notify("You caught the parrot! Now it's your friend, and it will bring you things.", 7.0)
	_save()


func _on_parrot_gift(material: String, where: Vector3) -> void:
	var item := _spawn_item(material, where)
	if item:
		sounds.play("pop", 1.2)


# Furniture --------------------------------------------------------------------------

## Tells the workbench which furniture the houses still need, leaving out
## what's already made (lying around or carried).
func _update_furniture() -> void:
	var wanted := []
	for site in sites.values():
		if site.is_house():
			wanted.append_array(site.missing_furniture())
	for child in items_root.get_children():
		var item := child as Item
		if item and not item.is_queued_for_deletion() and item.is_furniture():
			wanted.erase(item.material_name)
	for item in player.carried if player else []:
		if item.is_furniture():
			wanted.erase(item.material_name)
	workbench.furniture_wanted = wanted
	workbench.refresh()


func _on_furniture_made(furniture_name: String) -> void:
	var forward := -player.model.global_transform.basis.z
	var item := _spawn_item(furniture_name, player.global_position + forward * 3.5 + Vector3(0, 3, 0))
	if item and player.can_carry_more() and not player.riding and not player.climbing:
		player.pick_up(item)
	hud.set_carrying(player.carried_materials())
	sounds.play("pop", 1.3)
	_update_furniture()
	# Whose house is it for?
	for site in sites.values():
		if site.is_house() and site.wants_furniture(furniture_name):
			hud.notify("A %s! Carry it into %s's house." % [workbench.display_name(furniture_name).to_lower(), _owner_name(site)], 6.0)
			break
	_save()


## Puts everything you carry that this house wants into it.
func _deliver_furniture(site: BuildSite) -> void:
	var placed := []
	while true:
		var furniture_name := _first_furniture_for(site)
		if furniture_name == "":
			break
		player.take_carried(furniture_name)
		site.add_furniture(furniture_name)
		placed.append(furniture_name)
	if placed.is_empty():
		return
	hud.set_carrying(player.carried_materials())
	sounds.play("thunk")
	sounds.play("pop", 1.2)
	var owner := _owner_name(site)
	if site.is_furnished():
		sounds.play("jingle")
		hud.notify("%s's house is all ready! Thank you!" % owner, 6.0)
		for sailor in crew:
			if sailor.home == site:
				sailor.wave_hello()
	else:
		hud.notify("The %s is in %s's house!" % [workbench.display_name(placed[-1]).to_lower(), owner], 4.0)
	_update_furniture()
	_save()


## The sailor who lives in a house (or the house's name if no one does).
func _owner_name(site: BuildSite) -> String:
	for sailor in crew:
		if sailor.home_site_id == site.site_id:
			return sailor.sailor_name
	return site.recipe.display_name


# Inside the houses ------------------------------------------------------------------

## Is the player inside a house? Its roof hides so the camera can see in.
func _update_indoors() -> void:
	var feet := player.global_position + Vector3(0, 1.0, 0)
	var indoors := false
	for site in sites.values():
		var inside: bool = site.is_house() and site.contains(feet)
		site.set_open(inside)
		indoors = indoors or inside
	player.indoors = indoors


## Climbs the tower's ladder, up into the little room or down to the ground.
func _climb(site: BuildSite, up: bool) -> void:
	var path: Array = site.ladder_path(up)
	player.climbing = true
	player.velocity = Vector3.ZERO
	player.model.rotation.y = site.global_rotation.y + (PI if up else 0.0)
	sounds.play("pop", 0.8)
	var tween := create_tween()
	for i in path.size():
		var to: Vector3 = path[i]
		var from: Vector3 = player.global_position if i == 0 else path[i - 1]
		var vertical := absf(to.y - from.y) > 1.0
		tween.tween_callback(func() -> void:
			player.model.pose = "climb" if vertical else "")
		tween.tween_property(player, "global_position", to, maxf(from.distance_to(to) / (6.0 if vertical else 10.0), 0.15))
	await tween.finished
	player.model.pose = ""
	player.climbing = false


# The day ------------------------------------------------------------------------------

func _get_day_time() -> float:
	return day_time


## The light through the day: bright by day, golden in the evening, a soft
## blue night (never too dark), and pink in the morning.
func _update_daylight() -> void:
	var t := day_time
	var bright := 1.0 # 1 by day, 0 at night
	if t < 0.06:
		bright = lerpf(0.45, 1.0, t / 0.06)
	elif t < 0.6:
		bright = 1.0
	elif t < 0.82:
		bright = lerpf(1.0, 0.0, (t - 0.6) / 0.22)
	elif t < 0.96:
		bright = 0.0
	else:
		bright = lerpf(0.0, 0.45, (t - 0.96) / 0.04)
	# Golden light around sunset and sunrise
	var golden := clampf(1.0 - absf(t - 0.72) / 0.09, 0.0, 1.0) + clampf(1.0 - t / 0.07, 0.0, 1.0) * 0.6

	var sun_day := Color8(255, 238, 214)
	var sun_gold := Color8(255, 176, 120)
	var sun_night := Color8(150, 170, 235)
	var sun_color := sun_night.lerp(sun_day, bright).lerp(sun_gold, golden * 0.8)
	island.sun.light_color = sun_color
	island.sun.light_energy = lerpf(0.3, 1.15, bright)
	island.environment.ambient_light_energy = lerpf(0.5, 0.9, bright)
	island.sky_material.sky_top_color = Color8(66, 88, 148).lerp(Color8(150, 206, 214), bright)
	island.sky_material.sky_horizon_color = Color8(104, 116, 168).lerp(Color8(236, 226, 206), bright).lerp(Color8(246, 178, 136), golden * 0.7)
	island.environment.fog_light_color = Color8(96, 110, 150).lerp(Color8(208, 226, 200), bright).lerp(Color8(236, 190, 160), golden * 0.5)


## Where the crew go during the day: the village square, the campfire and the
## beach (the workshop and the houses are added once they stand). Each place
## has the way there from the village square, along the island's paths.
func _make_places() -> void:
	var plaza := _plaza()
	places["plaza"] = {"route": [plaza], "face": plaza, "spread": 6.0}
	places["camp"] = {"route": _path_to_camp() + [island.camp_center], "face": island.camp_center, "spread": 4.5}
	var beach := Vector3(-6, 0, 186)
	places["beach"] = {"route": _path_to_camp() + [Vector3(8, 0, 176), beach], "face": beach + Vector3(0, 0, 30), "spread": 3.0}


func _plaza() -> Vector3:
	return Vector3(IslandBuilder.PLAZA.x, 0, IslandBuilder.PLAZA.z)


## From the village square along the path toward the beach and the camp.
func _path_to_camp() -> Array:
	return [_plaza(), Vector3(5, 0, 88), Vector3(-22, 0, 135)]


# Saving -------------------------------------------------------------------------------

func _save() -> void:
	if _starting_over or player == null:
		return
	var items := []
	var add_item := func(material: String, p: Vector3, keep: bool) -> void:
		var entry := {"material": material, "x": snappedf(p.x, 0.1), "y": snappedf(p.y, 0.1), "z": snappedf(p.z, 0.1)}
		if keep:
			entry["keep"] = true
		items.append(entry)
	for child in items_root.get_children():
		var item := child as Item
		if item and not item.is_queued_for_deletion():
			add_item.call(item.material_name, item.global_position, item.keep_away_from_magnet)
	# Whatever you're carrying is put down where you stand (on the beach, when on the raft)
	var put_down := player.global_position if not player.riding else island.pier_stand
	for i in player.carried.size():
		add_item.call(player.carried[i].material_name, put_down + Vector3(i * 1.5, 2, 0), false)
	# Furniture just popping out of its chest goes in front of the workshop
	var popping := workbench.furniture_popping()
	if popping != "":
		add_item.call(popping, sites["Workshop"].stand_position() + Vector3(0, 2, 0), false)

	var site_data := {}
	for site in sites.values():
		site_data[site.site_id] = {"delivered": site.delivered, "built": site.built}
		if site.is_house() and not site.furniture.is_empty():
			site_data[site.site_id]["furniture"] = site.furniture
	var homes := {}
	for sailor in crew:
		if sailor.home_site_id != "":
			homes[sailor.home_site_id] = sailor.sailor_name

	SaveGame.save_data({
		"removed_pieces": removed_ids.keys(),
		"sites": site_data,
		"crew": homes,
		"items": items,
		"tools": {
			"crafted": workbench.crafted_for_save(),
			"delivered": workbench.delivered if popping == "" else {},
			"making": workbench.making if not workbench.busy else "",
			"last_kind": workbench.last_kind if popping == "" else "furniture",
		},
		"parrot": parrot.caught,
		"time": snappedf(day_time, 0.001),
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
