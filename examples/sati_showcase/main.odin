package main

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import stbi "vendor:stb/image"
import sati "../../src"

Category :: enum {
	All,
	Layout,
	FX_Blur,
	Vector_3D,
	Canvas_Anim,
	Text_Input,
	Widgets_OS,
}

CATEGORY_NAMES := [Category]string{
	.All         = "All",
	.Layout      = "Layout",
	.FX_Blur     = "FX & Blur",
	.Vector_3D   = "Vector & 3D",
	.Canvas_Anim = "Canvas & Anim",
	.Text_Input  = "Text & Input",
	.Widgets_OS  = "Widgets & OS",
}

Palette :: struct {
	bg:           sati.RGBA,
	surface:      sati.RGBA,
	surface_hi:   sati.RGBA,
	border:       sati.RGBA,
	text:         sati.RGBA,
	text_muted:   sati.RGBA,
	accent:       sati.RGBA,
	accent_soft:  sati.RGBA,
	on_accent:    sati.RGBA,
	pill_bg:      sati.RGBA,
}

dark_palette :: proc() -> Palette {
	return {
		bg          = sati.color_hex(0x0E1117),
		surface     = sati.color_hex(0x161B22),
		surface_hi  = sati.color_hex(0x21262D),
		border      = sati.color_hex(0x30363D),
		text        = sati.color_hex(0xE6EDF3),
		text_muted  = sati.color_hex(0x8B949E),
		accent      = sati.color_hex(0x58A6FF),
		accent_soft = sati.color_hex(0x58A6FF, 0.18),
		on_accent   = sati.color_hex(0x0D1117),
		pill_bg     = sati.color_hex(0x262C36),
	}
}

light_palette :: proc() -> Palette {
	return {
		bg          = sati.color_hex(0xF3F5F8),
		surface     = sati.color_hex(0xFFFFFF),
		surface_hi  = sati.color_hex(0xEAEFF5),
		border      = sati.color_hex(0xD0D7DE),
		text        = sati.color_hex(0x1F2328),
		text_muted  = sati.color_hex(0x59636E),
		accent      = sati.color_hex(0x0969DA),
		accent_soft = sati.color_hex(0x0969DA, 0.14),
		on_accent   = sati.color_hex(0xFFFFFF),
		pill_bg     = sati.color_hex(0xE5EBF2),
	}
}

CANVAS_W :: 160
CANVAS_H :: 96

App :: struct {
	dark:            bool,
	cat:             Category,
	font_reg:        sati.Font,
	font_bold:       sati.Font,
	font_mono:       sati.Font,
	ready:           bool,

	// Interactive states
	blend_idx:       int,
	filter_idx:      int,
	tilt_x:          f32,
	tilt_y:          f32,
	persp_dist:      f32,
	spring_on:       bool,
	ease_on:         bool,
	show_float_tip:  bool,
	toggle_a:        bool,
	toggle_b:        bool,
	check_a:         bool,
	slider_val:      f32,
	progress_val:    f32,
	drag_pos:        [2]f32,
	drag_grab:       [2]f32,
	dragging_puck:   bool,
	click_count:     int,
	clip_status:     string,
	last_key_buf:    [64]u8,
	last_key_str:    string,

	// Text & Rich_Text
	input_buf:       [dynamic]u8,
	rich_doc:        sati.Rich_Text,

	// Reusable paths
	path_donut:      sati.Path_2D,
	path_ribbon:     sati.Path_2D,
	path_stroke:     sati.Path_2D,
	path_star:       sati.Path_2D,

	// Streaming pixel canvas
	canvas_img:      sati.Image_Handle,
	canvas_pixels:   [CANVAS_W * CANVAS_H * 4]u8,
	canvas_phase:    f32,

	// Multi-window & Native OS Popup contexts
	popup_ctx:       sati.Context,
	popup_open:      bool,
	popup_choice:    string,
	// Secondary window
	secondary_ctx:   sati.Context,
	secondary_open:  bool,
	secondary_count: int,

	// Optional initial scroll for --screenshot verification
	pending_scroll_y: f32,
	scroll_applied:   bool,
}

app: App

load_first_font :: proc(paths: []string, ctx: ^sati.Context) -> sati.Font {
	for p in paths {
		if os.exists(p) {
			cp := strings.clone_to_cstring(p, context.temp_allocator)
			if f, err := sati.load_font(cp, ctx = ctx); err == .None && f != 0 {return f}
		}
	}
	return 0
}

init_showcase_resources :: proc(ctx: ^sati.Context) {
	if app.ready {return}
	app.ready = true
	app.dark = true
	app.tilt_x = 0.28
	app.tilt_y = -0.45
	app.persp_dist = 480
	app.slider_val = 0.62
	app.progress_val = 0.74
	app.drag_pos = {90, 56}
	app.popup_choice = "None yet"
	app.clip_status = "Ready"
	app.last_key_str = "Press any key"

	app.font_reg = load_first_font({
		"/usr/share/fonts/TTF/AdwaitaSans-Regular.ttf",
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSans.ttf",
	}, ctx)
	app.font_bold = load_first_font({
		"/usr/share/fonts/TTF/AdwaitaSans-Bold.ttf",
		"/usr/share/fonts/noto/NotoSans-Bold.ttf",
		"/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
	}, ctx)
	app.font_mono = load_first_font({
		"/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
		"/usr/share/fonts/noto/NotoSansMono-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSansMono.ttf",
	}, ctx)
	if app.font_reg != 0 {sati.set_default_font(app.font_reg, ctx)}
	sati.set_scroll_step(108.0, ctx)

	append(&app.input_buf, "Right-click me or drag-select text!")
	sati.rich_text_add_style(&app.rich_doc, 0, 7, sati.color_hex(0xD2A8FF), nil, .Bold)
	sati.rich_text_add_style(&app.rich_doc, 8, 12, sati.color_hex(0x79C0FF), nil, .Bold)
	sati.rich_text_add_style(&app.rich_doc, 13, 35, sati.color_hex(0x7EE787), nil, .Style)

	// Build Path_2D geometry once
	app.path_donut = sati.path_init()
	sati.path_add_circle(&app.path_donut, {68, 68}, 52)
	sati.path_add_circle(&app.path_donut, {68, 68}, 24)

	app.path_ribbon = sati.path_init()
	sati.path_move_to(&app.path_ribbon, {136, 98})
	sati.path_cubic_to(&app.path_ribbon, {178, 8}, {235, 132}, {278, 36})
	sati.path_line_to(&app.path_ribbon, {278, 108})
	sati.path_cubic_to(&app.path_ribbon, {235, 136}, {180, 62}, {136, 122})
	sati.path_close(&app.path_ribbon)

	app.path_stroke = sati.path_init()
	sati.path_move_to(&app.path_stroke, {20, 108})
	sati.path_quad_to(&app.path_stroke, {145, 8}, {270, 108})
	sati.path_arc(&app.path_stroke, {145, 86}, 42, 42, 0.2, 2.74, move_first = true)

	app.path_star = sati.path_init()
	sati.path_add_star(&app.path_star, {68, 68}, 60, 26, 5)

	update_plasma_pixels(0)
	app.canvas_img = sati.load_image_rgba(app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
}

cleanup_showcase :: proc() {
	sati.path_destroy(&app.path_donut)
	sati.path_destroy(&app.path_ribbon)
	sati.path_destroy(&app.path_stroke)
	sati.path_destroy(&app.path_star)
	sati.rich_text_destroy(&app.rich_doc)
	delete(app.input_buf)
}

update_plasma_pixels :: proc(t: f32) {
	for y in 0 ..< CANVAS_H {
		fy := f32(y) / f32(CANVAS_H) * 6.28318
		for x in 0 ..< CANVAS_W {
			fx := f32(x) / f32(CANVAS_W) * 6.28318
			v := math.sin_f32(fx + t) + math.sin_f32(fy * 1.3 - t * 0.8) + math.sin_f32((fx + fy) * 0.7 + t * 1.2)
			r := u8(clamp((math.sin_f32(v * 1.1) * 0.5 + 0.5) * 245.0, 0, 255))
			g := u8(clamp((math.sin_f32(v * 1.1 + 2.094) * 0.5 + 0.5) * 245.0, 0, 255))
			b := u8(clamp((math.sin_f32(v * 1.1 + 4.188) * 0.5 + 0.5) * 245.0, 0, 255))
			off := (y * CANVAS_W + x) * 4
			app.canvas_pixels[off + 0] = r
			app.canvas_pixels[off + 1] = g
			app.canvas_pixels[off + 2] = b
			app.canvas_pixels[off + 3] = 255
		}
	}
}

sync_sati_theme :: proc(ctx: ^sati.Context) {
	sati.set_theme(sati.DEFAULT_THEME, app.dark ? .Dark : .Light, ctx)
}

pill_btn :: proc(label: string, active: bool, p: Palette, id: sati.ID, ctx: ^sati.Context) -> bool {
	bg := active ? p.accent : p.pill_bg
	fg := active ? p.on_accent : p.text
	clicked := false
	if sati.box({
		width         = sati.fit(),
		height        = sati.fixed(30),
		padding       = {left = 12, right = 12},
		alignment     = {.Center, .Center},
		color         = bg,
		corner_radius = sati.corners(15),
	}, id, ctx) {
		resp := sati.interact({}, {}, ctx)
		if resp.hovered {sati.set_cursor(.Pointer, ctx)}
		clicked = resp.activated
		sati.text(label, {font = app.font_bold, font_size = 12, color = fg}, ctx)
	}
	return clicked
}

show_category :: proc(c: Category) -> bool {
	return app.cat == .All || app.cat == c
}

// Reusable card chrome: Feature name + category tag on top, live demo container below.
feature_card :: proc(title: string, badge: string, p: Palette, id: sati.ID, ctx: ^sati.Context) -> bool {
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fixed(236),
		padding          = sati.insets(16),
		child_gap        = 12,
		color            = p.surface,
		corner_radius    = sati.corners(14),
		border           = {width = sati.insets(1), color = p.border},
	}, id, ctx) {return false}

	// Title row
	if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}, child_gap = 8}, "hdr", ctx) {
		sati.text(title, {font = app.font_bold, font_size = 14, color = p.text}, ctx)
		if sati.box({
			padding       = {left = 8, right = 8, top = 3, bottom = 3},
			color         = p.pill_bg,
			corner_radius = sati.corners(999),
		}, "tag", ctx) {
			sati.text(badge, {font = app.font_bold, font_size = 10, color = p.text_muted}, ctx)
		}
	}
	return true
}

end_feature_card :: proc(ctx: ^sati.Context) {
	sati.close_box(ctx)
}

build_popup_ui :: proc(ctx: ^sati.Context) {
	p := app.dark ? dark_palette() : light_palette()
	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		padding          = sati.insets(8),
		child_gap        = 4,
		color            = p.surface,
		corner_radius    = sati.corners(12),
		border           = {width = sati.insets(1), color = p.accent},
	}, "os_popup", ctx) {
		sati.text("Real OS Popup Window", {font = app.font_bold, font_size = 12, color = p.text_muted}, ctx)
		opts := [?]string{"Option A — Wayland xdg_popup", "Option B — Win32 WS_POPUP", "Option C — Extends Outside Window"}
		for label, i in opts {
			if sati.box({
				width         = sati.grow(),
				height        = sati.fixed(30),
				padding       = {left = 10, right = 10},
				alignment     = {.Start, .Center},
				corner_radius = sati.corners(8),
				color         = p.surface_hi,
			}, sati.id("popt", u64(i)), ctx) {
				resp := sati.interact({}, {}, ctx)
				if resp.hovered {sati.set_cursor(.Pointer, ctx)}
				if resp.activated {
					app.popup_choice = label
					sati.request_close(ctx)
					app.popup_open = false
				}
				sati.text(label, {font = app.font_reg, font_size = 12, color = p.text}, ctx)
			}
		}
	}
}

build_secondary_window_ui :: proc(ctx: ^sati.Context) {
	p := app.dark ? dark_palette() : light_palette()
	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		padding          = sati.insets(24),
		child_gap        = 14,
		alignment        = {.Center, .Center},
		color            = p.bg,
	}, "sec_root", ctx) {
		sati.text("Secondary Native Window", {font = app.font_bold, font_size = 18, color = p.text}, ctx)
		sati.text("Shares the same Vulkan device & event loop via sati.run()", {font = app.font_reg, font_size = 13, color = p.text_muted}, ctx)
		msg := fmt.tprintf("Button clicks in secondary window: %d", app.secondary_count)
		sati.text(msg, {font = app.font_mono, font_size = 13, color = p.accent}, ctx)
		if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 10}, "sec_btns", ctx) {
			if pill_btn("Increment", true, p, "sec_inc", ctx) {app.secondary_count += 1}
			if pill_btn("Close Window", false, p, "sec_close", ctx) {
				sati.request_close(ctx)
				app.secondary_open = false
			}
		}
	}
}

build_showcase :: proc(ctx: ^sati.Context) {
	p := app.dark ? dark_palette() : light_palette()
	sync_sati_theme(ctx)

	// Animate streaming plasma canvas when visible
	if show_category(.Canvas_Anim) && app.canvas_img != sati.INVALID_IMAGE_HANDLE {
		app.canvas_phase += max(sati.get_frame_dt(ctx), f32(0.016)) * 2.2
		update_plasma_pixels(app.canvas_phase)
		_ = sati.update_image_rgba(app.canvas_img, app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
	}

	// Track last key pressed for Input card
	for key in ([?]sati.Key{.A, .B, .C, .Space, .Enter, .Escape, .Tab, .Left, .Right, .Up, .Down}) {
		if sati.key_pressed(key, ctx = ctx) {
			app.last_key_str = fmt.bprintf(app.last_key_buf[:], "Key: %v", key)
		}
	}

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = p.bg,
	}, "root", ctx) {
		// ── Sticky Top Header ──
		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.fit(),
			padding          = {left = 24, right = 24, top = 14, bottom = 14},
			child_gap        = 10,
			color            = p.surface,
			border           = {width = {bottom = 1}, color = p.border},
		}, "header", ctx) {
			if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}, child_gap = 12}, "header_top", ctx) {
				if sati.box({width = sati.fit(), height = sati.fit(), alignment = {.Start, .Baseline}, child_gap = 12}, "title_grp", ctx) {
					sati.text("Sati Feature Showcase", {font = app.font_bold, font_size = 22, color = p.text}, ctx)
					sati.text("Every engine primitive, shader, vector, 3D, layout, widget & OS capability", {font = app.font_reg, font_size = 13, color = p.text_muted}, ctx)
				}
				if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 8, alignment = {.End, .Center}}, "hdr_right", ctx) {
					drv, dev := sati.get_gpu_device_info(ctx)
					gpu_label := len(dev) > 0 ? fmt.tprintf("%s • %s", drv, len(dev) > 26 ? dev[:26] : dev) : "cpu • headless"
					if sati.box({padding = {left = 10, right = 10, top = 5, bottom = 5}, color = p.pill_bg, corner_radius = sati.corners(8)}, "gpu_pill", ctx) {
						sati.text(gpu_label, {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					}
					if pill_btn(app.dark ? "Light Mode" : "Dark Mode", false, p, "theme_btn", ctx) {
						app.dark = !app.dark
					}
				}
			}

			// Category filter pills
			if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 8, cross_gap = 8}, "cat_bar", ctx) {
				for c in Category {
					if pill_btn(CATEGORY_NAMES[c], app.cat == c, p, sati.id("cat", u64(c)), ctx) {
						app.cat = c
					}
				}
			}
		}

		// ── Main Scrollable Grid Area + Scrollbar ──
		if sati.box({width = sati.grow(), height = sati.grow()}, "body_row", ctx) {
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(22),
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "grid_scroll", ctx) {
				if app.pending_scroll_y > 0 && !app.scroll_applied {
					sati.set_scroll_offset({0, app.pending_scroll_y}, {}, ctx)
					if sati.get_scroll_info({}, ctx).offset.y > 0 {
						app.scroll_applied = true
					}
				}
				win_w := sati.get_viewport_size(ctx).x
				cols := u8(win_w >= 1420 ? 3 : 2)
				if sati.rich_box({
					width        = sati.grow(),
					height       = sati.fit(),
					grid_columns = cols,
					child_gap    = 18,
					cross_gap    = 18,
				}, "feature_grid", ctx) {
					// ============================================================
					// 1. LAYOUT
					// ============================================================
					if show_category(.Layout) {
						// 1.1 Flexbox Grow / Fit / Fixed
						if feature_card("Flexbox: Fixed / Grow / Weighted", "Layout", p, "c_flex", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8, alignment = {.Start, .Center}}, "d", ctx) {
								if sati.box({width = sati.grow(), height = sati.fixed(40), child_gap = 8}, "r1", ctx) {
									if sati.box({width = sati.fixed(76), height = sati.grow(), color = sati.color_hex(0xF78166), corner_radius = sati.corners(8), alignment = {.Center, .Center}}, "a", ctx) {
										sati.text("fixed(76)", {font = app.font_mono, font_size = 11, color = sati.RGBA{0.08, 0.08, 0.08, 1}}, ctx)
									}
									if sati.box({width = sati.grow(), height = sati.grow(), color = sati.color_hex(0x58A6FF), corner_radius = sati.corners(8), alignment = {.Center, .Center}}, "b", ctx) {
										sati.text("grow(1)", {font = app.font_mono, font_size = 11, color = sati.RGBA{0.08, 0.08, 0.08, 1}}, ctx)
									}
									if sati.box({width = sati.grow(2), height = sati.grow(), color = sati.color_hex(0x7EE787), corner_radius = sati.corners(8), alignment = {.Center, .Center}}, "c", ctx) {
										sati.text("grow(2)", {font = app.font_mono, font_size = 11, color = sati.RGBA{0.08, 0.08, 0.08, 1}}, ctx)
									}
								}
								if sati.box({width = sati.grow(), height = sati.fixed(40), alignment = {.Space_Between, .Center}, padding = {left = 10, right = 10}, color = p.surface_hi, corner_radius = sati.corners(8)}, "r2", ctx) {
									sati.text("Space_Between", {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
									sati.text("Center", {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
									sati.text("End", {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
								}
							}
						}

						// 1.2 Flex Wrap
						if feature_card("Flex Wrap (Multi-Line Chips)", "Layout", p, "c_wrap", ctx) {
							defer end_feature_card(ctx)
							if sati.rich_box({
								width         = sati.grow(),
								height        = sati.grow(),
								padding       = sati.insets(10),
								flex_wrap     = true,
								child_gap     = 8,
								cross_gap     = 8,
								color         = p.surface_hi,
								corner_radius = sati.corners(10),
							}, "w", ctx) {
								tags := [?]string{"Vulkan Compute", "DMA-BUF", "Wayland", "Win32 DComp", "Android", "HarfBuzz", "FreeType", "Zero-SDL", "Dirty Tiles", "sRGB"}
								for t, i in tags {
									if sati.box({padding = {left = 10, right = 10, top = 5, bottom = 5}, color = p.surface, border = {width = sati.insets(1), color = p.border}, corner_radius = sati.corners(999)}, sati.id("wt", u64(i)), ctx) {
										sati.text(t, {font = app.font_reg, font_size = 12, color = p.text}, ctx)
									}
								}
							}
						}

						// 1.3 2D CSS Grid
						if feature_card("2D Grid (Fit + Weight Tracks)", "Layout", p, "c_grid", ctx) {
							defer end_feature_card(ctx)
							tracks := [8]sati.Grid_Track{0 = {mode = .Fit}, 1 = {mode = .Auto_Grow}}
							if sati.rich_box({
								width         = sati.grow(),
								height        = sati.grow(),
								padding       = sati.insets(12),
								grid_columns  = 2,
								grid_tracks   = tracks,
								child_gap     = 12,
								cross_gap     = 8,
								alignment     = {.Start, .Center},
								color         = p.surface_hi,
								corner_radius = sati.corners(10),
							}, "g", ctx) {
								rows := [3][2]string{
									{"Renderer:", "Vulkan 1.2 Compute (Tile-Binned)"},
									{"Color Space:", "sRGB ARGB32_Premultiplied"},
									{"Memory:", "Arena Scratch (0 Leaks)"},
								}
								for r, i in rows {
									sati.text(r[0], {font = app.font_bold, font_size = 12, color = p.text_muted}, ctx)
									if sati.box({width = sati.grow(), padding = {left = 8, right = 8, top = 4, bottom = 4}, color = p.surface, corner_radius = sati.corners(6)}, sati.id("gv", u64(i)), ctx) {
										sati.text(r[1], {font = app.font_mono, font_size = 11, color = p.text}, ctx)
									}
								}
							}
						}

						// 1.4 Typographic Baseline Alignment
						if feature_card("Typographic Baseline Alignment", "Layout", p, "c_base", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10, alignment = {.Start, .Center}}, "b", ctx) {
								if sati.box({
									width         = sati.grow(),
									height        = sati.fit(),
									padding       = sati.insets(14),
									child_gap     = 10,
									alignment     = {.Start, .Baseline},
									color         = p.surface_hi,
									corner_radius = sati.corners(10),
								}, "brow", ctx) {
									sati.text("128.4", {font = app.font_bold, font_size = 42, color = p.accent}, ctx)
									sati.text("WPM", {font = app.font_bold, font_size = 15, color = p.text_muted}, ctx)
									if sati.box({padding = {left = 8, right = 8, top = 4, bottom = 4}, color = sati.color_hex(0x388BFD, 0.25), corner_radius = sati.corners(999)}, "bpill", ctx) {
										sati.text("PEAK", {font = app.font_bold, font_size = 10, color = p.accent}, ctx)
									}
									sati.text("gjpqy", {font = app.font_reg, font_size = 22, color = sati.color_hex(0xD2A8FF)}, ctx)
								}
								sati.text("Mixed font sizes + padded pills align on exact run.ascent baseline.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
							}
						}

						// 1.5 Floating Attachment
						if feature_card("Floating Attachment (Auto Flip/Clamp)", "Layout", p, "c_float", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "fwrap", ctx) {
								if pill_btn(app.show_float_tip ? "Hide Floating Popover" : "Show Floating Popover", app.show_float_tip, p, "fbtn", ctx) {
									app.show_float_tip = !app.show_float_tip
								}
								if app.show_float_tip {
									if sati.rich_box({
										width         = sati.fixed(210),
										height        = sati.fit(),
										padding       = sati.insets(10),
										color         = p.surface,
										corner_radius = sati.corners(10),
										border        = {sati.Border{width = sati.insets(1), color = p.accent}},
										shadow        = {sati.Shadow{color = sati.RGBA{0, 0, 0, 0.4}, offset = {0, 6}, blur = 14}},
										floating      = {
											anchor            = .Parent,
											target_alignment  = {.Center, .End},
											self_alignment    = {.Center, .Start},
											offset            = {0, 6},
											z_index           = 40,
											clamp_to_viewport = true,
											flip_on_overflow  = true,
										},
									}, "ftip", ctx) {
										sati.text("Attached via floating + z_index!", {font = app.font_reg, font_size = 12, color = p.text}, ctx)
									}
								}
							}
						}

						// 1.6 Nested Scroll + Clip + Scrollbar
						if feature_card("Nested Scroll + Clip + Scrollbar", "Layout", p, "c_scroll", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10), padding = sati.insets(6)}, "swrap", ctx) {
								if sati.box({
									layout_direction = .TopToBottom,
									width            = sati.grow(),
									height           = sati.grow(),
									child_gap        = 4,
									scroll           = {vertical = true},
									clip             = {vertical = true},
								}, "mini_scroll", ctx) {
									for i in 0 ..< 14 {
										if sati.box({width = sati.grow(), height = sati.fixed(26), padding = {left = 10, right = 10}, alignment = {.Start, .Center}, color = p.surface, corner_radius = sati.corners(6)}, sati.id("si", u64(i)), ctx) {
											sati.text(fmt.tprintf("Scrollable item #%d", i + 1), {font = app.font_reg, font_size = 12, color = p.text}, ctx)
										}
									}
								}
								sati.scrollbar("mini_scroll", .Vertical, {thickness = 8, thumb_inset = 2, color_thumb = p.border, color_thumb_hovered = p.accent}, "mini_sb", ctx)
							}
						}
					}

					// ============================================================
					// 2. FX & BLUR
					// ============================================================
					if show_category(.FX_Blur) {
						// 2.1 Gradients + Multi-Border + Shadows
						if feature_card("Gradients, Multi-Border & Shadows", "FX & Blur", p, "c_grad", ctx) {
							defer end_feature_card(ctx)
							g1 := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xFF6B6B), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x6C5CE7), offset = 1})
							g2 := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0x00F5D4), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x00509D), offset = 1})
							if sati.box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, child_gap = 18}, "gr", ctx) {
								if sati.rich_box({
									width         = sati.fixed(130),
									height        = sati.fixed(110),
									alignment     = {.Center, .Center},
									color         = g1,
									corner_radius = sati.corners(16),
									border        = {sati.Border{width = sati.insets(2), color = sati.RGBA{1, 1, 1, 0.45}}},
									shadow        = {sati.Shadow{color = sati.color_hex(0x6C5CE7, 0.55), offset = {0, 10}, blur = 20}},
								}, "gcard1", ctx) {
									sati.text("Linear + Glow", {font = app.font_bold, font_size = 12, color = {1, 1, 1, 1}}, ctx)
								}
								if sati.rich_box({
									width         = sati.fixed(130),
									height        = sati.fixed(110),
									alignment     = {.Center, .Center},
									color         = g2,
									corner_radius = sati.corners(55),
									shadow        = {sati.Shadow{color = sati.RGBA{0, 0, 0, 0.45}, offset = {0, 8}, blur = 16}},
								}, "gcard2", ctx) {
									sati.text("Radial", {font = app.font_bold, font_size = 12, color = {1, 1, 1, 1}}, ctx)
								}
							}
						}

						// 2.2 Frosted Glass Backdrop Blur
						if feature_card("Frosted Glass (GPU Backdrop Blur)", "FX & Blur", p, "c_bblur", ctx) {
							defer end_feature_card(ctx)
							bg := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF477E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFD166), offset = 0.5}, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 1})
							if sati.box({width = sati.grow(), height = sati.grow(), color = bg, corner_radius = sati.corners(12), alignment = {.Center, .Center}}, "bb_bg", ctx) {
								sati.draw_circle({70, 55}, 42, sati.color_hex(0x3A86FF), ctx = ctx)
								sati.draw_circle({250, 115}, 48, sati.color_hex(0x8338EC), ctx = ctx)
								if sati.rich_box({
									width         = sati.fixed(220),
									height        = sati.fixed(82),
									alignment     = {.Center, .Center},
									color         = sati.RGBA{1, 1, 1, 0.18},
									corner_radius = sati.corners(14),
									border        = {sati.Border{width = sati.insets(1), color = sati.RGBA{1, 1, 1, 0.45}}},
									backdrop_blur = 14,
								}, "glass", ctx) {
									sati.text("backdrop_blur = 14", {font = app.font_bold, font_size = 14, color = {1, 1, 1, 1}}, ctx)
								}
							}
						}

						// 2.3 Compositing Blend Modes
						if feature_card("Blend Modes (W3C / Qt Parity)", "FX & Blur", p, "c_blend", ctx) {
							defer end_feature_card(ctx)
							modes := [?]struct{name: string, m: sati.Blend_Mode}{
								{"Normal", .Normal}, {"Multiply", .Multiply}, {"Screen", .Screen}, {"Overlay", .Overlay}, {"Difference", .Difference},
							}
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8}, "bm", ctx) {
								if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "bmb", ctx) {
									for it, i in modes {
										if pill_btn(it.name, app.blend_idx == i, p, sati.id("bmb", u64(i)), ctx) {app.blend_idx = i}
									}
								}
								bg := sati.linear_gradient(90, sati.Gradient_Stop{color = sati.color_hex(0xEF476F), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
								if sati.box({width = sati.grow(), height = sati.grow(), color = bg, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "bmstage", ctx) {
									if sati.rich_box({
										width         = sati.fixed(180),
										height        = sati.fixed(64),
										alignment     = {.Center, .Center},
										color         = sati.RGBA{0.98, 0.80, 0.22, 0.90},
										corner_radius = sati.corners(12),
										blend_mode    = modes[app.blend_idx].m,
									}, "bmbox", ctx) {
										sati.text(modes[app.blend_idx].name, {font = app.font_bold, font_size = 14, color = {0.1, 0.1, 0.1, 1}}, ctx)
									}
								}
							}
						}

						// 2.4 Color Filters + Gradient Alpha Mask
						if feature_card("Color Filters & Gradient Alpha Mask", "FX & Blur", p, "c_cf", ctx) {
							defer end_feature_card(ctx)
							filters := [?]struct{name: string, f: sati.Color_Filter}{
								{"Orig", {}}, {"Gray", {grayscale = 1}}, {"Sepia", {sepia = 1}}, {"Hue+120", {hue_rotate = 120}}, {"Invert", {invert = 1}},
							}
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8}, "cf", ctx) {
								if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "cfb", ctx) {
									for it, i in filters {
										if pill_btn(it.name, app.filter_idx == i, p, sati.id("cfb", u64(i)), ctx) {app.filter_idx = i}
									}
								}
								g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xE63946), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x2A9D8F), offset = 1})
								fade := sati.linear_gradient(90, sati.Gradient_Stop{color = {1, 1, 1, 1}, offset = 0}, sati.Gradient_Stop{color = {1, 1, 1, 0}, offset = 1})
								if sati.box({width = sati.grow(), height = sati.grow(), child_gap = 10}, "cfrow", ctx) {
									if sati.rich_box({
										width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center},
										color = g, corner_radius = sati.corners(10), color_filter = filters[app.filter_idx].f,
									}, "cfbox", ctx) {
										sati.text(filters[app.filter_idx].name, {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
									}
									if sati.rich_box({
										width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center},
										color = g, corner_radius = sati.corners(10), mask_gradient = fade,
									}, "maskbox", ctx) {
										sati.text("mask_gradient ->", {font = app.font_bold, font_size = 12, color = {1, 1, 1, 1}}, ctx)
									}
								}
							}
						}
					}

					// ============================================================
					// 3. VECTOR & 3D
					// ============================================================
					if show_category(.Vector_3D) {
						// 3.1 Path_2D Fills (Even-Odd + Cubic Bezier)
						if feature_card("Path_2D: Even-Odd Donut & Cubic Bezier", "Vector & 3D", p, "c_pfill", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10)}, "pf", ctx) {
								g1 := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xF72585), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x7209B7), offset = 1})
								g2 := sati.linear_gradient(90, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
								sati.draw_path_fill(app.path_donut.verbs[:], g1, .Even_Odd, ctx = ctx)
								sati.draw_path_fill(app.path_ribbon.verbs[:], g2, .Non_Zero, ctx = ctx)
							}
						}

						// 3.2 Path_2D Dashed Strokes + Arc
						if feature_card("Path_2D: Dashed Stroke, Caps & Arcs", "Vector & 3D", p, "c_pstroke", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10)}, "ps", ctx) {
								sati.draw_path_stroke(app.path_stroke.verbs[:], sati.color_hex(0xFFD166), {
									width = 7, cap = .Round, join = .Round, dash_len = 14, gap_len = 9,
								}, ctx = ctx)
							}
						}

						// 3.3 Arbitrary Star clip_path
						if feature_card("Arbitrary clip_path (Subtree Vector Clip)", "Vector & 3D", p, "c_clip", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "cp", ctx) {
								g := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF595E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFCA3A), offset = 1})
								if sati.rich_box({
									width     = sati.fixed(136),
									height    = sati.fixed(136),
									alignment = {.Center, .Center},
									color     = g,
									clip_path = app.path_star.verbs[:],
								}, "starclip", ctx) {
									sati.text("STAR", {font = app.font_bold, font_size = 16, color = {0.1, 0.08, 0.06, 1}}, ctx)
								}
							}
						}

						// 3.4 SDF Primitives & GPU Shape Group (CSG)
						if feature_card("SDF Primitives & GPU CSG Shape Group", "Vector & 3D", p, "c_csg", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10)}, "csg", ctx) {
								// Standalone SDF primitives (CPU + Vulkan)
								sati.draw_circle({58, 76}, 30, sati.color_hex(0xFF6B6B), ctx = ctx)
								sati.draw_ring({130, 76}, 28, sati.color_hex(0x06D6A0), thickness = 6, ctx = ctx)
								sati.draw_diamond({206, 76}, {30, 26}, sati.color_hex(0xFFD166), corner_radius = 5, ctx = ctx)
								// GPU CSG Smooth Union + Subtract + Outer Glow (Vulkan)
								if sati.shape_group({
									fill       = sati.color_hex(0x58A6FF),
									outline    = {color = sati.RGBA{1, 1, 1, 0.9}, width = 2},
									outer_glow = {color = sati.color_hex(0x58A6FF, 0.45), radius = 10},
								}, ctx = ctx) {
									sati.draw_circle({310, 76}, 32, sati.RGBA{1, 1, 1, 1}, ctx = ctx, op = .Union)
									sati.draw_circle({366, 76}, 32, sati.RGBA{1, 1, 1, 1}, ctx = ctx, op = .Smooth_Union, smooth_radius = 18)
									sati.draw_circle({338, 76}, 13, sati.RGBA{1, 1, 1, 1}, ctx = ctx, op = .Subtract)
								}
							}
						}

						// 3.5 3D Perspective Transform (Interactive!)
						if feature_card("3D Perspective Homography (Live Tilt)", "Vector & 3D", p, "c_3d", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), child_gap = 12, alignment = {.Center, .Center}}, "d3", ctx) {
								g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xFF4D6D), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4361EE), offset = 1})
								if sati.rich_box({
									layout_direction = .TopToBottom,
									width            = sati.fixed(132),
									height           = sati.fixed(116),
									alignment        = {.Center, .Center},
									child_gap        = 4,
									color            = g,
									corner_radius    = sati.corners(16),
									border           = {sati.Border{width = sati.insets(2), color = sati.RGBA{1, 1, 1, 0.4}}},
									transform        = {rotate_x = app.tilt_x, rotate_y = app.tilt_y, perspective = app.persp_dist},
								}, "card3d", ctx) {
									sati.text("3D CARD", {font = app.font_bold, font_size = 15, color = {1, 1, 1, 1}}, ctx)
									sati.text(fmt.tprintf("p=%.0f", app.persp_dist), {font = app.font_mono, font_size = 11, color = {1, 1, 1, 0.85}}, ctx)
								}
								if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 6}, "s3d", ctx) {
									sl_cfg := sati.DEFAULT_SLIDER
									sl_cfg.width = sati.grow()
									sati.text("Rotate Y", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
									_ = sati.slider(&app.tilt_y, -0.9, 0.9, 0, sl_cfg, "sl_ry", ctx)
									sati.text("Rotate X", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
									_ = sati.slider(&app.tilt_x, -0.8, 0.8, 0, sl_cfg, "sl_rx", ctx)
								}
							}
						}

						// 3.6 2D Affine Transform (Skew + Rotate + Scale)
						if feature_card("2D Transform (Skew, Scale, Rotate)", "Vector & 3D", p, "c_2d", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, child_gap = 28}, "d2", ctx) {
								g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
								if sati.rich_box({
									width = sati.fixed(108), height = sati.fixed(72), alignment = {.Center, .Center},
									color = g, corner_radius = sati.corners(12), transform = {skew = {-0.28, 0}},
								}, "sk", ctx) {
									sati.text("skewX", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
								}
								if sati.rich_box({
									width = sati.fixed(108), height = sati.fixed(72), alignment = {.Center, .Center},
									color = sati.color_hex(0xF77F00), corner_radius = sati.corners(12), transform = {rotate = 0.22, scale = {1.06, 1.06}},
								}, "rot", ctx) {
									sati.text("rotate+scale", {font = app.font_bold, font_size = 12, color = {1, 1, 1, 1}}, ctx)
								}
							}
						}
					}

					// ============================================================
					// 4. CANVAS & ANIMATIONS
					// ============================================================
					if show_category(.Canvas_Anim) {
						// 4.1 Streaming Pixel Canvas (update_image_rgba)
						if feature_card("Live Streaming Pixel Canvas (RGBA)", "Canvas & Anim", p, "c_canvas", ctx) {
							defer end_feature_card(ctx)
							if sati.rich_box({
								width         = sati.grow(),
								height        = sati.grow(),
								corner_radius = sati.corners(10),
								image         = app.canvas_img,
								image_fit     = .Cover,
							}, "plasma", ctx) {}
						}

						// 4.2 Vulkan GPU Hook Status
						if feature_card("Custom Vulkan GPU Hook (Zero-Copy)", "Canvas & Anim", p, "c_vk", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "vki", ctx) {
								vk_ctx, has_vk := sati.get_vulkan_context(ctx)
								if has_vk {
									sati.text("Vulkan Hook: ACTIVE", {font = app.font_bold, font_size = 13, color = sati.color_hex(0x7EE787)}, ctx)
									sati.text(fmt.tprintf("Device: %p", vk_ctx.device), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
									sati.text(fmt.tprintf("Queue Family: %d  |  Discrete: %v", vk_ctx.queue_family_index, vk_ctx.is_discrete), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
								} else {
									sati.text("Vulkan Hook: Headless / CPU Fallback", {font = app.font_bold, font_size = 13, color = p.accent}, ctx)
								}
								sati.text("API: get_vulkan_context() + register_vulkan_image(view)", {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
							}
						}

						// 4.3 Spring Physics + Cubic Bezier Easing
						if feature_card("Spring Physics & Cubic Bezier Easing", "Canvas & Anim", p, "c_anim", ctx) {
							defer end_feature_card(ctx)
							sp := sati.animate_spring_f32("demo_spring", app.spring_on ? 1.0 : 0.0, sati.DEFAULT_SPRING, ctx)
							ez := sati.animate_eased("demo_ease", app.ease_on ? 1.0 : 0.0, 420, .Back_Out, ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10}, "an", ctx) {
								if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 8}, "anb", ctx) {
									if pill_btn("Trigger Spring", app.spring_on, p, "b_sp", ctx) {app.spring_on = !app.spring_on}
									if pill_btn("Trigger Back_Out", app.ease_on, p, "b_ez", ctx) {app.ease_on = !app.ease_on}
								}
								if sati.box({width = sati.grow(), height = sati.fixed(36), padding = sati.insets(4), color = p.surface_hi, corner_radius = sati.corners(18)}, "tr1", ctx) {
									if sati.rich_box({
										width = sati.fixed(48), height = sati.grow(), color = p.accent, corner_radius = sati.corners(14),
										transform = {translate = {sp * 190, 0}},
									}, "dot1", ctx) {}
								}
								if sati.box({width = sati.grow(), height = sati.fixed(36), padding = sati.insets(4), color = p.surface_hi, corner_radius = sati.corners(18)}, "tr2", ctx) {
									if sati.rich_box({
										width = sati.fixed(48), height = sati.grow(), color = sati.color_hex(0xD2A8FF), corner_radius = sati.corners(14),
										transform = {translate = {ez * 190, 0}},
									}, "dot2", ctx) {}
								}
							}
						}

						// 4.4 Keyframe Ping-Pong Loop
						if feature_card("Keyframe Animation (Ping-Pong Loop)", "Canvas & Anim", p, "c_kf", ctx) {
							defer end_feature_card(ctx)
							kfs := [3]sati.Keyframe{
								{time = 0.0, value = 0.82, easing = .Ease_In_Out},
								{time = 0.5, value = 1.18, easing = .Ease_In_Out},
								{time = 1.0, value = 0.82, easing = .Ease_In_Out},
							}
							sc := sati.animate_keyframes("kf_pulse", kfs[:], 1.6, .Loop, true, ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "kfb", ctx) {
								if sati.rich_box({
									width = sati.fixed(92), height = sati.fixed(92), alignment = {.Center, .Center},
									color = sati.color_hex(0x7EE787), corner_radius = sati.corners(46),
									transform = {scale = {sc, sc}},
								}, "kfdot", ctx) {
									sati.text(fmt.tprintf("%.2fx", sc), {font = app.font_bold, font_size = 14, color = {0.08, 0.1, 0.08, 1}}, ctx)
								}
							}
						}
					}

					// ============================================================
					// 5. TEXT & INPUT
					// ============================================================
					if show_category(.Text_Input) {
						// 5.1 Cross-Element Document Selection + Rich_Text
						if feature_card("Rich Text & Cross-Element Selection", "Text & Input", p, "c_rich", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "doc_box", ctx) {
								if sati.selection_scope({}, ctx) {
									_ = sati.selectable_text("package main // colored rich spans", {
										text = {font = app.font_mono, font_size = 13, color = p.text},
										width = sati.grow(), height = sati.fixed(30), multiline = true, wrap_words = true, rich = &app.rich_doc,
									}, "sel_1", ctx)
									_ = sati.selectable_text("Drag-select straight across both blocks and press Ctrl+C!", {
										text = {font = app.font_reg, font_size = 12, color = p.text_muted},
										width = sati.grow(), height = sati.fixed(44), multiline = true, wrap_words = true,
									}, "sel_2", ctx)
								}
							}
						}

						// 5.2 Text Input + Context Menu + Drag-Out
						if feature_card("Text Input, Context Menu & Drag-Out", "Text & Input", p, "c_inp", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10, alignment = {.Start, .Center}}, "ti", ctx) {
								cfg := sati.DEFAULT_TEXT_INPUT
								cfg.width = sati.grow()
								cfg.height = sati.fixed(38)
								cfg.font = app.font_reg
								cfg.text_color = p.text
								cfg.color = p.surface_hi
								cfg.border = {width = sati.insets(1), color = p.border}
								_ = sati.text_input(&app.input_buf, cfg, "demo_ti", ctx)
								sati.text("Try right-click menu, Ctrl+A/C/V, or drag selected text to another app.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
							}
						}

						// 5.3 Zero-Lag In-Window Dragging (open_box + interact)
						if feature_card("Zero-Lag Dragging (open_box + interact)", "Text & Input", p, "c_drag", ctx) {
							defer end_feature_card(ctx)
							if sati.box({width = sati.grow(), height = sati.grow(), color = p.surface_hi, corner_radius = sati.corners(10), clip = {horizontal = true, vertical = true}}, "drag_arena", ctx) {
								arena_b, _ := sati.previous_bounds({}, ctx)
								if sati.open_box({}, "puck", ctx) {
									defer sati.close_box(ctx)
									resp := sati.interact({}, {captures_touch_drag = true, touch_drag_axis = .Any}, ctx)
									if resp.dragging {
										sati.set_cursor(.Grabbing, ctx)
									} else if resp.hovered {
										sati.set_cursor(.Grab, ctx)
									}
									if resp.pressed {
										app.dragging_puck = true
										app.drag_grab = resp.pointer_position - {arena_b.x + app.drag_pos.x, arena_b.y + app.drag_pos.y}
									}
									if resp.dragging && app.dragging_puck {
										app.drag_pos.x = clamp(resp.pointer_position.x - arena_b.x - app.drag_grab.x, 4, max(arena_b.width - 84, 4))
										app.drag_pos.y = clamp(resp.pointer_position.y - arena_b.y - app.drag_grab.y, 4, max(arena_b.height - 40, 4))
									}
									if !resp.dragging {app.dragging_puck = false}
									_ = sati.configure_rich_box({
										width         = sati.fixed(80),
										height        = sati.fixed(36),
										alignment     = {.Center, .Center},
										color         = resp.dragging ? sati.color_hex(0x7EE787) : p.accent,
										corner_radius = sati.corners(18),
										floating      = {anchor = .Parent, offset = app.drag_pos, inherit_clip = true},
									}, ctx)
									sati.text("Drag me", {font = app.font_bold, font_size = 12, color = p.on_accent}, ctx)
								}
							}
						}

						// 5.4 Live Pointer & Keyboard Monitor
						if feature_card("Live Pointer, Keyboard & Modifiers", "Text & Input", p, "c_io", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "io", ctx) {
								mp := sati.get_pointer_position(ctx)
								mods := sati.get_modifiers(ctx)
								sati.text(fmt.tprintf("Pointer: (%.0f, %.0f)", mp.x, mp.y), {font = app.font_mono, font_size = 12, color = p.text}, ctx)
								sati.text(fmt.tprintf("Modifiers: %v", mods), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
								sati.text(app.last_key_str, {font = app.font_mono, font_size = 12, color = p.accent}, ctx)
								sati.text(fmt.tprintf("Viewport: %.0fx%.0f  |  Scale: %.2f", sati.get_viewport_size(ctx).x, sati.get_viewport_size(ctx).y, sati.get_pixel_density(ctx)), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
							}
						}
					}

					// ============================================================
					// 6. WIDGETS & PLATFORM / OS
					// ============================================================
					if show_category(.Widgets_OS) {
						// 6.1 Core Interactive Widgets
						if feature_card("Core Widgets (Toggle, Check, Slider, Bar)", "Widgets & OS", p, "c_wid", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10}, "wid", ctx) {
								if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 12, alignment = {.Start, .Center}}, "wr1", ctx) {
									_ = sati.toggle("Toggle", &app.toggle_a, sati.DEFAULT_TOGGLE, "tg1", ctx)
									_ = sati.checkbox("Checkbox", &app.check_a, sati.DEFAULT_CHECKBOX, "cb1", ctx)
								}
								sl_cfg := sati.DEFAULT_SLIDER
								sl_cfg.width = sati.grow()
								_ = sati.slider(&app.slider_val, 0, 1, 0, sl_cfg, "sl1", ctx)
								if sati.box({width = sati.grow(), height = sati.fixed(10), color = p.surface_hi, corner_radius = sati.corners(5), clip = {horizontal = true}}, "pb_track", ctx) {
									if sati.box({width = sati.percent(clamp(app.slider_val, 0, 1)), height = sati.grow(), color = p.accent, corner_radius = sati.corners(5)}, "pb_fill", ctx) {}
								}
							}
						}

						// 6.2 Native OS Anchored Popup (xdg_popup / WS_POPUP)
						if feature_card("Native OS Anchored Popup (xdg_popup)", "Widgets & OS", p, "c_ospop", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "osp", ctx) {
								if pill_btn("Open Native OS Popup", app.popup_open, p, "osp_btn", ctx) {
									when (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) || ODIN_OS == .Windows {
										if b, ok := sati.previous_bounds("osp_btn", ctx); ok {
											if app.popup_open {
												sati.request_close(&app.popup_ctx)
												app.popup_open = false
											} else {
												err := sati.open_anchored_popup_window(ctx, b, {260, 146}, build_popup_ui, .Below_Start, false, &app.popup_ctx)
												app.popup_open = err == .None
											}
										}
									}
								}
								sati.text(fmt.tprintf("Last choice: %s", app.popup_choice), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
							}
						}

						// 6.3 Secondary Native Window
						if feature_card("Multi-Window (Secondary Native Window)", "Widgets & OS", p, "c_win2", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "w2", ctx) {
								if pill_btn("Spawn Secondary Window", app.secondary_open, p, "w2_btn", ctx) {
									if !app.secondary_open {
										opts := sati.DEFAULT_WINDOW
										opts.window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
										err := sati.open_window(build_secondary_window_ui, "Sati Secondary Window", 420, 220, opts, &app.secondary_ctx)
										app.secondary_open = err == .None
									}
								}
								sati.text(fmt.tprintf("Secondary clicks: %d", app.secondary_count), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
							}
						}

						// 6.4 OS Clipboard & Platform Capabilities
						if feature_card("OS Clipboard & Platform Capabilities", "Widgets & OS", p, "c_plat", ctx) {
							defer end_feature_card(ctx)
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10)}, "pl", ctx) {
								if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 8}, "plb", ctx) {
									if pill_btn("Copy Text", false, p, "cp_btn", ctx) {
										_ = sati.set_clipboard_text("Hello from Sati Showcase!", ctx)
										app.clip_status = "Copied to OS clipboard!"
									}
									if pill_btn("Read Clipboard", false, p, "rd_btn", ctx) {
										if txt, ok := sati.get_clipboard_text(context.temp_allocator, ctx); ok && len(txt) > 0 {
											app.clip_status = fmt.tprintf("Clipboard: %s", len(txt) > 28 ? txt[:28] : txt)
										} else {
											app.clip_status = "Clipboard empty"
										}
									}
								}
								sati.text(app.clip_status, {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
								caps := sati.get_platform_capabilities(ctx)
								sati.text(fmt.tprintf("Popup_Windows: %v  |  Clipboard_MIME: %v", .Popup_Windows in caps, .Clipboard_MIME in caps), {font = app.font_mono, font_size = 10, color = p.text_muted}, ctx)
							}
						}
					}
				}
			}
			sati.scrollbar("grid_scroll", .Vertical, {thickness = 10, thumb_inset = 3, color_thumb = p.border, color_thumb_hovered = p.accent}, "main_sb", ctx)
		}
	}
}

dump_png :: proc(path: string, w, h: u32, pixels: []u8) {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	_ = stbi.write_png(cpath, i32(w), i32(h), 4, raw_data(pixels), c.ptrdiff_t(w) * 4)
}

main :: proc() {
	defer cleanup_showcase()

	// Optional headless screenshot mode: sati_showcase --screenshot out.png [--scroll 500]
	shot_path := ""
	scroll_y: f32 = 0
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--screenshot" && i + 1 < len(os.args) {
			shot_path = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--scroll" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_f32(os.args[i + 1]); ok {scroll_y = v}
			i += 1
		}
	}
	if shot_path != "" {
		ctx: sati.Context
		if sati.init_headless(1280, 860, ctx = &ctx) != .None {return}
		defer sati.deinit(&ctx)
		init_showcase_resources(&ctx)
		app.pending_scroll_y = scroll_y
		pixels: [dynamic]u8; defer delete(pixels)
		for f in 0 ..< 4 {
			_ = sati.begin_frame(&ctx)
			build_showcase(&ctx)
			if f == 3 {
				w, h, ok := sati.end_frame_to_pixels(&pixels, &ctx)
				if ok {dump_png(shot_path, w, h, pixels[:])}
			} else {
				_ = sati.end_frame(&ctx)
			}
		}
		return
	}

	opts := sati.DEFAULT_WINDOW
	opts.window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3
	opts.app_id = "sati-showcase"
	if sati.open_window(build_showcase, "Sati — All-Features Showcase", 1280, 860, opts) != .None {
		return
	}
	init_showcase_resources(nil)
	sati.run()
}
