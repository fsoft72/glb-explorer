class_name ArtistFrame
extends RefCounted
## Data of one frame at its final size, the only input of the drawing rules.
## Depths are in normalized units (the largest side of the model is 1.9).

const TILES := 5
const SIGNATURE := 170 ## Written by the reduce shader in tile 3 (blue): a failed shader gives an image without it.
const SHADE_RANGE := 2.0 ## Shade is stored as -2..2.
const RELIEF_RANGE := 0.2
const MARK_RANGE := 0.25
const FOLD_RANGE := 1.5
const DEFAULT_FILL := 0.9 ## Share of the frame filled by the model, for the default pixel size.

var size := 0
var pixel_size := 0.0 ## Side of a pixel in normalized units, at the middle of the model.
var anchor := Transform3D.IDENTITY ## Head bone (or model) to view space, for the face points.
var lens := 0.0 ## Tangent of half the field of view.
var depth_start := 0.0 ## View distance (world units) stored as depth 0.
var depth_scale := 1.0 ## World units to normalized units.
var coverage := PackedFloat32Array() ## Share of the pixel covered by the model, 0..1.
var thin := PackedFloat32Array() ## Share covered by hands and arms.
var depth := PackedFloat32Array()
var shade := PackedFloat32Array() ## Light from the geometry, about -1..1.
var relief := PackedFloat32Array() ## Texture lightness relative to its zone.
var mark := PackedFloat32Array() ## Thin lines of the texture: negative = dark, positive = light.
var fold := PackedFloat32Array() ## Strength of a concave crease.
var part := PackedInt32Array()
var zone := PackedInt32Array()
var color := PackedVector3Array() ## Mean unlit color (Oklab).


## Empty frame (nothing covered).
static func create(frame_size: int) -> ArtistFrame:
	var out := ArtistFrame.new()
	out.size = frame_size
	out.pixel_size = ModelAnalysis.NORMAL_SIDE / DEFAULT_FILL / frame_size
	var count := frame_size * frame_size
	out.coverage.resize(count)
	out.thin.resize(count)
	out.depth.resize(count)
	out.shade.resize(count)
	out.relief.resize(count)
	out.mark.resize(count)
	out.fold.resize(count)
	out.part.resize(count)
	out.zone.resize(count)
	out.color.resize(count)
	return out


## Place of a point given relative to the anchor: x and y in pixels, z = depth as in `depth`.
func project(point: Vector3) -> Vector3:
	return project_view(anchor * point)


## Same for a point in view space.
func project_view(seen: Vector3) -> Vector3:
	var distance := maxf(-seen.z, 0.0001)
	var reach := maxf(distance * lens, 0.0001)
	return Vector3((seen.x / reach + 1.0) * 0.5 * size, (1.0 - seen.y / reach) * 0.5 * size, (distance - depth_start) * depth_scale)


## Take over the camera and head position of another frame.
func place_like(view: Dictionary) -> void:
	anchor = view.anchor
	lens = view.lens
	depth_start = view.depth_start
	depth_scale = view.depth_scale


## Box of the pixels that are at least half covered.
func used_rect() -> Rect2i:
	var low := Vector2i(size, size)
	var high := Vector2i(-1, -1)
	for y in size:
		for x in size:
			if coverage[y * size + x] < 0.5: continue
			low = Vector2i(mini(low.x, x), mini(low.y, y))
			high = Vector2i(maxi(high.x, x), maxi(high.y, y))
	return Rect2i(low, high - low + Vector2i.ONE) if high.x >= 0 else Rect2i()


## True when the image was really written by the reduce shader.
static func is_valid(image: Image, frame_size: int) -> bool:
	if image == null or image.is_empty() or image.get_size() != Vector2i(frame_size * TILES, frame_size): return false
	return image.get_pixel(frame_size * 3, 0).b8 == SIGNATURE


## Read the image written by the reduce shader: five square tiles side by side.
## `depth_span` = normalized depth of the value 1.0.
static func decode(image: Image, frame_size: int, depth_span: float, pixel: float) -> ArtistFrame:
	var out := create(frame_size)
	out.pixel_size = pixel
	var data := image.get_data()
	var tile := frame_size * 4
	for y in frame_size:
		for x in frame_size:
			var at := (y * frame_size * TILES + x) * 4
			if data[at + 2] == 0: continue
			var i := y * frame_size + x
			out.part[i] = data[at]
			out.zone[i] = data[at + 1]
			out.coverage[i] = data[at + 2] / 255.0
			at += tile
			out.depth[i] = (data[at] * 256 + data[at + 1]) / 65535.0 * depth_span
			out.thin[i] = data[at + 2] / 255.0
			at += tile
			out.shade[i] = ((data[at] * 256 + data[at + 1]) / 65535.0 * 2.0 - 1.0) * SHADE_RANGE
			out.relief[i] = _signed(data[at + 2], RELIEF_RANGE)
			at += tile
			out.mark[i] = _signed(data[at], MARK_RANGE)
			out.fold[i] = data[at + 1] / 255.0 * FOLD_RANGE
			at += tile
			out.color[i] = Oklab.from_srgb(Color8(data[at], data[at + 1], data[at + 2]))
	return out


## Signed value of a byte where 128 is zero.
static func _signed(byte: int, limit: float) -> float:
	return clampf((byte - 128) / 127.0, -1.0, 1.0) * limit
