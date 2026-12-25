# Rendering, Colors, Shapes, Fonts, Images & Animation

Verified against `src/paint.odin`, `src/style.odin`, `src/font.odin`, `src/image.odin`, `src/animation.odin`, `src/ui.odin`, `src/renderer/vk_collect.odin`, `src/renderer/cpu.odin`, and `src/renderer/shaders/paint_tiles.comp`.

## Color Space & Theming

- **`RGBA :: [4]f32`** expects **linear RGB with straight alpha** in `[0, 1]`. Passing out-of-range or NaN values discards the frame.
- **CRITICAL CSS/sRGB RULE:** Never pass CSS sRGB values directly into `RGBA` — Sati encodes linear RGB to sRGB before compositing, so raw sRGB values will render drastically lighter/washed out. Always convert via `color_from_srgb(encoded: RGBA) -> RGBA` (exact IEC 61966-2-1 transfer, preserving straight alpha) or `srgb_to_linear_f32`.
- **Compositing space:** Both Vulkan GPU and CPU renderers encode solid `RGBA` to premultiplied sRGB before Porter-Duff Source-Over blending (matching CSS/Canvas 8-bit sRGB compositing).
- **`Color :: union { RGBA, Gradient }`**: Linear gradients only (`GRADIENT_STOP_MAX :: 4`; no radial/conic gradients).
- **`Theme_Mode :: enum { Dark, Light, System, Unchanged }`**: `.System` resolves dynamically from `get_platform_metrics(ctx).system_theme`.
- **Widget theming (`src/style.odin`):** `Widget_Kind`, `Widget_Part_Style`, `Widget_Style`, `Widget_Theme`, `Resolved_Widget_Part_Style`, `Resolved_Widget_Style`, `set_widget_theme`, `get_widget_theme`, `resolve_widget_style`, `theme_scope` / `end_theme_scope` (`Theme_Scope_Guard`).

## Borders, Shadows, Opacity & Layers

- **Borders (`Border{inset, width, color}`):** Multiple rings per box. `inset == 0` paints inside `bounds`; negative `inset` paints outside. Solid or linear gradient (CPU uses `.solid` only). No dashed/dotted borders.
  - **0.5px anti-bleed inset:** Rounded boxes (`corner_radius > 0`, `w > 2, h > 2`) with an opaque (`a >= 0.99`), `inset == 0`, `>= 1px` all-around solid border automatically inset their background fill by `0.5` logical px (`src/paint.odin`).
- **Shadows (`Shadow{offset, blur, spread, inset, color}`):** GPU renders analytic `erf7` Gaussian rounded-rect shadows (outset & inset). **CPU quirk:** ignores `inset = true` and approximates outset blur with 1–6 concentric rounded rects.
- **Subtree opacity (`Box_Config.opacity: Maybe(f32)`):** True CSS-style group opacity via `Paint_Alpha_Barrier`. **GPU cap:** `ALPHA_BARRIER_MAX_DEPTH = 4` (nesting deeper than 4 flattens silently; CPU has no fixed cap).
- **Cached offscreen layers:** `layer_box(config = DEFAULT_LAYER_BOX, id = {}, ctx = nil)` / `open_layer_box` / `close_layer_box`.
- **Transforms:** None. Rotate/scale vertices in Odin before calling `draw_*`.

## Vector Shapes, CSG Groups & Custom Canvas

All `draw_*` primitives work on **both** Vulkan GPU and CPU renderers (except `shape_group`, which is GPU-only), using `.Local` (logical px) or `.Normalized` (`0..1`) coordinates:
- **Primitives accepting `layer: Shape_Layer = .Background` (`.Background` or `.Foreground`):**
  - `draw_rect(bounds, color, radii = {}, space = .Local, layer = .Background, ctx = nil, op = .Union, smooth_radius = 0)`
  - `draw_circle(center, radius, color, stroke_width = 0, space = .Local, layer = .Background, ctx = nil, op = .Union, smooth_radius = 0)`
  - `draw_ring(center, radius, color, thickness = 2, space = .Local, layer = .Background, ctx = nil, op = .Union, smooth_radius = 0)`
  - `draw_diamond(center, half_size, color, corner_radius = 0, stroke_width = 0, space = .Local, layer = .Background, ctx = nil, op = .Union, smooth_radius = 0)`
- **Primitives always emitted to `.Background` (no `layer` param; unless inside a `.Foreground` `shape_group`):**
  - `draw_line(a, b, color, thickness = 1, cap = true, space = .Local, ctx = nil, op = .Union, smooth_radius = 0)`
  - `draw_polyline(points, color, thickness = 2, space = .Local, ctx = nil)` (open stroked, round joins/caps; ignored inside `shape_group`)
  - `draw_triangle(p0, p1, p2, color, stroke_width = 0, corner_radius = 0, space = .Local, ctx = nil, op = .Union, smooth_radius = 0)`
  - `draw_arc(center, radius, start_angle, sweep_angle, color, thickness = 2, space = .Local, ctx = nil, op = .Union, smooth_radius = 0)` (stroked only, round caps)
- **CSG Shape Groups (GPU-only!):** `shape_group(config = {}, layer = .Background, ctx = nil)` / `open_shape_group` / `close_shape_group` combining primitives with `Shape_Combine_Op` (`.Union`, `.Subtract`, `.Intersect`, `.Smooth_Union`, `.Smooth_Subtract`, `.Smooth_Intersect`), `fill`, `outline`, `outer_glow`, `inner_glow`, `shadow`. **Caveats:** renders nothing on CPU; cannot nest `shape_group`; `draw_polyline` ignored inside; glow/shadow colors accept solid `RGBA` only.
- **Custom paint callback:** `draw_custom(paint: Custom_Paint_Proc, data: $T, layer = .Background, ctx = nil)` copies `data` **by value** into per-frame scratch memory and passes `&copy` as `rawptr` to `paint(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr)`. Always pass structs **by value** (passing a `^T` makes `data` a `^^T`). Public helpers: `paint_canvas_rect`, `paint_canvas_border`, `paint_canvas_line`, `paint_canvas_arc`, `paint_canvas_circle`, `paint_canvas_triangle`.
  - **CRITICAL COORDINATE SPACE RULE:** `paint_canvas_*` helpers with `space = .Local` (the default) expect **element-local coordinates** in `[0..bounds.width, 0..bounds.height]`, NOT window-absolute coordinates (`bounds.x + ...`, `bounds.y + ...`). Adding `bounds.x`/`bounds.y` offsets all shapes off-element and clips them.

### Backend Discrepancies (GPU vs CPU) & Snapping
- **Gradient angle:** GPU uses `{cos(rad), sin(rad)}` (0° = right, 90° = down) and interpolates in linear RGB with 4×4 Bayer dithering; CPU uses `{sin(rad), -cos(rad)}` (0° = up, 90° = right), interpolates in sRGB u8, and only evaluates gradients on `Paint_Rect`.
- **Triangle/diamond `corner_radius`:** Honored on GPU; ignored on CPU.
- **1px hairlines:** Box rects/borders snap to integer device pixels on GPU (`math.round(coord * scale)`). `draw_line` does **not** snap endpoints—offset axis-aligned 1px lines by `+0.5` logical px at `1×` scale for crisp single-pixel strokes.

## Fonts & Text

- **System default font:** Native contexts automatically discover the OS system sans-serif font (Fontconfig on Linux, Win32 `SPI_GETNONCLIENTMETRICS` on Windows, `AFontMatcher` on Android) plus emoji/CJK/symbol fallbacks. `destroy_font` rejects `DEFAULT_FONT` and the discovered built-in font.
- **Loading:**
  - `load_font(path, point_size, ctx = nil, hinting = .Default) -> (Font, bool)` / `load_font_face(path, face_index, point_size, ctx = nil, hinting = .Default)`
  - `load_font_data(data: []u8, point_size, ctx = nil) -> (Font, bool)`: **Non-owning slice!** `data` is stored by reference without cloning (ideal for `#load(...)`; heap slices must stay alive until `destroy_font`/`deinit`).
  - `add_font_fallback(primary, fallback, ctx = nil) -> bool`, `destroy_font`, `get_font_stats -> Font_Stats`.
    - **Edge case:** `fallback` is looked up via `font_entry` (not `resolve_font`), so passing `DEFAULT_FONT` (`0`) as `fallback` returns `false`. Pass an explicitly loaded `Font` handle as `fallback`.
  - **Restrictions:** Cannot load/destroy fonts while `is_frame_open || is_frame_prepared`; must run on window thread. `hinting: Font_Hinting` is currently ignored (FreeType always uses Light hinting + grayscale A8, snapped to whole device pixels).
- **`Text_Config`:** `color` (nil → palette text color), `font`, `font_size: u16` (0 → 18 logical px), `letter_spacing: u16`, `line_height: u16` (0 → font native height, centered via half-leading), `wrap_mode` (`.Words` splits on ASCII space `' '` only, `.Newlines`, `.None`), `alignment` (`.Left`, `.Center`, `.Right`), `ellipsis: bool`, `unscaled_text: bool` (bypasses system `font_scale`), `right_to_left: bool` (passes `HB_DIRECTION_RTL` to HarfBuzz; no UAX #9 BiDi splitting).

## Images

- `INVALID_IMAGE_HANDLE :: 0`.
- `load_image(path: cstring, mipmaps = true, ctx = nil) -> Image_Handle`: Async disk decode (rejects headless contexts). Poll `get_image_status(handle)` (`.Loading`, `.Ready`, `.Failed`).
- `load_image_rgba(pixels: []u8, width, height: i32, premultiplied = false, ctx = nil) -> Image_Handle`: Synchronous in-memory 8-bit RGBA upload (works on headless & windowed contexts, immediately `.Ready`).
- `rasterize_svg_layers(layers: []Svg_Layer, viewbox: Svg_ViewBox, width, height: i32, allocator) -> []u8`, `load_svg_layers(...) -> Image_Handle`, `load_svg_path(path, color, width, height, viewbox = {0,0,24,24}, fill_rule = .Non_Zero, ctx = nil) -> Image_Handle`: Qt `qgrayraster.c`-derived analytic 256-level anti-aliased W3C SVG 1.1 path rasterizer (all commands `M/L/H/V/C/S/Q/T/A/Z`, compact arc flags, nonzero & even-odd fill rules, multi-layer alpha compositing).
- `rasterize_svg_document(svg_data: string, width, height: i32, allocator) -> []u8`, `load_svg_document(svg_data: string, width, height: i32, ctx = nil) -> Image_Handle`: Full SVG 1.1 XML document rasterizer with Qt `qdrawhelper.cpp`-derived `<linearGradient>` and `<radialGradient>` fills, `gradientTransform`, `xlink:href` inheritance, `<style>` CSS classes, `<g>` state inheritance, `<path>`, `<circle>`, `<ellipse>`, and `<rect>`.
- `load_images`, `image_fit`, `destroy_image`.

## Animation & Motion

- `FRAME_DT_MAX :: 0.05` (clamps `get_frame_dt()`).
- `animate_bool(id, active, duration_ms = 100, ctx = nil) -> f32`: Linear 0..1 ramp over `duration_ms`.
- `animate_f32(id, target, half_life_ms = 50, ctx = nil) -> f32`: Exponential decay (snaps immediately on first creation or when `reduced_motion` is true).
- `animate_spring_f32(id, target, config = DEFAULT_SPRING, ctx = nil) -> f32` + `Spring_Config`, `Spring_F32`, `step_spring`.
- All three automatically call `request_frame(ctx)` only while unsettled, allowing `.OnDemand`/`.LowLatency` windows to return to 0% idle CPU once settled.
- `schedule_frame_in(delay_seconds, ctx = nil)` / `get_frame_time(ctx)` / `get_frame_dt(ctx)`: See `core.md` (note per-frame reset of `frame_wake_at_ns`).
