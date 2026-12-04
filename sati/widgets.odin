package sati

Control_Colors :: struct {
	color_hovered, color_pressed, color_focused, color_focus_border: Color,
}

Button_Config :: struct {
	using box: Box_Config,
	using interaction: Interaction_Config,
	using colors: Control_Colors,
}

BUTTON_DEFAULT :: Button_Config{
	height    = {mode = .Fixed, value = 32},
	padding   = {left = 13, right = 13, top = 1, bottom = 1},
	alignment = {x = .Center, y = .Center},
}
button :: proc(label: string, config: Button_Config = BUTTON_DEFAULT, id: ID = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)
	response := interact(element, config.interaction, ctx)
	style, foreground, border_color := resolve_button_style(config, get_palette(ctx), response)
	border := [1]Border{{width = insets(1), color = border_color}}
	if len(style.border) == 0 {style.border = border[:]}
	if !configure_open_element(state, style) {return false}
	if label != "" {text(label, {color = foreground, font_size = 12}, ctx)}
	return response.activated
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
