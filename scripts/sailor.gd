extends Node3D
## A crew member. Waits by the campfire until a house is built for them, walks
## to it, and from then on lives there, with a simple routine through the day
## (see DAY_SECONDS in config.gd):
##
##   morning  gets up, walks out and stretches in front of the house
##   day      goes out: the village square, the campfire (warms their hands),
##            the workshop (hammers away), the beach, a neighbour's house...
##   evening  goes home: sits on the chair, looks through the telescope,
##            looks in the sea chest (whatever furniture the house has)
##   night    sleeps in the bed or hammock (or sits on the floor without one)
##
## Sailors don't bump into things: they walk along the island's paths and
## through the doors, and climb the tower's ladder.

const Config = preload("res://scripts/config.gd")
const Character = preload("res://scripts/character.gd")
const Furniture = preload("res://scripts/furniture_models.gd")

const CLIMB_SPEED := 5.0

var sailor_name := ""
var home_site_id := ""
var home: Node3D # the BuildSite they live in (null while waiting at the campfire)
var inside := false

var _index := 0 # spreads the crew out when they meet at the same place
var _island # the island builder, used to find the ground height
var _model: Character
var _zzz: Label3D

# Walking: a list of points ({p: Vector3, ground: bool}); "ground" points
# follow the ground, others (floors, the ladder) go in a straight line.
var _route: Array = []
var _on_ground := true
var _then := {} # the task to start when the walk is done

# What they're doing now
var _task := ""
var _task_left := 0.0
var _task_until := "" # "day" or "evening" or "night": the task ends when this part of the day is over

# The routine
var _routine := false
var _places := {} # place name -> {route: [Vector3 from the village square], face: Vector3, spread: float}
var _clock: Callable # returns the time of day, 0..1
var _at := "camp" # where they are outside: a place name
var _outing := 0
var _evening := 0


func setup(name_: String, island, position_: Vector3, look_toward: Vector3, index := 0) -> void:
	sailor_name = name_
	name = name_
	_island = island
	_index = index

	_model = Character.new()
	add_child(_model)
	_model.build(Color8(60, 90, 140), Color8(244, 238, 222), Color8(246, 242, 230), true)

	var label := Label3D.new()
	label.text = name_
	label.position = Vector3(0, 7, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.016
	label.outline_size = 12
	label.outline_modulate = Color(0.16, 0.2, 0.18)
	label.visibility_range_end = 70.0
	add_child(label)

	# Sleeping: a floating "z Z z"
	_zzz = Label3D.new()
	_zzz.text = "z Z z"
	_zzz.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_zzz.font_size = 64
	_zzz.pixel_size = 0.016
	_zzz.outline_size = 12
	_zzz.modulate = Color8(200, 220, 255)
	_zzz.outline_modulate = Color(0.16, 0.2, 0.3)
	_zzz.visibility_range_end = 70.0
	_zzz.visible = false
	add_child(_zzz)

	place_at(position_, look_toward)


## Puts the sailor straight on a spot (used when loading a save).
func place_at(spot: Vector3, look_toward: Vector3) -> void:
	_route = []
	_then = {}
	_end_task()
	_on_ground = true
	position = Vector3(spot.x, _island.surface_height(spot.x, spot.z), spot.z)
	_face(look_toward)


## Walks to a spot in a straight line, then turns to `look_toward` and waves.
func walk_to(spot: Vector3, look_toward: Vector3) -> void:
	_end_task()
	_route = [{"p": spot, "ground": true}]
	_then = {"task": "wave", "seconds": 4.0, "face": look_toward}
	_model.wave(1.5)


## Moves into a finished house and starts the daily routine.
## places: shared with main.gd (it adds the workshop and new houses later).
## clock: returns the time of day (0..1). walk: walk there from where they are
## (a new house), or appear in front of it (loading a save).
func move_in(site: Node3D, places: Dictionary, clock: Callable, walk: bool) -> void:
	home = site
	home_site_id = site.site_id
	_places = places
	_clock = clock
	var stand: Vector3 = site.stand_position()
	var away: Vector3 = stand + (stand - site.global_position) * Vector3(1, 0, 1)
	if walk:
		walk_to(stand, away)
	else:
		place_at(stand, away)
	_at = "home:" + home_site_id
	inside = false
	_routine = true


func _face(point: Vector3) -> void:
	var to := point - position
	if Vector2(to.x, to.z).length() > 0.01:
		rotation.y = atan2(-to.x, -to.z)


func _process(delta: float) -> void:
	if not _route.is_empty():
		_walk(delta)
		return
	if _task != "":
		_task_left -= delta
		if _zzz.visible:
			_zzz.position = Vector3(0, 4.2 + sin(Time.get_ticks_msec() / 500.0) * 0.3, 0)
		if _task in ["plaza", "beach", "visit"] and fmod(_task_left, 4.0) < delta:
			_model.wave(1.5)
		_model.animate(delta, 0.0)
		if _task_left <= 0.0 or _part_of_day_over():
			_end_task()
		return
	_model.animate(delta, 0.0)
	if _routine:
		_plan()


# Walking ----------------------------------------------------------------------------

func _walk(delta: float) -> void:
	var target: Dictionary = _route[0]
	var p: Vector3 = target.p
	if target.ground:
		p.y = _island.surface_height(p.x, p.z)
	var flat := Vector3(p.x - position.x, 0, p.z - position.z)

	# Straight up or down: the tower's ladder
	if flat.length() < 0.05 and absf(p.y - position.y) > 0.05:
		_model.pose = "climb"
		position.y = move_toward(position.y, p.y, CLIMB_SPEED * delta)
		_model.animate(delta, 0.0)
		if absf(p.y - position.y) <= 0.05:
			_arrive()
		return

	_model.pose = ""
	var step := Config.CREW_WALK_SPEED * delta
	if flat.length() <= step:
		position = p
		_arrive()
		_model.animate(delta, 0.0)
		return
	var direction := flat.normalized()
	if _on_ground and target.ground:
		position += direction * step
		position.y = _island.surface_height(position.x, position.z)
	else:
		# Up a ramp, along a floor: straight toward the point
		position.y += (p.y - position.y) * step / flat.length()
		position += direction * step
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), clampf(delta * 8.0, 0, 1))
	_model.animate(delta, 0.7)


func _arrive() -> void:
	var reached: Dictionary = _route.pop_front()
	_on_ground = reached.ground
	if _route.is_empty():
		_model.pose = ""
		if not _then.is_empty():
			var next := _then
			_then = {}
			_start(next)


# Tasks ------------------------------------------------------------------------------

## Starts a task: {task, seconds, until, face (a point) or yaw, pose, spot, height}
func _start(t: Dictionary) -> void:
	_task = t.task
	_task_left = t.get("seconds", 5.0)
	_task_until = t.get("until", "")
	if t.has("spot"):
		position = t.spot
	if t.has("yaw"):
		rotation.y = t.yaw
	elif t.has("face"):
		_face(t.face)
	_model.pose = t.get("pose", "")
	match _task:
		"wave", "plaza", "beach", "visit":
			_model.wave(2.0)
		"sleep":
			# Lying on the bed: head on the pillow (at the back of the bed)
			_model.rotation = Vector3(PI / 2.0, 0, 0)
			_model.position = Vector3(0, t.get("height", 0.0) + 0.55, -2.8)
			_zzz.visible = true
		"sleep_floor":
			_model.position = Vector3(0, -1.55, 0)
			_zzz.visible = true
		"sit":
			_model.position = Vector3(0, Furniture.SEAT_HEIGHT - 1.9, 0)


func _end_task() -> void:
	_task = ""
	_task_left = 0.0
	_task_until = ""
	if _model:
		_model.pose = ""
		_model.position = Vector3.ZERO
		_model.rotation = Vector3.ZERO
	if _zzz:
		_zzz.visible = false


func _part_of_day_over() -> bool:
	if _task_until == "" or not _clock.is_valid():
		return false
	var now := Config.day_phase(_clock.call())
	match _task_until:
		"day":
			return now == "evening" or now == "night"
		"evening":
			return now == "night"
		"night":
			return now != "night"
	return false


# The routine ------------------------------------------------------------------------

func _plan() -> void:
	if home == null or not is_instance_valid(home):
		return
	var phase := Config.day_phase(_clock.call())
	if phase == "evening" or phase == "night":
		if not inside:
			_go_in()
		elif phase == "night":
			_sleep()
		else:
			_evening_task()
	else:
		if inside:
			_go_out()
		else:
			_go_out_somewhere()


func _go_in() -> void:
	_route = _outside_route(_at, "home:" + home_site_id, false)
	_route.append_array(home.route_in())
	_at = "home:" + home_site_id
	inside = true
	_then = {}


func _go_out() -> void:
	var back: Array = home.route_in()
	back.reverse()
	_route = back
	inside = false
	_at = "home:" + home_site_id
	# Good morning! A big stretch in front of the house
	var stand: Vector3 = home.stand_position()
	_then = {"task": "stretch", "pose": "stretch", "seconds": 4.0, "face": stand + (stand - home.global_position) * Vector3(1, 0, 1)}


## Off to the next place of the day.
func _go_out_somewhere() -> void:
	var options := ["plaza", "camp", "workshop", "visit", "beach", "garden"]
	var place := ""
	for i in options.size():
		var option: String = options[(_outing + _index * 2 + i) % options.size()]
		if option == "garden":
			place = "home:" + home_site_id
		elif option == "visit":
			place = _neighbour()
		elif _places.has(option):
			place = option
		if place != "":
			_outing += i + 1
			break
	if place == "":
		return
	var task := place
	if place.begins_with("home:"):
		task = "garden" if place == "home:" + home_site_id else "visit"
	var info: Dictionary = _places[place]
	_route = _outside_route(_at, place, task != "garden")
	_at = place
	var pose: String = {"camp": "warm", "workshop": "hammer", "garden": "stretch"}.get(task, "")
	var seconds: float = {"camp": 12.0, "workshop": 9.0, "garden": 5.0}.get(task, 8.0)
	_then = {"task": task, "pose": pose, "seconds": seconds, "face": info.face, "until": "day"}
	if _route.is_empty():
		_start(_then)
		_then = {}


## Another house where someone lives (or ""), taking turns.
func _neighbour() -> String:
	var others := []
	for key in _places:
		if str(key).begins_with("home:") and key != "home:" + home_site_id:
			others.append(key)
	if others.is_empty():
		return ""
	others.sort()
	return others[(_outing + _index) % others.size()]


## The way from one outside place to another, along the paths through the
## village square. spread: stop a little apart from the others.
func _outside_route(from: String, to: String, spread: bool) -> Array:
	var a: Array = _places.get(from, {}).get("route", [])
	var b: Array = _places.get(to, {}).get("route", [])
	var shared := 0
	while shared < a.size() and shared < b.size() and (a[shared] as Vector3).distance_to(b[shared]) < 0.5:
		shared += 1
	var points := []
	for i in range(a.size() - 2, shared - 2, -1):
		if i >= 0:
			points.append(a[i])
	for i in range(shared, b.size()):
		points.append(b[i])
	if points.is_empty() and not b.is_empty():
		points.append(b[-1])
	if spread and not points.is_empty():
		var r: float = _places[to].get("spread", 3.0)
		var angle := _index * TAU / 3.0 + 0.6
		points[-1] = (points[-1] as Vector3) + Vector3(cos(angle), 0, sin(angle)) * r
	var route := []
	for p in points:
		route.append({"p": p, "ground": true})
	return route


func _walk_inside_to(spot: Vector3, then: Dictionary) -> void:
	if Vector2(spot.x - position.x, spot.z - position.z).length() < 0.1:
		_start(then)
		return
	_route = [{"p": spot, "ground": false}]
	_then = then


func _sleep() -> void:
	for bed in ["Bed", "Hammock"]:
		var spot: Dictionary = home.furniture_spot(bed)
		if not spot.is_empty():
			_walk_inside_to(spot.pos, {"task": "sleep", "seconds": 9999.0, "until": "night", "pose": "lie",
				"spot": spot.pos, "yaw": spot.yaw, "height": Furniture.LIE_HEIGHT[bed]})
			return
	# No bed yet: a nap sitting on the floor
	_walk_inside_to(home.middle(), {"task": "sleep_floor", "seconds": 9999.0, "until": "night", "pose": "sit"})


## Evening at home: whatever the house has, taking turns.
func _evening_task() -> void:
	var options := []
	var chair: Dictionary = home.furniture_spot("Chair")
	if not chair.is_empty():
		options.append({"task": "sit", "pose": "sit", "seconds": 14.0, "spot": chair.pos, "yaw": chair.yaw})
	var telescope: Dictionary = home.furniture_spot("Telescope")
	if not telescope.is_empty():
		var at: Vector3 = telescope.pos + Basis(Vector3.UP, telescope.yaw) * Vector3(0, 0, 1.7)
		options.append({"task": "telescope", "pose": "look", "seconds": 10.0, "spot": at, "yaw": telescope.yaw})
	var chest: Dictionary = home.furniture_spot("Chest")
	if not chest.is_empty():
		var at: Vector3 = chest.pos + Basis(Vector3.UP, chest.yaw) * Vector3(0, 0, -2.0)
		options.append({"task": "chest", "pose": "warm", "seconds": 8.0, "spot": at, "yaw": chest.yaw + PI})
	if options.is_empty():
		options.append({"task": "wave", "seconds": 8.0, "spot": home.middle(), "face": home.middle() + (home.global_position - home.stand_position()) * Vector3(1, 0, 1)})
	var choice: Dictionary = options[_evening % options.size()]
	_evening += 1
	choice["until"] = "evening"
	_walk_inside_to(choice.spot, choice)


## A happy wave (the house is all ready).
func wave_hello() -> void:
	_model.wave(4.0)
