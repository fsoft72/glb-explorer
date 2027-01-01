extends SceneTree
## Tests for ModelAnalysis: body parts, color zones and ramps.

const MODEL_LOADER := preload("res://scripts/model_loader.gd")


## Skeleton from [name, parent index] pairs.
func _skeleton(bones: Array) -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	for bone in bones:
		var index := skeleton.add_bone(bone[0])
		if bone[1] >= 0: skeleton.set_bone_parent(index, bone[1])
	return skeleton


## Root holding one mesh instance per mesh.
func _model(meshes: Array) -> Node3D:
	var model := Node3D.new()
	for mesh in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		model.add_child(mi)
	return model


## Box with one flat or textured material.
func _box(color: Color, texture: Texture2D = null) -> Mesh:
	var box := BoxMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.albedo_texture = texture
	box.material = material
	return box


## Distance of the nearest zone to a color.
func _nearest(zones: PackedVector3Array, color: Color) -> float:
	var best := INF
	for zone in zones: best = minf(best, zone.distance_to(Oklab.from_srgb(color)))
	return best


## Hue angle (degrees) of an Oklab color.
func _hue(lab: Vector3) -> float:
	return rad_to_deg(atan2(lab.z, lab.y))


## Bone names and bone chains.
func _check_parts() -> String:
	for name in ["mixamorig_LeftHand", "mixamorig:LeftHand", "LeftHand", "hand.L", "hand_l", "mixamorig_LeftHandIndex2", "index_01_l"]:
		if ModelAnalysis.part_for_bone(name) != 3: return "%s should be the left hand, got %d" % [name, ModelAnalysis.part_for_bone(name)]
	var expected := {"Head": 1, "headfront": 1, "neck_01": 2, "RightHand": 4, "LeftForeArm": 5, "upperarm_r": 6, "LeftToeBase": 7, "foot.R": 8, "LeftUpLeg": 9, "calf_r": 10, "Spine2": 11, "LeftShoulder": 11, "Hips": 11, "bone_12": 0, "Armature": 0, "arm": 0}
	for name in expected:
		if ModelAnalysis.part_for_bone(name) != expected[name]: return "%s should be part %d, got %d" % [name, expected[name], ModelAnalysis.part_for_bone(name)]
	var chain := _skeleton([["b0", -1], ["b1", 0], ["b2", 1], ["b3", 2], ["b4", 1], ["b5", 4]])
	var model := _model([_box(Color.RED)])
	var analysis := ModelAnalysis.analyse(model, [chain])
	var parts := analysis.bone_parts[0]
	var distinct := {}
	for part in parts: distinct[part] = true
	if distinct.size() != 3 or parts[2] != parts[3] or parts[0] != parts[1]: return "one branch gives 3 parts: %s" % parts
	if analysis.humanoid: return "unknown bones are not a humanoid"
	var person := _skeleton([["Hips", -1], ["Spine", 0], ["Head", 1], ["LeftHand", 1], ["RightHand", 1], ["LeftFoot", 0], ["RightFoot", 0], ["gadget", 3]])
	analysis = ModelAnalysis.analyse(model, [person])
	if not analysis.humanoid: return "head, hands and feet make a humanoid"
	if analysis.bone_parts[0][7] != 3: return "an unknown bone joins its parent's part"
	# Many chains: ids stay within the limit.
	var bones := [["root", -1]]
	for i in 40: bones.append(["x%d" % i, 0])
	for part in ModelAnalysis.analyse(model, [_skeleton(bones)]).bone_parts[0]:
		if part < 2 or part > 23: return "chain ids must stay in 2..23, got %d" % part
	return ""


## Color zones of flat, textured and unusual meshes.
func _check_zones() -> String:
	var flat := ModelAnalysis.analyse(_model([_box(Color.RED), _box(Color.BLUE)]), [])
	var zones := flat.zones_for(0.7)
	if zones.size() != 2: return "two flat materials give 2 zones, got %d" % zones.size()
	if _nearest(zones, Color.RED) > 0.02 or _nearest(zones, Color.BLUE) > 0.02: return "zones should be the flat colors: %s" % zones
	if not is_equal_approx(flat.scale, 1.9): return "a 1 unit box has scale 1.9, got %f" % flat.scale
	var img := Image.create(100, 100, false, Image.FORMAT_RGBA8)
	for y in 100:
		for x in 100: img.set_pixel(x, y, Color.from_hsv(0.0, 0.0, 0.3 + 0.3 * y / 99.0))
	img.fill_rect(Rect2i(20, 20, 14, 14), Color(0.9, 0.1, 0.1))
	var plane := PlaneMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(img)
	plane.material = material
	var textured := ModelAnalysis.analyse(_model([plane]), [])
	zones = textured.zones_for(0.7)
	if _nearest(zones, Color(0.9, 0.1, 0.1)) > 0.08: return "a small red patch needs its own zone: %s" % zones
	if zones.size() > 20: return "at most 20 zones at precision 70"
	if textured.zones_for(0.0).size() > 8: return "at most 8 zones at precision 0"
	if ModelAnalysis.analyse(_model([plane]), []).zones_for(0.7) != zones: return "zones must be repeatable"
	# A tiny gem of a color found nowhere else, 0.25% of the surface.
	img.fill_rect(Rect2i(70, 70, 5, 5), Color(0.1, 0.7, 0.75))
	material.albedo_texture = ImageTexture.create_from_image(img)
	if _nearest(ModelAnalysis.analyse(_model([plane]), []).zones_for(0.7), Color(0.1, 0.7, 0.75)) > 0.08: return "a tiny vivid color needs its own zone"
	# Vertex colors only, no normals, no index.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.GREEN, Color.GREEN, Color.GREEN])
	var bare := ArrayMesh.new()
	bare.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var vertex_material := StandardMaterial3D.new()
	vertex_material.vertex_color_use_as_albedo = true
	bare.surface_set_material(0, vertex_material)
	if _nearest(ModelAnalysis.analyse(_model([bare]), []).zones_for(0.7), Color.GREEN) > 0.02: return "vertex colors should give the zone"
	# Nothing to sample: one neutral zone, no crash.
	if ModelAnalysis.analyse(_model([ArrayMesh.new()]), []).zones_for(0.7).size() != 1: return "an empty mesh gives one neutral zone"
	if ModelAnalysis.analyse(Node3D.new(), []).zones_for(0.7).size() != 1: return "an empty model gives one neutral zone"
	# Wireframe or points shown in the viewer: the original mesh is analysed.
	var box := _box(Color.RED) as BoxMesh
	var red_mesh := ArrayMesh.new() # view modes work on array meshes, as loaded from a GLB
	red_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	red_mesh.surface_set_material(0, box.material)
	var red := _model([red_mesh])
	ViewModes.new().apply(red, ViewModes.Mode.POINTS)
	if _nearest(ModelAnalysis.analyse(red, []).zones_for(0.7), Color.RED) > 0.02: return "view modes must not change the analysis"
	return ""


## Tone ramps.
func _check_ramps() -> String:
	for color in [Color.BLACK, Color(0.1, 0.07, 0.05), Color(0.5, 0.5, 0.5), Color.WHITE, Color(1.0, 0.5, 0.1), Color(0.9, 0.7, 0.6)]:
		for tones in [2, 3, 5, 7]:
			for skin in [false, true]:
				var ramp := ModelAnalysis.ramp(Oklab.from_srgb(color), tones, skin)
				if ramp.size() != tones + 1: return "a ramp has one line color plus the tones"
				for i in tones:
					if ramp[i + 1].x <= ramp[i].x: return "ramp of %s must go from dark to light: %s" % [color, ramp]
	var orange := Oklab.from_srgb(Color(1.0, 0.45, 0.1))
	var shift := absf(_hue(ModelAnalysis.ramp(orange, 5, false)[1]) - _hue(orange))
	if shift > 12.0: return "orange shadows must stay orange, hue moved %.1f degrees" % shift
	return ""


## A texture shared by many surfaces is read once.
func _check_shared_texture() -> String:
	var texture := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	var cache := {}
	var first := ModelAnalysis._small_image(texture, cache)
	if first == null or cache.size() != 1 or not is_same(first, ModelAnalysis._small_image(texture, cache)): return "the same texture is decoded again"
	return ""


## Fingers are told apart by the nearest bone segment, never by the weights.
func _check_fingers() -> String:
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("LeftHand")
	for finger in ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
		for i in range(1, 4):
			var bone := skeleton.add_bone("LeftHand%s%d" % [finger, i])
			skeleton.set_bone_parent(bone, 0 if i == 1 else bone - 1)
	var chains := ModelAnalysis.finger_chains(skeleton)
	if chains.size() != 10 or chains[1] != PackedInt32Array([4, 5, 6]) or not chains[6].is_empty(): return "finger bones in order, left thumb to right pinky: %s" % [chains]
	var joints: Array[PackedVector3Array] = []
	for i in 5: joints.append(ModelAnalysis.finger_joints(PackedVector3Array([Vector3(i, 1, 0), Vector3(i, 2, 0), Vector3(i, 3, 0)])))
	if joints[0].size() != 4 or not joints[0][3].is_equal_approx(Vector3(0, 4, 0)): return "a missing finger tip is added: %s" % joints[0]
	if ModelAnalysis.finger_at(Vector3(1.3, 2.5, 0.1), joints) != 1: return "a point near the second index segment is the index"
	if ModelAnalysis.finger_at(Vector3(3.9, 4.2, 0.0), joints) != 4: return "a point past the tip stays with its finger"
	if ModelAnalysis.finger_at(Vector3(2.0, 0.2, 0.0), joints) != -1: return "a point before the first joint is the palm"
	if ModelAnalysis.finger_at(Vector3.ZERO, [] as Array[PackedVector3Array]) != -1: return "a hand without finger bones stays one part"
	skeleton.free()
	return ""


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	for check in [_check_parts, _check_zones, _check_ramps, _check_shared_texture, _check_fingers]:
		var err: String = check.call()
		if err != "": return err
	var rig: Dictionary = MODEL_LOADER.load_glb("res://samples/rig.glb")
	var analysis := ModelAnalysis.analyse(rig.root, rig.skeletons)
	if analysis.humanoid or analysis.bone_parts.size() != 1 or analysis.zones_for(0.7).is_empty(): return "rig.glb analysis wrong"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_model_analysis OK")
	quit(0)
