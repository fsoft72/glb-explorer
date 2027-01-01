extends SceneTree
## Tests for PixelArtist: every drawing rule on synthetic frame data.

const GRAY := 0
const ORANGE := 1
const BROWN := 2
const SHADES := 3

var _zones := PackedVector3Array([Vector3(0.7, 0.0, 0.0), Vector3(0.7, 0.09, 0.12), Vector3(0.4, 0.04, 0.05), Vector3(0.62, 0.0, 0.0)])


## Settings with only the named fields changed.
func _settings(values: Dictionary = {}) -> ArtistSettings:
	var settings := ArtistSettings.new()
	for key in values: settings.set(key, values[key])
	return settings


## Frame with one filled, evenly lit rectangle at depth 1.
func _frame(size: int, rect: Rect2i, zone: int = GRAY) -> ArtistFrame:
	var frame := ArtistFrame.create(size)
	_fill(frame, rect, zone)
	return frame


## Fill a rectangle of a frame with a zone (part 11, medium light).
func _fill(frame: ArtistFrame, rect: Rect2i, zone: int, depth: float = 1.0) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * frame.size + x
			frame.coverage[i] = 1.0
			frame.part[i] = 11
			frame.zone[i] = zone
			frame.depth[i] = depth
			frame.shade[i] = 0.4
			frame.color[i] = _zones[zone]


## Give a rectangle of a frame another zone and its color.
func _recolor(frame: ArtistFrame, rect: Rect2i, zone: int) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			frame.zone[y * frame.size + x] = zone
			frame.color[y * frame.size + x] = _zones[zone]


## Draw a frame with the test zones.
func _draw(frame: ArtistFrame, settings: ArtistSettings) -> Image:
	return PixelArtist.new(_zones, settings, frame.size).draw(frame)


## Number of opaque pixels.
func _opaque(img: Image) -> int:
	var count := 0
	for y in img.get_height():
		for x in img.get_width(): if img.get_pixel(x, y).a > 0.0: count += 1
	return count


## Distinct opaque colors.
func _colors(img: Image) -> Dictionary:
	var seen := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.0: seen[c.to_rgba32()] = seen.get(c.to_rgba32(), 0) + 1
	return seen


## Lightness of a pixel.
func _light(img: Image, x: int, y: int) -> float:
	return Oklab.from_srgb(img.get_pixel(x, y)).x


## Silhouette rules.
func _check_silhouette() -> String:
	var no_line := _settings({"outer": false, "inner": ArtistSettings.Inner.NONE})
	var frame := _frame(64, Rect2i(20, 20, 10, 10))
	for y in range(20, 30):
		frame.coverage[y * 64 + 30] = 0.45 # soft edge below one half
		frame.coverage[y * 64 + 19] = 0.45
		frame.thin[y * 64 + 19] = 1.0 # the same edge on a thin limb
		frame.part[y * 64 + 19] = 11
	var img := _draw(frame, no_line)
	if img.get_pixel(30, 25).a != 0.0: return "coverage 0.45 is outside the figure"
	if img.get_pixel(19, 25).a != 1.0: return "coverage 0.45 is inside on a thin limb"
	frame = _frame(64, Rect2i(20, 20, 10, 10))
	_fill(frame, Rect2i(50, 50, 5, 1), GRAY)
	_fill(frame, Rect2i(5, 5, 6, 1), GRAY)
	img = _draw(frame, no_line)
	if img.get_pixel(52, 50).a != 0.0: return "an island of 5 px is dropped"
	if img.get_pixel(7, 5).a != 1.0: return "an island of 6 px stays"
	for size in [16, 512]:
		if _opaque(_draw(ArtistFrame.create(size), _settings())) != 0: return "an empty frame gives a transparent image"
	# A figure that fills the whole frame, corners included.
	if _opaque(_draw(_frame(16, Rect2i(0, 0, 16, 16)), _settings())) != 256: return "a full frame must be drawn up to its border"
	return ""


## Zones, tones and marks.
func _check_tones() -> String:
	var no_line := _settings({"outer": false, "inner": ArtistSettings.Inner.NONE})
	var frame := _frame(96, Rect2i(10, 10, 70, 70))
	for y in range(10, 80):
		for x in range(10, 80): frame.shade[y * 96 + x] = (x - 10) / 69.0
	var count := _colors(_draw(frame, no_line)).size()
	if count != 4: return "96 px at precision 70 uses 4 tones, got %d" % count
	no_line.precision = 0.0
	if _colors(_draw(frame, no_line)).size() != 3: return "96 px at precision 0 uses 3 tones"
	no_line.precision = 0.7
	var img := _draw(frame, no_line)
	if _light(img, 12, 40) >= _light(img, 77, 40): return "more light gives a lighter tone"
	# A speck of a similar color disappears, a button of a strong color stays.
	frame = _frame(96, Rect2i(10, 10, 70, 70))
	_fill(frame, Rect2i(30, 30, 2, 1), SHADES)
	_fill(frame, Rect2i(50, 50, 2, 1), BROWN)
	img = _draw(frame, no_line)
	if img.get_pixel(30, 30) != img.get_pixel(28, 30): return "a speck of a similar color joins its surroundings"
	if img.get_pixel(50, 50) == img.get_pixel(48, 50): return "a small button of another color stays"
	# Marks: a line of the texture becomes a stroke, noise does not.
	frame = _frame(96, Rect2i(10, 10, 70, 70))
	for x in range(30, 35):
		frame.mark[40 * 96 + x] = -0.2
		frame.color[40 * 96 + x] = Vector3(0.45, 0.0, 0.0)
	frame.mark[60 * 96 + 60] = -0.1
	img = _draw(frame, no_line)
	if _light(img, 32, 40) >= _light(img, 32, 38) - 0.05: return "a dark line of the texture becomes a dark stroke"
	if img.get_pixel(60, 60) != img.get_pixel(60, 58): return "a single weak dot is noise"
	no_line.detail = 0.0
	if _colors(_draw(frame, no_line)).size() != 1: return "detail 0 draws no marks"
	return ""


## Outer line options.
func _check_outline() -> String:
	var inner_off := {"inner": ArtistSettings.Inner.NONE}
	var frame := _frame(64, Rect2i(20, 20, 20, 20), ORANGE)
	var plain := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "outer": false}))
	if _opaque(plain) != 400: return "no outer line: only the figure"
	var one := _draw(frame, _settings(inner_off))
	if _opaque(one) != 400 + 80: return "1 px line around a square: 80 px, got %d" % (_opaque(one) - 400)
	if one.get_region(Rect2i(20, 20, 20, 20)).get_data() != plain.get_region(Rect2i(20, 20, 20, 20)).get_data(): return "the line grows outward"
	if _light(one, 19, 30) >= _light(one, 30, 30): return "the tinted line is darker than the figure"
	if one.get_pixel(19, 30).r <= one.get_pixel(19, 30).b: return "the tinted line keeps the hue of the figure"
	var three := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "thickness": 3}))
	if three.get_pixel(17, 30).a != 1.0 or three.get_pixel(16, 30).a != 0.0: return "thickness 3 is 3 px wide"
	var custom := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "color_mode": ArtistSettings.ColorMode.CUSTOM, "custom_color": Color.YELLOW}))
	if custom.get_pixel(19, 30) != Color.YELLOW: return "custom color expected, got %s" % custom.get_pixel(19, 30)
	var black := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "color_mode": ArtistSettings.ColorMode.BLACK}))
	if black.get_pixel(19, 30) != Color.BLACK: return "black line expected"
	var darker := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "darkness": 1.0}))
	if _light(darker, 19, 30) >= _light(one, 19, 30): return "darkness makes the outer line darker"
	if darker.get_pixel(30, 30) != one.get_pixel(30, 30): return "darkness leaves the figure alone"
	for i in frame.shade.size(): frame.shade[i] = 1.0
	var lit := _draw(frame, _settings({"inner": ArtistSettings.Inner.NONE, "lit": true}))
	if _light(lit, 30, 19) <= _light(lit, 30, 40): return "the lit side (top left) has a lighter line"
	return ""


## Two halves at different depth; `slope` spreads the change over the whole width.
func _depth_frame(size: int, jump: float, slope: bool) -> ArtistFrame:
	var frame := _frame(size, Rect2i(10, 10, 60, 60))
	for y in range(10, 70):
		for x in range(10, 70):
			frame.depth[y * size + x] = 1.0 + (jump * (x - 10) / 59.0 if slope else (jump if x >= 40 else 0.0))
	return frame


## Inner lines: steps, folds, color borders, strength, sensitivity.
func _check_inner() -> String:
	var all := _settings({"outer": false})
	var pixel := ArtistFrame.create(96).pixel_size
	var img := _draw(_depth_frame(96, 3.0 * pixel, false), all)
	if _light(img, 40, 40) >= _light(img, 45, 40) - 0.1: return "a depth step gives a line on the far side"
	if _light(img, 39, 40) < _light(img, 30, 40): return "no line on the near side"
	if _colors(_draw(_depth_frame(96, 3.0 * pixel, true), all)).size() != 1: return "a slope gives no line"
	if _colors(_draw(_depth_frame(96, 3.0 * pixel, false), _settings({"outer": false, "inner": ArtistSettings.Inner.OVERLAPS}))).size() != 1: return "overlaps: a small step gives no line"
	if _colors(_draw(_depth_frame(96, 0.3, false), _settings({"outer": false, "inner": ArtistSettings.Inner.OVERLAPS}))).size() < 2: return "overlaps: a strong step gives a line"
	var fold := _frame(96, Rect2i(10, 10, 60, 60))
	for y in range(20, 60):
		fold.fold[y * 96 + 39] = 0.3
		fold.fold[y * 96 + 40] = 0.5
		fold.fold[y * 96 + 41] = 0.3
	img = _draw(fold, all)
	if _light(img, 40, 40) >= _light(img, 45, 40) - 0.1: return "a fold gives a line"
	if img.get_pixel(39, 40) != img.get_pixel(30, 40) or img.get_pixel(41, 40) != img.get_pixel(30, 40): return "the fold line is 1 px wide"
	# An equally bright box of another hue gets a border on every side; thin stripes survive.
	var box := _frame(96, Rect2i(10, 10, 60, 60))
	_fill(box, Rect2i(30, 30, 12, 12), ORANGE)
	_fill(box, Rect2i(55, 15, 1, 40), ORANGE)
	img = _draw(box, all)
	for p: Vector2i in [Vector2i(36, 30), Vector2i(36, 41), Vector2i(30, 36), Vector2i(41, 36)]:
		var inside := _light(img, 36, 36)
		var out := Vector2i(signi(p.x - 36) if p.y == 36 else 0, signi(p.y - 36) if p.x == 36 else 0)
		if minf(_light(img, p.x, p.y), _light(img, p.x + out.x, p.y + out.y)) >= inside - 0.1: return "the orange box needs a border at %s" % p
	if _light(img, 55, 35) < 0.6: return "a thin stripe is never covered by a line"
	# Strength and sensitivity.
	var off := _settings({"outer": false, "inner": ArtistSettings.Inner.NONE})
	var none := _draw(box, off)
	if _draw(box, _settings({"outer": false, "line_strength": 0.0})).get_data() != none.get_data(): return "strength 0 is the same as no inner lines"
	var half := _draw(box, _settings({"outer": false, "line_strength": 0.5}))
	if _draw(box, _settings({"outer": false, "line_strength": 0.51})).get_data() != half.get_data(): return "strength moves in fixed steps"
	var weak := _frame(96, Rect2i(10, 10, 60, 60))
	for y in range(20, 60): weak.fold[y * 96 + 40] = 0.2
	if _colors(_draw(weak, all)).size() != 1: return "a faint fold is ignored at 70"
	if _colors(_draw(weak, _settings({"outer": false, "line_sensitivity": 1.0}))).size() < 2: return "a faint fold shows at 100"
	# Black lines are black inside too, a custom color is not used inside.
	img = _draw(_depth_frame(96, 0.3, false), _settings({"outer": false, "color_mode": ArtistSettings.ColorMode.CUSTOM, "custom_color": Color.YELLOW}))
	if _colors(img).has(Color.YELLOW.to_rgba32()): return "the custom color is for the outer line only"
	return ""


## Packing used between the reduce shader and the rules.
func _check_decode() -> String:
	var img := Image.create(5 * 2, 2, false, Image.FORMAT_RGBA8)
	img.set_pixel(1, 1, Color8(11, 3, 255))
	img.set_pixel(3, 1, Color8(128, 0, 255))
	img.set_pixel(5, 1, Color8(128, 0, 128))
	img.set_pixel(7, 1, Color8(0, 255, 0))
	img.set_pixel(9, 1, Color8(255, 0, 0))
	var frame := ArtistFrame.decode(img, 2, 4.0, 0.01)
	if frame.part[3] != 11 or frame.zone[3] != 3 or not is_equal_approx(frame.coverage[3], 1.0): return "ids or coverage decoded wrong"
	if absf(frame.depth[3] - 2.0) > 0.02 or not is_equal_approx(frame.thin[3], 1.0): return "depth decoded wrong: %f" % frame.depth[3]
	if absf(frame.shade[3]) > 0.02 or absf(frame.relief[3]) > 0.002: return "shade decoded wrong: %f %f" % [frame.shade[3], frame.relief[3]]
	if absf(frame.mark[3] + ArtistFrame.MARK_RANGE) > 0.003 or absf(frame.fold[3] - ArtistFrame.FOLD_RANGE) > 0.01: return "marks decoded wrong"
	if not frame.color[3].is_equal_approx(Oklab.from_srgb(Color.RED)): return "color decoded wrong"
	if frame.coverage[0] != 0.0 or not is_equal_approx(frame.pixel_size, 0.01): return "empty cell or pixel size wrong"
	return ""


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	for check in [_check_silhouette, _check_tones, _check_outline, _check_inner, _check_decode]:
		var err: String = check.call()
		if err != "": return err
	var frame := _depth_frame(96, 0.3, false)
	var artist := PixelArtist.new(_zones, _settings(), 96)
	if artist.draw(frame).get_data() != artist.draw(frame).get_data(): return "the same frame must give the same pixels"
	# Nothing is left over from the frame drawn before, whatever its size.
	var other := _frame(96, Rect2i(30, 30, 12, 9), ORANGE)
	if artist.draw(other).get_data() != PixelArtist.new(_zones, _settings(), 96).draw(other).get_data(): return "a frame must not depend on the one drawn before"
	for check: Callable in [_check_gloss, _check_light_valley, _check_own_zone_mark, _check_gem, _check_true_colors, _check_lines_on_patch, _check_mask_lines, _check_mouth_colors, _check_packing]:
		var error: String = check.call()
		if error != "": return error
	return _check_finger_line()


## Glossy surfaces get one small highlight from 192 px, flat shiny panels none.
func _check_gloss() -> String:
	for size: int in [256, 96]:
		var frame := _frame(size, Rect2i(10, 10, 70, 70))
		for y in range(20, 23): for x in range(20, 24): frame.gloss[y * size + x] = 1.0
		for y in range(40, 70): for x in range(40, 70): frame.gloss[y * size + x] = 1.0
		var img := PixelArtist.new(_zones, _settings({"outer": false}), size).draw(frame)
		var plain := _light(img, 30, 30)
		if (_light(img, 21, 21) > plain + 0.05) != (size == 256): return "a highlight at 256 px only, wrong at %d" % size
		if absf(_light(img, 55, 55) - plain) > 0.01: return "a large shiny panel is not a highlight"
	return ""


## A narrow valley of the light (between two muscles) is a soft line at 128 px, a wide one is not.
func _check_light_valley() -> String:
	var frame := _frame(128, Rect2i(20, 20, 60, 60))
	frame.shade.fill(0.45)
	for y in range(30, 60):
		frame.shade[y * 128 + 40] = 0.31
		for x in range(55, 63): frame.shade[y * 128 + x] = 0.31
	var img := PixelArtist.new(_zones, _settings({"outer": false}), 128).draw(frame)
	if _light(img, 40, 45) >= _light(img, 37, 45) - 0.05: return "a narrow valley of light is a line"
	if absf(_light(img, 58, 45) - _light(img, 61, 45)) > 0.01: return "a wide shadow is no line"
	return ""


## A small patch with a zone of its own is not darkened again by its own contrast.
func _check_own_zone_mark() -> String:
	var frame := _frame(128, Rect2i(20, 20, 60, 60))
	for y in range(40, 44):
		for x in range(40, 44):
			var i := y * 128 + x
			frame.zone[i] = ORANGE
			frame.color[i] = _zones[ORANGE]
			frame.mark[i] = -0.22
	var img := PixelArtist.new(_zones, _settings({"outer": false, "inner": ArtistSettings.Inner.NONE}), 128).draw(frame)
	var without := _frame(128, Rect2i(20, 20, 60, 60))
	without.zone = frame.zone
	without.color = frame.color
	if img.get_data() != PixelArtist.new(_zones, _settings({"outer": false, "inner": ArtistSettings.Inner.NONE}), 128).draw(without).get_data(): return "a patch in its own color gets no mark"
	return ""


## A border line never swallows a whole small patch (a gem on a belt).
func _check_gem() -> String:
	var eye := _frame(128, Rect2i(20, 20, 60, 60), ORANGE)
	_recolor(eye, Rect2i(40, 40, 5, 5), GRAY)
	var drawn := PixelArtist.new(_zones, _settings({"outer": false}), 128).draw(eye)
	if _light(drawn, 40, 42) < ModelAnalysis.ramp(_zones[GRAY], 7, false)[0].x + 0.05: return "a 5 x 5 patch keeps its color up to the edge"
	for side: int in [4, 12]:
		var frame := _frame(128, Rect2i(20, 20, 60, 60), ORANGE)
		_recolor(frame, Rect2i(40, 40, side, 3 if side == 4 else 12), GRAY)
		var artist := PixelArtist.new(_zones, _settings({"outer": false}), 128)
		var img := artist.draw(frame)
		var line := ModelAnalysis.ramp(_zones[GRAY], 7, false)[0].x
		var is_line := _light(img, 41, 40) < line + 0.05
		if is_line != (side == 12): return "a %d px patch is %s by its border" % [side, "swallowed" if side == 4 else "not separated"]
	return ""


## Pixels whose real color was outvoted get the zone they look like; mixed colors at a border do not.
func _check_true_colors() -> String:
	var settings := _settings({"outer": false, "inner": ArtistSettings.Inner.NONE})
	var frame := _frame(128, Rect2i(20, 20, 60, 60))
	for x in range(40, 43): frame.color[45 * 128 + x] = _zones[ORANGE]
	var img := PixelArtist.new(_zones, settings, 128).draw(frame)
	if _saturation(img, 41, 45) < 0.3: return "an outvoted orange stripe is drawn orange"
	if _saturation(img, 41, 50) > 0.2: return "the rest stays gray"
	frame = _frame(128, Rect2i(20, 20, 60, 60))
	_fill(frame, Rect2i(50, 20, 30, 60), ORANGE)
	var plain := PixelArtist.new(_zones, settings, 128).draw(frame)
	for y in range(20, 80): frame.color[y * 128 + 49] = _zones[GRAY].lerp(_zones[ORANGE], 0.4)
	if PixelArtist.new(_zones, settings, 128).draw(frame).get_data() != plain.get_data(): return "a mixed color at a border changes nothing"
	return ""


## HSV saturation of a pixel.
func _saturation(img: Image, x: int, y: int) -> float:
	return img.get_pixel(x, y).s


## No kind of inner line covers a small patch of another color, unless it lies clearly behind.
func _check_lines_on_patch() -> String:
	for behind: bool in [false, true]:
		var frame := _frame(128, Rect2i(20, 20, 60, 60), ORANGE)
		for y in range(40, 45):
			for x in range(40, 43):
				var i := y * 128 + x
				frame.zone[i] = GRAY
				frame.color[i] = _zones[GRAY]
				frame.depth[i] = 1.3 if behind else 1.0
				frame.fold[i] = 0.6 if x == 41 else 0.0
		var img := PixelArtist.new(_zones, _settings({"outer": false}), 128).draw(frame)
		var line := ModelAnalysis.ramp(_zones[GRAY], 7, false)[0].x
		if not behind and _light(img, 41, 42) < line + 0.05: return "a crease does not cover a small patch"
		if behind and _light(img, 40, 42) > line + 0.15: return "a patch far behind keeps its line"
	return ""


## A rigid mask shows its panels in the color of its skin, human skin stays calm.
func _check_mask_lines() -> String:
	var look := FaceLook.new()
	look.skin = _zones[GRAY]
	look.eyes = PackedVector3Array([_zones[GRAY]])
	var at := Vector3(50.0, 50.0, 1.0)
	for is_mask: bool in [true, false]:
		var frame := _frame(128, Rect2i(20, 20, 60, 60))
		for x in range(35, 65): frame.fold[50 * 128 + x] = 0.8
		var face := { "real": true, "mask": is_mask, "steep": false, "eyes": [], "center": at, "radius": 50.0, "width": 4.0, "mouth0": at, "mouth1": at }
		var img := PixelArtist.new(_zones, _settings({"outer": false}), 128, look).draw(frame, face)
		if (_light(img, 50, 50) < _light(img, 50, 45) - 0.05) != is_mask: return "creases on a face are drawn only on a mask (%s)" % is_mask
	return ""


## The few colors of a mouth are not forced on a panel of another color beside it.
func _check_mouth_colors() -> String:
	var look := FaceLook.new()
	look.skin = _zones[GRAY]
	look.eyes = PackedVector3Array([_zones[GRAY]])
	look.mouth = PackedVector3Array([_zones[ORANGE]])
	var frame := _frame(128, Rect2i(20, 20, 60, 60))
	for x in range(44, 48): frame.color[60 * 128 + x] = _zones[GRAY] - Vector3(0.25, 0.0, 0.0)
	for x in range(50, 54): frame.color[60 * 128 + x] = _zones[ORANGE]
	var face := { "real": true, "mask": true, "steep": false, "eyes": ["a"], "center": Vector3(50, 50, 1), "radius": 50.0, "width": 4.0 }
	for key: String in ["eye_a", "eye_a0", "eye_a1", "brow_a0", "brow_a1"]: face[key] = Vector3(40, 35, 1)
	face.mouth0 = Vector3(43, 60, 1)
	face.mouth1 = Vector3(55, 60, 1)
	var img := PixelArtist.new(_zones, _settings({"outer": false, "inner": ArtistSettings.Inner.NONE}), 128, look).draw(frame, face)
	if _saturation(img, 52, 60) < 0.3: return "the mouth keeps its color"
	if _saturation(img, 45, 60) > 0.25: return "a dark panel beside the mouth does not turn into lips"
	return ""


## Packed frames keep only the compressed image; drawing unpacks them.
func _check_packing() -> String:
	var size := 32
	var img := Image.create(size * ArtistFrame.TILES, size, false, Image.FORMAT_RGBA8)
	img.fill_rect(Rect2i(8, 4, 10, 20), Color8(2, GRAY, 255))
	img.fill_rect(Rect2i(size * 2 + 8, 4, 10, 20), Color8(160, 0, 128))
	img.fill_rect(Rect2i(size * 3 + 8, 4, 10, 20), Color8(128, 0, 0))
	var frame := ArtistFrame.pack(img, size, 4.0, 0.05)
	if not frame.coverage.is_empty(): return "a packed frame has no arrays"
	if frame.used_rect() != Rect2i(8, 4, 10, 20): return "the box is known without unpacking: %s" % frame.used_rect()
	var artist := PixelArtist.new(_zones, _settings({}), size)
	var first := artist.draw(frame)
	frame.release()
	if not frame.coverage.is_empty() or first.get_used_rect().size.x < 10: return "release() frees the arrays"
	if artist.draw(frame).get_data() != first.get_data(): return "a released frame draws the same again"
	return ""


## Neighbouring fingers get one soft line from 192 px, no dark one.
func _check_finger_line() -> String:
	var settings := _settings({"outer": false})
	var frame := _frame(256, Rect2i(40, 40, 30, 30))
	for y in range(40, 70):
		for x in range(40, 70):
			frame.part[y * 256 + x] = 12 if x < 55 else 13
			frame.depth[y * 256 + x] = 1.0 if x < 55 else 1.05
	var artist := PixelArtist.new(_zones, settings, 256)
	artist.humanoid = true
	var img := artist.draw(frame)
	var plain := _light(img, 45, 55)
	var soft := _light(img, 55, 55)
	if soft >= plain - 0.05: return "a line between two fingers"
	if soft < ModelAnalysis.ramp(_zones[GRAY], 7, false)[0].x + 0.05: return "the line between fingers is soft"
	if absf(_light(img, 54, 55) - plain) > 0.01 or absf(_light(img, 56, 55) - plain) > 0.01: return "one pixel wide"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_pixel_artist OK")
	quit(0)
