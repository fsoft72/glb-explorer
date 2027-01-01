class_name ModelLoader
extends RefCounted
## Loads GLB/GLTF files at runtime and gathers useful info about the result.


## Load a GLB file. Returns { root, bounds, skeletons, anim_player, error, path }.
## On failure root is null and error is non-empty.
static func load_glb(path: String) -> Dictionary:
	var result := { "root": null, "bounds": AABB(), "skeletons": [], "anim_player": null, "error": "", "path": path }
	if not FileAccess.file_exists(path):
		result.error = "File not found: " + path
		return result
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(path), state)
	if err != OK:
		result.error = "Cannot read GLB (%s): %s" % [error_string(err), path]
		return result
	var scene := doc.generate_scene(state)
	if not scene is Node3D:
		if scene: scene.free()
		result.error = "GLB has no 3D scene: " + path
		return result
	result.root = scene
	result.bounds = compute_bounds(scene)
	result.skeletons = find_nodes(scene, &"Skeleton3D")
	var players := find_nodes(scene, &"AnimationPlayer")
	for p in players:
		if (p as AnimationPlayer).get_animation_list().size() > 0:
			result.anim_player = p
			break
	return result


## Union of all mesh AABBs, expressed in the root's local space.
static func compute_bounds(root: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for node in find_nodes(root, &"MeshInstance3D"):
		var mi := node as MeshInstance3D
		if mi.mesh == null: continue
		for xf in _mesh_transforms(mi, root):
			var box := xf * mi.mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
	return bounds


## Mesh space to root space transforms. A skinned mesh is drawn by its bones (rest
## pose * bind pose), not by its node transform, so it gets one transform per bind.
static func _mesh_transforms(mi: MeshInstance3D, root: Node3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skeleton != null and mi.skin != null:
		var skeleton_xf := _local_to_root(skeleton, root)
		for i in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(i)
			if bone < 0: bone = skeleton.find_bone(mi.skin.get_bind_name(i))
			if bone < 0: continue
			out.append(skeleton_xf * skeleton.get_bone_global_rest(bone) * mi.skin.get_bind_pose(i))
	if out.is_empty(): out.append(_local_to_root(mi, root))
	return out


## All descendants (and root itself) of the given class name.
static func find_nodes(root: Node, type_name: StringName) -> Array[Node]:
	var out: Array[Node] = []
	if root.is_class(type_name): out.append(root)
	for child in root.get_children():
		out.append_array(find_nodes(child, type_name))
	return out


## Transform of a node relative to root (works outside the scene tree).
static func _local_to_root(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D: xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
