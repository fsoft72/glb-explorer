extends SceneTree
## Robustness tests of ArtistBuffers with a fake readback (no GPU needed). The shaders are
## checked on a real display by tools/artist_check.gd.


## ArtistBuffers without a GPU.
class FakeBuffers extends ArtistBuffers:
	var broken := false
	var shader_failed := false
	var grabs := 0

	func _wait_for_draw() -> void:
		await get_tree().process_frame

	func _grab(viewport: SubViewport) -> Image:
		grabs += 1
		if broken: return null
		var image := Image.create(viewport.size.x, viewport.size.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE if shader_failed else Color8(0, 0, ArtistFrame.SIGNATURE)) # a broken shader draws white
		return image


var _frames: Array[ArtistFrame] = []
var _done := false


## Run a render and keep its result.
func _render(buffers: ArtistBuffers, cam: Camera3D, player: AnimationPlayer, cancelled: Callable) -> void:
	_done = false
	_frames = await buffers.render(cam, Vector2(100, 100), player, &"wave" if player != null else &"", PackedFloat32Array([0.0, 0.2, 0.4]), 32, ArtistSettings.new(), cancelled)
	_done = true


## Wait up to `frames` process frames for the render to finish.
func _wait_done(frames: int) -> bool:
	for i in frames:
		if _done: return true
		await process_frame
	return _done


## A person's skeleton with one mesh: small sizes enlarge head, hands and feet of the copy only.
func _check_proportions(buffers: ArtistBuffers) -> String:
	var skeleton := Skeleton3D.new()
	for bone in [["Hips", -1], ["Spine", 0], ["Head", 1], ["HeadTop_End", 2], ["LeftHand", 1], ["RightHand", 1], ["LeftFoot", 0], ["RightFoot", 0], ["LeftToeBase", 6]]:
		var index := skeleton.add_bone(bone[0])
		if bone[1] >= 0: skeleton.set_bone_parent(index, bone[1])
	var model := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	model.add_child(skeleton)
	model.add_child(mi)
	root.add_child(model)
	if not ModelAnalysis.is_humanoid(skeleton): return "the test skeleton is a person"
	buffers.bind_model(model, [skeleton], ModelAnalysis.analyse(model, [skeleton]))
	var copy := buffers.get_skeleton_copies()[0]
	var settings := ArtistSettings.new()
	buffers.sync_poses(ArtistBuffers.part_scales(settings, 36))
	if not copy.get_bone_pose_scale(2).is_equal_approx(Vector3.ONE * 1.75): return "the head is 1.75 times larger at 36 px"
	if not copy.get_bone_pose_scale(4).is_equal_approx(Vector3.ONE * 1.3) or not copy.get_bone_pose_scale(6).is_equal_approx(Vector3.ONE * 1.35): return "hands 1.3 and feet 1.35 at 36 px"
	if not copy.get_bone_pose_scale(3).is_equal_approx(Vector3.ONE) or not copy.get_bone_pose_scale(8).is_equal_approx(Vector3.ONE): return "bones below the head and the foot are scaled only once"
	if not skeleton.get_bone_pose_scale(2).is_equal_approx(Vector3.ONE): return "the viewer's skeleton is not scaled"
	buffers.sync_poses(ArtistBuffers.part_scales(settings, 256))
	if not copy.get_bone_pose_scale(2).is_equal_approx(Vector3.ONE): return "no exaggeration at 256 px"
	settings.exaggerate = false
	buffers.sync_poses(ArtistBuffers.part_scales(settings, 36))
	if not copy.get_bone_pose_scale(2).is_equal_approx(Vector3.ONE): return "no exaggeration when switched off"
	model.free()
	return ""


## Rigid meshes on the bones of a person follow the enlarged bone and belong to its part.
func _check_attached(buffers: ArtistBuffers) -> String:
	var skeleton := Skeleton3D.new()
	for bone: String in ["Hips", "Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot"]:
		var index := skeleton.add_bone(bone)
		if index > 0: skeleton.set_bone_parent(index, 0)
		skeleton.set_bone_rest(index, Transform3D(Basis.IDENTITY, Vector3(0, index, 0)))
	skeleton.reset_bone_poses()
	var model := Node3D.new()
	var holder := BoneAttachment3D.new()
	var hat := MeshInstance3D.new()
	var prop := MeshInstance3D.new()
	hat.mesh = BoxMesh.new()
	prop.mesh = BoxMesh.new()
	hat.position = Vector3(0, 0.2, 0)
	model.add_child(skeleton)
	skeleton.add_child(holder)
	holder.bone_name = "Head"
	holder.add_child(hat)
	model.add_child(prop)
	root.add_child(model)
	buffers.bind_model(model, [skeleton], ModelAnalysis.analyse(model, [skeleton]))
	buffers.sync_poses(ArtistBuffers.part_scales(ArtistSettings.new(), 36))
	var parts := {}
	var places := {}
	for i in buffers.get_copies().size():
		var copy := buffers.get_copies()[i]
		parts[buffers._sources[i]] = copy.get_surface_override_material(0).get_shader_parameter("surface_part")
		places[buffers._sources[i]] = copy.global_transform
	if parts[hat] != float(ModelAnalysis.Part.HEAD): return "a hat belongs to the head, got part %s" % parts[hat]
	if parts[prop] <= ModelAnalysis.LAST_FINGER: return "a loose mesh is no body part, got %s" % parts[prop]
	if not places[hat].is_equal_approx(Transform3D(Basis.from_scale(Vector3.ONE * 1.75), Vector3(0, 1.35, 0))): return "a hat grows with the head: %s" % places[hat]
	if not places[prop].is_equal_approx(Transform3D.IDENTITY): return "a loose mesh stays in place"
	model.free()
	return ""


## The data material keeps the alpha cutoff, the roughness and its texture channel.
func _check_surface_values(buffers: ArtistBuffers) -> String:
	var source := StandardMaterial3D.new()
	source.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	source.alpha_scissor_threshold = 0.2
	source.roughness = 0.3
	source.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	var material := buffers._make_material(source)
	if not is_equal_approx(material.get_shader_parameter("cutoff"), 0.2): return "the cutoff of the file is used"
	if not is_equal_approx(material.get_shader_parameter("roughness"), 0.3) or material.get_shader_parameter("roughness_channel") != Vector4(0, 1, 0, 0): return "roughness and its channel are passed on"
	return ""


## Sides the viewer hides are hidden here too (a one-sided cape seen from behind).
func _check_hidden_sides(buffers: ArtistBuffers) -> String:
	var wanted := { BaseMaterial3D.CULL_BACK: "cull_back", BaseMaterial3D.CULL_FRONT: "cull_front", BaseMaterial3D.CULL_DISABLED: "cull_disabled" }
	for mode: BaseMaterial3D.CullMode in wanted:
		var source := StandardMaterial3D.new()
		source.cull_mode = mode
		var material := buffers._make_material(source)
		if not material.shader.code.contains("render_mode unshaded, %s," % wanted[mode]): return "culling of the material must be kept: " + wanted[mode]
		if material.shader != buffers._make_material(source).shader: return "one shader per mode, not per material"
	if not buffers._make_material(null).shader.code.contains("cull_back"): return "no material: back sides are hidden"
	return ""


## Vertices carry their part, and the finger found from the rest position whatever the weights say.
func _check_finger_vertices(buffers: ArtistBuffers) -> String:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(1, 2.5, 0), Vector3(0, 9, 0)])
	arrays[Mesh.ARRAY_BONES] = PackedInt32Array([0, 0, 0, 0, 1, 0, 0, 0])
	arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0])
	var joints: Array[PackedVector3Array] = [PackedVector3Array([Vector3(0, 1, 0), Vector3(0, 2, 0), Vector3(0, 3, 0), Vector3(0, 4, 0)]), PackedVector3Array([Vector3(1, 1, 0), Vector3(1, 2, 0), Vector3(1, 3, 0), Vector3(1, 4, 0)])]
	var parts := PackedInt32Array([ModelAnalysis.Part.LEFT_HAND, ModelAnalysis.Part.TORSO])
	var got := buffers._vertex_parts(arrays, parts, { ModelAnalysis.Part.LEFT_HAND: joints })
	if got != PackedFloat32Array([3, 13, 11, 11]): return "part and finger part of each vertex: %s" % got
	if buffers._vertex_parts(arrays, parts, {}) != PackedFloat32Array([3, 3, 11, 11]): return "no finger bones, one part per hand"
	return ""


## Without a usable picture there is no face and no crash.
func _check_no_face(buffers: ArtistBuffers) -> String:
	var found: Dictionary = await buffers.find_face()
	if found.points != null or found.confidence != 0.0: return "a blank picture has no face"
	return ""


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	await process_frame
	var never := func() -> bool: return false
	var buffers := FakeBuffers.new()
	root.add_child(buffers)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 0, 5)
	_render(buffers, cam, null, never)
	if not await _wait_done(60) or not _frames.is_empty() or buffers.last_error == "": return "without a model: no frames and a message"
	var rig: Dictionary = ModelLoader.load_glb("res://samples/rig.glb")
	root.add_child(rig.root)
	var analysis := ModelAnalysis.analyse(rig.root, rig.skeletons)
	# Wireframe is on: the copies must use the original mesh.
	var source: MeshInstance3D = ModelLoader.find_nodes(rig.root, &"MeshInstance3D")[0]
	var original := source.mesh
	ViewModes.new().apply(rig.root, ViewModes.Mode.WIREFRAME)
	var shown := source.mesh
	buffers.bind_model(rig.root, rig.skeletons, analysis)
	var copies := buffers.get_copies()
	if copies.size() != 1: return "one copy per mesh expected"
	if copies[0].mesh.surface_get_array_len(0) != original.surface_get_array_len(0): return "the copy must come from the original mesh, not from the wireframe"
	if copies[0].get_world_3d() == root.world_3d: return "copies live in their own world, unseen by the viewer"
	# The originals are left as they were.
	var skeleton: Skeleton3D = rig.skeletons[0]
	var pose := skeleton.get_bone_pose(1)
	var override := source.material_override
	_render(buffers, cam, rig.anim_player, never)
	if not await _wait_done(120): return "the render should finish"
	if _frames.size() != 3 or _frames[0].size != 32: return "3 frames of 32 px expected, got %d (%s)" % [_frames.size(), buffers.last_error]
	if buffers.last_error != "": return "no error expected: " + buffers.last_error
	if source.mesh != shown or source.material_override != override or source.layers != 1: return "the viewer's mesh, material and layers must not change"
	if rig.anim_player.is_playing(): return "a stopped player stays stopped"
	if not skeleton.get_bone_pose(1).is_equal_approx(pose): return "bone poses must be back after the render"
	# The copied skeleton follows the original pose.
	skeleton.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, 0.5))
	buffers.sync_poses()
	if not buffers.get_skeleton_copies()[0].get_bone_pose(1).is_equal_approx(skeleton.get_bone_pose(1)): return "the copied skeleton follows the original"
	# Kept buffers can be reduced again without drawing the model.
	if not buffers.has_kept_buffers(): return "small buffers are kept"
	buffers.grabs = 0
	var again := await buffers.reduce_again(ArtistSettings.new(), never)
	if again.size() != 3 or buffers.grabs != 3: return "reducing again reads back one image per frame, got %d" % buffers.grabs
	# Cancelled: empty result, and the next render works.
	var calls := [0]
	_render(buffers, cam, null, func() -> bool:
		calls[0] += 1
		return calls[0] > 2)
	if not await _wait_done(120) or not _frames.is_empty() or buffers.last_error != "": return "a cancelled render returns nothing and is not an error"
	if buffers.has_kept_buffers(): return "a cancelled render leaves no kept buffers"
	# Broken readback: message, no frames.
	buffers.broken = true
	_render(buffers, cam, null, never)
	if not await _wait_done(120) or not _frames.is_empty() or buffers.last_error == "": return "a failed readback must set last_error"
	buffers.broken = false
	buffers.shader_failed = true
	_render(buffers, cam, null, never)
	if not await _wait_done(120) or not _frames.is_empty() or buffers.last_error == "": return "an image not written by the reduce shader must set last_error"
	buffers.shader_failed = false
	# Model freed in the middle of a render.
	_render(buffers, cam, rig.anim_player, never)
	await process_frame
	rig.root.free()
	if not await _wait_done(120): return "a freed model must not block the renderer"
	var plain: Dictionary = ModelLoader.load_glb("res://samples/static.glb")
	root.add_child(plain.root)
	buffers.bind_model(plain.root, [], ModelAnalysis.analyse(plain.root, []))
	_render(buffers, cam, null, never)
	if not await _wait_done(120) or _frames.size() != 3: return "the next model should render after a freed one"
	var error := _check_finger_vertices(buffers)
	if error == "": error = _check_hidden_sides(buffers)
	if error == "": error = _check_attached(buffers)
	if error == "": error = _check_surface_values(buffers)
	if error == "": error = await _check_no_face(buffers)
	return error if error != "" else _check_proportions(buffers)


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_artist_buffers OK")
	quit(0)
