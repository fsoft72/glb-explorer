extends SceneTree
## Tests for SpritePlayer (animated preview timing and state).


## Array of n solid frames of the given size, each with a different color.
func _frames(n: int, size: int = 8) -> Array[Image]:
	var out: Array[Image] = []
	for i in n:
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		img.fill(Color8(i * 40, 100, 200))
		out.append(img)
	return out


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var player := SpritePlayer.new()
	player.set_frames(_frames(4), 10.0)
	player.step(0.1)
	if player.current_index != 1: return "0.1 s at 10 fps should show frame 1, got %d" % player.current_index
	player.step(0.25)
	if player.current_index != 3: return "after 0.35 s expected frame 3, got %d" % player.current_index
	player.step(0.1)
	if player.current_index != 0: return "the loop should wrap to frame 0, got %d" % player.current_index
	var fast := SpritePlayer.new()
	fast.set_frames(_frames(4), 10.0)
	fast.set_speed(2.0)
	fast.step(0.1)
	if fast.current_index != 2: return "speed 2.0 should double the advance, got frame %d" % fast.current_index
	if not fast._speed_label.text.contains("2.00x") or not fast._speed_label.text.contains("20.0 fps"): return "speed label wrong: " + fast._speed_label.text
	fast.step(0.1)
	if fast._frame_label.text != "1 / 4": return "frame counter wrong after wrap: " + fast._frame_label.text
	var paused := SpritePlayer.new()
	paused.set_frames(_frames(4), 10.0)
	paused.play_button.button_pressed = false
	paused.step(0.5)
	if paused.current_index != 0 or paused.playing: return "a paused player must not advance"
	paused.play_button.button_pressed = true
	paused.step(0.1)
	if paused.current_index != 1: return "resuming should advance again"
	var single := SpritePlayer.new()
	single.set_frames(_frames(1), 10.0)
	single.step(5.0)
	if single.current_index != 0 or single.frame_count() != 1: return "a single frame stays at index 0"
	var empty := SpritePlayer.new()
	empty.step(1.0)
	empty.set_frames([] as Array[Image], 10.0)
	empty.clear()
	if empty.frame_count() != 0 or empty.current_frame() != null: return "empty player should have no frame"
	var huge := SpritePlayer.new()
	huge.set_frames(_frames(5), 12.0)
	huge.step(100000.0)
	if huge.current_index < 0 or huge.current_index > 4: return "a huge delta must stay in range"
	huge.set_speed(100.0)
	if huge.speed != SpritePlayer.SPEED_MAX: return "speed is clamped to the maximum"
	huge.set_speed(0.0)
	if huge.speed != SpritePlayer.SPEED_MIN: return "speed is clamped to the minimum"
	var keep := SpritePlayer.new()
	keep.set_frames(_frames(4), 10.0)
	keep.step(0.2)
	keep.set_frames(_frames(4), 10.0)
	if keep.current_index != 2: return "same frame count should keep the position, got %d" % keep.current_index
	if keep.current_frame().get_pixel(0, 0) != Color8(80, 100, 200): return "the new frame images should be shown"
	keep.set_frames(_frames(3), 10.0)
	if keep.current_index != 0: return "a different frame count should restart"
	keep.set_frames(_frames(3, 16), 10.0)
	if keep.current_frame().get_width() != 16: return "frames of a new size should be accepted"
	var fallback := SpritePlayer.new()
	fallback.set_frames(_frames(2), 0.0)
	fallback.step(1.0 / SpritePlayer.DEFAULT_FPS + 0.001)
	if fallback.current_index != 1: return "a non-positive base fps should use the default 12 fps"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_sprite_player OK")
	quit(0)
