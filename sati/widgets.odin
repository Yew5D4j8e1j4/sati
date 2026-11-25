package sati

import CLAY "../clay"

Button_Config :: struct {
	using box:     Box_Config,
	color:         CLAY.Color,
	color_hovered: CLAY.Color,
	color_pressed: CLAY.Color,
	color_focused: CLAY.Color,
	fade:          f32, // color halflife in seconds
}

button_config_default: Button_Config = {
	sizing = {width = CLAY.SizingFixed(160), height = CLAY.SizingFixed(44)},
	child_alignment = {x = .Center, y = .Center},
	corner_radius = corner_radius_all(8),
	color = {48, 46, 84, 255},
	color_hovered = {80, 176, 128, 255},
	color_pressed = {104, 40, 148, 255},
	color_focused = {255, 196, 64, 255},
	fade = 0.04,
}

button :: proc {
	button_with_content,
	button_with_label,
}

@(private)
button_with_label :: proc(
	id: CLAY.ElementId,
	label: string,
	config: Button_Config = button_config_default,
	ui: ^Context = nil,
	label_style: Text_Config = {color = {255, 255, 255, 255}, font_size = 18},
) -> bool {
	button_with_content(id, config, ui)
	text(label, label_style, ui)
	return pointer_clicked(id, ui = ui)
}

@(private, deferred_out = box_close)
button_with_content :: proc(
	id: CLAY.ElementId,
	config: Button_Config = button_config_default,
	ui: ^Context = nil,
) -> ^Context {

	focusable(id, ui)

	target := config.color
	if pointer_hovered(id, ui) {target = config.color_hovered}
	if pointer_held(id, ui) {target = config.color_pressed}
	if keyboard_focused(id, ui) {target = config.color_focused}

	style := config.box
	style.background_color = animate(id, target, config.fade, ANIM_CHANNEL_BUTTON_FILL, ui)

	return box_open(style, id, ui)
}
