# How Qt Widgets actually renders a resize and a splitter drag

This document answers one question: what does the original Qt showcase do, from
`wl_pointer.motion` to the pixels KWin scans out, and why is it faster than Sati
at the same jobs? It is a source and runtime reading of Qt 6.12.1 (commit
`5af1a37e31a869cd6eb8a73d82e2c71a450e6634`), Breeze 6.8.4 and KWin 6.8.4, not a
proposal. Recommendations are collected at the end and kept separate from
observations.

Paths are relative to `~/Projects/lib/qtbase/src` unless stated otherwise.
Measurements come from `qt-deep/probe.cpp` (LD_PRELOAD shim) against the
unmodified showcase binary; raw logs are in
`~/.local/share/opencode/files/docs/sati-breeze-comparison/latency/qt-deep/`.

## 1. What the process actually runs

Verified at runtime by intercepting `QBackingStore::beginPaint`:

| Item | Value |
| --- | --- |
| Platform | `wayland` |
| Platform window | `QtWaylandClient::QWaylandShmWindow` |
| Event dispatcher | `QPAEventDispatcherGlib` |
| Style | `Breeze::Style` (from `breeze6.so`) |
| Paint engine | `QRasterPaintEngine` |
| Paint device | `QImage` 1010x690, stride 4096, format 4 (`Format_RGB32`) |
| Memory | `/memfd:wayland-shm (deleted)`, `mmap(MAP_SHARED)` |
| Buffer protocol | `wl_shm`, one `wl_shm_pool` per buffer |
| Threads doing paint/commit | one GUI thread (same tid for every beginPaint, flush and commit) |

So the baseline is not "Qt with SDL": it is a software rasterizer writing into a
shared memory file that the compositor imports. No GPU context, no swapchain, no
fence, no SDL.

## 2. Threads and event flow

Qt Wayland runs three threads, none of which is a render thread.

1. **WaylandEventThread** (`plugins/platforms/wayland/qwaylanddisplay.cpp:79-140`).
   Polls `wl_display_get_fd()`, calls `wl_display_read_events()`, and in
   `EmitToDispatch` mode emits `needReadAndDispatch` instead of dispatching.
   That signal is connected with `Qt::QueuedConnection` to
   `QWaylandDisplay::flushRequests` (`qwaylanddisplay.cpp:567-575`).
2. **GUI thread**. `flushRequests()` calls `readAndDispatchEvents()`, which runs
   `wl_display_dispatch_queue_pending()` (`qwaylanddisplay.cpp:545-562`). This is
   non-blocking: the event thread has already completed `wl_display_read_events()`
   and only the queued callbacks remain, so they run here, on the GUI thread, with
   no syscall.
3. **Frame queue thread** (`qwaylanddisplay.cpp:577-581`). A second
   `wl_event_queue` for `wl_surface.frame` callbacks, dispatched in
   `SelfDispatch` mode on its own thread. `QWaylandWindow::handleFrameCallback`
   then re-posts to the window's thread with `Qt::QueuedConnection`
   (`qwaylandwindow.cpp:855-888`).

The blocking `poll()` lives off-thread, so the GUI thread never sleeps inside
Wayland while it has work; but every input callback, configure and paint still
executes on the GUI thread, in one loop iteration. The extra hop is a wakeup, not
a queue with latency.

The GUI dispatcher is GLib-based: `QPAEventDispatcherGlib` owns a custom
`GSource` (`GUserEventSource`) whose dispatch function calls
`QWindowSystemInterface::sendWindowSystemEvents()`
(`gui/platform/unix/qeventdispatcher_glib.cpp:33-40`). Platform input is queued
as window-system events (`DefaultDelivery` resolves to
`AsynchronousDelivery`, `gui/kernel/qwindowsysteminterface.cpp:78-135`) and
delivered at that point of the same iteration.

## 3. Input to widget

```
wl_pointer.motion
  -> QWaylandPointer (GUI thread, inside dispatch_pending)
  -> QWindowSystemInterface::handleMouseEvent        (queued)
  -> sendWindowSystemEvents                          (GUserEventSource)
  -> QGuiApplicationPrivate::processMouseEvent
  -> QWidgetWindow::handleMouseEvent
  -> QApplicationPrivate::sendMouseEvent             (widget under cursor)
```

No frame callback appears in this path.

Qt can coalesce pointer frames, but only bursts whose `wl_pointer.frame` arrives
less than 100 us after the previous one
(`QWaylandEventCompressionPrivate::compressEvent`,
`plugins/platforms/wayland/qwaylandinputdevice.cpp:75-95`), and only while
`Qt::AA_CompressHighFrequencyEvents` is set, which the Wayland integration does
by default (`qwaylandintegration.cpp:92`). The rejected frame is delivered by a
0 ms timer with the newest pending state (`pointer_frame()`, :960-966).

In the measured drags this path never ran. The splitter run received 243
`wl_pointer.motion` events at a 5.00 ms median interval (minimum 4.48 ms; the
replay tool injects at 200 Hz, above the 144 Hz refresh), and **zero** frames
were rejected. Every frame was delivered: 483 `QEvent::MouseMove` deliveries,
one per frame in each of the two widget windows involved (241
`QSplitterHandle`, 240 `Breeze::SplitterProxy`, and 2 plain `QWidget` for the
initial positioning), followed by 500 paints in the same run, two per motion.

An interactive resize is not an input path at all. The whole drag delivered
exactly **one** `wl_pointer.motion` to the client: KWin grabs the pointer for the
resize, and the client is driven only by `xdg_toplevel.configure` (section 7).
There is nothing for the compression to coalesce.

Separately, *posted* events are compressed
(`QApplicationPrivate::compressEvent`, `widgets/kernel/qapplication.cpp:787-837`):
`Resize`, `Move`, `UpdateRequest`, `UpdateLater`, `LayoutRequest`. A burst of
resizes collapses to the newest size; a burst of update requests collapses to one
paint. Both mechanisms keep the newest state and discard superseded state; neither
introduces a delay before processing the latest input.

For the splitter specifically, Breeze adds a proxy widget
(`breeze/kstyle/breezesplitterproxy.cpp:140-330`). It is a `2 * splitterProxyWidth`
square that follows the cursor, shows itself when the cursor enters the 5 px
handle, takes the handle's cursor shape, and on press grabs the mouse and shrinks
itself to 1x1. Press/move/release are re-sent to the real `QSplitterHandle` as
synthetic `QMouseEvent`s with mapped global positions. That is why the grab
survives leaving the 5 px strip and why Sati's hit area and grab behaviour differ
even when the handle is drawn identically.

`QSplitterHandle::mouseMoveEvent` (`widgets/widgets/qsplitter.cpp:255-266`)
computes `pos = pick(mapFromGlobal(global)) - mouseOffset` and, with opaque resize
enabled (default), calls `QSplitter::moveSplitter` immediately. `moveSplitter`
(`qsplitter.cpp:1396-1448`) clamps both sides, sets every visible pane's geometry
and emits `splitterMoved`. No timer, no throttle, no pending-position state.

## 4. Scheduling the repaint

```
QWidget::setGeometry / child resize / style change
  -> QWidgetPrivate::update
  -> QWidgetRepaintManager::markDirty                    (qwidgetrepaintmanager.cpp:168)
  -> sendUpdateRequest(widget, UpdateLater)              (:331)
  -> QCoreApplication::postEvent(widget, UpdateRequest, Qt::LowEventPriority)
  -> (event loop drains all input first)
  -> QWidget::event(UpdateRequest) -> syncBackingStore()  (qwidget.cpp:9288)
  -> QWidgetRepaintManager::sync -> paintAndFlush()       (:709)
```

Three properties matter:

* **Low priority.** The paint is a posted low-priority event. Everything already
  queued (input, layout requests, timers of normal priority) runs first. So a
  paint never delays input, and input that arrives during a paint is handled
  before the next paint.
* **Compressed.** Repeated `update()` calls produce at most one posted
  `UpdateRequest` per widget, and the paint reads the *current* geometry. There is
  no queue of stale frames to work through.
* **Not vsync-gated.** Widget painting never waits for `wl_surface.frame`. In the
  measured splitter drag, 499 paints landed in 3.43 s (146/s on a 144 Hz output)
  and 243 of the gaps between consecutive paints were under 2 ms — two paints
  inside a single 6.94 ms refresh period, repeatedly. The paint rate is set by
  the input and update events, not by the display.

On a size change, `paintAndFlush` deliberately repaints everything: if
`store->size() != tlw->data->crect.size()` it sets `dirty` to the whole window and
resets all child dirty widgets (`qwidgetrepaintmanager.cpp:718-740`). It does not
try to be clever about which child areas moved. That is a deliberate trade: one
predictable full repaint instead of a layout-dependent invalidation puzzle.

## 5. Painting

`paintAndFlush` calls `store->beginPaint(region)`, walks the widget tree
(`QWidgetPrivate::drawWidget` / `sendPaintEvent` / `paintSiblingsRecursive`,
`qwidget.cpp:5472-5660,5741-5780`), then `endPaint()` and `store->flush(region, window, offset)`.

The paint device is a `QImage` over the mmap'd memfd, so `QPainter` instantiates
`QRasterPaintEngine` and writes bytes directly into the shared buffer. Text goes
through the glyph cache: `QRasterPaintEngine::drawTextItem`
(`gui/painting/qpaintengine_raster.cpp:3085-3115`) calls `drawCachedGlyphs` when
`shouldDrawCachedGlyphs` accepts the transform, otherwise it rasterizes the path
per glyph. No GPU, no texture upload per glyph.

The rasterizer itself — geometry to spans, span blending, clipping, glyphs,
images, and what must match bit for bit — is mapped in `qt-rasterizer.md`.

Measured paint cost (beginPaint start to endPaint end, same thread):

| Run | Paints | Dirty area (median) | Rects | Paint median | beginPaint median |
| --- | --- | --- | --- | --- | --- |
| Window resize, main window 1010x690 | 243 | 738 300 px | 1 | 2.42 ms | 0.09 ms |
| Font dialog resize 500x360 | 388 | 189 360 px | 1 | 1.02 ms | 0.04 ms |
| Splitter drag, fixed size | 499 | 180 069 px | 3 | 0.29 ms | 0.00 ms |

A full 1010x690 window repaint is ~2.4 ms of CPU, about 287 Mpx/s including
Breeze's gradients and text. A splitter drag only touches the strip that moved,
so it costs 0.29 ms. Both are far below a 6.9 ms frame at 144 Hz.

## 6. The SHM buffer pool

`QWaylandShmBuffer` (`plugins/platforms/wayland/qwaylandshmbackingstore.cpp:62-130`):

* stride is `align(width * 4, 256)`, pool size is `align(stride * height, page)`.
  The comment states the reason: page alignment lets the compositor import the
  buffer as a **udmabuf**, and 256-byte stride is what common GPUs can read, so
  the compositor can sample the client's memory directly instead of copying it.
* `memfd_create("wayland-shm", MFD_CLOEXEC | MFD_ALLOW_SEALING)` with
  `F_SEAL_SHRINK | F_SEAL_SEAL`, then `mmap(MAP_SHARED)`, then a `QImage`
  wrapper, then one `wl_shm_pool` and one `wl_buffer` per buffer.
* KWin's matching path is `BufferTextureOpenGL::attach`
  (`kwin/src/scene/opengl/texture.cpp:127-140`): it first tries
  `importBufferAsImage` (udmabuf), and only falls back to
  `updateShmTexture` (a CPU-side `GLTexture::upload`) if that fails. With Qt's
  alignment this fast path is what actually runs; the runtime A/B is in section
  12.

`getBuffer()` (:344-407) is the whole scheduling policy:

* keep at most 5 buffers;
* prune buffers unused for more than 50 frames, except front and back;
* prune any buffer whose size or device pixel ratio no longer matches;
* pick the **youngest non-busy** buffer;
* allocate a new one if all are busy and fewer than 5 exist;
* return null only when all 5 are busy.

Measured: `getBuffer()` never returned null in any of the three runs, so the
pool never limited the paint rate. The wait loop is the only caller of
`wl_display_dispatch_queue` on this path (`:427-439`), and an `LD_PRELOAD`
wrapper around that symbol recorded **zero** calls between the first and the
last paint of the splitter (499 paints, 4 allocations), resize (243 paints, 475
allocations) and font (388 paints, 483 allocations) runs. The only four calls per
run happened before the first paint, while the display was being initialized, and
each returned in 0.0-0.6 ms. Normal painting therefore drains the
`wl_display_dispatch_queue_pending` at the top of
`recreateBackBufferIfNeeded` (`:409`) and finds a free buffer immediately. The
large allocation counts in the resize and font runs are the size-pruning rule
working, not exhaustion: every new width invalidates the old pool.

`updateDirtyStates` (:203-215) keeps a per-buffer dirty region: painting the back
buffer removes that region from it and adds it to every other buffer.
`finalizeBackBuffer` then copies the still-missing regions from the front buffer
with `CompositionMode_Source`, so a partial repaint of a reused buffer is still a
complete image.

`flush` (:301-343) finalizes, makes the back buffer the front buffer, and calls
`QWaylandWindow::safeCommit` -> `commit` (`qwaylandwindow.cpp:793-838`), which
emits `damage_buffer` for the region (surface version >= 4), attaches and commits.

There are no fences and no acquire. Correctness comes from `wl_buffer.busy`: a
buffer is only written again after `wl_buffer.release`. The client is allowed to
be up to five frames ahead of the compositor, and the compositor is free to skip
intermediate commits. Measured consequence: the splitter run did 499 paints with
4 buffer allocations in total; the resize run did 243 paints with 475
allocations, because every new size invalidates the pool (mismatched sizes are
pruned) and it has to refill.

## 7. The resize path

```
xdg_toplevel.configure(w, h)
  -> QWaylandXdgSurface::applyConfigure
  -> QWaylandWindow::resizeFromApplyConfigure          (qwaylandwindow.cpp:599-612)
  -> setGeometry (guarded by mInResizeFromApplyConfigure)
  -> QPlatformWindow::setGeometry -> QWindow geometry change
  -> QWidgetWindow resize -> QWidget::setGeometry
  -> layout activation -> child Resize events -> update()
  -> (same event loop iteration) full repaint + commit
```

The guard exists so that applying the compositor's size does not echo a
`set_window_size` back. Nothing waits for `wl_surface.frame`, nothing waits for a
buffer release, and nothing defers the acknowledgement until the next presented
frame.

Measured during an interactive resize drag: 273 `xdg_surface.ack_configure`
calls at a 5.00 ms median interval (minimum 1.56 ms) produced 243 paints across
61 distinct sizes. During the entire drag the client received one
`wl_pointer.motion`: KWin owns the pointer for the interactive resize, so the
client never sees the drag itself, only the resulting configure events. Qt
replied to almost every configure with a full-window repaint and commit. The 30
configures without a paint are bursts of two or more that arrived in one loop
iteration and were compressed into a single `Resize` event by
`QApplicationPrivate::compressEvent` (section 3). Each size step also prunes the
whole SHM pool, which is why this run allocated 475 buffers for 243 paints while
the splitter run allocated 4 for 499. There is no evidence of a per-refresh gate:
the splitter run painted twice inside one 6.94 ms refresh period, repeatedly.

## 8. What frame callbacks are actually for

`QWaylandWindow::handleUpdate` (`qwaylandwindow.cpp:1791-1815`) requests
`wl_surface.frame` after a commit, on the separate frame queue. The callback:

* clears the pending-update state and, **if an update request is pending**,
  delivers it (`doHandleFrameCallback`, :876-891);
* unblocks `waitForFrameSync()`;
* feeds `QWindowPrivate::lastComposeTime`.

`QWaylandWindow::requestUpdate` (:1762-1786) returns immediately while a frame
callback is outstanding, so `QWindow::requestUpdate()` (the Qt Quick / animation
path) is paced to the compositor. `QPlatformWindow::requestUpdate`
(`gui/kernel/qplatformwindow.cpp:784-810`) uses a timer of 5 ms scaled by
`refreshRate / 60`, i.e. ~2.08 ms at 144 Hz.

QWidget painting does not go through `QWindow::requestUpdate()`. It goes through
the low-priority posted `UpdateRequest` described in section 4. The only place
widgets consult the frame clock is `sendUpdateRequest`
(`qwidgetrepaintmanager.cpp:338-354`), and only for render-to-texture widgets, to
avoid "compositing and waiting for vsync each and every time".

That distinction is the single most important finding: **Qt's interactivity does
not come from a better frame clock; it comes from not having one on the input and
geometry path.**

## 9. Why it is responsive

1. **Produce ahead, newest wins.** Five SHM buffers let the client commit every
   state change without waiting for the compositor. KWin samples the newest
   committed buffer at its own frame time, so intermediate frames are skipped
   rather than queued.
2. **No acquire, no fence, no present wait.** The only possible block is
   `getBuffer()` returning null with all five buffers busy, and that never
   happened: zero blocking dispatches in the 1,130 measured paints (sections 6
   and 12.2).
3. **Paint is cheap enough to be unconditional.** 2.4 ms for a full 1010x690
   window means "repaint everything on resize" is viable, and 0.29 ms for a
   splitter strip means steady-state partial updates are nearly free.
4. **Input has priority over painting.** Low-priority, compressed `UpdateRequest`
   means the app always processes the newest input first and paints once with the
   newest geometry. There is no backlog of stale frames.
5. **Geometry is applied immediately.** A configure is turned into widget
   geometry and a paint in the same loop iteration; it is not gated on a frame
   callback or a buffer release.
6. **The compositor reads client memory directly.** Page-aligned pools and
   256-byte stride make the udmabuf path available, and that is the path the
   measured runs took (section 12.1): KWin never mapped the client's buffers, so
   "SHM" did not imply a CPU copy on the compositor side.

## 10. What Sati does differently, in the same terms

From `docs/kde-showcase-latency.md` (measured, not re-derived here):

| Stage | Qt | Sati (FIFO) |
| --- | --- | --- |
| Main window presented width changes | 166 / 166 | 55 / 56 |
| Font dialog presented width changes | 167 / 165 | 47 / 48 |
| Divider commit-to-presentation | 9.24 / 7.27 ms | 26.46 / 25.41 ms |
| Same-size image acquisition | none | 4.75 ms median |
| UI + layout + geometry | not isolated | 0.17-0.18 ms |
| Paint | 2.4 ms, CPU raster, full window | 0.03 ms command build; GPU work later |

Sati's UI and geometry work is already fast. The loss is in the presentation
contract: a blocking acquire, a fence wait, a FIFO queue, a swapchain recreated
on resize, and configure acknowledgement tied to `surface_frame_done`. Those are
exactly the mechanisms Qt does not have.

## 11. What is worth reusing

These are options for a rewrite, not instructions:

* **A small buffer ring with newest-free selection and no producer-side wait.**
  In Vulkan terms: do not use FIFO for the interactive path, do not block in
  `vkAcquireNextImageKHR`, and keep 3-5 images so a commit never waits. The
  measured mailbox experiment (166/166 changes, 6.87-7.48 ms commit-to-present)
  already showed this is the dominant factor.
* **Per-image dirty regions plus front-buffer repair.** Qt's
  `updateDirtyStates` / `finalizeBackBuffer` pair is a complete, small design for
  "partial repaint into a reused buffer".
* **Apply configure immediately.** Geometry should never wait for a frame
  callback or a buffer release. `allowsIndependentThreadedRendering()` returning
  false only while a configure is pending is the whole guard Qt needs.
* **Input priority over painting.** Process all queued input, coalesce updates,
  then paint once with the final geometry. Never let a paint delay the next input
  event.
* **Consider CPU raster for the widget layer.** Qt gets a full Breeze window in
  2.4 ms. That removes fences, acquire semantics and swapchain recreation from
  the interactive path entirely, and it makes pixel-exact parity with Qt's own
  rasterization achievable by construction rather than by matching a GPU
  rasterizer. `qt-rasterizer.md` maps the algorithms and the exact-pixel
  contract. It is a real option now that the goal is parity, not throughput.
* **If Vulkan stays:** reuse images across resizes (Sati recreates the
  swapchain), never block in acquire, and treat a submitted frame as replaceable
  until presentation.

Do **not** copy: the 5-buffer cap as a hard constant, the full-window repaint
policy for large canvases, or SHM for content that is genuinely GPU-composed
(large images, video). Those are Qt's answers to Qt's problem.

## 12. The three open questions, measured

### 12.1 KWin imports the buffer as a udmabuf, not as a CPU upload

The environment allows it: `/dev/udmabuf` is `crw-rw---- root:kvm` with an ACL
granting this user `rw`, and a test program that allocates exactly like Qt
(stride 4096, pool size 2,826,240 = page-aligned, memfd sealed) receives a
dma-buf with the same size from `UDMABUF_CREATE`.

The compositor creates one for every SHM buffer it receives:
`ShmClientBuffer`'s constructor calls
`GpuManager::self()->createUdmabuf(&m_shmAttributes)`
(`kwin/src/wayland/shmclientbuffer.cpp:199`), independently of whether the
buffer is later imported. That was observed at runtime, with
`UDMABUF_CREATE` reporting exactly the showcase's pool size (2,826,240 bytes).

The import decision was isolated by running the unmodified showcase against a
nested KWin of the same 6.8.4 build on the same GPU, with a breakpoint on
`KWin::GraphicsBufferView::GraphicsBufferView` - the CPU mapping that only
`loadShmTexture` / `updateShmTexture` need:

| run | paints | `importBufferAsImage` | CPU mappings |
| --- | --- | --- | --- |
| default | 14 | 13 | **0** |
| `KWIN_DISABLE_UDMABUF_IMPORT=1` | 14 | 13 | **13** |

With the fast path enabled the client's pixels never got copied into KWin's
address space; with the import disabled every attachment took the
`updateShmTexture` fallback. `importBufferAsImage` is still called in the second
run, but its udmabuf branch is skipped
(`kwin/src/opengl/egldisplay.cpp:438-440`). The device is an AMD Radeon 760M
(RADV, OpenGL ES 3.2), so the Nvidia/i915 exceptions in the same expression do
not apply.

The running session's KWin could not be instrumented: `/usr/bin/kwin_wayland`
carries `cap_sys_nice=ep`, which makes the process non-dumpable, and
`ptrace_scope` is 1, so `/proc/<pid>/fd` and `/proc/<pid>/maps` are refused;
`LD_PRELOAD` is ignored for a capability-bearing binary; a copy without the
capability aborts at startup because KWin's built-in QPA platform plugin fails
to load.
The numbers above are from a nested instance of the same build, which exercises
the same `ShmClientBuffer` / `BufferTextureOpenGL` code against the same
render device.

### 12.2 `getBuffer()` never returned null

Zero blocking dispatches between the first and the last paint in the splitter,
resize and font runs (section 6). The entire drag ran without the client ever
waiting for a buffer release. The four `wl_display_dispatch_queue` calls that a
run does make all happen before the first paint and last 0.0-0.6 ms.

### 12.3 No pointer frame was compressed

The splitter run delivered 243 `wl_pointer.motion` events at a 5.00 ms median
interval, the minimum gap was 4.48 ms, and the 100 us compression threshold was
therefore never met: 0 of 243 frames were dropped. Each frame produced one
`MouseMove` in each of the two widget windows involved and two paints, 500
paints in total. The resize run delivered a single motion event for the whole
drag; its 273 configures produced 243 paints. Details in section 3.

### 12.4 Still unmeasured

* GPU-side cost of sampling the imported buffer, and the cost of the fallback
  upload when the import is unavailable.
* The physical input-to-photon interval, as opposed to the client-side
  commit-to-present timestamps used in `docs/kde-showcase-latency.md`.
* The exact split of the 2.42 ms full-window paint between Breeze control
  painting, text and composition. Only the total is measured.
* XWayland's per-frame XI2 / SHM / copy / flip branches.

## 13. Reproduce

```
cd ~/.local/share/opencode/files/docs/sati-breeze-comparison/latency/qt-deep
g++ -O2 -fPIC -shared probe.cpp -o probe.so \
    $(pkg-config --cflags --libs Qt6Widgets wayland-client) \
    -I/usr/include/qt6/QtGui/6.12.1/QtGui -I/usr/include/qt6/QtGui/6.12.1 \
    -I/usr/include/qt6/QtCore/6.12.1 -I/usr/include/qt6/QtCore/6.12.1/QtCore -ldl
APPS=qt python3 run.py native resize split font
```

`run.py` drives the real desktop through `/dev/uinput` (`./absolute`), runs the
unmodified showcase with `LD_PRELOAD=probe.so`, and writes
`qt-<test>-native.log`. The statistics in this document are `BEGIN`/`END`/`FLUSH`
deltas and `BEGIN` area/rect fields from those logs.

The input counts come from the same replay with a probe that also logs
`QEvent::MouseMove` on each widget window, plus `WAYLAND_DEBUG=client`:

```
g++ -O2 -fPIC -shared probe4.cpp -o probe4.so \
    $(pkg-config --cflags --libs Qt6Widgets wayland-client) \
    -I/usr/include/qt6/QtGui/6.12.1/QtGui -I/usr/include/qt6/QtGui/6.12.1 \
    -I/usr/include/qt6/QtCore/6.12.1 -I/usr/include/qt6/QtCore/6.12.1/QtCore -ldl
sed 's#/probe.so#/probe4.so#' run.py > run4.py
WAYLAND_DEBUG=client APPS=qt python3 run4.py wd split    # -> qt-split-wd.log
```

The compositor side is measured by running a nested KWin under GDB and driving an
unmodified client into it:

```
python3 shm2run.py   # breakpoints on importBufferAsImage and GraphicsBufferView
python3 gdbudm.py    # catch syscall ioctl, filter UDMABUF_CREATE
```

`shm2run.py` runs the client twice, with and without
`KWIN_DISABLE_UDMABUF_IMPORT=1`, and counts the CPU-mapping hits in each case.
`gdbudm.py` uses the same nested session with `udm2.gdb`, which prints the
`memfd`, `offset` and `size` of every `UDMABUF_CREATE` (request value
`0x40187542`).
