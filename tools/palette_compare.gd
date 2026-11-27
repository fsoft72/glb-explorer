extends SceneTree
## Dev tool (headless OK): shows the palette result next to the original frames of a raw spritesheet PNG.
## Usage: godot --headless --path . -s tools/palette_compare.gd -- <raw sheet png> <frame px> <colors> <out png>
## Output: top = original, below = quantized frames with the palette strip.


## Split a sheet into square cells (skipping empty ones).
func _cells(sheet: Image, cell: int) -> Array[Image]:
	var out: Array[Image] = []
	for y in range(0, sheet.get_height(), cell):
		for x in range(0, sheet.get_width(), cell):
			var frame := sheet.get_region(Rect2i(x, y, cell, cell))
			if frame.get_used_rect().has_area(): out.append(frame)
	return out


## Map frames with one algorithm variant; returns [mapped frames, palette].
func _run(frames: Array[Image], colors: int, variant: Dictionary) -> Array:
	var builder := PaletteBuilder.new()
	for frame in frames: builder.add_frame(PaletteBuilder.harden_alpha(frame))
	var palette := builder.build(colors)
	var mapped: Array[Image] = []
	for frame in frames: mapped.append(builder.apply(PaletteBuilder.harden_alpha(frame)))
	return [mapped, palette]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var sheet := Image.load_from_file(args[0])
	sheet.convert(Image.FORMAT_RGBA8)
	var cell := int(args[1])
	var frames := _cells(sheet, cell)
	var show := [0, 2, 4]
	var variants: Array = [{"name": "palette"}]
	var rows: Array = [["original", frames, PackedColorArray()]]
	for variant in variants:
		var result := _run(frames, int(args[2]), variant)
		rows.append([variant.name, result[0], result[1]])
		print(variant.name, ": ", (result[1] as PackedColorArray).size(), " colors")
	var strip_h := 14
	var out := Image.create(cell * show.size(), (cell + strip_h) * rows.size(), false, Image.FORMAT_RGBA8)
	out.fill(Color(0.35, 0.35, 0.4))
	for r in rows.size():
		var frames_row: Array = rows[r][1]
		for k in show.size():
			out.blend_rect(frames_row[show[k]], Rect2i(0, 0, cell, cell), Vector2i(k * cell, r * (cell + strip_h)))
		var palette: PackedColorArray = rows[r][2]
		for i in palette.size():
			var w := out.get_width() / palette.size()
			out.fill_rect(Rect2i(i * w, r * (cell + strip_h) + cell, w, strip_h), palette[i])
	out.save_png(args[3])
	quit()
