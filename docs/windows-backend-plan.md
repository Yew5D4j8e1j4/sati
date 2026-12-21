# Windows native backend plan

Goal: run Sati on Windows with the same behavior as the Wayland backend, including the smooth live resize that already works on Linux. Raw Win32, no SDL, no wrapper library.

Reference sources read for this plan:
- Qt Windows platform plugin: `Documents/lib/qtbase/src/plugins/platforms/windows/` (`qwindowscontext.cpp`, `qwindowswindow.cpp`, `qwindowsbackingstore.cpp`, `qwindowswindowclassdescription.cpp`).
- SDL: `Documents/lib/SDL/src/video/windows/SDL_windowsevents.c`. Used only to see the workaround we do not want.
- Sati: `src/app.odin` (loop), `src/platform.odin` (event handling), `src/platform/platform.odin` (`Backend`, `Surface_Presenter`), `src/app_wayland_linux.odin`, `src/platform/wayland_linux.odin`.
- Odin: `core:sys/windows`, `vendor:kb_text_shape`, `vendor:stb/truetype`.

---

## 1. The central problem: Windows runs its own loop during resize

On Linux, Sati owns the loop. A configure event arrives, Sati paints the newest size into a free SHM buffer, acks and commits. Nothing blocks the loop.

On Windows, grabbing a window edge or the caption makes `DefWindowProc` enter a modal size/move loop **inside `DispatchMessage`**. Our `run()` loop is suspended inside `poll_events` until the user lets go. If the backend only queues events and waits for the loop to resume, nothing is laid out or painted during the drag. That is the freeze to avoid.

### What Qt does

Qt does not pause and does not use a timer for resize:
- `WM_SIZE`/`WM_MOVE` call `handleGeometryChange()` (`qwindowswindow.cpp:2431`), which delivers the geometry change **synchronously** and then calls `flushWindowSystemEvents(ExcludeUserInputEvents)`, so layout runs before `DefWindowProc` returns.
- `WM_PAINT` (`handleWmPaint`, `:2552`) fires expose and flushes events synchronously, so the window is painted inside the WndProc. `WM_ERASEBKGND` returns 1 (`:2556`), so Windows never clears the window.
- The window class style is `CS_DBLCLKS` only (`qwindowswindowclassdescription.cpp:67`). There is no `CS_HREDRAW`/`CS_VREDRAW`, which would force full invalidation and a stretched stale bitmap.

SDL3 instead starts a `SetTimer` on `WM_ENTERSIZEMOVE` and runs its iterate callback from `WM_TIMER` (`SDL_windowsevents.c:1925-1935`). That works but is a polling timer. It is rejected here because every resize step already produces a real OS event.

### Our solution: the WndProc runs one Sati frame synchronously, on the resize event

When `WM_SIZE`/`WM_WINDOWPOSCHANGED`/`WM_PAINT` arrives while the pump is inside `DispatchMessage`, the WndProc:
1. queues the normalized event (`Event_Window_Resize` / `Event_Window_Expose`) as usual, and
2. calls a backend hook, `run_modal_frame`, which makes Sati do one full cycle: drain events, `prepare_frame`, build UI, `end_frame`, present at the new client size.

Why this works:
- Resize steps are driven by real input events, so the signal is the OS message itself. No timer, no sleep, no polling. This follows AGENTS.md rule 6.
- The frame path is Sati's normal one. Layout, damage tracking and the presenter contract (`acquire_target(width, height)` then `present_target(damage)`) are the same code that is smooth on Linux. We add a trigger, not a second renderer.
- `acquire_target` at the *new* client size is exactly the "paint the newest configured size" rule the Wayland SHM presenter follows. Presenting before `DefWindowProc` returns also keeps DWM from showing an unpainted strip.

Why re-entry is safe here:
- Messages are only pumped inside `poll_events`/`wait_events` (`app.odin:883-905, 958, 1063`). At that moment no frame is open and the callers hold no iterators over `native_windows`. State is re-read on every loop iteration.
- `build_ui` never pumps messages. File, color and message dialogs run on worker threads (same contract as Linux), so no frame is ever open while a message is dispatched.
- Guards:
  - `in_modal_frame` flag: a nested `run_modal_frame` call returns immediately.
  - The nested frame must not call `PeekMessage`/`DispatchMessage`. It drains the event queue only.
  - If `is_frame_open` or `is_frame_prepared` is already true, skip and let the normal loop handle it.
  - Windows destroyed during the nested frame (`close_requested`) are only flagged; `deinit` happens after the outer pump returns.

Interaction with the existing hit-test logic:
- `WM_ENTERSIZEMOVE` emits `Event_Window_Hit_Test` (sets `hit_test_engaged`). `WM_EXITSIZEMOVE` emits `Event_Window_Moved`. Windows swallows the button-up inside the modal loop, so this is the same stuck-pointer path (`release_stuck_pointer`) the Wayland compositor-resize path uses.

Moving a window needs no repaint and is not driven through this path.

Open item: the hook needs one small seam in `app.odin`. It could be `Backend.set_modal_frame_hook(proc(data))`, with app code registering a closure that runs `next_window_frame_internal` once, then `begin_frame`, `build_ui`, `end_frame` for the ready context. Shape this after reading the final `app.odin` flow; keep it inside the existing loop functions rather than adding a second loop.

---

## 2. Event loop

Problem: wait for OS messages, our own wake signal (frame deadline, async completion, image loader), and nothing else, with 0% idle CPU.

Solution: one manual-reset event handle plus `MsgWaitForMultipleObjectsEx(1, &wake, timeout_ms, QS_ALLINPUT, MWMO_INPUTAVAILABLE)` then a `PeekMessage(PM_REMOVE)` drain loop. `timeout_ms` is `frame_wait_timeout(...)`, which already exists. A finite timeout is allowed because it is the frame deadline, not a retry.

Why:
- `Backend.wake_up` becomes `SetEvent`. It is thread-safe and level-triggered, so a wake sent before the wait starts is not lost.
- `MWMO_INPUTAVAILABLE` is needed because a message already in the queue and already "seen" would not wake a plain `MsgWait`. Odin only binds the non-Ex `MsgWaitForMultipleObjects` and has no `MWMO_*` constants, so these go in `win32_extra.odin`.
- Qt's dispatcher uses the same primitive (`qeventdispatcher_win.cpp`). It also uses `SetTimer` for posted events and timers; we do not, because Sati computes its own deadlines.

---

## 3. Window and message handling

- Window class: `CS_DBLCLKS` only. `WM_ERASEBKGND` returns 1.
- `Window_Handle` is the `HWND`. Per-window state is in `GWLP_USERDATA`, set in `WM_NCCREATE`.
- `WM_SIZE`/`WM_WINDOWPOSCHANGED`: compare against previous geometry and ignore no-ops (Qt does this at `:2438`). Emit `Event_Window_Resize` and then run the modal frame hook.
- Shrinking does not make Windows send an expose, so synthesize `Event_Window_Expose` when the size shrinks (Qt QTBUG-32121 handling, `:2445`).
- `WM_GETMINMAXINFO` for min/max size. `WM_DPICHANGED` applies the suggested rect and emits `Event_Metrics_Changed`.
- DPI: per-monitor v2 awareness via the application manifest or `SetProcessDpiAwarenessContext` before any window. Convert between physical pixels and Sati logical units in one place.
- Mouse: `TrackMouseEvent(TME_LEAVE)` for pointer leave, `SetCapture`/`ReleaseCapture` tied to `capture_pointer`, `WM_MOUSEWHEEL`/`WM_MOUSEHWHEEL` in units of `WHEEL_DELTA` (120), `CS_DBLCLKS` for the click count.
- Keyboard: `WM_KEYDOWN`/`WM_SYSKEYDOWN` mapped from scan code and virtual key to Sati `Key`. Text from `WM_CHAR` (including surrogate pairs) becomes `Event_Text_Commit`.
- IME: `WM_IME_STARTCOMPOSITION`/`COMPOSITION`/`ENDCOMPOSITION` via `Imm*`. This maps to `Event_Text_Preedit`/`Event_Text_Commit`; candidate window position follows `text_input` bounds. Odin has no `Imm*` bindings, so declare them in `win32_extra.odin`.
- Touch/pen: `WM_POINTER*` later, not required for the first working build.

---

## 4. Presentation

Problem: present the existing CPU rasterizer output with the same damage contract as the Wayland SHM presenter.

Solution: two `CreateDIBSection` surfaces per window (32-bit top-down, premultiplied `0xAARRGGBB`), used as the `Pixel_Buffer`s that `acquire_target` returns. `present_target` copies only the damage rects:
- Opaque windows: `BitBlt` of each damage rect to the window DC. Alpha is forced to 255 on opaque windows.
- Transparent windows and popups: `WS_EX_LAYERED` plus `UpdateLayeredWindow` with `AC_SRC_ALPHA`. A plain `BitBlt` to a layered window gives no per-pixel alpha. This is what Qt does (`qwindowsbackingstore.cpp:43-90`). Odin has no `UpdateLayeredWindow` binding, so it goes in `win32_extra.odin`.

Why two DIBs: `present_target` for the previous frame may still be reading the surface while the next is drawn, and the stale-rect rule (previous frame's damage must be repainted into the older buffer) is the same as for the SHM ring. Reuse the Wayland slot-dirty logic; do not invent a new one.

No D3D/DXGI until the CPU path is verified. A GPU presenter can plug into `Surface_Presenter` later without changing callers.

---

## 5. Text

Problem: `font_cpu_other.odin` is a stub on Windows. The Linux backend is HarfBuzz + FreeType + fontconfig, none of which exist on a stock Windows install. We need shaping, glyph bitmaps, font discovery, fallback, bold/italic and (later) color emoji.

What the references do:
- **Qt on Windows** (`gui/text/windows/`): DirectWrite is the default font database and engine (`qwindowsintegration.cpp:483-492`). Discovery is `IDWriteFontFamily`. Glyphs come from `IDWriteGlyphRunAnalysis`, ClearType by default (`qwindowsfontenginedirectwrite.cpp:231-246`). Color glyphs use `DWRITE_COLOR_GLYPH_RUN`. Bold/italic are faked with `DWRITE_FONT_SIMULATIONS_BOLD/OBLIQUE` (`qwindowsdirectwritefontdatabase.cpp:339-348`). Qt's optional FreeType engine fakes them with `FT_GlyphSlot_Embolden`/`_Oblique`, only when the face lacks the style, the font is not fixed-width and the size is under 64 px (`qfontengine_ft.cpp:1013-1023`).
- **Rune** (`rune-dev/crates/rune/src/text/`): shapes with Parley; rasterizes with DirectWrite driven like Chromium/Skia (grayscale, Skia gamma, quarter-pixel glyph positions, `windows.rs`); falls back through DirectWrite one character at a time and caches the answer; COLR color glyphs (`colr.rs`); synthetic bold is done on the outline, not the bitmap (`synthetic_bold.rs`).
- **egui / gpui** (checked, not copied): both render color emoji and position glyphs in subpixel bins. Neither hand-lists fallback fonts.

Decision: shaping and rasterizing stay separate behind `Text_Backend`, as in all of the above. We start with no DirectWrite rasterizer, and use DirectWrite only where hand-written code would be weakest.

| Concern | Choice | Why |
| --- | --- | --- |
| Shaping | `vendor:kb_text_shape` (ships `lib/kb_text_shape.lib`) | No DLL, no C build step. Same role as HarfBuzz on Linux. |
| Outlines and bitmaps | `vendor:stb/truetype` (ships `lib/stb_truetype.lib`) for glyph outlines and plain coverage | No DLL, no COM. `GetGlyphShape` gives outlines for the fake-bold path below. |
| Font discovery | Registry `HKLM`/`HKCU\...\CurrentVersion\Fonts` and `C:\Windows\Fonts` to find files; family and weight read from the files | Replaces `fc-list`/`fc-match`. Qt's FreeType database does the same (`qwindowsfontdatabase_ft.cpp`). |
| Fallback | `IDWriteFontFallback::MapCharacters` asked once per character, result cached | Qt and Rune both resolve fallback through DirectWrite. A hand-written Segoe/Yu Gothic list would miss scripts and break when Windows changes its fallback. This is the only COM in the first version, and it is behind the backend interface. |
| Fake bold | Outline fill plus stroke, stroke width `size * (1/24 at 9 px ... 1/32 at 36 px)`, mitred joins, advance +1 px. Applied only when the family has no bold face | Rune's formula, taken from Skia (`synthetic_bold.rs`). Bitmap-level thickening blurs and cannot match; outline-level matches Chromium. |
| Fake italic | Skew the outline points (`x + y * tan(angle)`) before rasterizing, only when the face is not italic | Same approach as Rune; avoids FreeType. |
| Glyph positions | Quarter-pixel horizontal bins | Rune, egui and gpui all do this; check against the Linux path in `font_cpu_linux.odin` before choosing, so both platforms position the same way. |

Rasterizing fake-bold and skewed outlines uses Sati's own CPU rasterizer to fill and stroke the path. To confirm during Phase 1: that `src/` rasterizer takes arbitrary paths with stroke and mitre joins. If it does not, the fallback is the stb bitmap with a documented difference.

Not in the first version, in this order:
1. **Color emoji.** Qt (`DWRITE_COLOR_GLYPH_RUN`) and Rune (`colr.rs`) render them. Until then, color-emoji characters will render as monochrome outlines or missing glyphs. Add COLR layers first, since Segoe UI Emoji uses COLR; bitmap strikes (CBDT/sbix) afterward.
2. **A DirectWrite rasterizer** behind the same `Text_Backend` seam, if the stb output proves too different from Qt/Windows text.

Disclosed differences from Qt on Windows, to be repeated in the parity report:
- Qt defaults to ClearType; this backend is grayscale only. Rune also uses grayscale with Skia gamma, so a gamma step is in scope after Phase 1 visual checks.
- No hinting. Glyph shapes will differ from both Qt/Windows and the Linux FreeType path.
- No color glyphs until the COLR step.
- Fake bold and italic are our own (Skia-style), not DirectWrite's simulation, so weights can differ slightly from Qt.

## 6. Platform services

All off the window thread where blocking, using the existing `dialog_complete_*` and `request_frame` contract. No new async framework.

| Service | API | Notes |
| --- | --- | --- |
| File dialogs | `IFileOpenDialog` / `IFileSaveDialog` | Worker thread calls `CoInitializeEx(COINIT_APARTMENTTHREADED)`. Owner is the `HWND`. |
| Color picker | `ChooseColorW` | Blocks, so worker thread; owner is the `HWND` for modality. |
| Message box | `MessageBoxW` | Worker thread. |
| Clipboard | `OpenClipboard`, `CF_UNICODETEXT`, `AddClipboardFormatListener` | Delayed rendering with `WM_RENDERFORMAT` for `set_clipboard_data`. |
| Open URL | `ShellExecuteW` | |
| Tray | `Shell_NotifyIconW` | Callback message on the hidden/main window. |
| Menus | `HMENU` / `TrackPopupMenu` | Odin lacks `TrackPopupMenuEx`; declare if needed. |
| Theme | `HKCU\...\Personalize\AppsUseLightTheme` + `WM_SETTINGCHANGE` ("ImmersiveColorSet") | Emits `Event_Theme_Changed`. Dark title bar via `DwmSetWindowAttribute`. |
| Drag and drop | OLE `IDropTarget`/`IDropSource` | Odin has no `OleInitialize`/`RegisterDragDrop`; declare in `win32_extra.odin`. Last phase. |

Capabilities not implemented are not reported by `Backend.capabilities`.

---

## 7. Files

New:
- `src/platform/win32_windows.odin`: backend (class, WndProc, loop, events, clipboard, cursor).
- `src/platform/win32_extra_windows.odin`: bindings Odin lacks: `MsgWaitForMultipleObjectsEx` + `MWMO_*`, `UpdateLayeredWindow`, `Imm*`, `OleInitialize`/`RegisterDragDrop`, `TrackPopupMenuEx`.
- `src/platform/presenter_windows.odin`: DIB presenter.
- `src/app_windows.odin`: mirror of `app_wayland_linux.odin` (`init_native_win32`, `Platform_Services`).
- `src/font_cpu_windows.odin`: `Text_Backend`. `font_cpu_other.odin` is narrowed so it does not build on Windows.
- `src/portal_windows.odin` or similar for dialogs, tray, theme.

Everything stays inside the existing `src/` and `src/platform/` split. Windows-only code is behind `#+build windows`; nothing in the shared code imports `core:sys/windows`.

---

## 8. Phases and what counts as done

Each phase is run on this machine with `-o:speed`, not guessed from code.

0. **Build portability.** `odin check` and the unit tests in `src/test.odin` build and pass on Windows with no leaks. Fix Linux-only assumptions (paths, `#+build` tags) first.
1. **Window + render.** One window, DIB presenter, a showcase frame, screenshot artifact saved from the real window. Idle CPU is ~0 and `wait_events` has no timeout when nothing is scheduled.
2. **Live resize (the gate that matters).** Drag-resize each edge and corner and the maximize/restore transitions on the real window. Measure: frames presented per second during drag, the client size at present versus the size at the last `WM_SIZE`, and any frame presented at a stale size. Compare against the Linux behavior and a Qt Widgets window on the same machine. No unpainted strips, no stretched content, no black flash. Also verify the re-entrancy guards with a test that fires `WM_SIZE` while a frame is open.
3. **Input.** Mouse, wheel, keyboard, text, IME composition, DPI changes and multi-monitor DPI, clipboard.
4. **Services.** Dialogs, menus, tray, theme switching, open URL.
5. **Transparent popups, edit context menu, OLE drag and drop.**

At the end of each phase, report any remaining difference from the Qt/Windows behavior explicitly.

---

## 9. Not verified yet

- I have not confirmed that `Event_Window_Resize` delivery plus a synchronous frame is enough to hide DWM's unpainted strip when growing the window quickly; Phase 2 measures this. If a strip remains, the fallback is `WM_NCCALCSIZE` handling, not a timer.
- The exact shape of the `app.odin` hook is not designed; section 1 gives the constraints.
- The Wayland presenter's slot-dirty bookkeeping needs a line-by-line read before the DIB presenter reuses it.
