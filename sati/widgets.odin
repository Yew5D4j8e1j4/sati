package sati

import CLAY "../clay"

Button_Config :: struct {
	using box:     Box_Config,
	color_hovered: Color,
	color_pressed: Color,
	color_focused: Color,
	motion:        Motion,
	activate_on:   Activation_Trigger,
	click_count:   u8, // Mouse clicks per activation; 0 defaults to 1. Keyboard is unchanged.
}

button_config_default: Button_Config = {
	sizing = {width = 160, height = 44},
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
	id: ID = {},
	ui: ^Context = nil,
	label_style: Text_Config = {},
) -> bool {
	element := open_button(config, id, ui)
	defer box_close(ui)
	text(label, label_style, ui)
	return activated(element, ui)
}

@(private, deferred_out = box_close)
button_with_content :: proc(
	config: Button_Config = button_config_default,
	id: ID = {},
	ui: ^Context = nil,
) -> ^Context {
	open_button(config, id, ui)
	return get_state(ui).owner
}

@(private)
open_button :: proc(config: Button_Config, id: ID, ui: ^Context) -> CLAY.ElementId {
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
	if keyboard_activation_held(&state.interaction.focus, {element.id}) {target = config.color_pressed}

	style := config.box
	if config.motion == INSTANT {
		style.color = target
	} else {
		style.color = animate(target, config.motion, id = element, ui = ui)
	}

	configure_box(state, style)
	activation := Activation_Policy{trigger = config.activate_on, click_count = config.click_count}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index, activation)
	return element
}
