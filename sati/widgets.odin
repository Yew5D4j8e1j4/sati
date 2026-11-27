package sati

import CLAY "../clay"

// Unset size, alignment, radius, motion, and colors use the button defaults.
Button_Config :: struct {
	using box:          Box_Config,
	color_hovered:     Color,
	color_pressed:     Color,
	color_focused:     Color, // Optional focus fill override; nil leaves the fill alone.
	color_focus_border: Color, // Nil uses the theme. Transparent disables the ring.
	motion:            Maybe(Motion),
	activate_on:       Activation_Trigger,
	click_count:       u8, // Mouse clicks per activation; 0 defaults to 1. Keyboard is unchanged.
	disabled:          bool,
	icon:              Image_Handle, // Foreground icon, separate from the box's background image.
	icon_size:         f32, // Square size in layout units; 0 defaults to 18.
}

button_config_default: Button_Config = {
	sizing = {width = 160, height = 44},
	child_alignment = {x = .Center, y = .Center},
	corner_radius = all(8),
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
	button_icon(config, ui)
	if len(label) > 0 {text(label, label_style, ui)}
	return activated(element, ui)
}

@(private, deferred_out = box_close)
button_with_content :: proc(
	config: Button_Config = button_config_default,
	id: ID = {},
	ui: ^Context = nil,
) -> ^Context {
	open_button(config, id, ui)
	button_icon(config, ui)
	return get_state(ui).owner
}

@(private)
button_icon :: proc(config: Button_Config, ui: ^Context) {
	if config.icon == INVALID_IMAGE_HANDLE {return}
	size := config.icon_size > 0 ? config.icon_size : 18
	{box({width = size, height = size, image = config.icon}, ui = ui)}
}

// Draw themed text without registering a focus or pointer target.
label :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	text(value, config, ui)
}

@(private)
open_button :: proc(config: Button_Config, id: ID, ui: ^Context) -> CLAY.ElementId {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(id)

	theme := theme_get(ui)
	focused := !config.disabled && keyboard_focused(element, ui)
	target := config.color != nil ? config.color : Color(theme.color_surface)
	if focused && config.color_focused != nil {target = config.color_focused}
	pressed := !config.disabled &&
		(pointer_held(element, ui) || keyboard_activation_held(&state.interaction.focus, {element.id}))
	if pressed {
		target = config.color_pressed != nil ? config.color_pressed : Color(theme.color_pressed)
	}

	style := button_box_config(config.box)
	if config.icon != INVALID_IMAGE_HANDLE && style.child_gap == nil {
		style.child_gap = 8
	}
	if config.disabled {
		// The tint covers the background image, icon, and label alike.
		tint := theme.color_background
		tint.a = 160
		style.overlay_color = tint
	}
	if focused {
		color := config.color_focus_border != nil ? config.color_focus_border : Color(theme.color_focus_border)
		if solid, ok := color.(Solid_Color); !ok || solid.a > 0 {
			style.border = button_focus_border(style.border, color)
		}
	}
	motion := config.motion.? or_else (button_config_default.motion.? or_else SNAPPY)
	if motion == INSTANT {
		style.color = target
	} else {
		style.color = animate(target, motion, id = element, ui = ui)
	}
	// Hover is an immediate override, never an animation target. Leaving it
	// reveals the underlying fill without animating away from the hover color.
	if !config.disabled && !pressed && !(focused && config.color_focused != nil) &&
	   pointer_hovered(element, ui) {
		style.color = config.color_hovered != nil ? config.color_hovered : Color(theme.color_hovered)
	}

	configure_box(state, style)
	activation := Activation_Policy{trigger = config.activate_on, click_count = config.click_count}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index,
		activation, disabled = config.disabled)
	return element
}

@(private)
button_box_config :: proc(box: Box_Config) -> Box_Config {
	style := box
	if style.width == nil {style.width = button_config_default.width}
	if style.height == nil {style.height = button_config_default.height}
	if style.child_alignment.x == nil {style.child_alignment.x = button_config_default.child_alignment.x}
	if style.child_alignment.y == nil {style.child_alignment.y = button_config_default.child_alignment.y}
	if style.corner_radius == nil {style.corner_radius = button_config_default.corner_radius}
	return style
}

// Draw an animated on/off checkbox. Returns true if the value changed.
// The whole row is a single focus stop and activates like a button.
checkbox :: proc(label: string, checked: ^bool, id: ID = {}, ui: ^Context = nil) -> bool {
	assert(checked != nil)
	box({layout_direction = .LeftToRight, child_gap = 8, child_alignment = {y = .Center}}, id, ui)
	focusable(ui = ui)
	changed := activated(ui = ui)
	if changed {checked^ = !checked^}

	state := get_state(ui)
	element := resolve_element_id(state, {})
	theme := theme_get(ui)
	on := animate(checked^, spring(0.2, bounce = 0.15), id = element, ui = ui)
	held := pointer_held(element, ui) || keyboard_activation_held(&state.interaction.focus, {element.id})
	knob := animate(held ? 32.0 : 24.0, spring(0.18), id = element, ui = ui)
	off := pointer_hovered(element, ui) ? theme.color_hovered : theme.color_surface
	track := Box_Config{
		width = 56, height = 30, padding = 3,
		child_alignment = {y = .Center}, corner_radius = 15,
		color = off + (theme.color_accent - off) * clamp(on, 0, 1),
		border = Border{width = 1, color = theme.color_border},
	}
	if keyboard_focused(element, ui) {
		track.border = button_focus_border(track.border, theme.color_focus_border)
	}
	{
		box(track, ui = ui)
		{box({width = clamp(on, 0, 1) * max(50 - knob, 0), height = 24}, ui = ui)}
		{
			box({
				width = knob, height = 24, corner_radius = 12,
				color = theme.color_text,
				shadow = Shadow{color = {0, 0, 0, 110}, offset = {0, 2}, blur = 6},
			}, ui = ui)
		}
	}
	text(label, {font_size = 16}, ui)
	return changed
}

@(private)
button_focus_border :: proc(border: Borders, color: Color) -> Border_List {
	layers := resolve_borders(border)
	if layers.count < len(layers.items) {
		layers.items[layers.count] = {width = 2, color = color}
		layers.count += 1
	} else {
		// A full border list has no room for a ring: recolor the outermost layer.
		outer := 0
		for index in 1 ..< layers.count {
			if layers.items[index].inset < layers.items[outer].inset {outer = index}
		}
		layers.items[outer].color = color
	}
	return layers
}
