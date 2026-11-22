# Images audit — commit `c7e7424`

Scope: image resource loading and metadata, sizing/cover UVs, GPU image-pool identity, texture creation, upload/mip generation, sampler use, image instance emission, and the CPU/backend lifecycle boundary. Primary files are `sati/images.odin`, `sati/renderer_image.odin`, `sati/ui.odin`, `sati/paint.odin`, `sati/renderer_gpu.odin`, `sati/renderer_quad.odin`, `sati/renderer_frame.odin`, `sati/app.odin`, and `shaders/quad.frag`.

The renderer audit already covered fallback-texture ownership, nearest-sampler sharing, the full clip-table upload, and the high-level O(N²) image lookup/mip-count duplication. Those are not repeated as standalone findings here; this audit traces the full image lifecycle and identifies stronger replacements. No production code was changed by this audit.

**Implementation follow-up — design change #3 only.** `Image_Handle` is now a 1-based `int` index; `INVALID_IMAGE_HANDLE` is `0`. `images_acquire` returns the index directly, `image_entry` replaces the rawptr scan with a bounds/liveness check, and `GPU_Image.handle` plus `gpu_image_entry` are gone. `gpu_image_slot` indexes `Renderer.image_pool` directly. Clay still requires a raw `imageData`, so `image_to_rawptr`/`image_from_rawptr` transport the index through `Box_Config.image`; the wrapped `Image_Reference` and `Paint_Image.handle` now carry `Image_Handle`. Slot reuse and generation counters remain deferred to design change #2, so a destroyed handle stays invalid because its CPU entry is cleared. The probe confirmed the pre-change API has no index-handle symbols; after the change, handle identity, invalid bounds, stale-handle rejection, and rawptr round-tripping pass alongside `odin test sati` and `odin build src`.

**Implementation follow-up — design change #1.** The image texture is created once with `gpu_mip_level_count(width, height)`, and that count is passed through to upload and submit. Only level 0 is copied from a base-sized transfer buffer; after `EndGPUCopyPass` and before `SubmitGPUCommandBuffer`, `SDL.GenerateMipmapsForGPUTexture` fills the remaining levels when the count is greater than one. `gpu_downsample_level`, `gpu_build_color_tables`, both LUT fields, `LINEAR_FRACTION_MAX`, `IMAGE_ALPHA_CHANNEL_INDEX`, and the `core:math` import in `renderer_image.odin` are deleted. Row compaction in `gpu_copy_pixel_rows` remains. The reference probe dropped from 32 image-mip/LUT hits to 4, of which one is the new generate call and three are unrelated `core:math` imports in other files. `odin test sati` and `odin build src` pass, including new mip-count assertions. Backend acceptance of mip generation for a `.SAMPLER`-only texture and pixel-level mip quality remain unverified because no real GPU run was available.

## Baseline and inventories

- Clean baseline: `git archive c7e7424` passed `odin test sati` and `odin build src`.
- Inventories in this directory:
  - `file_sizes.txt` — exact line counts for every `.odin` file and the relevant shaders.
  - `procs_by_refs.txt`, `types_by_refs.txt`, `fields_by_refs.txt` — every textual whole-word occurrence in all `.odin` files, with every `file:line`. Counts include definitions, comments, strings, and homonyms; they are not semantic call counts.
  - `zero_or_one_refs.txt` — definitions with at most one textual reference.
  - `rg-evidence.txt` — grouped raw evidence for load/destroy, sizing, GPU pool, upload/mips, instance/shader, lifecycle, warnings, and config.
  - `probe.odin.txt` — disposable size probe run against a clean baseline copy.
- Measured sizes from the probe:
  - `Images` 36,872 B; `Image_Resource` 288 B; `Image_Pixels` 32 B; `Decoded_Image` 40 B; `GPU_Image` 24 B.
  - Capacities: 128 images, 256 path bytes, 65,536 linear fraction steps.
- `odin doc ./sati` lists `destroy_image`, `image_upload`, `images_sync`, `load_image`, `image_size`, and `image_sizing`; `Renderer` is private and absent from that doc.

## Core design

`Images.entries` is a fixed 128-entry array. `load_image` acquires an entry by path (`images.odin:60-75`), decodes the file with SDL_image (`:40-57`), uploads it to a GPU texture (`:79-89`), and returns a `rawptr` to the CPU entry. UI/paint carries that pointer through `Box_Config.image` (`ui.odin:36`), `Image_Reference.image` (`ui.odin:287-293`), and `Paint_Image.handle` (`paint.odin:42-45`). The GPU side keeps a parallel 128-entry `image_pool` and finds records by scanning for the same pointer (`renderer_image.odin:9-13`, `:76-82`).

Images are uploaded eagerly at load time and again from `images_sync` every frame after `gpu_prepare` (`app.odin:439-440`). Decode, row compaction, CPU mip generation, mapping, and a separate command-buffer submission all happen synchronously before the frame's own render command buffer (`renderer_image.odin:158-285`; `renderer_frame.odin:39`).

## Unconditional fixes

### 1. Delete dead image `version` state

Evidence / every Sati image-version reference:

- `sati/images.odin:14` — `Image_Resource.version` field.
- `sati/images.odin:72` — initialized to 1.
- `sati/images.odin:81` — read in `gpu_image_ready` call.
- `sati/images.odin:88` — read in `gpu_store_image` call.
- `sati/images.odin:114` — incremented by `destroy_image`.
- `sati/renderer_image.odin:11` — `GPU_Image.version` field.
- `sati/renderer_image.odin:330` — `gpu_image_ready` parameter.
- `sati/renderer_image.odin:332` — comparison.
- `sati/renderer_image.odin:344` — `gpu_store_image` parameter.
- `sati/renderer_image.odin:365` — write.

The only other `version` references are SDL ABI fields in `fonts.odin:87,89` and are unrelated.

Every live entry has version 1. The increment at `images.odin:114` replaces the whole entry with `{version = old + 1}`, clearing `path_size_bytes`; `image_upload` rejects that entry at `:80`, `images_sync` skips it at `:94`, and `images_acquire` only matches entries with a nonzero path at `:64` and appends fresh entries at `:69-73`. No code revives a cleared entry.

**Change:** delete both fields and both parameters, the initialization, the increment, and the comparison. Replace `destroy_image`'s `entry^ = {version = entry.version + 1}` with `entry^ = {}` so the CPU entry is still cleared. `gpu_image_ready(renderer, handle)` becomes `entry != nil && entry.texture != nil`.

**Tradeoff:** when CPU/GPU slot reuse is implemented, a real generation field will be needed to reject stale handles.

### 2. Write an explicit path terminator

Evidence / every path-storage reference in `sati/images.odin`:

- `:8` — `IMAGE_PATH_CAPACITY_BYTES :: 256`.
- `:11` — `path: [IMAGE_PATH_CAPACITY_BYTES]u8`.
- `:64` — compare `entry.path[:entry.path_size_bytes]` to the requested path.
- `:68` — reject `len(source) >= IMAGE_PATH_CAPACITY_BYTES`.
- `:70` — `mem.copy(&entry.path[0], raw_data(source), len(source))`.
- `:71` — `path_size_bytes = len(source)`.
- `:83` — `image_decode(cstring(&entry.path[0]))`.
- `:94` — liveness check.

No write sets `entry.path[len(source)] = 0`. The current code is safe only because the whole context is zeroed at `app.odin:87` and slots are never reused. The capacity check at `:68` guarantees the terminator index is in bounds.

**Change:** write `entry.path[len(source)] = 0` immediately after `mem.copy` at `images.odin:70`.

**Tradeoff:** none. Without this, any future slot reuse with a shorter path would leave stale bytes and produce an overlong cstring.

## Unconditional design changes

Every finding in this section is classified unconditional. Tradeoffs, verification steps, and implementation ordering are constraints, not deferred work.

### 1. Replace the CPU mip chain with SDL GPU mipmap generation — highest value

The mip-level recurrence is open-coded five times:

- Helper definition: `renderer_image.odin:96-109` (asserts at `:97-98`).
- Upload size: call at `:165`, sizing loop and halving at `:168-174`.
- Texture creation: call at `renderer_image.odin:357`.
- CPU downsample output extents: `:124-125`.
- Submit offsets/extents: `:206`, loop at `:207-218`, `level_count` passed at `:221,230,234,250`, extents recomputed at `:247-272`, halving again at `:270-271`.

CPU mip machinery and every reference:

- `gpu_downsample_level`: definition `:111-156`, asserts `:118-122`, sole call `:208`.
- `gpu_build_color_tables`: definition `renderer_image.odin:23-50`, sole call `renderer_gpu.odin:100`.
- LUT fields: `renderer_gpu.odin:37,38`.
- `srgb_byte_to_linear`: `renderer_gpu.odin:37`; `renderer_image.odin:26,40,42,143`.
- `linear_to_srgb_byte`: `renderer_gpu.odin:38`; `renderer_image.odin:37,45,47,150`.
- `LINEAR_FRACTION_MAX`: `renderer_gpu.odin:38`; `renderer_image.odin:19,26,29,30,42,47`.
- `IMAGE_ALPHA_CHANNEL_INDEX`: `renderer_image.odin:17,139,142,145,149,152`.
- `core:math` import: `renderer_image.odin:5`; used only by LUT math at `:26,35,37`.

The staging buffer is allocated once for the full chain at `:167-176` and filled at `:197-218`. A 4096×4096 RGBA image needs roughly 85 MiB instead of 64 MiB, and every mip texel is visited on the UI thread with two LUT lookups and four pointer gathers.

SDL provides `GenerateMipmapsForGPUTexture` at `/home/mom/Projects/lib/Odin/vendor/sdl3/sdl3_gpu.odin:891`, documented at `vendor/sdl3/include/SDL_gpu.h:4053-4068`: it must be called outside any pass, with a texture having more than one mip level.

**Change:** compute one level count, create the texture with that count, upload only level 0 into a base-sized buffer, end the copy pass, call `SDL.GenerateMipmapsForGPUTexture`, then submit. Delete `gpu_downsample_level`, `gpu_build_color_tables`, both LUT fields, `LINEAR_FRACTION_MAX`, `IMAGE_ALPHA_CHANNEL_INDEX`, the `math` import, and all duplicated recurrence sites.

**Tradeoff:** GPU-generated mips may differ slightly from the current gamma-correct box filter. Row compaction is still needed when `row_pitch_bytes > width * 4`.

**Unverified:** backend acceptance of mipmap generation for a `.SAMPLER`-only texture (`renderer_image.odin:354-358`) needs a run on the pinned backend.

### 2. `destroy_image` leaks CPU slots; `version` cannot fix it

Evidence / all `destroy_image` references:

- `sati/images.odin:108` — definition only. No callers in `sati/`, `src/`, or `clay/`.

Evidence / every `Images.entry_count` reference:

- `sati/images.odin:20` — field.
- `sati/images.odin:34` — `image_resource` scan bound.
- `sati/images.odin:62` — `images_acquire` scan bound.
- `sati/images.odin:68` — capacity check.
- `sati/images.odin:69` — next slot.
- `sati/images.odin:73` — increment on acquire.
- `sati/images.odin:92` — `images_sync` scan bound.

There is no decrement. `destroy_image` calls `gpu_forget_image` at `images.odin:113` (`renderer_image.odin:335-342`) and then clears the CPU entry at `:114`. `images_acquire` only matches entries with `path_size_bytes > 0` at `:64`, so a cleared entry is never reused. After 128 destroy operations, `images_acquire` returns nil forever at `:68`.

**Change:** resolve the `destroy_image` contract by either deleting it when no external API contract is retained, or implementing real slot reuse: keep entries stationary so rawptr handles remain valid, add a free list, add a real generation counter, validate it in `image_resource`, and reuse both CPU and GPU slots by index.

**Tradeoff:** deleting a public API is source-breaking; slot reuse is real design work and must not be confused with the dead `version` field.

### 3. Rawptr handles rediscover an index four times — end-to-end handle redesign

Every rawptr/handle reference by layer:

- CPU entry: `images.odin:10-16` (`Image_Resource`), `:19` (`entries[128]`), `:33-38` (`image_resource` scan), `:60-75` (`images_acquire`), `:98-106` (`load_image`), `:108-115` (`destroy_image`), `:117-121` (`image_size`).
- UI/paint transport: `ui.odin:36` (`Box_Config.image`), `:115-126` (`Image_Reference` allocation/fill), `:287-293` (`Image_Reference.image`), `paint.odin:42-45` (`Paint_Image.handle`), `:315` (write).
- GPU pool: `renderer_image.odin:10` (`GPU_Image.handle`), `:76-82` (`gpu_image_entry` scan), `:295` (`data.handle` lookup), `:330,331,335,336,344,346` (parameters/calls), `:348-350` (free-slot scan), `:365` (handle write), `renderer_gpu.odin:36` (parallel pool).

The handle is already the address of `Images.entries[i]`, so both layers store the same fact and then linear-scan to rediscover it. That is the root of the previously noted O(N²) `images_sync` path, but the larger issue is representational.

**Change:** use `Image_Handle :: int` as an index into `Images.entries` and `Renderer.image_pool`. Delete `GPU_Image.handle`, `image_resource`, `gpu_image_entry`, and the free-slot scan. Validate bounds and path liveness at public boundaries; add the generation check from the slot-reuse change.

**Tradeoff:** changes `load_image`'s public return type and the `Box_Config.image` / `Paint_Image.handle` types. A smaller intermediate step would add an index field, but that duplicates the state this finding removes.

**Verification:** snapshot `Quad_Instance.texture_slot` and drawn images for the three demo images, then stress 128 concurrent images and mixed image/glyph batches.

### 4. Device-loss revalidation is an implicit every-frame scan

Evidence / lifecycle sites:

- `images_sync`: definition `images.odin:91-96`; sole call `app.odin:440`, immediately after `gpu_prepare` at `:439` and before `gpu_render` at `:453`.
- Eager load upload: `images.odin:103-104`; `image_decode` sole call `:83`.
- Recovery: `gpu_recover_device` `renderer_gpu.odin:122-150`; it re-dirties atlas pages at `:141-145` but has no image analogue.
- Invalidation: `gpu_release_device` releases and nils image textures at `renderer_gpu.odin:184-189` while leaving pool `handle`/`version`; `gpu_image_ready` notices only through `texture == nil` at `renderer_image.odin:332`.
- `gpu_prepare`: `renderer_gpu.odin:251-259`.

The scan runs every frame even though uploads are eager. Its only real purpose is “did recovery nil my textures?” This is hidden in the `texture != nil` check.

**Change:** add `Images.resync_pending: bool` or a renderer device-generation counter. Set it after successful recovery at `renderer_gpu.odin:147`; make `images_sync` return immediately when clear and reset it after one pass.

**Tradeoff:** extra state must be set on every successful recovery. The current scan is robust to future invalidation sources.

**Verification:** inject device loss with several loaded images; confirm exactly one re-decode/re-upload per image after recovery and no uploads on unrelated frames.

### 5. Decode and upload are synchronous, with one GPU submission per image

Complete call chain:

- Frame boundary: `app.odin:439-440`, `gpu_render` at `:453`.
- `images_sync` `images.odin:91-96` → `image_upload` `:79-89` → `image_decode` `:40-57` (`SDL_IMG.Load` `:41`, `SDL.ConvertSurface` `:47`, `SDL.LockSurface` `:49`) → `gpu_store_image` `renderer_image.odin:344-366` → `gpu_upload_image` `:158-222` (`CreateGPUTransferBuffer` `:176`, `Map` `:187`, row copies `:197`, mips `:207-218`) → `gpu_submit_image_copy` `:224-285` (`AcquireGPUCommandBuffer` `:236`, copy pass `:246-273`, own submit `:275`).
- The frame's own command buffer is acquired at `renderer_frame.odin:39`; its instance copy pass is at `:125-150`.
- `load_image` also uploads synchronously at `images.odin:103-104`; demo calls are `src/layout.odin:100,109,118`.

**Why it matters:** file I/O, conversion, row compaction, CPU mip generation, mapping, and a separate command-buffer submit all happen before the first draw. Loading N images in one frame means N staging buffers and N submissions.

**Change:** apply the GPU-mipmap change first. Then remove the synchronous per-image submission path by either decoding on a worker into owned bytes and enqueueing completions for frame-boundary upload, or batching pending uploads into the frame command buffer and releasing staging buffers only after the frame submission at `renderer_frame.odin:81`.

**Tradeoff:** threads need explicit surface ownership; batching needs transfer-buffer lifetime management. A one-image-per-frame budget is a simpler interim policy.

**Verification:** profile `images_sync` with a large PNG and three simultaneous loads; validate GPU ordering and buffer lifetime with SDL validation layers.

### 6. Failure policy is inverted

Evidence / every `failed` field reference in the image path:

- `images.odin:15` — field.
- `images.odin:80` — read by `image_upload`.
- `images.odin:84` — set on decode failure.
- `images.odin:94` — read by `images_sync`.

No reset exists. GPU failure paths never set it:

- Buffer create failure `renderer_image.odin:177-184`.
- Map failure `:188-195`.
- Row-copy failure `:197-200`.
- Submit failure `:275-282`.
- `gpu_store_image` creates a fresh texture at `:354-358`, releases it on upload failure at `:360-362`, returns false.
- `image_upload` propagates false at `images.odin:88`; `images_sync` retries next frame at `:94`.

A file that appears late is never retried, while a transient map/submit error causes a full re-decode plus texture create/release every frame.

**Change:** split decode and GPU retry state; add a retry timestamp for decode failures and a bounded backoff for consecutive GPU failures. Log once per state transition.

**Tradeoff:** retrying decode can spam I/O; marking GPU failures permanent loses transient recovery.

### 7. `GPU_Batch.samplers` duplicates a two-valued fact

Evidence / every sampler-array reference:

- Field: `renderer_quad.odin:70`.
- Write: `:421`.
- Read: `renderer_frame.odin:271`.
- Invariant assert: `renderer_quad.odin:411`.

Only two `gpu_sampler_slot` call sites exist:

- `renderer_image.odin:308` passes `renderer.gpu.image_sampler`.
- `renderer_text.odin:76` passes `renderer.atlas.sampler`.

Sampler lifecycle:

- Image sampler field `renderer_gpu.odin:17`; create `renderer_image.odin:52-74`; release `renderer_gpu.odin:190-192`.
- Atlas sampler create `renderer_text.odin:109-123`; release `renderer_gpu.odin:178-180`.
- Fallback slots use the atlas sampler at `renderer_frame.odin:264-266`; shader array at `shaders/quad.frag:24,102-119`.

The assert at `renderer_quad.odin:411` only enforces “one texture is never bound with two samplers,” which is already true because texture kind determines sampler. The measured `GPU_Batch` is 272 B; the 16 sampler pointers are about half of that across 128 batches.

**Change:** replace `samplers: [16]^SDL.GPUSampler` with `sampler_kinds: [16]u8` or a 16-bit mask, drop the sampler parameter from `gpu_sampler_slot`, and select the sampler in `gpu_draw_batch`.

**Tradeoff:** deriving sampler from texture pointer ranges is fragile; an explicit kind byte is safer.

**Verification:** pixel-compare mixed glyph/image batches, a 16-texture rollover, and shape-only fallback batches.

### 8. Image helpers expose unnameable private types

Evidence / every relevant reference:

- `image_upload`: definition `images.odin:79`; calls `:94,104`; `odin doc ./sati` lists it with `^Image_Resource` and `^Renderer`.
- `images_sync`: definition `:91`; call `app.odin:440`; `odin doc ./sati` lists it with `^Images` and `^Renderer`.
- `Renderer` is private (`renderer_gpu.odin:1`) and absent from `odin doc`.
- `destroy_image`: definition only `images.odin:108`, also listed by `odin doc`.

**Change:** mark `image_upload` and `images_sync` private. Keep `load_image`, `image_size`, and `image_sizing` public; finalize `destroy_image` according to the slot-reuse change above.

**Tradeoff:** source-breaking for hypothetical external users; no in-tree external use exists.

## Non-findings — keep as-is

- `Image_Resource.width/height` are read for sizing and cover UVs: `images.odin:13,87,120,131`; `paint.odin:310`.
- `Image_Pixels.row_pitch_bytes` is used by the row-compaction guard: `images.odin:25,54`; `renderer_image.odin:88-91`.
- `Paint_Image.uv`, `Image_Reference.fit/focus/zoom`, and `IMAGE_REFERENCE_MAGIC` have consumers.
- Image texture ownership is coherent on replace (`:364`), forget (`:338-340`), device release (`renderer_gpu.odin:184-189`), and shutdown (`:233`).
- The duplicate capacity guard previously noted in `gpu_append_image` is absent at this commit; only one guard remains at `renderer_image.odin:303-307`.
- There is no `Image_Config` type at this commit. The image-bearing config is `Box_Config` at `ui.odin:26,36,46-48`.

## Delete list

Unconditional deletions:

- Image `version` fields/parameters/state: `images.odin:14,72,81,88,114`; `renderer_image.odin:11,330,332,344,365`.
- CPU mip machinery: `renderer_image.odin:5,17,19,23-50,96-156,167-218`; `renderer_gpu.odin:37,38`.
- `GPU_Image.handle`, `image_resource`, `gpu_image_entry`, and the GPU free-slot scan.
- `GPU_Batch.samplers` in favor of explicit sampler-kind storage.

Unconditional replacements/additions:

- Add path terminator at `images.odin:70` after `mem.copy`.
- `image_upload` / `images_sync` become private: `images.odin:79,91`.
- Resolve `destroy_image` (`images.odin:108`) by deletion or real slot reuse.
- Replace decode/GPU failure handling with split retry state and bounded backoff.
- Replace synchronous per-image decode/upload with worker or batched upload.
- Add device-loss resync state and image handle indices.

## Ordered plan

1. Delete `version` and add the path terminator. Build, test, and confirm the reference lists shrink exactly as predicted.
2. Replace the CPU mip chain with `SDL.GenerateMipmapsForGPUTexture`. Measure peak transfer-buffer allocation and pixel-compare minified images before removing the LUTs.
3. Resolve the `destroy_image` contract by deleting it or implementing stationary-slot reuse with a generation counter. Do not reuse slots with the old `version` logic.
4. After step 3, move image handles from raw pointers to indices; snapshot draw output and sampler-slot allocation.
5. After step 4, add an explicit device-loss resync flag; verify one re-upload per image after recovery.
6. Replace synchronous per-image decode/upload with worker or batched upload; profile with a large PNG and three simultaneous loads.
7. Split decode and GPU retry state with bounded backoff; verify late-file recovery and transient GPU-failure recovery.
8. Replace `GPU_Batch.samplers` with sampler-kind storage; pixel-compare mixed glyph/image batches and sampler-slot rollover.
9. Make `image_upload` and `images_sync` private and finalize the public image API surface.

## Unverified

- External consumers of `destroy_image` and the `load_image` rawptr return type were not searched beyond this repository.
- SDL backend support and image quality for `GenerateMipmapsForGPUTexture` with `.SAMPLER`-only textures were not run.
- Device-loss behavior of `SDL.ReleaseGPUTexture` on a lost-but-non-nil device was not verified.
- No framebuffer or pixel-level comparison was run for images, mips, or mixed image/glyph batches.
- Frame-time and peak-memory effects of the async/batching findings were not profiled.
