# 6. Painting, typography, and motion

## Themes and linear color

Sati renders in linear RGBA (`RGBA :: [4]f32`, components in `0..1`, straight alpha; premultiplication is applied internally). Use `sati.get_palette()` to read semantic colors from the active theme (`GRUVBOX` by default) and `sati.set_theme` to switch themes or `.Dark` / `.Light` modes:

```odin
sati.set_theme(sati.Theme_Mode.Light)
```

To convert normalized sRGB values from hex/CSS constants into linear `RGBA`, use `sati.color_from_srgb({r, g, b, a})`.

## Gradients, multi-ring borders, shadows, and SDF shapes

`Box_Config` accepts `Color` (`RGBA` or `Gradient`), `[]Border`, `[]Shadow`, and per-corner `Corner_Radius`, and an open box accepts `draw_*` SDF shape calls:

```odin
package main

import sati "../../src"

draw_panel :: proc() {
	theme := sati.get_palette()
	fill := sati.linear_gradient(theme.color_surface, theme.color_sidebar, 120)
	{
		sati.box({
			width            = sati.grow(),
			padding          = sati.insets(16),
			corner_radius    = sati.corners(8),
			color            = fill,
			border           = {
				{inset = 0, width = sati.insets(1), color = theme.color_border},
				{inset = 1, width = {top = 1},      color = theme.color_line},
			},
			shadow           = {{color = sati.RGBA{0, 0, 0, 0.35}, offset = {0, 4}, blur = 12}},
			child_gap        = 8,
			layout_direction = .TopToBottom,
		}, "preview.panel")
		sati.text("North ridge", {font_size = 20, color = theme.color_text_bright})
		sati.text("Contact sheet", {font_size = 13, color = theme.color_text_secondary})
	}
}
```

- **Borders (`Border`)**: pass any number of rings. `width: Insets` sets per-side thickness; `inset > 0` pulls a ring inward, `inset == 0` sits on the box edge, and `inset < 0` pushes outward (e.g., focus halos). Borders are paint-only and do not shrink inner layout space.
- **Shadows (`Shadow`)**: supports outset blur shadows (`inset = false`) and inner shadows (`inset = true`) via `offset`, `blur`, and `spread`.
- **SDF shapes**: draw inside the currently open box with `draw_rect`, `draw_line`, `draw_polyline`, `draw_triangle`, `draw_arc`, `draw_checkmark`, `draw_chevron`, and `draw_cross` (using `.Local` pixel or `.Normalized` `0..1` coordinates).

## Fonts and asynchronous images

- **Fonts**: Inter Regular is built in for native windows. Call `load_font(path, point_size)` or `load_font_data(bytes, point_size)` between frames to add custom typefaces, `add_font_fallback(primary, fallback)` for symbol/CJK fallback chains, `set_default_font` to switch the context default, and `destroy_font` between frames when done. Keep byte slices passed to `load_font_data` alive until the font is destroyed.
- **Images**: `load_image(path, mipmaps)` decodes files asynchronously on a background worker and uploads textures lazily. Check `get_image_status(handle)` (`.Invalid`, `.Loading`, `.Ready`, `.Failed`), read dimensions with `get_image_size(handle)`, compute aspect-preserving sizing with `image_fit(handle, w_max, h_max)`, attach to any box via `Box_Config.image` / `image_fit` (`.Stretch` or `.Cover`) / `image_focus` / `image_zoom`, and release with `destroy_image` between frames.

## Motion and frame timers

- **`animate_f32(id, target, half_life_ms = 50, ctx)`** stores an `Animated_F32` in `element_state` and exponentially smooths toward `target` using the element's elapsed frame delta (closing half the remaining distance every `half_life_ms` milliseconds). Pass `half_life_ms <= 0` to snap immediately, and keep the widget in an OnDemand loop — `animate_f32` calls `request_frame` until settled (`<= 0.0005`).
- Use `get_frame_dt()` / `get_frame_time()`, `schedule_frame_in(delay_seconds)` for OnDemand wakeups (used internally by tooltip delays and caret blink), and `advance_time(dt_seconds)` in headless tests.

Next chapter · [Frames, resources, and troubleshooting](07-integration.md).
