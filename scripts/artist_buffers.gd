class_name ArtistBuffers
extends Node
## Renders the data the pixel artist works from. Copies of the model's meshes live in a private
## 3D world, so the viewer never sees them and its meshes, materials and bones are not changed.
## Three cameras write color, normal and depth + part at several times the frame size; canvas
## passes reduce them to one small image per frame.

const GBUFFER_SHADER := preload("res://shaders/artist_gbuffer.gdshader")
const CLASSIFY_SHADER := preload("res://shaders/artist_classify.gdshader")
const PARTS_SHADER := preload("res://shaders/artist_parts.gdshader")
const REDUCE_SHADER := preload("res://shaders/artist_reduce.gdshader")
const PASS_COUNT := 3 ## Color, normal, depth + part (visual layers 1, 2 and 4).
const ALL_PASSES := 7
const KEEP_LIMIT_BYTES := 256 * 1024 * 1024
const DEPTH_ROOM := 1.5 ## Stored depth covers this many model radii, so moving limbs fit.
const FULL_OCCLUSION := 0.10 ## Normalized depth below the surroundings that gives full occlusion.
const BIG_FROM := 192
const SHADER_ZONES := 25 ## Size of the zone array in the shaders.
const NO_IMAGE := "The pixel artist could not read its buffers on this display"
const NO_MODEL := "No model to draw"

var last_error := "" ## Why the last render gave no frames; empty when it worked or was cancelled.

var _world := World3D.new()
var _passes: Array[SubViewport] = []
var _cameras: Array[Camera3D] = []
var _classify := SubViewport.new()
var _parts := SubViewport.new()
var _reduce := SubViewport.new()
var _classify_material := ShaderMaterial.new()
var _parts_material := ShaderMaterial.new()
var _reduce_material := ShaderMaterial.new()
var _stage := Node3D.new() ## Parent of the copies.
var _root: Node3D = null
var _analysis: ModelAnalysis = null
var _bounds := AABB()
var _skeletons: Array = []
var _skeleton_copies: Array[Skeleton3D] = []
var _humanoid: Array[bool] = [] ## Per skeleton.
var _sources: Array[MeshInstance3D] = []
var _copies: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _busy := false
var _kept: Array[Dictionary] = [] ## Per frame: { images: [color, normal, data], depth_span, pixel }.
var _kept_size := 0


func _init() -> void:
	for i in PASS_COUNT:
		var viewport := SubViewport.new()
		var camera := Camera3D.new()
		var environment := Environment.new()
		environment.background_mode = Environment.BG_CLEAR_COLOR
		camera.environment = environment
		camera.cull_mask = 1 << i
		camera.current = true
		viewport.world_3d = _world
		viewport.add_child(camera)
		_classify.add_child(viewport) # nested viewports are drawn before the one that uses them
		_passes.append(viewport)
		_cameras.append(camera)
	_passes[0].add_child(_stage)
	_parts.add_child(_classify)
	_reduce.add_child(_parts)
	add_child(_reduce)
	_add_canvas(_classify, _classify_material, CLASSIFY_SHADER)
	_add_canvas(_parts, _parts_material, PARTS_SHADER)
	_add_canvas(_reduce, _reduce_material, REDUCE_SHADER)
	for viewport in _all_viewports():
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Create the copies for a model. Call it once for every model shown.
func bind_model(root: Node3D, skeletons: Array, analysis: ModelAnalysis) -> void:
	for child in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()
	_skeleton_copies.clear()
	_humanoid.clear()
	_sources.clear()
	_copies.clear()
	_materials.clear()
	drop_kept()
	_root = root
	_skeletons = skeletons
	_analysis = analysis
	_bounds = ModelLoader.compute_bounds(root)
	for skeleton: Skeleton3D in skeletons:
		_skeleton_copies.append(_copy_skeleton(skeleton))
		_humanoid.append(ModelAnalysis.is_humanoid(skeleton))
	var surface_part := ModelAnalysis.FIRST_CHAIN_PART
	for node in ModelLoader.find_nodes(root, &"MeshInstance3D"):
		var source := node as MeshInstance3D
		var mesh := ModelAnalysis.source_mesh(source)
		if mesh == null or mesh.get_surface_count() == 0: continue
		_copy_mesh(source, mesh, surface_part)
		surface_part = mini(surface_part + mesh.get_surface_count(), ModelAnalysis.LAST_PART)


## Mesh copies drawn by the data passes.
func get_copies() -> Array[MeshInstance3D]:
	return _copies


## Skeleton copies, in the order of the model's skeletons.
func get_skeleton_copies() -> Array[Skeleton3D]:
	return _skeleton_copies


## Render one ArtistFrame per time. The view is the centered square of `source`, as in
## FrameRenderer. Returns an empty array when cancelled, or on failure with `last_error` set.
func render(source: Camera3D, view_size: Vector2, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, size: int, settings: ArtistSettings, is_cancelled: Callable) -> Array[ArtistFrame]:
	if not await _acquire(is_cancelled): return [] as Array[ArtistFrame]
	drop_kept()
	last_error = "" if is_instance_valid(_root) else NO_MODEL
	var out: Array[ArtistFrame] = []
	if last_error == "": out = await _render_locked(source, view_size, player, anim, times, size, settings, is_cancelled)
	if out.is_empty(): drop_kept()
	_busy = false
	return out


## True when reduce_again() can be used.
func has_kept_buffers() -> bool:
	return not _kept.is_empty()


## Forget the full-size buffers.
func drop_kept() -> void:
	_kept.clear()


## Make the frames again from the kept buffers, for example with another precision.
func reduce_again(settings: ArtistSettings, is_cancelled: Callable) -> Array[ArtistFrame]:
	var out: Array[ArtistFrame] = []
	if not await _acquire(is_cancelled): return out
	last_error = "" if has_kept_buffers() else NO_IMAGE
	var kept := _kept.duplicate()
	if not kept.is_empty(): _prepare_reduction(_kept_size, settings, kept[0].depth_span)
	for entry in kept:
		_set_inputs(entry.images.map(func(image: Image) -> Texture2D: return ImageTexture.create_from_image(image)))
		for viewport in _canvas_viewports(): viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await _wait_for_draw()
		var image := _grab(_reduce)
		if is_cancelled.call() or not ArtistFrame.is_valid(image, _kept_size):
			if not is_cancelled.call(): last_error = NO_IMAGE
			out.clear()
			break
		out.append(ArtistFrame.decode(image, _kept_size, entry.depth_span, entry.pixel))
	_busy = false
	return out


## Scale of each exaggerated body part (part id to factor) at a frame size.
static func part_scales(settings: ArtistSettings, size: int) -> Dictionary:
	if not settings.exaggerate: return {}
	var values := ArtistSettings.values_for(size)
	return {
		ModelAnalysis.Part.HEAD: values.head,
		ModelAnalysis.Part.LEFT_HAND: values.hand,
		ModelAnalysis.Part.RIGHT_HAND: values.hand,
		ModelAnalysis.Part.LEFT_FOOT: values.foot,
		ModelAnalysis.Part.RIGHT_FOOT: values.foot,
	}


## Copy the current transforms, visibility, blend shapes and bone poses of the model. `scales`
## enlarges body parts of a person, see part_scales().
func sync_poses(scales: Dictionary = {}) -> void:
	for i in _skeletons.size():
		var from := _skeletons[i] as Skeleton3D
		var to := _skeleton_copies[i]
		to.global_transform = from.global_transform
		for bone in from.get_bone_count():
			to.set_bone_pose_position(bone, from.get_bone_pose_position(bone))
			to.set_bone_pose_rotation(bone, from.get_bone_pose_rotation(bone))
			to.set_bone_pose_scale(bone, from.get_bone_pose_scale(bone) * _bone_scale(i, bone, scales))
	for i in _sources.size():
		var from := _sources[i]
		var to := _copies[i]
		to.global_transform = from.global_transform
		to.visible = from.is_visible_in_tree()
		for shape in mini(from.get_blend_shape_count(), to.get_blend_shape_count()):
			to.set_blend_shape_value(shape, from.get_blend_shape_value(shape))


## Extra scale of a bone: only the first bone of a part, the ones below it follow.
func _bone_scale(skeleton_index: int, bone: int, scales: Dictionary) -> float:
	var skeleton := _skeletons[skeleton_index] as Skeleton3D
	if scales.is_empty() or not _humanoid[skeleton_index]: return 1.0
	var parts := _analysis.bone_parts[skeleton_index]
	var parent := skeleton.get_bone_parent(bone)
	if parent >= 0 and parts[parent] == parts[bone]: return 1.0
	return scales.get(parts[bone], 1.0)


## Wait until the viewports have been drawn.
func _wait_for_draw() -> void:
	await RenderingServer.frame_post_draw


## Read a viewport back; null or empty when rendering is unavailable.
func _grab(viewport: SubViewport) -> Image:
	return viewport.get_texture().get_image()


## True for a readback with pixels.
func _is_usable(image: Image) -> bool:
	return image != null and not image.is_empty()


## Wait for a running render to end. False when cancelled meanwhile.
func _acquire(is_cancelled: Callable) -> bool:
	while _busy:
		if is_cancelled.call(): return false
		await get_tree().process_frame
	_busy = true
	return true


## The viewports of the reduction, in drawing order.
func _canvas_viewports() -> Array[SubViewport]:
	return [_classify, _parts, _reduce]


## Every viewport, in drawing order.
func _all_viewports() -> Array[SubViewport]:
	return _passes + _canvas_viewports()


## Put a full-size rectangle with a shader into a viewport.
func _add_canvas(viewport: SubViewport, material: ShaderMaterial, shader: Shader) -> void:
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	material.shader = shader
	rect.material = material
	viewport.add_child(rect)


## Copy the bones of a skeleton (not its children).
func _copy_skeleton(source: Skeleton3D) -> Skeleton3D:
	var copy := Skeleton3D.new()
	for bone in source.get_bone_count(): copy.add_bone(source.get_bone_name(bone))
	for bone in source.get_bone_count():
		copy.set_bone_parent(bone, source.get_bone_parent(bone))
		copy.set_bone_rest(bone, source.get_bone_rest(bone))
	copy.motion_scale = source.motion_scale
	_stage.add_child(copy)
	return copy


## Add the copy of one mesh instance with a data material on every surface.
func _copy_mesh(source: MeshInstance3D, mesh: Mesh, surface_part: int) -> void:
	var copy := MeshInstance3D.new()
	var skeleton_index := _skeletons.find(source.get_node_or_null(source.skeleton))
	var is_skinned := skeleton_index >= 0 and source.skin != null and mesh is ArrayMesh
	copy.mesh = _add_bone_parts(mesh as ArrayMesh, source.skin, skeleton_index) if is_skinned else mesh
	copy.layers = ALL_PASSES
	copy.extra_cull_margin = source.extra_cull_margin
	_stage.add_child(copy)
	if skeleton_index >= 0:
		copy.skin = source.skin
		copy.skeleton = copy.get_path_to(_skeleton_copies[skeleton_index])
	for surface in mesh.get_surface_count():
		var material := _make_material(ModelAnalysis.surface_material(source, mesh, surface))
		material.set_shader_parameter("has_bone_parts", is_skinned)
		material.set_shader_parameter("surface_part", float(mini(surface_part + surface, ModelAnalysis.LAST_PART)))
		copy.set_surface_override_material(surface, material)
		_materials.append(material)
	_sources.append(source)
	_copies.append(copy)


## Data material with the look of a surface: color, texture, vertex colors, emission, cutout.
func _make_material(source: Material) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = GBUFFER_SHADER
	var base := source as BaseMaterial3D
	if base == null:
		out.set_shader_parameter("use_vertex_color", source == null)
		return out
	out.set_shader_parameter("albedo", base.albedo_color)
	if base.albedo_texture != null: out.set_shader_parameter("albedo_tex", base.albedo_texture)
	out.set_shader_parameter("use_vertex_color", base.vertex_color_use_as_albedo)
	out.set_shader_parameter("cutout", base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
	out.set_shader_parameter("uv_scale", Vector2(base.uv1_scale.x, base.uv1_scale.y))
	out.set_shader_parameter("uv_offset", Vector2(base.uv1_offset.x, base.uv1_offset.y))
	if base.emission_enabled:
		out.set_shader_parameter("emission", base.emission)
		out.set_shader_parameter("emission_energy", base.emission_energy_multiplier)
		if base.emission_texture != null: out.set_shader_parameter("emission_tex", base.emission_texture)
	return out


## Copy of a skinned mesh with, per vertex, its rest position and the part of its strongest bone.
func _add_bone_parts(mesh: ArrayMesh, skin: Skin, skeleton_index: int) -> ArrayMesh:
	var skeleton := _skeletons[skeleton_index] as Skeleton3D
	var bone_parts := _analysis.bone_parts[skeleton_index]
	var bind_parts := PackedInt32Array()
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		if bone < 0: bone = skeleton.find_bone(skin.get_bind_name(bind))
		bind_parts.append(bone_parts[bone] if bone >= 0 else ModelAnalysis.Part.TORSO)
	var out := ArrayMesh.new()
	out.blend_shape_mode = mesh.blend_shape_mode
	for shape in mesh.get_blend_shape_count(): out.add_blend_shape(mesh.get_blend_shape_name(shape))
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		arrays[Mesh.ARRAY_CUSTOM0] = _vertex_parts(arrays, bind_parts)
		var flags := mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(surface), arrays, mesh.surface_get_blend_shape_arrays(surface), {}, flags)
	return out


## Rest position (xyz) and part id (w) of every vertex.
func _vertex_parts(arrays: Array, bind_parts: PackedInt32Array) -> PackedFloat32Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var has_bones: bool = arrays[Mesh.ARRAY_BONES] != null and arrays[Mesh.ARRAY_WEIGHTS] != null
	var bones := PackedInt32Array(arrays[Mesh.ARRAY_BONES]) if has_bones else PackedInt32Array()
	var weights := PackedFloat32Array(arrays[Mesh.ARRAY_WEIGHTS]) if has_bones else PackedFloat32Array()
	var per_vertex := bones.size() / maxi(vertices.size(), 1)
	var out := PackedFloat32Array()
	out.resize(vertices.size() * 4)
	for v in vertices.size():
		var first := v * per_vertex
		var best := first
		for k in range(first + 1, first + per_vertex): if weights[k] > weights[best]: best = k
		var position := vertices[v]
		out[v * 4] = position.x
		out[v * 4 + 1] = position.y
		out[v * 4 + 2] = position.z
		out[v * 4 + 3] = bind_parts[bones[best]] if per_vertex > 0 else ModelAnalysis.Part.TORSO
	return out


## The render loop. Only called while `_busy` is held.
func _render_locked(source: Camera3D, view_size: Vector2, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, size: int, settings: ArtistSettings, is_cancelled: Callable) -> Array[ArtistFrame]:
	var out: Array[ArtistFrame] = []
	var depth := _place_cameras(source, view_size)
	var pixel: float = 2.0 * depth.middle * tan(deg_to_rad(_cameras[0].fov) * 0.5) / size * _analysis.scale
	var span: float = depth.span * _analysis.scale
	_prepare_reduction(size, settings, span)
	for viewport in _passes: viewport.size = Vector2i.ONE * size * _cell(size)
	_set_inputs(_passes.map(func(viewport: SubViewport) -> Texture2D: return viewport.get_texture()))
	var scales := part_scales(settings, size)
	var keep := _buffer_bytes(size) * times.size() <= KEEP_LIMIT_BYTES
	var use_anim := is_instance_valid(player) and anim != &"" and player.has_animation(anim)
	var saved := FrameRenderer.save_player_state(player) if use_anim else {}
	if use_anim:
		player.play(anim)
		player.pause()
	for t in times:
		if is_cancelled.call() or not is_instance_valid(_root) or (use_anim and not is_instance_valid(player)):
			out.clear()
			break
		if use_anim: player.seek(t, true)
		sync_poses(scales)
		await get_tree().process_frame # lets the copied skeletons update
		for viewport in _all_viewports(): viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await _wait_for_draw()
		var image := _grab(_reduce)
		var full: Array = _passes.map(_grab) if keep else []
		if not ArtistFrame.is_valid(image, size) or not full.all(_is_usable):
			last_error = NO_IMAGE
			out.clear()
			break
		out.append(ArtistFrame.decode(image, size, span, pixel))
		if keep: _kept.append({ "images": full, "depth_span": span, "pixel": pixel })
	_kept_size = size
	if use_anim and is_instance_valid(player): FrameRenderer.restore_player_state(player, saved)
	return out


## Texels per pixel side.
static func _cell(size: int) -> int:
	return ArtistSettings.values_for(size).supersample


## Memory of the three full-size buffers of one frame.
static func _buffer_bytes(size: int) -> int:
	var side := size * _cell(size)
	return side * side * 4 * PASS_COUNT


## Copy the source view to the pass cameras and set the depth range around the model.
## Returns { middle: view distance of the model center, span: stored depth range }, in world units.
func _place_cameras(source: Camera3D, view_size: Vector2) -> Dictionary:
	var fov := FrameRenderer.square_fov(source.fov, view_size)
	var center := _root.global_transform * _bounds.get_center()
	var radius := maxf(_bounds.size.length() * 0.5 * DEPTH_ROOM, 0.001)
	var middle := maxf(-(source.global_transform.affine_inverse() * center).z, 0.001)
	for camera in _cameras:
		camera.global_transform = source.global_transform
		camera.near = source.near
		camera.far = source.far
		camera.fov = fov
	for material in _materials:
		material.set_shader_parameter("depth_start", middle - radius)
		material.set_shader_parameter("depth_span", radius * 2.0)
	return { "middle": middle, "span": radius * 2.0 }


## Set the sizes and the parameters of the canvas passes.
func _prepare_reduction(size: int, settings: ArtistSettings, depth_span: float) -> void:
	var cell := _cell(size)
	var precise := ArtistSettings.factor(settings.precision)
	_classify.size = Vector2i.ONE * size * cell
	_parts.size = Vector2i.ONE * size
	_reduce.size = Vector2i(size * ArtistFrame.TILES, size)
	var zones := _analysis.zones_for(settings.precision)
	var padded := zones.duplicate()
	padded.resize(SHADER_ZONES)
	for material: ShaderMaterial in [_classify_material, _reduce_material]:
		material.set_shader_parameter("zones", padded)
		material.set_shader_parameter("zone_count", zones.size())
	for material: ShaderMaterial in [_parts_material, _reduce_material]:
		material.set_shader_parameter("frame_size", size)
		material.set_shader_parameter("cell", cell)
		material.set_shader_parameter("vote_sigma", cell * 0.5 * (1.0 - 0.45 * precise))
	_parts_material.set_shader_parameter("cover_sigma", cell * (0.42 - 0.16 * precise))
	_parts_material.set_shader_parameter("humanoid", _analysis.humanoid)
	_reduce_material.set_shader_parameter("shade_sigma", cell * (1.3 if size >= BIG_FROM else 0.9) * (1.0 - 0.55 * precise))
	_reduce_material.set_shader_parameter("relief_sigma", cell * 0.4)
	_reduce_material.set_shader_parameter("occlusion", ArtistSettings.values_for(size).occlusion)
	_reduce_material.set_shader_parameter("occlusion_depth", FULL_OCCLUSION / depth_span)


## Connect color, normal and data textures (live viewports or kept images) to the canvas passes.
func _set_inputs(textures: Array) -> void:
	_classify_material.set_shader_parameter("color_tex", textures[0])
	_classify_material.set_shader_parameter("data_tex", textures[2])
	_parts_material.set_shader_parameter("class_tex", _classify.get_texture())
	_reduce_material.set_shader_parameter("color_tex", textures[0])
	_reduce_material.set_shader_parameter("normal_tex", textures[1])
	_reduce_material.set_shader_parameter("data_tex", textures[2])
	_reduce_material.set_shader_parameter("class_tex", _classify.get_texture())
	_reduce_material.set_shader_parameter("parts_tex", _parts.get_texture())
