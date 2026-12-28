package main

// 1:1 CSS Custom Properties from docs/assets/style.css (Light + Dark).

import sati "../../src"

Doc_Palette :: struct {
	bg:            sati.RGBA,
	bg_subtle:     sati.RGBA,
	bg_elevated:   sati.RGBA,
	bg_code:       sati.RGBA,
	border:        sati.RGBA,
	border_strong: sati.RGBA,

	ink:           sati.RGBA,
	ink_secondary: sati.RGBA,
	ink_muted:     sati.RGBA,

	accent:        sati.RGBA,
	accent_soft:   sati.RGBA,
	accent_border: sati.RGBA,

	green:         sati.RGBA,
	green_soft:    sati.RGBA,
	amber:         sati.RGBA,
	amber_soft:    sati.RGBA,
	red:           sati.RGBA,
	red_soft:      sati.RGBA,
	purple:        sati.RGBA,
	purple_soft:   sati.RGBA,

	white:         sati.RGBA,
	shadow_lg:     sati.RGBA,
	table_stripe:  sati.RGBA,
}

make_doc_palette :: proc(dark: bool) -> Doc_Palette {
	if dark {
		return Doc_Palette{
			bg            = sati.color_hex(0x0d1117),
			bg_subtle     = sati.color_hex(0x141921),
			bg_elevated   = sati.color_hex(0x161c26),
			bg_code       = sati.color_hex(0x161b22),
			border        = sati.color_hex(0x252d3a),
			border_strong = sati.color_hex(0x374151),

			ink           = sati.color_hex(0xe6edf3),
			ink_secondary = sati.color_hex(0xadb7c5),
			ink_muted     = sati.color_hex(0x8490a0),

			accent        = sati.color_hex(0x58a6ff),
			accent_soft   = sati.color_hex(0x13253d),
			accent_border = sati.color_hex(0x1f4b82),

			green         = sati.color_hex(0x3fb950),
			green_soft    = sati.color_hex(0x12291c),
			amber         = sati.color_hex(0xd29922),
			amber_soft    = sati.color_hex(0x2b2210),
			red           = sati.color_hex(0xf85149),
			red_soft      = sati.color_hex(0x311518),
			purple        = sati.color_hex(0xb392f0),
			purple_soft   = sati.color_hex(0x221936),

			white         = sati.color_hex(0xffffff),
			shadow_lg     = sati.color_hex(0x000000, 0.55),
			table_stripe  = sati.color_hex(0x11161e),
		}
	}
	return Doc_Palette{
		bg            = sati.color_hex(0xffffff),
		bg_subtle     = sati.color_hex(0xf6f8fa),
		bg_elevated   = sati.color_hex(0xffffff),
		bg_code       = sati.color_hex(0xf3f5f8),
		border        = sati.color_hex(0xe1e5ec),
		border_strong = sati.color_hex(0xcdd4df),

		ink           = sati.color_hex(0x161b22),
		ink_secondary = sati.color_hex(0x475261),
		ink_muted     = sati.color_hex(0x687385),

		accent        = sati.color_hex(0x0969da),
		accent_soft   = sati.color_hex(0xeaf3ff),
		accent_border = sati.color_hex(0xb6d4fe),

		green         = sati.color_hex(0x1a7f37),
		green_soft    = sati.color_hex(0xe6f6ec),
		amber         = sati.color_hex(0x9a6700),
		amber_soft    = sati.color_hex(0xfff6dc),
		red           = sati.color_hex(0xcf222e),
		red_soft      = sati.color_hex(0xffebe9),
		purple        = sati.color_hex(0x6639ba),
		purple_soft   = sati.color_hex(0xf3ecff),

		white         = sati.color_hex(0xffffff),
		shadow_lg     = sati.color_hex(0x101828, 0.16),
		table_stripe  = sati.color_hex(0xfafbfc),
	}
}

sync_docs_theme :: proc(p: Doc_Palette, dark: bool, ctx: ^sati.Context = nil) {
	tp := sati.Theme_Palette{
		color_background         = p.bg,
		color_recessed           = p.bg_subtle,
		color_input              = p.bg,
		color_sidebar            = p.bg_subtle,
		color_header             = p.bg_elevated,
		color_menu               = p.bg_elevated,
		color_surface            = p.bg_elevated,
		color_hovered            = p.bg_subtle,
		color_pressed            = p.bg_code,
		color_line               = p.border,
		color_border             = p.border,
		color_border_hovered     = p.border_strong,
		color_menu_border        = p.border,
		color_text               = p.ink,
		color_text_bright        = p.ink,
		color_text_secondary     = p.ink_secondary,
		color_text_muted         = p.ink_muted,
		color_text_subtle        = p.ink_muted,
		color_text_disabled      = p.ink_muted,
		color_accent             = p.accent,
		color_primary            = p.accent,
		color_primary_hovered    = p.accent,
		color_primary_pressed    = p.accent,
		color_accent_border      = p.accent_border,
		color_accent_text        = p.white,
		color_selected           = p.accent_soft,
		color_selected_border    = p.accent_border,
		color_selection_inactive = p.bg_subtle,
		color_focus_border       = p.accent,
		color_text_selection     = sati.RGBA{p.accent.r, p.accent.g, p.accent.b, 0.25},
		color_danger             = p.red,
		color_danger_border      = p.red,
		color_danger_fill        = p.red_soft,
		color_danger_hovered     = p.red,
		color_danger_pressed     = p.red,
		color_folder             = p.accent,
		color_scroll_thumb       = sati.RGBA{p.ink_muted.r, p.ink_muted.g, p.ink_muted.b, 0.38},
		color_success            = p.green,
		color_success_fill       = p.green_soft,
		color_warning            = p.amber,
		color_warning_fill       = p.amber_soft,
		color_info               = p.accent,
		color_info_fill          = p.accent_soft,
	}
	sati.set_theme(sati.Theme{name = "sati-docs", dark = tp, light = tp}, dark ? .Dark : .Light, ctx)
}
