# Core API

[Reference index](README.md) · [Declarations](declarations.md)

## Contexts and frames

| API | Contract |
| --- | --- |
| `init(options, ui) -> Error` | Initializes a zero-valued explicit context or the default context. Success is `.None`. Pass a persistent allocator if using a custom one. |
| `deinit(ui)` | Releases resources owned by the context. Pair it with successful initialization. |
| `window_should_close(ui) -> bool` | Waits for SDL events or scheduled work for a single native context. Call outside a frame, on the SDL main thread. |
| `frame_begin(ui) -> bool` | Begins UI declaration on success. Finish exactly one successful begin with `frame_end`. |
| `frame_end(ui) -> bool` | Ends UI declaration and submits the frame. Close each lexical UI scope before calling it. A false result means the frame did not complete successfully. |
| `frame_request(ui)` | Schedules a redraw. For a host-owned loop, the host is responsible for scheduling its calls to begin and end. |
| `feed_event(event, ui)` | Pass an SDL event to a context from a host-owned event pump. Route window-specific events by window ID. |
| `set_fps(fps, ui) -> bool` | Changes FPS or presentation policy. See the [FPS table](../07-integration.md#frame-scheduling) for the meaning of each value. |
| `window_id_get`, `window_close_request` | Expose the SDL window ID and request closure of a native window. |
| `window_title_set`, `window_size_get`, `window_size_set` | Set the title or read and set the logical window dimensions. |
| `window_position_get`, `window_position_set` | Read and set native position. These return failure on Wayland. |
| `window_show`, `window_hide`, `window_raise`, `window_maximize`, `window_minimize`, `window_restore` | Forward the operation to SDL for the native window and report success. |

`Options` includes title, window dimensions and flags, allocator and scratch capacity, theme mode, frame scheduling, and the controller navigation opt-in. Headless contexts use `headless` and `layout_size`. Native GPU selection uses `gpu` and the optional Vulkan driver settings. See [app.odin](../../sati/app.odin) for the full options and error declarations.

## Layout and geometry

| API | Contract |
| --- | --- |
| `box(config, id, ui) -> bool` | Declares a container and defers cleanup to the lexical scope. Its children belong inside that scope. |
| `fit(min, max)`, `grow(min, max)`, `fixed(size)`, `percent(fraction)` | Construct one sizing axis. Fit measures content, grow distributes available space, and percent takes a fraction in the range 0–1. |
| `id(label)`, `id_child(parent, name, index, ui)` | Construct stable element IDs. The indexed form namespaces children under a parent. |
| `bounds_get(id, ui) -> (Bounds, bool)` | Queries the completed layout. Use the boolean before reading the dimensions. |
| `viewport_get(ui) -> [2]f32` | Returns logical viewport width and height. |
| `scroll_get(id, ui) -> Scroll_Info` | Returns `offset`, `viewport`, `content`, and `found` for an existing scrollable element. |
| `scroll_set(offset, id, ui)` | Clamps a positive top-left scroll distance to the content extent of an existing scrollable element. |
| `spacer`, `separator` | Add empty space or a divider along an axis. |
| `grid` / `grid_cell` | Use explicit pixel-independent track lengths. Supply zero-based row and column indexes. Spans default to one track. |
| `tilepane` / `tile` | Flow fixed-size tiles into rows. The pane width determines wrapping. |
| `split_pane` / `split_section` | Keep the ratio in application state. Submit exactly two sections in order. Config supports both axes, pane minima, and divider size. |
| `scrollpane` | Clips children to its viewport and supplies scrollbars. Vertical scrolling and bars default to enabled. Constrain the viewport to allow overflow. |
| `scrollbar` | Standalone control for an offset in `0 .. max(content - viewport, 0)`. The track pages, and the thumb drags. Returns whether input changed the offset. |

`Box_Config` combines sizing, child layout, and paint with optional aspect ratio, floating placement, and clipping. Single numbers can set uniform padding and radii. Use `Padding` or `Corner_Radius` for individual edges or corners. `box_open` is a lower-level submission call used by Sati's composites. Ordinary application scopes should use `box` and its deferred cleanup. For a built-in scrollpane, derive its scrollable viewport ID with `id_child(pane_id, "viewport")` before using `scroll_get` or `scroll_set`. See [scope examples](../02-state-and-layout.md#put-a-widgets-children-inside-its-scope).

## Interaction and focus

`interact(id, config, ui) -> Response` registers the target and returns a value for the input already resolved in this frame. Associate the ID with a submitted element. Use one call for a custom control's registration and response.

| `Response` field | Meaning |
| --- | --- |
| `hovered` | The target won pointer hit testing. |
| `pressed`, `press_count` | At least one routed pointer press, and its recorded count. |
| `held` | The normal press gesture or a keyboard activation is being held. |
| `captured` | An active pointer gesture still owns the target, including after moving outside its bounds. |
| `clicked` | An activation fired. This can come from the keyboard or from a press-triggered target. |
| `click_count` | The consecutive pointer click count recorded for the target in this frame. |
| `focused` | Keyboard focus is visible for this target. |

`Interaction_Config.activate_on` defaults to Enter on press and pointer or Space on release. Use `.Press` or `.Release` to select explicitly. `click_count` specifies the required click count. The config also supports `keep_focus`, `pointer_only`, `disabled`, `keyboard`, `touch_drag`, `direction_keys`, `selection_keys`, and a preferred `cursor`.

| API | Contract |
| --- | --- |
| `activated(id, ui)` | Queries an already-resolved activation. Use when a composite needs the action before declaring the corresponding widget. |
| `pointer_position(ui)`, `pointer_drag_delta(id, ui)` | Return the logical pointer coordinates or the accumulated drag delta for the target in this frame. |
| `focus_set(id, visible, ui)`, `focus_get(ui)` | Move focus to an eligible registered target or read the focused ID. |
| `focus_scope_begin(id, ui)`, `focus_scope_end(scope, ui)` | Pair scope declarations in the same frame. Ending registration restores the enclosing registration scope and can assign focus within the active scope. Prefer built-in overlays for modal lifetime and focus restoration. |
| `shortcut_pressed(shortcut, config, ui)` | Registers a chord for routing and consumes one matching event. Configure repetition, a scope, and whether a global shortcut may run in a modal. |
| `key_pressed(key, id, ui)` | Consumes one matching routed navigation key. Repeated calls can consume more than one queued key. |
| `set_cursor(style, ui)` | Records an override during declaration. The last explicit request wins for the frame. |
| `cursor_image_set(surface, hotspot, ui)` | Installs a native custom image for `.Default`. Pass a nil surface to restore the system default. |

Cursor precedence is the explicit frame override, then the captured target's preference, then the hovered target's preference, then the default arrow or default cursor image. Capture can keep the cursor after leaving the element. A frame override must be requested again in a later frame.

## Drag-and-drop

| API | Contract |
| --- | --- |
| `drag_source(kind, payload, id, ui)` | Offers a copy of the supplied bytes for a nonzero application-defined kind. |
| `drop_target(kind, id, ui) -> Drop_Result` | Reports hover or a consumed drop for a matching kind. A drop provides the source ID, source window, position, and frame-lifetime payload. |
| `drag_active(ui)` | Checks that a drag is active between frames. |
| `drag_transfer(source, destination, position)` | Transfers an active payload between two idle contexts. Supply the position in destination window coordinates. |
| `external_drop_next(ui)` | Consumes the next OS drop event in frame order. Handle `.Begin`, `.Position`, `.File`, `.Text`, and `.Complete` as needed. Copy the text before retaining it. |
