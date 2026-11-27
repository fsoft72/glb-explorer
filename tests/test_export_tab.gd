extends SceneTree
## Tests for the 2D Export tab wiring (rendering itself is checked on a real display).


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var tab = main.export_tab
	if main.tabs.get_tab_count() != 2: return "expected 2 tabs"
	if main.tabs.get_tab_title(0) != "3D Viewer" or main.tabs.get_tab_title(1) != "2D Export": return "tab titles wrong"
	if not tab.export_button.disabled: return "Export PNG should be disabled before any sheet exists"
	main.open_file("res://samples/rig.glb")
	if tab.get_animation_names() != [&"wave"]: return "rig.glb animations in export tab should be ['wave']"
	main.open_file("res://samples/static.glb")
	if tab.get_animation_names() != [&"(static pose)"]: return "static model should list '(static pose)'"
	if tab.selected_animation() != &"": return "static pose should select no animation"
	if tab.save_png("res://tests/out/none.png") != ERR_UNCONFIGURED: return "save_png without a sheet should return ERR_UNCONFIGURED"
	var sheet := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(1, 0, 0, 0.5))
	tab.sheet = sheet
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	if tab.save_png("res://tests/out/sheet.png") != OK: return "save_png should succeed"
	var back := Image.load_from_file(ProjectSettings.globalize_path("res://tests/out/sheet.png"))
	if back.get_size() != Vector2i(8, 8) or absf(back.get_pixel(3, 3).a - 0.5) > 0.01: return "saved PNG should keep size and alpha"
	if tab.save_png("/nonexistent_dir_xyz/x.png") == OK: return "save_png to an unwritable path should fail"
	# Home resets the camera of the active tab only.
	main.viewer.camera.orbit(Vector2(120, 30))
	tab.camera.orbit(Vector2(200, 50))
	var viewer_yaw: float = main.viewer.camera.yaw
	main.tabs.current_tab = 1
	var home := InputEventKey.new()
	home.keycode = KEY_HOME
	home.pressed = true
	root.push_input(home)
	if not is_equal_approx(tab.camera.yaw, OrbitCamera.DEFAULT_YAW): return "Home should reset the export camera on tab 2"
	if not is_equal_approx(main.viewer.camera.yaw, viewer_yaw): return "Home on tab 2 must not touch the viewer camera"
	# A new model invalidates the old sheet immediately and is exported only once re-rendered.
	var stale := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	tab.sheet = stale
	tab.export_button.disabled = false
	main.open_file("res://samples/rig.glb")
	if tab.sheet != null or not tab.export_button.disabled: return "loading a model should drop the old sheet and disable Export PNG"
	if not tab.is_stale(): return "tab should be stale after loading a model"
	# While the tab is hidden nothing is rendered (the shared animation player is left alone).
	main.tabs.current_tab = 0
	var gen_before: int = tab.generation
	await tab.render_now()
	if tab.generation != gen_before: return "render_now must not start a render while the tab is hidden"
	# Default framing must fit the model inside the exported square even in a narrow pane.
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2(200, 400)), 3.0): return "narrow pane should enlarge the framed radius"
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2(800, 400)), 1.5): return "wide pane should keep the radius"
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2.ZERO), 1.5): return "zero-size pane should keep the radius"
	return ""


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_export_tab OK")
	quit(0)
