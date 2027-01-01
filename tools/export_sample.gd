extends SceneTree
## Dev tool (needs a real display): exercises the 2D Export tab end to end.
## Usage: godot --path . -s tools/export_sample.gd -- [glb path] [zoom steps] [animation name] [orbit pixels] [palette colors] [split offset]
## The export camera fits the figure automatically; the tool waits for the fit passes to settle.
## Writes tests/out/export_sample.png (sheet) and tests/out/export_tab.png (window screenshot).


func _init() -> void:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(1280, 800)
	await process_frame
	var args := OS.get_cmdline_user_args()
	main.open_file(args[0] if args.size() > 0 else "res://samples/overlap.glb")
	main.tabs.current_tab = 1
	var tab = main.export_tab
	for i in 5: await process_frame # let the tab lay out (the first framing happens then)
	tab.size_spin.value = 128
	var orbit_before := 0.0
	if args.size() > 3:
		tab.camera.orbit(Vector2(float(args[3]), 0.0)) # user rotation to keep through the fit
		orbit_before = tab.camera.yaw
	if args.size() > 4 and int(args[4]) > 0: # palette colors
		tab.palette_spin.value = int(args[4])
		tab.palette_check.button_pressed = true
	if args.size() > 5: tab.preview_split.split_offset = int(args[5]) # divider position (negative = wider player)
	if args.size() > 1 and float(args[1]) != 0.0: tab.camera.zoom(float(args[1])) # extra zoom steps (0.9^n distance)
	if args.size() > 2:
		var names: Array = tab.get_animation_names()
		var idx := names.find(StringName(args[2]))
		print("animations=", names)
		if idx >= 0:
			tab.anim_select.select(idx)
			tab.anim_select.item_selected.emit(idx)
	tab.outline_options.outer_check.button_pressed = true
	await process_frame
	# Renders are debounced and may be superseded: wait until a sheet exists and the status settled.
	var waited := 0
	while (main.export_tab.sheet == null or main.export_tab.status_label.text.begins_with("Rendering")) and waited < 900:
		await process_frame
		waited += 1
	# The camera is re-framed once the pane has a size, which schedules one more render: let it settle.
	for i in 90: await process_frame
	while (main.export_tab.status_label.text.begins_with("Rendering") or main.export_tab.status_label.text.begins_with("Updating") or main.export_tab._fit_requested or main.export_tab._palette_busy) and waited < 3000:
		await process_frame
		waited += 1
	await main.export_tab.wait_palette()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	print("palette_colors=", main.export_tab.palette.size())
	print("yaw_before=", orbit_before, " yaw_after=", tab.camera.yaw)
	print("fit_requested=", tab._fit_requested, " passes=", tab._fit_passes, " distance=", tab.camera.distance)
	print("save=", main.export_tab.save_png("res://tests/out/export_sample.png"), " status=", main.export_tab.status_label.text)
	root.get_texture().get_image().save_png("res://tests/out/export_tab.png")
	quit()
