class_name FacePointsDialog
extends ConfirmationDialog
## Lets the user click the eyes and the mouth on a front view of the head.

signal points_chosen(points: FacePoints)
signal face_removed
signal automatic_requested ## Forget the choice and look for the face again.
signal view_requested(turn: float, zoom: Rect2) ## Another view is needed: answer with show_view().

const PICTURE_SIZE := 560
const MAX_CLICKS := 4
const TURN_STEP := 90.0
const ZOOM_STEP := 0.75
const MIN_ZOOM := 0.05
const STEPS: Array[String] = [
	"Click the center of one eye.",
	"Click the center of the other eye.",
	"Click the mouth, or its left corner (optional).",
	"Click the other corner of the mouth (optional).",
	"Done. Press OK to use this face.",
]
const MARK_COLOR := Color(0.1, 1.0, 0.9)

var automatic_button: Button = null

var _view: FaceView = null
var _clicks := PackedVector3Array()
var _turn := 0.0
var _zoom := Rect2(0, 0, 1, 1)
var _picture := TextureRect.new()
var _hint := Label.new()


func _init() -> void:
	title = "Face points"
	ok_button_text = "OK"
	var box := VBoxContainer.new()
	box.add_child(_hint)
	_picture.custom_minimum_size = Vector2(PICTURE_SIZE, PICTURE_SIZE)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_picture.mouse_filter = Control.MOUSE_FILTER_STOP
	_picture.gui_input.connect(_on_picture_input)
	_picture.draw.connect(_draw_marks)
	box.add_child(_picture)
	var row := HBoxContainer.new()
	_add_button(row, "Undo click", undo)
	_add_button(row, "Turn 90 degrees", func() -> void: _change_view(_turn + TURN_STEP, Rect2(0, 0, 1, 1)))
	_add_button(row, "Whole view", func() -> void: _change_view(_turn, Rect2(0, 0, 1, 1)))
	automatic_button = _add_button(row, "Automatic", func() -> void:
		hide()
		automatic_requested.emit())
	_add_button(row, "No face", func() -> void:
		hide()
		face_removed.emit())
	box.add_child(row)
	var note := Label.new()
	note.text = "Mouse wheel: zoom. The points are remembered for this model file."
	box.add_child(note)
	add_child(box)
	confirmed.connect(func() -> void: points_chosen.emit(chosen_points()))
	_refresh()


## Start over, for another model or another try.
func restart() -> void:
	_view = null
	_clicks = PackedVector3Array()
	_turn = 0.0
	_zoom = Rect2(0, 0, 1, 1)
	_picture.texture = null
	_refresh()


## Show a view of the head. Clicks already made stay on the model.
func show_view(view: FaceView) -> void:
	_view = view
	_picture.texture = ImageTexture.create_from_image(view.picture())
	_refresh()


## Say why there is no picture.
func show_error(text: String) -> void:
	_hint.text = text


## Add a point at a pixel of the view; ignored beside the model or when all points are set.
func click(pixel: Vector2) -> void:
	if _view == null or _clicks.size() >= MAX_CLICKS or not _view.is_covered(pixel): return
	_clicks.append(_view.point_at(pixel))
	_refresh()


## Remove the last click.
func undo() -> void:
	if _clicks.is_empty(): return
	_clicks.remove_at(_clicks.size() - 1)
	_refresh()


## Number of points clicked so far.
func click_count() -> int:
	return _clicks.size()


## Face made from the clicks, null before both eyes are set.
func chosen_points() -> FacePoints:
	if _view == null or _clicks.size() < 2: return null
	var eyes := _left_to_right(_clicks[0], _clicks[1])
	var mouth: Array = [null, null]
	if _clicks.size() == 3: # one click: the middle of the mouth
		var half: Vector3 = (eyes[1] - eyes[0]) * FacePoints.MOUTH_HALF
		mouth = [_clicks[2] - half, _clicks[2] + half]
	elif _clicks.size() == MAX_CLICKS: mouth = _left_to_right(_clicks[2], _clicks[3])
	return FacePoints.from_clicks(eyes[0], eyes[1], mouth[0], mouth[1], _view.up())


## Two points ordered as seen in the view.
func _left_to_right(a: Vector3, b: Vector3) -> Array:
	return [a, b] if _view.pixel_of(a).x <= _view.pixel_of(b).x else [b, a]


## Add a button to a row and return it.
func _add_button(row: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	row.add_child(button)
	return button


## Ask for another view.
func _change_view(turn: float, zoom: Rect2) -> void:
	_turn = fposmod(turn, 360.0)
	_zoom = zoom
	view_requested.emit(_turn, _zoom)


## Clicks set points, the wheel zooms around the mouse.
func _on_picture_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or _view == null: return
	var at := button.position / _picture.size
	if button.button_index == MOUSE_BUTTON_LEFT: click(at * _view.size)
	elif button.button_index == MOUSE_BUTTON_WHEEL_UP: _zoom_at(at, ZOOM_STEP)
	elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN: _zoom_at(at, 1.0 / ZOOM_STEP)


## Zoom by a factor, keeping the place under the mouse.
func _zoom_at(at: Vector2, factor: float) -> void:
	var side := clampf(_zoom.size.x * factor, MIN_ZOOM, 1.0)
	if is_equal_approx(side, _zoom.size.x): return
	var fixed := _zoom.position + at * _zoom.size
	var corner := (fixed - at * side).clamp(Vector2.ZERO, Vector2.ONE * (1.0 - side))
	_change_view(_turn, Rect2(corner, Vector2.ONE * side))


## Mark the clicked points.
func _draw_marks() -> void:
	if _view == null: return
	for point in _clicks:
		var at := _view.pixel_of(point) / _view.size * _picture.size
		_picture.draw_circle(at, 5.0, MARK_COLOR, false, 2.0)
		_picture.draw_circle(at, 1.0, MARK_COLOR)


## Update the instruction, the marks and the OK button.
func _refresh() -> void:
	_hint.text = STEPS[_clicks.size()] if _view != null else "Loading the front view..."
	get_ok_button().disabled = chosen_points() == null
	_picture.queue_redraw()
