class_name FrameRenderer
extends Node
## Renders animation frames with a transparent background in an offscreen
## SubViewport that shares the viewer's World3D. Grid and skeleton overlay live
## on visual layer 2 and are culled here (cull mask = layer 1 only).

const FRAME_SIZE := 128
const MIN_FRAME_SIZE := 16
const MAX_FRAME_SIZE := 512
const MODEL_LAYER_MASK := 1
const OUTLINE_LAYER := 4 ## Visual layer 3: the outline quad, seen only by the render camera.
const OUTLINE_SHADER := preload("res://shaders/depth_outline.gdshader")
const AMBIENT_COLOR := Color(0.7, 0.7, 0.75)
const AMBIENT_ENERGY := 0.6

var _viewport := SubViewport.new()
var _camera := Camera3D.new()
var _busy := false
var _outline_quad := MeshInstance3D.new()
var _outline_material := ShaderMaterial.new()
var _frame_size := FRAME_SIZE


## Vertical FOV (degrees) of the square render so it covers the centered square
## of side min(w, h) of a view of the given size seen with `fov_deg`.
static func square_fov(fov_deg: float, view_size: Vector2) -> float:
	if view_size.x <= 0.0 or view_size.y <= 0.0: return fov_deg
	var ratio := minf(1.0, view_size.x / view_size.y)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(fov_deg) * 0.5) * ratio))


## Show or hide the depth-edge outline pass drawn into every rendered frame.
func set_outline(on: bool) -> void:
	_outline_quad.visible = on


## True when the outline pass is active.
func is_outline_enabled() -> bool:
	return _outline_quad.visible


## Full-screen quad (child of the render camera) with the depth-edge shader.
func _setup_outline_quad() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_outline_material.shader = OUTLINE_SHADER
	_outline_quad.mesh = quad
	_outline_quad.material_override = _outline_material
	_outline_quad.layers = OUTLINE_LAYER
	_outline_quad.extra_cull_margin = 16384.0
	_outline_quad.visible = false
	_outline_quad.position = Vector3(0.0, 0.0, -1.0)
	_camera.add_child(_outline_quad)


## Set the side (px) of the rendered square frames; applied at the start of the next render.
func set_frame_size(size: int) -> void:
	_frame_size = clampi(size, MIN_FRAME_SIZE, MAX_FRAME_SIZE)


## Create the offscreen viewport and camera, rendering the given world.
func setup(world: World3D) -> void:
	_viewport.size = Vector2i(FRAME_SIZE, FRAME_SIZE)
	_viewport.transparent_bg = true
	_viewport.world_3d = world
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_COLOR
	env.ambient_light_energy = AMBIENT_ENERGY
	_camera.environment = env
	_camera.cull_mask = MODEL_LAYER_MASK | OUTLINE_LAYER
	_camera.current = true
	_viewport.add_child(_camera)
	_setup_outline_quad()
	add_child(_viewport)


## Render one RGBA8 image per time. The camera copies `source`; the animation
## `anim` of `player` is sampled with seek() and the player state (animation,
## position, playing or not) is restored afterwards. Returns an empty array when
## `is_cancelled` (Callable returning bool) becomes true or the player is freed.
func render_frames(source: Camera3D, view_size: Vector2, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, is_cancelled: Callable) -> Array[Image]:
	var out: Array[Image] = []
	while _busy:
		if is_cancelled.call(): return out
		await get_tree().process_frame
	_busy = true
	out = await _render_locked(source, view_size, player, anim, times, is_cancelled)
	_busy = false
	return out


## Wait until the offscreen viewport has been drawn.
func _wait_for_draw() -> void:
	await RenderingServer.frame_post_draw


## Capture the current offscreen frame; null or empty when rendering is unavailable.
func _grab_image() -> Image:
	return _viewport.get_texture().get_image()


## The render loop. Only called while `_busy` is held by render_frames().
func _render_locked(source: Camera3D, view_size: Vector2, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, is_cancelled: Callable) -> Array[Image]:
	var out: Array[Image] = []
	_viewport.size = Vector2i(_frame_size, _frame_size)
	_camera.global_transform = source.global_transform
	_camera.near = source.near
	_camera.far = source.far
	_camera.fov = square_fov(source.fov, view_size)
	_outline_material.set_shader_parameter("near_plane", _camera.near)
	_outline_material.set_shader_parameter("far_plane", _camera.far)
	var use_anim := is_instance_valid(player) and anim != &"" and player.has_animation(anim)
	var saved := save_player_state(player) if use_anim else {}
	if use_anim:
		player.play(anim)
		player.pause()
	for t in times:
		if is_cancelled.call() or (use_anim and not is_instance_valid(player)):
			out.clear()
			break
		if use_anim: player.seek(t, true)
		await get_tree().process_frame
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await _wait_for_draw()
		var img := _grab_image()
		if img == null or img.is_empty():
			out.clear()
			break
		img.convert(Image.FORMAT_RGBA8)
		out.append(img)
	if use_anim and is_instance_valid(player): restore_player_state(player, saved)
	return out


## Remember what the player was doing so a render does not disturb it.
static func save_player_state(player: AnimationPlayer) -> Dictionary:
	var anim := player.current_animation
	var pos := player.current_animation_position if anim != "" else 0.0 # reading it without a current animation logs an error
	return { "anim": anim, "pos": pos, "playing": player.is_playing() }


## Put the player back as it was before the render.
static func restore_player_state(player: AnimationPlayer, saved: Dictionary) -> void:
	if saved.anim == "":
		player.stop()
		return
	player.play(saved.anim)
	player.seek(saved.pos, true)
	if not saved.playing: player.pause()
