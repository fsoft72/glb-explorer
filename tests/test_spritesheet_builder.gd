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
	if BUILDER.auto_count(2.0) != 24 or BUILDER.auto_count(0.0) != 1 or BUILDER.auto_count(1000.0) != 128: return "auto_count wrong"
	var t10: PackedFloat32Array = BUILDER.times_for_count(2.0, 10)
	if t10.size() != 10 or t10[9] >= 2.0 or not is_equal_approx(t10[1], 0.2): return "times_for_count(2.0, 10) wrong"
	if BUILDER.times_for_count(0.0, 10) != PackedFloat32Array([0.0]): return "zero length should give a single time"
	if BUILDER.times_for_count(1.0, 500).size() != 128: return "count should be capped at 128"
	# Outline: 4-neighbour border around the figure, input untouched.
	var dot := Image.create(5, 5, false, Image.FORMAT_RGBA8)
	dot.set_pixel(2, 2, Color.RED)
	var outlined: Image = BUILDER.outline(dot)
	if outlined.get_pixel(2, 2) != Color.RED: return "outline should keep the figure"
	for p in [Vector2i(1, 2), Vector2i(3, 2), Vector2i(2, 1), Vector2i(2, 3)]:
		if outlined.get_pixel(p.x, p.y) != Color.BLACK: return "outline pixel %s should be opaque black" % p
	if outlined.get_pixel(1, 1).a != 0.0: return "outline should not fill diagonals"
	if dot.get_pixel(1, 2).a != 0.0: return "outline must not modify its input"
	var corner := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	corner.set_pixel(0, 0, Color.RED)
	var corner_out: Image = BUILDER.outline(corner)
	if corner_out.get_pixel(1, 0) != Color.BLACK or corner_out.get_pixel(0, 1) != Color.BLACK: return "outline at the image corner should work"
	# Grid: last column and row of every cell.
	var grid_sheet := Image.create(8, 4, false, Image.FORMAT_RGBA8)
	BUILDER.draw_grid(grid_sheet, Vector2i(4, 4))
	for p in [Vector2i(3, 0), Vector2i(7, 3), Vector2i(3, 3), Vector2i(0, 3)]:
		if grid_sheet.get_pixel(p.x, p.y).a <= 0.0: return "grid pixel %s expected" % p
	if grid_sheet.get_pixel(0, 0).a != 0.0 or grid_sheet.get_pixel(1, 1).a != 0.0: return "grid should not touch cell interiors"
	# Compose: outline per frame copy, grid on the sheet, inputs untouched.
	var three: Array[Image] = []
	for i in 3:
		var f := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		f.set_pixel(3, 3, Color.RED)
		three.append(f)
	var both: Image = BUILDER.compose(three, true, true)
	if both.get_size() != Vector2i(16, 16): return "compose should build a 2x2 grid of 8x8 cells"
	if both.get_pixel(3, 4) != Color.BLACK: return "compose should outline frame 0"
	if both.get_pixel(7, 0).a <= 0.0: return "compose should draw the grid"
	if three[0].get_pixel(3, 4).a != 0.0: return "compose must not modify input frames"
	var plain: Image = BUILDER.compose(three, false, false)
	if plain.get_data() != BUILDER.build(three, 2).get_data(): return "compose without flags should equal build"
	if BUILDER.compose([] as Array[Image], true, true) != null: return "compose of nothing should be null"
	# Outline must not alter semi-transparent figure pixels (it only adds pixels outside the figure).
	var soft := Image.create(6, 3, false, Image.FORMAT_RGBA8)
	soft.set_pixel(2, 1, Color(1, 0, 0, 1))
	soft.set_pixel(3, 1, Color(1, 0, 0, 0.5))
	var soft_out: Image = BUILDER.outline(soft)
	if soft_out.get_pixel(3, 1).to_rgba32() != soft.get_pixel(3, 1).to_rgba32(): return "semi-transparent figure pixel must stay unchanged, got %s" % soft_out.get_pixel(3, 1)
	if soft_out.get_pixel(2, 1) != Color(1, 0, 0, 1): return "opaque figure pixel must stay unchanged"
	if soft_out.get_pixel(4, 1) != Color.BLACK or soft_out.get_pixel(1, 1) != Color.BLACK: return "outline expected outside the figure"
	# compose must not convert or modify frames that are not RGBA8.
	var rgb_frame := Image.create(4, 4, false, Image.FORMAT_RGB8)
	rgb_frame.fill(Color.RED)
	var rgb_list: Array[Image] = [rgb_frame]
	var rgb_sheet: Image = BUILDER.compose(rgb_list, false, false)
	if rgb_frame.get_format() != Image.FORMAT_RGB8: return "compose must not convert its input frames"
	if rgb_sheet.get_format() != Image.FORMAT_RGBA8 or rgb_sheet.get_pixel(0, 0) != Color.RED: return "compose of an RGB8 frame should give an RGBA8 sheet"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_spritesheet_builder OK")
	quit(0)
