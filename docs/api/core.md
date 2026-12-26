# Core API

Verified against `src/app.odin`, `src/ui.odin`, `src/input.odin`, `src/platform.odin`, `src/animation.odin`, and `src/layout/layout.odin`.

## Contexts, Windows, and Frames

Sati supports single-window, multi-window, and headless (test/offscreen) contexts. All context-taking procedures accept `ctx: ^Context = nil` last and default to Sati's built-in default context. Desktop Linux uses native Wayland; Windows uses native Win32 (SDL3 is no longer used).

### Initialization & Window Loop
- `init(title, width, height, options = DEFAULT_WINDOW, build_ui = nil, ctx = nil) -> Init_Error`
- `init_headless(width, height, pixel_density = 1.0, allocator = context.allocator, ctx = nil) -> Init_Error`
- `deinit(ctx = nil)`: Destroys the context, window, fonts, images, and renderer resources.
- `run() -> bool`: Drives all open native windows until closed.
  - **Requirement:** Every open native window **must** have a non-nil `build_ui` callback (`window_loop_valid(true)` rejects windows without `build_ui`).
  - **CRITICAL `temp_allocator` RULE:** Each loop iteration wraps `next_window_frame_internal` → `begin_frame` → `build_ui` → `end_frame` in `runtime.default_temp_allocator_temp_begin()` / `default_temp_allocator_temp_end(temp)`. **Never call `free_all(context.temp_allocator)` inside `build_ui`** when using `run()` — doing so trips `out of order use of arena_temp_end`!
- `next_frame(ctx = nil) -> bool`: Single-window manual loop helper. **Fails if more than 1 native window is open.**
- `next_window_frame() -> ^Context`: Multi-window manual loop driver. Pumps all open native windows, auto-`deinit`s closing windows (and modal/popup children), and allows `build_ui == nil`. Caller drives `begin_frame(frame)` / `end_frame(frame)` and temp-allocator cleanup.
- `begin_frame(ctx = nil) -> bool`, `end_frame(ctx = nil) -> bool`: Bracket one UI frame.
- `end_frame_offscreen(ctx = nil)`, `end_frame_to_pixels(...)`, `capture_element_pixels(...)`: Headless/offscreen frame rendering and pixel readback (`capture_element_pixels` must be called *after* `end_frame`, never while a frame is open).

### `Window_Options` & `DEFAULT_WINDOW`
Actual `DEFAULT_WINDOW` (`src/app.odin`):
- `window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}` (clear `.TRANSPARENT` for opaque desktop windows: `opts.window_flags -= {.TRANSPARENT}`).
- `gpu = .CPU` (use `.Integrated`, `.Discrete`, or `.Auto` for Vulkan; live hot-swap via `set_gpu_preference` / `get_gpu_preference` / `get_gpu_device_info`).
- `fps = .Adaptive` (**CRITICAL:** `.Adaptive`, `.Vsync`, `.Uncapped`, and numeric `f32` caps render **continuously every frame**! Set `opts.fps = .OnDemand` or `opts.fps = .LowLatency` for 0% idle CPU sleep in `poll()`).
- `allowed_frames_in_flight = 1` (adjustable via `set_allowed_frames_in_flight`).
- `app_id`: Wayland `xdg_toplevel.set_app_id` identifier.
- `modal_parent`: Owner `^Context` for child modal/dialog windows.

### Window Control & Timing
- `show_window`, `hide_window`, `raise_window`, `maximize_window`, `minimize_window`, `restore_window`, `is_window_focused(ctx) -> bool`.
- `set_window_size`, `set_window_position` (return `false` if called while a frame is open or prepared), `set_window_min_size(min_w, min_h, ctx)`, `open_popup_window` (Linux).
- `get_viewport_size(ctx) -> [2]f32` (logical px), `get_fps(ctx)`, `set_fps(fps, ctx)` (`nil` defaults to `.Vsync`), `request_frame(ctx)`.
- `get_frame_time(ctx) -> f64` (monotonic seconds), `get_frame_dt(ctx) -> f32` (clamped to `FRAME_DT_MAX = 0.05`s), `advance_time(seconds, ctx)` (headless).
- `schedule_frame_in(delay_seconds: f32, ctx = nil)`: Wakes an `.OnDemand`/`.LowLatency` loop after `delay_seconds`. **Edge case:** `prepare_frame` resets `frame_wake_at_ns = 0` at the start of *every* frame; if any unrelated event wakes the loop early, callers must re-call `schedule_frame_in(remaining)` on that frame.

### Diagnostics
- `has_pending_redraw`, `get_internal_stats`, `get_painter_stats`, `set_painter_debug`, `get_painter_debug`, `invalidate_paint_cache`.

---

## Layout, Box Model & Geometry

### Boxes & Scopes
- `box(config = {}, id = {}, ctx = nil) -> bool` (`@(deferred_in_out)`), or explicit `open_box` / `close_box`.
  - **CRITICAL `@(deferred_in_out)` RULE:** Never write `_ = sati.box(cfg)` as a standalone statement for an empty/spacer box! Odin runs `box_end` at the end of the *enclosing* block, so the spacer stays open and traps all subsequent siblings inside it. Always write `if sati.box(cfg) {}` so it opens and closes immediately.
- `layer_box(config = DEFAULT_LAYER_BOX, id = {}, ctx = nil) -> bool` / `open_layer_box` / `close_layer_box`: Cached offscreen layer pass (`live = false`) with optional `opacity` and `opaque` flags.
- `open_control`, `configure_box`, `drag_icon_box`.

### Critical Differences vs CSS Flexbox / Box Model
1. **Borders take ZERO layout space:** `Box_Config.border` is purely visual and never passed to `layout_engine`. Default `inset = 0` paints *inside* `bounds` before children—so children inside a bordered box with `padding = 0` will paint **on top of** the parent's border! Add `border.width` to `padding` on bordered sides. Use negative `inset = -w` for CSS `outline` equivalents (paints outside `bounds` with zero layout impact).
2. **No margins:** Use parent `child_gap`, parent `padding`, or spacer boxes.
3. **No `flex-wrap`:** `Layout_Direction` is strictly single-line `.LeftToRight` or `.TopToBottom` (no `-reverse`, no multi-line box wrapping).
4. **`Grow` uses water-filling, not additive `flex-grow`:** Extra main-axis space repeatedly raises the child(ren) with the smallest `size / weight` to equalize final ratios. On overflow (`spare < 0`, non-scrollable axis), both `.Grow` and `.Fit` shrink from the **largest** child down toward `minimum`. `.Fixed` and `.Percent` never grow or shrink.
5. **`Percent` excludes gaps and has no `min`/`max`:** Along the flow axis, `percent(f)` is `f * (inner - (flow_child_count - 1) * child_gap)`. In bottom-up measurement it returns `0` (so a `.Fit` parent of `.Percent` children collapses to `0 + padding + gaps`). Values `> 1.0` reject the frame.
6. **Alignment is axis-based (`Alignment{x, y}`):** `.Start`, `.Center`, `.End`, `.Space_Between` (no `baseline`, `align-self`, `space-around`, `space-evenly`, or `stretch` enum—use cross-axis `grow()` to stretch).
7. **Floating & global `z_index`:** `Floating_Config{anchor, target, target_alignment, self_alignment, offset, expand, z_index, inherit_clip, clamp_to_viewport, flip_on_overflow}`.
   - `anchor == .Element` requires `target` to be declared **before** the floating box in the same frame (forward references reject the frame).
   - **`z_index: i16` is GLOBAL across the entire window** (no local stacking contexts). Main tree is `z = 0`; negative `z_index` paints behind the main tree.
8. **Scrolling & clipping:** `DEFAULT_SCROLL_STEP :: 36.0`. Enabling `scroll.{horizontal,vertical}` enables `clip` on those axes. Rounded-rect clipping applies visually when *both* `clip.horizontal && clip.vertical` and `corner_radius > 0`, but hit-testing checks axis-aligned `clip.bounds` only.
9. **No RTL in layout:** `Insets.left/right` and `.LeftToRight` are always physical; RTL is supported only in text shaping (`Text_Config.right_to_left`).

---

## Interaction, IDs, Focus & Raw Keyboard Input

### CRITICAL `ID` Scoping Rule (`resolve_element_id`)
- `ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}`.
- `string` and `Element_Key` (`sati.id("foo")`) are hashed against **`layout.open` (the currently open box)** as parent.
- Passing `{}` (omitting `id`) to a query (`interact()`, `get_response()`, `get_element_id()`, `previous_bounds()`, `get_scroll_info()`) refers to **the currently open box itself**.
- **Common bug:** Calling `sati.interact(sati.id("foo"))` *inside* `if sati.box(cfg, sati.id("foo")) { ... }` looks for a *child* `"foo"` under `"foo"`, fails (`id == 0`), logs `"Sati: invalid input target"`, and skips registration! **Always call `sati.interact()` (with no `id`) inside an open `box()`.** Pass `sati.id("foo")` only from the *parent* scope (before/after the child box), or pass a resolved `Element_ID` / `child_id`.

### `interact`, `Interaction_Config`, and `Response`
- `interact(id = {}, config = {}, ctx = nil) -> Response`
- `Interaction_Config` fields: `activate_on`, `click_count`, `keep_focus`, `disabled`, `pointer_only`, `text_input`, `captures_touch_drag`, `touch_drag_axis`, `disable_enter_activation`, `release_on_pointer_exit`, `captures_wheel`, `captures_tab`, `captures_backtab`.
- `Response` fields: `hovered`, `hovered_within`, `focused`, `focused_within`, `pressed`, `held` (mouse `held` requires **both** `captured && hovered`; keyboard `held` covers `Space` or `Enter` when `activate_on == .Release`), `activated`, `released`, `release_velocity`, `long_pressed`, `click_count`, `press_count`, `press_pointer_kind`, `secondary_pressed`, `secondary_clicked`, `middle_pressed`, `middle_clicked`, `middle_held`, `middle_released`, `wheel_delta`, `wheel_modifiers`, `pinch_scale`.
- Release-triggered keys report `pressed` on the initial key-down and `released` on key-up or Escape cancellation. Buttons use `release_on_pointer_exit` to report release when a held pointer leaves the target, re-arm on return, and avoid reporting a second release on mouse-up outside. Pointer capture is retained until mouse-up.
- Focus & scopes: `begin_focus_scope(id, ctx = nil, z_index: i32 = 0) -> Focus_Scope`, `set_focus`, `clear_focus`, `is_focused`.
- IME: `set_text_input_area(rect, ..., input_kind, capitalization, autocorrect, multiline, return_key, ctx)`.
- Cursors: `set_cursor(kind)`, `set_custom_cursor`, `get_custom_cursor`.

### Keyboard & Raw Keyboard Events
- `Modifier :: enum u8 { Shift, Ctrl, Alt, Super, Caps_Lock, Num_Lock, Alt_Graph }`, `Modifiers :: bit_set[Modifier; u8]`.
- `key_pressed(key, id = {}, modifiers = {}, ctx = nil) -> bool` and `shortcut_pressed(key, modifiers, ctx = nil) -> bool` mask modifiers to `{.Shift, .Ctrl, .Alt, .Super}` so active `Caps_Lock`/`Num_Lock` never breaks shortcuts.
- `raw_key_events(out: []Raw_Key_Event, ctx = nil) -> int`: Zero-allocation copy of all `.Key_Down`, `.Key_Up`, and `.Text_Commit` events for the current frame, preserving physical `scancode: Scancode` (Linux evdev keycode), logical `key: Key`, full `modifiers: Modifiers` (including `Caps_Lock`, `Num_Lock`, `Alt_Graph`), `repeat: bool`, `timestamp_ns: u64`, and UTF-8 `text: string`. Does not drop non-US/non-Latin keys when `scancode != 0`.

### Drag & Drop, Clipboard & Platform Services
- DnD: `open_drag_preview`, `close_drag_preview`, `start_external_drag(...) -> bool`, `get_external_drag_state`.
- Clipboard: `get_clipboard_text`, `set_clipboard_text`, `has_clipboard_text`, `set_primary_selection`, `get_primary_selection`, `has_primary_selection`, `set_clipboard_data`, `get_clipboard_data`.
- Platform metrics & services: `get_platform_metrics`, `get_platform_capabilities`, `get_safe_area_insets`, `get_keyboard_inset`, `is_keyboard_visible`, `trigger_haptic`, `open_url`, `show_window_system_menu`, `back_pressed`, `set_back_navigation_handled`.
- Native dialogs, menus & tray: `open_file_dialog`, `save_file_dialog`, `open_folder_dialog`, `poll_file_dialog`, `destroy_file_dialog_result`, `show_alert`, `poll_alert`, `open_color_picker`, `poll_color_picker`, `platform_file_read_all`, `platform_file_write_all`, `set_menu_bar`, `show_native_context_menu`, `create_tray`, `sync_tray_menu`, `poll_tray_action`, `destroy_tray`.
