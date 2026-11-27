extends SceneTree
## Generates samples/rig.glb (skinned 3-bone column + "wave" animation) and
## samples/static.glb (plain cube). Run: godot --headless --path . -s tools/make_test_glb.gd


## Build a column mesh skinned to 3 bones (each bone drives 1 unit of height).
func _make_rig_mesh() -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = Vector3(0.4, 3.0, 0.4)
	box.subdivide_height = 5
	var arrays := box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in verts.size():
		verts[i] += Vector3(0, 1.5, 0)
		var bone := clampi(int(verts[i].y), 0, 2)
		bones.append_array([bone, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Build the skinned sample scene.
func _make_rig() -> Node3D:
	var root := Node3D.new()
	root.name = "Rig"
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	root.add_child(skel)
	skel.add_bone("Root")
	skel.add_bone("Mid")
	skel.add_bone("Tip")
	skel.set_bone_parent(1, 0)
	skel.set_bone_parent(2, 1)
	skel.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	skel.set_bone_rest(2, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	skel.reset_bone_poses()
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = _make_rig_mesh()
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = skel.create_skin_from_rest_transforms()
	var anim := Animation.new()
	anim.length = 2.0
	var t := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(t, NodePath("Skeleton3D:Mid"))
	anim.rotation_track_insert_key(t, 0.0, Quaternion.IDENTITY)
	anim.rotation_track_insert_key(t, 1.0, Quaternion(Vector3.FORWARD, 0.8))
	anim.rotation_track_insert_key(t, 2.0, Quaternion.IDENTITY)
	var lib := AnimationLibrary.new()
	lib.add_animation("wave", anim)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	player.add_animation_library("", lib)
	_set_owner_recursive(root, root)
	return root


## Build the static (no skeleton, no animation) sample scene.
func _make_static() -> Node3D:
	var root := Node3D.new()
	root.name = "Static"
	var mi := MeshInstance3D.new()
	mi.name = "Cube"
	mi.mesh = BoxMesh.new()
	root.add_child(mi)
	_set_owner_recursive(root, root)
	return root


## Build a "torso" box with a rotated "arm" box in front of it (inner outline check).
func _make_overlap() -> Node3D:
	var root := Node3D.new()
	root.name = "Overlap"
	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	var torso_mesh := BoxMesh.new()
	torso_mesh.size = Vector3(1.0, 2.0, 0.6)
	var torso_mat := StandardMaterial3D.new()
	torso_mat.albedo_color = Color(0.55, 0.5, 0.4)
	torso_mesh.material = torso_mat
	torso.mesh = torso_mesh
	torso.position = Vector3(0, 1, 0)
	root.add_child(torso)
	var arm := MeshInstance3D.new()
	arm.name = "Arm"
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.35, 1.3, 0.35)
	var arm_mat := StandardMaterial3D.new()
	arm_mat.albedo_color = Color(0.85, 0.55, 0.45)
	arm_mesh.material = arm_mat
	arm.mesh = arm_mesh
	arm.position = Vector3(0.1, 1.1, 0.5)
	arm.rotation = Vector3(0.0, 0.0, 0.3)
	root.add_child(arm)
	_set_owner_recursive(root, root)
	return root


## Set owner on all descendants so the exporter sees them.
func _set_owner_recursive(node: Node, owner_node: Node) -> void:
	for child in node.get_children():
		child.owner = owner_node
		_set_owner_recursive(child, owner_node)


## Export a scene to a GLB file; returns true on success.
func _export(root: Node, path: String) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_scene(root, state) != OK:
		return false
	return doc.write_to_filesystem(state, ProjectSettings.globalize_path(path)) == OK


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://samples"))
	var ok := _export(_make_rig(), "res://samples/rig.glb") and _export(_make_static(), "res://samples/static.glb") and _export(_make_overlap(), "res://samples/overlap.glb")
	quit(0 if ok else 1)
