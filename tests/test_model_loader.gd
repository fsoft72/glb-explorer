extends SceneTree
## Tests for ModelLoader.

const MODEL_LOADER := preload("res://scripts/model_loader.gd")


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var rig: Dictionary = MODEL_LOADER.load_glb("res://samples/rig.glb")
	if rig.error != "" or rig.root == null:
		return "rig.glb should load: " + str(rig.error)
	if rig.skeletons.size() != 1:
		return "rig.glb should report 1 skeleton"
	if rig.anim_player == null or not rig.anim_player.has_animation("wave"):
		return "rig.glb should report anim_player with 'wave'"
	if rig.bounds.size.length() <= 0.0:
		return "rig.glb bounds should be non-empty"
	var plain: Dictionary = MODEL_LOADER.load_glb("res://samples/static.glb")
	if plain.root == null or not plain.skeletons.is_empty() or plain.anim_player != null:
		return "static.glb should have no skeletons and no anim_player"
	var missing: Dictionary = MODEL_LOADER.load_glb("res://nonexistent.glb")
	if missing.root != null or missing.error == "":
		return "missing file should return error"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	var f := FileAccess.open("res://tests/out/fake.glb", FileAccess.WRITE)
	f.store_string("this is not a glb")
	f.close()
	var fake: Dictionary = MODEL_LOADER.load_glb("res://tests/out/fake.glb")
	if fake.root != null or fake.error == "":
		return "corrupt file should return error"
	if MODEL_LOADER.compute_bounds(Node3D.new()).size != Vector3.ZERO:
		return "no meshes should give an empty AABB"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_model_loader OK")
	quit(0)
