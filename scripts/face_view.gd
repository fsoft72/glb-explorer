class_name FaceView
extends RefCounted
## Unlit front view of a head, with the depth of every pixel: turns pixels into points on the
## model and back. Made by ArtistBuffers.render_face().

const LEVELS := 191.0

var size := 0
var lens := 0.0 ## Tangent of half the field of view.
var depth_start := 0.0
var depth_span := 1.0
var camera := Transform3D.IDENTITY
var anchor := Transform3D.IDENTITY ## Head bone (or model) to world.
var has_head_part := false ## True when the part ids tell which pixels are the head.
var color: Image
var data: Image


## True when the model covers a pixel.
func is_covered(pixel: Vector2) -> bool:
	return Rect2(0, 0, size, size).has_point(pixel) and color.get_pixelv(Vector2i(pixel)).a > 0.5


## Point of the surface under a covered pixel, relative to the anchor.
func point_at(pixel: Vector2) -> Vector3:
	var stored := data.get_pixelv(Vector2i(pixel))
	var depth := depth_start + ((stored.r8 - 64) + (stored.g8 - 64) / LEVELS) / LEVELS * depth_span
	var at := ((Vector2(Vector2i(pixel)) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE) * depth * lens
	return anchor.affine_inverse() * (camera * Vector3(at.x, -at.y, -depth))


## Pixel where a point (relative to the anchor) is seen.
func pixel_of(point: Vector3) -> Vector2:
	var seen := camera.affine_inverse() * (anchor * point)
	return (Vector2(seen.x, -seen.y) / (-seen.z * lens) + Vector2.ONE) * 0.5 * size


## Upward direction of the picture, relative to the anchor.
func up() -> Vector3:
	return (anchor.basis.inverse() * camera.basis.y).normalized()


## Body part of a pixel.
func part_at(pixel: Vector2) -> int:
	return floori((data.get_pixelv(Vector2i(pixel)).b8 - 64) / 8.0) # the lower bits are surface flags


## Mean color (Oklab) of the covered pixels in a square of half side `reach`.
func color_at(pixel: Vector2, reach: int) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for y in range(int(pixel.y) - reach, int(pixel.y) + reach + 1):
		for x in range(int(pixel.x) - reach, int(pixel.x) + reach + 1):
			if not is_covered(Vector2(x, y)): continue
			var c := color.get_pixel(x, y)
			sum += Vector3(c.r8, c.g8, c.b8)
			count += 1
	if count == 0: return Vector3.ZERO
	sum = (sum / count - Vector3.ONE * 64.0) / LEVELS
	return Oklab.from_srgb(Color(sum.x, sum.y, sum.z).clamp())


## Picture with its real colors, for showing it.
func picture() -> Image:
	var bytes := color.get_data()
	for i in range(0, bytes.size(), 4):
		for channel in 3: bytes[i + channel] = clampi(roundi((bytes[i + channel] - 64) * 255.0 / LEVELS), 0, 255)
	return Image.create_from_data(color.get_width(), color.get_height(), false, Image.FORMAT_RGBA8, bytes)
