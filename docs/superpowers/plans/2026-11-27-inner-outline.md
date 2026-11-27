# Inner Outline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Checkbox steps.

**Goal:** Outline checkbox also draws lines where one part overlaps another, using a depth-edge post-process in the export render.

**Architecture:** Full-screen quad with a depth-edge shader inside `FrameRenderer`'s offscreen viewport, enabled by `set_outline`; layers keep it out of other views; `ExportTab` re-renders when Outline changes.

**Tech Stack:** Godot 4.6 (Compatibility renderer on this machine), GDScript, spatial shader, headless tests + real-display checks.

**Spec:** `docs/superpowers/specs/2026-11-27-inner-outline-design.md`

## Global Constraints

Base project rules (doc comments, English, UPPERCASE constants, no long dash, trailing newline, `CHANGES.md`, one commit per task, no push, no AI attribution). Suite green after every task. Layers: 1 model, 2 grid/overlay, 3 outline quad.

## Review Focus

- Quad invisible in the 3D Viewer tab, the Export left view and any other camera.
- Outline off: frames identical to before (no quad drawn, no extra cost).
- Frame sizes 16 and 512: line is 1 px, no artifacts at the image border.
- Smooth curved/slanted surfaces must not get dotted lines; model on transparent background keeps clean outer ring.
- Toggling Outline during a render cancels and re-renders; grid toggle still instant.
- Works when the camera is zoomed far/near (relative threshold, near/far planes).

---

### Task 1: Sample, shader, renderer quad, camera layers

**Files:** Create `shaders/depth_outline.gdshader`, `tools/outline_check.gd`; Modify `tools/make_test_glb.gd` (adds `samples/overlap.glb`), `scripts/frame_renderer.gd`, `scripts/orbit_camera.gd`, `tests/test_frame_renderer.gd`, `tests/test_orbit_camera.gd`

**Interfaces:**
- `FrameRenderer`: `const OUTLINE_LAYER := 4` (bit mask of layer 3), `func set_outline(on: bool) -> void`, `func is_outline_enabled() -> bool`. The render camera `cull_mask = MODEL_LAYER_MASK | OUTLINE_LAYER`. The quad is created in `setup`, child of the render camera, `visible = false` until `set_outline(true)`; shader parameter `ndc_depth_offset_compat: bool` set from `RenderingServer.get_current_rendering_method() == "gl_compatibility"`.
- `OrbitCamera`: `cull_mask = 3` (layers 1 and 2) set in `_init`.
- Shader: uniforms `depth_tex` (`hint_depth_texture`, nearest), `line_color` (black), `threshold = 0.02`, `compat_depth: bool`; helper converts depth to view depth with `INV_PROJECTION_MATRIX`; far-side step rule from the spec on the four neighbours at one pixel (`1.0 / VIEWPORT_SIZE`); non-edge pixels `discard`.

- [ ] Step 1: tests: `FrameRenderer.new()` after `setup(world)`: `is_outline_enabled()` is false, true after `set_outline(true)`, false again; `OrbitCamera.new().cull_mask & 4 == 0` and `& 1` and `& 2` set. Run, expect FAIL.
- [ ] Step 2: implement renderer quad, shader, camera mask; extend `make_test_glb.gd` with `overlap.glb` and regenerate samples. Run suite, expect PASS.
- [ ] Step 3: `tools/outline_check.gd` (real display): render `overlap.glb` at 128 px with outline off and on (single frame, camera framing the model from the front-side), save `tests/out/outline_off.png` and `tests/out/outline_on.png`; verify with PIL that the on-image has at least 20 more opaque pixels than the off-image that are black and have all four neighbours non-transparent (inner lines), and that the off-image has none.
- [ ] Step 4: `CHANGES.md`, commit "Add depth-edge inner outline to the frame renderer".

### Task 2: ExportTab wiring

**Files:** Modify `scripts/export_tab.gd`, `tests/test_export_tab.gd`, `tools/export_sample.gd`

**Interfaces:** `outline_check.toggled` calls `_invalidate()` (re-render); `render_now` calls `_renderer.set_outline(outline_check.button_pressed)` before rendering; compose keeps the CPU silhouette outline when the checkbox is on; `grid_check` unchanged (instant rebuild).

- [ ] Step 1: update the test: toggling `outline_check` increments `generation` and disables Export PNG until re-rendered; toggling `grid_check` still leaves `generation` unchanged and keeps Export PNG enabled; a render started with outline on passes the flag (assert via `_renderer.is_outline_enabled()` after `render_now`). Run, expect FAIL.
- [ ] Step 2: implement. Run suite, expect PASS.
- [ ] Step 3: `CHANGES.md`, commit "Re-render when the outline option changes".

### Task 3: End-to-end check

- [ ] Step 1: run `tools/export_sample.gd` on `overlap.glb` (outline on, 128 px) and view the screenshot and sheet; confirm lines at the arm/torso overlap, a clean outer ring, nothing in the 3D Viewer tab or the left view.
- [ ] Step 2: tune the threshold if lines are missing or noisy (record the final value), re-run the suite, `CHANGES.md`, commit "Verify inner outline end to end".
