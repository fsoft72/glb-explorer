class_name FaceFinder
extends RefCounted
## Finds the eyes and the mouth on a front view: the best pair of spots that differ from the
## skin around them, mirror each other, and have brows above and a mouth below. Best effort:
## the result has a confidence and the user can always correct it.

const ENOUGH := 0.6 ## Confidence from which a result is used.
const GRID := 128 ## The picture is averaged to this many cells per side.
const MIN_APART := 11.0 ## Distance between the eyes, in cells.
const MAX_APART := 52.0
const APART_STEP := 1.13
const APART_SHARE := Vector2(0.25, 0.60) ## Eye distance as a share of the head's width at the eyes.
const FOREHEAD := Vector2(0.8, 2.75) ## Height of the figure above the eyes, in units of the eye distance.
const OFF_CENTER := 0.16 ## The eyes sit around the middle of the head, in shares of its width.
const EYE_BOX := Vector2(0.20, 0.12) ## Half size of the tested areas, in units of the eye distance.
const SKIN_BOX := Vector2(0.10, 0.10)
const MOUTH_BOX := Vector2(0.26, 0.14)
const MOUTH_ROWS: Array[float] = [0.95, 1.1, 1.25]
const BROW_ROW := -0.32
const FULL_CONTRAST := 0.20 ## Score that gives full confidence: real faces reach 0.18 to 0.45, other shapes stay below 0.10.
const SKIN_NOISE := 1.1 ## How much uneven skin counts against a candidate.
const MIRROR_FROM := 0.20 ## Mirror likeness that counts as nothing...
const MIRROR_FULL := 0.50 ## ...and as certain.

var _sums: Array[PackedFloat64Array] = [] ## Running sums of L, a, b, squared length and coverage.
var _cells := PackedVector3Array()
var _covered := PackedByteArray()
var _from := PackedInt32Array() ## First and last column of the covered stretch each cell belongs to.
var _to := PackedInt32Array()
var _top := PackedInt32Array() ## First covered row of every column.


## Find a face in a front view. Returns { points: FacePoints or null, confidence: 0..1 }.
static func detect(view: FaceView) -> Dictionary:
	return FaceFinder.new()._detect(view)


## The search: every place and size on a coarse grid, then a finer look at the best one.
func _detect(view: FaceView) -> Dictionary:
	_read(view)
	var best := { "score": 0.0 }
	var apart := MIN_APART
	while apart <= MAX_APART:
		var step := maxf(apart * 0.08, 1.0)
		var y := apart * 0.3
		while y < GRID - apart * 0.9:
			var x := apart
			while x < GRID - apart:
				var score := _score(Vector2(x, y), apart) if _fits_head(x, y, apart) else 0.0
				if score > best.score: best = { "score": score, "middle": Vector2(x, y), "apart": apart }
				x += step
			y += step
		apart *= APART_STEP
	if best.score <= 0.0: return { "points": null, "confidence": 0.0 }
	var middle: Vector2 = best.middle
	apart = best.apart
	var spots := _find_eyes(middle, apart)
	if _is_pattern(spots): return { "points": null, "confidence": 0.0 }
	var mirror := _mirror_likeness((spots[0] + spots[1]) * 0.5, apart)
	var confidence := clampf(best.score / FULL_CONTRAST, 0.0, 1.0) * clampf((mirror - MIRROR_FROM) / (MIRROR_FULL - MIRROR_FROM), 0.0, 1.0)
	return { "points": _make_points(view, spots, apart), "confidence": confidence }


## Average the picture to the grid and build the running sums.
func _read(view: FaceView) -> void:
	var small := Image.create_from_data(view.size, view.size, false, Image.FORMAT_RGBA8, view.color.get_data())
	small.resize(GRID, GRID, Image.INTERPOLATE_TRILINEAR)
	_cells.resize(GRID * GRID)
	_covered.resize(GRID * GRID)
	for i in 5:
		var sums := PackedFloat64Array()
		sums.resize((GRID + 1) * (GRID + 1))
		_sums.append(sums)
	for y in GRID:
		for x in GRID:
			var c := small.get_pixel(x, y)
			var i := y * GRID + x
			_covered[i] = int(c.a > 0.98)
			var lab := Vector3.ZERO
			if _covered[i]: lab = Oklab.from_srgb(Color((c.r8 - 64) / FaceView.LEVELS, (c.g8 - 64) / FaceView.LEVELS, (c.b8 - 64) / FaceView.LEVELS).clamp())
			_cells[i] = lab
			var values := [lab.x, lab.y, lab.z, lab.length_squared(), float(_covered[i])]
			var at := (y + 1) * (GRID + 1) + x + 1
			for k in 5: _sums[k][at] = values[k] + _sums[k][at - 1] + _sums[k][at - GRID - 1] - _sums[k][at - GRID - 2]
	_top.resize(GRID)
	_top.fill(GRID)
	for i in range(GRID * GRID - 1, -1, -1): if _covered[i]: _top[i % GRID] = i / GRID
	_from.resize(GRID * GRID)
	_to.resize(GRID * GRID)
	for y in GRID:
		for x in GRID:
			var i := y * GRID + x
			_from[i] = _from[i - 1] if x > 0 and _covered[i - 1] else x
		for x in range(GRID - 1, -1, -1):
			var i := y * GRID + x
			_to[i] = _to[i + 1] if x < GRID - 1 and _covered[i + 1] else x


## True when eyes this far apart suit the head at this place: a stretch of the figure that ends
## inside the picture on both sides.
func _fits_head(x: float, y: float, apart: float) -> bool:
	var i := int(y) * GRID + int(x)
	if not _covered[i] or _from[i] <= 0 or _to[i] >= GRID - 1: return false
	var width := float(_to[i] - _from[i] + 1)
	if apart < width * APART_SHARE.x or apart > width * APART_SHARE.y: return false
	if absf(x - (_from[i] + _to[i]) * 0.5) > width * OFF_CENTER: return false
	var above := y - mini(_top[int(x - apart * 0.5)], _top[int(x + apart * 0.5)])
	return above > apart * FOREHEAD.x and above < apart * FOREHEAD.y


## Mean color (xyz) and mean squared length (w) of a box. w < 0 when the model does not fill it.
func _mean(center: Vector2, half: Vector2) -> Vector4:
	var x0 := roundi(center.x - half.x)
	var y0 := roundi(center.y - half.y)
	var x1 := maxi(roundi(center.x + half.x), x0 + 1)
	var y1 := maxi(roundi(center.y + half.y), y0 + 1)
	if x0 < 0 or y0 < 0 or x1 > GRID or y1 > GRID: return Vector4(0, 0, 0, -1)
	var a := y1 * (GRID + 1) + x1
	var b := y0 * (GRID + 1) + x1
	var c := y1 * (GRID + 1) + x0
	var d := y0 * (GRID + 1) + x0
	var area := float((x1 - x0) * (y1 - y0))
	if _sums[4][a] - _sums[4][b] - _sums[4][c] + _sums[4][d] < area - 0.5: return Vector4(0, 0, 0, -1)
	var out := Vector4.ZERO
	for k in 4: out[k] = (_sums[k][a] - _sums[k][b] - _sums[k][c] + _sums[k][d]) / area
	return out


## Root mean square difference between the colors of a box and one color.
static func _difference(box: Vector4, color: Vector3) -> float:
	return sqrt(maxf(box.w - 2.0 * color.dot(Vector3(box.x, box.y, box.z)) + color.length_squared(), 0.0))


## How much a place looks like a pair of eyes: contrast of the weaker eye beyond the unevenness
## of the skin, a bit more with brows and a mouth. Zero or less = no eyes.
func _score(middle: Vector2, apart: float) -> float:
	var skin: Array[Vector4] = []
	for place: Vector2 in [Vector2(0.0, 0.0), Vector2(-0.5, 0.5), Vector2(0.5, 0.5), Vector2(-0.9, 0.05), Vector2(0.9, 0.05), Vector2(-0.25, 0.42), Vector2(0.25, 0.42)]:
		var box := _mean(middle + place * apart, SKIN_BOX * apart)
		if box.w < 0.0: return 0.0
		skin.append(box)
	var tone := Vector3.ZERO
	for i in 3: tone += Vector3(skin[i].x, skin[i].y, skin[i].z) / 3.0
	var noise := 0.0
	var worst := 0.0
	for box in skin:
		var own := _difference(box, tone)
		noise += own / skin.size()
		worst = maxf(worst, own)
	var left := _mean(middle + Vector2(-0.5, 0.0) * apart, EYE_BOX * apart)
	var right := _mean(middle + Vector2(0.5, 0.0) * apart, EYE_BOX * apart)
	var eyes := minf(_difference(left, tone), _difference(right, tone))
	if eyes < worst: return 0.0
	var score := eyes - SKIN_NOISE * noise
	# Under the eyes comes the cheek; under a brow comes the eye.
	for side: float in [-0.5, 0.5]:
		score -= 0.35 * _difference(_mean(middle + Vector2(side, 0.3) * apart, Vector2(0.18, 0.06) * apart), tone)
		var brow := _mean(middle + Vector2(side, BROW_ROW) * apart, Vector2(0.2, 0.08) * apart)
		if brow.w >= 0.0: score += 0.12 * minf(_difference(brow, tone), 0.25)
	return score * (0.55 + 0.45 * _mouth(middle, apart, tone, noise))


## True when the spots repeat below the eyes with nothing in between: dots on cloth, buttons.
func _is_pattern(spots_found: Array[Vector2]) -> bool:
	var middle := (spots_found[0] + spots_found[1]) * 0.5
	var apart := spots_found[0].distance_to(spots_found[1])
	var bridge := _mean(middle, SKIN_BOX * apart)
	var tone := Vector3(bridge.x, bridge.y, bridge.z)
	var eyes := minf(_difference(_mean(spots_found[0], EYE_BOX * apart), tone), _difference(_mean(spots_found[1], EYE_BOX * apart), tone))
	for step in range(7, 14):
		var row := step * 0.1
		var left := _mean(middle + Vector2(-0.5, row) * apart, EYE_BOX * apart)
		var right := _mean(middle + Vector2(0.5, row) * apart, EYE_BOX * apart)
		var between := _mean(middle + Vector2(0.0, row) * apart, SKIN_BOX * apart)
		if left.w < 0.0 or right.w < 0.0 or between.w < 0.0: continue
		var spots := minf(_difference(left, tone), _difference(right, tone))
		if spots > eyes * 0.75 and _difference(between, tone) < spots * 0.4: return true
	return false


## 0..1: something like a mouth below the eyes, in the middle, that ends before the cheeks.
func _mouth(middle: Vector2, apart: float, tone: Vector3, noise: float) -> float:
	var best := 0.0
	for row in MOUTH_ROWS:
		var box := _mean(middle + Vector2(0.0, row) * apart, MOUTH_BOX * apart)
		if box.w < 0.0: continue
		best = maxf(best, _difference(box, tone) - noise)
	return clampf(best / 0.06, 0.0, 1.0)


## Likeness (-1..1) of the area around one eye and the mirrored area around the other.
func _mirror_likeness(middle: Vector2, apart: float) -> float:
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	var reach := maxi(roundi(apart * 0.4), 2)
	for dy in range(-reach, reach + 1):
		for dx in range(1, roundi(apart * 0.85)):
			var y := roundi(middle.y) + dy
			var a := Vector2i(roundi(middle.x) - dx, y)
			var b := Vector2i(roundi(middle.x) + dx, y)
			if y < 0 or y >= GRID or a.x < 0 or b.x >= GRID: continue
			left.append(_cells[a.y * GRID + a.x].x)
			right.append(_cells[b.y * GRID + b.x].x)
	return _correlation(left, right)


## Correlation of two rows of numbers.
static func _correlation(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	if a.is_empty(): return 0.0
	var mean_a := 0.0
	var mean_b := 0.0
	for i in a.size():
		mean_a += a[i] / a.size()
		mean_b += b[i] / b.size()
	var ab := 0.0
	var aa := 0.0
	var bb := 0.0
	for i in a.size():
		ab += (a[i] - mean_a) * (b[i] - mean_b)
		aa += (a[i] - mean_a) * (a[i] - mean_a)
		bb += (b[i] - mean_b) * (b[i] - mean_b)
	return ab / sqrt(aa * bb) if aa * bb > 0.0 else 0.0


## Exact centers of both eyes near a found pair.
func _find_eyes(middle: Vector2, apart: float) -> Array[Vector2]:
	var tone := _mean(middle, SKIN_BOX * apart)
	var skin := Vector3(tone.x, tone.y, tone.z)
	var spots: Array[Vector2] = []
	for side: float in [-0.5, 0.5]:
		var spot := middle + Vector2(side, 0.0) * apart
		for i in 3: spot = _center_of_difference(spot, EYE_BOX * 1.15 * apart, skin)
		spots.append(spot)
	return spots


## Eye and mouth places on the model. Null when they are not on the surface.
func _make_points(view: FaceView, eyes: Array[Vector2], apart: float) -> FacePoints:
	var spots: Array[Vector2] = eyes.duplicate()
	var middle := (spots[0] + spots[1]) * 0.5
	var cheeks := _mean(middle + Vector2(0.0, 0.45) * apart, Vector2(0.3, 0.08) * apart)
	var skin := Vector3(cheeks.x, cheeks.y, cheeks.z)
	var mouth_row := _find_mouth(middle, apart, skin)
	var has_mouth := mouth_row > 0.0
	if not has_mouth: mouth_row = FacePoints.MOUTH_DOWN
	for side: float in [-1.0, 1.0]: spots.append(middle + Vector2(side * FacePoints.MOUTH_HALF, mouth_row) * apart)
	var places: Array[Vector3] = []
	for spot in spots:
		var pixel := spot * view.size / GRID
		if not view.is_covered(pixel): return null
		places.append(view.point_at(pixel))
	var out := FacePoints.from_clicks(places[0], places[1], places[2], places[3], view.up())
	if out != null: out.has_mouth = has_mouth
	return out


## Row of the mouth below the eyes, in eye distances: the darkest or reddest short line with
## calmer skin under it. 0 when there is none.
func _find_mouth(middle: Vector2, apart: float, skin: Vector3) -> float:
	var best := 0.0
	var strongest := 0.06
	for step in range(85, 140, 3):
		var row := step / 100.0
		var box := _mean(middle + Vector2(0.0, row) * apart, Vector2(0.16, 0.03) * apart)
		var chin := _mean(middle + Vector2(0.0, row + 0.28) * apart, Vector2(0.16, 0.05) * apart)
		if box.w < 0.0 or chin.w < 0.0: continue
		var strength := _difference(box, skin) + 2.0 * (box.y - chin.y)
		if strength <= strongest or _difference(chin, skin) > strength: continue
		strongest = strength
		best = row
	return best


## Center of what differs from the skin in a box.
func _center_of_difference(center: Vector2, half: Vector2, skin: Vector3) -> Vector2:
	var sum := Vector2.ZERO
	var total := 0.0
	for y in range(maxi(floori(center.y - half.y), 0), mini(ceili(center.y + half.y), GRID)):
		for x in range(maxi(floori(center.x - half.x), 0), mini(ceili(center.x + half.x), GRID)):
			var weight := maxf(_cells[y * GRID + x].distance_to(skin) - 0.08, 0.0)
			sum += Vector2(x + 0.5, y + 0.5) * weight
			total += weight
	return sum / total if total > 0.0 else center
