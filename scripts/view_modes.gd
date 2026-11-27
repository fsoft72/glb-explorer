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
	for s in orig.get_surface_count():
		var arrays := orig.surface_get_arrays(s)
		var has_normals: bool = arrays[Mesh.ARRAY_NORMAL] != null
		var st := SurfaceTool.new()
		st.create_from(orig, s)
		var indexed: bool = arrays[Mesh.ARRAY_INDEX] != null and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty()
		if indexed: st.deindex()
		if not has_normals: st.generate_normals()
		st.commit(out)
	mi.set_meta(META_WIRE, out)
	return out


## Point-cloud copy of the mesh (original vertices, no index), cached.
func _get_points_mesh(mi: MeshInstance3D, orig: Mesh) -> Mesh:
	if mi.has_meta(META_POINTS): return mi.get_meta(META_POINTS)
	var out := ArrayMesh.new()
	for s in orig.get_surface_count():
		var arrays := orig.surface_get_arrays(s)
		arrays[Mesh.ARRAY_INDEX] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	mi.set_meta(META_POINTS, out)
	return out
