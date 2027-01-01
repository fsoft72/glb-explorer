class_name ModelAnalysis
extends RefCounted
## One-time analysis of a model: body part of every bone, color zones of its surface, scale.

enum Part { NONE, HEAD, NECK, LEFT_HAND, RIGHT_HAND, LEFT_ARM, RIGHT_ARM, LEFT_FOOT, RIGHT_FOOT, LEFT_LEG, RIGHT_LEG, TORSO }

const FIRST_CHAIN_PART := 2 ## 1 stays reserved for a head.
const LAST_PART := 23
const FIRST_FINGER := 12 ## Five left fingers, then five right ones, thumb first.
const LAST_FINGER := 21 ## Above it: parts of a person's model that are not the person.
const FINGERS: Array[String] = ["thumb", "index", "middle", "ring", "pinky"]
const FINGER_JOINTS := 4
const NORMAL_SIDE := 1.9 ## Largest side of the model in normalized units.
const SAMPLE_COUNT := 20000
const SAMPLE_TEXTURE_SIDE := 512 ## Textures are averaged down to this, so weave and noise do not become zones.
const SAMPLE_SEED := 1
const COLOR_WEIGHTS := Vector3(0.75, 2.2, 2.2) ## Hue counts more than lightness.
const SAMPLE_GRID := 0.012 ## Samples closer than this (weighted Oklab) are merged.
const SEED_SHARE := 0.0075 ## Smallest share of the surface that can start a zone.
const TINY_SHARE := 0.0008 ## A color found nowhere else (a gem, an eye) needs only this share...
const TINY_DISTANCE := 0.14 ## ...when it is this far from every zone.
const MIN_ZONE_DISTANCE := 0.06
const REFINE_ROUNDS := 25
const MIN_ZONES := 8
const MAX_ZONES := 25
const NEUTRAL := Vector3(0.6, 0.0, 0.0)
const FINGER_WORDS: Array[String] = ["hand", "wrist", "palm", "thumb", "index", "middle", "ring", "pinky", "finger"]
const ARM_WORDS: Array[String] = ["arm", "elbow"]
const FOOT_WORDS: Array[String] = ["foot", "toe", "ankle", "ball"]
const LEG_WORDS: Array[String] = ["leg", "thigh", "calf", "shin", "knee"]
const HEAD_WORDS: Array[String] = ["head", "jaw", "eye", "hair", "skull"]
const TORSO_WORDS: Array[String] = ["hips", "pelvis", "spine", "chest", "shoulder", "clavicle", "torso", "abdomen"]

var bone_parts: Array[PackedInt32Array] = [] ## Part id per bone, one array per skeleton.
var humanoid := false
var scale := 1.0 ## Model units to normalized units.
var colors := PackedVector3Array() ## Distinct surface colors (Oklab).
var _weights := PackedFloat32Array() ## Share of the surface of each color.
var _zone_cache := {} ## Zone limit to zones.


## Analyse a model (must not be called per frame: it reads meshes and textures).
static func analyse(root: Node3D, skeletons: Array) -> ModelAnalysis:
	var out := ModelAnalysis.new()
	for skeleton: Skeleton3D in skeletons: out._add_skeleton(skeleton)
	var side: float = ModelLoader.compute_bounds(root).get_longest_axis_size()
	if side > 0.0: out.scale = NORMAL_SIDE / side
	out._sample_colors(root)
	return out


## Body part of a bone from its name, 0 when the name says nothing.
static func part_for_bone(bone_name: String) -> int:
	var text := bone_name.to_snake_case().replace(":", "_").replace(".", "_").replace(" ", "_").replace("-", "_").replace("armature", "")
	if _has_word(text, HEAD_WORDS): return Part.HEAD
	if text.contains("neck"): return Part.NECK
	if _has_word(text, TORSO_WORDS): return Part.TORSO
	var words := text.split("_", false)
	var left := text.contains("left") or words.has("l")
	if not left and not text.contains("right") and not words.has("r"): return Part.NONE
	if _has_word(text, FINGER_WORDS): return Part.LEFT_HAND if left else Part.RIGHT_HAND
	if _has_word(text, ARM_WORDS): return Part.LEFT_ARM if left else Part.RIGHT_ARM
	if _has_word(text, FOOT_WORDS): return Part.LEFT_FOOT if left else Part.RIGHT_FOOT
	if _has_word(text, LEG_WORDS): return Part.LEFT_LEG if left else Part.RIGHT_LEG
	return Part.NONE


## True when the bone names describe a person: a head, both hands and both feet.
static func is_humanoid(skeleton: Skeleton3D) -> bool:
	var named := _named_parts(skeleton)
	for part in [Part.HEAD, Part.LEFT_HAND, Part.RIGHT_HAND, Part.LEFT_FOOT, Part.RIGHT_FOOT]:
		if not named.has(part): return false
	return true


## Bones of every finger from the palm outwards: ten lists, left thumb to right pinky. A hand
## whose five fingers are not all there gets empty lists.
static func finger_chains(skeleton: Skeleton3D) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	for i in FINGERS.size() * 2: out.append(PackedInt32Array())
	for bone in parents_first(skeleton):
		var hand := part_for_bone(skeleton.get_bone_name(bone))
		if hand != Part.LEFT_HAND and hand != Part.RIGHT_HAND: continue
		var text := skeleton.get_bone_name(bone).to_lower()
		for i in FINGERS.size():
			if not text.contains(FINGERS[i]): continue
			var chain := i + (FINGERS.size() if hand == Part.RIGHT_HAND else 0)
			if out[chain].size() < FINGER_JOINTS: out[chain].append(bone)
			break
	for first: int in [0, FINGERS.size()]:
		var fingers := out.slice(first, first + FINGERS.size())
		if fingers.all(func(chain: PackedInt32Array) -> bool: return chain.size() >= 2): continue
		for i in FINGERS.size(): out[first + i] = PackedInt32Array()
	return out


## Joint positions of a finger completed to FINGER_JOINTS by going straight on.
static func finger_joints(found: PackedVector3Array) -> PackedVector3Array:
	var out := found.duplicate()
	while out.size() >= 2 and out.size() < FINGER_JOINTS: out.append(out[-1] * 2.0 - out[-2])
	return out


## Finger (0 = thumb) whose bones are nearest to a point of the rest pose, -1 for the palm.
static func finger_at(point: Vector3, joints: Array[PackedVector3Array]) -> int:
	var best := INF
	var found := -1
	for finger in joints.size():
		for j in joints[finger].size() - 1:
			var from := joints[finger][j]
			var along := joints[finger][j + 1] - from
			var position := (point - from).dot(along) / maxf(along.length_squared(), 1e-12)
			var distance := point.distance_to(from + along * clampf(position, 0.0, 1.0))
			if distance >= best: continue
			best = distance
			found = -1 if j == 0 and position < 0.0 else finger
	return found


## Tones of a zone from dark to light; entry 0 is its line color. Shadows turn cooler and a bit
## more saturated, lights warmer. The more saturated the base, the smaller the shift, so orange
## stays orange. Dark bases are lifted and spread, so black shapes stay readable.
static func ramp(base: Vector3, tones: int, skin: bool) -> PackedVector3Array:
	var dark := clampf((0.38 - base.x) / 0.2, 0.0, 1.0)
	var middle := base.x + 0.05 * dark
	var tint := Vector2(base.y, base.z) * lerpf(1.0, 0.88, dark)
	var shift := clampf(1.0 - tint.length() / 0.2, 0.0, 1.0)
	var down := 0.21 if skin else lerpf(0.30, 0.42, dark)
	var up := 0.10 if skin else lerpf(0.17, 0.34, dark)
	var out := PackedVector3Array([Vector3.ZERO])
	for i in tones:
		var p := (-0.9 if i == 0 else 0.25) if tones == 2 else lerpf(-1.0, 1.0, float(i) / maxi(tones - 1, 1))
		var lightness := maxf(middle, 0.1) * (1.0 + (down if p < 0.0 else up) * p) + 0.02 * p
		var saturation := 1.0 - 0.12 * p * (shift if p < 0.0 else 1.0)
		var offset := Vector2(-0.004 if skin else 0.004, -0.016) * -p * shift if p < 0.0 else Vector2(0.0, 0.012) * p
		var color := tint * saturation + offset
		out.append(Vector3(minf(lightness, 0.97 - 0.01 * (tones - 1 - i)), color.x, color.y))
	var line := minf(maxf(middle * (0.46 if skin else 0.42), 0.15), out[1].x - 0.02)
	out[0] = Vector3(line, tint.x * 0.75 + (0.006 if skin else 0.004) * shift, tint.y * 0.55 - 0.006 * shift)
	return out


## Color zones (Oklab) for a precision slider position. The same model always gives the same zones.
func zones_for(precision: float) -> PackedVector3Array:
	var limit := clampi(roundi(8.0 + 12.0 * ArtistSettings.factor(precision)), MIN_ZONES, MAX_ZONES)
	if not _zone_cache.has(limit): _zone_cache[limit] = _make_zones(limit)
	return _zone_cache[limit]


## Mesh to analyse or draw: the original one when a view mode replaced it.
static func source_mesh(mi: MeshInstance3D) -> Mesh:
	return mi.get_meta(ViewModes.META_ORIG) if mi.has_meta(ViewModes.META_ORIG) else mi.mesh


## Material of a surface, ignoring the override set by the view modes.
static func surface_material(mi: MeshInstance3D, mesh: Mesh, surface: int) -> Material:
	var own: Material = mi.get_surface_override_material(surface) if surface < mi.get_surface_override_material_count() else null
	return own if own != null else mesh.surface_get_material(surface)


## True when the text contains one of the words.
static func _has_word(text: String, words: Array[String]) -> bool:
	for word in words: if text.contains(word): return true
	return false


## Add the part of every bone of a skeleton: by name for a person, by bone chain otherwise.
func _add_skeleton(skeleton: Skeleton3D) -> void:
	var person := is_humanoid(skeleton)
	humanoid = humanoid or person
	bone_parts.append(_fill_unknown(skeleton, _named_parts(skeleton)) if person else _chain_parts(skeleton))


## Part of every bone by name alone.
static func _named_parts(skeleton: Skeleton3D) -> PackedInt32Array:
	var out := PackedInt32Array()
	for bone in skeleton.get_bone_count(): out.append(part_for_bone(skeleton.get_bone_name(bone)))
	return out


## Bones in an order where every parent comes before its children.
static func parents_first(skeleton: Skeleton3D) -> PackedInt32Array:
	var order := skeleton.get_parentless_bones()
	var i := 0
	while i < order.size():
		order.append_array(skeleton.get_bone_children(order[i]))
		i += 1
	return order


## Unknown bones of a person join the part of their parent (the torso at the root).
static func _fill_unknown(skeleton: Skeleton3D, named: PackedInt32Array) -> PackedInt32Array:
	for bone in parents_first(skeleton):
		if named[bone] != Part.NONE: continue
		var parent := skeleton.get_bone_parent(bone)
		named[bone] = named[parent] if parent >= 0 else Part.TORSO
	return named


## One part per bone chain between branches; when ids run out a chain joins its parent.
static func _chain_parts(skeleton: Skeleton3D) -> PackedInt32Array:
	var parts := PackedInt32Array()
	parts.resize(skeleton.get_bone_count())
	var next := FIRST_CHAIN_PART
	for bone in parents_first(skeleton):
		var parent := skeleton.get_bone_parent(bone)
		var continues := parent >= 0 and skeleton.get_bone_children(parent).size() == 1
		if continues or (next > LAST_PART and parent >= 0):
			parts[bone] = parts[parent]
			continue
		parts[bone] = mini(next, LAST_PART)
		next += 1
	return parts


## Collect the surface colors of every mesh, weighted by area, merged on a fine grid.
func _sample_colors(root: Node3D) -> void:
	var surfaces: Array[Dictionary] = []
	var total := 0.0
	for node in ModelLoader.find_nodes(root, &"MeshInstance3D"):
		var mi := node as MeshInstance3D
		var mesh := source_mesh(mi)
		if mesh == null: continue
		for s in mesh.get_surface_count():
			var surface := _surface_triangles(mesh, s)
			if surface.area <= 0.0: continue
			surface["material"] = surface_material(mi, mesh, s)
			total += surface.area
			surfaces.append(surface)
	var rng := RandomNumberGenerator.new()
	rng.seed = SAMPLE_SEED
	var merged := {}
	var images := {} # textures are often shared by many surfaces
	for surface in surfaces:
		var count := maxi(ceili(SAMPLE_COUNT * surface.area / total), 200)
		_sample_surface(surface, count, surface.area / total / count, rng, merged, images)
	var sum := 0.0
	for key in merged: sum += merged[key][1]
	for key in merged:
		colors.append(merged[key][0] / merged[key][1])
		_weights.append(merged[key][1] / sum)


## Triangles to sample on a surface: { arrays, triangles (first corner of each), cumulative, area }.
## At most SAMPLE_COUNT triangles are measured, spread evenly, so huge meshes stay cheap.
static func _surface_triangles(mesh: Mesh, surface: int) -> Dictionary:
	var out := { "area": 0.0, "arrays": [], "triangles": PackedInt32Array(), "cumulative": PackedFloat32Array() }
	var is_array_mesh := mesh is ArrayMesh
	if is_array_mesh and (mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES: return out
	out.arrays = mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = out.arrays[Mesh.ARRAY_VERTEX]
	var corners := _corner_count(out.arrays)
	var count := corners / 3
	if count == 0: return out
	var step := maxf(float(count) / SAMPLE_COUNT, 1.0)
	var at := 0.0
	while int(at) < count:
		var first := int(at) * 3
		var a := vertices[_corner(out.arrays, first)]
		var b := vertices[_corner(out.arrays, first + 1)]
		var c := vertices[_corner(out.arrays, first + 2)]
		out.area += (b - a).cross(c - a).length() * 0.5 * step
		out.triangles.append(first)
		out.cumulative.append(out.area)
		at += step
	return out


## Number of triangle corners of a surface, indexed or not.
static func _corner_count(arrays: Array) -> int:
	var index = arrays[Mesh.ARRAY_INDEX]
	return index.size() if index != null and not index.is_empty() else arrays[Mesh.ARRAY_VERTEX].size()


## Vertex used by a triangle corner.
static func _corner(arrays: Array, corner: int) -> int:
	var index = arrays[Mesh.ARRAY_INDEX]
	return index[corner] if index != null and not index.is_empty() else corner


## Add `count` random surface points of a surface to `merged` (grid cell to [color sum, weight]).
## `images` keeps the textures read so far, see _small_image().
static func _sample_surface(surface: Dictionary, count: int, weight: float, rng: RandomNumberGenerator, merged: Dictionary, images: Dictionary) -> void:
	var base := surface.material as BaseMaterial3D
	var albedo := base.albedo_color if base != null else Color.WHITE
	var texture := _small_image(base.albedo_texture, images) if base != null else null
	var glow := base.emission * base.emission_energy_multiplier if base != null and base.emission_enabled else Color.BLACK
	var glow_texture := _small_image(base.emission_texture, images) if base != null and base.emission_enabled else null
	var arrays: Array = surface.arrays
	var uvs = arrays[Mesh.ARRAY_TEX_UV]
	var tints = arrays[Mesh.ARRAY_COLOR] if base == null or base.vertex_color_use_as_albedo else null
	for i in count:
		var pick := mini(surface.cumulative.bsearch(rng.randf() * surface.area), surface.triangles.size() - 1)
		var first: int = surface.triangles[pick]
		var u := rng.randf()
		var v := rng.randf()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var share := Vector3(1.0 - u - v, u, v)
		var color := albedo
		var uv := Vector2.ZERO
		var tint := Color(0, 0, 0, 0)
		for k in 3:
			var vertex := _corner(arrays, first + k)
			if uvs != null: uv += uvs[vertex] * share[k]
			if tints != null: tint += tints[vertex] * share[k]
		if base != null: uv = uv * Vector2(base.uv1_scale.x, base.uv1_scale.y) + Vector2(base.uv1_offset.x, base.uv1_offset.y)
		if texture != null and uvs != null: color *= _texel(texture, uv)
		if tints != null: color *= tint
		if base != null and base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and color.a < alpha_cutoff(base): continue
		if glow != Color.BLACK: color += glow * (_texel(glow_texture, uv) if glow_texture != null and uvs != null else Color.WHITE)
		var lab := Oklab.from_srgb(color.clamp())
		var cell := Vector3i((lab * COLOR_WEIGHTS / SAMPLE_GRID).round())
		if not merged.has(cell): merged[cell] = [Vector3.ZERO, 0.0]
		merged[cell][0] += lab * weight
		merged[cell][1] += weight


## Alpha below which a texel of a transparent material is not drawn.
static func alpha_cutoff(base: BaseMaterial3D) -> float:
	return base.alpha_scissor_threshold if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5


## Part of a mesh or bone that does not belong to the person in the model.
static func loose_part(index: int) -> int:
	return LAST_FINGER + 1 + index % (LAST_PART - LAST_FINGER)


## Readable, averaged copy of a texture, or null when there is none or it cannot be read.
## `cache` (texture to image) avoids reading the same texture twice.
static func _small_image(texture: Texture2D, cache: Dictionary) -> Image:
	if texture == null: return null
	if not cache.has(texture): cache[texture] = _read_small(texture)
	return cache[texture]


## Same, without the cache.
static func _read_small(texture: Texture2D) -> Image:
	var image := texture.get_image()
	if image == null or image.is_empty(): return null
	image = image.duplicate()
	if image.is_compressed() and image.decompress() != OK: return null
	image.convert(Image.FORMAT_RGBA8)
	var ratio := float(SAMPLE_TEXTURE_SIDE) / maxi(image.get_width(), image.get_height())
	if ratio < 1.0: image.resize(maxi(roundi(image.get_width() * ratio), 1), maxi(roundi(image.get_height() * ratio), 1), Image.INTERPOLATE_TRILINEAR)
	return image


## Color of a repeating texture at a UV position.
static func _texel(image: Image, uv: Vector2) -> Color:
	var x := mini(int(fposmod(uv.x, 1.0) * image.get_width()), image.get_width() - 1)
	var y := mini(int(fposmod(uv.y, 1.0) * image.get_height()), image.get_height() - 1)
	return image.get_pixel(x, y)


## Diverse zones: start from the average color, add the farthest color that covers enough
## surface while it is clearly different, then refine with k-means.
func _make_zones(limit: int) -> PackedVector3Array:
	if colors.is_empty(): return PackedVector3Array([NEUTRAL])
	var points := PackedVector3Array()
	for color in colors: points.append(color * COLOR_WEIGHTS)
	var centers := PackedVector3Array([points[_heaviest()]])
	while centers.size() < limit:
		var far := _farthest(points, centers, TINY_SHARE)
		if far.distance < TINY_DISTANCE: far = _farthest(points, centers, SEED_SHARE)
		if far.distance < MIN_ZONE_DISTANCE: break
		centers.append(points[far.index])
	for i in REFINE_ROUNDS:
		var refined := _refine(points, centers)
		if refined == centers: break
		centers = refined
	for i in centers.size(): centers[i] = centers[i] / COLOR_WEIGHTS
	return centers


## Index of the color that covers the most surface.
func _heaviest() -> int:
	var best := 0
	for i in _weights.size(): if _weights[i] > _weights[best]: best = i
	return best


## Color far from every center, skipping the farthest ones that together cover less than `smallest`.
func _farthest(points: PackedVector3Array, centers: PackedVector3Array, smallest: float) -> Dictionary:
	var order: Array[Vector2] = [] # (distance, index)
	for i in points.size():
		order.append(Vector2(points[i].distance_to(centers[nearest_center(points[i], centers)]), i))
	order.sort()
	var share := 0.0
	for i in range(order.size() - 1, -1, -1):
		share += _weights[int(order[i].y)]
		if share >= smallest: return { "distance": order[i].x, "index": int(order[i].y) }
	return { "distance": order[0].x, "index": int(order[0].y) }


## Index of the center nearest to a point.
static func nearest_center(point: Vector3, centers: PackedVector3Array) -> int:
	var best := 0
	var best_distance := INF
	for c in centers.size():
		var distance := point.distance_squared_to(centers[c])
		if distance < best_distance:
			best_distance = distance
			best = c
	return best


## One k-means round: every center moves to the weighted mean of its colors.
func _refine(points: PackedVector3Array, centers: PackedVector3Array) -> PackedVector3Array:
	var sums := PackedVector3Array()
	var shares := PackedFloat32Array()
	sums.resize(centers.size())
	shares.resize(centers.size())
	for i in points.size():
		var c := nearest_center(points[i], centers)
		sums[c] += points[i] * _weights[i]
		shares[c] += _weights[i]
	var out := centers.duplicate()
	for c in centers.size(): if shares[c] > 0.0: out[c] = sums[c] / shares[c]
	return out
