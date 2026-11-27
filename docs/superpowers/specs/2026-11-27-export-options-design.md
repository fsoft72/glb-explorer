# Export options - Design

Extends `2026-11-27-2d-export-design.md`.

## Goals

- **Frames:** SpinBox 1..128, default = automatic count of the selected animation (round(length * 12 fps)); reset to automatic when the animation changes; fixed 1 and disabled for a static pose. Times are `i * length / count`.
- **Frame size:** SpinBox 16..512 px (square), default 128. The square guide stays.
- **Outline:** checkbox (default off): 1 px opaque black border around the silhouette (pixels with alpha > 0 count as figure), drawn outside the figure.
- **Grid:** checkbox (default off): 1 px semi-transparent white lines on the last pixel row/column of every cell, drawn into the PNG and shown in the preview.
- **Preview zoom:** mouse wheel zooms around the cursor (x1.25 per notch, 0.25x..16x, nearest filter), left-drag pans, double click fits to the pane.

## Non-goals

Outline color/thickness, grid color, non-square frames, columns option (all later, with the pixel-art options).

## Approach

Outline and grid are CPU post-processing with native Image operations (`blit_rect_mask`, `blend_rect`) on the rendered frames. Raw frames are kept, so toggling outline/grid rebuilds the sheet without re-rendering. Frame count and size change re-render (invalidate, as the camera does).

## Structure

`SpritesheetBuilder` gains `auto_count`, `times_for_count`, `outline`, `draw_grid`, `compose`. New `ZoomView` (extends `CheckerRect`) replaces the preview TextureRect. `FrameRenderer.set_frame_size`. `ExportTab` gets the option widgets under the animation dropdown.
