# Pixel artist (rule-based redraw) - Design

## Intent

The user makes sprites for a video game from rigged 3D characters. Today the 2D Export tab renders the model at the frame size and recolors the result: it is a downscale, and it looks like one (texture noise, no readable shapes, a face that changes at every frame). The user also finds that the current palettes and styles do not work well, while the color reducer does. The user wants each frame to look redrawn by a person placing pixels, using the 3D model as the reference. Reinventing (bigger head, simplified clothes, drawn eyes) is welcome.

A throwaway prototype was built and reviewed by the user on `samples/player.glb` (Running and Walking, 8 frames, 36/64/96/256 px). The user asked for these corrections, all now in the prototype: silhouette outlines as an option, both eyes in every frame, and at 256 px white around both irises, a clearer beard and visible fingers. Rules and numbers below come from it.

The generic rules were then tried on two creatures, `samples/bat.glb` and `samples/scorpion.glb` (skeleton with meaningless bone names, no animation, no face points). Zones, tones and outlines work there too. Two flaws to fix: the bat's nearly black zones lose their shape, and the scorpion's shadows turn too red while its glossy highlights vanish.

Seven more models supplied by the user (robots, a superhero statue, a bust, a traveller) were drawn too. None has a skeleton, all are a single textured mesh of 200 thousand to 1.9 million triangles. Zones, tones and outlines work with no body parts at all. Lessons, all included below: depth steps must be relative to the model size, 8 zones are too few for colorful models (Grendizer's purple legs turned gray), and a person without a skeleton loses the eyes unless face points also work there.

The user then judged that the redraw lost too much detail, with a missing face on the traveller as the worst case. The rules were changed to tell noise from detail (see Detail and precision), and face points were made to work without a skeleton. All reference images were made again with these rules.

The prototype code is kept as a reference in `2027-01-01-pixel-artist-prototype/` (Python + a Godot dump script, never shipped). `artist.py` is the baseline for every constant not listed here. Its final images are in `tests/out/pixel-artist-reference/` on the user's machine (ignored by git).

## Goals

- Sprites that read as hand drawn from 36 to 256 px, for any GLB the app can open.
- Stable animation: colors, zones and face layout never flicker between frames.
- Same look in the sheet preview, the animated preview and the exported PNG.
- Offline and repeatable: same model, camera and options give the same pixels.

## Non-goals

Generative AI, hand editing of pixels in the app, several view directions in one export, error diffusion, per-body-part style settings, clothing details invented from nothing.

## Anti-goals

- Losing detail a viewer would notice: a face without eyes, missing stripes, panel lines, buttons or pockets. When in doubt, keep it.
- An eye, brow or limb that blinks on and off because of sub-pixel movement.
- Rules that only work on `player.glb` (bone names, colors or face coordinates written in the code).
- Losing the current result: the direct render stays available.

## Constraints

- Godot 4.6, `gl_compatibility` renderer, no compute shaders. The app also ships for Web without threads, so heavy work is fragment shader passes, and CPU work is cut into chunks with `await process_frame` as the palette stage does.
- Rendering needs a display; headless tests use synthetic buffers.
- In this renderer low 8-bit output values (below about 64) are distorted in the SubViewport readback. Data buffers must store values in 64..255 only.

## Approaches

- **A. Rule-based artist inside the app (chosen by the user).** Render data buffers, then decide every pixel by rules. Repeatable and stable; it is the longest to build and only invents what the rules describe.
- **B. Generative AI per frame.** Most inventive, but details change between frames, pixels are off grid, and it needs a paid service or a heavy local model.
- **C. Toon shader and pixel cleanup.** Quick, but still a downscale; it does not hold at 64 px.

## Pipeline

1. **Analyse the model once** (on load): body parts, color zones, color ramps, face points.
2. **Pose and exaggerate**: sample the animation, then scale head, hands and feet bones. The camera fit measures the exaggerated pose.
3. **Data buffers**, at frame size times K (8 up to 128 px, 4 above): unlit color, view-space geometry normal (no normal map), depth plus part id (flat, from the vertex's dominant bone).
4. **Reduce to the frame size on the GPU**: coverage, winning part, winning zone, shade value, median depth.
5. **Draw on the CPU at frame size**: cleanup, tones, inner lines, face, outer outline.
6. The existing chain follows: color reducer (when on), sheet, grid. The artist draws its own outline, so the existing outline ring and depth-edge pass are off in this mode.

### Parts
Known humanoid bone names (Mixamo and common variants, `:` is turned into `_` by Godot) give head, neck, hands, forearm+arm, feet, leg+thigh, torso, left and right apart. Unknown skeletons: one part per bone chain between branches (19 parts on the bat, 12 on the scorpion); extra chains join their parent when ids run out. No skeleton: one part per mesh surface.

Fingers (from 192 px up): the skin weights of fingers are often wrong (they are in `player.glb`), so they are not used. Each point of a hand joins the nearest finger bone segment in the rest pose. Fingers get their own shading and one soft line between neighbours, and the gaps between them stay open. Hands without finger bones stay a single shape.

### Zones
- An untextured material is one zone. A textured material is split by color: sample texels over the mesh surface weighted by area (not from rendered frames, so every animation gets identical zones), then diverse selection plus k-means in Oklab, with lightness counting less than hue (weights 0.75, 2.2, 2.2). The number of zones adapts, up to a limit set by Precision (8 to 25): a new zone is added only while it is clearly different from the others. A small but distinct color wins over one more shade of a large surface.
- A pixel first votes for its part, then for one zone inside that part, with a Gaussian window of 0.5 pixel. Areas below the minimum size join the neighbour they touch most, unless their color clearly contrasts with it: a small button stays, a speck of cloth does not.
- **Skin** is the main zone around the face points; **hair** is the main zone above the brows that is not skin. No fixed skin color is assumed, so dark, green or metal faces work. Without face points no zone is treated as skin or hair.
- On a head with face points, below 192 px, small zones on the face become skin. Zones covering more than 15% of the head (helmet, hat, mask) are kept.
- **Beard** (every size, in a darker tone below 192 px): the lower face where the texture is clearly darker than skin becomes one solid zone, colored between skin and hair.

### Model size
Every depth and distance rule uses units relative to the model's bounding box, so a model 2 or 20 units tall gives the same drawing. Rotations set in the 3D Viewer are respected (some models arrive lying down).

### Silhouette
Coverage is blurred by 0.42 pixel and cut at 0.5 (0.4 on hands and arms, so thin limbs survive). Loose islands under 6 px are dropped.

### Tones
Shade = normal dot light (from the top left of the view) - depth occlusion + cloth relief (texture lightness relative to its zone), smoothed inside each part, then cut into tones. Ramps shift hue: shadows cooler and a little more saturated, lights warmer; skin uses a softer ramp; very dark bases are lifted and their tones spread further apart, so leather, hair and a black bat keep a readable shape. Hue shift and added saturation shrink as the base gets more saturated, so orange does not turn pure red. From 192 px up, glossy materials (low roughness) get one small highlight tone. Emissive textures are added to the unlit color and are not darkened by shadows.

### Detail and precision
Two sliders, 0 to 100, both 70 by default (70 = value 1.0 in the prototype, 100 = about 1.4):

- **Detail** - how many small things are kept: minimum area, contrast needed to keep a small area, cloth relief, and **marks**. Marks are thin dark or light lines of the texture (panel lines, seams, stripes, folds) redrawn as strokes 1 px wide. Each takes the nearest color of the palette in use to its real texture color. Busy cloth raises its own threshold, so weave does not become strokes. Marks are used from 64 px up and not on a face that has face points.
- **Precision** - how closely shapes, colors and light follow the model: number of zones, number of tones (one or two more at high values), smoothing of light, of zones and of the silhouette.

At 0 and 0 the drawing is flat and very simplified; at 100 and 100 it is close to the model but still clean. Both redraw from the kept buffers, without a new 3D render.

### Values by frame size
These are the values at Detail 0 and Precision 0; the sliders move them towards more detail.

| Frame | Tones | Min area (px) | Relief | Head / hand / foot scale | Eye |
|---|---|---|---|---|---|
| 36 | 2 | 3 | 0.0 | 1.75 / 1.30 / 1.35 | one dark pixel each |
| 64 | 3 | 4 | 0.5 | 1.45 / 1.20 / 1.20 | 1x2 dark, brow on the near eye |
| 96 | 3 | 5 | 0.9 | 1.22 / 1.08 / 1.08 | dark pupil, white on the near eye only if the real eye is wider than 1.7 px, two brows, mouth |
| 128 | 5 | 4 | 1.4 | 1.18 / 1.06 / 1.06 | as 96; eyes much wider than human ones (masks, robots) come from the model |
| 256 | 5 | 9 | 1.6 | 1.00 / 1.00 / 1.00 | the real features of the model (see Face) |

True colors: from 64 px up, a pixel whose mean texture color is far from its zone gets the zone it looks like, unless the color is only a mix of two neighbouring zones. Inner lines never cover more than 30% of a color patch of up to 40 px, except where it lies clearly behind its neighbour. Eyes wider than human ones are drawn from the model at every size. Such a face counts as a rigid mask: its panels, horns and vents get lines and marks like any other surface, while human skin stays free of them, and mouth or eye colors are used only where the texture has a similar hue.

Scales and relief are interpolated between rows. Tones, minimum area and eye drawing use the closest row at or below the size. Below 36 the first row is used, above 256 the last.

### Face
- **Points** (eye centers and corners, brow ends, mouth corners) are stored relative to the head bone, or to the model itself when there is no skeleton, so statues and static people get a face too. They are found automatically on an unlit front view of the head: a symmetric pair of high-contrast spots. Detection is best effort and returns a confidence; it is unproven (the prototype used points marked by hand), so setting them by hand is a normal path and is built first.
- **Low confidence or wrong result:** a "Face points..." button opens that front view and the user clicks the two eyes, and optionally the mouth. The correction is remembered per model file (content hash) under `user://`. Without a skeleton the head is a sphere around the eyes, sized from the distance between them. Without face points, no face strokes are drawn and everything else still works.
- **Face layout is stable**: which eye is near, the gap between the eyes (average, at least 2 px) and the strokes drawn are decided once per stretch of animation in which the head faces the same way (left, front, right, profile, away). Running or walking is one stretch. In a spin or a fall the layout changes only when the head has clearly passed a limit (10 degrees of margin) and stays for at least 2 frames, so it cannot blink.
- **Features are not invented when there is room for the real ones.** From 192 px up, eyes, brows and mouth come from the model's own texture: averaged to the frame size, sharpened only towards dark (no light halos), and snapped to two small palettes made from the model's face (about 9 colors for eyes and brows, 5 for the mouth) shared by all frames. Eye white is kept inside the real eye opening. Ready-made eye drawings were tried at this size and rejected by the user.
- Below 192 px the features are smaller than a pixel, so they are drawn as minimal marks at the right place, never larger than the real eye by more than a pixel.
- If the far eye would touch the outline, the pair moves inward by up to 2 px. An eye is removed only when really hidden: covered by another part, or the head is turned away.
- At 256 px hair keeps visible locks and the face keeps stubble. The prototype still loses some hair locks and leaves the jacket and trousers slightly blotchy at 256 px: both must be improved and judged by the user on images.

### Face and color reducer
The reducer's algorithm does not change. The artist returns a mask of the face strokes, and the eye dark and eye white get reserved palette entries when the face is drawn, so a low color count cannot erase the eyes.

### Level changes
Requested by the user: wherever the surface changes level, a line of demarcation should be considered. Three sources, all measured relative to the model size and the pixel size:

- **Steps** (from 64 px): a small depth jump beyond what the slope of the surface explains, such as a trouser hem over a boot, a pocket, a strap.
- **Folds** (from 96 px): concave creases, where the normals turn towards each other, such as sleeve folds and joints. Thinned to 1 px.
- **Color borders** (from 96 px): different hues, or a large lightness difference, also when equally bright (an orange box on white armor). Shades of one hue count as one family, and thin stripes are never covered by a line.

Each source has a high and a low threshold: a weak stretch is kept only when connected to a strong one, and very short pieces are dropped. Strong changes get a full line, weak ones a darker tone that is always visible against its surroundings. The near side of a step gets a thin lighter edge where its tone allows it. The face is excluded (see Face).

### Outline
All settings apply without rendering again:

| Setting | Values | Default |
|---|---|---|
| Outer line | on / off | on |
| Outer thickness | 1 to 4 px | 1 |
| Inner lines | None / Overlaps / All shapes | All shapes from 64 px, Overlaps below |
| Inner line sensitivity | 0 to 100 (70 = prototype value 1.0) | 70 |
| Inner line strength | 0 to 100% | 100% |
| Color | Tinted / Black / Custom (color picker) | Tinted |
| Darkness (Tinted only) | 0 to 100% | 60% |
| Lighter on the lit side | on / off | off |

- Overlaps = a line where there is a strong depth step. All shapes = also every level change (below). Lines lie on the farther or darker side. Nothing is drawn across the face.
- Custom color applies to the outer line; inner lines stay tinted, otherwise a white or yellow outline would cover the drawing.
- Inner line sensitivity moves the thresholds of the level changes: low keeps only the main ones, high shows every fold.
- Inner line strength mixes the line color with the tone below in fixed steps, so it adds few colors.
- Thickness grows outward. The camera fit leaves room for it, so the line is never cut by the frame.
- A choice made by the user is kept when the size changes.

## User interface (2D Export tab)

- **Drawing:** Pixel artist (default) / Direct render. Direct render is today's behaviour; there only outer line and inner lines on/off are available, always black, same pixels as the current checkbox.
- **Detail** and **Precision** sliders, with a reset to the defaults.
- An **Outline** section with the settings above replaces the Outline checkbox.
- **Exaggerate proportions:** checkbox, on by default, disabled without a humanoid skeleton (bat and scorpion keep their real proportions).
- **Face points...** button with a short state: found, set by hand, not found.
- **Color reducer** ("Limit palette", color count, swatch strip): stays as it is, with the same algorithm, on top of either drawing mode.
- **Removed:** the Style dropdown and its presets (Game Boy, C64, Atari, Amiga, Arcade, Toon, Flat, Dithered), fixed palettes and the dither slider, with their code (`pixel_styles.gd`, the fixed palette and dither parts of `PaletteBuilder`) and their tests.
- Grid, zoom and the animated player work as now.

## Structure

- `scripts/model_analysis.gd`: parts, zones, ramps (pure logic where possible).
- `scripts/face_points.gd`: detection, storage, projection; `scripts/face_points_dialog.gd`: manual correction.
- `scripts/artist_buffers.gd` and shaders: buffers and reduction. Reuses the camera, seek, cancel and player-restore flow of `FrameRenderer`, and never changes the viewer's own meshes, materials or bone poses after a render.
- `scripts/pixel_artist.gd`: the drawing rules, pure functions on small buffers, no scene access.

## Errors

Meshes of up to 2 million triangles must work: no per-vertex script loops without need. No skeleton, no texture, no face or an unreadable texture degrade to simpler rules and never stop the export. Shader or readback failure shows a message in the status label; it never falls back to the direct render silently.

## Testing

- Headless tests on synthetic buffers: zone vote, cleanup, silhouette, ramps, each outline mode, level changes (a step, a slope that must give no line, a fold, an equally bright color border, a thin stripe that must survive), and the eye rule (two separate eyes in every frame while a synthetic head drifts by fractions of a pixel).
- The color reducer tests stay and must pass unchanged, except for the removed fixed palette and dither cases.
- Headless tests on `rig.glb`, `static.glb` and `overlap.glb`: parts, zones, no face, no skeleton.
- A display tool writes before/after sheets for 36, 64, 96 and 256 px at native size (never enlarged) and checks both eyes in every frame where they are visible, and writes face close-ups next to the original for inspection. It runs on `player.glb`, `bat.glb` and `scorpion.glb`, the creatures as a turntable of 8 views. Any other GLB can be passed by path, as was done for the seven static models. The user judges these images before the work is called done.
- Speed is a target, not a hard limit: 8 frames at 128 px within 3 s and 24 frames at 256 px within 15 s on the user's desktop, without the one-time model analysis and the camera fit. Measured at the end of step 1, before building on it. The UI stays responsive meanwhile. Web, 512 px and 128 frames must work, with no time target.

## Delivery order

0. Remove styles, fixed palettes and dither. 1. Buffers, parts, zones, silhouette, tones, marks, Detail and Precision sliders, and Drawing switch. 2. Outline controls. 3. Proportions. 4. Face points: dialog, strokes, then automatic detection. 5. Fingers, beard and the 256 px quality pass with the user.

## Left to the builder

Shader packing, chunk sizes, ramp constants, tone thresholds, detection method details, bone name table. `samples/player.glb`, `bat.glb` and `scorpion.glb` (about 118 MB together, untracked) are local references and are not committed; tools skip a missing file with a message.
