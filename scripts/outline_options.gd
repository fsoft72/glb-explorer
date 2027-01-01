class_name OutlineOptions
extends VBoxContainer
## Outline section of the 2D Export tab. Writes the user's choices into an ArtistSettings.

signal changed

const INNER_NAMES: Array[String] = ["None", "Overlaps", "All shapes"] ## Same order as ArtistSettings.Inner.
const COLOR_NAMES: Array[String] = ["Tinted", "Black", "Custom"] ## Same order as ArtistSettings.ColorMode.

var outer_check := CheckBox.new()
var thickness_spin := SpinBox.new()
var inner_select := OptionButton.new()
var sensitivity_slider := HSlider.new()
var strength_slider := HSlider.new()
var color_select := OptionButton.new()
var color_button := ColorPickerButton.new()
var darkness_slider := HSlider.new()
var lit_check := CheckBox.new()

var _settings: ArtistSettings
var _is_direct := false
var _size := FrameRenderer.FRAME_SIZE


func _init(settings: ArtistSettings) -> void:
	_settings = settings
	var title := Label.new()
	title.text = "Outline"
	add_child(title)
	outer_check.text = "Outer line"
	outer_check.button_pressed = settings.outer
	add_child(outer_check)
	OptionRows.add_spin(self, "Outer thickness (px)", thickness_spin, 1, ArtistSettings.MAX_THICKNESS, settings.thickness)
	for text in INNER_NAMES: inner_select.add_item(text)
	OptionRows.add(self, "Inner lines", inner_select)
	OptionRows.add_slider(self, "Inner line sensitivity", sensitivity_slider, settings.line_sensitivity * 100.0)
	OptionRows.add_slider(self, "Inner line strength", strength_slider, settings.line_strength * 100.0)
	for text in COLOR_NAMES: color_select.add_item(text)
	color_select.select(settings.color_mode)
	OptionRows.add(self, "Color", color_select)
	color_button.color = settings.custom_color
	color_button.edit_alpha = false
	color_button.custom_minimum_size = Vector2(60, 24)
	OptionRows.add(self, "Custom color", color_button)
	OptionRows.add_slider(self, "Darkness", darkness_slider, settings.darkness * 100.0)
	lit_check.text = "Lighter on the lit side"
	lit_check.button_pressed = settings.lit
	add_child(lit_check)
	outer_check.toggled.connect(func(on: bool): _store("outer", on))
	thickness_spin.value_changed.connect(func(v: float): _store("thickness", int(v)))
	inner_select.item_selected.connect(func(index: int): _store("inner", index))
	sensitivity_slider.value_changed.connect(func(v: float): _store("line_sensitivity", v / 100.0))
	strength_slider.value_changed.connect(func(v: float): _store("line_strength", v / 100.0))
	color_select.item_selected.connect(func(index: int): _store("color_mode", index))
	color_button.color_changed.connect(func(color: Color): _store("custom_color", color))
	darkness_slider.value_changed.connect(func(v: float): _store("darkness", v / 100.0))
	lit_check.toggled.connect(func(on: bool): _store("lit", on))
	_refresh()


## Show the controls that matter for the frame size and the drawing mode. The direct render has
## only the two line switches; the user's other choices are kept for the pixel artist.
func show_for(frame_size: int, is_direct: bool) -> void:
	_size = frame_size
	_is_direct = is_direct
	_refresh()


## Save one choice and tell the tab.
func _store(field: StringName, value: Variant) -> void:
	_settings.set(field, value)
	_refresh()
	changed.emit()


## Update the shown inner mode and enable only the controls that have an effect.
func _refresh() -> void:
	var inner := _settings.inner_for(_size)
	inner_select.set_item_disabled(ArtistSettings.Inner.ALL, _is_direct)
	inner_select.select(mini(inner, ArtistSettings.Inner.OVERLAPS) if _is_direct else inner)
	var has_inner := not _is_direct and inner != ArtistSettings.Inner.NONE
	var has_outer := not _is_direct and _settings.outer
	var is_tinted := _settings.color_mode == ArtistSettings.ColorMode.TINTED
	thickness_spin.editable = has_outer
	sensitivity_slider.editable = not _is_direct and inner == ArtistSettings.Inner.ALL
	strength_slider.editable = has_inner
	color_select.disabled = not has_outer and not has_inner
	color_button.disabled = not has_outer or _settings.color_mode != ArtistSettings.ColorMode.CUSTOM
	darkness_slider.editable = has_outer and is_tinted
	lit_check.disabled = not has_outer or not is_tinted
