class_name PaletteStrip
extends Control
## Row of equal-width swatches showing the current output palette (hidden when empty).

const STRIP_HEIGHT := 18.0

var _colors := PackedColorArray()


func _init() -> void:
	custom_minimum_size.y = STRIP_HEIGHT
	visible = false


## Show these colors; an empty array hides the strip.
func set_palette(colors: PackedColorArray) -> void:
	_colors = colors
	visible = not colors.is_empty()
	queue_redraw()


## Draw one swatch per color across the control width.
func _draw() -> void:
	if _colors.is_empty(): return
	var width := size.x / _colors.size()
	for i in _colors.size():
		draw_rect(Rect2(i * width, 0.0, ceilf(width), size.y), _colors[i])


## Redraw when resized.
func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED: queue_redraw()
