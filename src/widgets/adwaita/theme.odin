package adwaita

import sati "../.."

// Context-scoped Libadwaita Theme with zero heap allocations.
// Synchronizes Sati's Theme_Palette and Widget_Theme (Context_Menu popover) automatically.

Theme :: struct {
	light:        Palette,
	dark:         Palette,
	mode:         sati.Theme_Mode,
	accent:       Accent_Color,
	font_regular: sati.Font,
	font_bold:    sati.Font,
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

// Load system Adwaita Sans / Noto Sans Bold fonts if available (gracefully falls back to DEFAULT_FONT).
load_default_fonts :: proc(ctx: ^sati.Context = nil) -> (regular, bold: sati.Font) {
	regular = sati.DEFAULT_FONT
	bold = sati.DEFAULT_FONT
	reg_paths := [?]cstring{
		"/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
		"/usr/share/fonts/cantarell/Cantarell-Regular.otf",
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
	}
	for p in reg_paths {
		if f, err := sati.load_font(p, 14, ctx); err == .None {
			regular = f
			break
		}
	}
	bold_paths := [?]cstring{
		"/usr/share/fonts/noto/NotoSans-Bold.ttf",
		"/usr/share/fonts/cantarell/Cantarell-Bold.otf",
		"/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
	}
	for p in bold_paths {
		if f, err := sati.load_font(p, 14, ctx); err == .None {
			bold = f
			break
		}
	}
	return regular, bold
}

make_theme :: proc(
	mode: sati.Theme_Mode = .Light,
	accent: Accent_Color = .Blue,
	font_regular: sati.Font = sati.DEFAULT_FONT,
	font_bold: sati.Font = sati.DEFAULT_FONT,
) -> Theme {
	return Theme{
		light        = make_palette(false, accent),
		dark         = make_palette(true, accent),
		mode         = mode,
		accent       = accent,
		font_regular = font_regular,
		font_bold    = font_bold,
	}
}

to_sati_palette :: proc(p: Palette) -> sati.Theme_Palette {
	return sati.Theme_Palette{
		color_background         = p.window_bg,
		color_recessed           = p.view_bg,
		color_input              = p.view_bg,
		color_sidebar            = p.sidebar_bg,
		color_header             = p.headerbar_bg,
		color_menu               = p.popover_bg,
		color_surface            = p.card_bg,
		color_hovered            = blend_over(p.card_bg, p.button_hover_bg),
		color_pressed            = blend_over(p.card_bg, p.button_active_bg),
		color_line               = p.border,
		color_border             = p.border,
		color_border_hovered     = p.accent,
		color_menu_border        = p.border,
		color_text               = p.window_fg,
		color_text_bright        = p.window_fg,
		color_text_secondary     = p.dim_fg,
		color_text_muted         = p.dim_fg,
		color_text_subtle        = p.dim_fg,
		color_text_disabled      = p.disabled_fg,
		color_accent             = p.accent_bg,
		color_primary            = with_alpha(p.accent_bg, 0.16),
		color_primary_hovered    = with_alpha(p.accent_bg, 0.24),
		color_primary_pressed    = with_alpha(p.accent_bg, 0.32),
		color_accent_border      = p.accent_bg,
		color_accent_text        = p.accent,
		color_selected           = with_alpha(p.accent_bg, 0.18),
		color_selected_border    = p.accent_bg,
		color_selection_inactive = p.button_bg,
		color_focus_border       = with_alpha(p.accent_bg, 0.65),
		color_text_selection     = with_alpha(p.accent_bg, 0.30),
		color_danger             = p.destructive,
		color_danger_border      = p.destructive_bg,
		color_danger_fill        = with_alpha(p.destructive_bg, 0.15),
		color_danger_hovered     = with_alpha(p.destructive_bg, 0.25),
		color_danger_pressed     = with_alpha(p.destructive_bg, 0.35),
		color_folder             = p.accent,
		color_scroll_thumb       = with_alpha(p.window_fg, 0.28),
		color_success            = p.success,
		color_success_fill       = with_alpha(p.success_bg, 0.16),
		color_warning            = p.warning,
		color_warning_fill       = with_alpha(p.warning_bg, 0.16),
		color_info               = p.accent,
		color_info_fill          = with_alpha(p.accent_bg, 0.16),
	}
}

to_sati_widget_theme :: proc(p: Palette) -> sati.Widget_Theme {
	wt: sati.Widget_Theme
	wt.widgets[.Context_Menu] = {
		corner_radius  = RADIUS_POPOVER,
		border_enabled = true,
		border_width   = 1,
		border_color   = p.border,
		padding        = sati.insets(6),
		font_size      = TEXT_STYLES[.Body].font_size,
		bg_color       = p.popover_bg,
		text_color     = p.popover_fg,
		item = {
			height        = 34,
			corner_radius = RADIUS_BUTTON,
			padding       = {left = 10, right = 10, top = 6, bottom = 6},
			bg_color      = p.popover_bg,
			hovered_color = blend_over(p.popover_bg, p.button_bg),
			pressed_color = blend_over(p.popover_bg, p.button_active_bg),
			text_color    = p.popover_fg,
		},
	}
	return wt
}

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
		name  = "Adwaita",
		light = to_sati_palette(theme.light),
		dark  = to_sati_palette(theme.dark),
	}
	sati.set_theme(sati_theme, theme.mode, ctx)

	mode := theme.mode
	if mode == .System || mode == .Unchanged {
		mode = sati.get_platform_metrics(ctx).system_theme == .Dark ? .Dark : .Light
	}
	active_pal := mode == .Dark ? theme.dark : theme.light
	sati.set_widget_theme(to_sati_widget_theme(active_pal), ctx)
}

clear_theme :: proc(ctx: ^sati.Context = nil) {
	clear_icon_cache(ctx)
	for &slot in context_themes {
		if slot.used && slot.ctx == ctx {
			slot = {}
			return
		}
	}
}

get_theme :: proc(ctx: ^sati.Context = nil) -> Theme {
	for slot in context_themes {
		if slot.used && slot.ctx == ctx {
			return slot.theme
		}
	}
	if !default_theme_ready {
		default_theme_cached = make_theme(.Light, .Blue)
		default_theme_ready = true
	}
	return default_theme_cached
}

palette :: proc(ctx: ^sati.Context = nil) -> Palette {
	t := get_theme(ctx)
	mode := t.mode
	if mode == .System || mode == .Unchanged {
		mode = sati.get_platform_metrics(ctx).system_theme == .Dark ? .Dark : .Light
	}
	return mode == .Dark ? t.dark : t.light
}

text :: proc(
	str: string,
	style: Text_Style = .Body,
	color: sati.Color = nil,
	alignment: sati.Text_Alignment = .Left,
	wrap_mode: sati.Text_Wrap_Mode = .None,
	ellipsis: bool = false,
	ctx: ^sati.Context = nil,
) {
	t := get_theme(ctx)
	p := palette(ctx)
	spec := TEXT_STYLES[style]
	font := spec.bold && t.font_bold != sati.DEFAULT_FONT ? t.font_bold : t.font_regular
	col := color != nil ? color : sati.Color(spec.dim ? p.dim_fg : p.window_fg)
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
