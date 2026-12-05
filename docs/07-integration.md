# 7. Frames, resources, and troubleshooting

## Frame scheduling

| FPS policy (`Frame_Rate`) | Behavior |
| --- | --- |
| `Frame_Mode.OnDemand` | Sleeps at zero CPU/GPU load until SDL input, wake timers (`tooltip`, caret blink, `schedule_frame_in`), `animate_f32`, image load completion, or `request_frame`. |
| `Frame_Mode.Vsync` | Continuous rendering synced to display vertical blank (default when `fps` is left zero). |
| `Frame_Mode.Mailbox` | Continuous rendering preferring low-latency mailbox present mode (falls back to VSync if unsupported). |
| `Frame_Mode.Uncapped` | Continuous immediate presentation without vsync wait. |
| Positive `f32` | Continuous paced frame cap (for example `60` or `144`), clamping FPS deadlines cleanly. |

Call `set_fps(fps)` at runtime and check its `bool` return value. In `.OnDemand` mode, call `request_frame()` whenever background state changes outside routed UI input.

### Multi-window and host loops

- **Managed callback loop**: register `build_ui` in `init` (first window) and `open_window` (additional windows with separate `^Context` values), then run `sati.run()` on the SDL main thread.
- **Manual multi-window loop**: omit `run()` and poll `for ctx := sati.next_window_frame(); ctx != nil; ctx = sati.next_window_frame()` calling `begin_frame(ctx)` / UI / `end_frame(ctx)`.
- **Host-owned SDL loop**: feed events matching a window's ID into `handle_event(&event, ctx)` and call `begin_frame(ctx)` / `end_frame(ctx)` directly.
- **Headless mode**: call `init_headless(width, height)` for deterministic offscreen layout, interaction, paint, and time-stepping (`set_headless_viewport`, `set_headless_pixel_density`, `advance_time`) without creating an OS window or GPU device.

Call `close_window(ctx)` to close one window (deferred until `end_frame` if a frame is currently open), or `request_close(ctx)` to request closure on the next loop turn.

## Custom titlebars (`Window_Hit_Region`)

Set `Box_Config.window_hit_region` on borderless chrome boxes (`.Draggable`, `.Resize_Top`, `.Resize_Bottom_Right`, etc.). Sati installs SDL window hit testing via `get_window_hit_region(position)` — interactive children inside a draggable titlebar automatically return `.Normal` so titlebar buttons stay clickable.

## Resource & memory lifetimes

| Resource / Value | Keep valid until |
| --- | --- |
| Box configs, strings, `Border`/`Shadow` slices | Cloned into frame scratch immediately (`configure_open_element`), or read during the open frame. Temporary `fmt.tprintf` strings may be freed after `end_frame()`. |
| Pointers passed to widgets (`^bool`, `^int`, `^f32`, `^f64`, `^[dynamic]u8`) | As long as the widget can be interacted with (`text_input` / `Number_Input_State.draft` allocators must outlive the form). |
| `element_state($T, id)` structs | Frame-to-frame POD slots; reclaimed automatically in `O(1)` when no longer declared without calling destructors (no owning heap pointers inside `T`). |
| `load_font_data` byte slices | Font is destroyed (`destroy_font`) or context `deinit` runs. |
| `Font` & `Image_Handle` handles | Destroyed between frames (`destroy_font` / `destroy_image`) or `deinit`. |
| `Drop_Target_Result.payload` & `External_Drop_Event.data` | Current frame only; copy bytes you want to retain. |

Use `set_clipboard_text` / `get_clipboard_text` (also works in headless tests!) and `set_scroll_step(step, ctx)` / `get_scroll_step(ctx)` to customize per-context wheel step distance (default `10`).

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `a box is still open at the end of the frame` | Close the lexical block around `sati.box` or match `open_box`/`close_box` before calling `end_frame()`. |
| `close_box has no matching open_box` | Ensure `open_box` wasn't skipped on `false`, or an `@(deferred_in_out)` scope didn't close prematurely inside an `if` condition. |
| Control loses focus when items reorder | Pass explicit `sati.id("item", record.stable_id)` instead of slice indices or automatic IDs. |
| `previous_bounds` returns `false` | Element is newly declared in this frame and hasn't published a `completed` layout yet. |
| `popover target does not exist` error | Declare the anchor element **before** `popover` / `tooltip` in the same frame, using the same `ID`. |
| Table shows wrong rows after filtering/sorting | Keep `Table_Config.source_rows` synced and translate display rows via `table_source_row(&tbl, row)`. |
| Window closes or skips frames transiently on Wayland/resize | Transient present skips (`candidate.viewport != window_size`) mark geometry stale and schedule an immediate redraw without failing. |

Next chapter · [Project: a searchable inventory](08-project-inventory.md).
