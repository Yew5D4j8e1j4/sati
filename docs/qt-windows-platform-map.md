# Qt 6 Windows Platform System Map & Sati Parity Gap List

Grounded in line-by-line reading of Qt 6 (`Documents/lib/qtbase/src/plugins/platforms/windows/`, `corelib/kernel/qeventdispatcher_win.cpp`, `gui/platform/windows/qwindowsguieventdispatcher.cpp`, `gui/text/windows/`) compared against Sati's current Windows backend (`src/platform/win32_windows.odin`, `src/platform/win32_extra_windows.odin`, `src/platform/presenter_windows.odin`, `src/platform/dnd_windows.odin`, `src/app_windows.odin`, `src/portal_windows.odin`, `src/font_cpu_windows.odin`, `src/font_fallback_windows.odin`, `src/font_colr_windows.odin`).

---

## 1. Subsystem-by-Subsystem System Map (Qt 6 vs Sati)

### 1.1 Event Loop, Wakeup & Modal-Loop Re-Entry
- **Qt (`qeventdispatcher_win.cpp`, `qwindowsguieventdispatcher.cpp`)**:
  - Hidden `HWND_MESSAGE` internal window (`:239-300`) receiving `WM_QT_SENDPOSTEDEVENTS` (`WM_USER+1`).
  - `processEvents()` (`:479-573`): drains `PeekMessage(..., PM_REMOVE)` -> zero-timeout `MsgWaitForMultipleObjectsEx(0, NULL, 0, QS_ALLINPUT, MWMO_ALERTABLE)` -> blocks in `MsgWaitForMultipleObjectsEx(0, NULL, INFINITE, QS_ALLINPUT, MWMO_ALERTABLE | MWMO_INPUTAVAILABLE)`.
  - `wakeUp()` (`:839-847`): atomic coalesce -> `PostMessage(internalHwnd, WM_QT_SENDPOSTEDEVENTS)`.
  - **Foreign/modal loop re-entry** (`:191-226`): inside OS modal loops (resize, move, menu), `qt_internal_proc` catches `WM_QT_SENDPOSTEDEVENTS` and either delivers immediately or arms `SetTimer(internalHwnd, SendPostedEventsTimerId, USER_TIMER_MINIMUM)` to keep queued events pumping.
  - **Synchronous resize/paint flush** (`qwindowswindow.cpp:2455, 2579`): `WM_SIZE` and `WM_PAINT` call `QWindowSystemInterface::flushWindowSystemEvents(ExcludeUserInputEvents)` synchronously inside `WndProc`.
- **Sati current**:
  - Manual-reset `CreateEventW` + `MsgWaitForMultipleObjectsEx(1, &wake, wait_ms, QS_ALLINPUT, MWMO_INPUTAVAILABLE)` + `PeekMessageW` drain.
  - Synchronous `modal_frame_hook` (`run_modal_frame_once`) invoked on `WM_SIZE`, `WM_PAINT` (during `in_size_move`), and `WM_DPICHANGED`.
- **Gaps to add**:
  1. `MWMO_ALERTABLE` flag on `MsgWaitForMultipleObjectsEx` (so APCs don't starve).
  2. `WM_ENTERSIZEMOVE` / `WM_EXITSIZEMOVE` exit button-release sync (`qwindowscontext.cpp:1261-1290`: synthesize missing mouse-button releases after titlebar/sizegrip drags).
  3. Zero-CPU / `WM_QUIT` clean handling when `PostQuitMessage` is received from external tools.

---

### 1.2 Windowing, Framing, DPI, Modality, Popups & State Transitions
- **Qt (`qwindowswindow.cpp`, `qwindowscontext.cpp`, `qwindowswindowclassdescription.cpp`)**:
  - Class style: `CS_DBLCLKS` always (`:67`); `CS_DROPSHADOW` + `CS_SAVEBITS` for `Popup`/`ToolTip`/`Tool` (`:73-82`); `hCursor = nullptr` so `DefWindowProc` preserves client `SetCursor` while drawing NC resize cursors.
  - `WS_CLIPSIBLINGS | WS_CLIPCHILDREN` on all windows (`qwindowswindow.cpp:812`).
  - **Framing & resize jitter**:
    - `WM_WINDOWPOSCHANGING` (`:2985-2986`): adds **`SWP_NOCOPYBITS`** on resize (not plain move) to eliminate Windows' bit-blitting resize jitter!
    - `WM_NCCALCSIZE` (`qwindowscontext.cpp:1348-1385`, `qwindowswindow.cpp:1174-1214`): captures exact `fullFrameMargins`, handles `FramelessWindowHint` (`*result = 0`), subtracts Win10/11 invisible resize border (`SM_CXSIZEFRAME + SM_CXPADDEDBORDER`).
    - `WM_NCACTIVATE` (`:3540-3550`): returns `TRUE` for frameless windows so Windows never draws a ghost titlebar (`QTBUG-127116`).
    - `WM_GETMINMAXINFO` (`:3332-3355`): for frameless `WS_POPUP` windows, sets `ptMaxPosition`/`ptMaxSize` to `MonitorFromWindow` `rcWork` so maximizing doesn't cover the taskbar (`QTBUG-129791`).
    - Borderless maximize fix in `WM_SIZE` (`:2339-2369`).
  - **DPI (`WM_GETDPISCALEDSIZE`, `WM_DPICHANGED`, `WM_DPICHANGED_AFTERPARENT`)** (`:2120-2218`):
    - PMv2 awareness (`SetProcessDpiAwarenessContext`), tracks `savedDpi`, handles `WM_GETDPISCALEDSIZE` for smooth cross-monitor drag scaling, recreates icons on DPI change, scales `restoreGeometry`.
  - **Modality** (`:2940-2949`, `qwindowscontext.cpp:1105-1110, 1199-1205`):
    - Disables parent via `WS_DISABLED`, releases capture, flashes modal window (`FlashWindowEx`) on `WM_ACTIVATE` of blocked parent, redirects `WM_SETFOCUS` to modal window, clears `GWL_HWNDPARENT` before parent destruction (`:1710-1717`).
  - **Popups & Tooltips** (`:792-855, 1871-1879, 2031-2036`, `qwindowscontext.cpp:1096-1118`):
    - `Popup`: `WS_POPUP`, `WS_EX_TOOLWINDOW`, `HWND_TOPMOST`, `CS_DROPSHADOW | CS_SAVEBITS`, `SW_SHOWNOACTIVATE` (except parentless tray popup -> `SetForegroundWindow`), returns `MA_NOACTIVATE` on `WM_MOUSEACTIVATE`/`WM_POINTERACTIVATE` when non-focusable.
    - Hiding popup calls `ShowWindow(SW_HIDE)` (not `SWP_NOACTIVATE`) so Windows re-activates underlying window cleanly.
  - **Fullscreen**: emulated via saving `m_savedStyle` + `m_savedFrameGeometry`, switching to `WS_POPUP`, sizing to `rcMonitor`, and restoring on exit (`:2790-2918`).
- **Sati current**:
  - Has `CS_DBLCLKS`, PMv2 DPI, `WM_DPICHANGED`, `WM_GETMINMAXINFO`, `WM_ERASEBKGND = 1`, modal parent `EnableWindow` disable/re-enable, popup work-area clamping.
- **Gaps to add**:
  1. **`SWP_NOCOPYBITS` in `WM_WINDOWPOSCHANGING`** during resize (eliminates GDI resize jitter — huge visual win!).
  2. **`WM_GETDPISCALEDSIZE`** handling for smooth cross-monitor DPI dragging.
  3. **`WM_NCACTIVATE` returning `TRUE`** for borderless windows + **`WM_GETMINMAXINFO` work-area max bounds** for borderless maximize (`QTBUG-129791`).
  4. **`WS_CLIPSIBLINGS | WS_CLIPCHILDREN`** on created windows, and `CS_DROPSHADOW | CS_SAVEBITS` class variant for `Popup`/`Tooltip`.
  5. **`WM_MOUSEACTIVATE` returning `MA_NOACTIVATE`** for `Tooltip` / non-activating `Popup`, plus click-outside / activation-loss popup dismissal.
  6. **Modal focus redirection & flash**: `WM_ACTIVATE` / `WM_SETFOCUS` on a modal-blocked parent should redirect focus to the modal child and call `FlashWindowEx`.
  7. **Fullscreen state transition** (`Window_State_Action` / `set_window_state` fullscreen save/restore of style & `rcMonitor`).
  8. **Display wake recovery**: `PBT_POWERSETTINGCHANGE` (`GUID_MONITOR_POWER_ON`) invalidating visible windows (`qwindowscontext.cpp:270-317`).

---

### 1.3 Backing Store & Presentation
- **Qt (`qwindowsbackingstore.cpp`, `qwindowswindow.cpp:2552-2583`)**:
  - Single `QWindowsNativeImage` (`CreateDIBSection`, 32-bit top-down premultiplied).
  - `WM_ERASEBKGND` returns `1`; invisible `WS_EX_LAYERED` `WM_PAINT` guard (`QTBUG-75455`); `GetUpdateRect` guard.
  - Opaque: `GetDC` (with `SetLayout(dc, 0)` for RTL) -> `BitBlt(SRCCOPY)` -> ignore `ERROR_INVALID_HANDLE` after lock screen (`QTBUG-35926`) -> `ReleaseDC`.
  - Transparent frameless: `UpdateLayeredWindowIndirect` (`ULW_ALPHA`, `AC_SRC_ALPHA`, dirty rect).
  - Layered windows never receive `WM_PAINT`: synthesize full expose on `setVisible(true)` and restore/maximize (`qwindowswindow.cpp:1866, 2676-2691`).
  - Shrink synthesize expose (`QTBUG-32121`, `:2444-2449`).
  - VSync pacing via `QDxgiVSyncService` (`:4109-4153`).
- **Sati current**:
  - Single 32-bit top-down `CreateDIBSection`, `BitBlt(SRCCOPY)` damage rects, `UpdateLayeredWindowIndirect(ULW_ALPHA)` for transparent windows, `WM_ERASEBKGND = 1`, `GetUpdateRect` guard, shrink-expose synthesis, edge-color fallback for manual-loop resize.
- **Gaps to add**:
  1. Invisible layered window `WM_PAINT` guard (`QTBUG-75455`) + synthesized expose when a layered window is shown/restored.
  2. Real runtime test of a transparent `WS_EX_LAYERED` popup (`UpdateLayeredWindowIndirect` pixel check).
  3. Optional DXGI VSync pacing (or D3D11/Vulkan GPU presenter behind `Surface_Presenter` later).

---

### 1.4 Keyboard & Key Mapping
- **Qt (`qwindowskeymapper.cpp`)**:
  - Full 256-entry `KeyTbl`, `GetKeyboardState` + `ToUnicode` across all 8 `{Shift, Ctrl, Alt}` combinations (`updatePossibleKeyCodes`, `:656-735`), cached per layout, reset on `WM_INPUTLANGCHANGE` (`:604-630`).
  - **Dead-key handling** (`:721-732`, `:853-856`): peeks `WM_DEADCHAR`, restores Windows driver dead-key buffer after `ToUnicode` probes.
  - **AltGr detection** (`isAltGr`, `:908-926`): collapses Windows' synthetic `LCtrl + RAlt` (`WM_KEYDOWN` + extended `WM_KEYDOWN`) into `AltGr` without polluting `Ctrl`.
  - **`Event_Key.text` on `KEYDOWN`** (`:1129-1200`): peeks `WM_CHAR`/`WM_SYSCHAR`/`WM_IME_CHAR`, handles UTF-16 surrogates, falls back to `MapVirtualKey(..., MAPVK_VK_TO_CHAR)` and Ctrl-stripped `ToUnicode` (`:563-568`) so shortcuts & key-event text work identically across keyboard layouts.
  - **Auto-repeat** (`KeyRecorder`, `:105-176, 1123-1126, 1224-1232`): breaks repeat cleanly on modifier change or app deactivation.
  - **Global hotkeys**: passes `Alt+Tab`, `Alt+Esc`, `Alt+F4`, `Shift+F10` (unhandled), `Alt+Space` (system menu) to Windows.
- **Sati current**:
  - Static VK switch (including numpad) + `WM_CHAR` UTF-16 surrogate pair decoding + `Alt+F4`/`Alt+Space` pass-through.
- **Gaps to add**:
  1. **AltGr (`LCtrl + RAlt`) disambiguation** — critical for European keyboards (currently pressing AltGr sets `.Ctrl` + `.Alt`, breaking `@`, `{`, `}`, `[`, `]` in text edits!).
  2. **`Event_Key.text` population on `WM_KEYDOWN`** (via `ToUnicode` / `MapVirtualKeyW`, with Ctrl workaround and dead-key driver state preservation).
  3. **`WM_INPUTLANGCHANGE`** handling and **`WM_DEADCHAR`** dead-key composition support.
  4. **Clear stuck modifier/repeat state on window focus loss / deactivation**.

---

### 1.5 Pointer, Mouse, Wheel, Touch & Pen
- **Qt (`qwindowspointerhandler.cpp`)**:
  - `WM_POINTER*`: `PT_TOUCH` (`GetPointerFrameTouchInfo` + `GetPointerFrameTouchInfoHistory` + `SkipPointerFrameMessages`), `PT_PEN` (`GetPointerPenInfo` + `GetPointerDeviceRects` hi-res subpixel + pressure/tilt/eraser/barrel), `PT_MOUSE`/`PT_TOUCHPAD` fall through to `WM_MOUSE*`.
  - **Mouse synthesis suppression** (`:729-737, 817-840`): checks `(GetMessageExtraInfo() & 0xFFFFFF00) == 0xFF515700` (`MI_WP_SIGNATURE`) so touch/pen don't double-fire mouse clicks!
  - **Horizontal wheel sign** (`:754-755`): Win32 `WM_MOUSEHWHEEL` sign is **inverted** relative to Qt/Wayland (positive = right on Win32). Also `Alt + WM_MOUSEWHEEL` maps to horizontal scroll.
  - **Spurious `WM_MOUSEMOVE` discard** (`:805-815`) and **non-client titlebar release synthesis** (`QTBUG-75678`, `:850-865`).
  - **Auto-capture** (`:332-364`): captures on press, releases when all buttons are up; tracks `TME_LEAVE`.
- **Sati current**:
  - `WM_MOUSEMOVE` + `TrackMouseEvent(TME_LEAVE)`, all mouse buttons + `DBLCLK`, `WM_MOUSEWHEEL`/`WM_MOUSEHWHEEL` with `SPI_GETWHEELSCROLLLINES`, `WM_POINTERDOWN/UPDATE/UP/CAPTURECHANGED` for touch & pen.
- **Gaps to add**:
  1. **`MI_WP_SIGNATURE` (`0xFF515700`) mouse-synthesis suppression** so touch/pen input doesn't emit duplicate mouse events.
  2. **Verify `WM_MOUSEHWHEEL` horizontal scroll sign** matches Sati's Wayland convention (negate if inverted) + `Alt+Wheel` horizontal scroll.
  3. **`SkipPointerFrameMessages(pointerId)`** on multi-touch frames + **`WM_CAPTURECHANGED`** stuck-pointer cleanup.
  4. **Discard spurious `WM_MOUSEMOVE`** with unchanged position & zero buttons.

---

### 1.6 IME (Input Method Editor)
- **Qt (`qwindowsinputcontext.cpp`)**:
  - `WM_IME_STARTCOMPOSITION`, `WM_IME_COMPOSITION` (`GCS_COMPSTR`, `GCS_CURSORPOS`, `GCS_COMPATTR` target-converted range `ATTR_TARGET_CONVERTED`, `GCS_RESULTSTR`, Korean `CS_INSERTCHAR | CS_NOMOVECARET` selection), `WM_IME_ENDCOMPOSITION` (with re-entrancy guard for Google Pinyin).
  - Hidden 2x2 caret (`CreateCaret`/`SetCaretPos`/`ShowCaret`/`DestroyCaret`) to trigger Windows Touch OSK (`IPTip_Main_Window`) and Magnifier.
  - `ImmSetCompositionWindow(CFS_FORCE_POSITION)` + `ImmSetCandidateWindow(CFS_EXCLUDE)` scaled by DPI.
  - `ImmAssociateContext(hwnd, nil)` / `ImmAssociateContextEx(..., IACE_DEFAULT)` to disable IME in password fields (`Text_Input_Kind.Password`).
  - Focus loss commits active preedit (`reset()`, `:162-176`) before `ImmNotifyIME(NI_COMPOSITIONSTR, CPS_CANCEL)`.
  - `WM_IME_REQUEST` (`IMR_RECONVERTSTRING` / `IMR_CONFIRMRECONVERTSTRING`) for surrounding-text reconversion (`:587-681`).
- **Sati current**:
  - `WM_IME_COMPOSITION` (`GCS_RESULTSTR`, `GCS_COMPSTR`, `GCS_CURSORPOS`), `WM_IME_ENDCOMPOSITION`, `ImmSetCompositionWindow`, `ImmSetCandidateWindow`, `ImmNotifyIME(CPS_CANCEL)`.
- **Gaps to add**:
  1. **Disable IME in password fields** (`ImmAssociateContext(hwnd, nil)` when `input_kind == .Password`, restore with `ImmAssociateContextEx(hwnd, nil, IACE_DEFAULT)`).
  2. **Re-entrancy guard on `WM_IME_ENDCOMPOSITION`** (Google Pinyin / CJK IMEs).
  3. **Clause/attribute highlighting (`GCS_COMPATTR` / `ATTR_TARGET_CONVERTED`)** and Korean `CS_INSERTCHAR | CS_NOMOVECARET` selection range (`cursor_begin..cursor_end`).
  4. **Hidden caret (`CreateCaret`/`SetCaretPos`)** for Windows Touch Keyboard & Magnifier tracking.
  5. **Focus-loss preedit commit** + `WM_IME_REQUEST` (`IMR_RECONVERTSTRING`) if Sati's `text_edit` exposes surrounding text.

---

### 1.7 Clipboard & OLE Drag-and-Drop
- **Qt (`qwindowsclipboard.cpp`, `qwindowsdrag.cpp`, `qwindowsole.cpp`, `qwindowsmimeregistry.cpp`)**:
  - **Clipboard**: OLE `OleSetClipboard` / `OleGetClipboard` / `OleFlushClipboard` (so data survives exit!) + `AddClipboardFormatListener` (`WM_CLIPBOARDUPDATE`) + `RegisterClipboardFormat` for arbitrary MIME types + `\r\n` <-> `\n` normalization for `CF_UNICODETEXT` + retry loop on `CLIPBRD_E_CANT_OPEN`.
  - **DnD**: `IDropTarget` with `IDropTargetHelper` (shell drag image) + `IDropSource` + `DoDragDrop` + `QWindowsOleDataObject` + `CFSTR_PERFORMEDDROPEFFECT` + `QWindowsDragCursorWindow` fallback for touch/RDP + `QueryContinueDrag` release synthesis (`QTBUG-66447`).
- **Sati current**:
  - `CF_UNICODETEXT` get/set/has via `OpenClipboard` + inbound OLE `IDropTarget` (`CF_HDROP` + `CF_UNICODETEXT`) + `WM_DROPFILES` fallback.
- **Gaps to add**:
  1. **Arbitrary MIME clipboard (`set_clipboard_data` / `get_clipboard_data`)**: `RegisterClipboardFormatW` + `WM_RENDERFORMAT`/`WM_RENDERALLFORMATS` (or OLE `IDataObject` + `OleSetClipboard`/`OleFlushClipboard`), enabling `.Clipboard_MIME` (images, HTML, rich text).
  2. **`\r\n` <-> `\n` normalization** on `CF_UNICODETEXT` clipboard get/set + retry on transient `OpenClipboard` contention.
  3. **Outbound drag (`start_external_drag`)**: `IDropSource` + `IDataObject` + `DoDragDrop` (with cursor/drag icon and release synthesis on drop/cancel).
  4. **`IDropTargetHelper`** (`CLSID_DragDropHelper`) in `dnd_windows.odin` so Explorer's drag thumbnail renders smoothly over Sati windows.

---

### 1.8 Dialogs, Menus, System Tray, Screens & Theme
- **Qt (`qwindowsdialoghelpers.cpp`, `qwindowsmenu.cpp`, `qwindowssystemtrayicon.cpp`, `qwindowsscreen.cpp`, `qwindowstheme.cpp`)**:
  - **Dialogs**: `IFileOpenDialog`/`IFileSaveDialog` with `IFileDialogEvents` (`OnFileOk` capture), `FOS_FORCESHOWHIDDEN` (Explorer setting), `SetDefaultExtension` on Save dialogs (`QTBUG-31381`), `SetCancelButtonLabel` (`IFileDialog2`), `eatMouseMove()` after close so double-click doesn't leave a stuck mouse button!
  - **Menus**: `CreateMenu`/`CreatePopupMenu`, `SetMenu` + `DrawMenuBar`, `WM_COMMAND` + `WM_INITMENUPOPUP`, `MIIM_BITMAP` icons, `\t` shortcuts, `&` mnemonics, `MFT_RIGHTORDER` for RTL.
  - **Tray**: Hidden `WS_OVERLAPPED` message window (NOT `HWND_MESSAGE`) + `NOTIFYICON_VERSION_4` + `NIM_SETVERSION` + `RegisterWindowMessage("TaskbarCreated")` + `ChangeWindowMessageFilterEx(MSGFLT_ALLOW)` so tray icons recover if Explorer restarts! Plus left-click (`NIN_SELECT`), double-click (`WM_LBUTTONDBLCLK`), middle-click, and `SM_CXSMICON` icon sizing.
  - **Screens**: `EnumDisplayMonitors`, `GetDpiForMonitor`, `QueryDisplayConfig` (exact refresh rate & rotation), `WM_DISPLAYCHANGE` observer window, lock-screen `"WinDisc"` guard.
  - **Theme**: Hidden `WS_TILED` observer for `WM_SETTINGCHANGE` (`ImmersiveColorSet` + `SPI_SETCLIENTAREAANIMATION`), `WM_THEMECHANGED`, `WM_SYSCOLORCHANGE`, `WM_DWMCOLORIZATIONCOLORCHANGED`; `SPI_GETHIGHCONTRAST`, `SPI_GETCLIENTAREAANIMATION` (`reduced_motion`), `SPI_GETNONCLIENTMETRICS` at 96 DPI for system UI font, `DwmSetWindowAttribute` dark border (attr 20, fallback 19 for older Win10).
- **Sati current**:
  - `IFileOpenDialog`/`IFileSaveDialog` (STA worker thread, title, filters, default folder, accept label), `MessageBoxW`, `ChooseColorW`, `HMENU` `show_popup_menu` + tray right-click menu + custom `HICON`, `WM_SETTINGCHANGE` (`ImmersiveColorSet`) + `DwmSetWindowAttribute(20)`.
- **Gaps to add**:
  1. **Tray `TaskbarCreated` recovery** (`RegisterWindowMessageW("TaskbarCreated")` + `ChangeWindowMessageFilterEx`) + `NIM_SETVERSION` (`NOTIFYICON_VERSION_4`) + left-click/double-click tray activation.
  2. **File dialog `eatMouseMove()` + Save `SetDefaultExtension` + `IFileDialog2::SetCancelButtonLabel`**.
  3. **Theme `reduced_motion` (`SPI_GETCLIENTAREAANIMATION`)**, `WM_THEMECHANGED` / `WM_SYSCOLORCHANGE`, dark-border fallback attr `19` on pre-20H1 Win10, and `SPI_GETNONCLIENTMETRICS` at 96 DPI for system default UI font/size.
  4. **Native menu bar (`sync_menu_bar`)** via `CreateMenu` + `SetMenu` + `WM_COMMAND` (if desired for `.Native_Menu_Bar`).
  5. **`WM_DISPLAYCHANGE`** monitor hot-plug / resolution change -> `Event_Metrics_Changed`.

---

### 1.9 Cursors
- **Qt (`qwindowscursor.cpp`)**:
  - 14 standard `IDC_*` cursors (`LR_DEFAULTSIZE | LR_SHARED`) + blank cursor (`Format_Mono`) + scaled PNG/bitmap resources for `OpenHand`, `ClosedHand`, `SplitH`, `SplitV`, `DragCopy`, `DragMove`, `DragLink`.
  - Custom RGBA -> `CreateIconIndirect` scaled by monitor DPR, cached with 50-entry cap (`QTBUG-43515`).
  - Window class registers `hCursor = nullptr` so `WM_SETCURSOR` doesn't clobber client cursors.
- **Sati current**:
  - Standard `IDC_*` mapping + custom RGBA `CreateIconIndirect` (recreated per frame if active — needs caching!).
- **Gaps to add**:
  1. **Cache custom `HCURSOR`** by `(pixels_ptr/hash, width, height, hot_x, hot_y, dpi)` instead of recreating/destroying `CreateIconIndirect` every frame!
  2. **Scale custom cursor & hotspot by `w.geom.scale`** (monitor DPI) and register class with `hCursor = nil` (set `IDC_ARROW` in `WM_SETCURSOR` when `HTCLIENT`).

---

### 1.10 Text & Fonts (DirectWrite vs Sati's `kb_text_shape` + `stb_truetype` + COLR)
- **Qt (`gui/text/windows/`)**:
  - Default `QWindowsDirectWriteFontDatabase` (`IDWriteFactory6` typographic collection) + GDI bitmap font supplement + `FontSubstitutes` registry key.
  - HarfBuzz-NG shaping using raw SFNT tables (`TryGetFontTable`) + `GetGdiCompatibleGlyphMetrics` (full hinting) or `GetDesignGlyphMetrics` (no/vertical hinting).
  - `IDWriteGlyphRunAnalysis` (`CreateAlphaTexture`): ClearType 3x1 RGB/BGR (`GetPixelGeometry()`), grayscale via `qGray`, `DWRITE_RENDERING_MODE_CLEARTYPE_NATURAL_SYMMETRIC` / `CLEARTYPE_NATURAL` / `NATURAL_SYMMETRIC` / `GDI_CLASSIC`, horizontal subpixel positioning (`transform.dx`), `gasp` table check, `SPI_GETFONTSMOOTHINGCONTRAST` gamma.
  - `DWRITE_FONT_SIMULATIONS_BOLD` / `_OBLIQUE` via DirectWrite.
  - 3-stage color glyphs: **COLRv1** (`IDWriteFontFace7` paint graph) -> **COLRv0 + PNG/JPEG/TIFF bitmap strikes** (`IDWriteFactory4::TranslateColorGlyphRun` + `IDWriteFontFace4::GetGlyphImageData`) -> **COLRv0** (`IDWriteFactory2`).
- **Sati current**:
  - `kb_text_shape` shaping + `stb_truetype` (`ScaleForMappingEmToPixels`) + DirectWrite `IDWriteFontFallback::MapCharacters` (cached per codepoint) + outline-level Skia/Rune synthetic bold & italic via Sati's `qgrayraster` (`render.fill_path` + `render.stroke_path`) + OpenType `COLR` v0 / `CPAL` color emoji!
- **Gaps to add**:
  1. **Quarter-pixel horizontal subpixel glyph positioning** (`stbtt.MakeGlyphBitmapSubpixel` / subpixel bin key, matching Rune/Qt/egui).
  2. **Synthetic bold `+1 px` advance** (and actually passing `.Bold`/`.Italic` into `Text_Glyph.key.style` when a requested face lacks real bold/italic).
  3. **Skia/DirectWrite text gamma** (`SPI_GETFONTSMOOTHINGCONTRAST` / gamma LUT) so grayscale text has crisp native weight instead of looking thin/washed out.
  4. **System font discovery in `src/font.odin`**: use `SPI_GETNONCLIENTMETRICS` (`lfMessageFont`) + registry font lookup instead of hardcoding `segoeui.ttf` / `arial.ttf`; enumerate all `.ttc` face indices in `font_dialog_windows.odin`.
  5. **Color emoji completeness**: `COLR` v1 paint graphs and `CBDT`/`sbix` bitmap strikes (or optional `IDWriteGlyphRunAnalysis` rasterizer behind `Text_Backend` for full ClearType + hinting + COLRv1 + bitmap emoji parity with Qt).

---

## 2. Prioritized Next Work Queue

| Priority | Item | Impact |
| --- | --- | --- |
| **P0 (UX/Correctness)** | `SWP_NOCOPYBITS` in `WM_WINDOWPOSCHANGING` | Eliminates resize jitter on every window |
| **P0 (UX/Correctness)** | AltGr (`LCtrl + RAlt`) disambiguation + `Event_Key.text` on `WM_KEYDOWN` + `WM_DEADCHAR` | Fixes European keyboards (`@`, `{`, `}`, `[`, `]`) & shortcuts |
| **P0 (UX/Correctness)** | `MI_WP_SIGNATURE` mouse-synthesis suppression + `WM_MOUSEHWHEEL` sign check + `WM_CAPTURECHANGED` | Prevents double clicks on touch/pen & fixes horizontal scroll direction |
| **P0 (UX/Correctness)** | Custom `HCURSOR` caching + DPI scaling | Prevents per-frame GDI handle churn when custom cursors are active |
| **P1 (Window/Popup Parity)** | `WM_GETDPISCALEDSIZE`, `WM_NCACTIVATE` (frameless), `WM_GETMINMAXINFO` (frameless max work area), modal parent `FlashWindowEx` + focus redirect, popup `MA_NOACTIVATE` + click-outside dismiss, fullscreen state | Full Qt windowing parity across monitors, modals, and popups |
| **P1 (Text Quality)** | Quarter-pixel subpixel bins, text gamma (`SPI_GETFONTSMOOTHINGCONTRAST`), synthetic bold `+1 px` advance + style propagation, `SPI_GETNONCLIENTMETRICS` default font | Matches native Windows text weight & sharpness |
| **P2 (Services & DnD)** | Arbitrary MIME clipboard (`OleSetClipboard`/`OleFlushClipboard` + `RegisterClipboardFormat`), outbound `start_external_drag` (`IDropSource` + `DoDragDrop`), `IDropTargetHelper`, tray `TaskbarCreated` recovery + `NOTIFYICON_VERSION_4`, IME password disable (`ImmAssociateContext`) + `GCS_COMPATTR` clauses | Full desktop integration parity |
| **P3 (Advanced Text/GPU)** | Optional DirectWrite `IDWriteGlyphRunAnalysis` rasterizer (ClearType + hinting + COLRv1/PNG emoji) and DXGI VSync / GPU presenter behind `Surface_Presenter` | 1:1 visual parity with Qt default Windows rendering |
