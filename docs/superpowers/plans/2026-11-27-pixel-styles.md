# Pixel art styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A "Style" dropdown in the 2D Export tab (toon bands, flat colors, dithered, Game Boy, arcade 80s, Atari 2600, C64, Amiga) applied before the palette stage.

**Architecture:** Post-processing on `Image` frames. A style is a data preset in `PixelStyles` (color transform + fixed or adaptive palette + ordered dither). `PaletteBuilder` gains `set_palette` (fixed palette) and `set_dither` (Bayer offset inside `apply`). `ExportTab` runs the transform in the first palette pass.

**Tech Stack:** Godot 4 GDScript, headless tests (`tests/run_all.sh`).

**Spec:** `docs/superpowers/specs/2026-11-27-pixel-styles-design.md`

## Global Constraints

- Comments and names in English, no long dash, constants UPPER_CASE, early-exit one-liners, doc comment on every function.
- Alpha stays hard (threshold 128) whenever a style is active.
- Bayer ordered dither only, anchored to frame pixel coordinates (no flicker).

## Review Focus

- Style None must behave exactly as before (palette checkbox and spin unchanged).
- Changing style while a palette computation runs must cancel it (generation counter).
- Fixed palette with `colors` spin disabled; switching back to None restores the previous checkbox state.
- Fully transparent frame and 1x1 frame must not crash the transform or dither.

---

### Task 1: PaletteBuilder fixed palette, lightness-only matching, dither

**Files:** Modify `scripts/palette_builder.gd`; Test `tests/test_palette_builder.gd`

**Interfaces:**
- Produces: `set_palette(colors: PackedColorArray, lightness_only := false) -> void`, `set_dither(matrix_size: int, strength: float) -> void` (matrix_size 0 = off, else 2/4/8), `static to_oklab(color: Variant) -> Vector3` (public alias of `_to_oklab`), `static bayer_matrix(size: int) -> PackedInt32Array`.

- [ ] Tests: fixed palette `[black, white]` maps mid-gray bright to white; `lightness_only` maps a saturated dark red to black; dither 4x4 strength 1 on a flat mid-gray 8x8 frame yields both palette colors with roughly equal counts, deterministic and identical across two calls; strength 0 yields a single color.
- [ ] Implement, run tests, commit.

### Task 2: PixelStyles presets and color transform

**Files:** Create `scripts/pixel_styles.gd`; Test `tests/test_pixel_styles.gd`

**Interfaces:**
- Consumes: Task 1 `PaletteBuilder.to_oklab`.
- Produces: `PixelStyles.all() -> Array[Dictionary]` (index 0 = None; keys `name, bands, saturation, gray, snap_bits, palette (PackedColorArray, empty = adaptive), colors, dither (0/2/4/8), strength, lightness_only`), `PixelStyles.transform(frame: Image, style: Dictionary, cache: Dictionary) -> Image`.

- [ ] Tests: 9 styles, first is "None"; fixed palette sizes (Game Boy 4, C64 16, Arcade 16, Atari 128); `transform` with None returns same pixels; bands 2 on a gradient yields at most 2 distinct lightness values; `gray` yields r=g=b; `snap_bits` 4 yields channels that are multiples of 17; transparent pixels stay transparent; 1x1 frame OK.
- [ ] Implement, run tests, commit.

### Task 3: ExportTab integration

**Files:** Modify `scripts/export_tab.gd`; Test `tests/test_export_tab.gd`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces: `style_select: OptionButton`, `dither_slider: HSlider` on `ExportTab`.

- [ ] Tests: selecting a fixed-palette style turns the palette checkbox on and disables it and the colors spin; selecting None restores them; after `wait_palette()` with Game Boy, `palette.size() == 4`.
- [ ] Implement, run all tests, commit and push, update `CHANGES.md`.
