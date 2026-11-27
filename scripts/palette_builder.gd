class_name PaletteBuilder
extends RefCounted
## One shared palette for many frames. Usage: add_frame() for every frame, build(count),
## then apply() to every frame. Alpha becomes hard (opaque or fully transparent).
## Colors are bucketed to 5 bits per channel; every frame weighs the same.

const BUCKET_BITS := 5
const BUCKET_SHIFT := 8 - BUCKET_BITS
const BUCKET_COUNT := 1 << (BUCKET_BITS * 3)
const MIN_COLORS := 1
const MAX_COLORS := 256
const ALPHA_THRESHOLD := 128 ## Alpha byte at or above this counts as opaque.

var _weight := PackedFloat64Array()
var _sum_r := PackedFloat64Array()
var _sum_g := PackedFloat64Array()
var _sum_b := PackedFloat64Array()
var _palette := PackedColorArray()
var _palette_lab := PackedVector3Array()
var _palette_bytes := PackedByteArray()
var _lut := PackedInt32Array() ## Bucket to palette index, -1 when not computed yet.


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


## Build the palette (median cut in Oklab). At most `count` colors, clamped to 1..256, fewer when
## the frames hold fewer distinct color buckets; empty when nothing was added. Sorted by lightness.
func build(count: int) -> PackedColorArray:
	var wanted := clampi(count, MIN_COLORS, MAX_COLORS)
	var buckets := PackedInt32Array()
	for key in BUCKET_COUNT:
		if _weight[key] > 0.0: buckets.append(key)
	_palette = PackedColorArray()
	_palette_lab = PackedVector3Array()
	_palette_bytes = PackedByteArray()
	_lut.fill(-1)
	if buckets.is_empty(): return _palette
	var lab := PackedVector3Array()
	for key in buckets: lab.append(_to_oklab(_bucket_color(key)))
	var boxes: Array[PackedInt32Array] = [_range_array(buckets.size())]
	var scores := PackedFloat64Array([_split_score(boxes[0], buckets, lab)[0]])
	var axes := PackedInt32Array([_split_score(boxes[0], buckets, lab)[1]])
	while boxes.size() < wanted:
		var best := -1
		var best_score := 0.0
		for i in boxes.size():
			if scores[i] > best_score:
				best_score = scores[i]
				best = i
		if best < 0: break
		var halves := _split_box(boxes[best], axes[best], buckets, lab)
		boxes[best] = halves[0]
		boxes.append(halves[1])
		for index in [best, boxes.size() - 1]:
			var stats := _split_score(boxes[index], buckets, lab)
			if index == best:
				scores[index] = stats[0]
				axes[index] = stats[1]
			else:
				scores.append(stats[0])
				axes.append(stats[1])
	var colors: Array[Color] = []
	for box in boxes: colors.append(_box_color(box, buckets))
	colors.sort_custom(func(a: Color, b: Color): return _to_oklab(a).x < _to_oklab(b).x)
	for color in colors:
		_palette.append(color)
		_palette_lab.append(_to_oklab(color))
		_palette_bytes.append_array(PackedByteArray([color.r8, color.g8, color.b8, 255]))
	return _palette


## Map a frame to the palette: opaque pixels get the nearest palette color, everything else
## becomes (0,0,0,0). Returns a fully transparent image when there is no palette.
func apply(frame: Image) -> Image:
	var data := _rgba_data(frame)
	var result := PackedByteArray()
	result.resize(data.size()) # zero filled: transparent
	if not _palette.is_empty():
		for i in range(0, data.size(), 4):
			if data[i + 3] < ALPHA_THRESHOLD: continue
			var key := _bucket(data[i], data[i + 1], data[i + 2])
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
	var target := _to_oklab(_bucket_color(key))
	var best := 0
	var best_distance := INF
	for i in _palette_lab.size():
		var distance := target.distance_squared_to(_palette_lab[i])
		if distance < best_distance:
			best_distance = distance
			best = i
	_lut[key] = best
	return best


## Indices 0..n-1.
func _range_array(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(n)
	for i in n: out[i] = i
	return out


## [score, axis] for splitting a box: total weight times its largest Oklab range (0 when it has one point).
func _split_score(box: PackedInt32Array, buckets: PackedInt32Array, lab: PackedVector3Array) -> Array:
	if box.size() < 2: return [0.0, 0]
	var low := lab[box[0]]
	var high := low
	var total := 0.0
	for i in box:
		low = low.min(lab[i])
		high = high.max(lab[i])
		total += _weight[buckets[i]]
	var range_v := high - low
	var axis := 0
	if range_v.y > range_v[axis]: axis = 1
	if range_v.z > range_v[axis]: axis = 2
	return [total * range_v[axis], axis]


## Split a box at the weighted median along an axis into two non-empty boxes.
func _split_box(box: PackedInt32Array, axis: int, buckets: PackedInt32Array, lab: PackedVector3Array) -> Array:
	var sorted := Array(box)
	sorted.sort_custom(func(a: int, b: int): return lab[a][axis] < lab[b][axis])
	var total := 0.0
	for i in sorted: total += _weight[buckets[i]]
	var running := 0.0
	var cut := 1
	for n in range(sorted.size() - 1):
		running += _weight[buckets[sorted[n]]]
		cut = n + 1
		if running >= total * 0.5: break
	return [PackedInt32Array(sorted.slice(0, cut)), PackedInt32Array(sorted.slice(cut))]


## Weighted mean sRGB color of a box (8-bit exact for single-color boxes).
func _box_color(box: PackedInt32Array, buckets: PackedInt32Array) -> Color:
	var weight := 0.0
	var sum := Vector3.ZERO
	for i in box:
		var key := buckets[i]
		weight += _weight[key]
		sum += Vector3(_sum_r[key], _sum_g[key], _sum_b[key])
	return Color8(roundi(sum.x / weight), roundi(sum.y / weight), roundi(sum.z / weight))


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
