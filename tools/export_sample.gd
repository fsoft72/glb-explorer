extends SceneTree
## Dev tool (needs a real display): exercises the 2D Export tab end to end.
## Writes tests/out/export_sample.png (sheet) and tests/out/export_tab.png (window screenshot).


func _init() -> void:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(1280, 800)
	await process_frame
	main.open_file("res://samples/rig.glb")
	main.tabs.current_tab = 1
	var tab = main.export_tab
	tab.frames_spin.value = 12
	tab.size_spin.value = 64
	tab.outline_check.button_pressed = true
	tab.grid_check.button_pressed = true
	await process_frame
	# Renders are debounced and may be superseded: wait until a sheet exists and the status settled.
	var waited := 0
	while (main.export_tab.sheet == null or main.export_tab.status_label.text.begins_with("Rendering")) and waited < 900:
		await process_frame
		waited += 1
	# The camera is re-framed once the pane has a size, which schedules one more render: let it settle.
	for i in 90: await process_frame
	while main.export_tab.status_label.text.begins_with("Rendering") and waited < 1800:
		await process_frame
		waited += 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	print("save=", main.export_tab.save_png("res://tests/out/export_sample.png"), " status=", main.export_tab.status_label.text)
	root.get_texture().get_image().save_png("res://tests/out/export_tab.png")
	quit()
