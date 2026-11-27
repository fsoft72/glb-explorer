class_name SpritesheetBuilder
extends RefCounted
## Pure logic for spritesheets: frame times, grid layout and sheet assembly.

const FPS := 12
const MAX_FRAMES := 128
const GRID_COLOR := Color(1.0, 1.0, 1.0, 0.6)
const OUTLINE_OFFSETS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Number of grid columns for a frame count (ceil of the square root, at least 1).
static func columns_for(count: int) -> int:
	return maxi(1, ceili(sqrt(float(count))))


## Automatic frame count for an animation length (at FPS, between 1 and MAX_FRAMES).
static func auto_count(length: float) -> int:
	if length <= 0.0: return 1
	return clampi(roundi(length * FPS), 1, MAX_FRAMES)


## Sample times (seconds) for `count` frames spread over `length`. The last sample
## is below `length` so a looping animation does not repeat its first pose.
static func times_for_count(length: float, count: int) -> PackedFloat32Array:
	if length <= 0.0: return PackedFloat32Array([0.0])
	var n := clampi(count, 1, MAX_FRAMES)
	var times := PackedFloat32Array()
	for i in n:
		times.append(i * length / n)
	return times


## Sample times for the automatic frame count.
static func frame_times(length: float, _fps: int = FPS) -> PackedFloat32Array:
	return times_for_count(length, auto_count(length))


## Assemble frames into one RGBA8 sheet; empty cells stay transparent.
## Returns null when there are no frames.
static func build(frames: Array[Image], columns: int) -> Image:
	if frames.is_empty(): return null
	var cols := maxi(1, columns)
	var rows := ceili(float(frames.size()) / cols)
	var cell := frames[0].get_size()
	var sheet := Image.create(cell.x * cols, cell.y * rows, false, Image.FORMAT_RGBA8)
	for i in frames.size():
		var frame := frames[i]
		if frame.get_format() != Image.FORMAT_RGBA8: frame.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(frame, Rect2i(Vector2i.ZERO, cell), Vector2i((i % cols) * cell.x, (i / cols) * cell.y))
	return sheet


## Copy of `frame` with a 1 px border (4-neighbour dilation of every pixel with
## alpha > 0) drawn outside the figure in `color`. The input is not modified.
static func outline(frame: Image, color: Color = Color.BLACK) -> Image:
	var rect := Rect2i(Vector2i.ZERO, frame.get_size())
	var src := frame
	if src.get_format() != Image.FORMAT_RGBA8:
		src = frame.duplicate()
		src.convert(Image.FORMAT_RGBA8)
	var base := Image.create(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	base.fill(color)
	var out := Image.create(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	for offset in OUTLINE_OFFSETS:
		out.blit_rect_mask(base, src, rect, offset)
	# Figure pixels are copied as they are (not blended over the border), so soft edges stay soft.
	out.blit_rect_mask(src, src, rect, Vector2i.ZERO)
	return out


## Blend 1 px lines over the last column and last row of every cell (in place).
static func draw_grid(sheet: Image, cell: Vector2i, color: Color = GRID_COLOR) -> void:
	if cell.x <= 0 or cell.y <= 0: return
	var vertical := Image.create(1, sheet.get_height(), false, Image.FORMAT_RGBA8)
	vertical.fill(color)
	var horizontal := Image.create(sheet.get_width(), 1, false, Image.FORMAT_RGBA8)
	horizontal.fill(color)
	for x in range(cell.x - 1, sheet.get_width(), cell.x):
		sheet.blend_rect(vertical, Rect2i(0, 0, 1, sheet.get_height()), Vector2i(x, 0))
	for y in range(cell.y - 1, sheet.get_height(), cell.y):
		sheet.blend_rect(horizontal, Rect2i(0, 0, sheet.get_width(), 1), Vector2i(0, y))


## Final sheet: optional outline per frame (on copies), grid layout, optional grid lines.
## Returns null when there are no frames.
static func compose(frames: Array[Image], with_outline: bool, with_grid: bool) -> Image:
	if frames.is_empty(): return null
	var prepared: Array[Image] = []
	for frame in frames:
		if with_outline:
			prepared.append(outline(frame))
		elif frame.get_format() == Image.FORMAT_RGBA8:
			prepared.append(frame) # build() only reads it: no copy
		else:
			var converted := frame.duplicate() as Image
			converted.convert(Image.FORMAT_RGBA8)
			prepared.append(converted)
	var sheet := build(prepared, columns_for(prepared.size()))
	if with_grid: draw_grid(sheet, frames[0].get_size())
	return sheet
