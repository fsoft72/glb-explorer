extends SceneTree
## Integration tests for the main scene (UI, viewer, loading, animation).


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var panel = main.panel
	var viewer = main.viewer
	if panel.mode_select.selected != 0: return "default view mode should be Textured (index 0)"
	if panel.mode_select.item_count != 5: return "view mode list should have 5 entries"
	main.open_file("res://samples/rig.glb")
	if panel.get_animation_names() != [&"wave"]: return "animation list should be ['wave'], got " + str(panel.get_animation_names())
	if not panel.animation_section.visible: return "animation section should be visible for rig.glb"
	if panel.bones_check.disabled: return "bones checkbox should be enabled for rig.glb"
	if viewer.pivot.get_child_count() != 1: return "pivot should hold exactly 1 model"
	panel.rotation_changed.emit(Vector3(30, 45, 60))
	if not viewer.pivot.rotation_degrees.is_equal_approx(Vector3(30, 45, 60)): return "rotation_changed should rotate the pivot"
	panel.play_requested.emit(&"wave")
	if not viewer.anim_player.is_playing(): return "play_requested should start the animation"
	panel.stop_requested.emit()
	if viewer.anim_player.is_playing(): return "stop_requested should stop the animation"
	panel.bones_toggled.emit(true)
	if not viewer.overlay.visible: return "bones toggle should show overlay"
	panel.view_mode_changed.emit(4)
	var mi: MeshInstance3D = ModelLoader.find_nodes(viewer.pivot, &"MeshInstance3D")[0]
	if mi.mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_POINTS: return "view mode 4 should render points"
	main.open_file("res://samples/static.glb")
	if panel.animation_section.visible: return "animation section should be hidden for static.glb"
	if not panel.bones_check.disabled: return "bones checkbox should be disabled for static.glb"
	if viewer.pivot.get_child_count() != 1: return "old model should be freed after opening another"
	if viewer.pivot.rotation_degrees != Vector3.ZERO: return "rotation should reset on new model"
	if viewer.overlay.visible: return "overlay should be hidden without skeleton"
	if viewer.anim_player != null: return "anim_player should be cleared for static.glb"
	var kept: Node = viewer.pivot.get_child(0)
	main.open_file("res://does_not_exist.glb")
	if panel.status_label.text == "": return "invalid file should show an error in the status label"
	if viewer.pivot.get_child_count() != 1 or viewer.pivot.get_child(0) != kept: return "failed load should keep the previous model"
	# Home must reset the camera even when a rotation slider has keyboard focus.
	var slider: HSlider = panel.axis_sliders[0]
	viewer.camera.orbit(Vector2(200, 50))
	slider.grab_focus()
	var home := InputEventKey.new()
	home.keycode = KEY_HOME
	home.pressed = true
	root.push_input(home)
	if not is_equal_approx(viewer.camera.yaw, OrbitCamera.DEFAULT_YAW): return "Home should reset the camera while a slider has focus"
	if slider.value < -179.0: return "Home must not move the focused slider"
	# Grid checkbox: on by default, toggles the grid plane.
	if not panel.grid_check.button_pressed or not viewer.grid.visible: return "grid should be visible by default"
	panel.grid_toggled.emit(false)
	if viewer.grid.visible: return "grid_toggled(false) should hide the grid"
	panel.grid_toggled.emit(true)
	if not viewer.grid.visible: return "grid_toggled(true) should show the grid"
	panel.grid_check.button_pressed = false
	if viewer.grid.visible: return "unchecking the grid checkbox should hide the grid"
	if main.about_button.get_parent() != main.tabs.get_tab_bar(): return "About button should live on the tab bar"
	if main.about_button.get_global_rect().end.x < main.tabs.get_tab_bar().get_global_rect().end.x - 1.0: return "About button should be flush right on the tab bar"
	return ""


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_main OK")
	quit(0)
