# GLB Explorer - Design

## Intent

Desktop app (Godot 4.6, GDScript) to inspect GLB files: load, orbit, rotate, play animations, see skeleton, switch view modes.

## Goals

- Load GLB at runtime (FileDialog + drag and drop) via `GLTFDocument.append_from_file`.
- Blender-style camera: LMB drag orbit, Shift+LMB drag pan, wheel zoom, Home reset.
- Rotate model on 3 axes: sliders + numeric fields in the Properties panel, Alt+LMB drag in viewport.
- Animation dropdown + Play/Stop + Loop, shown only when the GLB has animations.
- Skeleton overlay (bones and joints, drawn on top, follows animation), toggle checkbox.
- View modes: Textured (default), Solid, Wireframe, Solid+Wire, Points.

## Non-goals

- Build/export, material editing, formats other than GLB/GLTF.

## Approaches

- **A. Shader on de-indexed meshes (chosen).** Meshes are converted to non-indexed triangles with `SurfaceTool` on import. A spatial shader derives barycentric coordinates and draws edges. One mechanism covers Solid, Wire and Solid+Wire, works with skinning and animation. Cost: more vertices in memory.
- B. Viewport `DEBUG_DRAW_WIREFRAME`. Global, cannot combine solid and wire, also affects grid and skeleton overlay. Rejected.

## Structure

- `main.tscn`: SubViewport 3D (left) + Properties panel (right).
- `orbit_camera.gd`, `model_loader.gd`, `view_modes.gd`, `skeleton_overlay.gd`, `ui_panel.gd`.
- Original materials are stored per surface so Textured can be restored.
- Points mode: surfaces rebuilt with `PRIMITIVE_POINTS`, bones/weights kept, adjustable point size.

## Verification

- Script generates a test GLB (skeleton + animation) with Godot.
- `godot --headless` for errors, then run the app to check visually.

## Project

- `CHANGES.md` at root, `git init`, commit at the end. No push until a remote exists.

## Left to the builder

- Exact UI layout, colors, shader details, camera sensitivity values.
