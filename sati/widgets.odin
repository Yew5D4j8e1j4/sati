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
	height = {mode = .Fixed, value = 32},
	padding = {left = 13, right = 13, top = 1, bottom = 1},
	alignment = {x = .Center, y = .Center},
}

button :: proc(label: string, config: Button_Config = BUTTON_DEFAULT, id: ID = {}, ui_context: ^Context = nil, site := #caller_location) -> bool {
	state := require_frame_state(ui_context)
	if state == nil {return false}
	index := frame_add_element(state, id, site)
	if index == 0 {return false}
	element := Element_ID{state.layout.building.elements[index].id}
	response := interact(element, config.interaction, ui_context)
	border: [1]Border
	style, foreground := resolve_button_style(config, get_palette(ui_context), response, &border)
	configure_box(state, index, style)
	if state.layout.layout_failed {return false}
	if label != "" {
		parent := state.layout.open
		state.layout.open = index
		defer state.layout.open = parent
		text(label, {color = foreground, font_size = 12}, ui_context)
	}
	return response.activated
}

@(private)
resolve_button_style :: proc(
	config: Button_Config,
	theme: Theme_Palette,
	response: Response,
	default_border: ^[1]Border,
) -> (Box_Config, RGBA) {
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
	if response.focused {
		focus: Color = theme.color_focus_border
		if config.color_focus_border != nil {focus = config.color_focus_border}
		default_border[0] = {width = insets(1), color = focus}
		style.border = default_border[:]
	} else if len(style.border) == 0 {
		default_border[0] = {width = insets(1), color = border}
		style.border = default_border[:]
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
