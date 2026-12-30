package main

import "core:fmt"
import "core:math"
import sati "../../src"

// Reusable full RGBA color editor with live color preview swatch + R/G/B/A sliders.
rgba_editor :: proc(label: string, col: ^sati.RGBA, p: Palette, id: sati.ID, ctx: ^sati.Context) {
	if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 4, padding = sati.insets(8), color = p.surface_hi, corner_radius = sati.corners(8)}, id, ctx) {
		if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "hdr", ctx) {
			sati.text(label, {font = app.font_bold, font_size = 11, color = p.text}, ctx)
			if sati.box({width = sati.fixed(36), height = sati.fixed(16), color = col^, corner_radius = sati.corners(4), border = {width = sati.insets(1), color = p.border}}, "sw", ctx) {}
		}
		ctrl_slider("R", &col.r, 0, 1, "%.2f", p, "cr", ctx)
		ctrl_slider("G", &col.g, 0, 1, "%.2f", p, "cg", ctx)
		ctrl_slider("B", &col.b, 0, 1, "%.2f", p, "cb", ctx)
		ctrl_slider("A", &col.a, 0, 1, "%.2f", p, "ca", ctx)
	}
}

insets_editor :: proc(label: string, ins: ^sati.Insets, hi: f32, p: Palette, id: sati.ID, ctx: ^sati.Context) {
	if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 4, padding = sati.insets(8), color = p.surface_hi, corner_radius = sati.corners(8)}, id, ctx) {
		sati.text(label, {font = app.font_bold, font_size = 11, color = p.text}, ctx)
		ctrl_slider("Left", &ins.left, 0, hi, "%.0fpx", p, "il", ctx)
		ctrl_slider("Top", &ins.top, 0, hi, "%.0fpx", p, "it", ctx)
		ctrl_slider("Right", &ins.right, 0, hi, "%.0fpx", p, "ir", ctx)
		ctrl_slider("Bottom", &ins.bottom, 0, hi, "%.0fpx", p, "ib", ctx)
	}
}

corners_editor :: proc(label: string, cr: ^sati.Corner_Radius, hi: f32, p: Palette, id: sati.ID, ctx: ^sati.Context) {
	if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 4, padding = sati.insets(8), color = p.surface_hi, corner_radius = sati.corners(8)}, id, ctx) {
		sati.text(label, {font = app.font_bold, font_size = 11, color = p.text}, ctx)
		ctrl_slider("Top-L", &cr.top_left, 0, hi, "%.0fpx", p, "ctl", ctx)
		ctrl_slider("Top-R", &cr.top_right, 0, hi, "%.0fpx", p, "ctr", ctx)
		ctrl_slider("Bot-R", &cr.bottom_right, 0, hi, "%.0fpx", p, "cbr", ctx)
		ctrl_slider("Bot-L", &cr.bottom_left, 0, hi, "%.0fpx", p, "cbl", ctx)
	}
}

rebuild_star_path :: proc() {
	sati.path_clear(&app.path_star)
	pts := clamp(int(app.star_points), 3, 12)
	sati.path_add_star(&app.path_star, {68, 56}, app.star_outer, app.star_inner, pts)
}

rebuild_hex_path :: proc() {
	sati.path_clear(&app.path_hex)
	sides := clamp(int(app.poly_sides), 3, 12)
	pts: [12][2]f32
	for i in 0 ..< sides {
		a := f32(i) * (math.TAU / f32(sides)) - math.PI * 0.5
		pts[i] = {68 + math.cos_f32(a) * 46, 56 + math.sin_f32(a) * 46}
	}
	sati.path_add_polygon(&app.path_hex, pts[:sides])
}

build_inspector_sidebar :: proc(p: Palette, ctx: ^sati.Context) {
	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(360),
		height           = sati.grow(),
		color            = p.surface,
		border           = {width = {left = 1}, color = p.border},
	}, "inspector_panel", ctx) {
		// Inspector header
		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.fit(),
			padding          = {left = 14, right = 14, top = 12, bottom = 10},
			child_gap        = 4,
			border           = {width = {bottom = 1}, color = p.border},
		}, "insp_hdr", ctx) {
			if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "ihr", ctx) {
				sati.text("Property Inspector", {font = app.font_bold, font_size = 14, color = p.text}, ctx)
				if sati.box({padding = {left = 8, right = 8, top = 2, bottom = 2}, color = p.accent_soft, corner_radius = sati.corners(6)}, "isel", ctx) {
					sati.text(app.selected_card, {font = app.font_mono, font_size = 10, color = p.accent}, ctx)
				}
			}
			sati.text("Click any card on the left to edit every property live.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
		}

		// Scrollable inspector body + scrollbar
		if sati.box({width = sati.grow(), height = sati.grow()}, "insp_row", ctx) {
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(14),
				child_gap        = 10,
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "insp_scroll", ctx) {
				build_selected_card_inspector(p, ctx)
			}
			sati.scrollbar("insp_scroll", .Vertical, {thickness = 8, thumb_inset = 2, color_thumb = p.border, color_thumb_hovered = p.accent}, "insp_sb", ctx)
		}
	}
}

build_selected_card_inspector :: proc(p: Palette, ctx: ^sati.Context) {
	switch app.selected_card {
	// ── 01. Primitives ──
	case "c_box":
		sati.text("sati.box — Full Configuration", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Width", &app.box_w, 40, 280, "%.0fpx", p, "bw", ctx)
		ctrl_slider("Height", &app.box_h, 24, 96, "%.0fpx", p, "bh", ctx)
		corners_editor("Corner Radius (per corner)", &app.box_corners, 48, p, "bcr", ctx)
		insets_editor("Padding", &app.box_pad, 24, p, "bpad", ctx)
		rgba_editor("Fill Color", &app.box_fill, p, "bfill", ctx)
		insets_editor("Border Width (per side)", &app.box_border_w, 10, p, "bbw", ctx)
		rgba_editor("Border Color", &app.box_border_col, p, "bbcol", ctx)

	case "c_rbox":
		sati.text("sati.rich_box — Full Configuration", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Opacity", &app.rbox_opacity, 0, 1, "%.2f", p, "ro", ctx)
		ctrl_slider("Layer Blur", &app.rbox_blur, 0, 20, "%.1fpx", p, "rbl", ctx)
		ctrl_slider("Rotate", &app.rbox_rot, -1.5, 1.5, "%.2fr", p, "rrot", ctx)
		ctrl_slider("Scale X", &app.rbox_sx, 0.4, 1.6, "%.2fx", p, "rsx", ctx)
		ctrl_slider("Scale Y", &app.rbox_sy, 0.4, 1.6, "%.2fx", p, "rsy", ctx)
		rgba_editor("Fill Color", &app.rbox_fill, p, "rfill", ctx)
		sati.text("Borders & Shadows use the live dynamic lists (select Multi-Border or Shadows to add/remove items).", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)

	// ── 02. Layout ──
	case "c_flex":
		sati.text("Flexbox — Direction, Alignment & Gap", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "fd", ctx) {
			if pill_btn("LeftToRight", !app.flex_col, p, "fr", ctx) {app.flex_col = false}
			if pill_btn("TopToBottom", app.flex_col, p, "fc", ctx) {app.flex_col = true}
		}
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 6, cross_gap = 6}, "fa", ctx) {
			for nm, i in ([4]string{"Start", "Center", "End", "Space_Between"}) {
				if pill_btn(nm, app.flex_align == i, p, sati.id("fa", u64(i)), ctx) {app.flex_align = i}
			}
		}
		ctrl_slider("Child Gap", &app.flex_gap, 0, 36, "%.0fpx", p, "fg", ctx)
		ctrl_slider("Item Count", &app.flex_count, 1, 6, "%.0f", p, "fcnt", ctx)

	case "c_wrap":
		sati.text("Flex Wrap — Flow Controls", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Chip Count", &app.wrap_count, 1, 14, "%.0f", p, "wc", ctx)
		ctrl_slider("Main Gap", &app.wrap_gap, 0, 24, "%.0fpx", p, "wg", ctx)
		ctrl_slider("Cross Gap", &app.wrap_cgap, 0, 24, "%.0fpx", p, "wcg", ctx)

	case "c_grid":
		sati.text("2D CSS Grid — Columns & Per-Track Modes", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "gc", ctx) {
			for n in 1 ..< 5 {
				if pill_btn(fmt.tprintf("%d Cols", n), app.grid_cols == n, p, sati.id("gcn", u64(n)), ctx) {app.grid_cols = n}
			}
		}
		ctrl_slider("Col Gap", &app.grid_gap, 0, 24, "%.0fpx", p, "gg", ctx)
		ctrl_slider("Row Gap", &app.grid_cgap, 0, 24, "%.0fpx", p, "gcg", ctx)
		for c in 0 ..< app.grid_cols {
			if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 4, padding = sati.insets(8), color = p.surface_hi, corner_radius = sati.corners(8)}, sati.id("tr", u64(c)), ctx) {
				sati.text(fmt.tprintf("Column %d Track Mode", c + 1), {font = app.font_bold, font_size = 11, color = p.text}, ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 4}, "tm", ctx) {
					modes := [4]sati.Grid_Track_Mode{.Auto_Grow, .Fit, .Fixed, .Weight}
					for nm, mi in ([4]string{"Grow", "Fit", "Fixed", "Weight"}) {
						if pill_btn(nm, app.grid_tracks[c].mode == modes[mi], p, sati.id("tm", u64(mi)), ctx) {
							app.grid_tracks[c].mode = modes[mi]
							if modes[mi] == .Fixed && app.grid_tracks[c].value < 20 {app.grid_tracks[c].value = 80}
							if modes[mi] == .Weight && app.grid_tracks[c].value <= 0 {app.grid_tracks[c].value = 2}
						}
					}
				}
				if app.grid_tracks[c].mode == .Fixed {
					ctrl_slider("Width", &app.grid_tracks[c].value, 30, 180, "%.0fpx", p, "tw", ctx)
				} else if app.grid_tracks[c].mode == .Weight {
					ctrl_slider("Weight", &app.grid_tracks[c].value, 0.5, 4.0, "%.1ffr", p, "tw", ctx)
				}
			}
		}

	case "c_base":
		sati.text("Typographic Baseline Alignment", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 6, cross_gap = 6}, "bm", ctx) {
			for nm, i in ([4]string{".Baseline", ".Start", ".Center", ".End"}) {
				if pill_btn(nm, app.baseline_mode == i, p, sati.id("bm", u64(i)), ctx) {app.baseline_mode = i}
			}
		}
		ctrl_slider("Big Size", &app.base_big_sz, 20, 64, "%.0fpx", p, "bbs", ctx)
		ctrl_slider("Small Size", &app.base_sm_sz, 10, 28, "%.0fpx", p, "bss", ctx)

	case "c_float":
		sati.text("Floating Attachment", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn(app.float_visible ? "Visible: ON" : "Visible: OFF", app.float_visible, p, "fv", ctx) {app.float_visible = !app.float_visible}
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "fs", ctx) {
			for nm, i in ([4]string{"Below", "Above", "Right", "Left"}) {
				if pill_btn(nm, app.float_side == i, p, sati.id("fs", u64(i)), ctx) {app.float_side = i}
			}
		}
		ctrl_slider("Offset X", &app.float_off_x, -60, 60, "%.0fpx", p, "fox", ctx)
		ctrl_slider("Offset Y", &app.float_off_y, -60, 60, "%.0fpx", p, "foy", ctx)

	case "c_scroll":
		sati.text("Scroll, Clip & Scrollbar", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn(app.scroll_clip ? "Clip Vertical: ON" : "Clip Vertical: OFF", app.scroll_clip, p, "sc", ctx) {app.scroll_clip = !app.scroll_clip}
		ctrl_slider("Row Count", &app.scroll_rows, 4, 40, "%.0f", p, "sr", ctx)

	// ── 03. Styling: FULL CRUD EDITORS (Add / Remove / Edit Every Field!) ──
	case "c_mb":
		if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "mbh", ctx) {
			sati.text(fmt.tprintf("Borders (%d)", len(app.borders)), {font = app.font_bold, font_size = 13, color = p.text}, ctx)
			if pill_btn("+ Add Border", true, p, "add_b", ctx) {
				idx := len(app.borders)
				palette := [4]sati.RGBA{sati.color_hex(0xFF6B6B), sati.color_hex(0xFFD166), sati.color_hex(0x06D6A0), sati.color_hex(0x58A6FF)}
				append(&app.borders, sati.Border{
					width = sati.insets(2),
					color = palette[idx % 4],
					inset = f32(idx) * 4,
				})
			}
		}
		remove_idx := -1
		for &b, i in app.borders {
			if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 6, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10), border = {width = sati.insets(1), color = p.border}}, sati.id("bi", u64(i)), ctx) {
				if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "bh", ctx) {
					sati.text(fmt.tprintf("Border #%d", i + 1), {font = app.font_bold, font_size = 12, color = p.accent}, ctx)
					if pill_btn("Remove", false, p, "rm", ctx) {remove_idx = i}
				}
				ctrl_slider("Inset", &b.inset, 0, 28, "%.0fpx", p, "ins", ctx)
				ctrl_slider("Left W", &b.width.left, 0, 10, "%.0fpx", p, "wl", ctx)
				ctrl_slider("Top W", &b.width.top, 0, 10, "%.0fpx", p, "wt", ctx)
				ctrl_slider("Right W", &b.width.right, 0, 10, "%.0fpx", p, "wr", ctx)
				ctrl_slider("Bottom W", &b.width.bottom, 0, 10, "%.0fpx", p, "wb", ctx)
				if col, ok := &b.color.(sati.RGBA); ok {
					rgba_editor("Color", col, p, "col", ctx)
				}
			}
		}
		if remove_idx >= 0 {ordered_remove(&app.borders, remove_idx)}

	case "c_sh":
		if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "shh", ctx) {
			sati.text(fmt.tprintf("Shadows (%d)", len(app.shadows)), {font = app.font_bold, font_size = 13, color = p.text}, ctx)
			if pill_btn("+ Add Shadow", true, p, "add_sh", ctx) {
				append(&app.shadows, sati.Shadow{
					color  = sati.color_hex(0x58A6FF, 0.45),
					offset = {0, 8},
					blur   = 16,
					spread = 0,
				})
			}
		}
		remove_idx := -1
		for &sh, i in app.shadows {
			if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 6, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10), border = {width = sati.insets(1), color = p.border}}, sati.id("si", u64(i)), ctx) {
				if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "shhdr", ctx) {
					sati.text(fmt.tprintf("Shadow #%d", i + 1), {font = app.font_bold, font_size = 12, color = p.accent}, ctx)
					if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 4}, "shb", ctx) {
						if pill_btn(sh.inset ? "Inset" : "Drop", sh.inset, p, "in", ctx) {sh.inset = !sh.inset}
						if pill_btn("Remove", false, p, "rm", ctx) {remove_idx = i}
					}
				}
				ctrl_slider("Offset X", &sh.offset.x, -30, 30, "%.0fpx", p, "ox", ctx)
				ctrl_slider("Offset Y", &sh.offset.y, -30, 30, "%.0fpx", p, "oy", ctx)
				ctrl_slider("Blur", &sh.blur, 0, 48, "%.0fpx", p, "bl", ctx)
				ctrl_slider("Spread", &sh.spread, -12, 24, "%.0fpx", p, "sp", ctx)
				if col, ok := &sh.color.(sati.RGBA); ok {
					rgba_editor("Color", col, p, "col", ctx)
				}
			}
		}
		if remove_idx >= 0 {ordered_remove(&app.shadows, remove_idx)}

	case "c_grad":
		if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "grh", ctx) {
			sati.text(fmt.tprintf("Gradient Stops (%d)", len(app.grad_stops)), {font = app.font_bold, font_size = 13, color = p.text}, ctx)
			if pill_btn("+ Add Stop", true, p, "add_st", ctx) {
				append(&app.grad_stops, sati.Gradient_Stop{
					color  = sati.color_hex(0xFFD166),
					offset = 0.5,
				})
			}
		}
		ctrl_slider("Angle", &app.grad_angle, 0, 360, "%.0f°", p, "ga", ctx)
		remove_idx := -1
		for &st, i in app.grad_stops {
			if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fit(), child_gap = 6, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10), border = {width = sati.insets(1), color = p.border}}, sati.id("gst", u64(i)), ctx) {
				if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "gh", ctx) {
					sati.text(fmt.tprintf("Stop #%d", i + 1), {font = app.font_bold, font_size = 12, color = p.accent}, ctx)
					if len(app.grad_stops) > 2 && pill_btn("Remove", false, p, "rm", ctx) {remove_idx = i}
				}
				ctrl_slider("Offset", &st.offset, 0, 1, "%.2f", p, "off", ctx)
				if col, ok := &st.color.(sati.RGBA); ok {
					rgba_editor("Color", col, p, "col", ctx)
				}
			}
		}
		if remove_idx >= 0 {ordered_remove(&app.grad_stops, remove_idx)}

	// ── 04. FX & Blur ──
	case "c_op":
		sati.text("Subtree Atomic Opacity", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Opacity", &app.fx_opacity, 0, 1, "%.2f", p, "op", ctx)

	case "c_lblur":
		sati.text("Isolated Layer Blur", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Sigma", &app.fx_layer_blur, 0, 24, "%.1fpx", p, "lb", ctx)

	case "c_bblur":
		sati.text("Frosted Glass Backdrop Blur", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Sigma", &app.fx_bblur, 0, 28, "%.1fpx", p, "bb", ctx)
		rgba_editor("Glass Tint", &app.fx_btint_col, p, "bt", ctx)

	case "c_blend":
		sati.text("Compositing Blend Modes", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		modes := [9]string{"Normal", "Multiply", "Screen", "Overlay", "Darken", "Lighten", "Difference", "Destination_In", "Destination_Out"}
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "bm", ctx) {
			for nm, i in modes {
				if pill_btn(nm, app.blend_idx == i, p, sati.id("bm", u64(i)), ctx) {app.blend_idx = i}
			}
		}
		rgba_editor("Foreground Color", &app.blend_fg, p, "bfg", ctx)

	case "c_cf":
		sati.text("CSS 3x4 Color Filter Matrix", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Brightness", &app.cf_bright, 0, 2.5, "%.2f", p, "b", ctx)
		ctrl_slider("Contrast", &app.cf_contrast, 0, 2.5, "%.2f", p, "c", ctx)
		ctrl_slider("Saturation", &app.cf_sat, 0, 2.5, "%.2f", p, "s", ctx)
		ctrl_slider("Grayscale", &app.cf_gray, 0, 1, "%.2f", p, "g", ctx)
		ctrl_slider("Sepia", &app.cf_sepia, 0, 1, "%.2f", p, "sp", ctx)
		ctrl_slider("Invert", &app.cf_invert, 0, 1, "%.2f", p, "iv", ctx)
		ctrl_slider("Hue Deg", &app.cf_hue, 0, 360, "%.0f°", p, "hu", ctx)
		if pill_btn("Reset All", false, p, "rst", ctx) {
			app.cf_bright = 1; app.cf_contrast = 1; app.cf_sat = 1; app.cf_gray = 0; app.cf_sepia = 0; app.cf_invert = 0; app.cf_hue = 0
		}

	case "c_mask":
		sati.text("Gradient Alpha Mask", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Angle", &app.mask_angle, 0, 360, "%.0f°", p, "ma", ctx)
		ctrl_slider("Fade Start", &app.mask_start, 0, 0.9, "%.2f", p, "ms", ctx)
		ctrl_slider("Fade End", &app.mask_mid, 0.1, 1.0, "%.2f", p, "me", ctx)

	// ── 05. Vector & SDF ──
	case "c_pfill":
		sati.text("Path_2D Fill Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 5}, "pfs", ctx) {
			for nm, i in ([4]string{"Donut", "Cubic", "Star", "Polygon"}) {
				if pill_btn(nm, app.pf_shape == i, p, sati.id("pf", u64(i)), ctx) {app.pf_shape = i}
			}
		}
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 5}, "pfr", ctx) {
			if pill_btn(app.pf_evenodd ? "Even_Odd" : "Non_Zero", app.pf_evenodd, p, "eo", ctx) {app.pf_evenodd = !app.pf_evenodd}
			if pill_btn(app.pf_gradient ? "Gradient" : "Solid", app.pf_gradient, p, "gr", ctx) {app.pf_gradient = !app.pf_gradient}
		}
		if app.pf_shape == 2 {
			prev_pts, prev_in, prev_out := app.star_points, app.star_inner, app.star_outer
			ctrl_slider("Points", &app.star_points, 3, 12, "%.0f", p, "sp", ctx)
			ctrl_slider("Outer R", &app.star_outer, 20, 56, "%.0fpx", p, "so", ctx)
			ctrl_slider("Inner R", &app.star_inner, 8, 44, "%.0fpx", p, "si", ctx)
			if prev_pts != app.star_points || prev_in != app.star_inner || prev_out != app.star_outer {rebuild_star_path()}
		} else if app.pf_shape == 3 {
			prev_s := app.poly_sides
			ctrl_slider("Sides", &app.poly_sides, 3, 12, "%.0f", p, "ps", ctx)
			if prev_s != app.poly_sides {rebuild_hex_path()}
		}
		if !app.pf_gradient {rgba_editor("Solid Fill", &app.pf_solid_col, p, "pfc", ctx)}

	case "c_pstroke":
		sati.text("Path_2D Stroke Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Width", &app.ps_width, 1, 20, "%.1fpx", p, "pw", ctx)
		ctrl_slider("Dash Len", &app.ps_dash, 0, 36, "%.0fpx", p, "pd", ctx)
		ctrl_slider("Gap Len", &app.ps_gap, 0, 36, "%.0fpx", p, "pg", ctx)
		ctrl_slider("Dash Off", &app.ps_offset, 0, 40, "%.0fpx", p, "po", ctx)
		sati.text("Line Cap", {font = app.font_bold, font_size = 11, color = p.text_muted}, ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "caps", ctx) {
			for nm, i in ([3]string{"Flat", "Square", "Round"}) {
				if pill_btn(nm, app.ps_cap == i, p, sati.id("c", u64(i)), ctx) {app.ps_cap = i}
			}
		}
		sati.text("Line Join", {font = app.font_bold, font_size = 11, color = p.text_muted}, ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "joins", ctx) {
			for nm, i in ([3]string{"Miter", "Bevel", "Round"}) {
				if pill_btn(nm, app.ps_join == i, p, sati.id("j", u64(i)), ctx) {app.ps_join = i}
			}
		}
		rgba_editor("Stroke Color", &app.ps_color, p, "psc", ctx)

	case "c_clip":
		sati.text("Arbitrary clip_path Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "cps", ctx) {
			for nm, i in ([4]string{"Star", "Donut Hole", "Polygon", "Ribbon"}) {
				if pill_btn(nm, app.cp_shape == i, p, sati.id("cp", u64(i)), ctx) {app.cp_shape = i}
			}
		}
		if app.cp_shape == 0 {
			prev_pts, prev_in, prev_out := app.star_points, app.star_inner, app.star_outer
			ctrl_slider("Star Pts", &app.star_points, 3, 12, "%.0f", p, "sp", ctx)
			ctrl_slider("Outer R", &app.star_outer, 20, 56, "%.0fpx", p, "so", ctx)
			ctrl_slider("Inner R", &app.star_inner, 8, 44, "%.0fpx", p, "si", ctx)
			if prev_pts != app.star_points || prev_in != app.star_inner || prev_out != app.star_outer {rebuild_star_path()}
		}

	case "c_sdf":
		sati.text("SDF Primitives Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Radius", &app.sdf_radius, 8, 42, "%.0fpx", p, "sr", ctx)
		ctrl_slider("Thickness", &app.sdf_thick, 1, 18, "%.0fpx", p, "st", ctx)
		ctrl_slider("Arc Start", &app.sdf_start, 0, 6.28, "%.2fr", p, "sa", ctx)
		ctrl_slider("Arc Sweep", &app.sdf_sweep, 0.2, 6.28, "%.2fr", p, "ss", ctx)

	case "c_csg":
		sati.text("GPU CSG Shape Group Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "co", ctx) {
			for nm, i in ([5]string{"Union", "Subtract", "Intersect", "Smooth_Union", "Smooth_Sub"}) {
				if pill_btn(nm, app.csg_op == i, p, sati.id("co", u64(i)), ctx) {app.csg_op = i}
			}
		}
		ctrl_slider("Smooth K", &app.csg_smooth, 0, 40, "%.0fpx", p, "ck", ctx)
		ctrl_slider("Sep X", &app.csg_sep, 0, 90, "%.0fpx", p, "cx", ctx)
		ctrl_slider("Outline", &app.csg_outline, 0, 8, "%.1fpx", p, "cl", ctx)
		ctrl_slider("Glow Rad", &app.csg_glow, 0, 28, "%.0fpx", p, "cg", ctx)
		rgba_editor("Fill Color", &app.csg_fill, p, "cf", ctx)

	// ── 06. 2D & 3D Transforms ──
	case "c_2d":
		sati.text("2D Transform Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Trans X", &app.t2_tx, -80, 80, "%.0fpx", p, "tx", ctx)
		ctrl_slider("Trans Y", &app.t2_ty, -40, 40, "%.0fpx", p, "ty", ctx)
		ctrl_slider("Scale X", &app.t2_sx, 0.25, 1.8, "%.2fx", p, "sx", ctx)
		ctrl_slider("Scale Y", &app.t2_sy, 0.25, 1.8, "%.2fx", p, "sy", ctx)
		ctrl_slider("Rotate Z", &app.t2_rot, -3.14, 3.14, "%.2fr", p, "rz", ctx)
		ctrl_slider("Skew X", &app.t2_skew_x, -0.8, 0.8, "%.2fr", p, "kx", ctx)
		ctrl_slider("Skew Y", &app.t2_skew_y, -0.6, 0.6, "%.2fr", p, "ky", ctx)
		ctrl_slider("Pivot X", &app.t2_ox, 0, 1, "%.2f", p, "ox", ctx)
		ctrl_slider("Pivot Y", &app.t2_oy, 0, 1, "%.2f", p, "oy", ctx)
		if pill_btn("Reset 2D", false, p, "rst", ctx) {
			app.t2_tx = 0; app.t2_ty = 0; app.t2_sx = 1; app.t2_sy = 1; app.t2_rot = 0; app.t2_skew_x = 0; app.t2_skew_y = 0; app.t2_ox = 0.5; app.t2_oy = 0.5
		}

	case "c_3d":
		sati.text("3D Perspective Homography Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Rotate X", &app.t3_rx, -1.2, 1.2, "%.2fr", p, "rx", ctx)
		ctrl_slider("Rotate Y", &app.t3_ry, -1.2, 1.2, "%.2fr", p, "ry", ctx)
		ctrl_slider("Rotate Z", &app.t3_rz, -1.5, 1.5, "%.2fr", p, "rz", ctx)
		ctrl_slider("Persp D", &app.t3_persp, 180, 1600, "%.0fpx", p, "pd", ctx)
		if pill_btn("Reset 3D", false, p, "rst", ctx) {
			app.t3_rx = 0; app.t3_ry = 0; app.t3_rz = 0; app.t3_persp = 480
		}

	// ── 07. Animations ──
	case "c_sp":
		sati.text("Spring Physics Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn(app.sp_on ? "Target: 1.0 -> 0.0" : "Target: 0.0 -> 1.0", app.sp_on, p, "go", ctx) {app.sp_on = !app.sp_on}
		ctrl_slider("Duration", &app.sp_dur, 0.1, 1.5, "%.2fs", p, "sd", ctx)
		ctrl_slider("Bounce", &app.sp_bounce, 0, 0.75, "%.2f", p, "sb", ctx)

	case "c_ez":
		sati.text("Easing Curve Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn("Trigger Easing", app.ez_on, p, "go", ctx) {app.ez_on = !app.ez_on}
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "ez", ctx) {
			for nm, i in ([6]string{"Linear", "Ease_In_Out", "Standard", "Emph_Decel", "Back_Out", "Bounce_Out"}) {
				if pill_btn(nm, app.ez_kind == i, p, sati.id("ez", u64(i)), ctx) {app.ez_kind = i}
			}
		}
		ctrl_slider("Duration", &app.ez_dur, 80, 1800, "%.0fms", p, "ed", ctx)

	case "c_kf":
		sati.text("Keyframe Timeline Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn(app.kf_playing ? "Pause" : "Play", app.kf_playing, p, "kp", ctx) {app.kf_playing = !app.kf_playing}
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "km", ctx) {
			for nm, i in ([3]string{"Once", "Loop", "Ping_Pong"}) {
				if pill_btn(nm, app.kf_mode == i, p, sati.id("km", u64(i)), ctx) {app.kf_mode = i}
			}
		}
		ctrl_slider("Duration", &app.kf_dur, 0.3, 5.0, "%.2fs", p, "kd", ctx)
		ctrl_slider("Min Scale", &app.kf_min, 0.3, 1.0, "%.2fx", p, "kn", ctx)
		ctrl_slider("Max Scale", &app.kf_max, 1.0, 1.8, "%.2fx", p, "kx", ctx)

	// ── 08. Canvas ──
	case "c_canvas":
		sati.text("Streaming RGBA Canvas", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn(app.canvas_playing ? "Pause" : "Play", app.canvas_playing, p, "cp", ctx) {app.canvas_playing = !app.canvas_playing}
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "cpat", ctx) {
			for nm, i in ([3]string{"Plasma", "Checker", "Wave"}) {
				if pill_btn(nm, app.canvas_pattern == i, p, sati.id("c", u64(i)), ctx) {
					app.canvas_pattern = i
					update_canvas_pixels(app.canvas_phase)
					_ = sati.update_image_rgba(app.canvas_img, app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
				}
			}
		}
		ctrl_slider("Speed", &app.canvas_speed, 0.1, 8.0, "%.1fx", p, "cs", ctx)

	// ── 09. Text ──
	case "c_txt":
		sati.text("Typography Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		ctrl_slider("Font Size", &app.txt_size, 8, 42, "%.0fpx", p, "ts", ctx)
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "tf", ctx) {
			for nm, i in ([3]string{"Sans", "Bold", "Mono"}) {
				if pill_btn(nm, app.txt_font_idx == i, p, sati.id("f", u64(i)), ctx) {app.txt_font_idx = i}
			}
		}
		if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "ta", ctx) {
			for nm, i in ([3]string{"Left", "Center", "Right"}) {
				if pill_btn(nm, app.txt_align == i, p, sati.id("a", u64(i)), ctx) {app.txt_align = i}
			}
			if pill_btn(app.txt_wrap ? "Wrap" : "NoWrap", app.txt_wrap, p, "tw", ctx) {app.txt_wrap = !app.txt_wrap}
		}

	case "c_inp":
		sati.text("Text Input Editor", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if pill_btn("Read-Only", app.inp_readonly, p, "ro", ctx) {app.inp_readonly = !app.inp_readonly}
		if pill_btn("Password Mask", app.inp_password, p, "pw", ctx) {app.inp_password = !app.inp_password}

	// ── 12. Native OS Popup ──
	case "c_ospop":
		sati.text("Native OS Anchored Popup", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "pl", ctx) {
			for nm, i in ([6]string{"Below_Start", "Below_End", "Above_Start", "Above_End", "Right_Start", "Left_Start"}) {
				if pill_btn(nm, app.popup_place == i, p, sati.id("pl", u64(i)), ctx) {app.popup_place = i}
			}
		}
		if pill_btn(app.popup_tooltip ? "Role: Tooltip (non-grab)" : "Role: Popup Menu (grab)", app.popup_tooltip, p, "pt", ctx) {app.popup_tooltip = !app.popup_tooltip}
		ctrl_slider("Width", &app.popup_w, 160, 420, "%.0fpx", p, "pw", ctx)
		ctrl_slider("Height", &app.popup_h, 90, 260, "%.0fpx", p, "ph", ctx)

	case:
		sati.text("Interactive Preview Active", {font = app.font_bold, font_size = 13, color = p.text}, ctx)
		sati.text("Interact directly with this card on the left, or select Multi-Border, Shadows, Gradients, sati.box, 2D Grid, Blend Modes, Color Filters, Path_2D, CSG, 2D/3D Transforms, Animations, or Native Popup to edit every parameter live.", {font = app.font_reg, font_size = 12, color = p.text_muted}, ctx)
	}
}
