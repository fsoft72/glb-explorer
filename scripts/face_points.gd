class_name FacePoints
extends RefCounted
## Places of the eyes, brows and mouth on a model, relative to its head bone (or to the model
## when it has none). "a" is the eye on the left of a front view, 0 and 1 are the left and the
## right end of a feature.

enum View { AWAY, PROFILE_LEFT, LEFT, FRONT, RIGHT, PROFILE_RIGHT }

const VERSION := 1
const NAMES: Array[String] = ["eye_a", "eye_a0", "eye_a1", "eye_b", "eye_b0", "eye_b1", "brow_a0", "brow_a1", "brow_b0", "brow_b1", "mouth0", "mouth1"]
## Average face, in units of the distance between the eyes.
const EYE_HALF := 0.25
const BROW_HALF := 0.40
const BROW_UP := 0.30
const MOUTH_HALF := 0.42
const MOUTH_DOWN := 1.10
const HEAD_RADIUS := 2.1 ## Without a skeleton the head is a sphere of this radius...
const HEAD_BACK := 1.0 ## ...whose center lies this far behind the eyes.
const VIEW_LIMITS := { View.PROFILE_LEFT: Vector2(-100, -60), View.LEFT: Vector2(-60, -15), View.FRONT: Vector2(-15, 15), View.RIGHT: Vector2(15, 60), View.PROFILE_RIGHT: Vector2(60, 100) }
const AWAY_FROM := 100.0
const VIEW_MARGIN := 10.0 ## Degrees past a limit before the layout changes.
const STEEP := 0.9 ## Sine of the angle from above or below at which no face is visible.
const MIN_GAP := 2
const REAL_FROM := 192 ## Frame size from which the features come from the texture...
const REAL_EYE_WIDTH := 2.8 ## ...or eye width in pixels in the best view, for busts and big heads.

static var folder := "user://face_points"

var eye_a := Vector3.ZERO
var eye_a0 := Vector3.ZERO
var eye_a1 := Vector3.ZERO
var eye_b := Vector3.ZERO
var eye_b0 := Vector3.ZERO
var eye_b1 := Vector3.ZERO
var brow_a0 := Vector3.ZERO
var brow_a1 := Vector3.ZERO
var brow_b0 := Vector3.ZERO
var brow_b1 := Vector3.ZERO
var mouth0 := Vector3.ZERO
var mouth1 := Vector3.ZERO
var has_mouth := false ## False when the mouth is only a guess: it is not drawn.
var has_wide_eyes := false ## Eyes of a mask or robot, see with_eyes(). Not saved.


## Points of a face from the eye centers (left one first) and, when known, the mouth corners.
## The rest follows average proportions. Null when both eyes are in one spot.
static func from_clicks(left_eye: Vector3, right_eye: Vector3, left_mouth: Variant = null, right_mouth: Variant = null, up: Vector3 = Vector3.UP) -> FacePoints:
	var apart := left_eye.distance_to(right_eye)
	if apart <= 0.0 or not is_finite(apart): return null
	var right := (right_eye - left_eye) / apart
	var middle := (left_eye + right_eye) * 0.5
	var out := FacePoints.new()
	out.has_mouth = left_mouth != null and right_mouth != null
	var above := middle - ((left_mouth as Vector3) + (right_mouth as Vector3)) * 0.5 if out.has_mouth else up
	above = (above - right * above.dot(right)).normalized()
	if above == Vector3.ZERO: return null
	out.eye_a = left_eye
	out.eye_b = right_eye
	out.eye_a0 = left_eye - right * apart * EYE_HALF
	out.eye_a1 = left_eye + right * apart * EYE_HALF
	out.eye_b0 = right_eye - right * apart * EYE_HALF
	out.eye_b1 = right_eye + right * apart * EYE_HALF
	out.brow_a0 = left_eye + (above * BROW_UP - right * BROW_HALF) * apart
	out.brow_a1 = left_eye + (above * BROW_UP + right * BROW_HALF) * apart
	out.brow_b0 = right_eye + (above * BROW_UP - right * BROW_HALF) * apart
	out.brow_b1 = right_eye + (above * BROW_UP + right * BROW_HALF) * apart
	out.mouth0 = left_mouth if out.has_mouth else middle - (above * MOUTH_DOWN + right * MOUTH_HALF) * apart
	out.mouth1 = right_mouth if out.has_mouth else middle - (above * MOUTH_DOWN - right * MOUTH_HALF) * apart
	return out


## The same points in another space.
func transformed(by: Transform3D) -> FacePoints:
	var out := FacePoints.new()
	for key in NAMES: out.set(key, by * (get(key) as Vector3))
	out.has_mouth = has_mouth
	out.has_wide_eyes = has_wide_eyes
	return out


## The same points with wider eyes: their corners move away from the eye centers.
func with_eyes(scale: float) -> FacePoints:
	var out := transformed(Transform3D.IDENTITY)
	out.has_wide_eyes = scale > 1.0
	for eye: String in ["eye_a", "eye_b"]:
		for corner: String in ["0", "1"]: out.set(eye + corner, get(eye) + (get(eye + corner) - get(eye)) * scale)
	return out


## File that keeps the points of a model.
static func path_for(hash: String) -> String:
	return "%s/%s.json" % [folder, hash]


## Points saved for a model file (content hash), or null. A damaged file is ignored with a warning.
static func load_for(hash: String) -> FacePoints:
	var path := path_for(hash)
	if hash == "" or not FileAccess.file_exists(path): return null
	var data: Variant = _parse(FileAccess.get_file_as_string(path))
	if _is_refusal(data): return null
	var out := _from_data(data)
	if out == null: push_warning("Ignored damaged face points file: " + path)
	return out


## Remember the points for a model file.
func save_for(hash: String) -> Error:
	var points := {}
	for key in NAMES:
		var p: Vector3 = get(key)
		points[key] = [p.x, p.y, p.z]
	return _write(hash, { "version": VERSION, "has_mouth": has_mouth, "points": points })


## Remember that a model file has no face.
static func refuse(hash: String) -> Error:
	return _write(hash, { "version": VERSION, "no_face": true })


## True when the user said that a model file has no face.
static func is_refused(hash: String) -> bool:
	return hash != "" and FileAccess.file_exists(path_for(hash)) and _is_refusal(_parse(FileAccess.get_file_as_string(path_for(hash))))


## True for the data written by refuse().
static func _is_refusal(data: Variant) -> bool:
	return data is Dictionary and data.get("no_face") == true


## Write the file of a model.
static func _write(hash: String, data: Dictionary) -> Error:
	if hash == "": return ERR_INVALID_PARAMETER
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	if error != OK: return error
	var file := FileAccess.open(path_for(hash), FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t", true, true))
	return file.get_error()


## Remove the saved points of a model file.
static func forget(hash: String) -> void:
	if FileAccess.file_exists(path_for(hash)): DirAccess.remove_absolute(ProjectSettings.globalize_path(path_for(hash)))


## Value of a JSON text, null when it is not valid JSON.
static func _parse(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null


## Points from parsed JSON, null unless every value is there and is a number.
static func _from_data(data: Variant) -> FacePoints:
	if not data is Dictionary or data.get("version") != VERSION or not data.get("points") is Dictionary: return null
	var out := FacePoints.new()
	for key in NAMES:
		var value: Variant = data.points.get(key)
		if not value is Array or value.size() != 3: return null
		for number: Variant in value: if not (number is float or number is int) or not is_finite(number): return null
		out.set(key, Vector3(value[0], value[1], value[2]))
	out.has_mouth = data.get("has_mouth") == true
	return out if out.eye_a != out.eye_b else null


## Everything the drawing rules need to know about the face in each frame of an animation.
func faces_for(frames: Array[ArtistFrame]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for frame in frames: out.append(project(frame))
	var layouts := layout(out)
	for i in out.size():
		out[i].merge(layouts[i])
		out[i].mask = has_wide_eyes
		if has_wide_eyes: out[i].real = true # human marks would be wrong at any size
	return out


## Places of the points in a frame (x and y in pixels, z = depth) plus `yaw` (degrees, positive
## when eye b is the nearer one), `steep`, and the head sphere `center` and `radius`.
func project(frame: ArtistFrame) -> Dictionary:
	var out := { "has_mouth": has_mouth, "size": frame.size }
	for key in NAMES: out[key] = frame.project(get(key))
	var seen := transformed(frame.anchor)
	var eyes := (seen.eye_a + seen.eye_b) * 0.5
	var apart := seen.eye_a.distance_to(seen.eye_b)
	var right := (seen.eye_b - seen.eye_a).normalized()
	var up := eyes - (seen.mouth0 + seen.mouth1) * 0.5
	up = (up - right * up.dot(right)).normalized()
	var forward := right.cross(up)
	var to_camera := -eyes.normalized()
	out.yaw = rad_to_deg(atan2(to_camera.dot(right), to_camera.dot(forward)))
	out.steep = absf(to_camera.dot(up)) > STEEP
	out.center = frame.project_view(eyes - forward * apart * HEAD_BACK)
	out.radius = apart * HEAD_RADIUS * frame.depth_scale
	return out


## Decide how the face is drawn, once per stretch of frames in which the head faces the same way.
## Takes the results of project(). Returns per frame: `view`, `near` and `far` (eye names), `eyes`
## (the ones drawn), `gap` (pixels between the eye columns), `width` (mean eye width in pixels)
## and `real` (features from the texture).
static func layout(projected: Array) -> Array[Dictionary]:
	var views := _views(projected)
	var out: Array[Dictionary] = []
	out.resize(projected.size())
	var widest := 0.0
	var first := 0
	for i in projected.size():
		if i + 1 < projected.size() and views[i + 1] == views[i]: continue
		var stretch := _stretch_layout(projected.slice(first, i + 1), views[i])
		for n in range(first, i + 1): out[n] = stretch.duplicate()
		if not stretch.eyes.is_empty(): widest = maxf(widest, stretch.width)
		first = i + 1
	if out.is_empty(): return out
	var real: bool = projected[0].size >= REAL_FROM or widest >= REAL_EYE_WIDTH
	for entry in out: entry["real"] = real
	return out


## True when a head turned by `yaw` degrees belongs to a view, or is at most `margin` outside it.
static func fits_view(view: int, yaw: float, margin: float) -> bool:
	if view == View.AWAY: return absf(yaw) > AWAY_FROM - margin
	return yaw >= VIEW_LIMITS[view].x - margin and yaw <= VIEW_LIMITS[view].y + margin


## View of every frame. It changes only when this frame and the next one are clearly outside the
## current view. The last frame looks at the first: most animations loop.
static func _views(projected: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	if projected.is_empty(): return out
	var current := _view_of(projected[0])
	for i in projected.size():
		if _has_left(current, projected[i]) and _has_left(current, projected[(i + 1) % projected.size()]): current = _view_of(projected[i])
		out.append(current)
	return out


## View of one frame alone.
static func _view_of(face: Dictionary) -> int:
	if face.steep: return View.AWAY
	for view: int in VIEW_LIMITS: if fits_view(view, face.yaw, 0.0): return view
	return View.AWAY


## True when a frame is clearly outside a view.
static func _has_left(view: int, face: Dictionary) -> bool:
	if face.steep: return view != View.AWAY
	return not fits_view(view, face.yaw, VIEW_MARGIN)


## Layout shared by a stretch of frames.
static func _stretch_layout(faces: Array, view: int) -> Dictionary:
	var width := { "a": 0.0, "b": 0.0 }
	var apart := 0.0
	for face: Dictionary in faces:
		for eye: String in width: width[eye] += absf(face["eye_%s1" % eye].x - face["eye_%s0" % eye].x) / faces.size()
		apart += absf(face.eye_a.x - face.eye_b.x) / faces.size()
	var near := "b" if width.b > width.a else "a"
	if view == View.PROFILE_LEFT: near = "a"
	if view == View.PROFILE_RIGHT: near = "b"
	var far := "a" if near == "b" else "b"
	var eyes: Array[String] = []
	if view != View.AWAY: eyes.append(near)
	if view in [View.LEFT, View.FRONT, View.RIGHT]: eyes.append(far)
	return { "view": view, "near": near, "far": far, "eyes": eyes, "gap": maxi(MIN_GAP, int(apart)), "width": (width.a + width.b) * 0.5, "near_width": width[near] }
