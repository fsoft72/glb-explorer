extends SceneTree
## Tests for SkeletonOverlay.

const MODEL_LOADER := preload("res://scripts/model_loader.gd")
const SKELETON_OVERLAY := preload("res://scripts/skeleton_overlay.gd")


## Sum of all vertex coordinates of the overlay's first surface (position fingerprint).
func _fingerprint(overlay: MeshInstance3D) -> Vector3:
	var arrays := overlay.mesh.surface_get_arrays(0)
	var sum := Vector3.ZERO
	for v in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
		sum += v
	return sum


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var rig: Dictionary = MODEL_LOADER.load_glb("res://samples/rig.glb")
	# Bone global poses only update inside the scene tree.
	root.add_child(rig.root)
	var skel := rig.skeletons[0] as Skeleton3D
	var overlay = SKELETON_OVERLAY.new()
	overlay.bind(rig.skeletons)
	overlay.set_enabled(true)
	overlay._process(0.0)
	if overlay.mesh == null or overlay.mesh.get_surface_count() == 0: return "overlay should have a surface when bound and enabled"
	var before := _fingerprint(overlay)
	skel.set_bone_pose_rotation(1, Quaternion(Vector3.FORWARD, 0.9))
	overlay._process(0.0)
	if _fingerprint(overlay).is_equal_approx(before): return "overlay should follow bone pose changes"
	overlay.set_enabled(false)
	if overlay.visible: return "disabled overlay should be hidden"
	overlay.set_enabled(true)
	if not overlay.visible: return "enabled overlay with skeletons should be visible"
	overlay.bind([] as Array[Skeleton3D])
	overlay._process(0.0)
	if overlay.mesh != null and overlay.mesh.get_surface_count() > 0: return "empty bind should clear the surface"
	if overlay.visible: return "overlay without skeletons should be hidden"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_skeleton_overlay OK")
	quit(0)
