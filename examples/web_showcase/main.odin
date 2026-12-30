package web_showcase

import sati "../../src"
import "core:fmt"
import "core:math"

App_State :: struct {
	counter:    int,
	slider_val: f32,
	checked:    bool,
	toggled:    bool,
	dark_mode:  bool,
	text_buf:   [dynamic]u8,
	anim_phase: f32,
}

g_app: App_State

main :: proc() {
	g_app.slider_val = 0.62
	g_app.checked = true
	g_app.toggled = true
	g_app.dark_mode = true
	append(&g_app.text_buf, ..transmute([]u8)string("Hello from Sati WASM!"))

	opts := sati.DEFAULT_WINDOW
	opts.window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	if sati.open_window(build_ui, "Sati Web / WASM Showcase", 1024, 720, opts) != .None {
		return
	}
	sati.run()
}

build_ui :: proc(ctx: ^sati.Context) {
	if g_app.toggled {
		g_app.anim_phase += 0.016
		if g_app.anim_phase > math.TAU {g_app.anim_phase -= math.TAU}
		sati.request_frame(ctx)
	}

	bg := g_app.dark_mode ? sati.color_hex(0x14161C) : sati.color_hex(0xF5F7FB)
	card_bg := g_app.dark_mode ? sati.color_hex(0x1E222C) : sati.color_hex(0xFFFFFF)
	fg := g_app.dark_mode ? sati.color_hex(0xECF0F8) : sati.color_hex(0x181C24)
	muted := g_app.dark_mode ? sati.color_hex(0x9AA4B6) : sati.color_hex(0x646E80)
	border_col := g_app.dark_mode ? sati.color_hex(0xFFFFFF, 0.11) : sati.color_hex(0x0F172A, 0.10)
	accent := sati.color_hex(0x4F7CFF)

	if sati.box({
		width      = sati.grow(),
		height     = sati.grow(),
		layout_direction = .TopToBottom,
		padding    = sati.insets(28),
		child_gap  = 20,
		color      = bg,
		scroll     = {vertical = true},
	}, "root", ctx) {
		// Header bar
		if sati.box({
			width     = sati.grow(),
			layout_direction = .LeftToRight,
			alignment = {.Start, .Center},
			child_gap = 16,
		}, "header", ctx) {
			if sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 4}, "title_col", ctx) {
				sati.text("Sati on WebAssembly", {font_size = 28, color = fg}, ctx = ctx)
				active_name := "Canvas2D (CPU)"
				#partial switch sati.get_web_renderer(ctx) {
				case .WebGPU: active_name = "WebGPU Compute (iGPU)"
				case .DOM:    active_name = "HTML + CSS (DOM)"
				}
				sati.text(fmt.tprintf("Active Renderer: %s — switch live below", active_name), {font_size = 14, color = muted}, ctx = ctx)
			}
			if sati.toggle(g_app.dark_mode ? "Dark Mode" : "Light Mode", &g_app.dark_mode, id = "dark_toggle", ctx = ctx) {
				sati.set_theme(sati.DEFAULT_THEME, g_app.dark_mode ? .Dark : .Light, ctx)
			}
		}

		// Interactive controls card
		if sati.box({
			width         = sati.grow(),
			layout_direction = .TopToBottom,
			padding       = sati.insets(20),
			child_gap     = 16,
			color         = card_bg,
			corner_radius = sati.corners(14),
			border        = {width = sati.insets(1), color = border_col},
		}, "controls_card", ctx) {
			sati.text("Interactive Controls", {font_size = 18, color = fg}, ctx = ctx)

			if sati.box({layout_direction = .LeftToRight, alignment = {.Start, .Center}, child_gap = 12}, "renderer_row", ctx) {
				sati.text("Renderer:", {font_size = 14, color = muted}, ctx = ctx)
				if sati.button("WebGPU (iGPU)", id = "btn_wgpu", ctx = ctx) {
					_ = sati.set_web_renderer(.WebGPU, ctx)
				}
				if sati.button("Canvas2D (CPU)", id = "btn_canvas", ctx = ctx) {
					_ = sati.set_web_renderer(.Canvas, ctx)
				}
				if sati.button("HTML/CSS (DOM)", id = "btn_dom", ctx = ctx) {
					_ = sati.set_web_renderer(.DOM, ctx)
				}
			}

			if sati.box({layout_direction = .LeftToRight, alignment = {.Start, .Center}, child_gap = 12}, "btn_row", ctx) {
				if sati.button("Increment", id = "inc_btn", ctx = ctx) {
					g_app.counter += 1
				}
				if sati.button("Decrement", id = "dec_btn", ctx = ctx) {
					g_app.counter -= 1
				}
				if sati.button("Reset", id = "reset_btn", ctx = ctx) {
					g_app.counter = 0
				}
				sati.text(fmt.tprintf("Count: %d", g_app.counter), {font_size = 16, color = accent}, ctx = ctx)
			}

			if sati.box({width = sati.grow(), layout_direction = .LeftToRight, alignment = {.Start, .Center}, child_gap = 14}, "slider_row", ctx) {
				sati.text("Slider:", {font_size = 14, color = muted}, ctx = ctx)
				if sati.box({width = sati.fixed(260)}, "slider_wrap", ctx) {
					_ = sati.slider(&g_app.slider_val, 0, 1, id = "main_slider", ctx = ctx)
				}
				sati.text(fmt.tprintf("%.0f%%", g_app.slider_val * 100), {font_size = 14, color = fg}, ctx = ctx)
			}

			if sati.box({layout_direction = .LeftToRight, alignment = {.Start, .Center}, child_gap = 20}, "check_row", ctx) {
				_ = sati.checkbox("Dirty-rect Canvas2D active", &g_app.checked, id = "demo_check", ctx = ctx)
				_ = sati.toggle("Animate gradients", &g_app.toggled, id = "demo_tog", ctx = ctx)
			}

			if sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 6}, "input_row", ctx) {
				sati.text("Text Input (keyboard, clipboard & mobile IME):", {font_size = 14, color = muted}, ctx = ctx)
				_ = sati.text_input(&g_app.text_buf, id = "demo_input", ctx = ctx)
			}
		}

		// Visual richness card: Linear, Radial & Sweep Gradients
		if sati.box({
			width         = sati.grow(),
			layout_direction = .TopToBottom,
			padding       = sati.insets(20),
			child_gap     = 14,
			color         = card_bg,
			corner_radius = sati.corners(14),
			border        = {width = sati.insets(1), color = border_col},
		}, "visual_card", ctx) {
			sati.text("CPU Painter Parity (Linear, Radial & Sweep Gradients)", {font_size = 18, color = fg}, ctx = ctx)
			angle_deg := g_app.toggled ? g_app.anim_phase * (180.0 / math.PI) : 0

			if sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 16}, "swatch_row", ctx) {
				lin := sati.linear_gradient(
					45 + angle_deg,
					sati.Gradient_Stop{color = sati.color_hex(0x6366F1), offset = 0.0},
					sati.Gradient_Stop{color = sati.color_hex(0xEC4899), offset = 0.5},
					sati.Gradient_Stop{color = sati.color_hex(0xF59E0B), offset = 1.0},
				)
				if sati.rich_box({
					width         = sati.grow(),
					height        = sati.fixed(110),
					padding       = sati.insets(14),
					alignment     = {.Start, .End},
					corner_radius = sati.corners(12),
					color         = lin,
				}, "grad_linear", ctx) {
					sati.text("Linear Gradient", {font_size = 14, color = sati.color_hex(0xFFFFFF)}, ctx = ctx)
				}

				rad := sati.radial_gradient(
					{0.5, 0.4},
					sati.Gradient_Stop{color = sati.color_hex(0x38BDF8), offset = 0.0},
					sati.Gradient_Stop{color = sati.color_hex(0x1E3A8A), offset = 1.0},
				)
				if sati.rich_box({
					width         = sati.grow(),
					height        = sati.fixed(110),
					padding       = sati.insets(14),
					alignment     = {.Start, .End},
					corner_radius = sati.corners(12),
					color         = rad,
				}, "grad_radial", ctx) {
					sati.text("Radial Gradient", {font_size = 14, color = sati.color_hex(0xFFFFFF)}, ctx = ctx)
				}

				swp := sati.sweep_gradient(
					angle_deg,
					sati.Gradient_Stop{color = sati.color_hex(0xEF4444), offset = 0.00},
					sati.Gradient_Stop{color = sati.color_hex(0x22C55E), offset = 0.33},
					sati.Gradient_Stop{color = sati.color_hex(0x3B82F6), offset = 0.66},
					sati.Gradient_Stop{color = sati.color_hex(0xEF4444), offset = 1.00},
				)
				if sati.rich_box({
					width         = sati.grow(),
					height        = sati.fixed(110),
					padding       = sati.insets(14),
					alignment     = {.Start, .End},
					corner_radius = sati.corners(12),
					color         = swp,
				}, "grad_sweep", ctx) {
					sati.text("Sweep Gradient", {font_size = 14, color = sati.color_hex(0xFFFFFF)}, ctx = ctx)
				}
			}
		}
	}
}
