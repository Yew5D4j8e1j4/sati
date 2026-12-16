package sati

import "core:c/libc"
import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import "core:time/datetime"
import plat "platform"

// Logical sizes and sRGB colors measured on the Qt showcase (Breeze 6.8.4).
// The stock system palette can be supplied by the app instead.
KDE_Palette :: struct {
	window, view, group, ink, disabled, outline, accent, selection, inactive_tab: RGBA,
	inactive_accent, header, inactive_header, alternate_view: RGBA,
	button, disabled_button, disabled_button_ink, focus, grid: RGBA,
}

kde_srgb :: proc(rgb: u32) -> RGBA {
	return color_from_srgb({f32((rgb >> 16) & 255) / 255, f32((rgb >> 8) & 255) / 255, f32(rgb & 255) / 255, 1})
}

kde_reference_palette :: proc() -> KDE_Palette {
	return {
		window = kde_srgb(0xeff0f1), view = kde_srgb(0xfcfcfc), group = kde_srgb(0xf3f4f4),
		ink = kde_srgb(0x232627), disabled = kde_srgb(0x7f8c8d), outline = kde_srgb(0xc6c8c9),
		accent = kde_srgb(0x949699), selection = kde_srgb(0xd9d9da), inactive_tab = kde_srgb(0xc7c8c9),
		inactive_accent = kde_srgb(0xd9d9da),
	}
}

kde_menu_bar_color :: proc(palette: KDE_Palette, ctx: ^Context = nil) -> RGBA {
	state := get_context_state(ctx)
	if state != nil && !state.interaction.input.window_focused && palette.inactive_header.a > 0 {
		return palette.inactive_header
	}
	return palette.header.a > 0 ? palette.header : palette.window
}

KDE_Style :: struct {
	palette: KDE_Palette,
	font, bold_font: Font,
	font_size: u16,
}

kde_text :: proc(value: string, style: KDE_Style, ctx: ^Context = nil, color: Color = nil, size: u16 = 0, bold := false) {
	text(value, {font = bold && style.bold_font != DEFAULT_FONT ? style.bold_font : style.font, font_size = size > 0 ? size : style.font_size, wrap_mode = .None,
	             color = color != nil ? color : Color(style.palette.ink)}, ctx)
}

kde_text_width :: proc(value: string, style: KDE_Style, ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	if state == nil || value == "" {return 0}
	run, ok := shape_text(&state.fonts, style.font, scaled_text_size(style.font_size, ctx),
	                      get_pixel_density(ctx), 0, value, context.temp_allocator, positions = false)
	return ok ? run.width : 0
}

kde_icon :: proc(icon: Image_Handle, size: f32, ctx: ^Context = nil, opacity: f32 = 1) {
	if icon != INVALID_IMAGE_HANDLE {
		if box({width = fixed(size), height = fixed(size), image = icon, opacity = opacity}, ctx = ctx) {}
	}
}

KDE_Button_Config :: struct {
	width: Axis_Sizing,
	icon: Image_Handle,
	icon_size: f32,
	disabled: bool,
	menu_arrow, checked, keep_focus, flat, default_button: bool,
	overlay_color: Color,
}

kde_button :: proc(label: string, style: KDE_Style, config: KDE_Button_Config = {},
                   id: ID = {}, ctx: ^Context = nil) -> bool {
	_, resp, opened := open_control(id, {disabled = config.disabled, keep_focus = config.keep_focus}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	p := style.palette
	base := p.button.a > 0 ? p.button : p.window
	focus := p.focus.a > 0 ? p.focus : p.accent
	ink := p.ink
	if config.disabled {
		base = p.disabled_button.a > 0 ? p.disabled_button : kde_srgb(0xe3e5e7)
		ink = p.disabled_button_ink.a > 0 ? p.disabled_button_ink : p.disabled
	}
	rim := p.button.a > 0 ? kde_mix_srgb(base, ink, 0.2) : p.outline
	fill: Color = base
	outline: Color = rim
	active := false
	if state := get_context_state(ctx); state != nil {active = state.interaction.input.window_focused}
	if config.flat {fill, outline = nil, nil}
	if !config.disabled {
		if config.default_button && active {
			fill, outline = kde_mix_srgb(base, focus, 0.2), kde_mix_srgb(rim, focus, 0.5)
		}
		if config.checked {fill, outline = kde_mix_srgb(base, ink, 0.125), rim}
		if resp.held {fill = kde_mix_srgb(base, focus, 0.3)}
		if resp.hovered || resp.held || resp.focused {outline = focus}
	}
	if !configure_box({width = config.width != {} ? config.width : fit(min = 80), height = fixed(34),
	                   padding = insets(1), overlay_color = config.overlay_color}, ctx) {return false}
	shadow := [1]Shadow{{color = RGBA{0, 0, 0, 0.125}, offset = {0, 1}}}
	if box({width = grow(), height = grow(), padding = {left = 7, right = 7}, child_gap = 4,
	        layout_direction = .LeftToRight, alignment = {x = .Center, y = .Center}, corner_radius = corners(5),
	        color = fill, border = {{width = insets(1), color = outline}},
	        shadow = active && !config.flat && !config.disabled && !config.checked && !resp.held ? shadow[:] : nil}, ctx = ctx) {
		kde_icon(config.icon, config.icon_size > 0 ? config.icon_size : 16, ctx, config.disabled ? 0.45 : 1)
		kde_text(label, style, ctx, ink)
		if config.menu_arrow {
			if box({width = fixed(16), height = fixed(16)}, ctx = ctx) {draw_chevron(.Down, p.ink, 1, ctx)}
		}
	}
	return resp.activated
}

@(private)
kde_mix_srgb :: proc(a, b: RGBA, weight: f32) -> RGBA {
	encoded: [4]f32
	for i in 0..<3 {
		x := linear_to_srgb_f32(a[i])
		y := linear_to_srgb_f32(b[i])
		encoded[i] = math.round((x + (y-x)*weight)*255)/255
	}
	encoded[3] = a.a + (b.a-a.a)*weight
	return color_from_srgb(encoded)
}

KDE_Check_State :: enum {Off, Mixed, On}

kde_check :: proc(label: string, value: ^KDE_Check_State, style: KDE_Style, tristate := false,
                  id: ID = {}, ctx: ^Context = nil, overlay_color: Color = nil) -> bool {
	if value == nil {return false}
	_, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if resp.activated {
		#partial switch value^ {
		case .Off: value^ = tristate ? .Mixed : .On
		case .Mixed: value^ = .On
		case .On: value^ = .Off
		}
	}
	kde_draw_indicator(label, value^, false, resp, style, ctx, overlay_color)
	return resp.activated
}

kde_radio :: proc(label: string, checked: bool, style: KDE_Style, id: ID = {}, ctx: ^Context = nil,
                   overlay_color: Color = nil) -> bool {
	_, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	kde_draw_indicator(label, checked || resp.activated ? .On : .Off, true, resp, style, ctx, overlay_color)
	return resp.activated
}

@(private)
kde_draw_indicator :: proc(label: string, value: KDE_Check_State, radio: bool,
                           resp: Response, style: KDE_Style, ctx: ^Context, overlay_color: Color) {
	p := style.palette
	if !configure_box({height = fixed(22), child_gap = 5, layout_direction = .LeftToRight,
	                   alignment = {y = .Center}, overlay_color = overlay_color}, ctx) {return}
	if box({width = fixed(16), height = fixed(16), color = p.window,
	        corner_radius = corners(radio ? 8 : 4),
	        border = {{width = insets(1), color = (resp.hovered || resp.focused) ? p.accent : p.outline}}},
	       ctx = ctx) {
		switch value {
		case .Off:
		case .Mixed:
			for row in 0..<2 {
				for col in 0..<2 {
					draw_rect({5 + 4*f32(col), 5 + 4*f32(row), 2, 2}, p.ink, ctx = ctx)
				}
			}
		case .On:
			if radio {
				draw_rect({4, 4, 8, 8}, p.ink, corners(4), ctx = ctx)
			} else {
				draw_polyline({{4, 8}, {7, 11}, {12, 5}}, p.ink, 1.75, ctx = ctx)
			}
		}
	}
	kde_text(label, style, ctx)
}

kde_field :: proc(buffer: ^[dynamic]u8, style: KDE_Style, config: Text_Input_Config = {},
                  id: ID = {}, ctx: ^Context = nil) -> Text_Input_Result {
	cfg := kde_field_config(config, style)
	if cfg.password_mask == 0 {cfg.password_mask = '●'}
	p := style.palette
	focus := p.focus.a > 0 ? p.focus : p.accent
	outline := get_focus(ctx) == get_element_id(id, ctx) ? focus : p.outline
	cfg.border = {{width = insets(1), color = outline}}
	return text_input(buffer, cfg, id, ctx)
}

kde_document_layout :: proc(style: KDE_Style) -> Rich_Text_Layout {
	return {
		bold_font = style.bold_font, heading_size = 20, heading_line_height = 28,
		body_line_height = 18, bullet_indent = 40, bullet_gap = 6, bullet_radius = 3,
	}
}

@(private)
kde_field_config :: proc(config: Text_Input_Config, style: KDE_Style) -> Text_Input_Config {
	cfg := config
	if cfg.width == {} {cfg.width = grow()}
	if cfg.height == {} {cfg.height = fixed(32)}
	cfg.explicit_style = true
	cfg.font = style.font
	cfg.font_size = style.font_size
	cfg.color = style.palette.view
	cfg.text_color = style.palette.ink
	cfg.placeholder_color = style.palette.disabled
	cfg.selection_color = style.palette.selection
	cfg.caret_color = style.palette.ink
	if cfg.padding == {} {cfg.padding = {left = 6, right = 6, top = 5, bottom = 5}}
	if cfg.corner_radius == {} {cfg.corner_radius = corners(cfg.multiline ? 0 : 4)}
	return cfg
}

@(private)
KDE_PROGRESS_THICKNESS :: 6

@(private)
kde_progress_groove :: proc(width: Axis_Sizing, window, ink: RGBA, opacity: f32, ctx: ^Context, clip := false) -> bool {
	rim := ink
	rim.a = 0.2 // Breeze frame contrast for the reference profile.
	return open_box({
		width = width, height = fixed(KDE_PROGRESS_THICKNESS),
		corner_radius = corners(KDE_PROGRESS_THICKNESS * 0.5),
		color = kde_mix_srgb(window, ink, 0.7 * opacity),
		border = {{width = insets(1), color = rim}},
		clip = {horizontal = clip},
	}, ctx = ctx)
}

kde_progress :: proc(value: f32, style: KDE_Style, id: ID = {}, ctx: ^Context = nil, display: string = "", height: f32 = 20) {
	state := get_context_state(ctx)
	if state == nil {return}
	v := math.is_nan(value) ? 0 : clamp(value, 0, 1)
	p := style.palette
	accent := p.accent
	if !state.interaction.input.window_focused && p.inactive_accent.a > 0 {accent = p.inactive_accent}
	label := display != "" ? display : fmt.tprintf("%d%%", int(math.round(v * 100)))
	label_width := math.ceil(max(kde_text_width(label, style, ctx), kde_text_width("100%", style, ctx)))
	if box({width = grow(), height = fixed(height), layout_direction = .LeftToRight, child_gap = 4,
	        padding = {right = 2}, alignment = {y = .Center}}, id, ctx) {
		if kde_progress_groove(grow(), p.window, p.ink, 0.2, ctx, clip = true) {
			// Breeze clips the contents at the value edge, even when the
			// rounded shape underneath needs the full six-pixel diameter.
			if v > 0 && open_box({width = percent(v), height = grow(), clip = {horizontal = true}}, ctx = ctx) {
				if kde_progress_groove(grow(KDE_PROGRESS_THICKNESS), p.window, accent, 1, ctx) {close_box(ctx)}
				close_box(ctx)
			}
			close_box(ctx)
		}
		if box({width = fixed(label_width), height = grow(), alignment = {.Center, .Center}}, ctx = ctx) {
			kde_text(label, style, ctx)
		}
	}
}

KDE_Tab :: struct {
	key: u64,
	label: string,
	width: f32,
	disabled: bool,
	overlay_color: Color,
}

KDE_Tab_Config :: struct {
	movable: bool,
	drag_distance: f32, // QApplication::startDragDistance() on the reference desktop: 10.
}

KDE_TABS :: KDE_Tab_Config{drag_distance = 10}

@(private)
KDE_Tab_Drag :: struct {
	phase: enum {Idle, Pressed, Dragging},
	key: u64,
	origin: [2]f32,
}

@(private)
KDE_Tab_Motion :: struct {
	offset: f32,
	start, duration: f64,
}

@(private)
kde_tab_x :: proc(items: []KDE_Tab, index: int) -> f32 {
	x: f32
	for tab in items[:index] {x += tab.width}
	return x
}

@(private)
kde_tab_at :: proc(items: []KDE_Tab, position: f32) -> int {
	x := position
	for tab, i in items {
		if x >= 0 && x < tab.width {return i}
		x -= tab.width
	}
	return -1
}

@(private)
kde_tab_offset :: proc(anim: ^KDE_Tab_Motion, now: f64) -> f32 {
	if anim == nil || anim.duration <= 0 {return 0}
	t := clamp(f32((now - anim.start) / anim.duration), 0, 1)
	ease := t < .5 ? 2*t*t : 1 - 2*(1-t)*(1-t)
	return anim.offset * (1 - ease)
}

@(private)
kde_tab_motion :: proc(strip: Element_ID, key: u64, ctx: ^Context) -> ^KDE_Tab_Motion {
	motion, _ := element_state(KDE_Tab_Motion, child_id(strip, "motion", key, ctx), ctx)
	return motion
}

// Horizontal, left-to-right north tabs. The caller owns order and selection;
// keys must be stable and unique, and widths are logical units.
kde_tabs :: proc(items: []KDE_Tab, selected: ^u64, style: KDE_Style, config: KDE_Tab_Config = KDE_TABS,
                 id: ID = {}, ctx: ^Context = nil) -> (changed, moved: bool) {
	if len(items) == 0 || selected == nil {return}
	for tab in items {
		if !(tab.width > 0) || math.is_inf(tab.width) {return}
	}
	owner, resp, opened := open_control(id, {}, ctx)
	if !opened {return}
	defer close_box(ctx)
	strip_width := kde_tab_x(items, len(items))
	if !configure_box({width = fixed(strip_width), height = fixed(30), layout_direction = .LeftToRight, clip = {horizontal = true}}, ctx) {
		return
	}
	drag, _ := element_state(KDE_Tab_Drag, owner, ctx)
	if drag == nil {return}
	bounds, has_bounds := previous_bounds(owner, ctx)
	now := get_frame_time(ctx)
	if has_bounds && resp.pressed {
		i := kde_tab_at(items, resp.press_origin.x - bounds.x)
		if i >= 0 && !items[i].disabled {
			changed = selected^ != items[i].key
			selected^ = items[i].key
			if config.movable {
				drag^ = {.Pressed, selected^, resp.press_origin}
			}
		}
	}

	dragged := -1
	if drag.phase != .Idle {
		for tab, i in items {
			if tab.key == drag.key {dragged = i; break}
		}
		if dragged < 0 || !config.movable || (!resp.captured && !resp.released) {
			drag^ = {}
		}
	}
	if drag.phase != .Idle && has_bounds {
		// qtbase v6.12.1 qtabbar.cpp: start beyond the Manhattan drag
		// distance; test the leading/trailing edge of the translated tab.
		delta := resp.pointer_position - drag.origin
		if drag.phase == .Pressed && resp.held && abs(delta.x) + abs(delta.y) > config.drag_distance {
			drag.phase = .Dragging
		}
		if drag.phase == .Dragging && resp.held {
			item := items[dragged]
			left := kde_tab_x(items, dragged)
			dir := delta.x < 0 ? -1 : 1
			edge := left + delta.x + (dir > 0 ? item.width - 1 : 0)
			over := kde_tab_at(items, edge)
			if over >= 0 && over != dragged && abs(delta.x) > items[over].width/2 {
				for i := dragged; i != over; i += dir {
					other := items[i+dir]
					if anim := kde_tab_motion(owner, other.key, ctx); anim != nil {
						offset := kde_tab_offset(anim, now)
						anim^ = {offset + f32(dir)*item.width, now, .25}
					}
					items[i], items[i+dir] = other, item
					drag.origin.x += f32(dir)*other.width
				}
				dragged = over
				moved = true
			}
		}
		if resp.released {
			if drag.phase == .Dragging {
				if anim := kde_tab_motion(owner, drag.key, ctx); anim != nil {
					offset := resp.pointer_position.x - drag.origin.x
					anim^ = {offset, now, f64(min(abs(offset)/items[dragged].width, 1))*.25}
				}
			}
			drag^ = {}
		}
	}
	if get_focus(ctx) == owner && drag.phase == .Idle {
		dir := 0
		if key_pressed(.Left, owner, ctx = ctx) {dir = -1}
		if key_pressed(.Right, owner, ctx = ctx) {dir = 1}
		if dir != 0 {
			for tab, i in items {
				if tab.key != selected^ {continue}
				for j := i+dir; j >= 0 && j < len(items); j += dir {
					if !items[j].disabled {selected^ = items[j].key; changed = true; break}
				}
				break
			}
		}
	}

	x: f32
	hovered := -1
	if has_bounds && resp.hovered {
		hovered = kde_tab_at(items, resp.pointer_position.x - bounds.x)
	}
	for tab, i in items {
		// Register the element state even when stationary so release and
		// neighbor animations keep a stable slot across the reordered frame.
		offset := kde_tab_offset(kde_tab_motion(owner, tab.key, ctx), now)
		following := drag.phase == .Dragging && drag.key == tab.key
		if following {offset = resp.pointer_position.x - drag.origin.x}
		if offset != 0 && !following {request_frame(ctx)}
		active := tab.key == selected^
		p := style.palette
		fill := active ? p.group : p.inactive_tab
		if !active && !tab.disabled && i == hovered && drag.phase == .Idle {fill = p.selection}
		if box({
			width = fixed(tab.width), height = fixed(30), alignment = {x = .Center, y = .Center},
			floating = {anchor = .Parent, offset = {x+offset, 0}, z_index = following ? 3 : active ? 2 : 1, inherit_clip = true},
			color = fill, overlay_color = tab.overlay_color,
			corner_radius = {top_left = active || i == 0 ? 5 : 0, top_right = active || i == len(items)-1 ? 5 : 0},
			border = active ? []Border{{width = {left = 1, right = 1, top = 1}, color = p.outline},
			                            {width = {top = 3}, color = p.accent}} : []Border{{width = {bottom = 1}, color = p.outline}},
		}, child_id(owner, "tab", tab.key, ctx), ctx) {
			kde_text(tab.label, style, ctx, tab.disabled ? p.disabled : p.ink)
		}
		x += tab.width
	}
	return
}

kde_widget_palette :: proc(p: KDE_Palette) -> Theme_Palette {
	return {
		color_background = p.window, color_recessed = p.group, color_input = p.view,
		color_sidebar = p.group, color_header = p.header.a > 0 ? p.header : p.window, color_menu = p.view, color_surface = p.group,
		color_hovered = p.selection, color_pressed = p.selection, color_line = p.outline,
		color_border = p.outline, color_border_hovered = p.accent, color_menu_border = p.outline,
		color_text = p.ink, color_text_bright = p.ink, color_text_secondary = p.ink,
		color_text_muted = p.disabled, color_text_subtle = p.disabled, color_text_disabled = p.disabled,
		color_accent = p.accent, color_primary = p.window, color_primary_hovered = p.selection,
		color_primary_pressed = p.selection, color_accent_border = p.accent, color_accent_text = p.ink,
		color_selected = p.selection, color_selected_border = p.accent,
		color_selection_inactive = p.selection, color_focus_border = p.accent, color_text_selection = p.selection,
		color_scroll_thumb = p.accent,
	}
}

@(private)
KDE_Slider_Gesture :: struct {
	mode: enum {Idle, Thumb, Middle_Thumb, Page},
	click_offset: f32,
	page_delta: i32,
	next_repeat: f64,
}

@(private)
kde_slider_step :: proc(value, delta, minimum, maximum: i32) -> i32 {
	return i32(clamp(i64(value) + i64(delta), i64(minimum), i64(maximum)))
}

@(private)
kde_slider_value_at :: proc(left, travel: f32, minimum, maximum: i32) -> i32 {
	fraction := f64(clamp(left / travel, 0, 1))
	return i32(f64(minimum) + math.round(fraction * (f64(maximum) - f64(minimum))))
}

// Horizontal integer slider with Breeze's 20-unit handle and 6-unit groove.
// Qt's left-button groove action is a page step, not a seek-to-pointer.
kde_slider :: proc(value: ^i32, minimum, maximum: i32, style: KDE_Style, page_step: i32 = 10,
                   id: ID = {}, ctx: ^Context = nil) -> bool {
	if value == nil || maximum <= minimum || page_step <= 0 {return false}
	elem, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if !configure_box({width = grow(min = 20), height = fixed(20)}, ctx) {return false}
	state, _ := element_state(KDE_Slider_Gesture, elem, ctx)
	if state == nil {return false}
	bounds, known := previous_bounds(elem, ctx)
	if !known {request_frame(ctx); return false}
	p := style.palette
	old := value^
	range := f64(maximum) - f64(minimum)
	travel := max(bounds.width - 20, 1)
	handle_left := f32(math.round((f64(clamp(value^, minimum, maximum))-f64(minimum))*f64(travel)/range))
	now := get_frame_time(ctx)

	if resp.middle_pressed && !resp.captured && !resp.pressed {
		x := math.round(resp.middle_origin.x - bounds.x)
		// QRect::center() of a 20 px handle is 9 px from its left edge.
		value^ = kde_slider_value_at(x-9, travel, minimum, maximum)
		left := f32(math.round((f64(value^)-f64(minimum))*f64(travel)/range))
		state^ = {mode = .Middle_Thumb, click_offset = x-left}
		set_focus(elem, false, ctx)
	} else if resp.pressed && state.mode != .Middle_Thumb && !resp.middle_held {
		x := resp.press_origin.x - bounds.x
		if x >= handle_left && x < handle_left+20 {
			state^ = {mode = .Thumb, click_offset = x-handle_left}
		} else if resp.press_origin.y >= bounds.y+7 && resp.press_origin.y < bounds.y+13 {
			target := kde_slider_value_at(x-9, travel, minimum, maximum)
			if target != value^ {
				delta := target < value^ ? -page_step : page_step
				value^ = kde_slider_step(value^, delta, minimum, maximum)
				state^ = {mode = .Page, page_delta = delta, next_repeat = now + .5}
			}
		}
	}
	switch state.mode {
	case .Idle:
	case .Thumb:
		if resp.captured || resp.released {
			x := resp.pointer_position.x - bounds.x - state.click_offset
			value^ = kde_slider_value_at(x, travel, minimum, maximum)
		}
		if !resp.captured {state^ = {}}
	case .Middle_Thumb:
		if resp.middle_held || resp.middle_released {
			x := math.round(resp.middle_position.x - bounds.x) - state.click_offset
			value^ = kde_slider_value_at(x, travel, minimum, maximum)
		}
		if !resp.middle_held {state^ = {}}
	case .Page:
		if resp.captured {
			if now >= state.next_repeat {
				next := kde_slider_step(value^, state.page_delta, minimum, maximum)
				if next == value^ {state^ = {}}
				else {value^ = next; state.next_repeat = now + .05}
			}
			if state.mode == .Page {schedule_frame_in(f32(state.next_repeat-now), ctx)}
		} else {
			state^ = {}
		}
	}
	kde_range_key(value, minimum, maximum, page_step, elem, ctx)
	value^ = clamp(value^, minimum, maximum)
	center := 10 + f32(math.round((f64(value^)-f64(minimum))*f64(travel)/range))
	draw_rect({0, 7, bounds.width, 6}, p.outline, corners(3), ctx = ctx)
	draw_rect({0, 7, center, 6}, p.accent, corners(3), ctx = ctx)
	draw_circle({center, 10}, 9.5, p.window, ctx = ctx, layer = .Foreground)
	draw_circle({center, 10}, 9.5, resp.hovered || resp.focused ? p.accent : p.outline,
	            1, ctx = ctx, layer = .Foreground)
	return old != value^
}

KDE_Rating_Icons :: struct {selected, unselected, preview: Image_Handle}

// KDE Frameworks 6.32 KRatingPainter's whole-star mode, left-to-right,
// with zero spacing. Pass the exact rating pixmaps from the icon theme.
kde_rating :: proc(value: ^int, count: int, size: f32, icons: KDE_Rating_Icons,
                   id: ID = {}, ctx: ^Context = nil) -> bool {
	if value == nil || count <= 0 || !(size > 0) || math.is_inf(size) {return false}
	elem, resp, opened := open_control(id, {pointer_only = true}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	w := size*f32(count)
	if !configure_box({width = fixed(w), height = fixed(size), layout_direction = .LeftToRight}, ctx) {return false}
	hover := -1
	if bounds, ok := previous_bounds(elem, ctx); ok && (resp.hovered || resp.pressed) {
		point := (resp.pressed ? resp.press_origin : resp.pointer_position) - [2]f32{bounds.x,bounds.y}
		if point.x >= 0 && point.x < w && point.y >= 0 && point.y < size {
			hover = clamp(int(point.x/size+.5), 0, count)
		}
	}
	changed := resp.pressed && hover >= 0 && hover != value^
	if changed {value^ = hover}
	rating := clamp(value^, 0, count)
	solid, preview := rating, rating
	if hover >= 0 {solid, preview = min(hover,rating), max(hover,rating)}
	for i in 0..<count {
		kde_icon(i < solid ? icons.selected : i < preview ? icons.preview : icons.unselected, size, ctx)
	}
	return changed
}

@(private)
kde_range_key :: proc(value: ^i32, minimum, maximum, page_step: i32, id: Element_ID, ctx: ^Context) {
	if get_focus(ctx) != id {return}
	if key_pressed(.Left, id, ctx = ctx) || key_pressed(.Down, id, ctx = ctx) {
		value^ = kde_slider_step(value^, -1, minimum, maximum)
	}
	if key_pressed(.Right, id, ctx = ctx) || key_pressed(.Up, id, ctx = ctx) {
		value^ = kde_slider_step(value^, 1, minimum, maximum)
	}
	if key_pressed(.Page_Down, id, ctx = ctx) {value^ = kde_slider_step(value^, -page_step, minimum, maximum)}
	if key_pressed(.Page_Up, id, ctx = ctx) {value^ = kde_slider_step(value^, page_step, minimum, maximum)}
	if key_pressed(.Home, id, ctx = ctx) {value^ = minimum}
	if key_pressed(.End, id, ctx = ctx) {value^ = maximum}
}

@(private)
kde_dial_value_at :: proc(point: [2]f32, bounds: Bounds, minimum, maximum: i32) -> i32 {
	x := f64(point.x - bounds.x - bounds.width*.5)
	y := f64(bounds.y + bounds.height*.5 - point.y)
	angle := math.atan2(y, x)
	// QDialPrivate::valueFromPoint, no wrapping or inverted appearance.
	if angle < -math.PI/2 {angle += 2*math.PI}
	fraction := clamp((4*math.PI/3-angle)/(5*math.PI/3), 0, 1)
	return i32(f64(minimum) + math.floor(.5 + (f64(maximum)-f64(minimum))*fraction))
}

// Qt's non-wrapping horizontal dial mapping. Breeze reserves 20 px for the
// handle and paints a 6 px groove; the style deliberately omits tickmarks.
kde_dial :: proc(value: ^i32, minimum, maximum: i32, style: KDE_Style, id: ID = {}, ctx: ^Context = nil) -> bool {
	if value == nil || maximum <= minimum {return false}
	elem, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if !configure_box({width = grow(), height = fixed(100)}, ctx) {return false}
	bounds, known := previous_bounds(elem, ctx)
	if !known {request_frame(ctx); return false}

	old := value^
	if resp.pressed || resp.captured || resp.released {
		value^ = kde_dial_value_at(resp.pointer_position, bounds, minimum, maximum)
	}
	kde_range_key(value, minimum, maximum, 10, elem, ctx)
	value^ = clamp(value^, minimum, maximum)

	radius := min(bounds.width, bounds.height)*.5 - 10
	if radius <= 0 {return old != value^}
	center := [2]f32{bounds.width*.5, bounds.height*.5}
	fraction := f32((f64(value^) - f64(minimum))/(f64(maximum) - f64(minimum)))
	start := f32(2*math.PI/3)
	span := f32(5*math.PI/3)
	angle := start + span*fraction
	handle := center + radius*[2]f32{math.cos(angle), math.sin(angle)}
	p := style.palette
	// Use the reference scheme's groove tones rather than blending linear
	// colors; KColorUtils does the mix in the palette's encoded color space.
	draw_arc(center, radius, start, span, p.outline, 6, ctx = ctx)
	if fraction > 0 {
		draw_arc(center, radius, start, span*fraction, p.accent, 6, ctx = ctx)
	}
	draw_circle(handle, 8.5, p.window, ctx = ctx, layer = .Foreground)
	draw_circle(handle, 8.5, resp.focused ? p.accent : p.outline, 1, ctx = ctx, layer = .Foreground)
	return old != value^
}

KDE_Key_Combination :: struct {
	key:       Key,
	modifiers: Modifiers,
}

KDE_Shortcut_Value :: struct {
	chords: [4]KDE_Key_Combination,
	count:  int,
}

KDE_Shortcut_Recorder :: struct {
	value:     KDE_Shortcut_Value,
	armed:     bool,
	first_key: Key,
	deadline:  f64,
}

// Kept as a lightweight lifecycle hook; Sati's own input stream now supplies
// all key presses, key releases, and focus changes without an SDL event watch.
kde_shortcut_attach :: proc(recorder: ^KDE_Shortcut_Recorder, ctx: ^Context = nil) -> bool {
	return recorder != nil
}

kde_shortcut_detach :: proc(recorder: ^KDE_Shortcut_Recorder) {
	if recorder == nil {return}
	kde_shortcut_blur(recorder)
}

// Call when the recorder is no longer submitted, e.g. on page navigation.
kde_shortcut_blur :: proc(recorder: ^KDE_Shortcut_Recorder) {
	if recorder == nil {return}
	recorder.armed = false
	recorder.deadline = 0
	recorder.first_key = .None
}

@(private)
kde_shortcut_apply :: proc(recorder: ^KDE_Shortcut_Recorder, event: Input_Event, now: f64) {
	if event.kind == .Key_Up {
		if recorder.first_key != .None && event.key == recorder.first_key {
			if recorder.value.count == len(recorder.value.chords) {
				recorder.first_key, recorder.deadline = .None, 0
			} else {
				recorder.deadline = now + 1
			}
		}
		return
	}
	if event.kind != .Key_Down || event.repeat {return}
	mods := event.modifiers
	if event.key == .Tab && (mods == {} || mods == {.Shift}) {
		recorder.first_key, recorder.deadline = .None, 0
		return
	}
	if recorder.first_key == .None {
		recorder.value.count = 0
		recorder.first_key = event.key
	}
	if plat.is_modifier_key(event.key) || recorder.value.count >= len(recorder.value.chords) {return}
	recorder.value.chords[recorder.value.count] = {event.key, mods}
	recorder.value.count += 1
}

kde_shortcut_text :: proc(value: KDE_Shortcut_Value, allocator := context.temp_allocator) -> string {
	builder := strings.builder_make(allocator)
	for i in 0..<clamp(value.count, 0, len(value.chords)) {
		chord := value.chords[i]
		if i > 0 {strings.write_string(&builder, ", ")}
		if .Super in chord.modifiers {strings.write_string(&builder, "Meta+")}
		if .Ctrl in chord.modifiers {strings.write_string(&builder, "Ctrl+")}
		if .Alt in chord.modifiers {strings.write_string(&builder, "Alt+")}
		if .Shift in chord.modifiers {strings.write_string(&builder, "Shift+")}
		strings.write_string(&builder, plat.key_name(chord.key))
	}
	return strings.to_string(builder)
}

// Matches the reference's four-chord recorder and its one-second finish delay.
kde_shortcut :: proc(recorder: ^KDE_Shortcut_Recorder, style: KDE_Style, id: ID = {},
                     ctx: ^Context = nil) -> (changed, pending: bool) {
	if recorder == nil {return}
	state := get_context_state(ctx)
	elem, resp, opened := open_control(id, {}, ctx)
	if !opened {return}
	defer close_box(ctx)
	old := recorder.value
	now := get_frame_time(ctx)
	lost_focus := false
	if state != nil && recorder.armed {
		for &event in state.interaction.input.events {
			if event.kind == .Window_Focus && !event.focused {
				lost_focus = true
				continue
			}
			if event.kind != .Key_Down && event.kind != .Key_Up {continue}
			t := event.timestamp_ns > 0 ? f64(event.timestamp_ns) / 1e9 : now
			if recorder.deadline > 0 && t >= recorder.deadline {
				recorder.first_key, recorder.deadline = .None, 0
			}
			kde_shortcut_apply(recorder, event, t)
		}
	}
	if lost_focus || get_focus(ctx) != elem {
		kde_shortcut_blur(recorder)
	} else {
		recorder.armed = true
		if recorder.deadline > 0 {
			if now >= recorder.deadline {
				recorder.first_key, recorder.deadline = .None, 0
			} else {
				schedule_frame_in(f32(recorder.deadline - now), ctx)
			}
		}
	}
	pending = recorder.first_key != .None && recorder.value.count < len(recorder.value.chords)
	p := style.palette
	if configure_box({width = grow(), height = fixed(32), alignment = {y = .Center},
	                   padding = {left = 6, top = 1, right = 1, bottom = 1}, color = p.view, corner_radius = corners(4),
	                   border = {{width = insets(1), color = resp.focused ? p.accent : p.outline}}}, ctx) {
		label := kde_shortcut_text(recorder.value)
		if pending && label != "" {label = fmt.tprintf("%s, ...", label)}
		if !pending && label == "" {label = "Press shortcut"}
		kde_text(label, style, ctx, recorder.value.count == 0 ? p.disabled : p.ink)
	}
	return old != recorder.value, pending
}

KDE_Date :: datetime.Date
KDE_Time :: struct {hour, minute: int}

KDE_Section_Editor :: struct {
	section: int,
	digits: int,
	typed: int,
}

KDE_Date_Popup :: struct {
	open: bool,
	month: KDE_Date, // Always the first day of the displayed month.
	original: KDE_Date,
	header: enum {Calendar, Months, Year},
	year_draft, menu_draft: [dynamic]u8,
	compact_calendar: bool,
	year_has_focus: bool,
}

KDE_MIN_DATE :: KDE_Date{1752, 9, 14}
KDE_MAX_DATE :: KDE_Date{9999, 12, 31}

kde_local_date :: proc() -> (date: KDE_Date, ok: bool) {
	raw := libc.time(nil)
	if raw == libc.time_t(-1) {return}
	tm := libc.localtime(&raw)
	if tm == nil {return}
	return {i64(tm.tm_year) + 1900, i8(tm.tm_mon) + 1, i8(tm.tm_mday)}, true
}

kde_date_text :: proc(value: KDE_Date) -> string {
	return fmt.tprintf("%d/%d/%02d", value.month, value.day, value.year % 100)
}

kde_time_text :: proc(value: KDE_Time) -> string {
	return fmt.tprintf("%d:%02d %s", (value.hour+11)%12+1, value.minute, value.hour < 12 ? "AM" : "PM")
}

@(private)
kde_date_ordinal :: proc(date: KDE_Date) -> datetime.Ordinal {
	n, _ := datetime.date_to_ordinal(date)
	return n
}

@(private)
kde_bound_date :: proc(date: KDE_Date) -> KDE_Date {
	ordinal := kde_date_ordinal(date)
	if ordinal < kde_date_ordinal(KDE_MIN_DATE) {return KDE_MIN_DATE}
	if ordinal > kde_date_ordinal(KDE_MAX_DATE) {return KDE_MAX_DATE}
	return date
}

@(private)
kde_date_set_section :: proc(value: ^KDE_Date, section, digit: int) {
	switch section {
	case 0: value.month = i8(clamp(digit, 1, 12))
	case 1:
		last, _ := datetime.last_day_of_month(value.year, value.month)
		value.day = i8(clamp(digit, 1, int(last)))
	case 2: value.year = i64(clamp(digit, int(KDE_MIN_DATE.year), int(KDE_MAX_DATE.year)))
	}
	last, _ := datetime.last_day_of_month(value.year, value.month)
	value.day = min(value.day, last)
	value^ = kde_bound_date(value^)
}

@(private)
KDE_Section_Event :: struct {
	step: int,
	digit: int, // -1 when no digit was entered.
	meridiem: int, // -1 when A/P was not pressed.
}

@(private)
kde_section_keys :: proc(
	edit: ^KDE_Section_Editor, elem: Element_ID, clock: bool, ctx: ^Context,
) -> KDE_Section_Event {
	event := KDE_Section_Event{digit = -1, meridiem = -1}
	if get_focus(ctx) != elem {
		edit.digits = 0
		return event
	}
	if key_pressed(.Left, elem, {.Ctrl}, ctx) {
		edit.section = max(edit.section - 1, 0)
		edit.digits = 0
	}
	if key_pressed(.Right, elem, {.Ctrl}, ctx) {
		edit.section = min(edit.section + 1, 2)
		edit.digits = 0
	}
	if key_pressed(.Up, elem, ctx = ctx) {event.step = 1}
	if key_pressed(.Down, elem, ctx = ctx) {event.step = -1}
	if event.step != 0 || key_pressed(.Enter, elem, ctx = ctx) {edit.digits = 0}
	if clock && edit.section == 2 {
		if key_pressed(.A, elem, ctx = ctx) {event.meridiem = 0}
		if key_pressed(.P, elem, ctx = ctx) {event.meridiem = 1}
		return event
	}
	for i in 0..<10 {
		if key_pressed(Key(int(Key.Num_0)+i), elem, ctx = ctx) {event.digit = i; break}
	}
	return event
}

@(private)
kde_numeric_prefix :: proc(edit: ^KDE_Section_Editor, digit, max_value: int, force_two_digits := false) -> int {
	n := edit.digits == 0 ? digit : edit.typed*10 + digit
	if n > max_value {
		edit.digits = 0
		return -1
	}
	edit.typed = n
	edit.digits += 1
	if edit.digits >= 2 || (!force_two_digits && n*10 > max_value) {
		edit.section = min(edit.section+1, 2)
		edit.digits = 0
	}
	return n
}

@(private)
kde_sections :: proc(
	parts, separators: [3]string, edit: ^KDE_Section_Editor, owner: Element_ID, style: KDE_Style, ctx: ^Context,
) {
	for value, i in parts {
		if separators[i] != "" {kde_text(separators[i], style, ctx)}
		_, resp, opened := open_control(id("section", u64(i)), {pointer_only = true, keep_focus = true}, ctx)
		if !opened {continue}
		if resp.pressed {
			edit.section, edit.digits = i, 0
			set_focus(owner, true, ctx)
		}
		selected := get_focus(ctx) == owner && edit.section == i
		if configure_box({height = fixed(20), alignment = {y = .Center},
		                  color = selected ? Color(style.palette.selection) : nil}, ctx) {
			kde_text(value, style, ctx)
		}
		close_box(ctx)
	}
}

@(private)
kde_arrow_control :: proc(direction: Shape_Direction, width, height: f32, style: KDE_Style,
                          id: ID, ctx: ^Context) -> bool {
	_, resp, opened := open_control(id, {pointer_only = true, keep_focus = true}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if configure_box({width = fixed(width), height = fixed(height), alignment = {x = .Center, y = .Center}}, ctx) {
		if box({width = fixed(20), height = fixed(17)}, ctx = ctx) {
			draw_chevron(direction, style.palette.ink, 1, ctx)
		}
	}
	return resp.activated
}

@(private)
kde_date_time_box :: proc(style: KDE_Style, resp: Response, ctx: ^Context) -> bool {
	p := style.palette
	return configure_box({
		width = grow(), height = fixed(32), color = p.view, corner_radius = corners(4),
		layout_direction = .LeftToRight, alignment = {y = .Center}, padding = {left = 6, top = 1, right = 1, bottom = 1},
		border = {{width = insets(1), color = resp.focused || resp.hovered ? p.accent : p.outline}},
	}, ctx)
}

// Short US time format from the reference: hour, minute and AM/PM sections.
kde_time_edit :: proc(value: ^KDE_Time, style: KDE_Style, id: ID = {}, ctx: ^Context = nil) -> bool {
	if value == nil {return false}
	elem, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if !kde_date_time_box(style, resp, ctx) {return false}
	edit, _ := element_state(KDE_Section_Editor, elem, ctx)
	if edit == nil {return false}
	old := value^
	keys := kde_section_keys(edit, elem, true, ctx)
	step := keys.step
	if keys.digit >= 0 {
		section := edit.section
		value_limit := section == 0 ? 12 : 59
		n := kde_numeric_prefix(edit, keys.digit, value_limit, section == 1)
		if n >= 0 {
			if section == 0 && n > 0 {value.hour = n%12 + (value.hour/12)*12}
			if section == 1 {value.minute = n}
		}
	}
	if keys.meridiem >= 0 {value.hour = value.hour%12 + keys.meridiem*12}
	if box({width = grow(), height = grow(), layout_direction = .LeftToRight,
	        alignment = {y = .Center}}, ctx = ctx) {
		kde_sections({fmt.tprintf("%d", (value.hour+11)%12+1), fmt.tprintf("%02d", value.minute),
		              value.hour < 12 ? "AM" : "PM"}, {"",":"," "}, edit, elem, style, ctx)
	}
	if box({width = fixed(20), height = grow(), layout_direction = .TopToBottom}, ctx = ctx) {
		if kde_arrow_control(.Up, 20, 16, style, "up", ctx) {step = 1; set_focus(elem, true, ctx)}
		if kde_arrow_control(.Down, 20, 16, style, "down", ctx) {step = -1; set_focus(elem, true, ctx)}
	}
	if step != 0 {
		switch edit.section {
		case 0: value.hour = clamp(value.hour + step, 0, 23)
		case 1: value.minute = clamp(value.minute + step, 0, 59)
		case 2: value.hour = value.hour%12 + clamp(value.hour/12+step, 0, 1)*12
		}
	}
	if old != value^ {request_frame(ctx)}
	return old != value^
}

// Short US Gregorian date format from the reference: month/day/two-digit
// year, sections moved with Ctrl+Left/Right, plus a calendar drop-down.
kde_date_edit :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, style: KDE_Style,
                       id: ID = {}, ctx: ^Context = nil) -> bool {
	if value == nil || popup == nil || kde_date_ordinal(value^) == 0 {return false}
	elem, resp, opened := open_control(id, {}, ctx)
	if !opened {return false}
	defer close_box(ctx)
	if !kde_date_time_box(style, resp, ctx) {return false}
	edit, _ := element_state(KDE_Section_Editor, elem, ctx)
	if edit == nil {return false}
	old := value^
	keys := kde_section_keys(edit, elem, false, ctx)
	current := [3]int{int(value.month), int(value.day), int(value.year)}
	if keys.step != 0 {
		kde_date_set_section(value, edit.section, current[edit.section]+keys.step)
	}
	if keys.digit >= 0 {
		section := edit.section
		limits := [3]int{12, 31, 99}
		n := kde_numeric_prefix(edit, keys.digit, limits[section], section == 2)
		if (section != 2 && n > 0) || (section == 2 && n >= 0 && edit.digits == 0) {
			// Qt initializes the short-format century window at 2000.
			if section == 2 {n += 2000}
			kde_date_set_section(value, section, n)
		}
	}
	if box({width = grow(), height = grow(), layout_direction = .LeftToRight,
	        alignment = {y = .Center}}, ctx = ctx) {
		kde_sections({fmt.tprintf("%d", value.month), fmt.tprintf("%d", value.day),
		              fmt.tprintf("%02d", value.year%100)}, {"","/","/"}, edit, elem, style, ctx)
	}
	if kde_arrow_control(.Down, 20, 32, style, "calendar-arrow", ctx) {
		popup.open = !popup.open
		popup.month = {value.year, value.month, 1}
		popup.original = value^
		popup.header = .Calendar
	}
	if popup.open {
		cfg := DEFAULT_POPOVER
		cfg.color = style.palette.view
		cfg.width = fixed(343)
		cfg.padding = {}
		cfg.child_gap = 0
		cfg.corner_radius = {}
		cfg.offset = {}
		cfg.border = {{width = insets(1), color = style.palette.outline}}
		cfg.dismiss_on_escape = false
		scope := open_popover(&popup.open, elem, cfg, "calendar-popup", ctx)
		if scope.opened {
			if key_pressed(.Escape, scope.focus_scope.id, ctx = ctx) {
				value^ = popup.original
				popup.open = false
			} else if kde_calendar(value, popup, style, ctx) {
				popup.open = false
			}
			close_popover(scope, ctx)
		}
	}
	if old != value^ {request_frame(ctx)}
	return old != value^
}

@(private)
kde_calendar :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^Context) -> bool {
	p := style.palette
	month := &popup.month
	compact := popup.compact_calendar
	cell_height, header_height: f32 = compact ? 24 : 30, compact ? 40 : 30
	shift: i64
	if box({width = grow(), height = fixed(header_height), color = compact ? p.window : p.accent,
	        layout_direction = .LeftToRight, alignment = {y = .Center}}, "month-bar", ctx) {
		if compact {
			if kde_arrow_control(.Left, 26, header_height, style, "previous-year", ctx) {shift = -12}
		}
		if kde_arrow_control(.Left, 28, header_height, style, "previous-month", ctx) {shift = -1}
		if box({width = grow(), height = grow()}, ctx = ctx) {}
		kde_calendar_month_picker(popup, style, ctx)
		kde_calendar_year_picker(popup, style, ctx)
		if box({width = grow(), height = grow()}, ctx = ctx) {}
		if kde_arrow_control(.Right, 28, header_height, style, "next-month", ctx) {shift = 1}
		if compact {
			if kde_arrow_control(.Right, 26, header_height, style, "next-year", ctx) {shift = 12}
		}
	}
	if shift != 0 {
		month^ = kde_date_shift_month(month^, shift)
		request_frame(ctx)
	}
	kde_calendar_keyboard(value, popup, ctx)
	if box({width = grow(), height = fixed(cell_height), color = p.window, layout_direction = .LeftToRight}, "weekdays", ctx) {
		for name, i in ([?]string{"Sun","Mon","Tue","Wed","Thu","Fri","Sat"}) {
			if box({width = grow(), height = grow(), alignment = {x = .Center, y = .Center}}, ctx = ctx) {
				kde_text(name, style, ctx, (i == 0 || i == 6) ? kde_srgb(compact ? 0x990000 : 0xff0000) : p.ink,
				         bold = compact)
			}
		}
	}
	start := kde_date_ordinal(month^)
	start -= datetime.Ordinal(datetime.day_of_week(start))
	chosen := false
	for row in 0..<6 {
		if box({width = grow(), height = fixed(cell_height), layout_direction = .LeftToRight}, id("week", u64(row)), ctx) {
			for col in 0..<7 {
				d, err := datetime.ordinal_to_date(start + datetime.Ordinal(row*7+col))
				if err != .None {continue}
				disabled := kde_bound_date(d) != d
				id := id("day", u64(col))
				_, resp, opened := open_control(id, {disabled = disabled, pointer_only = true, keep_focus = true}, ctx)
				if !opened {continue}
				if resp.activated {value^ = d; chosen = true}
				if configure_box({width = grow(), height = grow(), alignment = {x = .Center, y = .Center}, corner_radius = corners(compact && d == value^ ? 5 : 0),
				                   color = d == value^ ? p.accent : resp.hovered ? p.selection : p.view}, ctx) {
					ink := (disabled || d.month != month.month) ? p.disabled :
					       (d != value^ && (col == 0 || col == 6)) ? kde_srgb(compact ? 0x990000 : 0xff0000) : p.ink
					kde_text(fmt.tprintf("%d", d.day), style, ctx, ink, bold = compact && d == value^)
				}
				close_box(ctx)
			}
		}
	}
	return chosen
}

kde_date_popup_destroy :: proc(popup: ^KDE_Date_Popup) {
	if popup != nil {
		delete(popup.year_draft)
		delete(popup.menu_draft)
		popup^ = {}
	}
}

@(private)
kde_calendar_month_picker :: proc(popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^Context) {
	month_id, resp, opened := open_control("month-picker", {pointer_only = true, keep_focus = true}, ctx)
	if !opened {return}
	if configure_box({width = fixed(105), height = fixed(30), layout_direction = .LeftToRight,
	                   child_gap = 4, alignment = {x = .Center, y = .Center}}, ctx) {
		kde_text(fmt.tprintf("%v", datetime.Month(popup.month.month)), style, ctx, bold = !popup.compact_calendar)
		if !popup.compact_calendar {
			if box({width = fixed(20), height = fixed(17)}, ctx = ctx) {draw_chevron(.Down, style.palette.ink, 1, ctx)}
		}
	}
	close_box(ctx)
	if resp.activated {popup.header = popup.header == .Months ? .Calendar : .Months}
	if popup.header != .Months {return}
	open := true
	cfg := DEFAULT_POPOVER
	cfg.color = style.palette.view
	cfg.width = fixed(107)
	cfg.padding = {top = 4, bottom = 4}
	cfg.corner_radius = corners(4)
	cfg.child_gap = 0
	cfg.offset = {}
	cfg.border = {{width = insets(1), color = style.palette.outline}}
	scope := open_popover(&open, month_id, cfg, "month-menu", ctx)
	if !scope.opened {return}
	defer close_popover(scope, ctx)
	if !open {popup.header = .Calendar; return}
	for i in 1..=12 {
		can_pick := !(popup.month.year == KDE_MIN_DATE.year && i < int(KDE_MIN_DATE.month))
		_, resp, opened := open_control(id("month", u64(i)), {disabled = !can_pick}, ctx)
		if !opened {continue}
		if configure_box({width = grow(), height = fixed(29), alignment = {y = .Center}, padding = {left = 8},
		                  color = resp.hovered ? style.palette.selection : style.palette.view}, ctx) {
			kde_text(fmt.tprintf("%v", datetime.Month(i)), style, ctx, can_pick ? style.palette.ink : style.palette.disabled)
		}
		close_box(ctx)
		if resp.activated {
			popup.month.month = i8(i)
			popup.header = .Calendar
			request_frame(ctx)
		}
	}
}

@(private)
kde_calendar_year_picker :: proc(popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^Context) {
	if popup.header != .Year {
		_, resp, opened := open_control("year-picker", {pointer_only = true, keep_focus = true}, ctx)
		if !opened {return}
		if configure_box({width = fixed(48), height = fixed(30), alignment = {x = .Center, y = .Center}}, ctx) {
			kde_text(fmt.tprintf("%04d", popup.month.year), style, ctx, bold = !popup.compact_calendar)
		}
		close_box(ctx)
		if resp.activated {
			popup.header = .Year
			popup.year_has_focus = false
			clear(&popup.year_draft)
			append(&popup.year_draft, fmt.tprintf("%04d", popup.month.year))
			request_frame(ctx)
		}
		return
	}
	if box({width = fixed(48), height = fixed(30)}, "year-slot", ctx) {
		cfg := Text_Input_Config{width = fixed(48), height = fixed(30), max_bytes = 4,
		                         input_kind = .Number, padding = {left = 3, top = 4}}
		if !popup.year_has_focus {set_focus("year-editor", true, ctx)}
		result := kde_field(&popup.year_draft, style, cfg, "year-editor", ctx)
		if result.focused && !popup.year_has_focus {
			popup.year_has_focus = true
			if state := get_context_state(ctx); state != nil {
				state.text_edit.selection = {anchor = 0, cursor = len(popup.year_draft)}
				request_frame(ctx)
			}
		}
		if result.submitted || (popup.year_has_focus && result.lost_focus) {
			year: i64
			valid := len(popup.year_draft) > 0
			for byte in popup.year_draft {
				if byte < '0' || byte > '9' {valid = false; break}
				year = 10*year + i64(byte-'0')
			}
			if valid {
				popup.month.year = clamp(year, KDE_MIN_DATE.year, KDE_MAX_DATE.year)
				if popup.month.year == KDE_MIN_DATE.year {popup.month.month = max(popup.month.month, KDE_MIN_DATE.month)}
			}
			popup.header = .Calendar
			request_frame(ctx)
		}
		if !popup.year_has_focus {request_frame(ctx)}
	}
}

@(private)
kde_calendar_keyboard :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, ctx: ^Context) {
	if popup.header != .Calendar {return}
	elem, _, opened := open_control("calendar-keyboard", ctx = ctx)
	if !opened {return}
	defer close_box(ctx)
	if !configure_box({width = fixed(0), height = fixed(0)}, ctx) {return}
	if !popup.compact_calendar && get_focus(ctx) != elem {set_focus(elem, true, ctx)}
	days := 0
	if key_pressed(.Right, elem, ctx = ctx) {days = 1}
	if key_pressed(.Left, elem, ctx = ctx) {days = -1}
	if key_pressed(.Up, elem, ctx = ctx) {days = -7}
	if key_pressed(.Down, elem, ctx = ctx) {days = 7}
	if days != 0 {
		d, err := datetime.ordinal_to_date(kde_date_ordinal(value^) + datetime.Ordinal(days))
		if err == .None {
			value^ = kde_bound_date(d)
			popup.month = {value.year, value.month, 1}
		}
	}
	if key_pressed(.Enter, elem, ctx = ctx) {popup.open = false; request_frame(ctx)}
}

// Selects the contents of an already focused kde_field.
kde_select_field :: proc(id: ID, bytes: int, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || state.text_edit.owner != get_element_id(id, ctx) {return}
	state.text_edit.selection = {anchor = 0, cursor = bytes}
	request_frame(ctx)
}

KDE_Color_Selection :: struct {
	rgb, hsv: [3]int,
}

kde_color_set_rgb :: proc(color: ^KDE_Color_Selection, rgb: [3]int) {
	r, g, b := f32(rgb[0])/255, f32(rgb[1])/255, f32(rgb[2])/255
	h, s, v := cp_srgb_to_hsv(r, g, b)
	color^ = {rgb, {int(h), int(math.round(s*255)), int(math.round(v*255))}}
}

kde_color_set_hsv :: proc(color: ^KDE_Color_Selection, hsv: [3]int) {
	rgb := cp_hsv_to_linear_rgba(f32(hsv[0]), f32(hsv[1])/255, f32(hsv[2])/255, 1)
	color^ = {{int(math.round(linear_to_srgb_f32(rgb.r)*255)),
	           int(math.round(linear_to_srgb_f32(rgb.g)*255)),
	           int(math.round(linear_to_srgb_f32(rgb.b)*255))}, hsv}
}

kde_color_rgba :: proc(color: KDE_Color_Selection) -> RGBA {
	return color_from_srgb({f32(color.rgb[0])/255, f32(color.rgb[1])/255, f32(color.rgb[2])/255, 1})
}

// QColorDialog's hue/saturation plane and separate value strip. The plane
// asset is generated by export-icons.cpp using Qt's integer HSV mapping.
kde_color_plane :: proc(color: ^KDE_Color_Selection, plane: Image_Handle, style: KDE_Style, ctx: ^Context) -> bool {
	previous := color^
	if box({width = fixed(256), height = fixed(210), layout_direction = .LeftToRight,
	        alignment = {y = .Center}, child_gap = 16}, "color-plane-and-value", ctx) {
		elem, resp, opened := open_control("hue-saturation", ctx = ctx)
		if opened {
			if configure_box({width = fixed(222), height = fixed(202), padding = insets(1),
			                  clip = {horizontal = true, vertical = true},
			                  border = {{width = insets(1), color = style.palette.outline}}}, ctx) {
				if bounds, known := previous_bounds(elem, ctx); known && (resp.pressed || resp.captured || resp.released) {
					x := clamp(int(resp.pointer_position.x-bounds.x)-1, 0, 219)
					y := clamp(int(resp.pointer_position.y-bounds.y)-1, 0, 199)
					kde_color_set_hsv(color, {clamp(360-x*360/219, 0, 359), 255-y*255/199, color.hsv[2]})
				}
				if box({width = fixed(220), height = fixed(200), image = plane}, ctx = ctx) {
					x := f32((360-color.hsv[0])*219/360)
					y := f32((255-color.hsv[1])*199/255)
					// Foreground rectangles keep the cross above the image.
					draw_rect({x-9, y, 20, 2}, kde_srgb(0), ctx = ctx, layer = .Foreground)
					draw_rect({x, y-9, 2, 20}, kde_srgb(0), ctx = ctx, layer = .Foreground)
				}
			}
			close_box(ctx)
		}
		elem, resp, opened = open_control("value-strip", ctx = ctx)
		if opened {
			if configure_box({width = fixed(18), height = fixed(210)}, ctx) {
				if bounds, known := previous_bounds(elem, ctx); known && (resp.pressed || resp.captured || resp.released) {
					y := clamp(int(resp.pointer_position.y-bounds.y)-5, 0, 199)
					kde_color_set_hsv(color, {color.hsv[0], color.hsv[1], 255-y*255/199})
				}
				draw_rect({0, 4, 14, 202}, style.palette.outline, ctx = ctx)
				for y in 0..<200 {
					rgb := cp_hsv_to_linear_rgba(f32(color.hsv[0]), f32(color.hsv[1])/255, f32(255-y*255/199)/255, 1)
					draw_rect({1, f32(5+y), 12, 1}, rgb, ctx = ctx)
				}
				y := f32(5+(255-color.hsv[2])*199/255)
				draw_triangle({14,y}, {18,y-5}, {18,y+5}, style.palette.ink, ctx = ctx)
			}
			close_box(ctx)
		}
	}
	if previous != color^ {request_frame(ctx)}
	return previous != color^
}

kde_color_set_initial :: proc(color: ^KDE_Color_Selection, initial: RGBA) {
	kde_color_set_rgb(color, {int(math.round(linear_to_srgb_f32(initial.r)*255)),
	                          int(math.round(linear_to_srgb_f32(initial.g)*255)),
	                          int(math.round(linear_to_srgb_f32(initial.b)*255))})
}

@(private)
kde_field_group :: proc(style: KDE_Style, id: ID, ctx: ^Context, overlay_color: Color = nil) -> bool {
	if !open_box({}, id, ctx) {return false}
	edit := get_element_id("edit", ctx)
	focused := edit.id != 0 && get_focus(ctx) == edit
	configured := configure_box({width = grow(), height = fixed(32), layout_direction = .LeftToRight,
	                             padding = insets(1),
	                             alignment = {y = .Center}, color = style.palette.view, corner_radius = corners(4),
	                             overlay_color = overlay_color,
	                             border = {{width = insets(1), color = focused ? style.palette.accent : style.palette.outline}}}, ctx)
	if !configured {close_box(ctx)}
	return configured
}

@(private)
kde_field_inner :: proc(buffer: ^[dynamic]u8, style: KDE_Style, placeholder: string,
                         ctx: ^Context) -> Text_Input_Result {
	cfg := kde_field_config({placeholder = placeholder}, style)
	cfg.color = RGBA{}
	cfg.border = {{width = insets(0), color = RGBA{}}}
	return text_input(buffer, cfg, "edit", ctx)
}

kde_clearable_field :: proc(buffer: ^[dynamic]u8, placeholder: string, clear_icon: Image_Handle,
                             style: KDE_Style, widget_id: ID, ctx: ^Context = nil) -> Text_Input_Result {
	if buffer == nil || !kde_field_group(style, widget_id, ctx) {return {}}
	defer close_box(ctx)
	result := kde_field_inner(buffer, style, placeholder, ctx)
	if len(buffer^) == 0 {return result}
	_, resp, opened := open_control("clear", {pointer_only = true, keep_focus = true}, ctx)
	if !opened {return result}
	if configure_box({width = fixed(24), height = fixed(32), alignment = {x = .Center, y = .Center}}, ctx) {
		kde_icon(clear_icon, 16, ctx)
	}
	close_box(ctx)
	if resp.activated {
		clear(buffer)
		set_focus("edit", true, ctx)
		result.changed = true
		request_frame(ctx)
	}
	return result
}

// An editable combo with a caller-owned draft. The caller handles insertion
// on Return, since it owns the list and its allocation policy.
kde_editable_combo :: proc(draft: ^[dynamic]u8, selected: ^int, options: []string, style: KDE_Style,
                            widget_id: ID, ctx: ^Context = nil, overlay_color: Color = nil) -> Text_Input_Result {
	if draft == nil || selected == nil || !kde_field_group(style, widget_id, ctx, overlay_color) {return {}}
	defer close_box(ctx)
	owner := get_element_id({}, ctx)
	popup, _ := element_state(bool, owner, ctx)
	if popup == nil {return {}}
	result := kde_field_inner(draft, style, "", ctx)
	opened := kde_arrow_control(.Down, 24, 32, style, "arrow", ctx)
	field := get_element_id("edit", ctx)
	if opened || key_pressed(.F4, field, ctx = ctx) || key_pressed(.Down, field, {.Alt}, ctx) {
		popup^ = !popup^ && len(options) > 0
	}
	next := selected^
	if !popup^ && len(options) > 0 {
		if key_pressed(.Up, field, ctx = ctx) || key_pressed(.Page_Up, field, ctx = ctx) {next = max(0, next-1)}
		if key_pressed(.Down, field, ctx = ctx) || key_pressed(.Page_Down, field, ctx = ctx) {next = min(len(options)-1, next+1)}
	}
	if popup^ {
		cfg := DEFAULT_POPOVER
		if bounds, known := previous_bounds(owner, ctx); known {cfg.width = fixed(bounds.width)}
		cfg.padding = {top = 4, bottom = 4}
		cfg.child_gap = 0
		cfg.offset = {}
		cfg.color = style.palette.view
		cfg.border = {{width = insets(1), color = style.palette.outline}}
		scope := open_popover(popup, owner, cfg, "choices", ctx)
		if scope.opened {
			for value, i in options {
				_, resp, opened := open_control(id("choice", u64(i)), ctx = ctx)
				if !opened {continue}
				if configure_box({width = grow(), height = fixed(28), alignment = {y = .Center},
				                  padding = {left = 8}, color = (resp.hovered || resp.focused) ? style.palette.selection : style.palette.view}, ctx) {
					kde_text(value, style, ctx)
				}
				close_box(ctx)
				if resp.activated {next = i; popup^ = false}
			}
			close_popover(scope, ctx)
		}
	}
	if next != selected^ && 0 <= next && next < len(options) {
		selected^ = next
		clear(draft)
		append(draft, options[next])
		result.changed = true
		request_frame(ctx)
	}
	return result
}

// KColorButton paints a recessed swatch inside its push-button bevel.
kde_color_button :: proc(color: RGBA, style: KDE_Style, id: ID, ctx: ^Context = nil) -> bool {
	_, resp, opened := open_control(id, ctx = ctx)
	if !opened {return false}
	defer close_box(ctx)
	if configure_box({width = grow(), height = fixed(31), padding = insets(5), color = style.palette.window,
	                  corner_radius = corners(4), border = {{width = insets(1), color = (resp.focused || resp.hovered) ? style.palette.accent : style.palette.outline}}}, ctx) {
		if box({width = grow(), height = grow(), color = color,
		        border = {{width = insets(1), color = style.palette.accent}}}, ctx = ctx) {}
	}
	return resp.activated
}

@(private)
kde_full_date_text :: proc(date: KDE_Date) -> string {
	return fmt.tprintf("%d/%d/%04d", date.month, date.day, date.year)
}

@(private)
kde_full_date_parse :: proc(text: string) -> (date: KDE_Date, ok: bool) {
	parts := strings.split(text, "/", context.temp_allocator)
	if len(parts) != 3 || len(parts[2]) != 4 {return}
	parts_int: [3]int
	for part, i in parts {
		n, valid := strconv.parse_int(part, 10)
		if !valid {return}
		parts_int[i] = n
	}
	d, err := datetime.components_to_date(parts_int[2], parts_int[0], parts_int[1])
	return d, err == .None && kde_bound_date(d) == d
}

@(private)
kde_date_shift_month :: proc(date: KDE_Date, months: i64) -> KDE_Date {
	m := date.year*12 + i64(date.month)-1 + months
	m = clamp(m, KDE_MIN_DATE.year*12+i64(KDE_MIN_DATE.month)-1, KDE_MAX_DATE.year*12+11)
	last, _ := datetime.last_day_of_month(m/12, m%12+1)
	return {m/12, i8(m%12+1), min(date.day, last)}
}

@(private)
kde_date_shift_day :: proc(date: KDE_Date, days: int) -> KDE_Date {
	ordinal := clamp(kde_date_ordinal(date)+datetime.Ordinal(days), kde_date_ordinal(KDE_MIN_DATE), kde_date_ordinal(KDE_MAX_DATE))
	shifted, _ := datetime.ordinal_to_date(ordinal)
	return shifted
}

@(private)
kde_date_week_choices :: proc(date: KDE_Date, style: KDE_Style, ctx: ^Context) -> (KDE_Date, bool) {
	jan := kde_date_ordinal({date.year, 1, 1})
	jan_fourth := jan + 3
	week_one := jan_fourth - datetime.Ordinal((int(datetime.day_of_week(jan_fourth))+6)%7)
	week_start := jan - datetime.Ordinal((int(datetime.day_of_week(jan))+6)%7)
	dec := kde_date_ordinal({date.year, 12, 31})
	ordinal := kde_date_ordinal(date)
	weekday := (int(datetime.day_of_week(ordinal))+6)%7
	current := int((ordinal-week_start)/7)
	labels: [54]string
	count := int((dec-week_start)/7)+1
	for i in 0..<count {
		monday := week_start + datetime.Ordinal(i*7)
		week := int((monday-week_one)/7)+1
		suffix := ""
		if week < 1 {
			previous_fourth := kde_date_ordinal({date.year-1, 1, 4})
			previous_monday := previous_fourth - datetime.Ordinal((int(datetime.day_of_week(previous_fourth))+6)%7)
			week, suffix = int((monday-previous_monday)/7)+1, "*"
		} else if monday+3 > dec {
			week, suffix = 1, "*"
		}
		labels[i] = fmt.tprintf("Week %d%s", week, suffix)
	}
	cfg := DEFAULT_DROPDOWN
	cfg.width, cfg.height = fixed(89), fixed(32)
	cfg.padding = {left = 5, right = 3}
	cfg.color, cfg.font_size, cfg.corner_radius = style.palette.window, style.font_size, corners(4)
	if dropdown(&current, labels[:count], cfg, "week", ctx) {
		d, err := datetime.ordinal_to_date(week_start + datetime.Ordinal(current*7+weekday))
		if err == .None {return kde_bound_date(d), true}
	}
	return date, false
}

// KDateComboBox uses four digits in the short-date editor and adds the
// relative date actions below the calendar.
kde_date_combo :: proc(value: ^KDE_Date, draft: ^[dynamic]u8, popup: ^KDE_Date_Popup,
                       style: KDE_Style, id: ID, ctx: ^Context = nil) -> bool {
	if value == nil || draft == nil || popup == nil || !kde_field_group(style, id, ctx) {return false}
	defer close_box(ctx)
	old := value^
	if !popup.open {
		field_id := get_element_id("edit", ctx)
		if key_pressed(.Up, field_id, ctx = ctx) {
			value^ = kde_date_shift_day(value^, 1)
		} else if key_pressed(.Down, field_id, ctx = ctx) {
			value^ = kde_date_shift_day(value^, -1)
		} else if key_pressed(.Page_Up, field_id, ctx = ctx) {
			value^ = kde_date_shift_month(value^, 1)
		} else if key_pressed(.Page_Down, field_id, ctx = ctx) {
			value^ = kde_date_shift_month(value^, -1)
		}
		if old != value^ || (len(draft^) == 0 && get_focus(ctx) != field_id) {
			clear(draft)
			append(draft, kde_full_date_text(value^))
		}
	}
	field := kde_field_inner(draft, style, "", ctx)
	if old == value^ && (field.submitted || field.lost_focus) {
		if date, ok := kde_full_date_parse(string(draft^[:])); ok {value^ = date}
	}
	if kde_arrow_control(.Down, 24, 32, style, "calendar-arrow", ctx) {
		popup.open = !popup.open
		popup.original = value^
		popup.month = {value.year, value.month, 1}
		popup.header = .Calendar
		popup.compact_calendar = true
		clear(&popup.menu_draft)
		append(&popup.menu_draft, kde_full_date_text(value^))
	}
	if popup.open {
		cfg := DEFAULT_POPOVER
		cfg.width = fixed(288)
		cfg.color = style.palette.window
		cfg.padding = insets(4)
		cfg.offset = {}
		cfg.child_gap = 0
		cfg.corner_radius = corners(4)
		cfg.border = {{width = insets(1), color = style.palette.outline}}
		cfg.dismiss_on_escape = false
		scope := open_popover(&popup.open, get_element_id({}, ctx), cfg, "kde-date-menu", ctx)
		if scope.opened {
			if key_pressed(.Escape, scope.focus_scope.id, ctx = ctx) {
				value^ = popup.original
				popup.open = false
			} else if kde_calendar(value, popup, style, ctx) {
				popup.open = false
			}
			if box({width = grow(), height = fixed(34), child_gap = 2, layout_direction = .LeftToRight},
			       "calendar-entry-row", ctx) {
				field := kde_field(&popup.menu_draft, style, {}, "calendar-date", ctx)
				if field.submitted {
					if date, ok := kde_full_date_parse(string(popup.menu_draft[:])); ok {
						value^ = date
						popup.open = false
					}
				}
				if date, changed := kde_date_week_choices(value^, style, ctx); changed {
					value^ = date
					popup.month = {date.year, date.month, 1}
					clear(&popup.menu_draft)
					append(&popup.menu_draft, kde_full_date_text(date))
				}
			}
			if box({width = grow(), height = fixed(1), color = style.palette.outline}, ctx = ctx) {}
			if today, ok := kde_local_date(); ok {
				labels := [9]string{"Next Year", "Next Month", "Next Week", "Tomorrow", "Today", "Yesterday",
				                    "Last Week", "Last Month", "Last Year"}
				dates := [9]KDE_Date{kde_date_shift_month(today, 12), kde_date_shift_month(today, 1),
				                     kde_date_shift_day(today, 7), kde_date_shift_day(today, 1), today,
				                     kde_date_shift_day(today, -1), kde_date_shift_day(today, -7),
				                     kde_date_shift_month(today, -1), kde_date_shift_month(today, -12)}
				for label, i in labels {
					_, resp, opened := open_control(Element_Key{name = "relative-date", index = u64(i)}, ctx = ctx)
					if !opened {continue}
					if configure_box({width = grow(), height = fixed(29), alignment = {y = .Center},
					                  padding = {left = 15}, color = (resp.hovered || resp.focused) ? style.palette.selection : style.palette.window}, ctx) {
						kde_text(label, style, ctx)
					}
					close_box(ctx)
					if resp.activated {value^ = dates[i]; popup.open = false}
				}
			}
			close_popover(scope, ctx)
		}
	}
	if old != value^ {
		clear(draft)
		append(draft, kde_full_date_text(value^))
		request_frame(ctx)
	}
	return old != value^
}

// The toolbar queries and edits the same history and insertion marks as its
// associated text field. Undo is routed through the normal editor command.
kde_editor_state :: proc(field: Element_ID, ctx: ^Context = nil) -> (bold, can_undo: bool) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 {return}
	edit := &state.text_edit
	if edit.owner == field {
		start, end, empty := text_selection_bounds(edit.selection)
		if edit.rich != nil {
			marks := rich_marks_at(edit.rich.spans[:], start, end, empty)
			if empty && edit.typing_at == start {marks = edit.typing_marks}
			bold = .Bold in marks
		}
		can_undo = edit.undo_cursor > 0
	} else if history, ok := edit.suspended_undo[field]; ok {
		can_undo = history.undo_cursor > 0
	}
	return
}

kde_editor_undo :: proc(field: Element_ID, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 {return}
	set_focus(field, true, ctx)
	text_bridge_push_command(state, {kind = .Undo, target_owner = field})
}
