package sati

Theme_Name :: enum {
	Gruvbox,
}

Theme_Mode :: enum {
	Dark,
	Light,
}

Theme_Palette :: struct {
	color_background:   Solid_Color,
	color_surface:      Solid_Color,
	color_primary:      Solid_Color,
	color_accent:       Solid_Color,
	color_text:         Solid_Color,
	color_border:       Solid_Color,
	color_hovered:      Solid_Color,
	color_pressed:      Solid_Color,
	color_focus_border: Solid_Color,
}

Theme :: struct {
	dark, light: Theme_Palette,
}

GRUVBOX :: Theme{
	dark = {
		color_background   = {40, 40, 40, 255},
		color_surface      = {60, 56, 54, 255},
		color_primary      = {184, 187, 38, 255},
		color_accent       = {131, 165, 152, 255},
		color_text         = {235, 219, 178, 255},
		color_border       = {124, 111, 100, 255},
		color_hovered      = {80, 73, 69, 255},
		color_pressed      = {102, 92, 84, 255},
		color_focus_border = {131, 165, 152, 255},
	},
	light = {
		color_background   = {251, 241, 199, 255},
		color_surface      = {235, 219, 178, 255},
		color_primary      = {121, 116, 14, 255},
		color_accent       = {7, 102, 120, 255},
		color_text         = {60, 56, 54, 255},
		color_border       = {146, 131, 116, 255},
		color_hovered      = {213, 196, 161, 255},
		color_pressed      = {189, 174, 147, 255},
		color_focus_border = {7, 102, 120, 255},
	},
}

Theme_Selection :: union {Theme_Name, Theme_Mode}

// Set a theme name, a mode, or both. Unspecified values stay unchanged.
theme_set :: proc(selection: Theme_Selection, mode: Maybe(Theme_Mode) = nil, ui: ^Context = nil) {
	state := get_state(ui)
	switch value in selection {
	case Theme_Name:
		state.theme_name = value
	case Theme_Mode:
		state.theme_mode = value
	}
	if value, ok := mode.?; ok {state.theme_mode = value}
}

// Read the active palette for custom widgets and surfaces.
theme_get :: proc(ui: ^Context = nil) -> Theme_Palette {
	state := get_state(ui)
	switch state.theme_name {
	case .Gruvbox:
		return state.theme_mode == .Dark ? GRUVBOX.dark : GRUVBOX.light
	}
	unreachable()
}
