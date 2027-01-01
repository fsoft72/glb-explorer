# Pixel Artist Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the plain downscale of the 2D Export tab with a rule-based redraw that looks hand placed, at 16 to 512 px, for any GLB.

**Architecture:** Hidden copies of the model's meshes, on their own visual layer, are rendered into three data buffers (color, normal, depth + part) at K times the frame size. Canvas shaders reduce them to one small data image per frame. Pure GDScript rules then draw the frame from that small data, so most settings redraw without rendering.

**Tech Stack:** Godot 4.6, GDScript, `gl_compatibility` shaders, existing headless test runner.

**Spec:** `docs/superpowers/specs/2027-01-01-pixel-artist-design.md`. Baseline for constants not listed here: `docs/superpowers/specs/2027-01-01-pixel-artist-prototype/artist.py`.

## Global Constraints

- Godot 4.6, `gl_compatibility`, no compute shaders, no threads (Web export). CPU work is cut into chunks with `await process_frame`.
- Data written by a 3D pass uses byte values 64..255 only. Canvas passes may use 0..255.
- The viewer's meshes, materials and bone poses are never changed by the artist.
- Meshes up to 2 million triangles must work: no per-vertex script loop unless the mesh is skinned.
- No bone names, colors or coordinates of a sample model in the code, except the generic humanoid name table.
- Same model, camera and options give the same pixels.
- Failure shows a message in the status label; never a silent fallback to the direct render.
- Code and comments in English, no em dash, every function commented, constants UPPERCASE, private names start with `_`, files end with an empty line.
- Each task ends with `tests/run_all.sh` printing `ALL PASSED`, a `CHANGES.md` entry, a commit and a push. `samples/player.glb`, `bat.glb`, `scorpion.glb` are never committed.

## Review Focus

1. Model swapped or tab hidden while the artist is rendering: the old result is dropped, the next render works (Task 4).
2. Wireframe or Points view mode active in the 3D Viewer: the sprite is still drawn from the original mesh (Task 4).
3. Several meshes, several materials, no texture, vertex colors only, or no normals: every surface is drawn with its own color (Tasks 2 and 4).
4. Cutout or transparent materials (hair cards, leaves): transparent texels leave no opaque cards in the silhouette (Task 4).
5. Smallest and largest frames (16 and 512 px) and a frame with nothing visible: no crash, no division by zero (Tasks 3 and 5).

## File Structure

| File | Responsibility |
|---|---|
| `scripts/oklab.gd` | sRGB to Oklab and back |
| `scripts/pixel_ops.gd` | Connected areas, cleanup, hysteresis, dilation on small grids |
| `scripts/artist_settings.gd` | All user settings plus the values-by-size table |
| `scripts/model_analysis.gd` | Parts per bone, zones, ramps |
| `scripts/artist_frame.gd` | Small per-frame data (typed arrays) decoded from the reduced image |
| `scripts/artist_buffers.gd` | Hidden copies, 3D passes, reduction, cancel |
| `shaders/artist_gbuffer.gdshader` | Color, normal, depth + part; the pass is chosen by `CAMERA_VISIBLE_LAYERS` |
| `shaders/artist_parts.gdshader`, `shaders/artist_reduce.gdshader` | Part vote; then zone vote, depth, shade, marks, folds, mean color |
| `scripts/pixel_artist.gd` | The drawing rules |
| `scripts/face_points.gd`, `scripts/face_points_dialog.gd` | Face points: storage, projection, layout, detection; manual correction |
| `scripts/outline_options.gd` | Outline section of the UI |
| `tools/artist_check.gd` | Before/after sheets at native size, eye check, timing |

---

### Task 1: Remove styles, fixed palettes and dither

**Files:** Delete `scripts/pixel_styles.gd`, `tests/test_pixel_styles.gd`, `tools/palette_compare.gd` (and `.uid`). Modify `scripts/palette_builder.gd`, `scripts/export_tab.gd`, `tests/test_palette_builder.gd`, `tests/test_export_tab.gd`.

**Interfaces:** Produces `PaletteBuilder` with only `harden_alpha`, `add_frame`, `build`, `apply`, `to_oklab`; `ExportTab` without `style_select` and `dither_slider`.

- [ ] Delete test cases (j) to (m) of `test_palette_builder.gd` and the "Styles" block of `test_export_tab.gd`. Add to `test_export_tab.gd`: `if "style_select" in tab or "dither_slider" in tab: return "styles and dither were removed"`. Run it: FAIL.
- [ ] Remove `set_palette`, `set_dither`, `bayer_matrix`, `_match_lab`, `_lightness_only`, the dither fields and the dither branch of `apply`. Every other reducer line stays as it is.
- [ ] Remove the style and dither UI from `ExportTab`; `_apply_palette` keeps harden, outline, histogram, map.
- [ ] Run all tests, commit `Remove styles, fixed palettes and dither`.

### Task 2: Color, grid operations, settings, model analysis

**Files:** Create `scripts/oklab.gd`, `scripts/pixel_ops.gd`, `scripts/artist_settings.gd`, `scripts/model_analysis.gd`; tests `test_pixel_ops.gd`, `test_artist_settings.gd`, `test_model_analysis.gd`.

**Interfaces (produces):**
- `Oklab.from_srgb(c: Color) -> Vector3`, `Oklab.to_srgb(lab: Vector3) -> Color` (clamped).
- `PixelOps.label(ids: PackedInt32Array, width: int, diagonal: bool) -> Dictionary` `{labels, sizes}`; id -1 is "not in the mask". `PixelOps.cleanup(ids, width, min_area, keep: Callable) -> PackedInt32Array` with `keep.call(id, neighbour_id, area) -> bool`. `PixelOps.hysteresis(values: PackedFloat32Array, width, high, low, min_length) -> PackedByteArray`.
- `ArtistSettings` fields: `detail := 0.7`, `precision := 0.7`, `outer := true`, `thickness := 1`, `inner := Inner.AUTO` (`NONE, OVERLAPS, ALL, AUTO`), `line_sensitivity := 0.7`, `line_strength := 1.0`, `color_mode := ColorMode.TINTED` (`TINTED, BLACK, CUSTOM`), `custom_color`, `darkness := 0.6`, `lit := false`, `exaggerate := true`. `factor(slider: float) -> float` = slider / 0.7. `values_for(size: int) -> Dictionary` `{tones, min_area, relief, head, hand, foot, supersample}`. `inner_for(size) -> Inner` resolves AUTO: ALL from 64, OVERLAPS below.
- `ModelAnalysis.analyse(root: Node3D, skeletons: Array) -> ModelAnalysis` with `bone_parts: Array[PackedInt32Array]` (per skeleton), `humanoid: bool`, `colors: PackedVector3Array` (samples), `scale: float` (1.9 / largest side); `zones_for(precision: float) -> PackedVector3Array` (cached); static `part_for_bone(name: String) -> int` (0 = unknown), `ramp(base: Vector3, tones: int, skin: bool) -> PackedVector3Array` (entry 0 = line color).

Part ids: 1 head, 2 neck, 3/4 hands, 5/6 arms, 7/8 feet, 9/10 legs, 11 torso, 12..21 fingers; chains and surfaces use 2..23.

- [ ] Tests: Oklab round trip within 1/255 on 27 colors; a 2 px speck joins its neighbour, the same speck stays when `keep` is true; a weak stretch survives only when joined to a strong one; `values_for(36).tones == 2`, `values_for(50).head` between 1.45 and 1.75, `values_for(16)` equals the 36 row, `values_for(512)` equals the 256 row; `inner_for(36) == OVERLAPS`, `inner_for(64) == ALL`.
- [ ] Tests: `part_for_bone` gives the same id for `mixamorig_LeftHand`, `mixamorig:LeftHand`, `LeftHand`, `hand.L` and `hand_l`, and 0 for `bone_12`; an unknown 6 bone skeleton with one branch gets 3 parts; a mesh with two flat materials gives exactly 2 zones; a texture of 95% gray shades and 1% red gives a red zone; a mesh with vertex colors only, one without normals, and an empty mesh do not fail; ramps are ordered dark to light, and an orange base keeps its hue within 12 degrees in the darkest tone; two runs give identical zones.
- [ ] Implement. Zones: up to 20000 texels on triangles picked by area with a fixed-seed generator (stride through triangles when there are more than 20000, so 2 million stay cheap); farthest point at the 98.5% quantile plus 25 k-means rounds in Oklab scaled (0.75, 2.2, 2.2); stop adding when the next zone is nearer than 0.06; limit `round(8 + 12 * factor)` clamped to 8..25. Humanoid = head, both hands and both feet found.
- [ ] Run all tests, commit `Add model analysis and grid operations for the pixel artist`.

### Task 3: Drawing rules (no face)

**Files:** Create `scripts/artist_frame.gd`, `scripts/pixel_artist.gd`, `tests/test_pixel_artist.gd`.

**Interfaces:**
- Consumes: Task 2.
- Produces: `ArtistFrame.create(size: int) -> ArtistFrame` with arrays of `size * size`: `coverage`, `thin`, `depth`, `shade`, `relief`, `mark`, `fold` (float32), `part`, `zone` (int32), `color` (`PackedVector3Array`, Oklab); `ArtistFrame.decode(image: Image, size: int) -> ArtistFrame`. Depth and distances are in normalized units (largest model side = 1.9).
- `PixelArtist.new(zones: PackedVector3Array, settings: ArtistSettings, size: int)`, `draw(frame: ArtistFrame) -> Image` (RGBA8, hard alpha). Work is limited to the bounding box of the coverage.

- [ ] Tests on synthetic frames, one per rule: coverage 0.5 cut, 0.4 on thin parts; a 5 px island is dropped and a 6 px one stays; empty frame gives a transparent image at 16 and 512; tone count never exceeds the setting; outer line off / 1 / 3 px / black / custom / lit; darkness changes only the outer line; a step of 3 px depth gives a line on the far side, a constant slope of the same total depth gives none; a fold of strength 0.5 gives a line 1 px wide; orange next to equally bright gray gives a border; a 1 px stripe survives; inner strength 0 equals `NONE`; `mark` -0.2 over 5 px becomes a dark stroke, over 1 px at 0.1 does not; drawing twice gives equal bytes.
- [ ] Implement in the order of `artist.py` steps 1 to 5 and 7. Thresholds for steps, folds and borders are the prototype's with `LINES = factor(line_sensitivity)`.
- [ ] Run all tests, commit `Add the pixel artist drawing rules`.

### Task 4: Buffers and reduction

**Files:** Create the three shaders, `scripts/artist_buffers.gd`, `tests/test_artist_buffers.gd`, `tools/artist_check.gd`. Modify `scripts/frame_renderer.gd` only to share `square_fov` and the player state helpers (made static).

**Interfaces:**
- Consumes: Tasks 2 and 3.
- Produces: `ArtistBuffers.setup(world: World3D)`, `bind_model(root: Node3D, skeletons: Array, analysis: ModelAnalysis)`, `render(source: Camera3D, view_size: Vector2, player: AnimationPlayer, anim: StringName, times: PackedFloat32Array, size: int, settings: ArtistSettings, is_cancelled: Callable) -> Array[ArtistFrame]` (empty on cancel or failure, reason in `last_error: String`), `reduce_again(settings) -> Array[ArtistFrame]` from kept buffers, `has_kept_buffers() -> bool`.

Decisions:
- Copies share mesh (`ViewModes.META_ORIG` when present), skin and blend shape values. They follow copied `Skeleton3D` nodes whose poses are copied from the originals every frame, so later bone scaling never touches the viewer. Visual layer bits 8, 16, 32 tell the shader which pass the camera draws; all three passes render in one process frame.
- Skinned meshes get a part id per vertex in `COLOR` on a copied mesh, built once per model. Other meshes get one id per surface through a shader parameter.
- Cutout and transparent materials discard texels with alpha below 0.5.
- Depth is measured from the camera relative to the model's bounding sphere, 191 x 191 levels.
- Reduction output: one `5 * size` by `size` RGBA8 image, tiles: part/zone/coverage, depth hi/lo/thin, shade hi/lo/relief, mark/fold, mean color.
- The full-size buffers are kept while they fit in 256 MB in total; above that, a Precision change renders again.

- [ ] Headless tests with a fake grab (as in `test_frame_renderer_state.gd`): cancel returns an empty array and the next render works; a model freed during a render does not crash or leave the renderer busy; originals keep mesh, material, layers and bone poses; with Wireframe active the copy uses the original mesh; a failed readback sets `last_error`.
- [ ] Display check in `tools/artist_check.gd`: known colors on a test quad come back within 2/255, normals within 0.03, depth within 0.5% of the radius; a quad with a cutout texture leaves holes.
- [ ] Implement, then compare frame 0 of `player.glb` and the bat with the prototype's image by eye at native size.
- [ ] Measure 8 frames at 128 px (target 3 s) and 24 at 256 px (target 15 s). When over, move the slowest CPU rule to the reduce shader before going on.
- [ ] Run all tests, commit `Render and reduce the pixel artist buffers`.

### Task 5: Export tab: Drawing switch, sliders, outline section

**Files:** Create `scripts/outline_options.gd`. Modify `scripts/export_tab.gd`, `tests/test_export_tab.gd`.

**Interfaces:** Consumes Tasks 1 to 4. Produces `ExportTab.settings: ArtistSettings`, `drawing_select: OptionButton` (0 = Pixel artist, 1 = Direct render), `detail_slider`, `precision_slider`, `outline_options: OutlineOptions` with signal `changed(needs_render: bool)`.

- [ ] Tests: Pixel artist is the default; Detail and all outline changes redraw without changing `generation`; a Precision change does not render when buffers are kept; in Direct render only outer line and inner on/off are enabled, and with both on the sheet equals today's Outline checkbox byte for byte; sheet, player and PNG show the same pixels; the reducer works on both modes and adds no second outline to the artist's; an inner-lines choice made by the user survives a size change; `last_error` reaches the status label and Export PNG stays disabled; 16 and 512 px work; the camera fit leaves `thickness` pixels free on each side.
- [ ] Implement; drawing runs one frame per chunk with the `generation` check used by the palette stage.
- [ ] Look at the tab on the real display with `tools/screenshot.gd`.
- [ ] Run all tests, commit `Pixel artist in the 2D Export tab`.

### Task 6: Proportions

**Files:** Modify `scripts/artist_buffers.gd`, `scripts/export_tab.gd`; test `tests/test_artist_buffers.gd`.

- [ ] Tests: on a humanoid skeleton at 36 px the copied head bone is scaled by 1.75 and the original by 1.0; with the checkbox off, or at 256, both are 1.0; on `rig.glb` the checkbox is disabled.
- [ ] Implement, with the fit measuring the scaled pose. Commit `Exaggerate proportions at small sizes`.

### Task 7: Face points: storage, dialog, strokes

**Files:** Create `scripts/face_points.gd`, `scripts/face_points_dialog.gd`, `tests/test_face_points.gd`. Modify `scripts/pixel_artist.gd`, `scripts/artist_buffers.gd`, `scripts/export_tab.gd`, `scripts/main.gd` (passes the file path).

**Interfaces:** Produces `FacePoints` (`eye_a`, `eye_a0`, `eye_a1`, `eye_b`, `eye_b0`, `eye_b1`, `brow_*`, `mouth0`, `mouth1`: `Vector3` relative to the head bone or the model), `FacePoints.load_for(hash: String)`, `save_for(hash: String)`, `static layout(projected: Array) -> Array[Dictionary]` (one per frame: `near`, `gap`), `static from_clicks(eye_a, eye_b, mouth0, mouth1) -> FacePoints`. `PixelArtist.draw(frame, face := {}) -> Image`, and `PixelArtist.face_mask: PackedByteArray`.

- [ ] Tests: two separate eyes in each of 40 frames while a synthetic head drifts by 0.1 px steps, at 36, 64, 96 and 256; a full spin changes layout only after 10 degrees of margin and 2 frames; a covered eye is not drawn; at 256 the eye pixels come from the frame's own colors, never from a template; white appears only inside the eye opening; save and load by content hash; a damaged file is ignored with a warning; no points means no strokes; with 4 palette colors the eye dark is still in the palette when the face is drawn.
- [ ] Implement per spec "Face" and "Face and color reducer". `PaletteBuilder.build(count, reserved := PackedColorArray())` gets the reserved entries; without them its output is unchanged.
- [ ] Check `player.glb` with `tools/artist_check.gd`: both eyes in all frames where visible. Commit `Face points and face strokes`.

### Task 8: Automatic face detection

**Files:** Modify `scripts/face_points.gd`, `scripts/face_points_dialog.gd`; test `tests/test_face_points.gd`.

**Interfaces:** Produces `FacePoints.detect(color: Image, depth: PackedFloat32Array) -> Dictionary` `{points, confidence}`; used only at confidence 0.6 or more.

- [ ] Tests on drawn faces (light, dark and green skin): eyes within 4% of the image width; a plain ball and a striped ball stay below 0.6.
- [ ] Implement as a search for the best mirrored pair of high-contrast spots. Check on the player, the bust and the creatures; a wrong face on a creature counts as a failure. Commit `Detect face points`.

### Task 9: Fingers, beard, 256 px quality pass

**Files:** Modify `scripts/model_analysis.gd`, `scripts/artist_buffers.gd`, `shaders/artist_gbuffer.gdshader`, `scripts/pixel_artist.gd`, their tests, `README.md`.

- [ ] Tests: a rest-pose point near the second index segment gets the index part even when its weights say thumb; a hand without finger bones stays one part; stubble darker than skin below the nose becomes one zone at 256 and none at 96.
- [ ] Implement, regenerate all reference images with the app's own code (`tools/artist_check.gd`), measure line flicker between neighbouring frames of Running and Walking, and show them to the user at native size.
- [ ] Final whole-branch review by a fresh reviewer, fix findings, commit.
