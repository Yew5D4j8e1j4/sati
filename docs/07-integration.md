# 7. Frames, resources, and troubleshooting

## Frame scheduling

For one native window, use the loop from [Getting started](01-getting-started.md). `next_frame` pumps SDL events, waits until the next frame is due, and returns true when `begin_frame` may run. A false result stops the loop. `begin_frame` starts a declaration. `end_frame` closes the declaration, publishes accepted layout and targets, and presents the window.

| FPS value | Behavior in the automatic loop |
| --- | --- |
| `Frame_Mode.OnDemand` | Draw when work is ready, including input, timers, and image work. |
| `Frame_Mode.Vsync` | Continuous with VSync. This is the default. |
| `Frame_Mode.Mailbox` | Continuous, preferring mailbox presentation. Falls back to VSync if unsupported. |
| `Frame_Mode.Uncapped` | Continuous with immediate presentation. The request can fail if the display does not support it. |
| Positive `f32` | A frame cap, including fractional rates such as `59.94`. Sati prefers immediate presentation where supported. |

Use `set_fps` to switch modes and check its boolean result. In an on-demand loop, call `request_frame` when application work changes what the next frame should display.

For the automatic loop, call `init` with `build_ui`, reveal the window with `show_window()`, then call `sati.run()` on the SDL main thread. Sati begins the frame, calls that window's UI function with its context, and ends the frame. Use `open_window` with a separate `Context` and UI function for each additional window, and call `show_window(ctx)` when it is ready.

If you want to drive frames yourself while Sati still handles the SDL event pump, initialize a distinct `Context` per window and use `next_window_frame`:

```odin
for {
    ctx := sati.next_window_frame()
    if ctx == nil {break}
    if sati.begin_frame(ctx) {
        draw_window(ctx)
        sati.end_frame(ctx)
    }
}
```

Both loops route input and schedule redraws independently for each native window. `close_window(ctx)` closes just that window, after its frame ends if one is open. A native close request is handled on the next loop turn. An SDL quit event closes all windows. Keep each context at a stable address while it is open; you can initialize it again after it closes.

For a host-owned event pump, route SDL events to the correct context with `handle_event`, schedule `begin_frame` and `end_frame` in the host, and deinitialize closed windows yourself.

For headless layout, call `init_headless(width = 320, height = 200)` with logical dimensions, and call `begin_frame` and `end_frame` yourself. Headless mode can exercise declarations and published geometry without creating a native window or GPU renderer. It does not verify native input or presentation.

## Keep each value alive for its consumer

| Value | Keep it alive until |
| --- | --- |
| Frame labels, slices, and GUI declarations | The end of the frame that uses them. |
| Application state passed as pointers | The widget no longer needs that state. |
| Text input buffers and number drafts | The form is disposed. Their allocator must outlive the form. |
| Bytes supplied as font data | The font is destroyed or its context is deinitialized. |
| Context-bound font and image handles | The resource is released or the context is deinitialized. |
| Drag and external-drop payloads returned by Sati | Consume during the current frame and copy data needed later. |

Release fonts and images between frames, before the next frame is prepared. Once started, `run` cleans up its windows even if the event loop stops on an error. Use `deinit` for headless or manually managed contexts. Allocations internal to Sati use the allocator configured on the context. `sati.run()` resets Odin’s default temporary allocations made during a frame after it ends. With a manual loop or a custom temporary allocator, release your temporary frame strings only after `end_frame`.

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
