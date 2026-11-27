class_name SkeletonOverlay
extends MeshInstance3D
## Draws bones (parent-to-child lines) and joints (small crosses) on top of
## the model, every frame, so the overlay follows animations.

const BONE_COLOR := Color(0.3, 0.8, 1.0)
const JOINT_COLOR := Color(1.0, 0.75, 0.2)
const JOINT_SIZE_RATIO := 0.12
const DEFAULT_BONE_LENGTH := 0.1

var _skeletons: Array = []
var _enabled := false
var _material := StandardMaterial3D.new()


func _init() -> void:
	mesh = ImmediateMesh.new()
	top_level = true
	visible = false
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.no_depth_test = true
	_material.vertex_color_use_as_albedo = true
	_material.render_priority = 100


## Set the skeletons to draw. An empty array clears and hides the overlay.
func bind(skeletons: Array) -> void:
	_skeletons = skeletons.duplicate()
	_refresh_visibility()
	if _skeletons.is_empty(): (mesh as ImmediateMesh).clear_surfaces()


## Show or hide the overlay (still hidden when no skeleton is bound).
func set_enabled(value: bool) -> void:
	_enabled = value
	_refresh_visibility()


## Rebuild the line mesh from the current bone poses.
func _process(_delta: float) -> void:
	var im := mesh as ImmediateMesh
	im.clear_surfaces()
	if not _enabled or _skeletons.is_empty(): return
	im.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for skel in _skeletons:
		_draw_skeleton(im, skel as Skeleton3D)
	im.surface_end()


## Visible only when enabled and at least one skeleton is bound.
func _refresh_visibility() -> void:
	visible = _enabled and not _skeletons.is_empty()


## Add the lines of one skeleton to the open surface.
func _draw_skeleton(im: ImmediateMesh, skel: Skeleton3D) -> void:
	var xf := skel.global_transform if skel.is_inside_tree() else skel.transform
	var globals := _global_poses(skel)
	for i in skel.get_bone_count():
		var head := xf * globals[i].origin
		var parent := skel.get_bone_parent(i)
		var length := DEFAULT_BONE_LENGTH
		if parent >= 0:
			var parent_pos := xf * globals[parent].origin
			length = head.distance_to(parent_pos)
			_add_line(im, parent_pos, head, BONE_COLOR)
		_add_cross(im, head, maxf(length, 0.001) * JOINT_SIZE_RATIO)


## Bone transforms in skeleton space, built from local poses. Skeleton3D's own
## cached global poses can be stale right after a pose change, so compute them.
func _global_poses(skel: Skeleton3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.resize(skel.get_bone_count())
	var done: Array[bool] = []
	done.resize(skel.get_bone_count())
	for i in skel.get_bone_count():
		_resolve_global(skel, i, out, done)
	return out


## Fill out[bone] (and its ancestors) by walking up the parent chain.
func _resolve_global(skel: Skeleton3D, bone: int, out: Array[Transform3D], done: Array[bool]) -> void:
	if done[bone]: return
	var parent := skel.get_bone_parent(bone)
	if parent < 0:
		out[bone] = skel.get_bone_pose(bone)
	else:
		_resolve_global(skel, parent, out, done)
		out[bone] = out[parent] * skel.get_bone_pose(bone)
	done[bone] = true


## Add a single colored line segment.
func _add_line(im: ImmediateMesh, a: Vector3, b: Vector3, color: Color) -> void:
	im.surface_set_color(color)
	im.surface_add_vertex(a)
	im.surface_set_color(color)
	im.surface_add_vertex(b)


## Add a 3-axis cross marking a joint.
func _add_cross(im: ImmediateMesh, p: Vector3, size: float) -> void:
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		_add_line(im, p - axis * size, p + axis * size, JOINT_COLOR)
