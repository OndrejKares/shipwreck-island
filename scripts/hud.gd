extends CanvasLayer
## The on-screen UI: what you can do, what you're carrying, short messages,
## the houses counter, the help line, and the Esc menu.

signal drop_pressed
signal new_island_confirmed
signal quit_pressed

const Config = preload("res://scripts/config.gd")

const TEXT := Color8(245, 240, 225)
const PANEL := Color(0.157, 0.196, 0.176, 0.78)

var _prompt_panel: PanelContainer
var _prompt_label: Label
var _prompt_bar: ProgressBar
var _carry_panel: PanelContainer
var _carry_label: Label
var _carry_swatch: ColorRect
var _message_panel: PanelContainer
var _message_label: Label
var _message_count := 0
var _houses_label: Label
var _houses_text := ""
var _tools_text := ""
var _help_label: Label
var _menu: Control
var _new_button: Button
var _new_armed := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # the Esc menu works while the game is paused

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top: messages ("Your hands are full", ...)
	_message_panel = _panel(root)
	_message_label = _label(_message_panel, 24)
	_place(_message_panel, Control.PRESET_CENTER_TOP, Vector2(0, 40))
	_message_panel.visible = false

	# Bottom middle: what you can do here ("E  Take apart: 3 Wood")
	_prompt_panel = _panel(root)
	var prompt_box := VBoxContainer.new()
	prompt_box.add_theme_constant_override("separation", 8)
	_prompt_panel.add_child(prompt_box)
	_prompt_label = _label(prompt_box, 28)
	_prompt_bar = ProgressBar.new()
	_prompt_bar.custom_minimum_size = Vector2(320, 18)
	_prompt_bar.show_percentage = false
	_prompt_bar.max_value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color8(255, 231, 168)
	fill.set_corner_radius_all(6)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.15)
	back.set_corner_radius_all(6)
	_prompt_bar.add_theme_stylebox_override("fill", fill)
	_prompt_bar.add_theme_stylebox_override("background", back)
	prompt_box.add_child(_prompt_bar)
	_place(_prompt_panel, Control.PRESET_CENTER_BOTTOM, Vector2(0, -170))
	_prompt_panel.visible = false

	# Bottom: what you're carrying, with a Drop button
	_carry_panel = _panel(root)
	var carry_row := HBoxContainer.new()
	carry_row.add_theme_constant_override("separation", 18)
	_carry_panel.add_child(carry_row)
	_carry_swatch = ColorRect.new()
	_carry_swatch.custom_minimum_size = Vector2(36, 36)
	_carry_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	carry_row.add_child(_carry_swatch)
	_carry_label = _label(carry_row, 26)
	var drop_button := _button(carry_row, "Drop (G)")
	drop_button.pressed.connect(func(): drop_pressed.emit())
	_place(_carry_panel, Control.PRESET_CENTER_BOTTOM, Vector2(0, -60))
	_carry_panel.visible = false

	# Top right: houses built
	var houses_panel := _panel(root)
	_houses_label = _label(houses_panel, 24)
	_place(houses_panel, Control.PRESET_TOP_RIGHT, Vector2(-20, 20))

	# Top left: controls
	var help_panel := _panel(root)
	_help_label = _label(help_panel, 18)
	_help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_help_label.text = "Walk: WASD or arrows   Jump: Space\nUse: E (hold to take apart)   Drop: G\nTurn camera: drag the mouse   Zoom: wheel\nMenu: Esc   Hide this: F1"
	_place(help_panel, Control.PRESET_TOP_LEFT, Vector2(20, 20))

	_build_menu(root)


# Small UI helpers -------------------------------------------------------------

func _panel(parent: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(14)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _label(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label


func _button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 24)
	button.custom_minimum_size = Vector2(150, 48)
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	return button


## Anchors a panel to a screen corner/edge, with an offset, growing the right way.
func _place(control: Control, preset: Control.LayoutPreset, offset: Vector2) -> void:
	control.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	match preset:
		Control.PRESET_CENTER_TOP, Control.PRESET_CENTER_BOTTOM:
			control.grow_horizontal = Control.GROW_DIRECTION_BOTH
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN if preset == Control.PRESET_CENTER_BOTTOM else Control.GROW_DIRECTION_END
	if preset == Control.PRESET_TOP_RIGHT:
		control.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	control.position += offset


func _build_menu(root: Control) -> void:
	_menu = ColorRect.new()
	(_menu as ColorRect).color = Color(0.1, 0.14, 0.13, 0.55)
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	root.add_child(_menu)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var panel := _panel(center)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := _label(box, 36)
	title.text = "Shipwreck Island"

	var keep := _button(box, "Keep playing")
	keep.custom_minimum_size = Vector2(340, 60)
	keep.pressed.connect(close_menu)
	_new_button = _button(box, "Start a new island")
	_new_button.custom_minimum_size = Vector2(340, 60)
	_new_button.pressed.connect(_on_new_pressed)
	var quit := _button(box, "Save and quit")
	quit.custom_minimum_size = Vector2(340, 60)
	quit.pressed.connect(func(): quit_pressed.emit())


func _on_new_pressed() -> void:
	if not _new_armed:
		_new_armed = true
		_new_button.text = "Sure? Click again"
		return
	new_island_confirmed.emit()


func open_menu() -> void:
	_new_armed = false
	_new_button.text = "Start a new island"
	_menu.visible = true
	get_tree().paused = true


func close_menu() -> void:
	_menu.visible = false
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		if _menu.visible:
			close_menu()
		else:
			open_menu()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_help"):
		_help_label.get_parent().visible = not _help_label.get_parent().visible
	elif event.is_action_pressed("fullscreen"):
		var window := get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN


# What the game calls ----------------------------------------------------------

## Shows what you can do here. progress: 0..1 for hold actions, or -1 to hide the bar.
func show_prompt(text: String, progress: float) -> void:
	_prompt_label.text = text
	_prompt_bar.visible = progress >= 0.0
	_prompt_bar.value = maxf(progress, 0.0)
	_prompt_panel.visible = true


func hide_prompt() -> void:
	_prompt_panel.visible = false


## materials: what you carry, the top one last.
func set_carrying(materials: Array) -> void:
	_carry_panel.visible = not materials.is_empty()
	_carry_label.text = "Carrying: %s" % ", ".join(PackedStringArray(materials))
	if not materials.is_empty() and Config.MATERIALS.has(materials[-1]):
		_carry_swatch.color = Config.MATERIALS[materials[-1]].color
	elif not materials.is_empty() and Config.FURNITURE.has(materials[-1]):
		_carry_swatch.color = Config.FURNITURE[materials[-1]].color


func set_houses(built: int, total: int) -> void:
	_houses_text = "Houses  %d / %d" % [built, total]
	_houses_label.text = _houses_text + _tools_text


func set_tools(have: int, total: int) -> void:
	_tools_text = "\nTools  %d / %d" % [have, total]
	_houses_label.text = _houses_text + _tools_text


## A short message at the top of the screen for a few seconds.
func notify(text: String, seconds := 3.5) -> void:
	_message_count += 1
	var this_message := _message_count
	_message_label.text = text
	_message_panel.visible = true
	await get_tree().create_timer(seconds).timeout
	# Only hide it if no newer message replaced it
	if _message_count == this_message:
		_message_panel.visible = false
