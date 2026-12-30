package main

import "core:fmt"
import sati "../../src"

build_all_sections :: proc(p: Palette, cols: u8, ctx: ^sati.Context) {
	// =========================================================================
	// SECTION 1: CORE PRIMITIVES
	// =========================================================================
	if show_section(.Primitives) {
		section_header("01", "Core Primitives", "Click any card header to edit all properties in the Inspector sidebar", p, "sh_prim", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_prim", ctx) {
			// 1. sati.box
			if feature_card("sati.box", "sati.box", p, "c_box", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({
						width         = sati.fixed(app.box_w),
						height        = sati.fixed(app.box_h),
						padding       = app.box_pad,
						alignment     = {.Center, .Center},
						color         = app.box_fill,
						corner_radius = app.box_corners,
						border        = {width = app.box_border_w, color = app.box_border_col},
					}, "demo_box", ctx) {
						sati.text("sati.box", {font = app.font_bold, font_size = 13, color = {0.06, 0.08, 0.1, 1}}, ctx)
					}
				}
			}

			// 2. sati.rich_box
			if feature_card("sati.rich_box", "sati.rich_box", p, "c_rbox", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width         = sati.fixed(176),
						height        = sati.fixed(72),
						alignment     = {.Center, .Center},
						color         = app.rbox_fill,
						corner_radius = sati.corners(14),
						border        = app.borders[:],
						shadow        = app.shadows[:],
						opacity       = app.rbox_opacity,
						blur          = app.rbox_blur,
						transform     = {rotate = app.rbox_rot, scale = {app.rbox_sx, app.rbox_sy}},
					}, "demo_rbox", ctx) {
						sati.text("sati.rich_box", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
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
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_lay", ctx) {
			// 3. Flexbox
			if feature_card("Flexbox", "layout_direction", p, "c_flex", ctx) {
				defer end_feature_card(ctx)
				aligns := [4]sati.Axis_Alignment{.Start, .Center, .End, .Space_Between}
				al := aligns[app.flex_align]
				if sati.box({
					layout_direction = app.flex_col ? .TopToBottom : .LeftToRight,
					width            = sati.grow(),
					height           = sati.fixed(126),
					padding          = sati.insets(10),
					child_gap        = app.flex_gap,
					alignment        = app.flex_col ? sati.Alignment{.Center, al} : sati.Alignment{al, .Center},
					color            = p.surface_hi,
					corner_radius    = sati.corners(10),
					clip             = {horizontal = true, vertical = true},
				}, "stage", ctx) {
					cols_c := [6]sati.RGBA{sati.color_hex(0xF78166), sati.color_hex(0x58A6FF), sati.color_hex(0x7EE787), sati.color_hex(0xD2A8FF), sati.color_hex(0xFFD166), sati.color_hex(0x06D6A0)}
					cnt := clamp(int(app.flex_count), 1, 6)
					for i in 0 ..< cnt {
						if sati.box({width = sati.fixed(app.flex_col ? 110 : 54), height = sati.fixed(app.flex_col ? 20 : 42), color = cols_c[i], corner_radius = sati.corners(8), alignment = {.Center, .Center}}, sati.id("fi", u64(i)), ctx) {
							sati.text(fmt.tprintf("#%d", i + 1), {font = app.font_bold, font_size = 11, color = {0.06, 0.08, 0.1, 1}}, ctx)
						}
					}
				}
			}

			// 4. Flex Wrap
			if feature_card("Flex Wrap", "flex_wrap = true", p, "c_wrap", ctx) {
				defer end_feature_card(ctx)
				tags := [14]string{"Vulkan", "DMA-BUF", "Wayland", "Win32", "Android", "HarfBuzz", "FreeType", "Zero-SDL", "Dirty Tiles", "sRGB", "Path_2D", "3D Tilt", "Popups", "Baseline"}
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(126), padding = sati.insets(10),
					flex_wrap = true, child_gap = app.wrap_gap, cross_gap = app.wrap_cgap,
					color = p.surface_hi, corner_radius = sati.corners(10), clip = {vertical = true},
				}, "stage", ctx) {
					cnt := clamp(int(app.wrap_count), 1, len(tags))
					for i in 0 ..< cnt {
						if sati.box({padding = {left = 9, right = 9, top = 4, bottom = 4}, color = p.surface, border = {width = sati.insets(1), color = p.border}, corner_radius = sati.corners(999)}, sati.id("wt", u64(i)), ctx) {
							sati.text(tags[i], {font = app.font_reg, font_size = 11, color = p.text}, ctx)
						}
					}
				}
			}

			// 5. 2D Grid
			if feature_card("2D CSS Grid", "grid_columns", p, "c_grid", ctx) {
				defer end_feature_card(ctx)
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(126), padding = sati.insets(10),
					grid_columns = u8(app.grid_cols), grid_tracks = app.grid_tracks,
					child_gap = app.grid_gap, cross_gap = app.grid_cgap,
					color = p.surface_hi, corner_radius = sati.corners(10), clip = {vertical = true},
				}, "stage", ctx) {
					for i in 0 ..< 6 {
						if sati.box({width = sati.grow(), height = sati.fixed(26), padding = {left = 8, right = 8}, alignment = {.Center, .Center}, color = i % app.grid_cols == 0 ? p.accent_soft : p.surface, corner_radius = sati.corners(6)}, sati.id("gc", u64(i)), ctx) {
							sati.text(fmt.tprintf("Cell %d", i + 1), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
						}
					}
				}
			}

			// 6. Typographic Baseline Alignment
			if feature_card("Typographic Baseline Alignment", "Axis_Alignment.Baseline", p, "c_base", ctx) {
				defer end_feature_card(ctx)
				modes := [4]sati.Axis_Alignment{.Baseline, .Start, .Center, .End}
				if sati.box({
					width = sati.grow(), height = sati.fixed(126), padding = sati.insets(14),
					child_gap = 10, alignment = {.Start, modes[app.baseline_mode]},
					color = p.surface_hi, corner_radius = sati.corners(10),
				}, "stage", ctx) {
					sati.text("128.4", {font = app.font_bold, font_size = u16(app.base_big_sz), color = p.accent}, ctx)
					sati.text("WPM", {font = app.font_bold, font_size = u16(app.base_sm_sz), color = p.text_muted}, ctx)
					if sati.box({padding = {left = 8, right = 8, top = 4, bottom = 4}, color = p.accent_soft, corner_radius = sati.corners(999)}, "bpill", ctx) {
						sati.text("PEAK", {font = app.font_bold, font_size = 10, color = p.accent}, ctx)
					}
					sati.text("gjpqy", {font = app.font_reg, font_size = 24, color = sati.color_hex(0xD2A8FF)}, ctx)
				}
			}

			// 7. Floating Attachment
			if feature_card("Floating Attachment", "Floating_Config", p, "c_float", ctx) {
				defer end_feature_card(ctx)
				t_al := [4]sati.Alignment{{.Center, .End}, {.Center, .Start}, {.End, .Center}, {.Start, .Center}}
				s_al := [4]sati.Alignment{{.Center, .Start}, {.Center, .End}, {.Start, .Center}, {.End, .Center}}
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.box({width = sati.fit(), height = sati.fit()}, "anchor_wrap", ctx) {
						if pill_btn(app.float_visible ? "Hide Popover" : "Show Popover", app.float_visible, p, "fbtn", ctx) {
							app.float_visible = !app.float_visible
							app.selected_card = "c_float"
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
			}

			// 8. Scroll, Clip & Scrollbar
			if feature_card("Scroll, Clip & Scrollbar", "scroll + clip", p, "c_scroll", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10), padding = sati.insets(6)}, "swrap", ctx) {
					if sati.box({
						layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(),
						child_gap = 4, scroll = {vertical = true}, clip = {vertical = app.scroll_clip},
					}, "mini_scroll", ctx) {
						cnt := clamp(int(app.scroll_rows), 4, 40)
						for i in 0 ..< cnt {
							if sati.box({width = sati.grow(), height = sati.fixed(24), padding = {left = 10}, alignment = {.Start, .Center}, color = p.surface, corner_radius = sati.corners(6)}, sati.id("si", u64(i)), ctx) {
								sati.text(fmt.tprintf("Row #%d", i + 1), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
							}
						}
					}
					sati.scrollbar("mini_scroll", .Vertical, {thickness = 8, thumb_inset = 2, color_thumb = p.border, color_thumb_hovered = p.accent}, "mini_sb", ctx)
				}
			}
		}
	}

	// =========================================================================
	// SECTION 3: STYLING (MULTI-BORDER, SHADOWS, GRADIENTS — FULL CRUD!)
	// =========================================================================
	if show_section(.Styling) {
		section_header("03", "Styling: Multi-Border, Shadows & Gradients", "Add, remove, and configure every border, shadow, and gradient stop in the Inspector", p, "sh_sty", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_sty", ctx) {
			// 9. Multi-Border (live dynamic slice app.borders[:])
			if feature_card("Multi-Border (Add / Remove / Edit)", "Rich_Box_Config.border", p, "c_mb", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(200), height = sati.fixed(88), alignment = {.Center, .Center},
						color = p.surface, corner_radius = sati.corners(14), border = app.borders[:],
					}, "mb_demo", ctx) {
						sati.text(fmt.tprintf("%d Active Borders", len(app.borders)), {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					}
				}
			}

			// 10. Shadows (live dynamic slice app.shadows[:])
			if feature_card("Shadows (Add / Remove / Drop & Inset)", "Rich_Box_Config.shadow", p, "c_sh", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(176), height = sati.fixed(68), alignment = {.Center, .Center},
						color = p.surface, corner_radius = sati.corners(14), shadow = app.shadows[:],
					}, "sh_demo", ctx) {
						sati.text(fmt.tprintf("%d Active Shadows", len(app.shadows)), {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					}
				}
			}

			// 11. Gradients (live dynamic slice app.grad_stops[:])
			if feature_card("Gradients (Add / Remove Stops & Angle)", "sati.linear_gradient", p, "c_grad", ctx) {
				defer end_feature_card(ctx)
				grad := sati.linear_gradient(app.grad_angle, ..app.grad_stops[:])
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = grad, corner_radius = sati.corners(12), alignment = {.Center, .Center}}, "stage", ctx) {
					sati.text(fmt.tprintf("%.0f deg  •  %d Stops", app.grad_angle, len(app.grad_stops)), {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
				}
			}
		}
	}

	// =========================================================================
	// SECTION 4: COMPOSITING, BLUR & COLOR FX
	// =========================================================================
	if show_section(.FX_Blur) {
		section_header("04", "Compositing, Blur & Color FX", "Opacity, layer blur, LDS-optimized backdrop blur, all 9 blend modes, color filters & alpha masks", p, "sh_fx", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_fx", ctx) {
			// 12. Opacity
			if feature_card("Subtree Atomic Opacity", "Rich_Box_Config.opacity", p, "c_op", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.fixed(200), height = sati.fixed(72), alignment = {.Center, .Center}, child_gap = 8, color = sati.color_hex(0x3B82F6), corner_radius = sati.corners(12), opacity = app.fx_opacity}, "op_sub", ctx) {
						if sati.box({width = sati.fixed(36), height = sati.fixed(36), color = sati.color_hex(0xFFD166), corner_radius = sati.corners(18)}, "od", ctx) {}
						sati.text(fmt.tprintf("opacity = %.2f", app.fx_opacity), {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
			}

			// 13. Layer Blur
			if feature_card("Isolated Layer Blur", "Rich_Box_Config.blur", p, "c_lblur", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xF72585), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4CC9F0), offset = 1})
					if sati.rich_box({width = sati.fixed(190), height = sati.fixed(68), alignment = {.Center, .Center}, color = g, corner_radius = sati.corners(14), blur = app.fx_layer_blur}, "lb_sub", ctx) {
						sati.text(fmt.tprintf("blur = %.1fpx", app.fx_layer_blur), {font = app.font_bold, font_size = 14, color = {1, 1, 1, 1}}, ctx)
					}
				}
			}

			// 14. Backdrop Blur
			if feature_card("Frosted Glass (Backdrop Blur)", "Rich_Box_Config.backdrop_blur", p, "c_bblur", ctx) {
				defer end_feature_card(ctx)
				bg := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF477E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFD166), offset = 0.5}, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = bg, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					sati.draw_circle({70, 50}, 36, sati.color_hex(0x3A86FF), ctx = ctx)
					sati.draw_circle({240, 80}, 40, sati.color_hex(0x8338EC), ctx = ctx)
					if sati.rich_box({
						width = sati.fixed(210), height = sati.fixed(72), alignment = {.Center, .Center},
						color = app.fx_btint_col, corner_radius = sati.corners(12),
						border = {sati.Border{width = sati.insets(1), color = {1, 1, 1, 0.45}}}, backdrop_blur = app.fx_bblur,
					}, "glass", ctx) {
						sati.text(fmt.tprintf("backdrop_blur = %.0fpx", app.fx_bblur), {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
			}

			// 15. Blend Modes
			if feature_card("Compositing Blend Modes", "Rich_Box_Config.blend_mode", p, "c_blend", ctx) {
				defer end_feature_card(ctx)
				modes := [?]struct{n: string, m: sati.Blend_Mode}{
					{"Normal", .Normal}, {"Multiply", .Multiply}, {"Screen", .Screen}, {"Overlay", .Overlay},
					{"Darken", .Darken}, {"Lighten", .Lighten}, {"Difference", .Difference}, {"Destination_In", .Destination_In}, {"Destination_Out", .Destination_Out},
				}
				bg := sati.linear_gradient(90, sati.Gradient_Stop{color = sati.color_hex(0xEF476F), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = bg, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(180), height = sati.fixed(64), alignment = {.Center, .Center},
						color = app.blend_fg, corner_radius = sati.corners(10),
						blend_mode = modes[app.blend_idx].m,
					}, "bmbox", ctx) {
						sati.text(modes[app.blend_idx].n, {font = app.font_bold, font_size = 13, color = {0.1, 0.1, 0.1, 1}}, ctx)
					}
				}
			}

			// 16. Color Filters
			if feature_card("CSS Color Filter Matrix", "Rich_Box_Config.color_filter", p, "c_cf", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xE63946), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xF4A261), offset = 0.5}, sati.Gradient_Stop{color = sati.color_hex(0x2A9D8F), offset = 1})
				if sati.rich_box({
					width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center},
					color = g, corner_radius = sati.corners(10),
					color_filter = {
						brightness = app.cf_bright, contrast = app.cf_contrast, saturation = app.cf_sat,
						grayscale = app.cf_gray, sepia = app.cf_sepia, invert = app.cf_invert, hue_rotate = app.cf_hue,
					},
				}, "stage", ctx) {
					sati.text("3x4 Affine RGB Matrix", {font = app.font_bold, font_size = 14, color = {1, 1, 1, 1}}, ctx)
				}
			}

			// 17. Gradient Alpha Mask
			if feature_card("Gradient Alpha Mask", "Rich_Box_Config.mask_gradient", p, "c_mask", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0x3A86FF), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFF006E), offset = 1})
				mask := sati.linear_gradient(app.mask_angle, sati.Gradient_Stop{color = {1, 1, 1, 1}, offset = app.mask_start}, sati.Gradient_Stop{color = {1, 1, 1, 0}, offset = max(app.mask_mid, app.mask_start + 0.05)})
				if sati.box({width = sati.grow(), height = sati.fixed(126), padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.grow(), height = sati.grow(), alignment = {.Center, .Center}, color = g, corner_radius = sati.corners(10), mask_gradient = mask}, "mkbox", ctx) {
						sati.text("Faded by mask_gradient", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 5: VECTOR PATHS, SDF SHAPES & CLIP PATH
	// =========================================================================
	if show_section(.Vector_SDF) {
		section_header("05", "Vector Paths, SDF Shapes & Clip Path", "Path_2D fills & strokes, arbitrary clip_path, SDF primitives & GPU CSG", p, "sh_vec", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_vec", ctx) {
			// 18. Path_2D Fill
			if feature_card("Path_2D Fill", "sati.draw_path_fill", p, "c_pfill", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					col: sati.Color = app.pf_gradient ? sati.Color(sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xF72585), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4CC9F0), offset = 1})) : sati.Color(app.pf_solid_col)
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
			}

			// 19. Path_2D Stroke
			if feature_card("Path_2D Stroke", "sati.draw_path_stroke", p, "c_pstroke", ctx) {
				defer end_feature_card(ctx)
				caps := [3]sati.Path_Line_Cap{.Flat, .Square, .Round}
				joins := [3]sati.Path_Line_Join{.Miter, .Bevel, .Round}
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					sati.draw_path_stroke(app.path_stroke.verbs[:], app.ps_color, {
						width = app.ps_width, cap = caps[app.ps_cap], join = joins[app.ps_join],
						dash_len = app.ps_dash, gap_len = app.ps_gap, dash_offset = app.ps_offset,
					}, ctx = ctx)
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
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10), alignment = {.Center, .Center}}, "stage", ctx) {
					g := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF595E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0xFFCA3A), offset = 1})
					if sati.rich_box({
						width = sati.fixed(140), height = sati.fixed(112), alignment = {.Center, .Center},
						color = g, clip_path = verbs, clip_path_rule = rule,
					}, "cpbox", ctx) {
						sati.text("CLIPPED", {font = app.font_bold, font_size = 15, color = {0.08, 0.08, 0.08, 1}}, ctx)
					}
				}
			}

			// 21. SDF Primitives
			if feature_card("SDF Primitives", "draw_circle/ring/arc", p, "c_sdf", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					sati.draw_circle({52, 62}, app.sdf_radius, sati.color_hex(0xFF6B6B), ctx = ctx)
					sati.draw_ring({126, 62}, app.sdf_radius, sati.color_hex(0x06D6A0), thickness = app.sdf_thick, ctx = ctx)
					sati.draw_diamond({200, 62}, {app.sdf_radius, app.sdf_radius * 0.85}, sati.color_hex(0xFFD166), corner_radius = 4, ctx = ctx)
					sati.draw_arc({276, 62}, app.sdf_radius, app.sdf_start, app.sdf_sweep, sati.color_hex(0x58A6FF), thickness = app.sdf_thick, ctx = ctx)
				}
			}

			// 22. SDF Shape Group (GPU CSG)
			if feature_card("SDF Shape Group (GPU CSG)", "sati.shape_group", p, "c_csg", ctx) {
				defer end_feature_card(ctx)
				ops := [5]sati.Shape_Combine_Op{.Union, .Subtract, .Intersect, .Smooth_Union, .Smooth_Subtract}
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.shape_group({
						fill       = app.csg_fill,
						outline    = {color = {1, 1, 1, 0.9}, width = app.csg_outline},
						outer_glow = {color = {app.csg_fill.r, app.csg_fill.g, app.csg_fill.b, 0.5}, radius = app.csg_glow},
					}, ctx = ctx) {
						sati.draw_circle({125, 62}, 34, {1, 1, 1, 1}, ctx = ctx, op = .Union)
						sati.draw_circle({125 + app.csg_sep, 62}, 34, {1, 1, 1, 1}, ctx = ctx, op = ops[app.csg_op], smooth_radius = app.csg_smooth)
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 6: 2D & 3D TRANSFORMS
	// =========================================================================
	if show_section(.Transforms) {
		section_header("06", "2D & 3D Projective Transforms", "Full Translate, Scale, Rotate, Skew, Pivot & 3x3 Projective Homography", p, "sh_xf", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_xf", ctx) {
			// 23. 2D Transform
			if feature_card("2D Transform", "Transform_2D", p, "c_2d", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x118AB2), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						width = sati.fixed(136), height = sati.fixed(64), alignment = {.Center, .Center},
						color = g, corner_radius = sati.corners(12),
						transform = {
							translate = {app.t2_tx, app.t2_ty},
							scale     = {app.t2_sx, app.t2_sy},
							rotate    = app.t2_rot,
							skew      = {app.t2_skew_x, app.t2_skew_y},
							origin    = [2]f32{app.t2_ox, app.t2_oy},
						},
					}, "t2box", ctx) {
						sati.text("2D Matrix", {font = app.font_bold, font_size = 13, color = {1, 1, 1, 1}}, ctx)
					}
				}
			}

			// 24. 3D Perspective Transform
			if feature_card("3D Perspective Homography", "Transform_3D", p, "c_3d", ctx) {
				defer end_feature_card(ctx)
				g := sati.linear_gradient(135, sati.Gradient_Stop{color = sati.color_hex(0xFF4D6D), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x4361EE), offset = 1})
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({
						layout_direction = .TopToBottom, width = sati.fixed(146), height = sati.fixed(86),
						alignment = {.Center, .Center}, child_gap = 3, color = g, corner_radius = sati.corners(14),
						border = {sati.Border{width = sati.insets(2), color = {1, 1, 1, 0.45}}},
						transform = {rotate_x = app.t3_rx, rotate_y = app.t3_ry, rotate = app.t3_rz, perspective = app.t3_persp},
					}, "card3d", ctx) {
						sati.text("3D CARD", {font = app.font_bold, font_size = 15, color = {1, 1, 1, 1}}, ctx)
						sati.text(fmt.tprintf("d=%.0fpx", app.t3_persp), {font = app.font_mono, font_size = 10, color = {1, 1, 1, 0.85}}, ctx)
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 7: ANIMATIONS & MOTION
	// =========================================================================
	if show_section(.Animation) {
		section_header("07", "Animations & Motion", "Spring physics, Cubic Bezier easing curves & multi-stop keyframes", p, "sh_anim", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_anim", ctx) {
			// 25. Spring Physics
			if feature_card("Spring Physics", "animate_spring_f32", p, "c_sp", ctx) {
				defer end_feature_card(ctx)
				v := sati.animate_spring_f32("demo_sp", app.sp_on ? 1.0 : 0.0, {duration = app.sp_dur, bounce = app.sp_bounce}, ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(48), padding = sati.insets(6), color = p.surface_hi, corner_radius = sati.corners(24)}, "tr", ctx) {
					if sati.rich_box({width = sati.fixed(56), height = sati.grow(), alignment = {.Center, .Center}, color = p.accent, corner_radius = sati.corners(18), transform = {translate = {v * 200, 0}}}, "dot", ctx) {
						sati.text(fmt.tprintf("%.2f", v), {font = app.font_mono, font_size = 10, color = p.on_accent}, ctx)
					}
				}
				if pill_btn(app.sp_on ? "Bounce Left" : "Bounce Right", app.sp_on, p, "spbtn", ctx) {
					app.sp_on = !app.sp_on
					app.selected_card = "c_sp"
				}
			}

			// 26. Cubic Bezier Easing
			if feature_card("Cubic Bezier Easing", "animate_eased", p, "c_ez", ctx) {
				defer end_feature_card(ctx)
				eases := [6]sati.Easing{.Linear, .Ease_In_Out, .Standard, .Emphasized_Decelerate, .Back_Out, .Bounce_Out}
				v := sati.animate_eased("demo_ez", app.ez_on ? 1.0 : 0.0, app.ez_dur, eases[app.ez_kind], ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(48), padding = sati.insets(6), color = p.surface_hi, corner_radius = sati.corners(24)}, "tr", ctx) {
					if sati.rich_box({width = sati.fixed(56), height = sati.grow(), alignment = {.Center, .Center}, color = sati.color_hex(0xD2A8FF), corner_radius = sati.corners(18), transform = {translate = {v * 200, 0}}}, "dot", ctx) {
						sati.text(fmt.tprintf("%.2f", v), {font = app.font_mono, font_size = 10, color = {0.06, 0.06, 0.08, 1}}, ctx)
					}
				}
				if pill_btn(app.ez_on ? "Ease Left" : "Ease Right", app.ez_on, p, "ezgo", ctx) {
					app.ez_on = !app.ez_on
					app.selected_card = "c_ez"
				}
			}

			// 27. Keyframe Animation
			if feature_card("Keyframe Animation", "animate_keyframes", p, "c_kf", ctx) {
				defer end_feature_card(ctx)
				modes := [3]sati.Keyframe_Mode{.Once, .Loop, .Ping_Pong}
				kfs := [3]sati.Keyframe{
					{time = 0.0, value = app.kf_min, easing = .Ease_In_Out},
					{time = 0.5, value = app.kf_max, easing = .Ease_In_Out},
					{time = 1.0, value = app.kf_min, easing = .Ease_In_Out},
				}
				vp := sati.get_viewport_size(ctx)
				kf_vis := true
				if b, ok := sati.previous_bounds({}, ctx); ok {
					kf_vis = b.y + b.height >= 0 && b.y <= vp.y
				}
				sc := sati.animate_keyframes("demo_kf", kfs[:], app.kf_dur, modes[app.kf_mode], app.kf_playing && kf_vis, ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					if sati.rich_box({width = sati.fixed(68), height = sati.fixed(68), alignment = {.Center, .Center}, color = sati.color_hex(0x7EE787), corner_radius = sati.corners(34), transform = {scale = {sc, sc}}}, "kfd", ctx) {
						sati.text(fmt.tprintf("%.2fx", sc), {font = app.font_bold, font_size = 12, color = {0.06, 0.08, 0.06, 1}}, ctx)
					}
				}
			}
		}
	}

	// =========================================================================
	// SECTION 8: CANVAS, IMAGES & GPU HOOK
	// =========================================================================
	if show_section(.Canvas_GPU) {
		section_header("08", "Canvas, Streaming Pixels & Vulkan GPU Hook", "In-place RGBA streaming textures & zero-copy external vk.ImageView", p, "sh_can", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_can", ctx) {
			// 28. Streaming Pixel Canvas
			if feature_card("Streaming RGBA Canvas", "update_image_rgba", p, "c_canvas", ctx) {
				defer end_feature_card(ctx)
				if app.canvas_playing && app.canvas_img != sati.INVALID_IMAGE_HANDLE {
					vp := sati.get_viewport_size(ctx)
					if b, ok := sati.previous_bounds({}, ctx); !ok || (b.y + b.height >= 0 && b.y <= vp.y) {
						app.canvas_phase += max(sati.get_frame_dt(ctx), f32(0.016)) * app.canvas_speed
						update_canvas_pixels(app.canvas_phase)
						_ = sati.update_image_rgba(app.canvas_img, app.canvas_pixels[:], CANVAS_W, CANVAS_H, premultiplied = true, ctx = ctx)
					}
				}
				if sati.rich_box({width = sati.grow(), height = sati.fixed(126), corner_radius = sati.corners(10), image = app.canvas_img, image_fit = .Cover}, "plasma", ctx) {}
			}

			// 29. Vulkan GPU Hook
			if feature_card("Custom Vulkan GPU Hook", "get_vulkan_context", p, "c_vk", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "vki", ctx) {
					vk_ctx, has_vk := sati.get_vulkan_context(ctx)
					if has_vk {
						sati.text("Vulkan Device Hook: ACTIVE", {font = app.font_bold, font_size = 13, color = sati.color_hex(0x7EE787)}, ctx)
						sati.text(fmt.tprintf("vk.Device: %p", vk_ctx.device), {font = app.font_mono, font_size = 11, color = p.text}, ctx)
						sati.text(fmt.tprintf("Queue Family: %d  |  Discrete: %v", vk_ctx.queue_family_index, vk_ctx.is_discrete), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
					} else {
						sati.text("Vulkan Device Hook: CPU / Headless", {font = app.font_bold, font_size = 13, color = p.accent}, ctx)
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
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_txt", ctx) {
			// 30. Text & Typography
			if feature_card("Text & Typography", "sati.text", p, "c_txt", ctx) {
				defer end_feature_card(ctx)
				fonts := [3]sati.Font{app.font_reg, app.font_bold, app.font_mono}
				aligns := [3]sati.Text_Alignment{.Left, .Center, .Right}
				if sati.box({width = sati.grow(), height = sati.fixed(126), padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10), clip = {horizontal = true, vertical = true}}, "stage", ctx) {
					sati.text("The quick brown fox jumps over the lazy dog 0123456789.", {
						font = fonts[app.txt_font_idx], font_size = u16(app.txt_size), color = p.text,
						alignment = aligns[app.txt_align], wrap_mode = app.txt_wrap ? .Words : .None,
					}, ctx)
				}
			}

			// 31. Rich_Text + selection_scope
			if feature_card("Rich_Text & Cross-Element Selection", "selection_scope", p, "c_rich", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(10), child_gap = 4, color = p.surface_hi, corner_radius = sati.corners(10)}, "doc_box", ctx) {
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
			}

			// 32. Text Input
			if feature_card("Text Input & Context Menu", "sati.text_input", p, "c_inp", ctx) {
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
				sati.text("Right-click for context menu, or drag selected text out to another app.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
			}
		}
	}

	// =========================================================================
	// SECTION 10: INPUT & COMPOSITOR DND
	// =========================================================================
	if show_section(.Input_DnD) {
		section_header("10", "Input, Dragging & Compositor DnD", "Pointer, keyboard, touch, gamepad status, 0-lag drag & OS external drag", p, "sh_in", ctx)
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_in", ctx) {
			// 33. Pointer & Wheel Input
			if feature_card("Pointer, Hover, Press & Wheel", "sati.interact", p, "c_ptr", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "pad", ctx) {
					resp := sati.interact({}, {captures_wheel = true}, ctx)
					app.wheel_accum += resp.wheel_delta.y
					mp := sati.get_pointer_position(ctx)
					sati.text(fmt.tprintf("Pointer: (%.0f, %.0f)  |  Wheel: %.1f", mp.x, mp.y, app.wheel_accum), {font = app.font_mono, font_size = 12, color = p.text}, ctx)
					sati.text(fmt.tprintf("hovered=%v  held=%v  focused=%v", resp.hovered, resp.held, resp.focused), {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
					sati.text("Hover, click, or scroll wheel inside this box.", {font = app.font_reg, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 34. Keyboard & Modifiers
			if feature_card("Keyboard & Modifiers", "key_pressed / get_modifiers", p, "c_kbd", ctx) {
				defer end_feature_card(ctx)
				mods := sati.get_modifiers(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 8, color = p.surface_hi, corner_radius = sati.corners(10)}, "kb", ctx) {
					sati.text(app.last_key_str, {font = app.font_mono, font_size = 13, color = p.accent}, ctx)
					if sati.box({width = sati.grow(), height = sati.fit(), child_gap = 6}, "mpills", ctx) {
						_ = pill_btn("Shift", .Shift in mods, p, "msh", ctx)
						_ = pill_btn("Ctrl", .Ctrl in mods, p, "mct", ctx)
						_ = pill_btn("Alt", .Alt in mods, p, "mal", ctx)
						_ = pill_btn("Super", .Super in mods, p, "msu", ctx)
					}
				}
			}

			// 35. Touch & Gesture Input
			if feature_card("Touch & Gesture Capture", "captures_touch_drag", p, "c_touch", ctx) {
				defer end_feature_card(ctx)
				caps := sati.get_platform_capabilities(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "tp", ctx) {
					resp := sati.interact({}, {captures_touch_drag = true, touch_drag_axis = .Any}, ctx)
					if resp.held {app.touch_delta = resp.pointer_position - resp.press_origin}
					sati.text(fmt.tprintf("Touch Screen: %v", .Touch_Screen in caps), {font = app.font_mono, font_size = 12, color = p.text}, ctx)
					sati.text(fmt.tprintf("Drag Delta: (%.0f, %.0f)  |  LongPress: %v", app.touch_delta.x, app.touch_delta.y, resp.long_pressed), {font = app.font_mono, font_size = 11, color = p.accent}, ctx)
				}
			}

			// 36. Gamepad
			if feature_card("Gamepad / Controller Input", "External Input Hook", p, "c_pad", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 6, color = p.surface_hi, corner_radius = sati.corners(10)}, "gp", ctx) {
					sati.text("Native Gamepad API: Not built into Sati core", {font = app.font_bold, font_size = 12, color = p.text}, ctx)
					sati.text("Pair Linux evdev / XInput with sati.request_frame() + set_focus() for controller UI navigation.", {font = app.font_mono, font_size = 10, color = p.accent}, ctx)
				}
			}

			// 37. Zero-Lag In-Window Dragging
			if feature_card("Zero-Lag Dragging", "open_box + resp.held", p, "c_drag", ctx) {
				defer end_feature_card(ctx)
				if sati.box({width = sati.grow(), height = sati.fixed(126), color = p.surface_hi, corner_radius = sati.corners(10), clip = {horizontal = true, vertical = true}}, "drag_arena", ctx) {
					arena_b, _ := sati.previous_bounds({}, ctx)
					if sati.open_box({}, "puck", ctx) {
						defer sati.close_box(ctx)
						resp := sati.interact({}, {captures_touch_drag = true, touch_drag_axis = .Any}, ctx)
						if resp.pressed {
							app.dragging_puck = true
							app.drag_grab = resp.pointer_position - {arena_b.x + app.drag_pos.x, arena_b.y + app.drag_pos.y}
						}
						if resp.dragging && app.dragging_puck {
							app.drag_pos.x = clamp(resp.pointer_position.x - arena_b.x - app.drag_grab.x, 4, max(arena_b.width - 88, 4))
							app.drag_pos.y = clamp(resp.pointer_position.y - arena_b.y - app.drag_grab.y, 4, max(arena_b.height - 40, 4))
						}
						if !resp.dragging {app.dragging_puck = false}
						_ = sati.configure_rich_box({
							width = sati.fixed(84), height = sati.fixed(36), alignment = {.Center, .Center},
							color = resp.held ? sati.color_hex(0x7EE787) : p.accent, corner_radius = sati.corners(18),
							floating = {anchor = .Parent, offset = app.drag_pos, inherit_clip = true},
						}, ctx)
						sati.text("Drag me", {font = app.font_bold, font_size = 12, color = p.on_accent}, ctx)
					}
				}
			}

			// 38. External Drag to Compositor
			if feature_card("Compositor External Drag", "start_external_drag", p, "c_extdnd", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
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
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_wid", ctx) {
			// 39. Button
			if feature_card("Button", "sati.button", p, "c_btn", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), alignment = {.Center, .Center}, child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					bcfg := sati.DEFAULT_BUTTON
					bcfg.disabled = app.btn_disabled
					bcfg.variant = app.btn_accent ? .Primary : .Default
					if sati.button(fmt.tprintf("Clicked %d times", app.btn_clicks), bcfg, "demo_btn", ctx) {
						app.btn_clicks += 1
					}
					if sati.box({width = sati.fit(), height = sati.fit(), child_gap = 6}, "bc", ctx) {
						if pill_btn("Primary", app.btn_accent, p, "ba", ctx) {app.btn_accent = !app.btn_accent}
						if pill_btn("Disabled", app.btn_disabled, p, "bd", ctx) {app.btn_disabled = !app.btn_disabled}
					}
				}
			}

			// 40. Toggle & Checkbox
			if feature_card("Toggle & Checkbox", "sati.toggle / checkbox", p, "c_tog", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
					tcfg := sati.DEFAULT_TOGGLE; tcfg.disabled = app.wid_disabled
					ccfg := sati.DEFAULT_CHECKBOX; ccfg.disabled = app.wid_disabled
					_ = sati.toggle(app.tog_val ? "Toggle: ON" : "Toggle: OFF", &app.tog_val, tcfg, "tg1", ctx)
					_ = sati.checkbox(app.chk_val ? "Checkbox: Checked" : "Checkbox: Unchecked", &app.chk_val, ccfg, "cb1", ctx)
					if pill_btn("Disabled", app.wid_disabled, p, "wdis", ctx) {app.wid_disabled = !app.wid_disabled}
				}
			}

			// 41. Slider & Progress Bar
			if feature_card("Slider & Progress Bar", "sati.slider", p, "c_sl", ctx) {
				defer end_feature_card(ctx)
				steps := [3]f32{0, 0.1, 0.25}
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), padding = sati.insets(12), child_gap = 10, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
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
		if sati.rich_box({width = sati.grow(), height = sati.fit(), grid_columns = cols, child_gap = 14, cross_gap = 14}, "g_os", ctx) {
			// 42. Native OS Anchored Popup
			if feature_card("Native OS Anchored Popup", "open_anchored_popup_window", p, "c_ospop", ctx) {
				defer end_feature_card(ctx)
				places := [6]sati.Popup_Placement{.Below_Start, .Below_End, .Above_Start, .Above_End, .Right_Start, .Left_Start}
				is_open := app.popup_ctx.internal != nil
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), child_gap = 8, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10), padding = sati.insets(10)}, "stage", ctx) {
					if pill_btn(is_open ? "Close Native Popup" : "Open Native OS Popup", is_open, p, "osp_btn", ctx) {
						app.selected_card = "c_ospop"
						when (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) || ODIN_OS == .Windows {
							if is_open {
								sati.request_close(&app.popup_ctx)
							} else if b, ok := sati.previous_bounds("osp_btn", ctx); ok {
								_ = sati.open_anchored_popup_window(ctx, b, {i32(app.popup_w), i32(app.popup_h)}, build_popup_ui, places[app.popup_place], app.popup_tooltip, &app.popup_ctx)
							}
						}
					}
					sati.text(fmt.tprintf("Choice: %s", app.popup_choice), {font = app.font_mono, font_size = 11, color = p.text_muted}, ctx)
				}
			}

			// 43. Multi-Window
			if feature_card("Multi-Window", "sati.open_window", p, "c_win2", ctx) {
				defer end_feature_card(ctx)
				is_open := app.secondary_ctx.internal != nil
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), child_gap = 10, alignment = {.Center, .Center}, color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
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
			if feature_card("OS Clipboard & Platform Caps", "get/set_clipboard_text", p, "c_plat", ctx) {
				defer end_feature_card(ctx)
				if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.fixed(126), child_gap = 8, padding = sati.insets(10), color = p.surface_hi, corner_radius = sati.corners(10)}, "stage", ctx) {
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
