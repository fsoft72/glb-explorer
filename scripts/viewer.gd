class_name Viewer
extends Node3D
## 3D scene: camera, lights, grid, the model pivot and the skeleton overlay.

signal rotation_changed(degrees: Vector3)
signal model_shown(result: Dictionary)

const ALT_ROTATE_SPEED := 0.4
const GRID_HALF_SIZE := 10
const GRID_COLOR := Color(0.35, 0.35, 0.4)
const HELPER_LAYER := 2 ## Visual layer for grid and overlay (hidden from exported frames).
const BACKGROUND_COLOR := Color(0.16, 0.17, 0.2)

var camera := OrbitCamera.new()
var pivot := Node3D.new()
var overlay := SkeletonOverlay.new()
var grid: MeshInstance3D
var anim_player: AnimationPlayer = null


func _ready() -> void:
	camera.current = true
	add_child(camera)
	add_child(pivot)
	overlay.layers = HELPER_LAYER
	add_child(overlay)
	grid = _make_grid()
	add_child(grid)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	add_child(light)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BACKGROUND_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.75)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	camera.frame(Vector3.ZERO, 1.0)


## Replace the displayed model with a ModelLoader result and frame it.
func show_model(result: Dictionary) -> void:
	for child in pivot.get_children():
		pivot.remove_child(child)
		child.queue_free()
	var model: Node3D = result.root
	var bounds: AABB = result.bounds
	model.position = -bounds.get_center()
	pivot.add_child(model)
	pivot.rotation_degrees = Vector3.ZERO
	anim_player = result.anim_player
	overlay.bind(result.skeletons)
	camera.frame(Vector3.ZERO, bounds.size.length() * 0.5)
	model_shown.emit(result)


## Show or hide the ground grid.
func set_grid_visible(on: bool) -> void:
	grid.visible = on


## Rotate the model pivot (degrees).
func set_model_rotation(degrees: Vector3) -> void:
	pivot.rotation_degrees = degrees


## Alt + left drag rotates the model (horizontal = Y axis, vertical = X axis).
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion): return
	if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT) or not event.alt_pressed: return
	var rot := pivot.rotation_degrees
	rot.y = wrapf(rot.y + event.relative.x * ALT_ROTATE_SPEED, -180.0, 180.0)
	rot.x = wrapf(rot.x + event.relative.y * ALT_ROTATE_SPEED, -180.0, 180.0)
	pivot.rotation_degrees = rot
	rotation_changed.emit(rot)


## Ground grid on the XZ plane.
func _make_grid() -> MeshInstance3D:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = GRID_COLOR
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(-GRID_HALF_SIZE, GRID_HALF_SIZE + 1):
		im.surface_add_vertex(Vector3(i, 0, -GRID_HALF_SIZE))
		im.surface_add_vertex(Vector3(i, 0, GRID_HALF_SIZE))
		im.surface_add_vertex(Vector3(-GRID_HALF_SIZE, 0, i))
		im.surface_add_vertex(Vector3(GRID_HALF_SIZE, 0, i))
	im.surface_end()
	var grid := MeshInstance3D.new()
	grid.mesh = im
	grid.layers = HELPER_LAYER
	return grid
