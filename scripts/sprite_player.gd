class_name SpritePlayer
extends VBoxContainer
## Loops a list of frames on a checkerboard with Play/Pause and a speed slider.
## Speed 1.0 plays at `base_fps` (the real speed of the animation).

const SPEED_MIN := 0.1
const SPEED_MAX := 4.0
const SPEED_STEP := 0.05
const DEFAULT_FPS := 12.0
const VIEW_MIN_SIZE := Vector2(200.0, 200.0)

var play_button := Button.new()
var speed_slider := HSlider.new()
var current_index := 0
var playing := true
var speed := 1.0

var _frames: Array[Image] = []
var _base_fps := DEFAULT_FPS
var _time := 0.0 ## Position in frames (fractional), wraps at the frame count.
var _view := ZoomView.new()
var _texture: ImageTexture = null
var _speed_label := Label.new()
var _frame_label := Label.new()


func _init() -> void:
	_view.custom_minimum_size = VIEW_MIN_SIZE
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_view)
	_frame_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_frame_label)
	var row := HBoxContainer.new()
	play_button.toggle_mode = true
	play_button.button_pressed = true
	play_button.text = "Pause"
	play_button.toggled.connect(_on_play_toggled)
	row.add_child(play_button)
	speed_slider.min_value = SPEED_MIN
	speed_slider.max_value = SPEED_MAX
	speed_slider.step = SPEED_STEP
	speed_slider.value = speed
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.value_changed.connect(set_speed)
	row.add_child(speed_slider)
	add_child(row)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_speed_label)
	_update_labels()


## Show these frames. The position is kept when the frame count is unchanged, otherwise it
## restarts. A non-positive `base_fps` falls back to 12 fps. An empty list clears the player.
func set_frames(frames: Array[Image], base_fps: float) -> void:
	if frames.is_empty():
		clear()
		return
	var same_count := frames.size() == _frames.size()
	_frames = frames
	_base_fps = base_fps if base_fps > 0.0 else DEFAULT_FPS
	if not same_count:
		_time = 0.0
		current_index = 0
	current_index = mini(current_index, _frames.size() - 1)
	_show_current()
	_update_labels()


## Remove all frames.
func clear() -> void:
	_frames = []
	_time = 0.0
	current_index = 0
	_texture = null
	_view.set_texture(null)
	_update_labels()


## Number of frames.
func frame_count() -> int:
	return _frames.size()


## The frame currently shown, or null when there are none.
func current_frame() -> Image:
	return _frames[current_index] if not _frames.is_empty() else null


## Playback speed multiplier (clamped to 0.1..4).
func set_speed(value: float) -> void:
	speed = clampf(value, SPEED_MIN, SPEED_MAX)
	speed_slider.set_value_no_signal(speed)
	_update_labels()


## Advance the animation by `delta` seconds (does nothing when paused or with fewer than 2 frames).
func step(delta: float) -> void:
	if not playing or _frames.size() < 2: return
	_time = fmod(_time + delta * _base_fps * speed, float(_frames.size()))
	var index := int(_time)
	if index == current_index: return
	current_index = index
	_show_current()
	_update_labels()


## Drive the animation while the player is visible.
func _process(delta: float) -> void:
	if is_visible_in_tree(): step(delta)


## Play/Pause button.
func _on_play_toggled(on: bool) -> void:
	playing = on
	play_button.text = "Pause" if on else "Play"


## Put the current frame into the texture (updated in place when the size is unchanged).
func _show_current() -> void:
	var image := _frames[current_index]
	if _texture == null or _texture.get_size() != Vector2(image.get_size()):
		_texture = ImageTexture.create_from_image(image)
		_view.set_texture(_texture)
	else:
		_texture.update(image)
		_view.queue_redraw()


## Refresh the speed and frame labels.
func _update_labels() -> void:
	_speed_label.text = "%.2fx - %.1f fps" % [speed, speed * _base_fps]
	_frame_label.text = "%d / %d" % [current_index + 1, _frames.size()] if not _frames.is_empty() else "no frames"
