class_name OrbitCamera
extends Camera3D
## Orbit camera: LMB drag orbit, Shift+LMB drag pan, wheel zoom, Home reset.
## Alt+LMB is left to the viewer (it rotates the model).

const DEFAULT_YAW := 0.6
const DEFAULT_PITCH := -0.45
const MAX_PITCH := deg_to_rad(89.0)
const ORBIT_SPEED := 0.006
const PAN_SPEED := 0.0016
const ZOOM_FACTOR := 0.9
const MIN_DISTANCE_RATIO := 0.05
const MAX_DISTANCE_RATIO := 50.0
const VIEW_CULL_MASK := 3 ## Layers 1 (model) and 2 (grid, overlay); never layer 3 (export outline quad).

var target := Vector3.ZERO
var distance := 5.0
var yaw := DEFAULT_YAW
var pitch := DEFAULT_PITCH

var _frame_center := Vector3.ZERO
var _frame_radius := 1.0
var _frame_distance := 5.0
var _frame_yaw := DEFAULT_YAW
var _frame_pitch := DEFAULT_PITCH


func _init() -> void:
	cull_mask = VIEW_CULL_MASK


## Frame a sphere (center, radius) so it fits the view; remembers it for reset().
func frame(center: Vector3, radius: float) -> void:
	_frame_radius = radius if radius > 0.0 else 1.0
	_frame_center = center
	_frame_distance = _frame_radius / sin(deg_to_rad(fov) * 0.5) * 1.1
	_frame_yaw = DEFAULT_YAW
	_frame_pitch = DEFAULT_PITCH
	near = _frame_radius * 0.01
	far = _frame_radius * 500.0
	reset()


## Move to a new target and distance (distance clamped) keeping the current viewing angle,
## and remember this view (target, distance and angle): reset() returns here.
func refocus(new_target: Vector3, new_distance: float) -> void:
	_frame_center = new_target
	_frame_distance = clampf(new_distance, _frame_radius * MIN_DISTANCE_RATIO, _frame_radius * MAX_DISTANCE_RATIO)
	_frame_yaw = yaw
	_frame_pitch = pitch
	reset()


## Restore the last framed state and default viewing angles.
func reset() -> void:
	target = _frame_center
	distance = _frame_distance
	yaw = _frame_yaw
	pitch = _frame_pitch
	_update_transform()


## Orbit around the target by a mouse delta in pixels.
func orbit(delta_pixels: Vector2) -> void:
	yaw -= delta_pixels.x * ORBIT_SPEED
	pitch = clampf(pitch - delta_pixels.y * ORBIT_SPEED, -MAX_PITCH, MAX_PITCH)
	_update_transform()


## Pan the target in the view plane by a mouse delta in pixels.
func pan(delta_pixels: Vector2) -> void:
	var scale := distance * PAN_SPEED
	target += (-basis.x * delta_pixels.x + basis.y * delta_pixels.y) * scale
	_update_transform()


## Zoom by wheel steps (positive = closer); distance is clamped.
func zoom(steps: float) -> void:
	distance = clampf(distance * pow(ZOOM_FACTOR, steps), _frame_radius * MIN_DISTANCE_RATIO, _frame_radius * MAX_DISTANCE_RATIO)
	_update_transform()


## Handle mouse and keyboard input.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) and not event.alt_pressed:
		if event.shift_pressed:
			pan(event.relative)
		else:
			orbit(event.relative)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(-1.0)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_HOME:
		reset()


## Recompute the camera transform from target, yaw, pitch and distance.
func _update_transform() -> void:
	basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
	position = target + basis.z * distance
