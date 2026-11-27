class_name PaletteBuilder
extends RefCounted
## One shared palette for many frames. Usage: add_frame() for every frame, build(count),
## then apply() to every frame. Alpha becomes hard (opaque or fully transparent).
## Colors are bucketed to 5 bits per channel; every frame weighs the same. The palette favors
## DIFFERENT colors over frequent ones (a big gradient must not take all the slots).

const BUCKET_BITS := 5
const BUCKET_SHIFT := 8 - BUCKET_BITS
const BUCKET_COUNT := 1 << (BUCKET_BITS * 3)
const MIN_COLORS := 1
const MAX_COLORS := 256
const ALPHA_THRESHOLD := 128 ## Alpha byte at or above this counts as opaque.
const SEED_WEIGHT_EXPONENT := 0.25 ## Seeding score = distance^2 * weight^this: 0 = pure farthest point, 1 = pure frequency.
const DITHER_SPREAD := 96.0 ## Dither offset range in 8-bit channel units at strength 1.
const CHROMA_BOOST := 3.0 ## Scale of the Oklab a/b axes in distances: hue and saturation differences count more than lightness steps.

var _weight := PackedFloat64Array()
var _sum_r := PackedFloat64Array()
var _sum_g := PackedFloat64Array()
var _sum_b := PackedFloat64Array()
var _palette := PackedColorArray()
var _palette_lab := PackedVector3Array()
var _palette_bytes := PackedByteArray()
var _lut := PackedInt32Array() ## Bucket to palette index, -1 when not computed yet.
var _lightness_only := false ## Match by Oklab lightness only (gray styles such as Game Boy).
var _dither_matrix := PackedInt32Array() ## Bayer thresholds, empty when dither is off.
var _dither_size := 0
var _dither_strength := 0.0


func _init() -> void:
	for array in [_weight, _sum_r, _sum_g, _sum_b]:
		array.resize(BUCKET_COUNT)
	_lut.resize(BUCKET_COUNT)
	_lut.fill(-1)


## Copy of a frame with hard alpha: alpha >= 128 becomes 255, anything lower 0. Use it before
## drawing an outline so the ring follows the same mask the palette will keep.
static func harden_alpha(frame: Image) -> Image:
	var copy := frame.duplicate() as Image
	if copy.get_format() != Image.FORMAT_RGBA8: copy.convert(Image.FORMAT_RGBA8)
	var data := copy.get_data()
	for i in range(3, data.size(), 4):
		data[i] = 255 if data[i] >= ALPHA_THRESHOLD else 0
	return Image.create_from_data(copy.get_width(), copy.get_height(), false, Image.FORMAT_RGBA8, data)


## Add the opaque pixels (alpha >= 128) of a frame to the shared histogram. Every frame has
## the same total weight, whatever its size on screen. Invalidates a previous build().
func add_frame(frame: Image) -> void:
	var data := _rgba_data(frame)
	var keys := PackedInt32Array()
	var colors := PackedInt32Array()
	for i in range(0, data.size(), 4):
		if data[i + 3] < ALPHA_THRESHOLD: continue
		keys.append(_bucket(data[i], data[i + 1], data[i + 2]))
		colors.append((data[i] << 16) | (data[i + 1] << 8) | data[i + 2])
	if keys.is_empty(): return
	var weight := 1.0 / keys.size()
	for i in keys.size():
		var key := keys[i]
		var color := colors[i]
		_weight[key] += weight
		_sum_r[key] += weight * ((color >> 16) & 255)
		_sum_g[key] += weight * ((color >> 8) & 255)
		_sum_b[key] += weight * (color & 255)
	_palette = PackedColorArray()
	_lut.fill(-1)


## Build the palette (diverse selection in Oklab, see _diverse_boxes). At most `count` colors, clamped to 1..256, fewer when
## the frames hold fewer distinct color buckets; empty when nothing was added. Sorted by lightness.
func build(count: int) -> PackedColorArray:
	var wanted := clampi(count, MIN_COLORS, MAX_COLORS)
	var buckets := PackedInt32Array()
	for key in BUCKET_COUNT:
		if _weight[key] > 0.0: buckets.append(key)
	_lightness_only = false
	_palette = PackedColorArray()
	_palette_lab = PackedVector3Array()
	_palette_bytes = PackedByteArray()
	_lut.fill(-1)
	if buckets.is_empty(): return _palette
	var lab := PackedVector3Array()
	for key in buckets: lab.append(_scaled_lab(_bucket_color(key)))
	var boxes := _diverse_boxes(buckets, lab, wanted)
	var colors: Array[Color] = []
	for box in boxes: colors.append(_box_color(box, buckets))
	colors.sort_custom(func(a: Color, b: Color): return _to_oklab(a).x < _to_oklab(b).x)
	for color in colors:
		_palette.append(color)
		_palette_lab.append(_scaled_lab(color))
		_palette_bytes.append_array(PackedByteArray([color.r8, color.g8, color.b8, 255]))
	return _palette


## Use a fixed palette (no add_frame/build needed). Sorted by lightness. With `lightness_only`,
## pixels are matched by lightness alone, so a gray input picks the right shade of a tinted ramp.
func set_palette(colors: PackedColorArray, lightness_only: bool = false) -> void:
	_lightness_only = lightness_only
	var sorted: Array[Color] = []
	for color in colors: sorted.append(color)
	sorted.sort_custom(func(a: Color, b: Color): return _to_oklab(a).x < _to_oklab(b).x)
	_palette = PackedColorArray()
	_palette_lab = PackedVector3Array()
	_palette_bytes = PackedByteArray()
	_lut.fill(-1)
	for color in sorted:
		_palette.append(color)
		_palette_lab.append(_match_lab(color))
		_palette_bytes.append_array(PackedByteArray([color.r8, color.g8, color.b8, 255]))


## Ordered (Bayer) dither used by apply(). `matrix_size` 2, 4 or 8 (0 = off), `strength` 0..1.
func set_dither(matrix_size: int, strength: float) -> void:
	_dither_size = matrix_size
	_dither_strength = clampf(strength, 0.0, 1.0)
	_dither_matrix = bayer_matrix(matrix_size) if matrix_size > 0 else PackedInt32Array()


## Bayer threshold matrix (size x size, row major, values 0..size^2-1). `size` must be a power of 2.
static func bayer_matrix(size: int) -> PackedInt32Array:
	var matrix := PackedInt32Array([0])
	var n := 1
	while n < size:
		var next := PackedInt32Array()
		next.resize(n * n * 4)
		for y in n:
			for x in n:
				var v := matrix[y * n + x] * 4
				next[y * 2 * n * 2 + x * 2] = v
				next[y * 2 * n * 2 + x * 2 + 1] = v + 2
				next[(y * 2 + 1) * n * 2 + x * 2] = v + 3
				next[(y * 2 + 1) * n * 2 + x * 2 + 1] = v + 1
		matrix = next
		n *= 2
	return matrix


## Oklab lightness / color of an sRGB value, as used by the public color tools.
static func to_oklab(color: Variant) -> Vector3:
	return _to_oklab(color)


## Distance space of a color: scaled Oklab, or lightness only.
func _match_lab(color: Variant) -> Vector3:
	if _lightness_only: return Vector3(_to_oklab(color).x, 0.0, 0.0)
	return _scaled_lab(color)


## Map a frame to the palette: opaque pixels get the nearest palette color, everything else
## becomes (0,0,0,0). Returns a fully transparent image when there is no palette.
func apply(frame: Image) -> Image:
	var data := _rgba_data(frame)
	var result := PackedByteArray()
	result.resize(data.size()) # zero filled: transparent
	if not _palette.is_empty():
		var width := frame.get_width()
		var dithering := _dither_size > 0 and _dither_strength > 0.0
		var cells := float(_dither_size * _dither_size)
		for i in range(0, data.size(), 4):
			if data[i + 3] < ALPHA_THRESHOLD: continue
			var r := data[i]
			var g := data[i + 1]
			var b := data[i + 2]
			if dithering:
				var pixel := i / 4
				var cell := _dither_matrix[(pixel / width % _dither_size) * _dither_size + pixel % width % _dither_size]
				var offset := roundi(((cell + 0.5) / cells - 0.5) * DITHER_SPREAD * _dither_strength)
				r = clampi(r + offset, 0, 255)
				g = clampi(g + offset, 0, 255)
				b = clampi(b + offset, 0, 255)
			var key := _bucket(r, g, b)
			var index := _lut[key]
			if index < 0: index = _nearest(key)
			var j := index * 4
			result[i] = _palette_bytes[j]
			result[i + 1] = _palette_bytes[j + 1]
			result[i + 2] = _palette_bytes[j + 2]
			result[i + 3] = 255
	return Image.create_from_data(frame.get_width(), frame.get_height(), false, Image.FORMAT_RGBA8, result)


## RGBA8 bytes of an image (converted on a copy when needed).
func _rgba_data(frame: Image) -> PackedByteArray:
	if frame.get_format() == Image.FORMAT_RGBA8: return frame.get_data()
	var copy := frame.duplicate() as Image
	copy.convert(Image.FORMAT_RGBA8)
	return copy.get_data()


## Bucket index of an 8-bit color.
func _bucket(r: int, g: int, b: int) -> int:
	return ((r >> BUCKET_SHIFT) << (2 * BUCKET_BITS)) | ((g >> BUCKET_SHIFT) << BUCKET_BITS) | (b >> BUCKET_SHIFT)


## Mean color (0..1 sRGB) of a bucket; the bucket center when it was never filled.
func _bucket_color(key: int) -> Vector3:
	if _weight[key] > 0.0:
		return Vector3(_sum_r[key], _sum_g[key], _sum_b[key]) / (_weight[key] * 255.0)
	var half := 1 << (BUCKET_SHIFT - 1)
	var r := (key >> (2 * BUCKET_BITS)) << BUCKET_SHIFT
	var g := ((key >> BUCKET_BITS) & ((1 << BUCKET_BITS) - 1)) << BUCKET_SHIFT
	var b := (key & ((1 << BUCKET_BITS) - 1)) << BUCKET_SHIFT
	return Vector3(r + half, g + half, b + half) / 255.0


## Nearest palette index (Oklab distance) for a bucket, cached.
func _nearest(key: int) -> int:
	var target := _match_lab(_bucket_color(key))
	var best := 0
	var best_distance := INF
	for i in _palette_lab.size():
		var distance := target.distance_squared_to(_palette_lab[i])
		if distance < best_distance:
			best_distance = distance
			best = i
	_lut[key] = best
	return best


## Diverse palette: start from the most frequent color, then repeatedly add the bucket that is far
## from every chosen color (distance^2 times a damped weight, so tiny noise does not win but a
## small distinct patch like skin does). Every bucket then joins its nearest chosen color.
## Returns the buckets of each cluster.
func _diverse_boxes(buckets: PackedInt32Array, lab: PackedVector3Array, wanted: int) -> Array[PackedInt32Array]:
	var n := buckets.size()
	var damped := PackedFloat64Array()
	damped.resize(n)
	var first := 0
	for i in n:
		damped[i] = pow(_weight[buckets[i]], SEED_WEIGHT_EXPONENT)
		if _weight[buckets[i]] > _weight[buckets[first]]: first = i
	var centers := PackedVector3Array([lab[first]])
	var nearest := PackedFloat64Array()
	nearest.resize(n)
	for i in n: nearest[i] = lab[i].distance_squared_to(lab[first])
	while centers.size() < mini(wanted, n):
		var best := -1
		var best_score := 0.0
		for i in n:
			var score := nearest[i] * damped[i]
			if score > best_score:
				best_score = score
				best = i
		if best < 0: break
		centers.append(lab[best])
		for i in n: nearest[i] = minf(nearest[i], lab[i].distance_squared_to(lab[best]))
	var clusters: Array[PackedInt32Array] = []
	clusters.resize(centers.size())
	for i in n:
		var best_center := 0
		var best_distance := INF
		for c in centers.size():
			var distance := lab[i].distance_squared_to(centers[c])
			if distance < best_distance:
				best_distance = distance
				best_center = c
		clusters[best_center].append(i)
	var result: Array[PackedInt32Array] = []
	for cluster in clusters:
		if not cluster.is_empty(): result.append(cluster)
	return result


## Weighted mean sRGB color of a box (8-bit exact for single-color boxes).
func _box_color(box: PackedInt32Array, buckets: PackedInt32Array) -> Color:
	var weight := 0.0
	var sum := Vector3.ZERO
	for i in box:
		var key := buckets[i]
		weight += _weight[key]
		sum += Vector3(_sum_r[key], _sum_g[key], _sum_b[key])
	return Color8(roundi(sum.x / weight), roundi(sum.y / weight), roundi(sum.z / weight))


## Oklab with the a/b axes scaled by CHROMA_BOOST: the space used for all distances.
static func _scaled_lab(color: Variant) -> Vector3:
	var lab := _to_oklab(color)
	return Vector3(lab.x, lab.y * CHROMA_BOOST, lab.z * CHROMA_BOOST)


## sRGB (0..1 per channel, Vector3 or Color) to Oklab.
static func _to_oklab(color: Variant) -> Vector3:
	var rgb := Vector3(color.r, color.g, color.b) if color is Color else (color as Vector3)
	var r := _linear(rgb.x)
	var g := _linear(rgb.y)
	var b := _linear(rgb.z)
	var l := pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1.0 / 3.0)
	var m := pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1.0 / 3.0)
	var s := pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1.0 / 3.0)
	return Vector3(
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


## sRGB channel to linear light.
static func _linear(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)
