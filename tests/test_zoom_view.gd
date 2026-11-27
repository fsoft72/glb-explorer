extends SceneTree
## Tests for ZoomView (wheel zoom around the cursor, fit, clamps).


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var view := ZoomView.new()
	view.size = Vector2(200, 200)
	var tex := ImageTexture.create_from_image(Image.create(64, 32, false, Image.FORMAT_RGBA8))
	view.set_texture(tex)
	if not is_equal_approx(view.zoom, 3.125): return "fit zoom should be 3.125, got %f" % view.zoom
	if not view.view_offset.is_equal_approx(Vector2(0, 50)): return "fitted texture should be centered, offset %s" % view.view_offset
	var point := Vector2(120, 90)
	var tex_point_before := (point - view.view_offset) / view.zoom
	view.zoom_at(2.0, point)
	var tex_point_after := (point - view.view_offset) / view.zoom
	if not tex_point_before.is_equal_approx(tex_point_after): return "zoom_at should keep the point under the cursor fixed"
	for i in 20: view.zoom_at(100.0, point)
	if not is_equal_approx(view.zoom, ZoomView.ZOOM_MAX): return "zoom should clamp at 16"
	for i in 20: view.zoom_at(0.0001, point)
	if not is_equal_approx(view.zoom, minf(ZoomView.ZOOM_MIN, 3.125)): return "zoom should clamp at the minimum"
	view.zoom_at(4.0, point)
	var kept_zoom := view.zoom
	view.set_texture(ImageTexture.create_from_image(Image.create(64, 32, false, Image.FORMAT_RGBA8)))
	if not is_equal_approx(view.zoom, kept_zoom): return "same-size texture should keep the zoom"
	view.set_texture(ImageTexture.create_from_image(Image.create(32, 32, false, Image.FORMAT_RGBA8)))
	if not is_equal_approx(view.zoom, 6.25): return "new texture size should refit (200/32 = 6.25), got %f" % view.zoom
	if view.focus_mode != Control.FOCUS_CLICK: return "clicking the preview should take focus (commits a typed spin value)"
	view.set_texture(null)
	view.fit()
	view.zoom_at(2.0, point)
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_zoom_view OK")
	quit(0)
