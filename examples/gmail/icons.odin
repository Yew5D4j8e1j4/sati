package main

import sati "../../src"

MATERIAL_OUTLINED_DATA :: #load("assets/MaterialSymbolsOutlined-Regular.ttf")
MATERIAL_FILLED_DATA   :: #load("assets/MaterialSymbolsOutlined_Filled-Regular.ttf")

icon_font_outlined: sati.Font = sati.INVALID_FONT
icon_font_filled:   sati.Font = sati.INVALID_FONT
icon_fonts_ready := false

ICON_MENU            :: "\uE5D2"
ICON_SEARCH          :: "\uE8B6"
ICON_TUNE            :: "\uE429"
ICON_EDIT            :: "\uE3C9"
ICON_INBOX           :: "\uE156"
ICON_STAR            :: "\uE838"
ICON_SCHEDULE        :: "\uE8B5"
ICON_SEND            :: "\uE163"
ICON_DRAFT           :: "\uE66D"
ICON_DELETE          :: "\uE872"
ICON_ARCHIVE         :: "\uE149"
ICON_MAIL            :: "\uE158"
ICON_MARK_UNREAD     :: "\uF189"
ICON_MARK_READ       :: "\uF18C"
ICON_REFRESH         :: "\uE5D5"
ICON_ARROW_BACK      :: "\uE5C4"
ICON_CLOSE           :: "\uE5CD"
ICON_LABEL           :: "\uE892"
ICON_HELP            :: "\uE887"
ICON_SETTINGS        :: "\uE8B8"
ICON_APPS            :: "\uE5C3"
ICON_MORE_VERT       :: "\uE5D4"
ICON_REPLY           :: "\uE15E"
ICON_FORWARD         :: "\uE154"
ICON_REPORT          :: "\uE160"
ICON_CHEVRON_LEFT    :: "\uE5CB"
ICON_CHEVRON_RIGHT   :: "\uE5CC"
ICON_EXPAND_MORE     :: "\uE5CF"
ICON_EXPAND_LESS     :: "\uE5CE"
ICON_ARROW_DROP_DOWN :: "\uE5C5"
ICON_GROUP           :: "\uE7EF"
ICON_SELL            :: "\uF05B"
ICON_INFO            :: "\uE88E"
ICON_SHOPPING_BAG    :: "\uF1CC"
ICON_ADD             :: "\uE145"
ICON_KEYBOARD        :: "\uE312"
ICON_PERSON          :: "\uE7FD"
ICON_LIGHTBULB       :: "\uE0F0"
ICON_TASK_ALT        :: "\uE2E6"
ICON_CALENDAR        :: "\uE935"
ICON_LIGHT_MODE      :: "\uE518"
ICON_DARK_MODE       :: "\uE51C"
ICON_OPEN_IN_FULL    :: "\uF1CE"
ICON_MINIMIZE        :: "\uE931"
ICON_ATTACH_FILE     :: "\uE226"
ICON_VIDEOCAM        :: "\uE04B"
ICON_ALL_INBOX       :: "\uE97F"
ICON_IMPORTANT       :: "\uE937"
ICON_SCHEDULE_SEND   :: "\uEA0A"
ICON_UNSUBSCRIBE     :: "\uE0EB"

gmail_icon_label :: proc(glyph: string, filled: bool) -> string {
	switch glyph {
	case ICON_MENU: return "Main menu"
	case ICON_SEARCH: return "Search"
	case ICON_TUNE: return "Search options"
	case ICON_EDIT: return "Compose"
	case ICON_STAR: return filled ? "Unstar" : "Star"
	case ICON_SCHEDULE: return "Snooze"
	case ICON_SEND: return "Send"
	case ICON_DELETE: return "Delete"
	case ICON_ARCHIVE: return "Archive"
	case ICON_MARK_UNREAD: return "Mark as unread"
	case ICON_MARK_READ: return "Mark as read"
	case ICON_REFRESH: return "Refresh"
	case ICON_ARROW_BACK: return "Back"
	case ICON_CLOSE: return "Close"
	case ICON_HELP: return "Support"
	case ICON_SETTINGS: return "Settings"
	case ICON_APPS: return "Google apps"
	case ICON_MORE_VERT: return "More"
	case ICON_REPORT: return filled ? "Not spam" : "Report spam"
	case ICON_ARROW_DROP_DOWN: return "Select"
	case ICON_KEYBOARD: return "Keyboard shortcuts"
	case ICON_OPEN_IN_FULL: return "Expand"
	case ICON_MINIMIZE: return "Minimize"
	case ICON_ATTACH_FILE: return "Attach files"
	}
	return ""
}

gmail_icon_tooltip :: proc(label: string, gp: Gmail_Palette, ctx: ^sati.Context) {
	when ODIN_PLATFORM_SUBTARGET != .Android {
		if label == "" {return}
		border := [1]sati.Border{{}}
		cfg := sati.DEFAULT_TOOLTIP
		cfg.color = gp.snackbar_bg
		cfg.color_text = gp.snackbar_fg
		cfg.border = border[:]
		cfg.padding = {left = 8, right = 8, top = 4, bottom = 4}
		cfg.corner_radius = sati.corners(4)
		cfg.delay_seconds = 0.45
		sati.tooltip(nil, label, cfg, ctx = ctx)
	}
}

demo_init_fonts :: proc(ctx: ^sati.Context = nil) {
	if icon_fonts_ready {return}
	icon_fonts_ready = true
	if f, err := sati.load_font_data(MATERIAL_OUTLINED_DATA, 20, ctx); err == .None {
		icon_font_outlined = f
	}
	if f, err := sati.load_font_data(MATERIAL_FILLED_DATA, 20, ctx); err == .None {
		icon_font_filled = f
	}
	// Restore DEFAULT_FONT to the system sans-serif face so Material Symbols ligatures
	// never apply to regular UI text.
	_ = sati.set_default_font(sati.DEFAULT_FONT, ctx)
}

demo_deinit_fonts :: proc() {
	icon_font_outlined = sati.INVALID_FONT
	icon_font_filled   = sati.INVALID_FONT
	icon_fonts_ready   = false
}

draw_ms_icon :: proc(glyph: string, size: u16, color: sati.RGBA, filled: bool = false, ctx: ^sati.Context = nil) {
	font := filled ? icon_font_filled : icon_font_outlined
	if font == sati.INVALID_FONT {
		font = sati.DEFAULT_FONT
	}
	sati.text(glyph, {font = font, font_size = size, wrap_mode = .None, color = color}, ctx)
}

draw_gmail_logo :: proc(ctx: ^sati.Context) {
	blue    := sati.RGBA{0.259, 0.522, 0.957, 1}
	red     := sati.RGBA{0.918, 0.263, 0.208, 1}
	darkred := sati.RGBA{0.773, 0.133, 0.122, 1}
	yellow  := sati.RGBA{0.984, 0.737, 0.016, 1}
	green   := sati.RGBA{0.204, 0.659, 0.325, 1}

	sati.draw_line({0.12, 0.26}, {0.12, 0.82}, blue, 4.2, true, .Normalized, ctx)
	sati.draw_line({0.88, 0.26}, {0.88, 0.82}, green, 4.2, true, .Normalized, ctx)
	sati.draw_line({0.12, 0.26}, {0.50, 0.56}, red, 4.2, true, .Normalized, ctx)
	sati.draw_line({0.50, 0.56}, {0.73, 0.38}, red, 4.2, true, .Normalized, ctx)
	sati.draw_line({0.73, 0.38}, {0.88, 0.26}, yellow, 4.2, true, .Normalized, ctx)
	sati.draw_line({0.12, 0.26}, {0.24, 0.36}, darkred, 4.4, true, .Normalized, ctx)
}

draw_gemini_sparkle :: proc(ctx: ^sati.Context) {
	c1 := sati.RGBA{0.259, 0.522, 0.957, 1}
	c2 := sati.RGBA{0.118, 0.682, 0.620, 1}
	// Vertical diamond lobe
	sati.draw_triangle({0.50, 0.12}, {0.39, 0.50}, {0.61, 0.50}, c1, 0, 0, .Normalized, ctx)
	sati.draw_triangle({0.50, 0.88}, {0.39, 0.50}, {0.61, 0.50}, c2, 0, 0, .Normalized, ctx)
	// Horizontal diamond lobe
	sati.draw_triangle({0.12, 0.50}, {0.50, 0.39}, {0.50, 0.61}, c1, 0, 0, .Normalized, ctx)
	sati.draw_triangle({0.88, 0.50}, {0.50, 0.39}, {0.50, 0.61}, c2, 0, 0, .Normalized, ctx)
}
