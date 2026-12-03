package sati

import CLAY "vendor/clay"

Control_Colors :: struct {
	color_hovered, color_pressed, color_focused, color_focus_border: Color,
}

Button_Config :: struct {
	using box: Box_Config,
	using interaction: Interaction_Config,
	using colors: Control_Colors,
}

button :: proc(label: string, config: Button_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(state, id)
	if element.id == 0 {return false}
	response := interact(element, config.interaction, ui)
	style, foreground := resolve_button_style(config, get_palette(ui), response)
	configure_box(state, style)
	defer box_close(ui)
	if state.layout.layout_failed {return false}
	if label != "" {text(label, {color = foreground, font_size = 12}, ui)}
	return response.activated
}

@(private)
resolve_button_style :: proc(
	config: Button_Config,
	theme: Theme_Palette,
	response: Response,
) -> (Box_Config, RGBA) {
	style := config.box
	if style.width == nil {style.width = fit()}
	if style.height == nil {style.height = 32}
	if style.padding == nil {
		style.padding = Padding{left = 13, right = 13, top = 1, bottom = 1}
	}
	style.child_alignment.x = style.child_alignment.x.? or_else .Center
	style.child_alignment.y = style.child_alignment.y.? or_else .Center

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
	if response.focused {
		focus: Color = theme.color_focus_border
		if config.color_focus_border != nil {focus = config.color_focus_border}
		style.border = Border{width = 1, color = focus}
	} else if style.border == nil {
		style.border = Border{width = 1, color = border}
	}
	return style, foreground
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
