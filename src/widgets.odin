package sati

import "core:math"

Control_Colors :: struct {
	color_hovered, color_pressed, color_focused, color_focus_border: Color,
}

Button_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
}

DEFAULT_BUTTON :: Button_Config{
	height    = {mode = .Fixed, value = 32},
	padding   = {left = 13, right = 13, top = 1, bottom = 1},
	alignment = {x = .Center, y = .Center},
}

Button_Scope :: struct {
	opened:   bool,
	response: Response,
	ink:      RGBA,
}

// Draw the contents of a single button inside this scope. Its children share the
// button's activation; use sibling buttons for independently clickable content.
@(deferred_in_out = button_content_end)
button_content :: proc(config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> Button_Scope {
	return open_button(config, id, ctx)
}

@(private)
button_content_end :: proc(_: Button_Config, _: ID, ctx: ^Context, scope: Button_Scope) {
	close_button(scope, ctx)
}

open_button :: proc(config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> Button_Scope {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return {}}
	response := interact(element, config.interaction, ctx)
	style, foreground, border_color := resolve_button_style(config, get_palette(ctx), response)
	border := [1]Border{{width = insets(1), color = border_color}}
	if len(style.border) == 0 {style.border = border[:]}
	if !configure_open_element(state, style) {
		close_element(state)
		return {}
	}
	apply_control_cursor(config.disabled, response, ctx)
	return {opened = true, response = response, ink = foreground}
}

close_button :: proc(scope: Button_Scope, ctx: ^Context = nil) {
	if scope.opened {close_element(get_context_state(ctx))}
}

button :: proc(label: string, config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> bool {
	scope := button_content(config, id, ctx)
	if !scope.opened {return false}
	if label != "" {text(label, {color = scope.ink, font_size = 12}, ctx)}
	return scope.response.activated
}

@(private)
apply_control_cursor :: proc(disabled: bool, response: Response, ctx: ^Context) {
	if response.hovered {
		set_cursor(disabled ? .Not_Allowed : .Pointer, ctx)
	}
}

@(private)
apply_draggable_cursor :: proc(disabled: bool, response: Response, ctx: ^Context) {
	if disabled {
		if response.hovered {set_cursor(.Not_Allowed, ctx)}
		return
	}
	if response.captured || response.dragging {
		set_cursor(.Grabbing, ctx)
	} else if response.hovered {
		set_cursor(.Grab, ctx)
	}
}

@(private)
resolve_button_style :: proc(
	config: Button_Config,
	theme: Theme_Palette,
	response: Response,
) -> (Box_Config, RGBA, Color) {
	style := config.box
	fill, border, foreground := button_colors(theme, config.disabled, response.hovered, response.held)
	style.color = fill
	if !config.disabled {
		if response.held && config.color_pressed != nil {
			style.color = config.color_pressed
		} else if response.focused && config.color_focused != nil {
			style.color = config.color_focused
		} else if response.hovered && config.color_hovered != nil {
			style.color = config.color_hovered
		} else if !response.held && !response.hovered && config.color != nil {
			style.color = config.color
		}
	}
	border_color: Color = border
	if response.focused {
		border_color = config.color_focus_border != nil ? config.color_focus_border : Color(theme.color_focus_border)
	}
	return style, foreground, border_color
}

@(private)
button_colors :: proc(theme: Theme_Palette, disabled, hovered, held: bool) ->
	(fill, border, label: RGBA) {
	if disabled {return theme.color_sidebar, theme.color_line, theme.color_text_disabled}
	fill, border, label = theme.color_surface, theme.color_border, theme.color_text
	if hovered {fill, border, label = theme.color_hovered, theme.color_border_hovered, theme.color_text_bright}
	if held {fill, border = theme.color_pressed, theme.color_menu_border}
	return
}

@(private)
control_border_color :: proc(
	theme: Theme_Palette,
	colors: Control_Colors,
	disabled: bool,
	response: Response,
) -> Color {
	if disabled {return theme.color_line}
	if response.focused {
		return colors.color_focus_border != nil ? colors.color_focus_border : Color(theme.color_focus_border)
	}
	if response.held {return theme.color_menu_border}
	if response.hovered {return theme.color_border_hovered}
	return theme.color_border
}

@(private)
control_label_color :: proc(theme: Theme_Palette, disabled, hovered: bool) -> RGBA {
	if disabled {return theme.color_text_disabled}
	return hovered ? theme.color_text_bright : theme.color_text
}

Checkbox_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_checked:     Color,
	box_size:          f32,
}

DEFAULT_CHECKBOX :: Checkbox_Config{
	alignment = {y = .Center},
	child_gap = 8,
	padding   = {top = 2, bottom = 2},
	box_size  = 16,
}

checkbox :: proc(
	label: string,
	value: ^bool,
	config: Checkbox_Config = DEFAULT_CHECKBOX,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	response := interact(element, config.interaction, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if !configure_open_element(state, style) {return false}

	changed := false
	if value != nil && response.activated && !config.disabled {
		value^ = !value^
		changed = true
		request_frame(ctx)
	}

	palette := get_palette(ctx)
	box_size := config.box_size > 0 ? config.box_size : 16
	checked := value != nil && value^
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	border := [1]Border{{width = insets(1), color = border_color}}
	track_color: Color = config.disabled ? palette.color_sidebar : palette.color_input

	{
		box_fill: Color = track_color
		if checked {
			box_fill = config.disabled ? Color(palette.color_sidebar) : (config.color_checked != nil ? config.color_checked : Color(palette.color_accent))
		}
		box({
			width  = fixed(box_size),
			height = fixed(box_size),
			color  = box_fill,
			border = border[:],
		}, nil, ctx)
		if checked {
			mark_color: Color = config.disabled ? palette.color_text_disabled : palette.color_background
			draw_checkmark(mark_color, 2, ctx)
		}
	}

	if label != "" {
		text(label, {color = control_label_color(palette, config.disabled, response.hovered), font_size = 12}, ctx)
	}
	apply_control_cursor(config.disabled, response, ctx)
	return changed
}

Toggle_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_checked:     Color,
	color_thumb:       Color,
	track_width:       f32,
	track_height:      f32,
	drag_to_toggle:    bool,
}

DEFAULT_TOGGLE :: Toggle_Config{
	alignment    = {y = .Center},
	child_gap    = 8,
	padding      = {top = 2, bottom = 2},
	track_width  = 32,
	track_height = 16,
	drag_to_toggle = true,
}

@(private)
Toggle_Drag :: struct {
	motion: Spring_F32,
	origin_fraction: f32,
	armed, moved: bool,
}

toggle :: proc(
	label: string,
	value: ^bool,
	config: Toggle_Config = DEFAULT_TOGGLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	can_drag := config.drag_to_toggle && config.activate_on != .Press && value != nil && !config.disabled
	interaction := config.interaction
	if can_drag {
		interaction.captures_touch_drag = true
		interaction.touch_drag_axis = .Horizontal
	}
	response := interact(element, interaction, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if !configure_open_element(state, style) {return false}

	palette := get_palette(ctx)
	track_w := config.track_width > 0 ? config.track_width : 32
	track_h := config.track_height > 0 ? config.track_height : 16
	thumb_size := max(track_h - 4, 4)
	travel := max(track_w - 4 - thumb_size, 0)
	track_id := child_id(element, "track", ctx = ctx)
	next := value != nil && value^
	fraction: f32 = next ? 1 : 0
	drag: ^Toggle_Drag
	if can_drag && travel > 0 {
		created: bool
		drag, created = element_state(Toggle_Drag, element, ctx = ctx)
		if drag != nil && created {drag.motion.value = fraction}
	}
	if drag != nil {
		if response.pressed {
			track, found := previous_bounds(track_id, ctx)
			p := response.press_origin
			drag.armed = found && p.x >= track.x && p.x < track.x + track.width &&
				p.y >= track.y && p.y < track.y + track.height
			drag.moved = false
			drag.origin_fraction = clamp(drag.motion.value, 0, 1)
		}
		if drag.armed && response.dragging {
			delta := response.pointer_position.x - response.press_origin.x
			drag.moved |= abs(delta) >= 4
			if drag.moved {
				drag.motion = {value = clamp(drag.origin_fraction + delta / travel, 0, 1)}
			}
		}
		if drag.armed && drag.moved && response.released {
			velocity := response.release_velocity.x
			next = abs(velocity) >= 250 ? velocity > 0 : drag.motion.value >= 0.5
		} else if response.activated && !drag.moved {
			next = !next
		}
		if !response.captured {drag.armed, drag.moved = false, false}
	} else if value != nil && response.activated && !config.disabled {
		next = !next
	}

	changed := value != nil && value^ != next
	if changed {
		value^ = next
		request_frame(ctx)
	}
	fraction = next ? 1 : 0
	grabbed := drag != nil && drag.armed && drag.moved
	reduced := get_platform_metrics(ctx).reduced_motion
	if drag != nil {
		if reduced && !grabbed {
			drag^ = {motion = {value = fraction}}
		} else if !grabbed && !step_spring(&drag.motion, fraction, get_frame_dt(ctx), {duration = 0.3, bounce = 0.2}) {
			request_frame(ctx)
		}
		fraction = clamp(drag.motion.value, 0, 1)
	}
	checked := value != nil && value^
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	border := [1]Border{{width = insets(1), color = border_color}}

	track_fill: Color = palette.color_input
	if config.disabled {
		track_fill = palette.color_sidebar
	} else if checked {
		track_fill = config.color_checked != nil ? config.color_checked : Color(palette.color_accent)
	}

	thumb_fill: Color = config.color_thumb != nil ? config.color_thumb : Color(palette.color_text_bright)
	if config.disabled {thumb_fill = palette.color_text_disabled}

	{
		box({
			width     = fixed(track_w),
			height    = fixed(track_h),
			padding   = insets(2),
			alignment = {y = .Center},
			layout_direction = .LeftToRight,
			corner_radius = corners(track_h * 0.5),
			color     = track_fill,
			border    = border[:],
		}, track_id, ctx)
		thumb_w := grabbed && !reduced ? min(thumb_size + 3, track_w - 4) : thumb_size
		{box({width = fixed(fraction * max(track_w - 4 - thumb_w, 0))}, nil, ctx)}
		{box({width = fixed(thumb_w), height = fixed(thumb_size), corner_radius = corners(thumb_size * 0.5), color = thumb_fill}, nil, ctx)}
	}

	if label != "" {
		text(label, {color = control_label_color(palette, config.disabled, response.hovered), font_size = 12}, ctx)
	}
	apply_control_cursor(config.disabled, response, ctx)
	return changed
}

Slider_Orientation :: enum u8 {
	Horizontal,
	Vertical,
}

Slider_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_track:       Color,
	color_fill:        Color,
	color_thumb:       Color,
	orientation:       Slider_Orientation,
	track_height:      f32,
	thumb_width:       f32,
	precision_scrubbing: bool,
	haptic_steps:        bool,
}

DEFAULT_SLIDER :: Slider_Config{
	width        = {mode = .Grow},
	height       = {mode = .Fixed, value = 24},
	track_height = 6,
	thumb_width  = 12,
	orientation  = .Horizontal,
}

@(private)
slider_snap :: proc(raw, value_min, value_max, value_step: f32) -> f32 {
	if value_step > 0 {
		snapped := value_min + math.round((raw - value_min) / value_step) * value_step
		return clamp(snapped, value_min, value_max)
	}
	return clamp(raw, value_min, value_max)
}

@(private)
Slider_Scrub :: struct {
	position: [2]f32,
	fraction: f32,
}

slider :: proc(
	value: ^f32,
	value_min: f32 = 0,
	value_max: f32 = 1,
	value_step: f32 = 0,
	config: Slider_Config = DEFAULT_SLIDER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if value == nil || !(value_max > value_min) {return false}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	slider_interact := config.interaction
	slider_interact.captures_touch_drag = true
	slider_interact.touch_drag_axis = config.orientation == .Vertical ? .Vertical : .Horizontal
	response := interact(element, slider_interact, ctx)
	thumb_width := config.thumb_width > 0 ? config.thumb_width : 12
	track_height := config.track_height > 0 ? config.track_height : 6

	palette := get_palette(ctx)
	style := config.box
	style.layout_direction = config.orientation == .Vertical ? .TopToBottom : .LeftToRight
	style.alignment = config.orientation == .Vertical ? Alignment{x = .Center} : Alignment{y = .Center}
	style.padding = {}
	focus_border: [1]Border
	if response.focused && len(style.border) == 0 {
		border_color := config.color_focus_border != nil ? config.color_focus_border : Color(palette.color_focus_border)
		focus_border[0] = {width = insets(1), color = border_color}
		style.border = focus_border[:]
	}
	if !configure_open_element(state, style) {return false}

	value_range := value_max - value_min
	current := clamp(value^, value_min, value_max)
	fraction := (current - value_min) / value_range
	bounds, has_bounds := previous_bounds(element, ctx)
	changed := false

	if !config.disabled && has_bounds && (response.pressed || response.dragging) {
		axis := config.orientation == .Vertical ? 1 : 0
		track_start := axis == 0 ? bounds.x : bounds.y
		track_len := axis == 0 ? bounds.width : bounds.height
		travel_max := max(track_len - thumb_width, 0)
		thumb_start := track_start + (config.orientation == .Vertical ? (1 - fraction) : fraction) * travel_max
		grab_offset: f32
		if response.pressed {
			origin_axis := response.press_origin[axis]
			if origin_axis >= thumb_start && origin_axis <= thumb_start + thumb_width {
				grab_offset = origin_axis - thumb_start
			} else {
				grab_offset = thumb_width * 0.5
			}
			anchor := [2]f32{}
			anchor[axis] = grab_offset
			set_capture_anchor(anchor, element, ctx)
		} else {
			grab_offset = get_capture_anchor(element, ctx)[axis]
		}
		if travel_max > 0 {
			thumb_desired := response.pointer_position[axis] - grab_offset
			thumb_clamped := clamp(thumb_desired, track_start, track_start + travel_max)
			t := (thumb_clamped - track_start) / travel_max
			if config.precision_scrubbing {
				scrub, created := element_state(Slider_Scrub, element, ctx = ctx)
				if scrub != nil {
					point := response.pointer_position
					if response.pressed || created {
						scrub^ = {position = response.press_origin, fraction = clamp((response.press_origin[axis] - grab_offset - track_start) / travel_max, 0, 1)}
					}
					cross := 1 - axis
					cross_start := cross == 0 ? bounds.x : bounds.y
					cross_end := cross_start + (cross == 0 ? bounds.width : bounds.height)
					previous_distance := max(cross_start - scrub.position[cross], scrub.position[cross] - cross_end, 0)
					distance := max(cross_start - point[cross], point[cross] - cross_end, 0)
					gain := 48 / (48 + (distance + previous_distance) * 0.5)
					scrub.fraction = clamp(scrub.fraction + (point[axis] - scrub.position[axis]) / travel_max * gain, 0, 1)
					scrub.position = point
					t = scrub.fraction
				}
			}
			if config.orientation == .Vertical {t = 1 - t}
			value_next := slider_snap(value_min + t * value_range, value_min, value_max, value_step)
			if value_next != value^ {
				value^ = value_next
				changed = true
				if config.haptic_steps && value_step > 0 && response.press_pointer_kind == .Touch {
					_ = trigger_haptic(.Selection_Tick, ctx)
				}
				request_frame(ctx)
			}
		}
	}

	if !config.disabled {
		current = clamp(value^, value_min, value_max)
		key_step := value_step > 0 ? value_step : value_range / 20
		value_next := value^
		key_acted := false
		decrement := config.orientation == .Vertical ? key_pressed(.Down, element, ctx = ctx) : key_pressed(.Left, element, ctx = ctx)
		increment := config.orientation == .Vertical ? key_pressed(.Up, element, ctx = ctx) : key_pressed(.Right, element, ctx = ctx)
		if decrement || (config.orientation == .Horizontal && key_pressed(.Down, element, ctx = ctx)) {
			value_next = slider_snap(current - key_step, value_min, value_max, value_step)
			key_acted = true
		} else if increment || (config.orientation == .Horizontal && key_pressed(.Up, element, ctx = ctx)) {
			value_next = slider_snap(current + key_step, value_min, value_max, value_step)
			key_acted = true
		} else if key_pressed(.Home, element, ctx = ctx) {
			value_next = value_min
			key_acted = true
		} else if key_pressed(.End, element, ctx = ctx) {
			value_next = value_max
			key_acted = true
		}
		if key_acted && value_next != value^ {
			value^ = value_next
			changed = true
			request_frame(ctx)
		}
	}

	fraction = clamp((value^ - value_min) / value_range, 0, 1)
	track_color := config.color_track != nil ? config.color_track : Color(palette.color_input)
	fill_color := config.color_fill != nil ? config.color_fill : Color(palette.color_accent)
	thumb_color := config.color_thumb != nil ? config.color_thumb : Color(palette.color_surface)
	if config.disabled {
		track_color = palette.color_sidebar
		fill_color = palette.color_line
		thumb_color = palette.color_sidebar
	} else if response.held || response.dragging {
		thumb_color = config.color_pressed != nil ? config.color_pressed : Color(palette.color_pressed)
	} else if response.hovered {
		thumb_color = config.color_hovered != nil ? config.color_hovered : Color(palette.color_hovered)
	}
	thumb_border := [1]Border{{width = insets(1), color = control_border_color(palette, config.colors, config.disabled, response)}}

	if config.orientation == .Vertical {
		thumb_h := has_bounds ? min(thumb_width, bounds.height) : thumb_width
		travel := has_bounds ? max(bounds.height - thumb_h, 0) : 0
		top_h: Axis_Sizing
		bottom_h: Axis_Sizing
		if has_bounds {
			top_h = fixed((1 - fraction) * travel)
			bottom_h = fixed(fraction * travel)
		} else {
			top_h = percent((1 - fraction) * 0.85)
			bottom_h = percent(fraction * 0.85)
		}
		{box({width = fixed(track_height), height = top_h, color = track_color}, nil, ctx)}
		{box({width = fixed(thumb_width), height = fixed(thumb_h), color = thumb_color, border = thumb_border[:]}, nil, ctx)}
		{box({width = fixed(track_height), height = bottom_h, color = fill_color}, nil, ctx)}
	} else {
		left_width: Axis_Sizing
		right_width := grow()
		if has_bounds {left_width = fixed(fraction * max(bounds.width - thumb_width, 0))} else if fraction >= 1 {left_width = grow(); right_width = fixed(0)} else {left_width = percent(fraction * 0.85)}
		{box({width = left_width, height = fixed(track_height), color = fill_color}, nil, ctx)}
		{box({width = fixed(thumb_width), height = grow(), color = thumb_color, border = thumb_border[:]}, nil, ctx)}
		{box({width = right_width, height = fixed(track_height), color = track_color}, nil, ctx)}
	}
	apply_draggable_cursor(config.disabled, response, ctx)
	return changed
}

Scrollbar_Axis :: enum u8 {
	Vertical,
	Horizontal,
}

Scrollbar_Config :: struct {
	using box:           Box_Config,
	color_track:         Color,
	color_thumb:         Color,
	color_thumb_hovered: Color,
	color_thumb_pressed: Color,
	thickness:           f32,
	thumb_min:           f32,
	thumb_inset:         f32, // Cross-axis margin; the entire track remains interactive.
	thumb_radius:        f32,
	auto_hide:           bool,
}

DEFAULT_SCROLLBAR :: Scrollbar_Config{
	thickness = 10,
	thumb_min = 24,
	auto_hide = true,
}

@(private)
Scrollbar_Sync_State :: struct {
	applied_frame:   u64,
	applied_changed: bool,
}

@(private)
scrollbar_apply_input :: proc(
	bar_id: Element_ID,
	target_id: Element_ID,
	axis: Scrollbar_Axis,
	config: Scrollbar_Config,
	ctx: ^Context,
) -> bool {
	state := get_context_state(ctx)
	if state == nil || bar_id.id == 0 || target_id.id == 0 {return false}
	sync, _ := element_state(Scrollbar_Sync_State, bar_id, ctx)
	if sync != nil && sync.applied_frame == state.frame_sequence {
		return sync.applied_changed
	}

	info := get_scroll_info(target_id, ctx)
	axis_idx := axis == .Horizontal ? 0 : 1
	offset_max := info.found ? max(info.content[axis_idx] - info.viewport[axis_idx], 0) : 0
	thumb_min := config.thumb_min > 0 ? config.thumb_min : 24
	bounds, has_bounds := previous_bounds(bar_id, ctx)
	track_start := axis == .Horizontal ? bounds.x : bounds.y
	track_len := axis == .Horizontal ? bounds.width : bounds.height

	thumb_len := track_len
	if has_bounds && offset_max > 0 && track_len > 0 {
		ratio := clamp(info.viewport[axis_idx] / max(info.content[axis_idx], 1), 0, 1)
		thumb_len = clamp(track_len * ratio, min(thumb_min, track_len), track_len)
	}
	travel_max := max(track_len - thumb_len, 0)
	offset_current := clamp(info.offset[axis_idx], 0, offset_max)
	response := get_response(bar_id, ctx)
	changed := false

	if has_bounds && offset_max > 0 && travel_max > 0 && (response.pressed || response.dragging) {
		thumb_start := track_start + (offset_current / offset_max) * travel_max
		origin_axis := response.press_origin[axis_idx]
		pointer_axis := response.pointer_position[axis_idx]
		grab_offset: f32
		if response.pressed {
			if origin_axis >= thumb_start && origin_axis <= thumb_start + thumb_len {
				grab_offset = origin_axis - thumb_start
			} else {
				new_thumb_start := clamp(origin_axis - thumb_len * 0.5, track_start, track_start + travel_max)
				grab_offset = origin_axis - new_thumb_start
			}
			set_capture_anchor({grab_offset, 0}, bar_id, ctx)
		} else {
			grab_offset = get_capture_anchor(bar_id, ctx).x
		}
		thumb_desired := pointer_axis - grab_offset
		thumb_clamped := clamp(thumb_desired, track_start, track_start + travel_max)
		offset_next := ((thumb_clamped - track_start) / travel_max) * offset_max
		if offset_next != offset_current {
			next := info.offset
			next[axis_idx] = offset_next
			set_scroll_offset(next, target_id, ctx)
			changed = true
		}
	}
	if sync != nil {
		sync.applied_frame = state.frame_sequence
		sync.applied_changed = changed
	}
	return changed
}

scrollbar :: proc(
	target: ID,
	axis: Scrollbar_Axis = .Vertical,
	config: Scrollbar_Config = DEFAULT_SCROLLBAR,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	target_id := resolve_element_id(state, target)
	if target_id.id == 0 {return false}
	info := get_scroll_info(target_id, ctx)
	axis_idx := axis == .Horizontal ? 0 : 1
	offset_max := info.found ? max(info.content[axis_idx] - info.viewport[axis_idx], 0) : 0
	if config.auto_hide && offset_max <= 0 {return false}

	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	response := interact(element, {pointer_only = true, keep_focus = true, captures_touch_drag = true}, ctx)
	changed := scrollbar_apply_input(element, target_id, axis, config, ctx)
	if changed {
		info = get_scroll_info(target_id, ctx)
	}
	thickness := config.thickness > 0 ? config.thickness : 10
	thumb_min := config.thumb_min > 0 ? config.thumb_min : 24
	bounds, has_bounds := previous_bounds(element, ctx)
	track_len := axis == .Horizontal ? bounds.width : bounds.height

	thumb_len := track_len
	if has_bounds && offset_max > 0 && track_len > 0 {
		ratio := clamp(info.viewport[axis_idx] / max(info.content[axis_idx], 1), 0, 1)
		thumb_len = clamp(track_len * ratio, min(thumb_min, track_len), track_len)
	}
	travel_max := max(track_len - thumb_len, 0)
	offset_current := clamp(info.offset[axis_idx], 0, offset_max)

	palette := get_palette(ctx)
	track_box := config.box
	track_box.padding = {}
	if axis == .Vertical {
		track_box.layout_direction = .TopToBottom
		if track_box.width.mode == .Fit {track_box.width = fixed(thickness)}
		if track_box.height.mode == .Fit {track_box.height = grow()}
	} else {
		track_box.layout_direction = .LeftToRight
		if track_box.width.mode == .Fit {track_box.width = grow()}
		if track_box.height.mode == .Fit {track_box.height = fixed(thickness)}
	}
	if track_box.color == nil {track_box.color = palette.color_recessed}
	if config.color_track != nil {track_box.color = config.color_track}
	track_border := [1]Border{{width = insets(1), color = palette.color_line}}
	if len(track_box.border) == 0 {track_box.border = track_border[:]}
	if !configure_open_element(state, track_box) {return false}

	if has_bounds && offset_max > 0 && thumb_len > 0 {
		spacer_len := travel_max > 0 ? (offset_current / offset_max) * travel_max : 0
		inset := clamp(config.thumb_inset, 0, thickness * 0.5)
		radius := corners(max(0, config.thumb_radius))
		thumb_color := config.color_thumb != nil ? config.color_thumb : Color(palette.color_scroll_thumb)
		if response.held || response.dragging {
			thumb_color = config.color_thumb_pressed != nil ? config.color_thumb_pressed : Color(palette.color_border_hovered)
		} else if response.hovered {
			thumb_color = config.color_thumb_hovered != nil ? config.color_thumb_hovered : Color(palette.color_border)
		}
		if axis == .Vertical {
			{box({width = grow(), height = fixed(spacer_len)}, nil, ctx)}
			{
				box({width = grow(), height = fixed(thumb_len), padding = {left = inset, right = inset}}, nil, ctx)
				box({width = grow(), height = grow(), color = thumb_color, corner_radius = radius}, nil, ctx)
			}
		} else {
			{box({width = fixed(spacer_len), height = grow()}, nil, ctx)}
			{
				box({width = fixed(thumb_len), height = grow(), padding = {top = inset, bottom = inset}}, nil, ctx)
				box({width = grow(), height = grow(), color = thumb_color, corner_radius = radius}, nil, ctx)
			}
		}
	}
	apply_draggable_cursor(false, response, ctx)
	return changed
}

Scroll_Pane_Config :: struct {
	using box:         Box_Config,
	scroll_bar:        bool,
	scroll_bar_config: Scrollbar_Config,
}

DEFAULT_SCROLL_PANE :: Scroll_Pane_Config{
	width             = {mode = .Grow},
	height            = {mode = .Grow},
	scroll            = {vertical = true},
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

@(deferred_in_out = scroll_pane_end)
scroll_pane :: proc(
	config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	return open_scroll_pane(config, id, ctx)
}

@(private)
scroll_pane_end :: proc(config: Scroll_Pane_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_scroll_pane(config, ctx)}
}

scroll_pane_viewport_id :: proc(id: ID, ctx: ^Context = nil) -> Element_ID {
	state := get_context_state(ctx)
	if state == nil {return {}}
	outer := resolve_element_id(state, id)
	if outer.id == 0 {return {}}
	row := resolve_element_id(state, Scoped_Element_Key{parent = outer, key = {name = "row"}})
	if row.id == 0 {return {}}
	return resolve_element_id(state, Scoped_Element_Key{parent = row, key = {name = "viewport"}})
}

open_scroll_pane :: proc(
	config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	outer := Box_Config{
		sizing           = config.sizing,
		layout_direction = .TopToBottom,
		color            = config.color,
		overlay_color    = config.overlay_color,
		corner_radius    = config.corner_radius,
		border           = config.border,
		shadow           = config.shadow,
		aspect_ratio     = config.aspect_ratio,
		floating         = config.floating,
		pointer_blocker  = config.pointer_blocker,
	}
	if !open_box(outer, id, ctx) {return false}
	pane_id := get_element_id({}, ctx)
	if !open_box({width = grow(), height = grow(), layout_direction = .LeftToRight}, "row", ctx) {
		close_box(ctx)
		return false
	}
	row_id := get_element_id({}, ctx)
	viewport := Box_Config{
		width            = grow(),
		height           = grow(),
		padding          = config.padding,
		child_gap        = config.child_gap,
		alignment        = config.alignment,
		layout_direction = config.layout_direction,
		clip             = config.clip,
		scroll           = config.scroll,
	}
	if !open_box(viewport, "viewport", ctx) {
		close_box(ctx)
		close_box(ctx)
		return false
	}
	viewport_id := get_element_id({}, ctx)
	if state := get_context_state(ctx); state != nil && config.scroll_bar {
		if config.scroll.vertical {
			vbar_id := resolve_element_id(state, Scoped_Element_Key{parent = row_id, key = {name = "vbar"}})
			if vbar_id.id != 0 {
				scrollbar_apply_input(vbar_id, viewport_id, .Vertical, config.scroll_bar_config, ctx)
			}
		}
		if config.scroll.horizontal {
			hbar_id := resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "hbar"}})
			if hbar_id.id != 0 {
				scrollbar_apply_input(hbar_id, viewport_id, .Horizontal, config.scroll_bar_config, ctx)
			}
		}
	}
	return true
}

close_scroll_pane :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, ctx: ^Context = nil) {
	viewport_id := get_element_id({}, ctx)
	close_box(ctx)
	if config.scroll_bar && config.scroll.vertical {
		scrollbar(viewport_id, .Vertical, config.scroll_bar_config, "vbar", ctx)
	}
	close_box(ctx)
	if config.scroll_bar && config.scroll.horizontal {
		scrollbar(viewport_id, .Horizontal, config.scroll_bar_config, "hbar", ctx)
	}
	close_box(ctx)
}

Overlay_Scope :: struct {
	opened:      bool,
	focus_scope: Focus_Scope,
}

Popover_Config :: struct {
	using box:                      Box_Config,
	target_alignment:               Alignment,
	self_alignment:                 Alignment,
	offset:                         [2]f32,
	z_index:                        i16,
	dismiss_on_outside_click:       bool,
	dismiss_on_escape:              bool,
	block_outside:                  bool,
}

DEFAULT_POPOVER :: Popover_Config{
	padding                  = {8, 8, 8, 8},
	child_gap                = 6,
	layout_direction         = .TopToBottom,
	target_alignment         = {x = .Start, y = .End},
	self_alignment           = {x = .Start, y = .Start},
	offset                   = {0, 4},
	z_index                  = 100,
	dismiss_on_outside_click = true,
	dismiss_on_escape        = true,
	block_outside            = true,
}

@(deferred_in_out = popover_end)
popover :: proc(
	open: ^bool,
	target: ID,
	config: Popover_Config = DEFAULT_POPOVER,
	id: ID = {},
	ctx: ^Context = nil,
) -> Overlay_Scope {
	return open_popover(open, target, config, id, ctx)
}

@(private)
popover_end :: proc(_: ^bool, _: ID, _: Popover_Config, _: ID, ctx: ^Context, handle: Overlay_Scope) {
	close_popover(handle, ctx)
}

open_popover :: proc(
	open: ^bool,
	target: ID,
	config: Popover_Config = DEFAULT_POPOVER,
	id: ID = {},
	ctx: ^Context = nil,
) -> Overlay_Scope {
	state := get_context_state(ctx)
	if state == nil {return {}}
	anchor_id := resolve_element_id(state, target)
	if anchor_id.id == 0 {
		layout_submit_failed(state, "popover target does not exist")
		return {}
	}
	effective_z := max(i32(config.z_index), state.interaction.active_scope_z + 1)
	if !open_box({
		width           = grow(),
		height          = grow(),
		floating        = {anchor = .Viewport, z_index = i16(min(effective_z, i32(max(i16))))},
		pointer_blocker = config.block_outside,
	}, id, ctx) {return {}}

	backdrop_id := get_element_id({}, ctx)
	scope := begin_focus_scope(backdrop_id, ctx, effective_z)
	if config.dismiss_on_outside_click || config.block_outside {
		backdrop_resp := interact(backdrop_id, {pointer_only = true, keep_focus = true}, ctx)
		if open != nil && config.dismiss_on_outside_click && backdrop_resp.activated {
			open^ = false
			request_frame(ctx)
		}
	}
	if open != nil && config.dismiss_on_escape &&
	   (key_pressed(.Escape, backdrop_id, ctx = ctx) || navigation_back_targeted(backdrop_id, ctx)) {
		open^ = false
		request_frame(ctx)
	}
	close_box(ctx)

	palette := get_palette(ctx)
	panel := config.box
	if panel.color == nil {panel.color = palette.color_menu}
	panel_border := [1]Border{{width = insets(1), color = palette.color_menu_border}}
	if len(panel.border) == 0 {panel.border = panel_border[:]}
	panel.pointer_blocker = true
	panel.floating = {
		anchor            = .Element,
		target            = anchor_id,
		target_alignment  = config.target_alignment,
		self_alignment    = config.self_alignment,
		offset            = config.offset,
		z_index           = i16(min(effective_z + 1, i32(max(i16)))),
		clamp_to_viewport = true,
		flip_on_overflow  = true,
	}
	if !open_box(panel, nil, ctx) {
		end_focus_scope(scope, ctx)
		return {}
	}
	return {opened = true, focus_scope = scope}
}

close_popover :: proc(handle: Overlay_Scope, ctx: ^Context = nil) {
	if !handle.opened {return}
	end_focus_scope(handle.focus_scope, ctx)
	close_box(ctx)
}

Modal_Config :: struct {
	using box:                Box_Config,
	color_backdrop:           Color,
	z_index:                  i16,
	dismiss_on_outside_click: bool,
	dismiss_on_escape:        bool,
}

DEFAULT_MODAL :: Modal_Config{
	width                    = {mode = .Fixed, value = 320},
	padding                  = {16, 16, 16, 16},
	child_gap                = 12,
	layout_direction         = .TopToBottom,
	z_index                  = 200,
	dismiss_on_outside_click = true,
	dismiss_on_escape        = true,
}

@(deferred_in_out = modal_end)
modal :: proc(
	open: ^bool,
	config: Modal_Config = DEFAULT_MODAL,
	id: ID = {},
	ctx: ^Context = nil,
) -> Overlay_Scope {
	return open_modal(open, config, id, ctx)
}

@(private)
modal_end :: proc(_: ^bool, _: Modal_Config, _: ID, ctx: ^Context, handle: Overlay_Scope) {
	close_modal(handle, ctx)
}

open_modal :: proc(
	open: ^bool,
	config: Modal_Config = DEFAULT_MODAL,
	id: ID = {},
	ctx: ^Context = nil,
) -> Overlay_Scope {
	state := get_context_state(ctx)
	if state == nil {return {}}
	effective_z := max(i32(config.z_index), state.interaction.active_scope_z + 1)
	backdrop_color := config.color_backdrop != nil ? config.color_backdrop : Color(RGBA{0, 0, 0, 0.55})
	if !open_box({
		width           = grow(),
		height          = grow(),
		alignment       = {x = .Center, y = .Center},
		color           = backdrop_color,
		pointer_blocker = true,
		floating        = {anchor = .Viewport, z_index = i16(min(effective_z, i32(max(i16))))},
	}, id, ctx) {return {}}

	backdrop_id := get_element_id({}, ctx)
	scope := begin_focus_scope(backdrop_id, ctx, effective_z)
	backdrop_resp := interact(backdrop_id, {pointer_only = true, keep_focus = true}, ctx)
	if open != nil && ((config.dismiss_on_outside_click && backdrop_resp.activated) ||
	   (config.dismiss_on_escape && (key_pressed(.Escape, backdrop_id, ctx = ctx) || navigation_back_targeted(backdrop_id, ctx)))) {
		open^ = false
		request_frame(ctx)
	}

	palette := get_palette(ctx)
	dialog := config.box
	if dialog.color == nil {dialog.color = palette.color_menu}
	dialog_border := [1]Border{{width = insets(1), color = palette.color_menu_border}}
	if len(dialog.border) == 0 {dialog.border = dialog_border[:]}
	dialog.pointer_blocker = true
	if !open_box(dialog, "dialog", ctx) {
		end_focus_scope(scope, ctx)
		close_box(ctx)
		return {}
	}
	return {opened = true, focus_scope = scope}
}

close_modal :: proc(handle: Overlay_Scope, ctx: ^Context = nil) {
	if !handle.opened {return}
	end_focus_scope(handle.focus_scope, ctx)
	close_box(ctx)
	close_box(ctx)
}

Tooltip_Config :: struct {
	using box:        Box_Config,
	target_alignment: Alignment,
	self_alignment:   Alignment,
	offset:           [2]f32,
	z_index:          i16,
	delay_seconds:    f32,
	color_text:       Color,
}

DEFAULT_TOOLTIP :: Tooltip_Config{
	padding          = {6, 4, 6, 4},
	target_alignment = {x = .Center, y = .End},
	self_alignment   = {x = .Center, y = .Start},
	offset           = {0, 6},
	z_index          = 150,
	delay_seconds    = 0.4,
}

@(private)
Tooltip_State :: struct {
	hovered:       bool,
	entered_at_ns: u64,
	visible:       bool,
}

tooltip :: proc(
	target: ID,
	label: string,
	config: Tooltip_Config = DEFAULT_TOOLTIP,
	id: ID = {},
	ctx: ^Context = nil,
) {
	if label == "" {return}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	target_id := resolve_element_id(state, target)
	if target_id.id == 0 {return}
	tip, _ := element_state(Tooltip_State, target_id, ctx = ctx)
	if tip == nil {return}
	response := get_response(target_id, ctx)
	hovered := response.hovered && !response.held && !response.dragging
	if !hovered {
		tip.hovered = false
		tip.visible = false
		return
	}
	now_ns := state.frame_time_ns
	delay_ns := seconds_to_ns(config.delay_seconds)
	if !tip.hovered {
		tip.hovered = true
		tip.entered_at_ns = now_ns
		tip.visible = delay_ns == 0
	}
	if !tip.visible {
		wake_ns := tip.entered_at_ns + delay_ns
		if now_ns >= wake_ns {
			tip.visible = true
		} else {
			request_frame_at(state, wake_ns)
			return
		}
	}

	palette := get_palette(ctx)
	panel := config.box
	if panel.color == nil {panel.color = palette.color_menu}
	panel_border := [1]Border{{width = insets(1), color = palette.color_menu_border}}
	if len(panel.border) == 0 {panel.border = panel_border[:]}
	panel.pointer_blocker = false
	panel.floating = {
		anchor            = .Element,
		target            = target_id,
		target_alignment  = config.target_alignment,
		self_alignment    = config.self_alignment,
		offset            = config.offset,
		z_index           = config.z_index,
		clamp_to_viewport = true,
		flip_on_overflow  = true,
	}
	panel_id: ID = id != nil ? id : Element_Key{name = "__tooltip", index = target_id.id}
	if open_box(panel, panel_id, ctx) {
		text_color := config.color_text != nil ? config.color_text : Color(palette.color_text)
		text(label, {font_size = 12, color = text_color}, ctx)
		close_box(ctx)
	}
}
