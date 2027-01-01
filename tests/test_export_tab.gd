extends SceneTree
## Tests for the 2D Export tab wiring (rendering itself is checked on a real display).


## Number of distinct opaque colors in an image.
func _distinct_colors(img: Image) -> int:
	var seen := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.0 and not (c.a < 1.0): seen[c.to_rgba32()] = true
	return seen.size()


## Buffers that always fail, to check that the reason reaches the user.
class BrokenBuffers extends ArtistBuffers:
	var searches := 0
	var on_search := Callable() ## What the user does while the search runs.
	var confidence := 0.59
	var views := 0

	func render(_source: Camera3D, _view_size: Vector2, _player: AnimationPlayer, _anim: StringName, _times: PackedFloat32Array, _size: int, _settings: ArtistSettings, _is_cancelled: Callable) -> Array[ArtistFrame]:
		last_error = "test failure"
		return [] as Array[ArtistFrame]

	func find_face() -> Dictionary:
		searches += 1
		if on_search.is_valid(): on_search.call()
		return { "points": FacePoints.from_clicks(Vector3.ZERO, Vector3.RIGHT), "confidence": confidence, "view": null }

	func render_points(_points: FacePoints) -> FaceView:
		views += 1
		return null


## Choose a drawing mode as the user would.
func _choose_drawing(tab: ExportTab, mode: int) -> void:
	tab.drawing_select.select(mode)
	tab.drawing_select.item_selected.emit(mode)


## Direct render: outer and inner lines both on or off (the former Outline checkbox).
func _set_outline(tab: ExportTab, on: bool) -> void:
	var inner := ArtistSettings.Inner.OVERLAPS if on else ArtistSettings.Inner.NONE
	tab.outline_options.outer_check.button_pressed = on
	if tab.settings.inner == inner: return
	tab.outline_options.inner_select.select(inner)
	tab.outline_options.inner_select.item_selected.emit(inner)


## Artist data: an evenly lit square in the middle of each frame.
func _artist_data(size: int, count: int) -> Array[ArtistFrame]:
	var out: Array[ArtistFrame] = []
	for n in count:
		var frame := ArtistFrame.create(size)
		for y in range(size / 4, size * 3 / 4):
			for x in range(size / 4, size * 3 / 4):
				var i := y * size + x
				frame.coverage[i] = 1.0
				frame.part[i] = 2
				frame.depth[i] = 1.0
				frame.shade[i] = float(x) / size + n * 0.05
		out.append(frame)
	return out


## Face points: state shown, redraw after a choice, memory per file, reserved eye color.
func _check_face(tab: ExportTab) -> String:
	FacePoints.folder = "user://test_tab_face_points"
	if tab.face_button.disabled or tab.face_label.text != "not found": return "a model without a face says so: " + tab.face_label.text
	var data := _artist_data(64, 2)
	for frame in data: # camera 10 units away, the square is 0.95 units wide
		frame.lens = 0.095
		frame.depth_start = 8.9
		frame.anchor = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -10.0))
		frame.color.fill(Vector3(0.7, 0.05, 0.07))
	tab.set_artist_frames(data)
	await tab.wait_drawing()
	var before: PackedByteArray = tab.sheet.get_data()
	var look := FaceLook.new()
	look.skin = tab._analysis.zones_for(tab.settings.precision)[0]
	look.head = PackedVector3Array([look.skin])
	look.eyes = PackedVector3Array([look.skin, Vector3(0.2, 0.0, 0.0)])
	var points := FacePoints.from_clicks(Vector3(-0.04, 0.1, 0.1), Vector3(0.04, 0.1, 0.1))
	var gen: int = tab.generation
	tab.use_face(points, look, true)
	await tab.wait_drawing()
	if tab.face_label.text != "set by hand": return "the state of the face is shown"
	if tab.sheet.get_data() == before: return "a chosen face is drawn"
	if tab.generation != gen: return "a chosen face needs no new render"
	if FacePoints.load_for(tab.get_model_hash()) == null: return "the choice is remembered for the file"
	tab.palette_spin.value = 3
	tab.palette_check.button_pressed = true
	await tab.wait_palette()
	if not tab.palette.has(Oklab.to_srgb(FaceStrokes.EYE_DARK)) and not tab.palette.has(_as_bytes(Oklab.to_srgb(FaceStrokes.EYE_DARK))): return "the eyes survive the color reducer: %s" % tab.palette
	tab.palette_check.button_pressed = false
	tab.remove_face()
	await tab.wait_drawing()
	if tab.face_label.text != "none" or tab.sheet.get_data() != before: return "No face removes the strokes"
	if not FacePoints.is_refused(tab.get_model_hash()): return "No face is remembered"
	tab.find_face_again()
	if FacePoints.is_refused(tab.get_model_hash()) or tab._face_ready or not tab.is_stale(): return "Automatic forgets the choice and looks for the face again"
	tab.remove_face()
	tab.set_artist_frames(_artist_data(64, 2))
	await tab.wait_drawing()
	_choose_drawing(tab, ExportTab.DRAW_DIRECT)
	if not tab.face_button.disabled: return "face points are for the pixel artist"
	_choose_drawing(tab, ExportTab.DRAW_ARTIST)
	FacePoints.forget(tab.get_model_hash())
	return ""


## Color with 8-bit channels.
func _as_bytes(color: Color) -> Color:
	return Color8(color.r8, color.g8, color.b8)


## Pixel artist mode: redraws without rendering, outline section, reducer, errors.
func _check_artist(main: Control, tab: ExportTab) -> String:
	main.open_file("res://samples/rig.glb")
	tab.outline_options.outer_check.button_pressed = true # the direct render checks turned the lines off
	tab.settings.inner = ArtistSettings.Inner.AUTO
	_choose_drawing(tab, ExportTab.DRAW_ARTIST)
	tab.size_spin.value = 64
	for i in 3: await process_frame # the camera of the new model settles and invalidates the sheet
	tab.set_artist_frames(_artist_data(64, 2))
	await tab.wait_drawing()
	if tab.sheet == null or tab.export_button.disabled: return "artist frames should give a sheet ready for export"
	if tab.sheet.get_pixel(15, 30).a != 1.0: return "the artist draws its outer line"
	if tab.sheet.get_pixel(14, 30).a != 0.0: return "the direct render's ring must not be added to the artist's line"
	if tab.sheet.get_region(Rect2i(0, 0, 64, 64)).get_data() != tab.sprite_player.current_frame().get_data(): return "player and sheet show the same pixels"
	var gen: int = tab.generation
	var before: PackedByteArray = tab.sheet.get_data()
	tab.outline_options.thickness_spin.value = 3
	await tab.wait_drawing()
	if tab.sheet.get_pixel(13, 30).a != 1.0 or tab.sheet.get_data() == before: return "thickness redraws the sheet"
	before = tab.sheet.get_data()
	tab.outline_options.color_select.select(ArtistSettings.ColorMode.BLACK)
	tab.outline_options.color_select.item_selected.emit(ArtistSettings.ColorMode.BLACK)
	await tab.wait_drawing()
	if tab.sheet.get_data() == before: return "the line color redraws the sheet"
	tab.detail_slider.value = 20
	if not tab.export_button.disabled: return "Export PNG waits for the redraw"
	await tab.wait_drawing()
	if not is_equal_approx(tab.settings.detail, 0.2): return "the Detail slider sets the detail"
	if tab.generation != gen: return "outline and detail changes must not render again"
	tab.reset_button.pressed.emit()
	await tab.wait_drawing()
	if not is_equal_approx(tab.settings.detail, 0.7) or tab.detail_slider.value != 70: return "Reset brings the sliders back to 70"
	# Without kept buffers a precision change has to render; with them it does not.
	tab.precision_slider.value = 40
	await tab.wait_drawing()
	if tab.generation == gen: return "without kept buffers a precision change renders again"
	# Inner lines: automatic until the user chooses.
	if tab.outline_options.inner_select.selected != ArtistSettings.Inner.ALL: return "64 px shows All shapes"
	tab.size_spin.value = 36
	if tab.outline_options.inner_select.selected != ArtistSettings.Inner.OVERLAPS: return "36 px shows Overlaps"
	tab.outline_options.inner_select.select(ArtistSettings.Inner.NONE)
	tab.outline_options.inner_select.item_selected.emit(ArtistSettings.Inner.NONE)
	tab.size_spin.value = 64
	if tab.outline_options.inner_select.selected != ArtistSettings.Inner.NONE or tab.settings.inner_for(64) != ArtistSettings.Inner.NONE: return "a user choice survives a size change"
	# rig.glb is not a person: nothing to exaggerate.
	if not tab.exaggerate_check.disabled: return "proportions need a humanoid skeleton"
	# The color reducer works on top of the artist.
	tab.set_artist_frames(_artist_data(64, 2))
	await tab.wait_drawing()
	tab.palette_spin.value = 3
	tab.palette_check.button_pressed = true
	await tab.wait_palette()
	if tab.palette.is_empty() or _distinct_colors(tab.sheet) > 3: return "the reducer should limit the artist's colors"
	tab.detail_slider.value = 50
	await tab.wait_drawing()
	await tab.wait_palette()
	if tab.palette.is_empty() or _distinct_colors(tab.sheet) > 3: return "a redraw keeps the reducer on"
	tab.palette_check.button_pressed = false
	var face_error := await _check_face(tab)
	if face_error != "": return face_error
	# Extreme sizes.
	for size in [16, 512]:
		tab.size_spin.value = size
		tab.set_artist_frames(_artist_data(size, 1))
		await tab.wait_drawing()
		if tab.sheet == null or tab.sheet.get_width() != size: return "%d px should work" % size
	# A newer change cancels the running drawing.
	tab.set_artist_frames(_artist_data(64, 3))
	main.open_file("res://samples/static.glb")
	await tab.wait_drawing()
	if tab.sheet != null: return "a drawing of the old model must be dropped"
	# The reason of a failure reaches the user, and nothing can be exported.
	main.open_file("res://samples/rig.glb")
	tab._fit_requested = false
	var working = tab._buffers
	var broken := BrokenBuffers.new()
	tab.add_child(broken)
	tab._buffers = broken
	main.tabs.current_tab = 1
	for i in 3: await process_frame # the tab becomes visible and frames its camera
	await tab.render_now()
	if not tab.status_label.text.contains("test failure") or not tab.export_button.disabled: return "a failed render must say why, got: " + tab.status_label.text
	if broken.searches != 1 or tab.face_label.text != "not found": return "a doubtful face is not used: %d, %s" % [broken.searches, tab.face_label.text]
	await tab.render_now()
	if broken.searches != 1: return "the face is looked for once per model"
	# Turning the model makes the sheet old, frees its data and is a new chance to find the face.
	tab.set_artist_frames(_artist_data(64, 2))
	await tab.wait_drawing()
	if tab.is_stale(): return "fresh frames are not stale"
	main.viewer.set_model_rotation(Vector3(0, 90, 0))
	for i in 2: await process_frame
	if not tab.is_stale() or not tab.export_button.disabled: return "a rotated model needs a new sheet"
	if not tab._data.is_empty(): return "the data of an old sheet is freed"
	broken.confidence = 1.0
	broken.on_search = tab.remove_face
	await tab.render_now()
	if broken.searches != 2: return "a rotated model is searched again, got %d" % broken.searches
	if tab.face_label.text != "none" or broken.views != 0: return "No face during the search wins, got " + tab.face_label.text
	FacePoints.forget(tab.get_model_hash())
	main.viewer.set_model_rotation(Vector3.ZERO)
	tab._buffers = working
	broken.queue_free()
	return ""


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var tab = main.export_tab
	if main.tabs.get_tab_count() != 2: return "expected 2 tabs"
	if main.tabs.get_tab_title(0) != "3D Viewer" or main.tabs.get_tab_title(1) != "2D Export": return "tab titles wrong"
	if not tab.export_button.disabled: return "Export PNG should be disabled before any sheet exists"
	main.open_file("res://samples/rig.glb")
	if tab.get_animation_names() != [&"wave"]: return "rig.glb animations in export tab should be ['wave']"
	main.open_file("res://samples/static.glb")
	if tab.get_animation_names() != [&"(static pose)"]: return "static model should list '(static pose)'"
	if tab.selected_animation() != &"": return "static pose should select no animation"
	if tab.save_png("res://tests/out/none.png") != ERR_UNCONFIGURED: return "save_png without a sheet should return ERR_UNCONFIGURED"
	var sheet := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(1, 0, 0, 0.5))
	tab.sheet = sheet
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	if tab.save_png("res://tests/out/sheet.png") != OK: return "save_png should succeed"
	var back := Image.load_from_file(ProjectSettings.globalize_path("res://tests/out/sheet.png"))
	if back.get_size() != Vector2i(8, 8) or absf(back.get_pixel(3, 3).a - 0.5) > 0.01: return "saved PNG should keep size and alpha"
	if tab.save_png("/nonexistent_dir_xyz/x.png") == OK: return "save_png to an unwritable path should fail"
	# Home resets the camera of the active tab only.
	main.viewer.camera.orbit(Vector2(120, 30))
	tab.camera.orbit(Vector2(200, 50))
	var viewer_yaw: float = main.viewer.camera.yaw
	main.tabs.current_tab = 1
	var home := InputEventKey.new()
	home.keycode = KEY_HOME
	home.pressed = true
	root.push_input(home)
	if not is_equal_approx(tab.camera.yaw, OrbitCamera.DEFAULT_YAW): return "Home should reset the export camera on tab 2"
	if not is_equal_approx(main.viewer.camera.yaw, viewer_yaw): return "Home on tab 2 must not touch the viewer camera"
	# A new model invalidates the old sheet immediately and is exported only once re-rendered.
	var stale := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	tab.sheet = stale
	tab.export_button.disabled = false
	main.open_file("res://samples/rig.glb")
	if tab.sheet != null or not tab.export_button.disabled: return "loading a model should drop the old sheet and disable Export PNG"
	if not tab.is_stale(): return "tab should be stale after loading a model"
	# While the tab is hidden nothing is rendered (the shared animation player is left alone).
	main.tabs.current_tab = 0
	var gen_before: int = tab.generation
	await tab.render_now()
	if tab.generation != gen_before: return "render_now must not start a render while the tab is hidden"
	# Options: frame count, frame size, outline, grid.
	main.open_file("res://samples/rig.glb")
	if tab.frames_spin.value != 24 or tab.size_spin.value != 128: return "defaults should be 24 frames and 128 px"
	if tab.grid_check.button_pressed: return "grid should be off by default"
	if tab.drawing_select.selected != ExportTab.DRAW_ARTIST: return "the pixel artist is the default drawing"
	if not tab.outline_options.outer_check.button_pressed: return "the outer line is on by default"
	_choose_drawing(tab, ExportTab.DRAW_DIRECT)
	if not tab.outline_options.thickness_spin.editable == false or tab.detail_slider.editable or tab.precision_slider.editable: return "the direct render has only the two line switches"
	if tab.outline_options.outer_check.disabled or tab.outline_options.inner_select.disabled: return "the direct render keeps outer and inner lines"
	_set_outline(tab, false)
	if tab.size_spin.min_value != 16 or tab.size_spin.max_value != 512: return "frame size range should be 16..512"
	var gen_opts: int = tab.generation
	tab.frames_spin.value = 10
	if tab.current_times().size() != 10: return "current_times should follow the frames spin"
	if tab.generation == gen_opts: return "changing the frame count should invalidate the render"
	tab.anim_select.item_selected.emit(0)
	if tab.frames_spin.value != 24: return "changing the animation should reset the frame count to automatic"
	gen_opts = tab.generation
	tab.size_spin.value = 64
	if tab.generation == gen_opts: return "changing the frame size should invalidate the render"
	main.open_file("res://samples/static.glb")
	if tab.frames_spin.value != 1 or tab.frames_spin.editable: return "static pose should fix frames at 1 and lock the spin"
	main.open_file("res://samples/rig.glb")
	if not tab.frames_spin.editable: return "frames spin should unlock for an animated model"
	var f0 := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	f0.set_pixel(3, 3, Color.RED)
	var f1 := f0.duplicate()
	tab.set_frames([f0, f1] as Array[Image])
	if tab.sheet == null: return "set_frames should build a sheet"
	var gen_toggle: int = tab.generation
	_set_outline(tab, true)
	if tab.generation == gen_toggle: return "toggling outline must re-render (the depth lines are part of the render)"
	if not tab.export_button.disabled: return "Export PNG should wait for the re-render after toggling outline"
	if not tab._renderer.is_outline_enabled(): return "checking Outline should enable the outline pass"
	_set_outline(tab, false)
	if tab._renderer.is_outline_enabled(): return "unchecking Outline should disable the outline pass"
	_set_outline(tab, true)
	tab.set_frames([f0, f1] as Array[Image])
	if tab.sheet.get_pixel(3, 4) != Color.BLACK: return "outer ring expected from the alpha-based CPU outline (covers alpha-blended parts that write no depth)"
	var gen_grid: int = tab.generation
	var plain_data: PackedByteArray = tab.sheet.get_data()
	tab.grid_check.button_pressed = true
	if tab.generation != gen_grid: return "toggling grid must not re-render"
	if tab.export_button.disabled: return "Export PNG should stay enabled after toggling grid"
	if tab.sheet.get_data() == plain_data: return "grid should change the sheet"
	if tab.sheet.get_pixel(7, 0).a <= 0.0: return "grid line expected on the sheet"
	# Auto-fit: measures the rendered figure and nudges the camera (no GPU needed with fake frames).
	main.open_file("res://samples/rig.glb")
	if not tab._fit_requested: return "loading a model should request a fit"
	tab.size_spin.value = 128
	var small := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	small.fill_rect(Rect2i(90, 20, 20, 20), Color.WHITE)
	var cam_before_target: Vector3 = tab.camera.target
	var cam_before_distance: float = tab.camera.distance
	if not tab.fit_step([small] as Array[Image]): return "a small off-center figure should adjust the camera"
	var moved: Vector3 = tab.camera.target - cam_before_target
	if moved.dot(tab.camera.basis.x) <= 0.0 or moved.dot(tab.camera.basis.y) <= 0.0: return "target should move right and up toward the figure"
	if tab.camera.distance >= cam_before_distance: return "a small figure should bring the camera closer"
	var big := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	big.fill_rect(Rect2i(6, 6, 115, 115), Color.WHITE)
	tab.request_fit()
	if tab.fit_step([big] as Array[Image]): return "a figure filling about 90 percent is already fitted"
	if tab._fit_requested: return "a finished fit should clear the request"
	var before: Vector3 = tab.camera.target
	tab.request_fit()
	if tab.fit_step([Image.create(128, 128, false, Image.FORMAT_RGBA8)] as Array[Image]): return "frames without visible pixels leave the camera alone"
	if not tab.camera.target.is_equal_approx(before): return "empty frames must not move the camera"
	tab.request_fit()
	var passes := 0
	while tab.fit_step([small] as Array[Image]):
		passes += 1
		if passes > 10: return "the fit loop must stop after PASS_LIMIT passes"
	if passes != FrameFit.PASS_LIMIT: return "expected %d fit passes, got %d" % [FrameFit.PASS_LIMIT, passes]
	tab._fit_requested = false
	tab.fit_button.pressed.emit()
	if not tab._fit_requested: return "the Fit button should request a fit"
	tab._fit_requested = false
	tab.anim_select.item_selected.emit(0)
	if not tab._fit_requested: return "changing the animation should request a fit"
	# Review fixes: angle kept, clipped growth, no stuck request, no sheet while a pass is pending.
	tab.request_fit()
	tab.camera.orbit(Vector2(120, 30))
	var yaw_before: float = tab.camera.yaw
	tab.fit_step([small] as Array[Image])
	if not is_equal_approx(tab.camera.yaw, yaw_before): return "a fit pass must keep the camera angle"
	tab.request_fit()
	var full := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	full.fill(Color.WHITE)
	var ratios: Array[float] = []
	for i in 3:
		var d0: float = tab.camera.distance
		if not tab.fit_step([full] as Array[Image]): return "a clipped figure should keep pulling back (pass %d)" % i
		ratios.append(tab.camera.distance / d0)
	if not (ratios[1] > ratios[0] and ratios[2] > ratios[1]): return "clipped pull-back should grow each pass: %s" % [ratios]
	tab.camera.refocus(Vector3.ZERO, 0.0)
	tab.request_fit()
	var tiny := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	tiny.fill_rect(Rect2i(59, 59, 10, 10), Color.WHITE)
	if tab.fit_step([tiny] as Array[Image]): return "a fit that cannot move the camera must stop"
	if tab._fit_requested: return "a fit that cannot move the camera must clear the request"
	# Palette: shared N colors for all frames, hard alpha, grid not quantized.
	_set_outline(tab, false)
	tab.grid_check.button_pressed = false
	var pframes: Array[Image] = []
	for i in 3:
		var g := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		for y in 8:
			for x in 8: g.set_pixel(x, y, Color8(x * 30 + i * 10, y * 30, 100 + i * 20, 255))
		pframes.append(g)
	pframes[0].set_pixel(0, 0, Color8(255, 0, 0, 100))
	tab.set_frames(pframes)
	if _distinct_colors(tab.sheet) <= 8: return "test frames should have many colors before the palette"
	if tab.palette_check.button_pressed or int(tab.palette_spin.value) != 16: return "palette should be off with 16 colors by default"
	tab.palette_spin.value = 2
	tab.palette_check.button_pressed = true
	await tab.wait_palette()
	if tab.palette.size() == 0 or tab.palette.size() > 2: return "palette of at most 2 colors expected, got %d" % tab.palette.size()
	if _distinct_colors(tab.sheet) > 2: return "sheet should use at most 2 colors, got %d" % _distinct_colors(tab.sheet)
	if tab.export_button.disabled: return "Export PNG should be enabled once the palette is applied"
	if tab.sheet.get_pixel(0, 0).a != 0.0: return "a semi-transparent pixel should become transparent with the palette on"
	for y in tab.sheet.get_height():
		for x in tab.sheet.get_width():
			var a: float = tab.sheet.get_pixel(x, y).a
			if a != 0.0 and a != 1.0: return "alpha must be 0 or 1 with the palette on"
	tab.grid_check.button_pressed = true
	if tab.sheet.get_pixel(7, 0).a <= 0.0: return "grid line expected over the quantized sheet"
	var interior: Color = tab.sheet.get_pixel(3, 3)
	var in_palette := false
	for c in tab.palette: if c.to_rgba32() == interior.to_rgba32(): in_palette = true
	if not in_palette: return "cell interiors keep palette colors when the grid is on"
	tab.palette_spin.value = 4
	await tab.wait_palette()
	if tab.palette.size() > 4 or tab.palette.size() < 3: return "changing the spin should recompute a 3-4 color palette, got %d" % tab.palette.size()
	tab.palette_check.button_pressed = false
	if not tab.palette.is_empty(): return "turning the palette off should clear it"
	if _distinct_colors(tab.sheet) <= 8: return "turning the palette off should restore the original colors"
	tab.palette_check.button_pressed = true
	tab.set_frames(pframes)
	await tab.wait_palette()
	if tab.palette.is_empty(): return "new frames with the palette on should recompute it"
	tab.palette_check.button_pressed = false
	# Styles, fixed palettes and dither were removed.
	if "style_select" in tab or "dither_slider" in tab: return "styles and dither were removed"
	tab.grid_check.button_pressed = false
	# Hard alpha + outline: the ring follows the thresholded figure (no gap, no specks around faint pixels).
	var ring_frame := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for x in 3: ring_frame.set_pixel(x, 3, Color8(200, 50, 50, 255))
	ring_frame.set_pixel(3, 3, Color8(200, 50, 50, 60)) # faint pixel at the end of the figure
	ring_frame.set_pixel(6, 6, Color8(200, 50, 50, 60)) # lone faint pixel
	_set_outline(tab, true)
	tab.palette_spin.value = 4
	tab.palette_check.button_pressed = true
	tab.set_frames([ring_frame] as Array[Image])
	await tab.wait_palette()
	if tab.sheet.get_pixel(3, 3) != Color.BLACK: return "ring must touch the figure: black expected where the faint pixel was"
	if tab.sheet.get_pixel(4, 3).a != 0.0: return "no ring beyond a faint pixel"
	if tab.sheet.get_pixel(6, 5).a != 0.0 or tab.sheet.get_pixel(6, 6).a != 0.0: return "a lone faint pixel must leave no specks"
	# Spin change reuses the histogram; slow frames exercise awaiting, busy state and cancellation.
	var builder_before = tab._palette_builder
	tab.palette_spin.value = 6
	await tab.wait_palette()
	if tab._palette_builder != builder_before: return "changing the color count must reuse the histogram (no add_frame pass)"
	tab.palette_check.button_pressed = false
	_set_outline(tab, false)
	var slow_frames: Array[Image] = []
	for i in 3:
		var g := Image.create(300, 300, false, Image.FORMAT_RGBA8)
		for y in 300:
			g.set_pixel(y, y, Color8(y % 256, (y * 2) % 256, i * 60, 255))
		slow_frames.append(g)
	tab.set_frames(slow_frames)
	tab.palette_check.button_pressed = true
	if not tab._palette_busy or not tab.export_button.disabled: return "Export PNG must stay disabled while the palette computes"
	tab.palette_check.button_pressed = false
	await tab.wait_palette()
	if tab._palette_busy or not tab.palette.is_empty(): return "turning the palette off must cancel the computation"
	await tab.get_tree().process_frame
	await tab.get_tree().process_frame
	if not tab.palette.is_empty() or tab._palette_busy: return "a cancelled computation must not apply a palette later"
	tab.set_frames(slow_frames) # the camera signature may have invalidated the sheet while awaiting frames
	tab.palette_check.button_pressed = true
	await tab.wait_palette()
	if tab.palette.is_empty() or tab.export_button.disabled: return "the slow frames should finish with a palette and Export PNG enabled"
	tab.palette_check.button_pressed = false
	_set_outline(tab, false)
	# Animated preview: the player shows exactly the frames that go into the sheet.
	tab.palette_check.button_pressed = false
	_set_outline(tab, false)
	tab.grid_check.button_pressed = false
	var anim_frames: Array[Image] = []
	for i in 3:
		var af := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		af.set_pixel(3, 3, Color8(200 - i * 40, 60, 60 + i * 50))
		anim_frames.append(af)
	tab.set_frames(anim_frames)
	if tab.sprite_player.frame_count() != 3: return "the player should receive the 3 rendered frames"
	if tab.sheet.get_region(Rect2i(0, 0, 8, 8)).get_data() != tab.sprite_player.current_frame().get_data(): return "the player shows the same pixels as the sheet cell"
	_set_outline(tab, true)
	tab.set_frames(anim_frames)
	if tab.sprite_player.current_frame().get_pixel(3, 4) != Color.BLACK: return "the player shows the outline ring when Outline is on"
	var fps: float = tab.sprite_player._base_fps
	tab.sprite_player.step(2.2 / fps)
	if tab.sprite_player.current_index != 2: return "test setup: expected frame 2"
	tab.grid_check.button_pressed = true
	if tab.sprite_player.current_index != 2: return "toggling the grid must not restart the animation"
	if tab.sprite_player.current_frame().get_pixel(7, 0).a != 0.0: return "the player never shows the grid lines"
	tab.grid_check.button_pressed = false
	_set_outline(tab, false)
	tab.palette_spin.value = 2
	tab.palette_check.button_pressed = true
	tab.set_frames(anim_frames)
	await tab.wait_palette()
	var allowed_colors := {}
	for c in tab.palette: allowed_colors[c.to_rgba32()] = true
	var shown: Image = tab.sprite_player.current_frame()
	for y in 8:
		for x in 8:
			var px: Color = shown.get_pixel(x, y)
			if px.a != 0.0 and not allowed_colors.has(px.to_rgba32()): return "the player must show palette colors only"
	tab.palette_check.button_pressed = false
	main.open_file("res://samples/static.glb")
	if tab.sprite_player.frame_count() != 0: return "loading a new model should clear the player"
	main.open_file("res://samples/rig.glb")
	# Memory: no new copies of the frames on every rebuild (grid toggles), no copies without outline.
	_set_outline(tab, true)
	tab.set_frames(anim_frames)
	var shown_before: Image = tab.sprite_player.current_frame()
	tab.grid_check.button_pressed = true
	if tab.sprite_player.current_frame() != shown_before: return "a grid toggle must not rebuild the outlined frames"
	tab.grid_check.button_pressed = false
	_set_outline(tab, false)
	tab.set_frames(anim_frames)
	if tab.sprite_player.current_frame() != anim_frames[0]: return "without outline or palette the player should use the rendered images as they are"
	# The animated preview can be resized horizontally: a draggable divider between the two previews.
	if not tab.preview_split is HSplitContainer: return "the previews should sit in an HSplitContainer"
	if tab.preview_split.dragger_visibility != SplitContainer.DRAGGER_VISIBLE or tab.preview_split.collapsed: return "the divider must be visible and not collapsed"
	if tab.sprite_player.get_parent() != tab.preview_split or tab.sprite_player.custom_minimum_size.x < 200.0: return "the player needs a minimum width inside the split"
	if tab.sprite_player.get_index() != 1: return "the player should be the right side of the split"
	var artist_error := await _check_artist(main, tab)
	if artist_error != "": return artist_error
	# Default framing must fit the model inside the exported square even in a narrow pane.
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2(200, 400)), 3.0): return "narrow pane should enlarge the framed radius"
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2(800, 400)), 1.5): return "wide pane should keep the radius"
	if not is_equal_approx(ExportTab.fit_radius(1.5, Vector2.ZERO), 1.5): return "zero-size pane should keep the radius"
	return ""


func _init() -> void:
	var err: String = await _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_export_tab OK")
	quit(0)
