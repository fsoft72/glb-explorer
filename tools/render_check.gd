extends SceneTree
## Dev tool (needs a real display): renders the "wave" animation of samples/rig.glb
## into tests/out/render_check.png. Run: godot --path . -s tools/render_check.gd


func _init() -> void:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(1280, 800)
	await process_frame
	main.open_file("res://samples/rig.glb")
	await process_frame
	var renderer := FrameRenderer.new()
	main.add_child(renderer)
	renderer.setup(main.viewer.get_world_3d())
	var times := SpritesheetBuilder.frame_times(main.viewer.anim_player.get_animation("wave").length)
	var frames := await renderer.render_frames(main.viewer.camera, Vector2(800, 600), main.viewer.anim_player, &"wave", times, func(): return false)
	var sheet := SpritesheetBuilder.build(frames, SpritesheetBuilder.columns_for(frames.size()))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	print("frames=", frames.size(), " sheet=", sheet.get_size())
	sheet.save_png("res://tests/out/render_check.png")
	quit()
