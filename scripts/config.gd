extends RefCounted
## All the numbers and names the game uses live here, so balancing the game
## never means hunting through the other scripts.
##
## Distances are in "studs" like in Roblox: the player is about 5 units tall.

# Raw materials. Color and size are used for the little blocks you carry.
# Keep this list short and the colors very different, so a small child can
# tell them apart without reading: brown plank, white bundle, yellow rope, blue glass.
static var MATERIALS := {
	"Wood": {"color": Color8(150, 105, 65), "size": Vector3(3, 0.6, 1)},
	"Cloth": {"color": Color8(235, 225, 200), "size": Vector3(1.6, 0.6, 1.6)},
	"Rope": {"color": Color8(222, 178, 84), "size": Vector3(1.8, 0.8, 1.8)},
	"Glass": {"color": Color8(140, 210, 240), "size": Vector3(1.6, 0.4, 1.6)},
}

# Taking wreck pieces apart.
# Hold time in seconds = BASE_HOLD_TIME + HOLD_TIME_PER_ITEM * amount,
# so bigger pieces take longer.
const BASE_HOLD_TIME := 0.8
const HOLD_TIME_PER_ITEM := 0.3
const DISMANTLE_DISTANCE := 10.0

# Carrying
const PICKUP_DISTANCE := 8.0

# The houses. Each one is built in steps (stages), in order: a site only takes
# what the current step needs, and every thing you bring adds a visible part.
# The numbers can be changed freely; the house shapes are in build_site.gd
# ("model") and spread their parts over however many things a step needs.
static var RECIPES := {
	"SailTent": {
		"display_name": "Sail tent",
		"model": "tent",
		"stages": [
			{"name": "Poles", "needs": {"Wood": 3}},
			{"name": "Ropes", "needs": {"Rope": 2}},
			{"name": "Sail roof", "needs": {"Cloth": 4}},
			{"name": "Lantern", "needs": {"Glass": 1}},
		],
	},
	"LogCabin": {
		"display_name": "Log cabin",
		"model": "cabin",
		"stages": [
			{"name": "Floor", "needs": {"Wood": 3}},
			{"name": "Walls and windows", "needs": {"Wood": 6, "Glass": 2}},
			{"name": "Roof", "needs": {"Wood": 4}},
		],
	},
	"LookoutTower": {
		"display_name": "Lookout tower",
		"model": "tower",
		"stages": [
			{"name": "Legs", "needs": {"Wood": 4}},
			{"name": "Floor and ladder", "needs": {"Wood": 3, "Rope": 2}},
			{"name": "Little room", "needs": {"Wood": 4, "Glass": 2}},
			{"name": "Roof and flag", "needs": {"Cloth": 3}},
		],
	},
}

# The workshop is built like a house (on its own site near the camp), but no
# one moves in: once it stands, you make tools at its workbench.
static var WORKSHOP_RECIPE := {
	"display_name": "Workshop",
	"model": "workshop",
	"stages": [
		{"name": "Workbench", "needs": {"Wood": 3}},
		{"name": "Posts", "needs": {"Wood": 2}},
		{"name": "Roof", "needs": {"Wood": 2, "Rope": 1}},
	],
}

# Tools you make at the workshop, in the order the workbench offers them.
# "houses": how many crew houses must stand before the tool can be made.
# Its picture waits as a dark shadow on the picture board until then.
const TOOL_ORDER := ["Wheelbarrow", "Hammer", "Magnet", "FishingRod", "Raft"]
static var TOOLS := {
	"Wheelbarrow": {"display_name": "Wheelbarrow", "houses": 1, "needs": {"Wood": 3, "Rope": 1}},
	"Hammer": {"display_name": "Hammer", "houses": 1, "needs": {"Wood": 2}},
	"Magnet": {"display_name": "Magnet", "houses": 2, "needs": {"Glass": 1, "Rope": 1}},
	"FishingRod": {"display_name": "Fishing rod", "houses": 2, "needs": {"Wood": 1, "Rope": 2}},
	"Raft": {"display_name": "Raft", "houses": 3, "needs": {"Wood": 6, "Rope": 2, "Cloth": 2}},
}

const WHEELBARROW_CAPACITY := 3 # things you can carry with the wheelbarrow (1 without)
const HAMMER_COUNTS := 2 # with the hammer, each thing you bring counts this many times
const MAGNET_RANGE := 16.0 # loose things this close fly to you
const FISHING_RANGE := 45.0 # how far out the fishing rod reaches
const RAFT_SAIL_SECONDS := 7.0

# Things floating in the sea. They drift slowly to the beach, or you can hook
# them with the fishing rod. Each one holds a few materials (picked at random).
const SEA_LOOT_MAX := 5
const SEA_LOOT_EVERY := 20.0 # seconds between new floating things
const SEA_LOOT_DRIFT_SPEED := 0.45
const SEA_LOOT := [
	{"kind": "barrel", "contents": ["Wood", "Wood"]},
	{"kind": "crate", "contents": ["Wood", "Rope"]},
	{"kind": "crate", "contents": ["Wood", "Glass"]},
	{"kind": "bundle", "contents": ["Cloth", "Rope"]},
	{"kind": "barrel", "contents": ["Wood", "Cloth"]},
]

# The parrot lives on the little island. It flies off a few times before it
# lets you catch it, then it helps: now and then it flies off and brings
# something back.
const PARROT_ESCAPES := 3 # how many times it flies to another tree first
const PARROT_SCARE_DISTANCE := 11.0
const PARROT_TRIP_EVERY := 45.0
const PARROT_GIFTS := ["Wood", "Wood", "Cloth", "Rope", "Glass"]

# Furniture you make at the workbench (once a house stands) and carry into
# the houses. The workbench takes turns: a tool, then a piece of furniture,
# and so on. "size" is how big the finished piece is (loose or carried, it
# shrinks to FURNITURE_CARRY_SCALE so it fits in your hands).
static var FURNITURE := {
	"Bed": {"display_name": "Bed", "needs": {"Wood": 2, "Cloth": 1}, "size": Vector3(2.4, 2.0, 4.4), "color": Color8(212, 95, 74)},
	"Hammock": {"display_name": "Hammock", "needs": {"Rope": 1, "Cloth": 1}, "size": Vector3(2.0, 3.2, 5.0), "color": Color8(235, 225, 200)},
	"Table": {"display_name": "Table", "needs": {"Wood": 2}, "size": Vector3(3.2, 2.4, 2.4), "color": Color8(176, 124, 78)},
	"Chair": {"display_name": "Chair", "needs": {"Wood": 1}, "size": Vector3(1.6, 2.8, 1.6), "color": Color8(196, 148, 98)},
	"Lamp": {"display_name": "Lamp", "needs": {"Glass": 1, "Wood": 1}, "size": Vector3(1.2, 3.6, 1.2), "color": Color8(255, 231, 168)},
	"Chest": {"display_name": "Sea chest", "needs": {"Wood": 2, "Rope": 1}, "size": Vector3(2.6, 1.8, 1.8), "color": Color8(138, 92, 58)},
	"Telescope": {"display_name": "Telescope", "needs": {"Glass": 1, "Wood": 1}, "size": Vector3(1.6, 3.4, 3.2), "color": Color8(240, 196, 80)},
}
const FURNITURE_CARRY_SCALE := 0.6

# What goes into each house, in the order the workbench makes it.
const HOUSE_FURNITURE := {
	"SailTent": ["Hammock", "Chair", "Chest"],
	"LogCabin": ["Bed", "Table", "Chair", "Lamp"],
	"LookoutTower": ["Bed", "Telescope", "Chair"],
}

# A day on the island, in seconds. The crew get up in the morning, go out
# (campfire, village square, workshop, beach, visiting), come home in the
# evening and sleep at night (in a bed, once you brought one).
const DAY_SECONDS := 300.0
const NEW_DAY_TIME := 0.12 # where the clock starts on a new island


## The part of the day for a clock time from 0 to 1.
static func day_phase(t: float) -> String:
	if t < 0.05:
		return "morning"
	if t < 0.62:
		return "day"
	if t < 0.8:
		return "evening"
	return "night"


# Which house goes on which build site (Site1, Site2, Site3, in the order of
# BUILD_SITES in island_builder.gd). Site1 is closest to the beach, so it gets
# the quickest house.
const SITE_HOUSES := ["SailTent", "LogCabin", "LookoutTower"]

const BUILD_DISTANCE := 12.0

# Crew. Add a name for every extra build site you add.
const CREW_NAMES := ["Barnaby", "Mira", "Pip"]
const CREW_WALK_SPEED := 10.0
const STAND_IN_FRONT_OF_HOUSE := 4.0 # how far in front of the door a sailor stops

# Player
const WALK_SPEED := 16.0
const JUMP_SPEED := 32.0
const GRAVITY := 110.0

# Saving. The file lives in %APPDATA%\ShipwreckIsland\save.json on Windows.
const SAVE_FILE := "user://save.json"
const AUTOSAVE_SECONDS := 60.0
