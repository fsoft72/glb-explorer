extends SceneTree
## Tests for OrbitCamera.

const ORBIT_CAMERA := preload("res://scripts/orbit_camera.gd")


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var cam = ORBIT_CAMERA.new()
	cam.frame(Vector3.ZERO, 1.0)
	if cam.distance <= 1.0:
		return "frame should place camera farther than the radius"
	var to_target: Vector3 = (Vector3.ZERO - cam.position).normalized()
	if (-cam.basis.z).dot(to_target) < 0.999:
		return "camera should look at target"
	var d0: float = cam.distance
	var yaw0: float = cam.yaw
	cam.orbit(Vector2(100, 0))
	if is_equal_approx(cam.yaw, yaw0):
		return "orbit should change yaw"
	if not is_equal_approx(cam.distance, d0):
		return "orbit should keep distance"
	cam.orbit(Vector2(0, 100000))
	if absf(cam.pitch) > deg_to_rad(89.0) + 0.0001:
		return "pitch should be clamped to 89 degrees"
	cam.orbit(Vector2(0, -200000))
	if absf(cam.pitch) > deg_to_rad(89.0) + 0.0001:
		return "pitch should be clamped to 89 degrees (other side)"
	cam.reset()
	cam.zoom(1.0)
	if cam.distance >= d0:
		return "zoom(1) should shrink distance"
	cam.zoom(-1000.0)
	if cam.distance > 1.0 * 50.0 + 0.0001:
		return "zoom out should be clamped to radius*50"
	cam.zoom(1000.0)
	if cam.distance < 1.0 * 0.05 - 0.0001:
		return "zoom in should be clamped to radius*0.05"
	cam.reset()
	var t0: Vector3 = cam.target
	cam.pan(Vector2(50, 30))
	var moved: Vector3 = cam.target - t0
	if moved.length() < 0.0001:
		return "pan should move target"
	if absf(moved.normalized().dot(-cam.basis.z)) > 0.001:
		return "pan should move perpendicular to view direction"
	var cam0 = ORBIT_CAMERA.new()
	cam0.frame(Vector3.ZERO, 0.0)
	if is_nan(cam0.distance) or is_inf(cam0.distance) or cam0.distance <= 0.0:
		return "frame with zero radius should produce a valid distance"
	cam.orbit(Vector2(300, 40))
	cam.pan(Vector2(10, 10))
	cam.reset()
	if not cam.target.is_equal_approx(Vector3.ZERO) or not is_equal_approx(cam.distance, d0):
		return "reset should restore the framed state"
	# refocus sets the state that reset() restores.
	var refocus_cam = ORBIT_CAMERA.new()
	refocus_cam.frame(Vector3.ZERO, 1.0)
	refocus_cam.refocus(Vector3(1, 2, 3), 4.0)
	if not refocus_cam.target.is_equal_approx(Vector3(1, 2, 3)) or not is_equal_approx(refocus_cam.distance, 4.0): return "refocus should set target and distance"
	refocus_cam.orbit(Vector2(80, 20))
	refocus_cam.pan(Vector2(30, 30))
	refocus_cam.reset()
	if not refocus_cam.target.is_equal_approx(Vector3(1, 2, 3)) or not is_equal_approx(refocus_cam.distance, 4.0): return "reset should return to the refocused view"
	if not is_equal_approx(refocus_cam.yaw, ORBIT_CAMERA.DEFAULT_YAW): return "reset should restore the default angles"
	refocus_cam.refocus(Vector3.ZERO, 100000.0)
	if refocus_cam.distance > 50.0 + 0.001: return "refocus distance should be clamped to radius*50"
	# refocus keeps the user's viewing angle; reset returns to the refocused view and angle.
	var angle_cam = ORBIT_CAMERA.new()
	angle_cam.frame(Vector3.ZERO, 1.0)
	angle_cam.orbit(Vector2(150, 40))
	var kept_yaw: float = angle_cam.yaw
	var kept_pitch: float = angle_cam.pitch
	angle_cam.refocus(Vector3(0, 1, 0), 3.0)
	if not is_equal_approx(angle_cam.yaw, kept_yaw) or not is_equal_approx(angle_cam.pitch, kept_pitch): return "refocus must keep yaw and pitch"
	angle_cam.orbit(Vector2(-300, 80))
	angle_cam.reset()
	if not is_equal_approx(angle_cam.yaw, kept_yaw) or not is_equal_approx(angle_cam.pitch, kept_pitch): return "reset after refocus should return to the refocused angle"
	angle_cam.frame(Vector3.ZERO, 1.0)
	if not is_equal_approx(angle_cam.yaw, ORBIT_CAMERA.DEFAULT_YAW): return "frame() should restore the default angle"
	# View cameras must never draw the export outline quad (layer 3).
	if (cam.cull_mask & 4) != 0: return "OrbitCamera must not see layer 3"
	if (cam.cull_mask & 1) == 0 or (cam.cull_mask & 2) == 0: return "OrbitCamera must see layers 1 and 2"
	# Mouse mapping: LMB orbit, Shift+LMB pan, Alt+LMB and MMB ignored.
	cam.reset()
	var yaw_before: float = cam.yaw
	cam._unhandled_input(_motion(MOUSE_BUTTON_MASK_LEFT, false, false))
	if is_equal_approx(cam.yaw, yaw_before): return "LMB drag should orbit"
	yaw_before = cam.yaw
	cam._unhandled_input(_motion(MOUSE_BUTTON_MASK_LEFT, false, true))
	if not is_equal_approx(cam.yaw, yaw_before): return "Alt+LMB must not orbit the camera"
	cam._unhandled_input(_motion(MOUSE_BUTTON_MASK_MIDDLE, false, false))
	if not is_equal_approx(cam.yaw, yaw_before): return "MMB should no longer orbit"
	var target_before: Vector3 = cam.target
	cam._unhandled_input(_motion(MOUSE_BUTTON_MASK_LEFT, true, false))
	if cam.target.is_equal_approx(target_before): return "Shift+LMB drag should pan"
	if not is_equal_approx(cam.yaw, yaw_before): return "Shift+LMB should pan, not orbit"
	return ""


## Build a mouse motion event (relative 40,20) with the given button mask and modifiers.
func _motion(mask: int, shift: bool, alt: bool) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(40, 20)
	ev.button_mask = mask
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	return ev


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_orbit_camera OK")
	quit(0)
