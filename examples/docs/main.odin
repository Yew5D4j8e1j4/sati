package main

// 1:1 Native Sati rewrite of docs/index.html + docs/assets/style.css + docs/assets/app.js.

import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import sati "../../src"

Pillar :: enum {
	Guide,
	Verbose,
	API,
}

Vis_Filter :: enum {
	All,
	Public,
	Private,
}

Search_Scope :: enum {
	All,
	Guide,
	Verbose,
	API,
}

Search_Hit :: struct {
	pillar:   Pillar,
	cat_idx:  int,
	item_idx: int,
	title:    string,
	subtitle: string,
	badge:    string,
	kind:     string,
}

Toc_Entry :: struct {
	text:      string,
	sub:       bool,
	anchor_id: string,
}

Docs_App :: struct {
	data:            Docs_Data,
	total_symbols:   int,
	dark:            bool, // default false = Light (matches <html data-theme="light">)

	font_sans:       sati.Font,
	font_sans_bold:  sati.Font,
	font_mono:       sati.Font,
	font_mono_bold:  sati.Font,

	pillar:          Pillar,
	guide_idx:       int,
	verbose_idx:     int,
	api_idx:         int, // -1 = "All Categories (SDL3 Index)" overview grid
	highlight_sym:   string,
	need_scroll_top: bool,
	scroll_target_id: string,

	// Centered Search Modal (Ctrl+K or /)
	search_open:     bool,
	search_focus_req: bool,
	search_scope:    Search_Scope,
	search_buf:      [dynamic]u8,

	// API Reference filters + collapsible accordion state
	api_vis:         Vis_Filter,
	api_plat:        string, // "", "Linux", "Windows", "Android"
	api_kind:        string, // "", "proc", "struct", "enum", "const", "shader", "jni"
	api_filter:      [dynamic]u8,
	api_page:        int,
	open_symbols:    map[string]bool,

	// Interactive widget state
	w_fp_mode:       int,
	w_fp_stage:      int,
	w_bs_mode:       int,
	w_cl_fg_hex:     [dynamic]u8,
	w_cl_bg_hex:     [dynamic]u8,
	w_cl_alpha:      f32,
	w_ring_state:    [5]int,
	w_ring_slot_gen: [5]int,
	w_ring_gen:      int,
	w_ring_next:     int,
	w_ring_resized:  bool,
}

g_app: Docs_App

load_first_font :: proc(candidates: []cstring, size: f32) -> sati.Font {
	for path in candidates {
		if os.exists(string(path)) {
			if f, err := sati.load_font(path, size); err == .None {
				return f
			}
		}
	}
	return {}
}

init_docs_fonts :: proc(app: ^Docs_App) {
	sans_reg := [?]cstring{
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSans.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
		"/usr/share/fonts/liberation/LiberationSans-Regular.ttf",
		"C:/Windows/Fonts/segoeui.ttf",
	}
	sans_bold := [?]cstring{
		"/usr/share/fonts/noto/NotoSans-Bold.ttf",
		"/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
		"/usr/share/fonts/liberation/LiberationSans-Bold.ttf",
		"C:/Windows/Fonts/segoeuib.ttf",
	}
	mono_reg := [?]cstring{
		"/usr/share/fonts/noto/NotoSansMono-Regular.ttf",
		"/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSansMono.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
		"C:/Windows/Fonts/consola.ttf",
	}
	mono_bold := [?]cstring{
		"/usr/share/fonts/noto/NotoSansMono-Bold.ttf",
		"/usr/share/fonts/TTF/JetBrainsMono-Bold.ttf",
		"/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",
		"C:/Windows/Fonts/consolab.ttf",
	}
	app.font_sans      = load_first_font(sans_reg[:], 15)
	app.font_sans_bold = load_first_font(sans_bold[:], 15)
	app.font_mono      = load_first_font(mono_reg[:], 13)
	app.font_mono_bold = load_first_font(mono_bold[:], 13)
	if app.font_sans != 0 {
		_ = sati.set_default_font(app.font_sans)
	}
}

navigate_to :: proc(app: ^Docs_App, pillar: Pillar, idx: int, highlight := "") {
	app.pillar = pillar
	switch pillar {
	case .Guide:
		app.guide_idx = clamp(idx, 0, max(0, len(app.data.guide) - 1))
	case .Verbose:
		app.verbose_idx = clamp(idx, 0, max(0, len(app.data.verbose) - 1))
	case .API:
		if idx < 0 {
			app.api_idx = -1
		} else {
			app.api_idx = clamp(idx, 0, max(0, len(app.data.api_categories) - 1))
		}
		app.api_page = 0
	}
	app.highlight_sym = highlight
	if len(highlight) > 0 && pillar == .API && app.api_idx >= 0 {
		key := fmt.tprintf("%s::%s", app.data.api_categories[app.api_idx].id, highlight)
		app.open_symbols[strings.clone(key)] = true
	}
	app.need_scroll_top = true
	app.scroll_target_id = ""
}

navigate_verbose_by_id :: proc(app: ^Docs_App, vid: string) {
	for ch, i in app.data.verbose {
		if ch.id == vid {
			navigate_to(app, .Verbose, i)
			return
		}
	}
}

collect_toc :: proc(app: ^Docs_App) -> []Toc_Entry {
	entries := make([dynamic]Toc_Entry, 0, 16, context.temp_allocator)
	blocks: []Doc_Block
	prefix := ""
	switch app.pillar {
	case .Guide:
		if len(app.data.guide) > 0 {
			pg := app.data.guide[clamp(app.guide_idx, 0, len(app.data.guide) - 1)]
			blocks = pg.blocks
			prefix = fmt.tprintf("g_%s", pg.id)
		}
	case .Verbose:
		if len(app.data.verbose) > 0 {
			ch := app.data.verbose[clamp(app.verbose_idx, 0, len(app.data.verbose) - 1)]
			blocks = ch.blocks
			prefix = fmt.tprintf("v_%s", ch.id)
		}
	case .API:
		return nil
	}
	for blk, bi in blocks {
		if blk.kind == "h2" || blk.kind == "h3" {
			append(&entries, Toc_Entry{
				text      = blk.text,
				sub       = blk.kind == "h3",
				anchor_id = fmt.tprintf("%s_h_%d", prefix, bi),
			})
		}
	}
	return entries[:]
}

draw_ui :: proc(ctx: ^sati.Context) {
	app := &g_app
	p := make_doc_palette(app.dark)

	// Scroll to top or to clicked TOC heading
	vp_id := sati.scroll_pane_viewport_id(sati.id("docs_main_scroll"))
	if app.need_scroll_top && vp_id.id != 0 {
		app.need_scroll_top = false
		sati.set_scroll_offset({0, 0}, vp_id)
	}
	if len(app.scroll_target_id) > 0 && vp_id.id != 0 {
		if hb, hok := sati.previous_bounds(sati.id(app.scroll_target_id)); hok {
			if vb, vok := sati.previous_bounds(vp_id); vok {
				cur := sati.get_scroll_info(vp_id).offset
				target_y := max(f32(0), cur.y + (hb.y - vb.y) - 16)
				sati.set_scroll_offset({0, target_y}, vp_id)
			}
		}
		app.scroll_target_id = ""
	}

	// Global keyboard shortcuts (Ctrl+K opens search modal, Esc closes)
	if sati.shortcut_pressed(.K, {.Ctrl}) && !app.search_open {
		app.search_open = true
		app.search_focus_req = true
	}
	if sati.key_pressed(.Escape) && app.search_open {
		app.search_open = false
	}

	root := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = p.bg,
	}
	if sati.box(root, sati.id("docs_root")) {
		draw_topbar(app, p)

		// 3-column shell matching .layout in style.css
		if sati.box(sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.grow(),
			height           = sati.grow(),
		}, sati.id("docs_shell")) {
			draw_sidebar(app, p)
			draw_main_column(app, p)
			draw_toc_sidebar(app, p)
		}

		if app.search_open {
			draw_search_modal(app, p)
		}
	}
}

// ============================================================================
// Topbar (56px, exact match to .topbar in index.html + style.css)
// ============================================================================

draw_pillar_tab :: proc(app: ^Docs_App, id_str, label: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	borders := active ? []sati.Border{{width = sati.insets(1), color = p.accent_border}} : nil
	cfg := sati.Box_Config{
		padding       = {left = 12, right = 12, top = 6, bottom = 6},
		corner_radius = sati.corners(5),
		color         = active ? p.accent_soft : sati.RGBA{},
		border        = borders,
		alignment     = {x = .Center, y = .Center},
	}
	if sati.box(cfg, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered {
			sati.set_cursor(.Pointer)
			if !active {
				sati.draw_rect({0, 0, 1, 1}, p.bg_subtle, sati.corners(5), .Normalized)
			}
		}
		if inter.activated do clicked = true
		ui_label(label, 14, active ? p.accent : p.ink_secondary, active ? app.font_sans_bold : app.font_sans, .None)
	}
	return clicked
}

Theme_Icon_Data :: struct {
	dark:  bool,
	color: sati.RGBA,
	bg:    sati.RGBA,
}

paint_theme_icon :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, raw_data: rawptr) {
	d := (^Theme_Icon_Data)(raw_data)^
	cx := bounds.width * 0.5
	cy := bounds.height * 0.5
	if d.dark {
		// Sun icon (circle + 8 rays)
		sati.paint_canvas_circle(canvas, {cx, cy}, 3.6, d.color)
		for i in 0 ..< 8 {
			a := f32(i) * (3.14159265 / 4.0)
			ca := f32(1)
			sa := f32(0)
			switch i {
			case 0: ca, sa = 1, 0
			case 1: ca, sa = 0.7071, 0.7071
			case 2: ca, sa = 0, 1
			case 3: ca, sa = -0.7071, 0.7071
			case 4: ca, sa = -1, 0
			case 5: ca, sa = -0.7071, -0.7071
			case 6: ca, sa = 0, -1
			case 7: ca, sa = 0.7071, -0.7071
			}
			sati.paint_canvas_line(canvas, {cx + ca * 5.6, cy + sa * 5.6}, {cx + ca * 7.8, cy + sa * 7.8}, d.color, 1.4)
		}
	} else {
		// Crescent moon icon (solid circle carved by offset bg circle)
		sati.paint_canvas_circle(canvas, {cx, cy}, 6.2, d.color)
		sati.paint_canvas_circle(canvas, {cx + 2.8, cy - 2.2}, 5.2, d.bg)
	}
}

draw_topbar :: proc(app: ^Docs_App, p: Doc_Palette) {
	hb := []sati.Border{{width = {bottom = 1}, color = p.border}}
	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		height           = sati.fixed(56),
		padding          = {left = 18, right = 18},
		child_gap        = 12,
		color            = p.bg_elevated,
		border           = hb,
		alignment        = {x = .Start, y = .Center},
	}, sati.id("docs_topbar")) {
		// Brand (.brand)
		if sati.box(sati.Box_Config{
			layout_direction = .LeftToRight,
			child_gap        = 9,
			alignment        = {x = .Start, y = .Center},
		}, sati.id("brand_link")) {
			inter := sati.interact()
			if inter.hovered do sati.set_cursor(.Pointer)
			if inter.activated do navigate_to(app, .Guide, 0)

			if sati.box(sati.Box_Config{
				width         = sati.fixed(26),
				height        = sati.fixed(26),
				corner_radius = sati.corners(6),
				color         = p.accent,
				alignment     = {x = .Center, y = .Center},
			}) {
				ui_label("S", 14, p.white, app.font_sans_bold, .None)
			}
			ui_label("Sati", 16, p.ink, app.font_sans_bold, .None)
			ui_label("Documentation", 14, p.ink_muted, app.font_sans, .None)
		}

		if sati.box(sati.Box_Config{width = sati.fixed(8)}) {}

		// Pillar tabs (.pillar-tabs)
		if draw_pillar_tab(app, "tab_guide", "General Guide", app.pillar == .Guide, p) {
			navigate_to(app, .Guide, app.guide_idx)
		}
		if draw_pillar_tab(app, "tab_verbose", "Verbose Deep-Dive", app.pillar == .Verbose, p) {
			navigate_to(app, .Verbose, app.verbose_idx)
		}
		if draw_pillar_tab(app, "tab_api", "API Reference", app.pillar == .API, p) {
			navigate_to(app, .API, app.api_idx)
		}

		if sati.box(sati.Box_Config{width = sati.grow()}) {}

		// Search trigger button (.search-trigger)
		stb := []sati.Border{{width = sati.insets(1), color = p.border}}
		if sati.box(sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.fixed(330),
			height           = sati.fixed(34),
			padding          = {left = 12, right = 8},
			child_gap        = 8,
			corner_radius    = sati.corners(5),
			color            = p.bg_subtle,
			border           = stb,
			alignment        = {x = .Start, y = .Center},
		}, sati.id("search_trigger")) {
			inter := sati.interact()
			if inter.hovered do sati.set_cursor(.Pointer)
			if inter.activated {
				app.search_open = true
				app.search_focus_req = true
			}
			if sati.box(sati.Box_Config{width = sati.grow(0), clip = {horizontal = true}}) {
				ui_label("Search guide, 14 deep-dives, and 2,887...", 13, p.ink_muted, app.font_sans, .None)
			}
			if sati.box(sati.Box_Config{
				padding       = {left = 6, right = 6, top = 1, bottom = 1},
				corner_radius = sati.corners(4),
				color         = p.bg_elevated,
				border        = []sati.Border{{width = sati.insets(1), color = p.border}},
			}) {
				ui_label("/", 11, p.ink_muted, app.font_mono, .None)
			}
		}

		// Theme toggle icon button (.icon-btn, 34x34)
		if sati.box(sati.Box_Config{
			width         = sati.fixed(34),
			height        = sati.fixed(34),
			corner_radius = sati.corners(5),
			color         = p.bg_subtle,
			border        = []sati.Border{{width = sati.insets(1), color = p.border}},
			alignment     = {x = .Center, y = .Center},
		}, sati.id("theme_toggle")) {
			inter := sati.interact()
			if inter.hovered do sati.set_cursor(.Pointer)
			if inter.activated {
				app.dark = !app.dark
				sync_docs_theme(make_doc_palette(app.dark), app.dark)
			}
			sati.draw_custom(paint_theme_icon, Theme_Icon_Data{dark = app.dark, color = p.ink, bg = p.bg_subtle})
		}
	}
}

// ============================================================================
// Left Sidebar (276px, exact match to .sidebar in style.css)
// ============================================================================

draw_sidebar_link :: proc(app: ^Docs_App, id_str, label, count_str: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	cfg := sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {left = 10, right = 10, top = 6, bottom = 6},
		child_gap        = 8,
		corner_radius    = sati.corners(5),
		color            = active ? p.accent_soft : sati.RGBA{},
		alignment        = {x = .Start, y = .Center},
	}
	if sati.box(cfg, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered {
			sati.set_cursor(.Pointer)
			if !active {
				sati.draw_rect({0, 0, 1, 1}, p.bg, sati.corners(5), .Normalized)
			}
		}
		if inter.activated do clicked = true
		if sati.box(sati.Box_Config{width = sati.grow()}) {
			ui_label(label, 13, active ? p.accent : p.ink_secondary, active ? app.font_sans_bold : app.font_sans, .Words, 18)
		}
		if len(count_str) > 0 {
			ui_label(count_str, 11, p.ink_muted, app.font_sans, .None)
		}
	}
	return clicked
}

draw_sidebar_group_title :: proc(app: ^Docs_App, title: string, top_pad: f32, p: Doc_Palette) {
	if sati.box(sati.Box_Config{padding = {left = 10, top = top_pad, bottom = 6}}) {
		ui_label(title, 12, p.ink_muted, app.font_sans_bold, .None)
	}
}

draw_sidebar :: proc(app: ^Docs_App, p: Doc_Palette) {
	sp_cfg := sati.DEFAULT_SCROLL_PANE
	sp_cfg.width = sati.fixed(276)
	sp_cfg.height = sati.grow()
	sp_cfg.layout_direction = .TopToBottom
	sp_cfg.padding = {left = 12, right = 12, top = 16, bottom = 32}
	sp_cfg.child_gap = 2
	sp_cfg.color = p.bg_subtle
	sp_cfg.border = []sati.Border{{width = {right = 1}, color = p.border}}

	if sati.scroll_pane(sp_cfg, sati.id("docs_sidebar_scroll")) {
		switch app.pillar {
		case .Guide:
			draw_sidebar_group_title(app, "General Guide", 0, p)
			for page, i in app.data.guide {
				if draw_sidebar_link(app, fmt.tprintf("sb_g_%d", i), page.title, "", i == app.guide_idx, p) {
					navigate_to(app, .Guide, i)
				}
			}

		case .Verbose:
			last_group := ""
			for ch, i in app.data.verbose {
				if ch.group != last_group {
					last_group = ch.group
					draw_sidebar_group_title(app, ch.group, i == 0 ? 0 : 16, p)
				}
				lbl := fmt.tprintf("%d. %s", ch.num, ch.short_title)
				if draw_sidebar_link(app, fmt.tprintf("sb_v_%d", i), lbl, "", i == app.verbose_idx, p) {
					navigate_to(app, .Verbose, i)
				}
			}

		case .API:
			draw_sidebar_group_title(app, "Overview", 0, p)
			if draw_sidebar_link(app, "sb_api_overview", "All Categories (SDL3 Index)", "", app.api_idx == -1, p) {
				navigate_to(app, .API, -1)
			}
			last_group := ""
			for cat, i in app.data.api_categories {
				if cat.group != last_group {
					last_group = cat.group
					draw_sidebar_group_title(app, cat.group, 16, p)
				}
				if draw_sidebar_link(app, fmt.tprintf("sb_a_%d", i), cat.title, fmt.tprintf("%d", len(cat.items)), i == app.api_idx, p) {
					navigate_to(app, .API, i)
				}
			}
		}
	}
}

// ============================================================================
// Right Sidebar: "On this page" TOC (224px, exact match to .toc in style.css)
// ============================================================================

draw_toc_sidebar :: proc(app: ^Docs_App, p: Doc_Palette) {
	toc := collect_toc(app)
	if sati.box(sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.fixed(224),
		height           = sati.grow(),
		padding          = {left = 16, right = 16, top = 24, bottom = 24},
		child_gap        = 4,
		color            = p.bg,
		border           = []sati.Border{{width = {left = 1}, color = p.border}},
	}, sati.id("docs_toc")) {
		if sati.box(sati.Box_Config{padding = {bottom = 6}}) {
			ui_label("On this page", 12, p.ink_muted, app.font_sans_bold, .None)
		}
		for entry, i in toc {
			if sati.box(sati.Box_Config{
				width   = sati.grow(),
				padding = {left = entry.sub ? 12 : 0, top = 3, bottom = 3},
			}, sati.id(fmt.tprintf("toc_%d", i))) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated {
					app.scroll_target_id = entry.anchor_id
				}
				ui_label(entry.text, entry.sub ? 12 : 12, inter.hovered ? p.accent : p.ink_muted, app.font_sans, .Words, 17)
			}
		}
	}
}

// ============================================================================
// Center Main Column (centered max-width 920px + .pager + .doc-footer)
// ============================================================================

draw_blocks :: proc(app: ^Docs_App, prefix: string, blocks: []Doc_Block, p: Doc_Palette) {
	for blk, bi in blocks {
		bid := fmt.tprintf("%s_b_%d", prefix, bi)
		switch blk.kind {
		case "h2":
			hid := fmt.tprintf("%s_h_%d", prefix, bi)
			if sati.box(sati.Box_Config{
				width   = sati.grow(),
				padding = {top = 20, bottom = 6},
				border  = []sati.Border{{width = {bottom = 1}, color = p.border}},
			}, sati.id(hid)) {
				doc_selectable(fmt.tprintf("%s_t", hid), blk.text, 21, p.ink, app.font_sans_bold, 28)
			}
		case "h3":
			hid := fmt.tprintf("%s_h_%d", prefix, bi)
			if sati.box(sati.Box_Config{
				width   = sati.grow(),
				padding = {top = 14, bottom = 2},
			}, sati.id(hid)) {
				doc_selectable(fmt.tprintf("%s_t", hid), blk.text, 16, p.ink, app.font_sans_bold, 22)
			}
		case "p":
			doc_selectable(bid, blk.text, 15, p.ink, app.font_sans, 24)
		case "ul", "ol":
			if sati.box(sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				padding          = {left = 14},
				child_gap        = 6,
			}) {
				for item, li in blk.items {
					if sati.box(sati.Box_Config{
						layout_direction = .LeftToRight,
						width            = sati.grow(),
						child_gap        = 8,
						alignment        = {x = .Start, y = .Start},
					}) {
						bullet := blk.kind == "ol" ? fmt.tprintf("%d.", li + 1) : "•"
						ui_label(bullet, 15, p.ink_secondary, app.font_sans_bold, .None)
						if sati.box(sati.Box_Config{width = sati.grow()}) {
							doc_selectable(fmt.tprintf("%s_li_%d", bid, li), item, 15, p.ink, app.font_sans, 23)
						}
					}
				}
			}
		case "callout":
			doc_callout(app, bid, blk.variant, blk.title, blk.text, p)
		case "code":
			doc_code_block(app, bid, blk.code, blk.title, blk.lang, p)
		case "case_tabs":
			doc_case_tabs(app, bid, blk.cases, p)
		case "table":
			doc_table(app, bid, blk.headers, blk.rows, p)
		case "widget":
			draw_interactive_widget(app, blk.widget_id, blk.title, blk.text, p)
		}
	}
}

draw_pager_card :: proc(app: ^Docs_App, id_str, caption, title: string, align_end: bool, p: Doc_Palette) -> bool {
	clicked := false
	if sati.box(sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.fit(190),
		padding          = {left = 14, right = 14, top = 10, bottom = 10},
		child_gap        = 2,
		corner_radius    = sati.corners(8),
		color            = p.bg_subtle,
		border           = []sati.Border{{width = sati.insets(1), color = p.border}},
		alignment        = {x = align_end ? .End : .Start, y = .Center},
	}, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered do sati.set_cursor(.Pointer)
		if inter.activated do clicked = true
		ui_label(caption, 11, p.ink_muted, app.font_sans, .None)
		ui_label(title, 14, p.ink, app.font_sans_bold, .None)
	}
	return clicked
}

draw_main_column :: proc(app: ^Docs_App, p: Doc_Palette) {
	vp := sati.get_viewport_size()
	avail_w := max(f32(320), vp.x - 276 - 224)
	content_w := min(f32(920), avail_w - 14)

	sp_cfg := sati.DEFAULT_SCROLL_PANE
	sp_cfg.width = sati.fixed(avail_w)
	sp_cfg.height = sati.grow()
	sp_cfg.clip = {horizontal = true}
	sp_cfg.layout_direction = .TopToBottom
	sp_cfg.alignment = {x = .Center, y = .Start}
	sp_cfg.color = p.bg

	if sati.scroll_pane(sp_cfg, sati.id("docs_main_scroll")) {
		// Centered .content container (max-width: 920px, padding: 32px 36px 56px)
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.fixed(content_w),
			padding          = {left = 36, right = 36, top = 32, bottom = 48},
			child_gap        = 14,
			clip             = {horizontal = true},
		}) {
			switch app.pillar {
			case .Guide:
				draw_guide_page(app, p)
			case .Verbose:
				draw_verbose_page(app, p)
			case .API:
				if app.api_idx < 0 {
					draw_api_overview(app, p)
				} else {
					draw_api_category(app, p)
				}
			}
		}

		// .doc-footer
		if sati.box(sati.Box_Config{
			width     = sati.grow(),
			padding   = {left = 36, right = 36, top = 18, bottom = 18},
			border    = []sati.Border{{width = {top = 1}, color = p.border}},
			alignment = {x = .Center, y = .Center},
		}) {
			ui_label("Sati Immediate-Mode GUI Library for Odin · Zero-SDL Native Wayland / Win32 / Android · CPU Tile & Vulkan Compute Renderers", 12, p.ink_muted, app.font_sans, .Words)
		}
	}
}

draw_guide_page :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.guide) == 0 do return
	page := app.data.guide[clamp(app.guide_idx, 0, len(app.data.guide) - 1)]

	doc_selectable("g_h1", page.title, 30, p.ink, app.font_sans_bold, 38)
	doc_selectable("g_lead", page.summary, 16, p.ink_secondary, app.font_sans, 25)

	draw_blocks(app, fmt.tprintf("g_%s", page.id), page.blocks, p)

	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {top = 24},
		border           = []sati.Border{{width = {top = 1}, color = p.border}},
	}) {
		if app.guide_idx > 0 {
			prev := app.data.guide[app.guide_idx - 1]
			if draw_pager_card(app, "g_prev", "Previous", prev.title, false, p) {
				navigate_to(app, .Guide, app.guide_idx - 1)
			}
		}
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.guide_idx + 1 < len(app.data.guide) {
			next := app.data.guide[app.guide_idx + 1]
			if draw_pager_card(app, "g_next", "Next", next.title, true, p) {
				navigate_to(app, .Guide, app.guide_idx + 1)
			}
		}
	}
}

draw_verbose_page :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.verbose) == 0 do return
	ch := app.data.verbose[clamp(app.verbose_idx, 0, len(app.data.verbose) - 1)]

	doc_selectable("v_h1", fmt.tprintf("Chapter %d — %s", ch.num, ch.title), 30, p.ink, app.font_sans_bold, 38)
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6, alignment = {x = .Start, y = .Center}}) {
		doc_badge(ch.group, p.accent_soft, p.accent, app.font_sans_bold)
		for f in ch.files {
			doc_badge(f, p.bg_subtle, p.ink_secondary, app.font_mono, p.border)
		}
	}
	doc_selectable("v_lead", ch.summary, 16, p.ink_secondary, app.font_sans, 25)

	draw_blocks(app, fmt.tprintf("v_%s", ch.id), ch.blocks, p)

	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {top = 24},
		border           = []sati.Border{{width = {top = 1}, color = p.border}},
	}) {
		if app.verbose_idx > 0 {
			prev := app.data.verbose[app.verbose_idx - 1]
			if draw_pager_card(app, "v_prev", "Previous Chapter", fmt.tprintf("%d. %s", prev.num, prev.short_title), false, p) {
				navigate_to(app, .Verbose, app.verbose_idx - 1)
			}
		}
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.verbose_idx + 1 < len(app.data.verbose) {
			next := app.data.verbose[app.verbose_idx + 1]
			if draw_pager_card(app, "v_next", "Next Chapter", fmt.tprintf("%d. %s", next.num, next.short_title), true, p) {
				navigate_to(app, .Verbose, app.verbose_idx + 1)
			}
		}
	}
}

// ============================================================================
// API Reference: Overview Grid (.api-summary-grid) + Category Page (html_api.png)
// ============================================================================

draw_api_overview :: proc(app: ^Docs_App, p: Doc_Palette) {
	doc_selectable("api_ov_h1", "API Reference — Complete Symbol Index", 30, p.ink, app.font_sans_bold, 38)
	doc_selectable("api_ov_lead", fmt.tprintf("All %d public and private symbols across Sati's 19 SDL3-style categories (Odin sources, Vulkan GLSL shaders, and Android Java bridge).", app.total_symbols), 16, p.ink_secondary, app.font_sans, 25)

	// 2-column grid of category cards (.api-summary-grid)
	i := 0
	for i < len(app.data.api_categories) {
		if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 12}) {
			for col in 0 ..< 2 {
				idx := i + col
				if idx >= len(app.data.api_categories) {
					if sati.box(sati.Box_Config{width = sati.grow()}) {}
					continue
				}
				cat := app.data.api_categories[idx]
				if sati.box(sati.Box_Config{
					layout_direction = .TopToBottom,
					width            = sati.grow(),
					padding          = {left = 16, right = 16, top = 14, bottom = 14},
					child_gap        = 6,
					corner_radius    = sati.corners(8),
					color            = p.bg_elevated,
					border           = []sati.Border{{width = sati.insets(1), color = p.border}},
				}, sati.id(fmt.tprintf("cat_card_%d", idx))) {
					inter := sati.interact()
					if inter.hovered do sati.set_cursor(.Pointer)
					if inter.activated do navigate_to(app, .API, idx)

					if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), alignment = {x = .Start, y = .Center}}) {
						ui_label(cat.title, 15, p.ink, app.font_sans_bold, .Words)
						if sati.box(sati.Box_Config{width = sati.grow()}) {}
						doc_badge(fmt.tprintf("%d", len(cat.items)), p.bg_subtle, p.ink_muted, app.font_sans_bold, p.border)
					}
					ui_label(cat.summary, 13, p.ink_secondary, app.font_sans, .Words, 19)
				}
			}
		}
		i += 2
	}
}

draw_api_category :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.api_categories) == 0 do return
	cat := app.data.api_categories[clamp(app.api_idx, 0, len(app.data.api_categories) - 1)]

	doc_selectable("api_h1", cat.title, 30, p.ink, app.font_sans_bold, 38)

	// Meta pills row: "127 symbols" + "Read Verbose Deep-Dive ->"
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 8, alignment = {x = .Start, y = .Center}}) {
		doc_badge(fmt.tprintf("%d symbols", len(cat.items)), p.bg_subtle, p.ink_secondary, app.font_sans_bold, p.border)
		if len(cat.verbose_id) > 0 {
			if sati.box(sati.Box_Config{
				padding       = {left = 10, right = 10, top = 3, bottom = 3},
				corner_radius = sati.corners(999),
				color         = p.accent_soft,
			}, sati.id("api_jump_verbose")) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated do navigate_verbose_by_id(app, cat.verbose_id)
				ui_label("Read Verbose Deep-Dive ->", 12, p.accent, app.font_sans_bold, .None)
			}
		}
	}

	doc_selectable("api_lead", cat.summary, 16, p.ink_secondary, app.font_sans, 25)

	// 2-row .api-toolbar matching html_api.png 1:1
	if sati.box(sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = {left = 14, right = 14, top = 12, bottom = 12},
		child_gap        = 10,
		corner_radius    = sati.corners(8),
		color            = p.bg_subtle,
		border           = []sati.Border{{width = sati.insets(1), color = p.border}},
	}) {
		// Row 1: Filter input + Visibility pills + Platform pills
		if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 4, alignment = {x = .Start, y = .Center}}) {
			fres := sati.text_input(&app.api_filter, sati.Text_Input_Config{
				box = sati.Box_Config{
					width = sati.grow(200), height = sati.fixed(30),
					padding = {left = 10, right = 10, top = 5, bottom = 5},
					corner_radius = sati.corners(5), color = p.bg,
					border = []sati.Border{{width = sati.insets(1), color = p.border}},
				},
				font = app.font_sans, font_size = 13, text_color = p.ink,
				placeholder = fmt.tprintf("Filter %d symbols in %s...", len(cat.items), cat.title),
				placeholder_color = p.ink_muted, caret_color = p.accent,
			}, sati.id("api_cat_filter"))
			if fres.changed do app.api_page = 0

			if doc_filter_pill(app, "vis_all", "All", app.api_vis == .All, p) { app.api_vis = .All; app.api_page = 0 }
			if doc_filter_pill(app, "vis_pub", "Public", app.api_vis == .Public, p) { app.api_vis = .Public; app.api_page = 0 }
			if doc_filter_pill(app, "vis_priv", "Private", app.api_vis == .Private, p) { app.api_vis = .Private; app.api_page = 0 }

			if sati.box(sati.Box_Config{width = sati.fixed(4)}) {}

			plats := [4]string{"", "Linux", "Windows", "Android"}
			plabels := [4]string{"All OS", "Linux", "Windows", "Android"}
			for pl, pi in plats {
				if doc_filter_pill(app, fmt.tprintf("pl_%d", pi), plabels[pi], app.api_plat == pl, p) {
					app.api_plat = pl
					app.api_page = 0
				}
			}
		}

		// Row 2: Kind pills
		if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 6, alignment = {x = .Start, y = .Center}}) {
			kinds := [7]string{"", "proc", "struct", "enum", "const", "shader", "jni"}
			klabels := [7]string{"All Kinds", "Proc", "Struct", "Enum", "Const", "Shader", "JNI"}
			for k, ki in kinds {
				if doc_filter_pill(app, fmt.tprintf("kind_%d", ki), klabels[ki], app.api_kind == k, p) {
					app.api_kind = k
					app.api_page = 0
				}
			}
		}
	}

	// Collect matching indices
	qf := strings.trim_space(string(app.api_filter[:]))
	matches := make([dynamic]int, 0, len(cat.items), context.temp_allocator)
	for it, idx in cat.items {
		if app.api_vis == .Public && it.is_private do continue
		if app.api_vis == .Private && !it.is_private do continue
		if len(app.api_plat) > 0 && it.platform != app.api_plat do continue
		if len(app.api_kind) > 0 && it.kind != app.api_kind do continue
		if len(qf) > 0 && !contains_fold(it.name, qf) && !contains_fold(it.doc, qf) && !contains_fold(it.file, qf) {
			continue
		}
		append(&matches, idx)
	}

	PAGE_SIZE :: 60
	if len(app.highlight_sym) > 0 {
		for m_idx, pos in matches {
			if cat.items[m_idx].name == app.highlight_sym {
				app.api_page = pos / PAGE_SIZE
				break
			}
		}
	}

	total_m := len(matches)
	max_page := max(0, (total_m - 1) / PAGE_SIZE)
	app.api_page = clamp(app.api_page, 0, max_page)
	start_i := app.api_page * PAGE_SIZE
	end_i := min(total_m, start_i + PAGE_SIZE)

	// Count + optional pagination strip
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8, alignment = {x = .Start, y = .Center}}) {
		ui_label(fmt.tprintf("Showing %d of %d symbols", total_m, len(cat.items)), 13, p.ink_muted, app.font_sans, .None)
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.api_page > 0 {
			if doc_filter_pill(app, "api_pg_prev", "<- Prev", false, p) {
				app.api_page -= 1; app.highlight_sym = ""; app.need_scroll_top = true
			}
		}
		if app.api_page < max_page {
			if doc_filter_pill(app, "api_pg_next", "Next ->", false, p) {
				app.api_page += 1; app.highlight_sym = ""; app.need_scroll_top = true
			}
		}
	}

	// Collapsible accordion .symbol-card rows matching html_api.png 1:1
	for mi in start_i ..< end_i {
		item := cat.items[matches[mi]]
		sym_key := fmt.tprintf("%s::%s", cat.id, item.name)
		is_open := app.open_symbols[sym_key]
		is_hl := len(app.highlight_sym) > 0 && item.name == app.highlight_sym

		cb := []sati.Border{{width = sati.insets(is_hl ? 2 : 1), color = is_hl ? p.accent : p.border}}
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			corner_radius    = sati.corners(8),
			color            = p.bg_elevated,
			border           = cb,
			clip             = {horizontal = true, vertical = true},
		}, sati.id(fmt.tprintf("sym_%s_%d", cat.id, matches[mi]))) {
			// .symbol-head (click to expand/collapse)
			if sati.box(sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				padding          = {left = 14, right = 14, top = 10, bottom = 10},
				child_gap        = 8,
				alignment        = {x = .Start, y = .Center},
			}, sati.id(fmt.tprintf("sym_hd_%s_%d", cat.id, matches[mi]))) {
				inter := sati.interact()
				if inter.hovered {
					sati.set_cursor(.Pointer)
					sati.draw_rect({0, 0, 1, 1}, p.bg_subtle, {}, .Normalized)
				}
				if inter.activated {
					if is_open {
						delete_key(&app.open_symbols, sym_key)
						is_open = false
					} else {
						app.open_symbols[strings.clone(sym_key)] = true
						is_open = true
					}
				}

				ui_label(item.name, 14, p.ink, app.font_mono_bold, .None)
				doc_badge(item.kind, p.accent_soft, p.accent, app.font_sans_bold)
				if item.is_private {
					doc_badge("private", p.amber_soft, p.amber, app.font_sans_bold)
				} else {
					doc_badge("public", p.green_soft, p.green, app.font_sans_bold)
				}
				if len(item.platform) > 0 && item.platform != "All" {
					doc_badge(item.platform, p.purple_soft, p.purple, app.font_sans_bold)
				}
				if sati.box(sati.Box_Config{width = sati.grow()}) {}
				loc := item.line > 0 ? fmt.tprintf("%s:%d", item.file, item.line) : item.file
				ui_label(loc, 12, p.ink_muted, app.font_mono, .None)
			}

			// .symbol-body (only rendered when expanded!)
			if is_open {
				if sati.box(sati.Box_Config{
					layout_direction = .TopToBottom,
					width            = sati.grow(),
					padding          = {left = 16, right = 16, top = 14, bottom = 14},
					child_gap        = 10,
					border           = []sati.Border{{width = {top = 1}, color = p.border}},
				}) {
					if len(item.sig) > 0 {
						doc_code_block(app, fmt.tprintf("sig_%s_%d", cat.id, matches[mi]), item.sig, "Signature", "odin", p)
					}
					if len(item.doc) > 0 {
						doc_selectable(fmt.tprintf("doc_%s_%d", cat.id, matches[mi]), item.doc, 14, p.ink, app.font_sans, 21)
					}
					if len(item.cases) > 0 {
						doc_case_tabs(app, fmt.tprintf("sc_%s_%d", cat.id, matches[mi]), item.cases, p)
					} else if len(item.example) > 0 {
						doc_code_block(app, fmt.tprintf("ex_%s_%d", cat.id, matches[mi]), item.example, "Example", "odin", p)
					}
				}
			}
		}
	}
}

// ============================================================================
// Centered Modal Search Dialog (exact match to #search-modal in index.html)
// ============================================================================

draw_search_modal :: proc(app: ^Docs_App, p: Doc_Palette) {
	vp := sati.get_viewport_size()
	// Fullscreen dimmed backdrop
	if sati.box(sati.Box_Config{
		width     = sati.fixed(vp.x),
		height    = sati.fixed(vp.y),
		padding   = {top = 72},
		color     = sati.color_hex(0x0a0e14, 0.52),
		alignment = {x = .Center, y = .Start},
		floating  = sati.Floating_Config{anchor = .Viewport, offset = {0, 0}, z_index = 300},
	}, sati.id("search_modal_backdrop")) {
		b_inter := sati.interact()
		if b_inter.activated {
			app.search_open = false
		}

		// Centered 760px dialog (.search-dialog)
		shadows := []sati.Shadow{{offset = {0, 16}, blur = 40, color = p.shadow_lg}}
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.fixed(min(f32(760), vp.x - 32)),
			height           = sati.fit(180, min(f32(600), vp.y - 120)),
			corner_radius    = sati.corners(10),
			color            = p.bg_elevated,
			border           = []sati.Border{{width = sati.insets(1), color = p.border_strong}},
			shadow           = shadows,
			clip             = {horizontal = true, vertical = true},
		}, sati.id("search_dialog")) {
			// Input row (.search-input-row)
			if sati.box(sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				padding          = {left = 14, right = 14, top = 10, bottom = 10},
				child_gap        = 8,
				border           = []sati.Border{{width = {bottom = 1}, color = p.border}},
				alignment        = {x = .Start, y = .Center},
			}) {
				if app.search_focus_req {
					sati.set_focus(sati.id("modal_search_input"))
					app.search_focus_req = false
				}
				_ = sati.text_input(&app.search_buf, sati.Text_Input_Config{
					box = sati.Box_Config{width = sati.grow(), height = sati.fixed(28), color = sati.RGBA{}},
					font = app.font_sans, font_size = 15, text_color = p.ink,
					placeholder = "Type a symbol, proc, struct, shader, or topic (e.g. open_control, dmabuf, backdrop_blur)...",
					placeholder_color = p.ink_muted, caret_color = p.accent,
				}, sati.id("modal_search_input"))

				if doc_filter_pill(app, "sc_all", "All", app.search_scope == .All, p) do app.search_scope = .All
				if doc_filter_pill(app, "sc_g", "Guide", app.search_scope == .Guide, p) do app.search_scope = .Guide
				if doc_filter_pill(app, "sc_v", "Verbose", app.search_scope == .Verbose, p) do app.search_scope = .Verbose
				if doc_filter_pill(app, "sc_a", "API", app.search_scope == .API, p) do app.search_scope = .API

				if sati.box(sati.Box_Config{
					width = sati.fixed(28), height = sati.fixed(28),
					corner_radius = sati.corners(5), color = p.bg_subtle,
					border = []sati.Border{{width = sati.insets(1), color = p.border}},
					alignment = {x = .Center, y = .Center},
				}, sati.id("search_close_btn")) {
					inter := sati.interact()
					if inter.hovered do sati.set_cursor(.Pointer)
					if inter.activated do app.search_open = false
					ui_label("✕", 13, p.ink, app.font_sans, .None)
				}
			}

			// Collect hits
			q := strings.trim_space(string(app.search_buf[:]))
			hits := make([dynamic]Search_Hit, 0, 32, context.temp_allocator)
			MAX_HITS :: 30
			if app.search_scope == .All || app.search_scope == .Guide {
				for g, gi in app.data.guide {
					if len(hits) >= MAX_HITS do break
					if len(q) == 0 || contains_fold(g.title, q) || contains_fold(g.summary, q) || contains_fold(g.keywords, q) {
						append(&hits, Search_Hit{pillar = .Guide, cat_idx = gi, item_idx = -1, title = g.title, subtitle = g.summary, badge = "Guide"})
					}
				}
			}
			if app.search_scope == .All || app.search_scope == .Verbose {
				for v, vi in app.data.verbose {
					if len(hits) >= MAX_HITS do break
					if len(q) == 0 || contains_fold(v.title, q) || contains_fold(v.summary, q) || contains_fold(v.keywords, q) {
						append(&hits, Search_Hit{pillar = .Verbose, cat_idx = vi, item_idx = -1, title = fmt.tprintf("%d. %s", v.num, v.title), subtitle = v.summary, badge = "Verbose"})
					}
				}
			}
			if len(q) > 0 && (app.search_scope == .All || app.search_scope == .API) {
				for cat, ci in app.data.api_categories {
					if len(hits) >= MAX_HITS do break
					for it, ii in cat.items {
						if len(hits) >= MAX_HITS do break
						if contains_fold(it.name, q) || contains_fold(it.file, q) {
							append(&hits, Search_Hit{
								pillar = .API, cat_idx = ci, item_idx = ii,
								title = it.name,
								subtitle = fmt.tprintf("%s · %s:%d", cat.title, it.file, it.line),
								badge = it.is_private ? "private" : "public",
								kind = it.kind,
							})
						}
					}
				}
			}

			// .search-meta
			if sati.box(sati.Box_Config{
				width = sati.grow(),
				padding = {left = 14, right = 14, top = 6, bottom = 6},
				color = p.bg_subtle,
				border = []sati.Border{{width = {bottom = 1}, color = p.border}},
			}) {
				meta := len(q) == 0 ? "Browse Guide & Verbose chapters, or type to search all 2,887 API symbols (Esc to close)" : fmt.tprintf("%d results for \"%s\" (Esc to close)", len(hits), q)
				ui_label(meta, 12, p.ink_muted, app.font_sans, .None)
			}

			// .search-results
			if sati.box(sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.fit(60, 440),
				padding          = sati.insets(8),
				child_gap        = 2,
				clip             = {vertical = true},
				scroll           = {vertical = true},
			}) {
				for hit, hi in hits {
					if sati.box(sati.Box_Config{
						layout_direction = .LeftToRight,
						width            = sati.grow(),
						padding          = {left = 12, right = 12, top = 8, bottom = 8},
						child_gap        = 10,
						corner_radius    = sati.corners(5),
						alignment        = {x = .Start, y = .Center},
					}, sati.id(fmt.tprintf("sr_%d", hi))) {
						inter := sati.interact()
						if inter.hovered {
							sati.set_cursor(.Pointer)
							sati.draw_rect({0, 0, 1, 1}, p.accent_soft, sati.corners(5), .Normalized)
						}
						if inter.activated {
							sym := hit.pillar == .API ? hit.title : ""
							if hit.pillar == .API {
								app.api_vis = .All
								app.api_plat = ""
								app.api_kind = ""
								clear(&app.api_filter)
							}
							navigate_to(app, hit.pillar, hit.cat_idx, sym)
							app.search_open = false
						}
						if sati.box(sati.Box_Config{layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}) {
							ui_label(hit.title, 13, p.ink, hit.pillar == .API ? app.font_mono_bold : app.font_sans_bold, .None)
							ui_label(hit.subtitle, 12, p.ink_muted, app.font_sans, .None)
						}
						if len(hit.kind) > 0 {
							doc_badge(hit.kind, p.accent_soft, p.accent, app.font_sans_bold)
						}
						bg := hit.badge == "public" ? p.green_soft : (hit.badge == "private" ? p.amber_soft : p.accent_soft)
						fg := hit.badge == "public" ? p.green : (hit.badge == "private" ? p.amber : p.accent)
						doc_badge(hit.badge, bg, fg, app.font_sans_bold)
					}
				}
			}
		}
	}
}

destroy_open_symbols :: proc(app: ^Docs_App) {
	for k in app.open_symbols {
		delete(k)
	}
	delete(app.open_symbols)
}

main :: proc() {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)

	data, total_syms, ok := load_docs_data(virtual.arena_allocator(&arena))
	if !ok do return

	g_app.data = data
	g_app.total_symbols = total_syms
	g_app.dark = false // Light default matching <html data-theme="light">
	g_app.api_idx = 0
	g_app.w_cl_alpha = 0.65
	append(&g_app.w_cl_fg_hex, "#0969da")
	append(&g_app.w_cl_bg_hex, "#0d1117")

	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.docs"
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3
	opts.window_flags -= {.TRANSPARENT}

	if err := sati.init("Sati Documentation", 1360, 860, opts, draw_ui); err != .None {
		fmt.eprintln("Failed to initialize Sati docs viewer:", err)
		return
	}
	defer sati.deinit()
	defer delete(g_app.search_buf)
	defer delete(g_app.api_filter)
	defer delete(g_app.w_cl_fg_hex)
	defer delete(g_app.w_cl_bg_hex)
	defer destroy_open_symbols(&g_app)

	sati.set_scroll_step(96.0)
	init_docs_fonts(&g_app)
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark)

	sati.run()
}
