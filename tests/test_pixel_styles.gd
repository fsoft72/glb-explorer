extends SceneTree
## Tests for PixelStyles (presets and the color transform that runs before the palette).


## Style dictionary by name.
func _style(name: String) -> Dictionary:
	for style in PixelStyles.all():
		if style.name == name: return style
	return {}


## Horizontal gray-ish gradient, fully opaque.
func _gradient(width: int) -> Image:
	var img := Image.create(width, 2, false, Image.FORMAT_RGBA8)
	for y in 2:
		for x in width:
			var v := roundi(255.0 * x / (width - 1))
			img.set_pixel(x, y, Color8(v, clampi(v + 20, 0, 255), v))
	return img


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var styles := PixelStyles.all()
	if styles.size() != 9: return "expected 9 styles, got %d" % styles.size()
	if styles[0].name != "None": return "first style must be None"
	var expected_sizes := {"Game Boy": 4, "C64": 16, "Arcade 80s": 16, "Atari 2600": 128}
	for name in expected_sizes:
		var style := _style(name)
		if style.is_empty() or style.palette.size() != expected_sizes[name]: return "%s palette size wrong" % name
	for name in ["None", "Toon bands", "Flat colors", "Dithered", "Amiga"]:
		if _style(name).is_empty() or not _style(name).palette.is_empty(): return "%s should use an adaptive palette" % name
	var grad := _gradient(32)
	# None leaves pixels alone.
	if PixelStyles.transform(grad, styles[0], {}).get_data() != grad.get_data(): return "None must not change pixels"
	# Bands: at most N distinct lightness values.
	var banded := PixelStyles.transform(grad, _style("Toon bands"), {})
	var levels := {}
	for x in 32: levels[snappedf(PaletteBuilder.to_oklab(banded.get_pixel(x, 0)).x, 0.1)] = true
	if levels.size() > 4 or levels.size() < 2: return "toon bands should give 2..4 lightness levels, got %d" % levels.size()
	# Gray: r = g = b.
	var gray := PixelStyles.transform(grad, _style("Game Boy"), {})
	for x in 32:
		var c := gray.get_pixel(x, 0)
		if c.r8 != c.g8 or c.g8 != c.b8: return "Game Boy transform should be gray"
	# Snap: channels are multiples of 17 at 4 bits.
	var snapped := PixelStyles.transform(grad, _style("Amiga"), {})
	for x in 32:
		var c := snapped.get_pixel(x, 0)
		if c.r8 % 17 != 0 or c.g8 % 17 != 0 or c.b8 % 17 != 0: return "Amiga transform should snap to 12 bit color"
	# Transparent pixels stay transparent, input is not modified.
	var holey := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	holey.set_pixel(1, 0, Color8(200, 100, 50))
	var before := holey.get_data()
	var out := PixelStyles.transform(holey, _style("Toon bands"), {})
	if out.get_pixel(0, 0).a != 0.0 or out.get_pixel(1, 0).a != 1.0: return "alpha must be kept"
	if holey.get_data() != before: return "transform must not modify its input"
	# 1x1 and fully transparent frames.
	PixelStyles.transform(Image.create(1, 1, false, Image.FORMAT_RGBA8), _style("Flat colors"), {})
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_pixel_styles OK")
	quit(0)
