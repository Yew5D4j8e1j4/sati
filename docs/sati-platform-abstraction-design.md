# Sati Backend-Agnostic Platform & Rendering Abstraction Design

Design for decoupling Sati's core immediate-mode UI from SDL3, Wayland, `SDL_ttf`, `SDL_image`, and `SDL_GPU` so that **any** host or backend — native Wayland, SDL3, Raylib, Win32, Cocoa, Android, or headless tests — can drive Sati without Sati core knowing which library is underneath.

Grounded in:
- Sati's current codebase audit (`src/`).
- [docs/qt-windowing-and-input.md](qt-windowing-and-input.md) (Qt 6.12.1 QPA / Wayland / `QWidget` architecture).
- [docs/qt-widgets-implementation.md](qt-widgets-implementation.md) & [docs/qt-rasterizer.md](qt-rasterizer.md).

---

## 1. Qt (RMGUI) vs Sati (IMGUI): What to Adopt and What to Reject

Qt's QPA layer proves how to decouple an application framework from OS backends cleanly. However, **Qt is retained-mode (`QWidget`) and Sati is immediate-mode (`begin_frame`/`end_frame`)**. Copying Qt's high-level model into Sati would fight IMGUI and make game-engine hosts (like Raylib) painful or impossible.

| Mechanism | Qt 6.12.1 | Sati IMGUI Design | Why |
|---|---|---|---|
| **Backend boundary** | `QPlatformIntegration` / `QPlatformWindow` / `QPlatformBackingStore` | `Platform_Backend` + `Render_Backend` + `Surface_Presenter` | **Adopt.** Core never imports Wayland, SDL, or Raylib; only opaque handles + vtables. |
| **Normalized event queue** | `QWindowSystemInterface` (`WindowSystemEventList`) | `Platform_Event` tagged-union ring (`sati.push_event`) | **Adopt.** Decouples event producers (Wayland thread, SDL, Raylib, test harness) from UI logic. |
| **Window-to-widget ratio** | 1 `QWidgetWindow` (`wl_surface`) per top-level/dialog/popup; all child widgets are "alien" | 1 `Window_Handle` per top-level/dialog/popup; all interior UI boxes are immediate-mode | **Adopt.** Already how Sati works; avoids per-widget OS surfaces. |
| **Hit-testing, hover, grabs, focus, Tab** | `QWidgetWindow` + `QApplicationPrivate` (`childAt`, `qt_button_down`, `dispatchEnterLeave`) | **Owned 100% by `sati` core** during `begin_frame`/`end_frame` | **Keep in Sati.** Backends only send raw pointer/key/window events; they never know about widgets. |
| **Modal dialogs & DND loops** | Nested `QEventLoop` (`QDialog::exec()`, `QBasicDrag::drag()`) | **Non-blocking state machines** polled per frame | **Reject nested loops.** Raylib/game engines own the main loop; nested loops break embedded hosts and cause IMGUI re-entrancy bugs. |
| **Event loop ownership** | Qt owns the loop (`QApplication::exec()`) | **Dual-mode**: Embedded (`push_event` + `frame`) OR Owned (`run` with `wait_events` for 0% idle CPU) | **Required for Raylib + Desktop.** Desktop apps sleep in `poll()`/`WaitEvent`; Raylib apps tick inside `for !rl.WindowShouldClose()`. |
| **Presentation** | `QWaylandShmBackingStore` (5-buffer SHM ring, exact `damage_buffer`, immediate configure apply) | `Surface_Presenter` (`acquire_target` / `present_target(damage)`) | **Adopt.** Keeps swapchain-free Wayland SHM speed while letting Raylib present via `UpdateTextureRec` or draw calls. |
| **Qt `QObject` / signals / `QueuedConnection`** | Thread-safe meta-object wakeup | Single `wake_up()` proc + mutex-guarded `Event_Queue` | **Simplify.** Idiomatic Odin; zero reflection/MOC overhead. |

---

## 2. Current Coupling Audit (`src/`)

Today, Sati has **already decoupled** its hardest pieces:
- `src/display_list/` — zero SDL/Wayland imports (`Paint_Frame`, `Render_Command`, `Glyph_Rasterizer`, `Image_Resolver`).
- `src/raster/` — zero SDL/Wayland imports (Qt-parity CPU rasterizer + SIMD + FreeType).
- `src/renderer_cpu/` — zero SDL/Wayland imports (`CPU_Renderer` + 64×64 dirty tiles).
- `src/presentation/wayland_shm/` — zero SDL/Vulkan imports (5-buffer `wl_shm` ring).
- `src/input.odin` — zero SDL imports (`Mouse_Button`, `Modifiers`, `Cursor_Kind`, `Text_Input_Area`, `Platform_Output`).

Only **10 production files** in `src/` currently import `vendor/sdl3`:

| File | What it actually uses from SDL3 | Target Abstraction |
|---|---|---|
| `src/app.odin` | `^SDL.Window`, `SDL.WindowID`, `SDL.WindowFlags`, `CreateWindow`, `CreatePopupWindow`, `SetWindowParent`/`Modal`, `GetTicksNS`, main loop | `Platform_Backend` + `Window_Handle` + `core:time` |
| `src/platform.odin` | Default `Platform_Services` impl, `SDL.Event` -> Sati input translation, cursor/IME/clipboard | Split into backend-neutral `Platform_Backend` + `backends/sdl3/` |
| `src/platform_wayland_linux.odin` | Extracts `wl_display`/`wl_surface` from `^SDL.Window` for DND icon | Moves into `backends/sdl3/` (and native `backends/wayland/` owns them directly) |
| `src/renderer_backend.odin` | `CPU_Window_Presenter` holds `^SDL.Window` + calls `SDL.ShowWindow` / `SDL.GetWindowSurface` | `Surface_Presenter` vtable (no `^SDL.Window`) |
| `src/renderer_cpu_present_*.odin` | Bridges `^SDL.Window` to `wayland_shm.External_Surface` | Moves into `backends/sdl3/` |
| `src/text_edit.odin:2073` | 1 call: `SDL.ClearComposition(state.platform_window)` | `Platform_Output.clear_composition = true` (handled in `apply_output`) |
| `src/widgets_kde.odin:651-859` | `SDL.AddEventWatch` + `SDL.Keycode` for shortcut recorder, `SDL.TimeToDateTime` for date | Sati's own `Key_Event` stream + `core:time` |
| `src/font.odin` | `SDL_TTF` text shaping, metrics, fallback rasterization | `Text_Backend` (shaping + rasterizing) |
| `src/image.odin` | `SDL_image` decoding | `Image_Decoder` (default `vendor:stb/image`, optional `SDL_image`) |
| `src/renderer/renderer_sdl3.odin` | `SDL_GPU` renderer | Stays in `backends/sdl3_gpu/` behind `Render_Backend` |

---

## 3. The Layered Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│  Application / Widgets (examples/kde_showcase, user app, game UI)       │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │  sati public API (zero backend types)
┌───────────────────────────────────▼─────────────────────────────────────┐
│  sati core (PURE ODIN — zero SDL, Wayland, Raylib, Vulkan imports)      │
│   • Layout, state, focus, hover, implicit drag capture, popups, modals  │
│   • Consumes: []Platform_Event + Frame_Input                            │
│   • Produces: dl.Paint_Frame + Platform_Output                          │
└──────┬─────────────────────┬─────────────────────┬──────────────────────┘
       │                     │                     │
       ▼                     ▼                     ▼
┌──────────────────┐  ┌────────────────────┐  ┌───────────────────────────┐
│ Platform_Backend │  │ Render_Backend     │  │ Media Backends            │
│  • Windows       │  │  • CPU (src/raster │  │  • Text_Backend           │
│  • Event loop    │  │    + renderer_cpu) │  │    (HB+FT / SDL_ttf /     │
│  • Input events  │  │  • SDL_GPU         │  │     stb_truetype / RL)    │
│  • Cursor / IME  │  │  • Raylib draw/tex │  │  • Image_Decoder          │
│  • Clipboard/DND │  │  • Headless / Null │  │    (stb_image / SDL_img)  │
└────────┬─────────┘  └─────────┬──────────┘  └───────────────────────────┘
         │                      │
         │        Surface_Presenter (for CPU/buffer backends)
         │         • Native Wayland wl_shm ring (zero swapchain)
         │         • SDL3 window surface / texture
         │         • Raylib Texture2D (UpdateTextureRec with damage!)
         │         • Offscreen RGBA8 slice
         ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Concrete Backends (pick any combination at startup)                    │
│   • backends/wayland/  (native Wayland + xkbcommon + wl_shm + HB/FT)    │
│   • backends/sdl3/     (SDL3 window/input + CPU/SHM or SDL_GPU)         │
│   • backends/raylib/   (embedded host adapter: input + texture/draw)    │
│   • backends/headless/ (unit tests, offscreen PNG capture, replay)      │
└─────────────────────────────────────────────────────────────────────────┘
```

The golden rule: **`src/` (core Sati) imports ZERO platform libraries.** Concrete backends live in `backends/<name>/` and import `sati` (or `sati/platform_api`), never the other way around.

---

## 4. Core Interfaces (Idiomatic Odin)

All boundaries use plain Odin structs + proc pointers + `data: rawptr` — no global singletons, no OOP inheritance, no C types in signatures.

### 4.1 Opaque Handles & Window Descriptor

```odin
package platform_api // or part of package sati

Window_Handle :: distinct u64
INVALID_WINDOW :: Window_Handle(0)

Window_Role :: enum u8 {
	Toplevel,
	Dialog,
	Popup,     // grabbing menu / combo dropdown
	Tooltip,   // non-grabbing popup
}

Window_Flag :: enum u8 {
	Resizable,
	Borderless,
	Transparent,
	Hidden,
	Modal,
	Always_On_Top,
}
Window_Flags :: bit_set[Window_Flag; u16]

Window_Desc :: struct {
	title:           string,
	app_id:          string,
	width, height:   i32,
	min_w, min_h:    i32,
	max_w, max_h:    i32,
	role:            Window_Role,
	flags:           Window_Flags,
	parent:          Window_Handle,   // transient parent for Dialog/Popup/Tooltip
	popup_anchor:    [4]i32,          // x, y, w, h in parent logical coords (for Popup/Tooltip)
}

Window_Geometry :: struct {
	logical_w, logical_h:   i32,
	pixel_w, pixel_h:       i32,
	scale:                  f32,      // e.g. 1.0, 1.25, 1.5, 2.0
}

Resize_Edge :: enum u8 {
	Top, Bottom, Left, Right,
	Top_Left, Top_Right, Bottom_Left, Bottom_Right,
}
```

### 4.2 Normalized `Platform_Event` Stream (Sati's `QWindowSystemInterface` Equivalent)

Every backend (Wayland, SDL3, Raylib, test harness) translates its native events into this single flat tagged union and pushes them via `sati.push_event(ctx, ev)` (or returns them from `poll_events`).

```odin
Platform_Event :: struct {
	window:       Window_Handle,
	timestamp_ns: u64,
	payload:      Event_Payload,
}

Event_Payload :: union {
	// Window lifecycle & geometry
	Event_Window_Resize,     // Window_Geometry (logical, pixel, scale)
	Event_Window_Expose,     // compositor/OS requests repaint/commit
	Event_Window_Focus,      // focused: bool
	Event_Window_Close,      // user clicked X or popup_done
	Event_Window_State,      // maximized, minimized, fullscreen, suspended

	// Pointer (surface-local logical coords)
	Event_Pointer_Enter,     // x, y: f32, kind: Pointer_Kind
	Event_Pointer_Leave,     // kind: Pointer_Kind
	Event_Pointer_Move,      // x, y: f32, kind: Pointer_Kind
	Event_Pointer_Button,    // x, y: f32, button: Mouse_Button, pressed: bool, clicks: u8
	Event_Pointer_Wheel,     // x, y: f32, dx, dy: f32, pixel_dx, pixel_dy: f32, phase: Scroll_Phase

	// Touch
	Event_Touch,             // id: u64, x, y: f32, phase: Touch_Phase

	// Keyboard (backend-neutral Key + Scancode + Modifiers + UTF-8)
	Event_Key,               // key: Key, scancode: Scancode, mods: Modifiers, pressed: bool, repeat: bool, text: [32]u8, text_len: u8

	// Text / IME (preedit + commit + surrounding delete)
	Event_Text_Commit,       // text: string (allocated in frame arena)
	Event_Text_Preedit,      // text: string, cursor_begin, cursor_end: i32
	Event_Text_Delete,       // before_bytes, after_bytes: u32

	// External Drag-and-Drop (incoming)
	Event_Drop_Enter,        // x, y: f32, mime_types: []string, actions: External_Drag_Actions
	Event_Drop_Motion,       // x, y: f32
	Event_Drop_Perform,      // x, y: f32, mime_type: string, data: []u8
	Event_Drop_Leave,

	// System / Desktop environment
	Event_Theme_Changed,     // Theme_Mode, Platform_Metrics
}
```

**Why this fixes `widgets_kde.odin` immediately:** `Event_Key` carries Sati's own `Key`, `Scancode`, and `Modifiers` (no `SDL.Keycode`, no `SDL.AddEventWatch`). The KDE shortcut recorder simply reads the frame's `Event_Key` slice from `sati` core!

### 4.3 `Platform_Backend` Vtable (Windowing, Event Loop, OS Services)

```odin
Platform_Backend :: struct {
	data: rawptr,

	// Capability query (so core knows what the host supports: popups, multi-window, clipboard, IME, etc.)
	capabilities: proc(data: rawptr) -> Platform_Capabilities,
	metrics:      proc(data: rawptr) -> Platform_Metrics,

	// Event loop (all optional for embedded hosts like Raylib that call push_event directly!)
	poll_events:  proc(data: rawptr, sink: Event_Sink),
	wait_events:  proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool,
	wake_up:      proc(data: rawptr),

	// Window management (optional for single-window embedded hosts)
	create_window:     proc(data: rawptr, desc: Window_Desc) -> (Window_Handle, bool),
	destroy_window:    proc(data: rawptr, win: Window_Handle),
	window_geometry:   proc(data: rawptr, win: Window_Handle) -> Window_Geometry,
	set_visible:       proc(data: rawptr, win: Window_Handle, visible: bool),
	set_title:         proc(data: rawptr, win: Window_Handle, title: string),
	set_size_hints:    proc(data: rawptr, win: Window_Handle, min_w, min_h, max_w, max_h: i32),
	set_modal:         proc(data: rawptr, win: Window_Handle, parent: Window_Handle, modal: bool),
	start_system_move: proc(data: rawptr, win: Window_Handle) -> bool,
	start_system_resize: proc(data: rawptr, win: Window_Handle, edge: Resize_Edge) -> bool,

	// End-of-frame output synchronization (cursor shape, IME rect/state, clear_composition, haptics)
	apply_output: proc(data: rawptr, win: Window_Handle, out: ^Platform_Output),

	// Clipboard & Primary selection
	clipboard_get: proc(data: rawptr, selection: Clipboard_Kind, mime: string, alloc: mem.Allocator) -> ([]u8, bool),
	clipboard_set: proc(data: rawptr, selection: Clipboard_Kind, mimes: []string, provide: Clipboard_Provide_Proc, user_data: rawptr) -> bool,

	// Outgoing Drag-and-Drop (non-blocking; status polled each frame)
	start_drag:  proc(data: rawptr, win: Window_Handle, req: External_Drag_Request) -> bool,
	drag_status: proc(data: rawptr) -> External_Drag_Result,

	// Native dialogs (file picker, alert, color picker) — async completion wakes event loop
	show_file_dialog: proc(data: rawptr, win: Window_Handle, req: File_Dialog_Request) -> bool,

	// Surface handoff for renderers (returns opaque backend-specific presenter or native handles)
	create_presenter: proc(data: rawptr, win: Window_Handle, kind: Presenter_Kind) -> (Surface_Presenter, bool),

	shutdown: proc(data: rawptr),
}
```

Notice how **optional** every proc pointer is:
- A **native Wayland** or **SDL3** backend implements all of them.
- A **Raylib embedded adapter** can leave `create_window`, `wait_events`, `start_system_move`, `show_file_dialog` as `nil` — it only implements `capabilities`, `apply_output` (calling `rl.SetMouseCursor`), `clipboard_get`/`clipboard_set` (`rl.GetClipboardText`/`rl.SetClipboardText`), and feeds events via `sati.push_event`!

### 4.4 `Surface_Presenter` & `Render_Backend` (Drawing vs Presenting)

Sati already has `Render_Backend` (`src/renderer_backend.odin`) and `dl.Paint_Frame` (`src/display_list/display_list.odin`). Separating `Surface_Presenter` removes the last `^SDL.Window` dependency from `CPU_Backend_Surface`:

```odin
Surface_Presenter :: struct {
	data:           rawptr,
	acquire_target: proc(data: rawptr, width, height: int) -> (target: raster.Target, slot_dirty: raster.Clip, full_paint: bool, ok: bool),
	present_target: proc(data: rawptr, target: raster.Target, damage: raster.Clip, reveal: bool) -> dl.Render_Result,
	commit_noop:    proc(data: rawptr),
	destroy:        proc(data: rawptr),
}
```

Every CPU presentation path becomes a tiny plug-in behind `Surface_Presenter`:
- **Native Wayland (`backends/wayland/`)**: wraps `wayland_shm.Surface` (5-buffer ring, `slot_dirty`, `wl_surface.damage_buffer`, zero swapchain).
- **SDL3 (`backends/sdl3/`)**: wraps `wayland_shm.External_Surface` on Linux Wayland, or `SDL_GetWindowSurface` / `SDL_UpdateWindowSurfaceRects` on X11/Windows/macOS.
- **Raylib (`backends/raylib/`)**: holds one `[]u32` buffer + `rl.Texture2D`; `present_target` calls `rl.UpdateTextureRec(tex, damage_rect, subpixels)` (or `rl.UpdateTexture`) and draws it in Raylib's `BeginDrawing`/`EndDrawing`!
- **Offscreen / Tests (`backends/headless/`)**: writes directly to a caller-owned `[]u32` slice.

And GPU renderers (`backends/sdl3_gpu/`, future Vulkan/dmabuf, or a direct Raylib `Paint_Frame` draw walker) implement `Render_Backend` directly by consuming `^dl.Paint_Frame`.

### 4.5 `Text_Backend` & `Image_Decoder`

To make Sati truly independent of `SDL_ttf` and `SDL_image`:

```odin
Text_Backend :: struct {
	data:             rawptr,
	load_font_file:   proc(data: rawptr, path: string, face_index: int, hinting: Font_Hinting) -> (Font_ID, bool),
	load_font_memory: proc(data: rawptr, bytes: []u8, face_index: int) -> (Font_ID, bool),
	destroy_font:     proc(data: rawptr, font: Font_ID),
	add_fallback:     proc(data: rawptr, primary, fallback: Font_ID) -> bool,
	shape_run:        proc(data: rawptr, font: Font_ID, pixel_size: u16, text: string, rtl: bool, out: ^Shaped_Run) -> bool,
	rasterize_glyph:  proc(data: rawptr, key: dl.Glyph_Key, scratch: ^[dynamic]u8) -> (dl.Glyph_Bitmap, bool),
	shutdown:         proc(data: rawptr),
}

Image_Decoder :: struct {
	data:   rawptr,
	decode: proc(data: rawptr, bytes: []u8, allocator: mem.Allocator) -> (rgba: []u8, w, h: i32, ok: bool),
}
```

- **Native Linux**: HarfBuzz (`shape_run`) + `src/raster/freetype/` (`rasterize_glyph` — already Qt byte-identical!) + Fontconfig, and `vendor:stb/image` (ships with Odin, zero external deps!) for `Image_Decoder`.
- **SDL3**: Existing `SDL_ttf` + `SDL_image` wrapped as `backends/sdl3/text.odin` and `backends/sdl3/image.odin`.
- **Raylib / Minimal**: `vendor:stb/truetype` + `vendor:stb/image` (works everywhere with zero extra C libraries!).

---

## 5. How Both Host Models Work

### Mode A: Owned Loop (Desktop Apps — Native Wayland, SDL3, Win32)

```odin
// App chooses backend once at startup; rest of app code is 100% backend-agnostic.
platform := wayland_backend.init() // or sdl3_backend.init()
defer platform.shutdown(platform.data)

ctx := sati.create_context({
    platform = platform,
    renderer = .CPU, // or .SDL_GPU
})
defer sati.destroy_context(ctx)

for sati.next_frame(ctx) { // wait_events_timeout -> drain Platform_Events -> begin_frame
    build_ui(ctx)
    sati.end_frame(ctx)    // layout -> Paint_Frame -> Render_Backend -> apply_output
}
```

**Input-before-paint guarantee (learned from Qt):** `next_frame` drains *all* currently queued `Platform_Event`s (including configure/resize, pointer motion, and key events) **before** running `begin_frame()` and painting — so a frame always renders with the newest geometry and pointer state, never 1 frame stale.

### Mode B: Embedded Host Loop (Raylib, Sokol, Custom Engine)

```odin
// Raylib owns the window and main loop.
rl.InitWindow(1280, 720, "My Game + Sati UI")
defer rl.CloseWindow()

rl_host := raylib_backend.init() // ~150 lines: translates rl input, cursor, clipboard, texture
defer raylib_backend.destroy(&rl_host)

ctx := sati.create_context({
    platform = raylib_backend.platform(&rl_host),
    renderer = raylib_backend.cpu_renderer(&rl_host), // or direct Paint_Frame -> rl.Draw*
})
defer sati.destroy_context(ctx)

for !rl.WindowShouldClose() {
    raylib_backend.pump_events(&rl_host, ctx) // pushes Resize/Move/Button/Wheel/Key/Char events
    sati.begin_frame(ctx)
    build_hud_and_menus(ctx)
    sati.end_frame(ctx) // paints only dirty tiles into rl_host's Texture2D via UpdateTextureRec

    rl.BeginDrawing()
    draw_3d_game_world()
    raylib_backend.draw_overlay(&rl_host) // draws Sati UI texture on top!
    rl.EndDrawing()
}
```

**Why this works for Raylib and any other engine:**
- Sati never calls `rl.BeginDrawing()`, never creates a hidden window, and never blocks in `wait_events` or a nested modal loop.
- If the game has a single window, Sati falls back to in-window modal/popup layers automatically because `.Popup_Windows` is not in `platform.capabilities()`. On desktop Wayland/SDL3 where `.Popup_Windows` *is* supported, dialogs and popups open as real OS windows.

---

## 6. Concrete Migration Path (Incremental, Zero Big-Bang Rewrite)

Each step keeps all 168+ tests and `examples/kde_showcase` green:

1. **Remove stray SDL leaks in widget/editor code** (smallest, immediate win):
   - Replace `SDL.ClearComposition` in `src/text_edit.odin:2073` with `Platform_Output.clear_composition`.
   - Replace `SDL.AddEventWatch` / `SDL.Keycode` / `SDL.TimeToDateTime` in `src/widgets_kde.odin` with Sati's `Key_Event` and `core:time`.
2. **Introduce `Window_Handle`, `Platform_Event`, and `Surface_Presenter`**:
   - Decouple `CPU_Backend_Surface` (`src/renderer_backend.odin`) from `^SDL.Window` by passing `Surface_Presenter` directly.
   - Route `src/platform.odin` SDL event handling through `push_event(ctx, Platform_Event)` so `src/app.odin` consumes only `Platform_Event` (never `SDL.Event`).
3. **Extract `backends/sdl3/`**:
   - Move `SDL.CreateWindow`, `SDL.PollEvent`/`WaitEventTimeout`, `platform_wayland_linux.odin`, `renderer_cpu_present_*.odin`, and `renderer/renderer_sdl3.odin` behind `Platform_Backend` + `Render_Backend` in `backends/sdl3/`.
   - At this point `src/app.odin` and `src/platform.odin` have **zero `vendor/sdl3` imports**.
4. **Extract `Image_Decoder` & `Text_Backend`**:
   - Add `vendor:stb/image` default decoder (eliminating `SDL_image` from core).
   - Put `Text_Backend` in front of `src/font.odin` (keeping `SDL_ttf` as one backend and adding native HarfBuzz + `src/raster/freetype/` as the Linux-native backend).
5. **Add `backends/wayland/` (zero-SDL Linux desktop) and `backends/raylib/` (embedded host proof)**:
   - `backends/wayland/` builds directly on the existing `src/presentation/wayland_shm/` + `wl_seat` + `xkbcommon` + `wp_cursor_shape_v1` + `xdg_wm_base` + `xdg_wm_dialog_v1` + `wl_data_device` (following the exact protocol contract documented in `docs/qt-windowing-and-input.md`).
   - `backends/raylib/` proves the embedded-host contract in ~150 lines.
