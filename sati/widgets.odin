package sati

import CLAY "../clay"


ButtonConfig :: struct {
	using box:     Box_Config,
	color:         CLAY.Color,
	color_hovered: CLAY.Color,
	color_pressed: CLAY.Color,
	color_clicked: CLAY.Color,
}

default_button_config : ButtonConfig = {
	sizing = {
		width  = {kind = .Fixed, value = 160},
		height = {kind = .Fixed, value = 44},
	},
	childAlignment = {x = .Center, y = .Center},
	cornerRadius  = {8, 8, 8, 8},
	color         = {48, 46, 84, 255},
	color_hovered = {80, 176, 128, 255},
	color_pressed = {104, 40, 148, 255},
}

@(deferred_out = box_close)
button :: proc(id: CLAY.ElementId, config: ButtonConfig,
	ui: ^Context = nil) -> ^Context {

	state := get_state(ui)
	focus_register(state, id)

	style := config.box
	style.backgroundColor = config.color
	if pointer_hovered(id, ui) {style.backgroundColor = config.color_hovered}
	if pointer_held(id, ui) {style.backgroundColor = config.color_pressed}

	return box_open(style, id, ui)
}
