package main

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import stbi "vendor:stb/image"
import sati "../../src"

Section :: enum {
	All,
	Primitives,
	Layout,
	Styling,
	FX_Blur,
	Vector_SDF,
	Transforms,
	Animation,
	Canvas_GPU,
	Text_Rich,
	Input_DnD,
	Widgets,
	Platform_OS,
}

SECTION_NAMES := [Section]string{
	.All         = "All (44)",
	.Primitives  = "Primitives",
	.Layout      = "Layout",
	.Styling     = "Styling",
	.FX_Blur     = "FX & Blur",
	.Vector_SDF  = "Vector & SDF",
	.Transforms  = "2D / 3D",
	.Animation   = "Animation",
	.Canvas_GPU  = "Canvas & GPU",
	.Text_Rich   = "Text",
	.Input_DnD   = "Input & DnD",
	.Widgets     = "Widgets",
	.Platform_OS = "Windows & OS",
}

Palette :: struct {
	bg:          sati.RGBA,
	surface:     sati.RGBA,
	surface_hi:  sati.RGBA,
	border:      sati.RGBA,
	text:        sati.RGBA,
	text_muted:  sati.RGBA,
	accent:      sati.RGBA,
	accent_soft: sati.RGBA,
	on_accent:   sati.RGBA,
	pill_bg:     sati.RGBA,
}

dark_palette :: proc() -> Palette {
	return {
		bg          = sati.color_hex(0x0D1117),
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
	dark:             bool,
	sec:              Section,
	font_reg:         sati.Font,
	font_bold:        sati.Font,
	font_mono:        sati.Font,
	ready:            bool,

	// 1. Primitives: box & rich_box (full non-preset properties)
	box_w:            f32,
	box_h:            f32,
	box_corners:      sati.Corner_Radius,
	box_pad:          sati.Insets,
	box_fill:         sati.RGBA,
	box_border_w:     sati.Insets,
	box_border_col:   sati.RGBA,
	rbox_opacity:     f32,
	rbox_blur:        f32,
	rbox_rot:         f32,
	rbox_sx:          f32,
	rbox_sy:          f32,
	rbox_fill:        sati.RGBA,

	// 2. Layout
	flex_col:         bool,
	flex_align:       int,
	flex_gap:         f32,
	flex_count:       f32,
	wrap_count:       f32,
	wrap_gap:         f32,
	wrap_cgap:        f32,
	grid_cols:        int,
	grid_gap:         f32,
	grid_cgap:        f32,
	grid_tracks:      [8]sati.Grid_Track,
	baseline_mode:    int,
	base_big_sz:      f32,
	base_sm_sz:       f32,
	float_visible:    bool,
	float_side:       int,
	float_off_x:      f32,
	float_off_y:      f32,
	scroll_clip:      bool,
	scroll_rows:      f32,

	// 3. Styling: Real Dynamic Lists (Add / Remove / Edit Every Field!)
	borders:          [dynamic]sati.Border,
	shadows:          [dynamic]sati.Shadow,
	grad_stops:       [dynamic]sati.Gradient_Stop,
	grad_angle:       f32,

	// 4. FX & Blur
	fx_opacity:       f32,
	fx_layer_blur:    f32,
	fx_bblur:         f32,
	fx_btint_col:     sati.RGBA,
	blend_idx:        int,
	blend_fg:         sati.RGBA,
	cf_bright:        f32,
	cf_contrast:      f32,
	cf_sat:           f32,
	cf_gray:          f32,
	cf_sepia:         f32,
	cf_invert:        f32,
	cf_hue:           f32,
	mask_angle:       f32,
	mask_start:       f32,
	mask_mid:         f32,

	// 5. Vector & SDF
	pf_shape:         int,
	pf_evenodd:       bool,
	pf_gradient:      bool,
	pf_solid_col:     sati.RGBA,
	star_points:      f32,
	star_outer:       f32,
	star_inner:       f32,
	poly_sides:       f32,
	ps_width:         f32,
	ps_dash:          f32,
	ps_gap:           f32,
	ps_offset:        f32,
	ps_cap:           int,
	ps_join:          int,
	ps_color:         sati.RGBA,
	cp_shape:         int,
	sdf_radius:       f32,
	sdf_thick:        f32,
	sdf_start:        f32,
	sdf_sweep:        f32,
	csg_op:           int,
	csg_smooth:       f32,
	csg_sep:          f32,
	csg_outline:      f32,
	csg_glow:         f32,
	csg_fill:         sati.RGBA,

	// 6. 2D & 3D Transforms
	t2_tx:            f32,
	t2_ty:            f32,
	t2_sx:            f32,
	t2_sy:            f32,
	t2_rot:           f32,
	t2_skew_x:        f32,
	t2_skew_y:        f32,
	t2_ox:            f32,
	t2_oy:            f32,
	t3_rx:            f32,
	t3_ry:            f32,
	t3_rz:            f32,
	t3_persp:         f32,

	// 7. Animations
	sp_on:            bool,
	sp_dur:           f32,
	sp_bounce:        f32,
	ez_on:            bool,
	ez_kind:          int,
	ez_dur:           f32,
	kf_mode:          int,
	kf_dur:           f32,
	kf_min:           f32,
	kf_max:           f32,
	kf_playing:       bool,

	// Inspector selection
	selected_card:    string,
	popup_w:          f32,
	popup_h:          f32,

	// 8. Canvas & GPU
	canvas_img:       sati.Image_Handle,
	canvas_pixels:    [CANVAS_W * CANVAS_H * 4]u8,
	canvas_phase:     f32,
	canvas_speed:     f32,
	canvas_pattern:   int, // 0=Plasma, 1=Checker, 2=Wave
	canvas_playing:   bool,

	// 9. Text & Rich
	txt_size:         f32,
	txt_align:        int,
	txt_font_idx:     int,
	txt_wrap:         bool,
	rich_doc:         sati.Rich_Text,
	rich_colored:     bool,
	input_buf:        [dynamic]u8,
	inp_readonly:     bool,
	inp_password:     bool,

	// 10. Input & DnD
	wheel_accum:      f32,
	last_key_buf:     [64]u8,
	last_key_str:     string,
	touch_delta:      [2]f32,
	drag_pos:         [2]f32,
	drag_grab:        [2]f32,
	dragging_puck:    bool,
	ext_drag_status:  string,

	// 11. Core Widgets
	btn_clicks:       int,
	btn_disabled:     bool,
	btn_accent:       bool,
	tog_val:          bool,
	chk_val:          bool,
	wid_disabled:     bool,
	sl_val:           f32,
	sl_step_idx:      int,

	// 12. Platform & Multi-Window
	popup_ctx:        sati.Context,
	popup_place:      int,
	popup_tooltip:    bool,
	popup_choice:     string,
	secondary_ctx:    sati.Context,
	secondary_count:  int,
	clip_status:      string,

	// Reusable paths
	path_donut:       sati.Path_2D,
	path_ribbon:      sati.Path_2D,
	path_star:        sati.Path_2D,
	path_hex:         sati.Path_2D,
	path_stroke:      sati.Path_2D,

	// Screenshot scroll helper & live Vulkan stress test
	pending_scroll_y: f32,
	scroll_applied:   bool,
	stress_mode:      bool,
	stress_frame:     int,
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

	// Defaults
	app.selected_card = "c_mb"
	app.box_w = 150; app.box_h = 74; app.box_corners = sati.corners(14); app.box_pad = sati.insets(8)
	app.box_fill = sati.color_hex(0x58A6FF); app.box_border_w = sati.insets(2); app.box_border_col = {1, 1, 1, 0.75}
	app.rbox_opacity = 0.92; app.rbox_blur = 0; app.rbox_rot = 0.08; app.rbox_sx = 1; app.rbox_sy = 1; app.rbox_fill = sati.color_hex(0x6366F1)
	app.flex_gap = 8; app.flex_count = 3; app.wrap_count = 10; app.wrap_gap = 6; app.wrap_cgap = 6
	app.grid_cols = 2; app.grid_gap = 8; app.grid_cgap = 8; app.grid_tracks[0] = {mode = .Fit}
	app.base_big_sz = 42; app.base_sm_sz = 15
	app.scroll_clip = true; app.scroll_rows = 16

	append(&app.borders,
		sati.Border{width = sati.insets(2), color = sati.color_hex(0xFF6B6B), inset = 0},
		sati.Border{width = sati.insets(2), color = sati.color_hex(0xFFD166), inset = 4},
		sati.Border{width = sati.insets(2), color = sati.color_hex(0x06D6A0), inset = 8},
	)
	append(&app.shadows,
		sati.Shadow{color = {0, 0, 0, 0.55}, offset = {0, 8}, blur = 18, spread = 0},
	)
	append(&app.grad_stops,
		sati.Gradient_Stop{color = sati.color_hex(0xFF477E), offset = 0.0},
		sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 1.0},
	)
	app.grad_angle = 135

	app.fx_opacity = 0.72; app.fx_layer_blur = 3; app.fx_bblur = 14; app.fx_btint_col = {1, 1, 1, 0.22}
	app.blend_idx = 1; app.blend_fg = {0.98, 0.80, 0.22, 0.90}
	app.cf_bright = 1.0; app.cf_contrast = 1.0; app.cf_sat = 1.0
	app.mask_angle = 90; app.mask_start = 0; app.mask_mid = 1.0
	app.pf_evenodd = true; app.pf_gradient = true; app.pf_solid_col = sati.color_hex(0x58A6FF)
	app.star_points = 5; app.star_outer = 48; app.star_inner = 21; app.poly_sides = 6
	app.ps_width = 7; app.ps_dash = 14; app.ps_gap = 9; app.ps_cap = 2; app.ps_join = 2; app.ps_color = sati.color_hex(0xFFD166)
	app.sdf_radius = 28; app.sdf_thick = 6; app.sdf_sweep = 4.2
	app.csg_op = 3; app.csg_smooth = 18; app.csg_sep = 48; app.csg_outline = 2; app.csg_glow = 10; app.csg_fill = sati.color_hex(0x58A6FF)
	app.t2_sx = 1.0; app.t2_sy = 1.0; app.t2_rot = 0.18; app.t2_skew_x = -0.22; app.t2_ox = 0.5; app.t2_oy = 0.5
	app.t3_rx = 0.28; app.t3_ry = -0.45; app.t3_persp = 480
	app.sp_dur = 0.45; app.sp_bounce = 0.25
	app.ez_kind = 4; app.ez_dur = 450
	app.kf_mode = 1; app.kf_dur = 1.6; app.kf_min = 0.78; app.kf_max = 1.22; app.kf_playing = true
	app.popup_w = 268; app.popup_h = 142
	app.canvas_speed = 2.0; app.canvas_playing = true
	app.txt_size = 16; app.txt_wrap = true
	app.rich_colored = true
	app.drag_pos = {100, 48}
	app.sl_val = 0.62
	app.last_key_str = "Press any key..."
	app.ext_drag_status = "Drag chip out of window"
	app.popup_choice = "None yet"
	app.clip_status = "Ready"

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

	append(&app.input_buf, "Edit me, right-click, or drag-select!")
	rebuild_rich_doc()

	// Build reusable Path_2D shapes
	app.path_donut = sati.path_init()
	sati.path_add_circle(&app.path_donut, {72, 56}, 46)
	sati.path_add_circle(&app.path_donut, {72, 56}, 20)

	app.path_ribbon = sati.path_init()
	sati.path_move_to(&app.path_ribbon, {16, 78})
	sati.path_cubic_to(&app.path_ribbon, {52, 6}, {98, 108}, {132, 26})
	sati.path_line_to(&app.path_ribbon, {132, 86})
	sati.path_cubic_to(&app.path_ribbon, {96, 112}, {54, 48}, {16, 98})
	sati.path_close(&app.path_ribbon)

	app.path_star = sati.path_init()
	sati.path_add_star(&app.path_star, {64, 56}, 48, 21, 5)

	app.path_hex = sati.path_init()
	hex_pts: [6][2]f32
	for i in 0 ..< 6 {
		a := f32(i) * (math.TAU / 6.0) - math.PI * 0.5
		hex_pts[i] = {64 + math.cos_f32(a) * 46, 56 + math.sin_f32(a) * 46}
	}
	sati.path_add_polygon(&app.path_hex, hex_pts[:])

	app.path_stroke = sati.path_init()
	sati.path_move_to(&app.path_stroke, {18, 86})
	sati.path_quad_to(&app.path_stroke, {115, 6}, {212, 86})
	sati.path_arc(&app.path_stroke, {115, 68}, 34, 34, 0.2, 2.74, move_first = true)

	update_canvas_pixels(0)
	app.canvas_img = sati.load_image_rgba(app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
}

rebuild_rich_doc :: proc() {
	sati.rich_text_clear(&app.rich_doc)
	if app.rich_colored {
		sati.rich_text_add_style(&app.rich_doc, 0, 7, sati.color_hex(0xD2A8FF), nil, .Bold)
		sati.rich_text_add_style(&app.rich_doc, 8, 12, sati.color_hex(0x79C0FF), nil, .Bold)
		sati.rich_text_add_style(&app.rich_doc, 13, 35, sati.color_hex(0x7EE787), nil, .Style)
	}
}

cleanup_showcase :: proc() {
	sati.path_destroy(&app.path_donut)
	sati.path_destroy(&app.path_ribbon)
	sati.path_destroy(&app.path_star)
	sati.path_destroy(&app.path_hex)
	sati.path_destroy(&app.path_stroke)
	sati.rich_text_destroy(&app.rich_doc)
	delete(app.input_buf)
	delete(app.borders)
	delete(app.shadows)
	delete(app.grad_stops)
}

update_canvas_pixels :: proc(t: f32) {
	for y in 0 ..< CANVAS_H {
		fy := f32(y) / f32(CANVAS_H) * 6.28318
		for x in 0 ..< CANVAS_W {
			fx := f32(x) / f32(CANVAS_W) * 6.28318
			r, g, b: u8
			switch app.canvas_pattern {
			case 0: // Plasma
				v := math.sin_f32(fx + t) + math.sin_f32(fy * 1.3 - t * 0.8) + math.sin_f32((fx + fy) * 0.7 + t * 1.2)
				r = u8(clamp((math.sin_f32(v * 1.1) * 0.5 + 0.5) * 245.0, 0, 255))
				g = u8(clamp((math.sin_f32(v * 1.1 + 2.094) * 0.5 + 0.5) * 245.0, 0, 255))
				b = u8(clamp((math.sin_f32(v * 1.1 + 4.188) * 0.5 + 0.5) * 245.0, 0, 255))
			case 1: // Scrolling Checker
				cx := (x + int(t * 18)) / 16
				cy := (y + int(t * 10)) / 16
				if ((cx + cy) & 1) == 0 {
					r, g, b = 88, 166, 255
				} else {
					r, g, b = 30, 38, 52
				}
			case: // Sine Wave Interference
				d := math.hypot_f32(f32(x) - CANVAS_W * 0.5, f32(y) - CANVAS_H * 0.5)
				v := math.sin_f32(d * 0.25 - t * 3.0) * 0.5 + 0.5
				r = u8(clamp(v * 240.0, 0, 255))
				g = u8(clamp((1.0 - v) * 210.0, 0, 255))
				b = 235
			}
			off := (y * CANVAS_W + x) * 4
			app.canvas_pixels[off + 0] = r
			app.canvas_pixels[off + 1] = g
			app.canvas_pixels[off + 2] = b
			app.canvas_pixels[off + 3] = 255
		}
	}
}

// ── Reusable UI Helpers (all use .Pointer or .Default — NEVER .Grab/.Grabbing) ──

pill_btn :: proc(label: string, active: bool, p: Palette, id: sati.ID, ctx: ^sati.Context) -> bool {
	bg := active ? p.accent : p.pill_bg
	fg := active ? p.on_accent : p.text
	clicked := false
	if sati.box({
		width         = sati.fit(),
		height        = sati.fixed(26),
		padding       = {left = 10, right = 10},
		alignment     = {.Center, .Center},
		color         = bg,
		corner_radius = sati.corners(13),
	}, id, ctx) {
		resp := sati.interact({}, {}, ctx)
		if resp.hovered {sati.set_cursor(.Pointer, ctx)}
		clicked = resp.activated
		sati.text(label, {font = app.font_bold, font_size = 11, color = fg}, ctx)
	}
	return clicked
}

styled_slider :: proc(val: ^f32, lo, hi, step: f32, p: Palette, id: sati.ID, ctx: ^sati.Context) -> bool {
	cfg := sati.DEFAULT_SLIDER
	cfg.width = sati.grow()
	cfg.height = sati.fixed(20)
	cfg.track_height = 5
	cfg.thumb_width = 14
	cfg.color_track = p.pill_bg
	cfg.color_fill = p.accent
	cfg.color_thumb = p.text
	return sati.slider(val, lo, hi, step, cfg, id, ctx)
}

ctrl_slider :: proc(label: string, val: ^f32, lo, hi: f32, fmt_str: string, p: Palette, id: sati.ID, ctx: ^sati.Context) {
	if sati.box({width = sati.grow(), height = sati.fixed(20), child_gap = 8, alignment = {.Start, .Center}}, id, ctx) {
		if sati.box({width = sati.fixed(72), height = sati.fit()}, "lbl", ctx) {
			sati.text(label, {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
		}
		_ = styled_slider(val, lo, hi, 0, p, "sl", ctx)
		if sati.box({width = sati.fixed(42), height = sati.fit(), alignment = {.End, .Center}}, "val", ctx) {
			sati.text(fmt.tprintf(fmt_str, val^), {font = app.font_mono, font_size = 10, color = p.text}, ctx)
		}
	}
}

section_header :: proc(num: string, title: string, desc: string, p: Palette, id: sati.ID, ctx: ^sati.Context) {
	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(),
		padding   = {top = 12, bottom = 6},
		child_gap = 10,
		alignment = {.Start, .Baseline},
		border    = {width = {bottom = 1}, color = p.border},
	}, id, ctx) {
		if sati.box({padding = {left = 8, right = 8, top = 2, bottom = 2}, color = p.accent_soft, corner_radius = sati.corners(6)}, "num", ctx) {
			sati.text(num, {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
		}
		sati.text(title, {font = app.font_bold, font_size = 17, color = p.text}, ctx)
		sati.text(desc, {font = app.font_reg, font_size = 12, color = p.text_muted}, ctx)
	}
}

feature_card :: proc(title: string, api_tag: string, p: Palette, id_str: string, ctx: ^sati.Context) -> bool {
	selected := app.selected_card == id_str
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(min = 196),
		padding          = sati.insets(14),
		child_gap        = 10,
		color            = p.surface,
		corner_radius    = sati.corners(14),
		border           = {width = sati.insets(selected ? 2 : 1), color = selected ? p.accent : p.border},
	}, id_str, ctx) {return false}

	// Clicking the card header selects this card in the right-hand Property Inspector!
	if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}, child_gap = 8}, "hdr", ctx) {
		resp := sati.interact({}, {}, ctx)
		if resp.hovered {sati.set_cursor(.Pointer, ctx)}
		if resp.activated {app.selected_card = id_str}
		sati.text(title, {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.box({padding = {left = 8, right = 8, top = 2, bottom = 2}, color = selected ? p.accent : p.pill_bg, corner_radius = sati.corners(6)}, "tag", ctx) {
			sati.text(selected ? "Edit ->" : api_tag, {font = app.font_mono, font_size = 10, color = selected ? p.on_accent : p.accent}, ctx)
		}
	}
	return true
}

end_feature_card :: proc(ctx: ^sati.Context) {
	sati.close_box(ctx)
}

show_section :: proc(s: Section) -> bool {
	return app.sec == .All || app.sec == s
}

// ── Native OS Popup & Secondary Window UIs ──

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
		sati.text(app.popup_tooltip ? "Native OS Tooltip (non-grabbing)" : "Native OS Popup (xdg_popup / WS_POPUP)", {font_size = 11, color = p.text_muted}, ctx)
		opts := [?]string{"Item 1 — Extends outside window", "Item 2 — Auto flip/slide on edge", "Item 3 — Close Popup"}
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
				}
				sati.text(label, {font_size = 12, color = p.text}, ctx)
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
		child_gap        = 12,
		alignment        = {.Center, .Center},
		color            = p.bg,
	}, "sec_root", ctx) {
		sati.text("Secondary Native OS Window", {font_size = 18, color = p.text}, ctx)
		sati.text("Shares the same Vulkan device & sati.run() event loop", {font_size = 12, color = p.text_muted}, ctx)
		sati.text(fmt.tprintf("Shared counter: %d", app.secondary_count), {font_size = 14, color = p.accent}, ctx)
		if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 10}, "sec_btns", ctx) {
			if sati.box({padding = {left = 12, right = 12, top = 6, bottom = 6}, color = p.accent, corner_radius = sati.corners(14)}, "sec_inc", ctx) {
				resp := sati.interact({}, {}, ctx)
				if resp.hovered {sati.set_cursor(.Pointer, ctx)}
				if resp.activated {app.secondary_count += 1}
				sati.text("Increment (+1)", {font_size = 12, color = p.on_accent}, ctx)
			}
			if sati.box({padding = {left = 12, right = 12, top = 6, bottom = 6}, color = p.pill_bg, corner_radius = sati.corners(14)}, "sec_close", ctx) {
				resp := sati.interact({}, {}, ctx)
				if resp.hovered {sati.set_cursor(.Pointer, ctx)}
				if resp.activated {sati.request_close(ctx)}
				sati.text("Close Window", {font_size = 12, color = p.text}, ctx)
			}
		}
	}
}

build_showcase :: proc(ctx: ^sati.Context) {
	p := app.dark ? dark_palette() : light_palette()
	sati.set_theme(sati.DEFAULT_THEME, app.dark ? .Dark : .Light, ctx)

	// Track keyboard input
	for key in ([?]sati.Key{.A, .B, .C, .D, .E, .S, .W, .Space, .Enter, .Escape, .Tab, .Backspace, .Left, .Right, .Up, .Down}) {
		if sati.key_pressed(key, ctx = ctx) {
			app.last_key_str = fmt.bprintf(app.last_key_buf[:], "Last key: %v", key)
		}
	}

	if app.stress_mode {
		st := sati.get_painter_stats(ctx)
		dt_ms := sati.get_frame_dt(ctx) * 1000.0
		if app.stress_frame % 5 == 0 {
			fmt.printf("[stress f=%02d] dt=%.2fms cmds=%d tiles=%d/%d (cached=%d overflow=%d) scroll_y=%.0f\n",
				app.stress_frame, dt_ms, st.commands_count, st.tiles_painted, st.tiles_total, st.tiles_cached, st.tile_overflows, app.pending_scroll_y)
		}
		app.stress_frame += 1
		app.pending_scroll_y = f32((app.stress_frame * 140) % 6200)
		app.scroll_applied = false
		app.blend_idx = app.stress_frame % 9
		app.pf_shape = app.stress_frame % 4
		app.cp_shape = app.stress_frame % 4
		app.csg_op = app.stress_frame % 5
		app.t3_ry = -0.6 + f32(app.stress_frame % 20) * 0.06
		if app.stress_frame == 25 {
			fmt.println("[stress] opening secondary window...")
			opts := sati.DEFAULT_WINDOW
			opts.window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
			_ = sati.open_window(build_secondary_window_ui, "Stress Secondary", 360, 200, opts, &app.secondary_ctx)
		}
		if app.stress_frame == 40 && app.secondary_ctx.internal != nil {
			fmt.println("[stress] closing secondary window...")
			sati.request_close(&app.secondary_ctx)
		}
		if app.stress_frame == 50 {
			fmt.println("[stress] opening native OS anchored popup...")
			when (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) || ODIN_OS == .Windows {
				_ = sati.open_anchored_popup_window(ctx, {100, 100, 120, 32}, {268, 142}, build_popup_ui, .Below_Start, false, &app.popup_ctx)
			}
		}
		if app.stress_frame == 65 && app.popup_ctx.internal != nil {
			fmt.println("[stress] closing native OS popup...")
			sati.request_close(&app.popup_ctx)
		}
		if app.stress_frame >= 75 {
			fmt.println("[stress] completed 75 live Vulkan frames cleanly!")
			sati.request_close(ctx)
		}
		sati.request_frame(ctx)
	}

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = p.bg,
	}, "root", ctx) {
		// ── Sticky Header ──
		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.fit(),
			padding          = {left = 22, right = 22, top = 12, bottom = 12},
			child_gap        = 8,
			color            = p.surface,
			border           = {width = {bottom = 1}, color = p.border},
		}, "header", ctx) {
			if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}, child_gap = 12}, "hdr_top", ctx) {
				if sati.box({width = sati.fit(), height = sati.fit(), alignment = {.Start, .Baseline}, child_gap = 12}, "title_grp", ctx) {
					sati.text("Sati Complete Feature Showcase", {font = app.font_bold, font_size = 20, color = p.text}, ctx)
					sati.text("44 individually controllable engine, layout, FX, vector, 3D, input & OS demos", {font = app.font_reg, font_size = 12, color = p.text_muted}, ctx)
				}
				if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 8, alignment = {.End, .Center}}, "hdr_right", ctx) {
					drv, dev := sati.get_gpu_device_info(ctx)
					gpu_label := len(dev) > 0 ? fmt.tprintf("%s • %s", drv, len(dev) > 26 ? dev[:26] : dev) : "cpu • headless"
					if sati.box({padding = {left = 10, right = 10, top = 4, bottom = 4}, color = p.pill_bg, corner_radius = sati.corners(8)}, "gpu_pill", ctx) {
						sati.text(gpu_label, {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					}
					if pill_btn(app.dark ? "Light Mode" : "Dark Mode", false, p, "theme_btn", ctx) {
						app.dark = !app.dark
					}
				}
			}

			if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 6, cross_gap = 6}, "sec_bar", ctx) {
				for s in Section {
					if pill_btn(SECTION_NAMES[s], app.sec == s, p, sati.id("sec", u64(s)), ctx) {
						app.sec = s
					}
				}
			}
		}

		// ── Main Scrollable Sections + Scrollbar ──
		if sati.box({width = sati.grow(), height = sati.grow()}, "body_row", ctx) {
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(22),
				child_gap        = 18,
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "grid_scroll", ctx) {
				if app.pending_scroll_y > 0 && !app.scroll_applied {
					sati.set_scroll_offset({0, app.pending_scroll_y}, {}, ctx)
					if sati.get_scroll_info({}, ctx).offset.y > 0 {app.scroll_applied = true}
				}

				win_w := sati.get_viewport_size(ctx).x
				cols := u8(win_w >= 1560 ? 3 : 2)
				build_all_sections(p, cols, ctx)
			}
			sati.scrollbar("grid_scroll", .Vertical, {thickness = 10, thumb_inset = 3, color_thumb = p.border, color_thumb_hovered = p.accent}, "main_sb", ctx)
			build_inspector_sidebar(p, ctx)
		}
	}
}

dump_png :: proc(path: string, w, h: u32, pixels: []u8) {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	_ = stbi.write_png(cpath, i32(w), i32(h), 4, raw_data(pixels), c.ptrdiff_t(w) * 4)
}

main :: proc() {
	defer cleanup_showcase()

	shot_path := ""
	scroll_y: f32 = 0
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--screenshot" && i + 1 < len(os.args) {
			shot_path = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--scroll" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_f32(os.args[i + 1]); ok {scroll_y = v}
			i += 1
		} else if os.args[i] == "--stress" {
			app.stress_mode = true
		} else if os.args[i] == "--section" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_int(os.args[i + 1]); ok && v >= 0 && v < len(Section) {
				app.sec = Section(v)
			}
			i += 1
		}
	}
	if shot_path != "" {
		ctx: sati.Context
		if sati.init_headless(1280, 900, ctx = &ctx) != .None {return}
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
	if sati.open_window(build_showcase, "Sati — Complete Feature Showcase", 1280, 900, opts) != .None {
		return
	}
	init_showcase_resources(nil)
	sati.run()
}
