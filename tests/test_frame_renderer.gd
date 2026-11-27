extends SceneTree
## Tests for the pure maths of FrameRenderer (rendering itself needs a real GPU).

const FRAME_RENDERER := preload("res://scripts/frame_renderer.gd")


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	if not is_equal_approx(FRAME_RENDERER.square_fov(60.0, Vector2(800, 400)), 60.0): return "wide view should keep the fov"
	if not is_equal_approx(FRAME_RENDERER.square_fov(60.0, Vector2(400, 400)), 60.0): return "square view should keep the fov"
	var expected := rad_to_deg(2.0 * atan(tan(deg_to_rad(60.0) * 0.5) * 0.5))
	if not is_equal_approx(FRAME_RENDERER.square_fov(60.0, Vector2(200, 400)), expected): return "narrow view should shrink the fov"
	if not is_equal_approx(FRAME_RENDERER.square_fov(60.0, Vector2.ZERO), 60.0): return "zero-size view should keep the fov"
	# Outline post-process switch (the shader itself is checked on a real display).
	var renderer := FrameRenderer.new()
	root.add_child(renderer)
	renderer.setup(root.world_3d)
	if renderer.is_outline_enabled(): return "outline should be off by default"
	renderer.set_outline(true)
	if not renderer.is_outline_enabled(): return "set_outline(true) should enable the outline"
	renderer.set_outline(false)
	if renderer.is_outline_enabled(): return "set_outline(false) should disable the outline"
	return ""


func _init() -> void:
	await process_frame
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_frame_renderer OK")
	quit(0)
