class_name FaceStrokes
extends RefCounted
## Draws the eyes, brows and mouth of one frame over the finished head, on the cropped grid of
## PixelArtist. Small sizes get minimal marks at the right place; with enough room the features
## come from the texture of the model and nothing is invented.

enum { NONE, EYE, BROW, MOUTH } ## Values of `drawn`.

const EYE_DARK := Vector3(0.20, 0.012, 0.008)
const EYE_LOW := Vector3(0.34, 0.045, 0.04) ## Second row of an eye from 96 px up.
const EYE_WHITE := Vector3(0.93, 0.0, 0.012)
const MOUTH_COLOR := Vector3(0.42, 0.075, 0.045)
const COVER_DEPTH := 0.05 ## Another part this much nearer than the eye hides it.
const ROW_64 := 64
const ROW_96 := 96
const TALL_EYE := 1.3 ## Eye width in pixels from which an eye is two pixels high.
const WHITE_EYE := 1.7 ## ...and from which the near eye shows white.
const SHARPNESS := 0.7
const SOFT_REACH := 4
const SOFT_SIGMA := 1.3
const FEATURE_WEIGHTS := Vector3(1.0, 1.6, 1.6)
const PLAIN_EYE := 0.05 ## Color distance from the skin below which nothing is drawn.
const PLAIN_MOUTH := 0.03
const OTHER_HUE := 0.08 ## On a mask, a feature color this far in hue from the texture is not used.
const TYPICAL_EYE := 4.6 ## Eye width the pixel margins of the real features were tuned for.

var drawn := PackedByteArray() ## Per cell: what was drawn there.
var out := PackedVector3Array() ## Colors of the cells.

var _width := 0
var _origin := Vector2i.ZERO
var _mask: PackedByteArray
var _head: PackedByteArray
var _source: PackedInt32Array
var _skin_ramp: PackedVector3Array
var _hair_line := EYE_DARK
var _is_mask := false ## The face being drawn is a rigid mask, see FacePoints.has_wide_eyes.
var _look: FaceLook


## `mask` and `head` tell the cells of the figure and of its head, `source` the frame index of a cell.
func _init(width: int, origin: Vector2i, mask: PackedByteArray, head: PackedByteArray, source: PackedInt32Array, skin_ramp: PackedVector3Array, hair_line: Vector3, look: FaceLook) -> void:
	_width = width
	_origin = origin
	_mask = mask
	_head = head
	_source = source
	_skin_ramp = skin_ramp
	_hair_line = hair_line
	_look = look


## Draw the face over `colors`; the result is in `out` and `drawn`. `tones` = tone of every cell.
func draw(frame: ArtistFrame, face: Dictionary, colors: PackedVector3Array, tones: PackedInt32Array) -> void:
	out = colors
	drawn = PackedByteArray()
	drawn.resize(_mask.size())
	var eyes: Array = face.eyes.filter(func(eye: String) -> bool: return not _is_covered(frame, face["eye_" + eye]))
	if face.real: _draw_real(frame, face, eyes, tones)
	else: _draw_small(frame, face, eyes)


## Cell of a pixel position, -1 outside the grid.
func _cell(x: int, y: int) -> int:
	var at := Vector2i(x, y) - _origin
	if at.x < 0 or at.y < 0 or at.x >= _width or at.y * _width + at.x >= _mask.size(): return -1
	return at.y * _width + at.x


## True when a pixel belongs to the head.
func _is_head(x: int, y: int) -> bool:
	var cell := _cell(x, y)
	return cell >= 0 and _mask[cell] == 1 and _head[cell] == 1


## True when another body part is in front of a point of the face.
func _is_covered(frame: ArtistFrame, point: Vector3) -> bool:
	var cell := _cell(floori(point.x), floori(point.y))
	if cell < 0 or _mask[cell] == 0 or _head[cell] == 1: return false
	return frame.depth[_source[cell]] < point.z - COVER_DEPTH


## Color a pixel of the head.
func _put(x: int, y: int, color: Vector3, kind: int) -> void:
	if not _is_head(x, y): return
	var cell := _cell(x, y)
	out[cell] = color
	drawn[cell] = kind


## Minimal marks: one or two dark pixels per eye, brows, mouth.
func _draw_small(frame: ArtistFrame, face: Dictionary, eyes: Array) -> void:
	var size := frame.size
	var side := 1 if face.near == "b" else -1
	var near_eye: Vector3 = face["eye_" + face.near]
	var wanted := Vector2i(floori(near_eye.x), floori(near_eye.y))
	var place := _place_eyes(wanted, side, face.gap, eyes.has(face.near), eyes.has(face.far))
	var near_x := place.x
	var y := place.y
	var far_x: int = near_x - side * face.gap
	var columns := {}
	if eyes.has(face.near): columns[face.near] = near_x
	if eyes.has(face.far): columns[face.far] = far_x
	var skin := _skin_ramp[mini(2, _skin_ramp.size() - 1)]
	var height := 1 if size < ROW_64 or face.near_width < TALL_EYE else 2
	for eye: String in columns:
		var x: int = columns[eye]
		for dx: int in ([-1, 1] if size < ROW_96 else []): # fringe or outline must not merge with the eye
			if not columns.values().has(x + dx): _put(x + dx, y, skin, NONE)
		_put(x, y - 1, skin, NONE)
	for eye: String in columns:
		_put(columns[eye], y, EYE_DARK, EYE)
		if height == 2: _put(columns[eye], y + 1, EYE_DARK if size < ROW_96 else EYE_LOW, EYE)
	if size >= ROW_96 and columns.has(face.near) and face.near_width > WHITE_EYE and face.gap > 2:
		for row in height: _put(near_x + side, y + row, EYE_WHITE, EYE)
	if size < ROW_64: return
	var brow_y := y - (1 if size < ROW_96 else 2)
	if columns.has(face.near):
		for i in (2 if size < ROW_96 else 3): _put(near_x + side * i, brow_y, _hair_line, BROW)
	if columns.has(face.far) and size >= ROW_96: _put(far_x, brow_y, _hair_line, BROW)
	if size < ROW_96 or not face.has_mouth or eyes.is_empty(): return
	var from := minf(face.mouth0.x, face.mouth1.x)
	var to := maxf(face.mouth0.x, face.mouth1.x)
	for x in range(ceili(from), floori(to) + 1): _put(x, roundi((face.mouth0.y + face.mouth1.y) * 0.5), MOUTH_COLOR, MOUTH)


## Nearest place of the near eye where every eye is on the head and the far one has a pixel of
## skin before the outline: the pair moves, an eye is never dropped.
func _place_eyes(wanted: Vector2i, side: int, gap: int, has_near: bool, has_far: bool) -> Vector2i:
	var best := wanted
	var lowest := INF
	for dy: int in [0, 1, -1]:
		for step: int in [0, 1, -1, 2, -2]:
			var at := wanted + Vector2i(step * side, dy)
			var far_x := at.x - side * gap
			var cost := absi(step) + 3.0 * absi(dy)
			if has_near and not _is_head(at.x, at.y): cost += 100.0
			if has_far and not _is_head(far_x, at.y): cost += 100.0
			if has_far and not _is_head(far_x - side, at.y): cost += 10.0
			if cost >= lowest: continue
			lowest = cost
			best = at
	return best


## The features of the model's texture: sharpened towards dark, reduced to a few face colors.
func _draw_real(frame: ArtistFrame, face: Dictionary, eyes: Array, tones: PackedInt32Array) -> void:
	var unit: float = maxf(face.width / TYPICAL_EYE, 1.0)
	_is_mask = face.mask
	var white := _look.eyes[0]
	for color in _look.eyes: if color.x > white.x: white = color
	for eye: String in eyes:
		var box := Rect2(face["eye_%s0" % eye].x, face["eye_%s0" % eye].y, 0.0, 0.0)
		for key: String in ["eye_%s1", "brow_%s0", "brow_%s1"]: box = box.expand(_flat(face[key % eye]))
		var low := maxf(face["eye_%s0" % eye].y, face["eye_%s1" % eye].y)
		box = box.expand(Vector2(box.position.x, low)).grow_individual(1.2 * unit, 1.6 * unit, 1.2 * unit, 2.2 * unit)
		box.end.y = low + 2.2 * unit
		var brow_end: float = (face["eye_" + eye].y + maxf(face["brow_%s0" % eye].y, face["brow_%s1" % eye].y)) * 0.5
		var brow := Rect2(box.position, Vector2(box.size.x, brow_end - box.position.y))
		var below := Rect2(box.position.x, brow_end, box.size.x, box.end.y - brow_end)
		_snap_box(frame, brow, _look.eyes, PLAIN_EYE, BROW, tones)
		_snap_box(frame, below, _look.eyes, PLAIN_EYE, EYE, tones)
		var opening := Rect2(_flat(face["eye_%s0" % eye]), Vector2.ZERO).expand(_flat(face["eye_%s1" % eye]))
		var middle: float = face["eye_" + eye].y
		opening = Rect2(opening.position.x - 0.3, middle - 1.6 * unit, opening.size.x + 0.6, 3.2 * unit)
		_keep_white(frame, opening, white, tones)
	if eyes.is_empty(): return
	var lips := Rect2(_flat(face.mouth0), Vector2.ZERO).expand(_flat(face.mouth1)).grow_individual(0.6 * unit, 1.6 * unit, 0.6 * unit, 2.0 * unit)
	_snap_box(frame, lips, _look.mouth, PLAIN_MOUTH, MOUTH, tones)


## Pixel position of a projected point.
static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.y)


## Cells of the head whose center lies in a box.
func _cells_in(box: Rect2) -> PackedInt32Array:
	var cells := PackedInt32Array()
	for y in range(ceili(box.position.y - 0.5), ceili(box.end.y - 0.5)):
		for x in range(ceili(box.position.x - 0.5), ceili(box.end.x - 0.5)):
			if _is_head(x, y): cells.append(_cell(x, y))
	return cells


## Draw the texture inside a box with the colors of a small palette, leaving plain skin alone.
func _snap_box(frame: ArtistFrame, box: Rect2, palette: PackedVector3Array, plain: float, kind: int, tones: PackedInt32Array) -> void:
	if palette.is_empty(): return
	for cell in _cells_in(box):
		var color := _sharpened(frame, cell)
		if ((color - _look.skin) * FEATURE_WEIGHTS).length() < plain: continue
		var best := palette[0]
		for wanted in palette:
			if ((color - wanted) * FEATURE_WEIGHTS).length_squared() < ((color - best) * FEATURE_WEIGHTS).length_squared(): best = wanted
		if ((best - _look.skin) * FEATURE_WEIGHTS).length() < plain: continue
		if _is_mask and _hue_distance(best, frame.color[_source[cell]]) > OTHER_HUE: continue
		out[cell] = _lit(best, tones[cell])
		drawn[cell] = kind


## Distance of two colors without their lightness.
static func _hue_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.y - b.y, a.z - b.z).length()


## Eye white: clearly less colored than the skin and not darker, inside the eye opening.
func _keep_white(frame: ArtistFrame, opening: Rect2, white: Vector3, tones: PackedInt32Array) -> void:
	var skin_chroma := Vector2(_look.skin.y, _look.skin.z).length()
	if white.x < _look.skin.x: return
	for cell in _cells_in(opening):
		var color := frame.color[_source[cell]]
		if Vector2(color.y, color.z).length() >= 0.62 * skin_chroma or color.x <= _look.skin.x - 0.17: continue
		out[cell] = _lit(white, tones[cell])
		drawn[cell] = EYE


## A feature color with the same light as the skin around it.
func _lit(color: Vector3, tone: int) -> Vector3:
	var light := clampf(_skin_ramp[tone + 1].x / maxf(_look.skin.x, 0.05), 0.82, 1.06)
	return Vector3(minf(color.x * light, 0.98), color.y, color.z)


## Texture color of a cell minus its soft surroundings, never lighter than skin or itself.
func _sharpened(frame: ArtistFrame, cell: int) -> Vector3:
	var own := frame.color[_source[cell]]
	var sum := Vector3.ZERO
	var total := 0.0
	for dy in range(-SOFT_REACH, SOFT_REACH + 1):
		for dx in range(-SOFT_REACH, SOFT_REACH + 1):
			var next := cell + dy * _width + dx
			if next < 0 or next >= _mask.size() or _mask[next] == 0: continue
			var weight := exp(-0.5 * (dx * dx + dy * dy) / (SOFT_SIGMA * SOFT_SIGMA))
			sum += frame.color[_source[next]] * weight
			total += weight
	var sharp := own + SHARPNESS * (own - sum / total)
	sharp.x = minf(sharp.x, maxf(own.x, _look.skin.x))
	return sharp
