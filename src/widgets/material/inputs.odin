package material

import "core:fmt"
import "core:math"
import sati "../.."

// Material Design 3 Inputs & Selection Controls:
// - Text Field (Filled & Outlined with animated floating label + supporting/error text)
// - Checkbox (with indeterminate state)
// - Switch (M3 52x32dp pill with spring-animated thumb growth)
// - Radio Button
// - Slider (continuous or discrete steps, drag + click-to-seek + keyboard arrows)
// - Linear & Circular Progress Indicators (determinate & indeterminate)

Text_Field_Variant :: enum u8 {
	Filled,
	Outlined,
}

Text_Field_Config :: struct {
	variant:         Text_Field_Variant,
	label:           string,
	placeholder:     string,
	supporting_text: string,
	error_text:      string,
	leading_icon:    string,
	trailing_icon:   string,
	surface_color:   sati.Color, // Background behind Outlined floating label notch (defaults to scheme().surface).
	width:           sati.Axis_Sizing,
	password:        bool,
	read_only:       bool,
	disabled:        bool,
	multiline:       bool,
	max_bytes:       int,
}

@(private)
Text_Field_Anim :: struct {
	focused: bool,
	label_t: f32, // 0 = resting inside field, 1 = floated to top
}

text_field :: proc(
	buffer: ^[dynamic]u8,
	config: Text_Field_Config = {},
	id: sati.ID = "text_field",
	ctx: ^sati.Context = nil,
) -> sati.Text_Input_Result {
	if buffer == nil {return {}}
	s := scheme(ctx)
	t := get_theme(ctx)
	has_error := len(config.error_text) > 0

	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fixed(280)
	h := config.multiline ? sati.fit(min = 88) : sati.fixed(max(56 + density_delta(ctx), 46))
	res: sati.Text_Input_Result

	if sati.box({
		layout_direction = .TopToBottom,
		width            = w,
		height           = sati.fit(),
		child_gap        = 4,
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		anim, _ := sati.element_state(Text_Field_Anim, el, ctx)
		was_focused := anim != nil && anim.focused
		has_value := len(buffer^) > 0 || len(config.placeholder) > 0
		should_float := was_focused || has_value

		label_t := sati.animate_bool(el, should_float, 150, ctx)
		if anim != nil {anim.label_t = label_t}

		accent_col := has_error ? s.error : s.primary
		label_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (has_error ? s.error : (was_focused ? s.primary : s.on_surface_variant))
		indicator_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (has_error ? s.error : (was_focused ? s.primary : s.on_surface_variant))
		outline_col := config.disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : (has_error ? s.error : (was_focused ? s.primary : s.outline))
		indicator_w: f32 = was_focused ? 2 : 1

		if config.variant == .Filled {
			bg := config.disabled ? with_alpha(s.on_surface, 0.04) : s.surface_container_highest
			if sati.rich_box({
				width         = sati.grow(),
				height        = h,
				padding       = {left = 16, right = 16, top = 8, bottom = 8},
				child_gap     = 12,
				alignment     = {.Start, .Center},
				color         = bg,
				corner_radius = {top_left = 4, top_right = 4},
			}, "field", ctx) {
				fld_el := sati.get_element_id(ctx = ctx)
				fld_resp := sati.interact(fld_el, {disabled = config.disabled, pointer_only = true}, ctx)
				if fld_resp.pressed && !config.disabled {
					sati.set_focus(sati.get_element_id("input", ctx), true, ctx)
				}
				if b, ok := sati.previous_bounds(fld_el, ctx); ok && b.width > 0 {
					sati.draw_rect({0, b.height - indicator_w, b.width, indicator_w}, indicator_col, layer = .Foreground, ctx = ctx)
				}
				if len(config.leading_icon) > 0 {
					text(config.leading_icon, .Title_Medium, s.on_surface_variant, ctx = ctx)
				}
				if sati.box({
					layout_direction = .TopToBottom,
					width            = sati.grow(),
					height           = sati.grow(),
					child_gap        = 2,
				}, "inner", ctx) {
					if len(config.label) > 0 {
						role: Type_Role = label_t >= 0.5 ? .Body_Small : .Body_Large
						text(config.label, role, label_col, ctx = ctx)
					}
					in_cfg := sati.DEFAULT_TEXT_INPUT
					in_cfg.explicit_style = true
					in_cfg.width = sati.grow()
					in_cfg.height = config.multiline ? sati.grow() : sati.fixed(22)
					in_cfg.padding = {}
					in_cfg.color = nil
					in_cfg.border = {}
					in_cfg.font = t.font_regular
					in_cfg.font_size = TYPE_SCALE[.Body_Large].font_size
					in_cfg.line_height = TYPE_SCALE[.Body_Large].line_height
					in_cfg.text_color = config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface
					in_cfg.placeholder = config.placeholder
					in_cfg.placeholder_color = s.on_surface_variant
					in_cfg.caret_color = accent_col
					in_cfg.selection_color = with_alpha(s.primary, 0.28)
					in_cfg.password = config.password
					in_cfg.read_only = config.read_only
					in_cfg.disabled = config.disabled
					in_cfg.multiline = config.multiline
					in_cfg.wrap_words = config.multiline
					in_cfg.max_bytes = config.max_bytes
					res = sati.text_input(buffer, in_cfg, "input", ctx)
				}
				if len(config.trailing_icon) > 0 {
					text(config.trailing_icon, .Title_Medium, has_error ? s.error : s.on_surface_variant, ctx = ctx)
				}
			}
		} else {
			borders := [1]sati.Border{{width = sati.insets(indicator_w), color = outline_col}}
			notch_bg := config.surface_color != nil ? config.surface_color : sati.Color(s.surface)
			if sati.rich_box({
				width         = sati.grow(),
				height        = h,
				padding       = {left = 16, right = 16, top = 8, bottom = 8},
				child_gap     = 12,
				alignment     = {.Start, .Center},
				corner_radius = shape_corners(.Extra_Small),
				border        = borders[:],
			}, "field", ctx) {
				fld_el := sati.get_element_id(ctx = ctx)
				fld_resp := sati.interact(fld_el, {disabled = config.disabled, pointer_only = true}, ctx)
				if fld_resp.pressed && !config.disabled {
					sati.set_focus(sati.get_element_id("input", ctx), true, ctx)
				}
				if len(config.label) > 0 && label_t > 0.05 {
					if sati.rich_box({
						width   = sati.fit(),
						height  = sati.fit(),
						padding = {left = 4, right = 4},
						color   = notch_bg,
						floating = {
							anchor           = .Parent,
							target_alignment = {.Start, .Start},
							self_alignment   = {.Start, .Center},
							offset           = {12, 0},
						},
					}, "notch_label", ctx) {
						text(config.label, .Body_Small, label_col, ctx = ctx)
					}
				}
				if len(config.leading_icon) > 0 {
					text(config.leading_icon, .Title_Medium, s.on_surface_variant, ctx = ctx)
				}
				in_cfg := sati.DEFAULT_TEXT_INPUT
				in_cfg.explicit_style = true
				in_cfg.width = sati.grow()
				in_cfg.height = config.multiline ? sati.grow() : sati.fixed(24)
				in_cfg.padding = {}
				in_cfg.color = nil
				in_cfg.border = {}
				in_cfg.font = t.font_regular
				in_cfg.font_size = TYPE_SCALE[.Body_Large].font_size
				in_cfg.line_height = TYPE_SCALE[.Body_Large].line_height
				in_cfg.text_color = config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface
				in_cfg.placeholder = (label_t <= 0.05 && len(config.label) > 0) ? config.label : config.placeholder
				in_cfg.placeholder_color = s.on_surface_variant
				in_cfg.caret_color = accent_col
				in_cfg.selection_color = with_alpha(s.primary, 0.28)
				in_cfg.password = config.password
				in_cfg.read_only = config.read_only
				in_cfg.disabled = config.disabled
				in_cfg.multiline = config.multiline
				in_cfg.wrap_words = config.multiline
				in_cfg.max_bytes = config.max_bytes
				res = sati.text_input(buffer, in_cfg, "input", ctx)
				if len(config.trailing_icon) > 0 {
					text(config.trailing_icon, .Title_Medium, has_error ? s.error : s.on_surface_variant, ctx = ctx)
				}
			}
		}

		helper := has_error ? config.error_text : config.supporting_text
		if len(helper) > 0 || config.max_bytes > 0 {
			if sati.box({width = sati.grow(), padding = {left = 16, right = 16}, child_gap = 8}, "helper", ctx) {
				if sati.box({width = sati.grow()}, "htxt", ctx) {
					if len(helper) > 0 {
						text(helper, .Body_Small, has_error ? s.error : s.on_surface_variant, ctx = ctx)
					}
				}
				if config.max_bytes > 0 {
					text(fmt.tprintf("%d/%d", len(buffer^), config.max_bytes), .Body_Small, has_error ? s.error : s.on_surface_variant, ctx = ctx)
				}
			}
		}

		if anim != nil && anim.focused != res.focused {
			anim.focused = res.focused
			sati.request_frame(ctx)
		}
	}
	return res
}

Checkbox_Config :: struct {
	label:         string,
	indeterminate: bool,
	error:         bool,
	disabled:      bool,
}

checkbox :: proc(
	checked: ^bool,
	config: Checkbox_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	if checked == nil {return false}
	s := scheme(ctx)
	cb_id := id != nil ? id : sati.ID(config.label)
	changed := false

	if sati.box({
		width     = sati.fit(),
		height    = sati.fit(min = 40),
		child_gap = 8,
		alignment = {.Start, .Center},
	}, cb_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		if resp.activated && !config.disabled {
			checked^ = !checked^
			changed = true
			sati.request_frame(ctx)
		}

		active := checked^ || config.indeterminate
		accent := config.error ? s.error : s.primary
		on_accent := config.error ? s.on_error : s.on_primary

		box_bg: sati.Color
		border_col := config.error ? s.error : s.on_surface_variant
		check_col := on_accent
		if config.disabled {
			if active {
				box_bg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
				check_col = s.surface
			} else {
				border_col = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
			}
		} else if active {
			box_bg = accent
			border_col = accent
		}

		halo_col := active ? accent : s.on_surface
		if sati.rich_box({
			width         = sati.fixed(40),
			height        = sati.fixed(40),
			alignment     = {.Center, .Center},
			corner_radius = shape_corners(.Full),
			clip          = {horizontal = true, vertical = true},
			overlay_color = state_layer_color(halo_col, resp, config.disabled),
		}, "halo", ctx) {
			if sati.box({
				width         = sati.fixed(18),
				height        = sati.fixed(18),
				color         = box_bg,
				corner_radius = sati.corners(2),
				border        = active ? {} : sati.Border{width = sati.insets(2), color = border_col},
			}, "box", ctx) {
				if config.indeterminate {
					sati.draw_rect({4, 8, 10, 2}, check_col, sati.corners(1), layer = .Foreground, ctx = ctx)
				} else if checked^ {
					sati.draw_checkmark(check_col, 2.0, ctx)
				}
			}
		}
		if len(config.label) > 0 {
			lbl_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface
			text(config.label, .Body_Medium, lbl_col, ctx = ctx)
		}
	}
	return changed
}

Switch_Config :: struct {
	label:      string,
	show_icons: bool,
	disabled:   bool,
}

@(private)
Switch_Spring :: struct {
	pos:       sati.Spring_F32,
	init:      bool,
	dragging:  bool,
	drag_frac: f32,
}

// M3 Switch: 52x32dp pill track with spring-animated thumb and horizontal thumb dragging.
switch_toggle :: proc(
	checked: ^bool,
	config: Switch_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	if checked == nil {return false}
	s := scheme(ctx)
	sw_id := id != nil ? id : sati.ID(config.label)
	changed := false

	if sati.box({
		width     = sati.fit(),
		height    = sati.fit(min = 40),
		child_gap = 12,
		alignment = {.Start, .Center},
	}, sw_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		if !config.disabled && (resp.hovered || resp.held || resp.captured) {
			sati.set_cursor(.Pointer, ctx)
		}

		bounds, has_bounds := sati.previous_bounds(el, ctx)
		sp, _ := sati.element_state(Switch_Spring, el, ctx)
		if sp != nil && !config.disabled {
			if resp.released && sp.dragging {
				if has_bounds {
					sp.drag_frac = clamp((resp.pointer_position.x - (bounds.x + 16)) / 20.0, 0, 1)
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
				sp.drag_frac = clamp((resp.pointer_position.x - (bounds.x + 16)) / 20.0, 0, 1)
				sp.pos = {value = sp.drag_frac}
				sati.request_frame(ctx)
			} else if resp.activated && !sp.dragging {
				checked^ = !checked^
				changed = true
				sati.request_frame(ctx)
			} else if !resp.captured && !resp.dragging {
				sp.dragging = false
			}
		} else if resp.activated && !config.disabled {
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
				settled := sati.step_spring(&sp.pos, target, sati.get_frame_dt(ctx), {duration = 0.24, bounce = 0.15})
				if !settled {sati.request_frame(ctx)}
				t_pos = clamp(sp.pos.value, 0, 1)
			}
		}

		on := sp != nil && sp.dragging ? (sp.drag_frac >= 0.5) : checked^
		track_bg: sati.RGBA
		track_border: sati.Border
		thumb_col: sati.RGBA
		icon_col: sati.RGBA

		if config.disabled {
			track_bg = on ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : with_alpha(s.surface_container_highest, DISABLED_CONT_ALPHA)
			if !on {
				track_border = {width = sati.insets(2), color = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)}
			}
			thumb_col = on ? s.surface : with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
			icon_col = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		} else if on {
			track_bg = s.primary
			thumb_col = resp.held || resp.hovered ? s.primary_container : s.on_primary
			icon_col = s.on_primary_container
		} else {
			track_bg = s.surface_container_highest
			track_border = {width = sati.insets(2), color = s.outline}
			thumb_col = resp.held || resp.hovered ? s.on_surface_variant : s.outline
			icon_col = s.surface_container_highest
		}

		if sati.box({
			width         = sati.fixed(52),
			height        = sati.fixed(32),
			color         = track_bg,
			corner_radius = shape_corners(.Full),
			border        = track_border,
		}, "track", ctx) {
			base_diam: f32 = on ? 24 : (config.show_icons ? 24 : 16)
			diam: f32 = (!config.disabled && resp.held) ? 28 : base_diam
			cx := 16 + t_pos * 20
			cy: f32 = 16
			if !config.disabled && (resp.hovered || resp.held || resp.focused) {
				halo := state_layer_color(on ? s.primary : s.on_surface, resp, false)
				if halo != nil {
					sati.draw_circle({cx, cy}, 20, halo, layer = .Foreground, ctx = ctx)
				}
			}
			sati.draw_circle({cx, cy}, diam * 0.5, thumb_col, layer = .Foreground, ctx = ctx)
			if config.show_icons && on {
				pts := [3][2]f32{
					{cx - 4.5, cy + 0.2},
					{cx - 1.2, cy + 3.6},
					{cx + 5.0, cy - 3.4},
				}
				sati.draw_polyline(pts[:], icon_col, 1.8, ctx = ctx)
			}
		}
		if len(config.label) > 0 {
			lbl_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface
			text(config.label, .Body_Medium, lbl_col, ctx = ctx)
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
	s := scheme(ctx)
	rb_id := id != nil ? id : sati.ID(label)
	activated := false

	ring_col := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (selected ? s.primary : s.on_surface_variant)
	halo_col := selected ? s.primary : s.on_surface

	if sati.box({
		width     = sati.fit(),
		height    = sati.fit(min = 40),
		child_gap = 8,
		alignment = {.Start, .Center},
	}, rb_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		activated = resp.activated && !disabled

		if sati.rich_box({
			width         = sati.fixed(40),
			height        = sati.fixed(40),
			alignment     = {.Center, .Center},
			corner_radius = shape_corners(.Full),
			clip          = {horizontal = true, vertical = true},
			overlay_color = state_layer_color(halo_col, resp, disabled),
		}, "halo", ctx) {
			sati.draw_ring({20, 20}, 9, ring_col, 2, layer = .Foreground, ctx = ctx)
			if selected {
				sati.draw_circle({20, 20}, 5, ring_col, layer = .Foreground, ctx = ctx)
			}
		}
		if len(label) > 0 {
			lbl_col := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface
			text(label, .Body_Medium, lbl_col, ctx = ctx)
		}
	}
	return activated
}

Slider_Config :: struct {
	min_value: f32,
	max_value: f32,
	steps:     int,
	width:     sati.Axis_Sizing,
	height:    sati.Axis_Sizing, // used when vertical = true (defaults to 180dp)
	centered:  bool,             // M3 centered slider (active fill grows outward from midpoint)
	vertical:  bool,             // M3 vertical orientation slider
	disabled:  bool,
}

slider :: proc(
	value: ^f32,
	config: Slider_Config = {min_value = 0, max_value = 1},
	id: sati.ID = "slider",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if value == nil {return false}
	s := scheme(ctx)
	lo := config.min_value
	hi := config.max_value > lo ? config.max_value : lo + 1
	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fixed(220)
	pad_x: f32 = 12

	active_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.primary
	inactive_col := config.disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : s.surface_container_highest
	thumb_col := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.primary

	if config.vertical {
		vh := config.height.mode != .Fit || config.height.min > 0 || config.height.max > 0 ? config.height : sati.fixed(180)
		pad_y: f32 = 12
		if sati.box({width = sati.fixed(40), height = vh}, id, ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = config.disabled, captures_touch_drag = true, touch_drag_axis = .Vertical}, ctx)
			if !config.disabled && (resp.hovered || resp.captured || resp.dragging) {
				sati.set_cursor(.Pointer, ctx)
			}
			bounds, has_bounds := sati.previous_bounds(el, ctx)
			if !config.disabled && has_bounds && (resp.pressed || resp.captured || resp.dragging) {
				usable := max(bounds.height - pad_y * 2, 1)
				frac := 1 - clamp((resp.pointer_position.y - (bounds.y + pad_y)) / usable, 0, 1)
				if config.steps > 0 {frac = math.round(frac * f32(config.steps)) / f32(config.steps)}
				next_val := lo + frac * (hi - lo)
				if next_val != value^ {
					value^ = next_val
					changed = true
					sati.request_frame(ctx)
				}
			}
			frac := clamp((value^ - lo) / (hi - lo), 0, 1)
			track_h := has_bounds ? max(bounds.height - pad_y * 2, 1) : 156
			cx: f32 = 20
			thumb_y := math.round(pad_y + (1 - frac) * track_h)
			gap_half: f32 = 6
			if thumb_y - gap_half > pad_y {
				sati.draw_rect({cx - 6, pad_y, 12, (thumb_y - gap_half) - pad_y}, inactive_col, {top_left = 6, top_right = 6, bottom_left = 2, bottom_right = 2}, layer = .Background, ctx = ctx)
			}
			bot_end := pad_y + track_h
			if thumb_y + gap_half < bot_end {
				sati.draw_rect({cx - 6, thumb_y + gap_half, 12, bot_end - (thumb_y + gap_half)}, active_col, {top_left = 2, top_right = 2, bottom_left = 6, bottom_right = 6}, layer = .Background, ctx = ctx)
			}
			v_pressed := !config.disabled && (resp.held || resp.captured || resp.dragging)
			handle_h: f32 = v_pressed ? 2 : 4
			handle_r: f32 = v_pressed ? 1 : 2
			sati.draw_rect({cx - 16, thumb_y - handle_h * 0.5, 32, handle_h}, thumb_col, sati.corners(handle_r), layer = .Foreground, ctx = ctx)
		}
		return changed
	}

	if sati.box({width = w, height = sati.fixed(40)}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		if !config.disabled && (resp.hovered || resp.captured || resp.dragging) {
			sati.set_cursor(.Pointer, ctx)
		}

		bounds, has_bounds := sati.previous_bounds(el, ctx)
		if !config.disabled && has_bounds && (resp.pressed || resp.captured || resp.dragging) {
			usable := max(bounds.width - pad_x * 2, 1)
			frac := clamp((resp.pointer_position.x - (bounds.x + pad_x)) / usable, 0, 1)
			if config.steps > 0 {
				frac = math.round(frac * f32(config.steps)) / f32(config.steps)
			}
			next_val := lo + frac * (hi - lo)
			if next_val != value^ {
				value^ = next_val
				changed = true
				sati.request_frame(ctx)
			}
		}
		if !config.disabled && resp.focused {
			step_delta := config.steps > 0 ? (hi - lo) / f32(config.steps) : (hi - lo) * 0.05
			if sati.key_pressed(.Right, el, ctx = ctx) || sati.key_pressed(.Up, el, ctx = ctx) {
				next_val := min(value^ + step_delta, hi)
				if next_val != value^ {
					value^ = next_val
					changed = true
					sati.request_frame(ctx)
				}
			} else if sati.key_pressed(.Left, el, ctx = ctx) || sati.key_pressed(.Down, el, ctx = ctx) {
				next_val := max(value^ - step_delta, lo)
				if next_val != value^ {
					value^ = next_val
					changed = true
					sati.request_frame(ctx)
				}
			}
		}

		frac := clamp((value^ - lo) / (hi - lo), 0, 1)
		track_w := has_bounds ? max(bounds.width - pad_x * 2, 1) : 196
		cy: f32 = 20
		thumb_x := math.round(pad_x + frac * track_w)
		// M3 2024+ Slider: 12dp track with 6dp gap around 4x32dp vertical pill handle + floating value pill while dragging.
		gap_half: f32 = 6
		track_end := pad_x + track_w
		if config.centered {
			mid_x := pad_x + track_w * 0.5
			sati.draw_rect({pad_x, cy - 6, track_w, 12}, inactive_col, sati.corners(6), layer = .Background, ctx = ctx)
			if thumb_x > mid_x + gap_half {
				sati.draw_rect({mid_x, cy - 6, thumb_x - gap_half - mid_x, 12}, active_col, {top_right = 2, bottom_right = 2}, layer = .Background, ctx = ctx)
			} else if thumb_x < mid_x - gap_half {
				sati.draw_rect({thumb_x + gap_half, cy - 6, mid_x - (thumb_x + gap_half), 12}, active_col, {top_left = 2, bottom_left = 2}, layer = .Background, ctx = ctx)
			}
			sati.draw_circle({mid_x, cy}, 2.5, s.on_surface_variant, layer = .Foreground, ctx = ctx)
		} else {
			active_end := thumb_x - gap_half
			if active_end > pad_x {
				sati.draw_rect({pad_x, cy - 6, active_end - pad_x, 12}, active_col, {top_left = 6, bottom_left = 6, top_right = 2, bottom_right = 2}, layer = .Background, ctx = ctx)
			}
			inactive_start := thumb_x + gap_half
			if inactive_start < track_end {
				sati.draw_rect({inactive_start, cy - 6, track_end - inactive_start, 12}, inactive_col, {top_left = 2, bottom_left = 2, top_right = 6, bottom_right = 6}, layer = .Background, ctx = ctx)
			}
		}
		if config.steps > 0 && config.steps <= 20 {
			for i in 0 ..= config.steps {
				tf := f32(i) / f32(config.steps)
				tx := pad_x + 6 + tf * max(track_w - 12, 0)
				if abs(tx - thumb_x) < gap_half + 2 {continue}
				tick_col := tf <= frac ? with_alpha(s.on_primary, 0.55) : with_alpha(s.on_surface_variant, 0.55)
				sati.draw_circle({tx, cy}, 2, tick_col, layer = .Foreground, ctx = ctx)
			}
		}
		is_pressed := !config.disabled && (resp.held || resp.captured || resp.dragging)
		handle_w: f32 = is_pressed ? 2 : 4
		handle_r: f32 = is_pressed ? 1 : 2
		sati.draw_rect({thumb_x - handle_w * 0.5, cy - 16, handle_w, 32}, thumb_col, sati.corners(handle_r), layer = .Foreground, ctx = ctx)
		if is_pressed {
			if sati.rich_box({
				width         = sati.fit(min = 34),
				height        = sati.fixed(26),
				padding       = {left = 8, right = 8},
				alignment     = {.Center, .Center},
				color         = s.inverse_surface,
				corner_radius = shape_corners(.Full),
				floating = {
					anchor           = .Parent,
					target_alignment = {.Start, .Start},
					self_alignment   = {.Center, .End},
					offset           = {thumb_x, -6},
					z_index          = 70,
				},
			}, "val_pill", ctx) {
				text(fmt.tprintf("%.0f%%", frac * 100), .Label_Medium, s.inverse_on_surface, ctx = ctx)
			}
		}
	}
	return changed
}

// M3 Linear Progress Indicator (4dp height, determinate or animated indeterminate).
linear_progress :: proc(
	progress: f32 = 0,
	indeterminate: bool = false,
	width: sati.Axis_Sizing = {},
	id: sati.ID = "linear_progress",
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()

	if sati.box({
		width         = w,
		height        = sati.fixed(4),
		color         = s.surface_container_highest,
		corner_radius = shape_corners(.Full),
		clip          = {horizontal = true, vertical = true},
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		bounds, has_bounds := sati.previous_bounds(el, ctx)
		tw := has_bounds ? bounds.width : 200
		if indeterminate {
			t := f32(math.mod(sati.get_frame_time(ctx) * 0.85, 1.0))
			seg_w := tw * 0.35
			x := -seg_w + t * (tw + seg_w)
			sati.draw_rect({x, 0, seg_w, 4}, s.primary, sati.corners(2), layer = .Foreground, ctx = ctx)
			if !sati.get_platform_metrics(ctx).reduced_motion {
				sati.request_frame(ctx)
			}
		} else {
			p := clamp(progress, 0, 1)
			if p > 0 {
				sati.draw_rect({0, 0, tw * p, 4}, s.primary, sati.corners(2), layer = .Foreground, ctx = ctx)
			}
		}
	}
}

// M3 Circular Progress Indicator (40dp default, determinate or animated indeterminate).
circular_progress :: proc(
	progress: f32 = 0,
	indeterminate: bool = false,
	size: f32 = 40,
	thickness: f32 = 4,
	id: sati.ID = "circular_progress",
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	if sati.box({width = sati.fixed(size), height = sati.fixed(size)}, id, ctx) {
		c := [2]f32{size * 0.5, size * 0.5}
		r := max(size * 0.5 - thickness * 0.5 - 1, 2)
		if indeterminate {
			t := f32(sati.get_frame_time(ctx))
			start := math.mod(t * 4.2, math.TAU)
			sweep := f32(0.8 + 1.9 * (0.5 + 0.5 * math.sin(t * 2.6)))
			sati.draw_arc(c, r, start, sweep, s.primary, thickness, ctx = ctx)
			if !sati.get_platform_metrics(ctx).reduced_motion {
				sati.request_frame(ctx)
			}
		} else {
			sati.draw_ring(c, r, s.surface_container_highest, thickness, layer = .Background, ctx = ctx)
			p := clamp(progress, 0, 1)
			if p > 0 {
				sati.draw_arc(c, r, -math.PI * 0.5, p * math.TAU, s.primary, thickness, ctx = ctx)
			}
		}
	}
}
