package main

import "core:fmt"
import sati "../../src"

build_all_sections :: proc(p: Palette, cols: u8, ctx: ^sati.Context) {
	// =========================================================================
	// SECTION 1: CORE PRIMITIVES
	// =========================================================================
	if show_section(.Primitives) {
		section_header("01", "Core Primitives", "Lean fast-path box vs full-featured rich_box", p, "sh_prim", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_prim", ctx) {
			// 1. sati.box
			if feature_card("sati.box (Lean Fast-Path Primitive)", "sati.box", p, "c_box", ctx) {
				defer end_feature_card(ctx)
				colors := [4]sati.RGBA{sati.color_hex(0x58A6FF), sati.color_hex(0xF78166), sati.color_hex(0x7EE787), sati.color_hex(0xD2A8FF)}
				if sati.box({width = sati.grow(), height = sati.fixed(104), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({
						width         = sati.fixed(app.box_w),
						height        = sati.fixed(app.box_h),
						alignment     = {.Center, .Center},
						color         = colors[app.box_color_idx],
						corner_radius = sati.corners(app.box_rad),
						border        = {width = sati.insets(app.box_bw), color = sati.RGBA{1, 1, 1, 0.75}},
					}, "demo_box", ctx) {
						sati.text("sati.box", {font = app.font_bold, font_size = 13, color = {0.06, 0.08, 0.1, 1}}, ctx)
					}
				}
				ctrl_slider("Width", &app.box_w, 60, 260, "%.0fpx", p, "bw", ctx)
				ctrl_slider("Height", &app.box_h, 30, 92, "%.0fpx", p, "bh", ctx)
				ctrl_slider("Radius", &app.box_rad, 0, 46, "%.0fpx", p, "br", ctx)
				ctrl_slider("Border", &app.box_bw, 0, 8, "%.0fpx", p, "bb", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "bcol", ctx) {
					for name, i in ([4]string{"Blue", "Coral", "Green", "Purple"}) {
						if pill_btn(name, app.box_color_idx == i, p, sati.id("bc", u64(i)), ctx) {app.box_color_idx = i}
					}
				}
			}

			// 2. sati.rich_box
			if feature_card("sati.rich_box (Multi-Border, Opacity, Blur, Transform)", "sati.rich_box", p, "c_rbox", ctx) {
				defer end_feature_card(ctx)
				all_b := [3]sati.Border{
					{width = sati.insets(2), color = sati.color_hex(0x58A6FF)},
					{width = sati.insets(2), color = sati.color_hex(0xD2A8FF), inset = 4},
					{width = sati.insets(2), color = sati.color_hex(0x7EE787), inset = 8},
				}
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0x3B82F6), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x8B5CF6), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(104), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width         = sati.fixed(180),
						height        = sati.fixed(72),
						alignment     = {.Center, .Center},
						color         = g,
						corner_radius = sati.corners(14),
						border        = all_b[:clamp(app.rbox_borders, 0, 3)],
						opacity       = app.rbox_opacity,
						blur          = app.rbox_blur,
						transform     = {rotate = app.rbox_rot},
					}, "demo_rbox", ctx) {
						sati.text("sati.rich_box", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
				ctrl_slider("Opacity", &app.rbox_opacity, 0.1, 1.0, "%.2f", p, "ro", ctx)
				ctrl_slider("Blur", &app.rbox_blur, 0, 14, "%.1fpx", p, "rbl", ctx)
				ctrl_slider("Rotate", &app.rbox_rot, -0.5, 0.5, "%.2fr", p, "rrot", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6, alignment = {.Start, .Center}}, "rbc", ctx) {
					sati.text("Borders:", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
					for n in 0 ..< 4 {
						if pill_btn(fmt.tprintf("%d", n), app.rbox_borders == n, p, sati.id("rbn", u64(n)), ctx) {app.rbox_borders = n}
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 2: LAYOUT ENGINE
	// =========================================================================
	if show_section(.Layout) {
		section_header("02", "Layout Engine", "Flexbox, Wrap, 2D Grid, Typographic Baseline, Floating & Scroll", p, "sh_lay", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_lay", ctx) {
			// 3. Flexbox
			if feature_card("Flexbox (Direction, Alignment & Gap)", "layout_direction", p, "c_flex", ctx) {
				defer end_feature_card(ctx)
				aligns := [4]sati.Axis_Alignment{.Start, .Center, .End, .Space_Between}
				al := aligns[app.flex_align]
				if sati.box({
					layout_direction = app.flex_col ? .TopToBottom : .LeftToRight,
					width            = sati.grow(),
					height           = sati.fixed(108),
					padding          = sati.insets(10),
					child_gap        = app.flex_gap,
					alignment        = app.flex_col ? sati.Alignment{.Center, al} : sati.Alignment{al, .Center},
					color            = p.surface_hi,
					corner_radius    = sati.corners(10),
				}, "stage", ctx) {
					cols_c := [3]sati.RGBA{sati.color_hex(0xF78166), sati.color_hex(0x58A6FF), sati.color_hex(0x7EE787)}
					for i in 0 ..< 3 {
						if sati.box({width = sati.fixed(app.flex_col ? 120 : 66), height = sati.fixed(app.flex_col ? 22 : 44), color = cols_c[i], corner_radius = sati.corners(8), alignment = {.Center, .Center}}, sati.id("fi", u64(i)), ctx) {
							sati.text(fmt.tprintf("#%d", i + 1), {font = app.font_bold, font_size = 11, color = {0.06, 0.08, 0.1, 1}}, ctx)
						}
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "fdir", ctx) {
					if pill_btn("Row", !app.flex_col, p, "fr", ctx) {app.flex_col = false}
					if pill_btn("Col", app.flex_col, p, "fc", ctx) {app.flex_col = true}
					for nm, i in ([4]string{"Start", "Center", "End", "Between"}) {
						if pill_btn(nm, app.flex_align == i, p, sati.id("fa", u64(i)), ctx) {app.flex_align = i}
					}
				}
				ctrl_slider("Gap", &app.flex_gap, 0, 28, "%.0fpx", p, "fg", ctx)
			}

			// 4. Flex Wrap
			if feature_card("Flex Wrap (Multi-Line Flow)", "flex_wrap = true", p, "c_wrap", ctx) {
				defer end_feature_card(ctx)
				tags := [14]string{"Vulkan", "DMA-BUF", "Wayland", "Win32", "Android", "HarfBuzz", "FreeType", "Zero-SDL", "Dirty Tiles", "sRGB", "Path_2D", "3D Tilt", "Popups", "Baseline"}
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(114), padding = sati.insets(10),
					flex_wrap = true, child_gap = app.wrap_gap, cross_gap = app.wrap_gap,
					color = p.surface_hi, corner_radius = sati.corners(10), clip = {vertical = true},
				}, "stage", ctx) {
					cnt := clamp(int(app.wrap_count), 2, len(tags))
					for i in 0 ..< cnt {
						if sati.box({padding = {left = 9, right = 9, top = 4, bottom = 4}, color = p.surface, border = {width = sati.insets(1), color = p.border}, corner_radius = sati.corners(999)}, sati.id("wt", u64(i)), ctx) {
							sati.text(tags[i], {font = app.font_reg, font_size = 11, color = p.text}, ctx)
						}
					}
				}
				ctrl_slider("Chips", &app.wrap_count, 2, 14, "%.0f", p, "wc", ctx)
				ctrl_slider("Gap", &app.wrap_gap, 2, 18, "%.0fpx", p, "wg", ctx)
			}

			// 5. 2D Grid
			if feature_card("2D CSS Grid (Columns & Track Modes)", "grid_columns", p, "c_grid", ctx) {
				defer end_feature_card(ctx)
				tracks: [8]sati.Grid_Track
				if app.grid_fit_first {tracks[0] = {mode = .Fit}}
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(112), padding = sati.insets(10),
					grid_columns = u8(app.grid_cols), grid_tracks = tracks,
					child_gap = app.grid_gap, cross_gap = app.grid_gap,
					color = p.surface_hi, corner_radius = sati.corners(10),
				}, "stage", ctx) {
					for i in 0 ..< 6 {
						if sati.box({width = sati.grow(), height = sati.fixed(26), padding = {left = 8, right = 8}, alignment = {.Center, .Center}, color = i % app.grid_cols == 0 ? p.accent_soft : p.surface, corner_radius = sati.corners(6)}, sati.id("gc", u64(i)), ctx) {
							sati.text(fmt.tprintf("Cell %d", i + 1), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
						}
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "gctrl", ctx) {
					for n in 2 ..< 5 {
						if pill_btn(fmt.tprintf("%d Cols", n), app.grid_cols == n, p, sati.id("gcn", u64(n)), ctx) {app.grid_cols = n}
					}
					if pill_btn("Col0: Fit", app.grid_fit_first, p, "gfit", ctx) {app.grid_fit_first = !app.grid_fit_first}
				}
				ctrl_slider("Gap", &app.grid_gap, 2, 20, "%.0fpx", p, "gg", ctx)
			}

			// 6. Typographic Baseline Alignment
			if feature_card("Typographic Baseline Alignment", "Axis_Alignment.Baseline", p, "c_base", ctx) {
				defer end_feature_card(ctx)
				modes := [4]sati.Axis_Alignment{.Baseline, .Start, .Center, .End}
				if sati.box({
					width = sati.grow(), height = sati.fixed(108), padding = sati.insets(14),
					child_gap = 10, alignment = {.Start, modes[app.baseline_mode]},
					color = p.surface_hi, corner_radius = sati.corners(10),
				}, "stage", ctx) {
					sati.text("128.4", {font = app.font_bold, font_size = 42, color = p.accent}, ctx)
					sati.text("WPM", {font = app.font_bold, font_size = 15, color = p.text_muted}, ctx)
					if sati.box({padding = {left = 8, right = 8, top = 4, bottom = 4}, color = p.accent_soft, corner_radius = sati.corners(999)}, "bpill", ctx) {
						sati.text("PEAK", {font = app.font_bold, font_size = 10, color = p.accent}, ctx)
					}
					sati.text("gjpqy", {font = app.font_reg, font_size = 24, color = sati.color_hex(0xD2A8FF)}, ctx)
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "bmodes", ctx) {
					for nm, i in ([4]string{".Baseline", ".Start", ".Center", ".End"}) {
						if pill_btn(nm, app.baseline_mode == i, p, sati.id("bm", u64(i)), ctx) {app.baseline_mode = i}
					}
				}
				sati.text("Compare .Baseline against .Start / .Center / .End on mixed font sizes + pills.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
			}

			// 7. Floating Attachment
			if feature_card("Floating Attachment (Anchor, Offset & Flip)", "Floating_Config", p, "c_float", ctx) {
				defer end_feature_card(ctx)
				t_al := [4]sati.Alignment{{.Center, .End}, {.Center, .Start}, {.End, .Center}, {.Start, .Center}}
				s_al := [4]sati.Alignment{{.Center, .Start}, {.Center, .End}, {.Start, .Center}, {.End, .Center}}
				if sati.box({width = sati.grow(), height = sati.fixed(96), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({width = sati.fit(), height = sati.fit()}, "anchor_wrap", ctx) {
						if pill_btn(app.float_visible ? "Hide Popover" : "Show Popover", app.float_visible, p, "fbtn", ctx) {
							app.float_visible = !app.float_visible
						}
						if app.float_visible {
							if sati.rich_box({
								width = sati.fixed(164), height = sati.fit(), padding = sati.insets(8),
								color = p.surface, corner_radius = sati.corners(10),
								border = {sati.Border{width = sati.insets(1), color = p.accent}},
								shadow = {sati.Shadow{color = {0, 0, 0, 0.45}, offset = {0, 6}, blur = 14}},
								floating = {
									anchor = .Parent, target_alignment = t_al[app.float_side], self_alignment = s_al[app.float_side],
									offset = {app.float_off_x, app.float_off_y}, z_index = 40, clamp_to_viewport = true, flip_on_overflow = true,
								},
							}, "ftip", ctx) {
								sati.text("Anchored floating box!", {font = app.font_bold, font_size = 11, color = p.text}, ctx)
							}
						}
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "fsides", ctx) {
					for nm, i in ([4]string{"Below", "Above", "Right", "Left"}) {
						if pill_btn(nm, app.float_side == i, p, sati.id("fs", u64(i)), ctx) {app.float_side = i}
					}
				}
				ctrl_slider("Offset X", &app.float_off_x, -40, 40, "%.0fpx", p, "fox", ctx)
				ctrl_slider("Offset Y", &app.float_off_y, -40, 40, "%.0fpx", p, "foy", ctx)
			}

			// 8. Scroll, Clip & Scrollbar
			if feature_card("Scroll, Clip & Scrollbar", "scroll + clip", p, "c_scroll", ctx) {
				defer end_feature_card(ctx)
				scroll_pos: f32 = 0
				if sati.box({width = sati.grow(), height = sati.fixed(116), color = p.surface_hi, corner_radius = sati.corners(10), padding = sati.insets(6)}, "swrap", ctx) {
					if sati.box({
						layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(),
						child_gap = 4, scroll = {vertical = true}, clip = {vertical = app.scroll_clip},
					}, "mini_scroll", ctx) {
						scroll_pos = sati.get_scroll_info({}, ctx).offset.y
						for i in 0 ..< 16 {
							if sati.box({width = sati.grow(), height = sati.fixed(24), padding = {left = 10}, alignment = {.Start, .Center}, color = p.surface, corner_radius = sati.corners(6)}, sati.id("si", u64(i)), ctx) {
								sati.text(fmt.tprintf("Row #%d", i + 1), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
							}
						}
					}
					sati.scrollbar("mini_scroll", .Vertical, {thickness = 8, thumb_inset = 2, color_thumb = p.border, color_thumb_hovered = p.accent}, "mini_sb", ctx)
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6, alignment = {.Start, .Center}}, "sctrl", ctx) {
					if pill_btn("Top", false, p, "st", ctx) {sati.set_scroll_offset({0, 0}, sati.child_id("swrap", "mini_scroll", ctx = ctx), ctx)}
					if pill_btn("Mid", false, p, "sm", ctx) {sati.set_scroll_offset({0, 180}, sati.child_id("swrap", "mini_scroll", ctx = ctx), ctx)}
					if pill_btn("End", false, p, "se", ctx) {sati.set_scroll_offset({0, 9999}, sati.child_id("swrap", "mini_scroll", ctx = ctx), ctx)}
					if pill_btn(app.scroll_clip ? "Clip: ON" : "Clip: OFF", app.scroll_clip, p, "sclip", ctx) {app.scroll_clip = !app.scroll_clip}
					sati.text(fmt.tprintf("y=%.0f", scroll_pos), {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
				}
			}
		}
	}

	// =========================================================================
	// SECTION 3: STYLING (MULTI-BORDER, SHADOWS, GRADIENTS)
	// =========================================================================
	if show_section(.Styling) {
		section_header("03", "Styling: Multi-Border, Shadows & Gradients", "Stacked borders, drop/inset shadows, and multi-stop gradients", p, "sh_sty", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_sty", ctx) {
			// 9. Multi-Border
			if feature_card("Multi-Border (Count, Width & Per-Side)", "Rich_Box_Config.border", p, "c_mb", ctx) {
				defer end_feature_card(ctx)
				ins := sati.Insets{
					left   = app.mb_sides[0] ? app.mb_width : 0,
					top    = app.mb_sides[1] ? app.mb_width : 0,
					right  = app.mb_sides[2] ? app.mb_width : 0,
					bottom = app.mb_sides[3] ? app.mb_width : 0,
				}
				b_cols := [4]sati.RGBA{sati.color_hex(0xFF6B6B), sati.color_hex(0xFFD166), sati.color_hex(0x06D6A0), sati.color_hex(0x58A6FF)}
				borders: [4]sati.Border
				for i in 0 ..< 4 {
					borders[i] = {width = ins, color = b_cols[i], inset = f32(i) * (app.mb_width + 2)}
				}
				if sati.box({width = sati.grow(), height = sati.fixed(102), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(190), height = sati.fixed(78), alignment = {.Center, .Center},
						color = p.surface, corner_radius = sati.corners(14), border = borders[:clamp(app.mb_count, 1, 4)],
					}, "mb_demo", ctx) {
						sati.text(fmt.tprintf("%d Borders", app.mb_count), {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6, alignment = {.Start, .Center}}, "mbc", ctx) {
					for n in 1 ..< 5 {
						if pill_btn(fmt.tprintf("%d", n), app.mb_count == n, p, sati.id("mbn", u64(n)), ctx) {app.mb_count = n}
					}
					for sn, i in ([4]string{"L", "T", "R", "B"}) {
						if pill_btn(sn, app.mb_sides[i], p, sati.id("mbs", u64(i)), ctx) {app.mb_sides[i] = !app.mb_sides[i]}
					}
				}
				ctrl_slider("Width", &app.mb_width, 1, 6, "%.0fpx", p, "mbw", ctx)
			}

			// 10. Shadows
			if feature_card("Shadows (Drop, Inset & Multi-Shadow)", "Rich_Box_Config.shadow", p, "c_sh", ctx) {
				defer end_feature_card(ctx)
				shs := [3]sati.Shadow{
					{color = sati.color_hex(0x000000, 0.55), offset = {app.sh_off_x, app.sh_off_y}, blur = app.sh_blur, spread = app.sh_spread, inset = app.sh_inset},
					{color = sati.color_hex(0x58A6FF, 0.45), offset = {-app.sh_off_x, -app.sh_off_y}, blur = app.sh_blur * 0.8, spread = app.sh_spread, inset = app.sh_inset},
					{color = sati.color_hex(0xF72585, 0.35), offset = {0, app.sh_off_y * 1.4}, blur = app.sh_blur * 1.3, spread = app.sh_spread, inset = app.sh_inset},
				}
				if sati.box({width = sati.grow(), height = sati.fixed(102), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(160), height = sati.fixed(58), alignment = {.Center, .Center},
						color = p.surface, corner_radius = sati.corners(14), shadow = shs[:clamp(app.sh_count, 1, 3)],
					}, "sh_demo", ctx) {
						sati.text(app.sh_inset ? "Inset Shadow" : "Drop Shadow", {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "shc", ctx) {
					if pill_btn(app.sh_inset ? "Inset" : "Drop", app.sh_inset, p, "shin", ctx) {app.sh_inset = !app.sh_inset}
					for n in 1 ..< 4 {
						if pill_btn(fmt.tprintf("%dx", n), app.sh_count == n, p, sati.id("shn", u64(n)), ctx) {app.sh_count = n}
					}
				}
				ctrl_slider("Blur", &app.sh_blur, 0, 36, "%.0fpx", p, "shb", ctx)
				ctrl_slider("Offset Y", &app.sh_off_y, -16, 20, "%.0fpx", p, "shy", ctx)
			}

			// 11. Gradients
			if feature_card("Gradients (Angle, Stops & Midpoint)", "sati.linear_gradient", p, "c_grad", ctx) {
				defer end_feature_card(ctx)
				pal := [3][3]sati.RGBA{
					{sati.color_hex(0xFF477E), sati.color_hex(0xFFD166), sati.color_hex(0x06D6A0)},
					{sati.color_hex(0x3A86FF), sati.color_hex(0x8338EC), sati.color_hex(0xFF006E)},
					{sati.color_hex(0xF77F00), sati.color_hex(0xFCBF49), sati.color_hex(0x003049)},
				}
				c := pal[app.grad_preset]
				grad: sati.Color
				if app.grad_three {
					grad = sati.linear_gradient(app.grad_angle, sati.Gradient_Stop{color = c[0], offset = 0}, sati.Gradient_Stop{color = c[1], offset = app.grad_mid}, sati.Gradient_Stop{color = c[2], offset = 1})
				} else {
					grad = sati.linear_gradient(app.grad_angle, sati.Gradient_Stop{color = c[0], offset = 0}, sati.Gradient_Stop{color = c[2], offset = 1})
				}
				if sati.box({width = sati.grow(), height = sati.fixed(92), color = grad, corner_radius = sati.corners(12), alignment = {.Center, .Center}}, "stage", ctx) {
					sati.text(fmt.tprintf("%.0f deg  •  %d stops", app.grad_angle, app.grad_three ? 3 : 2), {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "gpre", ctx) {
					for nm, i in ([3]string{"Sunset", "Neon", "Ocean"}) {
						if pill_btn(nm, app.grad_preset == i, p, sati.id("gp", u64(i)), ctx) {app.grad_preset = i}
					}
					if pill_btn(app.grad_three ? "3 Stops" : "2 Stops", app.grad_three, p, "g3", ctx) {app.grad_three = !app.grad_three}
				}
				ctrl_slider("Angle", &app.grad_angle, 0, 360, "%.0f°", p, "ga", ctx)
				if app.grad_three {ctrl_slider("Midpoint", &app.grad_mid, 0.05, 0.95, "%.2f", p, "gm", ctx)}
			}
		}
	}

	// =========================================================================
	// SECTION 4: COMPOSITING, BLUR & COLOR FX
	// =========================================================================
	if show_section(.FX_Blur) {
		section_header("04", "Compositing, Blur & Color FX", "Atomic opacity, layer blur, backdrop blur, blend modes, color filters & alpha masks", p, "sh_fx", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_fx", ctx) {
			// 12. Opacity
			if feature_card("Subtree Atomic Opacity", "Rich_Box_Config.opacity", p, "c_op", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(108), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.fixed(200), height = sati.fixed(70), alignment = {.Center, .Center}, child_gap = 8, color = sati.color_hex(0x3B82F6), corner_radius = sati.corners(12), opacity = app.fx_opacity}, "op_sub", ctx) {
						if sati.box({width = sati.fixed(36), height = sati.fixed(36), color = sati.color_hex(0xFFD166), corner_radius = sati.corners(18)}, "od", ctx) {}
						sati.text("Atomic Layer", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
				ctrl_slider("Opacity", &app.fx_opacity, 0, 1, "%.2f", p, "opsl", ctx)
			}

			// 13. Layer Blur
			if feature_card("Isolated Layer Blur", "Rich_Box_Config.blur", p, "c_lblur", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(108), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xF72585), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4CC9F0), offset = 1})
					if sati.rich_box({width = sati.fixed(190), height = sati.fixed(66), alignment = {.Center, .Center}, color = g, corner_radius = sati.corners(14), blur = app.fx_layer_blur}, "lb_sub", ctx) {
						sati.text("Blurred Subtree", {font = app.font_bold, font_size = 14, color = {1, 1, 1, 1}}, ctx)
					}
				}
				ctrl_slider("Radius", &app.fx_layer_blur, 0, 20, "%.1fpx", p, "lbsl", ctx)
			}

			// 14. Backdrop Blur
			if feature_card("Frosted Glass (Backdrop Blur)", "Rich_Box_Config.backdrop_blur", p, "c_bblur", ctx) {
				defer end_feature_card(ctx)
				bg := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF477E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFD166), offset = 0.5}, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(108), color = bg, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					sati.draw_circle({70, 44}, 36, sati.color_hex(0x3A86FF), ctx = ctx)
					sati.draw_circle({240, 74}, 40, sati.color_hex(0x8338EC), ctx = ctx)
					if sati.rich_box({
						width = sati.fixed(210), height = sati.fixed(68), alignment = {.Center, .Center},
						color = sati.RGBA{1, 1, 1, app.fx_btint}, corner_radius = sati.corners(12),
						border = {sati.Border{width = sati.insets(1), color = {1, 1, 1, 0.45}}}, backdrop_blur = app.fx_bblur,
					}, "glass", ctx) {
						sati.text(fmt.tprintf("blur=%.0fpx", app.fx_bblur), {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
				ctrl_slider("Blur", &app.fx_bblur, 0, 28, "%.0fpx", p, "bbsl", ctx)
				ctrl_slider("Tint Alpha", &app.fx_btint, 0, 0.7, "%.2f", p, "btsl", ctx)
			}

			// 15. Blend Modes
			if feature_card("Compositing Blend Modes (All 9)", "Rich_Box_Config.blend_mode", p, "c_blend", ctx) {
				defer end_feature_card(ctx)
				modes := [?]struct{n: string, m: sati.Blend_Mode}{
					{"Normal", .Normal}, {"Multiply", .Multiply}, {"Screen", .Screen}, {"Overlay", .Overlay},
					{"Darken", .Darken}, {"Lighten", .Lighten}, {"Diff", .Difference}, {"DstIn", .Destination_In}, {"DstOut", .Destination_Out},
				}
				bg := sati.linear_gradient(90, sati.Gradient_Stop{color = sati.color_hex(0xEF476F), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(82), color = bg, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(170), height = sati.fixed(54), alignment = {.Center, .Center},
						color = sati.RGBA{0.98, 0.80, 0.22, app.blend_alpha}, corner_radius = sati.corners(10),
						blend_mode = modes[app.blend_idx].m,
					}, "bmbox", ctx) {
						sati.text(modes[app.blend_idx].n, {font = app.font_bold, font_size = 13, color = {0.1, 0.1, 0.1, 1}}, ctx)
					}
				}
				if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "bmbtns", ctx) {
					for it, i in modes {
						if pill_btn(it.n, app.blend_idx == i, p, sati.id("bmb", u64(i)), ctx) {app.blend_idx = i}
					}
				}
				ctrl_slider("FG Alpha", &app.blend_alpha, 0.1, 1.0, "%.2f", p, "bma", ctx)
			}

			// 16. Color Filters
			if feature_card("CSS Color Filter Matrix (Live Sliders)", "Rich_Box_Config.color_filter", p, "c_cf", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xE63946), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xF4A261), offset = 0.5}, sati.Gradient_Stop{color = sati.color_hex(0x2A9D8F), offset = 1})
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(64), alignment = {.Center, .Center},
					color = g, corner_radius = sati.corners(10),
					color_filter = {
						brightness = app.cf_bright, contrast = app.cf_contrast, saturation = app.cf_sat,
						grayscale = app.cf_gray, sepia = app.cf_sepia, invert = app.cf_invert, hue_rotate = app.cf_hue,
					},
				}, "stage", ctx) {
					sati.text("Live 3x4 Affine RGB Color Matrix", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
				}
				ctrl_slider("Bright", &app.cf_bright, 0.2, 2.0, "%.2f", p, "cfb", ctx)
				ctrl_slider("Contrast", &app.cf_contrast, 0.2, 2.0, "%.2f", p, "cfc", ctx)
				ctrl_slider("Grayscale", &app.cf_gray, 0, 1, "%.2f", p, "cfg", ctx)
				ctrl_slider("Sepia", &app.cf_sepia, 0, 1, "%.2f", p, "cfsp", ctx)
				ctrl_slider("Invert", &app.cf_invert, 0, 1, "%.2f", p, "cfi", ctx)
				ctrl_slider("Hue Deg", &app.cf_hue, 0, 360, "%.0f°", p, "cfh", ctx)
				if pill_btn("Reset Filter", false, p, "cfrst", ctx) {
					app.cf_bright = 1; app.cf_contrast = 1; app.cf_sat = 1; app.cf_gray = 0; app.cf_sepia = 0; app.cf_invert = 0; app.cf_hue = 0
				}
			}

			// 17. Gradient Alpha Mask
			if feature_card("Gradient Alpha Mask", "Rich_Box_Config.mask_gradient", p, "c_mask", ctx) {
				defer end_feature_card(ctx)
				angles := [3]f32{90, 180, 135}
				g := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0x3A86FF), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFF006E), offset = 1})
				mask := sati.linear_gradient(angles[app.mask_dir], sati.Gradient_Stop{color = {1, 1, 1, 1}, offset = 0}, sati.Gradient_Stop{color = {1, 1, 1, 0}, offset = app.mask_mid})
				if sati.box({width = sati.grow(), height = sati.fixed(102), padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, color = g, corner_radius = sati.corners(10), mask_gradient = mask}, "mkbox", ctx) {
						sati.text("Faded by mask_gradient", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "mdirs", ctx) {
					for nm, i in ([3]string{"Left -> Right", "Top -> Bottom", "Diagonal"}) {
						if pill_btn(nm, app.mask_dir == i, p, sati.id("md", u64(i)), ctx) {app.mask_dir = i}
					}
				}
				ctrl_slider("Fade End", &app.mask_mid, 0.25, 1.0, "%.2f", p, "mksl", ctx)
			}
		}
	}

	// =========================================================================
	// SECTION 5: VECTOR PATHS, SDF SHAPES & CLIP PATH
	// =========================================================================
	if show_section(.Vector_SDF) {
		section_header("05", "Vector Paths, SDF Shapes & Clip Path", "Path_2D fills & strokes, arbitrary clip_path, SDF primitives & GPU CSG", p, "sh_vec", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_vec", ctx) {
			// 18. Path_2D Fill
			if feature_card("Path_2D Fill (Winding Rules & Gradient)", "sati.draw_path_fill", p, "c_pfill", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(114), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					col: sati.Color = app.pf_gradient ? sati.Color(sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xF72585), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4CC9F0), offset = 1})) : sati.Color(sati.color_hex(0x58A6FF))
					rule: sati.Path_Fill_Rule = app.pf_evenodd ? .Even_Odd : .Non_Zero
					verbs: []sati.Path_Verb
					switch app.pf_shape {
					case 0: verbs = app.path_donut.verbs[:]
					case 1: verbs = app.path_ribbon.verbs[:]
					case 2: verbs = app.path_star.verbs[:]
					case:   verbs = app.path_hex.verbs[:]
					}
					sati.draw_path_fill(verbs, col, rule, ctx = ctx)
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "pfs", ctx) {
					for nm, i in ([4]string{"Donut", "Cubic", "Star", "Hex"}) {
						if pill_btn(nm, app.pf_shape == i, p, sati.id("pf", u64(i)), ctx) {app.pf_shape = i}
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "pfr", ctx) {
					if pill_btn(app.pf_evenodd ? "Even_Odd" : "Non_Zero", app.pf_evenodd, p, "pfeo", ctx) {app.pf_evenodd = !app.pf_evenodd}
					if pill_btn(app.pf_gradient ? "Gradient" : "Solid", app.pf_gradient, p, "pfgr", ctx) {app.pf_gradient = !app.pf_gradient}
				}
			}

			// 19. Path_2D Stroke
			if feature_card("Path_2D Stroke (Width, Dashes, Caps & Joins)", "sati.draw_path_stroke", p, "c_pstroke", ctx) {
				defer end_feature_card(ctx)
				caps := [3]sati.Path_Line_Cap{.Flat, .Square, .Round}
				joins := [3]sati.Path_Line_Join{.Miter, .Bevel, .Round}
				if sati.box({width = sati.grow(), height = sati.fixed(102), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					sati.draw_path_stroke(app.path_stroke.verbs[:], sati.color_hex(0xFFD166), {
						width = app.ps_width, cap = caps[app.ps_cap], join = joins[app.ps_join],
						dash_len = app.ps_dash, gap_len = app.ps_gap, dash_offset = app.ps_offset,
					}, ctx = ctx)
				}
				ctrl_slider("Width", &app.ps_width, 1, 16, "%.0fpx", p, "psw", ctx)
				ctrl_slider("Dash", &app.ps_dash, 0, 30, "%.0fpx", p, "psd", ctx)
				ctrl_slider("Gap", &app.ps_gap, 0, 24, "%.0fpx", p, "psg", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "pscap", ctx) {
					for nm, i in ([3]string{"Flat", "Square", "Round"}) {
						if pill_btn(nm, app.ps_cap == i, p, sati.id("pc", u64(i)), ctx) {app.ps_cap = i}
					}
				}
			}

			// 20. Arbitrary clip_path
			if feature_card("Arbitrary Vector clip_path", "Rich_Box_Config.clip_path", p, "c_clip", ctx) {
				defer end_feature_card(ctx)
				verbs: []sati.Path_Verb
				rule: sati.Path_Fill_Rule = .Non_Zero
				switch app.cp_shape {
				case 0: verbs = app.path_star.verbs[:]
				case 1: verbs = app.path_donut.verbs[:]; rule = .Even_Odd
				case 2: verbs = app.path_hex.verbs[:]
				case:   verbs = app.path_ribbon.verbs[:]
				}
				if sati.box({width = sati.grow(), height = sati.fixed(120), color = p.surface_hi, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					g := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF595E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFCA3A), offset = 1})
					if sati.rich_box({
						width = sati.fixed(140), height = sati.fixed(112), alignment = {.Center, .Center},
						color = g, clip_path = verbs, clip_path_rule = rule,
					}, "cpbox", ctx) {
						sati.text("CLIPPED", {font = app.font_bold, font_size = 15, color = {0.08, 0.08, 0.08, 1}}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "cps", ctx) {
					for nm, i in ([4]string{"5-Star", "Donut Hole", "Hexagon", "Ribbon"}) {
						if pill_btn(nm, app.cp_shape == i, p, sati.id("cps", u64(i)), ctx) {app.cp_shape = i}
					}
				}
			}

			// 21. SDF Primitives
			if feature_card("SDF Primitives (Circle, Ring, Diamond, Arc)", "draw_circle/ring/arc", p, "c_sdf", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(102), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					sati.draw_circle({52, 52}, app.sdf_radius, sati.color_hex(0xFF6B6B), ctx = ctx)
					sati.draw_ring({126, 52}, app.sdf_radius, sati.color_hex(0x06D6A0), thickness = app.sdf_thick, ctx = ctx)
					sati.draw_diamond({200, 52}, {app.sdf_radius, app.sdf_radius * 0.85}, sati.color_hex(0xFFD166), corner_radius = 4, ctx = ctx)
					sati.draw_arc({276, 52}, app.sdf_radius, 0, app.sdf_sweep, sati.color_hex(0x58A6FF), thickness = app.sdf_thick, ctx = ctx)
				}
				ctrl_slider("Radius", &app.sdf_radius, 12, 38, "%.0fpx", p, "sr", ctx)
				ctrl_slider("Thick", &app.sdf_thick, 2, 14, "%.0fpx", p, "st", ctx)
				ctrl_slider("Arc Sweep", &app.sdf_sweep, 0.5, 6.28, "%.2fr", p, "ss", ctx)
			}

			// 22. SDF Shape Group (GPU CSG)
			if feature_card("SDF Shape Group (GPU CSG Boolean + Glow)", "sati.shape_group", p, "c_csg", ctx) {
				defer end_feature_card(ctx)
				ops := [5]sati.Shape_Combine_Op{.Union, .Subtract, .Intersect, .Smooth_Union, .Smooth_Subtract}
				if sati.box({width = sati.grow(), height = sati.fixed(102), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.shape_group({
						fill       = sati.color_hex(0x58A6FF),
						outline    = {color = {1, 1, 1, 0.9}, width = 2},
						outer_glow = {color = sati.color_hex(0x58A6FF, 0.5), radius = app.csg_glow},
					}, ctx = ctx) {
						sati.draw_circle({125, 52}, 32, {1, 1, 1, 1}, ctx = ctx, op = .Union)
						sati.draw_circle({172, 52}, 32, {1, 1, 1, 1}, ctx = ctx, op = ops[app.csg_op], smooth_radius = app.csg_smooth)
					}
				}
				if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "csgo", ctx) {
					for nm, i in ([5]string{"Union", "Sub", "Inter", "SmUnion", "SmSub"}) {
						if pill_btn(nm, app.csg_op == i, p, sati.id("co", u64(i)), ctx) {app.csg_op = i}
					}
				}
				ctrl_slider("Smooth K", &app.csg_smooth, 0, 32, "%.0fpx", p, "csk", ctx)
				ctrl_slider("Glow", &app.csg_glow, 0, 24, "%.0fpx", p, "csg", ctx)
			}
		}
	}

	// =========================================================================
	// SECTION 6: 2D & 3D TRANSFORMS
	// =========================================================================
	if show_section(.Transforms) {
		section_header("06", "2D & 3D Projective Transforms", "Visual-only affine 2D & 3x3 homography 3D transforms with Jacobian AA", p, "sh_xf", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_xf", ctx) {
			// 23. 2D Transform
			if feature_card("2D Transform (Translate, Scale, Rotate, Skew)", "Transform_2D", p, "c_2d", ctx) {
				defer end_feature_card(ctx)
				origins := [3][2]f32{{0.5, 0.5}, {0, 0}, {1, 1}}
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(100), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(126), height = sati.fixed(58), alignment = {.Center, .Center},
						color = g, corner_radius = sati.corners(12),
						transform = {translate = {app.t2_tx, 0}, scale = {app.t2_scale, app.t2_scale}, rotate = app.t2_rot, skew = {app.t2_skew, 0}, origin = origins[app.t2_origin]},
					}, "t2box", ctx) {
						sati.text("2D Matrix", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
				ctrl_slider("Translate", &app.t2_tx, -60, 60, "%.0fpx", p, "t2x", ctx)
				ctrl_slider("Scale", &app.t2_scale, 0.4, 1.5, "%.2fx", p, "t2s", ctx)
				ctrl_slider("Rotate", &app.t2_rot, -1.5, 1.5, "%.2fr", p, "t2r", ctx)
				ctrl_slider("Skew X", &app.t2_skew, -0.6, 0.6, "%.2fr", p, "t2k", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "t2o", ctx) {
					for nm, i in ([3]string{"Center", "Top-Left", "Bot-Right"}) {
						if pill_btn(nm, app.t2_origin == i, p, sati.id("t2o", u64(i)), ctx) {app.t2_origin = i}
					}
					if pill_btn("Reset", false, p, "t2rst", ctx) {app.t2_tx = 0; app.t2_scale = 1; app.t2_rot = 0; app.t2_skew = 0}
				}
			}

			// 24. 3D Perspective Transform
			if feature_card("3D Perspective Homography (Rotate X/Y/Z)", "Transform_3D", p, "c_3d", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xFF4D6D), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4361EE), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(112), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						layout_direction = .TopToBottom, width = sati.fixed(140), height = sati.fixed(82),
						alignment = {.Center, .Center}, child_gap = 3, color = g, corner_radius = sati.corners(14),
						border = {sati.Border{width = sati.insets(2), color = {1, 1, 1, 0.45}}},
						transform = {rotate_x = app.t3_rx, rotate_y = app.t3_ry, rotate = app.t3_rz, perspective = app.t3_persp},
					}, "card3d", ctx) {
						sati.text("3D CARD", {font = app.font_bold, font_size = 15, color = {1, 1, 1, 1}}, ctx)
						sati.text(fmt.tprintf("d=%.0fpx", app.t3_persp), {font = app.font_mono, font_size = 10, color = {1, 1, 1, 0.85}}, ctx)
					}
				}
				ctrl_slider("Rotate X", &app.t3_rx, -0.9, 0.9, "%.2fr", p, "t3x", ctx)
				ctrl_slider("Rotate Y", &app.t3_ry, -0.9, 0.9, "%.2fr", p, "t3y", ctx)
				ctrl_slider("Rotate Z", &app.t3_rz, -0.8, 0.8, "%.2fr", p, "t3z", ctx)
				ctrl_slider("Persp", &app.t3_persp, 220, 1200, "%.0f", p, "t3p", ctx)
				if pill_btn("Reset 3D", false, p, "t3rst", ctx) {app.t3_rx = 0; app.t3_ry = 0; app.t3_rz = 0; app.t3_persp = 480}
			}
		}
	}

	// =========================================================================
	// SECTION 7: ANIMATIONS & MOTION
	// =========================================================================
	if show_section(.Animation) {
		section_header("07", "Animations & Motion", "Spring physics, Cubic Bezier easing curves & multi-stop keyframes", p, "sh_anim", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_anim", ctx) {
			// 25. Spring Physics
			if feature_card("Spring Physics (Duration & Bounce)", "animate_spring_f32", p, "c_sp", ctx) {
				defer end_feature_card(ctx)
				v := sati.animate_spring_f32("demo_sp", app.sp_on ? 1.0 : 0.0, {duration = app.sp_dur, bounce = app.sp_bounce}, ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(42), padding = sati.insets(5), color = p.surface_hi, corner_radius = sati.corners(21)}, "tr", ctx) {
					if sati.rich_box({width = sati.fixed(52), height = sati.grow(), color = p.accent, corner_radius = sati.corners(16), transform = {translate = {v * 200, 0}}}, "dot", ctx) {}
				}
				if pill_btn(app.sp_on ? "Spring -> Left" : "Spring -> Right", app.sp_on, p, "spbtn", ctx) {app.sp_on = !app.sp_on}
				ctrl_slider("Duration", &app.sp_dur, 0.15, 1.2, "%.2fs", p, "spst", ctx)
				ctrl_slider("Bounce", &app.sp_bounce, 0.0, 0.65, "%.2f", p, "spdp", ctx)
			}

			// 26. Cubic Bezier Easing
			if feature_card("Cubic Bezier Easing Curves", "animate_eased", p, "c_ez", ctx) {
				defer end_feature_card(ctx)
				eases := [6]struct{n: string, e: sati.Easing}{
					{"Linear", .Linear}, {"InOut", .Ease_In_Out}, {"Standard", .Standard},
					{"EmphDecel", .Emphasized_Decelerate}, {"Back_Out", .Back_Out}, {"Bounce", .Bounce_Out},
				}
				v := sati.animate_eased("demo_ez", app.ez_on ? 1.0 : 0.0, app.ez_dur, eases[app.ez_kind].e, ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(42), padding = sati.insets(5), color = p.surface_hi, corner_radius = sati.corners(21)}, "tr", ctx) {
					if sati.rich_box({width = sati.fixed(52), height = sati.grow(), color = sati.color_hex(0xD2A8FF), corner_radius = sati.corners(16), transform = {translate = {v * 200, 0}}}, "dot", ctx) {}
				}
				if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5}, "ezb", ctx) {
					if pill_btn("Trigger", app.ez_on, p, "ezgo", ctx) {app.ez_on = !app.ez_on}
					for it, i in eases {
						if pill_btn(it.n, app.ez_kind == i, p, sati.id("ez", u64(i)), ctx) {app.ez_kind = i}
					}
				}
				ctrl_slider("Duration", &app.ez_dur, 120, 1200, "%.0fms", p, "ezd", ctx)
			}

			// 27. Keyframe Animation
			if feature_card("Keyframe Animation (Once / Loop / Ping-Pong)", "animate_keyframes", p, "c_kf", ctx) {
				defer end_feature_card(ctx)
				modes := [3]sati.Keyframe_Mode{.Once, .Loop, .Ping_Pong}
				kfs := [3]sati.Keyframe{
					{time = 0.0, value = 0.78, easing = .Ease_In_Out},
					{time = 0.5, value = 1.22, easing = .Ease_In_Out},
					{time = 1.0, value = 0.78, easing = .Ease_In_Out},
				}
				vp := sati.get_viewport_size(ctx)
				kf_vis := true
				if b, ok := sati.previous_bounds({}, ctx); ok {
					kf_vis = b.y + b.height >= 0 && b.y <= vp.y
				}
				sc := sati.animate_keyframes("demo_kf", kfs[:], app.kf_dur, modes[app.kf_mode], app.kf_playing && kf_vis, ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(96), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.fixed(68), height = sati.fixed(68), alignment = {.Center, .Center}, color = sati.color_hex(0x7EE787), corner_radius = sati.corners(34), transform = {scale = {sc, sc}}}, "kfd", ctx) {
						sati.text(fmt.tprintf("%.2fx", sc), {font = app.font_bold, font_size = 12, color = {0.06, 0.08, 0.06, 1}}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "kfc", ctx) {
					if pill_btn(app.kf_playing ? "Pause" : "Play", app.kf_playing, p, "kfp", ctx) {app.kf_playing = !app.kf_playing}
					for nm, i in ([3]string{"Once", "Loop", "Ping_Pong"}) {
						if pill_btn(nm, app.kf_mode == i, p, sati.id("kfm", u64(i)), ctx) {app.kf_mode = i}
					}
				}
				ctrl_slider("Duration", &app.kf_dur, 0.4, 4.0, "%.1fs", p, "kfdur", ctx)
			}
		}
	}

	// =========================================================================
	// SECTION 8: CANVAS, IMAGES & GPU HOOK
	// =========================================================================
	if show_section(.Canvas_GPU) {
		section_header("08", "Canvas, Streaming Pixels & Vulkan GPU Hook", "In-place RGBA streaming textures & zero-copy external vk.ImageView", p, "sh_can", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_can", ctx) {
			// 28. Streaming Pixel Canvas
			if feature_card("Streaming RGBA Canvas (Zero-Realloc)", "update_image_rgba", p, "c_canvas", ctx) {
				defer end_feature_card(ctx)
				if app.canvas_playing && app.canvas_img != sati.INVALID_IMAGE_HANDLE {
					vp := sati.get_viewport_size(ctx)
					if b, ok := sati.previous_bounds({}, ctx); !ok || (b.y + b.height >= 0 && b.y <= vp.y) {
						app.canvas_phase += max(sati.get_frame_dt(ctx), f32(0.016)) * app.canvas_speed
						update_canvas_pixels(app.canvas_phase)
						_ = sati.update_image_rgba(app.canvas_img, app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
					}
				}
				if sati.rich_box({width = sati.grow(), height = sati.fixed(108), corner_radius = sati.corners(10), image = app.canvas_img, image_fit = .Cover}, "plasma", ctx) {}
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "cc", ctx) {
					if pill_btn(app.canvas_playing ? "Pause" : "Play", app.canvas_playing, p, "cp", ctx) {app.canvas_playing = !app.canvas_playing}
					for nm, i in ([3]string{"Plasma", "Checker", "Wave"}) {
						if pill_btn(nm, app.canvas_pattern == i, p, sati.id("cpat", u64(i)), ctx) {
							app.canvas_pattern = i
							update_canvas_pixels(app.canvas_phase)
							_ = sati.update_image_rgba(app.canvas_img, app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
						}
					}
				}
				ctrl_slider("Speed", &app.canvas_speed, 0.2, 6.0, "%.1fx", p, "csp", ctx)
			}

			// 29. Vulkan GPU Hook
			if feature_card("Custom Vulkan GPU Hook (Zero-Copy)", "get_vulkan_context", p, "c_vk", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "vki", ctx) {
					vk_ctx, has_vk := sati.get_vulkan_context(ctx)
					if has_vk {
						sati.text("Vulkan Device Hook: ACTIVE", {font = app.font_bold, font_size = 13, color = sati.color_hex(0x7EE787)}, ctx)
						sati.text(fmt.tprintf("vk.Device: %p", vk_ctx.device), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
						sati.text(fmt.tprintf("Queue Family: %d  |  Discrete: %v", vk_ctx.queue_family_index, vk_ctx.is_discrete), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
					} else {
						sati.text("Vulkan Device Hook: CPU / Headless Mode", {font = app.font_bold, font_size = 13, color = p.accent}, ctx)
						sati.text("Run interactively on iGPU/dGPU to inspect live vk.Device handles.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
					}
					sati.text("register_vulkan_image(view, w, h) -> rich_box({image = h})", {font = app.font_mono, font_size = 10, color = p.text_muted}, ctx)
				}
			}
		}
	}

	// =========================================================================
	// SECTION 9: TEXT, RICH TEXT & SELECTION
	// =========================================================================
	if show_section(.Text_Rich) {
		section_header("09", "Text, Rich Text & Selection", "HarfBuzz/FreeType/DirectWrite shaping, rich spans & cross-element selection", p, "sh_txt", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_txt", ctx) {
			// 30. Text & Typography
			if feature_card("Text & Typography (Size, Font, Align, Wrap)", "sati.text", p, "c_txt", ctx) {
				defer end_feature_card(ctx)
				fonts := [3]sati.Font{app.font_reg, app.font_bold, app.font_mono}
				aligns := [3]sati.Text_Alignment{.Left, .Center, .Right}
				if sati.box({width = sati.grow(), height = sati.fixed(92), padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10), clip = {horizontal = true, vertical = true}}, "stage", ctx) {
					sati.text("The quick brown fox jumps over the lazy dog 0123456789.", {
						font = fonts[app.txt_font_idx], font_size = u16(app.txt_size), color = p.text,
						alignment = aligns[app.txt_align], wrap_mode = app.txt_wrap ? .Words : .None,
					}, ctx)
				}
				ctrl_slider("Size", &app.txt_size, 10, 32, "%.0fpx", p, "ts", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "tf", ctx) {
					for nm, i in ([3]string{"Sans", "Bold", "Mono"}) {
						if pill_btn(nm, app.txt_font_idx == i, p, sati.id("tf", u64(i)), ctx) {app.txt_font_idx = i}
					}
					for nm, i in ([3]string{"L", "C", "R"}) {
						if pill_btn(nm, app.txt_align == i, p, sati.id("ta", u64(i)), ctx) {app.txt_align = i}
					}
					if pill_btn(app.txt_wrap ? "Wrap" : "NoWrap", app.txt_wrap, p, "tw", ctx) {app.txt_wrap = !app.txt_wrap}
				}
			}

			// 31. Rich_Text + selection_scope
			if feature_card("Rich_Text & Cross-Element Selection", "selection_scope", p, "c_rich", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(108), padding = sati.insets(10), child_gap = 4, color = p.surface_hi, corner_radius = sati.corners(10)}, "doc_box", ctx) {
					if sati.selection_scope({}, ctx) {
						_ = sati.selectable_text("package main // colored rich spans", {
							text = {font = app.font_mono, font_size = 13, color = p.text},
							width = sati.grow(), height = sati.fixed(28), multiline = true, wrap_words = true, rich = &app.rich_doc,
						}, "sel_1", ctx)
						_ = sati.selectable_text("Drag-select straight across both blocks and press Ctrl+C!", {
							text = {font = app.font_reg, font_size = 12, color = p.text_muted},
							width = sati.grow(), height = sati.fixed(44), multiline = true, wrap_words = true,
						}, "sel_2", ctx)
					}
				}
				if pill_btn(app.rich_colored ? "Rich Spans: ON" : "Rich Spans: OFF", app.rich_colored, p, "rc_btn", ctx) {
					app.rich_colored = !app.rich_colored
					rebuild_rich_doc()
				}
			}

			// 32. Text Input
			if feature_card("Text Input, Password & Context Menu", "sati.text_input", p, "c_inp", ctx) {
				defer end_feature_card(ctx)
				cfg := sati.DEFAULT_TEXT_INPUT
				cfg.width = sati.grow()
				cfg.height = sati.fixed(38)
				cfg.font = app.font_reg
				cfg.text_color = p.text
				cfg.color = p.surface_hi
				cfg.border = {width = sati.insets(1), color = p.border}
				cfg.read_only = app.inp_readonly
				cfg.password = app.inp_password
				_ = sati.text_input(&app.input_buf, cfg, "demo_ti", ctx)
				if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "ic", ctx) {
					if pill_btn("Read-Only", app.inp_readonly, p, "iro", ctx) {app.inp_readonly = !app.inp_readonly}
					if pill_btn("Password", app.inp_password, p, "ipw", ctx) {app.inp_password = !app.inp_password}
				}
				sati.text("Right-click for context menu, or select text and drag out to another app.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
			}
		}
	}

	// =========================================================================
	// SECTION 10: INPUT & COMPOSITOR DND
	// =========================================================================
	if show_section(.Input_DnD) {
		section_header("10", "Input, Dragging & Compositor DnD", "Pointer, keyboard, touch, gamepad status, 0-lag drag & OS external drag", p, "sh_in", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_in", ctx) {
			// 33. Pointer & Wheel Input
			if feature_card("Pointer, Hover, Press & Wheel Input", "sati.interact", p, "c_ptr", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "pad", ctx) {
					resp := sati.interact({}, {captures_wheel = true}, ctx)
					app.wheel_accum += resp.wheel_delta.y
					mp := sati.get_pointer_position(ctx)
					sati.text(fmt.tprintf("Pointer: (%.0f, %.0f)  |  Wheel: %.1f", mp.x, mp.y, app.wheel_accum), {font = app.font_mono, font_size = 12, color = p.text}, ctx)
					sati.text(fmt.tprintf("hovered=%v  held=%v  focused=%v", resp.hovered, resp.held, resp.focused), {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					sati.text("Hover, click, or scroll wheel inside this box.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 34. Keyboard & Modifiers
			if feature_card("Keyboard & Modifiers Input", "key_pressed / get_modifiers", p, "c_kbd", ctx) {
				defer end_feature_card(ctx)
				mods := sati.get_modifiers(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 8, color = p.surface_hi, corner_radius = sati.corners(10)}, "kb", ctx) {
					sati.text(app.last_key_str, {font = app.font_mono, font_size = 13, color = p.accent}, ctx)
					if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "mpills", ctx) {
						_ = pill_btn("Shift", .Shift in mods, p, "msh", ctx)
						_ = pill_btn("Ctrl", .Ctrl in mods, p, "mct", ctx)
						_ = pill_btn("Alt", .Alt in mods, p, "mal", ctx)
						_ = pill_btn("Super", .Super in mods, p, "msu", ctx)
					}
					sati.text("Press A/B/C/W/S/Space/Arrows or hold modifiers.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 35. Touch & Gesture Input
			if feature_card("Touch & Gesture Capture", "captures_touch_drag", p, "c_touch", ctx) {
				defer end_feature_card(ctx)
				caps := sati.get_platform_capabilities(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "tp", ctx) {
					resp := sati.interact({}, {captures_touch_drag = true, touch_drag_axis = .Any}, ctx)
					if resp.held {app.touch_delta = resp.pointer_position - resp.press_origin}
					sati.text(fmt.tprintf("Touch Screen Detected: %v", .Touch_Screen in caps), {font = app.font_mono, font_size = 12, color = p.text}, ctx)
					sati.text(fmt.tprintf("Drag Delta: (%.0f, %.0f)  |  LongPress: %v", app.touch_delta.x, app.touch_delta.y, resp.long_pressed), {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					sati.text("Drag or long-press inside this touch-captured surface.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 36. Gamepad / Controller Input
			if feature_card("Gamepad / Controller Input", "External Input Hook", p, "c_pad", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "gp", ctx) {
					sati.text("Native Gamepad API: Not built into Sati core", {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					sati.text("Sati natively handles Pointer, Keyboard, Touch & IME.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
					sati.text("Pair Linux evdev / XInput with sati.request_frame() + set_focus() for controller UI navigation.", {font = app.font_mono, font_size = 10, color = p.accent}, ctx)
				}
			}

			// 37. Zero-Lag In-Window Dragging
			if feature_card("Zero-Lag Dragging (open_box + interact)", "open_box + resp.held", p, "c_drag", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(116), color = p.surface_hi, corner_radius = sati.corners(10), clip = {horizontal = true, vertical = true}}, "drag_arena", ctx) {
					arena_b, _ := sati.previous_bounds({}, ctx)
					if sati.open_box({}, "puck", ctx) {
						defer sati.close_box(ctx)
						resp := sati.interact({}, {captures_touch_drag = true, touch_drag_axis = .Any}, ctx)
						if resp.pressed {
							app.dragging_puck = true
							app.drag_grab = resp.pointer_position - {arena_b.x + app.drag_pos.x, arena_b.y + app.drag_pos.y}
						}
						if resp.held && app.dragging_puck {
							app.drag_pos.x = clamp(resp.pointer_position.x - arena_b.x - app.drag_grab.x, 4, max(arena_b.width - 88, 4))
							app.drag_pos.y = clamp(resp.pointer_position.y - arena_b.y - app.drag_grab.y, 4, max(arena_b.height - 40, 4))
						}
						if !resp.held {app.dragging_puck = false}
						_ = sati.configure_rich_box({
							width = sati.fixed(84), height = sati.fixed(36), alignment = {.Center, .Center},
							color = resp.held ? sati.color_hex(0x7EE787) : p.accent, corner_radius = sati.corners(18),
							floating = {anchor = .Parent, offset = app.drag_pos, inherit_clip = true},
						}, ctx)
						sati.text("Drag me", {font = app.font_bold, font_size = 12, color = p.on_accent}, ctx)
					}
				}
				if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "dinfo", ctx) {
					sati.text(fmt.tprintf("Pos: (%.0f, %.0f)  — 0-frame latency", app.drag_pos.x, app.drag_pos.y), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
					if pill_btn("Reset", false, p, "drst", ctx) {app.drag_pos = {100, 40}}
				}
			}

			// 38. External Drag to Compositor
			if feature_card("Compositor External Drag-and-Drop", "start_external_drag", p, "c_extdnd", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({padding = {left = 14, right = 14, top = 8, bottom = 8}, color = p.accent, corner_radius = sati.corners(10)}, "drag_chip", ctx) {
						chip_id := sati.get_element_id({}, ctx)
						resp := sati.interact({}, {}, ctx)
						if resp.dragging {
							payload := "Dragged directly from Sati Compositor DnD!"
							offers := [1]sati.External_Drag_Offer{{mime_type = "text/plain;charset=utf-8", payload = transmute([]u8)payload}}
							if sati.start_external_drag({offers = offers[:], actions = {.Copy}, icon_element = chip_id}, ctx) {
								app.ext_drag_status = "OS compositor drag started!"
							}
						}
						sati.text("Drag Me Into Another App", {font = app.font_bold, font_size = 12, color = p.on_accent}, ctx)
					}
					sati.text(app.ext_drag_status, {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
				}
			}
		}
	}

	// =========================================================================
	// SECTION 11: CORE WIDGETS
	// =========================================================================
	if show_section(.Widgets) {
		section_header("11", "Core Widgets", "Built-in Sati button, toggle, checkbox, slider & progress bar", p, "sh_wid", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_wid", ctx) {
			// 39. Button
			if feature_card("Button (Clicks, Accent & Disabled)", "sati.button", p, "c_btn", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					bcfg := sati.DEFAULT_BUTTON
					bcfg.disabled = app.btn_disabled
					bcfg.variant = app.btn_accent ? .Primary : .Default
					if sati.button(fmt.tprintf("Clicked %d times", app.btn_clicks), bcfg, "demo_btn", ctx) {
						app.btn_clicks += 1
					}
					if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 6}, "bc", ctx) {
						if pill_btn("Accent", app.btn_accent, p, "ba", ctx) {app.btn_accent = !app.btn_accent}
						if pill_btn("Disabled", app.btn_disabled, p, "bd", ctx) {app.btn_disabled = !app.btn_disabled}
					}
				}
			}

			// 40. Toggle & Checkbox
			if feature_card("Toggle & Checkbox", "sati.toggle / checkbox", p, "c_tog", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					tcfg := sati.DEFAULT_TOGGLE
					tcfg.disabled = app.wid_disabled
					ccfg := sati.DEFAULT_CHECKBOX
					ccfg.disabled = app.wid_disabled
					_ = sati.toggle(app.tog_val ? "Toggle: ON" : "Toggle: OFF", &app.tog_val, tcfg, "tg1", ctx)
					_ = sati.checkbox(app.chk_val ? "Checkbox: Checked" : "Checkbox: Unchecked", &app.chk_val, ccfg, "cb1", ctx)
					if pill_btn("Disabled", app.wid_disabled, p, "wdis", ctx) {app.wid_disabled = !app.wid_disabled}
				}
			}

			// 41. Slider & Progress Bar
			if feature_card("Slider & Progress Bar (Step Modes)", "sati.slider", p, "c_sl", ctx) {
				defer end_feature_card(ctx)
				steps := [3]f32{0, 0.1, 0.25}
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					_ = styled_slider(&app.sl_val, 0, 1, steps[app.sl_step_idx], p, "sl1", ctx)
					if sati.box({width = sati.grow(), height = sati.fixed(10), color = p.surface, corner_radius = sati.corners(5), clip = {horizontal = true}}, "pb_tr", ctx) {
						if sati.box({width = sati.percent(clamp(app.sl_val, 0, 1)), height = sati.grow(), color = p.accent, corner_radius = sati.corners(5)}, "pb_fi", ctx) {}
					}
					if sati.box({width = sati.grow(), height = sati.fit(), alignment = {.Space_Between, .Center}}, "slr", ctx) {
						if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 6}, "sls", ctx) {
							for nm, i in ([3]string{"Smooth", "0.1", "0.25"}) {
								if pill_btn(nm, app.sl_step_idx == i, p, sati.id("ss", u64(i)), ctx) {app.sl_step_idx = i}
							}
						}
						sati.text(fmt.tprintf("%.0f%%", app.sl_val * 100), {font = app.font_mono, font_size = 12, color = p.accent}, ctx)
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 12: MULTI-WINDOW, NATIVE POPUPS & OS PLATFORM
	// =========================================================================
	if show_section(.Platform_OS) {
		section_header("12", "Multi-Window, Native Popups & OS Platform", "Real OS xdg_popup / WS_POPUP, secondary windows & clipboard", p, "sh_os", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 16, cross_gap = 16}, "g_os", ctx) {
			// 42. Native OS Anchored Popup
			if feature_card("Native OS Anchored Popup", "open_anchored_popup_window", p, "c_ospop", ctx) {
				defer end_feature_card(ctx)
				places := [6]struct{n: string, pl: sati.Popup_Placement}{
					{"BelowL", .Below_Start}, {"BelowR", .Below_End}, {"AboveL", .Above_Start},
					{"AboveR", .Above_End}, {"Right", .Right_Start}, {"Left", .Left_Start},
				}
				is_open := app.popup_ctx.internal != nil
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10), padding = sati.insets(10)}, "stage", ctx) {
					if pill_btn(is_open ? "Close Native Popup" : "Open Native OS Popup", is_open, p, "osp_btn", ctx) {
						when (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) || ODIN_OS == .Windows {
							if is_open {
								sati.request_close(&app.popup_ctx)
							} else if b, ok := sati.previous_bounds("osp_btn", ctx); ok {
								_ = sati.open_anchored_popup_window(ctx, b, {268, 142}, build_popup_ui, places[app.popup_place].pl, app.popup_tooltip, &app.popup_ctx)
							}
						}
					}
					if sati.rich_box({width = sati.grow(), height = sati.fit(), flex_wrap = true, child_gap = 5, cross_gap = 5, alignment = {.Center, .Center}}, "plb", ctx) {
						for it, i in places {
							if pill_btn(it.n, app.popup_place == i, p, sati.id("pl", u64(i)), ctx) {app.popup_place = i}
						}
						if pill_btn(app.popup_tooltip ? "Tooltip" : "Menu", app.popup_tooltip, p, "ptip", ctx) {app.popup_tooltip = !app.popup_tooltip}
					}
					sati.text(fmt.tprintf("Choice: %s", app.popup_choice), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 43. Multi-Window
			if feature_card("Multi-Window (Secondary Native Window)", "sati.open_window", p, "c_win2", ctx) {
				defer end_feature_card(ctx)
				is_open := app.secondary_ctx.internal != nil
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 10, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if pill_btn(is_open ? "Close Secondary Window" : "Spawn Secondary Window", is_open, p, "w2_btn", ctx) {
						if is_open {
							sati.request_close(&app.secondary_ctx)
						} else {
							opts := sati.DEFAULT_WINDOW
							opts.window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
							_ = sati.open_window(build_secondary_window_ui, "Sati Secondary Window", 420, 220, opts, &app.secondary_ctx)
						}
					}
					sati.text(fmt.tprintf("Shared counter: %d  |  Open: %v", app.secondary_count, is_open), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 44. OS Clipboard & Capabilities
			if feature_card("OS Clipboard & Platform Capabilities", "get/set_clipboard_text", p, "c_plat", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 8, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 8}, "plb", ctx) {
						if pill_btn("Copy Text", false, p, "cp_btn", ctx) {
							_ = sati.set_clipboard_text("Hello from Sati Showcase!", ctx)
							app.clip_status = "Copied to OS clipboard!"
						}
						if pill_btn("Read Clipboard", false, p, "rd_btn", ctx) {
							if txt, ok := sati.get_clipboard_text(context.temp_allocator, ctx); ok && len(txt) > 0 {
								app.clip_status = fmt.tprintf("Clip: %s", len(txt) > 28 ? txt[:28] : txt)
							} else {
								app.clip_status = "Clipboard empty"
							}
						}
					}
					sati.text(app.clip_status, {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					caps := sati.get_platform_capabilities(ctx)
					sati.text(fmt.tprintf("Popups:%v  Clipboard:%v  Touch:%v", .Popup_Windows in caps, .Clipboard_MIME in caps, .Touch_Screen in caps), {font = app.font_mono, font_size = 10, color = p.text_muted}, ctx)
				}
			}
		}
	}
}
