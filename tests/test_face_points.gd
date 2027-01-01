extends SceneTree
## Tests of the face: points, projection, stable layout, strokes, storage and the color reducer.

const SKIN := 0
const HAIR := 1
const CLOTH := 2
const DISTANCE := 10.0
const IRIS := Vector3(0.45, -0.09, 0.05) ## A green no template would use.

var _zones := PackedVector3Array([Vector3(0.75, 0.05, 0.07), Vector3(0.32, 0.03, 0.04), Vector3(0.6, -0.06, 0.05)])


## Points of an average face, in head space.
func _points() -> FacePoints:
	return FacePoints.from_clicks(Vector3(-0.032, 0.106, 0.095), Vector3(0.032, 0.106, 0.095), Vector3(-0.026, 0.036, 0.1), Vector3(0.026, 0.036, 0.1))


## Colors of the synthetic face.
func _look() -> FaceLook:
	var look := FaceLook.new()
	look.skin = _zones[SKIN]
	look.head = PackedVector3Array([_zones[SKIN], _zones[HAIR]])
	look.above = PackedVector3Array([_zones[HAIR]])
	look.eyes = PackedVector3Array([_zones[SKIN], IRIS, Vector3(0.18, 0.01, 0.01), Vector3(0.95, 0.0, 0.01)])
	look.mouth = PackedVector3Array([_zones[SKIN], Vector3(0.5, 0.1, 0.05)])
	return look


## A head (ellipsoid seen by the camera) moved by `shift` pixels and turned by `yaw` degrees.
func _head(size: int, shift: float = 0.0, yaw: float = 0.0) -> ArtistFrame:
	var frame := ArtistFrame.create(size)
	var per_unit := size * 0.9 / 1.9
	var big: float = ArtistSettings.values_for(size).head
	frame.pixel_size = 1.0 / per_unit
	frame.lens = size / (2.0 * DISTANCE * per_unit)
	frame.depth_start = DISTANCE - 1.0
	frame.depth_scale = 1.0
	frame.anchor = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)).scaled(Vector3.ONE * big), Vector3(shift / per_unit, 0.0, -DISTANCE))
	var middle := frame.project(Vector3(0.0, 0.07, 0.0))
	var half := Vector2(0.095, 0.125) * big * per_unit
	var brow := frame.project(Vector3(0.0, 0.135, 0.0)).y
	for y in size:
		for x in size:
			var i := y * size + x
			var d := (Vector2(x + 0.5, y + 0.5) - Vector2(middle.x, middle.y)) / half
			var is_head := d.length() < 1.0
			if not is_head and not (y > middle.y + half.y * 0.8 and absf(x + 0.5 - middle.x) < half.x * 1.6): continue
			frame.coverage[i] = 1.0
			frame.part[i] = ModelAnalysis.Part.HEAD if is_head else ModelAnalysis.Part.TORSO
			frame.zone[i] = CLOTH if not is_head else (HAIR if y + 0.5 < brow else SKIN)
			frame.depth[i] = 1.0 - (0.095 * big * sqrt(maxf(1.0 - d.length_squared(), 0.0)) if is_head else 0.0)
			frame.shade[i] = 0.5
			frame.color[i] = _zones[frame.zone[i]]
	return frame


## Paint the texture colors of both eyes (white, iris, white) into a frame.
func _paint_eyes(frame: ArtistFrame, points: FacePoints) -> void:
	for eye in ["eye_a", "eye_b"]:
		var at := frame.project(points.get(eye))
		var x := int(at.x)
		var y := int(at.y)
		for dy in 2:
			for dx in range(-1, 2): frame.color[(y + dy) * frame.size + x + dx] = IRIS if dx == 0 else Vector3(0.9, 0.0, 0.01)


## Artist for the synthetic head.
func _artist(size: int, settings: ArtistSettings = ArtistSettings.new()) -> PixelArtist:
	var artist := PixelArtist.new(_zones, settings, size, _look())
	artist.humanoid = true
	return artist


## Face data of every frame, as the export tab makes it.
func _faces(frames: Array[ArtistFrame], points: FacePoints) -> Array[Dictionary]:
	return points.faces_for(frames)


## Number of connected areas of the darkest eye pixels.
func _dark_spots(img: Image, mask: PackedByteArray, limit: float) -> int:
	var ids := PackedInt32Array()
	var size := img.get_width()
	ids.resize(size * size)
	ids.fill(-1)
	var eye_row := -1
	for i in size * size:
		if mask[i] != FaceStrokes.EYE: continue
		if Oklab.from_srgb(img.get_pixel(i % size, i / size)).x < limit: ids[i] = 1
	return PixelOps.label(ids, size, true).sizes.size()


## Projection of the points into pixels and the turn of the head.
func _check_projection() -> String:
	var points := _points()
	var frame := _head(100)
	var a := frame.project(points.eye_a)
	var b := frame.project(points.eye_b)
	if absf((a.x + b.x) * 0.5 - 50.0) > 0.01 or a.x >= b.x: return "the eyes are centered, a on the left: %s %s" % [a, b]
	if a.y >= 50.0: return "up is towards row 0"
	for yaw in [-70.0, -20.0, 0.0, 35.0, 90.0, 170.0]:
		var got: float = points.project(_head(100, 0.0, yaw)).yaw
		if absf(got + yaw) > 1.0: return "a head turned by %s is seen from %s, got %s" % [yaw, -yaw, got]
	# A skeleton in centimeters gives the same pixels.
	var small := points.transformed(Transform3D(Basis.from_scale(Vector3.ONE * 100.0), Vector3.ZERO))
	frame.anchor = frame.anchor * Transform3D(Basis.from_scale(Vector3.ONE * 0.01), Vector3.ZERO)
	if not frame.project(small.eye_a).is_equal_approx(a): return "the scale of the head bone is part of the projection"
	return ""


## Derived points: corners around the eyes, brows above, a mouth even when not clicked.
func _check_clicks() -> String:
	var p := _points()
	if not (p.eye_a0.x < p.eye_a.x and p.eye_a.x < p.eye_a1.x and p.eye_a1.x < p.eye_b0.x and p.eye_b0.x < p.eye_b.x and p.eye_b.x < p.eye_b1.x): return "eye corners in order"
	if p.brow_a0.y <= p.eye_a.y or p.brow_b1.y <= p.eye_b.y: return "brows are above the eyes"
	if not p.has_mouth: return "a clicked mouth is used"
	var bare := FacePoints.from_clicks(Vector3(-0.03, 0.1, 0.1), Vector3(0.03, 0.1, 0.1))
	if bare.has_mouth or bare.mouth0.y >= 0.1 or bare.mouth0.x >= bare.mouth1.x: return "without mouth clicks its place is a guess"
	if FacePoints.from_clicks(Vector3.ONE, Vector3.ONE) != null: return "two clicks on one spot are no face"
	return ""


## The layout is decided per stretch and never blinks.
func _check_layout() -> String:
	var points := _points()
	var run: Array[ArtistFrame] = []
	for n in 24: run.append(_head(96, n * 0.1, -14.0 + 7.0 * sin(n))) # crosses 15 degrees all the time
	var faces := _faces(run, points)
	for face in faces:
		if face.gap != faces[0].gap or face.near != faces[0].near or face.view != faces[0].view: return "a small turn must not change the layout"
	if faces[0].gap < 2: return "at least 2 px between the eyes"
	var spin: Array[ArtistFrame] = []
	for n in 72: spin.append(_head(64, 0.0, n * 5.0))
	faces = _faces(spin, points)
	var changes := 0
	for n in 72:
		var previous: int = faces[posmod(n - 1, 72)].view
		if faces[n].view == previous: continue
		changes += 1
		if FacePoints.fits_view(previous, faces[n].yaw, FacePoints.VIEW_MARGIN - 0.01): return "frame %d changes too early (%.1f degrees)" % [n, faces[n].yaw]
		if faces[(n + 1) % 72].view != faces[n].view: return "a layout stays for 2 frames"
	if changes != 6: return "a full spin passes 6 views, got %d" % changes
	if not faces[36].eyes.is_empty(): return "no eyes on the back of the head"
	if faces[0].eyes.size() != 2 or faces[18].eyes.size() != 1: return "two eyes in front, one in profile"
	# A turning bust: its eyes are big in front, so the whole sheet uses the real features.
	var bust: Array[ArtistFrame] = []
	for n in 8:
		bust.append(_head(64, 0.0, n * 45.0))
		bust[-1].anchor = Transform3D(bust[-1].anchor.basis.scaled(Vector3.ONE * 4.0), bust[-1].anchor.origin)
	for face in _faces(bust, points): if not face.real: return "a bust uses its real features in every view"
	# One wild frame is ignored.
	var still: Array[ArtistFrame] = []
	for n in 8: still.append(_head(64, 0.0, 60.0 if n == 4 else 0.0))
	faces = _faces(still, points)
	if faces[4].view != faces[3].view: return "one frame alone never changes the layout"
	return ""


## Both eyes, apart, in every frame of a drifting head at every size.
func _check_eyes() -> String:
	var points := _points()
	for size: int in [36, 64, 96, 256]:
		for yaw: float in [0.0, -30.0, 30.0]:
			var frames: Array[ArtistFrame] = []
			for n in (40 if yaw == 0.0 or size < 256 else 8):
				frames.append(_head(size, n * 0.1, yaw))
				_paint_eyes(frames[-1], points)
			var faces := _faces(frames, points)
			var artist := _artist(size)
			for n in frames.size():
				var img := artist.draw(frames[n], faces[n])
				var spots := _dark_spots(img, artist.face_mask, 0.3 if size < 192 else 0.55)
				if spots != 2: return "%d px, yaw %d, frame %d: %d separate eyes" % [size, yaw, n, spots]
	return ""


## Hidden eyes, missing points and the real features at large sizes.
func _check_strokes() -> String:
	var points := _points()
	var frame := _head(96)
	var faces := _faces([frame], points)
	var artist := _artist(96)
	var at := frame.project(points.eye_a)
	for y in range(int(at.y) - 2, int(at.y) + 4):
		for x in range(int(at.x) - 2, int(at.x) + 3):
			frame.part[y * 96 + x] = ModelAnalysis.Part.LEFT_HAND
			frame.depth[y * 96 + x] = 0.6
	if _dark_spots(artist.draw(frame, faces[0]), artist.face_mask, 0.3) != 1: return "a hand in front of an eye hides it"
	frame = _head(96)
	var plain := _artist(96)
	var with_look := plain.draw(frame)
	if plain.face_mask.has(FaceStrokes.EYE): return "no points, no strokes"
	if with_look.get_data() == artist.draw(frame, faces[0]).get_data(): return "the face must change the drawing"
	if not plain.eye_colors.is_empty() or artist.eye_colors.is_empty(): return "eye colors are reported only when drawn"
	# 256 px: the texture decides, no ready-made eye.
	frame = _head(256)
	artist = _artist(256)
	faces = _faces([frame], points)
	var blank := artist.draw(frame, faces[0])
	if artist.face_mask.has(FaceStrokes.EYE): return "a face without painted eyes gets none at 256 px"
	_paint_eyes(frame, points)
	var img := artist.draw(frame, faces[0])
	at = frame.project(points.eye_a)
	var iris := Oklab.from_srgb(img.get_pixel(int(at.x), int(at.y)))
	if iris.y > -0.04: return "the iris keeps its own green, got %s" % iris
	var whites := 0
	for y in 256:
		for x in 256:
			if img.get_pixel(x, y) == blank.get_pixel(x, y): continue
			if Oklab.from_srgb(img.get_pixel(x, y)).x < 0.88: continue
			whites += 1
			var inside := false
			for eye in ["eye_a", "eye_b"]:
				var e0 := frame.project(points.get(eye + "0"))
				var e1 := frame.project(points.get(eye + "1"))
				inside = inside or (x + 1.0 > e0.x - 0.5 and x < e1.x + 0.5 and absf(y + 0.5 - frame.project(points.get(eye)).y) < 2.0)
			if not inside: return "white outside the eye opening at %d,%d" % [x, y]
	if whites == 0: return "the eye white is kept"
	# Locks of the hair are drawn at 256 px, lines across the skin of the face are not.
	frame = _head(256)
	var crown := frame.project(Vector3(0.0, 0.165, 0.05))
	var cheek := frame.project(Vector3(0.0, 0.075, 0.1))
	for place: Vector3 in [crown, cheek]:
		for dx in range(-4, 5):
			frame.mark[int(place.y) * 256 + int(place.x) + dx] = -0.2
	img = artist.draw(frame, faces[0])
	if img.get_pixel(int(crown.x), int(crown.y)) == img.get_pixel(int(crown.x), int(crown.y) - 2): return "a lock of hair is drawn"
	if img.get_pixel(int(cheek.x), int(cheek.y)) != img.get_pixel(int(cheek.x), int(cheek.y) - 2): return "no marks on the skin of the face"
	return ""


## A tiny face keeps both eyes wherever the points fall, a profile keeps its one.
func _check_tiny_face() -> String:
	for front: bool in [true, false]:
		for eye_x in range(1, 8):
			for eye_y in range(2, 6):
				var mask := PackedByteArray()
				var source := PackedInt32Array()
				mask.resize(81)
				source.resize(81)
				for y in range(3, 6): for x in range(3, 6): mask[y * 9 + x] = 1 # the face is 3 x 3 pixels
				var frame := ArtistFrame.new()
				frame.size = 9
				frame.depth.resize(81)
				frame.depth.fill(1.0)
				var point := Vector3(eye_x + 0.5, eye_y + 0.5, 1.0)
				var face := { "real": false, "near": "a", "far": "b", "eyes": ["a", "b"] if front else ["a"], "gap": 2, "near_width": 0.5, "eye_a": point, "eye_b": point + Vector3(2, 0, 0) }
				if absi(eye_x - 3) > 2 or absi(eye_y - 4) > 1: continue # farther than any rounding error
				var skin := PackedVector3Array([_zones[SKIN], _zones[SKIN], _zones[SKIN]])
				var strokes := FaceStrokes.new(9, Vector2i.ZERO, mask, mask, source, skin, Vector3.ZERO, _look())
				var colors := PackedVector3Array()
				colors.resize(81)
				strokes.draw(frame, face, colors, source)
				if strokes.drawn.count(FaceStrokes.EYE) != face.eyes.size(): return "%d eyes of %d at %d,%d" % [strokes.drawn.count(FaceStrokes.EYE), face.eyes.size(), eye_x, eye_y]
	return ""


## Stubble becomes one even zone, darker than the skin, at every size.
func _check_beard() -> String:
	var points := _points()
	var look := _look()
	var stubble := Vector3(0.62, 0.035, 0.05)
	look.beard = stubble
	look.has_beard = true
	var colors := {}
	for size: int in [256, 128, 96, 64, 36]:
		var frame := _head(size)
		var nose := frame.project(Vector3(0.0, 0.065, 0.1)).y
		var rng := RandomNumberGenerator.new()
		for i in frame.part.size():
			if frame.part[i] != ModelAnalysis.Part.HEAD or i / size < nose: continue
			frame.color[i] = stubble + Vector3(rng.randf_range(-0.04, 0.04), 0.0, 0.0)
		var artist := PixelArtist.new(_zones, ArtistSettings.new(), size, look)
		artist.humanoid = true
		var img := artist.draw(frame, _faces([frame], points)[0])
		var chin := frame.project(Vector3(0.055, 0.02, 0.1))
		var bare := frame.project(Vector3(0.055, 0.08, 0.1)) # cheek beside the eyes
		var seen := {}
		var reach := 2 if size == 256 else 0
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1): seen[img.get_pixel(int(chin.x) + dx, int(chin.y) + dy)] = true
		if size == 128: # seen from behind the cheek the eyes are gone, the beard is not
			var turned := _faces([frame], points)[0]
			turned.eyes = [] as Array[String]
			if artist.draw(frame, turned).get_pixel(int(chin.x), int(chin.y)) != img.get_pixel(int(chin.x), int(chin.y)): return "the beard stays when no eye is visible"
		colors[size] = [seen, img.get_pixel(int(bare.x), int(bare.y))]
	for size: int in colors:
		if colors[size][0].size() != 1: return "the beard is one even zone, got %d colors at %d px" % [colors[size][0].size(), size]
		var beard: Color = colors[size][0].keys()[0]
		if Oklab.from_srgb(beard).x > Oklab.from_srgb(colors[size][1]).x - 0.06: return "the beard is darker than the skin at %d px: %s, %s" % [size, beard.to_html(), colors[size][1].to_html()]
	return ""


## Zones of a head with a face: specks become skin, a helmet stays.
func _check_zones() -> String:
	var points := _points()
	var frame := _head(64)
	var chin := frame.project(Vector3(0.0, 0.0, 0.09))
	for dx in 4:
		for dy in 2: frame.zone[(int(chin.y) + dy) * 64 + int(chin.x) - 2 + dx] = CLOTH
	var settings := ArtistSettings.new()
	settings.inner = ArtistSettings.Inner.NONE
	var faces := _faces([frame], points)
	var look := _look()
	var artist := PixelArtist.new(_zones, settings, 64, look)
	artist.humanoid = true
	var speck := artist.draw(frame, faces[0]).get_pixel(int(chin.x), int(chin.y))
	if Oklab.from_srgb(speck).y < 0.02: return "a small odd zone on the face becomes skin"
	# Lips are as dark as hair but have another hue: they are not hair.
	var green_hair := FaceLook.new()
	green_hair.skin = Vector3(0.85, 0.005, 0.02)
	green_hair.head = PackedVector3Array([green_hair.skin])
	green_hair.above = PackedVector3Array([Vector3(0.33, -0.05, 0.05)])
	var map := green_hair.zone_map(PackedVector3Array([green_hair.skin, Vector3(0.33, -0.05, 0.05), Vector3(0.45, 0.13, 0.06), Vector3(0.5, 0.0, 0.02)]))
	if map != PackedInt32Array([0, 1, 0, 0]): return "red lips and gray shadows are not green hair: %s" % map
	look.head = PackedVector3Array([_zones[SKIN], _zones[HAIR], _zones[CLOTH]]) # a third of the head: a mask
	artist = PixelArtist.new(_zones, settings, 64, look)
	artist.humanoid = true
	if Oklab.from_srgb(artist.draw(frame, faces[0]).get_pixel(int(chin.x), int(chin.y))).y > 0.0: return "a zone that covers much of the head is kept"
	return ""


## Saved points come back; damaged or foreign files are ignored.
func _check_storage() -> String:
	FacePoints.folder = "user://test_face_points"
	var points := _points()
	if FacePoints.load_for("abc") != null: return "nothing saved yet"
	if points.save_for("abc") != OK: return "points can be saved"
	var back := FacePoints.load_for("abc")
	if back == null or not back.eye_b1.is_equal_approx(points.eye_b1) or back.has_mouth != points.has_mouth: return "saved points come back"
	var path := FacePoints.path_for("abc")
	for text in ["{ not json", "[]", "{\"version\": 1}", "{\"version\": 1, \"points\": {\"eye_a\": [1, 2]}}", "{\"version\": 1, \"points\": {\"eye_a\": [1, 2, \"x\"]}}"]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		if FacePoints.load_for("abc") != null: return "a damaged file is ignored: " + text
	if FacePoints.refuse("abc") != OK or FacePoints.load_for("abc") != null or not FacePoints.is_refused("abc"): return "no face is remembered too"
	points.save_for("abc")
	if FacePoints.is_refused("abc"): return "new points replace it"
	FacePoints.forget("abc")
	if FileAccess.file_exists(path): return "forgetting removes the file"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FacePoints.folder))
	return ""


## The color reducer keeps the eyes, and is unchanged without reserved colors.
func _check_reducer() -> String:
	var points := _points()
	var frame := _head(64)
	var artist := _artist(64)
	var img := artist.draw(frame, _faces([frame], points)[0])
	var builder := PaletteBuilder.new()
	builder.add_frame(img)
	var eye: Color = artist.eye_colors[0]
	var colors := builder.build(4, PackedColorArray([eye]))
	if colors.size() != 4 or not colors.has(eye): return "the eye color must be among 4 colors: %s" % colors
	var at := frame.project(points.eye_a)
	if _dark_spots(builder.apply(img), artist.face_mask, 0.3) != 2: return "both eyes survive 4 colors"
	if PaletteBuilder.new().build(4, PackedColorArray([eye])).size() != 0: return "no frames, no palette"
	var one := builder.build(1, PackedColorArray([eye, Color.WHITE]))
	if one.size() != 1: return "never more colors than asked"
	return ""


## Front view picture: pixel to point and back, and the colors read from it.
func _check_view() -> String:
	var view := FaceView.new()
	view.size = 200
	view.lens = 0.05
	view.depth_start = 4.0
	view.depth_span = 2.0
	view.camera = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 5.0))
	view.anchor = Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3.ONE * 0.5), Vector3(0.0, 0.9, 0.0))
	view.color = Image.create(200, 200, false, Image.FORMAT_RGBA8)
	view.data = Image.create(200, 200, false, Image.FORMAT_RGBA8)
	var depth := 0.5 * 191.0
	for y in range(20, 180):
		for x in range(20, 180):
			view.color.set_pixel(x, y, Color8(64 + 150, 64 + 110, 64 + 90))
			view.data.set_pixel(x, y, Color8(64 + int(depth), 64 + int(fposmod(depth, 1.0) * 191.0), 64 + 8))
	if view.is_covered(Vector2(5, 5)) or not view.is_covered(Vector2(100, 100)): return "covered pixels"
	var point := view.point_at(Vector2(140, 60))
	var world := view.anchor * point
	if absf(world.z) > 0.001 or not is_equal_approx(snappedf(world.x, 0.0001), 0.1012) or not is_equal_approx(snappedf(world.y, 0.0001), 1.0987): return "point under a pixel: %s" % world
	if view.pixel_of(point).distance_to(Vector2(140.5, 60.5)) > 0.05: return "and back: %s" % view.pixel_of(point)
	var got := view.color_at(Vector2(100, 100), 3)
	if got.distance_to(Oklab.from_srgb(Color(150 / 191.0, 110 / 191.0, 90 / 191.0))) > 0.01: return "colors are decoded"
	var face := FacePoints.from_clicks(view.point_at(Vector2(70, 80)), view.point_at(Vector2(130, 80)), view.point_at(Vector2(80, 140)), view.point_at(Vector2(120, 140)), view.up())
	var look := FaceLook.from_view(view, face)
	if look == null or look.skin.distance_to(got) > 0.01 or look.eyes.is_empty() or look.head.is_empty(): return "the look of an even face is its skin"
	return ""


## Clicks in the dialog: two eyes are enough, a third is the mouth, undo goes back.
func _check_dialog() -> String:
	var view := FaceView.new()
	view.size = 200
	view.lens = 0.05
	view.depth_start = 4.0
	view.depth_span = 2.0
	view.camera = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 5.0))
	view.color = Image.create(200, 200, false, Image.FORMAT_RGBA8)
	view.color.fill_rect(Rect2i(0, 20, 200, 180), Color8(200, 160, 140))
	view.data = Image.create(200, 200, false, Image.FORMAT_RGBA8)
	view.data.fill_rect(Rect2i(0, 20, 200, 180), Color8(64 + 95, 64 + 95, 72))
	var dialog := FacePointsDialog.new()
	root.add_child(dialog)
	dialog.show_view(view)
	if not dialog.get_ok_button().disabled: return "nothing to confirm yet"
	dialog.click(Vector2(130, 80)) # eyes in the wrong order
	dialog.click(Vector2(100, 5)) # outside the model
	if dialog.click_count() != 1: return "a click beside the model is ignored"
	dialog.click(Vector2(70, 80))
	if dialog.get_ok_button().disabled: return "two eyes are enough"
	var chosen := dialog.chosen_points()
	if view.pixel_of(chosen.eye_a).x > view.pixel_of(chosen.eye_b).x or chosen.has_mouth: return "the eyes are put in order"
	dialog.click(Vector2(100, 140))
	chosen = dialog.chosen_points()
	if not chosen.has_mouth or absf((view.pixel_of(chosen.mouth0).x + view.pixel_of(chosen.mouth1).x) * 0.5 - 100.0) > 1.0: return "one click on the mouth gives its middle"
	dialog.undo()
	dialog.undo()
	if dialog.click_count() != 1 or not dialog.get_ok_button().disabled: return "undo removes the last click"
	var asked := [false]
	dialog.automatic_requested.connect(func() -> void: asked[0] = true)
	dialog.automatic_button.pressed.emit()
	if not asked[0]: return "the face can be looked for again"
	dialog.queue_free()
	return ""


## Picture of a ball, with a painter called for every covered pixel (position -1..1, skin color).
func _ball(skin: Color, paint: Callable) -> FaceView:
	var view := FaceView.new()
	view.size = 400
	view.lens = 0.05
	view.depth_start = 4.0
	view.depth_span = 2.0
	view.camera = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 5.0))
	view.color = Image.create(400, 400, false, Image.FORMAT_RGBA8)
	view.data = Image.create(400, 400, false, Image.FORMAT_RGBA8)
	for y in 400:
		for x in 400:
			var at := Vector2((x + 0.5) / 200.0 - 1.0, (y + 0.5) / 200.0 - 1.0)
			if (at / Vector2(0.72, 0.9)).length() > 1.0: continue
			var c: Color = paint.call(at, skin)
			view.color.set_pixel(x, y, Color8(64 + int(c.r * 191), 64 + int(c.g * 191), 64 + int(c.b * 191)))
			view.data.set_pixel(x, y, Color8(64 + 95, 64 + 95, 72))
	return view


## A simple face: hair, eyes with white and iris, brows, nose, mouth.
func _paint_face(at: Vector2, skin: Color) -> Color:
	var side := Vector2(absf(at.x), at.y)
	if at.y < -0.55: return skin.darkened(0.75)
	if side.distance_to(Vector2(0.28, -0.05)) < 0.05: return Color(0.1, 0.08, 0.06)
	if ((side - Vector2(0.28, -0.05)) / Vector2(0.13, 0.07)).length() < 1.0: return Color(0.95, 0.95, 0.92)
	if absf(side.x - 0.28) < 0.17 and absf(at.y + 0.24) < 0.03: return skin.darkened(0.7)
	if absf(at.x) < 0.2 and absf(at.y - 0.55) < 0.03: return skin.darkened(0.45)
	if absf(at.x) < 0.06 and absf(at.y - 0.27) < 0.02: return skin.darkened(0.2)
	return skin


## A yellow mask with big slanted eye holes.
func _paint_mask(at: Vector2, skin: Color) -> Color:
	var side := Vector2(absf(at.x), at.y)
	if ((side - Vector2(0.28, -0.05)) / Vector2(0.24, 0.1)).length() < 1.0: return Color(0.2, 0.35, 0.3)
	return skin


## The width of the eyes is measured: big ones are taken from the model at sizes where human eyes are marks.
func _check_wide_eyes() -> String:
	var clicks: Array[Vector2] = [Vector2(144, 190), Vector2(256, 190), Vector2(160, 310), Vector2(240, 310)]
	var scales: Array[float] = []
	for paint: Callable in [_paint_face, _paint_mask]:
		var view := _ball(Color(0.9, 0.8, 0.3), paint)
		var places := clicks.map(view.point_at)
		var look := FaceLook.from_view(view, FacePoints.from_clicks(places[0], places[1], places[2], places[3], view.up()))
		if look == null: return "the painted face can be read"
		scales.append(look.eye_scale)
	if not is_equal_approx(scales[0], 1.0): return "human eyes keep their width, got %.2f" % scales[0]
	if scales[1] < 1.5: return "mask eyes are wide, got %.2f" % scales[1]
	var frames: Array[ArtistFrame] = [_head(128)]
	if _points().faces_for(frames)[0].real: return "human eyes are marks at 128 px"
	for size: int in [128, 64, 36]:
		frames = [_head(size)]
		if not _points().with_eyes(scales[1]).faces_for(frames)[0].mask: return "wide eyes make a mask"
		if _points().faces_for(frames)[0].mask: return "human eyes make no mask"
		if not _points().with_eyes(scales[1]).faces_for(frames)[0].real: return "mask eyes come from the model at %d px" % size
	return ""


## Eyes are found on faces of any color, never on things without a face.
func _check_detection() -> String:
	for skin: Color in [Color(0.95, 0.78, 0.66), Color(0.36, 0.23, 0.16), Color(0.35, 0.62, 0.3)]:
		var view := _ball(skin, _paint_face)
		var found := FaceFinder.detect(view)
		if found.confidence < FaceFinder.ENOUGH: return "face with skin %s: confidence %.2f" % [skin, found.confidence]
		for i in 2:
			var eye: Vector2 = view.pixel_of(found.points.eye_b if i == 1 else found.points.eye_a) / 400.0
			if eye.distance_to(Vector2(0.64 if i == 1 else 0.36, 0.475)) > 0.04: return "eye %d of skin %s is at %s" % [i, skin, eye]
	var skin := Color(0.8, 0.5, 0.3)
	var others := {
		"plain ball": func(_at: Vector2, c: Color) -> Color: return c,
		"shaded ball": func(at: Vector2, c: Color) -> Color: return c.darkened(clampf(at.length() * 0.6, 0.0, 1.0)),
		"rings": func(at: Vector2, c: Color) -> Color: return c.darkened(0.7) if fposmod(at.y * 4.0, 1.0) < 0.5 else c,
		"stripes": func(at: Vector2, c: Color) -> Color: return c.darkened(0.7) if fposmod(at.x * 4.0, 1.0) < 0.5 else c,
		"dots": func(at: Vector2, c: Color) -> Color: return c.darkened(0.7) if Vector2(fposmod(at.x * 4.0, 1.0) - 0.5, fposmod(at.y * 4.0, 1.0) - 0.5).length() < 0.25 else c,
		"one eye": func(at: Vector2, c: Color) -> Color: return Color.BLACK if at.distance_to(Vector2(0.28, -0.05)) < 0.1 else c,
	}
	for key: String in others:
		var confidence: float = FaceFinder.detect(_ball(skin, others[key])).confidence
		if confidence >= FaceFinder.ENOUGH: return "%s is no face, got %.2f" % [key, confidence]
	return ""


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	await process_frame
	for check: Callable in [_check_projection, _check_clicks, _check_layout, _check_eyes, _check_strokes, _check_zones, _check_wide_eyes, _check_tiny_face, _check_beard, _check_storage, _check_reducer, _check_view, _check_dialog, _check_detection]:
		var error: String = check.call()
		if error != "": return "%s: %s" % [check.get_method(), error]
	return ""


func _init() -> void:
	var error := await _run()
	if error != "":
		push_error("TEST FAILED: " + error)
		quit(1)
		return
	print("test_face_points OK")
	quit()
