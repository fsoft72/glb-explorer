class_name Oklab
extends RefCounted
## sRGB to Oklab (x = lightness, y = a, z = b) and back.


## Oklab value of an sRGB color (alpha ignored).
static func from_srgb(color: Color) -> Vector3:
	return PaletteBuilder.to_oklab(color)


## Opaque sRGB color of an Oklab value, clamped to the displayable range.
static func to_srgb(lab: Vector3) -> Color:
	var l := pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3.0)
	var m := pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3.0)
	var s := pow(lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z, 3.0)
	return Color(
		_gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
		_gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
		_gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))


## Linear light channel to sRGB, clamped to 0..1.
static func _gamma(v: float) -> float:
	var c := clampf(v, 0.0, 1.0)
	return c * 12.92 if c <= 0.0031308 else 1.055 * pow(c, 1.0 / 2.4) - 0.055
