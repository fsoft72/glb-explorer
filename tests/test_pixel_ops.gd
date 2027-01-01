extends SceneTree
## Tests for Oklab conversion and the small grid operations used by the pixel artist.


## Grid of ids from text rows: '.' = outside (-1), digits = ids.
func _grid(rows: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for row: String in rows:
		for c in row: out.append(-1 if c == "." else int(c))
	return out


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	# Oklab round trip, and the same space as the color reducer.
	for r in [0.0, 0.5, 1.0]:
		for g in [0.0, 0.5, 1.0]:
			for b in [0.0, 0.5, 1.0]:
				var c := Color(r, g, b)
				var back := Oklab.to_srgb(Oklab.from_srgb(c))
				if absf(back.r - r) > 1.0 / 255.0 or absf(back.g - g) > 1.0 / 255.0 or absf(back.b - b) > 1.0 / 255.0: return "Oklab round trip failed for %s: %s" % [c, back]
				if not Oklab.from_srgb(c).is_equal_approx(PaletteBuilder.to_oklab(c)): return "Oklab must match the reducer's space"
	var wild := Oklab.to_srgb(Vector3(1.4, 0.5, 0.5))
	if wild.r > 1.0 or wild.g < 0.0: return "out of range colors must be clamped"
	# Labels: 4 or 8 neighbours, same id only.
	var two := _grid(["1..", ".1.", "..2"])
	if PixelOps.label(two, 3, false).sizes.size() != 3: return "4-neighbour labels: 3 areas expected"
	var diagonal := PixelOps.label(two, 3, true)
	if diagonal.sizes.size() != 2 or diagonal.sizes[0] != 2: return "8-neighbour labels: areas of 2 and 1 expected"
	if diagonal.labels[1] != -1: return "cells outside the mask have no label"
	# No wrap around the row ends.
	if PixelOps.label(_grid(["..1", "1.."]), 3, true).sizes.size() != 2: return "labels must not wrap around rows"
	# Cleanup: a speck joins the neighbour it touches most.
	var speck := _grid(["11111", "12213", "11113"])
	var merge_all := func(_id: int, _other: int, _area: int) -> bool: return false
	var cleaned := PixelOps.cleanup(speck, 5, 3, merge_all)
	if cleaned.has(2) or cleaned.has(3): return "specks of 2 px should join the big area: %s" % cleaned
	if not speck.has(2): return "cleanup must not modify its input"
	var keep_two := func(id: int, _other: int, _area: int) -> bool: return id == 2
	cleaned = PixelOps.cleanup(speck, 5, 3, keep_two)
	if not cleaned.has(2) or cleaned.has(3): return "a speck that `keep` accepts must stay"
	if PixelOps.cleanup(_grid(["...", ".1.", "..."]), 3, 5, merge_all)[4] != 1: return "an area without neighbours stays"
	# With a stride, areas stay inside their group: 11 (group 1) never joins 20 or 21 (group 2).
	var grouped := PixelOps.cleanup(PackedInt32Array([20, 21, 20, 11, 20, 20]), 6, 2, merge_all, 10)
	if grouped != PackedInt32Array([20, 20, 20, 11, 20, 20]): return "cleanup must stay inside the group: %s" % grouped
	# Hysteresis: a weak stretch needs a strong cell, and enough length.
	var values := PackedFloat32Array([0.5, 0.5, 0.9, 0.0, 0.5, 0.5, 0.5, 0.0, 0.9])
	var kept := PixelOps.hysteresis(values, 9, 0.8, 0.4, 2)
	if kept != PackedByteArray([1, 1, 1, 0, 0, 0, 0, 0, 0]): return "hysteresis wrong: %s" % kept
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_pixel_ops OK")
	quit(0)
