package sati

import CLAY "../clay"


ButtonConfig :: struct {
	using box: Box_Config,
	color_hovered: CLAY.Color,
	color_pressed: CLAY.Color,
	color_clicked: CLAY.Color,
}

@(deferred_out = box_close)
button :: proc(id: CLAY.ElementId, config: ButtonConfig,
	ui: ^Context = nil) -> ^Context {

	state := get_state(ui)
	focus_register(state, id)

	style := config.box
	if pointer_hovered(id, ) {style.backgroundColor = config.color_hovered}
	if pointer_held(id, ) {style.backgroundColor = config.color_pressed}

	return box_open(style, id, ui)
}
