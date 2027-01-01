extends SceneTree
## Tests for ArtistSettings (defaults and the values by frame size).


## Run all checks; returns an error message, or "" when everything passes.
func _run() -> String:
	var s := ArtistSettings.new()
	if not is_equal_approx(s.detail, 0.7) or not is_equal_approx(s.precision, 0.7) or not is_equal_approx(s.line_sensitivity, 0.7): return "sliders start at 70"
	if not is_equal_approx(ArtistSettings.factor(0.7), 1.0) or not is_equal_approx(ArtistSettings.factor(0.0), 0.0): return "70 is the prototype value 1.0"
	if not s.outer or s.thickness != 1 or not is_equal_approx(s.darkness, 0.6) or s.lit or not s.exaggerate: return "outline defaults wrong"
	var small := ArtistSettings.values_for(36)
	if small.tones != 2 or small.min_area != 3 or not is_equal_approx(small.head, 1.75): return "36 px row wrong: %s" % small
	var middle := ArtistSettings.values_for(50)
	if middle.head <= 1.45 or middle.head >= 1.75: return "scales are interpolated between rows"
	if middle.tones != 2 or ArtistSettings.values_for(95).tones != 3: return "tones use the row at or below"
	if ArtistSettings.values_for(16) != small: return "below 36 the first row is used"
	if ArtistSettings.values_for(256).tones != 5 or not is_equal_approx(ArtistSettings.values_for(256).head, 1.0): return "256 px row wrong"
	var large := ArtistSettings.values_for(128)
	if large.tones != 5 or large.min_area != 4 or large.relief < 1.3: return "128 px has the tones of big frames: %s" % large
	var big := ArtistSettings.values_for(512)
	if big != ArtistSettings.values_for(256): return "above 256 the last row is used"
	if ArtistSettings.values_for(128).supersample != 8 or ArtistSettings.values_for(129).supersample != 4: return "supersampling is 8 up to 128 px, 4 above"
	if s.inner_for(36) != ArtistSettings.Inner.OVERLAPS or s.inner_for(64) != ArtistSettings.Inner.ALL: return "automatic inner lines: all shapes from 64 px"
	s.inner = ArtistSettings.Inner.NONE
	if s.inner_for(256) != ArtistSettings.Inner.NONE: return "a user choice is kept at every size"
	return ""


func _init() -> void:
	var err := _run()
	if err != "":
		push_error("TEST FAILED: " + err)
		quit(1)
		return
	print("test_artist_settings OK")
	quit(0)
