# GLB Explorer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Godot 4.6 desktop app that loads a GLB, shows it with Blender-style camera, rotation controls, animation playback, skeleton overlay and 5 view modes.

**Architecture:** One main scene: `SubViewportContainer` (3D viewer) + Properties panel. Small single-purpose scripts (camera, loader, view modes, skeleton overlay, UI panel) wired together by `main.gd` through signals. Wireframe is a barycentric shader on de-indexed copies of the meshes.

**Tech Stack:** Godot 4.6 (`/home/fabio/.local/bin/godot`), GDScript, headless test scripts run with `godot --headless --path . -s <script>`.

**Spec:** `docs/superpowers/specs/2026-11-27-glb-explorer-design.md`

## Global Constraints

- Godot 4.6, GDScript only. No addons, no pnpm/npm.
- Comments, names, UI text in English. Never use the long dash character; use `-`.
- Every function has a doc comment (`##`). Constants UPPERCASE with `_`. Private functions start with `_`.
- Exit conditions at top of functions, one-liners when possible (`if not x: return`).
- Text files end with an empty line.
- View modes exactly: Textured (default), Solid, Wireframe, Solid+Wire, Points.
- Camera: MMB orbit, Shift+MMB pan, wheel zoom, Home reset. Model rotation: sliders/fields X Y Z in degrees, plus Alt+LMB drag.
- No `git push` until a remote exists. No AI attribution in commit messages. Never `--no-verify`.
- Keep `CHANGES.md` at project root updated in every task.

## Review Focus

- GLB with no animations: animation dropdown/buttons hidden, no errors.
- GLB with no skeleton: bones checkbox disabled, no errors.
- Corrupt or non-GLB file: error shown in the UI status label, previous model kept.
- Opening a second file replaces the first (no leaked nodes, overlay and animation state reset).
- Mesh without normals or UVs: loads, Solid/Wire/Points still render.
- Very small (0.001) or very large (1000) models: framed correctly by the camera.

---

### Task 1: Scaffold, test GLB generator, test runner

**Files:**
- Create: `project.godot`, `.gitignore` (`.godot/`, `*.import`-free assets, `tests/out/`), `CHANGES.md`, `tools/make_test_glb.gd`, `tests/run_all.sh`
- Generated (committed): `samples/rig.glb` (skinned 3-bone mesh + animation "wave"), `samples/static.glb` (plain cube, no skeleton, no animations)

**Interfaces:**
- Produces: sample files above; `tests/run_all.sh` runs every `tests/test_*.gd` with `godot --headless --path . -s`, exits non-zero on first failure. Test scripts extend `SceneTree`, call `quit(0)` on pass, `quit(1)` after `push_error` on failure.

- [ ] **Step 1:** `git init`; create `project.godot` (name "GLB Explorer", main scene `res://main.tscn` placeholder to be created in Task 6, window 1280x800, renderer forward+).
- [ ] **Step 2:** Write `tools/make_test_glb.gd` (`extends SceneTree`): builds `rig.glb` (Skeleton3D with bones Root, Mid, Tip; MeshInstance3D with Skin; AnimationPlayer with animation "wave" rotating Mid) and `static.glb` (BoxMesh), exports with `GLTFDocument.append_from_scene` + `write_to_filesystem`.
- [ ] **Step 3:** Run `godot --headless --path . -s tools/make_test_glb.gd`. Expected: both files exist in `samples/`, no errors.
- [ ] **Step 4:** Write `tests/run_all.sh` and `tests/test_samples.gd`: loads both GLBs with `GLTFDocument.append_from_file`, asserts `rig.glb` contains one `Skeleton3D` with 3 bones and an `AnimationPlayer` with "wave"; `static.glb` contains none of these.
- [ ] **Step 5:** Run `bash tests/run_all.sh`. Expected: PASS.
- [ ] **Step 6:** Create `CHANGES.md` (first entry), commit "Scaffold project and sample GLBs".

### Task 2: Orbit camera

**Files:**
- Create: `scripts/orbit_camera.gd`, `tests/test_orbit_camera.gd`

**Interfaces:**
- Produces: `class_name OrbitCamera extends Camera3D` with
  `func frame(center: Vector3, radius: float) -> void` (sets target, distance = radius / sin(fov/2) * 1.1, clamps near/far from radius; radius <= 0 uses 1.0),
  `func reset() -> void` (back to last `frame` values and default yaw/pitch),
  `func orbit(delta_pixels: Vector2) -> void`, `func pan(delta_pixels: Vector2) -> void`, `func zoom(steps: float) -> void` (multiplicative, distance clamped to [radius*0.05, radius*50]),
  `_unhandled_input` maps MMB / Shift+MMB / wheel / Home to those methods. Alt+LMB is ignored by the camera.
  Properties: `target: Vector3`, `distance: float`, `yaw: float`, `pitch: float` (pitch clamped to +-89 deg).

- [ ] **Step 1:** Write `tests/test_orbit_camera.gd`: `frame(Vector3.ZERO, 1.0)` places camera at distance > 1 looking at origin (`-basis.z` points to target); `orbit(Vector2(100,0))` changes yaw, keeps distance; `orbit(Vector2(0,100000))` keeps `abs(pitch) <= deg_to_rad(89)`; `zoom(1)` shrinks distance, `zoom(-1000)` stays under `radius*50`; `pan` moves target perpendicular to view dir; `frame(Vector3.ZERO, 0.0)` does not produce NaN; `reset()` restores framed state.
- [ ] **Step 2:** Run test. Expected: FAIL (class missing).
- [ ] **Step 3:** Implement `scripts/orbit_camera.gd` per interface; transform recomputed from target/yaw/pitch/distance after each change.
- [ ] **Step 4:** Run test. Expected: PASS.
- [ ] **Step 5:** Update `CHANGES.md`, commit "Add Blender-style orbit camera".

### Task 3: Model loader

**Files:**
- Create: `scripts/model_loader.gd`, `tests/test_model_loader.gd`

**Interfaces:**
- Produces: `class_name ModelLoader extends RefCounted` with
  `static func load_glb(path: String) -> Dictionary` returning `{ "root": Node3D, "bounds": AABB, "skeletons": Array[Skeleton3D], "anim_player": AnimationPlayer or null, "error": String }`. On failure `root` is null and `error` is non-empty; nothing is thrown.
  `static func compute_bounds(root: Node3D) -> AABB` (union of all MeshInstance3D global AABBs; empty AABB when no meshes).
  `static func find_nodes(root: Node, type_name: StringName) -> Array[Node]`.

- [ ] **Step 1:** Write `tests/test_model_loader.gd`: `samples/rig.glb` returns non-null root, one skeleton, anim_player with "wave", bounds size > 0; `samples/static.glb` returns no skeletons and `anim_player == null`; `res://nonexistent.glb` and a text file renamed `.glb` (created at runtime in `tests/out/`) return `root == null` and non-empty `error`.
- [ ] **Step 2:** Run test. Expected: FAIL.
- [ ] **Step 3:** Implement with `GLTFDocument.append_from_file` + `generate_scene`; check returned `Error` and null scene.
- [ ] **Step 4:** Run test. Expected: PASS.
- [ ] **Step 5:** Update `CHANGES.md`, commit "Add GLB loader".

### Task 4: View modes

**Files:**
- Create: `scripts/view_modes.gd`, `shaders/wire.gdshader`, `tests/test_view_modes.gd`

**Interfaces:**
- Consumes: `ModelLoader.find_nodes`.
- Produces: `class_name ViewModes extends RefCounted`, `enum Mode { TEXTURED, SOLID, WIREFRAME, SOLID_WIRE, POINTS }`,
  `func apply(root: Node, mode: Mode) -> void` (idempotent, callable repeatedly and in any order; first call per MeshInstance3D stores original mesh in meta `orig_mesh`),
  `func set_point_size(size: float) -> void`.
  Behavior: TEXTURED restores `orig_mesh` and original materials. SOLID, WIREFRAME, SOLID_WIRE use a lazily built de-indexed copy (`SurfaceTool.create_from` + `deindex` + `generate_normals` only when normals are missing, bones/weights preserved, stored in meta `wire_mesh`) with a `ShaderMaterial` on `wire.gdshader` (uniforms `show_solid: bool`, `show_wire: bool`, `solid_color: vec4`, `wire_color: vec4`, `line_width: float`; barycentric from `VERTEX_ID % 3`; wireframe-only discards solid fragments). POINTS uses a lazily built `PRIMITIVE_POINTS` mesh from the original surface arrays (index removed, bones/weights kept, stored in meta `points_mesh`) with an unshaded `StandardMaterial3D` using `use_point_size`.

- [ ] **Step 1:** Write `tests/test_view_modes.gd` on `samples/rig.glb`: after each mode, every MeshInstance3D has expected mesh identity (`orig_mesh` for TEXTURED, `wire_mesh` for the three wire modes, `points_mesh` for POINTS); points mesh surface primitive is `Mesh.PRIMITIVE_POINTS`; wire mesh has no index array; shader parameters `show_solid`/`show_wire` equal (true,false), (false,true), (true,true) for SOLID, WIREFRAME, SOLID_WIRE; switching Points -> Textured -> Points does not rebuild meshes (same instance); mesh without normals/UV (built in-test with `ArrayMesh` from positions only) applies all 5 modes without error.
- [ ] **Step 2:** Run test. Expected: FAIL.
- [ ] **Step 3:** Write `wire.gdshader` and implement `ViewModes`.
- [ ] **Step 4:** Run test. Expected: PASS.
- [ ] **Step 5:** Update `CHANGES.md`, commit "Add view modes with barycentric wireframe shader".

### Task 5: Skeleton overlay

**Files:**
- Create: `scripts/skeleton_overlay.gd`, `tests/test_skeleton_overlay.gd`

**Interfaces:**
- Produces: `class_name SkeletonOverlay extends MeshInstance3D` with
  `func bind(skeletons: Array[Skeleton3D]) -> void` (empty array clears and hides),
  `func set_enabled(value: bool) -> void`,
  `_process` rebuilds an `ImmediateMesh` of lines parent-to-child in world space plus a small octahedron or cross at each joint; material unshaded, `no_depth_test = true`, `render_priority` high, vertex color.

- [ ] **Step 1:** Write test: bind `rig.glb` skeleton, enable, run one `_process`, assert mesh has surface with vertex count > 0; change a bone pose, `_process` again, assert vertex positions differ; `bind([])` yields no surface; `set_enabled(false)` hides node.
- [ ] **Step 2:** Run test. Expected: FAIL.
- [ ] **Step 3:** Implement. Bone position = `skeleton.global_transform * skeleton.get_bone_global_pose(i).origin`.
- [ ] **Step 4:** Run test. Expected: PASS.
- [ ] **Step 5:** Update `CHANGES.md`, commit "Add skeleton overlay".

### Task 6: UI panel, main scene, wiring

**Files:**
- Create: `main.tscn`, `scripts/main.gd`, `scripts/ui_panel.gd`, `scripts/viewer.gd`, `tests/test_main.gd`

**Interfaces:**
- Consumes: all previous classes.
- Produces: `class_name UiPanel extends PanelContainer` signals `open_requested`, `view_mode_changed(mode: int)`, `rotation_changed(degrees: Vector3)`, `rotation_reset`, `bones_toggled(on: bool)`, `play_requested(anim: StringName)`, `stop_requested`, `loop_toggled(on: bool)`; methods `set_animations(names: Array[StringName])` (empty hides the animation section), `set_has_skeleton(v: bool)` (false disables bones checkbox), `set_status(text: String)`, `set_rotation(degrees: Vector3)`.
  `class_name Viewer extends Node3D`: owns `OrbitCamera`, `ModelPivot` (Node3D, model parent), `SkeletonOverlay`, light(s), ground grid; `func show_model(result: Dictionary) -> void` frees previous model, resets rotation and overlay, frames camera on bounds; Alt+LMB drag rotates `ModelPivot` (horizontal drag = Y, vertical = X) and emits `rotation_changed`.
  `main.gd`: FileDialog (filter `*.glb, *.gltf`), drag and drop via `get_window().files_dropped`, connects signals, shows loader `error` in status label and keeps previous model on failure. Default view mode TEXTURED, shown selected in the OptionButton.

- [ ] **Step 1:** Write `tests/test_main.gd`: instantiate `main.tscn`, call `main.open_file("res://samples/rig.glb")`; assert animation list == ["wave"], bones checkbox enabled, default mode TEXTURED; open `static.glb`: animation section hidden, bones checkbox disabled, old model freed (pivot child count == 1); open invalid path: status text non-empty and pivot still holds the static model; `rotation_changed(Vector3(30,45,60))` sets pivot rotation_degrees to the same; `play_requested("wave")` makes `AnimationPlayer.is_playing()` true, `stop_requested` makes it false.
- [ ] **Step 2:** Run test. Expected: FAIL.
- [ ] **Step 3:** Build `main.tscn` layout (HSplit: viewer `SubViewportContainer` expand, Properties panel 300 px wide with sections File, View, Rotation, Animation, Skeleton, status label) and implement scripts.
- [ ] **Step 4:** Run `bash tests/run_all.sh`. Expected: all PASS.
- [ ] **Step 5:** Run the app (`godot --path .`) with `samples/rig.glb`; check by screenshot or by eye: orbit/pan/zoom, rotation sliders, play wave, bones visible and moving, all 5 modes. Fix any issue found, re-run tests.
- [ ] **Step 6:** Update `CHANGES.md`, commit "Add UI panel and main scene".
