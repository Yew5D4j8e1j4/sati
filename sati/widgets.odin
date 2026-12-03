package sati

import CLAY "../clay"

Widget_Settings :: struct {
	button_padding: u16,
	control_height, button_width, corner_radius, border_width, focus_width, icon_size: f32,
	button_font_size: u16,
	button_font: Font,
	motion: Motion,
}

WIDGETS_DEFAULT :: Widget_Settings{
	button_padding = 13, control_height = 32, corner_radius = 0,
	border_width = 1, focus_width = 1, icon_size = 14, button_font_size = 12, motion = SNAPPY,
}

get_widget_settings :: proc(ui: ^Context = nil) -> ^Widget_Settings {
	state := get_context_state(ui)
	return state != nil ? &state.widgets : nil
}

Control_Colors :: struct {
	color_hovered, color_pressed, color_focused, color_focus_border: Color,
}

Button_Variant :: enum { Default, Primary, Ghost, Destructive }

Button_Config :: struct {
	variant: Button_Variant,
	selected: Maybe(bool),
	using box: Box_Config,
	icon: Image_Handle,
	icon_size: Maybe(f32),
	using interaction: Interaction_Config,
	using colors: Control_Colors,
	motion: Maybe(Motion),
}

button :: proc(label: string, config: Button_Config = {}, id: ID = {}, ui: ^Context = nil,
	label_style: Text_Config = {}) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(state, id)
	if element.id == 0 {return false}
	response := interact(element, config.interaction, ui)
	settings, theme := state.widgets, get_palette(ui)
	style := config.box
	if style.width == nil {style.width = settings.button_width > 0 ? Sizing_Axis(settings.button_width) : fit()}
	if style.height == nil {style.height = settings.control_height}
	if style.padding == nil {style.padding = Padding{left = settings.button_padding, right = settings.button_padding, top = 1, bottom = 1}}
	if style.child_alignment.x == nil {style.child_alignment.x = .Center}
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.child_gap == nil {style.child_gap = 8}
	fill, border, foreground := button_colors(theme, config.variant, config.selected.? or_else false,
		config.disabled, response.hovered, response.held)
	target: Color = fill
	if !config.disabled {
		if response.held && config.color_pressed != nil {target = config.color_pressed}
		else if response.focused && config.color_focused != nil {target = config.color_focused}
		else if response.hovered && config.color_hovered != nil {target = config.color_hovered}
		else if !response.held && !response.hovered && config.color != nil {target = config.color}
	}
	motion := config.motion.? or_else (settings.motion == INSTANT ? INSTANT : tween(response.held ? 0.035 : 0.110))
	style.color = animate(target, motion, id = element, ui = ui)
	if style.border == nil {style.border = Border{width = settings.border_width, color = border}}
	if response.focused {
		focus: Color = theme.color_focus_border
		if config.color_focus_border != nil {focus = config.color_focus_border}
		style.border = Border{width = settings.focus_width, color = focus}
	}
	configure_box(state, style)
	defer box_close(ui)
	if state.layout.layout_failed {return false}
	if config.icon != INVALID_IMAGE_HANDLE {
		size := config.icon_size.? or_else settings.icon_size
		{box({width = size, height = size, image = config.icon, overlay_color = foreground}, ui = ui)}
	}
	if label != "" {
		text_style := label_style
		if text_style.color == nil {text_style.color = foreground}
		if text_style.font == FONT_DEFAULT {text_style.font = settings.button_font}
		if text_style.font_size == 0 {text_style.font_size = settings.button_font_size}
		text(label, text_style, ui)
	}
	return response.activated
}

@(private)
button_colors :: proc(theme: Theme_Palette, variant: Button_Variant, selected, disabled, hovered, pressed: bool) ->
	(fill, border, label: RGBA) {
	if disabled {return theme.color_sidebar, theme.color_line, theme.color_text_disabled}
	if selected {
		fill = hovered ? theme.color_primary : theme.color_selected
		return fill, theme.color_accent_border, theme.color_accent_text
	}
	switch variant {
	case .Default:
		fill, border, label = theme.color_surface, theme.color_border, theme.color_text
		if hovered {fill, border, label = theme.color_hovered, theme.color_border_hovered, theme.color_text_bright}
		if pressed {fill, border = theme.color_pressed, theme.color_menu_border}
	case .Primary:
		fill, border, label = theme.color_primary, theme.color_accent_border, theme.color_accent_text
		if hovered {fill, border = theme.color_primary_hovered, theme.color_accent}
		if pressed {fill = theme.color_primary_pressed}
	case .Ghost:
		label = theme.color_text_secondary
		if hovered {fill, border, label = theme.color_surface, theme.color_line, theme.color_text}
		if pressed {fill = theme.color_pressed}
	case .Destructive:
		fill, border, label = theme.color_danger_fill, theme.color_danger_border, theme.color_danger
		if hovered {fill = theme.color_danger_hovered}
		if pressed {fill = theme.color_danger_pressed}
	}
	return
}
