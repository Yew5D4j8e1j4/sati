# Rendering API

[Reference index](README.md) · [Declarations](declarations.md) · [Book Ch. 6](../06-paint-and-motion.md)

## Themes and colors

| API | Contract |
| --- | --- |
| `RGBA :: [4]f32`, `Color :: union {RGBA, Gradient}` | Colors use **linear** RGB and straight alpha (`0..1`). |
| `srgb_to_linear_f32(encoded)`, `color_from_srgb(encoded: RGBA) -> RGBA` | Converts normalized sRGB RGB channels (`0..1`) into linear `RGBA` while preserving alpha. |
| `GRUVBOX`, `Theme`, `Theme_Mode`, `Theme_Palette`, `Theme_Selection` | Built-in Gruvbox theme with `.Dark` and `.Light` semantic palettes (`color_background`, `color_surface`, `color_text`, `color_accent`, `color_focus_border`, `color_danger`, etc.). |
| `set_theme(selection, mode = .Unchanged, ctx)`, `get_palette(ctx) -> Theme_Palette` | Switches active theme and/or `.Dark`/`.Light` mode (requests redraw on change) and reads the resolved palette by value. |

## Gradients, borders, shadows, and SDF shapes

| API | Contract |
| --- | --- |
| `linear_gradient` | Overloaded constructor: `(start, end: RGBA, angle_degrees)`, `(start, end: Color, angle_degrees)`, or `(angle_degrees, stops: ..Gradient_Stop)` supporting 2–`GRADIENT_STOP_MAX` (`4`) stops with offsets in `0..1`. |
| `Border :: struct {inset: f32, width: Insets, color: Color}` | Box ring layer. Pass multiple `Border` entries in `Box_Config.border`: positive `inset` pulls inward, `0` sits on edge, negative pushes outward; `width` sets per-side thickness. |
| `Shadow :: struct {color: Color, offset: [2]f32, blur, spread: f32, inset: bool}` | Outset (`inset = false`) or inset (`inset = true`) rounded box shadow layers in `Box_Config.shadow`. |
| `draw_rect`, `draw_line`, `draw_polyline`, `draw_triangle`, `draw_arc` | Emit GPU SDF vector primitives inside the currently open box (`Shape_Space` `.Local` pixels or `.Normalized` `0..1`; `draw_rect` accepts `Shape_Layer` `.Background` or `.Foreground`). |
| `draw_checkmark`, `draw_chevron`, `draw_cross` | Normalized icon helpers drawn in the currently open box (`Shape_Direction`: `.Up`, `.Down`, `.Left`, `.Right`). |

## Fonts and text

| API | Contract |
| --- | --- |
| `Font :: u16`, `DEFAULT_FONT :: 0`, `INVALID_FONT :: max(u16)` | Font handles. Inter Regular (`DEFAULT_FONT_POINT_SIZE = 20`) is built into native contexts automatically. |
| `load_font(path, point_size = 20, ctx, hinting = .Default) -> (Font, Error)` | Loads face zero from disk between frames. Choose `.Light` for light grid fitting. Returns `INVALID_FONT` + error on failure. |
| `load_font_face(path, face_index, point_size = 20, ctx, hinting = .Default) -> (Font, Error)` | Loads a specific zero-based face from a font collection between frames. |
| `load_font_data(data: []u8, point_size = 20, ctx) -> (Font, Error)` | Loads a font from memory between frames; keep `data` alive until `destroy_font` or `deinit`. |
| `add_font_fallback(primary, fallback, ctx) -> bool` | Registers a fallback font chain between frames on the same context (rejects cycles). |
| `set_default_font(font, ctx) -> Error`, `get_default_font(ctx) -> Font` | Sets or queries the context's default font face (first manually loaded font becomes default if `DEFAULT_FONT` was active). |
| `destroy_font(font, ctx) -> Error` | Releases a manually loaded font between frames (cannot destroy `DEFAULT_FONT` or built-in Inter). |
| `text(value, config = {}, ctx)` | Submits UTF-8 text inside the open box (`Text_Config`: `color`, `font`, `font_size`, `letter_spacing`, `line_height`, `wrap_mode: .Words/.Newlines/.None`, `alignment: .Left/.Center/.Right`). |

## Images

| API | Contract |
| --- | --- |
| `load_image(path, mipmaps = true, ctx) -> Image_Handle` | Queues asynchronous image decode on native contexts, reusing cached handles for matching `(path, mipmaps)`. |
| `load_images(paths: []string, mipmaps = true, ctx) -> []Image_Handle` | Batch-loads paths and returns a heap slice allocated with `context.allocator` (delete when done). |
| `get_image_status(handle, ctx) -> Image_Status` | Returns `.Invalid`, `.Loading` (also `.Loading` until GPU upload completes), `.Ready`, or `.Failed`. |
| `get_image_size(handle, ctx) -> (f32, f32)` | Returns pixel width and height (`0, 0` until decoded). |
| `image_fit(handle, width_max = 200, height_max = 200, width_min = 0, height_min = 0, ctx) -> Sizing` | Computes aspect-preserving `Sizing` (defaults to `100×100` until dimensions are known). |
| `destroy_image(handle, ctx)` | Releases GPU & cached image slot between frames. |

Attach images to any box via `Box_Config.image`, `image_fit` (`Image_Fit`: `.Stretch` or `.Cover`), `image_focus` (`[2]f32` normalized crop center), and `image_zoom` (`f32` magnification).

## Motion and timers

| API | Contract |
| --- | --- |
| `FRAME_DT_MAX :: f32(0.05)` | Frame delta cap (seconds) preventing huge jumps after stalls. |
| `get_frame_dt(ctx) -> f32`, `get_frame_time(ctx) -> f64` | Returns clamped elapsed frame delta (seconds) and frame timestamp (seconds). |
| `animate_f32(id, target, half_life_ms = 50, ctx) -> f32` | Smoothly approaches `target` by closing half the remaining gap every `half_life_ms` ms via exponential decay (`<= 0` or `NaN` snaps immediately; `+Inf` holds; requests redraw until `<= 0.0005`). |
| `schedule_frame_in(delay_seconds, ctx)` | Schedules a one-shot OnDemand wakeup timer without busy-waiting. |
| `advance_time(dt_seconds, ctx)` | Advances synthetic clock and requests a frame on headless test contexts. |
