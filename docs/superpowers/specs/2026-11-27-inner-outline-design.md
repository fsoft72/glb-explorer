# Inner outline (depth edges) - Design

Extends the export options design. The user wants the outline on all parts, also inside the figure (e.g. an arm in front of the torso), not only on the outer silhouette.

## Decision (user chose approach A)

Screen-space depth-edge post-process drawn inside the offscreen export render. Approaches B (inverted hull) and C (color edges) were rejected: B needs smooth normals and shows in the viewer, C is noisy on texture detail.

## Behaviour

- Outline checkbox = depth edges (GPU, inside every rendered frame) + the existing CPU silhouette ring (kept: it also covers alpha-cut areas that write no depth). Both are 1 px at the frame size, black.
- A pixel gets a line when it is the FAR side of a depth step: a neighbour (left, right, up or down) is nearer by more than 2 percent of the pixel's view depth, while the opposite neighbour is not (this ignores smooth slopes). Background counts as infinitely far, so the outer ring also comes out of this pass.
- Toggling Outline now re-renders (invalidate), because the lines are part of the render. Grid still rebuilds instantly.
- Works in Compatibility and Forward+ (depth texture only; the normal-roughness texture is Forward+ only and is not used). The shader converts depth to view depth with the renderer-specific NDC rule (Compatibility: depth * 2 - 1).

## Structure

- `shaders/depth_outline.gdshader`: full-screen post-process (`POSITION = vec4(VERTEX.xy, 1.0, 1.0)`), `hint_depth_texture`, discards non-edge pixels.
- `FrameRenderer`: a quad (child of the render camera, layer 3, `extra_cull_margin` large) with that material; `set_outline(on)`.
- Visual layers: 1 = model, 2 = grid and skeleton overlay, 3 = outline quad. The render camera sees layers 1 and 3. `OrbitCamera` sees layers 1 and 2 only, so no other view ever draws the quad.
- New sample `samples/overlap.glb` (a "torso" box with a rotated "arm" box in front of it) to check inner lines.

## Non-goals

Crease or material-boundary lines, line color or thickness options, normal-based edges.
