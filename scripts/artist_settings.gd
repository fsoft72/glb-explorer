class_name ArtistSettings
extends RefCounted
## User settings of the pixel artist, plus the base values for each frame size.

enum Inner { NONE, OVERLAPS, ALL, AUTO }
enum ColorMode { TINTED, BLACK, CUSTOM }

const DEFAULT_SLIDER := 0.7 ## Slider position that means "value 1.0 of the rules".
const MAX_THICKNESS := 4
const ALL_SHAPES_FROM := 64 ## Automatic inner lines: all shapes from this frame size up.
const FINE_SUPERSAMPLE_UP_TO := 128
## Values at Detail 0 and Precision 0 (size, tones, smallest area, relief, head, hand, foot scale, occlusion).
const ROWS: Array[Array] = [
	[36, 2, 3, 0.0, 1.75, 1.30, 1.35, 0.25],
	[64, 3, 4, 0.5, 1.45, 1.20, 1.20, 0.30],
	[96, 3, 5, 0.9, 1.22, 1.08, 1.08, 0.35],
	[128, 5, 4, 1.4, 1.176, 1.064, 1.064, 0.36],
	[256, 5, 9, 1.6, 1.00, 1.00, 1.00, 0.40],
]

var detail := DEFAULT_SLIDER
var precision := DEFAULT_SLIDER
var outer := true
var thickness := 1
var inner := Inner.AUTO
var line_sensitivity := DEFAULT_SLIDER
var line_strength := 1.0
var color_mode := ColorMode.TINTED
var custom_color := Color.WHITE
var darkness := 0.6
var lit := false
var exaggerate := true


## Strength of a slider: 0 at 0, 1 at the default position, about 1.43 at the maximum.
static func factor(slider: float) -> float:
	return slider / DEFAULT_SLIDER


## Base values for a frame size: { tones, min_area, relief, head, hand, foot, occlusion, supersample }.
## Tones and area use the row at or below the size, the others are interpolated.
static func values_for(size: int) -> Dictionary:
	var wanted := clampi(size, ROWS[0][0], ROWS[-1][0])
	var index := 0
	while index < ROWS.size() - 1 and ROWS[index + 1][0] <= wanted: index += 1
	var low := ROWS[index]
	var high := ROWS[mini(index + 1, ROWS.size() - 1)]
	var t: float = 0.0 if high[0] == low[0] else float(wanted - low[0]) / (high[0] - low[0])
	return {
		"tones": low[1],
		"min_area": low[2],
		"relief": lerpf(low[3], high[3], t),
		"head": lerpf(low[4], high[4], t),
		"hand": lerpf(low[5], high[5], t),
		"foot": lerpf(low[6], high[6], t),
		"occlusion": lerpf(low[7], high[7], t),
		"supersample": 8 if size <= FINE_SUPERSAMPLE_UP_TO else 4,
	}


## Inner line mode to use at a frame size (resolves AUTO).
func inner_for(size: int) -> Inner:
	if inner != Inner.AUTO: return inner
	return Inner.ALL if size >= ALL_SHAPES_FROM else Inner.OVERLAPS
