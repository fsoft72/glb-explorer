class_name ArtistBuffers
extends Node
## Renders the data the pixel artist works from. Copies of the model's meshes live in a private
## 3D world, so the viewer never sees them and its meshes, materials and bones are not changed.
## Three cameras write color, normal and depth + part at several times the frame size; canvas
## passes reduce them to one small image per frame.

const CHANNELS: Array[Vector4] = [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.3333, 0.3333, 0.3333, 0)] ## By BaseMaterial3D.TextureChannel.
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
const FACE_VIEW_SIZE := 800
const FACE_FOV := 10.0
const FACE_ROOM := 1.15 ## Size of the head view relative to the head.
const HEAD_SHARES: Array[float] = [0.18, 0.26, 0.38, 0.55, 0.8] ## Possible head sizes, as shares of the figure's height.
const SHADER_ZONES := 25 ## Size of the zone array in the shaders.
const NO_IMAGE := "The pixel artist could not read its buffers on this display"
const NO_MODEL := "No model to draw"

static var _culled_shaders := {} ## Cull mode to data shader.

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
var _head_skeleton := -1 ## Skeleton and bone that carry the face points; -1 = the model itself.
var _head_bone := -1
var _sources: Array[MeshInstance3D] = []
var _copies: Array[MeshInstance3D] = []
var _holders: Array[Dictionary] = [] ## Per mesh: bone that carries it, see _find_holder().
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
	_holders.clear()
	_materials.clear()
	drop_kept()
	_root = root
	_skeletons = skeletons
	_analysis = analysis
	_bounds = ModelLoader.compute_bounds(root)
	for skeleton: Skeleton3D in skeletons:
		_skeleton_copies.append(_copy_skeleton(skeleton))
		_humanoid.append(ModelAnalysis.is_humanoid(skeleton))
	_find_head_bone()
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
		out.append(ArtistFrame.pack(image, _kept_size, entry.depth_span, entry.pixel))
		out[-1].place_like(entry.view)
	_busy = false
	return out


## Front view of the head in the rest pose, for finding and choosing face points. `turn` = degrees
## around the vertical axis; `zoom` = Rect2 in the unit square of the full view to show. Null on
## failure or when there is no model. The kept buffers stay valid.
func render_face(turn: float = 0.0, zoom: Rect2 = Rect2(0, 0, 1, 1)) -> FaceView:
	if not await _acquire(func() -> bool: return false): return null
	var view: FaceView = null
	if await _take_rest_pose(): view = await _render_face_locked(turn, zoom)
	_busy = false
	return view


## Look for a face: on the head of a person, otherwise near the top of the figure at several
## sizes. Returns the result of FaceFinder.detect() plus the `view` it was found in and its `zoom`.
func find_face() -> Dictionary:
	var best := { "points": null, "confidence": 0.0, "view": null, "zoom": Rect2(0, 0, 1, 1) }
	var whole := await render_face()
	if whole == null: return best
	best.view = whole
	var zooms: Array[Rect2] = [Rect2(0, 0, 1, 1)]
	if not _has_head_part(): zooms = _top_zooms(whole)
	for zoom in zooms:
		var view := whole if zoom == Rect2(0, 0, 1, 1) else await render_face(0.0, zoom)
		if view == null: continue
		var found := FaceFinder.detect(view)
		if found.confidence > best.confidence: best = { "points": found.points, "confidence": found.confidence, "view": view, "zoom": zoom }
		if best.confidence >= FaceFinder.ENOUGH: break # the closest view that works is the most exact
	return best


## Square parts of a front view, hanging from the top of the figure.
func _top_zooms(view: FaceView) -> Array[Rect2]:
	var box := Rect2()
	for y in range(0, view.size, 4):
		for x in range(0, view.size, 4):
			if not view.is_covered(Vector2(x, y)): continue
			box = box.expand(Vector2(x, y)) if box.has_area() else Rect2(x, y, 1, 1)
	var out: Array[Rect2] = []
	for share: float in HEAD_SHARES:
		var side := box.size.y * share
		var middle := _mean_column(view, box.position.y, side * 0.6)
		var corner := Vector2(middle - side * 0.5, box.position.y - side * 0.08)
		out.append(Rect2(corner / view.size, Vector2.ONE * side / view.size))
	return out


## Mean column of the covered pixels in some rows.
func _mean_column(view: FaceView, from: float, height: float) -> float:
	var sum := 0.0
	var count := 0
	for y in range(int(from), mini(int(from + height), view.size), 2):
		for x in range(0, view.size, 2):
			if not view.is_covered(Vector2(x, y)): continue
			sum += x
			count += 1
	return sum / count if count > 0 else view.size * 0.5


## View straight at a face given by its points, for reading its colors. Null on failure.
func render_points(points: FacePoints) -> FaceView:
	if not await _acquire(func() -> bool: return false): return null
	var view: FaceView = null
	if await _take_rest_pose():
		var seen := points.transformed(_anchor())
		var eyes := (seen.eye_a + seen.eye_b) * 0.5
		var right := (seen.eye_b - seen.eye_a).normalized()
		var up := eyes - (seen.mouth0 + seen.mouth1) * 0.5
		up = (up - right * up.dot(right)).normalized()
		if right != Vector3.ZERO and up != Vector3.ZERO:
			view = await _draw_face_view(Basis(right, up, right.cross(up)), eyes, seen.eye_a.distance_to(seen.eye_b) * FacePoints.HEAD_RADIUS * FACE_ROOM, _model_radius())
	_busy = false
	return view


## Put the copies in the rest pose of the model. False when there is nothing to draw.
func _take_rest_pose() -> bool:
	if not is_instance_valid(_root) or _copies.is_empty(): return false
	sync_poses()
	for copy in _skeleton_copies: copy.reset_bone_poses()
	_place_copies()
	await get_tree().process_frame # lets the copied skeletons update
	return is_instance_valid(_root)


## Half the diagonal of the model, in world units.
func _model_radius() -> float:
	return maxf((_root.global_transform.basis * _bounds.size).length() * 0.5, 0.001)


## Two draws: the whole figure to find the head, then the head alone.
func _render_face_locked(turn: float, zoom: Rect2) -> FaceView:
	var axes := _front_axes().rotated(_front_axes().y, deg_to_rad(turn))
	var radius := _model_radius()
	var center := _root.global_transform * _bounds.get_center()
	var view := await _draw_face_view(axes, center, radius, radius)
	if view == null or not is_instance_valid(_root): return null
	if _has_head_part():
		var head := _head_box(view)
		if head.has_area():
			var middle := view.size * 0.5
			center += (axes.x * (head.get_center().x - middle) - axes.y * (head.get_center().y - middle)) * radius / middle
			radius *= maxf(head.size.x, head.size.y) / view.size * FACE_ROOM
	if zoom != Rect2(0, 0, 1, 1):
		var shift := (zoom.get_center() - Vector2(0.5, 0.5)) * 2.0 * radius
		center += axes.x * shift.x - axes.y * shift.y
		radius *= maxf(zoom.size.x, 0.001)
	return await _draw_face_view(axes, center, radius, _model_radius())


## Draw the color and depth of a square view of half side `reach` around `center`.
func _draw_face_view(axes: Basis, center: Vector3, reach: float, model_radius: float) -> FaceView:
	var view := FaceView.new()
	view.size = FACE_VIEW_SIZE
	view.lens = tan(deg_to_rad(FACE_FOV) * 0.5)
	var distance := maxf(reach / view.lens, model_radius * 2.5)
	view.lens = reach / distance
	view.camera = Transform3D(axes, center + axes.z * distance)
	view.anchor = _anchor()
	view.has_head_part = _has_head_part()
	view.depth_start = distance - model_radius * 2.0
	view.depth_span = model_radius * 4.0
	_aim(view.camera, maxf(distance * 0.01, 0.001), distance + model_radius * 4.0, rad_to_deg(2.0 * atan(view.lens)))
	_set_depth_range(view.depth_start, view.depth_span)
	for viewport in _passes:
		viewport.size = Vector2i.ONE * FACE_VIEW_SIZE
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await _wait_for_draw()
	view.color = _grab(_passes[0])
	view.data = _grab(_passes[2])
	return view if _is_usable(view.color) and _is_usable(view.data) else null


## Box of the head part in a front view, empty when it is not visible.
func _head_box(view: FaceView) -> Rect2:
	var box := Rect2()
	for y in range(0, view.size, 2):
		for x in range(0, view.size, 2):
			var at := Vector2(x, y)
			if not view.is_covered(at) or view.part_at(at) != ModelAnalysis.Part.HEAD: continue
			box = box.expand(at) if box.position != Vector2.ZERO else Rect2(at, Vector2.ONE)
	return box


## Axes of a camera in front of the model: x = right in the picture, y = up, z = towards the camera.
## A person faces away from the line between left and right limbs; other models face +Z.
func _front_axes() -> Basis:
	for i in _skeletons.size():
		if not _humanoid[i]: continue
		var left := _part_center(i, [ModelAnalysis.Part.LEFT_HAND, ModelAnalysis.Part.LEFT_FOOT])
		var right := _part_center(i, [ModelAnalysis.Part.RIGHT_HAND, ModelAnalysis.Part.RIGHT_FOOT])
		var feet := _part_center(i, [ModelAnalysis.Part.LEFT_FOOT, ModelAnalysis.Part.RIGHT_FOOT])
		var up := (_part_center(i, [ModelAnalysis.Part.HEAD]) - feet).normalized()
		var across := left - right
		across = (across - up * across.dot(up)).normalized()
		if up != Vector3.ZERO and across != Vector3.ZERO: return Basis(across, up, across.cross(up))
	var turned := _root.global_transform.basis.orthonormalized()
	for forward: Vector3 in [turned.z, -turned.y, turned.y]: # models that were stood up by hand face along another axis
		var level := Vector3(forward.x, 0.0, forward.z)
		if level.length() > 0.5: return Basis(Vector3.UP.cross(level.normalized()), Vector3.UP, level.normalized())
	return Basis.IDENTITY


## Mean position (world) of the bones of some parts.
func _part_center(skeleton_index: int, parts: Array) -> Vector3:
	var copy := _skeleton_copies[skeleton_index]
	var sum := Vector3.ZERO
	var count := 0
	for bone in copy.get_bone_count():
		if not parts.has(_analysis.bone_parts[skeleton_index][bone]): continue
		sum += copy.global_transform * copy.get_bone_global_pose(bone).origin
		count += 1
	return sum / maxi(count, 1)


## True when the part ids mark the head.
func _has_head_part() -> bool:
	return _humanoid.has(true)


## Current transform (world) the face points are relative to.
func _anchor() -> Transform3D:
	if _head_skeleton < 0: return _root.global_transform
	var copy := _skeleton_copies[_head_skeleton]
	return copy.global_transform * copy.get_bone_global_pose(_head_bone)


## Find the head bone: the first one below the neck of a person, or any bone called head.
func _find_head_bone() -> void:
	_head_skeleton = -1
	_head_bone = -1
	for i in _skeletons.size():
		var skeleton := _skeletons[i] as Skeleton3D
		for bone in ModelAnalysis.parents_first(skeleton):
			if ModelAnalysis.part_for_bone(skeleton.get_bone_name(bone)) != ModelAnalysis.Part.HEAD: continue
			if not skeleton.get_bone_name(bone).to_lower().contains("head"): continue
			_head_skeleton = i
			_head_bone = bone
			return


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
		to.visible = from.is_visible_in_tree()
		for shape in mini(from.get_blend_shape_count(), to.get_blend_shape_count()):
			to.set_blend_shape_value(shape, from.get_blend_shape_value(shape))
	_place_copies()


## Put the mesh copies where their originals are. A mesh carried by a bone follows the copied
## skeleton instead, so it grows with the head or the hand that holds it.
func _place_copies() -> void:
	for i in _sources.size():
		var holder := _holders[i]
		if holder.is_empty():
			_copies[i].global_transform = _sources[i].global_transform
			continue
		var skeleton := _skeleton_copies[holder.skeleton]
		var offset: Transform3D = holder.node.global_transform.affine_inverse() * _sources[i].global_transform
		_copies[i].global_transform = skeleton.global_transform * skeleton.get_bone_global_pose(holder.bone) * offset


## Bone that carries a rigid mesh: { node (BoneAttachment3D), skeleton (index), bone }, or empty.
func _find_holder(mesh: MeshInstance3D) -> Dictionary:
	var node := mesh.get_parent()
	while node != null and node != _root:
		var holder := node as BoneAttachment3D
		var index := _skeletons.find(holder.get_skeleton()) if holder != null else -1
		if index >= 0 and holder.bone_idx >= 0: return { "node": holder, "skeleton": index, "bone": holder.bone_idx }
		node = node.get_parent()
	return {}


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
	var holder := {} if is_skinned else _find_holder(source)
	for surface in mesh.get_surface_count():
		var part := mini(surface_part + surface, ModelAnalysis.LAST_PART)
		if not holder.is_empty(): part = _bone_part(holder.skeleton, holder.bone)
		elif _analysis.humanoid: part = ModelAnalysis.loose_part(part)
		var material := _make_material(ModelAnalysis.surface_material(source, mesh, surface))
		material.set_shader_parameter("has_bone_parts", is_skinned)
		material.set_shader_parameter("surface_part", float(part))
		copy.set_surface_override_material(surface, material)
		_materials.append(material)
	_sources.append(source)
	_copies.append(copy)
	_holders.append(holder)


## Part of a bone. In the model of a person, the bones of anything else are loose parts.
func _bone_part(skeleton_index: int, bone: int) -> int:
	var part: int = _analysis.bone_parts[skeleton_index][bone]
	return ModelAnalysis.loose_part(part) if _analysis.humanoid and not _humanoid[skeleton_index] else part


## Data shader that hides the same sides as the original material.
static func _shader_for(cull_mode: BaseMaterial3D.CullMode) -> Shader:
	if cull_mode == BaseMaterial3D.CULL_DISABLED: return GBUFFER_SHADER
	if not _culled_shaders.has(cull_mode):
		var shader := Shader.new()
		shader.code = GBUFFER_SHADER.code.replace("cull_disabled", "cull_front" if cull_mode == BaseMaterial3D.CULL_FRONT else "cull_back")
		_culled_shaders[cull_mode] = shader
	return _culled_shaders[cull_mode]


## Data material with the look of a surface: color, texture, vertex colors, emission, cutout.
func _make_material(source: Material) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	var base := source as BaseMaterial3D
	out.shader = _shader_for(base.cull_mode if base != null else BaseMaterial3D.CULL_BACK if source == null else BaseMaterial3D.CULL_DISABLED)
	if base == null:
		out.set_shader_parameter("use_vertex_color", source == null)
		return out
	out.set_shader_parameter("albedo", base.albedo_color)
	if base.albedo_texture != null: out.set_shader_parameter("albedo_tex", base.albedo_texture)
	out.set_shader_parameter("use_vertex_color", base.vertex_color_use_as_albedo)
	out.set_shader_parameter("cutout", base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
	out.set_shader_parameter("cutoff", ModelAnalysis.alpha_cutoff(base))
	out.set_shader_parameter("roughness", base.roughness)
	if base.roughness_texture != null: out.set_shader_parameter("roughness_tex", base.roughness_texture)
	out.set_shader_parameter("roughness_channel", CHANNELS[base.roughness_texture_channel])
	out.set_shader_parameter("uv_scale", Vector2(base.uv1_scale.x, base.uv1_scale.y))
	out.set_shader_parameter("uv_offset", Vector2(base.uv1_offset.x, base.uv1_offset.y))
	if base.emission_enabled:
		out.set_shader_parameter("emission", base.emission)
		out.set_shader_parameter("emission_energy", base.emission_energy_multiplier)
		if base.emission_texture != null: out.set_shader_parameter("emission_tex", base.emission_texture)
	return out


## Copy of a skinned mesh with, per vertex, the part of its strongest bone and its finger.
func _add_bone_parts(mesh: ArrayMesh, skin: Skin, skeleton_index: int) -> ArrayMesh:
	var skeleton := _skeletons[skeleton_index] as Skeleton3D
	var bone_parts := _analysis.bone_parts[skeleton_index]
	var bind_parts := PackedInt32Array()
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		if bone < 0: bone = skeleton.find_bone(skin.get_bind_name(bind))
		bind_parts.append(_bone_part(skeleton_index, bone) if bone >= 0 else ModelAnalysis.Part.TORSO)
	var fingers := _hand_joints(skin, skeleton)
	var out := ArrayMesh.new()
	out.blend_shape_mode = mesh.blend_shape_mode
	for shape in mesh.get_blend_shape_count(): out.add_blend_shape(mesh.get_blend_shape_name(shape))
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		arrays[Mesh.ARRAY_CUSTOM0] = _vertex_parts(arrays, bind_parts, fingers)
		var flags := mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		flags |= Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(surface), arrays, mesh.surface_get_blend_shape_arrays(surface), {}, flags)
	return out


## Finger joints of each hand (hand part to five lists) in the space of the mesh.
func _hand_joints(skin: Skin, skeleton: Skeleton3D) -> Dictionary:
	var out := {}
	if not ModelAnalysis.is_humanoid(skeleton): return out
	var places := {}
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		if bone < 0: bone = skeleton.find_bone(skin.get_bind_name(bind))
		places[bone] = skin.get_bind_pose(bind).affine_inverse().origin
	var chains := ModelAnalysis.finger_chains(skeleton)
	for side in 2:
		var joints: Array[PackedVector3Array] = []
		for chain in chains.slice(side * 5, side * 5 + 5):
			var found := PackedVector3Array()
			for bone in chain: if places.has(bone): found.append(places[bone])
			if found.size() >= 2: joints.append(ModelAnalysis.finger_joints(found))
		if joints.size() == 5: out[ModelAnalysis.Part.LEFT_HAND + side] = joints
	return out


## Two values per vertex: its part, and the part with fingers told apart. Finger weights are often
## wrong, so a vertex of a hand joins the nearest finger of `fingers` (see _hand_joints()).
func _vertex_parts(arrays: Array, bind_parts: PackedInt32Array, fingers: Dictionary) -> PackedFloat32Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var has_bones: bool = arrays[Mesh.ARRAY_BONES] != null and arrays[Mesh.ARRAY_WEIGHTS] != null
	var bones := PackedInt32Array(arrays[Mesh.ARRAY_BONES]) if has_bones else PackedInt32Array()
	var weights := PackedFloat32Array(arrays[Mesh.ARRAY_WEIGHTS]) if has_bones else PackedFloat32Array()
	var per_vertex := bones.size() / maxi(vertices.size(), 1)
	var out := PackedFloat32Array()
	out.resize(vertices.size() * 2)
	for v in vertices.size():
		var first := v * per_vertex
		var best := first
		for k in range(first + 1, first + per_vertex): if weights[k] > weights[best]: best = k
		var part: int = bind_parts[bones[best]] if per_vertex > 0 else ModelAnalysis.Part.TORSO
		out[v * 2] = part
		out[v * 2 + 1] = part
		if not fingers.has(part): continue
		var finger := ModelAnalysis.finger_at(vertices[v], fingers[part])
		if finger >= 0: out[v * 2 + 1] = ModelAnalysis.FIRST_FINGER + (part - ModelAnalysis.Part.LEFT_HAND) * 5 + finger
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
		if not is_instance_valid(_root): # the model was closed while drawing
			out.clear()
			break
		var image := _grab(_reduce)
		var full: Array = _passes.map(_grab) if keep else []
		if not ArtistFrame.is_valid(image, size) or not full.all(_is_usable):
			last_error = NO_IMAGE
			out.clear()
			break
		var view := { "anchor": _cameras[0].global_transform.affine_inverse() * _anchor(), "lens": tan(deg_to_rad(_cameras[0].fov) * 0.5), "depth_start": depth.start, "depth_scale": _analysis.scale }
		out.append(ArtistFrame.pack(image, size, span, pixel))
		out[-1].place_like(view)
		if keep: _kept.append({ "images": full, "depth_span": span, "pixel": pixel, "view": view })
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
## Returns { middle: view distance of the model center, start and span: stored depth range }, in world units.
func _place_cameras(source: Camera3D, view_size: Vector2) -> Dictionary:
	var fov := FrameRenderer.square_fov(source.fov, view_size)
	var center := _root.global_transform * _bounds.get_center()
	var radius := maxf(_bounds.size.length() * 0.5 * DEPTH_ROOM, 0.001)
	var middle := maxf(-(source.global_transform.affine_inverse() * center).z, 0.001)
	_aim(source.global_transform, source.near, source.far, fov)
	_set_depth_range(middle - radius, radius * 2.0)
	return { "middle": middle, "start": middle - radius, "span": radius * 2.0 }


## Place the three pass cameras.
func _aim(at: Transform3D, near: float, far: float, fov: float) -> void:
	for camera in _cameras:
		camera.global_transform = at
		camera.near = near
		camera.far = far
		camera.fov = fov


## View distances stored as depth 0 and 1.
func _set_depth_range(start: float, span: float) -> void:
	for material in _materials:
		material.set_shader_parameter("depth_start", start)
		material.set_shader_parameter("depth_span", span)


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
	_parts_material.set_shader_parameter("split_fingers", size >= BIG_FROM)
	for material in _materials: material.set_shader_parameter("split_fingers", size >= BIG_FROM)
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
