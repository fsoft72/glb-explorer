class_name CheckerRect
extends Control
## Checkerboard background used to show transparency.

const CELL := 12
const COLOR_A := Color(0.30, 0.30, 0.32)
const COLOR_B := Color(0.38, 0.38, 0.40)


## Draw the checkerboard over the whole control.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_A)
	for y in ceili(size.y / CELL):
		for x in ceili(size.x / CELL):
			if (x + y) % 2 == 1:
				draw_rect(Rect2(x * CELL, y * CELL, CELL, CELL).intersection(Rect2(Vector2.ZERO, size)), COLOR_B)


## Redraw when resized.
func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED: queue_redraw()
