# Output palette - Design

## Goal

Limit every exported frame to the SAME palette of N colors (user option). Flow requested by the user: pre-render all frames, pick the colors, build one palette, apply it to every frame. With the palette active, alpha is hard (user choice): a pixel is fully opaque or fully transparent (threshold 50%).

## Decisions

- **Apply step = remap, not a second 3D render.** The render is deterministic, so mapping each pixel to the nearest palette color equals rendering again; it is far faster. The pipeline stays two-phase (render all, then palette, then apply), so later pixel-art shaders that run inside the render feed the same palette step.
- **Color choice:** one weighted histogram over ALL frames. Each frame has the same total weight (1 / its opaque pixel count), so a color that is rare in pixel count but present in a small frame is not lost. Colors are bucketed to 5 bits per channel (32768 buckets, each keeps the weighted mean of its real colors); median cut in Oklab splits the buckets into N boxes; a palette color is the weighted mean (sRGB) of its box. Palette sorted by Oklab lightness.
- **Mapping:** each pixel goes through its 5-bit bucket to the nearest palette color (Oklab distance), cached per bucket.
- **Order in the pipeline:** render (inner outline lines included) -> CPU outer outline ring (so black is in the palette) -> palette (alpha thresholded) -> sheet -> grid overlay (the grid is NOT quantized).
- **UI:** "Limit palette" checkbox (off by default) + "Palette colors" SpinBox 2..256 (default 16) under the options; a swatch strip with the palette under the preview. Export PNG is disabled while the palette is computed. The unquantized sheet is shown meanwhile.
- **Responsiveness:** computed in the main thread in chunks (await a process frame every few frames), cancelable by a generation counter. No threads.
- No dithering in v1 (nearest color).

## Non-goals

Dithering, loading a fixed palette, palette editing/export file, quantizing the grid.
