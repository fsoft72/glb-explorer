extends SceneTree
## Checks that the sample GLB files exist and contain the expected nodes.


## Recursively collect nodes of the given class name.
func _find(node: Node, type_name: String, out: Array) -> Array:
	if node.is_class(type_name):
		out.append(node)
	for child in node.get_children():
		_find(child, type_name, out)
	return out


## Load a GLB file into a scene tree, or null on failure.
func _load(path: String) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
		return null
	return doc.generate_scene(state)


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var rig := _load("res://samples/rig.glb")
	if rig == null:
		return "rig.glb not loadable"
	var skeletons := _find(rig, "Skeleton3D", [])
	if skeletons.size() != 1:
		return "rig.glb should have 1 skeleton"
	if (skeletons[0] as Skeleton3D).get_bone_count() != 3:
		return "rig.glb skeleton should have 3 bones"
	var players := _find(rig, "AnimationPlayer", [])
	if players.size() != 1 or not (players[0] as AnimationPlayer).has_animation("wave"):
		return "rig.glb should have animation 'wave'"
	var plain := _load("res://samples/static.glb")
	if plain == null:
		return "static.glb not loadable"
	if not _find(plain, "Skeleton3D", []).is_empty() or not _find(plain, "AnimationPlayer", []).is_empty():
		return "static.glb should have no skeleton or animations"
	if _find(plain, "MeshInstance3D", []).is_empty():
		return "static.glb should have a mesh"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_samples OK")
	quit(0)
