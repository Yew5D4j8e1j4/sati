# 7. Frames, resources, and troubleshooting

## Frame scheduling

For one native window, use the loop from [Getting started](01-getting-started.md). `next_frame` pumps SDL events, waits until the next frame is due, and returns true when `begin_frame` may run. A false result stops the loop. `begin_frame` starts a declaration. `end_frame` closes the declaration, publishes accepted layout and targets, and presents the window.

| FPS value | Behavior in the automatic loop |
| --- | --- |
| `-1` | On demand. Draw when work is ready, including input, animation, timers, and image work. |
| `0` | Continuous with VSync. This is the zero-initialized option. |
| `-2` | Continuous, preferring mailbox presentation. Falls back to VSync if unsupported. |
| `-3` | Continuous, requesting immediate presentation. The request can fail if the display does not support it. |
| Positive | A frame cap. Sati prefers immediate presentation where supported. |

Use `set_fps` to switch modes and check its boolean result. In an on-demand loop, call `request_frame` when application work changes what the next frame should display.

For a host-owned event pump or multiple native contexts, keep a distinct `Context` per window. Route SDL events to the correct context with `handle_event`, then call `begin_frame` and `end_frame` explicitly with that context. Schedule these calls in the host. Run native window and rendering work on the SDL main thread. The automatic `next_frame` loop supports one native context.

For headless layout, initialize with `headless = true` and a logical `layout_size`, and call `begin_frame` and `end_frame` yourself. Headless mode can exercise declarations and published geometry without creating a native window or GPU renderer. It does not verify native input or presentation.

## Keep each value alive for its consumer

| Value | Keep it alive until |
| --- | --- |
| Frame labels, slices, and GUI declarations | The end of the frame that uses them. |
| Application state passed as pointers | The widget no longer needs that state. |
| Text input buffers and number drafts | The form is disposed. Their allocator must outlive the form. |
| Bytes supplied as font data | The font is destroyed or its context is deinitialized. |
| Context-bound font and image handles | The resource is released or the context is deinitialized. |
| Drag and external-drop payloads returned by Sati | Consume during the current frame and copy data needed later. |

Release fonts and images between frames, before the next frame is prepared. Call `deinit` for each successful `init`. Allocations internal to Sati use the allocator configured on the context. Release your own temporary frame strings only after `end_frame`.

## Diagnose the first error

| Symptom | Check |
| --- | --- |
| `a box scope is still open` | Close the surrounding lexical block before `end_frame`. Follow the open/close contract for each scope. |
| `no box is open` or an unexpected widget depth | Check whether a scope ended in an `if` condition before its children, or whether two cleanup paths close the same box. |
| A control loses focus after reordering | Replace position-based IDs with stable explicit IDs. |
| A new target has no geometry | Wait for a successful layout publication and keep checking the `get_bounds` result. |
| A popup dismisses immediately | Keep its trigger declared with the same ID and give the anchor a completed layout before opening. |
| A filtered table displays stale rows | Keep the display/source mapping current and increment `Table_Config.revision` when changing it in place. |
| The image stays blank | Inspect `get_image_status`, confirm the path is relative to your working directory, and keep producing frames through the loader's result. |
| Nothing updates until the next event | Check that the code calls `request_frame` after application-owned changes made outside input handling. |

A false result from `end_frame` means the frame did not complete successfully. Application mutations you made while declaring it remain application state, so use deliberate commit actions for operations with side effects.

Next chapter · [Project: a searchable inventory](08-project-inventory.md).
