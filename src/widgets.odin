package sati

import "core:math"
import "core:fmt"
import "core:strconv"
import "core:strings"

// ============================================================================
// Gruvbox Dark Design System, Typography Scale & Shared Helpers
// ============================================================================

WIDGET_FONT_SIZE_XS :: 11
WIDGET_FONT_SIZE_SM :: 12
WIDGET_FONT_SIZE_MD :: 13
WIDGET_FONT_SIZE_LG :: 15

WIDGET_RADIUS_SM   :: 0
WIDGET_RADIUS_MD   :: 0
WIDGET_RADIUS_LG   :: 0
WIDGET_RADIUS_XL   :: 0
WIDGET_RADIUS_PILL :: 0

RADIUS_SM   :: Corner_Radius{WIDGET_RADIUS_SM, WIDGET_RADIUS_SM, WIDGET_RADIUS_SM, WIDGET_RADIUS_SM}
RADIUS_MD   :: Corner_Radius{WIDGET_RADIUS_MD, WIDGET_RADIUS_MD, WIDGET_RADIUS_MD, WIDGET_RADIUS_MD}
RADIUS_LG   :: Corner_Radius{WIDGET_RADIUS_LG, WIDGET_RADIUS_LG, WIDGET_RADIUS_LG, WIDGET_RADIUS_LG}
RADIUS_XL   :: Corner_Radius{WIDGET_RADIUS_XL, WIDGET_RADIUS_XL, WIDGET_RADIUS_XL, WIDGET_RADIUS_XL}
RADIUS_PILL :: Corner_Radius{WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL, WIDGET_RADIUS_PILL}

GRUVBOX_BG0_H       :: RGBA{0.113725, 0.125490, 0.129412, 1.0} // #1d2021 - deep recessed well
GRUVBOX_BG0         :: RGBA{0.156863, 0.156863, 0.156863, 1.0} // #282828 - base dark canvas
GRUVBOX_BG0_S       :: RGBA{0.196078, 0.188235, 0.184314, 1.0} // #32302f - elevated panel / header
GRUVBOX_BG1         :: RGBA{0.235294, 0.219608, 0.211765, 1.0} // #3c3836 - control surface
GRUVBOX_BG2         :: RGBA{0.313725, 0.286275, 0.270588, 1.0} // #504945 - hover surface / border
GRUVBOX_BG3         :: RGBA{0.400000, 0.360784, 0.329412, 1.0} // #665c54 - menu border / bevel highlight
GRUVBOX_BG4         :: RGBA{0.486275, 0.435294, 0.392157, 1.0} // #7c6f64 - hovered border / knob off

GRUVBOX_FG0         :: RGBA{0.984314, 0.945098, 0.780392, 1.0} // #fbf1c7 - bright cream ink
GRUVBOX_FG1         :: RGBA{0.921569, 0.858824, 0.698039, 1.0} // #ebdbb2 - primary ink
GRUVBOX_FG2         :: RGBA{0.835294, 0.768627, 0.631373, 1.0} // #d5c4a1 - subtle bright ink
GRUVBOX_FG3         :: RGBA{0.741176, 0.682353, 0.576471, 1.0} // #bdae93 - secondary ink
GRUVBOX_GRAY        :: RGBA{0.572549, 0.513725, 0.454902, 1.0} // #928374 - muted / placeholder

GRUVBOX_RED         :: RGBA{0.984314, 0.286275, 0.203922, 1.0} // #fb4934 - danger / invalid
GRUVBOX_RED_DIM     :: RGBA{0.800000, 0.141176, 0.113725, 1.0} // #cc241d - danger depth lip
GRUVBOX_RED_BG      :: RGBA{0.235294, 0.133333, 0.125490, 1.0} // #3c2220 - danger tint surface
GRUVBOX_GREEN       :: RGBA{0.721569, 0.733333, 0.149020, 1.0} // #b8bb26 - active toggle / positive
GRUVBOX_GREEN_DIM   :: RGBA{0.596078, 0.592157, 0.101961, 1.0} // #98971a - green depth lip
GRUVBOX_GREEN_TRACK :: RGBA{0.196078, 0.227451, 0.137255, 1.0} // #323a23 - recessed green groove
GRUVBOX_YELLOW      :: RGBA{0.980392, 0.741176, 0.184314, 1.0} // #fabd2f - focus ring / warning
GRUVBOX_YELLOW_DIM  :: RGBA{0.843137, 0.600000, 0.129412, 1.0} // #d79921 - warning depth lip
GRUVBOX_YELLOW_BG   :: RGBA{0.239216, 0.203922, 0.129412, 1.0} // #3d3421 - warning tint surface
GRUVBOX_BLUE        :: RGBA{0.513725, 0.647059, 0.596078, 1.0} // #83a598 - info accent
GRUVBOX_BLUE_BG     :: RGBA{0.149020, 0.200000, 0.196078, 1.0} // #263332 - info tint surface
GRUVBOX_PURPLE      :: RGBA{0.827451, 0.525490, 0.607843, 1.0} // #d3869b - secondary accent
GRUVBOX_AQUA        :: RGBA{0.556863, 0.752941, 0.486275, 1.0} // #8ec07c - soft highlight
GRUVBOX_ORANGE      :: RGBA{0.996078, 0.501961, 0.098039, 1.0} // #fe8019 - signature Gruvbox accent
GRUVBOX_ORANGE_DIM  :: RGBA{0.839216, 0.364706, 0.054902, 1.0} // #d65d0e - orange depth lip

GRUVBOX_SELECTED_BG :: RGBA{0.278431, 0.235294, 0.188235, 1.0} // #473c30 - warm amber selection
GRUVBOX_BEVEL_TOP   :: RGBA{0.984000, 0.945000, 0.780000, 0.10} // warm top-edge keycap sheen
GRUVBOX_BEVEL_BOT   :: RGBA{0.075000, 0.082000, 0.086000, 0.65} // grounded bottom depth lip
GRUVBOX_INSET_TOP   :: RGBA{0.060000, 0.065000, 0.070000, 0.55} // top shadow inside recessed wells
GRUVBOX_BACKDROP    :: RGBA{0.075000, 0.082000, 0.086000, 0.68} // warm dark modal scrim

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
	color_primary            = {0.270588, 0.294118, 0.207843, 1.0},
	color_primary_hovered    = {0.325490, 0.360784, 0.235294, 1.0},
	color_primary_pressed    = {0.200000, 0.227451, 0.152941, 1.0},
	color_accent_border      = GRUVBOX_ORANGE_DIM,
	color_accent_text        = GRUVBOX_FG0,
	color_selection_inactive = GRUVBOX_BG1,
	color_text_selection     = GRUVBOX_SELECTED_BG,
	color_danger             = GRUVBOX_RED,
	color_danger_fill        = GRUVBOX_RED_BG,
	color_danger_hovered     = GRUVBOX_RED,
	color_danger_pressed     = GRUVBOX_RED_DIM,
	color_folder             = GRUVBOX_YELLOW,
	color_success            = GRUVBOX_GREEN,
	color_success_fill       = GRUVBOX_GREEN_TRACK,
	color_warning            = GRUVBOX_YELLOW,
	color_warning_fill       = GRUVBOX_YELLOW_BG,
	color_info               = GRUVBOX_BLUE,
	color_info_fill          = GRUVBOX_BLUE_BG,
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
mix_color :: proc(a, b: RGBA, t: f32) -> RGBA {
	return {a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t}
}

@(private)
resolve_widget_radius :: proc(r: Corner_Radius, ws: Resolved_Widget_Style) -> Corner_Radius {
	return r != {} ? r : corners(ws.corner_radius)
}

@(private)
resolve_widget_font_size :: proc(size, default_size: u16, ws: Resolved_Widget_Style) -> u16 {
	if size != default_size && size > 0 {return size}
	if ws.has_font_size && ws.font_size > 0 {return ws.font_size}
	return size > 0 ? size : default_size
}

@(private)
resolve_widget_text_color :: proc(ws: Resolved_Widget_Style, fallback: RGBA, disabled: bool) -> RGBA {
	if !disabled {
		if tc, ok := ws.text_color.(RGBA); ok {return tc}
	}
	return fallback
}

@(private)
apply_widget_box_defaults :: proc(
	style: ^Box_Config,
	default_box: Box_Config,
	ws: Resolved_Widget_Style,
	allow_grow_width := false,
) {
	if style.width == default_box.width && ws.has_width && ws.width > 0 {
		if default_box.width.mode != .Grow || allow_grow_width {
			style.width = fixed(ws.width)
		}
	}
	if style.height == default_box.height && ws.has_height && ws.height > 0 {
		if default_box.height.mode != .Grow {
			style.height = fixed(ws.height)
		}
	}
	if style.padding == default_box.padding && ws.has_padding {
		style.padding = ws.padding
	}
	style.corner_radius = resolve_widget_radius(style.corner_radius, ws)
	if style.color == nil && ws.bg_color != nil {
		style.color = ws.bg_color
	}
}

@(private)
resolve_widget_border :: proc(
	ws: Resolved_Widget_Style,
	fallback_color: Color,
	focused, disabled: bool,
	default_enabled := true,
) -> (border: Border, enabled: bool) {
	en := ws.has_border_enabled ? ws.border_enabled : default_enabled
	if !default_enabled && focused && !disabled && !ws.has_border_enabled && ws.border_width > 0 {
		en = true
	}
	if !en || ws.border_width <= 0 {return {}, false}
	w := (focused && !disabled && !ws.has_border_width) ? max(ws.border_width, 2) : ws.border_width
	col := ws.border_color != nil ? ws.border_color : fallback_color
	return {width = insets(w), color = col}, true
}

@(private)
resolve_part_border :: proc(
	part: Resolved_Widget_Part_Style,
	fallback_color: Color,
	disabled: bool,
	default_enabled := false,
) -> (border: Border, enabled: bool) {
	if disabled {return {}, false}
	en := part.has_border_enabled ? part.border_enabled : default_enabled
	if !en || part.border_width <= 0 {return {}, false}
	col := part.border_color != nil ? part.border_color : fallback_color
	return {width = insets(part.border_width), color = col}, true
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
	_ = frame_set_element_borders(&state.layout.building, &state.layout.building.elements[elem_idx], borders)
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
	opened:    bool,
	response:  Response,
	ink:       RGBA,
	font_size: u16,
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
	return open_button_with_kind(config, .Button, id, ctx)
}

@(private)
open_button_with_kind :: proc(config: Button_Config, kind: Widget_Kind, id: ID, ctx: ^Context) -> Button_Scope {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return {}}
	interaction := config.interaction
	interaction.release_on_pointer_exit = true
	response := interact(element, interaction, ctx)
	palette := widget_palette(ctx)
	ws := resolve_widget_style(kind, ctx)
	cfg := config
	if cfg.color == nil && ws.bg_color != nil && cfg.variant == .Default {
		cfg.color = ws.bg_color
	}
	style, foreground, border_color := resolve_button_style(cfg, palette, response)
	def_button := DEFAULT_BUTTON
	apply_widget_box_defaults(&style, def_button.box, ws)
	foreground = resolve_widget_text_color(ws, foreground, cfg.disabled)
	is_ghost_idle := cfg.variant == .Ghost && !response.hovered && !response.held && !response.focused
	if style.border == {} && !is_ghost_idle {
		if b, ok := resolve_widget_border(ws, border_color, response.focused, cfg.disabled); ok {
			style.border = b
		}
	}
	if !configure_open_box(state, style) {
		close_element(state)
		return {}
	}
	apply_control_cursor(cfg.disabled, response, ctx)
	return {opened = true, response = response, ink = foreground, font_size = resolve_widget_font_size(config.font_size, DEFAULT_BUTTON.font_size, ws)}
}

close_button :: proc(scope: Button_Scope, ctx: ^Context = nil) {
	if scope.opened {close_element(get_context_state(ctx))}
}

button :: proc(label: string, config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> bool {
	scope := button_content(config, id, ctx)
	if !scope.opened {return false}
	st: Semantics_State
	if config.disabled {st += {.Disabled}}
	semantics({role = .Button, label = label, state = st}, {}, ctx)
	if label != "" {text(label, {color = scope.ink, font_size = scope.font_size}, ctx)}
	return scope.response.activated
}

@(private)
apply_control_cursor :: proc(disabled: bool, response: Response, ctx: ^Context) {
}

@(private)
apply_draggable_cursor :: proc(disabled: bool, response: Response, ctx: ^Context) {
	// Keep the default pointer cursor during drags (no open/closed grab hand cursor).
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
		fill, border, label = mix_color(theme.color_surface, theme.color_text_bright, 0.10), theme.color_border_hovered, theme.color_text_bright
		if hovered {fill = mix_color(theme.color_hovered, theme.color_text_bright, 0.14)}
		if held {fill, border = theme.color_pressed, theme.color_menu_border}
		return
	case .Tonal:
		fill, border, label = theme.color_selected, theme.color_selected_border, theme.color_text_bright
		if hovered {fill, border = mix_color(theme.color_selected, theme.color_text_bright, 0.08), theme.color_border_hovered}
		if held {fill, border = theme.color_pressed, theme.color_menu_border}
		return
	case .Ghost:
		fill, border, label = {}, {}, theme.color_text
		if hovered {fill, border, label = theme.color_hovered, theme.color_border, theme.color_text_bright}
		if held {fill, border, label = theme.color_pressed, theme.color_menu_border, theme.color_text_bright}
		return
	case .Danger:
		fill, label = theme.color_danger, theme.color_recessed
		if hovered {fill = mix_color(theme.color_danger, theme.color_text_bright, 0.18)}
		if held {fill = mix_color(theme.color_danger, theme.color_recessed, 0.25)}
		border = theme.color_danger_border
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
	ws := resolve_widget_style(.Checkbox, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.padding == DEFAULT_CHECKBOX.padding && ws.has_padding {style.padding = ws.padding}
	if !configure_open_box(state, style) {return false}

	changed := false
	if value != nil && response.activated && !config.disabled {
		value^ = !value^
		changed = true
		request_frame(ctx)
	}

	palette := widget_palette(ctx)
	box_size := config.box_size > 0 && config.box_size != DEFAULT_CHECKBOX.box_size ? config.box_size : (ws.thumb.has_width && ws.thumb.width > 0 ? ws.thumb.width : (ws.has_height && ws.height > 0 ? ws.height : (ws.has_width && ws.width > 0 ? ws.width : DEFAULT_CHECKBOX.box_size)))
	checked := value != nil && value^
	cb_st: Semantics_State
	if config.disabled {cb_st += {.Disabled}}
	if checked {cb_st += {.Checked}}
	semantics({role = .Checkbox, label = label, state = cb_st}, element, ctx)
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	checked_rim: Color = response.focused ? border_color : palette.color_accent_border
	unchecked_bg: Color = ws.thumb.bg_color != nil ? ws.thumb.bg_color : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))
	track_color: Color = config.disabled ? Color(palette.color_sidebar) : unchecked_bg
	box_fill: Color = track_color
	rim_color: Color = border_color
	if checked && !config.disabled {
		checked_fill := ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent)
		box_fill = color_or(config.color_checked, RGBA{})
		if config.color_checked == nil {box_fill = checked_fill}
		rim_color = checked_rim
	}
	box_borders: [1]Border
	active_borders: []Border
	if ws.thumb.has_border_enabled || ws.thumb.has_border_width || ws.thumb.border_color != nil {
		if b, ok := resolve_part_border(ws.thumb, rim_color, config.disabled, default_enabled = true); ok {
			box_borders[0] = b
			active_borders = box_borders[:]
		}
	} else if b, ok := resolve_widget_border(ws, rim_color, response.focused, config.disabled); ok {
		box_borders[0] = b
		active_borders = box_borders[:]
	}
	box_radius := ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : resolve_widget_radius(config.corner_radius, ws)

	{
		box({
			width         = fixed(box_size),
			height        = fixed(box_size),
			corner_radius = box_radius,
			color         = box_fill,
			border        = len(active_borders) > 0 ? active_borders[0] : {},
		}, nil, ctx)
		if checked {
			mark_color: Color = config.disabled ? Color(palette.color_text_disabled) : (ws.fill.text_color != nil ? ws.fill.text_color : Color(palette.color_recessed))
			draw_checkmark(mark_color, 2.2, ctx)
		}
	}

	if label != "" {
		ink := resolve_widget_text_color(ws, control_label_color(palette, config.disabled, response.hovered), config.disabled)
		text(label, {color = ink, font_size = resolve_widget_font_size(config.font_size, DEFAULT_CHECKBOX.font_size, ws)}, ctx)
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
	ws := resolve_widget_style(.Checkbox, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.padding == DEFAULT_CHECKBOX.padding && ws.has_padding {style.padding = ws.padding}
	if !configure_open_box(state, style) {return false}

	changed := false
	if check_state != nil && response.activated && !config.disabled {
		switch check_state^ {
		case .Unchecked:     check_state^ = .Indeterminate
		case .Indeterminate: check_state^ = .Checked
		case .Checked:       check_state^ = .Unchecked
		}
		changed = true
		request_frame(ctx)
	}

	palette := widget_palette(ctx)
	box_size := config.box_size > 0 && config.box_size != DEFAULT_CHECKBOX.box_size ? config.box_size : (ws.has_height && ws.height > 0 ? ws.height : (ws.has_width && ws.width > 0 ? ws.width : DEFAULT_CHECKBOX.box_size))
	cur := check_state != nil ? check_state^ : .Unchecked
	active := cur != .Unchecked
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	checked_rim: Color = response.focused ? border_color : palette.color_accent_border
	box_fill: Color = config.disabled ? Color(palette.color_sidebar) : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))
	rim_color: Color = border_color
	if active && !config.disabled {
		box_fill = color_or(config.color_checked, palette.color_accent)
		rim_color = checked_rim
	}
	active_border: Border
	if b, ok := resolve_widget_border(ws, rim_color, response.focused, config.disabled); ok {
		active_border = b
	}
	if true {
		box({
			width         = fixed(box_size),
			height        = fixed(box_size),
			corner_radius = resolve_widget_radius(config.corner_radius, ws),
			color         = box_fill,
			border        = active_border,
		}, nil, ctx)
		mark_color: Color = config.disabled ? palette.color_text_disabled : palette.color_recessed
		if cur == .Checked {
			draw_checkmark(mark_color, 2.2, ctx)
		} else if cur == .Indeterminate {
			draw_line({0.24, 0.5}, {0.76, 0.5}, mark_color, 2.2, false, .Normalized, ctx)
		}
	}

	if label != "" {
		ink := resolve_widget_text_color(ws, control_label_color(palette, config.disabled, response.hovered), config.disabled)
		text(label, {color = ink, font_size = resolve_widget_font_size(config.font_size, DEFAULT_CHECKBOX.font_size, ws)}, ctx)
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
	ws := resolve_widget_style(.Toggle, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	if style.padding == DEFAULT_TOGGLE.padding && ws.has_padding {style.padding = ws.padding}
	if !configure_open_box(state, style) {return false}

	tog_st: Semantics_State
	if config.disabled {tog_st += {.Disabled}}
	if value != nil && value^ {tog_st += {.Checked}}
	semantics({role = .Switch, label = label, state = tog_st}, element, ctx)

	palette := widget_palette(ctx)
	track_w := config.track_width > 0 && config.track_width != DEFAULT_TOGGLE.track_width ? config.track_width : (ws.has_width && ws.width > 0 ? ws.width : DEFAULT_TOGGLE.track_width)
	track_h := config.track_height > 0 && config.track_height != DEFAULT_TOGGLE.track_height ? config.track_height : (ws.has_height && ws.height > 0 ? ws.height : DEFAULT_TOGGLE.track_height)
	pad: f32 = track_h >= 22 ? 3 : 2
	default_thumb := max(track_h - 2 * pad, 4)
	thumb_w_base := ws.thumb.has_width && ws.thumb.width > 0 ? min(ws.thumb.width, max(track_w - 2 * pad, 4)) : default_thumb
	thumb_h := ws.thumb.has_height && ws.thumb.height > 0 ? min(ws.thumb.height, max(track_h - 2, 4)) : default_thumb
	travel := max(track_w - 2 * pad - thumb_w_base, 0)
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

	track_fill: Color = ws.bg_color != nil ? ws.bg_color : Color(palette.color_border)
	if config.disabled {
		track_fill = palette.color_sidebar
	} else if checked {
		if config.color_checked != nil {
			track_fill = config.color_checked
		} else if ws.fill.bg_color != nil {
			track_fill = ws.fill.bg_color
		} else {
			track_fill = palette.color_success
		}
	}

	thumb_fill: Color
	if config.disabled {
		thumb_fill = palette.color_text_disabled
	} else if config.color_thumb != nil {
		thumb_fill = config.color_thumb
	} else if response.hovered && ws.thumb.hovered_color != nil {
		thumb_fill = ws.thumb.hovered_color
	} else if ws.thumb.bg_color != nil {
		thumb_fill = ws.thumb.bg_color
	} else {
		thumb_fill = response.hovered ? palette.color_text_bright : palette.color_text
	}

	track_border := config.border
	if track_border == {} {
		track_border_col := (checked && !config.disabled && !response.focused && ws.fill.border_color != nil) ? ws.fill.border_color : border_color
		if b, ok := resolve_widget_border(ws, track_border_col, response.focused, config.disabled, default_enabled = false); ok {
			track_border = b
		}
	}
	toggle_radius := resolve_widget_radius(config.corner_radius, ws)
	thumb_radius := ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : toggle_radius
	thumb_border: Border
	if b, ok := resolve_part_border(ws.thumb, palette.color_border, config.disabled); ok {
		thumb_border = b
	}

	{
		box({
			width            = fixed(track_w),
			height           = fixed(track_h),
			padding          = insets(pad),
			alignment        = {y = .Center},
			layout_direction = .LeftToRight,
			corner_radius    = toggle_radius,
			color            = track_fill,
			border           = track_border,
		}, track_id, ctx)
		thumb_w := grabbed && !reduced ? min(thumb_w_base + 4, track_w - 2 * pad) : thumb_w_base
		{box({width = fixed(fraction * max(track_w - 2 * pad - thumb_w, 0))}, nil, ctx)}
		{box({
			width         = fixed(thumb_w),
			height        = fixed(thumb_h),
			corner_radius = thumb_radius,
			color         = thumb_fill,
			border        = thumb_border,
		}, nil, ctx)}
	}

	if label != "" {
		ink := resolve_widget_text_color(ws, control_label_color(palette, config.disabled, response.hovered), config.disabled)
		text(label, {color = ink, font_size = resolve_widget_font_size(config.font_size, DEFAULT_TOGGLE.font_size, ws)}, ctx)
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
	if sem_val, has_sem_val := semantics_action_value(element, ctx); has_sem_val && !config.disabled {
		value^ = clamp(sem_val, value_min, value_max)
	}
	sl_st: Semantics_State
	if config.disabled {sl_st += {.Disabled}}
	semantics({
		role          = .Slider,
		state         = sl_st,
		numeric_value = value^,
		min_value     = value_min,
		max_value     = value_max,
	}, element, ctx)
	palette := widget_palette(ctx)
	ws := resolve_widget_style(.Slider, ctx)
	thumb_width := config.thumb_width > 0 && config.thumb_width != DEFAULT_SLIDER.thumb_width ? config.thumb_width : (ws.thumb.has_width && ws.thumb.width > 0 ? ws.thumb.width : DEFAULT_SLIDER.thumb_width)
	thumb_height := ws.thumb.has_height && ws.thumb.height > 0 ? ws.thumb.height : thumb_width
	track_height := config.track_height > 0 && config.track_height != DEFAULT_SLIDER.track_height ? config.track_height : (ws.fill.has_height && ws.fill.height > 0 ? ws.fill.height : DEFAULT_SLIDER.track_height)
	style := config.box
	if config.orientation == .Horizontal {
		if style.width == DEFAULT_SLIDER.width && ws.has_width && ws.width > 0 {style.width = fixed(ws.width)}
		if style.height == DEFAULT_SLIDER.height && ws.has_height && ws.height > 0 {style.height = fixed(ws.height)}
	}
	style.layout_direction = config.orientation == .Vertical ? .TopToBottom : .LeftToRight
	style.alignment = config.orientation == .Vertical ? Alignment{x = .Center} : Alignment{y = .Center}
	style.padding = ws.has_padding ? ws.padding : Insets{}
	if response.focused && style.border == {} {
		if b, ok := resolve_widget_border(ws, color_or(config.color_focus_border, palette.color_focus_border), true, config.disabled, default_enabled = false); ok {
			style.border = b
			style.corner_radius = resolve_widget_radius(style.corner_radius, ws)
		}
	}
	if !configure_open_box(state, style) {return false}

	value_range := value_max - value_min
	current := clamp(value^, value_min, value_max)
	fraction := (current - value_min) / value_range
	bounds, has_bounds := previous_bounds(element, ctx)
	changed := false

	if !config.disabled && has_bounds && (response.pressed || response.dragging) {
		if response.captured && response.dragging && state.captured_move_followup == .Pending {
			state.captured_move_followup = .Settled
		}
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
	track_color := config.color_track != nil ? config.color_track : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))
	fill_color: Color = ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent)
	if config.color_fill != nil {fill_color = config.color_fill}
	thumb_color: Color = ws.thumb.bg_color != nil ? ws.thumb.bg_color : Color(palette.color_text)
	if config.color_thumb != nil {thumb_color = config.color_thumb}
	if config.disabled {
		track_color = palette.color_sidebar
		fill_color = palette.color_line
		thumb_color = palette.color_sidebar
	} else if config.color_thumb == nil {
		if (response.held || response.dragging) && ws.thumb.pressed_color != nil {
			thumb_color = ws.thumb.pressed_color
		} else if (response.hovered || response.held || response.dragging) {
			thumb_color = ws.thumb.hovered_color != nil ? ws.thumb.hovered_color : Color(palette.color_text_bright)
		}
	}
	track_border_arr: [1]Border
	track_border_slice: []Border
	if b, ok := resolve_widget_border(ws, palette.color_line, false, config.disabled, default_enabled = false); ok {
		track_border_arr[0] = b
		track_border_slice = track_border_arr[:]
	}
	thumb_border_arr: [1]Border
	thumb_border_slice: []Border
	if b, ok := resolve_part_border(ws.thumb, palette.color_border, config.disabled); ok {
		thumb_border_arr[0] = b
		thumb_border_slice = thumb_border_arr[:]
	}
	track_r := ws.fill.has_corner_radius ? corners(ws.fill.corner_radius) : resolve_widget_radius(config.corner_radius, ws)
	thumb_r := ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : resolve_widget_radius(config.corner_radius, ws)

	has_track_border := len(track_border_slice) > 0
	has_thumb_border := len(thumb_border_slice) > 0
	draw_custom(paint_slider, Slider_Paint_Data{
		vertical         = config.orientation == .Vertical,
		fraction         = fraction,
		track_height     = track_height,
		thumb_width      = thumb_width,
		thumb_height     = thumb_height,
		track_color      = track_color,
		fill_color       = fill_color,
		thumb_color      = thumb_color,
		track_r          = track_r,
		thumb_r          = thumb_r,
		has_track_border = has_track_border,
		track_border     = has_track_border ? track_border_arr[0] : {},
		has_thumb_border = has_thumb_border,
		thumb_border     = has_thumb_border ? thumb_border_arr[0] : {},
	}, .Background, ctx)
	apply_draggable_cursor(config.disabled, response, ctx)
	return changed
}

@(private)
Slider_Paint_Data :: struct {
	vertical:         bool,
	fraction:         f32,
	track_height:     f32,
	thumb_width:      f32,
	thumb_height:     f32,
	track_color:      Color,
	fill_color:       Color,
	thumb_color:      Color,
	track_r:          Corner_Radius,
	thumb_r:          Corner_Radius,
	has_track_border: bool,
	track_border:     Border,
	has_thumb_border: bool,
	thumb_border:     Border,
}

@(private)
paint_slider :: proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr) {
	d := cast(^Slider_Paint_Data)data
	if d.vertical {
		thumb_h := min(d.thumb_height, bounds.height)
		travel := max(bounds.height - thumb_h, 0)
		top_h := (1 - d.fraction) * travel
		bottom_h := d.fraction * travel
		track_x := (bounds.width - d.track_height) * 0.5
		thumb_x := (bounds.width - d.thumb_width) * 0.5
		if top_h > 0 {
			r := Bounds{track_x, 0, d.track_height, top_h}
			canvas_rect(canvas, r, d.track_color, d.track_r)
			if d.has_track_border {canvas_border(canvas, r, d.track_r, d.track_border)}
		}
		if thumb_h > 0 && d.thumb_width > 0 {
			r := Bounds{thumb_x, top_h, d.thumb_width, thumb_h}
			canvas_rect(canvas, r, d.thumb_color, d.thumb_r)
			if d.has_thumb_border {canvas_border(canvas, r, d.thumb_r, d.thumb_border)}
		}
		if bottom_h > 0 {
			canvas_rect(canvas, {track_x, top_h + thumb_h, d.track_height, bottom_h}, d.fill_color, d.track_r)
		}
	} else {
		thumb_w := min(d.thumb_width, bounds.width)
		travel := max(bounds.width - thumb_w, 0)
		left_w := d.fraction * travel
		right_w := max(bounds.width - left_w - thumb_w, 0)
		track_y := (bounds.height - d.track_height) * 0.5
		thumb_y := (bounds.height - d.thumb_height) * 0.5
		if left_w > 0 {
			canvas_rect(canvas, {0, track_y, left_w, d.track_height}, d.fill_color, d.track_r)
		}
		if thumb_w > 0 && d.thumb_height > 0 {
			r := Bounds{left_w, thumb_y, thumb_w, d.thumb_height}
			canvas_rect(canvas, r, d.thumb_color, d.thumb_r)
			if d.has_thumb_border {canvas_border(canvas, r, d.thumb_r, d.thumb_border)}
		}
		if right_w > 0 {
			r := Bounds{left_w + thumb_w, track_y, right_w, d.track_height}
			canvas_rect(canvas, r, d.track_color, d.track_r)
			if d.has_track_border {canvas_border(canvas, r, d.track_r, d.track_border)}
		}
	}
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
	thumb_radius = 0,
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
	offset_current := clamp(info.offset[axis_idx], 0, offset_max)

	palette := widget_palette(ctx)
	ws := resolve_widget_style(.Scrollbar, ctx)
	if config.thickness == DEFAULT_SCROLLBAR.thickness {
		if axis == .Vertical   && ws.has_width  && ws.width  > 0 {thickness = ws.width}
		if axis == .Horizontal && ws.has_height && ws.height > 0 {thickness = ws.height}
	}
	track_box := config.box
	track_box.padding = {}
	if axis == .Vertical {
		track_box.layout_direction = .TopToBottom
		if track_box.width.mode   == .Fit {track_box.width  = fixed(thickness)}
		if track_box.height.mode  == .Fit {track_box.height = grow()}
	} else {
		track_box.layout_direction = .LeftToRight
		if track_box.width.mode   == .Fit {track_box.width  = grow()}
		if track_box.height.mode  == .Fit {track_box.height = fixed(thickness)}
	}
	if config.color_track != nil {track_box.color = config.color_track}
	// Keep scrollbar tracks matching scroll area background (transparent by default) and borderless unless caller explicitly supplies one.
	if !configure_open_box(state, track_box) {return false}

	if offset_max > 0 {
		inset := clamp(config.thumb_inset, 0, thickness * 0.5)
		if ws.thumb.has_width && ws.thumb.width > 0 {
			inset = max(0, (thickness - min(ws.thumb.width, thickness)) * 0.5)
		}
		radius := config.thumb_radius > 0 ? corners(config.thumb_radius) : (ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : resolve_widget_radius({}, ws))
		thumb_base := palette.color_scroll_thumb
		if solid, is_solid := config.color_thumb.(RGBA); is_solid {
			thumb_base = solid
		} else if solid_w, is_solid_w := ws.thumb.bg_color.(RGBA); is_solid_w {
			thumb_base = solid_w
		}
		thumb_color: Color = ws.thumb.bg_color != nil ? ws.thumb.bg_color : Color(palette.color_scroll_thumb)
		if config.color_thumb != nil {thumb_color = config.color_thumb}
		if response.held || response.dragging {
			if config.color_thumb_pressed != nil {
				thumb_color = config.color_thumb_pressed
			} else if ws.thumb.pressed_color != nil {
				thumb_color = ws.thumb.pressed_color
			} else {
				thumb_color = mix_color(thumb_base, RGBA{1, 1, 1, 1}, 0.24)
			}
		} else if response.hovered {
			if config.color_thumb_hovered != nil {
				thumb_color = config.color_thumb_hovered
			} else if ws.thumb.hovered_color != nil {
				thumb_color = ws.thumb.hovered_color
			} else {
				thumb_color = mix_color(thumb_base, RGBA{1, 1, 1, 1}, 0.14)
			}
		}
		ratio := clamp(info.viewport[axis_idx] / max(info.content[axis_idx], 1), 0, 1)
		draw_custom(paint_scrollbar_thumb, Scrollbar_Paint_Data{
			vertical    = axis == .Vertical,
			ratio       = ratio,
			offset_frac = offset_current / offset_max,
			thumb_min   = thumb_min,
			inset       = inset,
			color       = thumb_color,
			radius      = radius,
		}, .Background, ctx)
	}
	apply_draggable_cursor(false, response, ctx)
	return changed
}

@(private)
Scrollbar_Paint_Data :: struct {
	vertical:    bool,
	ratio:       f32,
	offset_frac: f32,
	thumb_min:   f32,
	inset:       f32,
	color:       Color,
	radius:      Corner_Radius,
}

@(private)
paint_scrollbar_thumb :: proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr) {
	d := cast(^Scrollbar_Paint_Data)data
	track_len := d.vertical ? bounds.height : bounds.width
	if track_len <= 0 {return}
	thumb_len := clamp(track_len * d.ratio, min(d.thumb_min, track_len), track_len)
	if thumb_len <= 0 {return}
	travel_max := max(track_len - thumb_len, 0)
	spacer_len := d.offset_frac * travel_max
	if d.vertical {
		w := max(bounds.width - d.inset * 2, 0)
		if w > 0 {canvas_rect(canvas, {d.inset, spacer_len, w, thumb_len}, d.color, d.radius)}
	} else {
		h := max(bounds.height - d.inset * 2, 0)
		if h > 0 {canvas_rect(canvas, {spacer_len, d.inset, thumb_len, h}, d.color, d.radius)}
	}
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
		corner_radius    = config.corner_radius,
		clip             = config.corner_radius != {} ? Clip_Config{horizontal = true, vertical = true} : Clip_Config{},
		border           = config.border,
		aspect_ratio     = config.aspect_ratio,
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
	if !open_rich_box({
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
	ws := resolve_widget_style(.Popover, ctx)
	panel := config.box
	def_popover := DEFAULT_POPOVER
	apply_widget_box_defaults(&panel, def_popover.box, ws)
	if panel.color == nil {panel.color = palette.color_menu}
	panel_border: [1]Border
	panel_border_slice: []Border
	if panel.border != {} {
		panel_border[0] = panel.border
		panel_border_slice = panel_border[:]
	} else if b, ok := resolve_widget_border(ws, palette.color_menu_border, false, false); ok {
		panel_border[0] = b
		panel_border_slice = panel_border[:]
	}
	panel_shadow: [1]Shadow
	panel_shadow_slice: []Shadow
	if panel.shadow != {} {
		panel_shadow[0] = panel.shadow
		panel_shadow_slice = panel_shadow[:]
	}
	panel.clip = {horizontal = true, vertical = true}
	rich_panel := Rich_Box_Config{
		style           = panel.style,
		border          = panel_border_slice,
		shadow          = panel_shadow_slice,
		scroll          = panel.scroll,
		consume_pointer = true,
		floating = {
			anchor            = .Element,
			target            = anchor_id,
			target_alignment  = config.target_alignment,
			self_alignment    = config.self_alignment,
			offset            = config.offset,
			z_index           = i16(min(effective_z + 1, i32(max(i16)))),
			clamp_to_viewport = true,
			flip_on_overflow  = true,
		},
	}
	if !open_rich_box(rich_panel, nil, ctx) {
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
	if !open_rich_box({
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
	ws := resolve_widget_style(.Modal, ctx)
	dialog := config.box
	def_modal := DEFAULT_MODAL
	apply_widget_box_defaults(&dialog, def_modal.box, ws)
	if dialog.color == nil {dialog.color = palette.color_menu}
	dialog_border: [1]Border
	dialog_border_slice: []Border
	if dialog.border != {} {
		dialog_border[0] = dialog.border
		dialog_border_slice = dialog_border[:]
	} else if b, ok := resolve_widget_border(ws, palette.color_menu_border, false, false); ok {
		dialog_border[0] = b
		dialog_border_slice = dialog_border[:]
	}
	dialog_shadow: [1]Shadow
	dialog_shadow_slice: []Shadow
	if dialog.shadow != {} {
		dialog_shadow[0] = dialog.shadow
		dialog_shadow_slice = dialog_shadow[:]
	}
	dialog.clip = {horizontal = true, vertical = true}
	if !open_rich_box({style = dialog.style, border = dialog_border_slice, shadow = dialog_shadow_slice, scroll = dialog.scroll, consume_pointer = true}, "dialog", ctx) {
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
	ws := resolve_widget_style(.Tooltip, ctx)
	panel := config.box
	def_tooltip := DEFAULT_TOOLTIP
	apply_widget_box_defaults(&panel, def_tooltip.box, ws)
	if panel.color == nil {panel.color = palette.color_menu}
	panel_border: [1]Border
	panel_border_slice: []Border
	if panel.border != {} {
		panel_border[0] = panel.border
		panel_border_slice = panel_border[:]
	} else if b, ok := resolve_widget_border(ws, palette.color_menu_border, false, false); ok {
		panel_border[0] = b
		panel_border_slice = panel_border[:]
	}
	panel_shadow: [1]Shadow
	panel_shadow_slice: []Shadow
	if panel.shadow != {} {
		panel_shadow[0] = panel.shadow
		panel_shadow_slice = panel_shadow[:]
	}
	rich_panel := Rich_Box_Config{
		style           = panel.style,
		border          = panel_border_slice,
		shadow          = panel_shadow_slice,
		scroll          = panel.scroll,
		consume_pointer = false,
		floating = {
			anchor            = .Element,
			target            = target_id,
			target_alignment  = config.target_alignment,
			self_alignment    = config.self_alignment,
			offset            = config.offset,
			z_index           = config.z_index,
			clamp_to_viewport = true,
			flip_on_overflow  = true,
		},
	}
	panel_id: ID = id != nil ? id : Element_Key{name = "__tooltip", index = target_id.id}
	if open_rich_box(rich_panel, panel_id, ctx) {
		text_color := config.color_text != nil ? config.color_text : Color(resolve_widget_text_color(ws, palette.color_text, false))
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_TOOLTIP.font_size, ws), color = text_color}, ctx)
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
	ws := resolve_widget_style(.Search_Input, ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		padding          = {right = 6},
		color            = config.disabled ? Color(palette.color_sidebar) : (config.color != nil ? config.color : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))),
		corner_radius    = resolve_widget_radius(config.corner_radius, ws),
	}
	if outer_cfg.width == DEFAULT_SEARCH_INPUT.width && ws.has_width && ws.width > 0 {outer_cfg.width = fixed(ws.width)}
	if outer_cfg.height == DEFAULT_SEARCH_INPUT.height && ws.has_height && ws.height > 0 {outer_cfg.height = fixed(ws.height)}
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

	inner_cfg := config.input
	if inner_cfg.input_kind == .Text {inner_cfg.input_kind = .Search}
	if inner_cfg.return_key == .Default {inner_cfg.return_key = .Search}
	inner_cfg.font_size = resolve_widget_font_size(inner_cfg.font_size, DEFAULT_SEARCH_INPUT.font_size, ws)
	if inner_cfg.text_color == nil && ws.text_color != nil {inner_cfg.text_color = ws.text_color}
	inner_pad := (config.padding == DEFAULT_SEARCH_INPUT.padding && ws.has_padding) ? ws.padding : config.padding
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = inner_pad,
		color   = RGBA{},
		border  = {width = insets(0), color = RGBA{}},
	}
	inner_res := text_input(buffer, inner_cfg, "input", ctx)
	if cleared {inner_res.changed = true}

	if can_clear && len(buffer^) > 0 {
		if open_box({width = fixed(20), height = fixed(20), corner_radius = resolve_widget_radius({}, ws)}, "clear", ctx) {
			cid := get_element_id({}, ctx)
			cresp := interact(cid, {pointer_only = true, keep_focus = true}, ctx)
			if cresp.hovered {
				elem := &state.layout.building.elements[state.layout.open]
				element_set_color(&state.layout.building, elem, cresp.held ? palette.color_pressed : palette.color_hovered)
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
	if config.box.border != {} {
		outer_border := [1]Border{config.box.border}
		set_element_borders(state, outer_idx, outer_border[:])
	} else if b, ok := resolve_widget_border(ws, border_color, inner_res.focused, config.disabled); ok {
		outer_border := [1]Border{b}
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
	ws := resolve_widget_style(.Number_Input, ctx)
	border_inset := config.box.border == {} && ws.border_enabled ? min(ws.border_width, 4) : 0
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		padding          = insets(border_inset),
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		color            = config.disabled ? Color(palette.color_sidebar) : (config.color != nil ? config.color : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))),
		corner_radius    = resolve_widget_radius(config.corner_radius, ws),
	}
	if outer_cfg.width == DEFAULT_NUMBER_INPUT.width && ws.has_width && ws.width > 0 {outer_cfg.width = fixed(ws.width)}
	if outer_cfg.height == DEFAULT_NUMBER_INPUT.height && ws.has_height && ws.height > 0 {outer_cfg.height = fixed(ws.height)}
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

	pad := (config.padding == DEFAULT_NUMBER_INPUT.padding && ws.has_padding) ? ws.padding : config.padding
	if pad == {} {
		pad = config.box.border == {} ? Insets{left = 7, right = 4, top = 4, bottom = 4} : Insets{left = 8, right = 4, top = 5, bottom = 5}
	}
	inner_cfg := DEFAULT_TEXT_INPUT
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = pad,
		color   = RGBA{},
		border  = {width = insets(0), color = RGBA{}},
	}
	inner_cfg.font = config.font
	inner_cfg.font_size = resolve_widget_font_size(config.font_size, DEFAULT_NUMBER_INPUT.font_size, ws)
	if ws.text_color != nil {inner_cfg.text_color = ws.text_color}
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
		step_btn :: proc(state: ^State, id_name: string, dir: Shape_Direction, palette: Theme_Palette, div_w: f32, ctx: ^Context) {
			b := div_w > 0 ? Border{width = {left = div_w}, color = palette.color_line} : Border{}
			if open_box({
				width  = grow(),
				height = grow(),
				border = b,
			}, id_name, ctx) {
				sid := get_element_id({}, ctx)
				sresp := interact(sid, {pointer_only = true, keep_focus = true}, ctx)
				elem := &state.layout.building.elements[state.layout.open]
				if sresp.held {
					element_set_color(&state.layout.building, elem, palette.color_pressed)
				} else if sresp.hovered {
					element_set_color(&state.layout.building, elem, palette.color_hovered)
				}
				draw_chevron(dir, sresp.hovered ? palette.color_text_bright : palette.color_text_secondary, 1.4, ctx)
				close_box(ctx)
			}
		}
		if open_box({width = fixed(20), height = grow(), layout_direction = .TopToBottom}, "steppers", ctx) {
			step_div_w := ws.border_enabled ? ws.border_width : f32(0)
			step_btn(state, "step_up", .Up, palette, step_div_w, ctx)
			step_btn(state, "step_down", .Down, palette, step_div_w, ctx)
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
	if config.box.border != {} {
		outer_border := [1]Border{config.box.border}
		set_element_borders(state, outer_idx, outer_border[:])
	} else if b, ok := resolve_widget_border(ws, border_color, inner_res.focused || is_invalid, config.disabled); ok {
		outer_border := [1]Border{b}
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

Splitter_Resize_Mode :: enum u8 {
	Live,
	Rubber_Band,
}

Splitter_Config :: struct {
	thickness:          f32,
	step:               f32,
	resize_mode:        Splitter_Resize_Mode,
	collapse_threshold: f32,
	color:              Color,
	color_hovered:      Color,
	color_pressed:      Color,
	color_rubber_band:  Color,
	disabled:           bool,
	resize_target:      ID, // Optional earlier sibling to resize on the movement axis.
	skip_drag_followup: bool, // The inline resize settles this drag's visuals. Explicit frame requests still apply.
}

DEFAULT_SPLITTER :: Splitter_Config{
	thickness = 6,
	step      = 16,
}

@(private)
Splitter_State :: struct {
	desired_size:    f32,
	preview_value:   f32,
	dragging_rubber: bool,
	collapsed:       bool,
	cancelled:       bool,
}

@(private)
splitter_snap_value :: proc(raw, min_value, max_value, collapse_threshold: f32) -> (value: f32, collapsed: bool) {
	if collapse_threshold > 0 && raw < collapse_threshold {
		return 0, true
	}
	return clamp(raw, min_value, max_value), false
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

	response := interact(element, {
		disabled            = config.disabled,
		captures_touch_drag = true,
		touch_drag_axis     = axis == .Horizontal ? .Horizontal : .Vertical,
	}, ctx)
	ws := resolve_widget_style(.Splitter, ctx)
	thick := config.thickness > 0 ? config.thickness : 6
	if config.thickness == DEFAULT_SPLITTER.thickness {
		if axis == .Horizontal && ws.has_width && ws.width > 0 {thick = ws.width}
		if axis == .Vertical && ws.has_height && ws.height > 0 {thick = ws.height}
	}
	cfg := Box_Config{
		width  = axis == .Horizontal ? fixed(thick) : grow(),
		height = axis == .Horizontal ? grow() : fixed(thick),
	}
	if !configure_open_box(state, cfg) {return false}

	palette := widget_palette(ctx)
	changed := false
	axis_idx := axis == .Horizontal ? 0 : 1
	if !config.disabled {
		min_hit := f32(.Touch_Screen in get_platform_capabilities(ctx) ? 24 : 5)
		state.layout.building.elements[state.layout.open].pointer_hit_slop[axis_idx] = max(0, (min_hit - thick) / 2)
	}
	split_state, state_created := element_state(Splitter_State, element, ctx = ctx)
	if split_state != nil {
		if state_created || !split_state.dragging_rubber {
			if value^ > 0 {
				split_state.desired_size = value^
				split_state.collapsed = false
			} else if config.collapse_threshold > 0 {
				split_state.collapsed = true
			}
			if !split_state.dragging_rubber {
				split_state.preview_value = value^
			}
		}
	}

	if !config.disabled {
		start_val := (config.collapse_threshold > 0 && value^ <= 0) ? f32(0) : clamp(value^, min_value, max_value)
		if response.pressed {
			set_capture_anchor({start_val, response.press_origin[axis_idx]}, element, ctx)
			if split_state != nil {
				split_state.cancelled = false
				split_state.preview_value = start_val
				split_state.dragging_rubber = config.resize_mode == .Rubber_Band
			}
		}
		if config.resize_mode == .Rubber_Band && split_state != nil && split_state.dragging_rubber {
			if key_pressed(.Escape, element, ctx = ctx) {
				split_state.dragging_rubber = false
				split_state.preview_value = value^
				split_state.cancelled = true
				request_frame(ctx)
			} else if response.pressed || response.dragging {
				anchor := get_capture_anchor(element, ctx)
				snapped, _ := splitter_snap_value(
					anchor.x + (response.pointer_position[axis_idx] - anchor.y),
					min_value, max_value, config.collapse_threshold,
				)
				if snapped != split_state.preview_value {
					split_state.preview_value = snapped
					request_frame(ctx)
				}
			}
			if !split_state.cancelled && split_state.dragging_rubber && (response.released || !response.captured) {
				next, is_collapsed := splitter_snap_value(split_state.preview_value, min_value, max_value, config.collapse_threshold)
				split_state.dragging_rubber = false
				split_state.collapsed = is_collapsed
				if !is_collapsed && next > 0 {split_state.desired_size = next}
				if next != value^ {
					value^ = next
					changed = true
				}
				request_frame(ctx)
			}
		} else if (split_state == nil || !split_state.cancelled) && (response.pressed || response.dragging) {
			anchor := get_capture_anchor(element, ctx)
			next, is_collapsed := splitter_snap_value(
				anchor.x + (response.pointer_position[axis_idx] - anchor.y),
				min_value, max_value, config.collapse_threshold,
			)
			if split_state != nil {
				split_state.collapsed = is_collapsed
				if !is_collapsed && next > 0 {split_state.desired_size = next}
			}
			if next != value^ {
				value^ = next
				changed = true
			}
		} else if response.released || !response.captured {
			if split_state != nil {split_state.cancelled = false}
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
			next, is_collapsed := splitter_snap_value(value^ + delta, min_value, max_value, config.collapse_threshold)
			if split_state != nil {
				split_state.collapsed = is_collapsed
				if !is_collapsed && next > 0 {split_state.desired_size = next}
			}
			if next != value^ {
				value^ = next
				changed = true
			}
		}
	}

	index := state.layout.building.indices[resize_target.id]
	resizes_sibling := index > 0 && state.layout.building.elements[index].parent == state.layout.building.elements[state.layout.open].parent
	if changed {
		if resizes_sibling {
			sizing := &state.layout.building.elements[index].rules.sizing
			if axis == .Horizontal {sizing[.X] = fixed(value^)} else {sizing[.Y] = fixed(value^)}
		} else {
			request_frame(ctx)
		}
	}
	if config.skip_drag_followup && resizes_sibling && !config.disabled && config.resize_mode == .Live &&
	   response.captured && response.dragging && state.captured_move_followup == .Pending {
		state.captured_move_followup = .Settled
	}

	rubber_active := config.resize_mode == .Rubber_Band && split_state != nil && split_state.dragging_rubber
	if !config.disabled && (response.hovered || response.captured || response.dragging || rubber_active) {
		set_cursor(axis == .Horizontal ? .Resize_Horizontal : .Resize_Vertical, ctx)
	}

	line_color := config.color != nil ? config.color : (ws.bg_color != nil ? ws.bg_color : (ws.border_color != nil ? ws.border_color : Color(palette.color_border)))
	if !config.disabled {
		if response.held || response.dragging || rubber_active {
			line_color = color_or(config.color_pressed, palette.color_accent)
		} else if response.hovered || response.focused {
			line_color = color_or(config.color_hovered, palette.color_border_hovered)
		}
	}
	line_w := ws.has_border_width && ws.border_width > 0 ? ws.border_width : f32(1)
	if axis == .Horizontal {
		draw_line({0.5, 0}, {0.5, 1}, line_color, line_w, false, .Normalized, ctx)
	} else {
		draw_line({0, 0.5}, {1, 0.5}, line_color, line_w, false, .Normalized, ctx)
	}

	if rubber_active {
		preview_delta := split_state.preview_value - value^
		bounds, has_bounds := previous_bounds(element, ctx)
		rubber_color := color_or(config.color_rubber_band, palette.color_accent)
		band_w := axis == .Horizontal ? f32(2) : (has_bounds && bounds.width > 0 ? bounds.width : f32(1))
		band_h := axis == .Vertical ? f32(2) : (has_bounds && bounds.height > 0 ? bounds.height : f32(1))
		band_offset := axis == .Horizontal ? [2]f32{preview_delta, 0} : [2]f32{0, preview_delta}
		rich_box({
			width  = fixed(band_w),
			height = fixed(band_h),
			color  = rubber_color,
			floating = {
				anchor           = .Parent,
				target_alignment = {x = .Center, y = .Center},
				self_alignment   = {x = .Center, y = .Center},
				offset           = band_offset,
				z_index          = 1000,
				inherit_clip     = false,
			},
		}, child_id(element, "rubber-band", ctx = ctx), ctx)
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
	ws := resolve_widget_style(.Dropdown, ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	}
	if outer_cfg.width == DEFAULT_DROPDOWN.width && ws.has_width && ws.width > 0 {outer_cfg.width = fixed(ws.width)}
	if outer_cfg.height == DEFAULT_DROPDOWN.height && ws.has_height && ws.height > 0 {outer_cfg.height = fixed(ws.height)}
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
	trig_pad := (config.padding == DEFAULT_DROPDOWN.padding && ws.has_padding) ? ws.padding : config.padding
	if open_box({
		width            = grow(),
		height           = grow(),
		padding          = trig_pad,
		layout_direction = .LeftToRight,
		alignment        = {x = .Space_Between, y = .Center},
		child_gap        = 8,
	}, "trigger", ctx) {
		trig_id = get_element_id({}, ctx)
		resp := interact(trig_id, {disabled = disabled}, ctx)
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
		trig_fill: Color = fill
		if !disabled && !resp.hovered && !resp.held {
			if config.color != nil {trig_fill = config.color} else if ws.bg_color != nil {trig_fill = ws.bg_color}
		}
		element_set_color(&state.layout.building, trig_elem, trig_fill)
		trig_elem.radii = resolve_widget_radius(config.corner_radius, ws)
		if b, ok := resolve_widget_border(ws, resp.focused ? palette.color_focus_border : border_col, resp.focused, disabled); ok {
			b_arr := [1]Border{b}
			set_element_borders(state, state.layout.open, b_arr[:])
		}

		has_sel := selected^ >= 0 && selected^ < len(options)
		label := has_sel ? options[selected^] : config.placeholder
		label_color := disabled ? palette.color_text_disabled : resolve_widget_text_color(ws, has_sel ? palette.color_text : palette.color_text_secondary, false)
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_DROPDOWN.font_size, ws), color = label_color}, ctx)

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
		pop_cfg.padding = insets(0)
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
	pws := resolve_widget_style(.Picker, ctx)
	pop_cfg := config.popup
	def_picker := DEFAULT_PICKER
	if pop_cfg.width == def_picker.popup.width && pws.has_width && pws.width > 0 {pop_cfg.width = fixed(pws.width)}
	if pop_cfg.padding == def_picker.popup.padding && pws.has_padding {pop_cfg.padding = pws.padding}
	if pop_cfg.corner_radius == {} {pop_cfg.corner_radius = resolve_widget_radius({}, pws)}
	if pop_cfg.color == nil && pws.bg_color != nil {pop_cfg.color = pws.bg_color}
	if pop_cfg.border == {} {
		if b, ok := resolve_widget_border(pws, widget_palette(ctx).color_menu_border, false, false); ok {
			pop_cfg.border = b
		} else {
			pop_cfg.border = {width = insets(0), color = RGBA{}}
		}
	}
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

	scratch := scratch_allocator(state.layout.building.scratch)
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
	ws := resolve_widget_style(.Picker, ctx)
	row_h := config.row_height > 0 ? config.row_height : DEFAULT_PICKER.row_height
	if config.row_height == DEFAULT_PICKER.row_height && ws.has_height && ws.height > 0 {row_h = ws.height}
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
		row_cfg.corner_radius = resolve_widget_radius(row_cfg.corner_radius, ws)
		row_id := Element_Key{name = "option", index = option.key}
		if row_index == active_row {
			row_cfg.color = color_or(config.highlight, palette.color_selected)
		}
		if !open_box(row_cfg, row_id, ctx) {continue}
		defer close_box(ctx)
		response := interact({}, {disabled = option.disabled, pointer_only = true, keep_focus = true}, ctx)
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
	last_pointer: [2]f32,
	active_index: int,
	keyboard_nav: bool,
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
	target_resp := get_response(target_id, ctx)
	target_is_text := false
	if idx := get_target_index(&state.interaction, target_id); idx >= 0 {
		target_is_text = state.interaction.targets[idx].text_input
	}
	if target_resp.secondary_pressed || (!target_is_text && target_resp.long_pressed) || keyboard {
		cm.open = true
		cm.position = get_pointer_position(ctx)
		cm.last_pointer = cm.position
		cm.active_index = -1
		cm.keyboard_nav = keyboard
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
	if !open_rich_box({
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
	ws := resolve_widget_style(.Context_Menu, ctx)
	viewport := get_viewport_size(ctx)
	req_w := (config.width == DEFAULT_CONTEXT_MENU.width && ws.has_width && ws.width > 0) ? ws.width : (config.width > 0 ? config.width : 180)
	w := min(req_w, max(1, viewport.x - 16))
	item_h := config.item_height > 0 ? config.item_height : 26
	if config.item_height == DEFAULT_CONTEXT_MENU.item_height && ws.has_height && ws.height > 0 {item_h = ws.height}
	menu_h: f32 = 8
	for item in items {menu_h += item.separator ? 5 : item_h}
	menu_h = max(menu_h, 8)
	x := clamp(cm.position.x, 8, max(8, viewport.x - w - 8))
	y := cm.position.y
	if y + menu_h > viewport.y - 8 && y - menu_h >= 8 {y -= menu_h}
	y = clamp(y, 8, max(8, viewport.y - menu_h - 8))
	menu_border: [1]Border
	menu_border_slice: []Border
	if b, ok := resolve_widget_border(ws, palette.color_menu_border, false, false); ok {
		menu_border[0] = b
		menu_border_slice = menu_border[:]
	}
	clicked_index = -1
	menu_radius := resolve_widget_radius({}, ws)
	item_radius := ws.item.has_corner_radius ? corners(ws.item.corner_radius) : menu_radius
	if config.item_height == DEFAULT_CONTEXT_MENU.item_height && ws.item.has_height && ws.item.height > 0 {item_h = ws.item.height}

	if open_rich_box({
		width            = fixed(w),
		height           = fixed(min(menu_h, max(8, viewport.y - 16))),
		layout_direction = .TopToBottom,
		color            = ws.bg_color != nil ? ws.bg_color : Color(palette.color_menu),
		corner_radius    = menu_radius,
		border           = menu_border_slice,
		clip             = {horizontal = true, vertical = true},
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
		pointer := get_pointer_position(ctx)
		if pointer != cm.last_pointer {
			cm.keyboard_nav = false
			cm.active_index = -1
			cm.last_pointer = pointer
		}
		nav_changed := false
		if key_pressed(.Down, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? -1 : cm.active_index, 1)
			cm.keyboard_nav = true
			nav_changed = true
			request_frame(ctx)
		} else if key_pressed(.Up, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? 0 : cm.active_index, -1)
			cm.keyboard_nav = true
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
			width = grow(), height = grow(), padding = insets(4), child_gap = 0,
			layout_direction = .TopToBottom, scroll = {vertical = true},
		}
		list_id := scroll_pane_viewport_id("items", ctx)
		if cm.active_index >= 0 && cm.active_index < len(items) && !clicked &&
		   get_focus(ctx) == panel_id && get_response(panel_id, ctx).focused {
			// Only reveal when keys move the highlight; wheel scrolling can explore the rest.
			if nav_changed {
				top: f32 = 4
				for item in items[:cm.active_index] {top += item.separator ? 5 : item_h}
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
				corner_radius    = item_radius,
			}, Element_Key{name = "item", index = u64(idx)}, ctx) {
				item_id := get_element_id({}, ctx)
				iresp := interact(item_id, {disabled = item.disabled, pointer_only = true, keep_focus = true}, ctx)
				if iresp.hovered && !item.disabled {
					cm.active_index = idx
				}
				highlighted := !item.disabled && (cm.keyboard_nav ? (cm.active_index == idx) : iresp.hovered)
				if highlighted {
					elem := &state.layout.building.elements[state.layout.open]
					hover_col := ws.item.hovered_color != nil ? ws.item.hovered_color : Color(palette.color_hovered)
					element_set_color(&state.layout.building, elem, iresp.held ? Color(palette.color_pressed) : hover_col)
				}
				if !item.disabled && (iresp.activated || iresp.secondary_pressed) {
					clicked_index = idx
					clicked = true
					cm.open = false
					request_frame(ctx)
				}
				item_text_base := resolve_widget_text_color(ws, palette.color_text, false)
				if solid, is_solid := ws.item.text_color.(RGBA); is_solid {item_text_base = solid}
				lcol := item.disabled ? palette.color_text_disabled : (highlighted ? palette.color_text_bright : item_text_base)
				if checked, has_check := item.checked.?; has_check {
					if open_box({width = fixed(14), height = fixed(14)}, "check", ctx) {
						if checked {draw_checkmark(lcol, 1.5, ctx)}
						close_box(ctx)
					}
				}
				if config.draw_leading != nil {config.draw_leading(idx, lcol, ctx)}
				if open_box({width = grow(), clip = {horizontal = true}}, "label", ctx) {
					text(item.label, {font_size = resolve_widget_font_size(12, 12, ws), color = lcol}, ctx)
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
		child_gap        = 6,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	},
	tab_height = 28,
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
	ws := resolve_widget_style(.Tabs, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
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
	tab_h := config.tab_height > 0 ? config.tab_height : 28
	if config.tab_height == DEFAULT_TABS.tab_height {
		if ws.item.has_height && ws.item.height > 0 {
			tab_h = ws.item.height
		} else if ws.has_height && ws.height > 0 {
			tab_h = ws.height
		}
	}
	sel_fill: Color = ws.item.bg_color != nil ? ws.item.bg_color : Color(palette.color_selected)
	if config.color_selected != nil {sel_fill = config.color_selected}
	tab_font := resolve_widget_font_size(config.font_size, DEFAULT_TABS.font_size, ws)
	for label, idx in labels {
		bcfg := DEFAULT_BUTTON
		if ws.item.has_width && ws.item.width > 0 {
			bcfg.width = fixed(ws.item.width)
		} else if ws.has_width && ws.width > 0 {
			bcfg.width = fixed(ws.width)
		}
		bcfg.height = fixed(tab_h)
		if ws.item.has_padding {
			bcfg.padding = ws.item.padding
		} else if ws.has_padding {
			bcfg.padding = ws.padding
		}
		bcfg.corner_radius = ws.item.has_corner_radius ? corners(ws.item.corner_radius) : resolve_widget_radius(config.corner_radius, ws)
		bcfg.disabled = config.disabled
		bcfg.keep_focus = true
		bcfg.pointer_only = true
		if selected^ == idx {
			bcfg.color = sel_fill
			bcfg.color_hovered = sel_fill
			sel_border := ws.item.border_color != nil ? ws.item.border_color : Color(palette.color_selected_border)
			border_fallback: Color = focused ? Color(palette.color_focus_border) : sel_border
			if b, ok := resolve_widget_border(ws, border_fallback, focused, config.disabled); ok {
				bcfg.border = b
			} else {
				bcfg.border = {width = insets(0), color = RGBA{}}
			}
		} else {
			bcfg.variant = .Ghost
			if ws.bg_color != nil {bcfg.color = ws.bg_color}
		}
		tab := open_button_with_kind(bcfg, .Tabs, Element_Key{name = "tab", index = u64(idx)}, ctx)
		if !tab.opened {continue}
		base_ink := tab.ink
		if selected^ == idx {
			if solid, is_solid := ws.item.text_color.(RGBA); is_solid {base_ink = solid}
		}
		ink := resolve_widget_text_color(ws, base_ink, config.disabled)
		if config.draw_label != nil {
			config.draw_label(idx, ink, ctx)
		} else {
			text(label, {font_size = tab_font, color = ink}, ctx)
		}
		close_button(tab, ctx)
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
	ws := resolve_widget_style(.Radio_Group, ctx)
	ind_size := ws.thumb.has_width && ws.thumb.width > 0 ? ws.thumb.width : (ws.has_height && ws.height > 0 ? ws.height : f32(16))
	ind_radius := ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : resolve_widget_radius({}, ws)
	item_pad := ws.has_padding ? ws.padding : Insets{top = 2, bottom = 2}
	for label, idx in labels {
		if open_box({
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
			child_gap        = 8,
			padding          = item_pad,
		}, Element_Key{name = "item", index = u64(idx)}, ctx) {
			iid := get_element_id({}, ctx)
			resp := interact(iid, {disabled = config.disabled, pointer_only = true, keep_focus = true}, ctx)
			if !config.disabled && resp.activated {
				set_focus(grp_id, visible = false, ctx = ctx)
				if selected^ != idx {
					selected^ = idx
					changed = true
					request_frame(ctx)
				}
			}

			checked := selected^ == idx
			well_bg := ws.thumb.bg_color != nil ? ws.thumb.bg_color : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_input))
			well_col: Color = config.disabled ? Color(palette.color_sidebar) : well_bg
			active_dot: Color = ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent)
			rim_col: Color = config.disabled ? Color(palette.color_line) : (checked ? active_dot : (resp.hovered ? Color(palette.color_border_hovered) : Color(palette.color_border)))
			well_border: Border
			if b, ok := resolve_widget_border(ws, rim_col, false, config.disabled); ok {
				well_border = b
			}
			if open_box({width = fixed(ind_size), height = fixed(ind_size), corner_radius = ind_radius, color = well_col, border = well_border}, nil, ctx) {
				if checked {
					mark_size := max(ind_size * 0.5, 4)
					off := (ind_size - mark_size) * 0.5
					draw_rect({off, off, mark_size, mark_size}, config.disabled ? Color(palette.color_text_disabled) : active_dot, ind_radius, .Local, .Foreground, ctx)
				}
				close_box(ctx)
			}
			ink := resolve_widget_text_color(ws, control_label_color(palette, config.disabled, resp.hovered), config.disabled)
			text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_RADIO_GROUP.font_size, ws), color = ink}, ctx)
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
	if !config.disabled && resp.activated {
		expanded^ = !expanded^
		request_frame(ctx)
	}

	palette := widget_palette(ctx)
	ws := resolve_widget_style(.Disclosure, ctx)
	style := config.box
	def_disclosure := DEFAULT_DISCLOSURE
	apply_widget_box_defaults(&style, def_disclosure.box, ws)
	if !config.disabled {
		if resp.held {style.color = palette.color_pressed} else if resp.hovered {style.color = palette.color_hovered}
	}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, resp.focused, config.disabled, default_enabled = false); ok {
			style.border = b
		}
	}
	if !configure_open_box(state, style) {return expanded^}

	if open_box({width = fixed(14), height = fixed(14)}, nil, ctx) {
		chev_col := config.disabled ? palette.color_text_disabled : (expanded^ ? palette.color_accent : palette.color_text_secondary)
		draw_chevron(expanded^ ? .Down : .Right, chev_col, 1.6, ctx)
		close_box(ctx)
	}
	if label != "" {
		ink := resolve_widget_text_color(ws, control_label_color(palette, config.disabled, resp.hovered), config.disabled)
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_DISCLOSURE.font_size, ws), color = ink}, ctx)
	}
	return expanded^
}

Progress_Config :: struct {
	using box:  Box_Config,
	color_fill: Color,
}

DEFAULT_PROGRESS :: Progress_Config{
	box = {
		width  = {mode = .Fixed, value = 200},
		height = {mode = .Fixed, value = 10},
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
	ws := resolve_widget_style(.Progress, ctx)
	style := config.box
	def_progress := DEFAULT_PROGRESS
	apply_widget_box_defaults(&style, def_progress.box, ws)
	if style.color == nil {style.color = palette.color_input}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, false); ok {
			style.border = b
			if !ws.has_padding {style.padding = insets(b.width.left)}
		}
	}
	style.layout_direction = .LeftToRight
	style.clip = {horizontal = true, vertical = true}
	if open_box(style, id, ctx) {
		f := clamp(fraction, 0, 1)
		if f > 0 {
			fill_col := config.color_fill != nil ? config.color_fill : (ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent))
			fill_r := ws.fill.has_corner_radius ? corners(ws.fill.corner_radius) : style.corner_radius
			open_box({width = percent(f), height = grow(), color = fill_col, corner_radius = fill_r}, nil, ctx)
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
	ws := resolve_widget_style(.Progress_Circle, ctx)
	size := config.size > 0 ? config.size : 36
	if config.size == DEFAULT_PROGRESS_CIRCLE.size && ws.has_width && ws.width > 0 {size = ws.width}
	if config.size == DEFAULT_PROGRESS_CIRCLE.size && ws.has_height && ws.height > 0 {size = ws.height}
	thick := config.thickness > 0 ? config.thickness : 3
	if config.thickness == DEFAULT_PROGRESS_CIRCLE.thickness {
		if ws.fill.has_height && ws.fill.height > 0 {
			thick = ws.fill.height
		} else if ws.has_border_width && ws.border_width > 0 {
			thick = ws.border_width
		}
	}
	if open_box({width = fixed(size), height = fixed(size)}, id, ctx) {
		center := [2]f32{size * 0.5, size * 0.5}
		radius := max(size * 0.5 - thick * 0.5 - 1, 1)
		track := config.color_track != nil ? config.color_track : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_line))
		fill := config.color_fill != nil ? config.color_fill : (ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent))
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
		default_fill, default_ink = palette.color_success, palette.color_recessed
	case .Warning:
		default_fill, default_ink = palette.color_warning, palette.color_recessed
	case .Danger:
		default_fill, default_ink = palette.color_danger, palette.color_recessed
	}
	ws := resolve_widget_style(.Badge, ctx)
	def_badge := DEFAULT_BADGE
	apply_widget_box_defaults(&style, def_badge.box, ws)
	if style.color == nil {style.color = default_fill}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, false); ok {
			style.border = b
		}
	}
	if open_box(style, id, ctx) {
		ink := resolve_widget_text_color(ws, default_ink, false)
		if c, ok := config.text_color.(RGBA); ok {ink = c}
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_BADGE.font_size, ws), color = ink}, ctx)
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
	ws := resolve_widget_style(.Spinner, ctx)
	size := config.size > 0 ? config.size : 18
	if config.size == DEFAULT_SPINNER.size && ws.has_width && ws.width > 0 {size = ws.width}
	if config.size == DEFAULT_SPINNER.size && ws.has_height && ws.height > 0 {size = ws.height}
	thick := config.thickness > 0 ? config.thickness : 2.2
	if config.thickness == DEFAULT_SPINNER.thickness && ws.has_border_width && ws.border_width > 0 {thick = ws.border_width}
	speed := config.speed > 0 ? config.speed : 5.0
	if open_box({width = fixed(size), height = fixed(size)}, id, ctx) {
		center := [2]f32{size * 0.5, size * 0.5}
		radius := max(size * 0.5 - thick * 0.5 - 1, 1)
		track := config.color_track != nil ? config.color_track : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_line))
		fill := config.color_fill != nil ? config.color_fill : (ws.text_color != nil ? ws.text_color : Color(palette.color_accent))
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
	hovered:      bool,
}

Toast_Queue :: struct {
	items:     [dynamic]Toast_Item,
	next_id:   u64,
	last_time: f64,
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
	dt := queue.last_time > 0 && now > queue.last_time ? (now - queue.last_time) : 0
	queue.last_time = now
	next_expiry: f64 = 0
	for i := len(queue.items) - 1; i >= 0; i -= 1 {
		item := &queue.items[i]
		if item.expires_at > 0 {
			if item.hovered {
				item.expires_at += dt
				continue
			}
			if now >= item.expires_at {
				ordered_remove(&queue.items, i)
			} else if next_expiry == 0 || item.expires_at < next_expiry {
				next_expiry = item.expires_at
			}
		}
	}
	if len(queue.items) == 0 {return res}
	if next_expiry > now {
		schedule_frame_in(f32(next_expiry - now), ctx)
	}

	palette := widget_palette(ctx)
	ws := resolve_widget_style(.Toast, ctx)
	viewport := get_viewport_size(ctx)
	margin := config.margin > 0 ? config.margin : 16
	req_w := (config.width == DEFAULT_TOAST_STACK.width && ws.has_width && ws.width > 0) ? ws.width : (config.width > 0 ? config.width : 320)
	w := min(req_w, max(120, viewport.x - margin * 2))
	max_vis := config.max_visible > 0 ? config.max_visible : 4
	start := max(0, len(queue.items) - max_vis)
	z := config.z_index != 0 ? config.z_index : 140
	toast_border: [1]Border
	toast_border_slice: []Border
	if b, ok := resolve_widget_border(ws, palette.color_menu_border, false, false); ok {
		toast_border[0] = b
		toast_border_slice = toast_border[:]
	}
	toast_radius := resolve_widget_radius({}, ws)
	toast_pad := ws.has_padding ? ws.padding : Insets{left = 14, right = 10, top = 10, bottom = 10}
	toast_bg := ws.bg_color != nil ? ws.bg_color : Color(palette.color_menu)
	toast_ink := resolve_widget_text_color(ws, palette.color_text_bright, false)
	toast_font := resolve_widget_font_size(WIDGET_FONT_SIZE_MD, WIDGET_FONT_SIZE_MD, ws)

	stack_h := f32(len(queue.items) - start) * 48
	y := max(margin, viewport.y - margin - stack_h)
	if open_rich_box({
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
			item := &queue.items[idx]
			if open_rich_box({
				width            = grow(),
				height           = ws.has_height && ws.height > 0 ? fixed(ws.height) : Axis_Sizing{},
				padding          = toast_pad,
				child_gap        = 10,
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
				color            = toast_bg,
				border           = toast_border_slice,
				corner_radius    = toast_radius,
				consume_pointer  = true,
			}, Element_Key{name = "toast", index = item.id}, ctx) {
				toast_id := get_element_id({}, ctx)
				tresp := interact(toast_id, {pointer_only = true, keep_focus = true}, ctx)
				item.hovered = tresp.hovered_within
				if open_box({width = grow()}, "msg", ctx) {
					text(item.message, {font_size = toast_font, color = toast_ink}, ctx)
					close_box(ctx)
				}
				if item.action_label != "" {
					action_cfg := DEFAULT_BUTTON
					action_cfg.variant = .Default
					action_cfg.height = fixed(26)
					action_cfg.padding = {left = 10, right = 10}
					action_cfg.corner_radius = toast_radius
					if button(item.action_label, action_cfg, "action", ctx) {
						res.action_id = item.id
					}
				}
				close_cfg := DEFAULT_BUTTON
				close_cfg.variant = .Ghost
				close_cfg.width = fixed(24)
				close_cfg.height = fixed(24)
				close_cfg.padding = insets(0)
				close_cfg.alignment = {x = .Center, y = .Center}
				close_cfg.corner_radius = toast_radius
				if cbtn := button_content(close_cfg, "close", ctx); cbtn.opened {
					if box({width = fixed(12), height = fixed(12)}, "x_icon", ctx) {
						draw_cross(toast_ink, 1.5, ctx)
					}
					if cbtn.response.activated {
						res.dismissed_id = item.id
					}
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
	row_keys:                []u64, // Optional stable IDs per display row for selection & scroll anchoring.
	anchor_scroll:           bool,  // Keep the top visible row anchored when rows are inserted/removed/reordered.
	sticky_header_for_row:   proc(row: int, user_data: rawptr) -> (title: string, show: bool),
	sticky_header_user_data: rawptr,
	sticky_header_height:    f32,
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
	ws := resolve_widget_style(.Virtual_List, ctx)
	own_focus := config.focus_id.id == 0
	outer_box := Box_Config{
		sizing           = config.pane.sizing,
		layout_direction = .TopToBottom,
		color            = config.pane.color != nil ? config.pane.color : (ws.bg_color != nil ? ws.bg_color : Color(palette.color_recessed)),
		corner_radius    = popup_options ? config.pane.corner_radius : resolve_widget_radius(config.pane.corner_radius, ws),
		border           = config.pane.border,
		aspect_ratio     = config.pane.aspect_ratio,
		clip             = {horizontal = true, vertical = true},
	}
	if !popup_options && own_focus {
		if outer_box.width == DEFAULT_VIRTUAL_LIST.pane.width && ws.has_width && ws.width > 0 {outer_box.width = fixed(ws.width)}
		if outer_box.height == DEFAULT_VIRTUAL_LIST.pane.height && ws.has_height && ws.height > 0 {outer_box.height = fixed(ws.height)}
	}
	if !open_box(outer_box, id, ctx) {return {}, false}
	list_id := get_element_id({}, ctx)
	focus_target := own_focus ? list_id : config.focus_id

	// Update container border if focusing own box.
	if own_focus {
		list_resp := interact(list_id, {}, ctx)
		if !popup_options && config.pane.border == {} {
			if b, ok := resolve_widget_border(ws, control_border_color(palette, {}, false, list_resp), list_resp.focused, false); ok {
				border := [1]Border{b}
				set_element_borders(state, state.layout.open, border[:])
			}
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
	if scope.config.sticky_header_for_row != nil && scope.count > 0 {
		top_row := clamp(scope.first, 0, scope.count - 1)
		if title, show := scope.config.sticky_header_for_row(top_row, scope.config.sticky_header_user_data); show && len(title) > 0 {
			pal := widget_palette(ctx)
			hh := scope.config.sticky_header_height > 0 ? scope.config.sticky_header_height : 28
			if rich_box({
				width     = grow(),
				height    = fixed(hh),
				padding   = {left = 10, right = 10},
				alignment = {y = .Center},
				color     = pal.color_surface,
				floating  = {anchor = .Parent, inherit_clip = true, z_index = 2},
			}, "__vl_sticky_hdr", ctx) {
				semantics({role = .Heading, label = title, heading_level = 3}, {}, ctx)
				text(title, {color = pal.color_text, font_size = WIDGET_FONT_SIZE_SM}, ctx)
			}
		}
	}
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

	is_selected := scope.selected != nil && scope.selected^ == row
	if !is_selected && scope.config.multi_selection != nil {
		src := virtual_source_index(scope.config.source_rows, row)
		is_selected = multi_selection_contains(scope.config.multi_selection, src)
	}

	ws := resolve_widget_style(.Virtual_List, ctx)
	fill: Color = row % 2 == 0 \
		? color_or(scope.config.color_row_even, palette.color_surface) \
		: color_or(scope.config.color_row_odd, palette.color_recessed)
	if is_selected {
		sel_col := ws.item.bg_color != nil ? ws.item.bg_color : Color(palette.color_selected)
		fill = scope.config.color_row_selected != nil ? scope.config.color_row_selected : sel_col
	} else if resp.hovered && !scope.popup_options {
		hov_col := ws.item.hovered_color != nil ? ws.item.hovered_color : Color(palette.color_hovered)
		fill = scope.config.color_row_hovered != nil ? scope.config.color_row_hovered : hov_col
	}

	padding := scope.config.has_row_padding ? scope.config.row_padding : (ws.has_padding ? ws.padding : Insets{left = 10, right = 10})
	row_r := ws.item.has_corner_radius ? corners(ws.item.corner_radius) : Corner_Radius{}
	box_cfg := Box_Config{
		width            = grow(),
		height           = fixed(h),
		padding          = padding,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		corner_radius    = row_r,
		color            = fill,
	}
	if !configure_open_box(get_context_state(ctx), box_cfg) {
		close_box(ctx)
		return false
	}
	if ink != nil {
		base_ink := palette.color_text
		if solid, is_solid := ws.item.text_color.(RGBA); is_solid {base_ink = solid}
		ink^ = (is_selected || (resp.hovered && !scope.popup_options)) ? palette.color_text_bright : base_ink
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
	ws := resolve_widget_style(.Table, ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	def_table := DEFAULT_TABLE
	apply_widget_box_defaults(&outer_cfg, def_table.box, ws)
	outer_cfg.clip = {horizontal = true, vertical = true}
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return {}, false}
	table_id := get_element_id({}, ctx)
	table_resp := interact(table_id, {}, ctx)
	if config.box.border == {} {
		if b, ok := resolve_widget_border(ws, control_border_color(palette, {}, false, table_resp), table_resp.focused, false); ok {
			border := [1]Border{b}
			set_element_borders(state, state.layout.open, border[:])
		}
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
		div_w := ws.border_enabled ? ws.border_width : f32(0)
		header_border := Border{width = {bottom = div_w}, color = palette.color_border}
		if open_box({
			width            = grow(),
			height           = fixed(header_h),
			layout_direction = .LeftToRight,
			color            = palette.color_header,
			border           = header_border,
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
							if (cell_resp.hovered && no_capture) || cell_resp.held {
								cell_elem := &state.layout.building.elements[state.layout.open]
								element_set_color(&state.layout.building, cell_elem, cell_resp.held ? palette.color_pressed : palette.color_hovered)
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
						div_border := Border{width = {right = ws.border_enabled ? ws.border_width : f32(0)}, color = palette.color_line}
						// Keep a 1px divider line; interactive resize handle spans 6px.
						if can_resize {
							if open_box({width = fixed(6), height = grow(), border = div_border}, "resize", ctx) {
								handle_id := get_element_id({}, ctx)
								if .Touch_Screen in get_platform_capabilities(ctx) {
									state.layout.building.elements[state.layout.open].pointer_hit_slop[0] = 9
								}
								h_resp := interact(handle_id, {
									pointer_only        = true,
									keep_focus          = true,
									captures_touch_drag = true,
									touch_drag_axis     = .Horizontal,
								}, ctx)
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
							open_box({width = fixed(1), height = grow(), border = div_border}, nil, ctx)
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
		row_keys = make([]u64, count, scratch_allocator(state.layout.building.scratch))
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
	ws := resolve_widget_style(.Tree, ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	def_tree := DEFAULT_TREE
	apply_widget_box_defaults(&outer_cfg, def_tree.box, ws)
	outer_cfg.clip = {horizontal = true, vertical = true}
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return res, false}
	tree_id := get_element_id({}, ctx)
	tree_resp := interact(tree_id, {}, ctx)
	if config.box.border == {} {
		if b, ok := resolve_widget_border(ws, control_border_color(palette, {}, false, tree_resp), tree_resp.focused, false); ok {
			border := [1]Border{b}
			set_element_borders(state, state.layout.open, border[:])
		}
	}

	scratch := scratch_allocator(state.layout.building.scratch)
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
	ws := resolve_widget_style(.Icon_Button, ctx)
	w := config.size > 0 ? config.size : 32
	h := w
	if config.size == DEFAULT_ICON_BUTTON.size {
		if ws.has_width && ws.width > 0 {w = ws.width}
		if ws.has_height && ws.height > 0 {h = ws.height}
	}
	bcfg := Button_Config{
		box         = config.box,
		interaction = config.interaction,
		colors      = config.colors,
		variant     = config.variant,
	}
	if bcfg.width == {} {bcfg.width = fixed(w)}
	if bcfg.height == {} {bcfg.height = fixed(h)}
	bcfg.padding = ws.has_padding ? ws.padding : insets(0)
	bcfg.alignment = {x = .Center, y = .Center}
	bcfg.corner_radius = config.circular ? corners(min(w, h) * 0.5) : resolve_widget_radius(config.corner_radius, ws)
	return open_button_with_kind(bcfg, .Icon_Button, id, ctx)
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
	ws := resolve_widget_style(.Chip, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	def_chip := DEFAULT_CHIP
	apply_widget_box_defaults(&style, def_chip.box, ws)

	fill: Color = ws.bg_color != nil ? ws.bg_color : Color(palette.color_surface)
	border_col: Color = palette.color_border
	ink := resolve_widget_text_color(ws, palette.color_text, config.disabled)
	if config.disabled {
		fill, border_col, ink = palette.color_sidebar, palette.color_line, palette.color_text_disabled
	} else if config.selected {
		fill = color_or(config.color_selected, palette.color_selected)
		border_col = resp.focused ? palette.color_focus_border : palette.color_selected_border
		ink = resolve_widget_text_color(ws, palette.color_text_bright, false)
	} else if resp.held {
		fill, border_col, ink = palette.color_pressed, palette.color_menu_border, palette.color_text_bright
	} else if resp.hovered {
		fill, border_col, ink = palette.color_hovered, palette.color_border_hovered, palette.color_text_bright
	}
	if resp.focused && !config.disabled {border_col = palette.color_focus_border}
	if style.color == nil || (!config.disabled && (config.selected || resp.held || resp.hovered)) {style.color = fill}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, border_col, resp.focused, config.disabled); ok {
			style.border = b
		}
	}
	if !configure_open_box(state, style) {return {}}

	res: Chip_Result
	if config.selected {
		if open_box({width = fixed(12), height = fixed(12)}, nil, ctx) {
			draw_checkmark(config.disabled ? palette.color_text_disabled : palette.color_accent, 1.8, ctx)
			close_box(ctx)
		}
	}
	if label != "" {
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_CHIP.font_size, ws), color = ink}, ctx)
	}
	if config.closable && !config.disabled {
		if open_box({width = fixed(16), height = fixed(16), corner_radius = style.corner_radius}, "close", ctx) {
			cid := get_element_id({}, ctx)
			cresp := interact(cid, {pointer_only = true, keep_focus = true}, ctx)
			if cresp.hovered {
				elem := &state.layout.building.elements[state.layout.open]
				element_set_color(&state.layout.building, elem, cresp.held ? palette.color_pressed : palette.color_hovered)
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
	ws := resolve_widget_style(.Segmented_Control, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	def_segmented_control := DEFAULT_SEGMENTED_CONTROL
	apply_widget_box_defaults(&style, def_segmented_control.box, ws)
	if style.color == nil {style.color = palette.color_recessed}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, config.disabled); ok {
			style.border = b
		}
	}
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
	if config.segment_height == DEFAULT_SEGMENTED_CONTROL.segment_height {
		if ws.item.has_height && ws.item.height > 0 {
			seg_h = ws.item.height
		} else if ws.has_height && ws.height > 0 {
			seg_h = ws.height
		}
	}
	seg_font := resolve_widget_font_size(config.font_size, DEFAULT_SEGMENTED_CONTROL.font_size, ws)
	for label, idx in labels {
		is_sel := selected^ == idx
		bcfg := DEFAULT_BUTTON
		if ws.item.has_width && ws.item.width > 0 {bcfg.width = fixed(ws.item.width)}
		bcfg.height = fixed(seg_h)
		if ws.item.has_padding {
			bcfg.padding = ws.item.padding
		} else if ws.has_padding {
			bcfg.padding = ws.padding
		}
		bcfg.corner_radius = ws.item.has_corner_radius ? corners(ws.item.corner_radius) : resolve_widget_radius({}, ws)
		bcfg.disabled = config.disabled
		bcfg.keep_focus = true
		bcfg.pointer_only = true
		bcfg.font_size = seg_font
		if is_sel {
			bcfg.variant = .Tonal
			if config.color_selected != nil {
				bcfg.color = config.color_selected
				bcfg.color_hovered = config.color_selected
			} else if ws.item.bg_color != nil {
				bcfg.color = ws.item.bg_color
				bcfg.color_hovered = ws.item.bg_color
			}
			if ws.item.border_color != nil {
				bcfg.color_focus_border = ws.item.border_color
			}
		} else {
			bcfg.variant = .Ghost
		}
		tab := open_button_with_kind(bcfg, .Segmented_Control, Element_Key{name = "seg", index = u64(idx)}, ctx)
		if !tab.opened {continue}
		base_ink := tab.ink
		if is_sel {
			if solid, is_solid := ws.item.text_color.(RGBA); is_solid {base_ink = solid}
		}
		ink := resolve_widget_text_color(ws, base_ink, config.disabled)
		text(label, {color = ink, font_size = seg_font}, ctx)
		if tab.response.activated && !config.disabled {
			selected^ = idx
		}
		close_button(tab, ctx)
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
	ws := resolve_widget_style(.Range_Slider, ctx)
	style := config.box
	if style.width == DEFAULT_RANGE_SLIDER.width && ws.has_width && ws.width > 0 {
		// Only override grow width when per-widget width was explicitly set, not just global.
		wt := get_widget_theme(ctx)
		rs_w := wt.widgets[.Range_Slider]
		if _, has_w := rs_w.width.(f32); has_w {style.width = fixed(ws.width)}
	}
	if style.height == DEFAULT_RANGE_SLIDER.height && ws.has_height && ws.height > 0 {style.height = fixed(ws.height)}
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	style.padding = ws.has_padding ? ws.padding : Insets{}
	if response.focused && style.border == {} {
		if b, ok := resolve_widget_border(ws, color_or(config.color_focus_border, palette.color_focus_border), true, config.disabled, default_enabled = false); ok {
			style.border = b
			style.corner_radius = resolve_widget_radius(style.corner_radius, ws)
		}
	}
	if !configure_open_box(state, style) {return false}

	value_range := value_max - value_min
	lo := clamp(min(low^, high^), value_min, value_max)
	hi := clamp(max(low^, high^), value_min, value_max)
	bounds, has_bounds := previous_bounds(element, ctx)
	changed := false

	drag, _ := element_state(Range_Slider_Drag, element, ctx = ctx)
	if !config.disabled && has_bounds && (response.pressed || response.dragging) {
		if response.captured && response.dragging && state.captured_move_followup == .Pending {
			state.captured_move_followup = .Settled
		}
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
	track_color := color_or(config.color_track, RGBA{})
	if config.color_track == nil {track_color = ws.bg_color != nil ? ws.bg_color : Color(palette.color_input)}
	fill_color := ws.fill.bg_color != nil ? ws.fill.bg_color : Color(palette.color_accent)
	if config.color_fill != nil {fill_color = config.color_fill}
	thumb_color := ws.thumb.bg_color != nil ? ws.thumb.bg_color : Color(palette.color_text)
	if config.color_thumb != nil {thumb_color = config.color_thumb}
	if config.disabled {
		track_color, fill_color, thumb_color = palette.color_sidebar, palette.color_line, palette.color_sidebar
	} else if config.color_thumb == nil {
		if (response.held || response.dragging) && ws.thumb.pressed_color != nil {
			thumb_color = ws.thumb.pressed_color
		} else if (response.hovered || response.held || response.dragging) {
			thumb_color = ws.thumb.hovered_color != nil ? ws.thumb.hovered_color : Color(palette.color_text_bright)
		}
	}
	track_h_eff := config.track_height > 0 && config.track_height != DEFAULT_RANGE_SLIDER.track_height ? config.track_height : (ws.fill.has_height && ws.fill.height > 0 ? ws.fill.height : track_h)
	thumb_w_eff := config.thumb_width > 0 && config.thumb_width != DEFAULT_RANGE_SLIDER.thumb_width ? config.thumb_width : (ws.thumb.has_width && ws.thumb.width > 0 ? ws.thumb.width : thumb_w)
	thumb_h_eff := ws.thumb.has_height && ws.thumb.height > 0 ? ws.thumb.height : thumb_w_eff
	track_r := ws.fill.has_corner_radius ? corners(ws.fill.corner_radius) : resolve_widget_radius(config.corner_radius, ws)
	thumb_r := ws.thumb.has_corner_radius ? corners(ws.thumb.corner_radius) : resolve_widget_radius(config.corner_radius, ws)
	track_border_arr: [1]Border
	track_border_slice: []Border
	if b, ok := resolve_widget_border(ws, palette.color_line, false, config.disabled, default_enabled = false); ok {
		track_border_arr[0] = b
		track_border_slice = track_border_arr[:]
	}
	thumb_border_arr: [1]Border
	thumb_border_slice: []Border
	if b, ok := resolve_part_border(ws.thumb, palette.color_border, config.disabled); ok {
		thumb_border_arr[0] = b
		thumb_border_slice = thumb_border_arr[:]
	}

	has_track_border := len(track_border_slice) > 0
	has_thumb_border := len(thumb_border_slice) > 0
	draw_custom(paint_range_slider, Range_Slider_Paint_Data{
		f_lo             = f_lo,
		f_hi             = f_hi,
		track_h          = track_h_eff,
		thumb_w          = thumb_w_eff,
		thumb_h          = thumb_h_eff,
		track_color      = track_color,
		fill_color       = fill_color,
		thumb_color      = thumb_color,
		track_r          = track_r,
		thumb_r          = thumb_r,
		has_track_border = has_track_border,
		track_border     = has_track_border ? track_border_arr[0] : {},
		has_thumb_border = has_thumb_border,
		thumb_border     = has_thumb_border ? thumb_border_arr[0] : {},
	}, .Background, ctx)

	apply_draggable_cursor(config.disabled, response, ctx)
	return changed
}

@(private)
Range_Slider_Paint_Data :: struct {
	f_lo, f_hi:       f32,
	track_h:          f32,
	thumb_w, thumb_h: f32,
	track_color:      Color,
	fill_color:       Color,
	thumb_color:      Color,
	track_r:          Corner_Radius,
	thumb_r:          Corner_Radius,
	has_track_border: bool,
	track_border:     Border,
	has_thumb_border: bool,
	thumb_border:     Border,
}

@(private)
paint_range_slider :: proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr) {
	d := cast(^Range_Slider_Paint_Data)data
	usable := max(bounds.width - d.thumb_w * 2, 0)
	left_w := d.f_lo * usable
	mid_w := max(d.f_hi - d.f_lo, 0) * usable
	right_x := left_w + d.thumb_w + mid_w + d.thumb_w
	right_w := max(bounds.width - right_x, 0)
	track_y := (bounds.height - d.track_h) * 0.5
	thumb_y := (bounds.height - d.thumb_h) * 0.5
	if left_w > 0 {
		r := Bounds{0, track_y, left_w, d.track_h}
		canvas_rect(canvas, r, d.track_color, d.track_r)
		if d.has_track_border {canvas_border(canvas, r, d.track_r, d.track_border)}
	}
	if d.thumb_w > 0 && d.thumb_h > 0 {
		r := Bounds{left_w, thumb_y, d.thumb_w, d.thumb_h}
		canvas_rect(canvas, r, d.thumb_color, d.thumb_r)
		if d.has_thumb_border {canvas_border(canvas, r, d.thumb_r, d.thumb_border)}
	}
	if mid_w > 0 {
		canvas_rect(canvas, {left_w + d.thumb_w, track_y, mid_w, d.track_h}, d.fill_color, d.track_r)
	}
	if d.thumb_w > 0 && d.thumb_h > 0 {
		r := Bounds{left_w + d.thumb_w + mid_w, thumb_y, d.thumb_w, d.thumb_h}
		canvas_rect(canvas, r, d.thumb_color, d.thumb_r)
		if d.has_thumb_border {canvas_border(canvas, r, d.thumb_r, d.thumb_border)}
	}
	if right_w > 0 {
		r := Bounds{right_x, track_y, right_w, d.track_h}
		canvas_rect(canvas, r, d.track_color, d.track_r)
		if d.has_track_border {canvas_border(canvas, r, d.track_r, d.track_border)}
	}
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
	ws := resolve_widget_style(.Divider, ctx)
	col := config.color != nil ? config.color : (ws.bg_color != nil ? ws.bg_color : (ws.border_color != nil ? ws.border_color : Color(palette.color_border)))
	thick := config.thickness > 0 ? config.thickness : 1
	if config.thickness == DEFAULT_DIVIDER.thickness {
		if ws.has_border_width && ws.border_width > 0 {thick = ws.border_width}
		if config.orientation == .Vertical && ws.has_width && ws.width > 0 {thick = ws.width}
		if config.orientation == .Horizontal && ws.has_height && ws.height > 0 {thick = ws.height}
	}
	rad := resolve_widget_radius({}, ws)
	if config.orientation == .Vertical {
		{box({width = fixed(thick), height = grow(), color = col, corner_radius = rad}, id, ctx)}
		return
	}
	if label == "" {
		{box({width = grow(), height = fixed(thick), color = col, corner_radius = rad}, id, ctx)}
		return
	}
	if open_box({
		width            = grow(),
		padding          = ws.has_padding ? ws.padding : Insets{},
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 10,
	}, id, ctx) {
		{box({width = grow(), height = fixed(thick), color = col, corner_radius = rad}, nil, ctx)}
		ink := resolve_widget_text_color(ws, palette.color_text_secondary, false)
		text(label, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_DIVIDER.font_size, ws), color = ink}, ctx)
		{box({width = grow(), height = fixed(thick), color = col, corner_radius = rad}, nil, ctx)}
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
	ws := resolve_widget_style(.Card, ctx)
	style := config.box
	def_card := DEFAULT_CARD
	apply_widget_box_defaults(&style, def_card.box, ws)
	style.clip = {horizontal = true, vertical = true}
	if style.color == nil {style.color = palette.color_menu}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, false); ok {
			style.border = b
		}
	}
	if !open_box(style, id, ctx) {return false}
	if config.title != "" {
		ink := resolve_widget_text_color(ws, palette.color_text_bright, false)
		text(config.title, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_CARD.font_size, ws), color = ink}, ctx)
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
	ws := resolve_widget_style(.Banner, ctx)
	bg, border_fallback: RGBA
	switch config.variant {
	case .Info:
		bg, border_fallback = palette.color_info_fill, palette.color_info
	case .Success:
		bg, border_fallback = palette.color_success_fill, palette.color_success
	case .Warning:
		bg, border_fallback = palette.color_warning_fill, palette.color_warning
	case .Danger:
		bg, border_fallback = palette.color_danger_fill, palette.color_danger
	}
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	def_banner := DEFAULT_BANNER
	apply_widget_box_defaults(&style, def_banner.box, ws)
	if config.color == nil && style.color == nil {style.color = bg}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, border_fallback, false, false); ok {
			style.border = b
		}
	}

	res: Banner_Result
	if !open_box(style, id, ctx) {return res}
	defer close_box(ctx)

	if open_box({width = grow()}, "msg", ctx) {
		ink := resolve_widget_text_color(ws, palette.color_text_bright, false)
		text(message, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_BANNER.font_size, ws), color = ink}, ctx)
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
	ws := resolve_widget_style(.Breadcrumb, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	style.alignment = {y = .Center}
	def_breadcrumb := DEFAULT_BREADCRUMB
	apply_widget_box_defaults(&style, def_breadcrumb.box, ws)
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, false, default_enabled = false); ok {
			style.border = b
		}
	}
	if !open_box(style, id, ctx) {return -1}
	defer close_box(ctx)

	sep := config.separator != "" ? config.separator : "/"
	fsize := resolve_widget_font_size(config.font_size, DEFAULT_BREADCRUMB.font_size, ws)
	ink := resolve_widget_text_color(ws, palette.color_text_bright, false)
	clicked := -1
	for item, idx in items {
		is_last := idx == len(items) - 1
		if is_last {
			text(item, {font_size = fsize, color = ink}, ctx)
		} else {
			bcfg := DEFAULT_BUTTON
			bcfg.variant = .Ghost
			bcfg.height = fixed(24)
			bcfg.padding = {left = 6, right = 6}
			bcfg.font_size = fsize
			bcfg.corner_radius = resolve_widget_radius({}, ws)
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
	ws := resolve_widget_style(.Toolbar, ctx)
	style := config.box
	style.layout_direction = .LeftToRight
	def_toolbar := DEFAULT_TOOLBAR
	apply_widget_box_defaults(&style, def_toolbar.box, ws)
	if style.color == nil {style.color = palette.color_header}
	if style.border == {} {
		if b, ok := resolve_widget_border(ws, palette.color_border, false, false); ok {
			style.border = {width = {bottom = b.width.bottom}, color = b.color}
		}
	}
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
	ws := resolve_widget_style(.Dialog, ctx)
	mcfg := config.modal
	if mcfg.width == DEFAULT_DIALOG.width && ws.has_width && ws.width > 0 {mcfg.width = fixed(ws.width)}
	if mcfg.height == DEFAULT_DIALOG.height && ws.has_height && ws.height > 0 {mcfg.height = fixed(ws.height)}
	if mcfg.padding == DEFAULT_DIALOG.padding && ws.has_padding {mcfg.padding = ws.padding}
	if mcfg.corner_radius == {} {mcfg.corner_radius = resolve_widget_radius({}, ws)}
	if mcfg.color == nil && ws.bg_color != nil {mcfg.color = ws.bg_color}
	if mcfg.border == {} {
		if b, ok := resolve_widget_border(ws, widget_palette(ctx).color_menu_border, false, false); ok {
			mcfg.border = b
		} else if ws.has_border_enabled && !ws.border_enabled {
			mcfg.border = {width = insets(0), color = RGBA{}}
		}
	}
	scope := open_modal(open, mcfg, id, ctx)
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
				ink := resolve_widget_text_color(ws, palette.color_text_bright, false)
				text(config.title, {font_size = resolve_widget_font_size(config.font_size, DEFAULT_DIALOG.font_size, ws), color = ink}, ctx)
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

// ----------------------------------------------------------------------------
// Color Picker (2D Saturation-Value Square + 360° Hue Bar + Optional Alpha Bar)
// ----------------------------------------------------------------------------

Color_Picker_Config :: struct {
	using box:  Box_Config,
	sv_height:  f32,
	bar_height: f32,
	show_alpha: bool,
	disabled:   bool,
}

DEFAULT_COLOR_PICKER :: Color_Picker_Config{
	box = {
		width            = {mode = .Grow},
		layout_direction = .TopToBottom,
		child_gap        = 8,
	},
	sv_height  = 144,
	bar_height = 16,
	show_alpha = true,
}

@(private)
Color_Picker_State :: struct {
	h, s, v:   f32,
	synced:    bool,
	last_rgba: RGBA,
}

@(private)
cp_linear_to_srgb :: proc(c: f32) -> f32 {
	x := clamp(c, 0, 1)
	if x <= 0.0031308 {return x * 12.92}
	return 1.055 * math.pow_f32(x, 1.0 / 2.4) - 0.055
}

@(private)
cp_srgb_to_linear :: proc(c: f32) -> f32 {
	x := clamp(c, 0, 1)
	if x <= 0.04045 {return x / 12.92}
	return math.pow_f32((x + 0.055) / 1.055, 2.4)
}

@(private)
cp_srgb_to_hsv :: proc(r, g, b: f32) -> (h, s, v: f32) {
	cmax := max(r, max(g, b))
	cmin := min(r, min(g, b))
	delta := cmax - cmin
	v = cmax
	s = cmax > 1e-6 ? delta / cmax : 0
	if delta <= 1e-6 {
		h = 0
	} else if cmax == r {
		h = 60.0 * math.mod_f32((g - b) / delta + 6.0, 6.0)
	} else if cmax == g {
		h = 60.0 * ((b - r) / delta + 2.0)
	} else {
		h = 60.0 * ((r - g) / delta + 4.0)
	}
	return
}

@(private)
cp_hsv_to_linear_rgba :: proc(h, s, v, a: f32) -> RGBA {
	hh := math.mod_f32(math.mod_f32(h, 360.0) + 360.0, 360.0)
	c := clamp(v, 0, 1) * clamp(s, 0, 1)
	x := c * (1.0 - abs(math.mod_f32(hh / 60.0, 2.0) - 1.0))
	m := clamp(v, 0, 1) - c
	sr, sg, sb: f32
	switch {
	case hh < 60:  sr, sg, sb = c, x, 0
	case hh < 120: sr, sg, sb = x, c, 0
	case hh < 180: sr, sg, sb = 0, c, x
	case hh < 240: sr, sg, sb = 0, x, c
	case hh < 300: sr, sg, sb = x, 0, c
	case:          sr, sg, sb = c, 0, x
	}
	return {clamp(sr + m, 0, 1), clamp(sg + m, 0, 1), clamp(sb + m, 0, 1), clamp(a, 0, 1)}
}

color_picker :: proc(
	value: ^RGBA,
	config: Color_Picker_Config = DEFAULT_COLOR_PICKER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if value == nil {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	outer := config.box
	outer.layout_direction = .TopToBottom
	if outer.width == {} {outer.width = grow()}
	if outer.child_gap == 0 {outer.child_gap = 8}
	if !open_box(outer, id, ctx) {return false}
	defer close_box(ctx)

	picker_id := get_element_id({}, ctx)
	ps, _ := element_state(Color_Picker_State, picker_id, ctx)
	if ps == nil {return false}

	cur := value^
	if !ps.synced || cur != ps.last_rgba {
		nh, ns, nv := cp_srgb_to_hsv(clamp(cur.r, 0, 1), clamp(cur.g, 0, 1), clamp(cur.b, 0, 1))
		if ns > 1e-4 && nv > 1e-4 {ps.h = nh}
		ps.s = ns
		ps.v = nv
		ps.synced = true
		ps.last_rgba = cur
	}

	palette := widget_palette(ctx)
	sv_h := config.sv_height > 0 ? config.sv_height : 144
	bar_h := config.bar_height > 0 ? config.bar_height : 16
	rim := Border{width = insets(1), color = palette.color_border}
	changed := false

	// 1. 2D Saturation-Value square
	if open_box({
		width  = grow(),
		height = fixed(sv_h),
		border = rim,
		clip   = {horizontal = true, vertical = true},
	}, "sv", ctx) {
		sv_id := get_element_id({}, ctx)
		sv_resp := interact(sv_id, {disabled = config.disabled, pointer_only = true, keep_focus = true, captures_touch_drag = true}, ctx)
		if sv_b, has_b := previous_bounds(sv_id, ctx); !config.disabled && has_b && sv_b.width > 0 && sv_b.height > 0 && (sv_resp.pressed || sv_resp.dragging) {
			ns := clamp((sv_resp.pointer_position.x - sv_b.x) / sv_b.width, 0, 1)
			nv := clamp(1.0 - (sv_resp.pointer_position.y - sv_b.y) / sv_b.height, 0, 1)
			if ns != ps.s || nv != ps.v {
				ps.s = ns
				ps.v = nv
				value^ = cp_hsv_to_linear_rgba(ps.h, ps.s, ps.v, cur.a)
				ps.last_rgba = value^
				changed = true
				request_frame(ctx)
			}
		}

		hue_pure := cp_hsv_to_linear_rgba(ps.h, 1, 1, 1)
		draw_rect({0, 0, 1, 1}, hue_pure, {}, .Normalized, .Background, ctx)
		sat_grad := Gradient{
			kind = .Linear, angle_degrees = 0, count = 2,
			stops = {0 = {color = {1, 1, 1, 1}, offset = 0}, 1 = {color = {1, 1, 1, 0}, offset = 1}},
		}
		draw_rect({0, 0, 1, 1}, sat_grad, {}, .Normalized, .Background, ctx)
		val_grad := Gradient{
			kind = .Linear, angle_degrees = 90, count = 2,
			stops = {0 = {color = {0, 0, 0, 0}, offset = 0}, 1 = {color = {0, 0, 0, 1}, offset = 1}},
		}
		draw_rect({0, 0, 1, 1}, val_grad, {}, .Normalized, .Background, ctx)

		draw_custom(paint_cp_sv_indicator, CP_SV_Paint{s = ps.s, v = ps.v}, .Foreground, ctx)
		apply_draggable_cursor(config.disabled, sv_resp, ctx)
		close_box(ctx)
	}

	// 2. 360° Hue bar
	if open_box({
		width            = grow(),
		height           = fixed(bar_h),
		layout_direction = .LeftToRight,
		border           = rim,
		clip             = {horizontal = true, vertical = true},
	}, "hue", ctx) {
		hue_id := get_element_id({}, ctx)
		hue_resp := interact(hue_id, {disabled = config.disabled, pointer_only = true, keep_focus = true, captures_touch_drag = true}, ctx)
		if hb, has_b := previous_bounds(hue_id, ctx); !config.disabled && has_b && hb.width > 0 && (hue_resp.pressed || hue_resp.dragging) {
			nh := clamp((hue_resp.pointer_position.x - hb.x) / hb.width, 0, 1) * 360.0
			if nh != ps.h {
				ps.h = nh
				value^ = cp_hsv_to_linear_rgba(ps.h, ps.s, ps.v, cur.a)
				ps.last_rgba = value^
				changed = true
				request_frame(ctx)
			}
		}

		g1 := Gradient{
			kind = .Linear, angle_degrees = 0, count = 4,
			stops = {
				{color = {1, 0, 0, 1}, offset = 0},
				{color = {1, 1, 0, 1}, offset = 1.0 / 3.0},
				{color = {0, 1, 0, 1}, offset = 2.0 / 3.0},
				{color = {0, 1, 1, 1}, offset = 1},
			},
		}
		g2 := Gradient{
			kind = .Linear, angle_degrees = 0, count = 4,
			stops = {
				{color = {0, 1, 1, 1}, offset = 0},
				{color = {0, 0, 1, 1}, offset = 1.0 / 3.0},
				{color = {1, 0, 1, 1}, offset = 2.0 / 3.0},
				{color = {1, 0, 0, 1}, offset = 1},
			},
		}
		{box({width = percent(0.5), height = grow(), color = g1}, nil, ctx)}
		{box({width = grow(), height = grow(), color = g2}, nil, ctx)}
		draw_custom(paint_cp_bar_indicator, CP_Bar_Paint{frac = clamp(ps.h / 360.0, 0, 1)}, .Foreground, ctx)
		apply_draggable_cursor(config.disabled, hue_resp, ctx)
		close_box(ctx)
	}

	// 3. Optional Alpha bar
	if config.show_alpha {
		if open_box({
			width  = grow(),
			height = fixed(bar_h),
			color  = palette.color_recessed,
			border = rim,
			clip   = {horizontal = true, vertical = true},
		}, "alpha", ctx) {
			a_id := get_element_id({}, ctx)
			a_resp := interact(a_id, {disabled = config.disabled, pointer_only = true, keep_focus = true, captures_touch_drag = true}, ctx)
			if ab, has_b := previous_bounds(a_id, ctx); !config.disabled && has_b && ab.width > 0 && (a_resp.pressed || a_resp.dragging) {
				na := clamp((a_resp.pointer_position.x - ab.x) / ab.width, 0, 1)
				if na != value.a {
					value.a = na
					ps.last_rgba = value^
					changed = true
					request_frame(ctx)
				}
			}
			opaque := RGBA{value.r, value.g, value.b, 1}
			transp := RGBA{value.r, value.g, value.b, 0}
			ag := Gradient{
				kind = .Linear, angle_degrees = 0, count = 2,
				stops = {0 = {color = transp, offset = 0}, 1 = {color = opaque, offset = 1}},
			}
			draw_rect({0, 0, 1, 1}, ag, {}, .Normalized, .Background, ctx)
			draw_custom(paint_cp_bar_indicator, CP_Bar_Paint{frac = clamp(value.a, 0, 1)}, .Foreground, ctx)
			apply_draggable_cursor(config.disabled, a_resp, ctx)
			close_box(ctx)
		}
	}

	return changed
}

@(private)
CP_SV_Paint :: struct {
	s, v: f32,
}

@(private)
paint_cp_sv_indicator :: proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr) {
	d := cast(^CP_SV_Paint)data
	if bounds.width <= 0 || bounds.height <= 0 {return}
	cx := d.s * bounds.width
	cy := (1.0 - d.v) * bounds.height
	canvas_arc(canvas, {cx, cy}, 6, 0, 2 * math.PI, RGBA{0, 0, 0, 0.85}, 2.0)
	canvas_arc(canvas, {cx, cy}, 4.5, 0, 2 * math.PI, RGBA{1, 1, 1, 1}, 1.6)
}

@(private)
CP_Bar_Paint :: struct {
	frac: f32,
}

@(private)
paint_cp_bar_indicator :: proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr) {
	d := cast(^CP_Bar_Paint)data
	if bounds.width <= 0 || bounds.height <= 0 {return}
	x := d.frac * bounds.width
	canvas_rect(canvas, {x - 2.5, 0, 5, bounds.height}, RGBA{0, 0, 0, 0.85})
	canvas_rect(canvas, {x - 1.5, 1, 3, max(bounds.height - 2, 1)}, RGBA{1, 1, 1, 1})
}

// ----------------------------------------------------------------------------
// Color Picker (2D Saturation-Value Square + 360° Hue Bar + Optional Alpha Bar)
// ----------------------------------------------------------------------------
