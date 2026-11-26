package sati

import CLAY "../clay"

Button_Config :: struct {
	using box:     Box_Config,
	color:         CLAY.Color,
	color_hovered: CLAY.Color,
	color_pressed: CLAY.Color,
	color_focused: CLAY.Color,
	motion:        Motion,
}

button_config_default: Button_Config = {
	sizing = {width = CLAY.SizingFixed(160), height = CLAY.SizingFixed(44)},
	child_alignment = {x = .Center, y = .Center},
	corner_radius = all(8),
	color = {48, 46, 84, 255},
	color_hovered = {80, 176, 128, 255},
	color_pressed = {104, 40, 148, 255},
	color_focused = {255, 196, 64, 255},
	motion = SNAPPY,
}

button :: proc {
	button_with_content,
	button_with_label,
}

@(private)
button_with_label :: proc(
	label: string,
	config: Button_Config = button_config_default,
	id: CLAY.ElementId = {},
	ui: ^Context = nil,
	label_style: Text_Config = {color = {255, 255, 255, 255}, font_size = 18},
) -> bool {
	element := open_button(config, id, ui)
	defer box_close(ui)
	text(label, label_style, ui)
	return pointer_clicked(element, ui = ui)
}

@(private, deferred_out = box_close)
button_with_content :: proc(
	config: Button_Config = button_config_default,
	id: CLAY.ElementId = {},
	ui: ^Context = nil,
) -> ^Context {
	open_button(config, id, ui)
	return get_state(ui).owner
}

@(private)
open_button :: proc(config: Button_Config, id: CLAY.ElementId, ui: ^Context) -> CLAY.ElementId {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(id)

	target := config.color
	if pointer_hovered(element, ui) {target = config.color_hovered}
	if pointer_held(element, ui) {target = config.color_pressed}
	if keyboard_focused(element, ui) {target = config.color_focused}

	style := config.box
	style.background_color = animate(target, config.motion, id = element, ui = ui)

	configure_box(state, style)
	focusable(element, ui)
	return element
}
