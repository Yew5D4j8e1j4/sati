# Hybrid Native Platform Architecture & Engineering Log

This document is the complete architectural specification, design rationale, and living engineering log for Sati Phoenix's platform integration across **Linux**, **Android**, and **Windows**.

---

## 1. Document Purpose, Scope & Living-Log Rules

Sati Phoenix uses a **Qt 6.8.3–style hybrid model**: one shared toolkit layer owns layout, styling, GPU rendering, and widget behavior, a clean platform bridge connects OS services (IME, clipboard, accessibility, lifecycle, insets, haptics), and real OS UI surfaces are used where custom toolkit reimplementations fall short.

### Locked Architectural Scope

| Constraint | Locked Decision |
| --- | --- |
| **Target Platform Priority** | **Linux -> Android -> Windows** (**no macOS / no iOS** targets). |
| **Desktop Accessibility** | **AccessKit C** (`vendor/accesskit/`) providing Linux AT-SPI2 (Orca) and Windows UI Automation (Narrator, NVDA). |
| **Android Accessibility** | Pure **Java 17** `android.view.accessibility.AccessibilityNodeProvider` (TalkBack, Explore-by-Touch), zero AndroidX dependencies. |
| **Windows Menus** | Native **Win32 `HMENU`** (`SetMenu` window menu bar + `TrackPopupMenuEx` context menus) via `SetWindowSubclass` and dark-mode UXTheme sync; Sati-drawn fallback for `.BORDERLESS` custom-titlebar windows. |
| **Linux Menus & Popups** | Sati-drawn menus and popovers upgraded with `SDL.CreatePopupWindow` so popups are never clipped by small parent windows; native OS tray via `SDL_Tray` (SNI). |
| **Android Text & Shell Bridge** | Pure **Java 17** shim under `native/android/java/org/satiphoenix/` compiled with `javac` + `d8` directly inside `examples/demo/android/build.py` (zero Gradle, zero Kotlin stdlib, zero AndroidX). |
| **Legacy Branch Disposition** | The exploratory `android-support` branch (`7d46d0e`, `src/text_touch.odin`) is abandoned and deleted cleanly once Phase 0 begins. |

### Living Document Maintenance Contract

Every phase or pull request implementing part of this architecture **must update this file before merging**:

1. **Phase Status Tracker:** Update the phase status (`Planned`, `In Progress`, `Verified`) and completion date in the table below.
2. **Design Evolution:** If implementation uncovers a constraint that changes a struct layout, protocol, or trade-off, update the corresponding section and add or amend an ADR in Section 10 instead of letting docs drift from code.
3. **Engineering Log Entry:** Append a structured entry to **Section 11** recording **Why**, **What It Fixed**, **Issues / Hiccups Encountered**, **How We Fixed Them**, and **Verification** (exact commands, test counts, and device/OS checks).

### Phase Status Tracker

| Phase | Scope | Status | Verification Summary |
| --- | --- | --- | --- |
| **Prep** | Delete `android-support` branch; keep NumLock work on `main` | Verified (2026-12-05) | `git branch -D android-support` (`7d46d0e` deleted); `git branch -a` shows `* main` |
| **Phase 0** | `Platform_Services` seam, mobile lifecycle (`SDL.AddEventWatch`), GPU suspend/resume/trim, safe-area & theme metrics, `Navigation_Back` | Verified (2026-12-05) | `91 src` + `3 layout` tests pass (0 leaks), `nu build.nu` passes; Android APK skipped (`ANDROID_HOME` unset) |
| **Phase 1** | Linux-first SDL3 native surfaces (`native_dialogs.odin`, `Platform_File`, `native_menu.odin` tray, MIME + Primary clipboard, `StartTextInputWithProperties`, `CreatePopupWindow`) + shared touch & inertial fling (`touch.odin`) | Verified (2026-12-05) | `98 src` + `3 layout` tests pass (0 leaks), `nu build.nu` passes; live desktop/Android interactive checks pending |
| **Phase 2** | Bidirectional `Text_Bridge` (`text_bridge.odin`, UTF-8 <-> UTF-16, unified `Text_Command`, desktop edit menu) + Android Java 17 bridge (`SatiActivity`, `SatiTextBridge`, `SatiSelectionOverlay`) | Verified (2026-12-05) | `103 src` + `3 layout` tests pass (0 leaks), `nu build.nu` passes, `x86_64` & `arm64-v8a` APKs built (`javac 17` + `d8` + `apksigner`), `Sati_API_36` emulator launch/swipe/home-resume/back clean, sent via KDE Connect |
| **Phase 3** | Windows native bridge (`platform_windows.odin`: `SetWindowSubclass`, Win32 `HMENU` bar & context menus, dark-mode UXTheme, `TaskDialogIndirect`, optional `ChooseColorW`, outbound OLE DnD) | Planned | Pending |
| **Phase 4** | Cross-platform accessibility (`accessibility.odin`, all 25 widgets instrumented, `vendor/accesskit/` for Linux & Windows, `SatiAccessibility.java` for Android) | Planned | Pending |

---

## 2. High-Level Architecture & 3-Tier Responsibility Matrix

Sati strictly separates **three distinct categories** of UI responsibility:

1. **Tier 1 — Shared Toolkit Core (pure Odin, zero `vendor/sdl3` or OS imports):**
   - Owns `Element_Frame` layout, flex/grid/floating geometry, GPU paint command construction, animation (`motion.odin`), focus scopes, tooltips, in-app modals/popovers, virtualized collections (`virtual_list`, `table`, `tree`), all built-in controls (`button`, `checkbox`, `toggle`, `slider`, `scrollbar`, `scroll_pane`, `tabs`, `radio_group`, `disclosure`, `dropdown`, `splitter`, `progress`, `progress_circle`), and the text model (`text_edit.odin`: buffer ownership, HarfBuzz/TTF shaping, selection offsets, undo/redo, composition display).
   - Owns **shared touch toolkit mechanics** (`touch.odin`): touch-vs-pointer disambiguation, tap-vs-drag slop, inertial scroll fling physics, nested scroll handoff, long-press recognition, soft-keyboard scroll avoidance, and Back-key dismissal routing.
2. **Tier 2 — Platform Service Bridges (OS services driven by Sati's model):**
   - Bidirectional text/IME (`StartTextInputWithProperties` on Linux/Windows; `SatiTextBridge` / `SatiInputConnection` on Android).
   - Clipboard (UTF-8 text, MIME payloads, Linux Primary Selection, clipboard update notifications).
   - Accessibility (`accessibility.odin` retained semantic tree -> AccessKit C on Linux/Windows, `AccessibilityNodeProvider` on Android).
   - App lifecycle (`SDL.AddEventWatch`), window metrics (`safe_area`, `keyboard_inset`, `system_theme`, `ui_scale`, `font_scale`), haptics, OpenURL, and inbound/outbound drag-and-drop.
3. **Tier 3 — Platform-Owned Surfaces (genuine OS UI handoffs):**
   - Native file pickers (Linux XDG Portal/Zenity, Android Storage Access Framework `content://`, Windows `IFileDialog`).
   - Mobile text selection handles, magnifier loupe, and floating edit menu on Android (`?android:attr/textSelectHandle*`, `android.widget.Magnifier`, `ActionMode.TYPE_FLOATING`).
   - Native Win32 `HMENU` window menu bars and context menus on Windows; OS tray menus via `SDL_Tray` on Linux & Windows; native async `AlertDialog` on Android and `TaskDialogIndirect` on Windows.

```mermaid
flowchart TD
    App["App Code (examples/demo, user apps)"] --> Core["Core Sati (src/*.odin, zero SDL imports)"]

    subgraph CorePkg["Tier 1: Pure Odin Toolkit Core"]
        Core --> Input["input.odin / touch.odin"]
        Core --> Text["text_edit.odin / text_bridge.odin"]
        Core --> Dialogs["native_dialogs.odin / native_menu.odin"]
        Core --> A11y["accessibility.odin"]
        Core --> Prep["prepaint.odin / layout/ / widgets*.odin"]
    end

    PlatformSeam["src/platform.odin (Platform_Services vtable + Metrics + Mock)"]
    CorePkg <--> PlatformSeam

    PlatformSeam --> Headless["Headless Test Backend (deterministic mocks, 0 leaks)"]
    PlatformSeam --> SDLBackend["src/platform_sdl.odin (SDL3 3.4.20 shared events, dialogs, tray, clipboard, IO)"]

    SDLBackend --> Linux["src/platform_linux.odin (Primary Selection, CreatePopupWindow, AccessKit Unix)"]
    SDLBackend --> Windows["src/platform_windows.odin (SetWindowSubclass, HMENU, UXTheme, TaskDialogIndirect, AccessKit Win32)"]
    SDLBackend --> Android["src/platform_android.odin (JNI bridge, Surface pause/resume)"]

    Android <--> JavaShim["native/android/java/org/satiphoenix/ (SatiActivity, SatiTextBridge, SatiSelectionOverlay, SatiAccessibility)"]
    Linux <--> VendorAccessKit["vendor/accesskit/ (libaccesskit.a / accesskit.lib)"]
    Windows <--> VendorAccessKit
    SDLBackend <--> VendorSDL["vendor/sdl3/ (SDL3 3.4.20, SDL3_ttf, SDL3_image)"]
```

### Linux / Android / Windows Feature Coverage Matrix

| Capability | Linux | Android | Windows | Backing Owner |
| --- | --- | --- | --- | --- |
| **Buttons, sliders, tabs, lists, tables, trees** | Sati core | Sati core | Sati core | Tier 1 (`widgets*.odin`) |
| **Touch tap/slop, inertial fling, pinch** | Sati core | Sati core | Sati core | Tier 1 (`touch.odin`, `prepaint.odin`) |
| **File & folder picker (Open / Save / Folder)** | **SDL3 native** (XDG Portal / Zenity) | **SDL3 native** (SAF `content://` + `SDL.IOFromFile`) | **SDL3 native** (`IFileDialog`) | Tier 3 (`platform_sdl.odin` -> `sdl3_dialog.odin`) |
| **Text entry & IME** | **SDL3 native** (`text-input-v3` / IBus / Fcitx) | **Java 17 shim** (`SatiInputConnection` replacing `SDLDummyEdit`) | **SDL3 native** (IMM32 / TSF) | Tier 2 (`text_bridge.odin` + SDL3/Java) |
| **Text selection handles & magnifier** | Mouse drag in Sati | **Java 17 shim** (system teardrop handles + `Magnifier` + haptics) | Mouse drag in Sati | Tier 3 on Android (`SatiSelectionOverlay.java`); Tier 1 selection state |
| **Text edit context menu** | Sati popup (+ Primary middle-click paste) | **Java 17 shim** (`ActionMode.TYPE_FLOATING`) | **Win32 `HMENU`** (`TrackPopupMenuEx`) | Tier 3 (`HMENU` / `ActionMode`); Sati popup on Linux |
| **Window menu bar & context menus** | Sati menus (+ `SDL.CreatePopupWindow`) | Sati menus + optional Java `PopupMenu` | **Win32 `HMENU`** (`SetMenu` + `WM_COMMAND`; Sati fallback on `.BORDERLESS`) | Tier 3 on Windows; Tier 1 + OS popup window on Linux |
| **Alerts / message boxes** | Sati `modal()` fallback | **Java 17 shim** (async `AlertDialog.Builder`) | **Win32** (async `TaskDialogIndirect`) | Tier 3 on Android/Windows; Tier 1 fallback on Linux |
| **Color picker** | Sati widget / app UI | Sati widget / app UI | Optional Win32 `ChooseColorW` | Tier 1 default; optional Win32 dialog |
| **Accessibility (screen readers)** | **AccessKit C** (AT-SPI2 -> Orca) | **Java 17 shim** (`AccessibilityNodeProvider` -> TalkBack) | **AccessKit C** (UIA -> Narrator, NVDA) | Tier 2 (`accessibility.odin` + AccessKit/Java) |
| **System tray / notification area** | **SDL3 native** (`SDL_Tray` / SNI) | N/A | **SDL3 native** (`SDL_Tray`) | Tier 3 (`native_menu.odin` -> `sdl3_tray.odin`) |
| **Clipboard** | **SDL3 native** (UTF-8 + MIME + Primary Selection) | **SDL3 native** (UTF-8 text) | **SDL3 native** (UTF-8 + MIME) | Tier 2 (`sdl3_clipboard.odin`) |
| **Drag-and-drop** | Inbound: **SDL3** (`DROP_*`); Outbound: later Wayland/X11 | Inbound: **SDL3** (`onNativeDropFile`) | Inbound: **SDL3**; Outbound: Win32 COM `DoDragDrop` | Tier 2 (`drag_n_drop.odin` + OS) |
| **Lifecycle, safe area, IME insets, Back, Dark mode** | **SDL3** (`GetSystemTheme`, `OpenURL`) | **SDL3 `AddEventWatch` + Java 17** (`WindowInsets`, `OnBackInvokedCallback`) | **SDL3** (`GetSystemTheme`, `OpenURL`) + Win32 `DWM` / `UXTheme` | Tier 2 (`platform.odin` + OS shims) |

### Repository File Layout Map

```text
src/
  # Existing files (modified per Subsystem sections below)
  app.odin                  # Platform_Services vtable, EventWatch lifecycle, async queue drain
  input.odin                # Pointer_Kind, Touch_*/Pinch/Navigation_Back/Text_Command/A11y_Action events, rich Platform_Output
  text_edit.odin            # Unified Text_Command pipeline, semantic Text_Input_Config, primary selection & edit menu hooks
  prepaint.odin             # Scroll velocity/fling integration, keyboard-inset-aware focus_bounds_reveal
  ui.odin                   # Lightweight scratch accessibility metadata hooks on Element / Element_Frame
  theme.odin                # Theme_Mode.System resolving against Platform_Metrics.system_theme
  renderer.odin             # gpu_suspend_surface, gpu_resume_surface, gpu_trim_memory
  widgets.odin              # Back dismissal on overlays, popup-window support hooks, a11y annotations
  widgets_controls.odin     # input_kind wiring (.Search/.Number), captures_touch_drag, a11y annotations
  widgets_collections.odin  # Touch fling integration, a11y grid/tree/list semantics
  platform_sdl.odin         # Implements SDL3 Platform_Services: touch/pinch/insets/theme events, dialogs, tray, MIME/primary clipboard

  # New Core Odin files (strictly zero vendor/sdl3 imports)
  platform.odin             # Platform_Services, Platform_Capabilities, Platform_Metrics, Haptic_Kind, headless mocks
  touch.odin                # Touch state machine, slop, velocity estimator, inertial fling, long press
  text_bridge.odin          # Text_Bridge_Snapshot, UTF-8 <-> UTF-16 conversion, Text_Command_Queue, line/cluster hit cache
  native_dialogs.odin       # Immediate-mode Dialog_Handle + polling (open/save/folder/alert/color) + Platform_File (SDL_IOFromFile)
  native_menu.odin          # Declarative Menu_Bar/Menu_Entry, structural FNV-64a diffing, Tray_Icon handle, popup menu API
  accessibility.odin        # Retained A11y_Tree, incremental node hashing/diffing, A11y_Action_Queue

  # New Platform-Specific Odin backends (only files besides renderer/fonts/image/platform_sdl allowed to touch OS/vendor)
  platform_linux.odin       # #+build linux (ODIN_PLATFORM_SUBTARGET != .Android): AccessKit Unix, CreatePopupWindow, Primary Selection
  platform_android.odin     # #+build linux (ODIN_PLATFORM_SUBTARGET == .Android): JNI bridge + cached jclass/jmethodID refs
  platform_windows.odin     # #+build windows: core:sys/windows SetWindowSubclass, HMENU, UXTheme/DWM dark mode, TaskDialogIndirect, AccessKit Win32

native/
  android/java/org/satiphoenix/
    SatiActivity.java         # Subclasses SDLActivity: WindowInsets IME, OnBackInvokedCallback, suppress SDLDummyEdit, AlertDialog, PopupMenu
    SatiTextBridge.java       # View + SatiInputConnection (surrounding text, composing, CursorAnchorInfo) + ActionMode.TYPE_FLOATING
    SatiSelectionOverlay.java # OS teardrop handle drawables + android.widget.Magnifier + HapticFeedbackConstants
    SatiAccessibility.java    # android.view.accessibility.AccessibilityNodeProvider (zero AndroidX)

vendor/
  accesskit/                # accesskit.odin, accesskit__foreign.odin, accesskit.h, rebuild.sh, linux-amd64/libaccesskit.a, windows-amd64/accesskit.lib

examples/demo/
  layout.odin               # Use sati.get_safe_area_insets() + sati.Theme_Mode.System; drop direct SDL safe-area call
  android/
    build.py                # Compile native/android/java/org/satiphoenix/*.java via javac -> d8 (~15 lines, zero Gradle)
    AndroidManifest.xml     # Activity -> org.satiphoenix.SatiActivity, adjustResize, enableOnBackInvokedCallback="true"
```

---

## 3. Subsystem 1: Platform Seam, Mobile Lifecycle, Insets & Theme

### 3.1 Strict Isolation Invariant

Core files in `src/` (`app.odin` API layer aside from backend wiring, `input.odin`, `touch.odin`, `text_edit.odin`, `text_bridge.odin`, `prepaint.odin`, `paint.odin`, `ui.odin`, `widgets*.odin`, `native_dialogs.odin`, `native_menu.odin`, `accessibility.odin`, `platform.odin`) **must never import `vendor/sdl3` or OS packages** (`core:sys/windows`, JNI, AccessKit). All OS interaction crosses `Platform_Services` so `odin test src -linker:lld` runs 100% deterministically in headless mode with Odin's tracking allocator catching leaks.

### 3.2 Core Types (`src/platform.odin`)

```odin
package sati

Platform_Capability :: enum u8 {
	Native_File_Dialog,
	Native_Folder_Dialog,
	Native_Alert,
	Native_Color_Picker,
	Native_Menu_Bar,
	Native_Context_Menu,
	Native_Edit_Menu,
	Native_Selection_Handles,
	System_Tray,
	Primary_Selection,
	Clipboard_MIME,
	Touch_Screen,
	Haptics,
	Popup_Windows,
	Accessibility,
}

Platform_Capabilities :: bit_set[Platform_Capability; u32]

Platform_Metrics :: struct {
	safe_area:        Insets,     // System bars, display cutouts / notches in logical UI units
	keyboard_inset:   f32,        // Bottom occlusion of on-screen IME in logical UI units
	keyboard_visible: bool,
	system_theme:     Theme_Mode, // Resolved .Dark or .Light reported by OS
	ui_scale:         f32,        // Coordinate divisor (1.0 desktop; display scale on Android)
	font_scale:       f32,        // OS user font accessibility multiplier (1.0 default)
	reduced_motion:   bool,
	is_tablet:        bool,
}

Haptic_Kind :: enum u8 {
	Tap,
	Long_Press,
	Text_Handle_Move,
	Selection_Tick,
	Confirm,
	Reject,
}

@(private)
Platform_Services :: struct {
	data:                    rawptr,
	capabilities:            proc(data: rawptr) -> Platform_Capabilities,
	metrics:                 proc(data: rawptr) -> Platform_Metrics,
	apply_output:            proc(state: ^State),
	drain_async:             proc(state: ^State) -> (woke: bool),
	has_pending_async:       proc(data: rawptr) -> bool,

	// Clipboard
	set_clipboard_text:      proc(data: rawptr, text: string) -> bool,
	get_clipboard_text:      proc(data: rawptr, allocator: mem.Allocator) -> (string, bool),
	has_clipboard_text:      proc(data: rawptr) -> bool,
	set_primary_selection:   proc(data: rawptr, text: string) -> bool,
	get_primary_selection:   proc(data: rawptr, allocator: mem.Allocator) -> (string, bool),
	set_clipboard_data:      proc(data: rawptr, mime_types: []string, payload_cb: Clipboard_Provide_Proc, user_data: rawptr) -> bool,
	get_clipboard_data:      proc(data: rawptr, mime_type: string, allocator: mem.Allocator) -> ([]u8, bool),

	// Native dialogs (async handles managed in native_dialogs.odin)
	show_file_dialog:        proc(state: ^State, req: File_Dialog_Request) -> bool,
	show_alert:              proc(state: ^State, req: Alert_Request) -> bool,
	show_color_picker:       proc(state: ^State, req: Color_Dialog_Request) -> bool,

	// Menus, popups & system tray
	sync_menu_bar:           proc(state: ^State, spec: ^Menu_Bar_Spec, spec_hash: u64),
	show_popup_menu:         proc(state: ^State, req: Popup_Menu_Request) -> bool,
	tray_create:             proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID,
	tray_sync:               proc(state: ^State, tray: Tray_ID, tooltip: string, entries: []Menu_Entry, spec_hash: u64) -> bool,
	tray_destroy:            proc(state: ^State, tray: Tray_ID),

	// Bidirectional text bridge (native IME / mobile handles / floating edit menu)
	text_bridge_sync:        proc(state: ^State, snap: ^Text_Bridge_Snapshot),
	text_bridge_edit_menu:   proc(state: ^State, show: bool, anchor: Bounds),

	// Accessibility
	a11y_is_active:          proc(data: rawptr) -> bool,
	a11y_push_update:        proc(state: ^State, update: ^A11y_Tree_Update),
	a11y_update_focus:       proc(state: ^State, window_focused: bool),

	// Shell & mobile hardware hooks
	trigger_haptic:          proc(data: rawptr, kind: Haptic_Kind) -> bool,
	open_url:                proc(data: rawptr, url: string) -> bool,
	show_window_system_menu: proc(state: ^State, pos: [2]f32) -> bool,
	send_system_back:        proc(state: ^State),
	set_back_intercept:      proc(state: ^State, intercept: bool),

	shutdown:                proc(data: rawptr),
}
```

Headless contexts (`init_headless`) install a deterministic in-memory mock implementation of `Platform_Services` that stores simulated metrics, clipboard buffers, MIME payloads, mock dialog queues, menu invocation queues, and recorded haptic/URL/text-bridge/accessibility calls so every layer is unit-tested cleanly.

### 3.3 Mobile Lifecycle State Machine (`SDL.AddEventWatch`)

Per [vendor/sdl3/sdl3_events.odin:11-35](../vendor/sdl3/sdl3_events.odin#L11-L35), `.TERMINATING`, `.LOW_MEMORY`, `.WILL_ENTER_BACKGROUND`, `.DID_ENTER_BACKGROUND`, `.WILL_ENTER_FOREGROUND`, and `.DID_ENTER_FOREGROUND` **must** be processed inside an `SDL.AddEventWatch` callback rather than waiting for `SDL.PollEvent()`, because Android may pause the native activity thread immediately after `onPause()` returns.

```mermaid
stateDiagram-v2
    [*] --> Active: "init_platform() + AddEventWatch()"
    Active --> Suspending: "WILL_ENTER_BACKGROUND (wait GPU idle)"
    Suspending --> Backgrounded: "DID_ENTER_BACKGROUND (release window swapchain claim)"
    Backgrounded --> Resuming: "WILL_ENTER_FOREGROUND (reclaim window swapchain)"
    Resuming --> Active: "DID_ENTER_FOREGROUND (redraw_frames = 2 + request_frame)"
    Active --> Active: "LOW_MEMORY -> trim GPU scratch/glyph/font caches"
    Backgrounded --> Terminating: "TERMINATING -> ordered shutdown"
    Active --> Terminating: "QUIT / WINDOW_CLOSE_REQUESTED"
```

#### GPU Lifecycle Rules (`src/renderer.odin` + `src/app.odin`)

- Add `app_backgrounded: bool` and `surface_suspended: bool` to `State`.
- Add three explicit helpers in `src/renderer.odin`:
  - `gpu_suspend_surface(renderer: ^Renderer)`: calls `SDL.WaitForGPUIdle(device)` then `SDL.ReleaseWindowFromGPUDevice(device, window)`, setting `surface_suspended = true`. Pipelines, `atlas.pages` CPU pixel buffers, and `image_pool` CPU metadata remain intact—no full reload unless the Vulkan device itself is lost.
  - `gpu_resume_surface(renderer: ^Renderer) -> bool`: calls `SDL.ClaimWindowForGPUDevice(device, window)` + re-checks `SDL.GetGPUSwapchainTextureFormat` (recreating `present_pipeline` if format changed) and restores `present_mode`. If claim fails (Android destroyed the `GPUDevice` too), falls through cleanly to existing `gpu_recover_device(renderer)`.
  - `gpu_trim_memory(renderer: ^Renderer, fonts: ^Fonts)`: waits idle, releases `gpu.offscreen_texture`, frees oversized `atlas.raster_pixels` scratch, and prunes stale font run cache entries (`font_runs_prune`).
- In `get_frame_deadline_at` ([src/app.odin:958-989](../src/app.odin#L958-L989)) and `present_frame` ([src/app.odin:1146-1183](../src/app.odin#L1146-L1183)), when `state.app_backgrounded || state.surface_suspended`, return immediately with `present_skip_transient = true` (do not acquire swapchain textures and **never** increment `state.frame_failures` while backgrounded).
- **Thread-safety note for `SDL.AddEventWatch`:** On Android, SDL dispatches `onPause`/`onResume` on the Android Java/UI thread or SDL thread depending on `SDL_HINT_ANDROID_BLOCK_ON_PAUSE`. Guard lifecycle flag transitions and `surface_suspended` handoff with an atomic/mutex lock if the watcher runs off the render thread, completing GPU wait/release before returning from `DID_ENTER_BACKGROUND` when running on the owning thread or flagging immediate pre-present suspend on the next safe point.

### 3.4 Metrics, Safe Areas, System Theme & `Navigation_Back`

- **Window & System Events handled in `src/platform_sdl.odin`:**
  - `.WINDOW_SAFE_AREA_CHANGED` -> update `state.metrics.safe_area` via `SDL.GetWindowSafeArea` normalized by `ui_scale`.
  - `.SCREEN_KEYBOARD_SHOWN` / `.SCREEN_KEYBOARD_HIDDEN` + Android `WindowInsets.Type.ime()` callback -> update `keyboard_inset` and `keyboard_visible`, trigger `request_frame`.
  - `.SYSTEM_THEME_CHANGED` -> query `SDL.GetSystemTheme()` (`.DARK` / `.LIGHT`), refresh `metrics.system_theme`, notify `platform_windows.odin` (UXTheme/DWM dark mode) if on Windows, and trigger `request_frame`.
  - `.WINDOW_DISPLAY_SCALE_CHANGED` / `.DISPLAY_CONTENT_SCALE_CHANGED` -> update `ui_scale` and `layout.pixel_density`.
- **`Theme_Mode.System` in `src/theme.odin`:**
  - Add `.System` to `Theme_Mode`. Update `get_palette(ctx)` to check `state.metrics.system_theme` when `state.theme_mode == .System` (defaulting to `.Dark` if `.UNKNOWN` / headless unless overridden in mock metrics).
- **Back Navigation & Android Predictive Back (`API 33+`):**
  - Enable `SDL.SetHint(SDL.HINT_ANDROID_TRAP_BACK_BUTTON, "1")` on Android so `AC_BACK` arrives as an SDL key event rather than silently closing the Activity.
  - Translate `SDL.Scancode.AC_BACK` `.KEY_DOWN` in `platform_sdl.odin` to `Input_Event{kind = .Navigation_Back}`.
  - Dispatch order in `route_input_events`:
    1. If `text_edit.composition.active`, clear composition and mark consumed.
    2. Else if `interaction.active_scope_id.id != 0` (`modal`, `popover`, `dropdown`, `context_menu`), route `Navigation_Back` to `active_scope_id`.
    3. Else expose unconsumed event to `back_pressed(ctx) -> bool`.
    4. If still unconsumed at `end_frame`, call `platform_services.send_system_back(state)` (calling `SDL.SendAndroidBackButton()`).
  - **Predictive Back optimization (`set_back_intercept`):** Apps on Android 13+ (`android:enableOnBackInvokedCallback="true"`) only get smooth predictive back-to-home animations when the Activity doesn't unconditionally intercept Back at root level. At `end_frame`, set `intercept_back = (interaction.active_scope_id.id != 0 || state.app_handles_back)` and sync it to `SatiActivity`'s registered `OnBackInvokedCallback`.
- **New Public Helpers:**
  - `get_safe_area_insets(ctx: ^Context = nil) -> Insets`
  - `get_keyboard_inset(ctx: ^Context = nil) -> f32`
  - `is_keyboard_visible(ctx: ^Context = nil) -> bool`
  - `get_platform_capabilities(ctx: ^Context = nil) -> Platform_Capabilities`
  - `trigger_haptic(kind: Haptic_Kind, ctx: ^Context = nil) -> bool`
  - `open_url(url: string, ctx: ^Context = nil) -> bool`
  - `show_window_system_menu(position: [2]f32, ctx: ^Context = nil) -> bool`
  - `back_pressed(ctx: ^Context = nil) -> bool`
  - `set_back_navigation_handled(handled: bool, ctx: ^Context = nil)`

---

## 4. Subsystem 2: Unified Pointer, Touch Gestures & Inertial Scrolling

### 4.1 SDL Input Cleanliness

- Explicitly call `SDL.SetHint(SDL.HINT_TOUCH_MOUSE_EVENTS, "0")` in `init_sdl_video()` ([src/app.odin:475-492](../src/app.odin#L475-L492)) so Android/touchscreen devices emit clean `.FINGER_DOWN`, `.FINGER_MOTION`, `.FINGER_UP`, `.FINGER_CANCELED`, and `.PINCH_*` events rather than synthesizing fake mouse events. Keep ignoring `SDL.TOUCH_MOUSEID` in mouse branches as defense in depth.
- In `platform_sdl.odin`, convert SDL normalized touch coordinates (`event.tfinger.x`, `event.tfinger.y` in `[0..1]`) to Sati logical UI coordinates using the window's logical viewport size (`[2]f32{event.tfinger.x * state.layout.viewport.x, event.tfinger.y * state.layout.viewport.y}` when active, or `SDL.GetWindowSize / ui_scale`).
- Track active pointer device kind in `Interaction`: whenever the most recent pointer event came from `.Touch`, **clear `interaction.hovered_target_id = {}`** after press release so buttons do not stay visually stuck in a hover highlight on touchscreens.

### 4.2 Core Data Model (`src/input.odin` & `src/touch.odin`)

```odin
Pointer_Kind :: enum u8 {
	Mouse,
	Touch,
	Pen,
}

Touch_Gesture_Phase :: enum u8 {
	Idle,
	Pending_Tap,   // Finger down; within slop & before long-press deadline
	Control_Drag,  // Claimed by control with captures_touch_drag (slider, splitter, scrollbar, text drag)
	Scroll_Drag,   // Exceeded slop over scrollable ancestor; scrolling directly
	Long_Pressed,  // Long-press fired without exceeding slop
}

// Constants in src/touch.odin
TOUCH_SLOP_DP:      f32 : 8.0
LONG_PRESS_NS:      u64 : 450_000_000
DOUBLE_TAP_NS:      u64 : 300_000_000
DOUBLE_TAP_SLOP_DP: f32 : 24.0
FLING_MIN_VELOCITY: f32 : 60.0
FLING_MAX_VELOCITY: f32 : 6000.0
FLING_FRICTION:     f32 : 4.2   // Exponential damping v(t) = v0 * exp(-k * t)
FLING_STOP_SPEED:   f32 : 10.0  // px/sec cutoff -> snap & stop frame requests
```

Key extensions:
- `Input_Event_Kind`: add `.Touch_Down`, `.Touch_Move`, `.Touch_Up`, `.Touch_Cancel`, `.Pinch`, `.Navigation_Back`, `.Text_Command`, `.A11y_Action`.
- `Input_Event`: add `pointer_kind: Pointer_Kind`, `pointer_id: u64`, `pinch_scale: f32`.
- `Interaction_Config`: add `captures_touch_drag: bool` (defaults `false`; set `true` by `slider`, `splitter`, `scrollbar`, `drag_source`, and mouse-style selection).
- `Response`: add `long_pressed: bool`, `press_pointer_kind: Pointer_Kind`, `pinch_scale: f32`.

### 4.3 Touch Arbitration & Inertial Fling State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Pending_Tap: "Touch_Down (record origin, target, 8-sample ring buffer; stop active fling)"
    Pending_Tap --> Idle: "Touch_Cancel (abort, zero press)"
    Pending_Tap --> Idle: "Touch_Up -> synthetic Pointer_Down + Pointer_Up click (unless stopped fling)"
    Pending_Tap --> Long_Pressed: "now >= down_ns + 450ms (trigger Long_Press haptic, emit long_pressed = true)"
    Pending_Tap --> Control_Drag: "dist >= 8dp AND target.captures_touch_drag"
    Pending_Tap --> Scroll_Drag: "dist >= 8dp AND scrollable clip exists"
    Control_Drag --> Idle: "Touch_Up / Touch_Cancel -> release capture"
    Scroll_Drag --> Idle: "Touch_Up -> compute velocity; launch Scroll_Fling if speed >= 60dp/s"
    Long_Pressed --> Control_Drag: "touch_text_selection active -> drive drag"
    Long_Pressed --> Idle: "Touch_Up"
```

Crucial behavioral rules:
1. **Tap-to-stop a flinging list:** If `Touch_Down` lands while `touch_momentum.active` is moving faster than `FLING_MIN_VELOCITY`, immediately stop momentum and mark `stopped_fling = true` so lifting the finger (`Touch_Up`) does **not** accidentally activate the row underneath!
2. **Scroll vs. button tap arbitration:** Pressing a `button`, `checkbox`, or list item inside a `scroll_pane` / `virtual_list` holds press visually only after either release (if still within slop) or immediately cancels visual hold once drag moves `>= TOUCH_SLOP_DP` (`8.0` dp) and promotes to `Scroll_Drag`.
3. **Exponential fling decay (`src/prepaint.odin` / `src/touch.odin`):** Velocity is sampled across the last `100ms` window (`Touch_Velocity_Sample` ring buffer) on `Touch_Up`. Every `prepare_frame` integrates `v *= math.exp(-FLING_FRICTION * state.frame_dt)` and calls `scroll_axis` (preserving nested `scroll_handoff` across parent scroll panes!), requesting another frame until `math.hypot(v.x, v.y) < FLING_STOP_SPEED`.
4. **Long-press timer:** On `Touch_Down` in `OnDemand` FPS mode, schedule `request_frame_at(state, down_ns + LONG_PRESS_NS)` so long-press wakes cleanly with zero CPU spin.
5. **Keyboard-avoidance reveal (`src/prepaint.odin:335-365`):** Update `focus_bounds_reveal` so for scroll containers intersecting the bottom region `[viewport.y - metrics.keyboard_inset, viewport.y]`, the effective bottom edge is `min(parent.y + parent.height, layout.viewport.y - metrics.keyboard_inset - 8.0)`. Focused `text_input` fields automatically scroll cleanly above the soft keyboard without app boilerplate.

---

## 5. Subsystem 3: Bidirectional `Text_Bridge` & Android Pure Java 17 Native Bridge

### 5.1 Unified `Text_Command` Pipeline (`src/text_edit.odin`)

Today, `text_input()` processes keyboard shortcuts and IME events in an inline `switch` ([src/text_edit.odin:1130-1463](../src/text_edit.odin#L1130-L1463)). We extract a shared command model so keyboard shortcuts, desktop edit context menus, Android `SatiInputConnection`, Android `ActionMode`, and Accessibility actions all flow through **one** UTF-8-safe, undo-coherent implementation:

```odin
Text_Input_Kind :: enum u8 {
	Text,
	Name,
	Email,
	Username,
	Password,
	Number,
	Search,
	URL,
}

Text_Capitalization :: enum u8 {
	Default,    // Inherit platform/input_kind default
	None,
	Sentences,
	Words,
	Characters,
}

Text_Return_Key :: enum u8 {
	Default,
	Done,
	Search,
	Next,
	Send,
	Go,
}

// Added to Text_Input_Config:
//   input_kind:     Text_Input_Kind,
//   capitalization: Text_Capitalization,
//   autocorrect:    Maybe(bool),
//   return_key:     Text_Return_Key,
```

- `search_input` ([src/widgets_controls.odin](../src/widgets_controls.odin)) sets `input_kind = .Search` and `return_key = .Search` automatically; `number_input` sets `input_kind = .Number` (disabling autocorrect by default).
- In `src/platform_sdl.odin`, replace `SDL.StartTextInput(window)` with `SDL.StartTextInputWithProperties(window, props)` setting `SDL.PROP_TEXTINPUT_TYPE_NUMBER`, `SDL.PROP_TEXTINPUT_CAPITALIZATION_NUMBER`, `SDL.PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN`, and `SDL.PROP_TEXTINPUT_MULTILINE_BOOLEAN`.

```odin
Text_Command_Kind :: enum u8 {
	Commit_Text,             // UTF-8 string; replaces active composition or selection
	Set_Composition,         // UTF-8 preedit + clause start/end (codepoints/UTF-16 normalized)
	Finish_Composition,      // Commit current preedit as real text
	Replace_Range_UTF16,     // Android/A11y range replace [start_u16, end_u16) + text
	Delete_Surrounding_UTF16,// Android InputConnection.deleteSurroundingText / InCodePoints
	Set_Selection_UTF16,     // (anchor_u16, cursor_u16) -> snaps cleanly around surrogate pairs
	Set_Composing_Region_UTF16,
	Drag_Handle,             // (which: Start|End|Caret, window_pos_dp: [2]f32)
	Cut,
	Copy,
	Paste,
	Select_All,
	Undo,
	Redo,
	Submit,
	Dismiss_Edit_Menu,
}
```

Every asynchronous OS text command carries `target_owner: Element_ID` and `expected_revision: u64`. If the focused widget changed or the app mutated the string externally since the snapshot (`revision != state.text_edit.external_or_edit_revision`), stale OS-thread mutations are rejected cleanly (except explicit `.Cut`/`.Copy`/`.Paste`/`.Select_All` user actions triggered directly).

### 5.2 Desktop Edit Context Menu & Linux Primary Selection (`src/text_edit.odin`)

- Right-clicking any `text_input` or `selectable_text` opens a standard Edit context menu (`Undo`, `Redo`, separator, `Cut`, `Copy`, `Paste`, separator, `Select All` — filtered cleanly by `config.read_only`, `config.password`, selection emptiness, and `has_clipboard_text`).
  - On Windows -> routes through `show_popup_menu` -> **Win32 `HMENU`** (`TrackPopupMenuEx`).
  - On Linux -> routes through Sati menu (`SDL.CreatePopupWindow` / floating overlay).
- **Linux Primary Selection:**
  - When `Platform_Capability.Primary_Selection` is supported and `!config.password`, updating a non-empty selection updates SDL Primary Selection (`set_primary_selection`), and middle-clicking in an editable non-read-only `text_input` moves the caret to the click point and pastes from Primary Selection.

### 5.3 UTF-8 <-> UTF-16 Boundary & Immutable Snapshot (`src/text_bridge.odin`)

Because Sati uses **UTF-8 byte offsets** everywhere while Android (`CharSequence` / `Editable` / `Selection` / `InputConnection`) and Windows/AccessKit APIs use **UTF-16 code units**, non-BMP characters (such as 4-byte emoji taking 2 UTF-16 surrogate code units) will crash or slice invalid UTF-8 if mapped linearly.

`src/text_bridge.odin` provides **one canonical, tested translation layer**:
- `utf8_byte_to_utf16_unit(s: string, byte_offset: int) -> int`: snaps `byte_offset` to UTF-8 rune boundary, counts `1` UTF-16 unit for `r < 0x10000` and `2` units for `r >= 0x10000`.
- `utf16_unit_to_utf8_byte(s: string, u16_offset: int, snap_forward: bool = false) -> int`: walks runes accumulating UTF-16 units; if `u16_offset` lands in the middle of a surrogate pair (`step == 2`), snaps cleanly to rune start (or rune end if `snap_forward`) so a mid-emoji byte slice is impossible.
- `utf16_range_len(s: string) -> int`: cached/computed UTF-16 code unit count for the field.

#### `Text_Bridge_Snapshot` Structure

Published under a mutex at `end_frame()` **only when `snapshot_revision` or window-space bounds changed**:

```odin
Text_Bridge_Snapshot :: struct {
	revision:            u64,       // Monotonically incremented on text/sel/comp/focus/geom change
	owner:               Element_ID,
	active:              bool,      // A text_input (or selectable_text for selection menu) is focused
	editable:            bool,
	password:            bool,
	multiline:           bool,
	input_kind:          Text_Input_Kind,
	capitalization:      Text_Capitalization,
	autocorrect:         bool,
	return_key:          Text_Return_Key,

	// UTF-8 copy (masked with bullets when password == true for IME safety? NO: password fields expose length & bullets to handles, NEVER real secret text to IME surrounding queries unless OS keyboard expects typed chars; specifically getTextBeforeCursor returns masked or empty on password!)
	text_utf8:           string,
	sel_start_u16:       i32,
	sel_end_u16:         i32,
	comp_start_u16:      i32,       // -1 when no active composition
	comp_end_u16:        i32,

	// Action availability for OS Floating ActionMode / Edit Menu
	can_cut, can_copy, can_paste, can_select_all: bool,

	// Physical window pixel coordinates (scaled by ui_scale * window_density or Android display scale -> Surface px)
	field_bounds_px:     [4]f32,    // clip viewport [x, y, w, h]
	caret_rect_px:       [4]f32,    // [x, y, w, h]
	sel_start_handle_px: [4]f32,    // Bottom edge + height of start glyph
	sel_end_handle_px:   [4]f32,    // Bottom edge + height of end glyph
	sel_union_rect_px:   [4]f32,    // Union bounds of visible selection for ActionMode avoiding content
	show_handles:        bool,      // True on touch selection; false during mouse/keyboard editing
	show_edit_menu:      bool,      // Request floating ActionMode on double-tap / long-press / handle tap
}
```

*(Note on `password` security: when `snap.password` is true, `text_utf8` held for IME `getTextBeforeCursor` uses bullet masking or length tracking and disables `can_copy`/`can_cut`, never leaking plaintext passwords to accessibility/IME logs.)*

### 5.4 Two-Thread Android Synchronization Protocol

On Android, **Odin/`SDL_main` runs on `SDLThread`**, while Android invokes `SatiInputConnection`, `ActionMode`, `WindowInsets`, and `SatiAccessibility` **synchronously on the Android `UI Thread`**. Blocking the UI thread for `SDLThread` causes deadlocks during `onPause()` and Android ANRs.

```mermaid
sequenceDiagram
    participant UI as "Android UI Thread (SatiTextBridge / IME / ActionMode)"
    participant Shared as "Mutex Snapshot & Command Queue (C/JNI)"
    participant SDL as "SDLThread (Odin Event Loop & Renderer)"

    SDL->>Shared: "end_frame() -> publish immutable Text_Bridge_Snapshot (revision N)"
    SDL->>UI: "CallObjectMethod (post Runnable): syncTextBridge(revision N)"
    UI->>Shared: "getTextBeforeCursor / getSurroundingText -> O(1) lock read"
    Note over UI,SDL: "UI Thread NEVER waits on SDLThread"
    UI->>Shared: "commitText / setSelection / ActionMode.Paste -> push Text_Command(rev N)"
    UI->>SDL: "nativeWakeFrame() -> SDL.PushEvent(frame_wake_event)"
    SDL->>Shared: "prepare_frame() -> drain Text_Command_Queue"
    SDL->>SDL: "Apply edit, shape, scroll, update Text_Bridge_Snapshot (rev N+1)"
```

### 5.5 Android Pure Java 17 Classes (`native/android/java/org/satiphoenix/`)

Zero Gradle, zero AndroidX—uses standard Android SDK API 29–36 classes present in `android.jar` (`MIN_API = 29`, matching `examples/demo/android/build.py`):

1. **`SatiActivity.java` (`extends org.libsdl.app.SDLActivity`):**
   - `onCreate`: configures edge-to-edge & `View.setOnApplyWindowInsetsListener` + `WindowInsetsAnimation.Callback` (API 30+ guarded with `Build.VERSION.SDK_INT >= 30`, falling back to `WindowInsets.getSystemWindowInsetBottom()` / `ime()` height on API 29) -> calls `nativeOnInsetsChanged(left, top, right, bottom, imeBottomPx)`.
   - `OnBackInvokedCallback` (API 33+): dynamically registers/unregisters via `setBackIntercept(boolean)` so OS predictive-back gesture animates cleanly when Sati is at the root with no open overlay or handler.
   - Attaches `SatiTextBridge` (focusable invisible 0x0 or matched-bounds `View` placed in `SDLActivity.mLayout`) and `SatiSelectionOverlay` (transparent match-parent `View` above `SDLSurface` drawing **only** native OS teardrop handles and OS `Magnifier`).
   - **Critical override:** overrides `showTextInput(int x, int y, int w, int h, int hint)` as a no-op so SDL's stock `SDLDummyEdit` / `SDLInputConnection` **never** activates or competes for `InputMethodManager` focus.
   - Helpers called from Odin over JNI: `showAlertAsync(long handle, String title, String msg, int severity, String[] buttons)` (`AlertDialog.Builder` posting result back via `nativeOnAlertResult`), `showPopupMenuAsync(...)` (`android.widget.PopupMenu`), `performHaptic(int kind)` (`HapticFeedbackConstants`).
2. **`SatiTextBridge.java` (`extends View`):**
   - `onCheckIsTextEditor()` returns `true` when `snap.editable`.
   - `onCreateInputConnection(EditorInfo outAttrs)`: fills `outAttrs.inputType` & `imeOptions` (`TYPE_CLASS_TEXT`, `TYPE_CLASS_NUMBER`, `TYPE_TEXT_VARIATION_PASSWORD`, `TYPE_TEXT_VARIATION_EMAIL_ADDRESS`, `TYPE_TEXT_VARIATION_URI`, `TYPE_TEXT_FLAG_MULTI_LINE`, `TYPE_TEXT_FLAG_AUTO_CORRECT`, `TYPE_TEXT_FLAG_CAP_SENTENCES/WORDS/CHARACTERS`, `IME_ACTION_DONE/SEARCH/NEXT/SEND/GO`, `IME_FLAG_NO_EXTRACT_UI`), and initializes `outAttrs.initialSelStart` / `initialSelEnd` (and `setInitialSurroundingText` on API 30+) directly from `Text_Bridge_Snapshot`.
   - **`SatiInputConnection` (`extends BaseInputConnection`):** implements `getTextBeforeCursor`, `getTextAfterCursor`, `getSelectedText`, `getSurroundingText` (API 31+), `setSelection`, `setComposingRegion`, `setComposingText`, `finishComposingText`, `commitText`, `deleteSurroundingText`, `deleteSurroundingTextInCodePoints`, `performEditorAction`, `performContextMenuAction` (`android.R.id.cut/copy/paste/selectAll/undo/redo`), `beginBatchEdit`/`endBatchEdit` (coalescing multiple IME calls in a batch into ordered commands), and `requestCursorUpdates` (calling `imm.updateCursorAnchorInfo` with caret/composition matrices).
   - Syncs `InputMethodManager.updateSelection(this, selStart, selEnd, compStart, compEnd)` whenever snapshot revision changes (guarded against feedback loops by ignoring updates matching last IME-sent selection if still in flight).
   - Manages `ActionMode` with **`ActionMode.TYPE_FLOATING`** (`ActionMode.Callback2`), inflating Cut / Copy / Paste / Select All / Undo (`android.R.id.*`), plus returning `sel_union_rect_px` in `onGetContentRect()` so Android's floating toolbar never covers the selected text—and inherits OS Share / Translate / Autofill menu items automatically!
3. **`SatiSelectionOverlay.java` (`extends View`):**
   - Resolves system theme drawables via `TypedArray` using `android.R.attr.textSelectHandleLeft`, `android.R.attr.textSelectHandleRight`, and `android.R.attr.textSelectHandle` (`center`) — giving **exact Pixel/Samsung/stock Material teardrop handles**, automatically tinted to theme accent or OS accent.
   - Handles touch hit-testing strictly within handle hitboxes (returning `false` outside handles so normal touches pass straight through to `SDLSurface`).
   - While dragging a handle: (a) temporarily calls `actionMode.hide(Long.MAX_VALUE)` so the floating toolbar hides cleanly while dragging, (b) drives **`android.widget.Magnifier`** (`new Magnifier.Builder(sdlContentView).build()`) centered over the active line coordinate, (c) fires `HapticFeedbackConstants.TEXT_HANDLE_MOVE` when cursor offset changes, and (d) sends `nativeTextHandleDrag(owner, handleKind, xPx, yPx)` to Sati (which clamps/snaps across UTF-8 clusters + word/line boundaries) and reveals the `ActionMode` again on `ACTION_UP`.

#### Complete JNI Method Contract (`src/platform_android.odin`)

- Cache `jclass` (`NewGlobalRef` inside `JNI_OnLoad` or init on `SDLThread` with `SDL.GetAndroidJNIEnv()` + `FindClass` **on attached thread before worker callbacks**—avoiding JNI's classic system-classloader trap on background threads!).
- Store `JavaVM` globally via `env->GetJavaVM(&g_jvm)` so native callbacks attach/detach cleanly when needed.

| Direction | Java / Odin Symbol | Exact Purpose |
| --- | --- | --- |
| **Odin -> Java** | `SatiActivity.syncTextBridge(long rev, boolean active, ...)` | Posts snapshot state update to UI thread (`IMM` start/stop/updateSelection, show/hide handles & `ActionMode`). |
| **Odin -> Java** | `SatiActivity.setBackIntercept(boolean intercept)` | Registers/unregisters `OnBackInvokedCallback` (API 33+). |
| **Odin -> Java** | `SatiActivity.showAlertAsync(long id, String title, String msg, int kind, String[] buttons, int defBtn, int cancelBtn)` | Shows Material/System `AlertDialog`. |
| **Odin -> Java** | `SatiActivity.showPopupMenuAsync(long id, int xPx, int yPx, String[] labels, boolean[] enabled)` | Optional native Android `PopupMenu`. |
| **Odin -> Java** | `SatiActivity.performHaptic(int kind)` | Triggers `HapticFeedbackConstants`. |
| **Odin -> Java** | `SatiActivity.notifyAccessibilityUpdate(boolean active, long rootId)` | Notifies `AccessibilityManager` / `TYPE_WINDOW_CONTENT_CHANGED`. |
| **Java -> Odin** | `nativeGetTextSnapshot() -> TextSnapshotBytes/Object` | Fast mutex-locked read of latest `Text_Bridge_Snapshot` on UI thread. |
| **Java -> Odin** | `nativePushTextCommand(...)` | Enqueues `Commit_Text`, `Set_Composition`, `Replace_Range_UTF16`, `Delete_Surrounding_UTF16`, `Set_Selection_UTF16`, `Action` + wakes `SDLThread`. |
| **Java -> Odin** | `nativeTextHandleDrag(long owner, int which, float xPx, float yPx, boolean done)` | Live handle coordinate drag + releases `ActionMode` pause on `done`. |
| **Java -> Odin** | `nativeOnInsetsChanged(int l, int t, int r, int b, int imeBottomPx)` | Updates `safe_area` & `keyboard_inset`. |
| **Java -> Odin** | `nativeOnAlertResult(long id, int btnIndex)` / `nativeOnPopupMenuResult(long id, int index)` | Completes `Dialog_Handle` / `Popup_Menu` slot + wakes `SDLThread`. |
| **Java -> Odin** | `nativeGetA11yNode(long nodeId)` / `nativeGetA11yChildIds(long nodeId)` / `nativePerformA11yAction(...)` / `nativeHitTestA11y(float xPx, float yPx)` | Drives `SatiAccessibility.java` (`AccessibilityNodeProvider`). |

---

## 6. Subsystem 4: Native Dialogs, Platform File I/O, Menus, Tray & Win32 `HMENU`

### 6.1 Immediate-Mode Async Dialogs (`src/native_dialogs.odin`)

Immediate-mode UI loops cannot block waiting on OS modal file panels or async `AlertDialog` sheets without freezing rendering and event pumping (especially XDG Desktop Portal over DBus on Linux!).

```odin
Dialog_Handle :: distinct u64

Dialog_Status :: enum u8 {
	Invalid,
	Pending,
	Accepted,
	Cancelled,
	Failed,
}

File_Filter :: struct {
	name:    string, // e.g. "Images"
	pattern: string, // e.g. "png;jpg;jpeg" or "*"
}

File_Dialog_Config :: struct {
	title:            string,
	default_location: string,
	accept_label:     string,
	cancel_label:     string,
	filters:          []File_Filter,
	allow_many:       bool,
}

File_Dialog_Result :: struct {
	status:          Dialog_Status,
	paths:           []string, // POSIX paths on Linux/Windows; content:// URIs on Android
	selected_filter: int,      // -1 if unavailable
	error_message:   string,
}

Alert_Severity :: enum u8 { Info, Warning, Error }

Alert_Config :: struct {
	title:          string,
	message:        string,
	severity:       Alert_Severity,
	buttons:        []string, // Empty -> {"OK"}
	default_button: int,
	cancel_button:  int,      // -1 if none
	use_native:     bool,     // True = prefer OS dialog; fallback to Sati modal() if unsupported
}
```

Procedures:
- `open_file_dialog(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle`
- `save_file_dialog(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle`
- `open_folder_dialog(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle`
- `poll_file_dialog(handle: Dialog_Handle, allocator := context.allocator, ctx: ^Context = nil) -> (result: File_Dialog_Result, finished: bool)`
- `destroy_file_dialog_result(result: ^File_Dialog_Result, allocator := context.allocator)`
- `show_alert(config: Alert_Config, ctx: ^Context = nil) -> Dialog_Handle`
- `poll_alert(handle: Dialog_Handle, ctx: ^Context = nil) -> (button_index: int, status: Dialog_Status, finished: bool)`
- `open_color_picker(initial: RGBA, ctx: ^Context = nil) -> Dialog_Handle` / `poll_color_picker(...)`

#### Critical Lifetime & Thread-Safety Contract
- Per [vendor/sdl3/include/SDL_dialog.h:89-91](../vendor/sdl3/include/SDL_dialog.h#L89-L91), `SDL_DialogFileCallback` may run on a worker thread and **SDL frees `filelist` immediately when the callback returns**. Also, SDL requires `filters` passed to `SDL_ShowFileDialogWithProperties` to remain valid until the callback runs.
- Therefore, `native_dialogs.odin` allocates a mutex-protected `Dialog_Slot` holding cloned C filter strings for the request, deep-copies `filelist` strings into the slot inside the callback, frees request filters, marks `status`, and pushes `frame_wake_event` so `.OnDemand` apps wake immediately.
- **Alerts across platforms:**
  - **Android:** Async Java `AlertDialog` (`SatiActivity.showAlertAsync`).
  - **Windows:** Async Win32 `TaskDialogIndirect` (launched via SDL/Win32 owned thread or message-pumped wrapper keyed to parent `HWND`, falling back cleanly on failure).
  - **Linux:** Per [vendor/sdl3/include/SDL_messagebox.h:156](../vendor/sdl3/include/SDL_messagebox.h#L156), `SDL_ShowMessageBox` on X11 draws a bare-bones Xlib dialog and blocks the loop, so `show_alert` uses a Sati-rendered themed `modal()` queue automatically on Linux (`Native_Alert` capability = `false`), keeping `show_simple_fatal_error` available for pre-window startup failures.

#### Platform File I/O (`Platform_File` over `SDL.IOFromFile`)

Android SAF returns `content://...` URIs ([SDL_dialog.h:97-99](../vendor/sdl3/include/SDL_dialog.h#L97-L99)), which Odin's `os.open()` cannot open. Adding thin wrappers in `native_dialogs.odin` backed by `platform_sdl.odin`'s `SDL.IOFromFile` makes every path returned by `open_file_dialog` / `save_file_dialog` work uniformly on Linux, Windows, **and** Android:
- `platform_file_read_all(path_or_uri: string, allocator := context.allocator) -> ([]u8, bool)`
- `platform_file_write_all(path_or_uri: string, data: []u8) -> bool`

### 6.2 Declarative Native Menus, System Tray & Win32 `HMENU` (`src/native_menu.odin`)

Immediate-mode UI runs 60–120+ times per second, whereas Win32 `HMENU` and `SDL_Tray` are **retained OS object graphs**. Rebuilding them every frame flickers menus and breaks open popups.

```odin
Menu_Presentation :: enum u8 {
	Auto,    // Win32 HMENU on Windows decorated windows; Sati + PopupWindow on Linux; Sati/ActionMode on Android
	Native,  // Force OS menu where supported (fallback to Toolkit if unavailable)
	Toolkit, // Force Sati-drawn menu everywhere
}

Menu_Entry_Kind :: enum u8 {
	Item,
	Checkbox,
	Radio,
	Submenu,
	Separator,
}

Menu_Entry :: struct {
	id:       u32,         // Non-zero command ID dispatched when clicked
	kind:     Menu_Entry_Kind,
	label:    string,
	shortcut: string,      // Display string, e.g. "Ctrl+S" (tab-aligned in HMENU via "\tCtrl+S")
	checked:  bool,
	disabled: bool,
	children: []Menu_Entry,
}

Menu_Bar_Spec :: struct {
	menus: []Menu_Entry, // Top-level entries must be .Submenu
}
```

- **Declarative API:**
  - `set_menu_bar(spec: Menu_Bar_Spec, ctx: ^Context = nil) -> (triggered_id: u32, triggered: bool)`
  - `show_native_context_menu(items: []Menu_Entry, position: [2]f32, id: ID = {}, presentation: Menu_Presentation = .Auto, ctx: ^Context = nil) -> (clicked_id: u32, clicked: bool)`
  - Retained tray API: `create_tray(tooltip: string, icon: Image_Handle = INVALID_IMAGE_HANDLE, ctx: ^Context = nil) -> Tray_Handle`, `sync_tray_menu(tray: Tray_Handle, entries: []Menu_Entry, tooltip: string = "", ctx: ^Context = nil)`, `poll_tray_action(tray: Tray_Handle, ctx: ^Context = nil) -> (id: u32, ok: bool)`, `destroy_tray(tray: Tray_Handle, ctx: ^Context = nil)`.
- **FNV-64a Structural Hashing:** `set_menu_bar` and `sync_tray_menu` hash the exact entry structure + labels + checked/disabled states in frame scratch. `Platform_Services.sync_menu_bar` / `tray_sync` only mutates native `HMENU` / `SDL_Tray` entries when the hash changes.

### 6.3 Windows Native Backend (`src/platform_windows.odin` — Pure Odin `core:sys/windows`)

1. **Mandatory `SetWindowSubclass` instead of `SDL_SetWindowsMessageHook`:**
   - [vendor/sdl3/include/SDL_system.h:81](../vendor/sdl3/include/SDL_system.h#L81) documents that `SDL_SetWindowsMessageHook` runs inside SDL's event pump **before `TranslateMessage()`** — so it only sees *queued* messages fetched via `PeekMessage`/`GetMessage`. It **misses** synchronous `SendMessage()` calls (`WM_COMMAND` menu selection, `WM_INITMENUPOPUP`, `WM_MENUCHAR`, `WM_GETOBJECT` for UIA, `WM_SETTINGCHANGE`).
   - `platform_windows.odin` retrieves SDL's native `HWND` via `SDL.GetPointerProperty(SDL.GetWindowProperties(window), SDL.PROP_WINDOW_WIN32_HWND_POINTER, nil)` and installs a `comctl32.dll` `SetWindowSubclass` callback (chainable cleanly alongside AccessKit's `accesskit_windows_subclassing_adapter`!).
2. **Win32 `HMENU` Window Menu Bar (`SetMenu`):**
   - For decorated windows (`!(.BORDERLESS in flags)`), builds an `HMENU` bar using `CreateMenu()`, `CreatePopupMenu()`, `AppendMenuW()` (converting `"Label"` + `"Ctrl+S"` into `"Label\tCtrl+S"`), `MF_CHECKED`, `MF_GRAYED`, `MF_SEPARATOR`, `SetMenu(hwnd, hmenu)`, and `DrawMenuBar(hwnd)`.
   - Handles `WM_COMMAND` in the subclass proc: queues the `wParam` low-word command ID onto `state` and posts `frame_wake_event`.
   - For `.BORDERLESS` custom-titlebar windows (like borderless apps using `Window_Hit_Region`), automatically renders a crisp Sati horizontal menu bar instead of corrupting custom non-client chrome!
3. **Win32 Context Menus (`TrackPopupMenuEx`):**
   - Converts Sati window coords `[2]f32` -> physical pixels -> screen coords via `ClientToScreen(hwnd, &pt)`.
   - Applies the classic Win32 modal popup fix (KB Q135788): `SetForegroundWindow(hwnd)` before `TrackPopupMenuEx(hpopup, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, hwnd, nil)`, then `PostMessageW(hwnd, WM_NULL, 0, 0)` afterward so clicking outside dismisses reliably.
   - Note: `TrackPopupMenuEx` runs a nested Win32 modal message loop; frame timers pause cleanly during the brief menu track and `SDL_WINDOW_EXPOSED` continues repainting underneath.
4. **Windows 10/11 Dark-Mode Frame & UXTheme Menu Sync:**
   - Call `DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &is_dark, size_of(is_dark))` whenever theme changes.
   - Dynamically resolve `uxtheme.dll` ordinals `135` (`SetPreferredAppMode(AllowDark/ForceDark/ForceLight)`) and `136` (`FlushMenuThemes()`) via `GetProcAddress` with safe fallback if missing — ensuring Win32 `HMENU` popups and menu bars render in dark mode matching `Theme_Mode`!
5. **Other Win32 Services:**
   - Optional `ChooseColorW` in `commdlg.dll` for `open_color_picker`.
   - Inbound DnD via SDL3 `DROP_*`; outbound desktop file/text DnD via Odin COM `IDataObject` / `IDropSource` / `DoDragDrop` (later polish).

### 6.4 Linux Native Backend (`src/platform_linux.odin`)

- **`SDL.CreatePopupWindow` backing for desktop popups:**
  - Today, floating overlays (`popover`, `dropdown`, `context_menu`, `tooltip`) are clamped to the parent window viewport ([src/ui.odin:98-107](../src/ui.odin#L98-L107)), clipping menus on compact tool windows.
  - On Linux (and as optional fallback on desktop), secondary Sati contexts backed by `SDL.CreatePopupWindow(parent, x, y, w, h, {.POPUP_MENU})` (or `.TOOLTIP` for non-focusable tooltips) let Sati-themed menus extend cleanly past parent window edges under both Wayland (`xdg_popup`) and X11!
- **Primary Selection:** Wire `SDL.SetPrimarySelectionText` / `SDL.GetPrimarySelectionText` / `SDL.HasPrimarySelectionText` directly into `platform_linux.odin` (`Platform_Capability.Primary_Selection` enabled only on Linux non-Android).

---

## 7. Subsystem 5: Cross-Platform Accessibility (`src/accessibility.odin`)

### 7.1 Lazy Activation & Incremental Tree (`src/accessibility.odin`)

Emulating a tree for zero listeners wastes CPU. Following AccessKit's `update_if_active` model:
- `state.a11y.active` starts `false`. It flips `true` only when:
  - AccessKit's `activation_handler` callback fires (Orca / Narrator / NVDA queries the window), OR
  - Android `AccessibilityManager.isEnabled() || isTouchExplorationEnabled()` is true (observed via `AccessibilityStateChangeListener`).
- When `!state.a11y.active`, widget accessibility calls return in one branch check (`if !a11y_active(state) { return }`) — zero allocations and zero hashing.
- When `active`:
  - `A11y_Node_ID :: distinct u64` (`0` = invalid, `1` = window root, all widget nodes = `element.id`).
  - `A11y_Tree_Update` compares each emitted `A11y_Node`'s deterministic hash against `prev_hashes`; only changed/added nodes + updated child ID order + `focus_id` + `live_announcement` are pushed to AccessKit / Android at `end_frame()`.

```odin
A11y_Role :: enum u8 {
	Window,
	Group,
	Label,
	Button,
	Check_Box,
	Switch,
	Radio_Button,
	Radio_Group,
	Slider,
	Scroll_Bar,
	Scroll_View,
	Text_Input,
	Multiline_Text_Input,
	Search_Input,
	Spin_Button,
	Splitter,
	Combo_Box,
	Menu,
	Menu_Item,
	Tab_List,
	Tab,
	Disclosure_Triangle,
	Progress_Indicator,
	List,
	List_Item,
	Table,
	Column_Header,
	Row,
	Cell,
	Tree,
	Tree_Item,
	Dialog,
	Tooltip,
}

A11y_State_Flag :: enum u16 {
	Disabled,
	Focused,
	Focusable,
	Checked,
	Mixed,
	Selected,
	Expanded,
	Collapsed,
	Read_Only,
	Password,
	Multiline,
	Modal,
	Hidden,
}

A11y_Action_Kind :: enum u8 {
	Focus,
	Blur,
	Click,
	Expand,
	Collapse,
	Increment,
	Decrement,
	Set_Value_Number,
	Set_Value_Text,
	Replace_Selected_Text,
	Set_Text_Selection, // anchor_u16, focus_u16
	Scroll_Into_View,
	Scroll_Up,
	Scroll_Down,
	Scroll_Left,
	Scroll_Right,
	Show_Context_Menu,
}
```

### 7.2 Complete 25-Widget Accessibility Mapping Table

Every widget in `src/text_edit.odin`, `src/ui.odin`, `src/widgets.odin`, `src/widgets_controls.odin`, and `src/widgets_collections.odin` maps deterministically:

| Sati Widget / Primitive | `A11y_Role` | Label / Name Source | Value & Range | States | Supported Actions |
| --- | --- | --- | --- | --- | --- |
| Root Viewport | `.Window` | Window title | — | `.Focused` when window active | — |
| `text` | `.Label` | Text string | — | — | `Scroll_Into_View` |
| `button` | `.Button` | Button label / explicit override | — | `.Focusable`, `.Disabled` | `Click`, `Focus`, `Scroll_Into_View` |
| `checkbox` | `.Check_Box` | Label | Toggled state | `.Focusable`, `.Checked`, `.Disabled` | `Click`, `Focus`, `Scroll_Into_View` |
| `toggle` | `.Switch` | Label | On/Off state | `.Focusable`, `.Checked`, `.Disabled` | `Click`, `Focus`, `Scroll_Into_View` |
| `slider` | `.Slider` | Explicit label / fallback | `numeric_value`, `min`, `max`, `step` | `.Focusable`, `.Disabled` | `Increment`, `Decrement`, `Set_Value_Number`, `Focus` |
| `scrollbar` | `.Scroll_Bar` | Axis ("Vertical"/"Horizontal") | Normalized `value` | — | `Scroll_Up/Down/Left/Right` |
| `scroll_pane` | `.Scroll_View` | Explicit label | `scroll_x/y`, `min`, `max` | — | `Scroll_Up/Down/Left/Right` |
| `text_input` | `.Text_Input` / `.Multiline_Text_Input` | Placeholder or linked label | UTF-8 text + UTF-16 selection/cursor | `.Focusable`, `.Read_Only`, `.Password`, `.Multiline`, `.Disabled` | `Focus`, `Set_Value_Text`, `Replace_Selected_Text`, `Set_Text_Selection`, `Show_Context_Menu` |
| `selectable_text` | `.Label` / `.Text_Input` | — | Read-only UTF-8 text + UTF-16 selection | `.Focusable`, `.Read_Only`, `.Multiline` | `Focus`, `Set_Text_Selection` |
| `search_input` | `.Search_Input` | Placeholder | Current query + selection | `.Focusable`, `.Disabled` | Same as `text_input` + clear action |
| `number_input` | `.Spin_Button` | Explicit label | Draft string + `numeric_value`, `min`, `max`, `step` | `.Focusable`, `.Read_Only`, `.Disabled` | `Increment`, `Decrement`, `Set_Value_Number`, `Set_Value_Text`, `Focus` |
| `splitter` | `.Splitter` | Axis ("Vertical"/"Horizontal" split) | Split coordinate (`min`, `max`, `step`) | `.Focusable`, `.Disabled` | `Increment`, `Decrement`, `Focus` |
| `dropdown` | `.Combo_Box` | Selected option label or placeholder | Selected index / value | `.Focusable`, `.Expanded`/`.Collapsed`, `.Disabled` | `Click`, `Expand`, `Collapse`, `Focus` |
| `context_menu` | `.Menu` / `.Menu_Item` | Item label (+ shortcut description) | — | `.Focusable`, `.Disabled`, `.Selected` | `Click`, `Focus` |
| `tabs` / tab item | `.Tab_List` / `.Tab` | Tab label | Selected tab index | `.Focusable`, `.Selected`, `.Disabled` | `Click`, `Focus` |
| `radio_group` / item | `.Radio_Group` / `.Radio_Button` | Option label | Selected item | `.Focusable`, `.Selected`, `.Checked`, `.Disabled` | `Click`, `Focus` |
| `disclosure` | `.Disclosure_Triangle` | Header label | — | `.Focusable`, `.Expanded`/`.Collapsed`, `.Disabled` | `Click`, `Expand`, `Collapse`, `Focus` |
| `progress` | `.Progress_Indicator` | Explicit label | `fraction` `[0.0 .. 1.0]` | — | — |
| `progress_circle` | `.Progress_Indicator` | Explicit label | `fraction` `[0.0 .. 1.0]` | — | — |
| `virtual_list` / `list_row` | `.List` / `.List_Item` | Row label / index | Scroll offset + `count` (`pos_in_set`, `size_of_set`) | `.Focusable`, `.Selected` | `Click`, `Focus`, `Scroll_Into_View` |
| `table` / header / `table_row` | `.Table` / `.Column_Header` / `.Row` | Header / row title | Sort state + row/col counts | `.Focusable`, `.Selected` | `Click`, `Focus`, `Scroll_Into_View` |
| `tree` / `tree_row` | `.Tree` / `.Tree_Item` | Node label | `depth`, sibling index, `has_children` | `.Focusable`, `.Selected`, `.Expanded`/`.Collapsed` | `Click`, `Expand`, `Collapse`, `Focus`, `Scroll_Into_View` |
| `modal` / `popover` | `.Dialog` | Dialog heading / explicit label | — | `.Modal` (traps AT navigation to active `Focus_Scope`!) | Dismiss on Escape / Back |
| `tooltip` | `.Tooltip` | Tooltip text | — | Triggered as live announcement when surfaced | — |

### 7.3 AccessKit C Integration (`vendor/accesskit/`)

Mirror `vendor/sdl3/` structure cleanly:
```text
vendor/accesskit/
  accesskit.h
  accesskit.odin
  accesskit__foreign.odin    # Static lib links + -define:SATI_ACCESSKIT=true|false switch
  rebuild.sh                 # Downloads/builds release accesskit-c static archives
  linux-amd64/libaccesskit.a
  windows-amd64/accesskit.lib
```
- **Linux (`src/platform_linux.odin`):** Creates `accesskit_unix_adapter` (`accesskit_unix_adapter_new`), calls `accesskit_unix_adapter_set_root_window_bounds`, `accesskit_unix_adapter_update_window_focus_state`, and `accesskit_unix_adapter_update_if_active` after `end_frame()`.
- **Windows (`src/platform_windows.odin`):** Creates `accesskit_windows_subclassing_adapter` (`accesskit_windows_subclassing_adapter_new(hwnd, true, activation_cb, action_cb, userdata)`) chained cleanly with Sati's `HMENU` `SetWindowSubclass` proc, updating via `accesskit_windows_subclassing_adapter_update_if_active`.
- **Thread Safety:** AccessKit invokes `activation_handler` and `action_handler` on AT-SPI2 DBus or UIA RPC threads. Both handlers must **never** touch `State` directly: push into a mutex-protected `A11y_Action_Queue` / atomic `active` flag + post `frame_wake_event` to `SDLThread`.

### 7.4 Android TalkBack (`SatiAccessibility.java`)

- Attached directly to `SDLSurface` via `View.setAccessibilityDelegate` returning a custom `AccessibilityNodeProvider` (standard Android SDK API 16+, **zero AndroidX**).
- Reads a mutex-guarded immutable `A11y_Tree_Snapshot` (bounds in screen px, role -> `android.widget.*` className mapping e.g. `android.widget.Button`, `android.widget.EditText`, `android.widget.SeekBar`, `android.widget.CheckBox`, `android.widget.Switch`, state flags, UTF-16 text/selection ranges, child lists, modal active-scope masking).
- Intercepts `View.dispatchHoverEvent` when `AccessibilityManager.isTouchExplorationEnabled()` is true so dragging a finger across the canvas focuses elements under the finger (`virtualViewId` hit-test against snapshot bounds in z-order!) and speaks them via TalkBack, while double-tap triggers `performAction(ACTION_CLICK)` queued cleanly back into Sati.

---

## 8. Build System, Packaging & Dependency Impact

1. **`build.nu`:**
   - Keep `nu build.nu` single-command on Linux and Windows.
   - Add `--no-accesskit` optional flag passing `-define:SATI_ACCESSKIT=false` (defaults `true` when `vendor/accesskit/` static archive exists for the target OS, cleanly falling back to no-op stub when disabled or in headless test builds if undesired).
2. **`examples/demo/android/build.py`:**
   - Extend `build_apk()` with ~15 lines right before `d8`:
     - Find `javac` alongside `keytool` via `JAVA_HOME` or `PATH`.
     - Compile `ROOT / "native" / "android" / "java" / "org" / "satiphoenix" / "*.java"` with `javac -source 17 -target 17 -cp f"{android_jar}:{classes}" -d java_classes`.
     - Pass both `classes` (SDL3's `classes.jar`) and `java_classes/*.class` into `d8` -> produces single `classes.dex` with zero Gradle overhead and keeps APK size near ~2.8 MB.
   - Update `--run` launch component to `org.satiphoenix.demo/org.satiphoenix.SatiActivity`.
3. **`examples/demo/android/AndroidManifest.xml`:**
   - `<activity android:name="org.satiphoenix.SatiActivity" ...>`
   - Add `android:windowSoftInputMode="adjustResize"` and `android:enableOnBackInvokedCallback="true"`.
4. **License Notices:** Include AccessKit (MIT / Apache-2.0) `LICENSE*.txt` in `assets/notices/` alongside `Inter-LICENSE.txt` and `vendor/sdl3/*/LICENSE*.txt`.

---

## 9. Phased Implementation Plan & Verification Matrix

### Prep: Branch Cleanup
- Delete local `android-support` (`git branch -D android-support`) after verifying our NumLock changes are healthy.

### Phase 0: Platform Seam, Mobile Lifecycle, Insets & Theme
- **Files:** New `src/platform.odin`; modify `src/app.odin`, `src/platform_sdl.odin`, `src/renderer.odin`, `src/theme.odin`, `src/input.odin`, `src/widgets.odin`, `src/widgets_controls.odin`, `examples/demo/layout.odin`.
- **Verification:**
  - Headless tests (`odin test src -linker:lld`): lifecycle pause/resume skips present without incrementing `frame_failures`, `Theme_Mode.System` tracks mock `system_theme`, `Navigation_Back` closes topmost `Focus_Scope` before bubbling, `LOW_MEMORY` trims font/renderer caches cleanly, 0 memory leaks.
  - Linux build (`nu build.nu`) & Android APK build/run (`python3 examples/demo/android/build.py --run`): home-button background -> foreground resume preserves UI and Vulkan surface with zero errors.

### Phase 1: Linux-First Native Surfaces + Shared Touch & Inertial Fling
- **Files:** New `src/touch.odin`, `src/native_dialogs.odin`, `src/native_menu.odin`, `src/platform_linux.odin`; modify `src/platform_sdl.odin`, `src/input.odin`, `src/prepaint.odin`, `src/text_edit.odin`, `src/widgets*.odin`.
- **Verification:**
  - Headless tests (`odin test src -linker:lld`): touch slop `< 8dp` clicks vs `>= 8dp` scrolls, tap-to-stop fling absorbs click, velocity decay converges cleanly, `Long_Pressed` timer fires at `450ms`, sticky hover cleared on touch, `keyboard_inset` shifts `focus_bounds_reveal`, mock file dialog deep-copy + `poll_file_dialog`, `Menu_Bar_Spec` FNV-64a hash skips unchanged syncs.
  - Live Linux (`nu build.nu run`): Open/Save/Folder portal dialogs + `platform_file_read_all`, `SDL_Tray` click action, MIME + Primary Selection middle-click paste, `CreatePopupWindow` menus extending outside small parent windows.
  - Live Android: touch scroll fling on 10,000-row table & multiline text input, clean button tap without sticky hover, SAF Open/Save `content://` read/write via `SDL.IOFromFile`.

### Phase 2: Bidirectional `Text_Bridge` + Android Pure Java 17 Native Bridge
- **Files:** New `src/text_bridge.odin`, `src/platform_android.odin`, `native/android/java/org/satiphoenix/{SatiActivity,SatiTextBridge,SatiSelectionOverlay}.java`; modify `src/text_edit.odin`, `src/platform_sdl.odin`, `examples/demo/android/build.py`, `examples/demo/android/AndroidManifest.xml`.
- **Verification:**
  - Headless tests: UTF-8 <-> UTF-16 roundtrip on ASCII, CJK, combining accents, RTL, and 4-byte emoji surrogate pairs (never splits a code point); `Text_Command` pipeline parity across shortcuts, commands, stale-revision rejection, password masking in snapshots.
  - Live Android (`build.py --run`): Gboard swipe-typing, autocorrect suggestions, mid-word tap + backspace, double-tap & long-press bringing up **native OS teardrop handles + `Magnifier` + floating `ActionMode`**, IME `WindowInsets` scrolling focused bottom fields cleanly above keyboard, predictive Back animation at root & overlay dismissal.

### Phase 3: Windows Native Bridge
- **Files:** New `src/platform_windows.odin`; modify `src/native_menu.odin`, `src/native_dialogs.odin`, `src/platform_sdl.odin`.
- **Verification:**
  - Compile and run on Windows x86_64 (`nu build.nu`): `SetWindowSubclass` catches `WM_COMMAND` cleanly; Win32 `HMENU` window menu bar + `TrackPopupMenuEx` right-click edit/context menus match dark & light mode via `UXTheme`/`DWM`; `.BORDERLESS` falls back to Sati menu bar; `TaskDialogIndirect` async alerts + `ChooseColorW` work without freezing UI; native `IFileDialog` & `SDL_Tray` verified.

### Phase 4: Cross-Platform Accessibility
- **Files:** New `src/accessibility.odin`, `vendor/accesskit/*`, `native/android/java/org/satiphoenix/SatiAccessibility.java`; modify `src/ui.odin`, `src/widgets*.odin`, `src/text_edit.odin`, `src/platform_{linux,windows,android}.odin`, `build.nu`, `examples/demo/android/build.py`.
- **Verification:**
  - Headless tests: lazy off when inactive (0 work/allocations), all 25 widgets emit valid roles/states/bounds/values, incremental hash diff emits delta-only updates, inbound `A11y_Action_Request` triggers button click, slider increment, tree expand, text selection/edit, and modal focus trapping.
  - Live AT checks: **Orca** on Linux (AT-SPI2), **Narrator / NVDA** on Windows (UIA), and **TalkBack** Explore-by-Touch + swipe navigation on Android.

---

## 10. Architecture Decision Records (ADRs)

### ADR-01: Qt 6.8.3 Hybrid Model vs. Custom-Drawn Everything vs. Native Controls
- **Context:** Sati has a high-craft custom SDF GPU renderer, layout engine, and immediate-mode API. Trying to replace Sati buttons/tables/scroll panes with native OS views would throw away the entire library and reimplement layout four times; conversely, reimplementing OS selection handles, IME composition, file pickers, and TalkBack/UIA bridges purely inside Sati failed badly in `android-support` (`src/text_touch.odin`).
- **Decision:** Adopt Qt's 3-tier split: keep all widgets, scrolling/fling, tooltips, and focus in Sati; bridge OS services (`IME`, `Clipboard`, `Accessibility`, `Lifecycle`, `Insets`); hand off high-value native surfaces (`File pickers`, Android handles/magnifier/`ActionMode`, Win32 `HMENU`, `SDL_Tray`).
- **What It Fixes:** Eliminates brittle fake mobile handles/toolbars (`text_touch.odin`), fake mouse synthesis (`TOUCH_MOUSE_EVENTS=1`), missing portal file access, and inaccessible canvases.
- **Rejected:** Full native widget wrapping (breaks immediate-mode GPU pipeline & unified styling) or 100% custom-drawn (broken mobile text UX & zero screen-reader support).

### ADR-02: Target Scope Linux -> Android -> Windows (No macOS / iOS)
- **Context:** Active development and hardware targets are Linux, Android, and Windows. Carrying unverified AppKit/UIKit `.m` bridges and Metal shader compilation paths adds dead code that cannot be tested continuously.
- **Decision:** Build and verify strictly for **Linux -> Android -> Windows**, while keeping `Platform_Services` clean enough that macOS/iOS could plug in later without core churn.
- **What It Fixes:** Eliminates speculative ObjC code and MSL shader maintenance.

### ADR-03: AccessKit C (`vendor/accesskit/`) on Desktop + Raw SDK `AccessibilityNodeProvider` on Android
- **Context:** Implementing Microsoft UI Automation (COM providers, text patterns, fragment roots, threading) and Linux AT-SPI2 DBus protocols cleanly in Odin takes thousands of error-prone lines. Android accessibility (`android.view.accessibility.AccessibilityNodeProvider`), by contrast, is a small single-class Java API directly integrated with `SatiAccessibility.java`.
- **Decision:** Vendor AccessKit C static libraries for Linux and Windows alongside a clean Java `AccessibilityNodeProvider` for Android.
- **What It Fixes:** Production-grade Orca, Narrator, and NVDA compatibility behind one incremental `A11y_Tree_Update` pipeline.
- **Rejected:** Writing raw COM UIA + raw DBus AT-SPI2 from scratch (high bug/maintenance cost); pulling AndroidX `ExploreByTouchHelper` (avoids Gradle/AndroidX dependencies).

### ADR-04: Win32 `HMENU` via `SetWindowSubclass` on Windows; Sati + `CreatePopupWindow` on Linux
- **Context:** Windows users expect authentic OS menu bars, mnemonics, shortcuts, and Win32 right-click edit/context menus on standard decorated windows; Linux desktops vary widely (Wayland, X11, wlroots/niri, KDE, GNOME) where GTK/Qt menu styling would clash and `SDL_ShowMessageBox` uses a primitive Xlib box.
- **Decision:** Use native Win32 `HMENU` (`SetMenu` + `TrackPopupMenuEx`) synced with dark-mode UXTheme on decorated Windows frames (Sati fallback on `.BORDERLESS`), and keep Sati-drawn themed menus upgraded with `SDL.CreatePopupWindow` on Linux.
- **What It Fixes:** Native Windows menu UX without broken custom non-client chrome, and unclipped Wayland/X11 menus/popovers on Linux.

### ADR-05: Pure Java 17 (`javac` + `d8`) Android Shim (Zero Gradle, Zero AndroidX)
- **Context:** `examples/demo/android/build.py` already builds a ~2.8 MB APK in seconds using `odin` + JDK 17 + Android SDK `d8`/`aapt2`/`apksigner` with zero Gradle daemon bloat.
- **Decision:** Write the 4 small Android bridge classes (`SatiActivity`, `SatiTextBridge`, `SatiSelectionOverlay`, `SatiAccessibility`) in pure Java 17 compiled directly with `javac` before `d8`.
- **What It Fixes:** Full native Android `InputConnection`, `Magnifier`, `ActionMode`, `WindowInsets`, `OnBackInvokedCallback`, and `AccessibilityNodeProvider` with near-zero APK bloat or build friction.
- **Rejected:** Gradle + Kotlin + Jetpack/AndroidX (multi-hundred-MB toolchain overhead for ~800 LOC of glue).

### ADR-06: Two-Thread Immutable Snapshot + Command Queue on Android
- **Context:** `SDL_main` runs on `SDLThread` while Android IME/Accessibility callbacks execute synchronously on the Android `UI Thread`.
- **Decision:** Never block the `UI Thread` on `SDLThread`. Publish mutex-guarded immutable `Text_Bridge_Snapshot` and `A11y_Tree_Snapshot` objects at `end_frame()`, read them lock-fast on the UI thread, and post mutations back to `SDLThread` via queued commands + `frame_wake_event`.
- **What It Fixes:** Eliminates UI-thread ANRs and `onPause()` / frame-present deadlocks.

### ADR-07: Core `src/` Remains Zero-SDL & Headless-Testable
- **Context:** Sati's 85+ unit tests run headless under Odin's tracking allocator and catch memory leaks/regressions instantly without requiring a GPU, Wayland display, or phone attached.
- **Decision:** Keep all OS/SDL/JNI/Win32/AccessKit imports restricted to `platform_*.odin`, `renderer.odin`, `fonts.odin`, and `image.odin`. All new subsystems expose deterministic mock hooks through `Platform_Services`.
- **What It Fixes:** Fast offline verification of touch state machines, UTF-8/UTF-16 mapping, undo coalescing, async dialog lifetimes, menu hashing, and accessibility tree diffs.

---

## 11. Engineering Log: Issues, Hiccups & Resolutions

### Entry Template (Copy for Every Future Milestone)

```markdown
### Entry #NN (YYYY-MM-DD — Phase X: <Milestone Title>)
- **Summary:** What files/modules were added or changed.
- **Why:** Architectural motivation tied to the design above.
- **What It Fixed:** Concrete user-facing or correctness bug eliminated.
- **Issues / Hiccups Encountered:** Exact compiler, runtime, OS, threading, GPU, or UX problems hit during implementation.
- **How We Fixed Them:** Root cause and exact code/config resolution.
- **Verification:** Commands run (`nu build.nu`, `odin test`, `build.py --run`, etc.), pass counts, leak status, and live OS/device checks.
```

---

### Entry #00 (2026-12-05 — Pre-Implementation Audit & Complete Hybrid-Native Design)

- **Summary:** Audited `src/`, `examples/demo/android/`, `vendor/sdl3/` (SDL3 3.4.20 headers, Odin bindings, and Android `classes.jar` bytecode), and `android-support` (`7d46d0e`); authored this living architecture & roadmap document.
- **Why:** Replacing brittle custom-drawn mobile text/touch workarounds with an end-to-end hybrid native plan across **Linux -> Android -> Windows** before touching source code.
- **What It Fixed (Pre-emptively Caught Before Coding):**
  1. **Rejected `android-support` anti-patterns:** `7d46d0e` turned on `SDL_HINT_TOUCH_MOUSE_EVENTS=1` (causing sticky button hover and preventing real scroll-vs-tap/pinch handling) and reimplemented selection handles and an edit toolbar poorly inside `src/text_touch.odin`. Replaced in design by `touch.odin` + real Android `ActionMode.TYPE_FLOATING` + OS teardrop handles + `Magnifier`.
  2. **SDL3 `SDLDummyEdit` / `SDLInputConnection` blind spot:** Classfile inspection of `SDL3-3.4.20.aar` `classes.jar` confirmed `SDLDummyEdit` and `SDLInputConnection` track no real app text, selection offsets, surrounding text, or `CursorAnchorInfo` (even synthesizing backspace via key scancodes). Designed `SatiActivity.showTextInput` override + custom `SatiTextBridge.java` + `SatiInputConnection`.
  3. **`SDL_SetWindowsMessageHook` message-loss trap:** Verified in `vendor/sdl3/include/SDL_system.h:81` that `SDL_SetWindowsMessageHook` runs before `TranslateMessage()` on queued loop messages only—missing synchronous `SendMessage()` calls (`WM_GETOBJECT` for UIA, `WM_COMMAND` for Win32 `HMENU`). Resolved by specifying `comctl32` `SetWindowSubclass` in `platform_windows.odin` + `accesskit_windows_subclassing_adapter`.
  4. **Android 2-thread deadlock hazard:** Android UI thread invokes `InputConnection` and `AccessibilityNodeProvider` synchronously while Sati runs on `SDLThread`. Resolved via lock-fast immutable snapshot publishing (`Text_Bridge_Snapshot`, `A11y_Tree_Snapshot`) + command queue + `frame_wake_event`.
  5. **UTF-8 vs. UTF-16 offset mismatch (surrogate-pair crash):** Sati edits UTF-8 bytes while Android (`CharSequence`) and Windows/AccessKit use UTF-16 code units. Resolved by centralizing surrogate-safe translation (`utf8_byte_to_utf16_unit` / `utf16_unit_to_utf8_byte`) in `src/text_bridge.odin`.
  6. **Android SAF `content://` URI incompatibility with `os.open`:** Verified in `vendor/sdl3/include/SDL_dialog.h:97-99` that Android's native picker returns `content://` URIs opened via `SDL_IOFromFile`. Resolved by adding `Platform_File` wrappers over `SDL.IOFromFile`.
  7. **Linux `SDL_ShowMessageBox` primitive X11 box & loop blocking:** Verified in `vendor/sdl3/include/SDL_messagebox.h:156`. Resolved by routing `show_alert` to Sati's themed `modal()` queue on Linux while keeping native async dialogs on Android (`AlertDialog`) and Windows (`TaskDialogIndirect`).
  8. **Win32 `HMENU` dark mode & `TrackPopupMenuEx` dismissal quirk:** Resolved by pairing `DwmSetWindowAttribute(DWMWA_USE_IMMERSIVE_DARK_MODE)` + `uxtheme.dll` ordinals `135`/`136` (`SetPreferredAppMode`/`FlushMenuThemes`) and `SetForegroundWindow` + `PostMessageW(hwnd, WM_NULL, 0, 0)` around `TrackPopupMenuEx`.
- **Verification:** Design audit cross-checked against current `src/` (`platform_sdl.odin`, `app.odin`, `input.odin`, `text_edit.odin`, `prepaint.odin`, `renderer.odin`, `widgets*.odin`), `examples/demo/android/{build.py, AndroidManifest.xml}`, and `vendor/sdl3/`. No code edited yet; build/test suite untouched (`85 src + 3 layout` tests passing from prior check).

---

### Entry #01 (2026-12-05 — Prep & Phase 0: Platform Seam, Mobile Lifecycle, Insets, Theme & `Navigation_Back`)

- **Summary:** Deleted abandoned `android-support` (`7d46d0e`) branch; created `src/platform.odin` (zero-SDL `Platform_Services` vtable, `Platform_Capabilities`, `Platform_Metrics`, `Haptic_Kind`, `Headless_Platform_State` mocks, and public platform helpers) and `src/platform_test.odin` (6 new headless unit tests); updated `src/theme.odin` (`Theme_Mode.System`), `src/input.odin` (`Navigation_Back` routing & `navigation_back_targeted`), `src/widgets.odin` / `src/widgets_controls.odin` (Back dismissal on `modal`, `popover`, `dropdown`, `context_menu`), `src/renderer.odin` (`gpu_suspend_surface`, `gpu_resume_surface`, `gpu_trim_memory`, `surface_suspended` guard), `src/app.odin` (`State` platform/lifecycle fields, `get_frame_deadline_at` & `present_frame` background guards, `end_frame_with_present` back-intercept & `send_system_back` dispatch), `src/platform_sdl.odin` (`SDL_Platform_State`, `SDL.AddEventWatch` lifecycle watcher, `sdl_refresh_metrics`, `AC_BACK` translation, global theme/scale/keyboard event routing), and `examples/demo/layout.odin` (replaced direct SDL safe-area call with `sati.get_safe_area_insets`).
- **Why:** Establish the strict Tier 1 / Tier 2 `Platform_Services` isolation boundary, prevent Vulkan swapchain failures during Android background/foreground transitions, expose OS safe-area/system-theme metrics cleanly, and route `Navigation_Back` through Sati's focus scopes.
- **What It Fixed:** Eliminated direct `vendor/sdl3` dependency in `examples/demo/layout.odin`, prevented `frame_failures` increments while backgrounded, ensured `gpu_release_device` does not double-release an already suspended window, and unified clipboard/metrics/back-navigation behind headless-testable `Platform_Services`.
- **Issues / Hiccups Encountered:**
  1. Initial `low_memory_trims_renderer_scratch_and_font_runs` test used guessed `Font_Run_Key` field names (`font_id`, `size_px`) instead of `pixel_size`.
  2. Initial `navigation_back_precedence_and_intercept` test pushed `Navigation_Back` on the first frame of a `modal`, before `active_scope_id` was established by a completed frame.
  3. `python3 examples/demo/android/build.py` could not run in this environment because `ANDROID_HOME` is not set.
- **How We Fixed Them:**
  1. Checked `src/fonts.odin` and updated the test to `{pixel_size = 16}`.
  2. Rendered one frame with the `modal` open before pushing `Navigation_Back`, matching Sati's immediate-mode `active_scope_id` lifecycle, plus one frame after close to reconcile `active_scope_id`.
- **Verification:**
  - `odin test src -linker:lld`: 91/91 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `grep -n "^import" src/platform.odin`: confirmed only `core:mem` and `core:strings` (zero `vendor/sdl3` or OS imports).
  - `python3 examples/demo/android/build.py`: exited 1 (`Set ANDROID_HOME to your Android SDK directory.`).

---

### Entry #02 (2026-12-05 — Phase 1: Shared Touch, Inertial Fling, Native Dialogs, Platform File I/O, Menus/Tray & Linux Surfaces)

- **Summary:** Created `src/touch.odin` (touch slop, 450ms long-press timer + haptic, 8-sample velocity ring buffer, exponential fling decay, tap-to-stop fling, pinch, sticky hover clearing), `src/native_dialogs.odin` (async `Dialog_Handle` + `Dialog_Manager` for file/folder/alert/color dialogs + `platform_file_read_all`/`platform_file_write_all`), `src/native_menu.odin` (FNV-64a hashed `Menu_Bar_Spec`, `show_native_context_menu`, `SDL_Tray` lifecycle + action polling), `src/platform_linux.odin` (`Primary_Selection`, `open_popup_window` via `SDL.CreatePopupWindow`), and `src/phase1_test.odin` (7 headless unit tests). Extended `src/input.odin`, `src/prepaint.odin` (`keyboard_inset` reveal clamping), `src/text_edit.odin` (`Text_Input_Kind`/`Text_Capitalization`/`Text_Return_Key`, middle-click Primary Selection paste, selection -> Primary Selection), `src/widgets.odin`, `src/widgets_controls.odin`, `src/drag_n_drop.odin` (`captures_touch_drag` on `slider`/`scrollbar`/`splitter`/`drag_source`), `src/platform.odin`, `src/app.odin` (`HINT_TOUCH_MOUSE_EVENTS=0`), and `src/platform_sdl.odin` (`StartTextInputWithProperties`, `.FINGER_*`/`.PINCH_UPDATE`, `ShowFileDialogWithProperties`, `SetClipboardData`/`GetClipboardData`, `CreateTray`/`TrayMenu`, `LoadFile`/`IOFromFile`).
- **Why:** Replace brittle touch-to-mouse synthesis with real touch/scroll arbitration and inertial fling, add non-blocking OS file/tray/clipboard/popup surfaces, and support Linux Primary Selection and `CreatePopupWindow`.
- **What It Fixed:** Eliminated sticky touch hover on buttons, accidental row clicks when stopping a flinging list, soft-keyboard occlusion of focused inputs, and `os.open` incompatibility with Android SAF `content://` URIs.
- **Issues / Hiccups Encountered:**
  1. An `edit_file` target in `src/widgets.odin` matched `button`/`checkbox`/`toggle` in addition to `slider`, accidentally giving `button` `captures_touch_drag = true` (caught immediately by `touch_slop_distinguishes_tap_from_scroll`).
  2. In `src/phase1_test.odin`, `scroll_pane` requires `layout_direction = .TopToBottom` and `scroll_pane_viewport_id("sp", &ctx)` for scroll queries, and unscoped `box(...)` calls inside `build` stay open until the end of the proc unless wrapped in `{box(...)}`.
- **How We Fixed Them:**
  1. Reverted `button`, `checkbox`, and `toggle` in `src/widgets.odin` to `config.interaction` while keeping `captures_touch_drag = true` on `slider`, `scrollbar`, `splitter`, and `drag_source`.
  2. Updated `src/phase1_test.odin` to scope `box(...)` calls with `{...}`, query `scroll_pane_viewport_id`, and drive `focus_bounds_reveal` via `.Tab` navigation.
- **Verification:**
  - `odin test src -linker:lld`: 98/98 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `grep -n "^import" src/touch.odin src/native_dialogs.odin src/native_menu.odin src/platform.odin`: confirmed zero `vendor/sdl3` or OS imports.
  - Live interactive desktop (portal/tray/popup) and Android device checks remain to be run when `ANDROID_HOME` and a live session are used.

---

### Entry #03 (2026-12-05 — Phase 2: Bidirectional `Text_Bridge`, Unified `Text_Command`, Desktop Edit Menu & Android Java 17 Bridge)

- **Summary:** Created `src/text_bridge.odin` (surrogate-pair-safe UTF-8 <-> UTF-16 translation, `Text_Command` queue, mutex-guarded `Text_Bridge_Snapshot`, password bullet masking, FNV-64a publish deduplication, and little-endian binary packing), `src/platform_android.odin` (JNI bridge + exported callbacks for insets, alerts, text snapshots, text commands, and handle drags), `native/android/java/org/satiphoenix/{SatiActivity,SatiTextBridge,SatiSelectionOverlay}.java` (pure Java 17 `InputConnection`, `ActionMode.TYPE_FLOATING`, OS teardrop handles, `Magnifier`, `WindowInsets`, `OnBackInvokedCallback`, `AlertDialog`, `PopupMenu`), and `src/phase2_test.odin` (5 headless unit tests). Updated `src/text_edit.odin` (`text_execute_command`, desktop Edit context menu on `text_input`/`selectable_text`, touch handle/menu state, snapshot staging), `src/platform.odin`, `src/app.odin`, `src/platform_sdl.odin` (Android SDL `StartTextInput` bypass + JNI wiring), `examples/demo/android/build.py` (`javac -source 17 -target 17` -> `d8`), and `examples/demo/android/AndroidManifest.xml` (`SatiActivity`, `adjustResize`, `enableOnBackInvokedCallback`). Also unified `DEFAULT_WINDOW` with automatic opaque fallback in `src/app.odin` and removed all `ODIN_PLATFORM_SUBTARGET != .Android` opacity guards from `examples/demo/layout.odin`.
- **Why:** Replace SDL's `SDLDummyEdit` on Android with a real bidirectional IME/selection/handle bridge, unify all text mutations behind one UTF-8/UTF-16-safe undo-coherent command pipeline, and provide built-in right-click Edit menus on desktop.
- **What It Fixed:** Eliminated surrogate-pair slicing hazards, stale async IME mutations, password leakage in IME snapshots, and selection loss when `context_menu` temporarily borrows focus from `text_input`.
- **Issues / Hiccups Encountered:**
  1. `context_menu` opening and closing caused `edit.owner` and `edit.selection` to reset because `edit.owner` was cleared while `spare_registrations.active_scope_id` was still transitioning on the closing frame, and `input_targets_reconcile` overwrote `focus_before_scope` after `set_focus(panel_id)`.
  2. `SDLActivity.showTextInput` in `SDL3-3.4.20.aar` `classes.jar` is `public static`, so it cannot be overridden with `@Override`.
- **How We Fixed Them:**
  1. Preserved `focus_before_scope` in `begin_focus_scope` (guarded in `input_targets_reconcile`) and guarded `edit.owner` clearing in `src/text_edit.odin` on both `interaction.active_scope_id.id == 0` and `spare_registrations.active_scope_id.id == 0`.
  2. Verified `SDLActivity` via `classes.jar` bytecode inspection; hid `mTextEdit` in `SatiActivity.syncTextBridge` and guarded `SDL.StartTextInputWithProperties` in `src/platform_sdl.odin` with `when ODIN_PLATFORM_SUBTARGET != .Android`.
- **Verification:**
  - `odin test src -linker:lld`: 103/103 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `python3 -m py_compile examples/demo/android/build.py`: passed.
  - `grep -n "^import" src/text_bridge.odin`: confirmed zero `vendor/sdl3` or OS imports.
  - Live Android APK build/device run (`javac` + `d8` + `SatiActivity` + Gboard + handles) pending `ANDROID_HOME` / JDK in environment.

---

### Entry #04 (2026-12-05 — Live Android APK Build, `Sati_API_36` Emulator Verification & KDE Connect Delivery)

- **Summary:** Built both `examples/demo/android/build/sati-demo-x86_64.apk` and `examples/demo/android/build/sati-demo-arm64-v8a.apk` using the `/home/mom/Projects/lib/sati-android` SDK/NDK/JDK 17 toolchain (`javac -source 17 -target 17` + `d8` + `apksigner verify`), verified live execution on the `Sati_API_36` emulator, and sent `sati-demo-arm64-v8a.apk` to `Galaxy Note20 Ultra 5G` via `kdeconnect-cli`.
- **Why:** Validate Phases 0–2 end-to-end on real Android (`SatiActivity`, JNI bridge, Vulkan surface suspend/resume, touch swipe/tap, and Back navigation) before moving to Phase 3.
- **What It Fixed:** Confirmed zero `UnsatisfiedLinkError`, `JNI`, `FATAL EXCEPTION`, or `SDL_GPU` errors across launch, swipe, tap, Home background/foreground resume, and Back dismissal.
- **Issues / Hiccups Encountered:**
  1. `sdk/build-tools/36.0.0/d8` invokes `java` from `PATH`, so setting `JAVA_HOME` alone without adding `jdk/bin` to `PATH` failed with `exec: java: not found`.
- **How We Fixed Them:**
  1. Prepended `/home/mom/Projects/lib/sati-android/jdk/bin` to `PATH` when invoking `build.py`.
- **Verification:**
  - `build.py --abi x86_64` & `build.py --abi arm64-v8a`: both built and passed `apksigner verify`.
  - `Sati_API_36` emulator (`adb`): installed `sati-demo-x86_64.apk`, launched `SatiActivity` (`PID=2050`, 463ms), exercised `input swipe`, `input tap`, `KEYCODE_HOME` + relaunch (`PID=2050` preserved across `onPause`/`surfaceDestroyed`/`onTrimMemory` -> `onStart`/`onResume`/`surfaceCreated`), and `KEYCODE_BACK` (clean `onDestroy` -> `Finished main function`); zero crashes or JNI errors in `logcat`.
  - `kdeconnect-cli -d fc54b70cbd1642b8abaf88d1979fc782 --share examples/demo/android/build/sati-demo-arm64-v8a.apk`: exited 0.

---

### Entry #05 (2026-12-05 — Real-Device Galaxy Note20 Ultra (`SM_N986U`) Fixes: IME Focus, Optimistic Mirror, Clamped Magnifier, Touch Held Feedback, System Fonts & App Icon)

- **Summary:** Diagnosed and fixed 5 real-device regressions/requirements reported on `Galaxy Note20 Ultra 5G` (`R5CN71238XE`, Samsung Keyboard + Keys Cafe):
  1. `src/touch.odin`, `src/input.odin`, `src/app.odin`: Added `.Touch_Track`, `interaction.touch_held_target_id`, and active-touch hover tracking (cleared cleanly on release/scroll).
  2. `src/text_bridge.odin`, `src/text_edit.odin`, `src/platform_android.odin`, `SatiTextBridge.java`, `SatiActivity.java`: Added `SDL_ENABLE_SCREEN_KEYBOARD=0` + `OnHierarchyChangeListener`/`OnGlobalFocusChangeListener` to stop SDL's `SDLDummyEdit` from stealing IME focus; added Qt-style optimistic UI-thread editable mirror (`localText`/`localSel*`/`localComp*`) with monotonic `seq`/`ack_seq` (132-byte header), `content_hash` vs `visual_hash`, `source_text` composing snapshots, ABI-safe `CallVoidMethodA`/`CallBooleanMethodA` + UTF-8 `jbyteArray` JNI, `ClipboardManager` paste payload, and full `handleBridgeKeyEvent` (`KEYCODE_DPAD_*`, `KEYCODE_DEL`, `KEYCODE_FORWARD_DEL`, `Ctrl+A/C/V/X/Z/Y`).
  3. `SatiSelectionOverlay.java`, `SatiActivity.java`: Built `Magnifier.Builder(mSurface)` targeting the Vulkan `SurfaceView` instead of the transparent overlay view, clamped handle drags & magnifier Y to text line/field bounds, and fixed reversed-selection handle mapping.
  4. `src/fonts.odin`, `src/fonts_system.odin`: Loaded OS default sans-serif + emoji/CJK/Arabic/symbol fallbacks (`libfontconfig.so.1` on Linux, `/system/fonts/` on Android with bitmap CBDT `SamsungColorEmoji.ttf`/`NotoColorEmojiLegacy.ttf` prioritized before COLRv1 `NotoColorEmoji.ttf`, `C:\Windows\Fonts\` on Windows), keeping `Inter-Regular.ttf` as last-resort fallback.
  5. `examples/demo/android/build.py`, `examples/demo/android/AndroidManifest.xml`: Compiled `assets/Graves.png` into `mipmap-xxxhdpi/ic_launcher.png`.
  6. `src/phase1_test.odin`, `src/phase2_test.odin`: Added `touch_held_and_hover_feedback_lifecycle` and `text_bridge_composing_snapshot_and_key_commands`.
- **Why:** Real-device testing on Note20 Ultra uncovered that SDL's `SDLDummyEdit` was still stealing IME focus from `SatiTextBridge`, causing Samsung Keyboard typing, Keys Cafe buttons, and clipboard paste to fail, while `Magnifier` targeted an empty transparent view, touch down skipped `held`, and `NotoColorEmoji.ttf` used COLRv1.
- **What It Fixed:** Restored full Samsung Keyboard + Keys Cafe typing/navigation/selection/copy/paste, pressed/hover visual feedback on touch, non-blank line-clamped `Magnifier`, system fonts by default, and `Graves.png` launcher icon.
- **Verification:**
  - `odin test src -linker:lld`: 105/105 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `aapt2 dump badging examples/demo/android/build/sati-demo-arm64-v8a.apk`: verified `icon='res/mipmap-xxxhdpi-v4/ic_launcher.png'`.
  - Live Note20 Ultra (`R5CN71238XE` via `adb`): verified `mServedView=SatiTextBridge` / `mServedInputConnection=SatiInputConnection` via `dumpsys input_method`, Samsung Keyboard typing (`Sati Phoenixaqp`), Keys Cafe `Select All` + `Copy` + `>` + `Paste` (`Sati PhoenixaqpSati Phoenixaqp`), touch hold pressed color & clean release, floating `ActionMode` + handles, and non-blank line-clamped `Magnifier` via real `screencap` screenshots. (Final bitmap CBDT emoji APK built cleanly and installed on `R5CN71238XE`; live color-emoji screenshot deferred because user's foreground app was active.)

---

### Entry #06 (2026-12-06 — Transparent Adaptive App Icon, 4-Direction Selection Auto-Scroll, Compose Android Polish & `OpenMoji-Color.ttf` COLRv0 Emoji)

- **Summary:**
  1. `examples/demo/android/build.py`: Added pure-Python `make_square_icon` RGBA PNG padder + `res/mipmap-anydpi-v26/ic_launcher.xml` (`@android:color/transparent` background + padded `ic_launcher_foreground.png` from `assets/Graves.png`) + `assets/OpenMoji-LICENSE.txt` notice packaging.
  2. `src/text_edit.odin`, `native/android/java/org/satiphoenix/SatiSelectionOverlay.java`, `src/phase2_test.odin`: Implemented 4-direction edge auto-scrolling (`EDGE_ZONE_DP = 20`, proportional speed `45..720 dp/s`, frame-paced `16ms` wakes) during selection handle & pointer drags, non-collapsing handle drag endpoint guard, `fieldBoundsPx` handle visibility/coercion, lateral `magW/2` magnifier auto-hide, empty-field magnifier suppression, and cursor-handle tap-to-toggle `ActionMode`. Added `text_input_selection_drag_edge_autoscroll`.
  3. `native/android/java/org/satiphoenix/SatiTextBridge.java`: Switched `ActionMode` paste availability check to `ClipDescription.hasMimeType("text/*")` (no `getPrimaryClip()` toast on Android 12+).
  4. `src/fonts_system.odin`, `src/fonts.odin`, `src/test.odin`: Replaced Android CBDT/COLRv1 emoji fallbacks with embedded `assets/OpenMoji-Color.ttf` (`COLR v0`) attached via `add_font_fallback`; removed removed `Inter-Regular.ttf` embed from `src/fonts.odin` (system fonts are now required/primary; `src/test.odin` embeds `assets/DwellerNerd-Regular.ttf` for test-only glyph metrics).
- **Why:** Real-device testing caught `SDL3_ttf 3.2.2` crashing (`SIGSEGV` in `TTF_UpdateText`) on Android's CBDT bitmap emoji fonts (`SamsungColorEmoji.ttf`, `NotoColorEmojiLegacy.ttf`) and rendering blank advance on COLRv1 (`NotoColorEmoji.ttf`), while legacy `ic_launcher.png` had a white launcher background and handle drags needed 4-direction edge auto-scroll.
- **What It Fixed:** Eliminated white app icon background on OneUI Launcher, fixed Android color emoji crashes with full-color `OpenMoji-Color.ttf` (`COLR v0`) rendering, enabled smooth 4-direction selection handle auto-scrolling, and aligned Android clipboard/magnifier/handle behavior with Compose Multiplatform specs.
- **Verification:**
  - `odin test src -linker:lld`: 106/106 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `aapt2 dump badging examples/demo/android/build/sati-demo-arm64-v8a.apk`: verified `icon='res/mipmap-anydpi-v26/ic_launcher.xml'`.
  - Live Note20 Ultra (`R5CN71238XE` via `adb`): verified transparent adaptive `Graves.png` icon on OneUI Launcher, full-color `OpenMoji-Color.ttf` emojis in `text_input` with zero `SIGSEGV`/errors, horizontal selection handle auto-scroll (`Sati Phoenixaq ...` scrolled & expanded to right edge), and vertical multiline selection handle auto-scroll (`Line one..Line5` scrolled & expanded down to `Line6..Line two`).

---

### Entry #07 (2026-12-06 — Native Android `AFontMatcher` System Fonts & Native Color Emoji Rasterizer)

- **Summary:**
  1. `src/fonts_system.odin`, `examples/demo/android/build.py`: Removed bundled `assets/OpenMoji-Color.ttf` `#load` and `assets/OpenMoji-LICENSE.txt` packaging; replaced hardcoded Android font paths with official NDK `libandroid.so` `AFontMatcher` (`AFontMatcher_create`, `AFontMatcher_setStyle`, `AFontMatcher_match`, `AFont_getFontFilePath`, `AFont_close`, `AFontMatcher_destroy`, API 29+) discovery for `"sans-serif"` primary and non-emoji script fallbacks (with static Roboto fallback only for API < 29), plus a minimal generated fallback launcher icon in `build.py` when `assets/Graves.png` is absent.
  2. `native/android/java/org/satiphoenix/SatiActivity.java`, `src/platform_android.odin`: Added `SatiActivity.rasterizeSystemEmoji(byte[] utf8Bytes, int pixelSize)` (`android.graphics.Bitmap` `ARGB_8888` + `Canvas` + `Paint` -> RGBA8888 bytes) and `android_rasterize_system_emoji` via cached `g_mid_rasterize_emoji` (`"([BI)[B"`) and `jni_call_object_method_a` (JNI table slot 36).
  3. `src/fonts.odin`: Added `SYSTEM_EMOJI_FONT`, `Fonts.system_emojis` / `system_emoji_ids` (freed in `font_shutdown`), `Text_Cluster_Fallback.system_emoji_id`, `font_intern_system_emoji`, and integrated into `font_graphemes_resolve`, `font_grapheme_glyphs` (setting `source = {0, 0, px, px}` and square `bounds`), `font_shape_uncached` (inspecting Android emoji runs even when `SDL_TTF` omits `COPY` ops), and `font_rasterize` (converting sRGB-premultiplied `ARGB_8888` pixels into Sati's linear-premultiplied `KIND_COLOR_GLYPH` atlas).
- **Why:** User deleted bundled `OpenMoji-Color.ttf` and required genuine Android system fonts and system color emojis using official Android APIs rather than bundled emoji assets, while avoiding `SDL3_ttf 3.2.2` CBDT `SIGSEGV` crashes and COLRv1 blank advances.
- **What It Fixed:** Eliminated the 3rd-party emoji font bundle, enabled dynamic OEM/Samsung system font resolution via `AFontMatcher`, and rendered authentic Samsung OneUI color emojis into Sati's GPU glyph atlas without crashes or halo artifacts.
- **Issues / Hiccups Encountered:**
  1. `SDL_TTF` omits `COPY` ops when an emoji glyph is missing from all loaded fonts, leaving `inspect_graphemes = false` and `source_font == nil` (`!incomplete`).
  2. `font_grapheme_glyphs` initially left `Text_Glyph.source` at `{0, 0, 0, 0}`, causing the renderer to sample a 0×0 texel rect (blank advance).
- **How We Fixed Them:**
  1. Added `ODIN_PLATFORM_SUBTARGET == .Android` cluster/emoji-codepoint checks in `font_shape_uncached` and `font_graphemes_resolve`.
  2. Set `source = {0, 0, px, px}` on `SYSTEM_EMOJI_FONT` glyphs in `font_grapheme_glyphs`.
- **Verification:**
  - `odin test src -linker:lld`: 106/106 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `build.py --abi arm64-v8a`: built and signed `examples/demo/android/build/sati-demo-arm64-v8a.apk` cleanly.
  - Live Note20 Ultra (`R5CN71238XE` via `adb`): verified `AFontMatcher` system text rendering and genuine Samsung OneUI color emojis (`Sati Phoenix🫠😅`) inside `text_input` via `screencap` (`phone_sys_emoji_verified.png`) with zero `SIGSEGV`/JNI errors in `logcat`.

---

### Entry #08 (2026-12-06 — `magik.jpg` Adaptive App Icon & Full Demo Redesign)

- **Summary:**
  1. `examples/demo/android/build.py`: Switched Android adaptive launcher icon source from `assets/Graves.png` to `assets/magik.jpg`, converting JPEG sources to 32-bit RGBA PNG (`magick <src> -auto-orient png32:<dst>`) before generating `ic_launcher.png` and padded `ic_launcher_foreground.png`.
  2. `examples/demo/main.odin`, `examples/demo/layout.odin`: Increased desktop initial window size to `960x720` and rewrote the demo from scratch into a 5-tab (`Overview`, `Text & IME`, `Table (10k)`, `Workspace`, `Drag & Native`) production-grade showcase covering all Sati widgets, native dialogs (`show_alert`, `open_file_dialog`), haptics (`trigger_haptic`), theme switching (`System` / `Dark` / `Light`), `selectable_text`, password `text_input`, `search_input`, `number_input`, 10k-row `table`, `splitter` + `tree` + `virtual_list`, internal/external drag-and-drop + `context_menu`, and live `Platform_Capabilities` / safe-area insets—all using demo-local card/pill styling without altering any `src/` widget defaults.
- **Why:** `assets/Graves.png` was replaced by `assets/magik.jpg`, and the previous demo layout predated many of Sati's newer widgets and native platform integrations.
- **What It Fixed:** Restored a real adaptive launcher icon from `assets/magik.jpg` and showcased Sati's complete feature set cleanly on both desktop and portrait mobile.
- **Issues / Hiccups Encountered:**
  1. Initial helper `demo_open_card` called `sati.box()` inside a helper proc, which would defer-close the box on helper return instead of wrapping caller children.
  2. Minor Odin type/field mismatches in the first draft (`sati.Border` vs `Border_Side`, `color_primary_hovered`, `Dialog_Handle` `distinct u64`, `Alert_Config.severity`, `Haptic_Kind.Tap`, `Selectable_Text_Config`).
- **How We Fixed Them:**
  1. Replaced `demo_open_card` with `demo_card_style(palette, &card_borders)` returning `sati.Box_Config` directly to `sati.box(...)` in the caller block.
  2. Updated the struct/enum names to match `src/widgets.odin`, `src/native_dialogs.odin`, `src/platform.odin`, and `src/text_edit.odin`.
- **Verification:**
  - `odin test src -linker:lld`: 106/106 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `build.py --abi arm64-v8a` & `aapt2 dump badging`: built and verified `icon='res/mipmap-anydpi-v26/ic_launcher.xml'`.
  - Live Note20 Ultra (`R5CN71238XE` via `adb`): installed and launched `SatiActivity`, verified crisp responsive layout in `screencap` (`phone_new_demo.png`) with zero `SIGSEGV`/JNI errors in `logcat`.

---

### Entry #09 (2026-12-06 — Continuous Long-Press Drag Selection, Gesture Cancel Cleanup & Focus-Loss Composition Reset)

- **Summary:**
  1. `src/touch.odin`: Updated `touch_handle_move` (`case .Long_Pressed:`) and `touch_tick` so non-drag-capturing targets (like `text_input` and `selectable_text`) receive continuous `capture_active` pointer-drag updates after long-press fires—preventing parent `Scroll_Drag` from hijacking the gesture and keeping edge auto-scroll alive even when the finger is held stationary outside the viewport. Updated `touch_handle_cancel` to clear `long_press_dragging`, `handle_drag_active`, and `pointer_gesture` on system interruption.
  2. `src/text_edit.odin`: Added `long_press_dragging: bool` to `Text_Edit_State`; enabled long-press on unfocused fields to focus + select the word and transition seamlessly into word-granular drag selection (forward and backward across the original anchor word, hiding handles/toolbar during drag and showing them on release); integrated `long_press_dragging` with 4-direction edge auto-scroll without collapsing the word selection to `.Caret`; and cleared uncommitted `edit.composition` on focus loss (even when a modal/scope is active).
  3. `src/phase2_test.odin`: Added `text_input_long_press_drag_and_cancel` and `text_input_focus_loss_clears_composition`.
- **Why:** Previously, `response.long_pressed` selected a word and immediately opened handles/menu without transitioning into a live drag, forcing users to lift their finger and grab a teardrop handle to extend selection; additionally, unfocused long-presses were skipped, `touch_handle_cancel` didn't clear active drag flags, and `edit.composition` could linger when focus was lost while a modal scope was active.
- **What It Fixed:** Seamless long-press → drag-to-select (including backward across the anchor word and stationary edge auto-scroll) → release to show handles & toolbar, clean system-cancel recovery, and reliable IME composition cleanup on focus loss.
- **Issues / Hiccups Encountered:**
  1. `route_input_events()` clears `interaction.results` at the start of `begin_frame()`, so `touch_tick` also had to refresh `capture_active` for `.Long_Pressed` targets.
  2. Focusing an unfocused field *after* `if edit.owner != element` caused the next frame to overwrite the long-pressed word selection with `{len, len}`.
  3. Reusing `edit.handle_drag_active` during `long_press_dragging` caused edge auto-scroll to collapse the word selection to `handle_drag_kind = .Caret`.
- **How We Fixed Them:**
  1. Refreshed `capture_active` in `touch_tick` while `touch.phase == .Long_Pressed`.
  2. Moved the unfocused `response.long_pressed` `set_focus` check before `if has_focus { if edit.owner != element ... }`.
  3. Kept `edit.long_press_dragging` separate from `edit.handle_drag_active` in the edge auto-scroll hit-test branch.
- **Verification:**
  - `odin test src -linker:lld`: 108/108 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Linux `./demo` built cleanly.
  - `build.py --abi arm64-v8a`: Built `examples/demo/android/build/sati-demo-arm64-v8a.apk` cleanly.
  - Live Note20 Ultra (`R5CN71238XE` via `adb`): Installed and launched `SatiActivity` with zero `SIGSEGV`/JNI errors in `logcat`.

---

### Entry #10 (2026-12-06 — Android Keyboard Flicker/Re-Open Fix & 1:1 Gmail Frontend Demo)

- **Summary:**
  1. `examples/demo/android/AndroidManifest.xml`: Changed `android:windowSoftInputMode="adjustResize"` to `"adjustNothing"` so opening/closing the Android IME never resizes the Vulkan `SurfaceView` or triggers swapchain recreation flicker (Sati tracks `imeBottomPx` via `WindowInsets` instead).
  2. `src/text_bridge.odin`, `src/text_edit.odin`, `src/platform_android.odin`, `SatiActivity.java`, `SatiTextBridge.java`: Added `ime_show_seq: u32` (bumped on touch press in `text_input`), included it in `text_bridge_publish` dirty detection, updated `syncTextBridge(long revision, boolean active, int imeShowSeq)` (`"(JZI)V"`), and updated `SatiTextBridge.onSnapshotUpdated` to re-invoke `imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT)` when an already-focused field is tapped again after the keyboard was closed.
  3. `examples/demo/{main.odin,icons.odin,data.odin,layout.odin}`: Rebuilt the demo from scratch as a 1:1 Gmail frontend UI (without altering any `src/` widget defaults) featuring custom vector icons drawn with Sati primitives (4-color Gmail M logo, 5-point star polygon, spinning refresh arc, inbox/sent/drafts/snooze/trash/archive/search/pencil/label/theme icons), animated collapsible sidebar (`animate_f32`), live Search Mail filter, Inbox category tabs (`Primary`, `Social`, `Promotions`), scrollable mail list with bulk selection & stars, Reading Pane with `selectable_text` & inline Reply composer, Compose modal (`Send` -> `Sent` folder), Light/Dark Gmail themes, and an Undo snackbar toast.
- **Why:** `adjustResize` resized the Vulkan surface on every IME open/close causing flicker, `SatiTextBridge` only called `showSoftInput` when `snap.owner != lastOwner` (so tapping an already-focused box after closing the keyboard didn't re-open it), and the user requested a Gmail-style showcase of Sati's primitives, animations, and widgets.
- **What It Fixed:** Eliminated IME surface-resize flicker, enabled re-opening the keyboard by tapping an already-focused `text_input`, and delivered a responsive Gmail frontend demo.
- **Issues / Hiccups Encountered:**
  1. Initial `layout.odin` draft used `r.clicked` / `{cursor = .Pointer}` / `placeholder_color` and opened `sati.box` inside `gmail_icon_button`.
- **How We Fixed Them:**
  1. Switched to `r.activated`, `sati.interact({}, {}, ctx)`, and `gmail_icon_interact` called inside a caller-owned `sati.box(...)`.
- **Verification:**
  - `odin test src -linker:lld`: 108/108 tests passed, 0 memory leaks.
  - `odin test src/layout -linker:lld`: 3/3 tests passed, 0 memory leaks.
  - `nu build.nu`: Desktop `./demo` built cleanly with 0 warnings.
  - `build.py --abi arm64-v8a`: Built `examples/demo/android/build/sati-demo-arm64-v8a.apk` cleanly. (Phone `adb` launch skipped because user is actively using their phone.)

### Entry #11 (2026-12-06 — Offline Gmail spec verification)

- **Reference:** `/tmp/opencode/gmail-source/mail.html` is a Google Accounts sign-in capture (`accounts.google.com`, “Sign in”, “Email or phone”), without the desktop inbox DOM. The root CSS was inventoried (`a.css`, `aaz.css`, `akk.css`, `css2.css`, `css2t.css`, `g.css`, `l.css`, `mm.css`, `nn.css`, `s.css`, `uu.css`, `y.css`). `a.css`, `akk.css`, and `y.css` contain the shared Google colors used for the light demo (`#0b57d0`, `#c2e7ff`, `#d3e3fd`; `akk.css` and `y.css` also contain `#1f1f1f` and `#444746`). The CSS references Roboto and Google Sans; the demo uses Sati's platform sans-serif. The desktop inbox layout is verified against the requested spec, with exact Gmail parity unverified. There is no Android Gmail reference capture.
- **Desktop spec:** The two-account chooser leads to separate synthetic mailboxes. The inbox renders with outline checkbox and star controls, Primary / Promotions / Social / Updates tabs, the Ask Gmail search pill, Purchases and expandable More, and the Calendar / Keep / Tasks / Contacts / add-ons rail. The original blank inbox was caused by a list placed inside a one-pixel divider; the divider now closes in a separate procedure scope. Mail rows constrain sender and subject/snippet to their allocated columns so dates and quick actions stay in view. The docked Compose panel reserves vertical space for recipient validation. Menus, scrollbars, Send and Undo use demo styling, and the Gmail palette is converted from sRGB to Sati's linear rendering space.
- **Fonts and overflow:** `examples/demo/icons.odin` embeds both licensed Material Symbols faces and calls `set_default_font(DEFAULT_FONT)`; icons opt into those faces. On Linux, Fontconfig resolves `NotoColorEmoji.ttf`. The previous ✅ capture showed its bitmap strike at atlas size and shifted the subject. `src/fonts.odin` retains strike pixels for the atlas and scales their destination bounds and advance to the requested size, compensating for the inflated shaped-line metrics. The live 1200×820 inbox shows the green check at text size on the correct baseline. The 850×600 capture preserves the mailbox columns and scrolls to the remaining rows. The 850×320 capture preserves the Compose actions with the validation banner displayed. Android's reading pane now word-wraps message bodies; it uses display text because the read-only text input scrolls horizontally. Desktop retains selectable text; editable multiline fields still use the toolkit's explicit line breaks and horizontal scrolling.
- **Interaction verification:** On Linux, nested star and checkbox clicks kept the inbox open; bulk Archive changed the Primary inbox from 16 rows to 15 and Undo restored the row. Mark all as read applied across all four inbox categories (five unread became zero), and Undo restored those five. Also exercised search options, each category, Purchases, More, the Calendar panel, both accounts, reopening a draft, sending it to Sent, and missing-recipient validation. On the x86_64 emulator, exercised both accounts, nested star vs. opening a thread, archive from the reader, typed `tablet` search, and the wrapped reading view. A newly composed message to `qa@example.test` appeared in Riley's local Sent folder. These paths use the normal frame, event and rendering loop.
- **Builds:** The Linux demo built with `odin build examples/demo -o:none -linker:lld`. `odin test src -linker:lld` passed 106 tests; `odin test src/layout -linker:lld` passed 3. Both APKs were built in `examples/demo/android/build/`; x86_64 was installed and exercised on `emulator-5554`. arm64-v8a was build-verified only. The Java toolchain emitted deprecation notes.
- **Artifacts and scope:** `/tmp/opencode/gmail-spec/` contains the synthetic-only desktop and Android verification screenshots. Mailbox changes and account state are in memory for the running session. Send updates the local Sent view; Ask Gmail searches the fixtures, and external services use offline feedback or placeholder panels.

**Live Zen reference follow-up:** The signed-in desktop inbox provided the layout that the saved sign-in HTML lacked. The redacted reference (`/tmp/opencode/gmail-spec/zen-gmail-inbox-redacted.png`) and toolbar menu crop confirm the wide search pill, four equal-width tabs, light row checkboxes, and the icon and label in the toolbar’s Mark all as read menu. The demo now reserves space for the fixed header controls and gives the search pill up to 720 logical pixels, lets the tabs fill the mail card, and aligns that menu with the live reference. A fresh Linux build verified the layout and Mark all as read in `/tmp/opencode/gmail-spec/desktop-zen-matched-more.png` and `desktop-zen-marked-read.png`. The live reference still differs in typography and service glyph artwork; the Android layout has no live reference.

### Entry #12 (2026-12-06 — Desktop row interactions against live Gmail)

- **Reference:** Zen DevTools supplied sanitized DOM structure and computed CSS in `/tmp/opencode/gmail-spec/zen-ui-styles.json` and `zen-row-styles.json`. Gmail uses 40 CSS-pixel rows (`tr.zA`) inside its scrolling `.Tm.aeJ` viewport; the table and viewport have the same width. Live interaction screenshots show no scrollbar at rest, a slim thumb during scroll, and a tinted track on pointer hover. The row context menu uses icons, groups, separators, and hover submenus, separate from the toolbar overflow menu. The capture directory contains cropped or redacted references, without a mailbox export.
- **Changes:** Desktop rows now treat pointer targets on their nested buttons as belonging to the row, preventing the controls from removing themselves on hover. The desktop inbox scrollbar overlays the list with no border or reserved layout width, matches the visible/idle interaction states, and still supports dragging. The row-level right-click menu anchors to the pointer, fits the viewport, provides category/folder/label submenus, and operates on local fixtures. Google Tasks and forward-as-attachment remain offline placeholders.
- **Verification:** Compared stationary hover captures (zero pixels changed), clicked all four quick actions, opened and dismissed the message menu, moved a message to Promotions through its submenu, marked a message unread, opened a separate message window, and checked wheel scrolling, thumb hover and dragging at 1200×600. Closed the test windows. The desktop build and all 109 existing tests passed.

### Entry #13 (2026-12-06 — Desktop Gmail sidebar)

- **Live reference:** Zen's expanded sidebar is 256 CSS px wide. Compose starts at `(8, 72)`, is 56 px high, and the 32 px folder highlights start at the left edge with rounded right corners. The collapsed sidebar keeps a 72 px icon rail and expands over the inbox on hover. The More list includes Important, Scheduled, subscription management and label controls in addition to All Mail, Spam and Trash.
- **Implementation:** The desktop sidebar matches those dimensions and retains Compose and folder navigation in compact mode. Label creation, renaming, removal, and assignment use one per-account label list. Important and Scheduled are local mailbox views; the Scheduled fixture does not deliver anything. Manage subscriptions updates local fixture opt-out state.
- **Verification:** Exercised the compact Compose button, hover-open and dismissal, navigation through the hover panel, Important and Scheduled, create and duplicate-name validation, assignment via a message's context menu, filtering, rename and remove, and subscription opt-out. Switching between Morgan and Riley kept labels isolated. Screenshots are in `/tmp/opencode/gmail-spec/` under `sidebar-*`.

### Entry #14 (2026-12-07 — Demo sign-in, mailbox fixtures and icon hover)

- **Sign-in reference:** `/tmp/opencode/gmail-source/mail.html` contains the Google Accounts sign-in page for Gmail. The saved CSS specifies the two-column desktop card, 840/1040 px width breakpoints, 384 px minimum card height, 28 px corners, and a 48 px Google mark. The demo uses the public Google mark from that page and an OFL Google Sans font. The normal app font is restored after asset loading so Linux emoji fallback still works. The demo email control only selects the two preset local accounts; it has no credential entry or Google authentication.
- **Mail fixtures:** Morgan starts with 72 Primary and 57 each in Promotions, Social and Updates. Riley starts with 58 Primary and 56 in each other inbox category. Both also have separate Spam samples. The reading view renders fixture-specific newsletter, invitation, receipt, alert and scam cards from native UI blocks, including sample attachment metadata and reserved `.example.test` link text. The links only display local feedback. No email HTML, remote images, links, or attachments are executed or fetched.
- **Icon feedback:** Desktop icon buttons use delayed labels, pointer and focus styling, subdued row icons at rest, and genuinely disabled first/last pagination controls.
- **Verification:** Checked both sign-in flows and all eight category counts in the desktop UI, paging to 51–72, formatted newsletter rendering, the scam link feedback, the Archive tooltip, and the Linux emoji. The fixture-count regression test and 109 engine/layout tests passed. Both APKs built; Android was not launched. Screenshots are in `/tmp/opencode/gmail-spec/` under `sign-in-*` and `fixtures-*`.
