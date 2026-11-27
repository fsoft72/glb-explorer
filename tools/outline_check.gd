extends SceneTree
## Dev tool (needs a real display): renders samples/overlap.glb with the outline off and on
## into tests/out/outline_off.png and tests/out/outline_on.png.


func _init() -> void:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(1280, 800)
	await process_frame
	main.open_file("res://samples/overlap.glb")
	await process_frame
	var renderer := FrameRenderer.new()
	main.add_child(renderer)
	renderer.setup(main.viewer.get_world_3d())
	renderer.set_frame_size(128)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	for on in [false, true]:
		renderer.set_outline(on)
		var frames := await renderer.render_frames(main.viewer.camera, Vector2(800, 800), null, &"", PackedFloat32Array([0.0]), func(): return false)
		frames[0].save_png("res://tests/out/outline_%s.png" % ("on" if on else "off"))
	quit()
