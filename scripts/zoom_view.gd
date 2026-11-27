class_name ZoomView
extends CheckerRect
## Checkerboard view of a texture with wheel zoom (around the cursor), left-drag
## pan and double-click fit. Uses nearest filtering so pixels stay crisp.

const ZOOM_MIN := 0.25
const ZOOM_MAX := 16.0
const ZOOM_STEP := 1.25

var zoom := 1.0
var view_offset := Vector2.ZERO

var _texture: Texture2D = null
var _fitted := true


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK # clicking the preview commits a value typed in a SpinBox


## Show a texture. Refits when its size changes, otherwise keeps zoom and offset.
func set_texture(tex: Texture2D) -> void:
	var old_size := _texture.get_size() if _texture != null else Vector2.ZERO
	_texture = tex
	if tex != null and tex.get_size() != old_size: fit()
	queue_redraw()


## Zoom so the whole texture is visible, centered.
func fit() -> void:
	if _texture == null or size.x <= 0.0 or size.y <= 0.0: return
	zoom = _fit_zoom()
	view_offset = (size - _texture.get_size() * zoom) * 0.5
	_fitted = true
	queue_redraw()


## Multiply the zoom by `factor`, keeping the texture point under `point` fixed.
func zoom_at(factor: float, point: Vector2) -> void:
	if _texture == null: return
	var fit_zoom := _fit_zoom()
	var tex_point := (point - view_offset) / zoom
	zoom = clampf(zoom * factor, minf(ZOOM_MIN, fit_zoom), maxf(ZOOM_MAX, fit_zoom))
	view_offset = point - tex_point * zoom
	_fitted = false
	queue_redraw()


## Zoom that fits the texture in the control (0 when there is nothing to fit).
func _fit_zoom() -> float:
	if _texture == null or size.x <= 0.0 or size.y <= 0.0: return 0.0
	var tex_size := _texture.get_size()
	return minf(size.x / tex_size.x, size.y / tex_size.y)


## Wheel zoom, left-drag pan, double click fit.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(ZOOM_STEP, event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(1.0 / ZOOM_STEP, event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
			fit()
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		view_offset += event.relative
		_fitted = false
		queue_redraw()


## Keep the texture fitted while the control is resized and still fitted.
func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _fitted: fit()


## Checkerboard, then the scaled texture.
func _draw() -> void:
	super._draw()
	if _texture == null: return
	draw_texture_rect(_texture, Rect2(view_offset, _texture.get_size() * zoom), false)
