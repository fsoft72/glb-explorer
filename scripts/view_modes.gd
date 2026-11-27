class_name ViewModes
extends RefCounted
## Switches every MeshInstance3D below a root between the view modes.
## Original and derived meshes are cached in node meta, so switching is cheap.

enum Mode { TEXTURED, SOLID, WIREFRAME, SOLID_WIRE, POINTS }

const WIRE_SHADER := preload("res://shaders/wire.gdshader")
const META_ORIG := &"orig_mesh"
const META_WIRE := &"wire_mesh"
const META_POINTS := &"points_mesh"

var _wire_material := ShaderMaterial.new()
var _points_material := StandardMaterial3D.new()


func _init() -> void:
	_wire_material.shader = WIRE_SHADER
	_points_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_points_material.use_point_size = true
	_points_material.point_size = 3.0
	_points_material.albedo_color = Color(1.0, 0.85, 0.3)


## Apply a view mode to all meshes below root. Safe to call repeatedly.
func apply(root: Node, mode: Mode) -> void:
	for node in ModelLoader.find_nodes(root, &"MeshInstance3D"):
		_apply_to(node as MeshInstance3D, mode)


## Set the rendered point size (in pixels) used by the POINTS mode.
func set_point_size(size: float) -> void:
	_points_material.point_size = size


## Apply the mode to one mesh instance.
func _apply_to(mi: MeshInstance3D, mode: Mode) -> void:
	if mi.mesh == null: return
	if not mi.has_meta(META_ORIG): mi.set_meta(META_ORIG, mi.mesh)
	var orig: Mesh = mi.get_meta(META_ORIG)
	match mode:
		Mode.TEXTURED:
			mi.mesh = orig
			mi.material_override = null
		Mode.POINTS:
			mi.mesh = _get_points_mesh(mi, orig)
			mi.material_override = _points_material
		_:
			_wire_material.set_shader_parameter("show_solid", mode != Mode.WIREFRAME)
			_wire_material.set_shader_parameter("show_wire", mode != Mode.SOLID)
			mi.mesh = _get_wire_mesh(mi, orig)
			mi.material_override = _wire_material


## De-indexed copy of the mesh for the barycentric shader (cached).
func _get_wire_mesh(mi: MeshInstance3D, orig: Mesh) -> Mesh:
	if mi.has_meta(META_WIRE): return mi.get_meta(META_WIRE)
	var out := ArrayMesh.new()
	_copy_blend_shapes(orig, out)
	for s in orig.get_surface_count():
		if _needs_manual_path(orig, s):
			_add_deindexed_manual(orig, s, out)
			continue
		# Fast path (native SurfaceTool): plain skinned or static triangle surfaces.
		var arrays := orig.surface_get_arrays(s)
		var st := SurfaceTool.new()
		st.create_from(orig, s)
		if _is_indexed(arrays): st.deindex()
		if arrays[Mesh.ARRAY_NORMAL] == null and orig.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES:
			st.generate_normals()
		st.commit(out)
	mi.set_meta(META_WIRE, out)
	return out


## Point-cloud copy of the mesh (original vertices, no index), cached.
func _get_points_mesh(mi: MeshInstance3D, orig: Mesh) -> Mesh:
	if mi.has_meta(META_POINTS): return mi.get_meta(META_POINTS)
	var out := ArrayMesh.new()
	_copy_blend_shapes(orig, out)
	for s in orig.get_surface_count():
		var arrays := orig.surface_get_arrays(s)
		arrays[Mesh.ARRAY_INDEX] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays, orig.surface_get_blend_shape_arrays(s), {}, _skin_flags(orig, s))
	mi.set_meta(META_POINTS, out)
	return out


## True when the surface has an index array.
func _is_indexed(arrays: Array) -> bool:
	return arrays[Mesh.ARRAY_INDEX] != null and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty()


## Format flags to keep when rebuilding a surface (8 bone weights per vertex).
func _skin_flags(mesh: Mesh, surface: int) -> int:
	return mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS


## SurfaceTool cannot keep blend shapes or 8 bone weights; those surfaces use the manual path.
func _needs_manual_path(mesh: Mesh, surface: int) -> bool:
	return mesh.get_blend_shape_count() > 0 or _skin_flags(mesh, surface) != 0


## Copy blend shape names and mode from one mesh to another.
func _copy_blend_shapes(from: Mesh, to: ArrayMesh) -> void:
	if from is ArrayMesh: to.blend_shape_mode = (from as ArrayMesh).blend_shape_mode
	for i in from.get_blend_shape_count():
		to.add_blend_shape(from.get_blend_shape_name(i))


## Slower GDScript de-indexing that keeps every channel, blend shapes and skin flags.
func _add_deindexed_manual(orig: Mesh, surface: int, out: ArrayMesh) -> void:
	var arrays := orig.surface_get_arrays(surface)
	var primitive: Mesh.PrimitiveType = orig.surface_get_primitive_type(surface)
	var shapes := orig.surface_get_blend_shape_arrays(surface)
	if not _is_indexed(arrays) or primitive != Mesh.PRIMITIVE_TRIANGLES:
		out.add_surface_from_arrays(primitive, arrays, shapes, {}, _skin_flags(orig, surface))
		return
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vcount: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for c in Mesh.ARRAY_MAX:
		arrays[c] = _expand(arrays[c], indices, vcount) if c != Mesh.ARRAY_INDEX else null
	for shape in shapes:
		for c in shape.size(): shape[c] = _expand(shape[c], indices, vcount)
	if arrays[Mesh.ARRAY_NORMAL] == null: arrays[Mesh.ARRAY_NORMAL] = _flat_normals(arrays[Mesh.ARRAY_VERTEX])
	out.add_surface_from_arrays(primitive, arrays, shapes, {}, _skin_flags(orig, surface))


## Gather per-vertex data (any stride) following an index list.
func _expand(data: Variant, indices: PackedInt32Array, vcount: int) -> Variant:
	if data == null or vcount == 0: return data
	var stride: int = data.size() / vcount
	if stride * vcount != data.size(): return data
	var out = data.duplicate()
	out.resize(indices.size() * stride)
	for i in indices.size():
		for k in stride:
			out[i * stride + k] = data[indices[i] * stride + k]
	return out


## Flat face normals for a de-indexed triangle list.
func _flat_normals(verts: PackedVector3Array) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for i in range(0, verts.size() - 2, 3):
		var n := (verts[i + 1] - verts[i]).cross(verts[i + 2] - verts[i]).normalized()
		normals[i] = n
		normals[i + 1] = n
		normals[i + 2] = n
	return normals
