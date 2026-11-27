# Pixel art styles - Design

## Goal

A "Style" dropdown in the 2D Export tab that gives the exported frames a retro pixel art look: toon bands, flat colors, dithering, Game Boy, arcade 80s, Atari 2600, C64, Amiga. The look must show in the live sheet preview, the animated preview and the exported PNG.

## Approaches

- **A. Post-processing on the rendered `Image` frames.** A style is a data preset (color transform + palette + dither). Pros: small, deterministic, testable, a new style is one row of data, reuses the palette stage. Cons: bands follow the final color (textures included), not the light, so toon is an approximation.
- **B. Toon and flat as a shader inside the render.** True light bands. Cons: touches `frame_renderer.gd` and every mesh material, texture handling is awkward, more risk.
- **C. Start with A, add the toon shader later if A is not enough.** Chosen by the user. Presets stay the same, so nothing is wasted.

## Decisions

- **Pipeline order:** render (inner outline lines included) -> style color transform -> CPU outer outline ring -> palette stage (with optional ordered dither) -> sheet -> grid overlay. The existing "Limit palette" flow is reused, not duplicated.
- **Style preset (data only, in `scripts/pixel_styles.gd`):**
  - `bands`: number of Oklab lightness levels (0 = off), applied before the palette. Posterize L only, keep a/b.
  - `saturation`: multiplier on Oklab chroma.
  - `gray`: true for Game Boy (luminance only before mapping to the 4 greens).
  - `palette`: fixed `PackedColorArray`, or empty = adaptive palette with `colors` entries (existing diverse-selection builder).
  - `snap_bits`: channel precision before palette building (Amiga = 4, i.e. 12 bit color), 0 = off.
  - `dither`: none, Bayer 2x2, Bayer 4x4, Bayer 8x8; `dither_strength` default per style.
- **Dithering is ordered (Bayer), never error diffusion.** The pattern is anchored to the frame pixel coordinates, so it does not flicker between frames of an animation. Implemented inside `PaletteBuilder.apply` as a per-pixel offset on the color before the nearest lookup (existing bucket cache still works because the lookup key is the offset color).
- **Fixed palettes** are passed to `PaletteBuilder` through a new `set_palette(colors)` that skips `add_frame`/`build`; `apply` is unchanged otherwise (hard alpha).
- **Presets (first version, values can be tuned):**
  - None: no style, current behavior.
  - Toon bands: bands 4, adaptive 16 colors, no dither.
  - Flat colors: adaptive 8 colors, saturation 1.15, no bands, no dither.
  - Dithered: adaptive 16 colors, Bayer 4x4.
  - Game Boy: gray, fixed 4 greens, Bayer 4x4.
  - Arcade 80s: fixed 16 saturated colors, no dither (user call: the word "arcade" is vague, this is the assumption).
  - Atari 2600: fixed NTSC palette of 128 colors, no dither. Per scanline limits are NOT emulated.
  - C64: fixed 16 colors (Pepto), Bayer 2x2.
  - Amiga: adaptive 32 colors, snap 4 bits, Bayer 4x4.
- **UI:** `Style` OptionButton under the Palette controls, plus a `Dither strength` slider (0..1). Choosing a style other than None turns "Limit palette" on and disables its checkbox; colors spin is enabled only for adaptive styles. The swatch strip shows the style palette. None restores the user's previous palette settings.
- **Performance:** same chunked, cancelable, main-thread flow as the palette stage (generation counter). Style transform is a per-frame step cached with the outlined frames; changing only the style or dither re-runs from the style step, not the 3D render.

## Non-goals

Toon light shader (approach C, later), error diffusion dithering, user-defined styles or palette files, per scanline or per tile color limits, forced low resolution (the frame size option already controls pixel size).

## Anti-goals

Flicker between animation frames, a style that silently ignores the "Limit palette" result, or presets that change the frame size or alpha rules (alpha stays hard whenever a palette is active).

## Left to the builder

Exact fixed palette hex values (Game Boy DMG greens, Pepto C64, NTSC Atari table, arcade 16), Bayer matrix scaling, default strengths, and the toon band count tuning on a real character model (compare outputs with `tools/palette_compare.gd` style checks).
