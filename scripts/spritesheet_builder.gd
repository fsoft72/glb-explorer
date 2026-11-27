class_name SpritesheetBuilder
extends RefCounted
## Pure logic for spritesheets: frame times, grid layout and sheet assembly.

const FPS := 12
const MAX_FRAMES := 128


## Number of grid columns for a frame count (ceil of the square root, at least 1).
static func columns_for(count: int) -> int:
	return maxi(1, ceili(sqrt(float(count))))


## Sample times (seconds) for an animation. The last sample is below `length`
## so a looping animation does not repeat its first pose.
static func frame_times(length: float, fps: int = FPS) -> PackedFloat32Array:
	if length <= 0.0: return PackedFloat32Array([0.0])
	var count := clampi(roundi(length * fps), 1, MAX_FRAMES)
	var times := PackedFloat32Array()
	for i in count:
		times.append(i * length / count)
	return times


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
