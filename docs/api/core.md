# Core API

[Reference index](README.md) · [Declarations](declarations.md)

## Contexts and frames

| API | Contract |
| --- | --- |
| `init(title, width, height, options, build_ui, ctx) -> Error` | Initializes the default or given `^Context` and creates a native window. Supply `build_ui` to run via `sati.run()`, or `nil` for a manual `next_frame` loop. `.None` on success. |
| `open_window(build_ui, title, width, height, options, ctx) -> Error` | Registers an additional native window with a required `build_ui` callback on a distinct `^Context` for `sati.run()` or `next_window_frame()`. |
| `init_headless(width, height, options, ctx) -> Error` | Initializes an offscreen headless context (`320×200` default) with no SDL window or GPU device for deterministic testing. |
| `set_headless_viewport(size, ctx) -> bool`, `set_headless_pixel_density(density, ctx) -> bool` | Updates headless logical viewport or DPI scale between frames and requests redraw on change. |
| `next_frame(ctx) -> bool` | Single-window loop helper: pumps platform events, waits up to the next deadline, and returns `true` when ready for `begin_frame`, `false` to exit. |
| `next_window_frame() -> ^Context` | Shared platform event pump across open windows; returns the next `^Context` ready for `begin_frame`, or `nil` when all windows close. |
| `run() -> bool` | Runs the managed event loop for all windows initialized with `build_ui`, automatically freeing `context.temp_allocator` after each window frame. |
| `begin_frame(ctx) -> bool`, `end_frame(ctx) -> bool` | Begins declaration (`completed` input routed) and finishes/prepaint/paints/presents (`building` swaps into `completed` on success). |
| `close_window(ctx)`, `request_close(ctx)`, `deinit(ctx)` | Closes a native window (deferred past open frame), requests close on next turn, or frees manual/headless context state. |
| `request_frame(ctx)`, `set_fps(fps, ctx) -> bool` | Schedules a demand-driven wakeup or updates `Frame_Rate` (`f32` cap or `Frame_Mode`: `.Vsync`, `.Adaptive`, `.Uncapped`, `.OnDemand`, `.LowLatency`). |
| `handle_event(event, ctx)` | Feeds an SDL event from a host-owned event loop into `ctx`. |
| `get_window_id`, `set_window_title`, `get_window_size`, `set_window_size`, `get_window_position`, `set_window_position` | Window identity, title, logical client size, and position. Windows accepts a requested client size and uses screen pixels for the outer window position. Wayland doesn't expose absolute toplevel position or a request to force a toplevel size; use size hints and compositor-driven move/resize there. Treat native window IDs as opaque. |
| `show_window`, `hide_window`, `raise_window`, `maximize_window`, `minimize_window`, `restore_window` | Window visibility and state. Native Wayland supports show and hide; the other state wrappers require SDL. |

On desktop Linux, set `Window_Options.native_wayland = true` and `gpu = .CPU`
to use the native Wayland SHM path. Use `.LowLatency` for demand-driven
frames. A single app loop uses one window backend, and modal children inherit
their owner's backend.

`.LowLatency` uses the same demand-driven scheduling as `.OnDemand`. Where
SDL supports mailbox presentation, it skips the pre-input fence wait, uses
at least two frames in flight, and retries a busy swapchain after draining
events. Without mailbox support it behaves like `.OnDemand`. The bundled
Linux Vulkan backend also polls for a free swapchain image without waiting;
system SDL or the current Windows SDL bundle may still wait inside image
acquisition. Swapchain recreation can still stall during resize.

### Owned modal windows

Set `Window_Options.modal_parent` to an existing native context when initializing
a modal top-level window in a separate context. Render each context through
`next_window_frame()` or `run()`; load the child's fonts and images into the
child's context. While a child is open, Sati discards input routed to the owner.
Closing the owner also closes its modal children. Use `get_window_id(child)`
to detect a window-manager close in a manual loop. Decoration, placement and
focus transitions are controlled by the window backend and window manager.

### Transparent Vulkan windows

`DEFAULT_WINDOW` includes `{.RESIZABLE, .HIGH_PIXEL_DENSITY}` with `gpu = .Integrated`. It also includes `.TRANSPARENT` on desktop. For transparent desktop windows, leave root areas unpainted or set background alpha `< 1` (`color.a = 0.85`). Sati bundles SDL3/Vulkan transparency support under [vendor/sdl3](../../vendor/sdl3/README.md).

## Layout and geometry

| API | Contract |
| --- | --- |
| `box(config, id, ctx) -> bool` | Opens a layout box with automatic lexical-scope close (`@(deferred_in_out)`). Children go inside the lexical block. |
| `open_box(config, id, ctx) -> bool`, `close_box(ctx)` | Explicit open/close pair sharing the same validation path as `box`. |
| `fit(min, max)`, `grow(min, max, weight)`, `fixed(size)`, `percent(fraction)` | Construct `Axis_Sizing`. `percent` rejects frames when `fraction > 1`. `grow.value` acts as weight (`<= 0` treated as `1`). |
| `insets(value)`, `corners(value)` | Uniform `Insets` and `Corner_Radius` constructors. |
| `id(label, index)`, `child_id(parent, name, index, ctx)`, `get_element_id(id, ctx)` | Build explicit sibling keys (`Element_Key`), scoped child keys (`Scoped_Element_Key`), or look up resolved `Element_ID` handles. |
| `element_state($T, id, ctx) -> (^T, created)` / `element_state_remove` | Double-buffered arena POD storage keyed by `(Element_ID, typeid)`, reclaimed in $O(1)$ without destructors when unrendered. |
| `previous_bounds(id, ctx) -> (Bounds, bool)` | Reads published geometry from the `completed` frame (`false` on first frame or unmounted elements). |
| `get_viewport_size(ctx) -> [2]f32`, `get_pixel_density(ctx) -> f32` | Returns current logical viewport size and display density scale factor. |
| `get_scroll_info(id, ctx) -> Scroll_Info`, `set_scroll_offset(offset, id, ctx)` | Queries `{offset, viewport, content, found}` on `completed` geometry or clamps/sets scroll offset and updates active building `child_offset`. |
| `set_scroll_step(step, ctx)`, `get_scroll_step(ctx) -> f32` | Sets or queries per-context wheel units per tick (defaults to `DEFAULT_SCROLL_STEP :: 10`). |
| `window_drag_region(ctx)`, `window_resize_region(edge, ctx)` | Marks the currently open box as a native window drag or resize region. Call inside a successfully opened box during frame construction. |
| `get_window_hit_region(position, ctx) -> Window_Hit_Region` | Queries non-interactive hit regions (`.Draggable`, `.Resize_*`) for borderless custom window chrome (interactive targets return `.Normal`). |

`Box_Config` defaults to `{width = fit(), height = fit(), layout_direction = .LeftToRight, alignment = {.Start, .Start}}`. `alignment` axes accept `.Start`, `.Center`, `.End`, and `.Space_Between`. `Floating_Config` supports `anchor` (`.None`, `.Parent`, `.Viewport`, `.Element`), `target_alignment`, `self_alignment`, `offset`, `expand`, `z_index`, `inherit_clip`, `clamp_to_viewport`, and `flip_on_overflow`. Standalone geometry solver procs live in [layout/layout.odin](../../src/layout/layout.odin) (`compute_layout`, `position_nodes`, `flow_element`).

### Nested scroll and elastic edges

Set `scroll.handoff = true` on a child viewport to let the parent take
unconsumed motion. Put a `Nested_Scroll_Connection` in the parent's
`scroll.nested` to implement behavior such as a collapsing header. Its
`consume` callback receives `.Pre_Scroll` from outermost to innermost before
the child scrolls; `.Post_Scroll` offers the remainder in the opposite order.
Touch release offers velocity through `.Pre_Fling`; momentum that reaches the
end of its scroll route offers remaining velocity through `.Post_Fling`.
Return only the amount consumed, in logical units or logical units per second,
with positive values increasing scroll offsets. The callback and its data must
outlive the published frame. Read or update application state in it; declare
widgets in your normal frame callback.

`scroll.elastic = true` enables resisted movement past an edge on touch drag.
The content springs back without changing the canonical scroll offset outside
its limits. A second touch on that viewport can catch the rebound. Reduced
motion leaves scrolling direct and disables inertia and the elastic edge.

## Motion and text size

- `animate_spring_f32(id, target, config, ctx)` animates an element value and
  keeps its velocity when retargeted. Use `Spring_Config{duration = 0.4, bounce = 0.2}`
  for a spring with overshoot, or set `effect = true` for bounded interpolation
  such as opacity. Duration sets the spring's natural period. The frame helper
  respects reduced motion. Use `step_spring` for separately owned state.
- `scaled_text_size(size, ctx)` converts a requested size into Sati's logical
  units. Labels and text inputs use it while measuring and rendering. Set
  `unscaled_text = true` for glyphs used as fixed-size icons. Prefer fit or
  flexible heights for text that must grow. On Android, the bridge uses the
  OS's nonlinear sp conversion; apps that handle configuration changes in
  place should include `fontScale` in the activity's `configChanges`.

## Interaction and focus

Call `interact(id, config, ctx) -> Response` inside or alongside a box declaration to register a hit target and inspect resolved input for its `completed` geometry.

| `Response` field | Meaning |
| --- | --- |
| `hovered` | Topmost non-blocked target at `pointer.position`. |
| `pressed`, `press_count`, `press_modifiers` | Primary mouse press landed on target in this frame (plus multi-click count and modifiers). |
| `held` | Captured by active primary press or keyboard activation hold (`Space`). |
| `captured`, `dragging`, `press_origin`, `pointer_position` | Active pointer capture state, start coordinates, and current pointer position. |
| `activated`, `click_count` | Activation fired (pointer press/release according to `activate_on`, `Enter`, or `Space` release) and consecutive click count. |
| `secondary_pressed`, `secondary_clicked`, `middle_pressed`, `middle_clicked` | Right and middle mouse press / press-and-release clicks on target. |
| `middle_held`, `middle_released` | Middle-button gesture ownership and release, including release outside the original target. |
| `middle_origin`, `middle_position` | Middle-button press position on the press frame, and last gesture position while held or on release. |
| `focused` | `focus.visible && focus.id == target_id` (true on Tab/arrow navigation). |

| API | Contract |
| --- | --- |
| `get_response(id, ctx) -> Response` | Reads resolved `Response` without registering a target (useful before `open_box` when styling depends on hover/focus). |
| `set_focus(id, visible, ctx)`, `get_focus(ctx) -> Element_ID` | Moves keyboard focus to an eligible target or reads currently focused `Element_ID`. |
| `begin_focus_scope(id, ctx) -> Focus_Scope`, `end_focus_scope(scope, ctx)` | Restricts hit-testing and Tab navigation to targets registered inside the scope, restoring prior focus on close. |
| `key_pressed(key, id, modifiers, ctx) -> bool` | Consumes one matching unconsumed `.Key_Down` routed to `id`. |
| `shortcut_pressed(key, modifiers, ctx) -> bool` | Consumes one matching unconsumed `.Key_Down` anywhere in the frame. |
| `set_capture_anchor(anchor, id, ctx)`, `get_capture_anchor(id, ctx) -> [2]f32` | Stores/reads `[2]f32` drag anchor across capture frames (overshoot-safe drags). |
| `get_pointer_position(ctx)`, `set_cursor(cursor, ctx)`, `get_cursor(ctx)` | Reads pointer coordinates or sets/reads the frame's `Cursor_Kind`. |
| `set_text_input_area(bounds, cursor_x, owner, ctx)` | Sets OS IME candidate window anchor bounds and owner ID. |
| `set_clipboard_text(text, ctx)`, `get_clipboard_text(allocator, ctx)` | Reads/writes system clipboard (or per-context mock clipboard in headless mode). |

## Drag-and-drop

| API | Contract |
| --- | --- |
| `drag_source(kind, payload, id, ctx) -> Drag_Source_Result` | Starts an internal drag after pointer travel reaches `DRAG_START_DISTANCE` (`5`), clones `payload`, sets `.Grabbing`, and returns `{dragging}`. |
| `drop_target(kind, id, ctx) -> Drop_Target_Result` | Checks if active drag of matching nonzero `kind` hovers or dropped on `id`; delivers `payload` once (`dropped = true`). |
| `is_dragging(kind, ctx) -> (active, position, drag_kind)` | Reports whether an internal drag (optionally matching `kind != 0`) is currently active. |
| `drag_preview(config, id, ctx)` | Draws an in-window preview that follows an active widget drag. |
| `start_external_drag(req, ctx)`, `poll_external_drag_result(ctx)` | Offers MIME data to another application. On Windows and Wayland, call during the initiating primary mouse drag. A supplied image or `icon_element` is optional. Poll for the negotiated result or cancellation. Wayland outbound drags require `wl_data_device` version 3 or later. |
| `set_external_drop_enabled(enabled, ctx)` | Enables or disables incoming native file/text drops on Windows and Wayland. Enabled by default; returns `false` if the toggle is unavailable. |
| `poll_external_drop(ctx) -> (External_Drop_Event, bool)` | Drains incoming native drop events in frame order. `.Begin`/`.Position` describe hover, `.Leave` ends an interrupted transfer, and `.File`/`.Text` are followed by `.Complete` on delivery. Clone the string if retaining it beyond the frame. |
