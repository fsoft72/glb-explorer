# Export Options Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (user's earlier choice). Checkbox steps.

**Goal:** Add frame count, frame size, grid, outline and wheel-zoom preview to the 2D Export tab.

**Architecture:** Pure Image post-processing in `SpritesheetBuilder`; `ZoomView` control for the preview; option widgets in `ExportTab`; renderer frame size setter.

**Tech Stack:** Godot 4.6 GDScript, headless tests (`bash tests/run_all.sh`), real-display tool.

**Spec:** `docs/superpowers/specs/2026-11-27-export-options-design.md`

## Global Constraints

Same as base project (doc comments, English, UPPERCASE constants, no long dash, files end with a newline, `CHANGES.md`, one commit per task, no push, no AI attribution). Suite green after every task.

## Review Focus

- Frame count 1 and 128; frame size 16 and 512 (render time, progress shown, cancel on change).
- Static pose: frames fixed at 1, spin disabled.
- Changing animation resets frame count to its automatic value.
- Outline on frames touching the image border: no out-of-bounds, border pixels stay inside the frame.
- Grid on a 1-frame sheet and on partially filled last row.
- Zoom: cursor point stays fixed; clamps; fit on new sheet size; pan.
- Toggling outline/grid does not re-render and keeps Export PNG enabled.

---

### Task 1: Sheet post-processing

**Files:** Modify `scripts/spritesheet_builder.gd`, `tests/test_spritesheet_builder.gd`

**Interfaces (produces, all static on `SpritesheetBuilder`):**
`auto_count(length: float) -> int` (clamp(round(length*FPS),1,MAX_FRAMES); length <= 0 gives 1),
`times_for_count(length: float, count: int) -> PackedFloat32Array` (count clamped 1..MAX_FRAMES; length <= 0 gives `[0.0]`; else `i*length/count`); `frame_times` delegates to it,
`outline(frame: Image, color: Color = Color.BLACK) -> Image` (new RGBA8 image, same size: 4-neighbour dilation of pixels with alpha > 0 in `color`, original frame drawn on top; implement with `blit_rect_mask` and `blend_rect`),
`draw_grid(sheet: Image, cell: Vector2i, color: Color = GRID_COLOR) -> void` (blend 1 px lines over the last column and last row of every cell; `GRID_COLOR := Color(1,1,1,0.6)`),
`compose(frames: Array[Image], with_outline: bool, with_grid: bool) -> Image` (optional outline per frame copy, then `build` with `columns_for`, then grid; null for no frames; never mutates the input frames).

- [ ] Step 1: tests: `auto_count(2.0)==24`, `auto_count(0.0)==1`, `auto_count(1000.0)==128`; `times_for_count(2.0, 10)` has 10 evenly spaced entries below 2.0; `times_for_count(0.0, 10)==[0.0]`; `times_for_count(1.0, 500).size()==128`; `outline` of a 5x5 transparent image with an opaque red center pixel: 4 neighbours opaque black, corners alpha 0, center still red, input unchanged; outline of a pixel at the image corner does not error; `draw_grid` on an 8x4 sheet (cells 4x4, transparent) gives alpha > 0 at (3,0),(7,3),(3,3) and alpha 0 at (0,0); `compose` of 3 frames (8x8, one opaque pixel at (3,3)) with both flags: sheet 16x16, black pixel at (3,4), grid pixel at (7,0), input frame pixel (3,4) still transparent; with both flags false it equals the plain `build` result. Run, expect FAIL.
- [ ] Step 2: implement. Run suite, expect PASS.
- [ ] Step 3: `CHANGES.md`, commit "Add sheet outline, grid and frame count helpers".

### Task 2: ZoomView

**Files:** Create `scripts/zoom_view.gd`, `tests/test_zoom_view.gd`; Modify `scripts/export_tab.gd` (replace CheckerRect + TextureRect with ZoomView)

**Interfaces:**
`class_name ZoomView extends CheckerRect` with consts `ZOOM_MIN := 0.25`, `ZOOM_MAX := 16.0`, `ZOOM_STEP := 1.25`; members `zoom: float`, `view_offset: Vector2`; `set_texture(tex: Texture2D) -> void` (fits when the texture size changes, otherwise keeps zoom/offset; null clears),
`fit() -> void` (zoom = min(size.x/tex.w, size.y/tex.h), centered; no-op without texture or zero size),
`zoom_at(factor: float, point: Vector2) -> void` (keeps the texture point under `point` fixed; clamps to `[min(ZOOM_MIN, fit_zoom), max(ZOOM_MAX, fit_zoom)]`),
`_gui_input`: wheel up `zoom_at(ZOOM_STEP, pos)`, wheel down `zoom_at(1/ZOOM_STEP, pos)`, LMB motion pans `view_offset += relative`, double click `fit()`; `_draw` calls `super._draw()` then draws the texture scaled with `texture_filter = NEAREST`; resize while at fit keeps it fitted.

- [ ] Step 1: tests (control without tree, set `size`): 64x32 texture in a 200x200 view: `fit()` gives zoom 3.125 and centered offset; `zoom_at(2.0, p)` keeps `(p - view_offset)/zoom` unchanged; repeated `zoom_at(100.0, p)` stops at 16.0 and `zoom_at(0.0001, p)` stops at min(0.25, fit_zoom); `set_texture` with a new size refits, same size keeps zoom; `set_texture(null)` does not error. Run, expect FAIL.
- [ ] Step 2: implement; wire into `ExportTab` (`_preview` becomes a `ZoomView`, `_preview.set_texture(...)`). Run suite, expect PASS.
- [ ] Step 3: `CHANGES.md`, commit "Add zoomable preview".

### Task 3: Option widgets in ExportTab

**Files:** Modify `scripts/export_tab.gd`, `scripts/frame_renderer.gd`, `tests/test_export_tab.gd`, `tools/export_sample.gd`

**Interfaces:**
`FrameRenderer.set_frame_size(size: int) -> void` (clamped 16..512; applied to the viewport at the start of each render; `FRAME_SIZE` stays the default).
`ExportTab` new members `frames_spin: SpinBox` (1..128), `size_spin: SpinBox` (16..512), `outline_check: CheckBox`, `grid_check: CheckBox` (all under the animation dropdown, labeled "Frames", "Frame size (px)", "Outline", "Grid lines"), `func current_times() -> PackedFloat32Array` (uses `times_for_count` with the selected animation length and `frames_spin`).
Behaviour: on `model_shown` and when the dropdown selection changes, `frames_spin` is set (no signal) to `auto_count(length)`; static pose sets 1 and disables the spin; `frames_spin`/`size_spin` value changes call `_invalidate()`; raw frames are kept in `_frames`; outline/grid toggles call `_rebuild_sheet()` (compose + preview update, no re-render, no invalidate); status text "N frames, WxH px sheet"; `render_now` calls `set_frame_size` and renders `current_times()`.

- [ ] Step 1: tests in `test_export_tab.gd`: defaults (frames 24 for rig "wave", size 128, both checks off); setting `frames_spin.value = 10` gives `current_times().size() == 10` and increments `generation`; emitting `anim_select.item_selected(0)` resets frames to 24; static model gives frames 1 and `frames_spin.editable == false`; `size_spin` min 16 max 512; toggling `outline_check` with `_frames` preset to two 8x8 frames leaves `generation` unchanged, keeps Export PNG enabled and changes `sheet` pixels. Run, expect FAIL.
- [ ] Step 2: implement. Run suite, expect PASS.
- [ ] Step 3: update `tools/export_sample.gd` to set frames 12, size 64, outline and grid on; `CHANGES.md`; commit "Add export options".

### Task 4: Real-display verification

- [ ] Step 1: run `godot --path . -s tools/export_sample.gd`; check with PIL: sheet size = columns(12)=4 x 64 = 256x192, RGBA, corner alpha 0 only where no grid, black pixels present, grid pixels present, frames differ; view the screenshot (options panel, zoomed preview).
- [ ] Step 2: fix anything found, re-run suite, `CHANGES.md`, commit "Verify export options end to end".
