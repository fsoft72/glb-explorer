class_name ExportTab
extends HSplitContainer
## "2D Export" tab: left = 3D camera view + animation dropdown, right = live
## spritesheet preview and Export PNG button.

const STATIC_POSE_LABEL := "(static pose)"
const DEBOUNCE_SECONDS := 0.35
const PALETTE_CHUNK_PIXELS := 250000 ## Pixels processed per process frame while computing the palette.
const LEFT_MIN_WIDTH := 380.0
const PANE_PADDING := 10 ## Margin around the left and right panes, in pixels.
const PLAYER_MIN_WIDTH := 200.0
const PREVIEW_MIN_WIDTH := 200.0
const PLAYER_STRETCH_RATIO := 0.4 ## Initial share of the player next to the sheet preview (1.0).
const OPTIONS_MIN_HEIGHT := 220.0
const REDRAW_SECONDS := 0.08 ## Wait for a slider to settle before drawing again.
const DRAW_CHUNK_PIXELS := 65536 ## Pixels drawn by the artist per process frame.
const DRAW_ARTIST := 0
const DRAW_DIRECT := 1
const WHITE_EYE_FROM_COLORS := 8
const FACE_NOT_FOUND := "not found"
const FACE_FOUND := "found"
const FACE_BY_HAND := "set by hand"
const FACE_NONE := "none"
const FACE_UNUSABLE := "points are not on the model"
const HINT_NO_MODEL := "Open a GLB in the 3D Viewer tab"

var camera := OrbitCamera.new()
var anim_select := OptionButton.new()
var export_button := Button.new()
var fit_button := Button.new()
var status_label := Label.new()
var frames_spin := SpinBox.new()
var size_spin := SpinBox.new()
var settings := ArtistSettings.new()
var drawing_select := OptionButton.new()
var detail_slider := HSlider.new()
var precision_slider := HSlider.new()
var reset_button := Button.new()
var exaggerate_check := CheckBox.new()
var face_button := Button.new()
var face_label := Label.new() ## Where the face points come from.
var outline_options := OutlineOptions.new(settings)
var grid_check := CheckBox.new()
var palette_check := CheckBox.new()
var palette_spin := SpinBox.new()
var palette := PackedColorArray() ## Current output palette (empty when off or not computed yet).
var sprite_player := SpritePlayer.new()
var preview_split := HSplitContainer.new() ## Draggable divider: sheet preview | animated preview.
var sheet: Image = null

var _viewer: Viewer
var _view_container := SubViewportContainer.new()
var _sub := SubViewport.new()
var _preview := ZoomView.new()
var _renderer := FrameRenderer.new()
var _buffers := ArtistBuffers.new()
var _analysis: ModelAnalysis = null ## Made when the artist first needs it, kept until the next model.
var _model: Dictionary = {} ## Result of the loader for the model shown.
var _points: FacePoints = null
var _look: FaceLook = null ## Colors of the face; null = no face is drawn.
var _face_choice := 0 ## Incremented when the user decides about the face: a running search is dropped.
var _last_pivot := Transform3D() ## Rotation of the model at the last check.
var _face_ready := false ## The face of this model has been looked up.
var _model_hash := ""
var _face_dialog := FacePointsDialog.new()
var _eye_colors := PackedColorArray() ## Kept by the color reducer.
var _data: Array[ArtistFrame] = [] ## Artist data of the current render; redraws start from here.
var _draw_generation := 0
var _draw_busy := false
var _reduce_pending := false ## The next redraw must first reduce the kept buffers again.
var _redraw_timer := Timer.new()
var _used := Rect2i() ## Box of the figure over all frames of the last artist render.
var _fitted_view := Transform3D() ## Camera after the last finished fit.
var _debounce := Timer.new()
var _dialog := FileDialog.new()
var generation := 0 ## Incremented whenever a render starts or is invalidated.
var _stale := true
var _palette_strip := PaletteStrip.new()
var _outlined_cache: Array[Image] = [] ## CPU-outlined copy of _frames, built once per set of frames.
var _palette_frames: Array[Image] = [] ## Outlined frames mapped to the palette (valid while the palette is on).
var _palette_generation := 0
var _palette_builder: PaletteBuilder = null ## Histogram over _palette_source; reused when only the color count changes.
var _palette_source: Array[Image] = [] ## Hard-alpha, outlined frames the histogram was built from.
var _palette_busy := false
var _fit_requested := false ## A fit measures the next rendered frames and nudges the camera.
var _fit_passes := 0
var _fit_clipped_streak := 0
var _frames: Array[Image] = [] ## Rendered frames (inner outline lines included; outer ring and grid are added in compose).
var _has_model := false
var _last_signature: Array = []
var _pending_radius := -1.0 ## Radius waiting to be framed once the pane has a real size.


func _init() -> void:
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = LEFT_MIN_WIDTH
	_view_container.stretch = true
	_view_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	camera.current = true
	_sub.add_child(camera)
	_view_container.add_child(_sub)
	_view_container.add_child(FrameGuide.new())
	left.add_child(_view_container)
	anim_select.item_selected.connect(func(_i: int):
		_reset_frame_count()
		request_fit())
	left.add_child(anim_select)
	fit_button.text = "Fit to animation"
	fit_button.pressed.connect(request_fit)
	left.add_child(fit_button)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = OPTIONS_MIN_HEIGHT
	var options := VBoxContainer.new()
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(options)
	left.add_child(scroll)
	OptionRows.add_spin(options, "Frames", frames_spin, 1, SpritesheetBuilder.MAX_FRAMES, 24)
	OptionRows.add_spin(options, "Frame size (px)", size_spin, FrameRenderer.MIN_FRAME_SIZE, FrameRenderer.MAX_FRAME_SIZE, FrameRenderer.FRAME_SIZE)
	frames_spin.value_changed.connect(func(_v: float): _invalidate())
	size_spin.value_changed.connect(func(v: float):
		outline_options.show_for(int(v), _is_direct())
		_fit_again_or_invalidate())
	_add_drawing_options(options)
	OptionRows.add_spin(options, "Palette colors", palette_spin, PaletteBuilder.MIN_COLORS + 1, PaletteBuilder.MAX_COLORS, 16)
	palette_spin.value_changed.connect(func(_v: float): if palette_check.button_pressed: _apply_palette())
	palette_check.text = "Limit palette (hard alpha)"
	palette_check.toggled.connect(_on_palette_toggled)
	options.add_child(palette_check)
	grid_check.text = "Grid lines"
	grid_check.toggled.connect(func(_on: bool): _rebuild_sheet())
	options.add_child(grid_check)
	add_child(_padded(left))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.custom_minimum_size.x = PREVIEW_MIN_WIDTH
	preview_split.add_child(_preview)
	sprite_player.custom_minimum_size.x = PLAYER_MIN_WIDTH
	sprite_player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sprite_player.size_flags_stretch_ratio = PLAYER_STRETCH_RATIO
	preview_split.add_child(sprite_player)
	right.add_child(preview_split)
	right.add_child(_palette_strip)
	status_label.text = HINT_NO_MODEL
	right.add_child(status_label)
	export_button.text = "Export PNG"
	export_button.disabled = true
	export_button.pressed.connect(func(): _dialog.popup_centered_ratio(0.6))
	right.add_child(export_button)
	add_child(_padded(right))
	_debounce.one_shot = true
	_debounce.wait_time = DEBOUNCE_SECONDS
	_debounce.timeout.connect(func(): render_now())
	add_child(_debounce)
	_redraw_timer.one_shot = true
	_redraw_timer.wait_time = REDRAW_SECONDS
	_redraw_timer.timeout.connect(_redraw)
	add_child(_redraw_timer)
	_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray(["*.png ; PNG image"])
	_dialog.current_file = "spritesheet.png"
	_dialog.file_selected.connect(_on_export_path_selected)
	add_child(_dialog)
	_face_dialog.points_chosen.connect(_on_points_chosen)
	_face_dialog.face_removed.connect(remove_face)
	_face_dialog.automatic_requested.connect(find_face_again)
	_face_dialog.view_requested.connect(_show_face_view)
	add_child(_face_dialog)


## Wrap a pane in a MarginContainer so it does not touch the tab borders.
func _padded(pane: Control) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = pane.size_flags_horizontal
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PANE_PADDING)
	margin.add_child(pane)
	return margin


## Drawing mode, detail, precision and the outline section.
func _add_drawing_options(parent: Container) -> void:
	drawing_select.add_item("Pixel artist")
	drawing_select.add_item("Direct render")
	drawing_select.item_selected.connect(_on_drawing_selected)
	OptionRows.add(parent, "Drawing", drawing_select)
	OptionRows.add_slider(parent, "Detail", detail_slider, settings.detail * 100.0)
	detail_slider.value_changed.connect(func(v: float):
		settings.detail = v / 100.0
		_request_redraw())
	OptionRows.add_slider(parent, "Precision", precision_slider, settings.precision * 100.0)
	precision_slider.value_changed.connect(_on_precision_changed)
	reset_button.text = "Reset detail and precision"
	reset_button.pressed.connect(func():
		detail_slider.value = ArtistSettings.DEFAULT_SLIDER * 100.0
		precision_slider.value = ArtistSettings.DEFAULT_SLIDER * 100.0)
	parent.add_child(reset_button)
	exaggerate_check.text = "Exaggerate proportions"
	exaggerate_check.button_pressed = settings.exaggerate
	exaggerate_check.disabled = true
	exaggerate_check.toggled.connect(func(on: bool):
		settings.exaggerate = on
		_fit_again_or_invalidate())
	parent.add_child(exaggerate_check)
	face_button.text = "Face points..."
	face_button.disabled = true
	face_button.pressed.connect(_open_face_dialog)
	OptionRows.add(parent, "Face", face_label).add_child(face_button)
	outline_options.changed.connect(_on_outline_changed)
	outline_options.show_for(int(size_spin.value), false)
	parent.add_child(outline_options)


## Switch between the pixel artist and the plain render.
func _on_drawing_selected(_index: int) -> void:
	var is_direct := _is_direct()
	detail_slider.editable = not is_direct
	precision_slider.editable = not is_direct
	reset_button.disabled = is_direct
	outline_options.show_for(int(size_spin.value), is_direct)
	_refresh_person_options()
	_invalidate()


## Proportions can only be changed on a person, face points on any model, both for the artist only.
func _refresh_person_options() -> void:
	face_button.disabled = _is_direct() or _model.is_empty()
	var skeletons: Array = _model.get("skeletons", [])
	exaggerate_check.disabled = _is_direct() or not skeletons.any(ModelAnalysis.is_humanoid)


## The artist's figure changes its extent with the frame size and the proportions: fit again
## unless the user has moved the camera since the last fit.
func _fit_again_or_invalidate() -> void:
	if not _is_direct() and camera.transform == _fitted_view: request_fit()
	else: _invalidate()


## Precision changes zones and smoothing: reduce the kept buffers again, or render without them.
func _on_precision_changed(value: float) -> void:
	settings.precision = value / 100.0
	if _buffers.has_kept_buffers() and not _stale: _request_redraw(true)
	else: _invalidate()


## Outline settings: the artist only draws again, the plain render has its inner lines baked in.
func _on_outline_changed() -> void:
	if _is_direct():
		_renderer.set_outline(_has_direct_inner())
		_invalidate()
		return
	var is_fitted := camera.transform == _fitted_view
	if is_fitted and not _stale and not FrameFit.has_margin(_used, int(size_spin.value), _line_room()):
		request_fit() # the thicker line would be cut by the frame
		return
	_request_redraw()


## Connect to the viewer (must already be inside the scene tree).
func setup(viewer: Viewer) -> void:
	_viewer = viewer
	_sub.world_3d = viewer.get_world_3d()
	add_child(_renderer)
	add_child(_buffers)
	_renderer.setup(viewer.get_world_3d())
	viewer.model_shown.connect(_on_model_shown)


## Restart the debounce timer when the camera or the left pane changed.
func _process(_delta: float) -> void:
	if _pending_radius > 0.0 and _view_container.size.x > 0.0 and _view_container.size.y > 0.0:
		camera.frame(Vector3.ZERO, fit_radius(_pending_radius, _view_container.size))
		_pending_radius = -1.0
	var pivot := _viewer.pivot.transform if _viewer != null else Transform3D()
	if pivot != _last_pivot and _look == null: _face_ready = false # a model stood upright may show its face now
	_last_pivot = pivot
	var signature := [camera.transform, camera.fov, _view_container.size, pivot]
	if signature == _last_signature: return
	_last_signature = signature
	if _has_model: _invalidate()


## Radius to frame so a model of `radius` fits the exported square (side = min(w, h)) of a pane.
static func fit_radius(radius: float, view_size: Vector2) -> float:
	if view_size.x <= 0.0 or view_size.y <= 0.0: return radius
	return radius / minf(1.0, view_size.x / view_size.y)


## Names listed in the animation dropdown.
func get_animation_names() -> Array:
	var out: Array = []
	for i in anim_select.item_count: out.append(StringName(anim_select.get_item_text(i)))
	return out


## Selected animation, or an empty name for the static pose.
func selected_animation() -> StringName:
	if anim_select.selected < 0: return &""
	var text := anim_select.get_item_text(anim_select.selected)
	return &"" if text == STATIC_POSE_LABEL else StringName(text)


## Length (seconds) of the selected animation, 0 for a static pose.
func _animation_length() -> float:
	var anim := selected_animation()
	var player := _viewer.anim_player if _viewer != null else null
	if anim == &"" or player == null or not player.has_animation(anim): return 0.0
	return player.get_animation(anim).length


## Set the frame count to the automatic value of the selected animation (locked for a static pose).
func _reset_frame_count() -> void:
	var length := _animation_length()
	frames_spin.set_value_no_signal(SpritesheetBuilder.auto_count(length))
	frames_spin.editable = length > 0.0


## Sample times for the current animation and frame count option.
func current_times() -> PackedFloat32Array:
	return SpritesheetBuilder.times_for_count(_animation_length(), int(frames_spin.value))


## Render all frames now and refresh the preview. A newer call cancels an older one.
func render_now() -> void:
	if not _has_model:
		status_label.text = HINT_NO_MODEL
		return
	if not is_visible_in_tree() or _pending_radius > 0.0: return # hidden or not framed yet: retried on show
	generation += 1
	var gen := generation
	var anim := selected_animation()
	var player := _viewer.anim_player
	var use_anim := anim != &"" and player != null and player.has_animation(anim)
	var times := current_times()
	status_label.text = "Rendering %d frames..." % times.size()
	var is_cancelled := func(): return gen != generation
	if not _is_direct():
		_prepare_artist()
		await _prepare_face()
		if gen != generation: return
		var data := await _buffers.render(camera, _view_container.size, player if use_anim else null, anim, times, int(size_spin.value), settings, is_cancelled)
		if gen != generation: return
		if data.is_empty():
			_show_failure(_buffers.last_error)
			return
		var boxes: Array[Rect2i] = []
		for frame in data: boxes.append(frame.used_rect())
		_used = FrameFit.merge_boxes(boxes)
		if _fit_to(_used, _line_room()): return
		set_artist_frames(data)
		return
	_renderer.set_frame_size(int(size_spin.value))
	_renderer.set_outline(_has_direct_inner())
	var frames := await _renderer.render_frames(camera, _view_container.size, player if use_anim else null, anim, times, is_cancelled)
	if gen != generation: return
	if frames.is_empty():
		_show_failure("Rendering is not available on this display")
		return
	if fit_step(frames): return # the camera moved: the next render follows, no intermediate sheet
	set_frames(frames)


## Drop the sheet and say why there is none.
func _show_failure(reason: String) -> void:
	_fit_requested = false
	sheet = null
	_preview.set_texture(null)
	export_button.disabled = true
	status_label.text = reason


## Use the artist data of a render and draw it.
func set_artist_frames(data: Array[ArtistFrame]) -> void:
	_data = data
	_stale = false
	_reduce_pending = false
	_redraw()


## Wait until no drawing is running or waiting.
func wait_drawing() -> void:
	while _draw_busy: await get_tree().process_frame


## Analyse the model and give it to the buffers, once per model.
func _prepare_artist() -> void:
	if _analysis != null or _model.is_empty(): return
	_analysis = ModelAnalysis.analyse(_model.root, _model.skeletons)
	_buffers.bind_model(_model.root, _model.skeletons, _analysis)


## Look up the face of the model, once per model.
func _prepare_face() -> void:
	if _face_ready or _model.is_empty(): return
	_face_ready = true
	var saved := FacePoints.load_for(get_model_hash())
	if FacePoints.is_refused(get_model_hash()): face_label.text = FACE_NONE
	if saved != null: await _take_points(saved, FACE_BY_HAND)
	if saved != null or FacePoints.is_refused(get_model_hash()): return
	var analysis := _analysis
	var choice := _face_choice
	status_label.text = "Looking for a face..."
	var found := await _buffers.find_face()
	if analysis != _analysis or choice != _face_choice or found.points == null or found.confidence < FaceFinder.ENOUGH: return
	await _take_points(found.points, FACE_FOUND)


## Read the colors of a face and use it. Says so when the points do not lie on the model.
func _take_points(points: FacePoints, state: String) -> void:
	var analysis := _analysis
	var choice := _face_choice
	var view := await _buffers.render_points(points)
	if analysis != _analysis or choice != _face_choice: return # another model, or the user decided meanwhile
	var look := FaceLook.from_view(view, points) if view != null else null
	if look == null:
		face_label.text = FACE_UNUSABLE
		return
	_points = points
	_look = look
	_face_ready = true
	face_label.text = state


## Content hash of the model file, the key of the saved face points. Empty without a file.
func get_model_hash() -> String:
	if _model_hash == "" and not _model.is_empty(): _model_hash = FileAccess.get_sha256(_model.path)
	return _model_hash


## Use a face and, when it was chosen by hand, remember it for this model file.
func use_face(points: FacePoints, look: FaceLook, by_hand: bool) -> void:
	_face_choice += 1
	_points = points
	_look = look
	_face_ready = true
	face_label.text = FACE_BY_HAND if by_hand else FACE_FOUND
	if by_hand and points.save_for(get_model_hash()) != OK: push_warning("The face points could not be saved")
	_request_redraw()


## Draw no face on this model, and remember it.
func remove_face() -> void:
	_face_choice += 1
	_points = null
	_look = null
	_face_ready = true
	face_label.text = FACE_NONE
	if FacePoints.refuse(get_model_hash()) != OK: push_warning("The choice of no face could not be saved")
	_request_redraw()


## Forget what the user chose about the face and look for it again.
func find_face_again() -> void:
	_face_choice += 1
	_points = null
	_look = null
	_face_ready = false
	face_label.text = FACE_NOT_FOUND
	FacePoints.forget(get_model_hash())
	_invalidate()


## Let the user click the face on a front view.
func _open_face_dialog() -> void:
	_prepare_artist()
	_face_dialog.restart()
	_face_dialog.popup_centered()
	await _show_face_view(0.0, Rect2(0, 0, 1, 1))


## Draw the view asked for by the dialog.
func _show_face_view(turn: float, zoom: Rect2) -> void:
	var analysis := _analysis
	var view := await _buffers.render_face(turn, zoom)
	if analysis != _analysis: return
	if view == null: _face_dialog.show_error("The front view could not be drawn on this display")
	else: _face_dialog.show_view(view)


## Points confirmed in the dialog.
func _on_points_chosen(points: FacePoints) -> void:
	if points == null: return
	await _take_points(points, FACE_BY_HAND)
	if _points == points: use_face(points, _look, true)


## Draw again soon from the kept data. `reduce` = the precision changed.
func _request_redraw(reduce: bool = false) -> void:
	if _stale or _data.is_empty(): return
	_reduce_pending = _reduce_pending or reduce
	_draw_generation += 1 # a running drawing is already out of date
	_draw_busy = true
	export_button.disabled = true
	_redraw_timer.start()


## Stop a running or waiting drawing.
func _cancel_drawing() -> void:
	_draw_generation += 1
	_draw_busy = false
	_reduce_pending = false
	_redraw_timer.stop()


## Draw every frame with the current settings, a few per process frame. A newer request cancels it.
func _redraw() -> void:
	_draw_generation += 1
	var gen := _draw_generation
	_draw_busy = true
	export_button.disabled = true
	_prepare_artist()
	if _reduce_pending:
		var data := await _buffers.reduce_again(settings, func(): return gen != _draw_generation)
		if gen != _draw_generation: return
		if data.is_empty():
			_cancel_drawing()
			_show_failure(_buffers.last_error)
			return
		_data = data
		_reduce_pending = false
	var faces: Array[Dictionary] = []
	if _look != null: faces = _points.with_eyes(_look.eye_scale).faces_for(_data)
	var artist := PixelArtist.new(_analysis.zones_for(settings.precision), settings, _data[0].size, _look)
	artist.humanoid = _analysis.humanoid
	var drawn: Array[Image] = []
	var budget := 0
	for frame in _data:
		drawn.append(artist.draw(frame, {} if faces.is_empty() else faces[drawn.size()]))
		frame.release()
		budget += frame.size * frame.size
		if budget < DRAW_CHUNK_PIXELS: continue
		budget = 0
		status_label.text = "Drawing %d of %d..." % [drawn.size(), _data.size()]
		await get_tree().process_frame
		if gen != _draw_generation: return
	_draw_busy = false
	_eye_colors = artist.eye_colors
	set_frames(drawn)


## Pixels to keep free around the figure for the artist's outer line.
func _line_room() -> int:
	return settings.thickness if settings.outer else 0


## True when the plain render is shown instead of the pixel artist.
func _is_direct() -> bool:
	return drawing_select.selected == DRAW_DIRECT


## True when the plain render draws its depth lines.
func _has_direct_inner() -> bool:
	return settings.inner_for(int(size_spin.value)) != ArtistSettings.Inner.NONE


## Use rendered frames: keep them and build the sheet (with the outline and grid options).
func set_frames(frames: Array[Image]) -> void:
	_frames = frames
	_outlined_cache = []
	_stale = false
	_clear_palette()
	_rebuild_sheet()
	if palette_check.button_pressed: _apply_palette()


## Frames as exported (without grid). The plain render gets its black ring here; the artist already
## drew its own line.
func _outlined_frames() -> Array[Image]:
	if not _has_ring(): return _frames
	if _outlined_cache.size() != _frames.size():
		_outlined_cache = []
		for frame in _frames: _outlined_cache.append(SpritesheetBuilder.outline(frame))
	return _outlined_cache


## True when a black ring must be added around the frames.
func _has_ring() -> bool:
	return _is_direct() and settings.outer


## fps at which `count` frames play at the real speed of the selected animation (12 for a static pose).
func _base_fps(count: int) -> float:
	var length := _animation_length()
	return count / length if length > 0.0 else SpritesheetBuilder.FPS


## Rebuild the sheet from the kept frames (no re-render). Ignored while the preview is stale.
func _rebuild_sheet() -> void:
	if _stale or _frames.is_empty(): return
	var use_palette := palette_check.button_pressed and not _palette_frames.is_empty()
	var shown: Array[Image] = _palette_frames if use_palette else _outlined_frames()
	sheet = SpritesheetBuilder.compose(shown, false, grid_check.button_pressed)
	sprite_player.set_frames(shown, _base_fps(shown.size()))
	_preview.set_texture(ImageTexture.create_from_image(sheet))
	export_button.disabled = _palette_busy or _draw_busy
	status_label.text = "%d frames, sheet %dx%d px" % [_frames.size(), sheet.get_width(), sheet.get_height()]


## True when the preview no longer matches the camera, animation or model.
func is_stale() -> bool:
	return _stale


## Render only when the preview is out of date (used when the tab is opened).
func refresh_if_stale() -> void:
	if _stale: render_now()


## Fit the camera to the animated figure: measure the next rendered frames and adjust, repeatedly.
func request_fit() -> void:
	_fit_requested = true
	_fit_passes = 0
	_fit_clipped_streak = 0
	_invalidate()


## One fit pass on rendered frames: center the visible figure and scale the distance so it fills
## the frame. Returns true when the camera was adjusted (the camera change triggers the next
## render), false when finished, when no fit is pending or when nothing is visible.
func fit_step(frames: Array[Image]) -> bool:
	return _fit_requested and _fit_to(FrameFit.union_rect(frames), 0)


## Same, for a figure that fills the box `used` and needs `margin` free pixels on every side.
func _fit_to(used: Rect2i, margin: int) -> bool:
	if not _fit_requested: return false
	var frame_px := int(size_spin.value)
	var adjustment := FrameFit.adjustment(used, frame_px, _fit_clipped_streak, margin)
	if adjustment.done or _fit_passes >= FrameFit.PASS_LIMIT:
		_fit_requested = false
		_fitted_view = camera.transform
		return false
	_fit_passes += 1
	_fit_clipped_streak = _fit_clipped_streak + 1 if FrameFit.touches_border(used, frame_px) else 0
	var fov := FrameRenderer.square_fov(camera.fov, _view_container.size)
	var px_world := 2.0 * camera.distance * tan(deg_to_rad(fov) * 0.5) / frame_px
	var shift: Vector2 = adjustment.shift
	var old_target := camera.target
	var old_distance := camera.distance
	var new_target := old_target + (camera.basis.x * shift.x - camera.basis.y * shift.y) * px_world
	camera.refocus(new_target, old_distance * adjustment.scale)
	if camera.target.is_equal_approx(old_target) and is_equal_approx(camera.distance, old_distance):
		_fit_requested = false # nothing changed (zoom limit): no new render would follow
		return false
	return true


## Wait until no palette computation is running.
func wait_palette() -> void:
	while _palette_busy: await get_tree().process_frame


## Cancel a running palette computation and forget the palette.
func _clear_palette() -> void:
	_palette_generation += 1
	_palette_busy = false
	_palette_frames = []
	_palette_builder = null
	_palette_source = []
	palette = PackedColorArray()
	_palette_strip.set_palette(palette)


## Palette checkbox: compute the palette, or go back to the full-color sheet.
func _on_palette_toggled(on: bool) -> void:
	_clear_palette()
	if on: _apply_palette()
	else: _rebuild_sheet()


## Build one palette over all frames and map every frame to it, a few frames per process
## frame so the UI stays responsive. A newer request (or a new render) cancels this one.
func _apply_palette() -> void:
	if _frames.is_empty() or _stale: return
	_palette_generation += 1
	var gen := _palette_generation
	_palette_busy = true
	export_button.disabled = true
	status_label.text = "Palette: %d colors..." % int(palette_spin.value)
	var builder := _palette_builder
	var source := _palette_source
	var budget := 0
	if builder == null: # first pass: hard alpha, outline, histogram (skipped when only the count changed)
		builder = PaletteBuilder.new()
		source = []
		for frame in _frames:
			var hard := PaletteBuilder.harden_alpha(frame)
			var prepared := SpritesheetBuilder.outline(hard) if _has_ring() else hard
			source.append(prepared)
			builder.add_frame(prepared)
			budget += frame.get_width() * frame.get_height()
			if budget >= PALETTE_CHUNK_PIXELS:
				budget = 0
				await get_tree().process_frame
				if gen != _palette_generation: return
		_palette_builder = builder
		_palette_source = source
	var colors := builder.build(int(palette_spin.value), _reserved_colors())
	var mapped: Array[Image] = []
	for frame in source:
		mapped.append(builder.apply(frame))
		budget += frame.get_width() * frame.get_height()
		if budget >= PALETTE_CHUNK_PIXELS:
			budget = 0
			await get_tree().process_frame
			if gen != _palette_generation: return
	_palette_frames = mapped
	palette = colors
	_palette_strip.set_palette(colors)
	_palette_busy = false
	_rebuild_sheet()


## Eye colors that must stay in a small palette. With very few colors only the dark one is kept,
## the other slots are needed for the body.
func _reserved_colors() -> PackedColorArray:
	if _is_direct(): return PackedColorArray()
	return _eye_colors.slice(0, 1 if int(palette_spin.value) < WHITE_EYE_FROM_COLORS else 2)


## Cancel any running render, drop the sheet from export and schedule a new render.
func _invalidate() -> void:
	_clear_palette()
	_cancel_drawing()
	generation += 1
	_stale = true
	_data = [] # a new render follows: do not keep two in memory
	export_button.disabled = true
	status_label.text = "Updating preview..."
	_debounce.start()


## Save the current sheet as PNG. Returns ERR_UNCONFIGURED when nothing was rendered.
func save_png(path: String) -> Error:
	if sheet == null: return ERR_UNCONFIGURED
	return sheet.save_png(path)


## Frame the camera on the new model, refill the dropdown, schedule a render.
func _on_model_shown(result: Dictionary) -> void:
	var bounds: AABB = result.bounds
	_pending_radius = bounds.size.length() * 0.5
	camera.frame(Vector3.ZERO, _pending_radius)
	anim_select.clear()
	var player: AnimationPlayer = result.anim_player
	if player != null:
		for n in player.get_animation_list():
			if n != &"RESET": anim_select.add_item(String(n))
	if anim_select.item_count == 0: anim_select.add_item(STATIC_POSE_LABEL)
	_has_model = true
	_model = result
	_analysis = null
	_data = []
	_points = null
	_look = null
	_face_ready = false
	_model_hash = ""
	face_label.text = FACE_NOT_FOUND
	_face_dialog.hide()
	_refresh_person_options()
	_frames = []
	_outlined_cache = []
	sprite_player.clear()
	_reset_frame_count()
	sheet = null
	_preview.set_texture(null)
	request_fit()


## Write the sheet to the chosen path and report the result.
func _on_export_path_selected(path: String) -> void:
	var err := save_png(path)
	status_label.text = "Saved " + path.get_file() if err == OK else "Cannot save PNG: " + error_string(err)
