extends SceneTree
## Throwaway spike: dump G-buffers (albedo, normal, depth+part) per frame and size.
## Args: out_dir anim frames mode("sizes"|"face")
const SIZES := {36: 8, 64: 8, 96: 8, 256: 4}
const PRE := "shader_type spatial; render_mode unshaded, cull_disabled; vec3 enc(vec3 c){ return mix(c/12.92, pow((c+0.055)/1.055, vec3(2.4)), step(0.04045, c)); }\n"
## Exaggeration per size: head, hands, feet
const EXAG := {36: [1.75, 1.3, 1.35], 64: [1.45, 1.2, 1.2], 96: [1.22, 1.08, 1.08], 256: [1.0, 1.0, 1.0]}
const GROUPS := ["Head", "Neck", "LeftHand", "RightHand", "LeftForeArm", "RightForeArm", "LeftArm", "RightArm", "LeftFoot", "LeftToe", "RightFoot", "RightToe", "LeftLeg", "RightLeg", "LeftUpLeg", "RightUpLeg"]
const GID := [1, 2, 3, 4, 5, 6, 5, 6, 7, 7, 8, 8, 9, 10, 9, 10]
var vp := SubViewport.new()
var cam := Camera3D.new()
var skel: Skeleton3D
var player: AnimationPlayer
var scene: Node3D
var mi: MeshInstance3D

var part_of := {}
## One part per bone chain between branches; short chains past the id limit join their parent.
func _chains() -> void:
	var next := 2
	var order: Array = Array(skel.get_parentless_bones())
	while not order.is_empty():
		var b: int = order.pop_front()
		var p := skel.get_bone_parent(b)
		if p >= 0 and skel.get_bone_children(p).size() == 1: part_of[b] = part_of[p]
		elif next <= 23:
			part_of[b] = next
			next += 1
		else: part_of[b] = part_of[p]
		order.append_array(Array(skel.get_bone_children(b)))
	print("parts ", next - 2)

func _mat(body: String, tex: Texture2D = null) -> ShaderMaterial:
	var s := Shader.new()
	s.code = PRE + body
	var m := ShaderMaterial.new()
	m.shader = s
	if tex: m.set_shader_parameter("tex", tex)
	return m

func _pose(t: float, _ex: Array) -> void:
	scene.rotation.y = t

func _shot(m: Material) -> Image:
	mi.material_override = m
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	im.convert(Image.FORMAT_RGBA8)
	return im

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var out := a[0]
	var r: Dictionary = load("res://scripts/model_loader.gd").load_glb(a[1])
	scene = r.root
	player = r.anim_player
	if r.skeletons.size() > 0:
		skel = r.skeletons[0]
		_chains()
	var bounds: AABB = r.bounds
	print("bounds ", bounds)
	vp.own_world_3d = true
	vp.transparent_bg = true
	root.add_child(vp)
	# normalize size and center, so depth steps mean the same on every model
	var fit := 1.9 / maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	var inner := scene
	var up := Basis(Vector3.BACK, deg_to_rad(float(OS.get_environment("ROLL")))) # same as the viewer's rotation
	scene = Node3D.new()
	vp.add_child(scene)
	scene.add_child(inner)
	inner.transform = Transform3D(up, Vector3.ZERO) * Transform3D(Basis().scaled(Vector3.ONE * fit), -bounds.get_center() * fit) * inner.transform
	bounds = AABB(-bounds.size * fit * 0.5, bounds.size * fit)
	vp.add_child(cam)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.75)
	env.ambient_light_energy = 0.6
	cam.environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	vp.add_child(sun)
	await process_frame
	for n in scene.find_children("*", "MeshInstance3D", true, false): mi = n
	var src_mat: BaseMaterial3D = mi.mesh.surface_get_material(0)
	if skel != null:
		var arr := mi.mesh.surface_get_arrays(0)
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var nv: int = arr[Mesh.ARRAY_VERTEX].size()
		var per := bones.size() / nv
		var cols := PackedColorArray()
		for v in nv:
			var best := 0
			for k in per:
				if weights[v * per + k] > weights[v * per + best]: best = k
			var bi := mi.skin.get_bind_bone(bones[v * per + best])
			if bi < 0: bi = skel.find_bone(mi.skin.get_bind_name(bones[v * per + best]))
			cols.append(Color8(part_of[bi], 0, 0))
		arr[Mesh.ARRAY_COLOR] = cols
		var nm2 := ArrayMesh.new()
		nm2.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0))
		mi.mesh = nm2
	mi.extra_cull_margin = 100.0
	src_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var m_alb := _mat("uniform sampler2D tex: source_color, filter_linear_mipmap_anisotropic; void fragment(){ ALBEDO = texture(tex, UV).rgb; }", src_mat.albedo_texture)
	var m_nrm := _mat("void fragment(){ vec3 n = normalize(NORMAL); ALBEDO = n*0.375+0.625; }")
	var m_dep := _mat("uniform bool has_parts = true; uniform vec3 face_at = vec3(1e6); uniform float face_r = 0.0; varying vec3 wp; varying flat float part; void vertex(){ part = COLOR.r; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; } void fragment(){ float pt = has_parts ? part : 2.0/255.0; if (distance(wp, face_at) < face_r) pt = 1.0/255.0; float d = clamp(-VERTEX.z/10.0,0.0,0.9999)*191.0; ALBEDO = vec3((64.0+floor(d))/255.0, (64.0+fract(d)*191.0)/255.0, (64.0+pt*255.0*8.0)/255.0); }")
	m_dep.set_shader_parameter("has_parts", skel != null)
	var len := TAU
	var nf := int(a[2])
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.05
	cam.far = 20.0
	if a[3] == "face":   # unlit front view of the head, used to pick the face points
		cam.size = float(a[4])
		cam.global_position = Vector3(float(a[5]), float(a[6]), 3.0)
		cam.rotation = Vector3.ZERO
		vp.size = Vector2i(800, 800)
		(await _shot(m_alb)).save_png(out + "/face.png")
		(await _shot(m_dep)).save_png(out + "/face_d.png")
		quit()
		return
	var marks := {}
	if FileAccess.file_exists(out + "/marks.json"): marks = JSON.parse_string(FileAccess.get_file_as_string(out + "/marks.json"))
	for n in SIZES:
		var ex: Array = EXAG[n]
		var dir := Vector3(sin(0.6), 0.25, cos(0.6)).normalized()
		var span := bounds.size.length() * 1.3
		cam.size = span
		var center := bounds.get_center()
		cam.global_position = center + dir * 5.0
		cam.look_at(center)
		vp.size = Vector2i(400, 400)
		var box := Rect2i()
		for i in nf:
			_pose(i * len / nf, ex)
			var u := (await _shot(m_alb)).get_used_rect()
			box = u if i == 0 else box.merge(u)
		var px := span / 400.0
		var c := Vector2(box.position) + Vector2(box.size) * 0.5 - Vector2(200, 200)
		cam.global_position += cam.global_basis.x * c.x * px - cam.global_basis.y * c.y * px
		cam.size = maxf(box.size.x, box.size.y) * px / 0.9
		var k: int = SIZES[n]
		var info := []
		for i in nf:
			_pose(i * len / nf, ex)
			var pre := "%s/%d_%02d_" % [out, n, i]
			vp.size = Vector2i(n * k, n * k)
			if not marks.is_empty():   # no skeleton: the head is a sphere around the face points
				var ea := Vector3(marks.eyeA[0], marks.eyeA[1], marks.eyeA[2])
				var eb := Vector3(marks.eyeB[0], marks.eyeB[1], marks.eyeB[2])
				var ed := ea.distance_to(eb)
				m_dep.set_shader_parameter("face_at", scene.global_transform * ((ea + eb) * 0.5 - Vector3(0, 0.1, 1.15) * ed))
				m_dep.set_shader_parameter("face_r", ed * 2.25)
				var e := {}
				for key in marks:
					var p: Vector3 = scene.global_transform * Vector3(marks[key][0], marks[key][1], marks[key][2])
					var s := cam.unproject_position(p)
					e[key] = [s.x / k, s.y / k, -(cam.global_transform.affine_inverse() * p).z]
				info.append(e)
			(await _shot(m_alb)).save_png(pre + "a.png")
			(await _shot(m_nrm)).save_png(pre + "n.png")
			(await _shot(m_dep)).save_png(pre + "d.png")
			_pose(i * len / nf, [1.0, 1.0, 1.0])
			vp.size = Vector2i(n, n)
			(await _shot(src_mat)).save_png(pre + "base.png")
		var f := FileAccess.open("%s/%d.json" % [out, n], FileAccess.WRITE)
		f.store_string(JSON.stringify(info))
	quit()
