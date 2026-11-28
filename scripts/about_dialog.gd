class_name AboutDialog
extends AcceptDialog
## About window: app name, version, author, Godot version and license.

const AUTHOR := "Fabio Rotondo"
const AUTHOR_URL := "https://github.com/fsoft72"
const REPO_URL := "https://github.com/fsoft72/glb-explorer"
const LICENSE_TEXT := "This is Free Software under the MIT License"
const DIALOG_SIZE := Vector2i(420, 330)
const NAME_FONT_SIZE := 24


func _init() -> void:
	title = "About"
	ok_button_text = "Close"
	min_size = DIALOG_SIZE
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	box.add_child(_make_label(ProjectSettings.get_setting("application/config/name"), NAME_FONT_SIZE, EditorTheme.COLOR_ACCENT))
	box.add_child(_make_label(_version_text(), EditorTheme.FONT_SIZE, EditorTheme.COLOR_TEXT_DIM))
	box.add_child(_spacer())
	box.add_child(_make_label("By " + AUTHOR, EditorTheme.FONT_SIZE, EditorTheme.COLOR_TEXT))
	box.add_child(_make_link(AUTHOR_URL))
	box.add_child(_spacer())
	box.add_child(_make_label("Built with Godot " + Engine.get_version_info().string, EditorTheme.FONT_SIZE, EditorTheme.COLOR_TEXT))
	box.add_child(_spacer())
	box.add_child(_make_label(LICENSE_TEXT, EditorTheme.FONT_SIZE - 1, EditorTheme.COLOR_TEXT_DIM))
	box.add_child(_make_link(REPO_URL))
	add_child(box)


## Version string taken from project settings (stamped from the git tag by CI).
func _version_text() -> String:
	var version: String = ProjectSettings.get_setting("application/config/version", "")
	return "Version " + version if version != "" else "Development build"


## Centered label with a custom size and color.
func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


## Clickable link that opens in the system browser.
func _make_link(url: String) -> LinkButton:
	var link := LinkButton.new()
	link.text = url
	link.uri = url
	link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return link


## Small vertical gap between sections.
func _spacer() -> Control:
	var s := Control.new()
	s.custom_minimum_size.y = 8
	return s
