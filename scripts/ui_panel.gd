class_name UiPanel
extends PanelContainer
## Properties panel (right side): file, view mode, rotation, animation, skeleton.

signal open_requested
signal view_mode_changed(mode: int)
signal point_size_changed(size: float)
signal rotation_changed(degrees: Vector3)
signal rotation_reset
signal bones_toggled(on: bool)
signal grid_toggled(on: bool)
signal play_requested(anim: StringName)
signal stop_requested
signal loop_toggled(on: bool)

const MODE_NAMES: Array[String] = ["Textured", "Solid", "Wireframe", "Solid+Wire", "Points"]
const AXIS_NAMES: Array[String] = ["X", "Y", "Z"]
const PANEL_WIDTH := 300.0

var mode_select := OptionButton.new()
var animation_section := VBoxContainer.new()
var anim_select := OptionButton.new()
var loop_check := CheckBox.new()
var bones_check := CheckBox.new()
var grid_check := CheckBox.new()
var status_label := Label.new()
var file_label := Label.new()

var axis_sliders: Array[HSlider] = []
var _axis_spins: Array[SpinBox] = []


func _init() -> void:
	custom_minimum_size.x = PANEL_WIDTH
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	_build_file(box)
	_build_view(box)
	_build_rotation(box)
	_build_animation(box)
	_build_skeleton(box)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)
	set_animations([])
	set_has_skeleton(false)


## Fill the animation dropdown; an empty list hides the animation section.
func set_animations(names: Array) -> void:
	anim_select.clear()
	for n in names: anim_select.add_item(String(n))
	animation_section.visible = not names.is_empty()


## Names currently listed in the animation dropdown.
func get_animation_names() -> Array:
	var out: Array = []
	for i in anim_select.item_count: out.append(StringName(anim_select.get_item_text(i)))
	return out


## Enable the bones checkbox only when the model has a skeleton.
func set_has_skeleton(value: bool) -> void:
	bones_check.disabled = not value
	if not value: bones_check.button_pressed = false


## Show a message in the status label.
func set_status(text: String) -> void:
	status_label.text = text


## Show the loaded file name.
func set_file_name(text: String) -> void:
	file_label.text = text


## Update rotation widgets without emitting signals.
func show_rotation(degrees: Vector3) -> void:
	for i in 3:
		axis_sliders[i].set_value_no_signal(degrees[i])
		_axis_spins[i].set_value_no_signal(degrees[i])


## Open button, file label.
func _build_file(box: VBoxContainer) -> void:
	var open := Button.new()
	open.text = "Open GLB..."
	open.pressed.connect(func(): open_requested.emit())
	box.add_child(open)
	file_label.text = "No file loaded (drop a GLB here)"
	file_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(file_label)
	box.add_child(HSeparator.new())


## View mode dropdown and point size slider.
func _build_view(box: VBoxContainer) -> void:
	box.add_child(_title("View"))
	for n in MODE_NAMES: mode_select.add_item(n)
	mode_select.item_selected.connect(func(i: int): view_mode_changed.emit(i))
	box.add_child(mode_select)
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "Point size"
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 1.0
	slider.max_value = 20.0
	slider.value = 3.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(v: float): point_size_changed.emit(v))
	row.add_child(slider)
	box.add_child(row)
	grid_check.text = "Show grid"
	grid_check.button_pressed = true
	grid_check.toggled.connect(func(on: bool): grid_toggled.emit(on))
	box.add_child(grid_check)
	box.add_child(HSeparator.new())


## Rotation sliders and numeric fields for X, Y, Z (degrees).
func _build_rotation(box: VBoxContainer) -> void:
	box.add_child(_title("Rotation (degrees)"))
	for i in 3:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = AXIS_NAMES[i]
		row.add_child(label)
		var slider := HSlider.new()
		slider.min_value = -180.0
		slider.max_value = 180.0
		slider.step = 0.1
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)
		var spin := SpinBox.new()
		spin.min_value = -180.0
		spin.max_value = 180.0
		spin.step = 0.1
		row.add_child(spin)
		slider.value_changed.connect(func(v: float): _on_axis_changed(i, v))
		spin.value_changed.connect(func(v: float): _on_axis_changed(i, v))
		axis_sliders.append(slider)
		_axis_spins.append(spin)
		box.add_child(row)
	var reset := Button.new()
	reset.text = "Reset rotation"
	reset.pressed.connect(func():
		show_rotation(Vector3.ZERO)
		rotation_reset.emit())
	box.add_child(reset)
	box.add_child(HSeparator.new())


## Animation dropdown, play/stop buttons and loop checkbox.
func _build_animation(box: VBoxContainer) -> void:
	animation_section.add_child(_title("Animation"))
	animation_section.add_child(anim_select)
	var row := HBoxContainer.new()
	var play := Button.new()
	play.text = "Play"
	play.pressed.connect(func():
		if anim_select.selected >= 0: play_requested.emit(StringName(anim_select.get_item_text(anim_select.selected))))
	row.add_child(play)
	var stop := Button.new()
	stop.text = "Stop"
	stop.pressed.connect(func(): stop_requested.emit())
	row.add_child(stop)
	animation_section.add_child(row)
	loop_check.text = "Loop"
	loop_check.toggled.connect(func(on: bool): loop_toggled.emit(on))
	animation_section.add_child(loop_check)
	animation_section.add_child(HSeparator.new())
	box.add_child(animation_section)


## Skeleton visibility checkbox.
func _build_skeleton(box: VBoxContainer) -> void:
	box.add_child(_title("Skeleton"))
	bones_check.text = "Show bones"
	bones_check.toggled.connect(func(on: bool): bones_toggled.emit(on))
	box.add_child(bones_check)


## Emit rotation_changed with the current slider values after one axis changed.
func _on_axis_changed(axis: int, value: float) -> void:
	axis_sliders[axis].set_value_no_signal(value)
	_axis_spins[axis].set_value_no_signal(value)
	rotation_changed.emit(Vector3(axis_sliders[0].value, axis_sliders[1].value, axis_sliders[2].value))


## Section title label.
func _title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 16)
	return label
