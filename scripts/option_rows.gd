class_name OptionRows
extends RefCounted
## Small helpers to build labeled option rows.

const SLIDER_WIDTH := 120.0
const VALUE_WIDTH := 32.0


## Add a row with a label on the left and a control on the right.
static func add(parent: Container, text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(control)
	parent.add_child(row)
	return row


## Add a 0..100 slider row that also shows its value.
static func add_slider(parent: Container, text: String, slider: HSlider, value: float) -> void:
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = value
	slider.custom_minimum_size.x = SLIDER_WIDTH
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var number := Label.new()
	number.custom_minimum_size.x = VALUE_WIDTH
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number.text = str(int(value))
	slider.value_changed.connect(func(v: float): number.text = str(int(v)))
	add(parent, text, slider).add_child(number)


## Add a whole-number SpinBox row.
static func add_spin(parent: Container, text: String, spin: SpinBox, min_value: int, max_value: int, value: int) -> void:
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = 1
	spin.rounded = true
	spin.value = value
	add(parent, text, spin)
