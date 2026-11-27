class_name FrameGuide
extends Control
## Outline of the square area that will be exported (centered, side = min(w, h)).

const GUIDE_COLOR := Color(1.0, 1.0, 1.0, 0.8)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Draw the square outline.
func _draw() -> void:
	var side := minf(size.x, size.y)
	var rect := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
	draw_rect(rect, GUIDE_COLOR, false, 2.0)


## Redraw when resized.
func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED: queue_redraw()
