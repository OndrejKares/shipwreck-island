extends RefCounted
## Saves and loads the island to a small JSON file on this computer:
## which wreck pieces are gone, what each build site has, who lives where,
## items lying around, the tools you made, whether you caught the parrot,
## the furniture in each house and the time of day.
##
## On Windows the file is %APPDATA%\ShipwreckIsland\save.json.
## Delete that file (or use "Start a new island" in the Esc menu) to start over.

const Config = preload("res://scripts/config.gd")

# 2: houses are built in steps and differ per site (version 1 saves still load)
# 3: the workshop, its tools and the parrot (version 2 saves still load)
# 4: furniture in the houses, what the workbench is making, and the time of day
#    (version 3 saves still load: the houses start empty)
const SAVE_VERSION := 4


## Returns the saved island, or an empty Dictionary for a new island.
static func load_data() -> Dictionary:
	if not FileAccess.file_exists(Config.SAVE_FILE):
		return {}
	var text := FileAccess.get_file_as_string(Config.SAVE_FILE)
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		# Broken file: keep a copy so nothing is lost, and start fresh
		push_warning("Save file could not be read; starting a new island. A copy is in save.broken.json")
		DirAccess.copy_absolute(ProjectSettings.globalize_path(Config.SAVE_FILE),
			ProjectSettings.globalize_path("user://save.broken.json"))
		return {}
	return data


static func save_data(data: Dictionary) -> void:
	data["version"] = SAVE_VERSION
	# Write to a temporary file first, so a crash mid-save can't break the old save
	var temp_path := Config.SAVE_FILE + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	var dir := DirAccess.open("user://")
	if dir.file_exists(Config.SAVE_FILE.get_file()):
		dir.remove(Config.SAVE_FILE.get_file())
	dir.rename(temp_path.get_file(), Config.SAVE_FILE.get_file())


static func delete_save() -> void:
	var dir := DirAccess.open("user://")
	if dir and dir.file_exists(Config.SAVE_FILE.get_file()):
		dir.remove(Config.SAVE_FILE.get_file())
