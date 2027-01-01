extends SceneTree
## Tests for FrameFit (pure maths for fitting the camera to the rendered figure).


## 128 px transparent frame with an opaque box.
func _frame_with_box(box: Rect2i) -> Image:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill_rect(box, Color.WHITE)
	return img


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var small: Dictionary = FrameFit.adjustment(Rect2i(41, 39, 45, 50), 128)
	if not is_equal_approx(small.scale, 50.0 / (128.0 * 0.9)): return "small box scale wrong: %f" % small.scale
	if not (small.shift as Vector2).is_equal_approx(Vector2(-0.5, -0.0)) and not (small.shift as Vector2).length() < 1.0: return "centered box should have ~0 shift, got %s" % small.shift
	if small.done: return "a small box is not done"
	var fitted: Dictionary = FrameFit.adjustment(Rect2i(6, 14, 115, 100), 128)
	if absf(fitted.scale - 1.0) > 0.01 or not fitted.done: return "a box filling 90 percent should be done: %s" % fitted
	var off: Dictionary = FrameFit.adjustment(Rect2i(74, 44, 20, 20), 128)
	if not (off.shift as Vector2).is_equal_approx(Vector2(20, -10)): return "off-center shift should be (20,-10), got %s" % off.shift
	var clipped: Dictionary = FrameFit.adjustment(Rect2i(0, 0, 128, 128), 128)
	if clipped.scale < FrameFit.CLIPPED_MIN_SCALE: return "a box touching the border should pull back at least 1.15x"
	var empty: Dictionary = FrameFit.adjustment(Rect2i(), 128)
	if not empty.done: return "an empty box has nothing to fit"
	var frames: Array[Image] = [_frame_with_box(Rect2i(10, 10, 20, 20)), _frame_with_box(Rect2i(50, 40, 30, 30))]
	if FrameFit.union_rect(frames) != Rect2i(10, 10, 70, 60): return "union rect wrong: %s" % FrameFit.union_rect(frames)
	var blank: Array[Image] = [Image.create(128, 128, false, Image.FORMAT_RGBA8)]
	if FrameFit.union_rect(blank).has_area(): return "transparent frames should give an empty rect"
	if FrameFit.union_rect([] as Array[Image]).has_area(): return "no frames should give an empty rect"
	var streak: Dictionary = FrameFit.adjustment(Rect2i(0, 0, 128, 128), 128, 2)
	if streak.scale < pow(FrameFit.CLIPPED_MIN_SCALE, 3.0) - 0.001: return "clipped passes should grow: expected >= 1.15^3, got %f" % streak.scale
	if not FrameFit.touches_border(Rect2i(0, 5, 50, 50), 128) or FrameFit.touches_border(Rect2i(5, 5, 50, 50), 128): return "touches_border wrong"
	# Room for the outer line: a figure at 90 percent of a 16 px frame leaves less than 2 px.
	var tight := FrameFit.adjustment(Rect2i(1, 1, 14, 14), 16, 0, 2)
	if tight.done or tight.scale <= 1.0: return "the fit must leave room for a 2 px line"
	if not FrameFit.adjustment(Rect2i(2, 2, 12, 12), 16, 0, 2).done: return "12 px inside 16 leaves 2 px on each side"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_frame_fit OK")
	quit(0)
