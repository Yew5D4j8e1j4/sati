# End-to-End Performance Instrumentation Report: Qt 6 vs Sati

For the current native Wayland frame-by-frame comparison, see the
[per-frame work map](frame-work-map.md). It separates input samples, UI builds,
raster passes, buffer allocations, commits, and displayed updates.

All measurements were collected on the live Wayland desktop (`WAYLAND_DISPLAY=wayland-1`) running 100 deterministic steps per scenario across 4 configurations:
- **Qt 6.12.1 + Breeze 6.8.4** (`-O2`, `QWaylandShmBackingStore`)
- **Sati CPU Debug** (`odin build` default `-o:none`, what `odin run examples/kde_showcase` uses)
- **Sati CPU Release** (`odin build -o:speed`, apples-to-apples with Qt `-O2`)
- **Sati iGPU Release** (`odin build -o:speed --igpu`, SDL_GPU / Vulkan)

---

## 1. Summary Comparison (Median per Interactive Step)

> [!IMPORTANT]
> **Critical metric:** `step_wall_us` is the **total wall-clock time Sati spends per single user resize/drag step** (including redundant follow-up frames triggered by that step), compared directly against Qt's `total_us` per step.

| Scenario | Qt 6 (`-O2`) | Sati `-o:none` CPU | Sati `-o:speed` CPU | Sati `-o:speed` iGPU |
|---|---:|---:|---:|---:|
| **`window_resize`** (Controls) | **2,708 µs** (100 frames) | **4,455 µs** (200 frames, **1.65× slower**) | **1,701 µs** (200 frames, **1.59× faster**) | **3,237 µs** (202 frames, p95 6,244 µs) |
| **`window_resize_views`** (Views) | **3,972 µs** (100 frames) | **2,986 µs** (200 frames) | **1,254 µs** (200 frames, **3.17× faster**) | **3,545 µs** (202 frames, p95 6,887 µs) |
| **`layouts_divider`** (Layouts splitter) | **579 µs** (100 frames) | **2,077 µs** (280 frames, **3.59× slower**) | **603 µs** (272 frames, **1.04× slower**) | **2,620 µs** (320 frames, **90 dropped!**) |
| **`views_divider`** (Views splitter) | **1,216 µs** (100 frames) | **2,001 µs** (269 frames, **1.65× slower**) | **728 µs** (269 frames, **1.67× faster**) | **2,306 µs** (209 frames, **58 dropped + SEGFAULT**) |

---

## 2. Per-Stage Breakdown (Sati `-o:speed` CPU vs `-o:none` CPU, Active Frame p50 in µs)

| Stage | `window_resize` (`-o:none` / `-o:speed`) | `layouts_divider` (`-o:none` / `-o:speed`) | `views_divider` (`-o:none` / `-o:speed`) |
|---|---:|---:|---:|
| `prepare_us` | 5 / 1 | 2 / 1 | 4 / 1 |
| `ui_build_us` | 179 / 62 | 70 / 20 | 91 / 27 |
| `layout_solve_us` | 60 / 13 | 18 / 3 | 48 / 7 |
| `text_wrap_us` | 15 / 5 | 5 / 2 | 13 / 4 |
| `prepare_geom_us` | 16 / 3 | 5 / 1 | 12 / 2 |
| `hit_geom_us` | 4 / 2 | 1 / 1 | 3 / 1 |
| `paint_build_us` | 81 / 13 | 27 / 4 | 70 / 11 |
| `dirty_hash_us` | 68 / 37 | 38 / 20 | 73 / 38 |
| `acquire_us` | 2 / 2 (p95: 6 / 3; mmap spike: **43 µs**) | 1 / 0 | 1 / 0 |
| `raster_us` | **1,723 / 666** (p95: 2,370 / 1,186) | **762 / 359** (mmap spike: **1,790 µs**) | **966 / 388** |
| `present_us` | 4 / 4 | 4 / 3 | 4 / 3 |
| `post_present_us` | 5 / 2 | 1 / 1 | 2 / 1 |
| **Single active frame CPU** | **2,166 / 816 µs** | **941 / 417 µs** | **1,286 / 484 µs** |
| **Redundant frames per step** | **+1.00× (200/100)** | **+1.72× (272/100)** | **+1.69× (269/100)** |

---

## 3. Root Causes Found (Ranked by Real-World Impact)

### Root Cause #1 (CRITICAL): 2.0×–2.8× Redundant Frames Per Single Input Event
- **Where:** `src/app.odin:1441` (`prepare_frame`) + `src/widgets.odin:2212` (`splitter`) + `previous_bounds` lag.
- **What happens:**
  1. On **every** input event (`Pointer_Move`, `Resize`, etc.), `prepare_frame` unconditionally executes `state.redraw_frames = max(state.redraw_frames, 1)`.
  2. `splitter` ALREADY updates `resize_target`'s sizing on the **same** frame (`src/widgets.odin:2241-2247`), yet ALSO calls `request_frame(ctx)`.
  3. On `layouts_divider`, **100 mouse moves produced 272–280 frames** (1 active frame + **1.72 redundant frames** with `damage_pct = 0.0%`!).
  4. On `window_resize`, **100 resize steps produced 200 frames** — AND because `previous_bounds` returns the *old* window's bounds on Frame 0, widgets using `previous_bounds` (`kde_slider`, `kde_dial`, `kde_progress`) draw with stale widths on Frame 0 and then jump to the new width on Frame 1 (`damage_pct = 34.7%` on Frame 1!).
- **Impact:** Directly **doubles** `window_resize` wall time (`816 µs` → `1,701 µs`) and adds **+45–120% overhead** on `layouts_divider` (`417 µs` → `603 µs` in `-o:speed`, `941 µs` → `2,077 µs` in `-o:none`).

### Root Cause #2 (CRITICAL): Running `odin run` (`-o:none`) vs Qt (`-O2`)
- **Where:** `examples/kde_showcase/README.md` runs `odin run examples/kde_showcase` (which compiles with `-o:none` — zero optimizations + bounds checks inside every inner pixel loop of `src/renderer/cpu.odin`).
- **Measured impact:** `-o:none` is **2.6×–3.4× slower** than `-o:speed` across every stage (`raster_us` `1,723 µs` vs `666 µs`; `ui_build_us` `179 µs` vs `62 µs`; `layout_solve_us` `60 µs` vs `13 µs`).
- **Key takeaway:** At `-o:speed` on CPU, Sati's **single-frame** CPU cost is already **faster than Qt 6 (`-O2`)** (`816 µs` vs `2,708 µs` on `window_resize`, `417 µs` vs `579 µs` on `layouts_divider`, `484 µs` vs `1,216 µs` on `views_divider`) — it only loses on `layouts_divider` step wall time (`603 µs` vs `579 µs`) because of Root Cause #1 (2.72 frames per step)!

### Root Cause #3 (HIGH): Wayland SHM Ring Buffer Reallocation & Kernel Page-Fault Spikes
- **Where:** `src/platform/wayland_linux.odin:223-241` (`prepare_buffer`) & `586-620` (`external_acquire`).
- **What happens:**
  1. During `window_resize`, `full_paint` is `true` on **196 / 200 frames (98%)**, even on the redundant 2nd frame at the *same* `(w, h)` where `damage_pct` is only `2.9%–34.7%`, because the 1st frame's SHM slot is still `busy` on the compositor, forcing `external_acquire` to grab another ring slot at an older size (`slot_valid = false` → `paint_clip_pct = 100.0%`).
  2. When a buffer grows past `POOL_GRANULARITY`, `prepare_buffer` calls `memfd_create` + `ftruncate` + `mmap`. The `mmap` itself takes `15–43 µs`, **and then the first `cpu_render_frame` write into those freshly mapped pages triggers ~700 kernel minor page faults, spiking `raster_us` from `360 µs` to `1,789 µs`–`2,440 µs` (4–5× spike!)**.
  3. On `views_divider` / `layouts_divider`, `damage_pct` is **79%–85%** because the entire right pane's `Paint_Rect` background + text shifts horizontally, forcing software rasterization of ~80% of the window on every drag step.

### Root Cause #4 (HIGH — GPU Backend): iGPU Backend Drops 28–29% of Frames + Segfaults
- **Where:** `src/app.odin:1829-1833` (`Swapchain_Busy` → 2ms retry timer) + `src/renderer/gpu.odin`.
- **What happens:**
  - `sati_speed --igpu` dropped **90 / 320 frames (28%)** on `layouts_divider` and **58 / 209 frames (28%)** on `views_divider`, inflating `step_wall_us` from `162 µs` (CPU work) to **`2,620 µs` (p95 `4,938 µs`)** — **4.5× slower than Qt**!
  - On `window_resize`, `rast p95` spiked to **`4,694 µs`–`5,318 µs` (max `11,529 µs`)** due to Vulkan swapchain recreation / GPU sync stalls.
  - **Random Bug Found:** `sati_speed --igpu --bench-live views_divider` **segfaulted (`SIGSEGV`, exit 139)** during live divider drag!

### Root Cause #5 (MEDIUM): `examples/bench` & `present_frame` Blind Spots
- **Where:** `examples/bench/main.odin` and `src/app.odin:1806` (prior to our instrumentation).
- **What was broken:**
  1. `examples/bench` only ran `end_frame_offscreen` on a `.HIDDEN` window at a fixed `1920x1080` viewport — it never exercised `next_window_frame`, `present_frame`, Wayland SHM ring acquisition, window resize, or splitter drag.
  2. `present_frame` (the live window path) **never recorded** `paint_build_us`, `dirty_hash_us`, `acquire_us`, `raster_us`, or `present_us` — only `present_offscreen` did! (Now fixed in `src/app.odin` & `src/renderer_backend.odin`.)

### Root Cause #6 (MEDIUM): Uncached HarfBuzz Shaping on Every Frame for All Editable / Selectable Text
- **Where:** `src/font.odin:445-449` (`if editable != nil { ... return font_shape_uncached(...) }`).
- **What happens:** Every `text_input` and `selectable_text` on screen (7 on Controls, 4 on Layouts, 2 on Views) completely bypasses the font run cache and runs full HarfBuzz shaping + cluster computation on **every single frame** (`1,400` cache misses in 200 frames on Controls, `800` on Layouts), even when unfocused and unchanged.

---

## 4. Recommended Fixes (In Priority Order)

1. **Eliminate the 2.0×–2.8× redundant frames (`src/app.odin`, `src/widgets.odin`, `src/widgets_kde.odin`):**
   - Remove the unconditional `state.redraw_frames = max(state.redraw_frames, 1)` on every input event in `prepare_frame` (only request a follow-up frame when a widget actually needs one, e.g., animations or pending layout convergence).
   - Remove the redundant `request_frame(ctx)` in `splitter` when `resize_target` was already updated on the same frame.
   - Replace `previous_bounds`-based drawing in `kde_slider` / `kde_dial` / `kde_progress` with layout-derived or post-layout custom draw callbacks so they never lag 1 frame behind during window resize!
2. **Pre-size / grow Wayland SHM pools cleanly (`src/platform/wayland_linux.odin`):**
   - Over-allocate `wl_shm` pools with a headroom factor (e.g., `1.5×` or round up to `4 MiB` / screen size) instead of exact `POOL_GRANULARITY` steps so dragging a window larger does not trigger `memfd_create`/`mmap` + 700 minor page faults every few pixels.
3. **Cache `editable` / `selectable_text` shaped runs (`src/font.odin`):**
   - Cache shaped runs for unchanged text (keyed by text + font + size + density + spacing) and only compute editable cluster arrays when focused or when text changes.
4. **Fix the iGPU `Swapchain_Busy` 2ms retry stall and `views_divider` `SIGSEGV` (`src/renderer/gpu.odin`).**
5. **Default benchmark / production builds to `-o:speed` (document in `examples/kde_showcase/README.md`).**

## Follow-up: fixes and verification on the current checkout

The timings above came from **synthetic live-window steps**: Sati injected SDL
pointer events and requested programmatic resize; the parallel Qt fixture sent
events directly to `QSplitterHandle` and pumped/repainted widgets. The fixture's
`total_us` ends before display feedback. Its `dirty_pct` sums widget paint
regions, including overlap, so values above 100% do not measure output-surface
damage. Sati's old `dropped_stale` column also counted other unpublished attempts,
and its old GPU `raster_us` measured the whole backend call. The saved 209-row
iGPU Views CSV predates the crashing rerun and reported a stationary divider.

| Change | Verified result |
|---|---|
| Stop requesting another splitter build when the current build already updates its target pane | Optimized CPU Layouts: 272 → 200 frame attempts, including 162 → 90 with no damage, raster, or present. Views: 269 → 200 attempts, including 162 → 93 with no damage, raster, or present. These isolated runs exclude the separate release step added in the revised driver. Both drag ranges were unchanged. |
| Keep published frame storage alive through a rejected candidate | A symbolized re-run placed the Views iGPU `SIGSEGV` at `get_internal_stats`, while reading published text lines after candidate scratch reuse. The building and published frames now own separate scratch arenas; published glyphs also survive font-cache eviction. The regression test rejects three candidates in succession, checks the published text and stats, then publishes a new frame. All four live scenarios completed on iGPU; Views moved from 100 to 380 px. |
| Cache editable runs, including their cluster and visual-order data | In the warmed CPU replay, observed run misses went from 1,400 → 0 on Controls resize, 800 → 0 on Layouts divider, and 400 → 0 on each Views scenario. These are run-cache misses during the measured steps, not glyph raster misses or cold-start timings. |
| Bounded headroom for Wayland SHM storage | In paired `WAYLAND_DEBUG=client` diagnostic runs, observed pool creations fell from 10 → 5 on Controls resize and 8 → 5 on Views resize. Buffer dimensions and stride still match the frame. This lowers pool turnover; it does not avoid first touch of newly used pages or guarantee partial paint when no valid slot is free. |
| Separate CPU/GPU telemetry and frame outcomes | The new CSV distinguishes Sati publication, stale geometry, backend result, CPU pixel output, no-damage frames, callback progress commits, and attempts cut off by the drain limit. It records release separately. GPU prepare, collect, record, acquire, and submit are **host** intervals; the backend wall time also includes work outside those spans. |

### What still limits the interaction

- **CPU compositor-driven window resize:** the original Qt showcase and current
  Sati showcase were driven using the same 240-point, 5 ms KWin drag.
  The first paired run yielded 167 distinct width changes for Qt and 166
  for Sati. In a later run, both yielded 166, with a median 6.96 ms between
  changes. Sati's median width error was still 6 px versus Qt's 4 px. A
  width-change count does not establish latency parity. The trace endpoint
  is `wp_presentation` feedback, not emitted light.
- **iGPU backpressure:** the corrected trace identifies true `Swapchain_Busy`
  results on about 30% of synthetic divider attempts. Busy acquisition itself
  takes about 2 µs at the median; the next attempt waits about 2.06 ms at
  the median when retried in the same synthetic step.
  A busy attempt is not a dropped display frame. The trace does not isolate
  Vulkan swapchain recreation internals or GPU execution timestamps.
- **Resize repaint:** the `previous_bounds` drawing in the slider and dial,
  full paint on an invalid SHM slot, and the SDL configure/callback dependency
  are separate paths. They are not fixed by the splitter change. The global
  input follow-up is still present, so zero-damage builds remain.
- **Coverage:** CPU synthetic CSVs and the real main-window and Editors probes
  answer different questions. We do not yet have per-present solved marker
  geometry for Layouts and Views drags, physical cursor-to-photon measurements,
  or a measured first-touch fault count for the new pool policy.

Verification passed for both Linux SDL linkage configurations, Windows amd64
and Android arm64 source checks, and the Sati (177), platform (4), layout (3),
renderer (23), and showcase (3) tests. All six before/after showcase page
captures were pixel-identical to each other with the same inputs and theme.
This is a Sati regression check, not a pixel comparison against Qt.

An additional Sati A/B/B/A compositor replay measured 166 displayed width
changes in each main-window resize run. Median width error was 4/6 px before
and 6/6 px after. In Editors, the application-reported divider value associated
with presented commits changed 168/165 times before and 166/168 times after;
median position error was 3/5 px before and 3/3 px after. These short runs
varied enough that the savings in synthetic work should not be described as
a proven improvement in visible latency.

Local raw CSVs, Wayland traces, screenshots, and the symbolic backtrace:
`~/.local/share/opencode/files/docs/sati-breeze-comparison/perf-followup/`.

## Follow-up: real divider drags and the wait audit

A targeted KWin replay now covers **both Layouts and Views** on the original Qt
showcase and the normal Sati window loop. The virtual pointer crosses the
compositor, the probes record the candidate divider's solved geometry, and
Wayland buffer attaches are matched to `wp_presentation` feedback. Position
error is relative to the timestamped input trajectory, not an optical cursor
measurement. Builds were optimized, with the same 1010×690 clients, scale 1,
and approximately 144 Hz output. The reference's grab area also differs:
Qt gives its 1 px splitter a 5 px target; Sati's target is 1 px. One pilot
press landed at client x=321.59375 for a handle starting at x=322 and did not
start a drag. The driver now checks actual handle movement; it does not count
a stationary divider as a successful latency run. The larger Qt grab area and
Breeze's additional hover proxy remain interaction differences.

### Measured changes

- **LowLatency GPU:** an unchanged cached scene can now publish the next Sati
  frame state without acquiring, recording, or submitting another copy of the
  image. First show, resize/expose, cache invalidation, and surface lifecycle
  transitions retain their presentation requirements. Vsync-driven
  continuous rendering retains its pacing. The CSV records `Unchanged`
  separately from `Presented` and `Swapchain_Busy`.
- **Compositor drag, 5 ms input:** in two before/after pairs per page, GPU
  submissions fell from 478 to 358 per measured motion interval (~25%).
  Displayed divider changes stayed within 167–169 before and 168 after in those
  runs. Against the 5 ms Qt pilot, Sati CPU tracked Layouts at 2.02/4.04 px
  vs Qt 2.00/6.00 px (median/p95), and Views at 4.00/4.06 px vs Qt
  4.00/8.00 px. These are measurements of this trajectory; the ranges overlap
  and timings varied with run order and display phase.
- **Compositor drag, 2 ms input:** in one Layouts pair, busy attempts fell
  37 → 0 and median commit-to-presentation fell 11.29 → 9.52 ms; on the
  reversed-order pair, busy attempts rose 0 → 12 and median commit-to-presentation
  rose 6.76 → 7.16 ms. Views ranged from 42 → 41 and 92 → 7 busy attempts.
  Duplicate submission work decreased consistently; the display latency and
  busy counts did not improve uniformly.
- **Wayland resize progress:** the final iGPU build presented 166 distinct
  widths each on the main window and the font dialog in the 240-position
  compositor sweep. Median intervals were 6.96 ms for both.
- **Event-driven image completion:** the loader now posts a targeted private
  SDL wake to its window through the event queue, even when an application
  event filter would drop a normal pushed event. The normal loop no longer
  installs the 250 ms fallback poll while a registered SDL wake is available.
  The live harness also no longer sleeps 2 ms between a fixed number of
  warmup frames; it waits for image readiness and pending startup redraws.

### Why the remaining waits exist

| Wait | Trigger and finding |
|---|---|
| SDL event wait (`-1` while idle, otherwise next scheduled deadline, rounded up to whole ms) | Sleeps until input/notification or a scheduled action. It is not a fixed delay added before every frame. |
| 2 ms swapchain retry | A nonblocking acquire returned no drawable. The 1/2/4 ms controls had **zero busy attempts** in the initial 5 ms real drag pilot; cap changes there could not explain the lag. In 2 ms stress runs, 1 ms sometimes improved position error and sometimes increased unsuccessful attempts; 4 ms substantially reduced successful Views submissions on both repeats. This is still a polling fallback. These runs do not establish a universal lower setting, and SDL's public swapchain API does not furnish an event-loop notification for Vulkan WSI readiness. |
| Pre-input GPU fence and swapchain acquisition | The pre-input fence wait is skipped in active LowLatency mailbox mode. Other modes can block on frame-slot completion and image availability. Even a nonblocking image acquire can enter SDL's resize-time swapchain recreation path, which waits for device idle. These are resource waits, not sleeps. |
| SDL Wayland configure → frame callback | During xdg-toplevel interactive resize, SDL coalesces pending configure serials and applies/acks the latest one at a frame callback. The callback comes from the compositor, not a fixed timeout. Exposure requests keep that path progressing even when an image would otherwise be unchanged. |
| 32 ms frame failure, 100 ms prepare/build failure, 1 s failed GPU recovery | Error backoffs, separate from ordinary input. They were not identified as a steady-state divider cost. No faster values were inferred from successful runs. |
| 250 ms image fallback | Retained for the exceptional path where SDL could not reserve a wake event. The event-filter regression test verifies the normal targeted wake can reach the queue. |
| Interaction timing | Caret blink, keyboard repeat, press-and-hold, slider page repeat, animation, and search debounce are behavior/scheduling deadlines. They were not substituted for resize or divider event dispatch. |

Raw replay logs, the Qt hook and Sati probe, and the summarized tables are in
`~/.local/share/opencode/files/docs/sati-breeze-comparison/drag-wait-audit/`.
## Source audit: Qt, SDL, KWin, and Mesa

This comparison is for the **native Wayland, Qt Widgets raster** path and the
current Sati showcase's **CPU/SDL/Wayland SHM** and **iGPU/SDL/Vulkan** paths.
The local reference sources are under `~/Projects/lib/`: Qt `5af1a37e`,
Breeze `82a8025`, KWin `0fc3780`, SDL `f00dc91` (3.4.20, also inspect the
bundled Sati patches), Mesa `959338a`, Wayland `87cc8a8`, and libinput
`5cf833b`. The installed Qt QPA plugin is from `qt6-base 6.12.1-1`. The
installed system SDL is 3.4.22; do not infer its Vulkan acquire behavior
from the bundled patch. Reference package versions do not prove identity
with an upstream build.

### 1. SHM allocation changes the compositor's rendering path

Qt allocates a 256-byte-aligned row stride and a page-rounded storage size,
creates the memfd with `MFD_ALLOW_SEALING`, applies
`F_SEAL_SHRINK | F_SEAL_SEAL`, maps it shared, and passes the actual stride
into `wl_shm_pool.create_buffer`. It falls back to a temporary file if
`memfd_create` fails. See Qt
`src/plugins/platforms/wayland/qwaylandshmbackingstore.cpp:53–130`.
Sati supplies a packed stride (`width*4`) and a memfd without either the
allow-sealing flag or shrink seal. Its extra capacity changes how often
it replaces a pool, not the import attributes. See
[`src/platform/wayland_linux.odin:225–258`](../src/platform/wayland_linux.odin#L225)
and the packed stride returned by
[`src/platform/sdl3.odin:81–107`](../src/platform/sdl3.odin#L81).

KWin checks dimensions, stride, offset, and pool bounds in
`src/wayland/shmclientbuffer.cpp:120–161`. Its buffer constructor tries
`createUdmabuf`, passing the fd, page-aligned offset, and page-rounded
`height * stride` span to the kernel; the exported linear DMA-BUF retains
the supplied row pitch (`src/core/gpumanager.cpp:331–364`). The [Linux
driver](https://codebrowser.dev/linux/linux/drivers/dma-buf/udmabuf.c.html#290)
requires `F_SEAL_SHRINK`. KWin then tries EGL import before falling back
to a mapped SHM texture upload
(`src/opengl/egldisplay.cpp:230–301,419–447`,
`src/scene/opengl/texture.cpp:107–143,176–231,357–418`). A successful import
holds a compositor release reference for GPU use; it does not allow the
client to write a still-busy buffer. It also does not imply direct scanout.

A standalone probe used the 1010×690 XRGB8888 buffer attributes and the
AMD render node used by this desktop. It isolated the seals and row pitch:

| Buffer attributes | Kernel `UDMABUF_CREATE` | Mesa EGL import |
|---|---|---|
| Current Sati: no shrink seal, 4040-byte stride, 4 MiB pool | `EINVAL` | Not reached |
| Sati with 4096-byte stride only | `EINVAL` | Not reached |
| Sati with Qt seals only | Success | `0x3003` (`EGL_BAD_ALLOC`) |
| Sati with Qt seals and 4096-byte stride, retaining 4 MiB pool capacity | Success | Success |
| Qt seals, stride, and exact page-rounded pool | Success | Success |

This confirms the import eligibility difference on the tested GPU.
Earlier nested-KWin measurements already verified that Qt took the import
path and that disabling it made KWin map the Qt buffers for upload
([Qt implementation audit, §12.1](qt-widgets-implementation.md#121-kwin-imports-the-buffer-as-a-udmabuf-not-as-a-cpu-upload)).
The new probe is not a running-compositor trace or a latency A/B.

### 2. Buffer release, configure acknowledgement, and frame callbacks are different

- **Qt SHM ownership:** `QWaylandBuffer::release` clears busy and committed
  on `wl_buffer.release` (`qwaylandbuffer.cpp:18–45`). `getBuffer` discards
  incompatible size/DPR buffers, chooses the youngest free buffer, and
  allocates below a cap of five. With all slots busy it dispatches the
  dedicated Wayland buffer queue until it can proceed; there is no 2 ms
  retry in this branch (`qwaylandshmbackingstore.cpp:344–456`). The earlier
  Qt traces saw no such blocking dispatch during the measured paints,
  which is narrower than saying Qt cannot block.
- **Sati SHM ownership:** the release listener clears a slot's busy flag,
  but it does not wake Sati's scheduler. Ring exhaustion and allocation or
  protocol failures currently share an unsuccessful acquire return; the
  CPU backend maps it to `Swapchain_Busy`, and the app applies the same
  2 ms deadline as the GPU path
  ([presenter](../src/platform/wayland_linux.odin#L592),
  [CPU render](../src/renderer_backend.odin#L121),
  [retry](../src/app.odin#L1897)). Qt also repairs the dirty region of a
  reused back buffer by copying missing pixels from the front image;
  Sati rasterizes the union of new damage and the slot's old damage.
  These are separate costs from allocation and compositor import.
- **Interactive configure:** KWin schedules a zero-interval, single-shot
  configure and applies the geometry corresponding to the acknowledged
  serial when the client commits
  (`src/xdgshellwindow.cpp:55–160,614–670`). Qt applies its first configure
  immediately; later serials overwrite pending state and schedule one
  queued apply. A mid-render path can send a synchronous expose before
  applying geometry; hidden surfaces can require a commit to advance the
  ack. See `qwaylandxdgshell.cpp:78–130,147–191,424–456,571–582` and
  `qwaylandwindow.cpp:491–527,716–745`. This is not a frame-callback
  prerequisite. SDL's xdg-toplevel path instead holds a pending interactive
  resize until `surface_frame_done`; the exposure event ensures a commit
  can advance that callback (`src/video/wayland/SDL_waylandwindow.c:
  674–725,747–768,780–830,926–1000`). The tested Sati showcase's SHM
  presenter borrows SDL's surface, so it inherits SDL's policy. Sati's
  separate `wb_xdg_surface_configure` acks directly, but the showcase
  does not instantiate that backend. The xdg-shell `ack_configure` protocol
  (§ `xdg_surface`, lines 560–616 of the installed XML) does not require a
  frame callback.
- **Qt callbacks and timers:** Qt can gate `QWindow::requestUpdate` on an
  outstanding frame callback; it also has a default 100 ms callback-loss
  watchdog, overridable with `QT_WAYLAND_FRAME_CALLBACK_TIMEOUT`.
  Neither is the normal widget resize configure wait. QWidget repaint
  management posts compressible low-priority `UpdateRequest` events,
  uses synchronous delivery on some branches, and repaints the changed
  top-level size unless static contents can be preserved. See
  `qwaylandwindow.cpp:855–901,1737–1829`, `qwaylandwindow_p.h:338`,
  `qwidgetrepaintmanager.cpp:331–371,709–745,976–1093`, and
  `qapplication.cpp:787–836`.
- **KWin display boundary:** buffer release permits reuse; `wl_surface.frame`
  is a throttle hint; `wp_presentation` is feedback for the output frame.
  KWin sends frame callbacks and associates presentation feedback separately
  (`src/scene/surfaceitem_wayland.cpp:283–305`,
  `src/wayland/presentationtime.cpp:67–99`). KWin can move an eligible
  hardware cursor plane asynchronously (`src/compositor.cpp:727–770`); the
  trace does not identify the active cursor plane or measure light from
  the display.

### 3. Divider input and Vulkan backpressure

KWin updates and confines the cursor before routing motion to spies and
filters. It combines adjacent queued relative motion deltas; the absolute
replay follows a separate path
(`src/backends/libinput/connection.cpp:158–198,356–394`,
`src/pointer_input.cpp:240–330,878–907`). Qt enables Wayland high-frequency
compression and uses a zero-interval timer when adjacent dispatches arrive
less than 100 µs apart or compression is already pending. That is
dispatch-time batching, not an unconditional 100 µs hold, and it does not
explain a fixed multi-millisecond drag delay. The queued event is replaced
for the same type and flushed before a different type. See
`qwaylandintegration.cpp:85–95`, `qwaylandinputdevice.cpp:69–95,772–800,
827–891,960–968,1068–1087,1211–1234`.

For Qt Widgets, the press selects and anchors a receiver; `QSplitterHandle`
uses the global-to-parent pointer position minus the original press offset.
Opaque mode moves the pane geometry now; non-opaque mode moves the rubber
band and applies the final geometry on release. The handle's mask paints a
hairline while `WA_MouseNoMask` lets its 5 px grab area overlap the panes;
Breeze's independent hover proxy expands the area further once armed.
See `qwidgetwindow.cpp:662–698`, `qsplitter.cpp:191–321,715–789,1396–1439`,
and `breeze/kstyle/breezesplitterproxy.cpp:130–369`. Sati's current
`splitter` updates its targeted pane within the build, but hit testing uses
the published element bounds. The showcase's 1 px element has no
corresponding hit-only margin. Sati also schedules a follow-up on ordinary
input batches; a redundant build can still happen without a new GPU
submission. See [`src/widgets.odin:2113–2288`](../src/widgets.odin#L2113),
[`src/ui.odin:1715–1729`](../src/ui.odin#L1715), and
[`src/app.odin:1471–1505`](../src/app.odin#L1471).

There is no Vulkan swapchain in the Qt Widgets raster comparison. On Sati's
iGPU path, SDL's pre-input `WaitForGPUSwapchain` waits for a frame-slot
fence, and is skipped in active LowLatency mailbox mode. Inside SDL acquire,
a still-busy in-flight fence can return a null texture *before* acquisition.
The bundled patch passes a zero timeout to `vkAcquireNextImageKHR` in
nonblocking mode and returns null for `VK_NOT_READY`/`VK_TIMEOUT`. Pixel-size
change or a lost surface can still trigger recreation; the swapchain
recreation path calls `vkDeviceWaitIdle`. See SDL
`src/gpu/vulkan/SDL_gpu_vulkan.c:9810–9822,10055–10239,10726–10756` and
[`vendor/sdl3/nonblocking-vulkan-acquire.patch`](../vendor/sdl3/nonblocking-vulkan-acquire.patch).
Thus a null texture counted by Sati's GPU `Swapchain_Busy` is not evidence
of which internal cause occurred.

Mesa's Wayland implicit acquire waits for free images and dispatches
Wayland release events on its own queue if needed. The explicit path instead
uses DRM release timelines and can acquire once the fence is available,
without waiting for compositor GPU execution to finish on the CPU.
Mesa uses a legacy frame callback or FIFO protocol barriers for FIFO
presentation; the ordinary mailbox branch does not arm those FIFO waits.
See `src/vulkan/wsi/wsi_common_wayland.c:3007–3099,3378–3440,3488–3502,
3573–3597,3716–3722,3998–4008`, `src/vulkan/wsi/wsi_common_drm.c:1034–1121`,
and `src/loader/loader_wayland_helper.c:166–184`. A Qt SHM release signal is
a concrete model for Sati CPU buffer readiness, not a drop-in event for
the SDL Vulkan retry. Moving the GPU retry requires separating SDL
frame-slot, swapchain-image, and recreation outcomes at their source.

### Source-led change order

1. Test **sealed, padded SHM rows** on the real CPU showcase while keeping
   the existing headroom policy unchanged. Carry stride through every
   ring and raster target; check odd widths, scale changes, and buffer
   reuse. Compare KWin import versus fallback and presented geometry.
   The allocation/EGL probe establishes eligibility, not a promised
   performance gain.
2. Compare **configure coalescing at the event/layout boundary**, independently
   of SHM allocation and presentation mode. Keep resize serial, scale,
   visible/hidden state and commit ownership explicit. The Qt path is a
   reference; simply dropping SDL's progress commit or enabling
   immediate acknowledgement on every SDL client would bypass its
   existing compatibility policy.
3. Make **CPU exhausted-buffer readiness** depend on `wl_buffer.release`;
   preserve input processing and distinguish allocation failure. SDL's
   wait loop only returns a queued SDL event, so a custom Wayland buffer
   callback must actually notify the app loop if SDL still owns it.
   Do not use a presentation callback as permission to reuse a buffer.
4. Treat **splitter hit margins and input follow-up** as distinct.
   Reproduce Qt's hit-only overlap before comparing acquisition effort;
   remove follow-up builds only where current-frame paint and interaction
   state have been shown to settle. Keep the Vulkan retry a separate
   measurement until the missing cause-specific observations exist.

The new kernel/EGL probes and outputs are in
`~/.local/share/opencode/files/docs/sati-breeze-comparison/source-audit/`.
No product code was changed in this source-audit pass.
## Native Wayland CPU implementation

This section supersedes the earlier audit's descriptions of the **interactive
CPU showcase**. On a Wayland session it now opens through Sati's own
`plat.Backend`, with its own `xdg_toplevel`, events and SHM presenter.
Modal windows share the connection and event loop. `--sdl` selects the SDL
CPU window for comparison; GPU modes and the SDL event-injection benchmark
continue to use SDL.

- Native configure dispatch updates the latest logical geometry and keeps the
  selected serial until the buffer commit. Configure schedules layout directly;
  there is no `wl_surface.frame` prerequisite. Integer preferred buffer scale
  changes also schedule layout. Each configure/expose requests one native build.
- The frame loop waits on the Wayland fd when the native SHM ring has no free
  slot. `wl_buffer.release` makes that slot eligible again. Acquire no longer
  dispatches Wayland callbacks in the middle of painting; if a slot is
  available but allocation fails, the renderer reports a failure. The 2 ms
  busy retry remains on SDL's separate path.
- The shared SHM allocator now sets `F_SEAL_SHRINK | F_SEAL_SEAL` and
  aligns each row to 256 bytes, retaining the existing pool headroom.
  Both the native and SDL SHM CPU presenters propagate the true row stride
  to the rasterizer. Native reuse picks the most recently committed free
  matching buffer; if none matches, it prefers a pool with sufficient capacity.
- Splitter hit testing uses a minimum 5 px strip on the drag axis without
  expanding paint or layout. It uses the normal target and clip chain and
  preserves the pointer's press offset. This implements Qt's basic grab area;
  it does not implement Breeze's separate hover-armed proxy.

### Native KWin input and presentation replay

The real desktop ran KWin at 144 Hz, scale 1, compositing on Radeon 760M.
The absolute virtual pointer went through libinput and KWin; no SDL input
events or programmatic size changes were injected. The same Sati executable
was used with and without `--sdl`, so both Sati runs used sealed, padded
buffers. The reference was the original Qt Widgets showcase.

Each resize run moved the window's right edge with 240 samples spaced 5 ms
apart. The timing below matches buffer width to a pointer sample before the
commit (within 1 px, no more than 70 ms before the commit), then uses
`wp_presentation` for the display timestamp. It is a sample-to-presentation
estimate, not physical input-to-photon latency.

| Window | Qt p50/p95 | Sati SDL CPU p50/p95 | Sati native CPU p50/p95 |
|---|---:|---:|---:|
| Main window | 10.94 / 13.17 ms | 22.82 / 25.30 ms | 13.37 / 15.60 ms |
| Font dialog | 10.96 / 13.18 ms | 21.86 / 24.11 ms | 11.15 / 13.37 ms |

Both native runs presented 167 width changes during the sampled interval;
the SDL CPU runs presented 165 each. The main-window result still trails Qt
in this run. Four native divider runs across Layouts and Views all captured
at x = divider left + 2 px on a 1 px painted line and showed 167–168 position
changes. Native divider commit-to-presentation times varied across repetitions
and did not establish a consistent latency gain. The generic extra build
after an input batch is still visible in the traces; build count does not equal
presented update count.

### SHM branch verification

In a separate nested KWin run, the native showcase created 1010×690
XRGB8888 buffers with a pitch of 4096 bytes. KWin's
`EglDisplay::importBufferAsImage` ran three times and `GraphicsBufferView`
ran zero times. With `KWIN_DISABLE_UDMABUF_IMPORT=1`, there were three import
attempts and three SHM maps. This isolates the import/fallback branch on the
actual native showcase, independently of the desktop latency comparison. It
does not measure the upload cost on the running desktop compositor.

A separate virtual KWin output changed from 1× to 2× with the showcase
already mapped. The native client received `preferred_buffer_scale(2)` and
changed from 1010×690 at 4096 bytes per row to 2020×1380 at 8192 bytes per row,
committing with `set_buffer_scale(2)`.

The live platform smoke test covers initial configure, odd-width row stride,
five outstanding commits, readiness loss, and recovery on actual compositor
release. The splitter unit test presses outside the painted strip and checks
the same-frame pane resize, capture offset, overshoot, release, and keyboard
step. Both SDL linkage checks, Windows and Android source checks, and the Sati,
platform, layout and renderer suites passed. Six before/after offscreen captures
were identical. The older XWayland replay stopped at the slider's held
page-step (52 instead of reaching 100) with both the baseline and updated
binaries. The native backend still lacks the SDL desktop file picker
and has not been verified for fractional scale, touch, or broader widget parity.

Raw replay, buffer and KWin import evidence:
`~/.local/share/opencode/files/docs/sati-breeze-comparison/native-wayland/`.
