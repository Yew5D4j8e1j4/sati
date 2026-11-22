# Paint audit — commit `6c4f073`

Scope: the path from Clay render commands to SDL GPU instances, in `sati/paint.odin`, `sati/renderer_*.odin`, and the color/clip/image/text helpers they call. Line numbers are pinned to `6c4f073`; the working tree has later unrelated edits to `sati/app.odin`, `sati/ui.odin`, `sati/widgets.odin`, `src/layout.odin` and `src/main.odin`. No production code was changed by this audit.

## Files and inventories read

- Inventories rebuilt in this directory from a clean `git archive 6c4f073`:
  - `procs_by_refs.txt`, `types_by_refs.txt` — exact case-sensitive word counts over all 18 `.odin` files (definitions, comments, strings and homonyms included; not semantic call counts).
  - `file_sizes.txt` — line counts (Clay 606, paint 383, renderer_quad 439, renderer_text 439, renderer_image 372, renderer_frame 278, renderer_gpu 259, renderer_pipeline 257, fonts 403, images 139, ui 290, app 416, input 438, layout 152, widgets 50, test 40, src/layout 145, src/main 33).
  - `rg-evidence.txt` — grouped `rg -n` output for paint stream, colors, clip geometry, GPU instances, shadows/borders/gradients, image crop, text, dead/waste, shader, and probe.
  - `probe.odin.txt` — a disposable test used to measure sizes and observe behavior against `6c4f073`.
- Baseline checks: `odin test` on the archived commit and `odin build` both pass. The probe passed at both the default `PAINT_COMMAND_CAPACITY=4096` and an overridden `=8`.

## Core design

`frame_end` (`sati/app.odin:388-412`) ends Clay layout, obtains the render-command array, and calls `ui_paint_build`. That function (`sati/paint.odin:315-383`) walks Clay commands once and fills a `Paint_Source` with two kinds of entries: shapes (a `Paint_Command` with resolved data) and scope markers (clip start/end, overlay start/end). `paint_build` (`sati/paint.odin:164-222`) makes a second pass with small stacks for clip rectangles and overlay tints, resolving each shape's final clip rectangle, rounded-clip index and overlay coefficients into a `Paint_Frame`. `gpu_render` (`sati/renderer_frame.odin:10-91`) then asks `gpu_collect_instances` to convert each `Paint_Command` into one or more 156-byte `Quad_Instance` values, uploads them, and draws in batches of at most 16 textures. Clip geometry makes a parallel trip: `ui_clips_resolve` → `Hit_Scene.clips` → `Paint_Frame.clips` → `Renderer.gpu_clips`, where it is converted to device pixels for the fragment shader.

Measured sizes (probe): `Paint_Source_Command` 160 B, `Paint_Command` 128 B, `Paint_Source` 655,368 B, `Paint_Frame` 529,416 B. Both large arrays are allocated per frame from the frame scratch arena, which is reset at the next `frame_begin` (`sati/app.odin:353`); this is arena pressure, not a heap leak.

## Ranked findings

### 1. Duplicate capacity guard in `gpu_append_image` — delete
`sati/renderer_image.odin:303-307` and `308-312` are byte-for-byte identical `if instance_count^ == QUAD_INSTANCE_CAPACITY { … return }` blocks. The first always returns, so the second is unreachable. `gpu_append_instance` (`sati/renderer_quad.odin:168-173`) performs the same test a third time for every primitive. One guard in `gpu_append_instance` is sufficient for all paths. No tradeoff: removing the second block cannot change behavior.

### 2. Redundant assert inside its own guard — delete
`sati/renderer_frame.odin:136-138`: `if instance_count > 0 { assert(instance_count > 0, "…") }`. The assert can never fail. Remove the line and keep the guard's actual work.

### 3. Two full-capacity command arrays per frame — design waste
`Paint_Source.commands` (4096 × 160 = 655,360 B) and `Paint_Frame.commands` (4096 × 128 = 524,288 B) coexist for one forward transform. `paint_build` never revisits earlier commands; its only state is the two small stacks at `sati/paint.odin:169-170`. The source array is richer than the frame array because scope markers carry `kind`, `clip_index`, `axes` and `color` that resolved shapes do not need. Combined scratch high-water mark is about 1.13 MiB per frame.

Tradeoff: resolving in place into one array would roughly halve the per-frame footprint, but it would erase the clean boundary that currently makes `paint_build` independently testable (the probe drives it directly). Keeping two arrays is defensible if the scratch arena is already sized generously; the cost is memory, not correctness.

### 4. Scope entries pay for a full `Paint_Command` — design waste
`Paint_Source_Command` (`sati/paint.odin:111-117`) embeds a 128-byte `Paint_Command` in every entry. For `.Clip_Start` only `command.bounds` is read (`sati/paint.odin:184`); `.Clip_End`, `.Overlay_Start`, `.Overlay_End` read no command fields at all. Up to 112 bytes per scope entry are unused. A narrower source entry (bounds + metadata) would cut the source array significantly. Same tradeoff as finding 3 — this is the concrete source of most of that waste.

### 5. Clip geometry duplicated three times per frame — duplicated state
`ui_clips_resolve` (`sati/layout.odin:112-125`) writes `Hit_Scene.clips`; `paint_build` copies that slice verbatim into `Paint_Frame.clips` (`sati/paint.odin:167-168`); `gpu_prepare_clips` (`sati/renderer_quad.odin:74-94`) transforms it into `Renderer.gpu_clips` (device pixels + parent link). The middle copy is a straight 5,120-byte `copy` of `[CLIP_CAPACITY]Clip_Geometry` — same type, no transform. Passing the slice through the build functions would remove the field and the copy. Tradeoff: `Paint_Frame` currently owns everything the renderer needs, which makes it self-contained; removing the field couples `gpu_collect_instances` to the hit scene or to an explicit parameter.

### 6. Three color representations and two copies of the same transform — needless layer
`CLAY.Color` is `[4]f32` in 0..255; `Paint_Color` (`sati/paint.odin:15-17`) is the same four values in a struct; `SDL.FColor` is linear 0..1. `paint_color` (`sati/paint.odin:241-243`) is a field-by-field relabel with no math. `color_to_fcolor` (`sati/renderer_quad.odin:367-374`) and `paint_overlay_color` (`sati/paint.odin:155-162`) each implement the sRGB→linear conversion; they differ only in whether the input is pre-divided by 255, and both call the shared `srgb_to_linear_f32`. `fcolor_to_linear` (`sati/renderer_quad.odin:376-383`) is used once (`sati/renderer_frame.odin:166`). `Paint_Width` (`sati/paint.odin:31-33`) duplicates `Clay_Border_Width` and is manually copied at `sati/paint.odin:304-306` and `333-335`.

Tradeoff: collapsing `Paint_Color` into `CLAY.Color` removes a trivial type and two copy sites; unifying the two sRGB conversions removes duplicated math. The linear-light boundary itself should stay — the shader mixes in linear light (`shaders/quad.frag:283-288`) and the offscreen target is sRGB.

### 7. Three near-identical append functions — needless duplication
`paint_add` (`sati/paint.odin:100-107`), `paint_source_add` (`124-129`) and `paint_source_scope` (`131-136`) all check capacity, store one entry and increment. The first uses `>=`, the other two `==` (safe because all callers increment by one). Only `paint_add` is called once (`:179`); the other two are called from `ui_paint_box` and `ui_paint_build`. One `append` helper with a kind parameter would cover all three. Tradeoff: the distinct names currently document intent at call sites; merging is cosmetic unless finding 3 is done, in which case `paint_add` disappears with `Paint_Frame.commands`.

### 8. Unreachable `case:` in `gpu_collect_primitive` — delete if compiler allows
`Paint_Data` (`sati/paint.odin:57-64`) has six variants, and `gpu_collect_primitive` (`sati/renderer_quad.odin:127-161`) handles all six explicitly before a bare `case: return` at `:159-160`. The default cannot execute. Odin accepts exhaustive union switches without a default in many cases; verify by deleting and rebuilding. Very low value either way.

### 9. `gpu_render` overflow branch — collapse
`sati/renderer_frame.odin:78-83` branches on `instance_count < 0` only to pass `0` instead of the sentinel to `gpu_render_target`. `max(instance_count, 0)` is equivalent. Cosmetic, no behavior change.

### 10. Magic-number guards on internal pointers — keep
`BOX_STYLE_MAGIC` and `IMAGE_REFERENCE_MAGIC` (`sati/ui.odin:282,272`) are stamped on arena allocations written into Clay's custom/imageData pointers (`sati/ui.odin:118-140`) and validated at `sati/paint.odin:275,347`. They are only written by Sati's own wrappers, but native Clay declaration options were deliberately kept available in the layout refactor, so a caller can still inject a custom pointer. One u32 compare is cheap insurance. Not a deletion candidate without closing that path.

### 11. Full-frame discard on paint errors — document, do not remove
Every failure in `paint_build` resets `frame.command_count` and returns false (`sati/paint.odin:179,182,195,199,211,216-220`), and `frame_end` returns false (`sati/app.odin:399-401`). This drops the whole frame rather than drawing a partial UI, which matches the instance-overflow policy (`sati/renderer_quad.odin:390-394`). Keep the behavior; a finer recovery policy would be a design change, not cleanup.

## Delete list (all pinned to `6c4f073`)

- `sati/renderer_image.odin:308-312` — second, unreachable capacity guard.
- `sati/renderer_frame.odin:137` — assert duplicated inside its guard.
- `sati/renderer_quad.odin:159-160` — unreachable default case, conditional on a clean rebuild.
- `sati/renderer_frame.odin:78-83` — replace branch with `max(instance_count, 0)` (optional).
- After a single-array refactor: `Paint_Source.commands` or `Paint_Frame.commands`, `paint_add` or `paint_source_add`, and the verbatim clip copy at `sati/paint.odin:167-168`.

## Ordered plan

1. Apply the four unconditional deletions (findings 1, 2, 8, 9). Build and run the probe; behavior is unchanged.
2. Unify the sRGB conversion used by `paint_overlay_color` and `color_to_fcolor`, and drop the single-use `fcolor_to_linear` wrapper if the call site can call the shared helper directly. Rebuild.
3. Replace `Paint_Color` with `CLAY.Color` in the paint data structs if the type boundary is not considered valuable; adjust `paint_color` call sites. Rebuild.
4. Decide on the double buffer: either keep it and document the ~1.13 MiB cost, or move to a single array with a compact scope-entry struct. If changed, update the probe and compare resolved command snapshots against `6c4f073` before/after.
5. Remove the `Paint_Frame.clips` middle copy only after step 4 settles the build signature; compare GPU clip snapshots in a headless test.

Baseline for every step: `odin build` and `odin test` on a clean copy of `6c4f073`; the probe in this directory asserts exact capacity handling, clip/overlay scope resolution, reverse outer-shadow order, border order and struct sizes.

## Unverified

- Whether Odin accepts an exhaustive switch on `Paint_Data` with no default (finding 8); needs a delete-and-build check.
- Whether any native caller can actually inject a non-Sati custom pointer into `Box_Style`/`Image_Reference` (finding 10). The guarded paths are only exercised by Sati wrappers in this tree.
- Pixel-level effects of the color and clip refactors were not compared; the probe checks frame data, not framebuffer output.
- The per-frame arena high-water mark was measured as struct sizes and probe output, not profiled in a live window.

## Implementation outcome

The findings above were implemented in a separate change without touching the unrelated edits in `app.odin`, `ui.odin`, `widgets.odin`, `src/layout.odin`, and `src/main.odin`.

- Applied findings 1, 2, 8, and 9: removed the duplicate image capacity guard, the redundant upload assert, the unreachable `Paint_Data` switch case, and the `gpu_render` overflow branch.
- Unified the 0..255 sRGB conversion in `paint_color_linear`; `color_to_fcolor` now delegates to it. Removed the single-use `fcolor_to_linear` wrapper and inlined its equivalent call in `renderer_frame.odin`.
- Removed `Paint_Color` and `paint_color`; paint data now stores `CLAY.Color` directly.
- Replaced the two full-capacity arrays with one pass in `ui_paint_build`. `Paint_Source`, `Paint_Source_Command`, `paint_source_add`, `paint_source_scope`, `paint_build`, and `paint_add` are gone. A 632-byte `Paint_Build` value holds the clip and overlay stacks while resolved commands are written straight into `Paint_Frame`.
- `Paint_Frame.clips` is now a borrowed slice from `Hit_Scene`, so the verbatim `CLIP_CAPACITY` copy is gone. `gpu_prepare_clips` reads the slice length directly.
- Measured sizes after the change: `Paint_Command` is still 128 bytes; `Paint_Frame` is 524,312 bytes instead of 529,416. The 655,368-byte `Paint_Source` allocation is removed, reducing the per-frame scratch high-water mark by 660,472 bytes (~645 KiB).
- Intentional capacity change: clip and overlay scope markers no longer consume the 4096 shape-command budget. A stream with many scopes that previously failed at the source boundary can now succeed if the resolved shape count fits. Shape overflow and unbalanced scopes still discard the whole frame, and the renderer keeps its full-frame rejection policy on instance overflow.

Verification: clean `odin build src`, `odin test sati`, and an app build with `SATI_PAINT_COMMAND_CAPACITY=8` all pass. A disposable probe covering capacity, nested clip/overlay resolution, invalid clip indices, unbalanced scopes, and shadow/border ordering passes at both default and overridden capacity. A headless command/GPU-instance snapshot matches the pre-change baseline after normalizing only the type-name formatting and the old fixed-array clip length. Framebuffer pixels were still not compared.
