package material

import "core:math"
import sati "../.."

// Additional Material Design 3 & Adaptive Components:
// - Window_Size_Class / window_size_class (Compact / Medium / Expanded / Large / Extra_Large)
// - bottom_sheet (Modal Bottom Sheet with 32x4dp drag handle + scrim + Escape dismiss)
// - side_sheet (Modal right-aligned Side Sheet with header + close button)
// - navigation_drawer (Permanent or Modal 300-360dp M3 Navigation Drawer)
// - search_bar (56dp full-pill surface_container_high Search Bar with clear button)
// - range_slider (Dual-thumb M3 Range Slider)
// - tooltip (Plain inverse_surface tooltip)

Window_Size_Class :: enum u8 {
	Compact,     // < 600dp
	Medium,      // 600..839dp
	Expanded,    // 840..1199dp
	Large,       // 1200..1599dp
	Extra_Large, // >= 1600dp
}

// Compute the M3 Window Size Class from the current viewport width.
window_size_class :: proc(viewport_width: f32) -> Window_Size_Class {
	if viewport_width < 600 {return .Compact}
	if viewport_width < 840 {return .Medium}
	if viewport_width < 1200 {return .Expanded}
	if viewport_width < 1600 {return .Large}
	return .Extra_Large
}

// M3 Modal or Standard Bottom Sheet with interactive 32x4dp drag handle.
@(private)
M3_Sheet_Drag :: struct {
	dragging: bool,
	start_y:  f32,
	drag_y:   f32,
	extra_h:  f32,
}

@(private)
close_m3_bottom_sheet_if :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "m3_bottom_sheet",
	ctx: ^sati.Context = nil,
	standard: bool = false,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		if !standard {
			sati.close_box(ctx)
		}
	}
}

@(deferred_in_out = close_m3_bottom_sheet_if)
bottom_sheet :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "m3_bottom_sheet",
	ctx: ^sati.Context = nil,
	standard: bool = false,
) -> bool {
	if open == nil || !open^ {return false}
	if !standard && sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	s := scheme(ctx)

	state_anchor := sati.get_element_id(id, ctx)
	if !standard {
		if !sati.open_rich_box({
			width           = sati.grow(),
			height          = sati.grow(),
			alignment       = {.Center, .End},
			color           = with_alpha(s.scrim, 0.32),
			consume_pointer = true,
			floating = {
				anchor           = .Viewport,
				target_alignment = {.Start, .Start},
				self_alignment   = {.Start, .Start},
				z_index          = 95,
			},
		}, id, ctx) {
			return false
		}
		state_anchor = sati.get_element_id(ctx = ctx)
		scrim_resp := sati.interact(state_anchor, {pointer_only = true}, ctx)
		if scrim_resp.activated || sati.shortcut_pressed(.Escape, {}, ctx) {
			open^ = false
			if st, _ := sati.element_state(M3_Sheet_Drag, state_anchor, ctx); st != nil {st^ = {}}
			sati.request_frame(ctx)
			sati.close_box(ctx)
			return false
		}
	}

	st, _ := sati.element_state(M3_Sheet_Drag, state_anchor, ctx)
	drag_down := st != nil ? max(st.drag_y, 0) : 0
	drag_up := st != nil ? max(-st.drag_y, 0) : 0
	min_h := clamp(200 + (st != nil ? st.extra_h : 0) + drag_up, 200, 560)

	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)
	sheet_id: sati.ID = standard ? id : sati.ID("sheet")
	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(max = 640),
		height           = sati.fit(min = min_h),
		padding          = {left = 24, right = 24, top = 8, bottom = 28},
		child_gap        = 14,
		alignment        = {.Center, .Start},
		color            = s.surface_container_low,
		corner_radius    = {top_left = 28, top_right = 28},
		shadow           = shadows[:shadow_count],
		consume_pointer  = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Center, .End},
			self_alignment   = {.Center, .End},
			offset           = {0, drag_down},
			z_index          = standard ? 75 : 96,
		},
	}, sheet_id, ctx) {
		if !standard {sati.close_box(ctx)}
		return false
	}

	if standard {
		state_anchor = sati.get_element_id(ctx = ctx)
		st, _ = sati.element_state(M3_Sheet_Drag, state_anchor, ctx)
	}

	// M3 32x4dp interactive drag handle (mouse + touch drag up to expand, drag down >= 80px to dismiss).
	if sati.box({
		width     = sati.fixed(72),
		height    = sati.fixed(24),
		alignment = {.Center, .Center},
	}, "handle_hit", ctx) {
		hdl_el := sati.get_element_id(ctx = ctx)
		hdl_r := sati.interact(hdl_el, {pointer_only = true}, ctx)
		if hdl_r.hovered || hdl_r.captured || hdl_r.dragging {
			sati.set_cursor(.Resize_Vertical, ctx)
		}
		if st != nil {
			if hdl_r.pressed {
				st.dragging = true
				st.start_y = hdl_r.pointer_position.y
				st.drag_y = 0
			}
			if hdl_r.released && st.dragging {
				if st.drag_y >= 80 {
					open^ = false
					st^ = {}
				} else {
					if st.drag_y < -20 {
						st.extra_h = clamp(st.extra_h - st.drag_y, 0, 340)
					} else if st.drag_y > 20 && st.extra_h > 0 {
						st.extra_h = max(st.extra_h - st.drag_y, 0)
					}
					st.dragging = false
					st.drag_y = 0
				}
				sati.request_frame(ctx)
			} else if (hdl_r.captured || hdl_r.dragging) && st.dragging {
				st.drag_y = hdl_r.pointer_position.y - st.start_y
				sati.request_frame(ctx)
			}
		}
		if sati.box({
			width         = sati.fixed(32),
			height        = sati.fixed(4),
			color         = with_alpha(s.on_surface_variant, (st != nil && st.dragging) ? 0.72 : 0.40),
			corner_radius = sati.corners(2),
		}, "handle", ctx) {}
	}

	if len(title) > 0 {
		text(title, .Title_Large, s.on_surface, ctx = ctx)
	}
	return true
}

// M3 Modal or Standard Side Sheet (right-aligned 360dp panel with header, close button, and optional scrim).
@(private)
close_m3_side_sheet_if :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "m3_side_sheet",
	ctx: ^sati.Context = nil,
	standard: bool = false,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		if !standard {
			sati.close_box(ctx)
		}
	}
}

@(deferred_in_out = close_m3_side_sheet_if)
side_sheet :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "m3_side_sheet",
	ctx: ^sati.Context = nil,
	standard: bool = false,
) -> bool {
	if open == nil || !open^ {return false}
	if !standard && sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	s := scheme(ctx)

	if !standard {
		if !sati.open_rich_box({
			width           = sati.grow(),
			height          = sati.grow(),
			alignment       = {.End, .Start},
			color           = with_alpha(s.scrim, 0.32),
			consume_pointer = true,
			floating = {
				anchor           = .Viewport,
				target_alignment = {.Start, .Start},
				self_alignment   = {.Start, .Start},
				z_index          = 95,
			},
		}, id, ctx) {
			return false
		}

		scrim_el := sati.get_element_id(ctx = ctx)
		scrim_resp := sati.interact(scrim_el, {pointer_only = true}, ctx)
		if scrim_resp.activated || sati.shortcut_pressed(.Escape, {}, ctx) {
			open^ = false
			sati.request_frame(ctx)
			sati.close_box(ctx)
			return false
		}
	}

	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)
	panel_id: sati.ID = standard ? id : sati.ID("panel")
	borders := [1]sati.Border{{width = {left = 1}, color = s.outline_variant}}
	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(360),
		height           = sati.grow(),
		padding          = sati.insets(24),
		child_gap        = 16,
		color            = s.surface_container_low,
		corner_radius    = standard ? sati.Corner_Radius{} : sati.Corner_Radius{top_left = 16, bottom_left = 16},
		border           = standard ? borders[:] : nil,
		shadow           = standard ? nil : shadows[:shadow_count],
		consume_pointer  = true,
		floating = standard ? sati.Floating_Config{
			anchor           = .Viewport,
			target_alignment = {.End, .Start},
			self_alignment   = {.End, .Start},
			z_index          = 75,
		} : {},
	}, panel_id, ctx) {
		if !standard {sati.close_box(ctx)}
		return false
	}

	if sati.box({width = sati.grow(), alignment = {.Start, .Center}, child_gap = 8}, "hdr", ctx) {
		if sati.box({width = sati.grow()}, "t", ctx) {
			text(title, .Title_Large, s.on_surface, ctx = ctx)
		}
		if icon_button("✕", {variant = .Standard}, "close", ctx) {
			open^ = false
			sati.request_frame(ctx)
		}
	}
	return true
}

// M3 Search Bar (full-pill surface_container_high bar with inline sati.text_input and clear button).
search_bar :: proc(
	buffer: ^[dynamic]u8,
	placeholder: string = "Search…",
	width: sati.Axis_Sizing = {},
	id: sati.ID = "m3_search",
	ctx: ^sati.Context = nil,
) -> sati.Text_Input_Result {
	if buffer == nil {return {}}
	s := scheme(ctx)
	t := get_theme(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()
	bar_h := max(56 + density_delta(ctx) * 1.5, 42)
	res: sati.Text_Input_Result

	if sati.box({
		width         = w,
		height        = sati.fixed(bar_h),
		padding       = {left = 16, right = 12},
		child_gap     = 12,
		alignment     = {.Start, .Center},
		color         = s.surface_container_high,
		corner_radius = shape_corners(.Full),
	}, id, ctx) {
		text("⌕", .Title_Large, s.on_surface_variant, ctx = ctx)
		cfg := sati.DEFAULT_TEXT_INPUT
		cfg.explicit_style = true
		cfg.width = sati.grow()
		cfg.height = sati.fixed(24)
		cfg.padding = {}
		cfg.color = nil
		cfg.border = {}
		cfg.font = t.font_regular
		cfg.font_size = TYPE_SCALE[.Body_Large].font_size
		cfg.line_height = TYPE_SCALE[.Body_Large].line_height
		cfg.text_color = s.on_surface
		cfg.placeholder = placeholder
		cfg.placeholder_color = s.on_surface_variant
		cfg.caret_color = s.primary
		cfg.selection_color = with_alpha(s.primary, 0.28)
		res = sati.text_input(buffer, cfg, "in", ctx)

		if len(buffer^) > 0 {
			if icon_button("✕", {variant = .Standard}, "clr", ctx) {
				clear(buffer)
				res.changed = true
				sati.request_frame(ctx)
			}
		}
	}
	return res
}

@(private)
Range_Slider_State :: struct {
	active_thumb: int, // 0 = none, 1 = low, 2 = high
}

// M3 Dual-Thumb Range Slider.
range_slider :: proc(
	low, high: ^f32,
	min_val: f32 = 0,
	max_val: f32 = 1,
	width: sati.Axis_Sizing = {},
	disabled: bool = false,
	id: sati.ID = "m3_range_slider",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if low == nil || high == nil {return false}
	s := scheme(ctx)
	hi_bound := max_val > min_val ? max_val : min_val + 1
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.fixed(260)
	pad_x: f32 = 12

	if sati.box({width = w, height = sati.fixed(40)}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		if !disabled && (resp.hovered || resp.captured || resp.dragging) {sati.set_cursor(.Pointer, ctx)}
		bounds, has_bounds := sati.previous_bounds(el, ctx)
		st, _ := sati.element_state(Range_Slider_State, el, ctx)

		f_lo := clamp((low^ - min_val) / (hi_bound - min_val), 0, 1)
		f_hi := clamp((high^ - min_val) / (hi_bound - min_val), f_lo, 1)

		if !disabled && has_bounds && st != nil {
			usable := max(bounds.width - pad_x * 2, 1)
			frac := clamp((resp.pointer_position.x - (bounds.x + pad_x)) / usable, 0, 1)
			if resp.pressed {
				st.active_thumb = abs(frac - f_lo) <= abs(frac - f_hi) ? 1 : 2
			}
			if (resp.pressed || resp.captured || resp.dragging) && st.active_thumb != 0 {
				val := min_val + frac * (hi_bound - min_val)
				if st.active_thumb == 1 {
					next_lo := min(val, high^)
					if next_lo != low^ {low^ = next_lo; changed = true; sati.request_frame(ctx)}
				} else {
					next_hi := max(val, low^)
					if next_hi != high^ {high^ = next_hi; changed = true; sati.request_frame(ctx)}
				}
			} else if !resp.captured && !resp.dragging {
				st.active_thumb = 0
			}
		}

		f_lo = clamp((low^ - min_val) / (hi_bound - min_val), 0, 1)
		f_hi = clamp((high^ - min_val) / (hi_bound - min_val), f_lo, 1)
		track_w := has_bounds ? max(bounds.width - pad_x * 2, 1) : 236
		cy: f32 = 20
		x_lo := math.round(pad_x + f_lo * track_w)
		x_hi := math.round(pad_x + f_hi * track_w)
		gap_half: f32 = 6
		track_end := pad_x + track_w

		active_col := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.primary
		inactive_col := disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : s.surface_container_highest
		if x_lo - gap_half > pad_x {
			sati.draw_rect({pad_x, cy - 6, (x_lo - gap_half) - pad_x, 12}, inactive_col, {top_left = 6, bottom_left = 6, top_right = 2, bottom_right = 2}, layer = .Background, ctx = ctx)
		}
		if x_hi - gap_half > x_lo + gap_half {
			sati.draw_rect({x_lo + gap_half, cy - 6, (x_hi - gap_half) - (x_lo + gap_half), 12}, active_col, sati.corners(2), layer = .Background, ctx = ctx)
		}
		if x_hi + gap_half < track_end {
			sati.draw_rect({x_hi + gap_half, cy - 6, track_end - (x_hi + gap_half), 12}, inactive_col, {top_left = 2, bottom_left = 2, top_right = 6, bottom_right = 6}, layer = .Background, ctx = ctx)
		}
		drag_active := !disabled && (resp.held || resp.captured || resp.dragging)
		lo_w: f32 = (drag_active && st != nil && st.active_thumb == 1) ? 2 : 4
		hi_w: f32 = (drag_active && st != nil && st.active_thumb == 2) ? 2 : 4
		sati.draw_rect({x_lo - lo_w * 0.5, cy - 16, lo_w, 32}, active_col, sati.corners(lo_w * 0.5), layer = .Foreground, ctx = ctx)
		sati.draw_rect({x_hi - hi_w * 0.5, cy - 16, hi_w, 32}, active_col, sati.corners(hi_w * 0.5), layer = .Foreground, ctx = ctx)
	}
	return changed
}
