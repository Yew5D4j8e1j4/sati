# Renderer/GPU lifecycle audit — commit `c7e7424`

Scope: the GPU-side lifecycle after paint building ends, in `sati/renderer_gpu.odin`, `sati/renderer_pipeline.odin`, `sati/renderer_frame.odin`, `sati/renderer_quad.odin`, `sati/renderer_text.odin`, `sati/renderer_image.odin`, and their direct boundaries in `sati/app.odin`, `sati/fonts.odin`, `sati/images.odin`, `shaders/quad.vert`, `shaders/quad.frag`, and `shaders/present.*`.

The earlier paint audit covered Clay-command translation, color conversion, clip resolution, and `Paint_Command`→`Quad_Instance` conversion. Those findings are not repeated here. This audit is about device lifetime, resource ownership, upload/batch state, shaders, textures, and atlas storage. No production code was changed by this audit.

## Baseline and inventories

- Clean baseline: `git archive c7e7424` passed `odin test sati` and `odin build src`.
- Inventories in this directory:
  - `file_sizes.txt` — exact line counts for the audited `.odin` files and shaders.
  - `procs_by_refs.txt` / `types_by_refs.txt` — every textual whole-word occurrence in all `.odin` files, with every `file:line` reference. Counts include definitions, comments, strings and homonyms; they are not semantic call counts.
  - `zero_or_one_refs.txt` — renderer definitions with at most one textual reference overall. There are none; a definition-only symbol still has its definition as one reference.
  - `rg-evidence.txt` — grouped raw evidence for state, init/recovery, pipelines, targets, uploads, atlas, textures, errors, config, shader bindings, and shared caches.
  - `probe.odin.txt` — disposable size probe run against the clean baseline.
- Measured sizes from the probe:
  - `State` 503,192 B; `Renderer` 450,536 B; `GPU_Renderer` 354,408 B.
  - `Glyph_Atlas` 20,832 B; `GPU_Image` 24 B; `GPU_Batch` 272 B; `GPU_Clip` 48 B; `Quad_Instance` 156 B.
  - Capacities: 2048 instances, 128 batches, 128 images, 128 clips, 65,536 linear fractions.

## Core design

`gpu_init` (`renderer_gpu.odin:92-120`) creates the device, color tables, two pipelines, the instance/upload buffers, the glyph atlas, and the image sampler. If creation fails it calls `gpu_shutdown`. `gpu_prepare` (`renderer_gpu.odin:251-259`) is the per-frame gate: it recovers a lost device before `frame_end` calls `gpu_render` (`app.odin:439,453`). `gpu_render` collects instances, uploads instance data and new atlas rows, draws the scene to an offscreen sRGB target, then presents it with a second pipeline. Device loss is a sticky flag set by `gpu_mark_device_lost` and cleared only after a successful rebuild.

Frame-lifetime data is currently stored on `Renderer`: instance and batch arrays (`renderer_gpu.odin:23-25`), overflow flag (`:28`), and the full clip table (`:39`). GPU handles and CPU-only caches share one struct, so even a headless `State` embeds all of it.

## Ranked findings

### 1. Dead second device-recovery policy in `gpu_render` — delete

`renderer_frame.odin:19-34` recovers a lost device and retries the frame, but `gpu_render` is private (`renderer_frame.odin:1`) with exactly one call site: `app.odin:453`. The caller already gates it with `gpu_prepare(&state.renderer)` at `app.odin:439`. Between the gate and the call there is only `images_sync` (`app.odin:440`) and `SDL.ShowWindow` bookkeeping (`app.odin:442-452`).

Every `gpu_mark_device_lost` call is at `renderer_frame.odin:41,62,82,102` or `renderer_text.odin:220`; the image path only logs errors (`images.odin:79-95`, `renderer_image.odin:330-367`). None can run between the gate and the call. Therefore `renderer.gpu.device_lost` is false at `gpu_render:19`.

The branch also contains the only use of `GPU_RECOVERY_IDLE_MS`: definition `renderer_gpu.odin:47`, use `renderer_frame.odin:21`. `GPU_RECOVERY_RETRY_MS` remains live in `gpu_prepare` (`renderer_gpu.odin:254-255`).

**Change:** delete `renderer_frame.odin:19-34` and `renderer_gpu.odin:47`; keep or strengthen `renderer_frame.odin:35` to `assert(gpu_available(renderer))`.

**Tradeoff:** a future direct call to `gpu_render` would have to recover first. With one private call site this is a small, contained contract.

### 2. `Glyph.frame_last_used` is written but never read — delete

Every `frame_last_used` reference:

- Glyph field: `renderer_text.odin:32`; writes `:276`, `:292`. No reads.
- Page field: `renderer_text.odin:45`; writes `:279`, `:296`; reads in eviction `:345`, `:348`.

Eviction is per page (`renderer_text.odin:341-372`); no glyph-level LRU exists. The 512-glyph field is 2,048 B of never-read state plus two stores per lookup/commit.

**Change:** delete the glyph field and its two assignments. Keep the page field.

### 3. Redundant window save/restore in `gpu_recover_device` — delete

`gpu_recover_device` begins with `assert(renderer.gpu.device_lost)` (`renderer_gpu.odin:123`). `gpu_release_device` clears `renderer.gpu` at `renderer_gpu.odin:214` but saves the window at `:213` and restores it at `:215`. The local `window := renderer.gpu.window` and `renderer.gpu.window = window` at `:124,126` therefore protect a value that is already preserved.

The original report also marked the `device_lost = true` writes at `:128,137` redundant. That was wrong: clearing `renderer.gpu` also resets `device_lost` to false. Those two writes keep the lost flag true until a replacement device exists, so deleting them would stop `gpu_prepare` from retrying after a failed recovery.

**Change:** delete `renderer_gpu.odin:124,126`. Call `gpu_create_device` and `SDL.GetGPUSwapchainTextureFormat` with `renderer.gpu.window`. Keep `:128`, `:137`, and the final `device_lost = false` at `:147`.

**Verification:** no device-loss injection was available; a debug-device run is still needed for the recovery path. The redundant window save/restore is covered by the successful recovery path's preserved window pointer.

### 4. Four instance constructors take an unread `renderer` parameter — delete parameter

All references to these constructors:

- `quad_instance_from_shadow`: `renderer_quad.odin:154` (call), `:182` (definition).
- `quad_instance_from_gradient`: `:147`, `:231`.
- `quad_instance_from_ring`: `:158`, `:256`.
- `quad_instance_from_inset_shadow`: `:151`, `:298`.

Their bodies contain no `renderer` reference. They are pure paint-data → `Quad_Instance` transforms; the parameter only couples them to GPU state and makes isolated testing harder.

**Change:** remove the `renderer: ^Renderer` parameter from the four definitions and the four call arguments in `gpu_collect_primitive`.

### 5. Frame-lifetime state lives permanently on `GPU_Renderer` — optional refactor

Fields and every reference:

- `instances`: `renderer_gpu.odin:23`; `renderer_frame.odin:139`; `renderer_quad.odin:176`.
- `batches`: `renderer_gpu.odin:24`; `renderer_frame.odin:178`; `renderer_quad.odin:174,386,393,406,418`.
- `batch_count`: `renderer_gpu.odin:25`; `renderer_frame.odin:74,177`; `renderer_quad.odin:173,174,383,385,386,392,393,405,406,418`.
- `instance_overflow`: `renderer_gpu.odin:28`; `renderer_quad.odin:103` (reset), `:115` (only read), `:169`; `renderer_text.odin:69`; `renderer_image.odin:304`.

Reset occurs at `renderer_frame.odin:74-75`; consumption is at `:177`. Overflow is set, read, and reset entirely inside one `gpu_collect_instances` call (`renderer_quad.odin:97-120`). Measured `GPU_Renderer` is 354,408 B: instance array 2048×156 = 319,488 B, batch array 128×272 = 34,816 B, plus counts and handles. This is frame-scratch state surviving device loss, shutdown, and idle frames.

**Change:** introduce a plain `GPU_Frame_Build { instances: []Quad_Instance, batches: []GPU_Batch, batch_count: u32, overflow: bool }`, pass it explicitly through collection/upload/draw, and return a `bool` instead of using the overflow side channel. A smaller intermediate step is to move only `batch_count` and `overflow`.

**Tradeoff:** several renderer procedure signatures change. Keep the backing arrays inside the frame-build struct; do not allocate per frame.

### 6. Headless contexts pay for GPU-only storage — optional split

All `state.renderer` references: `app.odin:96,124,271,439,440,454`; `images.odin:102,104,113`. Headless initialization skips `gpu_init` at `app.odin:123-127`, and color tables are built only at `renderer_gpu.odin:100`. A headless `State` still embeds the measured 450,536-byte `Renderer`, including 65,536 B of `linear_to_srgb_byte`, the instance/batch arrays, clip table, image pool, and atlas metadata.

**Change:** allocate `^Renderer` only for windowed contexts, or split CPU-only atlas metadata from GPU resources and build color tables on first image upload.

**Tradeoff:** ten call sites change; `gpu_available` in `images.odin:102` must handle a nil renderer. This is a real per-context footprint saving, not a per-frame one.

### 7. Init and recovery duplicate the creation list — optional consolidation

`gpu_init` creates resources at `renderer_gpu.odin:105-109`; `gpu_recover_device` repeats the same five calls in the same order at `:134-139`. `gpu_release_device` is called from `:125`, `:136`, and `:225`. Intentional differences: color tables are built only in `gpu_init` (`:100`), and recovery re-marks used atlas pages dirty (`:141-145`).

**Change:** add `gpu_create_resources(renderer) -> bool` used by both paths. Keep `gpu_shutdown = release + CPU glyph free/zero`; shutdown must retain `renderer.gpu = {}` at `:231` and `renderer.atlas = {}` at `:232` because `gpu_release_device` returns early when `device == nil`.

**Verification:** failure injection at each creation step in both init and recovery; check for no double-release.

### 8. `fallback_texture` is owned by the atlas but used by every batch — optional ownership move

Field: `renderer_gpu.odin:18`. Created in `gpu_create_atlas` at `renderer_text.odin:129-136`; `:136` makes atlas creation fail if fallback creation fails. Released at `renderer_gpu.odin:193-195`. Bound for all 16 sampler slots in `gpu_draw_batch` at `renderer_frame.odin:261-267`. The shader requires 16 samplers (`shaders/quad.frag:18,24,102-119`; `renderer_pipeline.odin:46`).

**Change:** create/release it with shared GPU resources rather than glyph atlas state. Keep creation before the first draw.

### 9. Two identical NEAREST samplers — optional sharing

Atlas sampler: field `renderer_text.odin:56`; creation `:109-119`; use `:76`; release `renderer_gpu.odin:178-179`. Present sampler: field `renderer_gpu.odin:14`; creation `renderer_pipeline.odin:165-175`; use `renderer_frame.odin:203`; release `renderer_gpu.odin:196-197`. Their nine configuration fields are identical (`NEAREST`/`NEAREST`, `CLAMP_TO_EDGE`, anisotropy 1, min/max LOD 0). The image sampler is intentionally `LINEAR` (`renderer_image.odin:53-64`, used at `:308`).

**Change:** one `renderer.gpu.nearest_sampler`, created before both pipelines, released once.

**Verification:** pixel comparison of a frame containing text plus the present pass. Pixel-level effects were not checked by this audit.

### 10. Full 6 KiB clip table pushed every frame; unused tail is stale — optional narrowing

Field: `renderer_gpu.odin:39`. Writes: `renderer_quad.odin:77` (`gpu_clips[0] = {}`) and `:89` (indices `1..clip_count-1`). Upload: `renderer_frame.odin:118` pushes `size_of(renderer.gpu_clips)` = 128×48 = 6,144 B; `#assert` at `renderer_quad.odin:12-13`. The shader follows `node.link.x` and stops at index 0 (`shaders/quad.frag:50-52,143-156`). Guarantees: `renderer_quad.odin:80` asserts `parent_index < clip_count`; `:107` asserts `rounded_clip_index < len(frame.clips)`.

**Change:** carry `gpu_clip_count` to `gpu_render_target` and push only `count * size_of(GPU_Clip)`.

**Tradeoff:** one more parameter or a field; full-target upload is currently harmless.

### 11. Atlas pages reserve 1 MiB CPU each on first glyph — optional growth

`ATLAS_PAGE_SIZE_PX = 1024` (`renderer_text.odin:8`), `ATLAS_PAGE_CAPACITY = 4` (`:10`). Allocation: `renderer_text.odin:145-158` allocates and zeroes 1024×1024 bytes. Upload uses only `used_height_px` rows (`:227-245`). Row indexing assumes a 1024 stride (`:431-432`). Freed at `renderer_gpu.odin:226-230`; zeroed on eviction at `renderer_text.odin:359-361`.

**Change:** store `page.pixels` as a byte slice with `capacity_rows`, grow geometrically, and keep the GPU texture at 1024×1024.

**Verification:** glyph UV/pixel comparison and eviction stress test.

### 12. Present pass clears a target it fully overwrites — optional, unverified

`renderer_frame.odin:190-196` clears the swapchain target with `{0,0,0,1}` and `.CLEAR`. `present.vert:3-21` draws a single full-screen triangle; `present.frag:28-32` writes every covered fragment; cull mode is `.NONE` (`renderer_pipeline.odin:194-199`).

**Change:** use `.DONT_CARE` if the Odin SDL binding exposes it and validation stays clean.

**Unverified:** exact enum spelling and backend behavior for unused load content; needs pixel comparison across resize/first frame.

### 13. `GPU_Clip.link` carries three unused u32s — optional shader change

Field: `renderer_quad.odin:10` `link: [4]u32`; write `:92` `{parent_index, 0, 0, 0}`; size assertion `:12`. GLSL declares `uvec4 link` (`shaders/quad.frag:45-49`) but reads only `.x` at `:154`.

**Change:** keep `link: u32` plus explicit padding, or shrink the CPU struct and leave the GLSL `uvec4` alone. std140 still pads `ClipNode` to 48 B, so there is no uniform savings unless the shader layout also changes.

**Verification:** `./build.sh --shaders`, build, nested-clip pixel comparison.

### 14. Public helpers expose unnameable private types — API retirement

`image_upload :: proc(entry: ^Image_Resource, renderer: ^Renderer)` (`images.odin:79`, calls `:94,104`) and `images_sync :: proc(images: ^Images, renderer: ^Renderer)` (`images.odin:91`, call `app.odin:440`) are listed by `odin doc ./sati`, but `Renderer` is private (`renderer_gpu.odin:1`) and absent from that doc. Similar boundaries exist for `ui_clips_resolve` (`layout.odin:112`, call `:131`), `ui_hits_resolve` (call `app.odin:412`), and `ui_paint_build` (`paint.odin`, call `app.odin:436`), all taking private `^State`.

**Change:** mark these internal helpers `@(private)` or add `#+private` where the whole file is internal. Keep genuinely public helpers such as `load_image`, `image_size`, `image_sizing`, and `font_shape`.

**Tradeoff:** source-compatibility break for any external code using unsafe casts through `Context.internal`; no such use exists in this tree.

### 15. Image synchronization performs O(N²) identity lookups — optional, profile first

`images_sync` loops `entry_count` entries (`images.odin:91-96`; capacity 128 at `:7,19`). `image_upload` calls `gpu_image_ready` (`:81`), which calls `gpu_image_entry` (`renderer_image.odin:330-333`). Other `gpu_image_entry` calls: `renderer_image.odin:295,331,336,346`; it linearly scans `image_pool` at `:76-82`. Up to 128×128 pointer comparisons per frame.

**Change:** store an explicit GPU pool index owned by `Images`, or pass the index alongside the handle. Keep `gpu_image_entry` for renderer-internal callers.

**Tradeoff:** couples the CPU image layer to GPU pool layout, which `images.odin:77-78` deliberately avoids. Profile before changing.

### 16. Mip count computed twice per image upload — low-value cleanup

`gpu_mip_level_count` is defined at `renderer_image.odin:96-109` and called at `:165` to size the transfer buffer and at `:357` to set `num_levels`. Both derive from `image.width/height` (`:163-164`, `:353`).

**Change:** compute once in `gpu_store_image` and pass the count to `gpu_upload_image`.

## Non-findings — keep as-is

- Every one of the 12 instance attributes declared at `renderer_pipeline.odin:66-77` and `shaders/quad.vert:13-24` is consumed by the fragment shader; all 15 vertex→fragment varyings are read. There is no wasted instance field to delete.
- `GPU_BATCH_CAPACITY = 128` is justified: rollover requires a full 16-instance batch (`renderer_quad.odin:388-389`) and instances cap at 2048 (`:59`); the formula is at `:61-63`.
- `renderer.gpu = {}` in `gpu_shutdown` (`renderer_gpu.odin:231`) is needed because `gpu_release_device` returns early when `device == nil` (`:153-155`).
- Atlas CPU pixels surviving device loss is correct: `gpu_release_device` nils only GPU handles (`:173-221`); recovery re-marks used pages dirty (`:141-145`); `gpu_image_ready` sees `texture == nil` and `images_sync` re-uploads.
- The fallback texture cannot be removed on this evidence: `gpu_draw_batch` binds 16 descriptors (`renderer_frame.odin:261-276`) and `sample_image` statically references all 16 (`shaders/quad.frag:102-119`). Partial binding validity is unverified across backends.

## Delete list

Unconditional:

- `sati/renderer_frame.odin:19-34` — dead recovery/retry branch.
- `sati/renderer_gpu.odin:47` — `GPU_RECOVERY_IDLE_MS`, only used by that branch.
- `sati/renderer_text.odin:32,276,292` — glyph-level `frame_last_used`.
- `sati/renderer_gpu.odin:124,126` — redundant local window save/restore; keep the two `device_lost = true` writes at `:128,137`.
- `sati/renderer_quad.odin:183,232,257,299` — unread constructor parameters and their four call arguments.

## Ordered plan

1. Apply the unconditional deletions. Build, run `odin test sati`, run the size probe, and confirm the reference lists shrink exactly as predicted.
2. Introduce `GPU_Frame_Build` with explicit instances/batches/count/overflow. Snapshot instance and batch contents against `c7e7424`, including a forced overflow frame, and measure `size_of(Renderer)`.
3. Consolidate resource creation into one helper. Inject creation failures at each step in init and recovery; confirm no double-release.
4. Decide separately on headless `^Renderer` and the shared nearest sampler. Measure `sizeof(State)` and pixel-compare a text frame.
5. Narrow the clip upload and grow atlas CPU rows only after a nested-clip and glyph-eviction pixel baseline exists.
6. Treat public-helper retirement, image-index caching, mip-count plumbing, present clear, and `GPU_Clip.link` as independent follow-ups; do not bundle them with behavior changes.

## Unverified

- No device-loss injection was run; findings 3 and 7 need one on a debug device or real hardware.
- No framebuffer or pixel-level comparison was run; findings 9, 11, 12, and 13 need one.
- `GPU_Batch` and `Renderer` sizes are now measured by the probe, but frame-time/peak-memory effects of B1/B3 were not profiled in a live window.
- No external consumers were searched for `image_upload`, `images_sync`, or the internal `ui_*` helpers; API retirement is a compatibility decision.
