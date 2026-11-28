class_name EditorTheme
extends RefCounted
## Dark theme styled after the Godot editor. Built in code, applied to the root Control.

const COLOR_BG := Color("1d2229")
const COLOR_PANEL := Color("2b3039")
const COLOR_FIELD := Color("232830")
const COLOR_BUTTON := Color("363d4a")
const COLOR_BUTTON_HOVER := Color("414a5a")
const COLOR_BUTTON_PRESSED := Color("262c36")
const COLOR_BORDER := Color("151a20")
const COLOR_ACCENT := Color("419eff")
const COLOR_TEXT := Color("dfe3ea")
const COLOR_TEXT_DIM := Color("8b93a1")
const COLOR_TEXT_DISABLED := Color("5c6371")
const RADIUS := 3
const FONT_SIZE := 14
const TITLE_HEIGHT := 32


## Build and return the theme.
static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT_SIZE
	_setup_text(t)
	_setup_panels(t)
	_setup_buttons(t)
	_setup_fields(t)
	_setup_sliders(t)
	_setup_tabs(t)
	_setup_popups(t)
	_setup_lists(t)
	return t


## Create a rounded flat stylebox.
static func _flat(bg: Color, border := Color.TRANSPARENT, border_w := 0, margin := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(RADIUS)
	s.set_content_margin_all(margin)
	return s


## Set the same stylebox-based states on a control type.
static func _states(t: Theme, type: String, normal: StyleBox, hover: StyleBox, pressed: StyleBox, disabled: StyleBox) -> void:
	t.set_stylebox("normal", type, normal)
	t.set_stylebox("hover", type, hover)
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("disabled", type, disabled)
	t.set_stylebox("focus", type, _flat(Color.TRANSPARENT, COLOR_ACCENT, 1))


## Text colors for all label-like controls.
static func _setup_text(t: Theme) -> void:
	t.set_color("font_color", "Label", COLOR_TEXT)
	for type in ["Button", "OptionButton", "CheckBox", "MenuButton"]:
		var checked_color := COLOR_TEXT if type == "CheckBox" else COLOR_ACCENT
		t.set_color("font_color", type, COLOR_TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, checked_color)
		t.set_color("font_hover_pressed_color", type, checked_color)
		t.set_color("font_focus_color", type, COLOR_TEXT)
		t.set_color("font_disabled_color", type, COLOR_TEXT_DISABLED)


## Window background and containers.
static func _setup_panels(t: Theme) -> void:
	t.set_stylebox("panel", "Panel", _flat(COLOR_PANEL))
	t.set_stylebox("panel", "PanelContainer", _flat(COLOR_PANEL, COLOR_BORDER, 1, 0))
	t.set_stylebox("panel", "AcceptDialog", _flat(COLOR_PANEL, COLOR_BORDER, 1, 8))
	# The border must expand upward by title_height so the title bar gets a background.
	for border in ["embedded_border", "embedded_unfocused_border"]:
		var sb := _flat(COLOR_PANEL, COLOR_BORDER, 1, 8)
		sb.expand_margin_top = TITLE_HEIGHT
		sb.border_width_top = 0
		t.set_stylebox(border, "Window", sb)
	t.set_constant("title_height", "Window", TITLE_HEIGHT)
	t.set_constant("title_outline_size", "Window", 0)
	t.set_color("title_color", "Window", COLOR_TEXT)


## Buttons, check boxes and dropdown buttons.
static func _setup_buttons(t: Theme) -> void:
	var normal := _flat(COLOR_BUTTON, COLOR_BORDER, 1)
	var hover := _flat(COLOR_BUTTON_HOVER, COLOR_BORDER, 1)
	var pressed := _flat(COLOR_BUTTON_PRESSED, COLOR_ACCENT, 1)
	var disabled := _flat(COLOR_PANEL, COLOR_BORDER, 1)
	for type in ["Button", "OptionButton", "MenuButton"]:
		_states(t, type, normal, hover, pressed, disabled)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		t.set_stylebox(state, "CheckBox", empty)
	t.set_constant("h_separation", "CheckBox", 8)


## Text inputs and spin boxes.
static func _setup_fields(t: Theme) -> void:
	t.set_stylebox("normal", "LineEdit", _flat(COLOR_FIELD, COLOR_BORDER, 1))
	t.set_stylebox("focus", "LineEdit", _flat(COLOR_FIELD, COLOR_ACCENT, 1))
	t.set_stylebox("read_only", "LineEdit", _flat(COLOR_PANEL, COLOR_BORDER, 1))
	t.set_color("font_color", "LineEdit", COLOR_TEXT)
	t.set_color("caret_color", "LineEdit", COLOR_ACCENT)
	t.set_color("selection_color", "LineEdit", Color(COLOR_ACCENT, 0.4))


## Slider track and filled area.
static func _setup_sliders(t: Theme) -> void:
	var track := _flat(COLOR_FIELD, COLOR_BORDER, 1, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := _flat(Color(COLOR_ACCENT, 0.6), COLOR_BORDER, 1, 0)
	var fill_hi := _flat(COLOR_ACCENT, COLOR_BORDER, 1, 0)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)


## Tab bar and tab container.
static func _setup_tabs(t: Theme) -> void:
	var selected := _flat(COLOR_PANEL, COLOR_BORDER, 1, 8)
	selected.border_color = COLOR_ACCENT
	selected.border_width_bottom = 0
	selected.border_width_top = 2
	var unselected := _flat(COLOR_BG, COLOR_BORDER, 1, 8)
	var hovered := _flat(COLOR_BUTTON, COLOR_BORDER, 1, 8)
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, selected)
		t.set_stylebox("tab_unselected", type, unselected)
		t.set_stylebox("tab_hovered", type, hovered)
		t.set_stylebox("tab_focus", type, selected)
		t.set_color("font_selected_color", type, Color.WHITE)
		t.set_color("font_unselected_color", type, COLOR_TEXT_DIM)
		t.set_color("font_hovered_color", type, COLOR_TEXT)
	t.set_stylebox("panel", "TabContainer", _flat(COLOR_PANEL, COLOR_BORDER, 1, 0))
	t.set_stylebox("tabbar_background", "TabContainer", _flat(COLOR_BG, COLOR_BORDER, 0, 0))
	t.set_stylebox("tabbar_background", "TabBar", _flat(COLOR_BG, COLOR_BORDER, 0, 0))


## Dropdown menus and popups.
static func _setup_popups(t: Theme) -> void:
	t.set_stylebox("panel", "PopupMenu", _flat(COLOR_PANEL, COLOR_BORDER, 1, 4))
	t.set_stylebox("hover", "PopupMenu", _flat(COLOR_BUTTON_HOVER))
	t.set_stylebox("panel", "PopupPanel", _flat(COLOR_PANEL, COLOR_BORDER, 1, 4))
	t.set_color("font_color", "PopupMenu", COLOR_TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", COLOR_TEXT_DISABLED)


## Tree and item list (used by the file dialog).
static func _setup_lists(t: Theme) -> void:
	for type in ["Tree", "ItemList"]:
		t.set_stylebox("panel", type, _flat(COLOR_FIELD, COLOR_BORDER, 1, 2))
		t.set_color("font_color", type, COLOR_TEXT)
	t.set_stylebox("selected", "Tree", _flat(Color(COLOR_ACCENT, 0.35)))
	t.set_stylebox("selected_focus", "Tree", _flat(Color(COLOR_ACCENT, 0.5)))
	t.set_stylebox("selected", "ItemList", _flat(Color(COLOR_ACCENT, 0.35)))
	t.set_stylebox("selected_focus", "ItemList", _flat(Color(COLOR_ACCENT, 0.5)))
