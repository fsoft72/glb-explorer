extends SceneTree
## Dev tool (needs a real display): checks the pixel artist buffers and writes before/after sheets.
## Usage: godot --path . -s tools/artist_check.gd -- buffers
##        godot --path . -s tools/artist_check.gd -- <model.glb> <out name> [sizes 36,64,96,256] [animation] [frames] [settings]
## settings: variants drawn from the same data, for example "detail=0.0,precision=0.0;thickness=2",
## saved below each other in <out name>_<size>_settings.png.
## ARTIST_FACES=<folder> uses the face points saved there instead of the user's own.
## ARTIST_NO_FACE=1 draws without a face; ARTIST_CLOSE=2.0 shows the upper part that many times larger.
## Sheets go to tests/out/artist/<out name>_<size>.png: direct render above, pixel artist below,
## at native size. A model without the animation is shown as a turntable.

const OUT_DIR := "res://tests/out/artist"
const BACKGROUND := Color8(112, 120, 130)
const VIEW := Vector2(800, 800)

var _failures := 0


## Report one check.
func _expect(ok: bool, text: String) -> void:
	print("ok      " if ok else "FAILED  ", text)
	if not ok: _failures += 1


## Quad facing +Z with a flat color or a texture.
func _quad(color: Color, at: Vector3, texture: Texture2D = null) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.albedo_texture = texture
	if texture != null: material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.8)
	quad.material = material
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position = at
	return mi


## Known colors, depths, normals and a cutout texture through the whole chain.
func _check_buffers() -> void:
	var holes := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	holes.fill_rect(Rect2i(0, 0, 4, 8), Color.WHITE)
	var model := Node3D.new()
	var colors: Array[Color] = [Color8(200, 40, 30), Color8(30, 60, 20), Color8(90, 130, 220), Color8(250, 250, 250)]
	var spots: Array[Vector3] = [Vector3(-0.5, 0.5, 0.0), Vector3(0.5, 0.5, -0.4), Vector3(-0.5, -0.5, 0.4), Vector3(0.5, -0.5, 0.0)]
	for i in 4: model.add_child(_quad(colors[i], spots[i], ImageTexture.create_from_image(holes) if i == 3 else null))
	var away := _quad(Color.BLACK, Vector3(0, 0, 0.5))
	away.rotation.y = PI
	model.add_child(away) # one-sided and seen from behind: invisible
	root.add_child(model)
	var analysis := ModelAnalysis.analyse(model, [])
	var buffers := ArtistBuffers.new()
	root.add_child(buffers)
	buffers.bind_model(model, [], analysis)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 0, 6)
	cam.fov = rad_to_deg(2.0 * atan(1.0 / 6.0)) # the plane z = 0 is 2 units wide in the frame
	var settings := ArtistSettings.new()
	var frames := await buffers.render(cam, VIEW, null, &"", PackedFloat32Array([0.0, 0.0]), 64, settings, func() -> bool: return false)
	_expect(frames.size() == 2, "two frames rendered (%s)" % buffers.last_error)
	if frames.is_empty(): return
	for each in frames: each.unpack()
	var frame := frames[0]
	var zones := analysis.zones_for(settings.precision)
	var cells: Array[Vector2i] = [Vector2i(16, 16), Vector2i(48, 16), Vector2i(15, 49), Vector2i(41, 48)]
	for i in 4:
		var at := cells[i].y * 64 + cells[i].x
		var got := Oklab.to_srgb(frame.color[at])
		var off := maxi(maxi(absi(got.r8 - colors[i].r8), absi(got.g8 - colors[i].g8)), absi(got.b8 - colors[i].b8))
		_expect(off <= 2, "color %d: %s is %s" % [i, got.to_html(false), colors[i].to_html(false)])
		_expect(zones[frame.zone[at]].distance_to(Oklab.from_srgb(colors[i])) < 0.02, "zone %d is its own color" % i)
		_expect(frame.part[at] == 2 + i, "part %d, got %d" % [i, frame.part[at]])
		_expect(is_equal_approx(frame.coverage[at], 1.0), "pixel %d covered" % i)
		_expect(absf(frame.shade[at] - 0.56) < 0.03, "light on a surface facing the camera: %.3f" % frame.shade[at])
	var wanted := 0.4 * analysis.scale
	_expect(absf(frame.depth[cells[1].y * 64 + cells[1].x] - frame.depth[cells[0].y * 64 + cells[0].x] - wanted) < 0.01, "depth difference")
	_expect(frame.coverage[48 * 64 + 56] == 0.0, "the cutout half is empty")
	_expect(frame.coverage[32 * 64 + 32] < 0.5, "the gap between the quads is empty")
	var same := frames[0].color == frames[1].color and frames[0].zone == frames[1].zone and frames[0].shade == frames[1].shade
	_expect(same, "both frames are the same (no pass is one frame late)")
	var again := await buffers.reduce_again(settings, func() -> bool: return false)
	for each in again: each.unpack()
	_expect(again.size() == 2 and again[0].color == frame.color and again[0].zone == frame.zone and again[0].shade == frame.shade and again[0].depth == frame.depth, "kept buffers give the same frame")
	model.queue_free()


## Roughness and glow: three balls side by side, glossy, dull and glowing.
func _check_surfaces() -> void:
	var model := Node3D.new()
	for i in 3:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.3, 0.3, 0.3)
		material.roughness = 0.1 if i == 0 else 0.9
		material.emission_enabled = i == 2
		material.emission = Color(0.4, 0.1, 0.1)
		var ball := SphereMesh.new()
		ball.radius = 0.3
		ball.height = 0.6
		ball.material = material
		var mi := MeshInstance3D.new()
		mi.mesh = ball
		mi.position.x = (i - 1) * 0.65
		model.add_child(mi)
	root.add_child(model)
	var buffers := ArtistBuffers.new()
	root.add_child(buffers)
	buffers.bind_model(model, [], ModelAnalysis.analyse(model, []))
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 0, 6)
	cam.fov = rad_to_deg(2.0 * atan(1.0 / 6.0))
	var frames := await buffers.render(cam, VIEW, null, &"", PackedFloat32Array([0.0]), 96, ArtistSettings.new(), func() -> bool: return false)
	_expect(frames.size() == 1, "balls rendered (%s)" % buffers.last_error)
	if frames.is_empty(): return
	frames[0].unpack()
	var mirrored := PackedFloat32Array([0.0, 0.0, 0.0])
	var darkest := PackedFloat32Array([1.0, 1.0, 1.0])
	for i in frames[0].part.size():
		if frames[0].coverage[i] < 0.9: continue
		var ball := clampi((i % 96) / 32, 0, 2)
		mirrored[ball] += frames[0].gloss[i]
		darkest[ball] = minf(darkest[ball], frames[0].shade[i])
	_expect(mirrored[0] >= 2.0 and mirrored[1] == 0.0 and mirrored[2] == 0.0, "only the glossy ball mirrors the light: %s" % mirrored)
	_expect(darkest[2] >= 0.5 and darkest[1] < 0.0, "a glowing ball has no shadow: %s" % darkest)
	model.queue_free()


## Draw a model at several sizes with the direct render above and the artist below.
func _make_sheets(args: PackedStringArray) -> void:
	var loaded := ModelLoader.load_glb(args[0])
	if loaded.root == null:
		print("skipped: ", loaded.error)
		return
	var viewer := Viewer.new()
	root.add_child(viewer)
	viewer.show_model(loaded)
	var start := Time.get_ticks_msec()
	var analysis := ModelAnalysis.analyse(loaded.root, loaded.skeletons)
	var buffers := ArtistBuffers.new()
	root.add_child(buffers)
	buffers.bind_model(loaded.root, loaded.skeletons, analysis)
	print("analysis and copies: %d ms" % (Time.get_ticks_msec() - start))
	var points := FacePoints.load_for(FileAccess.get_sha256(args[0]))
	if points == null and not OS.has_environment("ARTIST_NO_FACE"):
		var found := await buffers.find_face()
		if found.confidence >= FaceFinder.ENOUGH: points = found.points
	var look: FaceLook = null
	if points != null:
		var view := await buffers.render_points(points)
		if view != null: look = FaceLook.from_view(view, points)
	print("face: ", "none" if look == null else "yes, eye width %.2f" % look.eye_scale)
	var direct := FrameRenderer.new()
	root.add_child(direct)
	direct.setup(viewer.get_world_3d())
	var anim := StringName(args[3]) if args.size() > 3 else &""
	var player: AnimationPlayer = loaded.anim_player
	var use_anim := player != null and anim != &"" and player.has_animation(anim)
	var count := int(args[4]) if args.size() > 4 else 8
	var times := SpritesheetBuilder.times_for_count(player.get_animation(anim).length, count) if use_anim else PackedFloat32Array([0.0])
	var sizes := args[2].split(",") if args.size() > 2 else PackedStringArray(["36", "64", "96", "256"])
	var never := func() -> bool: return false
	var bounds: AABB = loaded.bounds
	viewer.camera.frame(Vector3.ZERO, bounds.size.length() * 0.5)
	viewer.camera.fov = 25.0
	var direction := Vector3(sin(0.6), 0.25, cos(0.6)).normalized()
	viewer.camera.look_at_from_position(direction * bounds.size.length() * 2.4, Vector3.ZERO)
	viewer.set_process(false)
	for text in sizes:
		var size := int(text)
		var settings := ArtistSettings.new()
		await _fit(viewer, buffers, player if use_anim else null, anim, times, size)
		if OS.has_environment("ARTIST_CLOSE"): _move_closer(viewer.camera, float(OS.get_environment("ARTIST_CLOSE")))
		direct.set_frame_size(size)
		var before: Array[Image] = []
		var data: Array[ArtistFrame] = []
		start = Time.get_ticks_msec()
		# Zone ids in the data belong to one precision, so every precision needs its own data.
		var collect := func(wanted: ArtistSettings) -> Array[ArtistFrame]:
			if use_anim: return await buffers.render(viewer.camera, VIEW, player, anim, times, size, wanted, never)
			var found: Array[ArtistFrame] = []
			for i in count:
				viewer.set_model_rotation(Vector3(0, i * 360.0 / count, 0))
				found.append_array(await buffers.render(viewer.camera, VIEW, null, &"", times, size, wanted, never))
			viewer.set_model_rotation(Vector3.ZERO)
			return found
		data = await collect.call(settings)
		var rendered := Time.get_ticks_msec()
		var artist := PixelArtist.new(analysis.zones_for(settings.precision), settings, size, look)
		artist.humanoid = analysis.humanoid
		var faces: Array[Dictionary] = []
		if look != null: faces = points.with_eyes(look.eye_scale).faces_for(data)
		var after: Array[Image] = []
		for i in data.size():
			after.append(artist.draw(data[i], faces[i] if look != null else {}))
			if look != null: _check_eyes(data[i], faces[i], artist.face_mask, i)
		print("%s %d px: %d frames, render %d ms, draw %d ms (%s)" % [args[1], size, data.size(), rendered - start, Time.get_ticks_msec() - rendered, buffers.last_error])
		if use_anim: before = await direct.render_frames(viewer.camera, VIEW, player, anim, times, never)
		else:
			for i in count:
				viewer.set_model_rotation(Vector3(0, i * 360.0 / count, 0))
				before.append_array(await direct.render_frames(viewer.camera, VIEW, null, &"", times, never))
		viewer.set_model_rotation(Vector3.ZERO)
		if args.size() > 5: await _save_variants(args[5], collect, analysis, look, faces, "%s/%s_%d_settings.png" % [OUT_DIR, args[1], size])
		_save_pair(before, after, size, "%s/%s_%d.png" % [OUT_DIR, args[1], size])


## Draw the same frames once per variant of the settings, one row each.
func _save_variants(text: String, collect: Callable, analysis: ModelAnalysis, look: FaceLook, faces: Array[Dictionary], path: String) -> void:
	var rows: Array[Array] = []
	var by_precision := {}
	var size := 0
	for variant in text.split(";"):
		var settings := ArtistSettings.new()
		for pair in variant.split(",", false):
			var parts := pair.split("=")
			assert(parts.size() == 2 and parts[0] in settings, "unknown setting: " + pair)
			settings.set(parts[0], Color(parts[1]) if settings.get(parts[0]) is Color else str_to_var(parts[1]))
		if not by_precision.has(settings.precision): by_precision[settings.precision] = await collect.call(settings)
		var data: Array[ArtistFrame] = by_precision[settings.precision]
		size = data[0].size
		var artist := PixelArtist.new(analysis.zones_for(settings.precision), settings, size, look)
		artist.humanoid = analysis.humanoid
		var row: Array[Image] = []
		for i in data.size(): row.append(artist.draw(data[i], faces[i] if look != null else {}))
		rows.append(row)
	_save_rows(rows, size, path)


## Report a frame in which an eye that should be visible was not drawn apart from the other one.
func _check_eyes(frame: ArtistFrame, face: Dictionary, mask: PackedByteArray, index: int) -> void:
	if face.real: return # the features come from the texture: judged by eye
	var ids := PackedInt32Array()
	ids.resize(mask.size())
	for i in mask.size(): ids[i] = 1 if mask[i] == FaceStrokes.EYE else -1
	var found: int = PixelOps.label(ids, frame.size, true).sizes.size()
	if found == face.eyes.size(): return
	_failures += 1
	print("FAILED  frame %d at %d px: %d of %d eyes (turned %.0f degrees)" % [index, frame.size, found, face.eyes.size(), face.yaw])


## Point the camera so the drawn figure (with its real proportions at this size) fills the frame.
func _fit(viewer: Viewer, buffers: ArtistBuffers, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, size: int) -> void:
	var camera := viewer.camera
	for i in FrameFit.PASS_LIMIT:
		var boxes: Array[Rect2i] = []
		for turn in ([0] if player != null else [0, 90, 180, 270]):
			viewer.set_model_rotation(Vector3(0, turn, 0))
			for frame in await buffers.render(camera, VIEW, player, anim, times, size, ArtistSettings.new(), func() -> bool: return false):
				boxes.append(frame.used_rect())
		viewer.set_model_rotation(Vector3.ZERO)
		var adjustment := FrameFit.adjustment(FrameFit.merge_boxes(boxes), size, 0, 1)
		if adjustment.done: return
		var distance := camera.global_position.length()
		var pixel := 2.0 * distance * tan(deg_to_rad(camera.fov) * 0.5) / size
		camera.global_position += (camera.basis.x * adjustment.shift.x - camera.basis.y * adjustment.shift.y) * pixel + camera.basis.z * distance * (adjustment.scale - 1.0)


## Narrow the view around the upper part of the figure.
func _move_closer(camera: Camera3D, times: float) -> void:
	var half := camera.global_position.length() * tan(deg_to_rad(camera.fov) * 0.5)
	camera.global_position += camera.global_basis.y * half * (1.0 - 1.0 / times) * 0.95
	camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(camera.fov) * 0.5) / times))


## Save two rows of frames over the comparison background.
func _save_pair(before: Array[Image], after: Array[Image], size: int, path: String) -> void:
	_save_rows([before, after], size, path)


## Save rows of frames over the comparison background.
func _save_rows(rows: Array[Array], size: int, path: String) -> void:
	var sheet := Image.create(size * rows[0].size(), size * rows.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(BACKGROUND)
	for row in rows.size():
		for i in rows[row].size(): sheet.blend_rect(rows[row][i], Rect2i(0, 0, size, size), Vector2i(i * size, row * size))
	sheet.save_png(path)


func _init() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	if OS.has_environment("ARTIST_FACES"): FacePoints.folder = OS.get_environment("ARTIST_FACES")
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "buffers":
		await _check_buffers()
		await _check_surfaces()
	elif args.size() >= 2: await _make_sheets(args)
	else: print("see the header of this file for the arguments")
	quit(1 if _failures > 0 else 0)
