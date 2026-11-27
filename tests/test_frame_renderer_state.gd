extends SceneTree
## Render-loop robustness tests using a fake renderer (no GPU needed).


## FrameRenderer without a GPU: no draw signal is emitted headless, so wait one
## process frame instead, and capture returns a fixed image.
class FakeRenderer extends FrameRenderer:
	func _wait_for_draw() -> void:
		await get_tree().process_frame

	func _grab_image() -> Image:
		return Image.create(4, 4, false, Image.FORMAT_RGBA8)


var _done := false


## Build a player with one 1 s animation "a", inside the tree.
func _make_player() -> AnimationPlayer:
	var player := AnimationPlayer.new()
	var anim := Animation.new()
	anim.length = 1.0
	var lib := AnimationLibrary.new()
	lib.add_animation("a", anim)
	player.add_animation_library("", lib)
	root.add_child(player)
	return player


## Run a render and flag completion.
func _render(renderer: FrameRenderer, cam: Camera3D, player: AnimationPlayer, times: PackedFloat32Array) -> void:
	await renderer.render_frames(cam, Vector2(100, 100), player, &"a", times, func(): return false)
	_done = true


## Wait up to `frames` process frames for the render flag.
func _wait_done(frames: int) -> bool:
	for i in frames:
		if _done: return true
		await process_frame
	return _done


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	await process_frame # the tree is not fully started inside _init
	var renderer := FakeRenderer.new()
	root.add_child(renderer)
	renderer.setup(root.world_3d)
	var cam := Camera3D.new()
	root.add_child(cam)
	var times := PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	# 1. Player freed mid-render: the render must finish and the renderer must stay usable.
	var player := _make_player()
	_render(renderer, cam, player, times)
	await process_frame
	player.free()
	if not await _wait_done(120): return "render should finish after the player was freed"
	_done = false
	_render(renderer, cam, null, times)
	if not await _wait_done(120): return "renderer should not stay busy after a freed player"
	# 2. Player state is restored: playing animation keeps playing at its position.
	_done = false
	player = _make_player()
	player.play("a")
	player.seek(0.5, true)
	_render(renderer, cam, player, times)
	if not await _wait_done(120): return "render with a playing animation should finish"
	if not player.is_playing() or player.current_animation != "a": return "a playing animation should keep playing"
	if absf(player.current_animation_position - 0.5) > 0.1: return "animation position should be restored, got %f" % player.current_animation_position
	# 3. A stopped player stays stopped.
	_done = false
	var idle := _make_player()
	_render(renderer, cam, idle, times)
	if not await _wait_done(120): return "render with an idle player should finish"
	if idle.is_playing(): return "an idle player should not be left playing"
	return ""


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_frame_renderer_state OK")
	quit(0)
