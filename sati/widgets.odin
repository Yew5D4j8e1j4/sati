package sati

import CLAY "../clay"

Button_Config :: struct {
	using box:     Box_Config,
	color:         CLAY.Color,
	color_hovered: CLAY.Color,
	color_pressed: CLAY.Color,
	color_clicked: CLAY.Color,
}

button_config_default: Button_Config = {
	sizing = {
		width  = {kind = .Fixed, value = 160},
		height = {kind = .Fixed, value = 44},
	},
	child_alignment = {x = .Center, y = .Center},
	corner_radius   = {8, 8, 8, 8},
	color           = {48, 46, 84, 255},
	color_hovered   = {80, 176, 128, 255},
	color_pressed   = {104, 40, 148, 255},
}

@(deferred_out = box_close)
button :: proc(id: CLAY.ElementId, config: Button_Config,
	ui: ^Context = nil) -> ^Context {

	state := get_state(ui)
	focus_register(state, id)

	style := config.box
	style.background_color = config.color
	if pointer_hovered(id, ui) {style.background_color = config.color_hovered}
	if pointer_held(id, ui) {style.background_color = config.color_pressed}

	return box_open(style, id, ui)
}
