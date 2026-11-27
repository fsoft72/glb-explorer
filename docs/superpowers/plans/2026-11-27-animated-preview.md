# Animated Preview Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Checkbox steps.

**Goal:** Animated preview of the exported frames with play/pause and speed.

**Architecture:** `SpritePlayer` control (pure timing logic in `step`) fed by `ExportTab._rebuild_sheet`.

**Spec:** `docs/superpowers/specs/2026-11-27-animated-preview-design.md`

## Global Constraints

Base project rules (doc comments, English, UPPERCASE constants, no long dash, trailing newline, `CHANGES.md`, one commit per task, no push, no AI attribution). Suite green after every task.

## Review Focus

- 1 frame, 0 frames, frame size change, very large frames (512 px x 128): memory and update cost per frame.
- Speed extremes (0.1x, 4x), long pauses, huge `delta` (window dragged): no index overflow.
- Palette/outline/grid toggles: state kept, no restart, player shows the same pixels as the sheet.
- Tab hidden: no work when not visible.

---

### Task 1: SpritePlayer

**Files:** Create `scripts/sprite_player.gd`, `tests/test_sprite_player.gd`

**Interfaces:** `class_name SpritePlayer extends VBoxContainer`; consts `SPEED_MIN := 0.1`, `SPEED_MAX := 4.0`, `DEFAULT_FPS := 12.0`; members `play_button: Button` (toggle, text "Pause" while playing, "Play" when paused), `speed_slider: HSlider`, `current_index: int`, `playing: bool` (true by default), `speed: float` (1.0);
`func set_frames(frames: Array[Image], base_fps: float) -> void` (null-safe, empty array clears; keeps time when the count is unchanged, resets otherwise; non-positive `base_fps` uses DEFAULT_FPS; shows frame `current_index`),
`func clear() -> void`, `func frame_count() -> int`, `func current_frame() -> Image` (null when empty),
`func set_speed(value: float) -> void` (clamped, syncs slider and label),
`func step(delta: float) -> void` (advances `_time` by `delta * base_fps * speed` while playing and more than one frame; updates the displayed frame only when the index changes; modulo handles huge deltas),
`_process(delta)` calls `step` only when visible in tree. Label texts: speed "2.00x - 20.0 fps", counter "3 / 8" (1-based).

- [ ] Step 1: tests: 4 frames at base 10 fps: `step(0.1)` gives index 1, then `step(0.25)` gives 3 (time 3.5), then `step(0.1)` wraps to 0; speed 2.0 doubles the advance (`step(0.1)` from 0 gives index 2); paused (`play_button.button_pressed = false` or `playing = false`) does not advance; one frame: no error and index 0; `clear()` and `set_frames([])`: `frame_count() == 0`, `current_frame() == null`; `step(1000.0)` stays in range; `set_speed(100.0)` clamps to 4.0 and `set_speed(0.0)` to 0.1; same count keeps time (set index 2, call `set_frames` again with new images of the same count: index still 2), different count resets to 0; frames of a different size than before do not error and the displayed texture has the new size; labels contain "2.00x" and "20.0 fps" after `set_speed(2.0)` with base 10 fps, and "3 / 4" at index 2. Run, expect FAIL.
- [ ] Step 2: implement (child `ZoomView` for display; single `ImageTexture` updated with `update()` when the size is unchanged, recreated otherwise). Run suite, expect PASS.
- [ ] Step 3: `CHANGES.md`, commit "Add sprite player control".

### Task 2: Wire into ExportTab

**Files:** Modify `scripts/export_tab.gd`, `tests/test_export_tab.gd`

**Interfaces:** `ExportTab.player: SpritePlayer`; layout `HBoxContainer` with `_preview` (expand) and `player` (custom minimum width 260); `_rebuild_sheet` builds the displayed frames (`_palette_frames` when the palette is applied, else CPU-outlined `_frames` when Outline is on, else `_frames`), composes the sheet from them (`compose(shown, false, grid)`) and calls `player.set_frames(shown, base_fps)` with `base_fps = frame count / animation length` (12 for a static pose); the player is cleared when frames are cleared/invalidated-to-empty (model change).

- [ ] Step 1: tests: after `set_frames` with 3 fake frames: `tab.player.frame_count() == 3`; with the palette on and applied, `tab.player.current_frame()` only holds palette colors and alpha 0/255; with Outline on (palette off) the displayed frame has the black ring pixel; toggling the grid keeps `current_index` (set index 2 first) and does not change the frame pixels; a new model clears the player (`frame_count() == 0` until frames arrive); the sheet cell pixels equal the player's frames pixels (compare frame 0 region of `tab.sheet` with `current_frame()` when the grid is off). Run, expect FAIL.
- [ ] Step 2: implement. Run suite, expect PASS.
- [ ] Step 3: real-display check (`tools/export_sample.gd` screenshot: player visible next to the sheet, speed slider changes label), `CHANGES.md`, commit "Add animated preview to the 2D Export tab".
