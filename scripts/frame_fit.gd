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
	var result := Rect2i()
	var first := true
	for frame in frames:
		var used := frame.get_used_rect()
		if not used.has_area(): continue
		result = used if first else result.merge(used)
		first = false
	return result


## How to move the camera so a figure occupying `used` (pixels of a square frame) fills the frame.
## `clipped_streak` = number of previous consecutive passes in which the figure touched the border:
## the minimum pull-back grows with it (1.15, 1.32, 1.52, ...) because a clipped box hides how
## much of the figure is cut off.
## Returns { "shift": Vector2 px (box center minus frame center, y down),
## "scale": float distance multiplier, "done": bool }.
static func adjustment(used: Rect2i, frame_size: int, clipped_streak: int = 0) -> Dictionary:
	if not used.has_area(): return { "shift": Vector2.ZERO, "scale": 1.0, "done": true }
	var center := Vector2(used.position) + Vector2(used.size) * 0.5
	var shift := center - Vector2(frame_size, frame_size) * 0.5
	var scale := maxf(used.size.x, used.size.y) / (frame_size * FILL)
	if touches_border(used, frame_size): scale = maxf(scale, pow(CLIPPED_MIN_SCALE, 1 + clipped_streak))
	var done := absf(shift.x) < SHIFT_TOLERANCE_PX and absf(shift.y) < SHIFT_TOLERANCE_PX and absf(scale - 1.0) < SCALE_TOLERANCE
	return { "shift": shift, "scale": scale, "done": done }


## True when the visible box touches the border of a square frame (the figure is clipped).
static func touches_border(used: Rect2i, frame_size: int) -> bool:
	return used.has_area() and (used.position.x <= 0 or used.position.y <= 0 or used.end.x >= frame_size or used.end.y >= frame_size)
