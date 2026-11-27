extends SceneTree
## Dev tool: renders the main scene and saves a PNG.
## Usage: godot --path . -s tools/screenshot.gd -- <glb> <mode 0-4> <bones 0|1> <out.png> [anim_time]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(1280, 800)
	await process_frame
	main.open_file(args[0])
	main.panel.mode_select.select(int(args[1]))
	main.panel.view_mode_changed.emit(int(args[1]))
	main.panel.bones_check.button_pressed = args[2] == "1"
	if args.size() > 4 and main.viewer.anim_player != null:
		main.viewer.anim_player.play("wave")
		main.viewer.anim_player.seek(float(args[4]), true)
		main.viewer.anim_player.pause()
	for i in 6: await process_frame
	root.get_texture().get_image().save_png(args[3])
	quit()
