# 2D Export tab - Design

## Intent

Generate a transparent PNG spritesheet of an animated GLB. The user frames the camera, picks an animation and sees the final spritesheet live. First version is "generation only"; pixel-art shading and filters will be added later in the same tab.

## Goals

- Top-level tabs: **3D Viewer** (existing) and **2D Export**.
- 2D Export layout: left = 3D view (zoom and orbit camera, same mouse mapping as the viewer: LMB orbit, Shift+LMB pan, wheel zoom, Home reset) with the animation dropdown below it; right (main area) = preview of the spritesheet that will be exported.
- Preview = the final spritesheet (all frames in a grid) on a checkerboard background, updated automatically (debounced) when the camera, animation or model changes.
- "Export PNG" button saves the sheet as RGBA PNG with transparency.
- A square frame guide on the left view shows exactly the area that is rendered.
- Animation dropdown lists the model animations; a model without animations gives a single frame (static pose, entry "(static pose)").

## Non-goals (v1)

- Pixel-art shaders and filters, frame size / FPS / layout options, JSON metadata, animated preview player, rotating the model from this tab (use the 3D Viewer tab).

## Constants chosen by the builder (user was told; become options later)

- FRAME_SIZE 128x128, FPS 12, columns = ceil(sqrt(frame count)), MAX_FRAMES 128, no padding.
- Frame times: `i * length / n` for `n = max(1, round(length * FPS))` (last frame excluded so loops do not duplicate the first pose).

## Approaches

- **A. Offscreen transparent SubViewport sharing the World3D (chosen).** A dedicated SubViewport (transparent_bg, own Environment with clear background, same ambient light as the viewer) renders each frame after `AnimationPlayer.seek(t, true)`. Grid and skeleton overlay sit on visual layer 2 and are culled by the render camera. Works headless-free on real GPU, deterministic per frame.
- B. Capture the visible left view: opaque background, includes grid, wrong aspect. Rejected.
- C. CPU rasterizer: far too much work. Rejected.

## Structure

- `scripts/spritesheet_builder.gd` (pure logic: columns, frame times, sheet assembly).
- `scripts/frame_renderer.gd` (offscreen viewport + render loop, square FOV maths).
- `scripts/export_tab.gd` (UI, debounce, PNG save), `scripts/checker_rect.gd`, `scripts/frame_guide.gd`.
- `main.gd`: TabContainer with the two tabs; `Viewer` emits `model_shown(result)`; Home resets the camera of the active tab.

## Verification

- Headless unit tests for builder, FOV maths, tab wiring, PNG save.
- Real-display run (`tools/export_sample.gd`) exports a PNG from `samples/rig.glb`; check alpha channel and layout with Python PIL, and screenshot the tab.
