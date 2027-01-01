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
const KEPT_SHARE := 0.15 ## Zones that cover more of the head than this stay: helmet, hat, mask.
const SKIN_WEIGHTS := Vector3(0.6, 1.5, 1.5)

var skin := Vector3.ZERO
var head := PackedVector3Array() ## Samples of the whole head.
var above := PackedVector3Array() ## Samples above the brows.
var eyes := PackedVector3Array() ## Small palette of eyes and brows.
var mouth := PackedVector3Array()


## Read the colors of a face. Null when the points do not lie on the model.
static func from_view(view: FaceView, points: FacePoints) -> FaceLook:
	var at := {}
	for key in FacePoints.NAMES: at[key] = view.pixel_of(points.get(key))
	var apart: float = at.eye_a.distance_to(at.eye_b)
	var nose: Vector2 = (at.eye_a + at.eye_b + at.mouth0 + at.mouth1) / 4.0
	if apart < 2.0 or not view.is_covered(nose): return null
	var out := FaceLook.new()
	out.skin = _skin_color(view, nose, at.eye_b - at.eye_a)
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
	return null if out.head.is_empty() or out.eyes.is_empty() else out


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


## Zone to draw on a head instead of each zone: small ones become skin or hair.
func zone_map(zones: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var found := _shares(head, zones)
	var own_skin := skin_zone(zones)
	var hair := hair_zone(zones)
	for i in zones.size():
		if _skin_distance(zones[i]) < SKIN_LIKE: out.append(own_skin)
		elif found[i] >= KEPT_SHARE: out.append(i)
		elif hair >= 0 and zones[i].distance_to(zones[hair]) < zones[i].distance_to(zones[own_skin]): out.append(hair)
		else: out.append(own_skin)
	return out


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
