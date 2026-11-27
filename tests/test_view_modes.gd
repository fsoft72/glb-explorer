extends SceneTree
## Tests for ViewModes.

const MODEL_LOADER := preload("res://scripts/model_loader.gd")
const VIEW_MODES := preload("res://scripts/view_modes.gd")


## Check shader flags on the override material of a mesh instance.
func _flags(mi: MeshInstance3D) -> Array:
	var mat := mi.material_override as ShaderMaterial
	if mat == null: return []
	return [mat.get_shader_parameter("show_solid"), mat.get_shader_parameter("show_wire")]


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var rig: Dictionary = MODEL_LOADER.load_glb("res://samples/rig.glb")
	var root: Node = rig.root
	var meshes := MODEL_LOADER.find_nodes(root, &"MeshInstance3D")
	if meshes.is_empty(): return "rig has no meshes"
	var mi := meshes[0] as MeshInstance3D
	var orig := mi.mesh
	var vm = VIEW_MODES.new()
	vm.apply(root, VIEW_MODES.Mode.TEXTURED)
	if mi.mesh != orig or mi.material_override != null: return "TEXTURED should keep original mesh and materials"
	vm.apply(root, VIEW_MODES.Mode.SOLID)
	if mi.mesh != mi.get_meta("wire_mesh"): return "SOLID should use wire_mesh"
	if _flags(mi) != [true, false]: return "SOLID flags wrong: " + str(_flags(mi))
	var wire_arrays := mi.mesh.surface_get_arrays(0)
	if wire_arrays[Mesh.ARRAY_INDEX] != null and not (wire_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return "wire mesh should have no index array"
	if wire_arrays[Mesh.ARRAY_BONES] == null: return "wire mesh should keep bones"
	vm.apply(root, VIEW_MODES.Mode.WIREFRAME)
	if _flags(mi) != [false, true]: return "WIREFRAME flags wrong"
	vm.apply(root, VIEW_MODES.Mode.SOLID_WIRE)
	if _flags(mi) != [true, true]: return "SOLID_WIRE flags wrong"
	var wire_mesh := mi.mesh
	vm.apply(root, VIEW_MODES.Mode.POINTS)
	if mi.mesh != mi.get_meta("points_mesh"): return "POINTS should use points_mesh"
	if mi.mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_POINTS: return "points mesh should use PRIMITIVE_POINTS"
	var points_mesh := mi.mesh
	vm.apply(root, VIEW_MODES.Mode.TEXTURED)
	if mi.mesh != orig or mi.material_override != null: return "back to TEXTURED should restore original"
	vm.apply(root, VIEW_MODES.Mode.POINTS)
	if mi.mesh != points_mesh: return "points mesh should be cached"
	vm.apply(root, VIEW_MODES.Mode.SOLID)
	if mi.mesh != wire_mesh: return "wire mesh should be cached"
	vm.set_point_size(7.0)
	vm.apply(root, VIEW_MODES.Mode.POINTS)
	if not is_equal_approx((mi.material_override as StandardMaterial3D).point_size, 7.0): return "point size should apply"
	# Mesh with positions only: no normals, no UVs, no indices.
	var bare_root := Node3D.new()
	var bare := MeshInstance3D.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	var bare_mesh := ArrayMesh.new()
	bare_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	bare.mesh = bare_mesh
	bare_root.add_child(bare)
	for mode in VIEW_MODES.Mode.values():
		vm.apply(bare_root, mode)
		if bare.mesh == null or bare.mesh.get_surface_count() != 1: return "bare mesh broke in mode %d" % mode
	# Blend shapes must survive in derived meshes.
	var morph_root := Node3D.new()
	var morph := MeshInstance3D.new()
	morph.mesh = _make_indexed_mesh(false, true)
	morph_root.add_child(morph)
	vm.apply(morph_root, VIEW_MODES.Mode.SOLID)
	if morph.mesh.get_blend_shape_count() != 1: return "wire mesh should keep blend shapes"
	vm.apply(morph_root, VIEW_MODES.Mode.POINTS)
	if morph.mesh.get_blend_shape_count() != 1: return "points mesh should keep blend shapes"
	# 8 bone weights per vertex must survive in derived meshes.
	var skin8_root := Node3D.new()
	var skin8 := MeshInstance3D.new()
	skin8.mesh = _make_indexed_mesh(true, false)
	skin8_root.add_child(skin8)
	for mode in [VIEW_MODES.Mode.SOLID, VIEW_MODES.Mode.POINTS]:
		vm.apply(skin8_root, mode)
		if not (skin8.mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS): return "8-weight flag lost in mode %d" % mode
		var a := skin8.mesh.surface_get_arrays(0)
		if (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() != 8 * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(): return "8 bone weights per vertex expected in mode %d" % mode
	return ""


## Indexed quad (4 vertices, 2 triangles), optionally with 8 bone weights and/or one blend shape.
func _make_indexed_mesh(eight_weights: bool, with_blend: bool) -> ArrayMesh:
	var verts := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var flags := 0
	if eight_weights:
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		for i in 4:
			bones.append_array([0, 0, 0, 0, 0, 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		flags = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var mesh := ArrayMesh.new()
	var shapes := []
	if with_blend:
		mesh.add_blend_shape("morph")
		var shape := []
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)])
		shapes.append(shape)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {}, flags)
	return mesh


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_view_modes OK")
	quit(0)
