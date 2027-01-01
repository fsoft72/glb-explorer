class_name FrameFit
extends RefCounted
## Pure maths for fitting the export camera to the real (rendered) extent of the figure.

const FILL := 0.9 ## Fraction of the frame the largest side of the figure should fill.
const PASS_LIMIT := 5 ## Maximum number of fit passes (render, measure, adjust).
const SHIFT_TOLERANCE_PX := 2.0
const SCALE_TOLERANCE := 0.08
const CLIPPED_MIN_SCALE := 1.15 ## Pull back at least this much when the figure touches the frame border (more overshoots and oscillates).


## Union of the visible (alpha > 0) areas of all frames; an empty Rect2i when nothing is visible.
static func union_rect(frames: Array[Image]) -> Rect2i:
	var boxes: Array[Rect2i] = []
	for frame in frames: boxes.append(frame.get_used_rect())
	return merge_boxes(boxes)


## Union of boxes, ignoring the empty ones.
static func merge_boxes(boxes: Array[Rect2i]) -> Rect2i:
	var result := Rect2i()
	var first := true
	for used in boxes:
		if not used.has_area(): continue
		result = used if first else result.merge(used)
		first = false
	return result


## How to move the camera so a figure occupying `used` (pixels of a square frame) fills the frame.
## `clipped_streak` = number of previous consecutive passes in which the figure touched the border:
## the minimum pull-back grows with it (1.15, 1.32, 1.52, ...) because a clipped box hides how
## much of the figure is cut off.
## `margin` = pixels to leave free on every side (room for the outer line).
## Returns { "shift": Vector2 px (box center minus frame center, y down),
## "scale": float distance multiplier, "done": bool }.
static func adjustment(used: Rect2i, frame_size: int, clipped_streak: int = 0, margin: int = 0) -> Dictionary:
	if not used.has_area(): return { "shift": Vector2.ZERO, "scale": 1.0, "done": true }
	var center := Vector2(used.position) + Vector2(used.size) * 0.5
	var shift := center - Vector2(frame_size, frame_size) * 0.5
	var scale := maxf(used.size.x, used.size.y) / minf(frame_size * FILL, maxi(frame_size - 2 * margin, 1))
	if touches_border(used, frame_size): scale = maxf(scale, pow(CLIPPED_MIN_SCALE, 1 + clipped_streak))
	var done := absf(shift.x) < SHIFT_TOLERANCE_PX and absf(shift.y) < SHIFT_TOLERANCE_PX and absf(scale - 1.0) < SCALE_TOLERANCE
	done = done and has_margin(used, frame_size, margin)
	return { "shift": shift, "scale": scale, "done": done }


## True when at least `margin` pixels are free on every side of the box.
static func has_margin(used: Rect2i, frame_size: int, margin: int) -> bool:
	return margin <= 0 or Rect2i(0, 0, frame_size, frame_size).grow(-margin).encloses(used)


## True when the visible box touches the border of a square frame (the figure is clipped).
static func touches_border(used: Rect2i, frame_size: int) -> bool:
	return used.has_area() and (used.position.x <= 0 or used.position.y <= 0 or used.end.x >= frame_size or used.end.y >= frame_size)
