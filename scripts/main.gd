extends Control
## GLB Explorer main scene: builds the layout and wires panel, viewer and loader.

var panel := UiPanel.new()
var viewer := Viewer.new()
var tabs := TabContainer.new()
var export_tab := ExportTab.new()

var _view_modes := ViewModes.new()
var _mode := ViewModes.Mode.TEXTURED
var _dialog := FileDialog.new()
var about_button := Button.new()
var _about_dialog := AcceptDialog.new()


func _ready() -> void:
	theme = EditorTheme.build()
	tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(tabs)
	var row := HBoxContainer.new()
	row.name = "3D Viewer"
	tabs.add_child(row)
	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sub := SubViewport.new()
	sub.handle_input_locally = false
	sub.msaa_3d = Viewport.MSAA_4X
	container.add_child(sub)
	sub.add_child(viewer)
	row.add_child(container)
	row.add_child(panel)
	export_tab.name = "2D Export"
	tabs.add_child(export_tab)
	export_tab.setup(viewer)
	tabs.tab_changed.connect(_on_tab_changed)
	_setup_dialog()
	_setup_about()
	_connect_signals()
	get_window().files_dropped.connect(_on_files_dropped)


## Home resets the camera even when a panel widget (slider) has keyboard focus.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and event.keycode == KEY_HOME): return
	if get_viewport().gui_get_focus_owner() is LineEdit: return
	var cam: OrbitCamera = export_tab.camera if tabs.current_tab == 1 else viewer.camera
	cam.reset()
	get_viewport().set_input_as_handled()


## Refresh the spritesheet preview when the 2D Export tab is opened.
func _on_tab_changed(tab: int) -> void:
	if tab == 1: export_tab.refresh_if_stale()


## Load a GLB file into the viewer. Errors are shown in the status label and
## the previously loaded model is kept.
func open_file(path: String) -> void:
	var result := ModelLoader.load_glb(path)
	if result.error != "":
		panel.set_status(result.error)
		return
	viewer.show_model(result)
	_view_modes.apply(viewer.pivot, _mode)
	var names: Array = []
	if viewer.anim_player != null:
		for n in viewer.anim_player.get_animation_list():
			if n != &"RESET": names.append(n)
	panel.set_animations(names)
	panel.set_has_skeleton(not result.skeletons.is_empty())
	viewer.overlay.set_enabled(panel.bones_check.button_pressed)
	panel.show_rotation(Vector3.ZERO)
	panel.set_file_name(path.get_file())
	panel.set_status("Loaded %s" % path.get_file())


## Wire UI signals to the viewer and view modes.
func _connect_signals() -> void:
	panel.open_requested.connect(func(): _dialog.popup_centered_ratio(0.7))
	panel.view_mode_changed.connect(_on_view_mode_changed)
	panel.point_size_changed.connect(_on_point_size_changed)
	panel.rotation_changed.connect(viewer.set_model_rotation)
	panel.rotation_reset.connect(func(): viewer.set_model_rotation(Vector3.ZERO))
	panel.bones_toggled.connect(viewer.overlay.set_enabled)
	panel.grid_toggled.connect(viewer.set_grid_visible)
	panel.play_requested.connect(_on_play)
	panel.stop_requested.connect(_on_stop)
	panel.loop_toggled.connect(_on_loop_toggled)
	viewer.rotation_changed.connect(panel.show_rotation)


## Add an About button flush right on the tab bar, and the dialog it opens.
func _setup_about() -> void:
	about_button.text = "About"
	about_button.flat = true
	about_button.focus_mode = Control.FOCUS_NONE
	about_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	about_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	about_button.grow_vertical = Control.GROW_DIRECTION_BOTH
	about_button.pressed.connect(func(): _about_dialog.popup_centered())
	tabs.get_tab_bar().add_child(about_button)
	_about_dialog.title = "About"
	_about_dialog.dialog_text = "%s %s\nGLB viewer and 2D spritesheet exporter.\nBuilt with Godot %s" % [
		ProjectSettings.get_setting("application/config/name"),
		ProjectSettings.get_setting("application/config/version", ""),
		Engine.get_version_info().string,
	]
	add_child(_about_dialog)


## Create the open-file dialog.
func _setup_dialog() -> void:
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray(["*.glb, *.gltf ; glTF binary / text"])
	_dialog.file_selected.connect(open_file)
	add_child(_dialog)


## Change the view mode and re-apply it to the current model.
func _on_view_mode_changed(mode: int) -> void:
	_mode = mode as ViewModes.Mode
	_view_modes.apply(viewer.pivot, _mode)


## Change the point size used by Points mode.
func _on_point_size_changed(size: float) -> void:
	_view_modes.set_point_size(size)


## Start the selected animation.
func _on_play(anim: StringName) -> void:
	if viewer.anim_player == null: return
	_apply_loop(anim, panel.loop_check.button_pressed)
	viewer.anim_player.play(anim)


## Stop the current animation.
func _on_stop() -> void:
	if viewer.anim_player == null: return
	viewer.anim_player.stop()


## Toggle looping for the selected animation.
func _on_loop_toggled(on: bool) -> void:
	if viewer.anim_player == null or panel.anim_select.selected < 0: return
	_apply_loop(StringName(panel.anim_select.get_item_text(panel.anim_select.selected)), on)


## Set the loop mode on the named animation.
func _apply_loop(anim: StringName, on: bool) -> void:
	var animation := viewer.anim_player.get_animation(anim)
	if animation == null: return
	animation.loop_mode = Animation.LOOP_LINEAR if on else Animation.LOOP_NONE


## Open the first dropped GLB/GLTF file.
func _on_files_dropped(files: PackedStringArray) -> void:
	for f in files:
		if f.get_extension().to_lower() in ["glb", "gltf"]:
			open_file(f)
			return
	panel.set_status("Drop a .glb or .gltf file")
