class_name PixelStyles
extends RefCounted
## Pixel art style presets for the 2D export. A style is a dictionary (see _style): a color
## transform done before the outline (bands, saturation, gray, color snapping) plus the palette
## settings (fixed colors or an adaptive count) and an ordered dither used while mapping to the palette.
## Style index 0 is "None" (current behavior).

const NONE_INDEX := 0
const GAME_BOY_HEX := [0x0f380f, 0x306230, 0x8bac0f, 0x9bbc0f]
const C64_HEX := [0x000000, 0xffffff, 0x68372b, 0x70a4b2, 0x6f3d86, 0x588d43, 0x352879, 0xb8c76f,
	0x6f4f25, 0x433900, 0x9a6759, 0x444444, 0x6c6c6c, 0x9ad284, 0x6c5eb5, 0x959595]
const ARCADE_HEX := [0x000000, 0xffffff, 0xff2020, 0xff8000, 0xffe000, 0x80ff00, 0x00c040, 0x00ffd0,
	0x00a0ff, 0x2040ff, 0x8000ff, 0xff00c0, 0x804020, 0x808080, 0xc0c0c0, 0x202040]
const ATARI_HUES := 16 ## Hue 0 is the gray ramp, hues 1..15 walk around the color wheel.
const ATARI_LUMAS := 8
const ATARI_CHROMA := 0.13
const ATARI_HUE_OFFSET := 20.0 ## Degrees, where hue 1 starts on the Oklab wheel (about orange).
const ATARI_LIGHTNESS_MIN := 0.25
const ATARI_LIGHTNESS_STEP := 0.1


## All presets, "None" first.
static func all() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	list.append(_style("None", 0, 1.0, false, 0, PackedColorArray(), 16, 0, 0.0))
	list.append(_style("Toon bands", 4, 1.1, false, 0, PackedColorArray(), 16, 0, 0.0))
	list.append(_style("Flat colors", 0, 1.15, false, 0, PackedColorArray(), 8, 0, 0.0))
	list.append(_style("Dithered", 0, 1.0, false, 0, PackedColorArray(), 16, 4, 0.7))
	list.append(_style("Game Boy", 0, 1.0, true, 0, _from_hex(GAME_BOY_HEX), 4, 4, 0.8))
	list.append(_style("Arcade 80s", 0, 1.2, false, 0, _from_hex(ARCADE_HEX), 16, 0, 0.0))
	list.append(_style("Atari 2600", 0, 1.0, false, 0, _atari_palette(), 128, 0, 0.0))
	list.append(_style("C64", 0, 1.0, false, 0, _from_hex(C64_HEX), 16, 2, 0.5))
	list.append(_style("Amiga", 0, 1.0, false, 4, PackedColorArray(), 32, 4, 0.4))
	return list


## Apply the color transform of a style to a frame (new image, the input is not modified). Returns
## the frame itself when the style has no transform. `cache` maps 24-bit colors to their result
## and can be shared by all frames of one run, but only for ONE style (results differ per style).
static func transform(frame: Image, style: Dictionary, cache: Dictionary) -> Image:
	if not _has_transform(style): return frame
	var source := frame.duplicate() as Image
	if source.get_format() != Image.FORMAT_RGBA8: source.convert(Image.FORMAT_RGBA8)
	var data := source.get_data()
	for i in range(0, data.size(), 4):
		if data[i + 3] == 0: continue
		var key := (data[i] << 16) | (data[i + 1] << 8) | data[i + 2]
		if not cache.has(key): cache[key] = _transform_color(data[i], data[i + 1], data[i + 2], style)
		var result: int = cache[key]
		data[i] = (result >> 16) & 255
		data[i + 1] = (result >> 8) & 255
		data[i + 2] = result & 255
	return Image.create_from_data(source.get_width(), source.get_height(), false, Image.FORMAT_RGBA8, data)


## One preset dictionary.
static func _style(name: String, bands: int, saturation: float, gray: bool, snap_bits: int, palette: PackedColorArray, colors: int, dither: int, strength: float) -> Dictionary:
	return {"name": name, "bands": bands, "saturation": saturation, "gray": gray, "snap_bits": snap_bits,
		"palette": palette, "colors": colors, "dither": dither, "strength": strength, "lightness_only": gray}


## True when the transform would change any pixel.
static func _has_transform(style: Dictionary) -> bool:
	return style.bands > 0 or style.gray or style.snap_bits > 0 or not is_equal_approx(style.saturation, 1.0)


## Transform one 8-bit color; returns it packed as 0xRRGGBB.
static func _transform_color(r8: int, g8: int, b8: int, style: Dictionary) -> int:
	var lab := PaletteBuilder.to_oklab(Color8(r8, g8, b8))
	if style.bands > 1: lab.x = roundf(lab.x * (style.bands - 1)) / (style.bands - 1)
	lab.y *= style.saturation
	lab.z *= style.saturation
	var color := _from_oklab(lab)
	if style.gray: color = Color(_gamma(pow(lab.x, 3.0)), _gamma(pow(lab.x, 3.0)), _gamma(pow(lab.x, 3.0))) # exact gray: Oklab L is the cube root of linear luminance
	var r := color.r8
	var g := color.g8
	var b := color.b8
	if style.snap_bits > 0:
		var levels: int = (1 << int(style.snap_bits)) - 1
		r = roundi(roundf(r * levels / 255.0) * 255.0 / levels)
		g = roundi(roundf(g * levels / 255.0) * 255.0 / levels)
		b = roundi(roundf(b * levels / 255.0) * 255.0 / levels)
	return (r << 16) | (g << 8) | b


## Oklab to sRGB Color (clamped to the gamut).
static func _from_oklab(lab: Vector3) -> Color:
	var l := pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3.0)
	var m := pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3.0)
	var s := pow(lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z, 3.0)
	var r := 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
	var g := -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
	var b := -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
	return Color(_gamma(r), _gamma(g), _gamma(b))


## Linear light to an sRGB channel, clamped to 0..1.
static func _gamma(v: float) -> float:
	v = clampf(v, 0.0, 1.0)
	return v * 12.92 if v <= 0.0031308 else 1.055 * pow(v, 1.0 / 2.4) - 0.055


## Hex ints (0xRRGGBB) to colors.
static func _from_hex(values: Array) -> PackedColorArray:
	var colors := PackedColorArray()
	for value in values: colors.append(Color8((value >> 16) & 255, (value >> 8) & 255, value & 255))
	return colors


## Approximation of the Atari 2600 NTSC palette: 16 hues x 8 luminances (hue 0 = grays).
static func _atari_palette() -> PackedColorArray:
	var colors := PackedColorArray()
	for hue in ATARI_HUES:
		for luma in ATARI_LUMAS:
			var lightness := ATARI_LIGHTNESS_MIN + luma * ATARI_LIGHTNESS_STEP
			var angle := deg_to_rad(ATARI_HUE_OFFSET + (hue - 1) * 360.0 / (ATARI_HUES - 1))
			var chroma := 0.0 if hue == 0 else ATARI_CHROMA
			colors.append(_from_oklab(Vector3(lightness, chroma * cos(angle), chroma * sin(angle))))
	return colors
