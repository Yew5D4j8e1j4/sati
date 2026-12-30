package material

import sati "../.."

// Context-scoped Material 3 theme state with zero heap allocations.
// Bridges M3 Color_Scheme onto sati.Theme so built-in text_input, scrollbars,
// and context menus match the active M3 scheme automatically.

// M3 Density Scale (official spec: 0 = touch/mobile, -1 = comfortable, -2 = compact desktop).
// .Auto selects .Standard (0dp) on Android / touch screens and .Compact (-8dp) on desktop.
Density :: enum u8 {
	Auto,        // Platform-aware default: .Standard on Android/touch, .Compact on desktop
	Standard,    // 0dp delta (Android / touch)
	Comfortable, // -4dp delta
	Compact,     // -8dp delta (1080p desktop)
}

Theme :: struct {
	light:        Color_Scheme,
	dark:         Color_Scheme,
	mode:         sati.Theme_Mode, // .Light, .Dark, or .System
	density:      Density,
	font_regular: sati.Font,
	font_medium:  sati.Font,
}

@(private)
MAX_CONTEXT_THEMES :: 16

@(private)
Context_Theme_Slot :: struct {
	used:  bool,
	ctx:   ^sati.Context,
	theme: Theme,
}

@(private)
context_themes: [MAX_CONTEXT_THEMES]Context_Theme_Slot

@(private)
default_theme_cached: Theme
@(private)
default_theme_ready: bool

// Load system Noto Sans / Roboto Regular & Medium fonts if available.
load_default_fonts :: proc(ctx: ^sati.Context = nil) -> (regular, medium: sati.Font) {
	regular = sati.DEFAULT_FONT
	medium = sati.DEFAULT_FONT
	reg_paths := [?]cstring{
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
		"/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
	}
	for p in reg_paths {
		if f, err := sati.load_font(p, 14, ctx); err == .None {
			regular = f
			break
		}
	}
	med_paths := [?]cstring{
		"/usr/share/fonts/noto/NotoSans-Medium.ttf",
		"/usr/share/fonts/noto/NotoSans-Bold.ttf",
		"/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
	}
	for p in med_paths {
		if f, err := sati.load_font(p, 14, ctx); err == .None {
			medium = f
			break
		}
	}
	return regular, medium
}

// Construct a Theme from a single seed color and variant.
theme_from_seed :: proc(
	seed: sati.RGBA,
	mode: sati.Theme_Mode = .Light,
	variant: Scheme_Variant = .Tonal_Spot,
	font_regular: sati.Font = sati.DEFAULT_FONT,
	font_medium: sati.Font = sati.DEFAULT_FONT,
	density: Density = .Auto,
	contrast: Contrast_Level = .Standard,
) -> Theme {
	return Theme{
		light        = scheme_from_seed(seed, false, variant, contrast),
		dark         = scheme_from_seed(seed, true, variant, contrast),
		mode         = mode,
		density      = density,
		font_regular = font_regular,
		font_medium  = font_medium,
	}
}

// Return height reduction in dp for the active M3 Density scale (0, -4, or -8).
density_delta :: proc(ctx: ^sati.Context = nil) -> f32 {
	switch get_theme(ctx).density {
	case .Auto:
		when ODIN_PLATFORM_SUBTARGET == .Android {
			return 0
		} else {
			if .Touch_Screen in sati.get_platform_capabilities(ctx) {
				return 0
			}
			return -8
		}
	case .Standard:    return 0
	case .Comfortable: return -4
	case .Compact:     return -8
	}
	return 0
}

// Convert an M3 Color_Scheme into a sati.Theme_Palette for Sati's built-in widgets.
to_sati_palette :: proc(s: Color_Scheme) -> sati.Theme_Palette {
	return sati.Theme_Palette{
		color_background         = s.surface,
		color_recessed           = s.surface_container_low,
		color_input              = s.surface_container_highest,
		color_sidebar            = s.surface_container_low,
		color_header             = s.surface_container,
		color_menu               = s.surface_container,
		color_surface            = s.surface_container_low,
		color_hovered            = blend_over(s.surface_container, with_alpha(s.on_surface, STATE_HOVER_ALPHA)),
		color_pressed            = blend_over(s.surface_container, with_alpha(s.on_surface, STATE_PRESS_ALPHA)),
		color_line               = s.outline_variant,
		color_border             = s.outline,
		color_border_hovered     = s.on_surface,
		color_menu_border        = s.outline_variant,
		color_text               = s.on_surface,
		color_text_bright        = s.on_surface,
		color_text_secondary     = s.on_surface_variant,
		color_text_muted         = s.on_surface_variant,
		color_text_subtle        = s.outline,
		color_text_disabled      = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA),
		color_accent             = s.primary,
		color_primary            = s.primary_container,
		color_primary_hovered    = blend_over(s.primary_container, with_alpha(s.on_primary_container, STATE_HOVER_ALPHA)),
		color_primary_pressed    = blend_over(s.primary_container, with_alpha(s.on_primary_container, STATE_PRESS_ALPHA)),
		color_accent_border      = s.primary,
		color_accent_text        = s.on_primary_container,
		color_selected           = s.secondary_container,
		color_selected_border    = s.primary,
		color_selection_inactive = s.surface_container_highest,
		color_focus_border       = s.primary,
		color_text_selection     = with_alpha(s.primary, 0.28),
		color_danger             = s.error,
		color_danger_border      = s.error,
		color_danger_fill        = s.error_container,
		color_danger_hovered     = blend_over(s.error_container, with_alpha(s.on_error_container, STATE_HOVER_ALPHA)),
		color_danger_pressed     = blend_over(s.error_container, with_alpha(s.on_error_container, STATE_PRESS_ALPHA)),
		color_folder             = s.primary,
		color_scroll_thumb       = with_alpha(s.on_surface_variant, 0.40),
		color_success            = s.tertiary,
		color_success_fill       = s.tertiary_container,
		color_warning            = s.tertiary,
		color_warning_fill       = s.tertiary_container,
		color_info               = s.primary,
		color_info_fill          = s.primary_container,
	}
}

// Build a sati.Widget_Theme so Sati's built-in Context_Menu and Scrollbar match M3 geometry & elevation.
to_sati_widget_theme :: proc(s: Color_Scheme) -> sati.Widget_Theme {
	wt: sati.Widget_Theme
	wt.widgets[.Context_Menu] = {
		corner_radius  = SHAPE_RADIUS[.Extra_Small],
		border_enabled = false,
		border_width   = 0,
		padding        = {top = 8, bottom = 8, left = 0, right = 0},
		font_size      = TYPE_SCALE[.Label_Large].font_size,
		bg_color       = s.surface_container,
		text_color     = s.on_surface,
		item = {
			height        = 40,
			corner_radius = 0,
			padding       = {left = 12, right = 12, top = 8, bottom = 8},
			bg_color      = s.surface_container,
			hovered_color = blend_over(s.surface_container, with_alpha(s.on_surface, STATE_HOVER_ALPHA)),
			pressed_color = blend_over(s.surface_container, with_alpha(s.on_surface, STATE_PRESS_ALPHA)),
			text_color    = s.on_surface,
		},
	}
	return wt
}

// Install a Material 3 Theme on ctx and synchronize Sati's built-in Theme/Palette and Widget_Theme.
set_theme :: proc(theme: Theme, ctx: ^sati.Context = nil) {
	slot_idx := -1
	for &slot, i in context_themes {
		if slot.used && slot.ctx == ctx {
			slot.theme = theme
			slot_idx = i
			break
		}
		if !slot.used && slot_idx < 0 {
			slot_idx = i
		}
	}
	if slot_idx >= 0 {
		context_themes[slot_idx] = {used = true, ctx = ctx, theme = theme}
	}

	sati_theme := sati.Theme{
		name  = "Material 3",
		light = to_sati_palette(theme.light),
		dark  = to_sati_palette(theme.dark),
	}
	sati.set_theme(sati_theme, theme.mode, ctx)

	mode := theme.mode
	if mode == .System || mode == .Unchanged {
		mode = sati.get_platform_metrics(ctx).system_theme == .Dark ? .Dark : .Light
	}
	active_scheme := mode == .Dark ? theme.dark : theme.light
	sati.set_widget_theme(to_sati_widget_theme(active_scheme), ctx)
}

// Clear a context's stored M3 theme slot (optional, e.g. on context teardown).
clear_theme :: proc(ctx: ^sati.Context = nil) {
	for &slot in context_themes {
		if slot.used && slot.ctx == ctx {
			slot = {}
			return
		}
	}
}

// Retrieve the active M3 Theme for ctx (falls back to baseline M3 purple).
get_theme :: proc(ctx: ^sati.Context = nil) -> Theme {
	for slot in context_themes {
		if slot.used && slot.ctx == ctx {
			return slot.theme
		}
	}
	if !default_theme_ready {
		default_theme_cached = theme_from_seed(hex_rgb(M3_BASELINE_SEED), .Light)
		default_theme_ready = true
	}
	return default_theme_cached
}

// Return the active light or dark Color_Scheme for ctx.
scheme :: proc(ctx: ^sati.Context = nil) -> Color_Scheme {
	t := get_theme(ctx)
	mode := t.mode
	if mode == .System || mode == .Unchanged {
		metrics := sati.get_platform_metrics(ctx)
		mode = metrics.system_theme == .Dark ? .Dark : .Light
	}
	return mode == .Dark ? t.dark : t.light
}

// Render text styled with a Material 3 Type_Role.
text :: proc(
	str: string,
	role: Type_Role = .Body_Medium,
	color: sati.Color = nil,
	alignment: sati.Text_Alignment = .Left,
	wrap_mode: sati.Text_Wrap_Mode = .None,
	ellipsis: bool = false,
	ctx: ^sati.Context = nil,
) {
	t := get_theme(ctx)
	s := scheme(ctx)
	spec := TYPE_SCALE[role]
	font := spec.medium && t.font_medium != sati.DEFAULT_FONT ? t.font_medium : t.font_regular
	col := color != nil ? color : sati.Color(s.on_surface)
	sati.text(str, {
		color       = col,
		font        = font,
		font_size   = spec.font_size,
		line_height = spec.line_height,
		alignment   = alignment,
		wrap_mode   = wrap_mode,
		ellipsis    = ellipsis,
	}, ctx)
}
