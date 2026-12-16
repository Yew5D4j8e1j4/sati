# Sati vs Qt: where resize and drag latency enter the frame

2026-12-15 · KDE showcase, native Wayland unless explicitly marked. Investigation only. The four experimental executables were built from a separate copy. No runtime changes are proposed as already verified fixes.

This document measures the timeline. `qt-widgets-implementation.md` is the source-level reading of how Qt's own path works, why it does not block, and what is worth reusing.

**Sati often presents at the monitor rate while showing the same width for three or four refreshes.** Its Editors divider can change every refresh but still trail the pointer. The two symptoms share presentation backpressure. Native resize has another dependency: SDL normally waits for a surface frame callback before it applies the next interactive size. Neither dependency exists in the Qt Widgets resize path in this form.

## What reached the display

Two runs, C and D, on the internal eDP-1 1920×1080 display, scale 1, 144 Hz (6.94 ms), VRR off. Windowed, focused, Controls 1010×690, font dialog 500×360, Editors divider at client x=515. The same virtual absolute mouse pressed, moved 2 px every 5 ms in a 120 px triangle twice, then released. 240 reports over 1.2 s. The measurement interval runs from sample 6 through sample 240 (about 1.17 s), excluding initial drag threshold and settling. Order reversed between runs for Qt and baseline Sati.

| Interaction | Qt, C / D | Sati, C / D | Sati mailbox experiment, C / D |
|---|---:|---:|---:|
| Main: presented changes of buffer width | 166 / 166 | 55 / 56 | 166 / 166 |
| Main: median time between width changes | 6.94 / 6.94 ms | 20.83 / 20.83 ms | 6.94 / 6.94 ms |
| Main: median absolute width error against latest input | 4 / 4 px | 14 / 14 px | 4 / 6 px |
| Font: presented changes of buffer width | 167 / 165 | 47 / 48 | 166 / 166 |
| Font: median time between changes | 6.94 / 6.94 ms | 27.77 / 20.84 ms | 6.94 / 6.94 ms |
| Font: median absolute width error | 4 / 2 px | 18 / 16 px | 6 / 4 px |
| Editors: median commit-to-presentation | 9.24 / 7.27 ms | 26.46 / 25.41 ms | 6.87 / 7.48 ms |

The Sati baseline here is the actual showcase linked to the bundled static archives. The mailbox comparison includes timing probes; the otherwise identical FIFO timing build produced **56 / 55** main changes, **48 / 48** font changes and **25.91 / 25.74 ms** divider commit-to-presentation. The latter build recorded **167 / 167** changes of the divider state associated with presented buffers; its median displacement error was 12 / 12 px. Qt's handle moved on 168 / 166 presentations. Qt reported a 5 px handle (initial left x=513); its left edge finished at 511 after the return stroke. This 2 px offset makes matching the Qt handle to an input timestamp by equal displacement unreliable. No such timing is reported.

Example, Sati main run C, in presentation order (seconds on CLOCK_MONOTONIC):

| Presentation | Buffer width | Width requested by test motion |
|---:|---:|---:|
| 5026.268696 | 1010 | 1026 |
| 5026.275643 | 1010 | 1028 |
| 5026.282585 | 1024 | 1032 |
| 5026.289532 | 1024 | 1034 |
| 5026.296475 | 1024 | 1038 |
| 5026.303421 | 1024 | 1040 |
| 5026.310364 | 1028 | 1042 |

**Independent KWin check (E):** No client hooks, no protocol logging. A temporary KWin script recorded cursor and frame geometry signals, then was unloaded. Both apps received the same 240 cursor-position changes at the compositor. Qt main/font recorded 235/235 geometry changes; Sati 59/48. Median intervals were 5/5 ms and 21/28 ms respectively. Title-bar movement recorded 238 vs 235 geometry signals, both median 5 ms with about 0.03 px median offset error at geometry updates. A geometry signal is not a scanout. I could not reproduce a comparable gap in ordinary server-decorated title-bar movement.

## Source map

Paths below are relative to the named checkout. External trees live under `~/Projects/lib/`, the original under `~/Projects/qt-widget-showcase/`. Line numbers refer to the measured working tree. The checkout is dirty; the base commit alone is insufficient to reproduce it. Artifact `sha256.txt` identifies the actual inputs.

### 1. Mouse, KWin pointer, focus and decoration

* The attached INSTANT USB GAMING MOUSE is `event5`, USB 30fa:1440, usbhid, hid-generic, relative axes. Its endpoint advertises 1 ms; this does not measure actual report spacing. For physical input, the CachyOS 7.3.8-1 source under `linux-cachyos/drivers/` has xHCI transfer completion (`usb/host/xhci-ring.c:2683,3010,808`), URB completion (`usb/core/hcd.c:1657`), `hid_irq_in` → `hid_safe_input_report` (`hid/usbhid/hid-core.c:274`), `__hid_input_report` → raw report and HID usage dispatch (`hid/hid-core.c:2220,2126,2046,1585`), `hidinput_hid_event` and report sync (`hid/hid-input.c:1789,1806`). The experiment instead enters via `input/misc/uinput.c:636–660`, bypassing sensor, USB and relative acceleration.
* Both paths converge at `input/input.c:391,358,342,111` → `input/evdev.c:297,248,564` → `libevdev/libevdev/libevdev.c:897,1154`. `libinput/src/libinput.c:2213` dispatches ready sources; `evdev.c:1077–1139` reads and groups reports. Relative motion uses the fallback dispatcher's filtered and raw vectors (`evdev-fallback.c:205`).
* `kwin/src/backends/libinput/connection.cpp:158,183,273,353–396` uses a socket notifier, dispatches libinput, queues events, combines adjacent relative motions and forwards absolute motion separately. `input.cpp:3250` connects the device to `pointer_input.cpp:241–321,878–906`. KWin confines and updates its own cursor **before** forwarding events to filters. `input.cpp:3458,3696` hit-tests the stacking order and updates hover, decoration and focus subject to grabs. Cursor position is independent of the client's next paint. Cursor *shape* can come from the client. `compositor.cpp:735–770` can asynchronously move an eligible cursor plane; there is also a composited path. Active plane assignment was not verified.
* `input.cpp:1601–1650` sends decoration hover/button events. `window.cpp:2767–2870` handles the press, movement threshold and release; `input.cpp:670` handles active move/resize. `window.cpp:1133–1203,2484` computes geometry. For moves `xdgshellwindow.cpp:154–160` can reposition current content. A changed client size instead schedules an xdg configure (`:84–101,136–153,569`). Acknowledgement records a serial; a surface commit processes that serial and derives geometry (`:101–126,614–664`). The clients both negotiated server decorations (`configure(2)`). A border press need not be an in-client mouse press.
* For client content `input.cpp:2100` → `wayland/seat.cpp:472,705` → focused surface's local motion/button/frame. KWin dispatches and flushes its server connection in `wayland/display.cpp:138–145`. On the client, `wayland/src/wayland-client.c:904,1840` separates request marshalling, socket reads and queued event dispatch. A commit timestamp alone is not a display timestamp.

### 2. Qt Widgets

* `main.cpp:27–76` builds a QMainWindow with KPageWidget, scroll areas, pages and dock, then `app.exec()`. `qtbase/src/corelib/kernel/qeventloop.cpp:103–109,198` delegates to the event dispatcher. In `src/plugins/platforms/wayland/`, `qwaylandintegration.cpp:216–219` hooks awake/about-to-block; `qwaylanddisplay.cpp:129–242,559–572` handles event-thread reads, queue dispatch and flushing. `qwaylandinputdevice.cpp:772,827,960,1211` accumulates pointer frame events, can compress rapid bursts, and calls the window's `handleMouse`. `qwaylandwindow.cpp:1270–1282` → QWindowSystemInterface → `gui/kernel/qguiapplication.cpp:2366`.
* `widgets/kernel/qwidgetwindow.cpp:515,668–696` finds the child and routes to the receiver with button ownership; `qapplication.cpp:2044,2295,2782` dispatches enter/leave, mouse and hover events. `breeze/kstyle/breezestyle.cpp:338,873,7582` handles hover eligibility, splitter metrics and painting. `breezesplitterproxy.cpp:210–255,307–315` implements the enlarged proxy/forwarding path. It is not the KWin resize loop.
* Original `pages.cpp:145–189` uses QSplitter. `widgets/widgets/qsplitter.cpp:255–294,1486` records press offset, maps movement, then moves immediately in opaque mode or uses a rubber band. Default common style returns true (`styles/qcommonstyle.cpp:5356`); the live handle moved continuously. `qsplitter.cpp:1419–1434,757,715–752` computes both sides and sets pane/handle geometry. See also `qslider.cpp:325,383` for handle offset/value and `qtabbar.cpp:2166,2204` for movable-tab dragging; the original showcase does not enable movable tabs.
* **Resize:** `plugins/shellintegration/xdg-shell/qwaylandxdgshell.cpp:147,571,438–452,78–126` stores pending state, applies the initial configure immediately and queues later ones. `qwaylandwindow.cpp:716–745` guards against duplicate queued applies and handles mid-paint. It acknowledges the selected serial and applies size without SDL's mandatory interactive frame-callback gate. `qwaylandwindow.cpp:491–521` synchronously notifies geometry → `qguiapplication.cpp:2857` → `qwidgetwindow.cpp:873–890` updates size, forwards resize and syncs the backing store. `qwidget.cpp:7258,7353` handles child geometry changes.
* **Paint:** `widgets/kernel/qwidgetrepaintmanager.cpp:331,709,976,1092` coalesces deferred updates, paints dirty content and flushes; `qwidget.cpp:9288` handles UpdateRequest. `qwaylandshmbackingstore.cpp:217,301–339,344–437` obtains a non-busy buffer or allocates one, can block when exhausted, and calls `safeCommit`. `qwaylandwindow.cpp:796–838` attaches, damages rectangles and commits. Observed `wl_shm_pool.create_buffer` and region damage. Qt does allocate on resize; the evidence does not support a claim that Qt never waits or never repaints fully.
* **Dialog:** `pages.cpp:293–295` → `widgets/dialogs/qfontdialog.cpp:364,392–401` → `qdialog.cpp:562–588` (`exec`, local event loop for the widget path). A separate 500×360 Wayland toplevel was observed. It still uses the platform configure/backing-store path.

### 3. Sati, custom SDL and Vulkan

* `examples/kde_showcase/main.odin:234–236,277–289` removes transparency, selects OnDemand, and calls next-window-frame → begin → draw main **or** dialog → end → dialog synchronization. `dialog_window.odin:52–79` gives the font window a modal parent, independent context and OnDemand scheduling. Both share the main loop. Color and question windows do not request resizability.
* `vendor/sdl3/sdl3__foreign.odin:12` statically links the bundled archive. The source reconstruction is SDL release-3.4.20 with both patches from `vendor/sdl3/rebuild.sh:44–46`. I rebuilt it separately and compared stripped archive members: 327/328 matched byte-for-byte, including Wayland window/events, core events and Vulkan (`key-objects.txt`). The one differing member, `SDL.c.o`, had identical `.text` and a different revision string (`SDL-version.diff`). The whole archive hash differs. System SDL 3.4.22 was not the tested SDL. `SDL/src/events/SDL_events.c:1550,1680` → `video/wayland/SDL_waylandevents.c:504,594` waits or pumps the Wayland queue. Motion is accumulated at `:774`, dispatched at `:1243,678`, buttons at `:976–1048` → `events/SDL_mouse.c:654–844,909–1031` → SDL event queue. Sati also creates a second pointer (`src/platform_wayland_linux.odin:686–724`); its motion callback is empty and it stores the press serial for external DnD. Two wire events are not two widget moves.
* `src/app.odin:1022–1073,1249–1283` drains events, evaluates deadlines and chooses one due window, preferring the oldest last frame. With no work it waits. Pending input is due now in OnDemand. Late sampling defaults on (`:521`): wait for the swapchain slot's GPU fence, poll **again**, then prepare input. This does not guarantee a free presentation image later.
* `src/platform.odin:3186–3250,3288–3313,3352–3380` routes by SDL window, blocks parent input while modal, scales pointer coordinates, requests capture and queues events. `src/input.odin:514` replaces consecutive moves only. `app.odin:1307–1392` refreshes viewport, routes input and computes hover. `input.odin:477,651–750,953,1288` uses published geometry, clips, scope and enabled state, stores press/capture owner and supplies the drag response. If viewport/density changed, `input_discard_pointer` (`:631`) removes queued pointer events and clears gestures. This is a separate risk during simultaneous resize and drag, not evidence of the cause of server-edge lag.
* `examples/kde_showcase/pages.odin:213–230` supplies `resize_target="plain-pane"`. `src/widgets.odin:2162–2255` computes anchor plus displacement and patches the earlier sibling's sizing **in the same build**. Views (`pages.odin:365,393`) and Layouts (`:549–552,576`) consume their previous width before the splitter and omit `resize_target`; their earlier pane cannot see that new value until another build. Inspector (`navigation_menu.odin:116–125`) consumes the width after the splitter. Slider and movable tabs use capture and previous bounds (`src/widgets_kde.odin:324–384,481–536`). Only Editors was timed as an in-client drag.
* `src/app.odin:1555–1605` → `src/ui.odin:1528–1580` solves layout, wraps text, prepares geometry and hit data. `app.odin:1655–1710` rechecks viewport and builds paint commands. `renderer_backend.odin:31` → `renderer/renderer_sdl3.odin:1504–1620,1876–1911` obtains pixel dimensions, replaces the exact-size offscreen texture and invalidates layer/tile reuse when size changes, collects commands, records compute, acquires a swapchain image, draws the scene and submits. A whole-frame hash hit at `:1449–1465` skips compute **but still presents**. After successful submission Sati publishes geometry, reconciles targets, checks hover again and applies output including the cursor (`platform.odin:2924–2944`). Publication precedes actual display.
* **Resize gate:** `SDL/src/video/wayland/SDL_waylandwindow.c:780–806,999,747–768` stores the latest serial. While resizing, it sets `pending_config_ack` and sends EXPOSED to cause forward progress. `surface_frame_done` (`:674–695,722`) applies the latest geometry, then acknowledges. `ConfigureWindowGeometry` (`:305,447–455`) emits size events; `events/SDL_windowevents.c:245–254` filters superseded events. Sati's generic window-event branch (`platform.odin:3236`) requests a frame even for EXPOSED; `app.odin:1196–1209` sets a two-frame budget, not an incrementing counter. Input itself retains a follow-up frame (`:1321–1323`). A new submission can therefore carry **the previous dimensions**. In `sati-resize-A.log`, configure 1022 at 18:14:04.862551 was followed by two commits, configure 1024, callback #70 at .870597 and ack at .870639. Removing the only progress commit would risk stalling the callback.
* **Presentation gate:** `app.odin:352,522,615,1212–1222` sets one allowed frame in flight. `renderer_backend.odin:34–50` leaves OnDemand at VSYNC. `SDL/src/gpu/vulkan/SDL_gpu_vulkan.c:86,9811–9820,10055–10105,10163–10220,10736,10858–10899` maps to FIFO, marks pixel-size changes for swapchain recreation, waits for the device on recreation, and uses a blocking image acquisition. The pre-input fence is not presentation feedback. Queue submit and present feed Mesa. Three new DMA-BUF images per recreated set were visible in protocol traces. The exact fraction of acquire time spent in device idle vs allocation vs waiting for an image was not isolated.

### 4. Compositor and display

`mesa/src/vulkan/wsi/wsi_common_wayland.c:3347,3490–3502,3573` attaches and commits through Wayland and sets/waits on FIFO barriers in FIFO mode. The barrier requests were present for Sati and absent for Qt and the mailbox experiment. `kwin/src/wayland/surface.cpp:280` → `transaction.cpp:46–58` checks prior transactions, fences and FIFO state. `scene/surfaceitem_wayland.cpp:42,119,287–305` tracks damage, delivers frame callbacks, associates presentation feedback and clears the barrier. **Frame callback and presentation are distinct events.**

`scene/opengl/texture.cpp:113–134,200,275` contains SHM and DMA-BUF import/upload paths. `core/renderloop.cpp:37–51,226,291` schedules the output; `compositor.cpp:859–1020` prepares layers and calls present. `backends/drm/drm_output.cpp:329–347` → pipeline/commit thread → `drm_commit.cpp:168–218` submits DRM_IOCTL_MODE_ATOMIC. KWin reported OpenGL ES on AMD Radeon 760M and atomic modesetting enabled. The connected eDP-1 is on card2, amdgpu.

In `linux-cachyos/drivers/gpu/drm/`, `drm_atomic_uapi.c:1615,1772` dispatches atomic state, AMD `amd/display/amdgpu_dm/amdgpu_dm.c:2145,5201` implements the commit tail, and `amd/display/dc/core/dc.c:6271,4880` handles plane/stream updates. Page-flip IRQ handling (`amdgpu_dm_irq.c:1815–1880`) sends or defers the vblank event; `amdgpu_dm_crtc.c:46–56` includes the cursor-only case. KWin `drm_gpu.cpp:587–623` converts timestamps to monotonic time → `drm_commit.cpp:225–243` → `core/renderbackend.cpp:113` → `wayland/presentationtime.cpp:67–97`. The measured endpoint is KWin's `wp_presentation.presented` timestamp (flags 7), not the client callback arrival time or light emitted by the panel.

### 5. XWayland is different

With Qt xcb and SDL x11 forced, Qt advertised `_NET_WM_SYNC_REQUEST` and a counter; Sati advertised neither. `kwin/src/x11window.cpp:3797–3820` can wait for sync and send a request before configuring Qt, or move/resize directly without sync. In the separate X run KWin recorded 168 Qt and 235 Sati geometry changes. Those are **not** counts of updated client buffers. Do not infer faster Sati paints from them.

For client motion `xserver/hw/xwayland/xwayland-input.c:700,792–836` translates Wayland input into X events. Qt `plugins/platforms/xcb/qxcbconnection.cpp:561–592,962,1085` and `qxcbwindow.cpp:1806,1918,2076` dispatch/compress events; `qxcbbackingstore.cpp:573,676,832–866` puts image data. SDL `video/x11/SDL_x11events.c:1162,1262,1682,1892` handles core input/configure, with XI2 paths also available. Mesa `wsi_common_x11.c:1825–1846,2235` uses X Present. XWayland `xwayland-screen.c:457–472`, `xwayland-window.c:2078` and `xwayland-present.c:946` cover damage/Present and Wayland submission. The exact XI2, SHM, copy/flip and synchronization branches were not traced per frame. Native SDL's xdg configure gate does not apply here.

## Which costs matter?

* In the detailed A trace during motion, Qt acknowledged 234 of 234 main configures, Sati 57 of 233. Sati had 171 FIFO barrier sets. B and A include `WAYLAND_DEBUG`, which increases overhead. C/D below omit it.
* Instrumented FIFO Editors, C/D: median pre-input fence wait 1.66/1.74 ms, UI plus layout/wrap/geometry/hit 0.17/0.18 ms, paint command build 0.03/0.03 ms, record/collect 0.16/0.15 ms, **same-size acquisition 4.75/4.75 ms**, final draw and submit 0.06/0.05 ms. The timing build's divider changed almost every refresh, but its content was already old. Mailbox reduced the same-size acquisition median to 0.02 ms. These are host intervals, not GPU execution times; medians should not be added as if they were a single frame.
* Main size-changing acquisition was about 0.9 ms median in C/D, including recreation. Same-size waits had a long tail (run D p95 13.84 ms main, 22.35 ms font). This explains why optimizing layout alone is a poor first target. The traces do not isolate individual Vulkan calls inside the acquisition interval.
* Controlled C main changes, identical probes: FIFO 56, FIFO with request budget one 86, mailbox 166, mailbox with budget one 166. Mailbox alone still leaves SDL's callback gate; width tracking is not identical to Qt. In C, mailbox submitted 520 main and 702 split buffers during the sample window; 468 split submissions skipped main compute. A global mailbox switch would waste work. A production experiment should combine latest-ready presentation where supported with explicit demand/coalescing, preserve callback progress, and verify animation, input release, idle use and other drivers.
* In the separate KWin-only run, the gap persists without feedback instrumentation. No native A trace detached a buffer during measured motion. Repeated old widths prove stepping; they do **not** prove a blank flash, stale tile, tearing or its cause. No optical recording, per-refresh pixel capture, GPU timestamps, per-IRQ trace, active cursor plane readout, or sensor/firmware timing was available. Physical scanout position and LCD response remain unknown. The exact import and kernel paths above are source paths, not per-frame kernel observations.

## LowLatency mode verification

The showcase and its dialogs now select `.LowLatency` with three allowed
frames in flight. This is the demand-driven SDL GPU mailbox path when the
driver supports mailbox. On bundled Linux SDL, a busy Vulkan image acquire
returns without waiting. Swapchain recreation during resize still goes
through SDL's device-idle path.

One native Wayland run of the same 240-sample drag produced 166 distinct
main-window widths (168 presentations) and 165 distinct font-dialog widths
(166 presentations). Median commit-to-presentation was 7.78 ms for the
main window and 14.35 ms for the dialog. A traced Editors drag produced
167 distinct divider positions (169 presentations), with a 9.59 ms median.
The font dialog could be canceled, reopened, and canceled again; the owner
regained focus both times. These are single-run measurements, separate from
the experiment above.

A debugger probe forced Vulkan to report busy on the first 56 acquire polls,
alternating `VK_NOT_READY` and `VK_TIMEOUT`. It observed a zero timeout at
each acquire, no SDL fence wait or blocking acquire call, successful
presentation after the simulated congestion, and an indefinite event wait
after the window settled. The local evidence directory contains
`low-latency.tsv`, `low-latency-split.tsv`, and `low-latency-backpressure.log`.

## Evidence and limits

[Local evidence directory](file:///home/mommy/.local/share/opencode/files/docs/sati-breeze-comparison/latency/): `lite.tsv` (C/D), `geometry.tsv` (E/X), `debug.tsv` (A/B), raw logs, per-presentation TSVs, build hashes, probes, event driver and analyzer. `shown` counts presentations in the window, `changes` counts transitions against the starting width or divider state, `gap_ms` is between changes, `commit_ms` starts immediately before marshalling commit. Pairs are median/p95. The probe requests feedback on each surface commit, tracks reused buffer IDs, carries the latest attachment across state-only commits, and excludes discarded feedback. Width is the attached buffer width at scale 1; it is not a pixel readback. `err_px` compares geometry displacement to the last emitted test sample at presentation, not to a camera image of the cursor. `match_ms` is an auxiliary nearest equal-width estimate for resize only; reversals can repeat values. It is not an event ID or physical input-to-photon latency.

Versions: Qt 6.12.1 `5af1a37e`, Breeze 6.8.4 `82a80257`, KWin 6.8.4 `0fc37802`, SDL 3.4.20 `f00dc919` plus the two vendor patches, libinput 1.32.0 `5cf833b5`, libevdev 1.14.0 `d9af2e45`, Wayland 1.26.0 `87cc8a87`, Mesa 26.3.2 `959338a3`, XWayland 24.1.15 `6423fffd`, CachyOS 7.3.8-1 `6cbeb8c5`. Version-matched upstream sources are not proof of identical distro build flags or patches. Sati base `6e4269ce` with local changes, Odin `dev-2026-12:709b1cf51`, bundled Linux static SDL. Tests used the original Qt executable and default Sati build, not a rewritten Qt benchmark.
