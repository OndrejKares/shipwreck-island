extends RefCounted
## All the numbers and names the game uses live here, so balancing the game
## never means hunting through the other scripts.
## (Same values as src/shared/Config.luau in the Roblox version.)
##
## Distances are in "studs" like in Roblox: the player is about 5 units tall.

# Raw materials. Color and size are used for the little blocks you carry.
static var MATERIALS := {
	"Wood": {"color": Color8(150, 105, 65), "size": Vector3(3, 0.6, 1)},
	"Cloth": {"color": Color8(235, 225, 200), "size": Vector3(1.6, 0.6, 1.6)},
}

# Taking wreck pieces apart.
# Hold time in seconds = BASE_HOLD_TIME + HOLD_TIME_PER_ITEM * amount,
# so bigger pieces take longer.
const BASE_HOLD_TIME := 0.8
const HOLD_TIME_PER_ITEM := 0.3
const DISMANTLE_DISTANCE := 10.0

# Carrying
const PICKUP_DISTANCE := 8.0

# What each building costs.
static var RECIPES := {
	"SmallHouse": {
		"display_name": "Small house",
		"needs": {"Wood": 10, "Cloth": 2},
	},
}

const BUILD_DISTANCE := 12.0
const HOUSE_HEIGHT := 7.0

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
