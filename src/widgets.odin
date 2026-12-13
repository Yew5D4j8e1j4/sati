package sati

import "core:math"
import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"

// ============================================================================
// Gruvbox Dark Design System, Typography Scale & Shared Helpers
// ============================================================================

WIDGET_FONT_SIZE_XS :: 11
WIDGET_FONT_SIZE_SM :: 12
WIDGET_FONT_SIZE_MD :: 13
WIDGET_FONT_SIZE_LG :: 15

WIDGET_RADIUS_SM   :: 4
WIDGET_RADIUS_MD   :: 6
WIDGET_RADIUS_LG   :: 8
WIDGET_RADIUS_XL   :: 10
WIDGET_RADIUS_PILL :: 999

RADIUS_SM   :: Corner_Radius{WIDGET_RADIUS_SM, WIDGET_RADIUS_SM, WIDGET_RADIUS_SM, WIDGET_RADIUS_SM}
RADIUS_MD   :: Corner_Radius{WIDGET_RADIUS_MD, WIDGET_RADIUS_MD, WIDGET_RADIUS_MD, WIDGET_RADIUS_MD}
RADIUS_LG   :: Corner_Radius{WIDGET_RADIUS_LG, WIDGET_RADIUS_LG, WIDGET_RADIUS_LG, WIDGET_RADIUS_LG}
RADIUS_XL   :: Corner_Radius{WIDGET_RADIUS_XL, WIDGET_RADIUS_XL, WIDGET_RADIUS_XL, WIDGET_RADIUS_XL}
RADIUS_PILL :: Corner_Radius{WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL}

GRUVBOX_BG0_H       :: RGBA{0.01228649, 0.01444384, 0.01520851, 1.0} // #1d2021 - deep recessed well
GRUVBOX_BG0         :: RGBA{0.02121901, 0.02121901, 0.02121901, 1.0} // #282828 - base dark canvas
GRUVBOX_BG0_S       :: RGBA{0.03189603, 0.02955683, 0.02842604, 1.0} // #32302f - elevated panel / header
GRUVBOX_BG1         :: RGBA{0.04518620, 0.03954624, 0.03688945, 1.0} // #3c3836 - control surface
GRUVBOX_BG2         :: RGBA{0.08021982, 0.06662594, 0.05951124, 1.0} // #504945 - hover surface / border
GRUVBOX_BG3         :: RGBA{0.13286832, 0.10702310, 0.08865559, 1.0} // #665c54 - menu border / bevel highlight
GRUVBOX_BG4         :: RGBA{0.20155625, 0.15896084, 0.12743768, 1.0} // #7c6f64 - hovered border / knob off

GRUVBOX_FG0         :: RGBA{0.96468625, 0.87962240, 0.57112483, 1.0} // #fbf1c7 - bright cream ink
GRUVBOX_FG1         :: RGBA{0.83076988, 0.70837578, 0.44520119, 1.0} // #ebdbb2 - primary ink
GRUVBOX_FG2         :: RGBA{0.66538730, 0.55201140, 0.35640014, 1.0} // #d5c4a1 - subtle bright ink
GRUVBOX_FG3         :: RGBA{0.50888132, 0.42326767, 0.29177065, 1.0} // #bdae93 - secondary ink
GRUVBOX_GRAY        :: RGBA{0.28744084, 0.22696587, 0.17464740, 1.0} // #928374 - muted / placeholder

GRUVBOX_RED         :: RGBA{0.96468625, 0.06662594, 0.03433981, 1.0} // #fb4934 - danger / invalid
GRUVBOX_RED_DIM     :: RGBA{0.60382734, 0.01764195, 0.01228649, 1.0} // #cc241d - danger depth lip
GRUVBOX_RED_BG      :: RGBA{0.04518620, 0.01599629, 0.01444384, 1.0} // #3c2220 - danger tint surface
GRUVBOX_GREEN       :: RGBA{0.47932018, 0.49693300, 0.01938236, 1.0} // #b8bb26 - active toggle / positive
GRUVBOX_GREEN_DIM   :: RGBA{0.31398871, 0.30946892, 0.01032982, 1.0} // #98971a - green depth lip
GRUVBOX_GREEN_TRACK :: RGBA{0.03189603, 0.04231141, 0.01680738, 1.0} // #323a23 - recessed green groove
GRUVBOX_YELLOW      :: RGBA{0.95597335, 0.50888132, 0.02842604, 1.0} // #fabd2f - focus ring / warning
GRUVBOX_YELLOW_DIM  :: RGBA{0.67954247, 0.31854678, 0.01520851, 1.0} // #d79921 - warning depth lip
GRUVBOX_YELLOW_BG   :: RGBA{0.04666509, 0.03433981, 0.01520851, 1.0} // #3d3421 - warning tint surface
GRUVBOX_BLUE        :: RGBA{0.22696587, 0.37626212, 0.31398871, 1.0} // #83a598 - info accent
GRUVBOX_BLUE_BG     :: RGBA{0.01938236, 0.03310477, 0.03189603, 1.0} // #263332 - info tint surface
GRUVBOX_PURPLE      :: RGBA{0.65140564, 0.23839757, 0.32777810, 1.0} // #d3869b - secondary accent
GRUVBOX_AQUA        :: RGBA{0.27049779, 0.52711513, 0.20155625, 1.0} // #8ec07c - soft highlight
GRUVBOX_ORANGE      :: RGBA{0.99110210, 0.21586050, 0.00972122, 1.0} // #fe8019 - signature Gruvbox accent
GRUVBOX_ORANGE_DIM  :: RGBA{0.67244316, 0.10946171, 0.00439144, 1.0} // #d65d0e - orange depth lip

GRUVBOX_SELECTED_BG :: RGBA{0.06301002, 0.04518620, 0.02955683, 1.0} // #473c30 - warm amber selection
GRUVBOX_BEVEL_TOP   :: RGBA{0.96398752, 0.87941546, 0.57048160, 0.10} // warm top-edge keycap sheen
GRUVBOX_BEVEL_BOT   :: RGBA{0.00657140, 0.00745287, 0.00798583, 0.65} // grounded bottom depth lip
GRUVBOX_INSET_TOP   :: RGBA{0.00489631, 0.00542287, 0.00598106, 0.55} // top shadow inside recessed wells
GRUVBOX_BACKDROP    :: RGBA{0.00657140, 0.00745287, 0.00798583, 0.68} // warm dark modal scrim

GRUVBOX_DARK_PALETTE :: Theme_Palette{
	color_background      = GRUVBOX_BG0,
	color_recessed        = GRUVBOX_BG0_H,
	color_sidebar         = GRUVBOX_BG0,
	color_surface         = GRUVBOX_BG1,
	color_input           = GRUVBOX_BG0_H,
	color_menu            = GRUVBOX_BG0_S,
	color_header          = GRUVBOX_BG0_S,
	color_hovered         = GRUVBOX_BG2,
	color_pressed         = GRUVBOX_BG0_S,
	color_selected        = GRUVBOX_SELECTED_BG,
	color_border          = GRUVBOX_BG2,
	color_border_hovered  = GRUVBOX_BG4,
	color_focus_border    = GRUVBOX_YELLOW,
	color_selected_border = GRUVBOX_ORANGE,
	color_menu_border     = GRUVBOX_BG3,
	color_danger_border   = GRUVBOX_RED,
	color_line            = GRUVBOX_BG1,
	color_scroll_thumb    = GRUVBOX_BG3,
	color_accent          = GRUVBOX_ORANGE,
	color_text            = GRUVBOX_FG1,
	color_text_bright     = GRUVBOX_FG0,
	color_text_secondary  = GRUVBOX_FG3,
	color_text_disabled   = GRUVBOX_BG4,
	color_text_muted         = GRUVBOX_GRAY,
	color_text_subtle        = GRUVBOX_BG4,
	color_primary            = {0.05951124, 0.07036010, 0.03560131, 1.0},
	color_primary_hovered    = {0.08650046, 0.10702310, 0.04518620, 1.0},
	color_primary_pressed    = {0.03310477, 0.04231141, 0.02028856, 1.0},
	color_accent_border      = GRUVBOX_ORANGE_DIM,
	color_accent_text        = GRUVBOX_FG0,
	color_selection_inactive = GRUVBOX_BG1,
	color_text_selection     = GRUVBOX_SELECTED_BG,
	color_danger             = GRUVBOX_RED,
	color_danger_fill        = GRUVBOX_RED_BG,
	color_danger_hovered     = GRUVBOX_RED,
	color_danger_pressed     = GRUVBOX_RED_DIM,
	color_folder             = GRUVBOX_YELLOW,
}

@(private)
widget_palette :: proc(ctx: ^Context) -> Theme_Palette {
	p := get_palette(ctx)
	if p.color_background == {} && p.color_surface == {} && p.color_text == {} {
		return GRUVBOX_DARK_PALETTE
	}
	return p
}

@(private)
color_or :: proc(override: Color, fallback: RGBA) -> Color {
	if override != nil {return override}
	return fallback
}

@(private)
default_radius :: proc(r: Corner_Radius, fallback: f32) -> Corner_Radius {
	return r != {} ? r : corners(fallback)
}

@(private)
resolve_font_size :: proc(size, fallback: u16) -> u16 {
	return size > 0 ? size : fallback
}

@(private)
set_element_borders :: proc(state: ^State, elem_idx: int, borders: []Border) {
	if state == nil || elem_idx < 0 || elem_idx >= len(state.layout.building.elements) {return}
	if cloned, err := slice.clone(borders, scratch_allocator(&state.scratch)); err == nil {
		state.layout.building.elements[elem_idx].borders = cloned
	}
}

Control_Colors :: struct {
	color_hovered, color_pressed, color_focused, color_focus_border: Color,
}

Button_Variant :: enum u8 {
	Default,
	Primary,
	Tonal,
	Ghost,
	Danger,
}

Button_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	variant:           Button_Variant,
	font_size:         u16,
}

DEFAULT_BUTTON :: Button_Config{
	height        = {mode = .Fixed, value = 32},
	padding       = {left = 14, right = 14, top = 2, bottom = 2},
	alignment     = {x = .Center, y = .Center},
	corner_radius = RADIUS_MD,
	font_size     = WIDGET_FONT_SIZE_SM,
}

Button_Scope :: struct {
	opened:   bool,
	response: Response,
	ink:      RGBA,
}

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
	palette := widget_palette(ctx)
	style, foreground, border_color := resolve_button_style(config, palette, response)
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_MD)
	is_ghost_idle := config.variant == .Ghost && !response.hovered && !response.held && !response.focused
	tactile_borders := [3]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = border_color},
		{width = {top = 1}, color = response.held ? GRUVBOX_INSET_TOP : GRUVBOX_BEVEL_TOP},
		{width = {bottom = response.held || config.disabled ? 1 : 2}, color = GRUVBOX_BEVEL_BOT},
	}
	flat_border := [1]Border{{width = insets(1), color = border_color}}
	if len(style.border) == 0 && !is_ghost_idle {
		style.border = (config.disabled || config.variant == .Ghost) ? flat_border[:] : tactile_borders[:]
	}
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
	if label != "" {text(label, {color = scope.ink, font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)}, ctx)}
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
	fill, border, foreground := button_variant_colors(theme, config.variant, config.disabled, response.hovered, response.held)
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
		border_color = color_or(config.color_focus_border, theme.color_focus_border)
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
button_variant_colors :: proc(theme: Theme_Palette, variant: Button_Variant, disabled, hovered, held: bool) ->
	(fill, border, label: RGBA) {
	if disabled {return theme.color_sidebar, theme.color_line, theme.color_text_disabled}
	switch variant {
	case .Default:
		return button_colors(theme, false, hovered, held)
	case .Primary:
		fill, border, label = theme.color_accent, GRUVBOX_ORANGE_DIM, theme.color_recessed
		if hovered {fill, border = GRUVBOX_YELLOW, GRUVBOX_ORANGE_DIM}
		if held {fill, border = GRUVBOX_ORANGE_DIM, GRUVBOX_ORANGE_DIM}
		return
	case .Tonal:
		fill, border, label = theme.color_selected, theme.color_selected_border, theme.color_text_bright
		if hovered {fill, border = theme.color_hovered, theme.color_accent}
		if held {fill, border = theme.color_pressed, theme.color_selected_border}
		return
	case .Ghost:
		fill, border, label = {}, {}, theme.color_text
		if hovered {fill, border, label = theme.color_hovered, theme.color_border, theme.color_text_bright}
		if held {fill, border, label = theme.color_pressed, theme.color_menu_border, theme.color_text_bright}
		return
	case .Danger:
		fill, border, label = GRUVBOX_RED, GRUVBOX_RED_DIM, theme.color_recessed
		if hovered {fill, border = theme.color_danger_border, GRUVBOX_RED_DIM}
		if held {fill, border = GRUVBOX_RED_DIM, GRUVBOX_RED_DIM}
		return
	}
	return button_colors(theme, false, hovered, held)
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
		return color_or(colors.color_focus_border, theme.color_focus_border)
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

Check_State :: enum u8 {
	Unchecked,
	Checked,
	Indeterminate,
}

Checkbox_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_checked:     Color,
	box_size:          f32,
	font_size:         u16,
}

DEFAULT_CHECKBOX :: Checkbox_Config{
	alignment = {y = .Center},
	child_gap = 10,
	padding   = {top = 3, bottom = 3},
	box_size  = 18,
	font_size = WIDGET_FONT_SIZE_SM,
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

	palette := widget_palette(ctx)
	box_size := config.box_size > 0 ? config.box_size : 18
	checked := value != nil && value^
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	unchecked_borders := [2]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = border_color},
		{width = {top = 1}, color = GRUVBOX_INSET_TOP},
	}
	checked_rim: Color = GRUVBOX_ORANGE_DIM
	if response.focused {checked_rim = border_color}
	checked_borders := [3]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = checked_rim},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	track_color: Color = config.disabled ? palette.color_sidebar : palette.color_input

	{
		box_fill: Color = track_color
		active_borders := unchecked_borders[:]
		if checked && !config.disabled {
			box_fill = color_or(config.color_checked, palette.color_accent)
			active_borders = checked_borders[:]
		}
		box({
			width         = fixed(box_size),
			height        = fixed(box_size),
			corner_radius = corners(5),
			color         = box_fill,
			border        = active_borders,
		}, nil, ctx)
		if checked {
			mark_color: Color = config.disabled ? palette.color_text_disabled : palette.color_recessed
			draw_checkmark(mark_color, 2.2, ctx)
		}
	}

	if label != "" {
		text(label, {color = control_label_color(palette, config.disabled, response.hovered), font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)}, ctx)
	}
	apply_control_cursor(config.disabled, response, ctx)
	return changed
}

// Three-state checkbox supporting Unchecked, Checked, and Indeterminate (e.g. table/tree "select all").
tri_state_checkbox :: proc(
	label: string,
	check_state: ^Check_State,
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
	if check_state != nil && response.activated && !config.disabled {
		check_state^ = check_state^ == .Checked ? .Unchecked : .Checked
		changed = true
		request_frame(ctx)
	}

	palette := widget_palette(ctx)
	box_size := config.box_size > 0 ? config.box_size : 18
	cur := check_state != nil ? check_state^ : .Unchecked
	active := cur != .Unchecked
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	unchecked_borders := [2]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = border_color},
		{width = {top = 1}, color = GRUVBOX_INSET_TOP},
	}
	checked_rim: Color = GRUVBOX_ORANGE_DIM
	if response.focused {checked_rim = border_color}
	checked_borders := [3]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = checked_rim},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	box_fill: Color = config.disabled ? palette.color_sidebar : palette.color_input
	active_borders := unchecked_borders[:]
	if active && !config.disabled {
		box_fill = color_or(config.color_checked, palette.color_accent)
		active_borders = checked_borders[:]
	}
	{
		box({
			width         = fixed(box_size),
			height        = fixed(box_size),
			corner_radius = corners(5),
			color         = box_fill,
			border        = active_borders,
		}, nil, ctx)
		mark_color: Color = config.disabled ? palette.color_text_disabled : palette.color_recessed
		if cur == .Checked {
			draw_checkmark(mark_color, 2.2, ctx)
		} else if cur == .Indeterminate {
			draw_line({0.24, 0.5}, {0.76, 0.5}, mark_color, 2.2, false, .Normalized, ctx)
		}
	}

	if label != "" {
		text(label, {color = control_label_color(palette, config.disabled, response.hovered), font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)}, ctx)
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
	font_size:         u16,
}

DEFAULT_TOGGLE :: Toggle_Config{
	alignment      = {y = .Center},
	child_gap      = 10,
	padding        = {top = 3, bottom = 3},
	track_width    = 48,
	track_height   = 24,
	drag_to_toggle = true,
	font_size      = WIDGET_FONT_SIZE_SM,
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

	palette := widget_palette(ctx)
	track_w := config.track_width > 0 ? config.track_width : 48
	track_h := config.track_height > 0 ? config.track_height : 24
	pad: f32 = track_h >= 22 ? 3 : 2
	thumb_size := max(track_h - 2 * pad, 4)
	travel := max(track_w - 2 * pad - thumb_size, 0)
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
		} else if !grabbed && !step_spring(&drag.motion, fraction, get_frame_dt(ctx), {duration = 0.36, bounce = 0.32}) {
			request_frame(ctx)
		}
		fraction = clamp(drag.motion.value, 0, 1)
	}
	checked := value != nil && value^
	border_color := control_border_color(palette, config.colors, config.disabled, response)

	track_fill: Color = palette.color_input
	if config.disabled {
		track_fill = palette.color_sidebar
	} else if checked {
		track_fill = color_or(config.color_checked, GRUVBOX_GREEN_TRACK)
	}

	track_rim: Color = border_color
	if !config.disabled && checked && !response.focused {
		track_rim = response.hovered ? GRUVBOX_GREEN : GRUVBOX_GREEN_DIM
	}
	track_borders := [2]Border{
		{width = insets(response.focused && !config.disabled ? 2 : 1), color = track_rim},
		{width = {top = 2}, color = GRUVBOX_INSET_TOP},
	}

	thumb_fill: Color
	if config.disabled {
		thumb_fill = palette.color_text_disabled
	} else if config.color_thumb != nil {
		thumb_fill = config.color_thumb
	} else if checked {
		thumb_fill = response.hovered ? GRUVBOX_FG0 : GRUVBOX_GREEN
	} else {
		thumb_fill = response.hovered ? GRUVBOX_BG4 : GRUVBOX_BG3
	}

	thumb_borders_off := [3]Border{
		{width = {left = 1, top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
		{width = insets(1), color = GRUVBOX_BG2},
	}
	thumb_borders_on := [3]Border{
		{width = {right = 1, top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_GREEN_DIM},
		{width = insets(1), color = GRUVBOX_GREEN_DIM},
	}
	thumb_borders: []Border
	if !config.disabled {
		thumb_borders = checked ? thumb_borders_on[:] : thumb_borders_off[:]
	}

	{
		box({
			width            = fixed(track_w),
			height           = fixed(track_h),
			padding          = insets(pad),
			alignment        = {y = .Center},
			layout_direction = .LeftToRight,
			corner_radius    = corners(track_h * 0.5),
			color            = track_fill,
			border           = track_borders[:],
		}, track_id, ctx)
		thumb_w := grabbed && !reduced ? min(thumb_size + 4, track_w - 2 * pad) : thumb_size
		{box({width = fixed(fraction * max(track_w - 2 * pad - thumb_w, 0))}, nil, ctx)}
		{box({
			width         = fixed(thumb_w),
			height        = fixed(thumb_size),
			corner_radius = corners(thumb_size * 0.5),
			color         = thumb_fill,
			border        = thumb_borders,
		}, nil, ctx)}
	}

	if label != "" {
		text(label, {color = control_label_color(palette, config.disabled, response.hovered), font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)}, ctx)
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
	height       = {mode = .Fixed, value = 26},
	track_height = 6,
	thumb_width  = 16,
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

	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = config.orientation == .Vertical ? .TopToBottom : .LeftToRight
	style.alignment = config.orientation == .Vertical ? Alignment{x = .Center} : Alignment{y = .Center}
	style.padding = {}
	focus_border: [1]Border
	if response.focused && len(style.border) == 0 {
		focus_border[0] = {width = insets(1), color = color_or(config.color_focus_border, palette.color_focus_border)}
		style.border = focus_border[:]
		style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_MD)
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
	track_color := color_or(config.color_track, palette.color_input)
	fill_color := color_or(config.color_fill, palette.color_accent)
	thumb_color := color_or(config.color_thumb, palette.color_surface)
	if config.disabled {
		track_color = palette.color_sidebar
		fill_color = palette.color_line
		thumb_color = palette.color_sidebar
	} else if response.held || response.dragging {
		thumb_color = color_or(config.color_pressed, palette.color_pressed)
	} else if response.hovered {
		thumb_color = color_or(config.color_hovered, palette.color_hovered)
	}
	if !config.disabled && config.color_thumb == nil && !response.held && !response.dragging && !response.hovered {
		thumb_color = GRUVBOX_FG1
	} else if !config.disabled && config.color_thumb == nil && (response.hovered || response.held || response.dragging) {
		thumb_color = GRUVBOX_FG0
	}
	thumb_border := [3]Border{
		{width = insets(1), color = response.focused ? palette.color_focus_border : (response.dragging || response.held ? palette.color_accent : GRUVBOX_BG2)},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	track_border := [1]Border{{width = insets(1), color = palette.color_line}}
	track_r := corners(track_height * 0.5)
	thumb_r := corners(thumb_width * 0.5)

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
		{box({width = fixed(track_height), height = top_h, color = track_color, corner_radius = track_r, border = track_border[:]}, nil, ctx)}
		{
			box({width = fixed(thumb_width), height = fixed(thumb_h), color = thumb_color, corner_radius = thumb_r, border = thumb_border[:]}, nil, ctx)
			if !config.disabled {
				dot_size := max(thumb_width * 0.32, 4)
				draw_rect({(thumb_width - dot_size) * 0.5, (thumb_h - dot_size) * 0.5, dot_size, dot_size}, fill_color, corners(dot_size * 0.5), .Local, .Foreground, ctx)
			}
		}
		{box({width = fixed(track_height), height = bottom_h, color = fill_color, corner_radius = track_r}, nil, ctx)}
	} else {
		left_width: Axis_Sizing
		right_width := grow()
		if has_bounds {left_width = fixed(fraction * max(bounds.width - thumb_width, 0))} else if fraction >= 1 {left_width = grow(); right_width = fixed(0)} else {left_width = percent(fraction * 0.85)}
		{box({width = left_width, height = fixed(track_height), color = fill_color, corner_radius = track_r}, nil, ctx)}
		{
			box({width = fixed(thumb_width), height = fixed(thumb_width), color = thumb_color, corner_radius = thumb_r, border = thumb_border[:]}, nil, ctx)
			if !config.disabled {
				dot_size := max(thumb_width * 0.32, 4)
				dot_off := (thumb_width - dot_size) * 0.5
				draw_rect({dot_off, dot_off, dot_size, dot_size}, fill_color, corners(dot_size * 0.5), .Local, .Foreground, ctx)
			}
		}
		{box({width = right_width, height = fixed(track_height), color = track_color, corner_radius = track_r, border = track_border[:]}, nil, ctx)}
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
	thickness    = 10,
	thumb_min    = 28,
	thumb_inset  = 2,
	thumb_radius = 4,
	auto_hide    = true,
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

	palette := widget_palette(ctx)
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
	// Keep scrollbar tracks subtle and borderless unless caller explicitly supplies one.
	if !configure_open_element(state, track_box) {return false}

	if has_bounds && offset_max > 0 && thumb_len > 0 {
		spacer_len := travel_max > 0 ? (offset_current / offset_max) * travel_max : 0
		inset := clamp(config.thumb_inset, 0, thickness * 0.5)
		radius := corners(max(0, config.thumb_radius))
		thumb_color := color_or(config.color_thumb, palette.color_scroll_thumb)
		if response.held || response.dragging {
			thumb_color = color_or(config.color_thumb_pressed, palette.color_border_hovered)
		} else if response.hovered {
			thumb_color = color_or(config.color_thumb_hovered, palette.color_border)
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

@(private)
scroll_pane_hbar_id :: proc(state: ^State, pane_id: Element_ID) -> Element_ID {
	if pane_id.id == 0 {return {}}
	footer_id := resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "footer"}})
	if footer_id.id == 0 {return {}}
	return resolve_element_id(state, Scoped_Element_Key{parent = footer_id, key = {name = "hbar"}})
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
		consume_pointer  = config.consume_pointer,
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
			hbar_id := scroll_pane_hbar_id(state, pane_id)
			if hbar_id.id != 0 {
				scrollbar_apply_input(hbar_id, viewport_id, .Horizontal, config.scroll_bar_config, ctx)
			}
		}
	}
	return true
}

close_scroll_pane :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, ctx: ^Context = nil) {
	viewport_id := get_element_id({}, ctx)
	info := get_scroll_info(viewport_id, ctx)
	bar_config := config.scroll_bar_config
	show_vertical := config.scroll_bar && config.scroll.vertical &&
		(!bar_config.auto_hide || (info.found && info.content.y > info.viewport.y))
	show_horizontal := config.scroll_bar && config.scroll.horizontal &&
		(!bar_config.auto_hide || (info.found && info.content.x > info.viewport.x))
	close_box(ctx)
	if show_vertical {
		scrollbar(viewport_id, .Vertical, bar_config, "vbar", ctx)
	}
	close_box(ctx)
	if show_horizontal {
		if open_box({width = grow(), layout_direction = .LeftToRight}, "footer", ctx) {
			scrollbar(viewport_id, .Horizontal, bar_config, "hbar", ctx)
			if show_vertical {
				corner_width := bar_config.width
				if corner_width.mode == .Fit {
					corner_width = fixed(bar_config.thickness > 0 ? bar_config.thickness : DEFAULT_SCROLLBAR.thickness)
				}
				box({width = corner_width}, "corner", ctx)
			}
			close_box(ctx)
		}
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
	padding                  = {10, 10, 10, 10},
	child_gap                = 8,
	layout_direction         = .TopToBottom,
	corner_radius            = RADIUS_LG,
	target_alignment         = {x = .Start, y = .End},
	self_alignment           = {x = .Start, y = .Start},
	offset                   = {0, 6},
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
		consume_pointer = config.block_outside,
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

	palette := widget_palette(ctx)
	panel := config.box
	if panel.color == nil {panel.color = palette.color_menu}
	panel.corner_radius = default_radius(panel.corner_radius, WIDGET_RADIUS_LG)
	panel_border := [3]Border{
		{width = insets(1), color = palette.color_menu_border},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	if len(panel.border) == 0 {panel.border = panel_border[:]}
	panel.consume_pointer = true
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
	width                    = {mode = .Fixed, value = 360},
	padding                  = {20, 20, 20, 20},
	child_gap                = 14,
	layout_direction         = .TopToBottom,
	corner_radius            = RADIUS_XL,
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
	backdrop_color := color_or(config.color_backdrop, GRUVBOX_BACKDROP)
	if !open_box({
		width           = grow(),
		height          = grow(),
		alignment       = {x = .Center, y = .Center},
		color           = backdrop_color,
		consume_pointer = true,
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

	palette := widget_palette(ctx)
	dialog := config.box
	if dialog.color == nil {dialog.color = palette.color_menu}
	dialog.corner_radius = default_radius(dialog.corner_radius, WIDGET_RADIUS_XL)
	dialog_border := [3]Border{
		{width = insets(1), color = palette.color_menu_border},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 3}, color = GRUVBOX_BEVEL_BOT},
	}
	if len(dialog.border) == 0 {dialog.border = dialog_border[:]}
	dialog.consume_pointer = true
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
	font_size:        u16,
}

DEFAULT_TOOLTIP :: Tooltip_Config{
	padding          = {10, 6, 10, 6},
	corner_radius    = RADIUS_MD,
	target_alignment = {x = .Center, y = .End},
	self_alignment   = {x = .Center, y = .Start},
	offset           = {0, 8},
	z_index          = 150,
	delay_seconds    = 0.35,
	font_size        = WIDGET_FONT_SIZE_SM,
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

	palette := widget_palette(ctx)
	panel := config.box
	if panel.color == nil {panel.color = palette.color_menu}
	panel.corner_radius = default_radius(panel.corner_radius, WIDGET_RADIUS_MD)
	panel_border := [2]Border{
		{width = insets(1), color = palette.color_menu_border},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	if len(panel.border) == 0 {panel.border = panel_border[:]}
	panel.consume_pointer = false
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
		text_color := color_or(config.color_text, palette.color_text)
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = text_color}, ctx)
		close_box(ctx)
	}
}

// Composed controls

// ----------------------------------------------------------------------------
// Search Input (composed on text_input + SDF cross)
// ----------------------------------------------------------------------------

Search_Input_Config :: struct {
	using input: Text_Input_Config,
	show_clear:  bool,
}

DEFAULT_SEARCH_INPUT :: Search_Input_Config{
	input = {
		box = {
			width         = {mode = .Fixed, value = 220},
			height        = {mode = .Fixed, value = 32},
			padding       = {left = 10, right = 6, top = 6, bottom = 6},
			corner_radius = RADIUS_MD,
		},
		font_size   = WIDGET_FONT_SIZE_MD,
		placeholder = "Search...",
	},
	show_clear = true,
}

Search_Input_Result :: struct {
	using text: Text_Input_Result,
	cleared:    bool,
}

search_input :: proc(
	buffer: ^[dynamic]u8,
	config: Search_Input_Config = DEFAULT_SEARCH_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Search_Input_Result {
	if buffer == nil {return {}}
	if buffer.allocator.procedure == nil {buffer.allocator = context.allocator}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}

	palette := widget_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		padding          = {right = 6},
		color            = color_or(config.disabled ? nil : config.color, config.disabled ? palette.color_sidebar : palette.color_input),
		corner_radius    = default_radius(config.corner_radius, WIDGET_RADIUS_MD),
		shadow           = config.shadow,
		floating         = config.floating,
		consume_pointer  = config.consume_pointer,
	}
	if !open_box(outer_cfg, id, ctx) {return {}}
	defer close_box(ctx)
	outer_idx := state.layout.open
	outer_id := Element_ID{state.layout.building.elements[outer_idx].id}

	cleared := false
	clear_key := Scoped_Element_Key{parent = outer_id, key = {name = "clear"}}
	clear_resp := get_response(clear_key, ctx)
	input_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "input"}})

	can_clear := config.show_clear && !config.disabled && !config.read_only
	if can_clear && len(buffer^) > 0 {
		esc_clear := input_id.id != 0 && key_pressed(.Escape, input_id, ctx = ctx)
		if clear_resp.pressed || esc_clear {
			clear(buffer)
			cleared = true
			if input_id.id != 0 {set_focus(input_id, visible = true, ctx = ctx)}
			request_frame(ctx)
		}
	}

	transparent_border := [1]Border{{width = insets(0), color = RGBA{}}}
	inner_cfg := config.input
	if inner_cfg.input_kind == .Text {inner_cfg.input_kind = .Search}
	if inner_cfg.return_key == .Default {inner_cfg.return_key = .Search}
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = config.padding,
		color   = RGBA{},
		border  = transparent_border[:],
	}
	inner_res := text_input(buffer, inner_cfg, "input", ctx)
	if cleared {inner_res.changed = true}

	if can_clear && len(buffer^) > 0 {
		if open_box({width = fixed(20), height = fixed(20), corner_radius = corners(WIDGET_RADIUS_SM)}, "clear", ctx) {
			cid := get_element_id({}, ctx)
			cresp := interact(cid, {pointer_only = true, keep_focus = true}, ctx)
			if cresp.hovered {
				set_cursor(.Pointer, ctx)
				elem := &state.layout.building.elements[state.layout.open]
				elem.color = cresp.held ? palette.color_pressed : palette.color_hovered
			}
			ccolor := cresp.hovered ? palette.color_text_bright : palette.color_text_secondary
			draw_cross(ccolor, 1.5, ctx)
			close_box(ctx)
		}
	}

	border_color := control_border_color(palette, config.colors, config.disabled, {
		focused = inner_res.focused,
		hovered = inner_res.response.hovered || clear_resp.hovered,
		held    = inner_res.response.held || clear_resp.held,
	})
	if len(config.box.border) != 0 {
		set_element_borders(state, outer_idx, config.box.border)
	} else {
		outer_border := [2]Border{
			{width = insets(inner_res.focused && !config.disabled ? 2 : 1), color = border_color},
			{width = {top = 1}, color = GRUVBOX_INSET_TOP},
		}
		set_element_borders(state, outer_idx, outer_border[:])
	}

	return {text = inner_res, cleared = cleared}
}

// ----------------------------------------------------------------------------
// Number Input (composed on text_input + SDF chevron steppers)
// ----------------------------------------------------------------------------

Number_Input_State :: struct {
	draft:      [dynamic]u8,
	synced:     bool,
	last_value: f64,
}

Number_Input_Config :: struct {
	using box:     Box_Config,
	min_value:     Maybe(f64),
	max_value:     Maybe(f64),
	step:          f64,
	precision:     int,
	integer:       bool,
	show_steppers: bool,
	read_only:     bool,
	disabled:      bool,
	font:          Font,
	font_size:     u16,
}

DEFAULT_NUMBER_INPUT :: Number_Input_Config{
	box = {
		width         = {mode = .Fixed, value = 148},
		height        = {mode = .Fixed, value = 32},
		padding       = {left = 10, right = 6, top = 6, bottom = 6},
		corner_radius = RADIUS_MD,
	},
	step          = 1,
	precision     = 2,
	show_steppers = true,
	font_size     = WIDGET_FONT_SIZE_MD,
}

Number_Input_Result :: struct {
	changed:       bool,
	draft_changed: bool,
	submitted:     bool,
	invalid:       bool,
	focused:       bool,
}

@(private)
Number_View_State :: struct {
	invalid: bool,
}

@(private)
number_clamp_bounds :: proc(val: f64, cfg: Number_Input_Config) -> f64 {
	out := val
	if cfg.integer {out = math.round(out)}
	if lo, has_lo := cfg.min_value.(f64); has_lo {out = max(out, lo)}
	if hi, has_hi := cfg.max_value.(f64); has_hi {out = min(out, hi)}
	return out
}

@(private)
number_format_into :: proc(dst: ^[dynamic]u8, val: f64, cfg: Number_Input_Config) {
	if dst.allocator.procedure == nil {dst.allocator = context.allocator}
	clear(dst)
	text: string
	if cfg.integer {
		text = fmt.tprintf("%d", i64(math.round(val)))
	} else {
		prec := clamp(cfg.precision > 0 ? cfg.precision : 2, 0, 8)
		text = fmt.tprintf("%.*f", prec, val)
		if strings.contains(text, ".") {
			for len(text) > 0 && text[len(text) - 1] == '0' {
				text = text[:len(text) - 1]
			}
			if len(text) > 0 && text[len(text) - 1] == '.' {
				text = text[:len(text) - 1]
			}
		}
		if text == "-0" {text = "0"}
	}
	append(dst, ..transmute([]u8)text)
}

@(private)
number_parse_draft :: proc(text: string, cfg: Number_Input_Config) -> (val: f64, ok: bool) {
	trimmed := strings.trim_space(text)
	if trimmed == "" {return 0, false}
	if cfg.integer {
		iv, iok := strconv.parse_i64(trimmed)
		if !iok {return 0, false}
		val = f64(iv)
	} else {
		fv, fok := strconv.parse_f64(trimmed)
		if !fok || math.is_nan(fv) || math.is_inf(fv) {return 0, false}
		val = fv
	}
	if lo, has_lo := cfg.min_value.(f64); has_lo && val < lo {return val, false}
	if hi, has_hi := cfg.max_value.(f64); has_hi && val > hi {return val, false}
	return val, true
}

number_input :: proc(
	value: ^f64,
	edit_state: ^Number_Input_State,
	config: Number_Input_Config = DEFAULT_NUMBER_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Number_Input_Result {
	if value == nil || edit_state == nil {return {}}
	if edit_state.draft.allocator.procedure == nil {edit_state.draft.allocator = context.allocator}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}

	palette := widget_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		padding          = len(config.box.border) == 0 ? insets(1) : Insets{},
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		color            = color_or(config.disabled ? nil : config.color, config.disabled ? palette.color_sidebar : palette.color_input),
		corner_radius    = default_radius(config.corner_radius, WIDGET_RADIUS_MD),
		shadow           = config.shadow,
		floating         = config.floating,
		consume_pointer  = config.consume_pointer,
	}
	if !open_box(outer_cfg, id, ctx) {return {}}
	defer close_box(ctx)
	outer_idx := state.layout.open
	outer_id := Element_ID{state.layout.building.elements[outer_idx].id}

	view, _ := element_state(Number_View_State, outer_id, ctx)
	is_invalid := view != nil && view.invalid

	if !edit_state.synced || (value^ != edit_state.last_value && !is_invalid) {
		clamped := number_clamp_bounds(value^, config)
		value^ = clamped
		edit_state.last_value = clamped
		edit_state.synced = true
		number_format_into(&edit_state.draft, clamped, config)
		is_invalid = false
	}

	input_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "input"}})
	steppers_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "steppers"}})
	up_resp := steppers_id.id != 0 ? get_response(Scoped_Element_Key{parent = steppers_id, key = {name = "step_up"}}, ctx) : Response{}
	down_resp := steppers_id.id != 0 ? get_response(Scoped_Element_Key{parent = steppers_id, key = {name = "step_down"}}, ctx) : Response{}

	changed := false
	draft_changed := false
	step_dir := 0
	if !config.disabled && !config.read_only {
		if up_resp.activated || (input_id.id != 0 && key_pressed(.Up, input_id, ctx = ctx)) {
			step_dir += 1
		}
		if down_resp.activated || (input_id.id != 0 && key_pressed(.Down, input_id, ctx = ctx)) {
			step_dir -= 1
		}
	}
	if step_dir != 0 {
		step_amt := config.step > 0 ? config.step : 1
		next := number_clamp_bounds(value^ + f64(step_dir) * step_amt, config)
		if next != value^ || is_invalid {
			value^ = next
			edit_state.last_value = next
			number_format_into(&edit_state.draft, next, config)
			is_invalid = false
			changed = true
			draft_changed = true
			request_frame(ctx)
		}
	}

	if !config.disabled && !config.read_only && input_id.id != 0 && key_pressed(.Escape, input_id, ctx = ctx) {
		number_format_into(&edit_state.draft, value^, config)
		is_invalid = false
		draft_changed = true
		request_frame(ctx)
	}

	transparent_border := [1]Border{{width = insets(0), color = RGBA{}}}
	pad := config.padding
	if pad == {} {
		pad = len(config.box.border) == 0 ? Insets{left = 7, right = 4, top = 4, bottom = 4} : Insets{left = 8, right = 4, top = 5, bottom = 5}
	}
	inner_cfg := DEFAULT_TEXT_INPUT
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = pad,
		color   = RGBA{},
		border  = transparent_border[:],
	}
	inner_cfg.font = config.font
	inner_cfg.font_size = config.font_size > 0 ? config.font_size : 13
	inner_cfg.read_only = config.read_only
	inner_cfg.disabled = config.disabled
	inner_cfg.input_kind = .Number
	inner_cfg.autocorrect = false

	inner_res := text_input(&edit_state.draft, inner_cfg, "input", ctx)
	if inner_res.changed {
		draft_changed = true
		if parsed, ok := number_parse_draft(string(edit_state.draft[:]), config); ok {
			is_invalid = false
			if parsed != value^ {
				value^ = parsed
				edit_state.last_value = parsed
				changed = true
			}
		} else {
			is_invalid = true
		}
	}
	if inner_res.lost_focus && is_invalid {
		number_format_into(&edit_state.draft, value^, config)
		is_invalid = false
	}

	if view != nil {view.invalid = is_invalid}

	if config.show_steppers && !config.disabled && !config.read_only {
		step_btn :: proc(state: ^State, id_name: string, dir: Shape_Direction, palette: Theme_Palette, ctx: ^Context) {
			if open_box({
				width  = grow(),
				height = grow(),
				border = {{width = {left = 1}, color = palette.color_line}},
			}, id_name, ctx) {
				sid := get_element_id({}, ctx)
				sresp := interact(sid, {pointer_only = true, keep_focus = true}, ctx)
				if sresp.hovered {set_cursor(.Pointer, ctx)}
				elem := &state.layout.building.elements[state.layout.open]
				if sresp.held {elem.color = palette.color_pressed} else if sresp.hovered {elem.color = palette.color_hovered}
				draw_chevron(dir, sresp.hovered ? palette.color_text_bright : palette.color_text_secondary, 1.4, ctx)
				close_box(ctx)
			}
		}
		if open_box({width = fixed(20), height = grow(), layout_direction = .TopToBottom}, "steppers", ctx) {
			step_btn(state, "step_up", .Up, palette, ctx)
			step_btn(state, "step_down", .Down, palette, ctx)
			close_box(ctx)
		}
	}

	border_color := control_border_color(palette, {}, config.disabled, {
		focused = inner_res.focused,
		hovered = inner_res.response.hovered,
		held    = inner_res.response.held,
	})
	if is_invalid && !config.disabled {
		border_color = palette.color_danger_border
	}
	if len(config.box.border) != 0 {
		set_element_borders(state, outer_idx, config.box.border)
	} else {
		outer_border := [2]Border{
			{width = insets((inner_res.focused || is_invalid) && !config.disabled ? 2 : 1), color = border_color},
			{width = {top = 1}, color = GRUVBOX_INSET_TOP},
		}
		set_element_borders(state, outer_idx, outer_border[:])
	}

	return {
		changed       = changed,
		draft_changed = draft_changed,
		submitted     = inner_res.submitted,
		invalid       = is_invalid,
		focused       = inner_res.focused,
	}
}

// ----------------------------------------------------------------------------
// Splitter (anchored overshoot-safe drag divider)
// ----------------------------------------------------------------------------

Splitter_Axis :: enum u8 {
	Horizontal, // Vertical bar dividing left/right panes (.Resize_Horizontal cursor)
	Vertical,   // Horizontal bar dividing top/bottom panes (.Resize_Vertical cursor)
}

Splitter_Config :: struct {
	thickness:     f32,
	step:          f32,
	color:         Color,
	color_hovered: Color,
	color_pressed: Color,
	disabled:      bool,
	resize_target: ID, // Optional earlier sibling to resize on the movement axis.
}

DEFAULT_SPLITTER :: Splitter_Config{
	thickness = 6,
	step      = 16,
}

splitter :: proc(
	value: ^f32,
	axis: Splitter_Axis,
	min_value, max_value: f32,
	config: Splitter_Config = DEFAULT_SPLITTER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if value == nil || !(max_value >= min_value) {return false}
	state := get_context_state(ctx)
	if state == nil {return false}
	resize_target: Element_ID
	if config.resize_target != nil {resize_target = resolve_element_id(state, config.resize_target)}
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	response := interact(element, {disabled = config.disabled, captures_touch_drag = true}, ctx)
	thick := config.thickness > 0 ? config.thickness : 6
	cfg := Box_Config{
		width  = axis == .Horizontal ? fixed(thick) : grow(),
		height = axis == .Horizontal ? grow() : fixed(thick),
	}
	if !configure_open_element(state, cfg) {return false}

	palette := widget_palette(ctx)
	changed := false
	axis_idx := axis == .Horizontal ? 0 : 1

	if !config.disabled && (response.pressed || response.dragging) {
		current := clamp(value^, min_value, max_value)
		anchor := get_capture_anchor(element, ctx)
		if response.pressed {
			set_capture_anchor({current, response.press_origin[axis_idx]}, element, ctx)
			anchor = {current, response.press_origin[axis_idx]}
		}
		next := clamp(anchor.x + (response.pointer_position[axis_idx] - anchor.y), min_value, max_value)
		if next != value^ {
			value^ = next
			changed = true
			request_frame(ctx)
		}
	}

	if !config.disabled {
		step := config.step > 0 ? config.step : 16
		delta: f32
		if axis == .Horizontal {
			if key_pressed(.Left, element, ctx = ctx) {delta = -step} else if key_pressed(.Right, element, ctx = ctx) {delta = step}
		} else {
			if key_pressed(.Up, element, ctx = ctx) {delta = -step} else if key_pressed(.Down, element, ctx = ctx) {delta = step}
		}
		if delta != 0 {
			next := clamp(value^ + delta, min_value, max_value)
			if next != value^ {
				value^ = next
				changed = true
				request_frame(ctx)
			}
		}
	}

	if changed && resize_target.id != 0 {
		index := state.layout.building.indices[resize_target.id]
		if index > 0 && state.layout.building.elements[index].parent == state.layout.building.elements[state.layout.open].parent {
			sizing := &state.layout.building.elements[index].rules.sizing
			if axis == .Horizontal {sizing[.X] = fixed(value^)} else {sizing[.Y] = fixed(value^)}
		}
	}

	if config.disabled {
		if response.hovered {set_cursor(.Not_Allowed, ctx)}
	} else if response.hovered || response.captured || response.dragging {
		set_cursor(axis == .Horizontal ? .Resize_Horizontal : .Resize_Vertical, ctx)
	}

	line_color := color_or(config.color, palette.color_border)
	if !config.disabled {
		if response.held || response.dragging {
			line_color = color_or(config.color_pressed, palette.color_accent)
		} else if response.hovered || response.focused {
			line_color = color_or(config.color_hovered, palette.color_border_hovered)
		}
	}
	grip_color := line_color
	if !config.disabled && (response.hovered || response.focused) && !response.held && !response.dragging {
		grip_color = palette.color_accent
	}
	if axis == .Horizontal {
		draw_line({0.5, 0}, {0.5, 1}, line_color, 1, false, .Normalized, ctx)
		draw_rect({0.25, 0.42, 0.5, 0.16}, grip_color, corners(2), .Normalized, .Foreground, ctx)
	} else {
		draw_line({0, 0.5}, {1, 0.5}, line_color, 1, false, .Normalized, ctx)
		draw_rect({0.42, 0.25, 0.16, 0.5}, grip_color, corners(2), .Normalized, .Foreground, ctx)
	}
	return changed
}

// ----------------------------------------------------------------------------
// Dropdown (composed on popover + virtual_list + SDF chevron)
// ----------------------------------------------------------------------------

Dropdown_Config :: struct {
	using box:       Box_Config,
	placeholder:     string,
	max_list_height: f32,
	row_height:      f32,
	disabled:        bool,
	font_size:       u16,
}

DEFAULT_DROPDOWN :: Dropdown_Config{
	box = {
		width         = {mode = .Fixed, value = 200},
		height        = {mode = .Fixed, value = 32},
		padding       = {left = 10, right = 10},
		corner_radius = RADIUS_MD,
	},
	placeholder     = "Select...",
	max_list_height = 220,
	row_height      = 28,
	font_size       = WIDGET_FONT_SIZE_SM,
}

@(private)
Dropdown_State :: struct {
	open:        bool,
	highlighted: int,
	just_opened: bool,
	reveal:      bool,
	pointer:     [2]f32,
}

dropdown :: proc(
	selected: ^int,
	options: []string,
	config: Dropdown_Config = DEFAULT_DROPDOWN,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	palette := widget_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	}
	if !open_box(outer_cfg, id, ctx) {return false}
	defer close_box(ctx)
	dd_id := get_element_id({}, ctx)
	dd, _ := element_state(Dropdown_State, dd_id, ctx)
	disabled := config.disabled || len(options) == 0
	if dd != nil && disabled {dd.open = false}
	if dd != nil && dd.open {
		popup_id := get_element_id("popup", ctx)
		if popup_id.id != 0 {
			for &event in state.interaction.input.events {
				if event.consumed || event.target != popup_id || event.resume_tab_from.id == 0 {continue}
				event.consumed = true
				dd.open = false
				request_frame(ctx)
				break
			}
		}
	}

	changed := false
	trig_id: Element_ID
	if open_box({
		width            = grow(),
		height           = grow(),
		padding          = config.padding,
		layout_direction = .LeftToRight,
		alignment        = {x = .Space_Between, y = .Center},
		child_gap        = 8,
	}, "trigger", ctx) {
		trig_id = get_element_id({}, ctx)
		resp := interact(trig_id, {disabled = disabled}, ctx)
		if resp.hovered {set_cursor(disabled ? .Not_Allowed : .Pointer, ctx)}
		if !disabled && dd != nil {
			if resp.activated || (resp.focused && (key_pressed(.Down, trig_id, ctx = ctx) || key_pressed(.Up, trig_id, ctx = ctx))) {
				if !dd.open {
					dd.open = true
					dd.highlighted = selected^ >= 0 && selected^ < len(options) ? selected^ : 0
					dd.just_opened = true
					dd.reveal = true
				} else {
					dd.open = false
				}
				request_frame(ctx)
			}
		}

		trig_elem := &state.layout.building.elements[state.layout.open]
		fill, border_col, _ := button_colors(palette, disabled, resp.hovered, resp.held)
		trig_elem.color = fill
		trig_elem.radii = default_radius(config.corner_radius, WIDGET_RADIUS_MD)
		b := [3]Border{
			{width = insets(resp.focused && !disabled ? 2 : 1), color = resp.focused ? palette.color_focus_border : border_col},
			{width = {top = 1}, color = resp.held ? GRUVBOX_INSET_TOP : GRUVBOX_BEVEL_TOP},
			{width = {bottom = resp.held || disabled ? 1 : 2}, color = GRUVBOX_BEVEL_BOT},
		}
		set_element_borders(state, state.layout.open, b[:])

		has_sel := selected^ >= 0 && selected^ < len(options)
		label := has_sel ? options[selected^] : config.placeholder
		label_color := disabled ? palette.color_text_disabled : (has_sel ? palette.color_text : palette.color_text_secondary)
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = label_color}, ctx)

		if open_box({width = fixed(14), height = fixed(14)}, nil, ctx) {
			is_open := dd != nil && dd.open
			draw_chevron(is_open ? .Up : .Down, palette.color_text_secondary, 1.5, ctx)
			close_box(ctx)
		}
		close_box(ctx)
	}

	if dd != nil && dd.open && trig_id.id != 0 {
		dd.highlighted = clamp(dd.highlighted, 0, len(options) - 1)
		trig_b, has_tb := previous_bounds(trig_id, ctx)
		pop_w := has_tb ? max(trig_b.width, 120) : (config.width.mode == .Fixed && config.width.value > 0 ? config.width.value : 200)
		row_h := config.row_height > 0 ? config.row_height : 26
		max_h := config.max_list_height > 0 ? config.max_list_height : 200
		list_h := min(f32(len(options)) * row_h, max(row_h, max_h))

		pop_cfg := DEFAULT_POPOVER
		pop_cfg.width = fixed(pop_w)
		pop_cfg.padding = insets(4)
		pop_cfg.child_gap = 0
		if handle := open_popover(&dd.open, trig_id, pop_cfg, "popup", ctx); handle.opened {
			defer close_popover(handle, ctx)
			if !dd.open {return false}
			if index := get_target_index(&state.interaction, handle.focus_scope.id); index >= 0 {
				state.interaction.targets[index].tab_exit_anchor = trig_id
			}
			list_cfg := DEFAULT_VIRTUAL_LIST
			list_cfg.width = grow()
			list_cfg.height = fixed(list_h)
			list_cfg.row_height = row_h
			list_cfg.pane.color = palette.color_menu
			list_cfg.color_row_even = palette.color_menu
			list_cfg.color_row_odd = palette.color_menu
			list_cfg.color_row_selected = palette.color_selected
			list_cfg.color_row_hovered = palette.color_hovered
			list_cfg.scroll_bar_config.auto_hide = true
			if dd.reveal {
				list_id := get_element_id("list", ctx)
				if list_id.id != 0 {
					viewport := scroll_pane_viewport_id(child_id(list_id, "pane", ctx = ctx), ctx)
					virtual_scroll_to_row(viewport, f32(dd.highlighted) * row_h, row_h, .Nearest, ctx)
					dd.reveal = false
				} else {
					request_frame(ctx)
				}
			}
			pointer := get_pointer_position(ctx)
			pointer_moved := !dd.just_opened && pointer != dd.pointer &&
				state.interaction.input.pointer.last_kind != .Touch
			dd.pointer = pointer
			list: Virtual_List_Scope
			vres, opened := open_virtual_list_internal(&list, len(options), &dd.highlighted,
				list_cfg, "list", ctx, popup_options = true, pointer_moved = pointer_moved)
			if !opened {return false}
			defer close_virtual_list(&list)
			if dd.just_opened && list.focus_id.id != 0 {
				set_focus(list.focus_id, visible = state.interaction.focus.visible, ctx = ctx)
				dd.just_opened = false
			}
			for r in vres.first ..< vres.last {
				ink: RGBA
				if list_row(&list, r, &ink) {
					text(options[r], {font_size = 12, color = ink}, ctx)
				}
			}
			chosen := vres.clicked_row >= 0 ? vres.clicked_row : dd.highlighted
			if (vres.clicked_row >= 0 || vres.activated) && chosen >= 0 && chosen < len(options) {
				if selected^ != chosen {
					selected^ = chosen
					changed = true
				}
				dd.open = false
				request_frame(ctx)
			}
		}
	}

	return changed
}

// Searchable picker. The caller draws the trigger, owns the query buffer and
// applies the returned option index (-1 means no choice this frame).
Picker_Option :: struct {
	key:              u64, // Unique, stable across filtering and reordering.
	label, detail:    string,
	disabled:         bool,
}

Picker_Config :: struct {
	popup:           Popover_Config,
	input:           Text_Input_Config,
	row:             Box_Config,
	highlight:       Color,
	row_height:      f32,
	max_list_height: f32,
	empty_message:   string,
	draw_option:     proc(index: int, ctx: ^Context),
}

DEFAULT_PICKER :: Picker_Config{
	popup = DEFAULT_POPOVER,
	input = {
		box = {width = {mode = .Grow}, height = {mode = .Fixed, value = 32}, padding = {8, 3, 8, 3}},
		font_size = 13,
		input_kind = .Search,
		return_key = .Search,
		placeholder = "Search...",
	},
	row = {layout_direction = .LeftToRight, alignment = {y = .Center}, padding = {8, 0, 8, 0}, child_gap = 8},
	row_height = 28,
	max_list_height = 192,
	empty_message = "No results",
}

@(private)
Picker_State :: struct {
	active:  Maybe(u64),
	pointer: [2]f32,
	reveal:  bool,
}

searchable_picker :: proc(
	open: ^bool, query: ^[dynamic]u8, target: ID, options: []Picker_Option,
	current: int = -1, config: Picker_Config = DEFAULT_PICKER, id: ID = {}, ctx: ^Context = nil,
) -> int {
	if open == nil || query == nil || !open^ {return -1}
	state := get_context_state(ctx)
	if state == nil {return -1}
	pop_cfg := config.popup
	// Escape goes to the editor first so it can cancel preedit without closing.
	pop_cfg.dismiss_on_escape = false
	handle := popover(open, target, pop_cfg, id, ctx)
	if !handle.opened || !open^ {return -1}
	picker, opened := element_state(Picker_State, ctx = ctx)
	if picker == nil {return -1}
	pointer := get_pointer_position(ctx)
	pointer_moved := !opened && pointer != picker.pointer
	picker.pointer = pointer
	if opened {
		clear(query)
		picker.reveal = true
		if current >= 0 && current < len(options) && !options[current].disabled {
			picker.active = options[current].key
		}
	}

	input_id := get_element_id("query", ctx)
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down && event.target == handle.focus_scope.id && event.key == .Escape {
			event.target = input_id
		}
	}
	editor := text_input(query, config.input, "query", ctx)
	if opened {
		set_focus("query", ctx = ctx)
		request_frame(ctx)
	}
	dismiss := false
	if config.popup.dismiss_on_escape {
		dismiss = dismiss || navigation_back_targeted(handle.focus_scope.id, ctx)
		for &event in state.interaction.input.events {
			if event.kind == .Key_Down && !event.consumed && event.target == input_id && event.key == .Escape && event.modifiers == {} {
				event.consumed = true
				dismiss = dismiss || !event.repeat
			}
		}
	}
	if dismiss {
		open^ = false
		request_frame(ctx)
		return -1
	}

	scratch := scratch_allocator(&state.scratch)
	needle := strings.to_lower(strings.trim_space(string(query^[:])), scratch)
	matches := make([dynamic]int, 0, len(options), scratch)
	enabled := make([dynamic]int, 0, len(options), scratch)
	active := -1
	active_key, has_active := picker.active.?
	for option, index in options {
		if needle != "" &&
		   !strings.contains(strings.to_lower(option.label, scratch), needle) &&
		   !strings.contains(strings.to_lower(option.detail, scratch), needle) {continue}
		if !option.disabled {
			if has_active && !editor.changed && active_key == option.key {active = len(enabled)}
			append(&enabled, len(matches))
		}
		append(&matches, index)
	}
	if active < 0 {
		if len(enabled) > 0 {active = 0}
		picker.reveal = true
	}
	if active >= 0 && !editor.composing {
		delta := 0
		if key_pressed(.Up, input_id, ctx = ctx) {delta -= 1}
		if key_pressed(.Down, input_id, ctx = ctx) {delta += 1}
		if delta != 0 {
			active = (active + delta + len(enabled)) % len(enabled)
			picker.reveal = true
		}
	}
	active_row := active >= 0 ? enabled[active] : -1
	picker.active = active_row >= 0 ? Maybe(u64)(options[matches[active_row]].key) : nil
	if editor.submitted {
		open^ = false
		request_frame(ctx)
		return active_row >= 0 ? matches[active_row] : -1
	}

	palette := widget_palette(ctx)
	row_h := config.row_height > 0 ? config.row_height : DEFAULT_PICKER.row_height
	max_h := config.max_list_height > 0 ? config.max_list_height : DEFAULT_PICKER.max_list_height
	pane := DEFAULT_SCROLL_PANE
	pane.width = grow()
	pane.height = fixed(min(f32(max(1, len(matches))) * row_h, max(row_h, max_h)))
	pane.layout_direction = .TopToBottom
	pane.scroll_bar_config.auto_hide = true
	viewport_id := scroll_pane_viewport_id("results", ctx)
	if picker.reveal && get_scroll_info(viewport_id, ctx).found {
		virtual_scroll_to_row(viewport_id, f32(max(0, active_row)) * row_h, row_h, .Nearest, ctx)
		picker.reveal = false
	}
	if !open_scroll_pane(pane, "results", ctx) {return -1}
	defer close_scroll_pane(pane, ctx)
	if len(matches) == 0 {
		text(config.empty_message, {font_size = 13, color = palette.color_text_secondary}, ctx)
	}
	if pointer_moved && !editor.changed {
		for index, row_index in matches {
			option := options[index]
			if !option.disabled && get_response(Element_Key{name = "option", index = option.key}, ctx).hovered {
				picker.active = option.key
				active_row = row_index
				break
			}
		}
	}
	for index, row_index in matches {
		option := options[index]
		row_cfg := config.row
		row_cfg.width = grow()
		row_cfg.height = fixed(row_h)
		row_cfg.corner_radius = default_radius(row_cfg.corner_radius, 5)
		row_id := Element_Key{name = "option", index = option.key}
		if row_index == active_row {
			row_cfg.color = color_or(config.highlight, palette.color_selected)
		}
		if !open_box(row_cfg, row_id, ctx) {continue}
		defer close_box(ctx)
		response := interact({}, {disabled = option.disabled, pointer_only = true, keep_focus = true}, ctx)
		if response.hovered && !option.disabled {set_cursor(.Pointer, ctx)}
		if config.draw_option != nil {
			config.draw_option(index, ctx)
		} else {
			text(option.label, {font_size = 13, color = option.disabled ? palette.color_text_disabled : palette.color_text}, ctx)
			if option.detail != "" {
				text(option.detail, {font_size = 12, color = option.disabled ? palette.color_text_disabled : palette.color_text_secondary}, ctx)
			}
		}
		if response.activated {
			open^ = false
			request_frame(ctx)
			return index
		}
	}
	return -1
}

// ----------------------------------------------------------------------------
// Context Menu (composed on floating backdrop + Focus_Scope + clamp_to_viewport)
// ----------------------------------------------------------------------------

Menu_Item :: struct {
	label:     string,
	shortcut:  string,
	disabled:  bool,
	separator: bool,
	checked:   Maybe(bool),
}

Context_Menu_Config :: struct {
	width:       f32,
	item_height: f32,
	z_index:     i16,
	draw_leading, draw_trailing: proc(index: int, ink: RGBA, ctx: ^Context),
}

DEFAULT_CONTEXT_MENU :: Context_Menu_Config{
	width       = 196,
	item_height = 28,
	z_index     = 220,
}

@(private)
Context_Menu_State :: struct {
	open:         bool,
	position:     [2]f32,
	active_index: int,
}

@(private)
menu_step_enabled :: proc(items: []Menu_Item, current, delta: int) -> int {
	if len(items) == 0 {return -1}
	idx := current
	for _ in 0 ..< len(items) {
		idx = (idx + delta + len(items)) % len(items)
		item := items[idx]
		if !item.separator && !item.disabled {return idx}
	}
	return -1
}

context_menu :: proc(
	target: ID,
	items: []Menu_Item,
	config: Context_Menu_Config = DEFAULT_CONTEXT_MENU,
	id: ID = {},
	ctx: ^Context = nil,
) -> (clicked_index: int, clicked: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return -1, false}
	target_id := resolve_element_id(state, target)
	if target_id.id == 0 {return -1, false}

	cm, _ := element_state(Context_Menu_State, target_id, ctx)
	if cm == nil {return -1, false}
	keyboard := key_pressed(.F10, target_id, {.Shift}, ctx)
	if get_response(target_id, ctx).secondary_pressed || keyboard {
		cm.open = true
		cm.position = get_pointer_position(ctx)
		cm.active_index = -1
		if keyboard {
			if bounds, ok := previous_bounds(target_id, ctx); ok {cm.position = {bounds.x, bounds.y + bounds.height}}
			cm.active_index = menu_step_enabled(items, -1, 1)
		}
		request_frame(ctx)
	}
	if !cm.open {return -1, false}

	z := config.z_index != 0 ? config.z_index : 220
	z = i16(min(i32(z), i32(max(i16))))
	effective_z := max(i32(z), state.interaction.active_scope_z + 1)
	if !open_box({
		width           = grow(),
		height          = grow(),
		floating        = {anchor = .Viewport, z_index = i16(min(effective_z, i32(max(i16))))},
		consume_pointer = true,
	}, id != nil ? id : Element_Key{name = "__menu_bg", index = target_id.id}, ctx) {return -1, false}
	backdrop_id := get_element_id({}, ctx)
	scope := begin_focus_scope(backdrop_id, ctx, effective_z)
	backdrop_resp := interact(backdrop_id, {pointer_only = true, keep_focus = true}, ctx)
	if backdrop_resp.activated || key_pressed(.Escape, backdrop_id, ctx = ctx) || shortcut_pressed(.Escape, {}, ctx) || navigation_back_targeted(backdrop_id, ctx) {
		cm.open = false
		end_focus_scope(scope, ctx)
		close_box(ctx)
		request_frame(ctx)
		return -1, false
	}
	close_box(ctx)

	palette := widget_palette(ctx)
	viewport := get_viewport_size(ctx)
	w := min(config.width > 0 ? config.width : 180, max(1, viewport.x - 16))
	item_h := config.item_height > 0 ? config.item_height : 26
	menu_h: f32 = 8
	for item in items {menu_h += (item.separator ? 5 : item_h) + 2}
	menu_h = max(menu_h - 2, 8)
	x := clamp(cm.position.x, 8, max(8, viewport.x - w - 8))
	y := cm.position.y
	if y + menu_h > viewport.y - 8 && y - menu_h >= 8 {y -= menu_h}
	y = clamp(y, 8, max(8, viewport.y - menu_h - 8))
	menu_border := [3]Border{
		{width = insets(1), color = palette.color_menu_border},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	clicked_index = -1

	if open_box({
		width            = fixed(w),
		height           = fixed(min(menu_h, max(8, viewport.y - 16))),
		layout_direction = .TopToBottom,
		color            = palette.color_menu,
		corner_radius    = corners(WIDGET_RADIUS_LG),
		border           = menu_border[:],
		consume_pointer  = true,
		floating = {
			anchor            = .Viewport,
			offset            = {x, y},
			z_index           = z + 1,
			clamp_to_viewport = true,
		},
	}, Element_Key{name = "__menu_panel", index = target_id.id}, ctx) {
		panel_id := get_element_id({}, ctx)
		_ = interact(panel_id, {}, ctx)
		if state.interaction.focus.id != panel_id {
			set_focus(panel_id, visible = false, ctx = ctx)
		}
		nav_changed := false
		if key_pressed(.Down, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? -1 : cm.active_index, 1)
			nav_changed = true
			request_frame(ctx)
		} else if key_pressed(.Up, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? 0 : cm.active_index, -1)
			nav_changed = true
			request_frame(ctx)
		} else if key_pressed(.Enter, panel_id, ctx = ctx) || key_pressed(.Keypad_Enter, panel_id, ctx = ctx) || key_pressed(.Space, panel_id, ctx = ctx) {
			if cm.active_index >= 0 && cm.active_index < len(items) && !items[cm.active_index].separator && !items[cm.active_index].disabled {
				clicked_index = cm.active_index
				clicked = true
				cm.open = false
				request_frame(ctx)
			}
		}

		pane := Scroll_Pane_Config{
			width = grow(), height = grow(), padding = insets(4), child_gap = 2,
			layout_direction = .TopToBottom, scroll = {vertical = true},
		}
		list_id := scroll_pane_viewport_id("items", ctx)
		if cm.active_index >= 0 && cm.active_index < len(items) && !clicked &&
		   get_focus(ctx) == panel_id && get_response(panel_id, ctx).focused {
			// Only reveal when keys move the highlight; wheel scrolling can explore the rest.
			if nav_changed {
				top: f32 = 4
				for item in items[:cm.active_index] {top += (item.separator ? 5 : item_h) + 2}
				virtual_scroll_to_row(list_id, top, item_h, ctx = ctx)
			}
		}
		if open_scroll_pane(pane, "items", ctx) {
		for item, idx in items {
			if item.separator {
				if open_box({width = grow(), height = fixed(5), alignment = {y = .Center}}, Element_Key{name = "sep", index = u64(idx)}, ctx) {
					draw_line({0, 0.5}, {1, 0.5}, palette.color_line, 1, false, .Normalized, ctx)
					close_box(ctx)
				}
				continue
			}
			if open_box({
				width            = grow(),
				height           = fixed(item_h),
				padding          = {left = 10, right = 10},
				layout_direction = .LeftToRight,
				alignment        = {x = .Space_Between, y = .Center},
				child_gap        = 12,
				corner_radius    = corners(5),
			}, Element_Key{name = "item", index = u64(idx)}, ctx) {
				item_id := get_element_id({}, ctx)
				iresp := interact(item_id, {disabled = item.disabled, pointer_only = true, keep_focus = true}, ctx)
				if iresp.hovered {
					set_cursor(item.disabled ? .Not_Allowed : .Pointer, ctx)
					if !item.disabled {cm.active_index = idx}
				}
				if !item.disabled && (iresp.hovered || cm.active_index == idx) {
					elem := &state.layout.building.elements[state.layout.open]
					elem.color = iresp.held ? palette.color_pressed : palette.color_hovered
				}
				if !item.disabled && iresp.activated {
					clicked_index = idx
					clicked = true
					cm.open = false
					request_frame(ctx)
				}
				lcol := item.disabled ? palette.color_text_disabled : ((iresp.hovered || cm.active_index == idx) ? palette.color_text_bright : palette.color_text)
				if checked, has_check := item.checked.?; has_check {
					if open_box({width = fixed(14), height = fixed(14)}, "check", ctx) {
						if checked {draw_checkmark(lcol, 1.5, ctx)}
						close_box(ctx)
					}
				}
				if config.draw_leading != nil {config.draw_leading(idx, lcol, ctx)}
				if open_box({width = grow(), clip = {horizontal = true}}, "label", ctx) {
					text(item.label, {font_size = 12, color = lcol}, ctx)
					close_box(ctx)
				}
				if item.shortcut != "" {
					scol := item.disabled ? palette.color_text_disabled : palette.color_text_secondary
					text(item.shortcut, {font_size = 11, color = scol}, ctx)
				}
				if config.draw_trailing != nil {config.draw_trailing(idx, lcol, ctx)}
				close_box(ctx)
			}
		}
		close_scroll_pane(pane, ctx)
		}
		close_box(ctx)
	}

	end_focus_scope(scope, ctx)
	return clicked_index, clicked
}

// ----------------------------------------------------------------------------
// Lightweight Composed Primitives: Tabs, Radio Group, Disclosure, Progress
// ----------------------------------------------------------------------------

Tabs_Config :: struct {
	using box:       Box_Config,
	tab_height:      f32,
	color_selected:  Color,
	scroll_overflow: bool,
	disabled:        bool,
	font_size:       u16,
	// Optional custom tab content (icon + label, badge, etc.); overrides `labels[index]`.
	draw_label: proc(index: int, ink: RGBA, ctx: ^Context),
}

DEFAULT_TABS :: Tabs_Config{
	box = {
		padding          = {left = 3, right = 3, top = 3, bottom = 3},
		child_gap        = 4,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = RADIUS_LG,
	},
	tab_height = 30,
	font_size  = WIDGET_FONT_SIZE_SM,
}

tabs :: proc(
	selected: ^int,
	labels: []string,
	config: Tabs_Config = DEFAULT_TABS,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.color == nil {style.color = palette.color_recessed}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_LG)
	tray_border := [2]Border{
		{width = insets(1), color = palette.color_line},
		{width = {top = 1}, color = GRUVBOX_INSET_TOP},
	}
	if len(style.border) == 0 {style.border = tray_border[:]}
	if config.scroll_overflow {style.scroll.horizontal = true}
	if !open_box(style, id, ctx) {return false}
	defer close_box(ctx)
	tabs_id := get_element_id({}, ctx)
	_ = interact(tabs_id, {disabled = config.disabled}, ctx)

	previous := selected^
	last := len(labels) - 1
	if !config.disabled {
		selected^ = clamp(previous, 0, last)
		if state.interaction.focus.id == tabs_id {
			if key_pressed(.Home, tabs_id, ctx = ctx) {
				selected^ = 0
			} else if key_pressed(.End, tabs_id, ctx = ctx) {
				selected^ = last
			} else if key_pressed(.Left, tabs_id, ctx = ctx) && previous == selected^ {
				selected^ = previous == 0 ? last : previous - 1
			} else if key_pressed(.Right, tabs_id, ctx = ctx) && previous == selected^ {
				selected^ = previous == last ? 0 : previous + 1
			}
		}
		for idx in 0 ..< len(labels) {
			if get_response(Element_Key{name = "tab", index = u64(idx)}, ctx).activated {
				set_focus(tabs_id, visible = false, ctx = ctx)
				selected^ = idx
				break
			}
		}
	}

	focused := get_response(tabs_id, ctx).focused
	tab_h := config.tab_height > 0 ? config.tab_height : 30
	sel_fill := color_or(config.color_selected, palette.color_surface)
	tab_font := resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)
	for label, idx in labels {
		tab_sel_border: [3]Border
		bcfg := DEFAULT_BUTTON
		bcfg.height = fixed(tab_h)
		bcfg.corner_radius = corners(5)
		bcfg.disabled = config.disabled
		bcfg.keep_focus = true
		bcfg.pointer_only = true
		if selected^ == idx {
			bcfg.color = sel_fill
			bcfg.color_hovered = sel_fill
			accent_bar := focused ? palette.color_focus_border : palette.color_accent
			tab_sel_border = {
				{width = insets(1), color = focused ? palette.color_focus_border : palette.color_border},
				{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
				{width = {bottom = 2}, color = accent_bar},
			}
			bcfg.border = tab_sel_border[:]
		} else {
			bcfg.variant = .Ghost
		}
		tab := button_content(bcfg, Element_Key{name = "tab", index = u64(idx)}, ctx)
		if !tab.opened {continue}
		if config.draw_label != nil {
			config.draw_label(idx, tab.ink, ctx)
		} else {
			text(label, {font_size = tab_font, color = tab.ink}, ctx)
		}
	}
	changed := selected^ != previous
	if changed {
		request_frame(ctx)
		if config.scroll_overflow {
			bounds, has_view := previous_bounds(tabs_id, ctx)
			tab, has_tab := previous_bounds(Element_Key{name = "tab", index = u64(selected^)}, ctx)
			info := get_scroll_info(tabs_id, ctx)
			if has_view && has_tab && info.found {
				view_left := bounds.x + style.padding.left
				view_right := bounds.x + bounds.width - style.padding.right
				left := tab.x - view_left
				right := (tab.x + tab.width) - view_right
				delta := left < 0 || tab.width > (view_right - view_left) ? left : max(0, right)
				set_scroll_offset({info.offset.x + delta, info.offset.y}, tabs_id, ctx)
			}
		}
	}
	return changed
}

Radio_Group_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
	font_size: u16,
}

DEFAULT_RADIO_GROUP :: Radio_Group_Config{
	box = {
		child_gap        = 8,
		layout_direction = .TopToBottom,
	},
	font_size = WIDGET_FONT_SIZE_SM,
}

radio_group :: proc(
	selected: ^int,
	labels: []string,
	config: Radio_Group_Config = DEFAULT_RADIO_GROUP,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	if !open_box(config.box, id, ctx) {return false}
	defer close_box(ctx)
	grp_id := get_element_id({}, ctx)
	_ = interact(grp_id, {disabled = config.disabled}, ctx)

	changed := false
	if !config.disabled && state.interaction.focus.id == grp_id {
		if (key_pressed(.Down, grp_id, ctx = ctx) || key_pressed(.Right, grp_id, ctx = ctx)) && selected^ + 1 < len(labels) {
			selected^ += 1
			changed = true
			request_frame(ctx)
		} else if (key_pressed(.Up, grp_id, ctx = ctx) || key_pressed(.Left, grp_id, ctx = ctx)) && selected^ > 0 {
			selected^ -= 1
			changed = true
			request_frame(ctx)
		}
	}

	palette := widget_palette(ctx)
	for label, idx in labels {
		if open_box({
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
			child_gap        = 8,
			padding          = {top = 2, bottom = 2},
		}, Element_Key{name = "item", index = u64(idx)}, ctx) {
			iid := get_element_id({}, ctx)
			resp := interact(iid, {disabled = config.disabled, pointer_only = true, keep_focus = true}, ctx)
			if resp.hovered {set_cursor(config.disabled ? .Not_Allowed : .Pointer, ctx)}
			if !config.disabled && resp.activated {
				set_focus(grp_id, visible = false, ctx = ctx)
				if selected^ != idx {
					selected^ = idx
					changed = true
					request_frame(ctx)
				}
			}

			checked := selected^ == idx
			well_col: Color = config.disabled ? palette.color_sidebar : palette.color_input
			if open_box({width = fixed(18), height = fixed(18), corner_radius = corners(9), color = well_col}, nil, ctx) {
				ring_col: Color = config.disabled ? palette.color_line : (checked ? palette.color_accent : (resp.hovered ? palette.color_border_hovered : palette.color_border))
				draw_arc({9, 9}, 7.75, 0, 2 * math.PI, ring_col, 1.75, .Local, ctx)
				if checked {
					draw_rect({5.5, 5.5, 7, 7}, config.disabled ? palette.color_text_disabled : palette.color_accent, corners(3.5), .Local, .Foreground, ctx)
				}
				close_box(ctx)
			}
			text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = control_label_color(palette, config.disabled, resp.hovered)}, ctx)
			close_box(ctx)
		}
	}
	return changed
}

Disclosure_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
	font_size: u16,
}

DEFAULT_DISCLOSURE :: Disclosure_Config{
	box = {
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 8,
		padding          = {top = 5, bottom = 5, left = 8, right = 8},
		corner_radius    = RADIUS_MD,
	},
	font_size = WIDGET_FONT_SIZE_SM,
}

disclosure :: proc(
	label: string,
	expanded: ^bool,
	config: Disclosure_Config = DEFAULT_DISCLOSURE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if expanded == nil {return false}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return expanded^}
	defer close_element(state)

	resp := interact(element, {disabled = config.disabled}, ctx)
	if resp.hovered {set_cursor(config.disabled ? .Not_Allowed : .Pointer, ctx)}
	if !config.disabled && resp.activated {
		expanded^ = !expanded^
		request_frame(ctx)
	}

	palette := widget_palette(ctx)
	style := config.box
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_MD)
	if style.color == nil && !config.disabled {
		if resp.held {style.color = palette.color_pressed} else if resp.hovered {style.color = palette.color_hovered}
	}
	if !configure_open_element(state, style) {return expanded^}

	if open_box({width = fixed(14), height = fixed(14)}, nil, ctx) {
		chev_col := config.disabled ? palette.color_text_disabled : (expanded^ ? palette.color_accent : palette.color_text_secondary)
		draw_chevron(expanded^ ? .Down : .Right, chev_col, 1.6, ctx)
		close_box(ctx)
	}
	if label != "" {
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = control_label_color(palette, config.disabled, resp.hovered)}, ctx)
	}
	return expanded^
}

Progress_Config :: struct {
	using box:  Box_Config,
	color_fill: Color,
}

DEFAULT_PROGRESS :: Progress_Config{
	box = {
		width         = {mode = .Fixed, value = 200},
		height        = {mode = .Fixed, value = 10},
		corner_radius = {5, 5, 5, 5},
	},
}

progress :: proc(
	fraction: f32,
	config: Progress_Config = DEFAULT_PROGRESS,
	id: ID = {},
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	palette := widget_palette(ctx)
	style := config.box
	if style.color == nil {style.color = palette.color_input}
	style.corner_radius = default_radius(style.corner_radius, 5)
	border := [2]Border{
		{width = insets(1), color = palette.color_border},
		{width = {top = 1}, color = GRUVBOX_INSET_TOP},
	}
	if len(style.border) == 0 {style.border = border[:]}
	style.padding = insets(1)
	style.layout_direction = .LeftToRight
	if open_box(style, id, ctx) {
		f := clamp(fraction, 0, 1)
		if f > 0 {
			fill_col := color_or(config.color_fill, palette.color_accent)
			open_box({width = percent(f), height = grow(), color = fill_col, corner_radius = style.corner_radius}, nil, ctx)
			close_box(ctx)
		}
		close_box(ctx)
	}
}

Progress_Circle_Config :: struct {
	size:        f32,
	thickness:   f32,
	color_track: Color,
	color_fill:  Color,
}

DEFAULT_PROGRESS_CIRCLE :: Progress_Circle_Config{
	size      = 38,
	thickness = 3.5,
}

progress_circle :: proc(
	fraction: f32,
	config: Progress_Circle_Config = DEFAULT_PROGRESS_CIRCLE,
	id: ID = {},
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	palette := widget_palette(ctx)
	size := config.size > 0 ? config.size : 36
	thick := config.thickness > 0 ? config.thickness : 3
	if open_box({width = fixed(size), height = fixed(size)}, id, ctx) {
		center := [2]f32{size * 0.5, size * 0.5}
		radius := max(size * 0.5 - thick * 0.5 - 1, 1)
		track := color_or(config.color_track, palette.color_line)
		fill := color_or(config.color_fill, palette.color_accent)
		draw_arc(center, radius, 0, 2 * math.PI, track, thick, .Local, ctx)
		f := clamp(fraction, 0, 1)
		if f > 0 {
			draw_arc(center, radius, -math.PI * 0.5, f * 2 * math.PI, fill, thick, .Local, ctx)
		}
		close_box(ctx)
	}
}

// ----------------------------------------------------------------------------
// Badge, Spinner, and Toast Stack
// ----------------------------------------------------------------------------

Badge_Variant :: enum u8 {
	Accent,
	Neutral,
	Success,
	Warning,
	Danger,
}

Badge_Config :: struct {
	using box:  Box_Config,
	variant:    Badge_Variant,
	font_size:  u16,
	text_color: Color,
}

DEFAULT_BADGE :: Badge_Config{
	box = {
		padding       = {left = 9, right = 9, top = 3, bottom = 3},
		alignment     = {x = .Center, y = .Center},
		corner_radius = RADIUS_PILL,
	},
	font_size = WIDGET_FONT_SIZE_XS,
}

badge :: proc(label: string, config: Badge_Config = DEFAULT_BADGE, id: ID = {}, ctx: ^Context = nil) {
	palette := widget_palette(ctx)
	style := config.box
	default_fill: RGBA
	default_ink: RGBA
	switch config.variant {
	case .Accent:
		default_fill, default_ink = palette.color_accent, palette.color_recessed
	case .Neutral:
		default_fill, default_ink = palette.color_surface, palette.color_text
	case .Success:
		default_fill, default_ink = GRUVBOX_GREEN, palette.color_recessed
	case .Warning:
		default_fill, default_ink = GRUVBOX_YELLOW, palette.color_recessed
	case .Danger:
		default_fill, default_ink = GRUVBOX_RED, palette.color_recessed
	}
	if style.color == nil {style.color = default_fill}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_PILL)
	badge_border := [1]Border{{width = insets(1), color = config.variant == .Neutral ? palette.color_border : GRUVBOX_BEVEL_TOP}}
	if len(style.border) == 0 {style.border = badge_border[:]}
	if open_box(style, id, ctx) {
		ink := default_ink
		if c, ok := config.text_color.(RGBA); ok {ink = c}
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_XS), color = ink}, ctx)
		close_box(ctx)
	}
}

Spinner_Config :: struct {
	size:        f32,
	thickness:   f32,
	speed:       f32, // Radians per second.
	color_track: Color,
	color_fill:  Color,
}

DEFAULT_SPINNER :: Spinner_Config{
	size      = 20,
	thickness = 2.6,
	speed     = 5.2,
}

spinner :: proc(config: Spinner_Config = DEFAULT_SPINNER, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	palette := widget_palette(ctx)
	size := config.size > 0 ? config.size : 18
	thick := config.thickness > 0 ? config.thickness : 2.2
	speed := config.speed > 0 ? config.speed : 5.0
	if open_box({width = fixed(size), height = fixed(size)}, id, ctx) {
		center := [2]f32{size * 0.5, size * 0.5}
		radius := max(size * 0.5 - thick * 0.5 - 1, 1)
		track := color_or(config.color_track, palette.color_line)
		fill := color_or(config.color_fill, palette.color_accent)
		angle := f32(math.mod(get_frame_time(ctx) * f64(speed), 2 * math.PI))
		draw_arc(center, radius, 0, 2 * math.PI, track, thick, .Local, ctx)
		draw_arc(center, radius, angle, math.PI * 0.75, fill, thick, .Local, ctx)
		request_frame(ctx)
		close_box(ctx)
	}
}

Toast_Item :: struct {
	id:           u64,
	message:      string,
	action_label: string,
	expires_at:   f64, // 0 means persistent until dismissed.
}

Toast_Queue :: struct {
	items:   [dynamic]Toast_Item,
	next_id: u64,
}

Toast_Stack_Config :: struct {
	width:       f32,
	margin:      f32,
	max_visible: int,
	z_index:     i16,
}

DEFAULT_TOAST_STACK :: Toast_Stack_Config{
	width       = 320,
	margin      = 16,
	max_visible = 4,
	z_index     = 140,
}

Toast_Result :: struct {
	action_id:    u64,
	dismissed_id: u64,
}

toast_push :: proc(
	queue: ^Toast_Queue,
	message: string,
	action_label: string = "",
	duration_seconds: f64 = 4.0,
	ctx: ^Context = nil,
) -> u64 {
	if queue == nil {return 0}
	if queue.items.allocator.procedure == nil {queue.items.allocator = context.allocator}
	queue.next_id += 1
	id := queue.next_id
	expires := duration_seconds > 0 ? get_frame_time(ctx) + duration_seconds : 0
	append(&queue.items, Toast_Item{
		id           = id,
		message      = message,
		action_label = action_label,
		expires_at   = expires,
	})
	request_frame(ctx)
	return id
}

toast_dismiss :: proc(queue: ^Toast_Queue, id: u64) -> bool {
	if queue == nil {return false}
	for item, i in queue.items {
		if item.id == id {
			ordered_remove(&queue.items, i)
			return true
		}
	}
	return false
}

toast_stack :: proc(
	queue: ^Toast_Queue,
	config: Toast_Stack_Config = DEFAULT_TOAST_STACK,
	id: ID = {},
	ctx: ^Context = nil,
) -> Toast_Result {
	res: Toast_Result
	if queue == nil || len(queue.items) == 0 {return res}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return res}

	now := get_frame_time(ctx)
	next_expiry: f64 = 0
	for i := len(queue.items) - 1; i >= 0; i -= 1 {
		exp := queue.items[i].expires_at
		if exp > 0 {
			if now >= exp {
				ordered_remove(&queue.items, i)
			} else if next_expiry == 0 || exp < next_expiry {
				next_expiry = exp
			}
		}
	}
	if len(queue.items) == 0 {return res}
	if next_expiry > now {
		schedule_frame_in(f32(next_expiry - now), ctx)
	}

	palette := widget_palette(ctx)
	viewport := get_viewport_size(ctx)
	margin := config.margin > 0 ? config.margin : 16
	w := min(config.width > 0 ? config.width : 320, max(120, viewport.x - margin * 2))
	max_vis := config.max_visible > 0 ? config.max_visible : 4
	start := max(0, len(queue.items) - max_vis)
	z := config.z_index != 0 ? config.z_index : 140
	border := [3]Border{
		{width = insets(1), color = palette.color_menu_border},
		{width = {left = 3}, color = palette.color_accent},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}

	stack_h := f32(len(queue.items) - start) * 48
	y := max(margin, viewport.y - margin - stack_h)
	if open_box({
		width            = fixed(w),
		layout_direction = .TopToBottom,
		child_gap        = 10,
		floating = {
			anchor            = .Viewport,
			offset            = {margin, y},
			z_index           = z,
			clamp_to_viewport = true,
		},
	}, id != nil ? id : ID("__toast_stack"), ctx) {
		for idx := start; idx < len(queue.items); idx += 1 {
			item := queue.items[idx]
			if open_box({
				width            = grow(),
				padding          = {left = 14, right = 10, top = 10, bottom = 10},
				child_gap        = 10,
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
				color            = palette.color_menu,
				border           = border[:],
				corner_radius    = corners(WIDGET_RADIUS_LG),
				consume_pointer  = true,
			}, Element_Key{name = "toast", index = item.id}, ctx) {
				if open_box({width = grow()}, "msg", ctx) {
					text(item.message, {font_size = WIDGET_FONT_SIZE_MD, color = palette.color_text_bright}, ctx)
					close_box(ctx)
				}
				if item.action_label != "" {
					action_cfg := DEFAULT_BUTTON
					action_cfg.variant = .Primary
					action_cfg.height = fixed(26)
					action_cfg.padding = {left = 10, right = 10}
					action_cfg.corner_radius = corners(5)
					if button(item.action_label, action_cfg, "action", ctx) {
						res.action_id = item.id
					}
				}
				close_cfg := DEFAULT_BUTTON
				close_cfg.variant = .Ghost
				close_cfg.width = fixed(24)
				close_cfg.height = fixed(24)
				close_cfg.padding = insets(0)
				close_cfg.corner_radius = corners(WIDGET_RADIUS_SM)
				if button("×", close_cfg, "close", ctx) {
					res.dismissed_id = item.id
				}
				close_box(ctx)
			}
		}
		close_box(ctx)
	}
	if res.action_id != 0 {
		_ = toast_dismiss(queue, res.action_id)
		request_frame(ctx)
	} else if res.dismissed_id != 0 {
		_ = toast_dismiss(queue, res.dismissed_id)
		request_frame(ctx)
	}
	return res
}

// Collection widgets

Scroll_Strategy :: enum u8 {
	Nearest,
	Top,
	Center,
	Bottom,
}

Multi_Selection :: struct {
	items:  [dynamic]int,
	anchor: int,
}

multi_selection_contains :: proc(sel: ^Multi_Selection, item: int) -> bool {
	if sel == nil {return false}
	for entry in sel.items {
		if entry == item {return true}
	}
	return false
}

multi_selection_clear :: proc(sel: ^Multi_Selection) {
	if sel == nil {return}
	clear(&sel.items)
	sel.anchor = -1
}

multi_selection_set_single :: proc(sel: ^Multi_Selection, item: int) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	clear(&sel.items)
	append(&sel.items, item)
	sel.anchor = item
}

multi_selection_toggle :: proc(sel: ^Multi_Selection, item: int) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	for entry, idx in sel.items {
		if entry == item {
			ordered_remove(&sel.items, idx)
			return
		}
	}
	append(&sel.items, item)
	sel.anchor = item
}

@(private)
virtual_source_index :: proc(source_rows: []int, display_row: int) -> int {
	if display_row >= 0 && display_row < len(source_rows) {
		return source_rows[display_row]
	}
	return display_row
}

@(private)
virtual_display_index :: proc(source_item: int, count: int, source_rows: []int) -> int {
	if len(source_rows) == 0 {
		return source_item >= 0 && source_item < count ? source_item : -1
	}
	limit := min(count, len(source_rows))
	for i in 0 ..< limit {
		if source_rows[i] == source_item {return i}
	}
	return -1
}

multi_selection_select_range :: proc(
	sel: ^Multi_Selection,
	start_item, end_item: int,
	count: int = 0,
	source_rows: []int = nil,
) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	clear(&sel.items)
	if len(source_rows) == 0 {
		lo, hi := min(start_item, end_item), max(start_item, end_item)
		for item in lo ..= hi {
			append(&sel.items, item)
		}
		sel.anchor = start_item
		return
	}
	eff_count := count > 0 ? min(count, len(source_rows)) : len(source_rows)
	start_disp := virtual_display_index(start_item, eff_count, source_rows)
	end_disp := virtual_display_index(end_item, eff_count, source_rows)
	if start_disp < 0 || end_disp < 0 {
		append(&sel.items, end_item)
		sel.anchor = end_item
		return
	}
	lo, hi := min(start_disp, end_disp), max(start_disp, end_disp)
	for row in lo ..= hi {
		item := source_rows[row]
		if !multi_selection_contains(sel, item) {
			append(&sel.items, item)
		}
	}
	sel.anchor = start_item
}

DEFAULT_VIRTUAL_ROW_HEIGHT :: 28.0

@(private)
virtual_use_offsets :: proc(count: int, row_offsets: []f32) -> bool {
	return count > 0 && len(row_offsets) == count + 1
}

virtual_row_span :: proc(row, count: int, row_height: f32, row_offsets: []f32 = nil) -> (top, height: f32) {
	if count <= 0 || row < 0 || row >= count {return 0, 0}
	if virtual_use_offsets(count, row_offsets) {
		base := row_offsets[0]
		return max(row_offsets[row] - base, 0), max(row_offsets[row + 1] - row_offsets[row], 0)
	}
	h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	return f32(row) * h, h
}

virtual_total_height :: proc(count: int, row_height: f32, row_offsets: []f32 = nil) -> f32 {
	if count <= 0 {return 0}
	if virtual_use_offsets(count, row_offsets) {
		return max(row_offsets[count] - row_offsets[0], 0)
	}
	h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	return f32(count) * h
}

virtual_visible_range :: proc(
	count: int,
	row_height: f32,
	row_offsets: []f32,
	scroll_y, viewport_h: f32,
	overscan: int = 2,
) -> (first, last: int) {
	if count <= 0 {return 0, 0}
	pad := max(overscan, 0)
	eff_h := viewport_h > 0 ? viewport_h : 240
	top_edge := max(scroll_y, 0)
	bottom_edge := top_edge + eff_h

	first_raw, last_raw: int
	if virtual_use_offsets(count, row_offsets) {
		base := row_offsets[0]
		lo, hi := 0, count
		for lo < hi {
			mid := lo + (hi - lo) / 2
			if row_offsets[mid + 1] - base > top_edge {
				hi = mid
			} else {
				lo = mid + 1
			}
		}
		first_raw = clamp(lo, 0, count)

		lo = first_raw
		hi = count
		for lo < hi {
			mid := lo + (hi - lo) / 2
			if row_offsets[mid] - base >= bottom_edge {
				hi = mid
			} else {
				lo = mid + 1
			}
		}
		last_raw = clamp(lo, first_raw, count)
		if first_raw < count && last_raw == first_raw {
			last_raw = first_raw + 1
		}
	} else {
		h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
		first_raw = clamp(int(math.floor(top_edge / h)), 0, count)
		last_raw = clamp(int(math.ceil(bottom_edge / h)), first_raw, count)
		if first_raw < count && last_raw == first_raw {
			last_raw = first_raw + 1
		}
	}

	first = clamp(first_raw - pad, 0, count)
	last = clamp(last_raw + pad, first, count)
	return first, last
}

virtual_scroll_to_row :: proc(
	viewport_id: Element_ID,
	row_top, row_height: f32,
	strategy: Scroll_Strategy = .Nearest,
	ctx: ^Context = nil,
) {
	if viewport_id.id == 0 {return}
	info := get_scroll_info(viewport_id, ctx)
	if !info.found {return}
	vp_h := info.viewport.y
	cur_y := info.offset.y
	max_y := max(info.content.y - vp_h, 0)

	next_y := cur_y
	switch strategy {
	case .Top:
		next_y = row_top
	case .Bottom:
		next_y = row_top + row_height - vp_h
	case .Center:
		next_y = row_top + row_height * 0.5 - vp_h * 0.5
	case .Nearest:
		if row_top < cur_y {
			next_y = row_top
		} else if row_top + row_height > cur_y + vp_h {
			next_y = row_top + row_height - vp_h
		}
	}
	set_scroll_offset({info.offset.x, clamp(next_y, 0, max_y)}, viewport_id, ctx)
}

Virtual_List_Config :: struct {
	using pane:          Scroll_Pane_Config,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	load_more_threshold: int,
	multi_selection:     ^Multi_Selection,
	source_rows:         []int,
	color_row_even:      Color,
	color_row_odd:       Color,
	color_row_hovered:   Color,
	color_row_selected:  Color,
	row_padding:         Insets,
	has_row_padding:     bool,
	focus_id:            Element_ID,
	row_keys:            []u64, // Optional stable IDs per display row for selection & scroll anchoring.
	anchor_scroll:       bool,  // Keep the top visible row anchored when rows are inserted/removed/reordered.
}

@(private)
Virtual_List_State :: struct {
	selected_key:  Maybe(u64),
	last_selection: int,
	anchor_key:    Maybe(u64),
	anchor_top:    f32,
	anchor_offset: f32,
}

@(private)
virtual_find_key :: proc(keys: []u64, count: int, target: u64) -> int {
	limit := min(count, len(keys))
	for i in 0 ..< limit {
		if keys[i] == target {return i}
	}
	return -1
}

DEFAULT_VIRTUAL_LIST :: Virtual_List_Config{
	pane = {
		box = {
			width            = {mode = .Grow},
			height           = {mode = .Fixed, value = 240},
			layout_direction = .TopToBottom,
			corner_radius    = RADIUS_LG,
		},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = DEFAULT_SCROLLBAR,
	},
	row_height = 30,
	overscan   = 2,
}

Virtual_List_Scope :: struct {
	opened:       bool,
	config:       Virtual_List_Config,
	pane_config:  Scroll_Pane_Config,
	list_id:      Element_ID,
	focus_id:     Element_ID,
	viewport_id:  Element_ID,
	count:        int,
	first, last:  int,
	selected:     ^int,
	row_height:   f32,
	row_offsets:  []f32,
	total_height: f32,
	scroll_y:     f32,
	viewport_h:   f32,
	focused:      bool,
	popup_options: bool,
	ctx:          ^Context,
}

Virtual_List_Result :: struct {
	first, last: int,
	changed:     bool,
	activated:   bool,
	near_end:    bool,
	focused:     bool,
	clicked_row: int,
}

@(deferred_in_out = virtual_list_end)
virtual_list :: proc(
	scope: ^Virtual_List_Scope,
	count: int,
	selected: ^int,
	config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST,
	id: ID = {},
	ctx: ^Context = nil,
) -> Virtual_List_Result {
	res, _ := open_virtual_list(scope, count, selected, config, id, ctx)
	return res
}

@(private)
virtual_list_end :: proc(
	scope: ^Virtual_List_Scope,
	_: int,
	_: ^int,
	_: Virtual_List_Config,
	_: ID,
	ctx: ^Context,
	result: Virtual_List_Result,
) {
	if scope != nil && scope.opened {
		close_virtual_list(scope)
	}
}

open_virtual_list :: proc(
	scope: ^Virtual_List_Scope,
	count: int,
	selected: ^int,
	config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Virtual_List_Result, bool) {
	return open_virtual_list_internal(scope, count, selected, config, id, ctx)
}

@(private)
open_virtual_list_internal :: proc(
	scope: ^Virtual_List_Scope, count: int, selected: ^int, config: Virtual_List_Config,
	id: ID, ctx: ^Context, popup_options := false, pointer_moved := false,
) -> (Virtual_List_Result, bool) {
	if scope == nil {return {}, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}, false}

	palette := widget_palette(ctx)
	own_focus := config.focus_id.id == 0
	outer_box := Box_Config{
		sizing           = config.pane.sizing,
		layout_direction = .TopToBottom,
		color            = color_or(config.pane.color, palette.color_recessed),
		overlay_color    = config.pane.overlay_color,
		corner_radius    = popup_options ? config.pane.corner_radius : default_radius(config.pane.corner_radius, WIDGET_RADIUS_LG),
		border           = config.pane.border,
		shadow           = config.pane.shadow,
		aspect_ratio     = config.pane.aspect_ratio,
		floating         = config.pane.floating,
		consume_pointer  = config.pane.consume_pointer,
	}
	if !open_box(outer_box, id, ctx) {return {}, false}
	list_id := get_element_id({}, ctx)
	focus_target := own_focus ? list_id : config.focus_id

	// Update container border if focusing own box.
	if own_focus {
		list_resp := interact(list_id, {}, ctx)
		if !popup_options && len(config.pane.border) == 0 {
			border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, list_resp)}}
			set_element_borders(state, state.layout.open, border[:])
		}
	}

	pane_cfg := Scroll_Pane_Config{
		box = {
			width            = grow(),
			height           = grow(),
			layout_direction = .TopToBottom,
		},
		scroll            = config.pane.scroll,
		scroll_bar        = config.pane.scroll_bar,
		scroll_bar_config = config.pane.scroll_bar_config,
	}
	if !pane_cfg.scroll.vertical && !pane_cfg.scroll.horizontal {
		pane_cfg.scroll.vertical = true
	}
	if !open_scroll_pane(pane_cfg, "pane", ctx) {
		close_box(ctx)
		return {}, false
	}
	viewport_id := get_element_id({}, ctx)

	eff_count := max(count, 0)
	row_h := config.row_height > 0 ? config.row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	total_h := virtual_total_height(eff_count, row_h, config.row_offsets)
	scroll_info := get_scroll_info(viewport_id, ctx)
	scroll_y := scroll_info.found ? scroll_info.offset.y : 0
	fallback_h := config.pane.height.mode == .Fixed && config.pane.height.value > 0 ? config.pane.height.value : 240
	vp_h := scroll_info.found && scroll_info.viewport.y > 0 ? scroll_info.viewport.y : fallback_h

	has_keys := len(config.row_keys) >= eff_count && eff_count > 0
	vstate, _ := element_state(Virtual_List_State, list_id, ctx)
	selection_remapped := false
	if vstate != nil {
		// Stable-ID selection across filtering/sorting.
		if selected != nil && (has_keys || eff_count == 0) {
			if selected^ != vstate.last_selection {vstate.selected_key = nil}
			if key, remembered := vstate.selected_key.?; remembered {
				current := selected^
				if !has_keys || current < 0 || current >= eff_count || config.row_keys[current] != key {
					selected^ = virtual_find_key(config.row_keys, eff_count, key)
					selection_remapped = selected^ != current
				}
			}
		} else {
			vstate.selected_key = nil
		}
		// Scroll anchoring when rows are inserted/removed/reordered above the viewport.
		if has_keys && config.anchor_scroll && scroll_info.found {
			if akey, has_akey := vstate.anchor_key.?; has_akey {
				if arow := virtual_find_key(config.row_keys, eff_count, akey); arow >= 0 {
					new_top, _ := virtual_row_span(arow, eff_count, row_h, config.row_offsets)
					if math.abs(new_top - vstate.anchor_top) > 0.5 {
						desired_y := clamp(new_top + vstate.anchor_offset, 0, max(total_h - vp_h, 0))
						if math.abs(desired_y - scroll_y) > 0.5 {
							set_scroll_offset({scroll_info.offset.x, desired_y}, viewport_id, ctx)
							scroll_y = desired_y
						}
					}
				}
			}
		}
	}

	first, last := virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, config.overscan)

	res := Virtual_List_Result{
		clicked_row = -1,
		changed     = selection_remapped,
	}

	// Check clicks across previously rendered rows for 0-frame lag selection.
	if eff_count > 0 {
		for row in first ..< last {
			row_key := Scoped_Element_Key{parent = viewport_id, key = {name = "row", index = u64(row)}}
			row_resp := get_response(row_key, ctx)
			if popup_options ? row_resp.activated : row_resp.pressed {
				set_focus(focus_target, visible = false, ctx = ctx)
				src := virtual_source_index(config.source_rows, row)
				prev_sel := selected != nil ? selected^ : -1
				if selected != nil && selected^ != row {
					selected^ = row
				}
				if config.multi_selection != nil {
					if .Shift in row_resp.press_modifiers {
						anchor := config.multi_selection.anchor >= 0 ? config.multi_selection.anchor : src
						multi_selection_select_range(config.multi_selection, anchor, src, eff_count, config.source_rows)
					} else if PRIMARY_MODIFIER in row_resp.press_modifiers {
						multi_selection_toggle(config.multi_selection, src)
					} else {
						multi_selection_set_single(config.multi_selection, src)
					}
				}
				if selected == nil || prev_sel != row || config.multi_selection != nil {
					res.changed = true
				}
				res.clicked_row = row
				if row_resp.press_count >= 2 {
					res.activated = true
				}
				request_frame(ctx)
				break
			}
			if popup_options && pointer_moved && row_resp.hovered && selected != nil && selected^ != row {
				selected^ = row
				res.changed = true
			}
		}
	}

	has_focus := state.interaction.focus.id == focus_target

	// Keyboard navigation while focused.
	if has_focus && eff_count > 0 {
		cur := selected != nil ? selected^ : -1
		page_rows := max(int(math.floor(vp_h / max(row_h, 1))) - 1, 1)
		next := cur
		nav_changed := false
		extend_multi := false

		if key_pressed(.Down, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : min(cur + 1, eff_count - 1)
			nav_changed = true
		} else if key_pressed(.Up, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : max(cur - 1, 0)
			nav_changed = true
		} else if key_pressed(.Down, focus_target, {.Shift}, ctx) && config.multi_selection != nil {
			next = cur < 0 ? 0 : min(cur + 1, eff_count - 1)
			nav_changed = true
			extend_multi = true
		} else if key_pressed(.Up, focus_target, {.Shift}, ctx) && config.multi_selection != nil {
			next = cur < 0 ? 0 : max(cur - 1, 0)
			nav_changed = true
			extend_multi = true
		} else if key_pressed(.Page_Down, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : min(cur + page_rows, eff_count - 1)
			nav_changed = true
		} else if key_pressed(.Page_Up, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : max(cur - page_rows, 0)
			nav_changed = true
		} else if key_pressed(.Home, focus_target, ctx = ctx) {
			next = 0
			nav_changed = true
		} else if key_pressed(.End, focus_target, ctx = ctx) {
			next = eff_count - 1
			nav_changed = true
		} else if config.multi_selection != nil && key_pressed(.A, focus_target, {PRIMARY_MODIFIER}, ctx) {
			first_src := virtual_source_index(config.source_rows, 0)
			last_src := virtual_source_index(config.source_rows, eff_count - 1)
			multi_selection_select_range(config.multi_selection, first_src, last_src, eff_count, config.source_rows)
			res.changed = true
			request_frame(ctx)
		}

		if nav_changed {
			if selected != nil && selected^ != next {
				selected^ = next
				res.changed = true
			}
			src := virtual_source_index(config.source_rows, next)
			if config.multi_selection != nil {
				if extend_multi {
					anchor := config.multi_selection.anchor >= 0 ? config.multi_selection.anchor : src
					multi_selection_select_range(config.multi_selection, anchor, src, eff_count, config.source_rows)
				} else {
					multi_selection_set_single(config.multi_selection, src)
				}
				res.changed = true
			}
			row_top, row_span_h := virtual_row_span(next, eff_count, row_h, config.row_offsets)
			virtual_scroll_to_row(viewport_id, row_top, row_span_h, .Nearest, ctx)
			// Recompute visible range immediately after scrolling so same-frame emission matches.
			updated := get_scroll_info(viewport_id, ctx)
			if updated.found {
				scroll_y = updated.offset.y
				if updated.viewport.y > 0 {vp_h = updated.viewport.y}
				first, last = virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, config.overscan)
			}
			request_frame(ctx)
		}

		if key_pressed(.Enter, focus_target, ctx = ctx) ||
		   key_pressed(.Keypad_Enter, focus_target, ctx = ctx) ||
		   key_pressed(.Space, focus_target, ctx = ctx) {
			res.activated = true
			request_frame(ctx)
		}
	}

	if vstate != nil {
		if selected != nil {
			vstate.last_selection = selected^
			if has_keys && selected^ >= 0 && selected^ < eff_count {
				vstate.selected_key = config.row_keys[selected^]
			}
		}
		if has_keys && config.anchor_scroll {
			top_row, _ := virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, 0)
			top_row = clamp(top_row, 0, eff_count - 1)
			top_y, _ := virtual_row_span(top_row, eff_count, row_h, config.row_offsets)
			vstate.anchor_key = config.row_keys[top_row]
			vstate.anchor_top = top_y
			vstate.anchor_offset = scroll_y - top_y
		}
	}

	// Emit top spacer so scrolled rows sit at exact y without child_gap drift.
	top_spacer: f32
	if first > 0 {
		top_spacer, _ = virtual_row_span(first, eff_count, row_h, config.row_offsets)
		if top_spacer > 0 {
			open_box({width = fixed(1), height = fixed(top_spacer)}, "top_spacer", ctx)
			close_box(ctx)
		}
	}

	near_end := false
	if config.load_more_threshold > 0 && eff_count > 0 && last >= max(eff_count - config.load_more_threshold, 0) {
		near_end = true
	}

	scope^ = {
		opened       = true,
		config       = config,
		pane_config  = pane_cfg,
		list_id      = list_id,
		focus_id     = focus_target,
		viewport_id  = viewport_id,
		count        = eff_count,
		first        = first,
		last         = last,
		selected     = selected,
		row_height   = row_h,
		row_offsets  = config.row_offsets,
		total_height = total_h,
		scroll_y     = scroll_y,
		viewport_h   = vp_h,
		focused      = has_focus,
		popup_options = popup_options,
		ctx          = ctx,
	}
	res.first = first
	res.last = last
	res.near_end = near_end
	res.focused = has_focus
	return res, true
}

close_virtual_list :: proc(scope: ^Virtual_List_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	ctx := scope.ctx
	end_top: f32
	if scope.last <= 0 {
		end_top = 0
	} else if scope.last >= scope.count {
		end_top = scope.total_height
	} else {
		end_top, _ = virtual_row_span(scope.last, scope.count, scope.row_height, scope.row_offsets)
	}
	bottom_spacer := max(scope.total_height - end_top, 0)
	if bottom_spacer > 0 {
		open_box({width = fixed(1), height = fixed(bottom_spacer)}, "bottom_spacer", ctx)
		close_box(ctx)
	}
	close_scroll_pane(scope.pane_config, ctx)
	close_box(ctx)
}

@(deferred_in_out = list_row_end)
list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_list_row(scope, row, ink)
}

@(private)
list_row_end :: proc(scope: ^Virtual_List_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_list_row(scope)}
}

// Non-nil scoped close variant kept explicit for callers nesting multiple contexts.
close_list_row :: proc(scope: ^Virtual_List_Scope) {
	if scope != nil {close_box(scope.ctx)}
}

open_list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened || row < 0 || row >= scope.count {return false}
	ctx := scope.ctx
	palette := widget_palette(ctx)
	_, h := virtual_row_span(row, scope.count, scope.row_height, scope.row_offsets)
	row_key := Element_Key{name = "row", index = u64(row)}
	if !open_box({}, row_key, ctx) {return false}
	row_id := get_element_id({}, ctx)
	resp := interact(row_id, {pointer_only = true, keep_focus = true}, ctx)
	if resp.hovered {set_cursor(.Pointer, ctx)}

	is_selected := scope.selected != nil && scope.selected^ == row
	if !is_selected && scope.config.multi_selection != nil {
		src := virtual_source_index(scope.config.source_rows, row)
		is_selected = multi_selection_contains(scope.config.multi_selection, src)
	}

	fill: Color = row % 2 == 0 \
		? color_or(scope.config.color_row_even, palette.color_surface) \
		: color_or(scope.config.color_row_odd, palette.color_recessed)
	if is_selected {
		fill = color_or(scope.config.color_row_selected, palette.color_selected)
	} else if resp.hovered && !scope.popup_options {
		fill = color_or(scope.config.color_row_hovered, palette.color_hovered)
	}

	padding := scope.config.has_row_padding ? scope.config.row_padding : Insets{left = 10, right = 10}
	sel_border := [1]Border{{width = {left = 2}, color = palette.color_accent}}
	box_cfg := Box_Config{
		width            = grow(),
		height           = fixed(h),
		padding          = padding,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = scope.popup_options ? corners(5) : Corner_Radius{},
		color            = fill,
		border           = (is_selected && !scope.popup_options) ? sel_border[:] : nil,
	}
	if !configure_open_element(get_context_state(ctx), box_cfg) {
		close_box(ctx)
		return false
	}
	if ink != nil {
		ink^ = (is_selected || (resp.hovered && !scope.popup_options)) ? palette.color_text_bright : palette.color_text
	}
	return true
}

// ----------------------------------------------------------------------------
// Composable Table (built directly on virtual_list)
// ----------------------------------------------------------------------------

Table_Column :: struct {
	title:     string,
	width:     f32,
	min_width: f32,
	weight:    f32,
	sortable:  bool,
	resizable: bool,
	alignment: Text_Alignment,
}

Table_Config :: struct {
	using box:           Box_Config,
	columns:             []Table_Column,
	column_widths:       []f32,
	source_rows:         []int,
	row_keys:            []u64, // Stable IDs per display row; source_rows supplies the IDs when omitted.
	header_height:       f32,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	scroll_bar:          bool,
	scroll_bar_config:   Scrollbar_Config,
	horizontal_scroll:   bool,
	multi_selection:     ^Multi_Selection,
	load_more_threshold: int,
}

DEFAULT_TABLE :: Table_Config{
	box = {
		width         = {mode = .Grow},
		height        = {mode = .Fixed, value = 260},
		corner_radius = RADIUS_LG,
	},
	header_height     = 32,
	row_height        = 28,
	overscan          = 2,
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

Table_Scope :: struct {
	opened:         bool,
	config:         Table_Config,
	list:           Virtual_List_Scope,
	table_id:       Element_ID,
	row_min_width:  f32,
	has_fixed_only: bool,
	ctx:            ^Context,
}

Table_Result :: struct {
	first, last:    int,
	changed:        bool,
	activated:      bool,
	sort_changed:   bool,
	column_resized: bool,
	near_end:       bool,
	focused:        bool,
}

@(private)
table_col_override :: proc(widths: []f32, col_idx: int) -> f32 {
	return col_idx >= 0 && col_idx < len(widths) ? widths[col_idx] : 0
}

@(private)
table_col_sizing :: proc(col: Table_Column, override_w: f32) -> Axis_Sizing {
	min_w := col.min_width > 0 ? col.min_width : 48
	w := override_w > 0 ? override_w : col.width
	if w > 0 {return fixed(max(w, min_w))}
	return grow(min = min_w, weight = col.weight)
}

table_source_row :: proc(scope: ^Table_Scope, display_row: int) -> int {
	if scope == nil {return display_row}
	return virtual_source_index(scope.config.source_rows, display_row)
}

@(deferred_in_out = table_end)
table :: proc(
	scope: ^Table_Scope,
	count: int,
	selected: ^int,
	sort_column: ^int = nil,
	sort_descending: ^bool = nil,
	config: Table_Config = DEFAULT_TABLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> Table_Result {
	res, _ := open_table(scope, count, selected, sort_column, sort_descending, config, id, ctx)
	return res
}

@(private)
table_end :: proc(
	scope: ^Table_Scope,
	_: int,
	_: ^int,
	_: ^int,
	_: ^bool,
	_: Table_Config,
	_: ID,
	_: ^Context,
	_: Table_Result,
) {
	if scope != nil && scope.opened {
		close_table(scope)
	}
}

open_table :: proc(
	scope: ^Table_Scope,
	count: int,
	selected: ^int,
	sort_column: ^int = nil,
	sort_descending: ^bool = nil,
	config: Table_Config = DEFAULT_TABLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Table_Result, bool) {
	if scope == nil {return {}, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}, false}

	palette := widget_palette(ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	outer_cfg.corner_radius = default_radius(outer_cfg.corner_radius, WIDGET_RADIUS_LG)
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return {}, false}
	table_id := get_element_id({}, ctx)
	table_resp := interact(table_id, {}, ctx)
	if len(config.box.border) == 0 {
		border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, table_resp)}}
		set_element_borders(state, state.layout.open, border[:])
	}

	body_key := Scoped_Element_Key{parent = table_id, key = {name = "body"}}
	body_id := resolve_element_id(state, body_key)
	pane_id := body_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = body_id, key = {name = "pane"}}) : Element_ID{}
	pane_row_id := pane_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "row"}}) : Element_ID{}
	vbar_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "vbar"}}) : Element_ID{}
	vbar_w: f32
	if vbar_id.id != 0 {
		if sb_bounds, ok := previous_bounds(vbar_id, ctx); ok {vbar_w = sb_bounds.width}
	}
	body_vp_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "viewport"}}) : Element_ID{}
	hbar_id := scroll_pane_hbar_id(state, pane_id)
	if config.scroll_bar && hbar_id.id != 0 && body_vp_id.id != 0 {
		scrollbar_apply_input(hbar_id, body_vp_id, .Horizontal, config.scroll_bar_config, ctx)
	}
	body_scroll := body_vp_id.id != 0 ? get_scroll_info(body_vp_id, ctx) : Scroll_Info{}
	body_scroll_x := body_scroll.found ? body_scroll.offset.x : 0

	res := Table_Result{}
	header_h := config.header_height > 0 ? config.header_height : 28

	// Compute total minimum/fixed width to align header and rows cleanly.
	sum_min: f32 = 0
	all_fixed := len(config.columns) > 0
	for col, col_idx in config.columns {
		ovr := table_col_override(config.column_widths, col_idx)
		min_w := col.min_width > 0 ? col.min_width : 48
		w := ovr > 0 ? ovr : col.width
		if w > 0 {
			sum_min += max(w, min_w)
		} else {
			all_fixed = false
			sum_min += min_w
		}
	}

	// Sticky header synced with body viewport width and horizontal scroll offset.
	if len(config.columns) > 0 {
		header_border := [2]Border{
			{width = {bottom = 2}, color = palette.color_border},
			{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		}
		if open_box({
			width            = grow(),
			height           = fixed(header_h),
			layout_direction = .LeftToRight,
			color            = palette.color_header,
			border           = header_border[:],
		}, "header", ctx) {
			if open_box({
				width            = grow(),
				height           = grow(),
				layout_direction = .LeftToRight,
				clip             = {horizontal = true},
				scroll           = {child_offset = {-body_scroll_x, 0}},
			}, "strip", ctx) {
				for col, col_idx in config.columns {
					ovr := table_col_override(config.column_widths, col_idx)
					cell_key := Element_Key{name = "col", index = u64(col_idx)}
					if open_box({
						width            = table_col_sizing(col, ovr),
						height           = grow(),
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
					}, cell_key, ctx) {
						cell_id := get_element_id({}, ctx)
						cell_resp := interact(cell_id, {pointer_only = true, keep_focus = true}, ctx)
						no_capture := state.interaction.pointer_gesture.captured_target_id.id == 0
						if col.sortable {
							if cell_resp.hovered && no_capture {set_cursor(.Pointer, ctx)}
							if (cell_resp.hovered && no_capture) || cell_resp.held {
								cell_elem := &state.layout.building.elements[state.layout.open]
								cell_elem.color = cell_resp.held ? palette.color_pressed : palette.color_hovered
							}
							if cell_resp.activated && sort_column != nil {
								if sort_column^ == col_idx && sort_descending != nil {
									sort_descending^ = !sort_descending^
								} else {
									sort_column^ = col_idx
									if sort_descending != nil {sort_descending^ = false}
								}
								res.sort_changed = true
								request_frame(ctx)
							}
						}

						if open_box({
							width            = grow(),
							height           = grow(),
							padding          = {left = 8, right = 4},
							layout_direction = .LeftToRight,
							alignment        = {y = .Center},
							child_gap        = 4,
							clip             = {horizontal = true},
						}, nil, ctx) {
							label_cfg := Text_Config{
								font_size = 12,
								color     = (col.sortable && cell_resp.hovered) ? palette.color_text_bright : palette.color_text,
								alignment = col.alignment,
							}
							text(col.title, label_cfg, ctx)
							if col.sortable && sort_column != nil && sort_column^ == col_idx {
								desc := sort_descending != nil && sort_descending^
								if open_box({width = fixed(12), height = fixed(12)}, nil, ctx) {
									draw_chevron(desc ? .Down : .Up, palette.color_accent, 1.5, ctx)
									close_box(ctx)
								}
							}
							close_box(ctx)
						}

						can_resize := col.resizable && col_idx < len(config.column_widths)
						div_border := [1]Border{{width = {right = 1}, color = palette.color_line}}
						// Keep a 1px divider line; interactive resize handle spans 6px.
						if can_resize {
							if open_box({width = fixed(6), height = grow(), border = div_border[:]}, "resize", ctx) {
								handle_id := get_element_id({}, ctx)
								h_resp := interact(handle_id, {pointer_only = true, keep_focus = true}, ctx)
								if h_resp.hovered || h_resp.captured || h_resp.dragging {
									set_cursor(.Resize_Horizontal, ctx)
								}
								if h_resp.pressed {
									prev_col_b, has_col_b := previous_bounds(cell_id, ctx)
									start_w := ovr > 0 ? ovr : (has_col_b ? prev_col_b.width : (col.width > 0 ? col.width : 120))
									set_capture_anchor({start_w, h_resp.press_origin.x}, handle_id, ctx)
									delta := h_resp.pointer_position.x - h_resp.press_origin.x
									min_w := max(col.min_width > 0 ? col.min_width : 40, 40)
									next_w := max(start_w + delta, min_w)
									if next_w != config.column_widths[col_idx] {
										config.column_widths[col_idx] = next_w
										res.column_resized = true
										request_frame(ctx)
									}
								} else if h_resp.captured || h_resp.dragging {
									anchor := get_capture_anchor(handle_id, ctx)
									min_w := max(col.min_width > 0 ? col.min_width : 40, 40)
									next_w := max(anchor.x + (h_resp.pointer_position.x - anchor.y), min_w)
									if next_w != config.column_widths[col_idx] {
										config.column_widths[col_idx] = next_w
										res.column_resized = true
										request_frame(ctx)
									}
								}
								close_box(ctx)
							}
						} else if col_idx + 1 < len(config.columns) {
							open_box({width = fixed(1), height = grow(), border = div_border[:]}, nil, ctx)
							close_box(ctx)
						}
						close_box(ctx)
					}
				}
				close_box(ctx)
			}
			if vbar_w > 0 {
				open_box({width = fixed(vbar_w), height = grow(), color = palette.color_header}, nil, ctx)
				close_box(ctx)
			}
			close_box(ctx)
		}
	}

	need_hscroll := config.horizontal_scroll || (all_fixed && body_scroll.found && sum_min > body_scroll.viewport.x)
	row_keys := config.row_keys
	if selected != nil && count > 0 && len(row_keys) == 0 && len(config.source_rows) >= count {
		row_keys = make([]u64, count, scratch_allocator(&state.scratch))
		for source, index in config.source_rows[:count] {row_keys[index] = u64(source)}
	}
	body_cfg := Virtual_List_Config{
		pane = {
			box = {
				width  = grow(),
				height = grow(),
				color  = outer_cfg.color,
			},
			scroll            = {vertical = true, horizontal = need_hscroll},
			scroll_bar        = config.scroll_bar,
			scroll_bar_config = config.scroll_bar_config,
		},
		row_height          = config.row_height > 0 ? config.row_height : 26,
		row_offsets         = config.row_offsets,
		overscan            = config.overscan,
		load_more_threshold = config.load_more_threshold,
		multi_selection     = config.multi_selection,
		source_rows         = config.source_rows,
		row_keys            = row_keys,
		has_row_padding     = true,
		row_padding         = {},
		focus_id            = table_id,
	}
	list_res, ok := open_virtual_list(&scope.list, count, selected, body_cfg, "body", ctx)
	if !ok {
		close_box(ctx)
		return res, false
	}

	scope.opened = true
	scope.config = config
	scope.table_id = table_id
	scope.row_min_width = sum_min
	scope.has_fixed_only = all_fixed

	res.first = list_res.first
	res.last = list_res.last
	res.changed = list_res.changed
	res.activated = list_res.activated
	res.near_end = list_res.near_end
	res.focused = list_res.focused
	return res, true
}

close_table :: proc(scope: ^Table_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	close_virtual_list(&scope.list)
	close_box(scope.ctx)
}

@(deferred_in_out = table_row_end)
table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_table_row(scope, row, ink)
}

@(private)
table_row_end :: proc(scope: ^Table_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_table_row(scope)}
}

open_table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened {return false}
	return open_list_row(&scope.list, row, ink)
}

close_table_row :: proc(scope: ^Table_Scope) {
	if scope != nil {close_list_row(&scope.list)}
}

@(deferred_in_out = table_cell_end)
table_cell :: proc(scope: ^Table_Scope, col: int) -> bool {
	return open_table_cell(scope, col)
}

@(private)
table_cell_end :: proc(scope: ^Table_Scope, _: int, opened: bool) {
	if opened {close_table_cell(scope)}
}

open_table_cell :: proc(scope: ^Table_Scope, col: int) -> bool {
	if scope == nil || !scope.opened || col < 0 || col >= len(scope.config.columns) {return false}
	column := scope.config.columns[col]
	ovr := table_col_override(scope.config.column_widths, col)
	align := Alignment{x = .Start, y = .Center}
	switch column.alignment {
	case .Left:   align.x = .Start
	case .Center: align.x = .Center
	case .Right:  align.x = .End
	}
	return open_box({
		width            = table_col_sizing(column, ovr),
		height           = grow(),
		padding          = {left = 8, right = 8},
		layout_direction = .LeftToRight,
		alignment        = align,
		clip             = {horizontal = true},
	}, nil, scope.ctx)
}

close_table_cell :: proc(scope: ^Table_Scope) {
	if scope != nil {close_box(scope.ctx)}
}

// ----------------------------------------------------------------------------
// Composable Tree (built directly on virtual_list)
// ----------------------------------------------------------------------------

Tree_Node :: struct {
	parent:       int,
	has_children: bool,
}

Tree_Config :: struct {
	using box:         Box_Config,
	row_height:        f32,
	indent:            f32,
	overscan:          int,
	scroll_bar:        bool,
	scroll_bar_config: Scrollbar_Config,
}

DEFAULT_TREE :: Tree_Config{
	box = {
		width         = {mode = .Grow},
		height        = {mode = .Fixed, value = 220},
		corner_radius = RADIUS_LG,
	},
	row_height        = 28,
	indent            = 18,
	overscan          = 2,
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

@(private)
Tree_Visible_Row :: struct {
	node:  int,
	depth: int,
}

@(private)
Tree_View_Range :: struct {
	first, last: int,
}

Tree_Scope :: struct {
	opened:           bool,
	config:           Tree_Config,
	nodes:            []Tree_Node,
	expanded:         []bool,
	visible:          []Tree_Visible_Row,
	visible_selected: int,
	list:             Virtual_List_Scope,
	tree_id:          Element_ID,
	ctx:              ^Context,
}

Tree_Result :: struct {
	first, last:  int,
	changed:      bool,
	activated:    bool,
	toggled_node: int,
	focused:      bool,
}

tree_node_index :: proc(scope: ^Tree_Scope, visible_row: int) -> int {
	if scope == nil || visible_row < 0 || visible_row >= len(scope.visible) {return -1}
	return scope.visible[visible_row].node
}

tree_node_depth :: proc(scope: ^Tree_Scope, visible_row: int) -> int {
	if scope == nil || visible_row < 0 || visible_row >= len(scope.visible) {return 0}
	return scope.visible[visible_row].depth
}

@(private)
tree_flatten_visible :: proc(
	nodes: []Tree_Node,
	expanded: []bool,
	depths: []int,
	vis_flags: []bool,
	out: ^[dynamic]Tree_Visible_Row,
) {
	clear(out)
	for node, i in nodes {
		if node.parent < 0 {
			depths[i] = 0
			vis_flags[i] = true
		} else if node.parent < i {
			p := node.parent
			depths[i] = depths[p] + 1
			exp := p < len(expanded) && expanded[p]
			vis_flags[i] = vis_flags[p] && exp
		} else {
			depths[i] = 0
			vis_flags[i] = false
		}
		if vis_flags[i] {
			append(out, Tree_Visible_Row{node = i, depth = depths[i]})
		}
	}
}

@(private)
tree_find_visible_row :: proc(visible: []Tree_Visible_Row, node_idx: int) -> int {
	if node_idx < 0 {return -1}
	for entry, i in visible {
		if entry.node == node_idx {return i}
	}
	return -1
}

@(deferred_in_out = tree_end)
tree :: proc(
	scope: ^Tree_Scope,
	nodes: []Tree_Node,
	expanded: []bool,
	selected_node: ^int,
	config: Tree_Config = DEFAULT_TREE,
	id: ID = {},
	ctx: ^Context = nil,
) -> Tree_Result {
	res, _ := open_tree(scope, nodes, expanded, selected_node, config, id, ctx)
	return res
}

@(private)
tree_end :: proc(
	scope: ^Tree_Scope,
	_: []Tree_Node,
	_: []bool,
	_: ^int,
	_: Tree_Config,
	_: ID,
	_: ^Context,
	_: Tree_Result,
) {
	if scope != nil && scope.opened {
		close_tree(scope)
	}
}

open_tree :: proc(
	scope: ^Tree_Scope,
	nodes: []Tree_Node,
	expanded: []bool,
	selected_node: ^int,
	config: Tree_Config = DEFAULT_TREE,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Tree_Result, bool) {
	res := Tree_Result{toggled_node = -1}
	if scope == nil {return res, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return res, false}

	palette := widget_palette(ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	outer_cfg.corner_radius = default_radius(outer_cfg.corner_radius, WIDGET_RADIUS_LG)
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return res, false}
	tree_id := get_element_id({}, ctx)
	tree_resp := interact(tree_id, {}, ctx)
	if len(config.box.border) == 0 {
		border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, tree_resp)}}
		set_element_borders(state, state.layout.open, border[:])
	}

	scratch := scratch_allocator(&state.scratch)
	depths, _ := make([]int, len(nodes), scratch)
	vis_flags, _ := make([]bool, len(nodes), scratch)
	visible := make([dynamic]Tree_Visible_Row, 0, len(nodes), scratch)
	tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)

	body_id := resolve_element_id(state, Scoped_Element_Key{parent = tree_id, key = {name = "body"}})
	pane_id := body_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = body_id, key = {name = "pane"}}) : Element_ID{}
	pane_row_id := pane_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "row"}}) : Element_ID{}
	vp_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "viewport"}}) : Element_ID{}

	// Inspect chevron clicks from the previously rendered visible range (0-frame lag).
	prev_range, prev_created := element_state(Tree_View_Range, tree_id, ctx)
	if prev_range != nil && !prev_created && vp_id.id != 0 && len(nodes) > 0 {
		lo := max(prev_range.first, 0)
		hi := min(prev_range.last, len(visible))
		for row in lo ..< hi {
			row_id := resolve_element_id(state, Scoped_Element_Key{parent = vp_id, key = {name = "row", index = u64(row)}})
			if row_id.id == 0 {continue}
			row_resp := get_response(row_id, ctx)
			tog_resp := get_response(Scoped_Element_Key{parent = row_id, key = {name = "toggle"}}, ctx)
			double_clicked := row_resp.pressed && row_resp.press_count >= 2 && (row_resp.press_count % 2) == 0
			if tog_resp.pressed || double_clicked {
				node_idx := visible[row].node
				if node_idx >= 0 && node_idx < len(expanded) && nodes[node_idx].has_children {
					expanded[node_idx] = !expanded[node_idx]
					res.toggled_node = node_idx
					set_focus(tree_id, visible = false, ctx = ctx)
					tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
					request_frame(ctx)
				}
				break
			}
		}
	}

	sel_node := selected_node != nil ? selected_node^ : -1
	vis_sel := tree_find_visible_row(visible[:], sel_node)
	sel_changed_by_tree := false

	// Keyboard Left / Right handling on tree_id (expand/collapse + parent/first-child jump).
	if state.interaction.focus.id == tree_id && sel_node >= 0 && sel_node < len(nodes) {
		if key_pressed(.Right, tree_id, ctx = ctx) {
			if nodes[sel_node].has_children && sel_node < len(expanded) {
				if !expanded[sel_node] {
					expanded[sel_node] = true
					res.toggled_node = sel_node
					tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
					vis_sel = tree_find_visible_row(visible[:], sel_node)
					request_frame(ctx)
				} else if vis_sel >= 0 && vis_sel + 1 < len(visible) {
					next_node := visible[vis_sel + 1].node
					if nodes[next_node].parent == sel_node {
						vis_sel += 1
						sel_node = next_node
						sel_changed_by_tree = true
						request_frame(ctx)
					}
				}
			}
		} else if key_pressed(.Left, tree_id, ctx = ctx) {
			if nodes[sel_node].has_children && sel_node < len(expanded) && expanded[sel_node] {
				expanded[sel_node] = false
				res.toggled_node = sel_node
				tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
				vis_sel = tree_find_visible_row(visible[:], sel_node)
				request_frame(ctx)
			} else if nodes[sel_node].parent >= 0 {
				parent_node := nodes[sel_node].parent
				if parent_vis := tree_find_visible_row(visible[:], parent_node); parent_vis >= 0 {
					vis_sel = parent_vis
					sel_node = parent_node
					sel_changed_by_tree = true
					request_frame(ctx)
				}
			}
		}
	}

	row_h := config.row_height > 0 ? config.row_height : 26
	if sel_changed_by_tree && vp_id.id != 0 {
		top, h := virtual_row_span(vis_sel, len(visible), row_h)
		virtual_scroll_to_row(vp_id, top, h, .Nearest, ctx)
	}

	body_cfg := Virtual_List_Config{
		pane = {
			box = {
				width  = grow(),
				height = grow(),
				color  = outer_cfg.color,
			},
			scroll            = {vertical = true},
			scroll_bar        = config.scroll_bar,
			scroll_bar_config = config.scroll_bar_config,
		},
		row_height = row_h,
		overscan   = config.overscan,
		focus_id   = tree_id,
	}

	scope.visible_selected = vis_sel
	list_res, ok := open_virtual_list(&scope.list, len(visible), &scope.visible_selected, body_cfg, "body", ctx)
	if !ok {
		close_box(ctx)
		return res, false
	}

	if list_res.changed || sel_changed_by_tree {
		if scope.visible_selected >= 0 && scope.visible_selected < len(visible) && selected_node != nil {
			selected_node^ = visible[scope.visible_selected].node
		}
	}

	if prev_range != nil {
		prev_range.first = list_res.first
		prev_range.last = list_res.last
	}

	scope.opened = true
	scope.config = config
	scope.nodes = nodes
	scope.expanded = expanded
	scope.visible = visible[:]
	scope.tree_id = tree_id

	res.first = list_res.first
	res.last = list_res.last
	res.changed = list_res.changed || sel_changed_by_tree
	res.activated = list_res.activated
	res.focused = list_res.focused
	return res, true
}

close_tree :: proc(scope: ^Tree_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	close_virtual_list(&scope.list)
	close_box(scope.ctx)
}

@(deferred_in_out = tree_row_end)
tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_tree_row(scope, row, ink)
}

@(private)
tree_row_end :: proc(scope: ^Tree_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_tree_row(scope)}
}

open_tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened || row < 0 || row >= len(scope.visible) {return false}
	if !open_list_row(&scope.list, row, ink) {return false}
	ctx := scope.ctx
	palette := widget_palette(ctx)
	entry := scope.visible[row]
	node := scope.nodes[entry.node]
	indent := scope.config.indent > 0 ? scope.config.indent : 16

	if entry.depth > 0 {
		open_box({width = fixed(f32(entry.depth) * indent), height = fixed(1)}, nil, ctx)
		close_box(ctx)
	}

	toggle_size: f32 = 16
	if node.has_children {
		exp := entry.node < len(scope.expanded) && scope.expanded[entry.node]
		if open_box({width = fixed(toggle_size), height = fixed(toggle_size)}, "toggle", ctx) {
			t_id := get_element_id({}, ctx)
			t_resp := interact(t_id, {pointer_only = true, keep_focus = true}, ctx)
			if t_resp.hovered {set_cursor(.Pointer, ctx)}
			chev_color := t_resp.hovered ? palette.color_text_bright : (exp ? palette.color_accent : palette.color_text_secondary)
			draw_chevron(exp ? .Down : .Right, chev_color, 1.6, ctx)
			close_box(ctx)
		}
	} else {
		open_box({width = fixed(toggle_size), height = fixed(1)}, nil, ctx)
		close_box(ctx)
	}

	open_box({width = fixed(4), height = fixed(1)}, nil, ctx)
	close_box(ctx)
	return true
}

close_tree_row :: proc(scope: ^Tree_Scope) {
	if scope != nil {close_list_row(&scope.list)}
}

// Single-line text that adds an ellipsis and a full-label tooltip when needed.
truncated_text :: proc(
	content: string,
	config: Text_Config = {},
	tip_config: Tooltip_Config = DEFAULT_TOOLTIP,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	overflowed := false
	if open_box({width = grow(), clip = {horizontal = true}}, id, ctx) {
		box_id := get_element_id({}, ctx)
		_ = interact(box_id, {pointer_only = true, keep_focus = true}, ctx)
		tcfg := config
		tcfg.wrap_mode = .None
		index := add_text(content, tcfg, ctx, ellipsis = true)
		if box_bounds, ok := previous_bounds(box_id, ctx); ok && index != 0 {
			state := get_context_state(ctx)
			if state.layout.building.elements[index].rules.intrinsic.size[.X] > box_bounds.width {
				overflowed = true
				tooltip(box_id, content, tip_config, ctx = ctx)
			}
		}
		close_box(ctx)
	}
	return overflowed
}


// ============================================================================
// Extended Controls, Structure & App Chrome (Tier 1 - Tier 5)
// ============================================================================

// ----------------------------------------------------------------------------
// Icon Button
// ----------------------------------------------------------------------------

Icon_Button_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	variant:           Button_Variant,
	size:              f32,
	circular:          bool,
}

DEFAULT_ICON_BUTTON :: Icon_Button_Config{
	variant   = .Ghost,
	size      = 32,
	alignment = {x = .Center, y = .Center},
}

@(deferred_in_out = icon_button_content_end)
icon_button_content :: proc(config: Icon_Button_Config = DEFAULT_ICON_BUTTON, id: ID = {}, ctx: ^Context = nil) -> Button_Scope {
	return open_icon_button(config, id, ctx)
}

@(private)
icon_button_content_end :: proc(_: Icon_Button_Config, _: ID, ctx: ^Context, scope: Button_Scope) {
	close_button(scope, ctx)
}

open_icon_button :: proc(config: Icon_Button_Config = DEFAULT_ICON_BUTTON, id: ID = {}, ctx: ^Context = nil) -> Button_Scope {
	size := config.size > 0 ? config.size : 32
	bcfg := Button_Config{
		box         = config.box,
		interaction = config.interaction,
		colors      = config.colors,
		variant     = config.variant,
	}
	bcfg.width = fixed(size)
	bcfg.height = fixed(size)
	bcfg.padding = insets(0)
	bcfg.alignment = {x = .Center, y = .Center}
	bcfg.corner_radius = config.circular ? corners(size * 0.5) : default_radius(config.corner_radius, WIDGET_RADIUS_MD)
	return open_button(bcfg, id, ctx)
}

icon_button :: proc(
	draw_icon: proc(ink: RGBA, ctx: ^Context),
	config: Icon_Button_Config = DEFAULT_ICON_BUTTON,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	scope := icon_button_content(config, id, ctx)
	if !scope.opened {return false}
	if draw_icon != nil {draw_icon(scope.ink, ctx)}
	return scope.response.activated
}

// ----------------------------------------------------------------------------
// Chip (Selectable & Closable Filter / Tag Chip)
// ----------------------------------------------------------------------------

Chip_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	selected:          bool,
	closable:          bool,
	color_selected:    Color,
	font_size:         u16,
}

DEFAULT_CHIP :: Chip_Config{
	box = {
		height           = {mode = .Fixed, value = 28},
		padding          = {left = 10, right = 10, top = 2, bottom = 2},
		child_gap        = 6,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = RADIUS_PILL,
	},
	font_size = WIDGET_FONT_SIZE_SM,
}

Chip_Result :: struct {
	clicked: bool,
	closed:  bool,
}

chip :: proc(
	label: string,
	config: Chip_Config = DEFAULT_CHIP,
	id: ID = {},
	ctx: ^Context = nil,
) -> Chip_Result {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return {}}
	defer close_element(state)

	resp := interact(element, config.interaction, ctx)
	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_PILL)

	fill: Color = palette.color_surface
	border_col: Color = palette.color_border
	ink := palette.color_text
	if config.disabled {
		fill, border_col, ink = palette.color_sidebar, palette.color_line, palette.color_text_disabled
	} else if config.selected {
		fill = color_or(config.color_selected, palette.color_selected)
		border_col = resp.focused ? palette.color_focus_border : palette.color_selected_border
		ink = palette.color_text_bright
	} else if resp.held {
		fill, border_col, ink = palette.color_pressed, palette.color_menu_border, palette.color_text_bright
	} else if resp.hovered {
		fill, border_col, ink = palette.color_hovered, palette.color_border_hovered, palette.color_text_bright
	}
	if resp.focused && !config.disabled {border_col = palette.color_focus_border}
	if style.color == nil {style.color = fill}
	chip_border := [1]Border{{width = insets(resp.focused && !config.disabled ? 2 : 1), color = border_col}}
	if len(style.border) == 0 {style.border = chip_border[:]}
	if !configure_open_element(state, style) {return {}}

	res: Chip_Result
	if config.selected {
		if open_box({width = fixed(12), height = fixed(12)}, nil, ctx) {
			draw_checkmark(config.disabled ? palette.color_text_disabled : palette.color_accent, 1.8, ctx)
			close_box(ctx)
		}
	}
	if label != "" {
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = ink}, ctx)
	}
	if config.closable && !config.disabled {
		if open_box({width = fixed(16), height = fixed(16), corner_radius = corners(8)}, "close", ctx) {
			cid := get_element_id({}, ctx)
			cresp := interact(cid, {pointer_only = true, keep_focus = true}, ctx)
			if cresp.hovered {
				set_cursor(.Pointer, ctx)
				elem := &state.layout.building.elements[state.layout.open]
				elem.color = cresp.held ? palette.color_pressed : palette.color_hovered
			}
			draw_cross(cresp.hovered ? palette.color_text_bright : palette.color_text_secondary, 1.4, ctx)
			if cresp.activated {
				res.closed = true
				request_frame(ctx)
			}
			close_box(ctx)
		}
	}
	if !res.closed && resp.activated && !config.disabled {
		res.clicked = true
		request_frame(ctx)
	}
	apply_control_cursor(config.disabled, resp, ctx)
	return res
}

// ----------------------------------------------------------------------------
// Segmented Control (Compact Pill Selector)
// ----------------------------------------------------------------------------

Segmented_Control_Config :: struct {
	using box:      Box_Config,
	segment_height: f32,
	color_selected: Color,
	disabled:       bool,
	font_size:      u16,
}

DEFAULT_SEGMENTED_CONTROL :: Segmented_Control_Config{
	box = {
		padding          = {left = 3, right = 3, top = 3, bottom = 3},
		child_gap        = 2,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = RADIUS_PILL,
	},
	segment_height = 28,
	font_size      = WIDGET_FONT_SIZE_SM,
}

segmented_control :: proc(
	selected: ^int,
	labels: []string,
	config: Segmented_Control_Config = DEFAULT_SEGMENTED_CONTROL,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.color == nil {style.color = palette.color_recessed}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_PILL)
	tray_border := [2]Border{
		{width = insets(1), color = palette.color_border},
		{width = {top = 1}, color = GRUVBOX_INSET_TOP},
	}
	if len(style.border) == 0 {style.border = tray_border[:]}
	if !open_box(style, id, ctx) {return false}
	defer close_box(ctx)

	seg_id := get_element_id({}, ctx)
	_ = interact(seg_id, {disabled = config.disabled}, ctx)

	previous := selected^
	last := len(labels) - 1
	if !config.disabled {
		selected^ = clamp(previous, 0, last)
		if state.interaction.focus.id == seg_id {
			if key_pressed(.Left, seg_id, ctx = ctx) {
				selected^ = previous == 0 ? last : previous - 1
			} else if key_pressed(.Right, seg_id, ctx = ctx) {
				selected^ = previous == last ? 0 : previous + 1
			}
		}
	}

	seg_h := config.segment_height > 0 ? config.segment_height : 28
	seg_font := resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)
	for label, idx in labels {
		is_sel := selected^ == idx
		bcfg := DEFAULT_BUTTON
		bcfg.height = fixed(seg_h)
		bcfg.padding = {left = 12, right = 12}
		bcfg.corner_radius = corners(seg_h * 0.5)
		bcfg.disabled = config.disabled
		bcfg.keep_focus = true
		bcfg.pointer_only = true
		bcfg.font_size = seg_font
		if is_sel {
			bcfg.variant = .Primary
			if config.color_selected != nil {bcfg.color = config.color_selected}
		} else {
			bcfg.variant = .Ghost
		}
		if button(label, bcfg, Element_Key{name = "seg", index = u64(idx)}, ctx) && !config.disabled {
			selected^ = idx
		}
	}
	changed := selected^ != previous
	if changed {request_frame(ctx)}
	return changed
}

// ----------------------------------------------------------------------------
// Range Slider (Dual-Thumb Horizontal Range Control)
// ----------------------------------------------------------------------------

Range_Slider_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_track:       Color,
	color_fill:        Color,
	color_thumb:       Color,
	track_height:      f32,
	thumb_width:       f32,
}

DEFAULT_RANGE_SLIDER :: Range_Slider_Config{
	width        = {mode = .Grow},
	height       = {mode = .Fixed, value = 26},
	track_height = 6,
	thumb_width  = 16,
}

@(private)
Range_Slider_Drag :: struct {
	active_thumb: int, // 0 = low, 1 = high
}

range_slider :: proc(
	low, high: ^f32,
	value_min: f32 = 0,
	value_max: f32 = 1,
	value_step: f32 = 0,
	config: Range_Slider_Config = DEFAULT_RANGE_SLIDER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if low == nil || high == nil || !(value_max > value_min) {return false}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	inter := config.interaction
	inter.captures_touch_drag = true
	inter.touch_drag_axis = .Horizontal
	response := interact(element, inter, ctx)
	thumb_w := config.thumb_width > 0 ? config.thumb_width : 16
	track_h := config.track_height > 0 ? config.track_height : 6

	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	style.padding = {}
	if !configure_open_element(state, style) {return false}

	value_range := value_max - value_min
	lo := clamp(min(low^, high^), value_min, value_max)
	hi := clamp(max(low^, high^), value_min, value_max)
	bounds, has_bounds := previous_bounds(element, ctx)
	changed := false

	drag, _ := element_state(Range_Slider_Drag, element, ctx = ctx)
	if !config.disabled && has_bounds && (response.pressed || response.dragging) {
		travel := max(bounds.width - thumb_w * 2, 1)
		t := clamp((response.pointer_position.x - bounds.x - thumb_w) / travel, 0, 1)
		target_val := slider_snap(value_min + t * value_range, value_min, value_max, value_step)
		if response.pressed && drag != nil {
			drag.active_thumb = abs(target_val - lo) <= abs(target_val - hi) ? 0 : 1
		}
		active := drag != nil ? drag.active_thumb : 0
		if active == 0 {
			next_lo := min(target_val, hi)
			if next_lo != lo {lo = next_lo; changed = true}
		} else {
			next_hi := max(target_val, lo)
			if next_hi != hi {hi = next_hi; changed = true}
		}
		if changed {
			low^ = lo
			high^ = hi
			request_frame(ctx)
		}
	}

	f_lo := clamp((lo - value_min) / value_range, 0, 1)
	f_hi := clamp((hi - value_min) / value_range, 0, 1)
	track_color := color_or(config.color_track, palette.color_input)
	fill_color := color_or(config.color_fill, palette.color_accent)
	thumb_color := color_or(config.color_thumb, GRUVBOX_FG1)
	if config.disabled {
		track_color, fill_color, thumb_color = palette.color_sidebar, palette.color_line, palette.color_sidebar
	}
	track_r := corners(track_h * 0.5)
	thumb_r := corners(thumb_w * 0.5)
	thumb_border := [3]Border{
		{width = insets(1), color = response.focused ? palette.color_focus_border : GRUVBOX_BG2},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	track_border := [1]Border{{width = insets(1), color = palette.color_line}}

	usable := has_bounds ? max(bounds.width - thumb_w * 2, 0) : 0
	left_w := has_bounds ? fixed(f_lo * usable) : percent(f_lo * 0.8)
	mid_w := has_bounds ? fixed(max(f_hi - f_lo, 0) * usable) : percent(max(f_hi - f_lo, 0) * 0.8)
	{box({width = left_w, height = fixed(track_h), color = track_color, corner_radius = track_r, border = track_border[:]}, nil, ctx)}
	{box({width = fixed(thumb_w), height = fixed(thumb_w), color = thumb_color, corner_radius = thumb_r, border = thumb_border[:]}, nil, ctx)}
	{box({width = mid_w, height = fixed(track_h), color = fill_color, corner_radius = track_r}, nil, ctx)}
	{box({width = fixed(thumb_w), height = fixed(thumb_w), color = thumb_color, corner_radius = thumb_r, border = thumb_border[:]}, nil, ctx)}
	{box({width = grow(), height = fixed(track_h), color = track_color, corner_radius = track_r, border = track_border[:]}, nil, ctx)}

	apply_draggable_cursor(config.disabled, response, ctx)
	return changed
}

// ----------------------------------------------------------------------------
// Divider (Horizontal / Vertical Separator with Optional Label)
// ----------------------------------------------------------------------------

Divider_Orientation :: enum u8 {
	Horizontal,
	Vertical,
}

Divider_Config :: struct {
	orientation: Divider_Orientation,
	thickness:   f32,
	color:       Color,
	font_size:   u16,
}

DEFAULT_DIVIDER :: Divider_Config{
	orientation = .Horizontal,
	thickness   = 1,
	font_size   = WIDGET_FONT_SIZE_XS,
}

divider :: proc(label: string = "", config: Divider_Config = DEFAULT_DIVIDER, id: ID = {}, ctx: ^Context = nil) {
	palette := widget_palette(ctx)
	col := color_or(config.color, palette.color_border)
	thick := config.thickness > 0 ? config.thickness : 1
	if config.orientation == .Vertical {
		{box({width = fixed(thick), height = grow(), color = col}, id, ctx)}
		return
	}
	if label == "" {
		{box({width = grow(), height = fixed(thick), color = col}, id, ctx)}
		return
	}
	if open_box({
		width            = grow(),
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 10,
	}, id, ctx) {
		{box({width = grow(), height = fixed(thick), color = col}, nil, ctx)}
		text(label, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_XS), color = palette.color_text_secondary}, ctx)
		{box({width = grow(), height = fixed(thick), color = col}, nil, ctx)}
		close_box(ctx)
	}
}

// ----------------------------------------------------------------------------
// Card (Elevated Surface Container with Optional Header)
// ----------------------------------------------------------------------------

Card_Config :: struct {
	using box: Box_Config,
	title:     string,
	font_size: u16,
}

DEFAULT_CARD :: Card_Config{
	box = {
		width            = {mode = .Grow},
		padding          = {left = 16, right = 16, top = 14, bottom = 14},
		child_gap        = 12,
		layout_direction = .TopToBottom,
		corner_radius    = RADIUS_LG,
	},
	font_size = WIDGET_FONT_SIZE_MD,
}

@(deferred_in_out = card_end)
card :: proc(config: Card_Config = DEFAULT_CARD, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_card(config, id, ctx)
}

@(private)
card_end :: proc(_: Card_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_card(ctx)}
}

open_card :: proc(config: Card_Config = DEFAULT_CARD, id: ID = {}, ctx: ^Context = nil) -> bool {
	palette := widget_palette(ctx)
	style := config.box
	if style.color == nil {style.color = palette.color_menu}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_LG)
	card_borders := [3]Border{
		{width = insets(1), color = palette.color_border},
		{width = {top = 1}, color = GRUVBOX_BEVEL_TOP},
		{width = {bottom = 2}, color = GRUVBOX_BEVEL_BOT},
	}
	if len(style.border) == 0 {style.border = card_borders[:]}
	if !open_box(style, id, ctx) {return false}
	if config.title != "" {
		text(config.title, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_MD), color = palette.color_text_bright}, ctx)
	}
	return true
}

close_card :: proc(ctx: ^Context = nil) {
	close_box(ctx)
}

// ----------------------------------------------------------------------------
// Banner / Callout (Inline Status Alert)
// ----------------------------------------------------------------------------

Banner_Variant :: enum u8 {
	Info,
	Success,
	Warning,
	Danger,
}

Banner_Config :: struct {
	using box:    Box_Config,
	variant:      Banner_Variant,
	action_label: string,
	dismissible:  bool,
	font_size:    u16,
}

DEFAULT_BANNER :: Banner_Config{
	box = {
		width            = {mode = .Grow},
		padding          = {left = 14, right = 12, top = 10, bottom = 10},
		child_gap        = 10,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = RADIUS_LG,
	},
	variant   = .Info,
	font_size = WIDGET_FONT_SIZE_SM,
}

Banner_Result :: struct {
	action_clicked: bool,
	dismissed:      bool,
}

banner :: proc(message: string, config: Banner_Config = DEFAULT_BANNER, id: ID = {}, ctx: ^Context = nil) -> Banner_Result {
	palette := widget_palette(ctx)
	bg, stripe: RGBA
	switch config.variant {
	case .Info:
		bg, stripe = GRUVBOX_BLUE_BG, GRUVBOX_BLUE
	case .Success:
		bg, stripe = GRUVBOX_GREEN_TRACK, GRUVBOX_GREEN
	case .Warning:
		bg, stripe = GRUVBOX_YELLOW_BG, GRUVBOX_YELLOW
	case .Danger:
		bg, stripe = GRUVBOX_RED_BG, GRUVBOX_RED
	}
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	if style.color == nil {style.color = bg}
	style.corner_radius = default_radius(style.corner_radius, WIDGET_RADIUS_LG)
	banner_borders := [2]Border{
		{width = insets(1), color = palette.color_border},
		{width = {left = 3}, color = stripe},
	}
	if len(style.border) == 0 {style.border = banner_borders[:]}

	res: Banner_Result
	if !open_box(style, id, ctx) {return res}
	defer close_box(ctx)

	if open_box({width = grow()}, "msg", ctx) {
		text(message, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM), color = palette.color_text_bright}, ctx)
		close_box(ctx)
	}
	if config.action_label != "" {
		acfg := DEFAULT_BUTTON
		acfg.variant = .Tonal
		acfg.height = fixed(26)
		acfg.padding = {left = 10, right = 10}
		if button(config.action_label, acfg, "action", ctx) {res.action_clicked = true}
	}
	if config.dismissible {
		ccfg := DEFAULT_BUTTON
		ccfg.variant = .Ghost
		ccfg.width = fixed(24)
		ccfg.height = fixed(24)
		ccfg.padding = insets(0)
		if button("×", ccfg, "dismiss", ctx) {res.dismissed = true}
	}
	return res
}

// ----------------------------------------------------------------------------
// Breadcrumb Trail
// ----------------------------------------------------------------------------

Breadcrumb_Config :: struct {
	using box: Box_Config,
	separator: string,
	font_size: u16,
}

DEFAULT_BREADCRUMB :: Breadcrumb_Config{
	box = {
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 4,
	},
	separator = "/",
	font_size = WIDGET_FONT_SIZE_SM,
}

// Returns the clicked segment index, or -1 if none was clicked.
breadcrumb :: proc(items: []string, config: Breadcrumb_Config = DEFAULT_BREADCRUMB, id: ID = {}, ctx: ^Context = nil) -> int {
	if len(items) == 0 {return -1}
	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	if !open_box(style, id, ctx) {return -1}
	defer close_box(ctx)

	sep := config.separator != "" ? config.separator : "/"
	fsize := resolve_font_size(config.font_size, WIDGET_FONT_SIZE_SM)
	clicked := -1
	for item, idx in items {
		is_last := idx == len(items) - 1
		if is_last {
			text(item, {font_size = fsize, color = palette.color_text_bright}, ctx)
		} else {
			bcfg := DEFAULT_BUTTON
			bcfg.variant = .Ghost
			bcfg.height = fixed(24)
			bcfg.padding = {left = 6, right = 6}
			bcfg.font_size = fsize
			if button(item, bcfg, Element_Key{name = "crumb", index = u64(idx)}, ctx) {
				clicked = idx
			}
			text(sep, {font_size = fsize, color = palette.color_text_secondary}, ctx)
		}
	}
	return clicked
}

// ----------------------------------------------------------------------------
// Toolbar (Horizontal Action Bar)
// ----------------------------------------------------------------------------

Toolbar_Config :: struct {
	using box: Box_Config,
}

DEFAULT_TOOLBAR :: Toolbar_Config{
	box = {
		width            = {mode = .Grow},
		height           = {mode = .Fixed, value = 40},
		padding          = {left = 10, right = 10, top = 4, bottom = 4},
		child_gap        = 6,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	},
}

@(deferred_in_out = toolbar_end)
toolbar :: proc(config: Toolbar_Config = DEFAULT_TOOLBAR, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_toolbar(config, id, ctx)
}

@(private)
toolbar_end :: proc(_: Toolbar_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_toolbar(ctx)}
}

open_toolbar :: proc(config: Toolbar_Config = DEFAULT_TOOLBAR, id: ID = {}, ctx: ^Context = nil) -> bool {
	palette := widget_palette(ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.color == nil {style.color = palette.color_header}
	bar_border := [1]Border{{width = {bottom = 1}, color = palette.color_border}}
	if len(style.border) == 0 {style.border = bar_border[:]}
	return open_box(style, id, ctx)
}

close_toolbar :: proc(ctx: ^Context = nil) {
	close_box(ctx)
}

// ----------------------------------------------------------------------------
// Structured Dialog (Title Bar + Close Button over Modal)
// ----------------------------------------------------------------------------

Dialog_Config :: struct {
	using modal: Modal_Config,
	title:       string,
	show_close:  bool,
	font_size:   u16,
}

DEFAULT_DIALOG :: Dialog_Config{
	modal      = DEFAULT_MODAL,
	show_close = true,
	font_size  = WIDGET_FONT_SIZE_LG,
}

@(deferred_in_out = dialog_end)
dialog :: proc(open: ^bool, config: Dialog_Config = DEFAULT_DIALOG, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope {
	return open_dialog(open, config, id, ctx)
}

@(private)
dialog_end :: proc(_: ^bool, _: Dialog_Config, _: ID, ctx: ^Context, scope: Overlay_Scope) {
	close_dialog(scope, ctx)
}

open_dialog :: proc(open: ^bool, config: Dialog_Config = DEFAULT_DIALOG, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope {
	scope := open_modal(open, config.modal, id, ctx)
	if !scope.opened {return scope}
	palette := widget_palette(ctx)
	if config.title != "" || config.show_close {
		if open_box({
			width            = grow(),
			layout_direction = .LeftToRight,
			alignment        = {x = .Space_Between, y = .Center},
			child_gap        = 8,
		}, "dialog_header", ctx) {
			if config.title != "" {
				text(config.title, {font_size = resolve_font_size(config.font_size, WIDGET_FONT_SIZE_LG), color = palette.color_text_bright}, ctx)
			}
			if config.show_close {
				ccfg := DEFAULT_BUTTON
				ccfg.variant = .Ghost
				ccfg.width = fixed(26)
				ccfg.height = fixed(26)
				ccfg.padding = insets(0)
				if button("×", ccfg, "close", ctx) && open != nil {
					open^ = false
					request_frame(ctx)
				}
			}
			close_box(ctx)
		}
		divider("", DEFAULT_DIVIDER, "dialog_div", ctx)
	}
	return scope
}

close_dialog :: proc(scope: Overlay_Scope, ctx: ^Context = nil) {
	close_modal(scope, ctx)
}
