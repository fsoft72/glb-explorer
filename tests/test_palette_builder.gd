extends SceneTree
## Tests for PaletteBuilder (shared palette for all frames, hard alpha).


## Image filled with one color, optionally with a different color on the second half.
func _img(size: int, color: Color) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img


## Set of 8-bit RGB values (as ints) used by the opaque pixels of an image.
func _colors(img: Image) -> Dictionary:
	var out := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.0: out[c.to_rgba32() >> 8] = true
	return out


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var red := Color8(255, 0, 0)
	var green := Color8(0, 200, 0)
	var blue := Color8(0, 0, 255)
	# (a) three exact colors stay exact.
	var f1 := _img(6, red)
	f1.fill_rect(Rect2i(0, 0, 3, 6), green)
	var f2 := _img(6, blue)
	var pb := PaletteBuilder.new()
	pb.add_frame(f1)
	pb.add_frame(f2)
	var palette := pb.build(3)
	if palette.size() != 3: return "expected 3 palette colors, got %d" % palette.size()
	var applied := pb.apply(f1)
	if applied.get_data() != f1.get_data(): return "exact colors should be kept when the palette is large enough"
	# (b) two colors from near-red, red and blue.
	var near := _img(4, Color8(250, 5, 5))
	var pb2 := PaletteBuilder.new()
	pb2.add_frame(_img(4, red))
	pb2.add_frame(near)
	pb2.add_frame(_img(4, blue))
	var pal2 := pb2.build(2)
	if pal2.size() != 2: return "expected 2 colors"
	var has_red := false
	var has_blue := false
	for c in pal2:
		if c.r > 0.9 and c.b < 0.1: has_red = true
		if c.b > 0.9 and c.r < 0.1: has_blue = true
	if not has_red or not has_blue: return "palette should hold one near-red and one blue color: %s" % pal2
	# (c) different frames only use palette colors.
	var allowed := {}
	for c in pal2: allowed[c.to_rgba32() >> 8] = true
	for key in _colors(pb2.apply(_img(4, Color8(240, 20, 20)))): if not allowed.has(key): return "output color outside the palette"
	# (d) alpha is hard at 128.
	var soft := Image.create(4, 1, false, Image.FORMAT_RGBA8)
	soft.set_pixel(0, 0, Color8(255, 0, 0, 127))
	soft.set_pixel(1, 0, Color8(255, 0, 0, 128))
	soft.set_pixel(2, 0, Color8(255, 0, 0, 200))
	soft.set_pixel(3, 0, Color8(255, 0, 0, 255))
	var pb3 := PaletteBuilder.new()
	pb3.add_frame(soft)
	pb3.build(4)
	var hard := pb3.apply(soft)
	if hard.get_pixel(0, 0) != Color(0, 0, 0, 0): return "alpha 127 should become (0,0,0,0)"
	for x in [1, 2, 3]:
		if hard.get_pixel(x, 0).a != 1.0: return "alpha >= 128 should become fully opaque (x=%d)" % x
	# harden_alpha: alpha 127 -> 0, 128 -> 255 (used before the outline so the ring follows the hard mask).
	var hardened := PaletteBuilder.harden_alpha(soft)
	if hardened.get_pixel(0, 0).a != 0.0 or hardened.get_pixel(1, 0).a != 1.0 or hardened.get_pixel(2, 0).a != 1.0: return "harden_alpha threshold wrong"
	if soft.get_pixel(0, 0).a == 0.0: return "harden_alpha must not modify its input"
	# (e) every frame weighs the same: a rare color in a tiny frame still counts.
	var big_blue := _img(10, blue)
	var tiny := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	tiny.set_pixel(0, 0, red)
	var pb4 := PaletteBuilder.new()
	pb4.add_frame(big_blue)
	pb4.add_frame(tiny)
	var one := pb4.build(1)
	if one.size() != 1 or one[0].r < 0.3 or one[0].b < 0.3: return "equal frame weighting expected a red and blue mix, got %s" % one
	# (f) never more colors than distinct colors; (i) one pixel gives one color.
	var pb5 := PaletteBuilder.new()
	pb5.add_frame(f1)
	if pb5.build(4).size() != 2: return "2 distinct colors should give a 2 color palette"
	var one_px := Image.create(5, 5, false, Image.FORMAT_RGBA8)
	one_px.set_pixel(2, 2, green)
	var pb6 := PaletteBuilder.new()
	pb6.add_frame(one_px)
	if pb6.build(8).size() != 1: return "a single opaque pixel should give a 1 color palette"
	# (g) nothing opaque.
	var pb7 := PaletteBuilder.new()
	pb7.add_frame(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	if not pb7.build(8).is_empty(): return "fully transparent frames give an empty palette"
	var empty_out := pb7.apply(_img(4, red))
	if not _colors(empty_out).is_empty(): return "apply with an empty palette should return a transparent image"
	# Diversity: a huge gradient (like a jacket) must not eat all slots; small distinct patches
	# (skin, backpack) need their own palette colors.
	var jacket := Image.create(100, 100, false, Image.FORMAT_RGBA8)
	for y in 100:
		for x in 100:
			var t := float(x) / 99.0
			jacket.set_pixel(x, y, Color8(roundi(90 + 60 * t), roundi(95 + 60 * t), roundi(55 + 40 * t)))
	var skin := Color8(230, 170, 140)
	var pack := Color8(120, 60, 40)
	jacket.fill_rect(Rect2i(0, 0, 10, 10), skin) # 1 percent
	jacket.fill_rect(Rect2i(90, 90, 10, 10), pack) # 1 percent
	var pb_div := PaletteBuilder.new()
	pb_div.add_frame(jacket)
	var pal_div := pb_div.build(4)
	var near_skin := 999.0
	var near_pack := 999.0
	for c in pal_div:
		near_skin = minf(near_skin, Vector3(c.r8, c.g8, c.b8).distance_to(Vector3(skin.r8, skin.g8, skin.b8)))
		near_pack = minf(near_pack, Vector3(c.r8, c.g8, c.b8).distance_to(Vector3(pack.r8, pack.g8, pack.b8)))
	if near_skin > 40.0: return "a small skin patch needs its own palette color (nearest is %.0f away): %s" % [near_skin, pal_div]
	if near_pack > 40.0: return "a small backpack patch needs its own palette color (nearest is %.0f away): %s" % [near_pack, pal_div]
	# (h) clamping.
	var rainbow := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32: rainbow.set_pixel(x, y, Color8(x * 8, y * 8, (x + y) * 4))
	var pb8 := PaletteBuilder.new()
	pb8.add_frame(rainbow)
	if pb8.build(1000).size() > 256: return "palette is capped at 256 colors"
	if pb8.build(0).size() > 1: return "a request for 0 colors is clamped to 1"
	# (j) only the adaptive reducer is left.
	if pb8.has_method("set_palette") or pb8.has_method("set_dither"): return "fixed palettes and dither were removed"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_palette_builder OK")
	quit(0)
