package adwaita

import "core:math"
import sati "../.."

// GNOME Libadwaita Core Controls & Overlays:
// - switch_toggle (48x26px pill switch with spring-animated white thumb)
// - check_button & radio_button
// - scale (GTK4/Adwaita slider)
// - progress_bar, level_bar (segmented), spinner
// - alert_dialog (AdwAlertDialog) & toast (AdwToast)

@(private)
Switch_Anim :: struct {
	pos:       sati.Spring_F32,
	init:      bool,
	dragging:  bool,
	drag_frac: f32,
}

// Libadwaita 48x26px Switch with crisp spring-animated thumb and horizontal thumb dragging (GTK4 spec).
switch_toggle :: proc(
	checked: ^bool,
	disabled: bool = false,
	id: sati.ID = "adw_switch",
	ctx: ^sati.Context = nil,
	pointer_only: bool = false,
) -> bool {
	if checked == nil {return false}
	p := palette(ctx)
	changed := false

	prev_el := sati.get_element_id(id, ctx)
	visual_on := checked^
	was_focused := false
	if prev_el.id != 0 {
		if sp, _ := sati.element_state(Switch_Anim, prev_el, ctx); sp != nil && sp.dragging {
			visual_on = sp.drag_frac >= 0.5
		}
		was_focused = sati.get_focus(ctx) == prev_el && !disabled && !pointer_only
	}

	track_bg := visual_on ? p.accent_bg : p.button_hover_bg
	if disabled {
		track_bg = with_alpha(track_bg, 0.45)
	}

	focus_border := was_focused ? sati.Border{width = sati.insets(2), color = with_alpha(p.accent_bg, 0.55)} : sati.Border{}
	if sati.box({
		width         = sati.fixed(48),
		height        = sati.fixed(26),
		color         = track_bg,
		corner_radius = sati.corners(RADIUS_PILL),
		border        = focus_border,
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled, pointer_only = pointer_only, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		if !disabled && (resp.hovered || resp.held || resp.captured) {sati.set_cursor(.Pointer, ctx)}
		bounds, has_bounds := sati.previous_bounds(el, ctx)

		sp, _ := sati.element_state(Switch_Anim, el, ctx)
		if sp != nil && !disabled {
			if resp.released && sp.dragging {
				if has_bounds {
					sp.drag_frac = clamp((resp.pointer_position.x - (bounds.x + 13)) / 22.0, 0, 1)
				}
				next_on := sp.drag_frac >= 0.5
				sp.dragging = false
				if checked^ != next_on {
					checked^ = next_on
					changed = true
				}
				sati.request_frame(ctx)
			} else if (resp.captured || resp.dragging) && has_bounds && abs(resp.pointer_position.x - resp.press_origin.x) > 4 {
				sp.dragging = true
				sp.drag_frac = clamp((resp.pointer_position.x - (bounds.x + 13)) / 22.0, 0, 1)
				sp.pos = {value = sp.drag_frac}
				sati.request_frame(ctx)
			} else if resp.activated && !sp.dragging {
				checked^ = !checked^
				changed = true
				sati.request_frame(ctx)
			} else if !resp.captured && !resp.dragging {
				sp.dragging = false
			}
		} else if resp.activated && !disabled {
			checked^ = !checked^
			changed = true
			sati.request_frame(ctx)
		}

		target: f32 = checked^ ? 1 : 0
		t_pos := target
		if sp != nil {
			if sp.dragging {
				t_pos = sp.drag_frac
			} else if !sp.init || sati.get_platform_metrics(ctx).reduced_motion {
				sp.pos = {value = target}
				sp.init = true
				t_pos = target
			} else {
				if !sati.step_spring(&sp.pos, target, sati.get_frame_dt(ctx), ADW_SPRING) {
					sati.request_frame(ctx)
				}
				t_pos = clamp(sp.pos.value, 0, 1)
			}
		}

		cx := 13 + t_pos * 22
		cy: f32 = 13
		sati.draw_circle({cx, cy + 1}, 10, {0, 0, 0, 0.18}, layer = .Foreground, ctx = ctx)
		sati.draw_circle({cx, cy}, 10, disabled ? sati.RGBA{1, 1, 1, 0.7} : sati.RGBA{1, 1, 1, 1}, layer = .Foreground, ctx = ctx)
	}
	return changed
}

check_button :: proc(
	checked: ^bool,
	label: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	if checked == nil {return false}
	p := palette(ctx)
	cb_id := id != nil ? id : sati.ID(label)
	changed := false

	if sati.box({width = sati.fit(), height = sati.fit(min = 28), child_gap = 10, alignment = {.Start, .Center}}, cb_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
		if resp.activated && !disabled {
			checked^ = !checked^
			changed = true
			sati.request_frame(ctx)
		}

		bg := checked^ ? sati.Color(disabled ? with_alpha(p.accent_bg, 0.45) : p.accent_bg) : nil
		border_col := checked^ ? p.accent_bg : (resp.hovered ? p.window_fg : with_alpha(p.window_fg, 0.30))
		if sati.box({
			width         = sati.fixed(20),
			height        = sati.fixed(20),
			color         = bg,
			corner_radius = sati.corners(5),
			border        = resp.focused && !disabled ? sati.Border{width = sati.insets(2), color = with_alpha(p.accent_bg, 0.6)} : (checked^ ? {} : sati.Border{width = sati.insets(1.5), color = border_col}),
		}, "box", ctx) {
			if checked^ {
				sati.draw_checkmark(p.accent_fg, 2.0, ctx)
			}
		}
		if len(label) > 0 {
			text(label, .Body, disabled ? p.disabled_fg : p.window_fg, ctx = ctx)
		}
	}
	return changed
}

radio_button :: proc(
	selected: bool,
	label: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	rb_id := id != nil ? id : sati.ID(label)
	activated := false

	if sati.box({width = sati.fit(), height = sati.fit(min = 28), child_gap = 10, alignment = {.Start, .Center}}, rb_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
		activated = resp.activated && !disabled

		if sati.box({width = sati.fixed(20), height = sati.fixed(20)}, "dot", ctx) {
			if selected {
				col := disabled ? with_alpha(p.accent_bg, 0.45) : p.accent_bg
				sati.draw_circle({10, 10}, 10, col, layer = .Foreground, ctx = ctx)
				sati.draw_circle({10, 10}, 4, p.accent_fg, layer = .Foreground, ctx = ctx)
			} else {
				ring := resp.hovered ? p.window_fg : with_alpha(p.window_fg, 0.30)
				sati.draw_ring({10, 10}, 9, ring, 1.5, layer = .Foreground, ctx = ctx)
			}
		}
		if len(label) > 0 {
			text(label, .Body, disabled ? p.disabled_fg : p.window_fg, ctx = ctx)
		}
	}
	return activated
}

// GTK4 / Libadwaita Scale (Slider): 4px trough + accent fill + 20px crisp white thumb.
scale :: proc(
	value: ^f32,
	min_val: f32 = 0,
	max_val: f32 = 1,
	width: sati.Axis_Sizing = {},
	disabled: bool = false,
	id: sati.ID = "adw_scale",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if value == nil {return false}
	p := palette(ctx)
	hi := max_val > min_val ? max_val : min_val + 1
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.fixed(220)
	pad_x: f32 = 12

	if sati.box({width = w, height = sati.fixed(30)}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		if !disabled && (resp.hovered || resp.captured || resp.dragging) {sati.set_cursor(.Pointer, ctx)}
		bounds, has_bounds := sati.previous_bounds(el, ctx)

		if !disabled && has_bounds && (resp.pressed || resp.captured || resp.dragging) {
			usable := max(bounds.width - pad_x * 2, 1)
			frac := clamp((resp.pointer_position.x - (bounds.x + pad_x)) / usable, 0, 1)
			next_val := min_val + frac * (hi - min_val)
			if next_val != value^ {
				value^ = next_val
				changed = true
				sati.request_frame(ctx)
			}
		}
		if !disabled && resp.focused {
			step := (hi - min_val) * 0.05
			if sati.key_pressed(.Right, el, ctx = ctx) || sati.key_pressed(.Up, el, ctx = ctx) {
				value^ = min(value^ + step, hi); changed = true; sati.request_frame(ctx)
			} else if sati.key_pressed(.Left, el, ctx = ctx) || sati.key_pressed(.Down, el, ctx = ctx) {
				value^ = max(value^ - step, min_val); changed = true; sati.request_frame(ctx)
			}
		}

		frac := clamp((value^ - min_val) / (hi - min_val), 0, 1)
		tw := has_bounds ? max(bounds.width - pad_x * 2, 1) : 196
		cy: f32 = 15
		tx := pad_x + frac * tw

		sati.draw_rect({pad_x, cy - 2, tw, 4}, p.button_hover_bg, sati.corners(2), layer = .Background, ctx = ctx)
		if frac > 0 {
			fill_col := disabled ? with_alpha(p.accent_bg, 0.45) : p.accent_bg
			sati.draw_rect({pad_x, cy - 2, frac * tw, 4}, fill_col, sati.corners(2), layer = .Background, ctx = ctx)
		}
		// Thumb with subtle border + shadow + keyboard focus ring.
		if resp.focused && !disabled {
			sati.draw_ring({tx, cy}, 12, with_alpha(p.accent_bg, 0.55), 2, layer = .Foreground, ctx = ctx)
		}
		sati.draw_circle({tx, cy + 1}, 10, {0, 0, 0, 0.22}, layer = .Foreground, ctx = ctx)
		sati.draw_circle({tx, cy}, 10, {1, 1, 1, 1}, layer = .Foreground, ctx = ctx)
		sati.draw_ring({tx, cy}, 9.5, {0, 0, 0, 0.14}, 1, layer = .Foreground, ctx = ctx)
	}
	return changed
}

// GTK4 / Libadwaita Progress Bar (6px rounded trough).
progress_bar :: proc(
	fraction: f32 = 0,
	width: sati.Axis_Sizing = {},
	id: sati.ID = "adw_progress",
	ctx: ^sati.Context = nil,
) {
	p := palette(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()
	f := clamp(fraction, 0, 1)

	if sati.box({
		width         = w,
		height        = sati.fixed(6),
		color         = p.button_hover_bg,
		corner_radius = sati.corners(3),
		clip          = {horizontal = true, vertical = true},
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		b, has_b := sati.previous_bounds(el, ctx)
		tw := has_b ? b.width : 200
		if f > 0 {
			sati.draw_rect({0, 0, tw * f, 6}, p.accent_bg, sati.corners(3), layer = .Foreground, ctx = ctx)
		}
	}
}

// GTK4 / Libadwaita Segmented Level Bar (e.g. password strength, battery, signal).
level_bar :: proc(
	value: int,
	max_segments: int = 5,
	width: sati.Axis_Sizing = {},
	id: sati.ID = "adw_level",
	ctx: ^sati.Context = nil,
) {
	if max_segments <= 0 {return}
	p := palette(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()
	v := clamp(value, 0, max_segments)

	fill_col := p.accent_bg
	ratio := f32(v) / f32(max_segments)
	if ratio <= 0.25 {
		fill_col = p.error_bg
	} else if ratio <= 0.5 {
		fill_col = p.warning_bg
	} else if ratio >= 0.8 {
		fill_col = p.success_bg
	}

	if sati.box({width = w, height = sati.fixed(6), child_gap = 3}, id, ctx) {
		for i in 0 ..< max_segments {
			if sati.box({
				width         = sati.grow(),
				height        = sati.grow(),
				color         = i < v ? fill_col : p.button_hover_bg,
				corner_radius = sati.corners(3),
			}, sati.id("seg", u64(i)), ctx) {}
		}
	}
}

// AdwSpinner: clean rotating arc.
spinner :: proc(size: f32 = 24, id: sati.ID = "adw_spinner", ctx: ^sati.Context = nil) {
	p := palette(ctx)
	if sati.box({width = sati.fixed(size), height = sati.fixed(size)}, id, ctx) {
		c := [2]f32{size * 0.5, size * 0.5}
		r := max(size * 0.5 - 2.5, 3)
		sati.draw_ring(c, r, with_alpha(p.window_fg, 0.14), 2.5, layer = .Background, ctx = ctx)
		reduced := sati.get_platform_metrics(ctx).reduced_motion
		start := reduced ? f32(0) : math.mod(f32(sati.get_frame_time(ctx)) * 5.0, math.TAU)
		if !reduced {sati.request_frame(ctx)}
		sati.draw_arc(c, r, start, math.PI * 0.65, p.window_fg, 2.5, ctx = ctx)
	}
}

// AdwAlertDialog: centered 15px-radius Libadwaita dialog with dark scrim.
@(private)
close_alert_dialog_if :: proc(
	open: ^bool,
	heading: string = "",
	body: string = "",
	id: sati.ID = "adw_alert",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		sati.close_box(ctx)
	}
}

@(deferred_in_out = close_alert_dialog_if)
alert_dialog :: proc(
	open: ^bool,
	heading: string = "",
	body: string = "",
	id: sati.ID = "adw_alert",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	p := palette(ctx)

	if !sati.open_rich_box({
		width           = sati.grow(),
		height          = sati.grow(),
		alignment       = {.Center, .Center},
		color           = {0, 0, 0, 0.42},
		consume_pointer = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 100,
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

	borders := [1]sati.Border{{width = sati.insets(1), color = p.border}}
	shadows := [1]sati.Shadow{{color = {0, 0, 0, p.is_dark ? 0.55 : 0.22}, offset = {0, 8}, blur = 28}}

	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.fit(min = 320, max = 420),
		height           = sati.fit(),
		padding          = sati.insets(24),
		child_gap        = 12,
		alignment        = {.Center, .Start},
		color            = p.dialog_bg,
		corner_radius    = sati.corners(RADIUS_DIALOG),
		border           = borders[:],
		shadow           = shadows[:],
		consume_pointer  = true,
	}, "dialog", ctx) {
		sati.close_box(ctx)
		return false
	}

	if len(heading) > 0 {
		text(heading, .Title_2, p.dialog_fg, alignment = .Center, ctx = ctx)
	}
	if len(body) > 0 {
		text(body, .Body, p.dim_fg, alignment = .Center, wrap_mode = .Words, ctx = ctx)
	}
	return true
}

// AdwToast: dark translucent floating pill at bottom-center with optional action & close button.
toast :: proc(
	title: string,
	action_label: string = "",
	id: sati.ID = "adw_toast",
	ctx: ^sati.Context = nil,
) -> (action_clicked: bool, dismissed: bool) {
	p := palette(ctx)
	shadows := [1]sati.Shadow{{color = {0, 0, 0, 0.30}, offset = {0, 4}, blur = 14}}

	if sati.rich_box({
		width           = sati.fit(min = 240, max = 520),
		height          = sati.fit(min = 42),
		padding         = {left = 18, right = 8, top = 6, bottom = 6},
		child_gap       = 10,
		alignment       = {.Start, .Center},
		color           = p.toast_bg,
		corner_radius   = sati.corners(RADIUS_PILL),
		shadow          = shadows[:],
		consume_pointer = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Center, .End},
			self_alignment   = {.Center, .End},
			offset           = {0, -20},
			z_index          = 90,
		},
	}, id, ctx) {
		if sati.box({width = sati.grow()}, "lbl", ctx) {
			text(title, .Body, p.toast_fg, ctx = ctx)
		}
		if len(action_label) > 0 {
			act_prev := sati.get_element_id("act", ctx)
			ar := act_prev.id != 0 ? sati.interact(act_prev, {}, ctx) : sati.Response{}
			abg := ar.held ? sati.RGBA{1, 1, 1, 0.25} : (ar.hovered ? sati.RGBA{1, 1, 1, 0.16} : sati.RGBA{1, 1, 1, 0.10})
			if sati.box({
				width         = sati.fit(),
				height        = sati.fixed(30),
				padding       = {left = 12, right = 12},
				alignment     = {.Center, .Center},
				color         = abg,
				corner_radius = sati.corners(RADIUS_PILL),
			}, "act", ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				text(action_label, .Caption_Heading, p.toast_fg, ctx = ctx)
				action_clicked = resp.activated
			}
		}
		cls_prev := sati.get_element_id("cls", ctx)
		cr := cls_prev.id != 0 ? sati.interact(cls_prev, {}, ctx) : sati.Response{}
		cbg := cr.held ? sati.Color(sati.RGBA{1, 1, 1, 0.22}) : (cr.hovered ? sati.Color(sati.RGBA{1, 1, 1, 0.12}) : nil)
		if sati.box({
			width         = sati.fixed(28),
			height        = sati.fixed(28),
			alignment     = {.Center, .Center},
			color         = cbg,
			corner_radius = sati.corners(RADIUS_PILL),
		}, "cls", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {}, ctx)
			if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
			if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, "x", ctx) {
				sati.draw_cross(p.toast_fg, 1.6, ctx)
			}
			dismissed = resp.activated
		}
	}
	return action_clicked, dismissed
}
