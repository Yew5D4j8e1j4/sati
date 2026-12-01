# Sati Performance Report

Date: 2026-11-30
Tree: `ea5e8f9 Resolve Unicode presentation across complete graphemes` plus the owner's uncommitted changes (untouched).
Scope: measurement and source audit only. No production code was changed and nothing was committed. All instrumentation lived in a temporary copy outside the repository and was removed after measurement.

## 1. Executive summary

Ranked by measured steady-state impact:

| Rank | Severity | Finding | Measured impact |
|---|---|---|---|
| 1 | Critical | Every visible text run is re-shaped every frame, and font-size changes flush SDL_ttf's per-font glyph and position caches | Page 1: `UpdateText` 4.77 ms of a 5.48 ms frame. Controlled A/B on the same text: 2.41 ms at one size vs 23.27 ms with 13/14 px alternating, and 0.045 ms when all runs reuse one cached string |
| 2 | Critical for grid workloads | Every grid cell is a floating element, so Clay N²-bubble-sorts one tree root per cell every frame | 3072-cell grid: `EndLayout` 6.69 ms of an 8.40 ms frame. Removing only Clay's sort block: 0.14 ms layout, 1.71 ms frame |
| 3 | Medium | Widgets call `measure_text` directly (ellipsize, table cells, sliders), bypassing Clay's measure cache | Page 1 `UpdateText` 4.77 ms vs 4.21 ms spent inside paint shaping; most of the ~0.5 ms difference is shaping outside the paint phase. Page 3: 2.91 vs 2.20 ms |
| 4 | Low | Per-frame stream-buffer uploads are fully re-uploaded | 14.7–451.8 KB/frame; 0.004–0.027 ms of a frame |
| 5 | Low | Frame scratch reserves a 2 MiB block unconditionally | Peak use 5.5–148 KB; no per-frame heap allocation. Memory only, not time |

Confirmed healthy:

- Virtualization works: 300,000 source rows across list/tree/table submit 27 visible rows, frame 0.81 ms including a forced scroll every fourth frame.
- Zero heap allocations per steady-state frame (tracking allocator, after warmup) on every demo page and stress workload. All transient frame data comes from the arena scratch.
- One GPU batch for every measured workload; Sati's glyph atlas has 0 misses and 0 rasterizations in steady state, so text rasterization is not a steady-state cost.
- Demo page 0 is fast (0.47 ms frame) because its text is short, single-script Latin and never changes pixel size per font entry; its 15 runs cost 10 µs of shaping.

The two critical findings are independent. Fixing text shaping removes most of the real demo's frame cost; fixing the tree-root sort removes the grid scaling cliff. The shaped-run cache in Finding 1 is the single highest-value change and does not touch Clay.

## 2. Environment and method

Hardware and session:

- AMD Ryzen 5 8645HS, 6 cores / 12 threads, 18 GiB RAM.
- Radeon 760M (RADV PHOENIX) driving the session; RTX 4050 present but unused by the profiled runs.
- niri on Wayland, 1920x1080 at 144 Hz, scale 1. Profiling window 900x600.

Software:

- Odin `dev-2026-11:e28f5d1ff`, profiling binaries built with `-o:speed` (release) and `-debug` symbols.
- SDL3 3.4.20, SDL3_ttf 3.2.2 (system `libSDL3_ttf.so.0`), SDL_GPU Vulkan backend, swapchain `B8G8R8A8_UNORM`, scene target `R8G8B8A8_UNORM_SRGB`.
- Clay from the pinned header `e6cc369…`, built with the repository's three patches, `clang -O2 -DCLAY_IMPLEMENTATION`.

Workloads:

- Demo pages 0–6 at their defaults (`src/layout.odin`).
- `rows`: 100k-row list, 100k-node tree, 100k-row table; measured with a scroll event every fourth frame.
- `text`: 400 lines covering Latin, Cyrillic, Japanese, Arabic/RTL, emoji, tabs, combining marks and ZWJ sequences at 13 px, inside the normal scrollpane.
- `quads`: 64x48 grid of flat/bordered/gradient cells, plus a scaling sweep from 16x12 to 64x48.
- Text A/B variants on the same `text` page: alternating 13/14 px, and all 400 lines replaced by one repeated string.

Method:

- 25–40 warmup frames, 60–100 measured frames; report medians with p95/p99 where the tail matters. Cold start is reported separately.
- Present mode `IMMEDIATE` plus an explicit GPU fence wait, so CPU frame time is not masked by VSync pacing. One VSync run (page 1) is included to show the pacing boundary.
- Phase timers use `SDL_GetTicksNS` around `frame_begin`, widget submission, `CLAY.EndLayout`, paint build/shaping, renderer collect/upload/draw, and fence wait. Per-operation timers wrap `TTF_CreateText`, `TTF_UpdateText`, `TTF_GetTextSize`, `TTF_SetFontSize` and the glyph loop.
- Counters: shape runs, shaped glyphs, cluster sorts, font-size sets, Sati atlas lookups/misses/rasters/uploads, draw batches, clips, visible/submitted rows, stream upload bytes, scratch peak/blocks/capacity, tracked heap allocations.
- No GPU timestamp queries are exposed by the renderer, so fence wait is the only GPU-time proxy. It includes submission latency, not per-pass GPU work.

Limitations stated up front:

- SDL_ttf's internal glyph cache has no public hit/miss counters. Its behavior was established from the installed 3.2.2 source plus the controlled A/B measurements below.
- GPU pass breakdown, per-widget CPU attribution, and input/animation/image decode costs were not isolated. Layout, paint, render, fonts and widgets were instrumented; input and animation were inspected but not separately timed.
- Absolute times are specific to this machine, window size and content.

## 3. Frame measurements

### 3.1 Demo pages, 900x600, IMMEDIATE + fence wait

Medians, 40 warmup + 100 frames. All times in ms.

| Page | Frame | UI build | Layout | Paint+shape | Collect | Upload | Draw | Fence | Inst. | Runs | Size sets | Glyphs | `UpdateText` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 Original | 0.47 | 0.023 | 0.008 | 0.018 | 0.005 | 0.004 | 0.007 | 0.357 | 97 | 15 | 0 | 87 | 0.010 |
| 1 Buttons | 5.48 | 0.599 | 0.013 | 4.205 | 0.016 | 0.006 | 0.010 | 0.524 | 311 | 30 | 54 | 291 | 4.765 |
| 2 Controls | 2.47 | 0.589 | 0.012 | 1.191 | 0.010 | 0.005 | 0.009 | 0.572 | 198 | 24 | 18 | 164 | 1.733 |
| 3 Navigation | 3.51 | 0.859 | 0.015 | 2.196 | 0.012 | 0.005 | 0.009 | 0.412 | 226 | 43 | 36 | 215 | 2.906 |
| 4 Overlays | 2.44 | 0.590 | 0.010 | 1.310 | 0.008 | 0.005 | 0.009 | 0.462 | 146 | 21 | 21 | 125 | 1.835 |
| 5 Rows | 4.68 | 0.658 | 0.033 | 3.248 | 0.024 | 0.007 | 0.010 | 0.649 | 465 | 61 | 27 | 398 | 3.709 |
| 6 Inputs | 4.45 | 0.625 | 0.015 | 3.217 | 0.018 | 0.007 | 0.010 | 0.511 | 349 | 34 | 66 | 207 | 3.725 |

`UpdateText` counts shaping from both paint and widget-time measurement, so it can exceed the paint phase (which excludes measurement shaping done during `ui build`). `Size sets` counts `TTF_SetFontSize` calls per frame, including fallback fonts.

The correlation between size sets and shaping cost is direct: page 0 makes zero size changes and shapes 87 glyphs in 10 µs; page 6 makes 66 size changes for 34 runs and needs 3.73 ms for 207 glyphs.

VSync reference: with the default FIFO/VSync present mode, page 1 was pinned at 6.958 ms median (144 Hz) while CPU compute was 4.27 ms and the fence returned immediately. The page therefore fit the 144 Hz budget; it was pacing-bound, not compute-bound. The stress cases below do not fit.

### 3.2 Text cost A/B, identical page and visible runs

`text` page, ~29 visible runs, 1174–1550 shaped glyphs, medians.

| Variant | Runs | `UpdateText` | Frame |
|---|---|---|---|
| 29 unique strings, 13 px | 29 | 2.413 ms | 3.22 ms |
| All lines replaced by one repeated string, 13 px | 31 | 0.045 ms | 0.76 ms |
| 29 unique strings, 13/14 px alternating | 28 | 23.270 ms | 24.44 ms |

Interpretation:

- Nearly the same glyph volume costs 0.045 ms with one cached string and 2.41 ms with unique strings (1550 vs 1228 glyphs): cache state, not glyph count, decides cost.
- Introducing only a size alternation multiplies shaping by 9.6x (2.41 → 23.27 ms), because each `TTF_SetFontSize` flushes SDL_ttf's glyph cache, its eight text-position entries, and marks all texts for layout update.
- Per-run shaping at 13 px costs ~83 µs when the cache misses and ~1.5 µs when it hits.

### 3.3 Grid scaling and the tree-root sort

`quads` workload, grid sweep, medians, IMMEDIATE + fence wait.

| Cells | Instances | Layout (`EndLayout`) | Frame |
|---|---|---|---|
| 192 | 211 | 0.036 | 0.437 |
| 432 | 472 | 0.147 | 0.730 |
| 768 | 838 | 0.422 | 1.119 |
| 1200 | 1309 | 1.021 | 1.863 |
| 1728 | 1886 | 2.079 | 3.122 |
| 2352 | 2567 | 3.864 | 5.245 |
| 3072 | 3003 | 6.689 | 8.395 |

Layout grows quadratically: 3072 cells cost 186x the 192-cell layout time for 16x the cells, and per-cell layout cost rises from 0.19 µs to 2.18 µs. Paint is not the problem (0.047 ms for 3003 instances).

Direct experiment: a temporary Clay build with only the "Sort tree roots by z-index" block removed (sorting is a no-op at equal z-index) changed the 3072-cell run to:

- `EndLayout`: 0.144 ms median (p95 0.209), 46x lower.
- Frame: 1.706 ms median (p95 2.008), 4.9x lower.
- Render collect: 0.178 ms; the instance count stayed at 3003.

The removed block is Clay's `while (sortMax > 0) … for (i …)` bubble sort over `layoutElementTreeRoots`, explicitly marked "todo dumb bubble sort" upstream. Sati creates one tree root per grid cell because `grid_cell` configures each cell as `floating` attached to the grid root.

### 3.4 Stress workloads

| Workload | Frame | UI build | Layout | Paint | Collect | Fence | Notes |
|---|---|---|---|---|---|---|---|
| `rows` (300k rows, scrolling) | 0.814 | 0.027 | 0.014 | 0.229 | 0.022 | 0.448 | 27 visible / 27 submitted, 46 runs, `UpdateText` 0.185 ms |
| `text` (400 lines) | 3.300 | 0.044 | 0.037 | 2.628 | 0.053 | 0.430 | 29 runs, 1228 glyphs, 174,864 B upload |
| `quads` (3072 cells) | 8.395 | 0.509 | 6.689 | 0.047 | 0.137 | 0.634 | 3003 instances, 1 batch, 451,820 B upload |

The row workload demonstrates that the current immediate-mode submission path and virtualization scale: 300k logical rows add no per-frame full traversal, and the frame stays under 1 ms even while scrolling.

### 3.5 Memory, allocations, cold start

- Steady state (page 1, tracking allocator): 0 allocation calls and 0 freed bytes per frame after warmup; live tracked bytes 12,120,320 (11.56 MiB).
- Frame scratch: one 2 MiB block, 17,532 B peak on page 1; 140,984 B on `text`; 148,008 B on `quads`. The separate text arena starts empty and grows in blocks of at least 64 KiB, doubling the previous block size when needed. No scratch growth was observed during measurement.
- Process RSS: 5.0 MiB at process start to 61–64 MiB after the first frame on the demo pages; ~61 MiB on the stress runs.
- Cold start: framework init 50–55 ms, font init ~2.0 ms, first frame 54–71 ms. The first frame includes the remaining pipeline/swapchain work, the first layout/paint and font rasterization; those components were not separated.
- Glyph atlas: 291 lookups, 0 misses, 0 rasters on page 1; no atlas upload bytes in steady state.

## 4. Findings

### Finding 1 — Critical: per-frame text shaping and SDL_ttf cache thrash

Location:

- `sati/fonts.odin:297` `font_shape` — called for every text run, every frame.
- `sati/fonts.odin:342` `TTF_CreateText`, `:344` `TTF_DestroyText`, `:354` `TTF_UpdateText` — a fresh text object is fully shaped each call and destroyed immediately.
- `sati/fonts.odin:819` `font_ensure_pixel_size` — a single `SDL_ttf` font handle per `Font_Entry`; every pixel-size change calls `TTF_SetFontSize` on that shared handle.
- `sati/fonts.odin:27` `Font_Entry` — one `font` handle, one `pixel_size`, no per-size variants.
- Call sites: `sati/paint.odin:392` (paint), `sati/ui.odin:415` (measurement), `sati/widgets.odin:4081` (editable fields), `sati/renderer.odin:1424` `atlas_add_glyph` → `font_rasterize` → `font_ensure_pixel_size` (`sati/fonts.odin:564`).

Behavior: each frame creates a `TTF_Text` for every visible run, calls `TTF_UpdateText` (HarfBuzz shaping, fallback resolution, line/cluster layout), reads size and clusters, and destroys it. SDL_ttf does keep a per-font cache, but it stores only eight text-position entries (`cached_positions[8]` in the installed 3.2.2 source) and `TTF_SetFontSizeDPI` calls `Flush_Cache`, which clears every glyph bitmap, every cached position and marks all dependent texts for re-layout.

Why it is unnecessary: unchanged UI text produces identical shaping output every frame. Sati already has stable identities for text elements and persistent glyph atlas entries keyed by `(font, glyph index, pixel size)`, so the shaped result can be reused. SDL_ttf's eight-entry cache is too small to hold a frame's visible run set, so novel runs evict each other every frame.

Evidence:

- Page 1: 30 runs, 54 `TTF_SetFontSize` calls, 291 glyphs, `UpdateText` 4.765 ms of a 5.477 ms frame (87% of the frame).
- Page 0: 15 runs, zero size changes, 87 glyphs, `UpdateText` 0.010 ms.
- Same-page A/B: one repeated string → 0.045 ms; 29 unique strings → 2.413 ms; unique strings with alternating sizes → 23.270 ms.
- Per-run cost: ~1.5 µs on a cache hit versus 83 µs on a miss at 13 px, and up to ~831 µs per run when alternating sizes.
- `TTF_SetFontSize` itself is cheap (54 calls = 0.022 ms); the cost lands in the following `UpdateText`, as expected from the cache flush.
- Source confirmation in the installed 3.2.2 library: `cached_positions[8]`, `Flush_Cache` in `TTF_SetFontSizeDPI`, `UpdateFontText` marking texts dirty.

Proposed correction, in order of value:

1. **Shaped-run cache in Sati** (`Fonts` or per-UI state). Key: font asset handle, pixel size, density, spacing, direction, text bytes, wrap/line context, font revision. Value: width/height, clusters, visual order, glyph list, and any fallback/presentation flags, allocated from the context allocator rather than frame scratch. Bounded LRU (for example a few thousand runs), cleared on font load/destroy and pixel-density change. Editable fields keep their separate `Text_Run_Buffer` path. On a hit, paint simply emits glyph instances; no `TTF_Text` is created.
2. **Per-(font, pixel-size) SDL_ttf handles.** `TTF_CopyFont` is available in the installed library. Create a size variant with `TTF_CopyFont(primary)`, set its size once, and link per-size fallback variants with `TTF_AddFallbackFont`. `font_ensure_pixel_size` becomes a lookup that returns the variant for the requested size, so steady-state size switching performs no `TTF_SetFontSize` and preserves each size's glyph and position caches. This also stops `font_rasterize` from flushing a different size's cache in the middle of paint.

Expected benefit:

- Cache alone, steady state: page 1 shaping 4.77 ms → roughly the 0.045–0.1 ms hit floor; frame 5.48 ms → about 0.8 ms. `text` page 3.30 ms → about 0.8 ms; alternating-size case 24.44 ms → about 0.8 ms if both sizes are cached. This moves the demo from 79% of the 144 Hz budget to about 12%.
- Per-size handles alone: removes 54 flushes per frame on page 1 and the associated re-warm cost whenever text content changes; the benefit on fully static text overlaps with the cache.
- Combined: stable text costs cache hits; changing text (typing, live values) shapes against a warm cache for that size instead of paying full re-warm.

Risks:

- Cache key must include every input that changes shaping (font revision, size, density, spacing, direction, script/presentation handling, line breaks). A missed input yields wrong glyph placement, not a crash.
- Text bytes must be copied or safely referenced; application strings may be mutated or freed.
- The cache must be bounded; animating or high-cardinality text would otherwise grow memory. An LRU with a byte budget is appropriate.
- Sati's glyph atlas never evicts, so cached glyph indices remain valid; font unload/reload must still invalidate runs (the atlas map is keyed by font handle, so a reused handle is a real hazard).
- Per-size handles duplicate SDL_ttf glyph tables and HarfBuzz font state per size, and duplicate the fallback graph. Memory was not measured; expect tens of KiB per (font, size), not another face.
- If Clay's text measurement cache is invalidated, all visible labels are measured (shaped) during layout and again during paint until the cache refills; the shaped-run cache removes the second cost.

### Finding 2 — Critical for grids: Clay's tree-root bubble sort, amplified by per-cell floating roots

Location:

- `sati/widgets.odin:3502` `grid_cell` — every cell is submitted as a `floating` element with `attachTo = .ElementWithId`, `parentId = scope.root.id`; `sati/widgets.odin:3485` `grid_end`.
- `clay/clay.odin` — Sati links the prebuilt Clay library; the pinned upstream header's `Clay__CalculateFinalLayout` contains the tree-root bubble sort. The repository already maintains Clay patches via `clay/rebuild.sh` and `clay/*.patch`.

Behavior: Clay keeps one `layoutElementTreeRoot` per floating element and sorts all roots by z-index with an O(n²) bubble sort before the final position pass. A Sati grid turns every cell into a floating root, so an N-cell grid sorts N roots every frame. Each root also gets its own DFS and attachment lookup in the final pass, but the sort dominates at these scales.

Why it is unnecessary: z-order is usually uniform (all zero), and the sort is a no-op in that case. When it is needed, an O(n log n) stable sort preserves behavior. The grid does not need one floating root per cell; row containers can hold cells as normal children, with floating reserved for spanning cells.

Evidence:

- Quadratic layout scaling table in 3.3.
- Removing only the sort block from the pinned header: layout 6.689 → 0.144 ms, frame 8.395 → 1.706 ms for 3072 cells, with identical instance counts.
- Demo pages do not use a large grid: their layout stays at 0.008–0.033 ms, so this finding does not affect the current demo's totals.
- Rows workload layout is 0.014 ms; the issue is specific to many floating elements.

Proposed correction:

1. **Clay patch:** replace the bubble sort with a stable insertion sort that exits early on an ordered array, or a stable merge sort, or skip sorting when every root's z-index is non-decreasing. Add a new patch file and rebuild all checked-in libraries with the pinned header, following the existing patch workflow. This is a small, generic dependency fix and also helps overlay-heavy UIs (dropdowns, tooltips, per-row popovers).
2. **Grid structure:** emit cells as normal children of row containers and reserve `floating` for spanning cells, or compute absolute positions with spacers/padding. That reduces tree roots from cells to rows (48 in the measured grid) and removes the per-root final-pass overhead as well.

Expected benefit:

- Sort fix: 46x lower layout, 4.9x lower frame time at 3072 cells; linear rather than quadratic growth beyond that. No effect on the demo pages.
- Grid restructure: additionally removes per-root DFS/attachment cost and the floating clip path for ordinary cells; magnitude not separately measured.

Risks:

- A dependency patch must be applied through the pinned-header rebuild flow so every platform library stays consistent. Only the Linux library was rebuilt and measured here.
- Z-order must remain stable for equal z-index values; an unstable sort can reorder overlapping floating elements.
- Restructuring the grid must preserve its documented behavior: out-of-order cell submission, row/column spans, clipping to the attached parent, and paint order. Spanning cells are the hard case; cells without spans can be ordinary children.

### Finding 3 — Medium: direct `measure_text` calls bypass Clay's measurement cache

Location: `sati/widgets.odin:600`, `:601`, `:622`, `:678` (ellipsize), `:2084` (table cell/slider measurement), `sati/ui.odin:405` `measure_text`.

Behavior: `measure_text` creates a `TTF_Text`, calls `TTF_UpdateText` and destroys it. Widgets that need a text width (ellipsize decision, table cell width, slider label) call it directly during widget submission, so the work is not covered by Clay's measure cache. Clay's own measure callback uses the same function but caches per text/config until fonts change.

Why it matters: on the measured pages `UpdateText` exceeds paint-time shaping by 0.5–0.7 ms (page 1 4.77 vs 4.21, page 3 2.91 vs 2.20, page 6 3.73 vs 3.22), and those pages contain ellipsized labels. Without the direct calls, those strings would be measured once and shaped once.

Proposed correction: measure through a small content-keyed width cache, or reuse the shaped-run cache from Finding 1 (a shaped run already yields width/height). Keep the per-frame scratch for glyph data, but cache the measurement keyed the same way as shaping. This is likely subsumed by Finding 1's cache.

Expected benefit: removes the duplicate shaping pass during submission on pages with ellipsized text, roughly the 0.5–0.7 ms delta; not separately measured after isolating the calls.

Risks: measurement must reflect the same wrap/line-break rules as paint; cache invalidation must match the shaped-run key.

### Finding 4 — Low: per-frame stream uploads

Location: `sati/renderer.odin:338` `gpu_upload_frame`, `:708` `gpu_upload_stream`.

Behavior: instances, gradients, overlays and clips are copied into transfer buffers and uploaded every frame, even when unchanged.

Measured: 14,724 B on page 0, 46,300 B on page 1, 69,284 B on page 5, 174,864 B on the text page, 451,820 B on the 3072-cell grid. Upload phase cost is 0.004–0.027 ms. Not a bottleneck at this scale.

Proposed correction: none required now. If instance counts or upload volume grow, skip re-uploading unchanged instance data by version stamping and reusing the previous buffer contents.

Risk: low; any skip must account for buffer reallocation and frame-in-flight synchronization.

### Finding 5 — Low: scratch capacity and startup memory

Location: `sati/app.odin:290` (2 MiB default), `:27` `scratch_grow`, `:48` `scratch_reset`; text scratch 64 KiB at `:293`.

Behavior: one 2 MiB arena is allocated at startup and reset per frame; a second text arena starts empty and grows in ≥64 KiB blocks when text measurement needs scratch. Peak per-frame frame-scratch use was 5.5–148 KB, so the reservation is far above steady-state demand.

Measured: 0 heap allocations and 0 bytes freed per frame after warmup; live tracked memory 11.56 MiB on page 1; RSS ~61 MiB.

Proposed correction: none for performance. If startup memory matters, lower the initial reservation or allocate lazily, but keep the ability to satisfy a frame without a mid-frame heap allocation. The current 2 MiB is a deliberate trade and works.

Risk: lazy growth can allocate inside `frame_end`, which is harder to recover from if allocation fails.

### Finding 6 — Low: cold start

Measured: 50–55 ms framework init, ~2 ms font init, 54–71 ms first frame, RSS 5 → 61–64 MiB. The first frame is dominated by pipeline creation, first layout/paint and font rasterization; the split was not instrumented. No action proposed without a separate startup investigation.

## 5. What was verified and what was not

Verified by measurement:

- Steady-state CPU frame profile for pages 0–6 and the three synthetic workloads, including CPU/GPU separation via explicit fence waits and an IMMEDIATE present mode.
- Text shaping is the dominant cost on every demo page except page 0; size switching and content novelty are the controlling variables.
- Grid layout is quadratic in cell count and collapses to near-linear when Clay's tree-root sort is removed.
- Virtualization, allocation behavior, scratch use, glyph atlas behavior and batch count.

Not measured or not isolated:

- GPU per-pass time; only total fence wait (0.36–0.65 ms) is available.
- SDL_ttf internal cache hit/miss counters; behavior inferred from source and A/B.
- Per-widget CPU attribution below the phase level (input, animation, image decode, individual widget costs).
- Image decode/upload paths beyond the demo assets.
- Startup phase breakdown inside the first frame.
- Behavior on the NVIDIA GPU, other scales, other refresh rates, or very large windows.

An earlier `bench/` harness is deleted in the working tree; none of its recorded numbers were reused.

## 6. Suggested order of work

1. Add a bounded shaped-run cache keyed by font, size, density, spacing, direction, text and font revision; route paint and `measure_text` through it. This is the largest measured win and does not change layout semantics.
2. Give each pixel size its own SDL_ttf font handle (with per-size fallback links) so size changes stop flushing caches and mid-paint rasterization stops disturbing other sizes.
3. Patch Clay's tree-root sort to stable O(n log n) (or early-exit for ordered z-index), then evaluate restructuring grid cells as non-floating row children if grids above a few hundred cells matter.
4. Re-measure with the same workloads; the expected result is page 1 around 0.8–1.0 ms frame time and the 3072-cell grid around 1.7 ms before any grid restructuring.

## 7. Reproduction

All measurements were taken in a temporary instrumented copy at `/tmp/opencode/sati-perf`, with a harness that accepted page/workload, frame count, warmup, present mode, fence wait, allocation tracking and synthetic stress modes. The temporary copy, generated binaries and modified Clay libraries were deleted after the measurements. The report itself is untracked; no repository files were modified and no commits were made.

## 8. P-1 through P-4 comparative results

The follow-up baseline is `b821364`, which records the owner's input and widget edits that were already present when this work started. P-1 is `e9ce857`, P-2 is `dba3713`, and P-3 is `583aaa3`.

The new comparisons used the same Ryzen 5 8645HS, Radeon 760M, SDL_ttf 3.2.2, Odin `-o:speed -debug`, Vulkan, requested 900×600 window, and single-fence wait per frame. Native Wayland rejected IMMEDIATE on this session. All four comparison binaries used the X11 SDL backend through XWayland, with IMMEDIATE accepted by SDL. The original temporary harness was unavailable, so the synthetic workloads were recreated. Their exact strings and row heights differ from the historical workloads. Compare stages within the tables below.

Each timed run used 40 warmup frames and 100 sampled frames, except for the 200-frame reclamation runs. Times are milliseconds. Frame time spans polling through the end of rendering. The fence column measures the explicit wait. Frame time minus fence wait is a wall-time approximation of CPU work and may include other submission or compositor waits. Peak RSS is process-wide and includes SDL, driver allocations, and renderer resources. All timings were captured with temporary instrumentation outside the production tree.

### Gallery

The frame columns show medians. Tail columns show p95 / p99. Shape includes creating and updating SDL_ttf text and extracting glyphs. It is the time in actual shaping work, excluding shaped-run cache lookups. Layout covers `CLAY.EndLayout`.

| Page | Baseline | P-1 | P-2 | P-3 | Baseline tail | P-3 tail | Shape baseline / P-1 / P-3 | Layout baseline / P-3 | P-3 fence / frame minus fence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Original | 0.612 | 0.608 | 0.600 | 0.606 | 0.985 / 1.357 | 1.071 / 1.438 | 0.011 / 0.011 / 0.000 | 0.008 / 0.007 | 0.497 / 0.107 |
| Buttons | 6.491 | 0.764 | 0.699 | 0.710 | 7.471 / 7.673 | 1.238 / 1.420 | 5.544 / 0.030 / 0.000 | 0.013 / 0.011 | 0.589 / 0.138 |
| Controls | 2.578 | 0.789 | 0.733 | 0.759 | 3.120 / 3.279 | 1.210 / 1.435 | 1.715 / 0.017 / 0.000 | 0.012 / 0.010 | 0.627 / 0.118 |
| Navigation | 3.636 | 0.930 | 0.632 | 0.625 | 4.328 / 4.697 | 1.057 / 1.478 | 2.918 / 0.169 / 0.000 | 0.015 / 0.011 | 0.505 / 0.119 |
| Overlays | 2.606 | 0.666 | 0.669 | 0.657 | 3.141 / 3.402 | 1.100 / 1.315 | 1.852 / 0.014 / 0.000 | 0.011 / 0.009 | 0.549 / 0.105 |
| Rows | 4.686 | 1.162 | 0.893 | 0.901 | 5.257 / 5.674 | 1.499 / 1.552 | 3.675 / 0.194 / 0.000 | 0.030 / 0.020 | 0.697 / 0.201 |
| Inputs | 4.496 | 0.732 | 0.692 | 0.696 | 5.033 / 5.057 | 1.285 / 1.415 | 3.703 / 0.022 / 0.000 | 0.014 / 0.011 | 0.565 / 0.133 |

P-1 removed 62 median size mutations per warm Buttons frame. P-2 removed the 33 actual shaping calls per warm frame on that page. In these samples the Buttons p95 frame time rose from P-1 to P-2 (0.844 to 1.222 ms), while computed wall time excluding the fence fell (0.203 to 0.138 ms at p95). The fence p95 rose from 0.670 to 1.097 ms. Other short P-2 runs also showed higher frame tails than P-1. There were no repeated trials to separate scheduler and compositor variability.

### Text and virtualization

The text page submits 400 multilingual lines. The warm static cases drew 54 runs in the reconstructed setup. The changing case changes all labels every frame. The virtualization case has 100,000 source rows each in a list, tree, and table, with a scroll offset update every fourth frame. The median submission is 33 rows in both versions.

| Workload | Frame baseline / P-1 / P-2 / P-3 | Baseline tail | P-3 tail | Shape baseline / P-1 / P-3 | P-3 layout | P-3 fence / frame minus fence | RSS baseline / P-3 (MiB) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Unique, 13 px | 4.365 / 4.397 / 0.662 / 0.661 | 4.655 / 4.877 | 0.924 / 1.228 | 3.720 / 3.715 / 0.000 | 0.029 | 0.365 / 0.296 | 69.633 / 73.113 |
| Unique, alternating 13/14 px | 48.342 / 3.861 / 0.668 / 0.664 | 49.631 / 50.187 | 0.889 / 1.373 | 47.351 / 3.197 / 0.000 | 0.029 | 0.379 / 0.285 | 69.531 / 77.199 |
| Repeated strings | 0.788 / 0.800 / 0.649 / 0.647 | 1.213 / 1.518 | 0.944 / 1.193 | 0.244 / 0.250 / 0.000 | 0.027 | 0.354 / 0.278 | 69.566 / 70.285 |
| Continuously changing | 32.285 / 32.059 / 32.174 / 31.801 | 35.995 / 36.927 | 35.907 / 36.384 | 30.881 / 30.660 / 30.435 | 0.085 | 0.375 / 31.413 | 71.918 / 78.469 |
| 300,000 rows | 1.295 / — / — / 0.388 | 1.821 / 2.035 | 0.668 / 0.832 | 0.818 / — / 0.000 | 0.013 | 0.243 / 0.142 | 69.473 / 71.820 |

In the alternating workload, median `TTF_UpdateText` time fell from 44.021 ms to 2.942 ms in P-1. The warm size-mutation count went from 324 per frame to zero. P-2 eliminated warm shaping in all three static text cases. Churn remained dominated by shaping. Each changing-text run rejected frame 45 when Clay exhausted its text measurement entries and recovered after growing the arena. The tables include that sample. The rejection also occurred on the baseline.

### Cache and instance retention

Counts below aggregate the 100 warm frames. Retained bytes include the entry, key, text payload, and glyphs. Unused hash table capacity, allocator overhead, SDL_ttf internal memory, and editable field buffers are outside this counter.

| Final workload | Hits | Misses | Retained bytes, range | Expired entries removed during entire run |
| --- | --- | --- | --- | --- |
| Buttons | 3300 | 0 | 17,597–17,597 | 36 |
| Unique, 13 px | 5400 | 0 | 81,684–81,684 | 346 |
| Alternating 13/14 px | 5400 | 0 | 81,684–81,684 | 346 |
| Repeated strings | 5400 | 0 | 1,136–1,136 | 0 |
| Continuously changing | 2268 | 42943 | 658,700–4,193,057 | 20,369 |
| 300,000 rows | 4021 | 451 | 33,324–54,995 | 561 |

The cache compares the full text and shaping parameters. Font or fallback revisions clear its generation. It keys density, effective pixel size, spacing, direction, and the submitted text fragment. Clay resolves wrapping before passing draw fragments to paint. Presentation selectors and whitespace are part of the input bytes. Editable fields keep their existing retained cluster geometry and bypass this cache.

A separate final Buttons run using Odin's tracking allocator observed zero context allocator allocations and zero frees in each sampled warm frame. Tracked live memory was 12,413,037 bytes throughout. The tracker does not include SDL's allocator. Static text can continue drawing from cached glyph identities after the SDL_ttf size instances expire. A later miss may recreate an expired size instance.

The reclamation workload used 24 pixel sizes for the first 20 frames, then one size. The final build created 144 size instances and reclaimed 138 at frame 121, with that frame taking 3.178 ms. By frame 143, all 144 had expired while the shaped cache still served the static text. P-1 alone retained the six active instances after the other 138 expired. Peak RSS was 156.445 MiB on P-1 and 155.176 MiB on the final build for that workload. Size diversity has a measurable memory cost during the 120-frame retention period.

### Clay grids and floating roots

P-2 and P-3 differ only in the Clay sort. The mixed sequence includes tied z-indices. Reverse and mixed rows are direct floating elements, so compare each against its own baseline. The ordered grid uses flat, bordered, and gradient cells.

| Workload | P-2 layout | P-3 layout | P-2 frame | P-3 frame | P-2 tail | P-3 tail | P-3 fence | RSS P-2 / P-3 (MiB) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 192 grid | 0.037 | 0.012 | 0.630 | 0.605 | 1.188 / 1.305 | 1.159 / 1.448 | 0.456 | 59.895 / 60.219 |
| 432 grid | 0.145 | 0.022 | 0.908 | 0.751 | 1.480 / 1.570 | 1.289 / 1.343 | 0.510 | 60.254 / 60.430 |
| 768 grid | 0.431 | 0.035 | 1.337 | 0.959 | 1.877 / 2.166 | 1.484 / 1.640 | 0.556 | 56.586 / 60.379 |
| 1,200 grid | 1.066 | 0.053 | 2.151 | 1.111 | 2.738 / 3.148 | 1.406 / 1.674 | 0.561 | 60.375 / 60.984 |
| 1,728 grid | 2.207 | 0.077 | 3.537 | 1.381 | 4.118 / 4.285 | 1.944 / 2.195 | 0.598 | 61.207 / 61.820 |
| 2,352 grid | 4.154 | 0.108 | 5.837 | 1.680 | 6.720 / 7.362 | 2.265 / 2.509 | 0.612 | 62.281 / 62.145 |
| 3,072 grid | 7.160 | 0.146 | 9.325 | 2.048 | 10.229 / 10.647 | 2.608 / 2.922 | 0.635 | 62.434 / 61.961 |
| 3,072 mixed | 14.253 | 0.190 | 15.829 | 1.535 | 16.498 / 17.107 | 2.087 / 2.278 | 0.440 | 59.742 / 59.500 |
| 3,072 reverse | 22.384 | 0.172 | 23.988 | 1.511 | 24.887 / 25.189 | 2.092 / 2.386 | 0.440 | 61.406 / 59.711 |

The sort workspace adds 196,608 bytes to the measured 8,192-element arena and 393,216 bytes at 16,384 elements. Equal z-indices are stable by construction: the merge takes the earlier run first on a tie. Native interaction and visual stacking were not manually exercised. All five pinned Clay outputs built and were checked for the public layout and arena-sizing symbols. Only Linux was run.

### Startup and memory

Cold times show framework init / remaining font and workload setup / first frame for each process, with one process per workload and stage. These are single observations. The first frame includes initial shaping, layout, rasterization, and GPU work. RSS is the peak over the full run, including startup.

| Workload | Baseline cold phases | P-1 cold phases | P-2 cold phases | P-3 cold phases | Peak RSS baseline / P-1 / P-2 / P-3 (MiB) |
| --- | --- | --- | --- | --- | --- |
| Original | 54.95 / 2.72 / 6.24 | 57.51 / 2.54 / 12.73 | 56.46 / 2.26 / 8.24 | 57.68 / 2.97 / 8.72 | 130.574 / 134.191 / 132.285 / 133.891 |
| Buttons | 53.71 / 2.35 / 20.22 | 62.48 / 2.64 / 21.26 | 51.96 / 2.67 / 23.20 | 56.92 / 2.66 / 20.72 | 62.660 / 79.066 / 79.066 / 78.285 |
| Controls | 53.89 / 2.56 / 9.44 | 55.45 / 2.68 / 16.57 | 58.50 / 2.74 / 12.42 | 54.36 / 2.18 / 12.93 | 62.836 / 71.375 / 70.973 / 71.199 |
| Navigation | 57.59 / 2.68 / 10.98 | 57.19 / 2.58 / 13.88 | 54.88 / 2.75 / 15.93 | 54.06 / 2.39 / 13.63 | 62.465 / 72.406 / 70.078 / 71.949 |
| Overlays | 51.94 / 2.09 / 8.91 | 58.82 / 1.96 / 15.03 | 55.18 / 2.18 / 15.23 | 53.13 / 2.62 / 14.93 | 62.203 / 71.578 / 69.895 / 67.762 |
| Rows | 52.80 / 2.29 / 13.45 | 54.93 / 1.90 / 17.50 | 56.89 / 1.96 / 19.77 | 55.33 / 2.08 / 19.69 | 58.867 / 75.562 / 75.168 / 75.098 |
| Inputs | 56.43 / 2.52 / 20.67 | 58.30 / 2.58 / 27.68 | 53.31 / 1.97 / 26.16 | 55.20 / 2.00 / 25.39 | 67.445 / 86.148 / 86.852 / 84.301 |
| Unique text | 55.57 / 2.27 / 44.08 | 57.18 / 2.58 / 46.66 | 52.53 / 2.27 / 44.43 | 54.49 / 2.20 / 41.84 | 69.633 / 72.676 / 73.180 / 73.113 |
| Alternating text | 55.44 / 2.07 / 408.45 | 63.34 / 2.79 / 44.47 | 54.98 / 2.58 / 43.56 | 52.53 / 1.95 / 43.01 | 69.531 / 76.434 / 76.488 / 77.199 |
| Changing text | 53.90 / 2.92 / 45.48 | 56.33 / 2.26 / 45.69 | 52.60 / 2.07 / 43.67 | 52.95 / 2.01 / 43.19 | 71.918 / 76.383 / 80.664 / 78.469 |

The cold gallery results vary by page. Inputs rose from 20.67 to 25.39 ms on the first frame and from 67.445 to 84.301 MiB peak RSS in this sample. Buttons fell substantially in warm time while peak RSS rose from 62.660 to 78.285 MiB. P-2 also builds glyph positions when a measurement can be retained, so some work moves into the first measurement. Cold results were not repeated and cannot isolate that cost from other startup work.

The benchmark session also emitted a pre-existing SDL mipmap usage assertion on the Original and Buttons pages. The benchmark processes used `SDL_ASSERT=always_ignore` on all stages to avoid an assertion dialog. Image correctness was not inferred from the timing samples. The production build and Odin vet passed without profiling instrumentation. No screenshot, desktop input automation, or new test was used.
