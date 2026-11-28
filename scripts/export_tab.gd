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
const HINT_NO_MODEL := "Open a GLB in the 3D Viewer tab"

var camera := OrbitCamera.new()
var anim_select := OptionButton.new()
var export_button := Button.new()
var fit_button := Button.new()
var status_label := Label.new()
var frames_spin := SpinBox.new()
var size_spin := SpinBox.new()
var outline_check := CheckBox.new()
var grid_check := CheckBox.new()
var palette_check := CheckBox.new()
var palette_spin := SpinBox.new()
var style_select := OptionButton.new() ## Pixel art style preset (see PixelStyles); None = no style.
var dither_slider := HSlider.new() ## Dither strength 0..1 (used by styles that dither).
var palette := PackedColorArray() ## Current output palette (empty when off or not computed yet).
var sprite_player := SpritePlayer.new()
var preview_split := HSplitContainer.new() ## Draggable divider: sheet preview | animated preview.
var sheet: Image = null

var _viewer: Viewer
var _view_container := SubViewportContainer.new()
var _sub := SubViewport.new()
var _preview := ZoomView.new()
var _renderer := FrameRenderer.new()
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
var _styles: Array[Dictionary] = PixelStyles.all()
var _palette_before_style := false ## Palette checkbox state to restore when the style goes back to None.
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
	_add_option_row(left, "Frames", frames_spin, 1, SpritesheetBuilder.MAX_FRAMES, 24)
	_add_option_row(left, "Frame size (px)", size_spin, FrameRenderer.MIN_FRAME_SIZE, FrameRenderer.MAX_FRAME_SIZE, FrameRenderer.FRAME_SIZE)
	frames_spin.value_changed.connect(func(_v: float): _invalidate())
	size_spin.value_changed.connect(func(_v: float): _invalidate())
	outline_check.text = "Outline"
	outline_check.toggled.connect(func(on: bool):
		_renderer.set_outline(on) # the depth lines are part of the render
		_invalidate())
	left.add_child(outline_check)
	_add_option_row(left, "Palette colors", palette_spin, PaletteBuilder.MIN_COLORS + 1, PaletteBuilder.MAX_COLORS, 16)
	palette_spin.value_changed.connect(func(_v: float): if palette_check.button_pressed: _apply_palette())
	palette_check.text = "Limit palette (hard alpha)"
	palette_check.toggled.connect(_on_palette_toggled)
	left.add_child(palette_check)
	for style in _styles: style_select.add_item(style.name)
	style_select.item_selected.connect(_on_style_selected)
	var style_row := HBoxContainer.new()
	var style_label := Label.new()
	style_label.text = "Style"
	style_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_row.add_child(style_label)
	style_row.add_child(style_select)
	left.add_child(style_row)
	var dither_row := HBoxContainer.new()
	var dither_label := Label.new()
	dither_label.text = "Dither strength"
	dither_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dither_row.add_child(dither_label)
	dither_slider.min_value = 0.0
	dither_slider.max_value = 1.0
	dither_slider.step = 0.05
	dither_slider.custom_minimum_size.x = 120.0
	dither_slider.editable = false
	dither_slider.value_changed.connect(func(_v: float): if _current_style().dither > 0: _apply_palette())
	dither_row.add_child(dither_slider)
	left.add_child(dither_row)
	grid_check.text = "Grid lines"
	grid_check.toggled.connect(func(_on: bool): _rebuild_sheet())
	left.add_child(grid_check)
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
	_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray(["*.png ; PNG image"])
	_dialog.current_file = "spritesheet.png"
	_dialog.file_selected.connect(_on_export_path_selected)
	add_child(_dialog)


## Wrap a pane in a MarginContainer so it does not touch the tab borders.
func _padded(pane: Control) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = pane.size_flags_horizontal
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PANE_PADDING)
	margin.add_child(pane)
	return margin


## Add a labeled SpinBox row to a container.
func _add_option_row(parent: Container, label_text: String, spin: SpinBox, min_value: int, max_value: int, value: int) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = 1
	spin.rounded = true
	spin.value = value
	row.add_child(spin)
	parent.add_child(row)


## Connect to the viewer (must already be inside the scene tree).
func setup(viewer: Viewer) -> void:
	_viewer = viewer
	_sub.world_3d = viewer.get_world_3d()
	add_child(_renderer)
	_renderer.setup(viewer.get_world_3d())
	viewer.model_shown.connect(_on_model_shown)


## Restart the debounce timer when the camera or the left pane changed.
func _process(_delta: float) -> void:
	if _pending_radius > 0.0 and _view_container.size.x > 0.0 and _view_container.size.y > 0.0:
		camera.frame(Vector3.ZERO, fit_radius(_pending_radius, _view_container.size))
		_pending_radius = -1.0
	var signature := [camera.transform, camera.fov, _view_container.size]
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
	_renderer.set_frame_size(int(size_spin.value))
	_renderer.set_outline(outline_check.button_pressed)
	status_label.text = "Rendering %d frames..." % times.size()
	var frames := await _renderer.render_frames(camera, _view_container.size, player if use_anim else null, anim, times, func(): return gen != generation)
	if gen != generation: return
	if frames.is_empty():
		_fit_requested = false
		sheet = null
		_preview.set_texture(null)
		export_button.disabled = true
		status_label.text = "Rendering is not available on this display"
		return
	if fit_step(frames): return # the camera moved: the next render follows, no intermediate sheet
	set_frames(frames)


## Use rendered frames: keep them and build the sheet (with the outline and grid options).
func set_frames(frames: Array[Image]) -> void:
	_frames = frames
	_outlined_cache = []
	_stale = false
	_clear_palette()
	_rebuild_sheet()
	if palette_check.button_pressed: _apply_palette()


## Frames as exported (without grid): with the CPU outline ring when Outline is on.
func _outlined_frames() -> Array[Image]:
	if not outline_check.button_pressed: return _frames
	if _outlined_cache.size() != _frames.size():
		_outlined_cache = []
		for frame in _frames: _outlined_cache.append(SpritesheetBuilder.outline(frame))
	return _outlined_cache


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
	export_button.disabled = _palette_busy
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
	if not _fit_requested: return false
	var frame_px := int(size_spin.value)
	var used := FrameFit.union_rect(frames)
	var adjustment := FrameFit.adjustment(used, frame_px, _fit_clipped_streak)
	if adjustment.done or _fit_passes >= FrameFit.PASS_LIMIT:
		_fit_requested = false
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


## The selected style preset.
func _current_style() -> Dictionary:
	return _styles[style_select.selected]


## Style dropdown: a style forces the palette on (fixed colors, or an adaptive count preset);
## None gives the palette controls back with their previous state.
func _on_style_selected(index: int) -> void:
	var style := _styles[index]
	var was_none := not palette_check.disabled
	if index == PixelStyles.NONE_INDEX:
		palette_check.disabled = false
		palette_spin.editable = true
		dither_slider.editable = false
		palette_check.set_pressed_no_signal(_palette_before_style)
	else:
		if was_none: _palette_before_style = palette_check.button_pressed
		palette_check.set_pressed_no_signal(true)
		palette_check.disabled = true
		palette_spin.editable = style.palette.is_empty()
		if style.palette.is_empty(): palette_spin.set_value_no_signal(style.colors)
		dither_slider.editable = style.dither > 0
		dither_slider.set_value_no_signal(style.strength)
	_clear_palette()
	if palette_check.button_pressed: _apply_palette()
	else: _rebuild_sheet()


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
	var style := _current_style()
	var builder := _palette_builder
	var source := _palette_source
	var budget := 0
	if builder == null: # first pass: hard alpha, outline, histogram (skipped when only the count changed)
		builder = PaletteBuilder.new()
		source = []
		var style_cache := {} ## Color transform results, valid for this style only.
		if not style.palette.is_empty(): builder.set_palette(style.palette, style.lightness_only)
		for frame in _frames:
			var hard := PaletteBuilder.harden_alpha(frame)
			var styled := PixelStyles.transform(hard, style, style_cache)
			var prepared := SpritesheetBuilder.outline(styled) if outline_check.button_pressed else styled
			source.append(prepared)
			if style.palette.is_empty(): builder.add_frame(prepared)
			budget += frame.get_width() * frame.get_height()
			if budget >= PALETTE_CHUNK_PIXELS:
				budget = 0
				await get_tree().process_frame
				if gen != _palette_generation: return
		_palette_builder = builder
		_palette_source = source
	var colors: PackedColorArray = style.palette if not style.palette.is_empty() else builder.build(int(palette_spin.value))
	builder.set_dither(style.dither, dither_slider.value)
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


## Cancel any running render, drop the sheet from export and schedule a new render.
func _invalidate() -> void:
	_clear_palette()
	generation += 1
	_stale = true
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
