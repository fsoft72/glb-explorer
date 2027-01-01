class_name PixelArtist
extends RefCounted
## Draws a frame like a pixel artist would, from the small data of ArtistFrame: silhouette,
## flat zones, few tones, thin marks, lines where the surface changes level, outer line.
## Work happens on a grid cropped to the figure with an empty border, so neighbours always exist.

const CUT := 0.5
const THIN_CUT := 0.4
const MIN_ISLAND := 6
const SMALL_SIZE := 36
const MARKS_FROM := 64
const FOLDS_FROM := 96
const BIG_FROM := 192
const TONE_LIMITS := {
	2: [0.33],
	3: [0.18, 0.72],
	4: [0.05, 0.38, 0.76],
	5: [-0.02, 0.26, 0.56, 0.84],
	7: [-0.10, 0.10, 0.30, 0.50, 0.70, 0.90],
}
const STRONG_STEP := 0.075 ## Depth jump of a body part in front of another (0.1 on small frames).
const PART_STEP := 0.03
const STRENGTH_STEPS := 4.0
const INK := Vector3(0.0, 0.0, 0.0)
const WHITE_FROM := 0.8 ## Lightness from which the lightest eye color counts as eye white.
const FAR := 99.0
const BEARD_AREA := 8 ## Smallest beard area from BIG_FROM up.
const VALLEY_WEIGHT := 2.2 ## Depth of a valley of light to strength of a crease.
const OWN_COLOR := 0.05 ## A cell this near to the color of its zone needs no dark mark.
const PATCH_FREE := 0.3 ## A border leaves at least this share of a color patch...
const SMALL_PATCH := 40 ## ...and of one up to this many pixels...
const SMALL_PATCH_FREE := 0.7 ## ...this share: an eye, a gem.
const MIXED_COLOR := 0.05 ## A color this near to the line between two zones is a mix of them.
const LONE_COLOR := 0.25 ## A single pixel needs a color this far from its zone to be restored.
const GLOSS_AREA := 60.0 ## Largest highlight in pixels, at 256 px.
const ZONE_STRIDE := 64 ## Zone ids fit below this: combined id = part * ZONE_STRIDE + zone.
const TONE_STRIDE := 8

var face_mask := PackedByteArray() ## Per pixel of the last frame: eye, brow, mouth or nothing (FaceStrokes).
var eye_colors := PackedColorArray() ## Darkest and lightest eye color drawn so far, for the color reducer.
var humanoid := false ## Parts 3, 4 and 12+ are hands and fingers, which get no level lines.

var _settings: ArtistSettings
var _size := 0
var _tones := 3
var _min_area := 4
var _relief := 0.0
var _detail := 1.0
var _lines := 1.0
var _inner := ArtistSettings.Inner.ALL
var _zones := PackedVector3Array()
var _ramps: Array[PackedVector3Array] = []
var _palette := PackedVector3Array()
var _family := PackedInt32Array() ## Shades of one hue share a family.
var _look: FaceLook = null
var _head_zones := PackedInt32Array() ## Zone drawn on a head with a face instead of each zone.
var _skin_ramp := PackedVector3Array()
var _hair := -1
var _skin := -1
var _beard := -1 ## Extra zone for the beard, -1 without one.
var _border := PackedByteArray() ## zone * ZONE_STRIDE + zone: 1 when the two need a line between them.

# State of the frame being drawn (cropped grid).
var _w := 0
var _h := 0
var _origin := Vector2i.ZERO ## Frame position of the cell (0, 0).
var _around := PackedInt32Array() ## Index offsets of the 4 neighbours.
var _cells := PackedInt32Array() ## Cells inside the figure.
var _mask := PackedByteArray()
var _head := PackedByteArray() ## Cells of a head with a face.
var _keep_features := false ## The head is drawn with its real features.
var _is_mask := false ## The face is a rigid mask: its panels get lines and marks like any surface.
var _keep_head := false ## Small areas of the head are kept: its real features are drawn.
var _source := PackedInt32Array() ## Cell to frame index.
var _part := PackedInt32Array()
var _zone := PackedInt32Array()
var _tone := PackedInt32Array()
var _depth := PackedFloat32Array()
var _out := PackedVector3Array()


## `look` = colors of the face, null for a model without one.
func _init(zones: PackedVector3Array, settings: ArtistSettings, size: int, look: FaceLook = null) -> void:
	var values := ArtistSettings.values_for(size)
	var precise := ArtistSettings.factor(settings.precision)
	_settings = settings
	_size = size
	_zones = zones
	_detail = ArtistSettings.factor(settings.detail)
	_lines = ArtistSettings.factor(settings.line_sensitivity)
	_inner = settings.inner_for(size)
	_min_area = values.min_area
	_relief = values.relief * (1.0 + 0.5 * _detail)
	_tones = values.tones
	if _tones == 2 and precise >= 1.3: _tones = 3
	elif _tones == 3 and precise >= 0.5: _tones = 4
	elif _tones == 5 and precise >= 1.0: _tones = 7
	_look = look
	if look != null:
		_skin = look.skin_zone(zones)
		_hair = look.hair_zone(zones)
		_head_zones = look.zone_map(zones)
		if look.has_beard:
			_beard = zones.size()
			_zones = zones.duplicate()
			_zones.append(look.beard_zone())
	for i in _zones.size():
		var ramp := ModelAnalysis.ramp(_zones[i], _tones, i == _skin or i == _beard)
		if i == _skin: _skin_ramp = ramp
		_ramps.append(ramp)
		_palette.append_array(ramp)
	_family = _make_families(_zones)
	_find_borders()


## Draw one frame. The result is RGBA8 with hard alpha. `face` = the frame's entry of
## FacePoints.faces_for(), empty for no face.
func draw(frame: ArtistFrame, face: Dictionary = {}) -> Image:
	frame.unpack()
	var image := Image.create(_size, _size, false, Image.FORMAT_RGBA8)
	var shown := face if _look != null else {}
	face_mask = PackedByteArray()
	face_mask.resize(_size * _size)
	if not _crop(frame): return image
	_cut_silhouette(frame)
	if _cells.is_empty(): return image
	_choose_zones(frame, shown)
	_choose_tones(frame)
	for cell in _cells: _out[cell] = _ramps[_zone[cell]][_tone[cell] + 1]
	if _size >= BIG_FROM: _draw_gloss(frame)
	if _detail > 0.0 and _size >= MARKS_FROM: _draw_marks(frame)
	if _inner != ArtistSettings.Inner.NONE and _settings.line_strength > 0.0: _draw_inner_lines(frame)
	if not shown.is_empty(): _draw_face(frame, shown)
	_write(image)
	return image


## Find the area to work on: the covered box plus room for the outer line. False when empty.
func _crop(frame: ArtistFrame) -> bool:
	var low := Vector2i(_size, _size)
	var high := Vector2i(-1, -1)
	for y in _size:
		for x in _size:
			if frame.coverage[y * _size + x] <= 0.0: continue
			low = Vector2i(mini(low.x, x), mini(low.y, y))
			high = Vector2i(maxi(high.x, x), maxi(high.y, y))
	if high.x < 0: return false
	var room := ArtistSettings.MAX_THICKNESS + 1
	_origin = low - Vector2i(room, room)
	_w = high.x - low.x + 1 + room * 2
	_h = high.y - low.y + 1 + room * 2
	_around = PackedInt32Array([1, -1, _w, -_w])
	var count := _w * _h
	_cells = PackedInt32Array()
	_mask = PackedByteArray() # a new array is zero filled, a resized one keeps old values
	_mask.resize(count)
	_head = PackedByteArray()
	_head.resize(count)
	_source.resize(count)
	_source.fill(-1)
	_part.resize(count)
	_part.fill(-1)
	_zone.resize(count)
	_zone.fill(-1)
	_tone.resize(count)
	_tone.fill(-1)
	_depth.resize(count)
	_depth.fill(FAR)
	_out.resize(count)
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			_source[(y - _origin.y) * _w + x - _origin.x] = y * _size + x
	return true


## Decide which pixels belong to the figure and drop loose islands.
func _cut_silhouette(frame: ArtistFrame) -> void:
	var inside := PackedInt32Array()
	inside.resize(_source.size())
	inside.fill(-1)
	for cell in _source.size():
		var from := _source[cell]
		if from < 0: continue
		if frame.coverage[from] > (THIN_CUT if frame.thin[from] > 0.15 else CUT): inside[cell] = 1
	var areas := PixelOps.label(inside, _w, true)
	for cell in inside.size():
		if inside[cell] < 0 or (areas.sizes[areas.labels[cell]] < MIN_ISLAND and areas.sizes.size() > 1): continue
		_mask[cell] = 1
		_cells.append(cell)
		_depth[cell] = frame.depth[_source[cell]]


## Clean the voted parts, then the voted zones inside each part.
func _choose_zones(frame: ArtistFrame, face: Dictionary) -> void:
	for cell in _cells: _part[cell] = frame.part[_source[cell]]
	_part = PixelOps.cleanup(_part, _w, 3 if _size >= BIG_FROM else _min_area, func(_a: int, _b: int, _n: int) -> bool: return false)
	if not face.is_empty(): _find_head(frame, face)
	var simple: bool = not face.is_empty() and not face.real
	var ids := PackedInt32Array()
	ids.resize(_part.size())
	ids.fill(-1)
	for cell in _cells:
		var zone := mini(frame.zone[_source[cell]], _zones.size() - 1)
		if simple and _head[cell]: zone = _head_zones[zone]
		ids[cell] = _part[cell] * ZONE_STRIDE + zone
	_keep_features = not face.is_empty() and not simple
	_is_mask = _keep_features and face.mask
	_keep_head = humanoid and _keep_features
	if simple and not face.eyes.is_empty(): _clear_eye_band(ids, face)
	if _beard >= 0 and not face.is_empty() and not face.steep: _grow_beard(frame, ids, face)
	ids = PixelOps.cleanup(ids, _w, _min_area, _keep_detail, ZONE_STRIDE)
	for cell in _cells: _zone[cell] = ids[cell] % ZONE_STRIDE
	if _detail > 0.0 and _size >= MARKS_FROM: _restore_colors(frame)


## Give pixels whose real color is far from their zone the zone they look like: stripes, panel
## lines and lamps too thin to win the vote. Mixed colors at the border of two zones stay.
func _restore_colors(frame: ArtistFrame) -> void:
	var wanted := PackedInt32Array()
	wanted.resize(_mask.size())
	wanted.fill(-1)
	var gain := lerpf(0.16, 0.09, minf(_detail / 1.43, 1.0))
	for cell in _cells:
		if _is_calm(cell): continue
		var real := frame.color[_source[cell]]
		var own := _color_distance(real, _zones[_zone[cell]])
		if own < gain or _is_mixed(cell, real): continue
		var best := _zone[cell]
		var nearest := own
		for i in _zones.size():
			if i == _beard: continue
			var distance := _color_distance(real, _zones[i])
			if distance >= nearest: continue
			nearest = distance
			best = i
		if own - nearest > gain: wanted[cell] = best
	var areas := PixelOps.label(wanted, _w, true)
	for cell in _cells:
		if wanted[cell] < 0: continue
		var alone: bool = areas.sizes[areas.labels[cell]] < 2
		if not alone or _color_distance(frame.color[_source[cell]], _zones[_zone[cell]]) > LONE_COLOR: _zone[cell] = wanted[cell]


## Distance of two colors, where hue counts more than lightness.
static func _color_distance(a: Vector3, b: Vector3) -> float:
	return ((a - b) * ModelAnalysis.COLOR_WEIGHTS).length()


## True when a color lies between the zone of the cell and the zone of a neighbour.
func _is_mixed(cell: int, real: Vector3) -> bool:
	var own := _zones[_zone[cell]] * ModelAnalysis.COLOR_WEIGHTS
	var color := real * ModelAnalysis.COLOR_WEIGHTS
	for offset in _around:
		if not _mask[cell + offset] or _zone[cell + offset] == _zone[cell]: continue
		var along := _zones[_zone[cell + offset]] * ModelAnalysis.COLOR_WEIGHTS - own
		var share := clampf((color - own).dot(along) / maxf(along.length_squared(), 1e-6), 0.0, 1.0)
		if color.distance_to(own + along * share) < MIXED_COLOR: return true
	return false


## Cells of the head: the head part of a person, otherwise the sphere around the face points.
func _find_head(frame: ArtistFrame, face: Dictionary) -> void:
	var center: Vector3 = face.center
	for cell in _cells:
		if humanoid:
			_head[cell] = int(_part[cell] == ModelAnalysis.Part.HEAD)
			continue
		var at := Vector2(cell % _w + _origin.x + 0.5 - center.x, cell / _w + _origin.y + 0.5 - center.y) * frame.pixel_size
		_head[cell] = int(Vector3(at.x, at.y, _depth[cell] - center.z).length() < face.radius)


## Hair colored cells between the brows and the eyes are the texture of the eyes: make them skin,
## the strokes draw the eyes later.
func _clear_eye_band(ids: PackedInt32Array, face: Dictionary) -> void:
	if _hair < 0 or _head_zones[_hair] != _hair: return
	var apart := Vector2(face.eye_a.x - face.eye_b.x, face.eye_a.y - face.eye_b.y).length()
	var box := Rect2(face.eye_a.x, face.eye_a.y, 0.0, 0.0)
	for key: String in ["eye_a0", "eye_a1", "eye_b", "eye_b0", "eye_b1"]: box = box.expand(Vector2(face[key].x, face[key].y))
	box = box.grow_individual(0.0, apart * FacePoints.BROW_UP, 0.0, apart * FacePoints.BROW_UP)
	for cell in _cells:
		if not _head[cell] or ids[cell] % ZONE_STRIDE != _hair: continue
		if box.has_point(Vector2(cell % _w + _origin.x + 0.5, cell / _w + _origin.y + 0.5)): ids[cell] += _skin - _hair


## The lower face becomes even skin, with one solid beard zone where the texture is clearly darker.
func _grow_beard(frame: ArtistFrame, ids: PackedInt32Array, face: Dictionary) -> void:
	var line: float = (face.eye_a.y + face.eye_b.y + face.mouth0.y + face.mouth1.y) * 0.25 + 0.5
	var hair_light := _zones[_hair].x + 0.03 if _hair >= 0 else 0.0
	var stubble := PackedInt32Array() # 1 = beard, 0 = skin, -1 = not the lower face
	stubble.resize(ids.size())
	stubble.fill(-1)
	for cell in _cells:
		if not _head[cell] or cell / _w + _origin.y + 0.5 < line: continue
		var dark := 0
		var count := 0
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var next := cell + dy * _w + dx
				if not _mask[next] or not _head[next]: continue
				var light := frame.color[_source[next]].x
				count += 1
				if light < _zones[_skin].x - FaceLook.BEARD_DARKER and light > hair_light: dark += 1
		if frame.color[_source[cell]].x <= hair_light: continue # hair, or a collar
		stubble[cell] = 1 if dark > count * 0.42 else 0
	stubble = PixelOps.cleanup(stubble, _w, BEARD_AREA if _size >= BIG_FROM else 3, func(_a: int, _b: int, _n: int) -> bool: return false)
	for cell in _cells:
		if stubble[cell] >= 0: ids[cell] = _part[cell] * ZONE_STRIDE + (_beard if stubble[cell] == 1 else _skin)


## Draw eyes, brows and mouth, and remember where and with which eye colors.
func _draw_face(frame: ArtistFrame, face: Dictionary) -> void:
	var hair_line := _ramps[_hair][0] if _hair >= 0 else FaceStrokes.EYE_DARK
	var strokes := FaceStrokes.new(_w, _origin, _mask, _head, _source, _skin_ramp, hair_line, _look)
	strokes.draw(frame, face, _out, _tone)
	_out = strokes.out
	var dark := Vector3.INF
	var light := -Vector3.INF
	for cell in _cells:
		if strokes.drawn[cell] == FaceStrokes.NONE: continue
		face_mask[_source[cell]] = strokes.drawn[cell]
		if strokes.drawn[cell] != FaceStrokes.EYE: continue
		if _out[cell].x < dark.x: dark = _out[cell]
		if _out[cell].x > light.x: light = _out[cell]
	if dark != Vector3.INF: _remember_eye_colors(dark, light)


## Keep the darkest and the lightest eye color of all frames.
func _remember_eye_colors(dark: Vector3, light: Vector3) -> void:
	var found := eye_colors.duplicate()
	found.append_array([Oklab.to_srgb(dark), Oklab.to_srgb(light)])
	var low := found[0]
	var high := found[0]
	for color in found:
		if Oklab.from_srgb(color).x < Oklab.from_srgb(low).x: low = color
		if Oklab.from_srgb(color).x > Oklab.from_srgb(high).x: high = color
	eye_colors = PackedColorArray([low]) if Oklab.from_srgb(high).x < WHITE_FROM else PackedColorArray([low, high])


## True when a small area stands out enough from its neighbour to be worth keeping.
func _keep_detail(id: int, other: int, area: int) -> bool:
	if area < 2: return false
	if _keep_head and id / ZONE_STRIDE == ModelAnalysis.Part.HEAD: return true # locks, lips, scars
	if _detail <= 0.0: return false
	return _zones[id % ZONE_STRIDE].distance_to(_zones[other % ZONE_STRIDE]) > 0.20 - 0.08 * _detail


## Cut light plus texture relief into tones and remove specks.
func _choose_tones(frame: ArtistFrame) -> void:
	var limits: Array = TONE_LIMITS[_tones]
	var ids := PackedInt32Array()
	ids.resize(_part.size())
	ids.fill(-1)
	for cell in _cells:
		var from := _source[cell]
		var light := frame.shade[from] + _relief * frame.relief[from]
		var tone := 0
		while tone < limits.size() and light >= limits[tone]: tone += 1
		ids[cell] = (_part[cell] * ZONE_STRIDE + _zone[cell]) * TONE_STRIDE + tone
	var smallest := maxi(2, roundi((_min_area - 1) * (1.0 - 0.65 * _detail)))
	ids = PixelOps.cleanup(ids, _w, smallest, func(_a: int, _b: int, _n: int) -> bool: return false, TONE_STRIDE)
	for cell in _cells:
		_tone[cell] = ids[cell] % TONE_STRIDE
		# A lit beard of few pixels would look like skin.
		if _zone[cell] == _beard and _size < BIG_FROM: _tone[cell] = mini(_tone[cell], (_tones - 1) / 2)


## One small highlight where a glossy surface mirrors the light. Shiny panels that face the light
## as a whole, and single specks, get none.
func _draw_gloss(frame: ArtistFrame) -> void:
	var spots := PackedInt32Array()
	spots.resize(_mask.size())
	spots.fill(-1)
	for cell in _cells: if not _head[cell] and frame.gloss[_source[cell]] >= 0.5: spots[cell] = 1
	var areas := PixelOps.label(spots, _w, true)
	var largest := GLOSS_AREA * _size * _size / (256.0 * 256.0)
	for cell in _cells:
		if spots[cell] < 0: continue
		var area: int = areas.sizes[areas.labels[cell]]
		if area < 3 or area > largest: continue
		_out[cell] = _ramps[_zone[cell]][_tones].lerp(Vector3(1, 0, 0), 0.4)


## Redraw thin dark and light lines of the texture as strokes 1 px wide.
func _draw_marks(frame: ArtistFrame) -> void:
	var values := PackedFloat32Array()
	values.resize(_mask.size())
	for cell in _cells: values[cell] = frame.mark[_source[cell]]
	var busy := _local_noise(values)
	for direction: float in [-1.0, 1.0]:
		var ids := PackedInt32Array()
		ids.resize(_mask.size())
		ids.fill(-1)
		var found := false
		for cell in _cells:
			if _is_calm(cell): continue
			var v := values[cell] * direction
			if v <= maxf(0.085 - 0.035 * _detail, busy[cell] * (1.9 - 0.5 * _detail)): continue
			if direction < 0.0 and frame.color[_source[cell]].distance_to(_zones[_zone[cell]]) < OWN_COLOR: continue
			if not (_mask[cell - 1] and _mask[cell + 1] and _mask[cell - _w] and _mask[cell + _w]): continue
			var across := v >= values[cell - 1] * direction and v >= values[cell + 1] * direction
			var along := v >= values[cell - _w] * direction and v >= values[cell + _w] * direction
			if not across and not along: continue
			ids[cell] = 1
			found = true
		if not found: continue
		var areas := PixelOps.label(ids, _w, true)
		for area in areas.sizes.size():
			var cells: PackedInt32Array = areas.cells.slice(areas.starts[area], areas.starts[area] + areas.sizes[area])
			var peak := 0.0
			for cell in cells: peak = maxf(peak, values[cell] * direction)
			if cells.size() < 3 and peak <= 0.16: continue
			for cell in cells: _out[cell] = _mark_color(cell, values[cell], frame.color[_source[cell]])


## Color of a mark: darker or lighter tones of its zone, or the palette color nearest to the texture.
func _mark_color(cell: int, value: float, texture: Vector3) -> Vector3:
	var ramp := _ramps[_zone[cell]]
	var tone := _tone[cell]
	if value > 0.15:
		var top := ramp[_tones]
		return Vector3(minf(top.x + 0.07, 0.98), top.y, top.z)
	if value > 0.0: return ramp[mini(tone + 2, _tones - 1) + 1]
	var shaded := Vector3(texture.x * ramp[tone + 1].x / maxf(_zones[_zone[cell]].x, 0.05), texture.y, texture.z)
	var near := _nearest_in_palette(shaded)
	if value < -0.15 and near.x > 0.45: return ramp[0]
	var dark := ramp[maxi(tone - 2, 0) + 1]
	return near if near.x < dark.x + 0.03 else dark


## Palette color (all tones of all zones) nearest to a color.
func _nearest_in_palette(wanted: Vector3) -> Vector3:
	var best := _palette[0]
	var best_distance := INF
	for color in _palette:
		var d := color - wanted
		var distance := d.x * d.x + 2.0 * (d.y * d.y + d.z * d.z)
		if distance < best_distance:
			best_distance = distance
			best = color
	return best


## Root mean square of the values in a 9x9 window (two running sums).
func _local_noise(values: PackedFloat32Array) -> PackedFloat32Array:
	const REACH := 4
	var rows := PackedFloat32Array()
	var out := PackedFloat32Array()
	rows.resize(values.size())
	out.resize(values.size())
	for y in _h:
		var sum := 0.0
		var row := y * _w
		for x in _w + REACH:
			if x < _w: sum += values[row + x] * values[row + x]
			if x > REACH * 2: sum -= values[row + x - REACH * 2 - 1] * values[row + x - REACH * 2 - 1]
			if x >= REACH: rows[row + x - REACH] = sum
	for x in _w:
		var sum := 0.0
		for y in _h + REACH:
			if y < _h: sum += rows[y * _w + x]
			if y > REACH * 2: sum -= rows[(y - REACH * 2 - 1) * _w + x]
			if y >= REACH: out[(y - REACH) * _w + x] = sqrt(maxf(sum, 0.0) / 81.0)
	return out


## Lines between overlapping shapes, and (in ALL mode) at every level change.
func _draw_inner_lines(frame: ArtistFrame) -> void:
	var line := PackedInt32Array()
	line.resize(_mask.size())
	line.fill(-1)
	_mark_overlaps(line)
	var soft := PackedByteArray()
	var steps := PackedByteArray()
	soft.resize(_mask.size())
	steps.resize(_mask.size())
	if _inner == ArtistSettings.Inner.ALL and _lines > 0.0 and _size >= MARKS_FROM:
		steps = _find_steps(frame, line, soft)
		if _size >= FOLDS_FROM:
			_find_folds(frame, line, soft)
			_mark_color_borders(line)
	_uncover_small_patches(line, soft)
	var between := _between_fingers(line)
	var areas := PixelOps.label(line, _w, true)
	var shortest := 2 if _size <= SMALL_SIZE else 3
	var strength := roundf(_settings.line_strength * STRENGTH_STEPS) / STRENGTH_STEPS
	var before := _out.duplicate()
	for cell in _cells:
		if between[cell]: _out[cell] = before[cell].lerp(_ramps[_zone[cell]][0].lerp(_ramps[_zone[cell]][1], 0.4), strength)
		elif line[cell] > 0 and areas.sizes[areas.labels[cell]] >= shortest:
			_out[cell] = before[cell].lerp(_line_color(cell), strength)
		elif soft[cell]:
			_out[cell] = before[cell].lerp(_soft_color(cell), strength)
		elif _tone[cell] < _tones - 1 and _is_step_rim(cell, steps, frame.pixel_size):
			_out[cell] = before[cell].lerp(_ramps[_zone[cell]][_tone[cell] + 2], strength)


## Take inner lines off small patches of color that would lose too much of it, except where the
## patch lies clearly behind its neighbour.
func _uncover_small_patches(line: PackedInt32Array, soft: PackedByteArray) -> void:
	var patches := _color_patches()
	var covered := PackedInt32Array()
	covered.resize(patches.sizes.size())
	for cell in _cells: if line[cell] > 0 or soft[cell]: covered[patches.labels[cell]] += 1
	for cell in _cells:
		var area: int = patches.sizes[patches.labels[cell]]
		if area > SMALL_PATCH or covered[patches.labels[cell]] <= area * (1.0 - SMALL_PATCH_FREE): continue
		if _is_behind(cell): continue
		line[cell] = -1
		soft[cell] = 0


## Areas of one color family, see PixelOps.label().
func _color_patches() -> Dictionary:
	var ids := PackedInt32Array()
	ids.resize(_mask.size())
	ids.fill(-1)
	for cell in _cells: ids[cell] = _family[_zone[cell]]
	return PixelOps.label(ids, _w, false)


## True when a neighbour is clearly nearer to the viewer.
func _is_behind(cell: int) -> bool:
	for offset in _around: if _mask[cell + offset] and _depth[cell] - _depth[cell + offset] > STRONG_STEP: return true
	return false


## One soft line between neighbouring fingers instead of the full one.
func _between_fingers(line: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_mask.size())
	if not humanoid or _size < BIG_FROM: return out
	for cell in _cells:
		if not _is_finger(_part[cell]): continue
		for offset: int in [-1, -_w]:
			if _mask[cell + offset] and _is_other_finger(_part[cell], _part[cell + offset]): out[cell] = 1
		for offset in _around:
			if _mask[cell + offset] and _is_other_finger(_part[cell], _part[cell + offset]): line[cell] = -1
	return out


## True for the part of a finger.
static func _is_finger(part: int) -> bool:
	return part >= ModelAnalysis.FIRST_FINGER and part <= ModelAnalysis.LAST_FINGER


## True for two different fingers of one hand.
static func _is_other_finger(a: int, b: int) -> bool:
	return a != b and _is_finger(a) and _is_finger(b) and (a - ModelAnalysis.FIRST_FINGER) / 5 == (b - ModelAnalysis.FIRST_FINGER) / 5


## Color of a full inner line.
func _line_color(cell: int) -> Vector3:
	return INK if _settings.color_mode == ArtistSettings.ColorMode.BLACK else _ramps[_zone[cell]][0]


## Color of a weak level change: a darker tone that always differs from its surroundings.
func _soft_color(cell: int) -> Vector3:
	var ramp := _ramps[_zone[cell]]
	var color := ramp[maxi(_tone[cell] - 1, 0)]
	color.x = maxf(minf(color.x, ramp[_tone[cell] + 1].x - 0.085), 0.10)
	return color


## True for the near side of a step, which gets a thin light edge.
func _is_step_rim(cell: int, steps: PackedByteArray, pixel: float) -> bool:
	for offset in _around:
		if steps[cell + offset] and _depth[cell + offset] - _depth[cell] > 0.8 * pixel: return true
	return false


## Lines on the far side of strong depth steps and, in ALL mode, between parts and contrasting zones.
func _mark_overlaps(line: PackedInt32Array) -> void:
	var all := _inner == ArtistSettings.Inner.ALL
	var strong := STRONG_STEP if _size > MARKS_FROM else 0.1
	for cell in _cells:
		for offset in _around:
			var next := cell + offset
			if not _mask[next] or (_head[cell] and _head[next] and not _is_mask): continue # nothing across a face
			var jump := _depth[cell] - _depth[next]
			var other_part := _part[next] != _part[cell]
			var other_zone := _zone[next] != _zone[cell]
			if jump > strong and (other_part or other_zone or jump > strong * 1.6): line[cell] = 1
			elif all and other_part and jump > PART_STEP: line[cell] = 1
			elif all and _size >= FOLDS_FROM and not other_part and other_zone and _zones[_zone[next]].x - _zones[_zone[cell]].x > 0.10 + 0.12 * _detail: line[cell] = 1


## True for the cells of a face that get no marks and no level lines: the whole head when it is
## drawn in a simple way, only its skin and beard when its real features are drawn, nothing on a mask.
func _is_calm(cell: int) -> bool:
	return _head[cell] == 1 and not _is_mask and (not _keep_features or _zone[cell] == _skin or _zone[cell] == _beard)


## True when level lines may be drawn on a cell (hands and fingers have their own rule).
func _allows_level_lines(cell: int) -> bool:
	if _is_calm(cell): return false
	return not humanoid or not (_part[cell] == ModelAnalysis.Part.LEFT_HAND or _part[cell] == ModelAnalysis.Part.RIGHT_HAND or _is_finger(_part[cell]))


## Small depth jumps beyond the slope of the surface. Strong ones go to `line`, weak ones to
## `soft`; returns all of them.
func _find_steps(frame: ArtistFrame, line: PackedInt32Array, soft: PackedByteArray) -> PackedByteArray:
	var values := PackedFloat32Array()
	values.resize(_mask.size())
	for cell in _cells:
		if not _allows_level_lines(cell): continue
		var best := 0.0
		for offset in _around:
			if not _mask[cell + offset]: continue
			var slope := absf(_depth[cell - offset] - _depth[cell]) if _mask[cell - offset] else 0.0
			best = maxf(best, _depth[cell] - _depth[cell + offset] - 1.2 * slope)
		values[cell] = best
	var high := 1.5 * frame.pixel_size / _lines
	var steps := PixelOps.hysteresis(values, _w, high, high * 0.5, 4)
	_split_by_strength(steps, values, high, line, soft)
	return steps


## Concave creases, thinned to their crest.
func _find_folds(frame: ArtistFrame, line: PackedInt32Array, soft: PackedByteArray) -> void:
	var values := PackedFloat32Array()
	values.resize(_mask.size())
	for cell in _cells: values[cell] = frame.fold[_source[cell]]
	if _size < BIG_FROM: _add_light_valleys(frame, values)
	var crest := PackedFloat32Array()
	crest.resize(_mask.size())
	for cell in _cells:
		if not _allows_level_lines(cell): continue
		var v := values[cell]
		if (v >= values[cell - 1] and v > values[cell + 1]) or (v >= values[cell - _w] and v > values[cell + _w]): crest[cell] = v
	var folds := PixelOps.hysteresis(crest, _w, 0.26 / _lines, 0.13 / _lines, 4)
	_split_by_strength(folds, crest, 0.36 / _lines, line, soft)


## Creases narrower than the normals of a small frame can show: dark valleys of the light, one or
## two pixels wide. They only give soft lines.
func _add_light_valleys(frame: ArtistFrame, values: PackedFloat32Array) -> void:
	for cell in _cells:
		var light := frame.shade[_source[cell]]
		for offset: int in [1, _w, 2, _w * 2]:
			if not _mask[cell - offset] or not _mask[cell + offset] or _part[cell - offset] != _part[cell] or _part[cell + offset] != _part[cell]: continue
			var depth := minf(frame.shade[_source[cell - offset]], frame.shade[_source[cell + offset]]) - light
			values[cell] = maxf(values[cell], minf(depth * VALLEY_WEIGHT, 0.35 / _lines))


## Send found cells to the full line or to the weak one.
func _split_by_strength(found: PackedByteArray, values: PackedFloat32Array, limit: float, line: PackedInt32Array, soft: PackedByteArray) -> void:
	for cell in _cells:
		if not found[cell]: continue
		if values[cell] > limit: line[cell] = 1
		else: soft[cell] = 1


## Lines between areas of clearly different color, on the darker side, never over thin stripes.
func _mark_color_borders(line: PackedInt32Array) -> void:
	var solid := _solid_cells()
	var found := PackedInt32Array()
	found.resize(_mask.size())
	found.fill(-1)
	for cell in _cells:
		if not solid[cell] or not _allows_level_lines(cell): continue
		for offset in _around:
			if _mask[cell + offset] and _border[_zone[cell] * ZONE_STRIDE + _zone[cell + offset]]: found[cell] = 1
	_keep_small_patches(found)
	var areas := PixelOps.label(found, _w, true)
	for cell in _cells:
		if found[cell] > 0 and areas.sizes[areas.labels[cell]] >= 5: line[cell] = 1


## Remove the border from color patches that it would cover completely, like a gem on a belt.
func _keep_small_patches(found: PackedInt32Array) -> void:
	var patches := _color_patches()
	var inside := PackedInt32Array() # cells of each patch that stay free, except thin tips
	inside.resize(patches.sizes.size())
	for cell in _cells: if found[cell] < 0: inside[patches.labels[cell]] += 1
	for cell in _cells:
		var patch: int = patches.labels[cell]
		if found[cell] > 0 and inside[patch] < patches.sizes[patch] * (SMALL_PATCH_FREE if patches.sizes[patch] <= SMALL_PATCH else PATCH_FREE): found[cell] = -1


## Cells inside some 3x3 block of a single color family.
func _solid_cells() -> PackedByteArray:
	var solid := PackedByteArray()
	solid.resize(_mask.size())
	var block := PackedInt32Array([0, 1, -1, _w, -_w, _w + 1, _w - 1, 1 - _w, -1 - _w])
	for cell in _cells:
		var family := _family[_zone[cell]]
		var full := true
		for offset in block:
			if not _mask[cell + offset] or _family[_zone[cell + offset]] != family:
				full = false
				break
		if not full: continue
		for offset in block: solid[cell + offset] = 1
	return solid


## Group zones of similar hue: merge the two closest groups while every pair inside stays close.
static func _make_families(zones: PackedVector3Array) -> PackedInt32Array:
	const LIMIT := 0.12
	var scaled: Array[Vector3] = []
	for zone in zones: scaled.append(zone * Vector3(0.3, 1.3, 1.3))
	var groups: Array[PackedInt32Array] = []
	for i in zones.size(): groups.append(PackedInt32Array([i]))
	while true:
		var best := LIMIT
		var pair := Vector2i(-1, -1)
		for a in groups.size():
			for b in range(a + 1, groups.size()):
				var widest := 0.0
				for i in groups[a]:
					for j in groups[b]: widest = maxf(widest, scaled[i].distance_to(scaled[j]))
				if widest < best:
					best = widest
					pair = Vector2i(a, b)
		if pair.x < 0: break
		groups[pair.x].append_array(groups[pair.y])
		groups.remove_at(pair.y)
	var out := PackedInt32Array()
	out.resize(zones.size())
	for g in groups.size():
		for i in groups[g]: out[i] = g
	return out


## Fill the table of zone pairs that need a line, drawn on the first (darker) zone of the pair.
func _find_borders() -> void:
	_border.resize(ZONE_STRIDE * ZONE_STRIDE)
	if _lines <= 0.0: return
	for a in _zones.size():
		for b in _zones.size():
			if _family[a] == _family[b] or _zones[a].x > _zones[b].x: continue
			var d := _zones[b] - _zones[a]
			if Vector2(d.y, d.z).length() * 1.3 > 0.085 / _lines or d.x > 0.32 / _lines: _border[a * ZONE_STRIDE + b] = 1


## Write the figure and the outer line to the image.
func _write(image: Image) -> void:
	var known := {}
	for cell in _cells: _put(image, cell, _to_color(_out[cell], known))
	if not _settings.outer: return
	var reached := _mask.duplicate()
	var owner := PackedInt32Array() # figure cell each ring cell takes its color from
	owner.resize(_mask.size())
	var edge := _cells
	for cell in _cells: owner[cell] = cell
	for i in _settings.thickness:
		var grown := PackedInt32Array()
		for cell in edge:
			for offset in _around:
				var next := cell + offset
				if reached[next]: continue
				reached[next] = 1
				owner[next] = owner[cell]
				grown.append(next)
				_put(image, next, _ring_color(next, owner[next], known))
		edge = grown


## Color of an outer line cell next to the figure cell `from`.
func _ring_color(cell: int, from: int, known: Dictionary) -> Color:
	if _settings.color_mode == ArtistSettings.ColorMode.BLACK: return Color.BLACK
	if _settings.color_mode == ArtistSettings.ColorMode.CUSTOM: return Color(_settings.custom_color, 1.0)
	var ramp := _ramps[_zone[from]]
	var above_or_left := cell / _w <= from / _w and cell % _w <= from % _w
	if _settings.lit and above_or_left and _tone[from] == _tones - 1: return _to_color(ramp[1], known)
	return _to_color(Vector3(ramp[0].x * (1.0 - _settings.darkness / 3.0), ramp[0].y, ramp[0].z), known)


## sRGB color of an Oklab value, remembered because a frame uses few colors.
func _to_color(lab: Vector3, known: Dictionary) -> Color:
	if not known.has(lab): known[lab] = Oklab.to_srgb(lab)
	return known[lab]


## Set a pixel of the image from a cell, ignoring cells outside the frame.
func _put(image: Image, cell: int, color: Color) -> void:
	var at := Vector2i(cell % _w, cell / _w) + _origin
	if at.x < 0 or at.y < 0 or at.x >= _size or at.y >= _size: return
	image.set_pixelv(at, color)
