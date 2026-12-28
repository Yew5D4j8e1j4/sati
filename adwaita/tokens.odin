package adwaita

import sati "../src"

// GNOME Libadwaita (HIG 1.6/1.7) Design Tokens:
// - Official Light & Dark surface palette
// - All 9 GNOME 47+ system accent colors
// - Semantic status colors (destructive, success, warning, error)
// - Typography scale & Libadwaita geometry constants

Accent_Color :: enum u8 {
	Blue,
	Teal,
	Green,
	Yellow,
	Orange,
	Red,
	Pink,
	Purple,
	Slate,
}

Palette :: struct {
	is_dark: bool,

	// Accent
	accent_bg: sati.RGBA,
	accent_fg: sati.RGBA,
	accent:    sati.RGBA, // Text/icon accent color

	// Semantic
	destructive_bg: sati.RGBA,
	destructive_fg: sati.RGBA,
	destructive:    sati.RGBA,
	success_bg:     sati.RGBA,
	success_fg:     sati.RGBA,
	success:        sati.RGBA,
	warning_bg:     sati.RGBA,
	warning_fg:     sati.RGBA,
	warning:        sati.RGBA,
	error_bg:       sati.RGBA,
	error_fg:       sati.RGBA,
	error:          sati.RGBA,

	// Surfaces
	window_bg:          sati.RGBA,
	window_fg:          sati.RGBA,
	view_bg:            sati.RGBA,
	view_fg:            sati.RGBA,
	headerbar_bg:       sati.RGBA,
	headerbar_fg:       sati.RGBA,
	headerbar_border:   sati.RGBA,
	sidebar_bg:         sati.RGBA,
	sidebar_fg:         sati.RGBA,
	sidebar_border:     sati.RGBA,
	card_bg:            sati.RGBA,
	card_fg:            sati.RGBA,
	card_shade:         sati.RGBA,
	dialog_bg:          sati.RGBA,
	dialog_fg:          sati.RGBA,
	popover_bg:         sati.RGBA,
	popover_fg:         sati.RGBA,
	shade:              sati.RGBA,
	border:             sati.RGBA,
	dim_fg:             sati.RGBA,
	disabled_fg:        sati.RGBA,
	button_bg:          sati.RGBA,
	button_hover_bg:    sati.RGBA,
	button_active_bg:   sati.RGBA,
	toast_bg:           sati.RGBA,
	toast_fg:           sati.RGBA,
}

hex_rgb :: proc(hex: u32, alpha: f32 = 1) -> sati.RGBA {
	return {
		f32((hex >> 16) & 0xFF) / 255.0,
		f32((hex >> 8) & 0xFF) / 255.0,
		f32(hex & 0xFF) / 255.0,
		alpha,
	}
}

with_alpha :: proc(c: sati.RGBA, a: f32) -> sati.RGBA {
	return {c.r, c.g, c.b, clamp(a, 0, 1)}
}

blend_over :: proc(bg, fg: sati.RGBA) -> sati.RGBA {
	a := clamp(fg.a, 0, 1)
	inv := 1 - a
	return {
		fg.r * a + bg.r * inv,
		fg.g * a + bg.g * inv,
		fg.b * a + bg.b * inv,
		clamp(a + bg.a * inv, 0, 1),
	}
}

@(private)
Accent_Pair :: struct {
	bg:        u32,
	text_l:    u32, // Light-mode standalone text color
	text_d:    u32, // Dark-mode standalone text color
}

@(rodata)
ACCENT_COLORS := [Accent_Color]Accent_Pair{
	.Blue   = {bg = 0x3584E4, text_l = 0x1C71D8, text_d = 0x78AEED},
	.Teal   = {bg = 0x2190A4, text_l = 0x1B7A8C, text_d = 0x50C8DC},
	.Green  = {bg = 0x3A944A, text_l = 0x2B7A39, text_d = 0x60D372},
	.Yellow = {bg = 0xC88800, text_l = 0x9C6800, text_d = 0xF8E45C},
	.Orange = {bg = 0xED5B00, text_l = 0xC64600, text_d = 0xFFA348},
	.Red    = {bg = 0xE62D42, text_l = 0xC01C28, text_d = 0xFF7B63},
	.Pink   = {bg = 0xD56199, text_l = 0xB3447B, text_d = 0xF6619C},
	.Purple = {bg = 0x9141AC, text_l = 0x7A2F96, text_d = 0xDC8ADD},
	.Slate  = {bg = 0x6F8396, text_l = 0x56697B, text_d = 0x99C1F1},
}

// Generate an authentic Libadwaita Light or Dark palette with the given GNOME accent color.
make_palette :: proc(dark: bool, accent: Accent_Color = .Blue) -> Palette {
	ac := ACCENT_COLORS[accent]
	if dark {
		fg := sati.RGBA{1, 1, 1, 1}
		return Palette{
			is_dark          = true,
			accent_bg        = hex_rgb(ac.bg),
			accent_fg        = fg,
			accent           = hex_rgb(ac.text_d),
			destructive_bg   = hex_rgb(0xC01C28),
			destructive_fg   = fg,
			destructive      = hex_rgb(0xFF7B63),
			success_bg       = hex_rgb(0x26A269),
			success_fg       = fg,
			success          = hex_rgb(0x8FF0A4),
			warning_bg       = hex_rgb(0xCD9309),
			warning_fg       = {0, 0, 0, 0.85},
			warning          = hex_rgb(0xF8E45C),
			error_bg         = hex_rgb(0xC01C28),
			error_fg         = fg,
			error            = hex_rgb(0xFF7B63),
			window_bg        = hex_rgb(0x222226),
			window_fg        = fg,
			view_bg          = hex_rgb(0x1D1D20),
			view_fg          = fg,
			headerbar_bg     = hex_rgb(0x2E2E32),
			headerbar_fg     = fg,
			headerbar_border = {1, 1, 1, 0.08},
			sidebar_bg       = hex_rgb(0x2E2E32),
			sidebar_fg       = fg,
			sidebar_border   = {0, 0, 0, 0.36},
			card_bg          = hex_rgb(0x303034),
			card_fg          = fg,
			card_shade       = {0, 0, 0, 0.36},
			dialog_bg        = hex_rgb(0x36363A),
			dialog_fg        = fg,
			popover_bg       = hex_rgb(0x36363A),
			popover_fg       = fg,
			shade            = {0, 0, 0, 0.36},
			border           = {1, 1, 1, 0.10},
			dim_fg           = {1, 1, 1, 0.55},
			disabled_fg      = {1, 1, 1, 0.35},
			button_bg        = {1, 1, 1, 0.10},
			button_hover_bg  = {1, 1, 1, 0.15},
			button_active_bg = {1, 1, 1, 0.25},
			toast_bg         = {0, 0, 0, 0.80},
			toast_fg         = fg,
		}
	}

	fg := sati.RGBA{0, 0, 0, 0.80}
	return Palette{
		is_dark          = false,
		accent_bg        = hex_rgb(ac.bg),
		accent_fg        = {1, 1, 1, 1},
		accent           = hex_rgb(ac.text_l),
		destructive_bg   = hex_rgb(0xE01B24),
		destructive_fg   = {1, 1, 1, 1},
		destructive      = hex_rgb(0xC01C28),
		success_bg       = hex_rgb(0x2EC27E),
		success_fg       = {1, 1, 1, 1},
		success          = hex_rgb(0x1B8553),
		warning_bg       = hex_rgb(0xE5A50A),
		warning_fg       = {0, 0, 0, 0.85},
		warning          = hex_rgb(0x9C6E03),
		error_bg         = hex_rgb(0xE01B24),
		error_fg         = {1, 1, 1, 1},
		error            = hex_rgb(0xC01C28),
		window_bg        = hex_rgb(0xFAFAFA),
		window_fg        = fg,
		view_bg          = hex_rgb(0xFFFFFF),
		view_fg          = fg,
		headerbar_bg     = hex_rgb(0xEBEBEB),
		headerbar_fg     = fg,
		headerbar_border = {0, 0, 0, 0.10},
		sidebar_bg       = hex_rgb(0xEBEBEB),
		sidebar_fg       = fg,
		sidebar_border   = {0, 0, 0, 0.08},
		card_bg          = hex_rgb(0xFFFFFF),
		card_fg          = fg,
		card_shade       = {0, 0, 0, 0.07},
		dialog_bg        = hex_rgb(0xFAFAFA),
		dialog_fg        = fg,
		popover_bg       = hex_rgb(0xFFFFFF),
		popover_fg       = fg,
		shade            = {0, 0, 0, 0.07},
		border           = {0, 0, 0, 0.10},
		dim_fg           = {0, 0, 0, 0.55},
		disabled_fg      = {0, 0, 0, 0.35},
		button_bg        = {0, 0, 0, 0.08},
		button_hover_bg  = {0, 0, 0, 0.12},
		button_active_bg = {0, 0, 0, 0.22},
		toast_bg         = {0, 0, 0, 0.78},
		toast_fg         = {1, 1, 1, 1},
	}
}

// Libadwaita Typography Roles.
Text_Style :: enum u8 {
	Title_1,         // 26px bold (StatusPage / hero)
	Title_2,         // 20px bold
	Title_3,         // 18px bold
	Title_4,         // 16px bold
	Heading,         // 15px bold (PreferencesGroup title, HeaderBar title)
	Body,            // 14px regular
	Subtitle,        // 12px regular dim (ActionRow subtitle)
	Caption_Heading, // 12px bold
	Caption,         // 12px regular
}

Text_Spec :: struct {
	font_size:   u16,
	line_height: u16,
	bold:        bool,
	dim:         bool,
}

@(rodata)
TEXT_STYLES := [Text_Style]Text_Spec{
	.Title_1         = {font_size = 26, line_height = 32, bold = true},
	.Title_2         = {font_size = 20, line_height = 26, bold = true},
	.Title_3         = {font_size = 18, line_height = 24, bold = true},
	.Title_4         = {font_size = 16, line_height = 22, bold = true},
	.Heading         = {font_size = 15, line_height = 20, bold = true},
	.Body            = {font_size = 14, line_height = 20},
	.Subtitle        = {font_size = 12, line_height = 16, dim = true},
	.Caption_Heading = {font_size = 12, line_height = 16, bold = true},
	.Caption         = {font_size = 12, line_height = 16},
}

// Libadwaita standard corner radii.
RADIUS_BUTTON  :: f32(6)
RADIUS_CARD    :: f32(12)
RADIUS_POPOVER :: f32(12)
RADIUS_DIALOG  :: f32(15)
RADIUS_PILL    :: f32(9999)

// Crisp, gentle Libadwaita spring config.
ADW_SPRING :: sati.Spring_Config{duration = 0.20, effect = true}
