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

func _part(bone: String) -> int:
	if bone == "headfront": return 1
	for i in GROUPS.size():
		if bone.contains(GROUPS[i]): return GID[i]
	return 11

func _mat(body: String, tex: Texture2D = null) -> ShaderMaterial:
	var s := Shader.new()
	s.code = PRE + body
	var m := ShaderMaterial.new()
	m.shader = s
	if tex: m.set_shader_parameter("tex", tex)
	return m

func _pose(t: float, ex: Array) -> void:
	player.seek(t, true)
	for b in [["mixamorig_Head", ex[0]], ["mixamorig_LeftHand", ex[1]], ["mixamorig_RightHand", ex[1]], ["mixamorig_LeftFoot", ex[2]], ["mixamorig_RightFoot", ex[2]]]:
		var i := skel.find_bone(b[0])
		skel.set_bone_pose_scale(i, Vector3.ONE * b[1])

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
	var r: Dictionary = load("res://scripts/model_loader.gd").load_glb("res://samples/player.glb")
	scene = r.root
	player = r.anim_player
	skel = r.skeletons[0]
	vp.own_world_3d = true
	vp.transparent_bg = true
	root.add_child(vp)
	vp.add_child(scene)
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
		var nm := String(mi.skin.get_bind_name(bones[v * per + best])) if bi < 0 else skel.get_bone_name(bi)
		cols.append(Color8(_part(nm), 0, 0))
	arr[Mesh.ARRAY_COLOR] = cols
	# rest position per vertex + finger joints in the same (bind) space
	var rest := PackedFloat32Array()
	for p in arr[Mesh.ARRAY_VERTEX]: rest.append_array([p.x, p.y, p.z])
	arr[Mesh.ARRAY_CUSTOM0] = rest
	var joints := PackedVector3Array()
	for sd in ["Left", "Right"]:
		for fg in ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
			for j in range(1, 5):
				var want := "mixamorig_%sHand%s%d" % [sd, fg, j]
				for b in mi.skin.get_bind_count():
					var bb := mi.skin.get_bind_bone(b)
					var bn := String(mi.skin.get_bind_name(b)) if bb < 0 else skel.get_bone_name(bb)
					if bn == want: joints.append(mi.skin.get_bind_pose(b).affine_inverse().origin)
	print("joints ", joints.size(), " ", joints.slice(0, 8))
	var nm2 := ArrayMesh.new()
	nm2.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0) | (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT))
	mi.mesh = nm2
	mi.extra_cull_margin = 100.0
	src_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var m_alb := _mat("uniform sampler2D tex: source_color, filter_linear_mipmap_anisotropic; void fragment(){ ALBEDO = texture(tex, UV).rgb; }", src_mat.albedo_texture)
	var m_nrm := _mat("void fragment(){ vec3 n = normalize(NORMAL); ALBEDO = n*0.375+0.625; }")
	var m_dep := _mat("uniform vec3 joints[40]; varying flat float part; varying vec3 rest; void vertex(){ part = COLOR.r; rest = CUSTOM0.xyz; }
void fragment(){ float pt = part; int pid = int(round(part*255.0));
 if (pid == 3 || pid == 4) { int b = (pid - 3) * 20; float best = 1e9; int fin = -1;
  for (int f = 0; f < 5; f++) for (int j = 0; j < 3; j++) { vec3 a = joints[b+f*4+j]; vec3 q = joints[b+f*4+j+1]; vec3 ab = q - a; float u = dot(rest-a,ab)/dot(ab,ab);
   float uc = clamp(u, 0.0, 1.0); float ds = distance(rest, a+ab*uc); if (ds < best) { best = ds; fin = (j == 0 && u < 0.0) ? -1 : f; } }
  if (fin >= 0) pt = float(12 + (pid-3)*5 + fin)/255.0; } float d = clamp(-VERTEX.z/10.0,0.0,0.9999)*191.0; ALBEDO = vec3((64.0+floor(d))/255.0, (64.0+fract(d)*191.0)/255.0, (64.0+pt*255.0*8.0)/255.0); }")
	m_dep.set_shader_parameter("joints", joints)
	var anim: String = a[1]
	player.play(anim)
	player.pause()
	var len := player.get_animation(anim).length
	var nf := int(a[2])
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.05
	cam.far = 20.0
	if a[3] == "face":
		_pose(0.0, [1.0, 1.0, 1.0])
		await process_frame
		var hx := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("mixamorig_Head"))
		var hf := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("headfront"))
		var fwd := (hf.origin - hx.origin)
		fwd.y = 0.0
		fwd = fwd.normalized()
		print("fwd ", fwd)
		cam.size = 0.4
		cam.global_position = hx.origin + fwd * 3.0 + Vector3.UP * 0.1
		cam.look_at(hx.origin + Vector3.UP * 0.1)
		vp.size = Vector2i(800, 800)
		(await _shot(m_alb)).save_png(out + "/face.png")
		(await _shot(m_dep)).save_png(out + "/face_d.png")
		var f := FileAccess.open(out + "/face.txt", FileAccess.WRITE)
		f.store_string(var_to_str({"cam": cam.global_transform, "head": hx}))
		quit()
		return
	var marks := {}
	if FileAccess.file_exists(out + "/marks.json"): marks = JSON.parse_string(FileAccess.get_file_as_string(out + "/marks.json"))
	for n in SIZES:
		var ex: Array = EXAG[n]
		var dir := Vector3(sin(0.6), 0.25, cos(0.6)).normalized()
		cam.size = 4.0
		var center := Vector3(0, 0.9, 0)
		cam.global_position = center + dir * 5.0
		cam.look_at(center)
		vp.size = Vector2i(400, 400)
		var box := Rect2i()
		for i in nf:
			_pose(i * len / nf, ex)
			var u := (await _shot(m_alb)).get_used_rect()
			box = u if i == 0 else box.merge(u)
		var px := 4.0 / 400.0
		var c := Vector2(box.position) + Vector2(box.size) * 0.5 - Vector2(200, 200)
		cam.global_position += cam.global_basis.x * c.x * px - cam.global_basis.y * c.y * px
		cam.size = maxf(box.size.x, box.size.y) * px / 0.9
		var k: int = SIZES[n]
		var info := []
		for i in nf:
			_pose(i * len / nf, ex)
			var pre := "%s/%d_%02d_" % [out, n, i]
			vp.size = Vector2i(n * k, n * k)
			(await _shot(m_alb)).save_png(pre + "a.png")
			(await _shot(m_nrm)).save_png(pre + "n.png")
			(await _shot(m_dep)).save_png(pre + "d.png")
			var hx := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("mixamorig_Head"))
			var e := {}
			for key in marks:
				var p: Vector3 = hx * Vector3(marks[key][0], marks[key][1], marks[key][2])
				var s := cam.unproject_position(p)
				e[key] = [s.x / k, s.y / k, -(cam.global_transform.affine_inverse() * p).z]
			info.append(e)
			_pose(i * len / nf, [1.0, 1.0, 1.0])
			vp.size = Vector2i(n, n)
			(await _shot(src_mat)).save_png(pre + "base.png")
		var f := FileAccess.open("%s/%d.json" % [out, n], FileAccess.WRITE)
		f.store_string(JSON.stringify(info))
	quit()
