# Animated preview - Design

Show the exported frames as a looping animation next to the spritesheet preview, with a speed control.

## Behaviour

- Right area of the 2D Export tab becomes: [sheet preview (expands) | animation player (min 260 px)], palette strip and status below as before.
- The player shows exactly what is exported: the frames AFTER outline and palette (not the grid lines), nearest-neighbor, on the checkerboard, fitted to the panel (`ZoomView`, wheel zoom and drag still work).
- Controls: Play/Pause toggle button, speed slider 0.1x to 4x (step 0.05, default 1.0x), label "1.00x - 12.0 fps" and a frame counter "3 / 8".
- Speed 1.0x = the real speed of the animation: base fps = frame count / animation length (a static pose has 1 frame: nothing to play). Frame index = floor(time * base fps * speed) modulo frame count.
- Changing the frames (new render, palette, outline) keeps the playing/paused state and the speed; the time position is kept when the frame count is unchanged (so toggling the grid does not restart the loop) and reset otherwise.
- A single ImageTexture is updated per displayed frame (no copy of all frames as textures).

## Non-goals

Scrubbing, frame-by-frame stepping buttons, saving a GIF/APNG, background color choice.

## Structure

`scripts/sprite_player.gd` (`SpritePlayer`: `set_frames(frames, base_fps)`, `clear()`, `step(delta)`, `set_speed(x)`, `current_index`, `frame_count()`, `play_button`, `speed_slider`); `ExportTab` owns one player and feeds it from `_rebuild_sheet` with the frames that go into the sheet.
