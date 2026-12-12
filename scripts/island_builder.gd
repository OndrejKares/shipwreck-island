extends RefCounted
## Builds the whole island when the game starts: low-poly ground, mountains,
## lake, sea, paths, trees, rocks, an old hut, the campfire, the shipwreck
## and the build sites, plus the sun, sky and soft pastel mist.
##
## The island is made from SEED, so it looks the same every time. Change SEED for a different island
## (old saves still work: wreck pieces and build sites are found by name).

const Kit = preload("res://scripts/mesh_kit.gd")

const SEED := 7

# Ground: a grid of triangles. Smaller CELL_SIZE = more detail.
const GROUND_HALF_SIZE := 288.0 # the ground covers -288..288 on X and Z
const CELL_SIZE := 18.0

const WATER_LEVEL := -3.0 # the top of the sea and the lake
const COAST_Z := 205.0 # roughly where the beach meets the sea (the sea is toward +Z)
const LAKE := {"x": -120.0, "z": -135.0, "radius": 50.0, "depth": -10.0}

const PATH_WIDTH := 20.0
const PATHS := [
	# beach -> meadow -> village square -> lake
	[[10, 178], [-22, 135], [5, 88], [15, 20], [-35, -25], [-70, -68], [-88, -92]],
	# village square -> hills in the east
	[[15, 20], [70, 5], [118, -38], [155, -95]],
]
const PLAZA := {"x": 15.0, "z": 20.0, "radius": 22.0} # sandy village square

const WRECK := {"x": 40.0, "z": 192.0, "yaw": 25.0}
const CAMP := {"x": -30.0, "z": 170.0} # campfire, where the crew waits
const SPAWN := {"x": -14.0, "z": 156.0}
const OLD_HUT := {"x": -165.0, "z": -80.0}

# Build sites. Their door side faces the village square.
const BUILD_SITE_SIZE := Vector3(14, 1, 12)
const BUILD_SITES := [[-12, 55], [52, 38], [28, -16]]
const WORKSHOP_SITE := [-58, 122] # near the camp; its front faces the path

# An old wooden pier on the beach, where the raft waits
const PIER := {"x": -78.0}
# The little island out at sea (reached with the raft)
const ISLE := {"x": -40.0, "z": 335.0, "radius": 38.0, "height": 3.0}

const TREE_COUNT := 40
const ROCK_COUNT := 18
const NEAR_MOUNTAIN_COUNT := 24
const FAR_MOUNTAIN_COUNT := 26
const WALL_DISTANCE := 268.0 # invisible walls keep the player on the island

static var COLORS := {
	"Meadow": Color8(156, 199, 108),
	"MeadowDark": Color8(122, 178, 98),
	"Hill": Color8(96, 158, 104),
	"Steep": Color8(70, 128, 98),
	"Path": Color8(218, 152, 104),
	"Sand": Color8(228, 200, 146),
	"Seabed": Color8(176, 170, 130),
	"Water": Color8(122, 190, 186),
	"MountainLight": Color8(118, 176, 122),
	"Mountain": Color8(78, 146, 112),
	"MountainDark": Color8(56, 112, 96),
	"Pine": Color8(62, 122, 86),
	"PineDark": Color8(48, 100, 78),
	"Trunk": Color8(110, 78, 56),
	"Rock": Color8(136, 146, 134),
	"Wood": Color8(128, 88, 58),
	"WoodDark": Color8(94, 64, 44),
	"WoodLight": Color8(164, 120, 80),
	"Cloth": Color8(236, 226, 204),
	"Window": Color8(58, 78, 96),
	"Stone": Color8(120, 124, 118),
	"Fire": Color8(255, 150, 60),
	"Ghost": Color8(255, 244, 214),
	"Rope": Color8(222, 178, 84),
	"RopeDark": Color8(184, 140, 62),
	"Glass": Color8(140, 210, 240),
	"Bottle": Color8(120, 196, 170),
	"Metal": Color8(92, 100, 108),
	"Gold": Color8(240, 196, 80),
	"Flag": Color8(212, 95, 74),
}

var rng := RandomNumberGenerator.new()
var _noise_a := FastNoiseLite.new()
var _noise_b := FastNoiseLite.new()
var _path_segments: Array = [] # each is [ax, az, bx, bz]
var _flat_zones: Array = [] # each is {x, z, radius, height}

# The ground triangles, by grid cell, so surface_height() can find them quickly
var _cells := {}
var _cell_count := 0

# What the game needs to know after building (filled in by build())
var spawn_transform: Transform3D
var crew_start: Vector3
var camp_center: Vector3
var site_transforms: Array = [] # Transform3D of each build site's slab center
var workshop_transform: Transform3D
var raft_home: Transform3D # where the raft waits at the pier (it faces the little island)
var raft_away: Transform3D # where it waits at the little island's dock
var pier_stand: Vector3 # where you stand on the pier when you come back
var isle_stand: Vector3 # where you stand on the little island's dock when you arrive
var parrot_perches: Array = [] # Vector3 spots on the little island's palm trees
var isle_center: Vector3
var wreck_pieces: Array = [] # {id, name, material, amount, node, main}
var sun: DirectionalLight3D # main.gd changes the light through the day
var environment: Environment
var sky_material: ProceduralSkyMaterial


func _init() -> void:
	rng.seed = SEED
	for noise in [_noise_a, _noise_b]:
		noise.noise_type = FastNoiseLite.TYPE_PERLIN
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		noise.frequency = 1.0
	_noise_a.seed = SEED
	_noise_b.seed = SEED + 3


# Small math helpers -----------------------------------------------------------

static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _vary(color: Color, amount: float) -> Color:
	var a := amount / 255.0
	return Color(
		clampf(color.r + rng.randf_range(-a, a), 0, 1),
		clampf(color.g + rng.randf_range(-a, a), 0, 1),
		clampf(color.b + rng.randf_range(-a, a), 0, 1))


static func _dist2d(x1: float, z1: float, x2: float, z2: float) -> float:
	return Vector2(x1 - x2, z1 - z2).length()


# Paths (smooth curves through the points in PATHS) ---------------------------

static func _catmull_rom(p0: Array, p1: Array, p2: Array, p3: Array, t: float) -> Array:
	var out := []
	for i in 2:
		out.append(0.5 * ((2.0 * p1[i]) + (-p0[i] + p2[i]) * t
			+ (2.0 * p0[i] - 5.0 * p1[i] + 4.0 * p2[i] - p3[i]) * t * t
			+ (-p0[i] + 3.0 * p1[i] - 3.0 * p2[i] + p3[i]) * t * t * t))
	return out


func _build_path_segments() -> void:
	_path_segments.clear()
	for points in PATHS:
		var p: Array = [points[0]]
		p.append_array(points)
		p.append(points[-1])

		var samples: Array = []
		for i in range(1, p.size() - 2):
			for k in 8:
				samples.append(_catmull_rom(p[i - 1], p[i], p[i + 1], p[i + 2], k / 8.0))
		samples.append(points[-1])

		for i in samples.size() - 1:
			var a: Array = samples[i]
			var b: Array = samples[i + 1]
			_path_segments.append([float(a[0]), float(a[1]), float(b[0]), float(b[1])])


func _distance_to_path(x: float, z: float) -> float:
	var best := INF
	for s in _path_segments:
		var ax: float = s[0]
		var az: float = s[1]
		var dx: float = s[2] - ax
		var dz: float = s[3] - az
		var length_sq := dx * dx + dz * dz
		var t := 0.0 if length_sq == 0.0 else clampf(((x - ax) * dx + (z - az) * dz) / length_sq, 0.0, 1.0)
		best = minf(best, _dist2d(x, z, ax + dx * t, az + dz * t))
	return best


func _is_on_path(x: float, z: float, extra: float) -> bool:
	if _dist2d(x, z, PLAZA.x, PLAZA.z) < PLAZA.radius + extra:
		return true
	return _distance_to_path(x, z) < PATH_WIDTH / 2.0 + extra


# Ground height ----------------------------------------------------------------

static func _coast_z(x: float) -> float:
	return COAST_Z + 22.0 * sin(x / 85.0 + 0.6)


## How far a point is from the shoreline (negative = on land, positive = in the sea)
static func _sea_distance(x: float, z: float) -> float:
	return z - _coast_z(x)


func _natural_height(x: float, z: float) -> float:
	var h := _noise_a.get_noise_2d(x / 90.0, z / 90.0) * 3.0

	# Hills rise around the edge of the island, but not on the sea side
	var r := sqrt(x * x + z * z)
	var hills := _smoothstep(170, 285, r) * (1.0 - _smoothstep(30, 160, z))
	h += hills * (40.0 + _noise_b.get_noise_2d(x / 70.0, z / 70.0) * 18.0)

	# Beach slopes down into the sea
	var d := _sea_distance(x, z)
	if d > -90.0:
		h = lerpf(h, WATER_LEVEL + 0.6, _smoothstep(-90, 0, d))
		if d > 0.0:
			h = WATER_LEVEL + 0.6 - minf(d, 70.0) * 0.2

	# The lake is a dip in the ground; the water plane fills it
	var lake_distance := _dist2d(x, z, LAKE.x, LAKE.z)
	h = lerpf(h, LAKE.depth, _smoothstep(LAKE.radius + 20.0, LAKE.radius - 15.0, lake_distance))
	return h


## Returns [height, how much the ground there is flattened (0..1)]
func _ground_height(x: float, z: float) -> Array:
	var h := _natural_height(x, z)
	var flat := 0.0
	for zone in _flat_zones:
		var t := _smoothstep(zone.radius + 14.0, zone.radius, _dist2d(x, z, zone.x, zone.z))
		if t > 0.0:
			h = lerpf(h, zone.height, t)
			flat = maxf(flat, t)
	return [h, flat]


func _add_flat_zone(x: float, z: float, radius: float) -> Dictionary:
	var zone := {"x": x, "z": z, "radius": radius, "height": _natural_height(x, z)}
	_flat_zones.append(zone)
	return zone


## The real height of the ground mesh at a spot (used to stand things on it).
func surface_height(x: float, z: float) -> float:
	var ci := int(floor((x + GROUND_HALF_SIZE) / CELL_SIZE))
	var cj := int(floor((z + GROUND_HALF_SIZE) / CELL_SIZE))
	var p := Vector2(x, z)
	for i in range(ci - 1, ci + 2):
		for j in range(cj - 1, cj + 2):
			for t in _cells.get(Vector2i(i, j), []):
				var a: Vector3 = t[0]
				var b: Vector3 = t[1]
				var c: Vector3 = t[2]
				var bary := Geometry2D.point_is_inside_triangle(p, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z))
				if bary:
					var v0 := Vector2(b.x - a.x, b.z - a.z)
					var v1 := Vector2(c.x - a.x, c.z - a.z)
					var v2 := Vector2(x - a.x, z - a.z)
					var den := v0.x * v1.y - v1.x * v0.y
					if absf(den) < 1e-6:
						continue
					var wb := (v2.x * v1.y - v1.x * v2.y) / den
					var wc := (v0.x * v2.y - v2.x * v0.y) / den
					return a.y + (b.y - a.y) * wb + (c.y - a.y) * wc
	return _ground_height(x, z)[0]


# Building everything ----------------------------------------------------------

func build(root: Node3D) -> void:
	_build_path_segments()

	# Flat spots for the things that need level ground
	var wreck_zone := _add_flat_zone(WRECK.x, WRECK.z, 30)
	var camp_zone := _add_flat_zone(CAMP.x, CAMP.z, 9)
	var spawn_zone := _add_flat_zone(SPAWN.x, SPAWN.z, 6)
	var hut_zone := _add_flat_zone(OLD_HUT.x, OLD_HUT.z, 9)
	var site_zones := []
	for site in BUILD_SITES:
		site_zones.append(_add_flat_zone(site[0], site[1], 12))
	var workshop_zone := _add_flat_zone(WORKSHOP_SITE[0], WORKSHOP_SITE[1], 12)
	_add_flat_zone(PLAZA.x, PLAZA.z, PLAZA.radius)

	var island := Node3D.new()
	island.name = "Island"
	root.add_child(island)

	_build_sky_and_light(root)
	_build_ground(island)
	_build_water(island)
	_build_mountains(island)
	_build_trees_and_rocks(island)
	_build_walls(island)
	_build_old_hut(island, hut_zone)
	_build_camp(island, camp_zone)
	_build_spawn(spawn_zone)
	_build_sites(site_zones)
	var workshop_position := Vector3(workshop_zone.x, workshop_zone.height + BUILD_SITE_SIZE.y / 2.0, workshop_zone.z)
	workshop_transform = Kit.look_at(workshop_position, Vector3(-22, workshop_position.y, 135))
	_build_wreck(island, wreck_zone)
	_build_pier(island)
	_build_isle(island)


func _build_ground(parent: Node3D) -> void:
	var half := GROUND_HALF_SIZE
	var cell := CELL_SIZE
	var count := int(half * 2.0 / cell)
	_cell_count = count

	# Grid points, nudged a little so the facets look hand-made
	var points := []
	for i in count + 1:
		var column := []
		for j in count + 1:
			var x := -half + i * cell
			var z := -half + j * cell
			var edge := i == 0 or j == 0 or i == count or j == count
			if not edge:
				x += rng.randf_range(-0.3, 0.3) * cell
				z += rng.randf_range(-0.3, 0.3) * cell
			var hf: Array = _ground_height(x, z)
			var bumpiness := 0.3 if _is_on_path(x, z, 0) else 1.0
			var h: float = hf[0] + rng.randf_range(-0.7, 0.7) * (1.0 - hf[1]) * bumpiness
			column.append(Vector3(x, h, z))
		points.append(column)

	var kit := Kit.new()
	var add := func(a: Vector3, b: Vector3, c: Vector3, i: int, j: int) -> void:
		var middle := (a + b + c) / 3.0
		var normal := (b - a).cross(c - a).normalized()
		if normal.y < 0.0:
			normal = -normal
		var color: Color
		if middle.y < WATER_LEVEL - 0.4:
			color = _vary(COLORS.Seabed, 6)
		elif _is_on_path(middle.x, middle.z, 0):
			color = _vary(COLORS.Path, 7)
		elif middle.y < WATER_LEVEL + 1.4 or _sea_distance(middle.x, middle.z) > -55.0:
			color = _vary(COLORS.Sand, 6)
		else:
			var green: Color = COLORS.Meadow.lerp(COLORS.MeadowDark, rng.randf_range(0, 0.6))
			green = green.lerp(COLORS.Hill, _smoothstep(6, 40, middle.y))
			green = green.lerp(COLORS.Steep, _smoothstep(0.9, 0.7, normal.y))
			color = _vary(green, 6)
		kit.tri(a, b, c, Vector3.UP, color)
		var key := Vector2i(i, j)
		if not _cells.has(key):
			_cells[key] = []
		_cells[key].append([a, b, c])

	for i in count:
		for j in count:
			var p00: Vector3 = points[i][j]
			var p10: Vector3 = points[i + 1][j]
			var p01: Vector3 = points[i][j + 1]
			var p11: Vector3 = points[i + 1][j + 1]
			if (i + j) % 2 == 0:
				add.call(p00, p10, p11, i, j)
				add.call(p00, p11, p01, i, j)
			else:
				add.call(p00, p10, p01, i, j)
				add.call(p10, p11, p01, i, j)

	var ground := kit.commit(parent, "Ground", false)
	# Solid ground: a collision shape made from the same triangles
	var body := StaticBody3D.new()
	body.collision_layer = Kit.WORLD_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var trimesh := ground.mesh.create_trimesh_shape() as ConcavePolygonShape3D
	trimesh.backface_collision = true
	shape.shape = trimesh
	body.add_child(shape)
	ground.add_child(body)

	# Big flat seabed under everything, so there is never a hole at the edge
	Kit.part(parent, Vector3(6144, 4, 6144), Kit.at(0, -18, 0), COLORS.Seabed, {"name": "Seabed", "shadow": false})


func _build_water(parent: Node3D) -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var plane := PlaneMesh.new()
	plane.size = Vector2(6144, 6144)
	water.mesh = plane
	water.position = Vector3(0, WATER_LEVEL, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(COLORS.Water, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.25
	mat.metallic_specular = 0.6
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(water)


# A faceted cone (mountain, rock or pine layer). `rings` are [heightFraction, radiusFraction].
func _cone(kit, center: Vector3, radius: float, height: float, sides: int, rings: Array, peak_offset: float, colors: Array) -> void:
	var ring := func(y: float, r: float, wobble: float) -> Array:
		var pts := []
		var turn := rng.randf_range(0, TAU)
		for i in sides:
			var angle := turn + float(i) / sides * TAU + rng.randf_range(-wobble, wobble) / sides
			var rr := r * rng.randf_range(0.8, 1.2)
			pts.append(center + Vector3(cos(angle) * rr, y, sin(angle) * rr))
		return pts

	var layers := [ring.call(0.0, radius, 1.2)]
	for info in rings:
		layers.append(ring.call(height * info[0], radius * info[1], 1.5))
	var peak := center + Vector3(
		rng.randf_range(-peak_offset, peak_offset) * radius, height,
		rng.randf_range(-peak_offset, peak_offset) * radius)

	var face := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		var middle := (a + b + c) / 3.0
		kit.tri(a, b, c, middle - center, _vary(colors[rng.randi_range(0, colors.size() - 1)], 8))

	for l in layers.size() - 1:
		var lower: Array = layers[l]
		var upper: Array = layers[l + 1]
		for i in sides:
			var j := (i + 1) % sides
			face.call(lower[i], lower[j], upper[j])
			face.call(lower[i], upper[j], upper[i])
	var top: Array = layers[-1]
	for i in sides:
		face.call(top[i], top[(i + 1) % sides], peak)


## Angle in degrees; 90 = straight toward the sea (+Z). Mountains stay away from the sea.
static func _is_sea_direction(angle_degrees: float, margin: float) -> bool:
	var a := fposmod(angle_degrees, 360.0)
	return a > 20.0 - margin and a < 160.0 + margin


func _build_mountains(parent: Node3D) -> void:
	var near := Kit.new()
	var far := Kit.new()
	var colors := [COLORS.MountainLight, COLORS.Mountain, COLORS.Mountain, COLORS.MountainDark]

	var place := func(kit, count: int, min_r: float, max_r: float, size_min: float, size_max: float, is_far: bool) -> void:
		var placed := 0
		var tries := 0
		while placed < count and tries < count * 30:
			tries += 1
			var angle := rng.randf_range(0, 360)
			if _is_sea_direction(angle, -15.0 if is_far else 5.0):
				continue
			var r := rng.randf_range(min_r, max_r)
			var x := cos(deg_to_rad(angle)) * r
			var z := sin(deg_to_rad(angle)) * r
			var radius := rng.randf_range(size_min, size_max)
			var height := radius * rng.randf_range(1.8, 3.0)
			var base := Vector3(x, -25, z)
			if is_far:
				_cone(kit, base, radius, height, 6, [[0.45, 0.45]], 0.15, colors)
			else:
				_cone(kit, base, radius, height, 7, [[0.35, 0.62], [0.7, 0.3]], 0.18, colors)
			placed += 1

	place.call(near, NEAR_MOUNTAIN_COUNT, 320, 420, 45, 80, false)
	place.call(far, FAR_MOUNTAIN_COUNT, 560, 1000, 110, 220, true)
	near.commit(parent, "Mountains", true)
	far.commit(parent, "FarMountains", false)


func _is_free_spot(x: float, z: float, margin: float) -> bool:
	if _is_on_path(x, z, margin):
		return false
	if _sea_distance(x, z) > -70.0:
		return false
	if _dist2d(x, z, LAKE.x, LAKE.z) < LAKE.radius + 14.0:
		return false
	for zone in _flat_zones:
		if _dist2d(x, z, zone.x, zone.z) < zone.radius + margin:
			return false
	return true


func _build_trees_and_rocks(parent: Node3D) -> void:
	var trees := Node3D.new()
	trees.name = "Trees"
	parent.add_child(trees)
	var tree_tops := Kit.new()
	var limit := WALL_DISTANCE - 10.0

	var placed := 0
	var tries := 0
	while placed < TREE_COUNT and tries < 3000:
		tries += 1
		var x := rng.randf_range(-limit, limit)
		var z := rng.randf_range(-limit, limit)
		if not _is_free_spot(x, z, 10):
			continue
		var position := Vector3(x, surface_height(x, z) - 0.5, z)
		var scale := rng.randf_range(0.8, 1.5)
		var trunk_height := 5.0 * scale
		Kit.part(trees, Vector3(1.2 * scale, trunk_height + 2.0, 1.2 * scale),
			Kit.at(position.x, position.y + trunk_height / 2.0 - 1.0, position.z), COLORS.Trunk, {"name": "Trunk"})
		var colors := [COLORS.Pine, COLORS.PineDark]
		_cone(tree_tops, position + Vector3(0, 2.5 * scale, 0), 5.0 * scale, 8.0 * scale, 5, [], 0.05, colors)
		_cone(tree_tops, position + Vector3(0, 6.5 * scale, 0), 3.6 * scale, 7.0 * scale, 5, [], 0.05, colors)
		placed += 1
	tree_tops.commit(trees, "TreeTops", true)

	var rocks := Kit.new()
	var rock_bodies := Node3D.new()
	rock_bodies.name = "Rocks"
	parent.add_child(rock_bodies)
	placed = 0
	tries = 0
	while placed < ROCK_COUNT and tries < 3000:
		tries += 1
		var x := rng.randf_range(-limit, limit)
		var z := rng.randf_range(-limit, limit)
		if not _is_free_spot(x, z, 4):
			continue
		var h := surface_height(x, z)
		var radius := rng.randf_range(2, 5)
		var height := radius * rng.randf_range(0.7, 1.2)
		_cone(rocks, Vector3(x, h - 0.8, z), radius, height, 5, [[0.5, 0.75]], 0.25, [COLORS.Rock, COLORS.Stone])
		# A simple solid shape so you can't walk through the rock
		var body := StaticBody3D.new()
		body.collision_layer = Kit.WORLD_LAYER
		body.collision_mask = 0
		body.position = Vector3(x, h - 0.8 + height * 0.35, z)
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = radius * 0.8
		cylinder.height = height * 0.7
		shape.shape = cylinder
		body.add_child(shape)
		rock_bodies.add_child(body)
		placed += 1
	rocks.commit(rock_bodies, "RockMeshes", true)


func _build_walls(parent: Node3D) -> void:
	var walls := Node3D.new()
	walls.name = "Walls"
	parent.add_child(walls)
	var d := WALL_DISTANCE
	Kit.solid_box(walls, Vector3(2, 400, d * 2), Vector3(d, 150, 0), Kit.WALL_LAYER)
	Kit.solid_box(walls, Vector3(2, 400, d * 2), Vector3(-d, 150, 0), Kit.WALL_LAYER)
	Kit.solid_box(walls, Vector3(d * 2, 400, 2), Vector3(0, 150, -d), Kit.WALL_LAYER)
	# On the sea side the wall follows the shore, so you can wade in but not wander off
	var x := -d
	while x <= d - 40.0:
		var middle := x + 20.0
		Kit.solid_box(walls, Vector3(42, 400, 14), Vector3(middle, 150, _coast_z(middle) + 14.0), Kit.WALL_LAYER)
		x += 40.0


func _build_old_hut(parent: Node3D, zone: Dictionary) -> void:
	var hut := Node3D.new()
	hut.name = "OldHut"
	parent.add_child(hut)
	var base := Kit.look_at(Vector3(zone.x, zone.height, zone.z), Vector3(LAKE.x, zone.height, LAKE.z))
	Kit.part(hut, Vector3(9, 7, 8), base * Kit.at(0, 3.5, 0), COLORS.WoodDark)
	var angle := deg_to_rad(55)
	var slab := Vector3(7.6, 0.6, 9.5)
	Kit.part(hut, slab, base * Kit.at(-2.1, 9.6, 0) * Kit.angles(0, 0, angle), COLORS.Steep)
	Kit.part(hut, slab, base * Kit.at(2.1, 9.6, 0) * Kit.angles(0, 0, -angle), COLORS.Steep)
	Kit.part(hut, Vector3(2.6, 4.6, 0.3), base * Kit.at(0, 2.3, -4.1), COLORS.Window)
	Kit.part(hut, Vector3(1.6, 1.6, 0.3), base * Kit.at(3, 4.5, -4.1), COLORS.Fire, {"glow": true})


func _build_camp(parent: Node3D, zone: Dictionary) -> void:
	var camp := Node3D.new()
	camp.name = "Campfire"
	parent.add_child(camp)
	var center := Vector3(zone.x, zone.height, zone.z)
	camp_center = center
	for i in range(1, 8):
		var angle := i / 7.0 * TAU
		Kit.part(camp, Vector3(1.4, 0.9, 1.2),
			Transform3D(Basis(), center + Vector3(cos(angle) * 2.6, 0.35, sin(angle) * 2.6)) * Kit.angles(0, angle, 0.2),
			_vary(COLORS.Stone, 10))
	for i in range(1, 4):
		Kit.part(camp, Vector3(0.7, 0.7, 3.2),
			Transform3D(Basis(), center + Vector3(0, 0.6, 0)) * Kit.angles(0, i * 2.1, 0) * Kit.angles(0.35, 0, 0),
			COLORS.WoodDark, {"solid": false})
	var flame := Kit.part(camp, Vector3(1.4, 1.8, 1.4),
		Transform3D(Basis(), center + Vector3(0, 1.3, 0)) * Kit.angles(0, deg_to_rad(45), 0),
		COLORS.Fire, {"glow": true, "solid": false, "shadow": false, "name": "Flame"})
	var light := OmniLight3D.new()
	light.light_color = COLORS.Fire
	light.omni_range = 18
	light.light_energy = 1.5
	flame.add_child(light)
	# Log benches
	for offset in [Vector3(-5.5, 0.5, 1), Vector3(4.5, 0.5, -3)]:
		Kit.part(camp, Vector3(5, 1.2, 1.2),
			Transform3D(Basis(), center + offset) * Kit.angles(0, deg_to_rad(offset.x * 10), 0),
			COLORS.Wood, {"shape": "cylinder"})
	crew_start = center + Vector3(-2, 0, 6)


func _build_spawn(zone: Dictionary) -> void:
	var position := Vector3(zone.x, zone.height + 0.5, zone.z)
	spawn_transform = Kit.look_at(position, Vector3(WRECK.x, position.y, WRECK.z))


func _build_sites(zones: Array) -> void:
	for zone in zones:
		var position := Vector3(zone.x, zone.height + BUILD_SITE_SIZE.y / 2.0, zone.z)
		# The front (-Z, where the door goes) points at the village square
		site_transforms.append(Kit.look_at(position, Vector3(PLAZA.x, position.y, PLAZA.z)))


# The wreck: pieces you can take apart -------------------------------------------
# In total: Wood 54, Cloth 10, Rope 7, Glass 7 (the three houses need
# Wood 27, Cloth 7, Rope 4, Glass 5, so there is some to spare).

func _build_wreck(parent: Node3D, zone: Dictionary) -> void:
	var folder := Node3D.new()
	folder.name = "Shipwreck"
	parent.add_child(folder)
	var base := Kit.at(WRECK.x, zone.height, WRECK.z) * Kit.angles(0, deg_to_rad(WRECK.yaw), 0)

	# The ship broke in two: each half leans over a different way
	var front := base * Kit.at(-1, 1.4, -9) * Kit.angles(0, deg_to_rad(-6), deg_to_rad(24))
	var back := base * Kit.at(1, 1.0, 9) * Kit.angles(0, deg_to_rad(8), deg_to_rad(-12))

	var pieces := {} # name -> entry
	var piece := func(name: String, material: String, amount: int) -> Node3D:
		var node := Node3D.new()
		node.name = name
		folder.add_child(node)
		var entry := {"id": "Wreck_" + name, "name": name, "material": material, "amount": amount, "node": node, "main": null}
		pieces[name] = entry
		wreck_pieces.append(entry)
		return node
	var set_main := func(name: String, main_part: Node3D) -> void:
		pieces[name]["main"] = main_part
	var part := func(model: Node3D, size: Vector3, xf: Transform3D, color: Color) -> MeshInstance3D:
		return Kit.part(model, size, xf, color)
	var round_part := func(model: Node3D, size: Vector3, xf: Transform3D, color: Color, shape: String) -> MeshInstance3D:
		return Kit.part(model, size, xf, color, {"shape": shape})

	# One slice of hull: bottom, keel, two flared sides, two rails
	var hull := func(name: String, model: Node3D, cf: Transform3D, length: float) -> void:
		part.call(model, Vector3(1.2, 1.2, length), cf * Kit.at(0, -0.5, 0), COLORS.WoodDark)
		part.call(model, Vector3(6, 1, length), cf * Kit.at(0, 0.5, 0), COLORS.Wood)
		part.call(model, Vector3(1, 4.5, length), cf * Kit.at(-3.6, 2.6, 0) * Kit.angles(0, 0, deg_to_rad(12)), COLORS.Wood)
		part.call(model, Vector3(1, 4.5, length), cf * Kit.at(3.6, 2.6, 0) * Kit.angles(0, 0, deg_to_rad(-12)), COLORS.Wood)
		part.call(model, Vector3(0.8, 0.6, length), cf * Kit.at(-4.2, 4.9, 0), COLORS.WoodDark)
		set_main.call(name, part.call(model, Vector3(0.8, 0.6, length), cf * Kit.at(4.2, 4.9, 0), COLORS.WoodDark))

	# Bow (front tip)
	var bow: Node3D = piece.call("Bow", "Wood", 5)
	part.call(bow, Vector3(3.5, 1, 9), front * Kit.at(0, 0.5, -10.5), COLORS.Wood)
	part.call(bow, Vector3(1, 4.5, 11), front * Kit.at(-1.9, 2.6, -11) * Kit.angles(0, deg_to_rad(-18), deg_to_rad(10)), COLORS.Wood)
	part.call(bow, Vector3(1, 4.5, 11), front * Kit.at(1.9, 2.6, -11) * Kit.angles(0, deg_to_rad(18), deg_to_rad(-10)), COLORS.Wood)
	set_main.call("Bow", part.call(bow, Vector3(1, 7, 1.2), front * Kit.at(0, 3.5, -16) * Kit.angles(deg_to_rad(-20), 0, 0), COLORS.WoodDark))

	# Front half of the hull, with the stump of the broken mast
	hull.call("HullFront", piece.call("HullFront", "Wood", 6), front, 12.0)
	var stump: Node3D = piece.call("MastStump", "Wood", 2)
	set_main.call("MastStump", round_part.call(stump, Vector3(6, 1.6, 1.6), front * Kit.at(0, 3.5, -3) * Kit.angles(0, 0, deg_to_rad(90)), COLORS.WoodLight, "cylinder"))

	# Back half of the hull, with a big sail draped over it
	hull.call("HullBack", piece.call("HullBack", "Wood", 6), back, 12.0)
	var big_sail: Node3D = piece.call("BigSail", "Cloth", 3)
	set_main.call("BigSail", part.call(big_sail, Vector3(10, 0.25, 9), back * Kit.at(-2, 5.4, -1) * Kit.angles(0.2, 0, 0.45), COLORS.Cloth))

	# Stern (back end) with the captain's cabin
	var stern: Node3D = piece.call("Stern", "Wood", 7)
	hull.call("Stern", stern, back * Kit.at(0, 0, 10), 8.0)
	var cabin: MeshInstance3D = part.call(stern, Vector3(6.4, 4.5, 6), back * Kit.at(0, 3.2, 10.5), COLORS.WoodLight)
	part.call(stern, Vector3(7.6, 0.6, 7.2), back * Kit.at(0, 5.7, 10.5), COLORS.WoodDark)
	part.call(stern, Vector3(1.4, 1.4, 0.2), back * Kit.at(-1.6, 3.6, 13.55), COLORS.Window)
	part.call(stern, Vector3(1.4, 1.4, 0.2), back * Kit.at(1.6, 3.6, 13.55), COLORS.Window)
	set_main.call("Stern", cabin)

	# The mast, snapped off and lying in the sand
	var mast_cf := base * Kit.at(-15, 0.8, 4) * Kit.angles(0, deg_to_rad(70), 0)
	var mast: Node3D = piece.call("Mast", "Wood", 5)
	set_main.call("Mast", round_part.call(mast, Vector3(26, 1.6, 1.6), mast_cf, COLORS.WoodLight, "cylinder"))
	part.call(mast, Vector3(1, 1, 14), mast_cf * Kit.at(8, 0, 0), COLORS.WoodLight)
	var mast_sail: Node3D = piece.call("MastSail", "Cloth", 2)
	set_main.call("MastSail", part.call(mast_sail, Vector3(7, 0.25, 12), mast_cf * Kit.at(12, -0.55, 0) * Kit.angles(0, 0, deg_to_rad(4)), COLORS.Cloth))

	# Torn sail, cloth bundles, crates, barrels and loose deck boards
	var torn_sail: Node3D = piece.call("TornSail", "Cloth", 2)
	set_main.call("TornSail", part.call(torn_sail, Vector3(9, 0.25, 7), base * Kit.at(13, 0.15, -13) * Kit.angles(0, 0.7, 0.04), COLORS.Cloth))

	var bundle_spots := [Vector3(17, 1, 3), Vector3(-9, 1, 19)]
	for i in bundle_spots.size():
		var name := "ClothBundle%d" % (i + 1)
		var bundle: Node3D = piece.call(name, "Cloth", 1)
		set_main.call(name, round_part.call(bundle, Vector3(2.2, 2, 2.2), base * Kit.at(bundle_spots[i].x, bundle_spots[i].y, bundle_spots[i].z), COLORS.Cloth, "ball"))

	var crate_spots := [Vector3(10, 1.5, 9), Vector3(13.5, 1.5, 12.5), Vector3(-13, 1.5, -7), Vector3(7, 1.5, -21)]
	for i in crate_spots.size():
		var name := "Crate%d" % (i + 1)
		var crate: Node3D = piece.call(name, "Wood", 2)
		var o: Vector3 = crate_spots[i]
		var cf: Transform3D = base * Kit.at(o.x, o.y, o.z) * Kit.angles(0, (i + 1) * 0.6, 0)
		set_main.call(name, part.call(crate, Vector3(3, 3, 3), cf, COLORS.WoodLight))
		part.call(crate, Vector3(3.1, 0.4, 3.1), cf, COLORS.WoodDark)

	var barrel1: Node3D = piece.call("Barrel1", "Wood", 1)
	set_main.call("Barrel1", round_part.call(barrel1, Vector3(3, 2.4, 2.4), base * Kit.at(16, 1.5, -3) * Kit.angles(0, 0, deg_to_rad(90)), COLORS.Wood, "cylinder"))
	var barrel2: Node3D = piece.call("Barrel2", "Wood", 1)
	set_main.call("Barrel2", round_part.call(barrel2, Vector3(3, 2.4, 2.4), base * Kit.at(-5, 1.2, 15) * Kit.angles(0, 0.9, 0), COLORS.Wood, "cylinder"))

	var board_spots := [Vector3(8, 0.25, 0), Vector3(-10, 0.25, -14), Vector3(4, 0.25, 19)]
	for i in board_spots.size():
		var name := "DeckBoard%d" % (i + 1)
		var board: Node3D = piece.call(name, "Wood", 2)
		var o: Vector3 = board_spots[i]
		set_main.call(name, part.call(board, Vector3(1.4, 0.5, 8), base * Kit.at(o.x, o.y, o.z) * Kit.angles(0, (i + 1) * 1.1, 0), COLORS.WoodLight))

	_build_wreck_extras(base, piece, set_main, part, round_part)

	# Move each piece's center to its main part, so it can shrink away nicely
	for entry in wreck_pieces:
		var node: Node3D = entry.node
		var center: Vector3 = entry.main.position
		node.position = center
		for child in node.get_children():
			(child as Node3D).position -= center


## The things that washed ashore around the ship: lanterns and a ship's window
## (glass), coils of rope, an anchor, a rope ladder, a rowboat, the ship's
## wheel, a treasure chest and the ship's flag.
func _build_wreck_extras(base: Transform3D, piece: Callable, set_main: Callable, part: Callable, round_part: Callable) -> void:
	var glow := func(model: Node3D, size: Vector3, xf: Transform3D, color: Color) -> MeshInstance3D:
		return Kit.part(model, size, xf, color, {"glow": true})

	# Lanterns (1 glass each)
	var lantern_spots := [Vector3(6, 0, -6), Vector3(-7, 0, 6), Vector3(11, 0, 17)]
	for i in lantern_spots.size():
		var name := "Lantern%d" % (i + 1)
		var lantern: Node3D = piece.call(name, "Glass", 1)
		var cf: Transform3D = base * Kit.at(lantern_spots[i].x, 0, lantern_spots[i].z) * Kit.angles(0, i * 0.7, 0)
		part.call(lantern, Vector3(1.8, 0.4, 1.8), cf * Kit.at(0, 0.2, 0), COLORS.Metal)
		set_main.call(name, glow.call(lantern, Vector3(1.4, 1.8, 1.4), cf * Kit.at(0, 1.3, 0), COLORS.Glass))
		part.call(lantern, Vector3(1.9, 0.4, 1.9), cf * Kit.at(0, 2.4, 0), COLORS.Metal)
		round_part.call(lantern, Vector3(0.3, 1.2, 1.2), cf * Kit.at(0, 2.9, 0) * Kit.angles(0, PI / 2.0, 0), COLORS.Metal, "cylinder")

	# A crate of glass bottles (2 glass)
	var bottles: Node3D = piece.call("BottleCrate", "Glass", 2)
	var bottle_cf := base * Kit.at(19, 0, 8) * Kit.angles(0, 0.3, 0)
	part.call(bottles, Vector3(3.4, 1.6, 2.4), bottle_cf * Kit.at(0, 0.8, 0), COLORS.WoodLight)
	part.call(bottles, Vector3(3.5, 0.3, 2.5), bottle_cf * Kit.at(0, 1.2, 0), COLORS.WoodDark)
	var main_bottle: MeshInstance3D
	for bx in [-1.0, 0.0, 1.0]:
		for bz in [-0.5, 0.5]:
			var bottle: MeshInstance3D = round_part.call(bottles, Vector3(1.6, 0.8, 0.8), bottle_cf * Kit.at(bx, 2.0, bz) * Kit.angles(0, 0, PI / 2.0), COLORS.Bottle, "cylinder")
			round_part.call(bottles, Vector3(0.6, 0.35, 0.35), bottle_cf * Kit.at(bx, 3.0, bz) * Kit.angles(0, 0, PI / 2.0), COLORS.Bottle, "cylinder")
			if main_bottle == null:
				main_bottle = bottle
	set_main.call("BottleCrate", main_bottle)

	# The captain's big window, fallen in the sand (2 glass)
	var window: Node3D = piece.call("ShipWindow", "Glass", 2)
	var window_cf := base * Kit.at(-11, 1.3, 9) * Kit.angles(deg_to_rad(-65), 0.4, 0)
	part.call(window, Vector3(4.4, 4.4, 0.5), window_cf, COLORS.WoodDark)
	set_main.call("ShipWindow", glow.call(window, Vector3(3.4, 3.4, 0.6), window_cf, COLORS.Glass))
	part.call(window, Vector3(0.3, 3.4, 0.7), window_cf, COLORS.WoodDark)
	part.call(window, Vector3(3.4, 0.3, 0.7), window_cf, COLORS.WoodDark)

	# Coils of rope (1 rope each)
	var coil_spots := [Vector3(-8, 0, -20), Vector3(21, 0, -8), Vector3(-13, 0, 20)]
	for i in coil_spots.size():
		var name := "RopeCoil%d" % (i + 1)
		var coil: Node3D = piece.call(name, "Rope", 1)
		var cf: Transform3D = base * Kit.at(coil_spots[i].x, 0, coil_spots[i].z)
		set_main.call(name, round_part.call(coil, Vector3(0.9, 3, 3), cf * Kit.at(0, 0.45, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.Rope, "cylinder"))
		round_part.call(coil, Vector3(0.8, 2.4, 2.4), cf * Kit.at(0, 1.2, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.RopeDark, "cylinder")
		round_part.call(coil, Vector3(0.2, 1.0, 1.0), cf * Kit.at(0, 1.65, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.WoodDark, "cylinder")

	# The anchor with its rope (2 rope)
	var anchor: Node3D = piece.call("Anchor", "Rope", 2)
	var anchor_cf := base * Kit.at(22, 0, -15) * Kit.angles(0, 0.5, 0)
	part.call(anchor, Vector3(0.8, 0.8, 7), anchor_cf * Kit.at(0, 0.4, 0), COLORS.Metal)
	part.call(anchor, Vector3(5, 0.6, 0.6), anchor_cf * Kit.at(0, 0.5, -3.2), COLORS.Metal)
	for side in [-1, 1]:
		part.call(anchor, Vector3(0.8, 0.8, 3.6), anchor_cf * Kit.at(side * 1.2, 0.4, 3.2) * Kit.angles(0, side * deg_to_rad(-50), 0), COLORS.Metal)
	set_main.call("Anchor", round_part.call(anchor, Vector3(1.1, 3.4, 3.4), anchor_cf * Kit.at(3.5, 0.55, -5) * Kit.angles(0, 0, PI / 2.0), COLORS.Rope, "cylinder"))
	part.call(anchor, Vector3(0.3, 0.3, 3.0), anchor_cf * Kit.at(1.6, 0.3, -4.3) * Kit.angles(0, deg_to_rad(-60), 0), COLORS.Rope)

	# A rope ladder lying in the sand (2 rope)
	var ladder: Node3D = piece.call("RopeLadder", "Rope", 2)
	var ladder_cf := base * Kit.at(-24, 0, -2) * Kit.angles(0, 0.2, 0)
	for side in [-1, 1]:
		var rail: MeshInstance3D = part.call(ladder, Vector3(0.35, 0.35, 9), ladder_cf * Kit.at(side * 1.1, 0.2, 0), COLORS.Rope)
		if side == 1:
			set_main.call("RopeLadder", rail)
	for i in 8:
		part.call(ladder, Vector3(2.4, 0.3, 0.45), ladder_cf * Kit.at(0, 0.25, -3.6 + i * 1.05), COLORS.WoodLight)

	# The ship's little rowboat, upside down (3 wood)
	var rowboat: Node3D = piece.call("Rowboat", "Wood", 3)
	var boat_cf := base * Kit.at(-24, 0, -15) * Kit.angles(0, 0.4, 0)
	set_main.call("Rowboat", part.call(rowboat, Vector3(3.4, 0.5, 7), boat_cf * Kit.at(0, 1.9, 0), COLORS.Wood))
	for side in [-1, 1]:
		part.call(rowboat, Vector3(0.4, 1.8, 7), boat_cf * Kit.at(side * 1.9, 1.0, 0) * Kit.angles(0, 0, side * deg_to_rad(-15)), COLORS.WoodLight)
	part.call(rowboat, Vector3(2.8, 1.6, 0.4), boat_cf * Kit.at(0, 1.0, -3.6), COLORS.WoodDark)
	part.call(rowboat, Vector3(2.8, 1.6, 0.4), boat_cf * Kit.at(0, 1.0, 3.6), COLORS.WoodDark)
	part.call(rowboat, Vector3(0.4, 0.4, 5), boat_cf * Kit.at(4, 0.2, 1) * Kit.angles(0, 0.3, 0), COLORS.WoodLight) # an oar

	# The ship's wheel, tipped over (2 wood)
	var wheel: Node3D = piece.call("ShipWheel", "Wood", 2)
	var wheel_cf := base * Kit.at(20, 1.2, 15) * Kit.angles(deg_to_rad(-20), 0.5, 0)
	set_main.call("ShipWheel", round_part.call(wheel, Vector3(1.2, 1.2, 1.2), wheel_cf, COLORS.WoodDark, "ball"))
	for i in 8:
		var a := i * TAU / 8.0
		part.call(wheel, Vector3(0.3, 0.3, 5.4), wheel_cf * Kit.angles(0, a, 0), COLORS.WoodLight)
		var m := a + PI / 8.0
		var r := 1.9
		part.call(wheel, Vector3(2.0 * r * tan(PI / 8.0) + 0.15, 0.45, 0.45), wheel_cf * Kit.at(sin(m) * r * cos(PI / 8.0), 0, cos(m) * r * cos(PI / 8.0)) * Kit.angles(0, m, 0), COLORS.Wood)

	# A treasure chest (2 wood)
	var chest: Node3D = piece.call("TreasureChest", "Wood", 2)
	var chest_cf := base * Kit.at(-16, 0, -19) * Kit.angles(0, -0.5, 0)
	set_main.call("TreasureChest", part.call(chest, Vector3(3.2, 1.8, 2.2), chest_cf * Kit.at(0, 0.9, 0), COLORS.Wood))
	round_part.call(chest, Vector3(3.2, 2.2, 2.2), chest_cf * Kit.at(0, 1.8, 0), COLORS.WoodDark, "cylinder")
	for x in [-1.1, 1.1]:
		part.call(chest, Vector3(0.3, 2.0, 2.3), chest_cf * Kit.at(x, 1.0, 0), COLORS.Gold)
	Kit.part(chest, Vector3(0.6, 0.7, 0.2), chest_cf * Kit.at(0, 1.6, -1.15), COLORS.Gold, {"glow": true, "solid": false})

	# The ship's flag, stuck in the sand (1 cloth)
	var flag: Node3D = piece.call("Flag", "Cloth", 1)
	var flag_cf := base * Kit.at(25, 0, 1) * Kit.angles(deg_to_rad(8), 0, deg_to_rad(-6))
	part.call(flag, Vector3(0.35, 7, 0.35), flag_cf * Kit.at(0, 3.5, 0), COLORS.WoodDark)
	set_main.call("Flag", part.call(flag, Vector3(0.15, 2.4, 3.4), flag_cf * Kit.at(0, 5.8, -1.8), COLORS.Flag))
	part.call(flag, Vector3(0.17, 0.6, 3.4), flag_cf * Kit.at(0, 5.8, -1.8), COLORS.Cloth)


# The pier and the little island ---------------------------------------------

## The shore's z at x (where the beach meets the sea). Used by the floating things.
static func coast_z(x: float) -> float:
	return _coast_z(x)


func _build_pier(parent: Node3D) -> void:
	var pier := Node3D.new()
	pier.name = "Pier"
	parent.add_child(pier)
	var x: float = PIER.x
	var shore := _coast_z(x)
	var start := shore - 10.0
	var end := shore + 5.0
	var deck_y := WATER_LEVEL + 1.4
	var length := end - start
	# Planks across, on two long beams, standing on posts
	var z := start
	var i := 0
	while z < end:
		Kit.part(pier, Vector3(6, 0.4, 1.3), Kit.at(x, deck_y, z + 0.7), COLORS.WoodLight if i % 2 == 0 else COLORS.Wood)
		z += 1.5
		i += 1
	for side in [-1, 1]:
		Kit.part(pier, Vector3(0.6, 0.5, length), Kit.at(x + side * 2.6, deck_y - 0.4, start + length / 2.0), COLORS.WoodDark, {"solid": false})
		for pz in [start + 2.0, start + length / 2.0, end - 0.5]:
			Kit.part(pier, Vector3(0.8, 6, 0.8), Kit.at(x + side * 2.6, deck_y - 2.5, pz), COLORS.WoodDark)
		Kit.part(pier, Vector3(0.8, 1.6, 0.8), Kit.at(x + side * 2.6, deck_y + 0.8, end - 0.5), COLORS.WoodDark) # mooring posts
	pier_stand = Vector3(x, deck_y + 0.5, end - 3.0)
	var raft_spot := Vector3(x, WATER_LEVEL - 0.3, end + 3.5)
	raft_home = Kit.look_at(raft_spot, Vector3(ISLE.x, raft_spot.y, ISLE.z))


## A little round island with palm trees, a dock, the parrot's trees and the
## leftovers of a small boat that washed up there (more things to take apart).
func _build_isle(parent: Node3D) -> void:
	var isle := Node3D.new()
	isle.name = "LittleIsland"
	parent.add_child(isle)
	var center := Vector3(ISLE.x, 0, ISLE.z)
	var top: float = ISLE.height
	var r0: float = ISLE.radius
	isle_center = center + Vector3(0, top, 0)

	# Ground: rings of points; flat in the middle, sandy around, sloping into the sea
	var rings := [[0.0, top], [10.0, top], [20.0, top], [r0 - 9.0, top - 1.6], [r0 - 3.0, WATER_LEVEL + 0.8], [r0 + 4.0, WATER_LEVEL - 1.5], [r0 + 22.0, -17.0]]
	var sides := 18
	var points := []
	for ring_index in rings.size():
		var ring := []
		var radius: float = rings[ring_index][0]
		var height: float = rings[ring_index][1]
		for k in sides:
			var a := k * TAU / sides
			var r := radius
			var h := height
			if ring_index >= 3:
				r += rng.randf_range(-2.0, 2.0)
				h += rng.randf_range(-0.4, 0.4)
			ring.append(center + Vector3(cos(a) * r, h, sin(a) * r))
		points.append(ring)
	var kit := Kit.new()
	for ring_index in rings.size() - 1:
		for k in sides:
			var a: Vector3 = points[ring_index][k]
			var b: Vector3 = points[ring_index][(k + 1) % sides]
			var c: Vector3 = points[ring_index + 1][(k + 1) % sides]
			var d: Vector3 = points[ring_index + 1][k]
			for t in [[a, b, c], [a, c, d]]:
				var middle: Vector3 = (t[0] + t[1] + t[2]) / 3.0
				var color: Color
				if middle.y < WATER_LEVEL - 0.4:
					color = _vary(COLORS.Seabed, 6)
				elif middle.y < top - 0.5 or ring_index >= 2:
					color = _vary(COLORS.Sand, 6)
				else:
					color = _vary(COLORS.Meadow.lerp(COLORS.MeadowDark, rng.randf_range(0, 0.6)), 6)
				kit.tri(t[0], t[1], t[2], Vector3.UP, color)
	var ground := kit.commit(isle, "Ground", false)
	var body := StaticBody3D.new()
	body.collision_layer = Kit.WORLD_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var trimesh := ground.mesh.create_trimesh_shape() as ConcavePolygonShape3D
	trimesh.backface_collision = true
	shape.shape = trimesh
	body.add_child(shape)
	ground.add_child(body)

	# Invisible walls in a ring, so you can't walk off into the sea
	for k in 20:
		var a := k * TAU / 20.0
		var p := center + Vector3(cos(a), 0, sin(a)) * (r0 - 1.0)
		var wall := StaticBody3D.new()
		wall.collision_layer = Kit.WALL_LAYER
		wall.collision_mask = 0
		wall.transform = Kit.look_at(p, center) * Kit.at(0, 20, 0)
		var wall_shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(13, 60, 2)
		wall_shape.shape = box
		wall.add_child(wall_shape)
		isle.add_child(wall)

	# The dock, on the side that faces the big island
	var toward_home := (Vector3(PIER.x, 0, _coast_z(PIER.x)) - center)
	toward_home.y = 0
	toward_home = toward_home.normalized()
	var dock_inner := center + toward_home * (r0 - 12.0)
	var dock_outer := center + toward_home * (r0 + 3.0)
	var dock_y := WATER_LEVEL + 2.2
	var dock_basis := Kit.look_at(Vector3(dock_inner.x, dock_y, dock_inner.z), Vector3(dock_outer.x, dock_y, dock_outer.z))
	var length := dock_inner.distance_to(dock_outer)
	var z := 0.0
	var plank := 0
	while z < length:
		Kit.part(isle, Vector3(6, 0.4, 1.3), dock_basis * Kit.at(0, 0, -z - 0.7), COLORS.WoodLight if plank % 2 == 0 else COLORS.Wood)
		z += 1.5
		plank += 1
	for side in [-1, 1]:
		for pz in [3.0, length - 0.5]:
			Kit.part(isle, Vector3(0.8, 6, 0.8), dock_basis * Kit.at(side * 2.6, -2.5, -pz), COLORS.WoodDark)
		Kit.part(isle, Vector3(0.8, 1.6, 0.8), dock_basis * Kit.at(side * 2.6, 0.8, -length + 0.5), COLORS.WoodDark)
	isle_stand = dock_basis * Vector3(0, 0.5, -9.0)
	var raft_spot := dock_basis * Vector3(0, WATER_LEVEL - 0.3 - dock_y, -length - 3.5)
	raft_away = Kit.look_at(raft_spot, Vector3(PIER.x, raft_spot.y, _coast_z(PIER.x)))

	# Palm trees; the parrot sits at the top of the first three
	var palm_spots := [Vector3(-13, 0, -2), Vector3(12, 0, 9), Vector3(2, 0, 17), Vector3(-17, 0, 14), Vector3(18, 0, -10)]
	for i in palm_spots.size():
		var base: Vector3 = center + palm_spots[i] + Vector3(0, top - 0.3, 0)
		var perch := _palm(isle, base, 8.0 + (i % 3) * 1.5, rng.randf_range(0, TAU))
		if i < 3:
			parrot_perches.append(perch)

	# An old stump by the path: where the parrot lands when it's tired of flying
	var stump := center + Vector3(-11, top, -13)
	Kit.part(isle, Vector3(1.4, 2.0, 2.0), Transform3D(Basis(), stump + Vector3(0, 0.7, 0)) * Kit.angles(0, 0, PI / 2.0), COLORS.Trunk, {"shape": "cylinder"})
	Kit.part(isle, Vector3(0.1, 1.6, 1.6), Transform3D(Basis(), stump + Vector3(0, 1.42, 0)) * Kit.angles(0, 0, PI / 2.0), COLORS.WoodLight, {"shape": "cylinder", "solid": false})
	parrot_perches.append(stump + Vector3(0, 1.5, 0))

	# Leftovers of a small boat, and what was in it
	var folder := Node3D.new()
	folder.name = "IsleLoot"
	isle.add_child(folder)
	var entries := []
	var piece := func(name: String, material: String, amount: int) -> Node3D:
		var node := Node3D.new()
		node.name = name
		folder.add_child(node)
		var entry := {"id": "Isle_" + name, "name": name, "material": material, "amount": amount, "node": node, "main": null}
		entries.append(entry)
		wreck_pieces.append(entry)
		return node
	var ground_at := func(x: float, zz: float) -> Transform3D:
		return Kit.at(center.x + x, top, center.z + zz)

	# The boat, on its side (4 wood)
	var boat: Node3D = piece.call("Boat", "Wood", 4)
	var boat_cf: Transform3D = ground_at.call(6, -4) * Kit.angles(0, 0.9, 0.5)
	entries[-1].main = Kit.part(boat, Vector3(3.6, 0.5, 8), boat_cf * Kit.at(0, 0.8, 0), COLORS.Wood)
	for side in [-1, 1]:
		Kit.part(boat, Vector3(0.4, 2, 8), boat_cf * Kit.at(side * 2, 1.8, 0), COLORS.WoodLight)
	Kit.part(boat, Vector3(3.6, 2, 0.4), boat_cf * Kit.at(0, 1.8, 3.9), COLORS.WoodDark)

	# A pile of sails (3 cloth)
	var sails: Node3D = piece.call("SailPile", "Cloth", 3)
	var sails_cf: Transform3D = ground_at.call(-6, 6) * Kit.angles(0, 0.4, 0)
	entries[-1].main = Kit.part(sails, Vector3(4.5, 1.2, 3.5), sails_cf * Kit.at(0, 0.6, 0), COLORS.Cloth)
	Kit.part(sails, Vector3(3.5, 1.0, 2.6), sails_cf * Kit.at(0.3, 1.5, 0.2) * Kit.angles(0, 0.5, 0), COLORS.Cloth.darkened(0.06))
	Kit.part(sails, Vector3(4.6, 0.3, 0.5), sails_cf * Kit.at(0, 1.25, 0), COLORS.Flag)

	# A crate full of rope (3 rope)
	var ropes: Node3D = piece.call("RopeCrate", "Rope", 3)
	var ropes_cf: Transform3D = ground_at.call(6, -14) * Kit.angles(0, -0.3, 0)
	Kit.part(ropes, Vector3(3.4, 2, 3.4), ropes_cf * Kit.at(0, 1, 0), COLORS.WoodLight)
	entries[-1].main = Kit.part(ropes, Vector3(0.8, 2.8, 2.8), ropes_cf * Kit.at(0, 2.3, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.Rope, {"shape": "cylinder"})
	Kit.part(ropes, Vector3(0.6, 2.2, 2.2), ropes_cf * Kit.at(0, 2.9, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.RopeDark, {"shape": "cylinder"})

	# A chest of glass bottles (3 glass)
	var glass: Node3D = piece.call("GlassChest", "Glass", 3)
	var glass_cf: Transform3D = ground_at.call(12, 2) * Kit.angles(0, -0.6, 0)
	Kit.part(glass, Vector3(3.2, 1.8, 2.2), glass_cf * Kit.at(0, 0.9, 0), COLORS.Wood)
	for x in [-1.1, 1.1]:
		Kit.part(glass, Vector3(0.3, 1.85, 2.3), glass_cf * Kit.at(x, 0.92, 0), COLORS.Gold)
	for bx in [-0.8, 0.0, 0.8]:
		var bottle := Kit.part(glass, Vector3(1.4, 0.6, 0.6), glass_cf * Kit.at(bx, 2.3, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.Glass, {"shape": "cylinder", "glow": true})
		if entries[-1].main == null:
			entries[-1].main = bottle

	# Two barrels (2 wood)
	var barrels: Node3D = piece.call("Barrels", "Wood", 2)
	var barrels_cf: Transform3D = ground_at.call(-12, -10)
	entries[-1].main = Kit.part(barrels, Vector3(3, 2.4, 2.4), barrels_cf * Kit.at(0, 1.5, 0) * Kit.angles(0, 0, PI / 2.0), COLORS.Wood, {"shape": "cylinder"})
	Kit.part(barrels, Vector3(2.4, 2.4, 2.4), barrels_cf * Kit.at(2.2, 1.2, 1.5) * Kit.angles(PI / 2.0, 0, 0), COLORS.WoodLight, {"shape": "cylinder"})

	for entry in entries:
		var node: Node3D = entry.node
		var middle: Vector3 = entry.main.position
		node.position = middle
		for child in node.get_children():
			(child as Node3D).position -= middle


## A leaning palm tree. Returns the spot at the top where a parrot can sit.
func _palm(parent: Node3D, base: Vector3, height: float, turn: float) -> Vector3:
	var lean := Vector3(cos(turn), 0, sin(turn)) * 1.6
	var trunk: Color = COLORS.Trunk.lightened(0.15)
	var segments := 5
	var previous := base
	for i in segments:
		var t := float(i + 1) / segments
		var next := base + Vector3(0, height * t, 0) + lean * t * t
		var up := (next - previous).normalized()
		var side := up.cross(Vector3.FORWARD).normalized()
		var xf := Transform3D(Basis(side, up, side.cross(up)), (previous + next) / 2.0)
		Kit.part(parent, Vector3(1.0 - t * 0.3, previous.distance_to(next) + 0.3, 1.0 - t * 0.3), xf, trunk if i % 2 == 0 else trunk.darkened(0.15), {"solid": i < 2})
		previous = next
	var crown := previous
	var leaves := Kit.new()
	for k in 7:
		var a := turn + k * TAU / 7.0
		var out := Vector3(cos(a), 0, sin(a))
		var tip := crown + out * 5.0 + Vector3(0, -2.2, 0)
		var mid := crown + out * 2.6 + Vector3(0, 0.6, 0)
		var across := out.cross(Vector3.UP) * 0.9
		var color: Color = COLORS.Pine if k % 2 == 0 else COLORS.MeadowDark
		leaves.tri(crown, mid + across, mid - across, Vector3.UP, color)
		leaves.tri(mid + across, tip, mid - across, Vector3.UP, color)
		leaves.tri(crown, mid - across, mid + across, Vector3.DOWN, color.darkened(0.2))
		leaves.tri(mid - across, tip, mid + across, Vector3.DOWN, color.darkened(0.2))
	leaves.commit(parent, "PalmLeaves", true)
	for k in 3:
		var a := turn + k * TAU / 3.0 + 0.5
		Kit.part(parent, Vector3(0.7, 0.7, 0.7), Transform3D(Basis(), crown + Vector3(cos(a) * 0.6, -0.5, sin(a) * 0.6)), Color8(120, 86, 52), {"solid": false, "shape": "ball"})
	return crown + Vector3(0, 0.6, 0)


# Sun, sky and mist --------------------------------------------------------------

func _build_sky_and_light(root: Node3D) -> void:
	sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color8(150, 206, 214)
	sky_material.sky_horizon_color = Color8(236, 226, 206)
	sky_material.ground_horizon_color = Color8(214, 226, 206)
	sky_material.ground_bottom_color = Color8(122, 190, 186)
	sky_material.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color8(208, 226, 200)
	env.fog_density = 0.0022
	env.fog_aerial_perspective = 0.4
	env.fog_sky_affect = 0.15
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.05
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.04

	environment = env
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)

	# A soft afternoon sun
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color8(255, 238, 214)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 180.0
	sun.rotation = Vector3(deg_to_rad(-42), deg_to_rad(-35), 0)
	root.add_child(sun)
