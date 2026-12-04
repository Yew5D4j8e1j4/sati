# Rendering API

[Reference index](README.md) · [Declarations](declarations.md)

## Themes and paint

| API | Contract |
| --- | --- |
| `get_palette(ui_context) -> Theme_Palette` | Returns the resolved palette by value. Common roles include background, sidebar, surface, secondary text, selected state, and focus border. |
| `set_theme(selection, mode, ui_context)` | Selects a theme name, mode, or both. The built-in theme is Gruvbox. Read the resulting colors with `get_palette`. |
| `RGBA`, `Color` | Solid colors use linear RGB and straight alpha, all `f32` in `0..1`. `Color` also accepts a gradient. |
| `color_from_srgb(encoded)` | Converts normalized sRGB RGB channels to linear RGB and keeps the normalized alpha. |
| `linear_gradient` | Creates a gradient from two colors or explicit stops. Use 2–4 stops with offsets in 0–1. Supply degrees for the angle. |
| `Box_Config`, `Border`, `Shadow` | Configure fills, overlay colors, radii, images, and single or multiple border and shadow layers. |
| `canvas(primitives, sizing, id, ui_context) -> bool` | Places drawing data in an ordinary layout box. Supply geometry in local logical coordinates. |
| `Draw_Rect`, `Draw_Circle`, `Draw_Line`, `Draw_Path`, `Draw_Triangles` | Primitive alternatives accepted by the canvas. Paths have move, line, quadratic, cubic, and close operations. Fill rules, joins, and caps are configurable. |

## Fonts and text

| API | Contract |
| --- | --- |
| `load_font(path, point_size, ui_context) -> (Font, Error)` | Loads a font from a path. Failures are logged and return `FONT_INVALID`; discard the error with `_` if it isn't needed. Call between frames, before preparing a new frame. |
| `load_font_data(data, point_size, ui_context) -> (Font, Error)` | Loads a font from bytes, with the same failure behavior. Keep the byte slice available until the font is destroyed. |
| `add_font_fallback(primary, fallback, ui_context)` | Adds a loaded fallback face in priority order. Both handles belong to the same context. |
| `set_default_font(font, ui_context)`, `get_default_font(ui_context)` | Set or query the context's default face. The first successful load becomes the default when none is set. |
| `destroy_font(font, ui_context)` | Destroys a face between frames. Remove invalid handles from application styles. |
| `text(value, config, ui_context)`, `label(value, config, ui_context)` | Submit UTF-8 text. `text` uses primitive defaults and `label` uses widget defaults. `Text_Config` controls font, size, color, spacing, wrapping, and alignment. |
| `rich_text(value, spans, config, id, ui_context) -> bool` | Styles UTF-8 byte ranges. Submit ordered, non-overlapping spans that end at valid text boundaries. Use `wrap_width` to enable wrapping. |

## Images

| API | Contract |
| --- | --- |
| `load_image(path, mipmaps, ui_context) -> Image_Handle` | Requests an asynchronous load on a native context. Repeated requests with the same key reuse the cached resource. Mipmaps default to enabled. |
| `load_images(paths, mipmaps) -> []Image_Handle` | Requests images on the default context from a `[]string`. Handles match the path order; each can be invalid or fail asynchronously. Mipmaps default to enabled. Delete the returned slice with the allocator active at the call site. |
| `get_image_status(handle, ui_context)` | Reports `.Invalid`, `.Loading`, `.Ready`, or `.Failed`. |
| `get_image_size(handle, ui_context)` | Reads the image's pixel dimensions. Returns zero dimensions before a successful upload. |
| `image_fit(handle, width_max, height_max, width_min, height_min, ui_context) -> Sizing` | Returns proportional dimensions for `Box_Config.sizing`. Uses 100 by 100 layout units before the image dimensions are known. |
| `image(handle, config, id, ui_context)`, `icon(handle, config, id, ui_context)` | Submit an image and return its status. `image` supports contain, cover, and stretch. Use `icon` for an icon-sized box. |
| `destroy_image(handle, ui_context)` | Releases a resource between frames and invalidates the handle. |

Cover preserves aspect ratio and clips to the destination. The normalized `focus` point moves the crop across the available image. `image_zoom` increases magnification in cover mode. Contain keeps the whole image visible. A shape or background can be supplied as part of the image config.

Image files decode concurrently on a small worker pool. Completed results are uploaded during the frame that consumes them, so `get_image_status` remains the way to observe readiness.

## Motion

| API | Contract |
| --- | --- |
| `spring(duration, bounce, delay) -> Motion` | Duration is an approximate settling time in seconds. Positive bounce can overshoot. |
| `tween(duration, ease, delay) -> Motion` | Duration is the exact tween time in seconds. Delay applies when retargeting. |
| `animate` and its typed variants | Sample a boolean, scalar, vector, RGBA color, or gradient-capable color track. A boolean track returns an `f32` between the nominal targets 0 and 1, with possible overshoot. |
| `is_animating(ui_context)` | Reports whether sampled tracks are moving or waiting for a delay. |

Use `INSTANT`, `SNAPPY`, `SMOOTH`, `SLOW`, or `BOUNCY` as presets. The first call to a track in a frame sets its target and motion. `from` applies on first use. Track identity combines the context, element, call site, salt, and value type. Use separate IDs or salts for repeated controls. The application can clamp overshoot before passing a value to an API that requires bounded geometry.
