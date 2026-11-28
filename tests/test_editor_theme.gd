extends SceneTree
## Tests for the editor-style dark theme.


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var t := EditorTheme.build()
	if not t.has_stylebox("normal", "Button"): return "theme should style Button"
	if not t.has_stylebox("tab_selected", "TabContainer"): return "theme should style TabContainer tabs"
	if not t.has_stylebox("slider", "HSlider"): return "theme should style HSlider"
	if t.default_font_size != EditorTheme.FONT_SIZE: return "theme should set the default font size"
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	if main.theme == null: return "main scene should apply the editor theme"
	if main.panel.get_theme_stylebox("normal", "Button") == null: return "panel should inherit the theme"
	return ""


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_editor_theme OK")
	quit(0)
