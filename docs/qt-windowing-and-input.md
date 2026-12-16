# Qt 6.12.1 Windowing & Input Architecture (Low-Level & High-Level)

Source-verified end-to-end map of how Qt 6.12.1 handles windowing, shell integration, event loops, pointer/keyboard/touch/gesture input, IME, cursors, clipboard, drag-and-drop, popups, focus, and modal dialogs — from the Wayland wire protocol up through `QWindowSystemInterface`, `QGuiApplication`, `QWidgetWindow`, and `QWidget`.

All source citations are verified against `/home/mommy/Projects/lib/qtbase/` (Qt 6.12.1). Runtime protocol bindings were verified with `WAYLAND_DEBUG=client` against `/home/mommy/Projects/qt-widget-showcase/build/qt-widget-showcase` on KWin 6.8.4.

Companion docs:
- [docs/qt-widgets-implementation.md](qt-widgets-implementation.md) — event loop timing, SHM buffer pool, udmabuf import, resize cadence.
- [docs/qt-rasterizer.md](qt-rasterizer.md) — `QRasterPaintEngine` span pipeline, strokers, clipping, blending, FreeType glyph blits.

---

## 1. End-to-End Architecture Overview

```
Compositor (KWin 6.8.4)
   │  Wayland Unix socket (wl_display fd)
   ▼
[Thread: WaylandEventThread (EmitToDispatch)]
   poll(wl_fd, pipe_fd) -> wl_display_read_events() -> emit needReadAndDispatch() [QueuedConnection]
   │  wakes main thread's GMainContext / eventfd
   ▼
[Main GUI Thread: QPAEventDispatcherGlib / QUnixEventDispatcherQPA]
   awake() / aboutToBlock() -> QWaylandDisplay::flushRequests()
     -> wl_display_dispatch_pending() + wl_display_flush() + wl_display_prepare_read()
   │  invokes libwayland listeners on QWaylandDisplay / QWaylandWindow / QWaylandXdgSurface / QWaylandInputDevice
   ▼
[QPA Backend: src/plugins/platforms/wayland/]
   Pointer frame accumulation -> flushFrameEvent() -> QWaylandWindow::handleMouse()
   Keyboard xkbcommon + compose + QTimer repeat -> QWaylandInputDevice::Keyboard::handleKey()
   XDG shell configure -> QWaylandWindow::applyConfigureWhenPossible() / resizeFromApplyConfigure()
   │  calls QWindowSystemInterface::handle*()
   ▼
[QWSI Queue: src/gui/kernel/qwindowsysteminterface.cpp]
   WindowSystemEventList (mutex-protected QList<WindowSystemEvent *>)
   Drained by GUserEventSource::dispatch -> QWindowSystemInterface::sendWindowSystemEvents()
   │  (SynchronousDelivery bypasses queue when on main thread)
   ▼
[QtGui Layer: QGuiApplicationPrivate -> QWindow]
   processWindowSystemEvent() -> processMouseEvent / processKeyEvent / processGeometryChangeEvent / ...
   Double-click synthesis, ShortcutOverride + QShortcutMap, modalWindowList blocking, popup forwarding
   │  QGuiApplication::sendSpontaneousEvent(QWindow *, QEvent *)
   ▼
[QtWidgets Layer: QWidgetWindow -> QApplicationPrivate -> QWidget]
   1 top-level QWidget == 1 QWidgetWindow (1 wl_surface); child widgets are "alien" (software hit-test)
   childAt() -> implicit grab (qt_button_down) / explicit grab (mouseGrabber) -> WA_Hover / Enter-Leave
   QApplication::notify() -> parent-chain propagation, Tab/Backtab focus, popup grab/dismiss/replay, QDialog::exec()
```

**Three separate Wayland event queues exist at runtime** (verified in `WAYLAND_DEBUG=client` and source):
1. **Default queue (`nullptr`)**: drained on the **main GUI thread** inside `QWaylandDisplay::flushRequests()`, fed by `WaylandEventThread` (`EmitToDispatch`). Handles all shell, input, output, seat, data-device, and text-input events (`qwaylanddisplay.cpp:569-575`).
2. **Frame callback queue (`m_frameEventQueue`)**: owned and dispatched directly by a second `EventThread` (`SelfDispatch`, `qwaylanddisplay.cpp:578-581`) so `wl_surface.frame` callbacks arrive even when the main thread is busy/blocked.
3. **Per-backingstore SHM queue (`QWaylandShmBackingStore::mEventQueue`)**: created per backing store (`qwaylandshmbackingstore.cpp:166`) for `wl_buffer.release` events, dispatched synchronously in `recreateBackBufferIfNeeded()` (`:411, 429`).

---

## 2. Low-Level Wayland Connection, Globals & Event Loop

### 2.1 Connection & Global Binding
- `QWaylandDisplay::QWaylandDisplay()` (`src/plugins/platforms/wayland/qwaylanddisplay.cpp:335-364`) calls `wl_display_connect(nullptr)` and `wl_display_get_registry(mDisplay)`.
- `QWaylandDisplay::initialize()` (`:409-426`) performs `forceRoundTrip()` (`wl_display_roundtrip`, `:963-966`) to collect initial globals, emits `connected()`, runs a second roundtrip if screens are still waiting for `wl_output.done` / `zxdg_output_v1.done`, and verifies the shell integration.
- `registry_global()` (`:670-864`) honors `QT_WAYLAND_DISABLED_INTERFACES` (`:674-677`) and binds core globals into `mGlobals` (`qwaylanddisplay_p.h:350-384`), then notifies registered listeners (`:858-863`).
- `QWaylandXdgShellIntegration` is loaded lazily via `QWaylandIntegration::initializeShellIntegration()` (`qwaylandintegration.cpp:429-459`; preference order: `xdg-shell`, `wl-shell`, `ivi-shell`, `qt-shell`) and binds `xdg_wm_base` (up to v6) plus shell companion globals in `QWaylandXdgShell::handleRegistryGlobal()` (`plugins/shellintegration/xdg-shell/qwaylandxdgshell.cpp:890-912`).

### 2.2 Runtime-Verified Globals Bound on KWin 6.8.4
Captured from `WAYLAND_DEBUG=client` on `qt-widget-showcase`:

| Global | Bound Version | Owner in Qt |
|---|---|---|
| `wl_compositor` | v6 | `QWaylandDisplay::mGlobals.compositor` (`qwaylanddisplay.cpp:681`) |
| `wl_subcompositor` | v1 | `QWaylandDisplay::mGlobals.subCompositor` (`:694`) |
| `wl_shm` | v2 | `QWaylandShm` (`:685`) |
| `wl_seat` | v10 (KWin advertises v11) | `QWaylandInputDevice` (`:687`, `qwaylandinputdevice.cpp:350`) |
| `wl_output` + `zxdg_output_manager_v1` | v4 / v3 | `QWaylandScreen` (`:679, 804`) |
| `wl_data_device_manager` | v3 | `QWaylandDataDeviceManager` (`:691`) |
| `zwp_primary_selection_device_manager_v1` | v1 | `QWaylandPrimarySelectionDeviceManagerV1` (`:708`) |
| `wp_fractional_scale_manager_v1` | v1 | `QWaylandFractionalScaleManager` (`:808`) |
| `wp_viewporter` | v1 | `QWaylandViewport` (`:812`) |
| `wp_cursor_shape_manager_v1` | v1 (KWin advertises v2) | `QWaylandCursorShape` (`:816`) |
| `zwp_pointer_gestures_v1` | v1 (KWin advertises v3) | `QWaylandPointerGestures` (`:705`) |
| `zwp_tablet_manager_v2` | v1 (KWin advertises v2) | `QWaylandTabletManagerV2` (`:699`) |
| `wp_pointer_warp_v1` | v1 | `QWaylandDisplay::mGlobals.pointerWarp` (`:842`) |
| `zwp_text_input_manager_v2` | v1 *(preferred over v3!)* | `QWaylandTextInputv2` (`:599-631, 759-777`) |
| `xdg_wm_base` | v6 | `QWaylandXdgShellIntegration` (`qwaylandxdgshellintegration.cpp:18`) |
| `zxdg_decoration_manager_v1` | v2 | `QWaylandXdgDecorationManagerV1` (`qwaylandxdgshell.cpp:894`) |
| `xdg_wm_dialog_v1` | v1 | `QWaylandXdgDialogWmV1` (`:905`) |
| `xdg_activation_v1` | v1 | `QWaylandXdgActivationV1` (`:897`) |
| `xdg_toplevel_icon_manager_v1` | v1 | `QWaylandXdgToplevelIconManagerV1` (`:908`) |
| `xdg_toplevel_drag_manager_v1` | v1 | `QWaylandDisplay::mGlobals.xdgToplevelDragManager` (`qwaylanddisplay.cpp:820`) |
| `zxdg_exporter_v2` | v1 | `QWaylandXdgExporterV2` (`qwaylandxdgshell.cpp:901`) |
| `wp_color_manager_v1` | v1 (KWin advertises v3) | `QWaylandColorManager` (`qwaylanddisplay.cpp:840`) |
| `xdg_session_manager_v1` | v1 | `QWaylandXdgSessionManagerV1` (`:847`) |
| `xdg_system_bell_v1` | v1 | `QWaylandDisplay::mGlobals.systemBell` (`:828`) |
| `org_kde_kwin_appmenu_manager` | v1 | `QWaylandAppMenuManager` (`:830`) |
| `wl_fixes` | v1 | `QWaylandDisplay::mFixes` (`:853`) |

### 2.3 `WaylandEventThread` & Dispatcher Handshake
- `EventThread` (`qwaylanddisplay.cpp:79-274`) avoids ever calling blocking `wl_display_read_events()` on the GUI thread:
  1. Main thread calls `QWaylandDisplay::flushRequests()` (`:559-562`) -> `EventThread::readAndDispatchEvents()` (`:120-157`), which loops `wl_display_dispatch_pending()` + `wl_display_flush()` + `wl_display_prepare_read()`. Once `prepare_read() == 0`, it sets `m_reading = true` and signals `m_cond.wakeOne()`.
  2. `m_eventThread` wakes from `m_cond.wait()`, blocks in `poll({m_fd, m_pipefd[0]}, 2, -1)` (`:191-192`), calls `wl_display_read_events()` on `POLLIN` (`:200-201`), sets `m_reading = false`, emits `needReadAndDispatch()` (`Qt::QueuedConnection` -> `flushRequests()`, `:571-572`), and sleeps on `m_cond` again.
  3. The queued meta-call invokes `QAbstractEventDispatcher::wakeUp()` on the main thread (`QPAEventDispatcherGlib` wakes `GMainContext` in `src/gui/platform/unix/qeventdispatcher_glib.cpp:23-41`; `QUnixEventDispatcherQPA` wakes its pipe/eventfd in `src/gui/platform/unix/qunixeventdispatcher.cpp:26-30`).
  4. `QWaylandIntegration::initialize()` (`qwaylandintegration.cpp:212-223`) also connects the dispatcher's `awake` and `aboutToBlock` signals to `flushRequests()`, guaranteeing all outbound Wayland requests are flushed before the GUI thread sleeps.

---

## 3. Low-Level Windowing, XDG Shell, Scaling & Decorations

### 3.1 `QWaylandWindow` Lifecycle & Surface Roles (`qwaylandwindow.cpp`)
- **Construction** (`qwaylandwindow.cpp:56-80`): creates `mSurface` (`QWaylandSurface`), `mFractionalScale` (if `fractionalScaleManager` + `PassThrough` rounding), and `mViewport` (if `viewporter && fractionalScaleManager`) in `initializeWlSurface()` (`:223-254`). Does **not** assign a shell role yet.
- **Showing** (`setVisible(true)`, `:644-665`): calls `setGeometry(windowGeometry())` -> `initWindow()` (`:107-216`) -> `updateExposure()` -> `mShellSurface->requestActivateOnShow()`.
  - `initWindow()` chooses a role:
    - `shouldCreateSubSurface()` (`:307-310`): true when `QPlatformWindow::parent() != nullptr` -> creates `QWaylandSubSurface` (`qwaylandsubsurface.cpp:15-52`), immediately set desynced (`set_desync()`).
    - `shouldCreateShellSurface()` (`:290-305`): creates `mShellSurface` via `QWaylandXdgShellIntegration::createShellSurface()`.
    - Sets title (truncated to 1265 UTF-16 chars to stay inside libwayland's 4096-byte wire buffer, `:432-456`), icon, `app_id` (`desktopFileName()` else reversed `organizationDomain` + executable `baseName()`, `:160-177`), decorations, scale/viewport, min/max size, and performs the initial bufferless `mSurface->commit()` (`:214-215`) to trigger the compositor's first `xdg_surface.configure`.
- **Hiding** (`setVisible(false)`, `:656-664`): marks unexposed, sends empty expose, calls `resetSurfaceRole()` (`:357-375`), attaches a null buffer (`mSurface->attach(nullptr, 0, 0)`), and commits.
- **Role changes**: Wayland forbids changing a `wl_surface`'s role; `setParent()` (`:407-425`) and `setWindowFlags()` when `Qt::Popup` changes (`:1064-1086`) tear down and recreate the entire `wl_surface` (`reset()` -> `initializeWlSurface()` -> `initWindow()`).

### 3.2 XDG Shell: Toplevels, Popups, Modality & Configure (`qwaylandxdgshell.cpp`)
- **Toplevel vs Popup** (`qwaylandxdgshellintegration.cpp:47-66`, `qwaylandxdgshell.cpp:342-360`):
  - `Qt::ToolTip` -> `xdg_popup` (non-grabbing, requires `transientParent`).
  - `Qt::Popup` -> `xdg_popup` + `xdg_popup.grab(seat, lastInputSerial)` (requires `transientParent` + `lastInputDevice`).
  - Everything else (`Window`, `Dialog`, `Tool`, `Sheet`, `Drawer`, `SplashScreen`) -> `xdg_toplevel`.
- **Transient parent & Modality**:
  - `guessTransientParent()` (`qwaylandwindow.cpp:1224-1243`) resolves `transientParent()` / `parent()` to the nearest shell surface; for `Qt::Popup`, enforces stacking on static `QWaylandWindow::mTopPopup` (`:126-138`) to obey xdg-shell's strict grabbing-popup chain rule.
  - `Toplevel` ctor calls `xdg_toplevel.set_parent(parent->m_toplevel)` (`qwaylandxdgshell.cpp:49-53`) and, if `window->modality() != Qt::NonModal && m_xdgDialogWm`, calls `xdg_wm_dialog_v1.get_xdg_dialog()` + `set_modal()` (`:56-59`).
- **Configure flow**:
  - `xdg_toplevel.configure(w, h, states)` (`:147-191`) and `configure_bounds(w, h)` (`:142-145`) stage `m_pending` (`size`, `bounds`, `states`, `suspended`, tiling).
  - `xdg_surface.configure(serial)` (`:571-582`) calls `applyConfigure()` immediately on first configure (`!m_configured`), or `m_window->applyConfigureWhenPossible()` (`qwaylandwindow.cpp:716-746`) thereafter.
  - `applyConfigure()` (`qwaylandxdgshell.cpp:438-456`) sends `ack_configure(serial)`, applies `Toplevel::applyConfigure()` (`:78-131` -> `resizeFromApplyConfigure()`) or `Popup::applyConfigure()` (`:292-301` -> `setGeometryFromApplyConfigure()`), updates `xdg_surface.set_window_geometry()` (`:468-475`), and calls `window()->updateExposure()`.
  - `mInResizeFromApplyConfigure` (`qwaylandwindow.cpp:573-610`) prevents `setGeometry()` from echoing configure updates back to the shell.
- **`xdg_positioner` & Repositioning** (`qwaylandxdgshell.cpp:782-869`, `:314-340`):
  - Computes anchor rect relative to parent, applies type-specific defaults (`Menu`/`ComboBox`: `Bottom|Left` -> `Bottom|Right`, `slide_x|flip_y|slide_y`; `SubMenu`: `Top|Right` -> `Bottom|Right`, `flip_x|slide_y`; `ToolTip`: `Bottom|Right` -> `Bottom|Right`, `flip_x|slide_x|flip_y|slide_y`), mirrors Left/Right for RTL when `parentControlGeometry().isValid()`, and supports `_q_waylandPopup*` dynamic properties. Does not call `set_reactive()`.
  - Repositioning (`xdg_popup.reposition(positioner, token)`) sets `m_waitingForReposition = true` (blocking exposure) until `xdg_popup.repositioned(token)` matches.
- **Popup dismissal cascade**:
  - `xdg_popup.popup_done()` (`:331-334`) posts `QWindowSystemInterface::handleCloseEvent()`.
  - `resetSurfaceRole()` (`qwaylandwindow.cpp:357-375`) calls `closeChildPopups()` (`:1913-1918`) in LIFO order (`takeLast()`) so child `xdg_popup`s are always destroyed before their parent, and unwinds `mTopPopup`.
- **Interactive move & resize** (`qwaylandwindow.cpp:1842-1860`, `qwaylandxdgshell.cpp:375-392`):
  - `startSystemMove()` -> `xdg_toplevel.move(seat, seat->serial())` + `seat->handleEndDrag()`.
  - `startSystemResize(edges)` -> `xdg_toplevel.resize(seat, seat->serial(), convertToResizeEdges(edges))` + `seat->handleEndDrag()`.

### 3.3 HiDPI, Fractional Scale & Viewporter (`qwaylandwindow.cpp`, `qwaylandfractionalscale.cpp`, `qwaylandviewport.cpp`)
- **Scale priority** (`updateScale()`, `qwaylandwindow.cpp:1524-1543`):
  1. `wp_fractional_scale_v1.preferred_scale(scale)` -> `scale / 120.0` (only when `highDpiScaleFactorRoundingPolicy() == PassThrough`).
  2. `wl_surface.preferred_buffer_scale(scale)` (`wl_surface` v6+).
  3. `QWaylandScreen::scale()` fallback.
- **Buffer & surface sizing**:
  - When `wp_viewporter` + `wp_fractional_scale_manager_v1` are present, Qt does **not** call `wl_surface.set_buffer_scale`; instead `updateViewport()` (`:567-571`) calls `wp_viewport.set_destination(logicalW, logicalH)`. Otherwise it calls `set_buffer_scale(ceil(scale))` (v3+).
  - Backing buffer size is `qRound((logicalSize + clientSideMargins) * scale)` (`qwaylandshmbackingstore.cpp:415-416`).
  - Damage on `wl_surface` v4+ scales rects by `scale()` with `.toAlignedRect()` and calls `wl_surface.damage_buffer()` (`qwaylandwindow.cpp:781-790, 822-834`).

### 3.4 Server-Side vs Client-Side Decorations
- `Toplevel` creates `zxdg_toplevel_decoration_v1` (unless `Qt::FramelessWindowHint`) and requests `mode_server_side` (`qwaylandxdgshell.cpp:43-46, 198-213`).
- `wantsDecorations()` (`:133-140`) returns `false` while SSD is configured or pending (or fullscreen). Only if the compositor configures `mode_client_side` (or lacks `zxdg_decoration_manager_v1`) does `createDecoration()` (`qwaylandwindow.cpp:1093-1201`) load a CSD plugin (e.g. `bradient`, `adwaita`).
- Coordinate offset: `clientSideMargins()` is empty for SSD; for CSD, `QWaylandWindow::mapFromWlSurface()` (`:964-968`) subtracts `clientSideMargins().topLeft()` to convert `wl_surface` coords to Qt content coords.

### 3.5 Window Activation Coalescing (`qwaylanddisplay.cpp:1002-1105`)
- Keyboard focus (`wl_keyboard.enter`/`leave`) drives `handleKeyboardFocusChanged()` -> `handleWindowActivated()`/`handleWindowDeactivated()` (falling back to `XDG_TOPLEVEL_STATE_ACTIVATED` when no keyboard exists, `qwaylandxdgshell.cpp:80-86`).
- Activation changes issue `wl_display_sync(mDisplay)` (`requestWaylandSync()`, `qwaylanddisplay.cpp:1098-1105`) so rapid deactivate+activate pairs across windows coalesce into a single `QWindowSystemInterface::handleFocusWindowChanged(activeWindow, Qt::ActiveWindowFocusReason)` when the sync callback returns (`:1076-1086`).

---

## 4. Low-Level Wayland Input, Keyboard, Cursors, IME, Clipboard & DND

### 4.1 Seat & Pointer (`qwaylandinputdevice.cpp`)
- `wl_seat` (bound up to v10, `:350-351`) creates per-seat `mDataDevice`, `mPrimarySelectionDevice`, `mTextInput`, `mTabletSeat`, and dynamically creates `Pointer`, `Keyboard`, `Touch`, plus `zwp_pointer_gestures_v1` (pinch/swipe) on `seat_capabilities()` (`:404-450`).
- **Frame batching (`Pointer::FrameData mFrameData`, `qwaylandinputdevice_p.h:375-388`)**:
  - `pointer_enter`, `pointer_leave`, `pointer_motion`, `pointer_button` store a single pending `QWaylandPointerEvent` via `setFrameEvent()` (`qwaylandinputdevice.cpp:1076-1087`). A differing event type within one frame flushes the prior event immediately; same-type events coalesce.
  - `pointer_axis`, `axis_source`, `axis_stop`, `axis_discrete` (`* 120`), `axis_value120`, `axis_relative_direction` accumulate into `mFrameData.{delta, delta120, axisSource, *Inverted}` (`:931-1066`).
  - `pointer_frame()` (`:960-968`) optionally defers via a 0 ms `delayTimer` if `Qt::AA_CompressHighFrequencyEvents` is set and inter-frame time `< 100 µs` (`:75-95`), then calls `flushFrameEvent()` (`:1211-1234`), which dispatches the pending pointer event followed by `flushScrollEvent()` (`:1142-1209`, emitting `ScrollBegin`/`ScrollUpdate`/`ScrollEnd` for `axis_source_finger`, transposing deltas when `Qt::AltModifier` is held, and preserving sub-pixel remainder in `mScrollDeltaRemainder`).
- **Button codes & Serials**:
  - Linux `0x110..0x11f` (`BTN_LEFT`..`ExtraButton13`) map to `Qt::MouseButton` (`:841-859`).
  - `QWaylandInputDevice::mSerial` is updated on `pointer_enter`, `pointer_button`, `keyboard_key`, `touch_down`, and gesture begin/end. `Pointer::mEnterSerial` is set on `pointer_enter` and cleared on `pointer_leave` (used for `set_cursor`, `set_shape`, `warp_pointer`). `mQDisplay->setLastInputDevice(seat, serial, surface)` is updated on `pointer_button` press, `keyboard_key` press, `touch_down`, and initial `pointer_enter` (used for `xdg_popup.grab`, `xdg_toplevel.move`/`resize`, and `wl_data_device.start_drag`).
- **Coordinates**: `wl_fixed_to_double` yields `mSurfacePos` (surface-local logical coords); `mGlobalPos = ww->mapToGlobalF(mSurfacePos)`. `QWaylandWindow::handleMouse()` (`qwaylandwindow.cpp:1245-1293, 1439-1501`) strips `clientSideMargins()` when CSD is active and calls `QWindowSystemInterface::handleEnterEvent` / `handleLeaveEvent` / `handleMouseEvent` / `handleWheelEvent`.
- **Touch & Gestures**: `Touch` (`qwaylandinputdevice.cpp:1485-1653`) batches `mPendingTouchPoints` until `touch_frame()` -> `QWindowSystemInterface::handleTouchEvent()`, preserving non-released points as `Stationary`. `QWaylandPointerGestureSwipe`/`Pinch` (`qwaylandpointergestures.cpp`) emit `BeginNativeGesture`, `PanNativeGesture`, `RotateNativeGesture`, `ZoomNativeGesture`, `EndNativeGesture`.

### 4.2 Keyboard, XKB, Compose & Repeat (`qwaylandinputdevice.cpp`, `qwaylandinputcontext.cpp`)
- **Keymap** (`keyboard_keymap()`, `qwaylandinputdevice.cpp:1241-1284`): `mmap`s the compositor's fd (`PROT_READ, MAP_PRIVATE`), compiles with `xkb_keymap_new_from_buffer(..., strnlen(map_str, size), XKB_KEYMAP_FORMAT_TEXT_V1, 0)`, verifies a Latin layout (`QXkbCommon::verifyHasLatinLayout`), creates `mXkbState`. Falls back to `evdev`/`pc105`/`us` if needed (`:119-142`).
- **Modifiers** (`keyboard_modifiers()`, `:1458-1477`): calls `xkb_state_update_mask(depressed, latched, locked, 0, 0, group)` and caches `mNativeModifiers = depressed | latched | locked`.
- **Key translation** (`keyboard_key()`, `:1375-1444`):
  - `code = key + 8` (evdev -> XKB keycode).
  - `sym = xkb_state_key_get_one_sym(mXkbState, code)`.
  - `modifiers = QXkbCommon::modifiers(mXkbState, sym)`, `qtkey = QXkbCommon::keysymToQtKey(...)`, `text = QXkbCommon::lookupString(mXkbState, code)`.
  - Supports `wl_keyboard` v10 `WL_KEYBOARD_KEY_STATE_REPEATED` (`:1409-1419`) when `mRepeatRate == 0` (client repeat disabled).
- **Compose / Dead keys** (`handleKey()`, `:1335-1373` -> `QWaylandInputContext::filterEvent()`, `qwaylandinputcontext.cpp:202-279`): feeds `nativeVirtualKey()` (`xkb_keysym_t`) into `xkb_compose_state_feed()` (loaded from `LC_CTYPE` locale). Consumes `COMPOSING` dead keys and emits `QInputMethodEvent::setCommitString()` on `COMPOSED`. Otherwise dispatches `QWindowSystemInterface::handleExtendedKeyEvent()` (plus `handleContextMenuEvent` on `Qt::Key_Menu`).
- **Client-side repeat**: `QTimer mRepeatTimer` (`qwaylandinputdevice_p.h:266-276`), configured by `keyboard_repeat_info(rate, delay)` (`:1479-1483`, default 25 Hz / 400 ms). Starts on `PRESSED` if `xkb_keymap_key_repeats && mRepeatRate > 0`; each timeout emits `KeyRelease` + `KeyPress` (`autorepeat = true`) with live `modifiers()` (`:101-115`). Stops on release of `mRepeatKey.code`, `keyboard_leave`, or surface destruction (`:1332, 1423-1456`). *(Note: on KWin 6.8.4, the trace showed `repeat_info(0, 600)`, meaning KWin drives repeat via `wl_keyboard` v10 `REPEATED` or repeat is off.)*

### 4.3 Cursors (`qwaylandcursor.cpp`, `qwaylandinputdevice.cpp:240-308`)
`Pointer::updateCursor()` requires `mEnterSerial != 0` and resolves in strict priority order:
1. `Qt::BlankCursor` -> `wl_pointer.set_cursor(mEnterSerial, nullptr, 0, 0)`.
2. `Qt::BitmapCursor` -> `QWaylandShmBuffer` attached to `CursorSurface` (`qwaylandcursorsurface_p.h:35-61`).
3. `wp_cursor_shape_device_v1` -> `set_shape(mEnterSerial, mappedShape)` (`qwaylandcursor.cpp:225-285`) — **used on KWin 6.8.4**, zero client cursor buffers needed for standard shapes.
4. `wl_cursor_theme` fallback -> loads XCursor theme at `cursorSize * idealCursorScale()`, attaches buffer to `CursorSurface`, and paces animated cursors by requiring **both** `mCursor.frameTimer` (frame duration) and a `wl_surface.frame` callback (`qwaylandinputdevice.cpp:297-332`).
- `QWaylandCursor::setPos()` uses `wp_pointer_warp_v1::warp_pointer()` (`qwaylandcursor.cpp:359-378`).

### 4.4 Text Input / IME (`qwaylanddisplay.cpp:599-631`, `qwaylandtextinputv3.cpp`, `qwaylandinputcontext.cpp`)
- **Protocol preference order** (`checkTextInputProtocol()`, `qwaylanddisplay.cpp:599-631`, overridable via `QT_WAYLAND_TEXT_INPUT_PROTOCOL`):
  1. `qt_text_input_method_manager_v1`
  2. `zwp_text_input_manager_v2` *(chosen on KWin 6.8.4 even though KWin also advertises v3)*
  3. `zwp_text_input_manager_v3`
  4. `zwp_text_input_manager_v1`
- **`QWaylandTextInputv3`** (`qwaylandtextinputv3.cpp`): tracks `m_enteredSurface`, `m_focusedSurface`, and `m_enabledSurface`; double-buffers `preedit_string`, `preedit_hint` (v2), `commit_string`, and `delete_surrounding_text` until `done(serial)` (`:188-325`), which converts UTF-8 byte offsets to UTF-16 indices and synchronously sends `QInputMethodEvent` to `QGuiApplication::focusObject()`. Outbound `updateState()` sends `set_cursor_rectangle` (mapped via `inputItemTransform` + `clientSideMargins`), `set_surrounding_text` (clipped to 4000 UTF-8 bytes), `set_content_type`, and `commit()`.

### 4.5 Clipboard, Primary Selection & Drag-and-Drop
- **Clipboard** (`qwaylandclipboard.cpp`, `qwaylanddatadevice.cpp`, `qwaylanddataoffer.cpp`, `qwaylanddatasource.cpp`):
  - Own selection returns `m_clientClipboard[mode]` directly (no pipe).
  - External selection (`wl_data_device.selection`) is read lazily via `QWaylandMimeData::readData()` (`qwaylanddataoffer.cpp:250-291`): creates a pipe (`qt_safe_pipe`), calls `wl_data_offer.receive(mime, pipefd[1])` + `wl_display_flush()`, and runs a **synchronous blocking `poll()` loop** (1 s per-read timeout, 4096-byte reads until EOF — **no nested event loop**).
  - Outgoing `data_source_send(mime, fd)` writes in `PIPE_BUF` chunks via `QWaylandPipeWriteHelper::safeWriteWithTimeout()` (`shared/qwaylandpipewritehelper.cpp:10-48`, `poll(POLLOUT)` with 5 s total deadline) then `close(fd)`.
  - Primary selection (`zwp_primary_selection_v1`, `qwaylandprimaryselectionv1.cpp`) mirrors `wl_data_device` identically for `QClipboard::Selection`.
- **Drag-and-Drop** (`qwaylanddnd.cpp`, `qwaylanddatadevice.cpp:87-299`):
  - Outgoing `QWaylandDrag` inherits `QBasicDrag`, which runs a **nested `QEventLoop`** inside `QBasicDrag::drag()`. `startDrag()` calls `wl_data_device.start_drag(source, lastInputSurface, iconSurface, lastInputSerial)` (supporting `xdg_toplevel_drag_v1` for tab/window tear-off, `:151-168`). `finishDrag()` injects a synthetic `Qt::Key_Escape` to exit `QBasicDrag`'s loop (`qwaylanddnd.cpp:99-106`), and `endDrag()` releases stuck pointer buttons/touch points.
  - Incoming `data_device_enter` / `motion` / `drop` / `leave` call `QWindowSystemInterface::handleDrag()` / `handleDrop()`, negotiate actions via `wl_data_offer.set_actions` + `accept(enterSerial, mime)` (or null mime to reject), and call `wl_data_offer.finish()` on accepted external drops (`qwaylanddatadevice.cpp:186-299, 345-355`).

---

## 5. High-Level Event Queue: `QWindowSystemInterface` -> `QGuiApplicationPrivate`

### 5.1 `windowSystemEventQueue` (`src/gui/kernel/qwindowsysteminterface.cpp`)
- **Storage**: `QWindowSystemInterfacePrivate::windowSystemEventQueue` (`qwindowsysteminterface_p.h:456-512`), a mutex-protected `QList<WindowSystemEvent *>`.
- **Event classes**: Events carry a `UserInputEvent = 0x100` bitmask (`qwindowsysteminterface_p.h:38-74`) so `sendWindowSystemEvents(QEventLoop::ExcludeUserInputEvents)` can skip user input while still delivering geometry/expose/focus events.
- **Delivery modes** (`qwindowsysteminterface.cpp:78-140`):
  - `AsynchronousDelivery` (default): heap-allocates `WindowSystemEvent`, appends to queue, calls `qt_qpa_core_dispatcher()->wakeUp()`.
  - `SynchronousDelivery`: on main thread, stack-allocates and calls `QGuiApplicationPrivate::processWindowSystemEvent()` immediately; off main thread, queues + blocks on `flushWindowSystemEvents()` (`QWaitCondition`).
- **No QWSI-level coalescing**: `WindowSystemEventList::append()` does **not** compress `MouseEvent`, `GeometryChangeEvent`, or `ExposeEvent`. (Coalescing happens either earlier in Wayland `Pointer::setFrameEvent()` / `mEventCompression`, or later for posted `QEvent`s in `QApplicationPrivate::compressEvent()` at `src/widgets/kernel/qapplication.cpp:787-820`, which compresses `UpdateRequest`, `UpdateLater`, `LayoutRequest`, `Resize`, `Move`, `LanguageChange`.)
- **Draining**: `QPAEventDispatcherGlib`'s `GUserEventSource` (`src/gui/platform/unix/qeventdispatcher_glib.cpp:35-41`) or `QUnixEventDispatcherQPA::processEvents()` (`qunixeventdispatcher.cpp:26-30`) calls `QWindowSystemInterface::sendWindowSystemEvents(flags)` (`qwindowsysteminterface.cpp:1095-1125`).

### 5.2 `QGuiApplicationPrivate::processWindowSystemEvent()` (`src/gui/kernel/qguiapplication.cpp:2222-2352`)
Key transformations before events reach `QWindow`:
- **`processMouseEvent()`** (`:2366-2563`):
  - Splits press/release at a new position into a preceding `MouseMove` + the press/release (`:2393-2403`). Drops no-op `MouseMove` (`!positionChanged`, `:2404-2410`).
  - Tracks global `mouse_buttons`, `modifier_buttons`, and double-click detection (`timestampDelta < mouseDoubleClickInterval` and movement `<= mouseDoubleClickDistance`). On double-click, flags the `MouseButtonPress` with `setDoubleClick(&ev, true)` (`:2508-2511`) and follows it with a separate `QEvent::MouseButtonDblClick` (`:2546-2555`).
  - Drops events when `window->d_func()->blockedByModalWindow && !activePopup` (`:2484-2487`).
  - Forwards events to `activePopup` via `QWindowPrivate::forwardToPopup()` (`src/gui/kernel/qwindow.cpp:2511-2553`) if a popup is active on another window.
- **`processKeyEvent()`** (`:2600-2644`):
  - On `KeyPress` (non-macOS), calls `QWindowSystemInterface::handleShortcutEvent()` (`qwindowsysteminterface.cpp:427-468`), which synchronously dispatches `QEvent::ShortcutOverride` first; if not accepted, runs `QShortcutMap::tryShortcut()` (`src/gui/kernel/qshortcutmap.cpp:287-318`) and consumes the key on `ExactMatch`.
  - Forwards to `activePopup` if open, drops if `blockedByModalWindow`, else delivers spontaneously to `window`.
- **`processFocusWindowEvent()`** (`:2688-2761`): sends `FocusAboutToChange` -> updates `focus_window` -> `FocusOut` (old) -> `FocusIn` (new) -> `notifyActiveWindowChange()` -> updates `focusObject()` -> emits `focusWindowChanged` & `activeChanged`.
- **`processGeometryChangeEvent()`** (`:2857-2907`): suppresses no-op geometry changes, sends `QResizeEvent` and/or `QMoveEvent`.
- **`processExposeEvent()`** (`:3460-3539`): flushes any pending `QResizeEvent` before first expose, sets `exposed`, and sends `QExposeEvent` / synthesized `QPaintEvent`.
- **Modal window stack (`modalWindowList`)** (`:865-1001`, triggered by `QWindowPrivate::setVisible()` at `qwindow.cpp:410-423`):
  - `showModalWindow()` prepends to `modalWindowList`, synthesizes `Leave` if `currentMouseWindow` becomes blocked, and sets `blockedByModalWindow = true` + sends `QEvent::WindowBlocked` to all blocked windows (`ApplicationModal` blocks all non-descendants; `WindowModal` blocks windows sharing a transient ancestor chain; `ToolTip`/`Popup` are exempt).

---

## 6. High-Level Widget Dispatch: `QWidgetWindow` -> `QApplicationPrivate` -> `QWidget`

### 6.1 Top-Level `QWidgetWindow` vs Alien Child Widgets (`qwidget.cpp`)
- Every top-level `QWidget` (`isWindow() == true`) creates a `QWidgetWindow` (a `QWindow` subclass) inside `QWidgetPrivate::create()` -> `createTLSysExtra()` (`src/widgets/kernel/qwidget.cpp:1226-1335, 1389-1419`), which maps 1:1 to a `QWaylandWindow` (`wl_surface`).
- All ordinary child `QWidget`s are **alien widgets** (`QApplicationPrivate::isAlien()`, `src/widgets/kernel/qapplication.cpp:341-344`): they have **no** `QWindow` and **no** `wl_surface`. They paint onto their top-level's backing store and receive pointer events via software hit-testing (`childAt()`). Only setting `Qt::WA_NativeWindow` (`qwidget.cpp:11480-11495`) creates a child `QWidgetWindow` (and hence a `wl_subsurface`).

### 6.2 Pointer Hit-Testing, Grabs, Hover & Propagation (`qwidgetwindow.cpp`, `qapplication.cpp`)
- **Hit-testing**: `QWidgetWindow::handleMouseEvent()` (`src/widgets/kernel/qwidgetwindow.cpp:668-672`) resolves the deepest child under the cursor via `m_widget->childAt()` -> `childAtRecursiveHelper()` (`qwidget.cpp:10477-10512`, reverse z-order, skipping hidden/windows/`WA_TransparentForMouseEvents`, testing `rect` + `mask`).
- **Implicit & explicit grabs**:
  - Initial `MouseButtonPress` (`buttons == button`) records global `qt_button_down` (`qwidgetwindow.cpp:27, 674-676`).
  - `QApplicationPrivate::pickMouseReceiver()` (`qapplication.cpp:2262-2290`) picks: explicit `QWidget::mouseGrabber()` -> `qt_button_down` (if not modal-blocked) -> `alienWidget` -> `candidate`. Moves-with-buttons or releases without `buttonDown` or `mouseGrabber` are dropped.
  - `QWidgetWindow` suppresses the second `MouseButtonPress` when `isDoubleClick(event)` is true (`:688-699`) so widgets receive `MouseButtonDblClick` instead.
- **Alien Enter/Leave & `WA_Hover`**:
  - `QApplicationPrivate::sendMouseEvent()` (`qapplication.cpp:2295-2387`) clears `qt_button_down` on final button release and calls `dispatchEnterLeave()` (`:2044-2179`) when the hovered alien widget changes (or after release if pointer left during drag).
  - `dispatchEnterLeave()` finds the lowest common ancestor, sends `Leave` (+ `HoverLeave` for `WA_Hover`) bottom-up, then `Enter` (+ `HoverEnter` for `WA_Hover`) top-down, and updates the cursor (`:2065-2178`).
  - `QApplication::notify()` (`:2711-2793`) gives click focus, propagates mouse events up `parentWidget()` until accepted/`isWindow()`/`WA_NoMousePropagation` (dropping unpressed `MouseMove` for widgets without `mouseTracking`), and runs a second upward pass sending `QEvent::HoverMove` to every `WA_Hover` ancestor.
- **Wheel**: `QWidgetWindow::handleWheelEvent()` (`qwidgetwindow.cpp:931-960`) redirects to `activePopupWidget` or hit-tests `childAt()`; `QApplication::notify()` (`qapplication.cpp:2795-2887`) pins `wheel_widget` across `ScrollBegin..ScrollEnd` phases and propagates up `parentWidget()` until accepted.

### 6.3 Popups (`qapplication.cpp:3300-3382`, `qwidgetwindow.cpp:523-660`)
- `openPopup(popup)` pushes onto `QGuiApplicationPrivate::popup_list`; on the first popup, `grabForPopup()` steals mouse/keyboard grabs and shifts focus with `Qt::PopupFocusReason`.
- While `activePopupWidget()` is non-null, `QWidgetWindow::handleMouseEvent()` redirects all mouse events to it. Clicking outside `popup->rect()` triggers default `QWidget::mousePressEvent()` (`qwidget.cpp:9525-9540`), which closes nested popups above it and calls `close()`.
- `closePopup(popup)` sets `replayMousePress = true` if the cursor is outside and `!WA_NoMouseReplay`; if the platform supports `ReplayMousePressOutsidePopup`, `QWidgetWindow::handleMouseEvent()` (`:606-637`) finds `widgetAt(globalPos)`, raises its window, and posts a spontaneous `QMouseEvent` to replay the click. Pressing `Esc` closes the popup (`qwidget.cpp:9655-9666`).

### 6.4 Keyboard, Focus Chain & Modal Dialogs
- **Key receiver priority** (`QWidgetWindow::handleKeyEvent()`, `qwidgetwindow.cpp:727-740`): `keyboardGrabber()` -> `activePopupWidget->focusWidget() ?: activePopupWidget` -> `m_widget->focusWidget() ?: m_widget`.
- **Propagation & Tab chain**: `QApplication::notify()` (`qapplication.cpp:2647-2710`) propagates `ShortcutOverride`, `KeyPress`, and `KeyRelease` up `parentWidget()` until accepted or `isWindow()`. `QWidget::event()` (`qwidget.cpp:9010-9032`) intercepts `Tab` / `Shift+Tab` / `Backtab` (without Ctrl/Alt) before `keyPressEvent()` and calls `focusNextPrevChild(next)` -> `QApplicationPrivate::focusNextPrevChild_helper()`. Default `QWidget::keyPressEvent()` calls `event->ignore()` so unhandled keys bubble up.
- **Modal dialogs (`QDialog::exec()`, `src/widgets/dialogs/qdialog.cpp:562-602`)**: sets `Qt::WA_ShowModal`, calls `show()` (which registers the dialog in `QGuiApplicationPrivate::modalWindowList` and calls `xdg_wm_dialog_v1.set_modal()`), and spins a nested `QEventLoop::exec(QEventLoop::DialogExec)` until `QDialog::done()` hides the dialog. Blocked windows are filtered at **both** `QGuiApplicationPrivate` (`blockedByModalWindow`) and `QWidgetWindow` (`qt_try_modal()`, `qapplication.cpp:2227-2252`).

---

## 7. Scope & Unverified Items

- **Verified directly from Qt 6.12.1 source**: All classes, call chains, state machines, and file:line references above (`src/plugins/platforms/wayland/`, `src/gui/kernel/`, `src/gui/platform/unix/`, `src/widgets/kernel/`, `src/widgets/dialogs/`).
- **Verified at runtime on KWin 6.8.4**: Exact startup `WAYLAND_DEBUG=client` protocol bindings, queue separation, SSD negotiation, `wp_fractional_scale_v1` + `wp_viewporter`, `wp_cursor_shape_device_v1`, `zwp_text_input_v2`, and `wl_data_device` / `zwp_primary_selection_v1` selection offers.
- **Not runtime-traced in this pass**: Live DND session (`wl_data_device.start_drag`), live IME preedit/commit exchange under an active input method (Fcitx5/IBus), `zwp_tablet_v2` stylus events, and X11/XCB (`src/plugins/platforms/xcb/`), Windows, and macOS QPA backends.
