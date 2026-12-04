# Core API

[Reference index](README.md) · [Declarations](declarations.md)

## Contexts and frames

| API | Contract |
| --- | --- |
| `init(title, width, height, options, ui_context, build_ui) -> Error` | Opens the default window, or initializes the given context. Supply `build_ui` to use `run`, or omit it to drive frames yourself. Success is `.None`. |
| `open_window(build_ui, title, width, height, options, ui_context) -> Error` | Opens a native window and registers its UI function for `run`. Use a distinct `Context` for each additional window. |
| `close_window(ui_context)` | Closes the native window and releases its context resources. If a frame is open, the close waits until `end_frame`. |
| `deinit(ui_context)` | Releases a manually managed context, including a headless one. |
| `next_frame(ui_context) -> bool` | Waits for SDL events or scheduled work for a single native context. Returns true when a frame is ready for `begin_frame`; false when the native loop should stop. Call outside a frame, on the SDL main thread. |
| `run() -> bool` | Runs the app’s event loop on the SDL main thread. Calls each window’s registered UI function between `begin_frame` and `end_frame`. Returns true when all native windows have closed; returns false if the loop cannot continue. |
| `next_window_frame() -> ^Context` | Runs the shared SDL event pump and returns the next native context ready for `begin_frame`. Applies close requests by deinitializing the affected contexts. Returns nil when no native windows remain or the loop cannot continue. Call on the SDL main thread and finish each returned frame before calling again. |
| `begin_frame(ui_context) -> bool` | Begins UI declaration on success. Finish exactly one successful begin with `end_frame`. |
| `end_frame(ui_context) -> bool` | Ends UI declaration and submits the frame. Close each lexical UI scope before calling it. A false result means the frame did not complete successfully. |
| `request_frame(ui_context)` | Schedules a redraw. For a host-owned loop, the host is responsible for scheduling its calls to begin and end. |
| `handle_event(event, ui_context)` | Pass an SDL event to a context from a host-owned event pump. Route window-specific events by window ID. |
| `set_fps(fps, ui_context) -> bool` | Changes FPS or presentation policy. See the [FPS table](../07-integration.md#frame-scheduling) for the meaning of each value. |
| `get_window_id`, `request_close` | Expose the SDL window ID and request closure on the next loop turn. |
| `set_window_title`, `get_window_size`, `set_window_size` | Set the title or read and set the logical window dimensions. |
| `get_window_position`, `set_window_position` | Read and set native position. These return failure on Wayland. |
| `show_window`, `hide_window`, `raise_window`, `maximize_window`, `minimize_window`, `restore_window` | Forward the operation to SDL for the native window and report success. |

`init` accepts a title and window dimensions directly. `Window_Options` supplies window flags, allocator and scratch capacity, frame scheduling, controller navigation, GPU selection, and optional Vulkan driver settings. Omitting the options uses `WINDOW_DEFAULT`, which sets resizable and high-density flags. An empty `window_flags` set requests no flags. Native windows are created hidden and revealed after the first frame's scene is composed, so the first visible pixels are UI rather than an unpainted surface; controller setup starts after that frame. Call `show_window` to reveal a hidden window earlier. Use `init_headless` with logical dimensions for a headless context, and `set_theme` to select a theme. See [app.odin](../../sati/app.odin) for the full options and error declarations.

### Transparent windows (Vulkan)

Sati’s [bundled SDL for Linux x86-64](../../sati/vendor/sdl3/README.md) supports transparent Vulkan windows. Import the bindings from `sati/vendor/sdl3` so the SDL types match Sati’s API.

Pass `window_flags = SDL.WindowFlags{.TRANSPARENT, .BORDERLESS, .HIGH_PIXEL_DENSITY}` in `init` or `open_window`. Leave areas unpainted where the desktop should show through, or draw a background with less than full opacity. The Vulkan surface must support premultiplied alpha (each color channel is scaled by its opacity). Stock SDL 3.4.20 and unsupported surfaces reject transparent windows.

## Layout and geometry

| API | Contract |
| --- | --- |
| `box(config, id, ui_context) -> bool` | Declares a container and defers cleanup to the lexical scope. Its children belong inside that scope. |
| `fit(min, max)`, `grow(min, max)`, `fixed(size)`, `percent(fraction)` | Construct one sizing axis. Fit measures content, grow distributes available space, and percent takes a fraction in the range 0–1. |
| `id(label, index)` | Creates a key for a child within its parent. |
| `child_id(parent, name, index, ui_context)` | Refers to a child by its key under a specified parent. |
| `get_element_id(id, ui_context) -> Element_ID` | Gets a live element handle, or a zero handle when the reference cannot be resolved. |
| `get_bounds(id, ui_context) -> (Bounds, bool)` | Reads published geometry from the most recently completed layout. Use the boolean before reading the dimensions. |
| `get_viewport_size(ui_context) -> [2]f32` | Returns logical viewport width and height. |
| `get_scroll_info(id, ui_context) -> Scroll_Info` | Returns `offset`, `viewport`, `content`, and `found` for an existing scrollable element. |
| `set_scroll_offset(offset, id, ui_context)` | Clamps a positive top-left scroll distance to the content extent of an existing scrollable element. |
| `spacer`, `separator` | Add empty space or a divider along an axis. |
| `grid` / `grid_cell` | Use explicit pixel-independent track lengths. Supply zero-based row and column indexes. Spans default to one track. |
| `tile_pane` / `tile` | Flow fixed-size tiles into rows. The pane width determines wrapping. |
| `split_pane` / `split_pane_section` | Keep the ratio in application state. Submit exactly two sections in order. Config supports both axes, pane minima, and divider size. |
| `scroll_pane` | Clips children to its viewport and supplies scrollbars. Vertical scrolling and bars default to enabled. Constrain the viewport to allow overflow. |
| `scrollbar` | Standalone control for an offset in `0 .. max(content - viewport, 0)`. The track pages, and the thumb drags. Returns whether input changed the offset. |

Set `width` and `height` with `fit()`, `grow()`, `fixed(units)`, or `percent(fraction)`. Alternatively, supply a sizing pair with `sizing = image_fit(...)`. Direct dimensions and grouped sizing share the same fields. So do direct `padding`, `child_gap`, `layout_direction`, and `alignment` and grouped `layout`. To vary a reused group, assign it first and then edit the field. Use `alignment = {y = .Center}` to center children vertically. Aspect ratio is width divided by height. Use `insets(value)` for uniform padding and border widths, or set `Insets` sides individually. Use `corners(value)` for a uniform radius, or set `Corner_Radius` corners individually. See [scope examples](../02-state-and-layout.md#put-a-widgets-children-inside-its-scope).

An empty `box()` fits its children on both axes, lays them out left to right from the top-left, and uses zero padding and gap. It has square corners and no fill, overlay, border, shadow, image, clipping, scrolling, or aspect ratio constraint.

Both alignment axes use `.Start`, `.Center`, or `.End`. `.Start` means left on `x` and top on `y`; `.End` means right or bottom.

Set `floating.anchor` to `.Parent`, `.Viewport`, or `.Element` to take a box out of normal flow. The default `.None` keeps it in flow. For `.Element`, set `target` to a handle or a scoped key for an earlier declaration. By default, the top-left corners attach with no offset or expansion, no inherited clipping, and pointer capture enabled. Use `target_alignment` and `self_alignment` to choose the attachment points, and `z_index` to order floating boxes for paint and hit testing.

Clipping is rectangular. A clipped axis scrolls when its content overflows. Wheel and touch scrolling stop at the edge by default. Set `clip.pass_scroll_to_parent = true` to forward any unconsumed distance to an ancestor scroll container.

## Interaction and focus

`interact(id, config, ui_context) -> Response` registers the target and returns a value for the input already resolved in this frame. Associate the ID with a submitted element. Use one call for a custom control's registration and response.

| `Response` field | Meaning |
| --- | --- |
| `hovered` | The target won pointer hit testing. |
| `pressed`, `press_count` | At least one routed pointer press, and its recorded count. |
| `held` | The normal press gesture or a keyboard activation is being held. |
| `captured` | An active pointer gesture still owns the target, including after moving outside its bounds. |
| `activated` | An activation fired. This can come from the keyboard or from a press-triggered target. |
| `click_count` | The consecutive pointer click count recorded for the target in this frame. |
| `focused` | Keyboard focus is visible for this target. |

`Interaction_Config.activate_on` defaults to Enter on press and pointer or Space on release. Use `.Press` or `.Release` to select explicitly. `click_count` specifies the required click count. The config also supports `keep_focus`, `pointer_only`, `disabled`, `keyboard`, `touch_drag`, `direction_keys`, `selection_keys`, and a preferred `cursor`.

| API | Contract |
| --- | --- |
| `get_response(id, ui_context) -> Response` | Reads the resolved response without registering a target. Use when a composite must inspect input before declaring the corresponding widget. |
| `get_pointer_position(ui_context)`, `get_drag_delta(id, ui_context)` | Return the logical pointer coordinates or the accumulated drag delta for the target in this frame. |
| `set_focus(id, visible, ui_context)`, `get_focus(ui_context)` | Move focus to an eligible registered target or read the focused ID. |
| `begin_focus_scope(id, ui_context)`, `end_focus_scope(scope, ui_context)` | Pair scope declarations in the same frame. Ending registration restores the enclosing registration scope and can assign focus within the active scope. Prefer built-in overlays for modal lifetime and focus restoration. |
| `shortcut(binding, config, ui_context)` | Registers a chord for routing and consumes one matching event. Configure repetition, a scope, and whether a global shortcut may run in a modal. |
| `consume_key_press(key, id, ui_context)` | Consumes one matching routed navigation key. Repeated calls can consume more than one queued key. |
| `set_cursor(style, ui_context)` | Records an override during declaration. The last explicit request wins for the frame. |
| `set_default_cursor_image(surface, hotspot, ui_context)` | Installs a native custom image for `.Default`. Pass a nil surface to restore the system default. |

Cursor precedence is the explicit frame override, then the captured target's preference, then the hovered target's preference, then the default arrow or default cursor image. Capture can keep the cursor after leaving the element. A frame override must be requested again in a later frame.

## Drag-and-drop

| API | Contract |
| --- | --- |
| `drag_source(kind, payload, id, ui_context)` | Offers a copy of the supplied bytes for a nonzero application-defined kind. |
| `drop_target(kind, id, ui_context) -> Drop_Result` | Reports hover or a consumed drop for a matching kind. A drop provides the source ID, source window, position, and frame-lifetime payload. |
| `is_dragging(ui_context)` | Checks that a drag is active between frames. |
| `transfer_drag(source, destination, position)` | Transfers an active payload between two idle contexts. Supply the position in destination window coordinates. |
| `poll_external_drop(ui_context)` | Consumes the next OS drop event in frame order. Handle `.Begin`, `.Position`, `.File`, `.Text`, and `.Complete` as needed. Copy the text before retaining it. |
