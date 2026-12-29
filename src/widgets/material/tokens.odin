package material

import sati "../.."

// Material Design 3 Design Tokens:
// - Color_Scheme (full M3 2023+ role set including 5 surface_container tiers)
// - Type_Role / Type_Spec (all 15 M3 typography scale roles)
// - Shape_Token (None..Full)
// - Elevation_Level (Level 0..5 with tonal surface + dual ambient/key shadows)
// - State_Layer opacities (hover 8%, focus 12%, press 10%, drag 16%)

Color_Scheme :: struct {
	is_dark: bool,

	// Primary
	primary:              sati.RGBA,
	on_primary:           sati.RGBA,
	primary_container:    sati.RGBA,
	on_primary_container: sati.RGBA,

	// Secondary
	secondary:              sati.RGBA,
	on_secondary:           sati.RGBA,
	secondary_container:    sati.RGBA,
	on_secondary_container: sati.RGBA,

	// Tertiary
	tertiary:              sati.RGBA,
	on_tertiary:           sati.RGBA,
	tertiary_container:    sati.RGBA,
	on_tertiary_container: sati.RGBA,

	// Error
	error:              sati.RGBA,
	on_error:           sati.RGBA,
	error_container:    sati.RGBA,
	on_error_container: sati.RGBA,

	// Surface & Surface Containers (M3 tonal elevation roles)
	surface_dim:               sati.RGBA,
	surface:                   sati.RGBA,
	surface_bright:            sati.RGBA,
	surface_container_lowest:  sati.RGBA,
	surface_container_low:     sati.RGBA,
	surface_container:         sati.RGBA,
	surface_container_high:    sati.RGBA,
	surface_container_highest: sati.RGBA,

	// On Surface & Outlines
	on_surface:         sati.RGBA,
	on_surface_variant: sati.RGBA,
	outline:            sati.RGBA,
	outline_variant:    sati.RGBA,

	// Inverse & Utility
	inverse_surface:    sati.RGBA,
	inverse_on_surface: sati.RGBA,
	inverse_primary:    sati.RGBA,
	scrim:              sati.RGBA,
	shadow:             sati.RGBA,
}

// M3 Contrast Levels (Standard 0.0, Medium 0.5, High 1.0).
Contrast_Level :: enum u8 {
	Standard,
	Medium,
	High,
}

// Baseline Material 3 purple seed (#6750A4).
M3_BASELINE_SEED :: u32(0x6750A4)

// Generate a complete M3 Color_Scheme from a single seed color and contrast level.
scheme_from_seed :: proc(
	seed: sati.RGBA,
	dark: bool,
	variant: Scheme_Variant = .Tonal_Spot,
	contrast: Contrast_Level = .Standard,
) -> Color_Scheme {
	src := hct_from_rgba(seed)

	primary_pal, secondary_pal, tertiary_pal, neutral_pal, neutral_var_pal: Tonal_Palette
	error_pal := Tonal_Palette{hue = 25.0, chroma = 84.0}

	switch variant {
	case .Tonal_Spot:
		primary_pal     = {hue = src.hue, chroma = max(src.chroma, 36.0)}
		secondary_pal   = {hue = src.hue, chroma = 16.0}
		tertiary_pal    = {hue = sanitize_degrees(src.hue + 60.0), chroma = 24.0}
		neutral_pal     = {hue = src.hue, chroma = 6.0}
		neutral_var_pal = {hue = src.hue, chroma = 8.0}
	case .Neutral:
		primary_pal     = {hue = src.hue, chroma = 12.0}
		secondary_pal   = {hue = src.hue, chroma = 8.0}
		tertiary_pal    = {hue = src.hue, chroma = 16.0}
		neutral_pal     = {hue = src.hue, chroma = 2.0}
		neutral_var_pal = {hue = src.hue, chroma = 2.0}
	case .Vibrant:
		primary_pal     = {hue = src.hue, chroma = 200.0}
		secondary_pal   = {hue = sanitize_degrees(src.hue + 18.0), chroma = 24.0}
		tertiary_pal    = {hue = sanitize_degrees(src.hue + 35.0), chroma = 32.0}
		neutral_pal     = {hue = src.hue, chroma = 10.0}
		neutral_var_pal = {hue = src.hue, chroma = 12.0}
	case .Monochrome:
		primary_pal     = {hue = src.hue, chroma = 0.0}
		secondary_pal   = {hue = src.hue, chroma = 0.0}
		tertiary_pal    = {hue = src.hue, chroma = 0.0}
		neutral_pal     = {hue = src.hue, chroma = 0.0}
		neutral_var_pal = {hue = src.hue, chroma = 0.0}
	case .Fidelity:
		primary_pal     = {hue = src.hue, chroma = src.chroma}
		secondary_pal   = {hue = src.hue, chroma = max(src.chroma - 32.0, src.chroma * 0.5)}
		tertiary_pal    = {hue = sanitize_degrees(src.hue + 60.0), chroma = max(src.chroma * 0.65, 24.0)}
		neutral_pal     = {hue = src.hue, chroma = src.chroma / 8.0}
		neutral_var_pal = {hue = src.hue, chroma = src.chroma / 8.0 + 4.0}
	}

	if dark {
		p_tone: f64 = contrast == .High ? 90 : (contrast == .Medium ? 85 : 80)
		on_p_tone: f64 = contrast == .High ? 0 : (contrast == .Medium ? 10 : 20)
		out_tone: f64 = contrast == .High ? 80 : (contrast == .Medium ? 70 : 60)
		out_var_tone: f64 = contrast == .High ? 60 : (contrast == .Medium ? 45 : 30)
		return Color_Scheme{
			is_dark                   = true,
			primary                   = tonal_palette_tone(primary_pal, p_tone),
			on_primary                = tonal_palette_tone(primary_pal, on_p_tone),
			primary_container         = tonal_palette_tone(primary_pal, 30),
			on_primary_container      = tonal_palette_tone(primary_pal, contrast == .High ? 100 : 90),
			secondary                 = tonal_palette_tone(secondary_pal, p_tone),
			on_secondary              = tonal_palette_tone(secondary_pal, on_p_tone),
			secondary_container       = tonal_palette_tone(secondary_pal, 30),
			on_secondary_container    = tonal_palette_tone(secondary_pal, contrast == .High ? 100 : 90),
			tertiary                  = tonal_palette_tone(tertiary_pal, p_tone),
			on_tertiary               = tonal_palette_tone(tertiary_pal, on_p_tone),
			tertiary_container        = tonal_palette_tone(tertiary_pal, 30),
			on_tertiary_container     = tonal_palette_tone(tertiary_pal, contrast == .High ? 100 : 90),
			error                     = tonal_palette_tone(error_pal, p_tone),
			on_error                  = tonal_palette_tone(error_pal, on_p_tone),
			error_container           = tonal_palette_tone(error_pal, 30),
			on_error_container        = tonal_palette_tone(error_pal, contrast == .High ? 100 : 90),
			surface_dim               = tonal_palette_tone(neutral_pal, 6),
			surface                   = tonal_palette_tone(neutral_pal, 6),
			surface_bright            = tonal_palette_tone(neutral_pal, 24),
			surface_container_lowest  = tonal_palette_tone(neutral_pal, 4),
			surface_container_low     = tonal_palette_tone(neutral_pal, 10),
			surface_container         = tonal_palette_tone(neutral_pal, 12),
			surface_container_high    = tonal_palette_tone(neutral_pal, 17),
			surface_container_highest = tonal_palette_tone(neutral_pal, 22),
			on_surface                = tonal_palette_tone(neutral_pal, contrast == .High ? 100 : 90),
			on_surface_variant        = tonal_palette_tone(neutral_var_pal, contrast == .High ? 90 : 80),
			outline                   = tonal_palette_tone(neutral_var_pal, out_tone),
			outline_variant           = tonal_palette_tone(neutral_var_pal, out_var_tone),
			inverse_surface           = tonal_palette_tone(neutral_pal, 90),
			inverse_on_surface        = tonal_palette_tone(neutral_pal, 20),
			inverse_primary           = tonal_palette_tone(primary_pal, 40),
			scrim                     = {0, 0, 0, 1},
			shadow                    = {0, 0, 0, 1},
		}
	}

	lp_tone: f64 = contrast == .High ? 25 : (contrast == .Medium ? 32 : 40)
	lout_tone: f64 = contrast == .High ? 30 : (contrast == .Medium ? 40 : 50)
	lout_var_tone: f64 = contrast == .High ? 50 : (contrast == .Medium ? 65 : 80)
	return Color_Scheme{
		is_dark                   = false,
		primary                   = tonal_palette_tone(primary_pal, lp_tone),
		on_primary                = tonal_palette_tone(primary_pal, 100),
		primary_container         = tonal_palette_tone(primary_pal, 90),
		on_primary_container      = tonal_palette_tone(primary_pal, contrast == .High ? 0 : 10),
		secondary                 = tonal_palette_tone(secondary_pal, lp_tone),
		on_secondary              = tonal_palette_tone(secondary_pal, 100),
		secondary_container       = tonal_palette_tone(secondary_pal, 90),
		on_secondary_container    = tonal_palette_tone(secondary_pal, contrast == .High ? 0 : 10),
		tertiary                  = tonal_palette_tone(tertiary_pal, lp_tone),
		on_tertiary               = tonal_palette_tone(tertiary_pal, 100),
		tertiary_container        = tonal_palette_tone(tertiary_pal, 90),
		on_tertiary_container     = tonal_palette_tone(tertiary_pal, contrast == .High ? 0 : 10),
		error                     = tonal_palette_tone(error_pal, lp_tone),
		on_error                  = tonal_palette_tone(error_pal, 100),
		error_container           = tonal_palette_tone(error_pal, 90),
		on_error_container        = tonal_palette_tone(error_pal, contrast == .High ? 0 : 10),
		surface_dim               = tonal_palette_tone(neutral_pal, 87),
		surface                   = tonal_palette_tone(neutral_pal, 98),
		surface_bright            = tonal_palette_tone(neutral_pal, 98),
		surface_container_lowest  = tonal_palette_tone(neutral_pal, 100),
		surface_container_low     = tonal_palette_tone(neutral_pal, 96),
		surface_container         = tonal_palette_tone(neutral_pal, 94),
		surface_container_high    = tonal_palette_tone(neutral_pal, 92),
		surface_container_highest = tonal_palette_tone(neutral_pal, 90),
		on_surface                = tonal_palette_tone(neutral_pal, contrast == .High ? 0 : 10),
		on_surface_variant        = tonal_palette_tone(neutral_var_pal, contrast == .High ? 15 : 30),
		outline                   = tonal_palette_tone(neutral_var_pal, lout_tone),
		outline_variant           = tonal_palette_tone(neutral_var_pal, lout_var_tone),
		inverse_surface           = tonal_palette_tone(neutral_pal, 20),
		inverse_on_surface        = tonal_palette_tone(neutral_pal, 95),
		inverse_primary           = tonal_palette_tone(primary_pal, 80),
		scrim                     = {0, 0, 0, 1},
		shadow                    = {0, 0, 0, 1},
	}
}

// M3 Typography Scale (all 15 roles per Material 3 spec).
Type_Role :: enum u8 {
	Display_Large,
	Display_Medium,
	Display_Small,
	Headline_Large,
	Headline_Medium,
	Headline_Small,
	Title_Large,
	Title_Medium,
	Title_Small,
	Body_Large,
	Body_Medium,
	Body_Small,
	Label_Large,
	Label_Medium,
	Label_Small,
}

Type_Spec :: struct {
	font_size:   u16,
	line_height: u16,
	medium:      bool, // true -> use medium-weight font when available
}

@(rodata)
TYPE_SCALE := [Type_Role]Type_Spec{
	.Display_Large   = {font_size = 57, line_height = 64, medium = false},
	.Display_Medium  = {font_size = 45, line_height = 52, medium = false},
	.Display_Small   = {font_size = 36, line_height = 44, medium = false},
	.Headline_Large  = {font_size = 32, line_height = 40, medium = false},
	.Headline_Medium = {font_size = 28, line_height = 36, medium = false},
	.Headline_Small  = {font_size = 24, line_height = 32, medium = false},
	.Title_Large     = {font_size = 22, line_height = 28, medium = false},
	.Title_Medium    = {font_size = 16, line_height = 24, medium = true},
	.Title_Small     = {font_size = 14, line_height = 20, medium = true},
	.Body_Large      = {font_size = 16, line_height = 24, medium = false},
	.Body_Medium     = {font_size = 14, line_height = 20, medium = false},
	.Body_Small      = {font_size = 12, line_height = 16, medium = false},
	.Label_Large     = {font_size = 14, line_height = 20, medium = true},
	.Label_Medium    = {font_size = 12, line_height = 16, medium = true},
	.Label_Small     = {font_size = 11, line_height = 16, medium = true},
}

// M3 Shape Scale (dp radii).
Shape_Token :: enum u8 {
	None,
	Extra_Small,
	Small,
	Medium,
	Large,
	Extra_Large,
	Full,
}

@(rodata)
SHAPE_RADIUS := [Shape_Token]f32{
	.None        = 0,
	.Extra_Small = 4,
	.Small       = 8,
	.Medium      = 12,
	.Large       = 16,
	.Extra_Large = 28,
	.Full        = 9999,
}

shape_corners :: proc(token: Shape_Token) -> sati.Corner_Radius {
	return sati.corners(SHAPE_RADIUS[token])
}

// M3 Elevation Levels (0..5).
Elevation_Level :: enum u8 {
	Level_0, // 0dp
	Level_1, // 1dp (elevated buttons, elevated cards, chips)
	Level_2, // 3dp (menus, navigation bar, search bar, cards hovered)
	Level_3, // 6dp (FAB, dialogs, date/time pickers)
	Level_4, // 8dp (FAB hovered)
	Level_5, // 12dp
}

// Dual-layer ambient + key shadows for M3 elevation levels.
elevation_shadows :: proc(level: Elevation_Level, shadow_color: sati.RGBA) -> (shadows: [2]sati.Shadow, count: int) {
	key := with_alpha(shadow_color, 0.30)
	amb := with_alpha(shadow_color, 0.15)
	switch level {
	case .Level_0:
		return {}, 0
	case .Level_1:
		return {
			{color = key, offset = {0, 1}, blur = 2, spread = 0},
			{color = amb, offset = {0, 1}, blur = 3, spread = 1},
		}, 2
	case .Level_2:
		return {
			{color = key, offset = {0, 1}, blur = 2, spread = 0},
			{color = amb, offset = {0, 2}, blur = 6, spread = 2},
		}, 2
	case .Level_3:
		return {
			{color = key, offset = {0, 1}, blur = 3, spread = 0},
			{color = amb, offset = {0, 4}, blur = 8, spread = 3},
		}, 2
	case .Level_4:
		return {
			{color = key, offset = {0, 2}, blur = 3, spread = 0},
			{color = amb, offset = {0, 6}, blur = 10, spread = 4},
		}, 2
	case .Level_5:
		return {
			{color = key, offset = {0, 4}, blur = 4, spread = 0},
			{color = amb, offset = {0, 8}, blur = 12, spread = 6},
		}, 2
	}
	return {}, 0
}

// M3 State Layer Opacities.
STATE_HOVER_ALPHA   :: f32(0.08)
STATE_PRESS_ALPHA   :: f32(0.10)
STATE_FOCUS_ALPHA   :: f32(0.12)
STATE_DRAG_ALPHA    :: f32(0.16)
DISABLED_CONT_ALPHA :: f32(0.12)
DISABLED_TEXT_ALPHA :: f32(0.38)
