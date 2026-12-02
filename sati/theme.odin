package sati

Theme_Name :: enum {
	Gruvbox,
}

Theme_Mode :: enum {
	Dark,
	Light,
}

Theme_Palette :: struct {
	color_background        : RGBA,
	color_recessed          : RGBA,
	color_input             : RGBA,
	color_sidebar           : RGBA,
	color_header            : RGBA,
	color_menu              : RGBA,
	color_surface           : RGBA,
	color_hovered           : RGBA,
	color_pressed           : RGBA,
	color_line              : RGBA,
	color_border            : RGBA,
	color_border_hovered    : RGBA,
	color_menu_border       : RGBA,
	color_text              : RGBA,
	color_text_bright       : RGBA,
	color_text_secondary    : RGBA,
	color_text_muted        : RGBA,
	color_text_subtle       : RGBA,
	color_text_disabled     : RGBA,
	color_accent            : RGBA,
	color_primary           : RGBA,
	color_primary_hovered   : RGBA,
	color_primary_pressed   : RGBA,
	color_accent_border     : RGBA,
	color_accent_text       : RGBA,
	color_selected          : RGBA,
	color_selected_border   : RGBA,
	color_selection_inactive: RGBA,
	color_focus_border      : RGBA,
	color_text_selection    : RGBA,
	color_danger            : RGBA,
	color_danger_border     : RGBA,
	color_danger_fill       : RGBA,
	color_danger_hovered    : RGBA,
	color_danger_pressed    : RGBA,
	color_folder            : RGBA,
	color_scroll_thumb      : RGBA,
}

Theme :: struct {
	dark, light: Theme_Palette,
}

GRUVBOX :: Theme{
	dark = {
		color_background         = {40, 40, 40, 255},
		color_recessed           = {29, 32, 33, 255},
		color_input              = {33, 33, 32, 255},
		color_sidebar            = {36, 36, 36, 255},
		color_header             = {44, 43, 41, 255},
		color_menu               = {48, 46, 43, 255},
		color_surface            = {50, 48, 47, 255},
		color_hovered            = {64, 60, 54, 255},
		color_pressed            = {33, 31, 29, 255},
		color_line               = {69, 64, 57, 255},
		color_border             = {80, 73, 69, 255},
		color_border_hovered     = {113, 102, 87, 255},
		color_menu_border        = {102, 92, 84, 255},
		color_text               = {235, 219, 178, 255},
		color_text_bright        = {251, 241, 199, 255},
		color_text_secondary     = {189, 174, 147, 255},
		color_text_muted         = {168, 153, 132, 255},
		color_text_subtle        = {146, 131, 116, 255},
		color_text_disabled      = {113, 105, 94, 255},
		color_accent             = {169, 182, 101, 255},
		color_primary            = {69, 75, 53, 255},
		color_primary_hovered    = {83, 92, 60, 255},
		color_primary_pressed    = {51, 58, 39, 255},
		color_accent_border      = {104, 115, 72, 255},
		color_accent_text        = {220, 227, 176, 255},
		color_selected           = {53, 59, 43, 255},
		color_selected_border    = {89, 99, 67, 255},
		color_selection_inactive = {56, 54, 50, 255},
		color_focus_border       = {131, 165, 152, 255},
		color_text_selection     = {66, 91, 85, 255},
		color_danger             = {223, 155, 143, 255},
		color_danger_border      = {166, 93, 81, 255},
		color_danger_fill        = {58, 42, 39, 255},
		color_danger_hovered     = {75, 48, 44, 255},
		color_danger_pressed     = {48, 33, 31, 255},
		color_folder             = {216, 166, 87, 255},
		color_scroll_thumb       = {89, 83, 75, 255},
	},
	light = {
		color_background         = {251, 241, 199, 255},
		color_recessed           = {220, 205, 169, 255},
		color_input              = {234, 220, 183, 255},
		color_sidebar            = {240, 227, 190, 255},
		color_header             = {231, 218, 190, 255},
		color_menu               = {245, 232, 197, 255},
		color_surface            = {239, 225, 183, 255},
		color_hovered            = {229, 215, 175, 255},
		color_pressed            = {216, 202, 163, 255},
		color_line               = {210, 195, 155, 255},
		color_border             = {178, 161, 134, 255},
		color_border_hovered     = {139, 123, 98, 255},
		color_menu_border        = {155, 137, 110, 255},
		color_text               = {60, 56, 54, 255},
		color_text_bright        = {40, 40, 40, 255},
		color_text_secondary     = {80, 73, 69, 255},
		color_text_muted         = {102, 92, 84, 255},
		color_text_subtle        = {117, 105, 82, 255},
		color_text_disabled      = {133, 121, 96, 255},
		color_accent             = {98, 109, 54, 255},
		color_primary            = {217, 217, 173, 255},
		color_primary_hovered    = {204, 208, 158, 255},
		color_primary_pressed    = {189, 194, 139, 255},
		color_accent_border      = {133, 140, 82, 255},
		color_accent_text        = {63, 72, 42, 255},
		color_selected           = {224, 225, 179, 255},
		color_selected_border    = {146, 152, 98, 255},
		color_selection_inactive = {231, 220, 185, 255},
		color_focus_border       = {48, 107, 96, 255},
		color_text_selection     = {184, 208, 189, 255},
		color_danger             = {140, 62, 52, 255},
		color_danger_border      = {162, 93, 80, 255},
		color_danger_fill        = {243, 218, 208, 255},
		color_danger_hovered     = {236, 202, 188, 255},
		color_danger_pressed     = {226, 186, 170, 255},
		color_folder             = {148, 105, 39, 255},
		color_scroll_thumb       = {170, 154, 125, 255},
	},
}

Theme_Selection :: union {Theme_Name, Theme_Mode}

// Set a theme name, a mode, or both. Unspecified values stay unchanged.
set_theme :: proc(selection: Theme_Selection, mode: Maybe(Theme_Mode) = nil, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil {
		log_error("Sati: cannot set theme", "the context is unavailable", "")
		return
	}
	previous_name, previous_mode := state.theme_name, state.theme_mode
	switch value in selection {
	case Theme_Name:
		state.theme_name = value
	case Theme_Mode:
		state.theme_mode = value
	}
	if value, ok := mode.?; ok {state.theme_mode = value}
	if state.theme_name != previous_name || state.theme_mode != previous_mode {request_frame(ui)}
}

// Read the active palette for custom widgets and surfaces.
get_palette :: proc(ui: ^Context = nil) -> Theme_Palette {
	state := get_context_state(ui)
	if state == nil {
		log_error("Sati: cannot get theme", "the context is unavailable", "")
		return {}
	}
	switch state.theme_name {
	case .Gruvbox:
		return state.theme_mode == .Dark ? GRUVBOX.dark : GRUVBOX.light
	}
	unreachable()
}
