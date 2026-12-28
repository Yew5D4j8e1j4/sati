package main

import sati "../../src"

Doc_Palette :: struct {
	bg:           sati.RGBA,
	sidebar_bg:   sati.RGBA,
	header_bg:    sati.RGBA,
	card_bg:      sati.RGBA,
	card_alt_bg:  sati.RGBA,
	code_bg:      sati.RGBA,
	code_hdr_bg:  sati.RGBA,
	border:       sati.RGBA,
	border_focus: sati.RGBA,

	text:         sati.RGBA,
	text_muted:   sati.RGBA,
	text_subtle:  sati.RGBA,
	code_text:    sati.RGBA,

	accent:       sati.RGBA,
	accent_soft:  sati.RGBA,
	accent_text:  sati.RGBA,

	tip_bg:       sati.RGBA,
	tip_accent:   sati.RGBA,
	warn_bg:      sati.RGBA,
	warn_accent:  sati.RGBA,
	info_bg:      sati.RGBA,
	info_accent:  sati.RGBA,

	pub_bg:       sati.RGBA,
	pub_fg:       sati.RGBA,
	priv_bg:      sati.RGBA,
	priv_fg:      sati.RGBA,
	kind_bg:      sati.RGBA,
	kind_fg:      sati.RGBA,
	hover_bg:     sati.RGBA,
}

make_doc_palette :: proc(dark: bool) -> Doc_Palette {
	if dark {
		return Doc_Palette{
			bg           = sati.color_hex(0x0f1218),
			sidebar_bg   = sati.color_hex(0x141923),
			header_bg    = sati.color_hex(0x141923),
			card_bg      = sati.color_hex(0x181e2a),
			card_alt_bg  = sati.color_hex(0x1e2636),
			code_bg      = sati.color_hex(0x0b0e14),
			code_hdr_bg  = sati.color_hex(0x151b26),
			border       = sati.color_hex(0x283245),
			border_focus = sati.color_hex(0x6c8cff),

			text         = sati.color_hex(0xe6ecf5),
			text_muted   = sati.color_hex(0xa3b1c6),
			text_subtle  = sati.color_hex(0x74849c),
			code_text    = sati.color_hex(0xd8e2f0),

			accent       = sati.color_hex(0x6c8cff),
			accent_soft  = sati.color_hex(0x6c8cff, 0.16),
			accent_text  = sati.color_hex(0xffffff),

			tip_bg       = sati.color_hex(0x102822),
			tip_accent   = sati.color_hex(0x34d399),
			warn_bg      = sati.color_hex(0x2b2110),
			warn_accent  = sati.color_hex(0xfbbf24),
			info_bg      = sati.color_hex(0x132036),
			info_accent  = sati.color_hex(0x60a5fa),

			pub_bg       = sati.color_hex(0x143326),
			pub_fg       = sati.color_hex(0x5eead4),
			priv_bg      = sati.color_hex(0x2d2438),
			priv_fg      = sati.color_hex(0xc4b5fd),
			kind_bg      = sati.color_hex(0x222c3f),
			kind_fg      = sati.color_hex(0x93c5fd),
			hover_bg     = sati.color_hex(0x222b3d),
		}
	}
	return Doc_Palette{
		bg           = sati.color_hex(0xffffff),
		sidebar_bg   = sati.color_hex(0xf6f8fb),
		header_bg    = sati.color_hex(0xf6f8fb),
		card_bg      = sati.color_hex(0xf8fafc),
		card_alt_bg  = sati.color_hex(0xeef2f7),
		code_bg      = sati.color_hex(0x131720),
		code_hdr_bg  = sati.color_hex(0x1c2230),
		border       = sati.color_hex(0xdbe2ec),
		border_focus = sati.color_hex(0x3b5bdb),

		text         = sati.color_hex(0x141b26),
		text_muted   = sati.color_hex(0x4b586d),
		text_subtle  = sati.color_hex(0x6e7d94),
		code_text    = sati.color_hex(0xe2e8f0),

		accent       = sati.color_hex(0x3b5bdb),
		accent_soft  = sati.color_hex(0x3b5bdb, 0.12),
		accent_text  = sati.color_hex(0xffffff),

		tip_bg       = sati.color_hex(0xecfdf5),
		tip_accent   = sati.color_hex(0x059669),
		warn_bg      = sati.color_hex(0xfffbeb),
		warn_accent  = sati.color_hex(0xd97706),
		info_bg      = sati.color_hex(0xeff6ff),
		info_accent  = sati.color_hex(0x2563eb),

		pub_bg       = sati.color_hex(0xd1fae5),
		pub_fg       = sati.color_hex(0x065f46),
		priv_bg      = sati.color_hex(0xede9fe),
		priv_fg      = sati.color_hex(0x5b21b6),
		kind_bg      = sati.color_hex(0xe0e7ff),
		kind_fg      = sati.color_hex(0x3730a3),
		hover_bg     = sati.color_hex(0xe8eef6),
	}
}

sync_docs_theme :: proc(p: Doc_Palette, dark: bool, ctx: ^sati.Context = nil) {
	tp := sati.Theme_Palette{
		color_background         = p.bg,
		color_recessed           = p.sidebar_bg,
		color_input              = p.card_bg,
		color_sidebar            = p.sidebar_bg,
		color_header             = p.header_bg,
		color_menu               = p.card_bg,
		color_surface            = p.card_bg,
		color_hovered            = p.hover_bg,
		color_pressed            = p.card_alt_bg,
		color_line               = p.border,
		color_border             = p.border,
		color_border_hovered     = p.accent,
		color_menu_border        = p.border,
		color_text               = p.text,
		color_text_bright        = p.text,
		color_text_secondary     = p.text_muted,
		color_text_muted         = p.text_subtle,
		color_text_subtle        = p.text_subtle,
		color_text_disabled      = p.text_subtle,
		color_accent             = p.accent,
		color_primary            = p.accent,
		color_primary_hovered    = p.accent,
		color_primary_pressed    = p.accent,
		color_accent_border      = p.accent,
		color_accent_text        = p.accent_text,
		color_selected           = p.accent_soft,
		color_selected_border    = p.accent,
		color_selection_inactive = p.card_alt_bg,
		color_focus_border       = p.border_focus,
		color_text_selection     = sati.RGBA{p.accent.r, p.accent.g, p.accent.b, 0.30},
		color_danger             = p.warn_accent,
		color_danger_border      = p.warn_accent,
		color_danger_fill        = p.warn_bg,
		color_danger_hovered     = p.warn_accent,
		color_danger_pressed     = p.warn_accent,
		color_folder             = p.accent,
		color_scroll_thumb       = sati.RGBA{p.text_subtle.r, p.text_subtle.g, p.text_subtle.b, 0.45},
		color_success            = p.tip_accent,
		color_success_fill       = p.tip_bg,
		color_warning            = p.warn_accent,
		color_warning_fill       = p.warn_bg,
		color_info               = p.info_accent,
		color_info_fill          = p.info_bg,
	}
	sati.set_theme(sati.Theme{name = "sati-docs", dark = tp, light = tp}, dark ? .Dark : .Light, ctx)
}
