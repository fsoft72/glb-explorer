extends SceneTree
## Tests for SpritesheetBuilder.

const BUILDER := preload("res://scripts/spritesheet_builder.gd")


## Solid-color square image.
func _solid(size: int, color: Color) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var expected := {1: 1, 2: 2, 5: 3, 8: 3, 9: 3, 10: 4}
	for count in expected:
		if BUILDER.columns_for(count) != expected[count]: return "columns_for(%d) should be %d" % [count, expected[count]]
	var times: PackedFloat32Array = BUILDER.frame_times(2.0)
	if times.size() != 24: return "2 s at 12 fps should give 24 frames"
	if times[0] != 0.0 or times[23] >= 2.0: return "first time 0, last time below the length"
	if not is_equal_approx(times[1] - times[0], 2.0 / 24.0): return "times should be evenly spaced"
	if BUILDER.frame_times(0.0) != PackedFloat32Array([0.0]): return "zero length should give a single time 0"
	var long_times: PackedFloat32Array = BUILDER.frame_times(1000.0)
	if long_times.size() != 128 or long_times[127] >= 1000.0 or long_times[127] < 900.0: return "long animation should be capped at 128 frames spanning the length"
	var colors := [Color.RED, Color.GREEN, Color.BLUE, Color.YELLOW, Color.WHITE]
	var frames: Array[Image] = []
	for c in colors: frames.append(_solid(4, c))
	var sheet: Image = BUILDER.build(frames, 3)
	if sheet == null or sheet.get_size() != Vector2i(12, 8): return "5 frames in 3 columns should give 12x8"
	if sheet.get_pixel(1, 5) != Color.YELLOW: return "frame 3 should sit at column 0, row 1"
	if sheet.get_pixel(9, 5).a != 0.0: return "empty cell should be transparent"
	if BUILDER.build([] as Array[Image], 1) != null: return "empty input should return null"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_spritesheet_builder OK")
	quit(0)
