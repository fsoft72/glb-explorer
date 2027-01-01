class_name FaceLook
extends RefCounted
## Colors of a face (Oklab), read once per model from its front view, so every frame and every
## size uses the same ones.

const EYE_COLORS := 9
const MOUTH_COLORS := 5
const SAMPLES_ACROSS := 12.0 ## Color samples over the distance between the eyes.
const RARE_SHARE := 0.992 ## The next color of a small palette starts from the farthest 0.8%.
const REFINE_ROUNDS := 15
const SKIN_LIKE := 0.06
const HAIR_LIKE := 0.15 ## Zones farther than this from the hair (weighted) are not hair.
const BEARD_DARKER := 0.05 ## Lightness below the skin that counts as stubble.
const BEARD_SHARE := 0.35
const BEARD_SPREAD := 0.025
const BEARD_CONTRAST := 1.25 ## The drawn beard differs from the skin a bit more than the texture does.
const WIDE_EYES := 1.25 ## Eyes up to this much wider than human ones count as human.
const WIDEST_EYES := 1.9
const EYE_LIKE := 0.10 ## Color distance from the skin that belongs to an eye.
const KEPT_SHARE := 0.15 ## Zones that cover more of the head than this stay: helmet, hat, mask.
const SKIN_WEIGHTS := Vector3(0.6, 1.5, 1.5)

var skin := Vector3.ZERO
var head := PackedVector3Array() ## Samples of the whole head.
var above := PackedVector3Array() ## Samples above the brows.
var eyes := PackedVector3Array() ## Small palette of eyes and brows.
var mouth := PackedVector3Array()
var eye_scale := 1.0 ## Width of the eyes compared to human ones, for FacePoints.with_eyes().
var has_beard := false
var beard := Vector3.ZERO ## Color of the beard or stubble.


## Read the colors of a face. Null when the points do not lie on the model.
static func from_view(view: FaceView, points: FacePoints) -> FaceLook:
	var at := {}
	for key in FacePoints.NAMES: at[key] = view.pixel_of(points.get(key))
	var apart: float = at.eye_a.distance_to(at.eye_b)
	var nose: Vector2 = (at.eye_a + at.eye_b + at.mouth0 + at.mouth1) / 4.0
	if apart < 2.0 or not view.is_covered(nose): return null
	var out := FaceLook.new()
	out.skin = _skin_color(view, nose, at.eye_b - at.eye_a)
	out.eye_scale = out._measure_eyes(view, at, apart)
	for key: String in ["eye_a0", "eye_a1", "eye_b0", "eye_b1"]: at[key] = view.pixel_of(points.with_eyes(out.eye_scale).get(key))
	var step := maxf(apart / SAMPLES_ACROSS, 1.0)
	var reach := int(step * 0.5)
	var brows := minf(minf(at.brow_a0.y, at.brow_a1.y), minf(at.brow_b0.y, at.brow_b1.y))
	var center: Vector2 = (at.eye_a + at.eye_b) * 0.5
	var wide := apart * FacePoints.HEAD_RADIUS
	var y := center.y - wide
	while y < center.y + wide:
		var x := center.x - wide
		while x < center.x + wide:
			var p := Vector2(x, y)
			x += step
			if p.distance_to(center) > wide or not view.is_covered(p): continue
			if view.has_head_part and view.part_at(p) != ModelAnalysis.Part.HEAD: continue
			var color := view.color_at(p, reach)
			out.head.append(color)
			if y < brows: out.above.append(color)
		y += step
	var eye_samples := _box_samples(view, [at.eye_a0, at.eye_a1, at.brow_a0, at.brow_a1], apart)
	eye_samples.append_array(_box_samples(view, [at.eye_b0, at.eye_b1, at.brow_b0, at.brow_b1], apart))
	out.eyes = small_palette(eye_samples, EYE_COLORS)
	out.mouth = small_palette(_box_samples(view, [at.mouth0, at.mouth1], apart), MOUTH_COLORS)
	if out.head.is_empty() or out.eyes.is_empty(): return null
	out._find_beard(view, at, apart)
	return out


## Width of the eyes in the picture, 1.0 = human. Masks and robots can have much wider ones.
func _measure_eyes(view: FaceView, at: Dictionary, apart: float) -> float:
	var across: Vector2 = (at.eye_b - at.eye_a) / apart
	var total := 0.0
	for eye: String in ["eye_a", "eye_b"]:
		var outward := -across if eye == "eye_a" else across
		total += _eye_reach(view, at[eye], outward, apart, 0.7) + _eye_reach(view, at[eye], -outward, apart, 0.5)
	var scale := total * 0.5 / (FacePoints.EYE_HALF * 2.0)
	return minf(scale, WIDEST_EYES) if scale > WIDE_EYES else 1.0


## Distance (in eye distances) from an eye center to where the skin starts, at most `limit`.
func _eye_reach(view: FaceView, center: Vector2, direction: Vector2, apart: float, limit: float) -> float:
	var found := 0.0
	var offset := 0.0
	while offset <= limit and offset - found < 0.1:
		var place := center + direction * offset * apart
		if not view.is_covered(place): break
		if ((view.color_at(place, maxi(int(apart * 0.015), 1)) - skin) * SKIN_WEIGHTS).length() > EYE_LIKE: found = offset
		offset += 0.02
	return found


## Look for stubble: a good share of the jaw and the upper lip darker than the skin, all of one hue.
func _find_beard(view: FaceView, at: Dictionary, apart: float) -> void:
	var mouth_middle: Vector2 = (at.mouth0 + at.mouth1) * 0.5
	var across: Vector2 = (at.eye_b - at.eye_a) / apart
	var down: Vector2 = (mouth_middle - (at.eye_a + at.eye_b) * 0.5).normalized()
	var dark := PackedVector3Array()
	var count := 0
	for row in range(-2, 7):
		for column in range(-6, 7):
			var place: Vector2 = mouth_middle + (down * row * 0.1 + across * column * 0.1) * apart
			if absi(column) < 4 and absi(row) <= 1 or not view.is_covered(place): continue # lips
			if view.has_head_part and view.part_at(place) != ModelAnalysis.Part.HEAD: continue
			count += 1
			var color := view.color_at(place, maxi(int(apart * 0.03), 1))
			if color.x < skin.x - BEARD_DARKER: dark.append(color)
	if count == 0 or dark.size() < count * BEARD_SHARE: return
	var middle := _median(dark)
	var spread := 0.0
	for color in dark: spread += Vector2(color.y - middle.y, color.z - middle.z).length() / dark.size()
	if spread > BEARD_SPREAD: return # paint or shadows of several colors
	has_beard = true
	beard = middle


## Zone that is the skin: the nearest to the skin color.
func skin_zone(zones: PackedVector3Array) -> int:
	var best := 0
	for i in zones.size(): if _skin_distance(zones[i]) < _skin_distance(zones[best]): best = i
	return best


## Zone that is the hair: the main one above the brows that is not skin. -1 when there is none.
func hair_zone(zones: PackedVector3Array) -> int:
	var found := _shares(above, zones)
	var own_skin := skin_zone(zones)
	var best := -1
	for i in zones.size():
		if i == own_skin or _skin_distance(zones[i]) < SKIN_LIKE or found[i] <= 0.0: continue
		if best < 0 or found[i] > found[best]: best = i
	return best


## Color the beard is drawn with.
func beard_zone() -> Vector3:
	return skin + (beard - skin) * BEARD_CONTRAST


## Zone to draw on a head instead of each zone: small ones become skin or hair.
func zone_map(zones: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var found := _shares(head, zones)
	var own_skin := skin_zone(zones)
	var hair := hair_zone(zones)
	for i in zones.size():
		if _skin_distance(zones[i]) < SKIN_LIKE: out.append(own_skin)
		elif found[i] >= KEPT_SHARE: out.append(i)
		elif hair >= 0 and _hue_distance(zones[i], zones[hair]) < minf(_hue_distance(zones[i], zones[own_skin]), HAIR_LIKE): out.append(hair)
		else: out.append(own_skin)
	return out


## Color distance in which hue counts more than lightness.
static func _hue_distance(a: Vector3, b: Vector3) -> float:
	return ((a - b) * ModelAnalysis.COLOR_WEIGHTS).length()


## A few colors that cover all samples, the rare ones included (farthest samples, then k-means).
static func small_palette(samples: PackedVector3Array, count: int) -> PackedVector3Array:
	if samples.is_empty(): return samples
	var centers := PackedVector3Array([_median(samples)])
	while centers.size() < count:
		var order: Array[Vector2] = [] # (distance, index)
		for i in samples.size(): order.append(Vector2(samples[i].distance_squared_to(centers[ModelAnalysis.nearest_center(samples[i], centers)]), i))
		order.sort()
		if order[-1].x < 0.0004: break # nothing visibly different is left
		var far := PackedVector3Array()
		for i in range(mini(int(samples.size() * RARE_SHARE), samples.size() - 1), samples.size()): far.append(samples[int(order[i].y)])
		centers.append(_median(far))
	for round_index in REFINE_ROUNDS:
		var sums := PackedVector3Array()
		var counts := PackedInt32Array()
		sums.resize(centers.size())
		counts.resize(centers.size())
		for sample in samples:
			var c := ModelAnalysis.nearest_center(sample, centers)
			sums[c] += sample
			counts[c] += 1
		for c in centers.size(): if counts[c] > 0: centers[c] = sums[c] / counts[c]
	return centers


## Median color of the nose and both cheeks.
static func _skin_color(view: FaceView, nose: Vector2, across: Vector2) -> Vector3:
	var samples := PackedVector3Array()
	var reach := maxi(int(across.length() * 0.04), 1)
	for side: float in [-0.4, 0.0, 0.4]:
		for down: float in [-0.1, 0.0, 0.1]:
			var at := nose + across * side + across.orthogonal() * -down
			if view.is_covered(at): samples.append(view.color_at(at, reach))
	return _median(samples)


## Colors in the box around some pixels, in steps of about a quarter of a 256 px sprite's pixel.
static func _box_samples(view: FaceView, pixels: Array, apart: float) -> PackedVector3Array:
	var box := Rect2(pixels[0], Vector2.ZERO)
	for pixel: Vector2 in pixels: box = box.expand(pixel)
	box = box.grow_individual(apart * 0.1, apart * 0.12, apart * 0.1, apart * 0.2)
	var step := maxf(apart / (SAMPLES_ACROSS * 2.5), 1.0)
	var out := PackedVector3Array()
	var y := box.position.y
	while y < box.end.y:
		var x := box.position.x
		while x < box.end.x:
			if view.is_covered(Vector2(x, y)): out.append(view.color_at(Vector2(x, y), int(step * 0.5)))
			x += step
		y += step
	return out


## Median of every channel.
static func _median(samples: PackedVector3Array) -> Vector3:
	var out := Vector3.ZERO
	for axis in 3:
		var values := PackedFloat32Array()
		for sample in samples: values.append(sample[axis])
		values.sort()
		out[axis] = values[values.size() / 2]
	return out


## Share of the samples that belong to each zone.
static func _shares(samples: PackedVector3Array, zones: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(zones.size())
	var weighted := PackedVector3Array()
	for zone in zones: weighted.append(zone * ModelAnalysis.COLOR_WEIGHTS)
	for sample in samples: out[ModelAnalysis.nearest_center(sample * ModelAnalysis.COLOR_WEIGHTS, weighted)] += 1.0 / samples.size()
	return out


## Distance of a color from the skin.
func _skin_distance(color: Vector3) -> float:
	return ((color - skin) * SKIN_WEIGHTS).length()
