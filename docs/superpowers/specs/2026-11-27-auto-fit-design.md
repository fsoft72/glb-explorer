# Auto-fit camera to the animated figure - Design

Problem: the export camera is framed on the rest-pose bounds sphere, so the figure often fills only ~40% of the frame and can leave the square in animations like "Dead".

## Behaviour

- The export camera is fitted automatically when a model is loaded and when the animation changes. A "Fit to animation" button repeats it on demand. User camera moves never trigger a fit by themselves.
- Fit uses the REAL rendered figure: after each render the union of the non-transparent pixels (`Image.get_used_rect`) of all frames is measured. The camera orientation is kept; its target is shifted in the view plane so the union box is centered, and its distance is scaled so the box fills 90% of the frame (largest side). The render is repeated until stable (|shift| < 2 px and |scale - 1| < 0.08) or after 5 passes. If the box touches the frame border the figure is clipped, so the scale is at least 1.15 for that pass (1.5 was tried: it overshot and oscillated on a real model).
- Frames with no visible pixels: nothing to fit, no change.
- Home resets to the last fitted view (`OrbitCamera.refocus` records it).

## Non-goals

Per-frame (moving) camera, margin option, fitting on frame count/size changes, root-motion tracking.

## Approach

Measure-from-render (chosen): exact for skinned/animated meshes, reuses the render pipeline and the existing invalidate/debounce loop (a camera change triggers the next render). Rejected: CPU skinning of all vertices (slow on big models like 50 MB GLBs); bone-position bounds (misses mesh volume).

## Structure

`scripts/frame_fit.gd` (pure maths: `union_rect`, `adjustment`), `OrbitCamera.refocus(target, distance)`, `ExportTab` (`request_fit`, `fit_step`, "Fit to animation" button).
