package main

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

Search_Hit :: struct {
	pillar:    Pillar,
	cat_idx:   int,
	item_idx:  int, // -1 for guide/verbose
	title:     string,
	subtitle:  string,
	badge:     string,
}

Docs_App :: struct {
	data:          Docs_Data,
	total_symbols: int,
	dark:          bool,
	font_mono:     sati.Font,

	pillar:        Pillar,
	guide_idx:     int,
	verbose_idx:   int,
	api_idx:       int,
	highlight_sym: string,
	need_scroll_top: bool,

	// Global search
	search_buf:    [dynamic]u8,

	// API Reference filters
	api_vis:       Vis_Filter,
	api_kind:      string,
	api_filter:    [dynamic]u8,
	api_page:      int,

	// Interactive widget state
	w_fp_mode:       int,
	w_fp_stage:      int,
	w_bs_mode:       int,
	w_cl_fg:         int,
	w_cl_bg:         int,
	w_cl_alpha:      f32,
	w_ring_state:    [5]int,
	w_ring_slot_gen: [5]int,
	w_ring_gen:      int,
	w_ring_next:     int,
	w_ring_resized:  bool,
}

g_app: Docs_App

load_monospace_font :: proc() -> sati.Font {
	candidates := [?]cstring{
		"/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSansMono.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
		"/usr/share/fonts/liberation/LiberationMono-Regular.ttf",
		"/usr/share/fonts/TTF/LiberationMono-Regular.ttf",
		"/usr/share/fonts/noto/NotoSansMono-Regular.ttf",
		"C:/Windows/Fonts/consola.ttf",
	}
	for path in candidates {
		if os.exists(string(path)) {
			if f, err := sati.load_font(path, 13); err == .None {
				return f
			}
		}
	}
	return {}
}

navigate_to :: proc(app: ^Docs_App, pillar: Pillar, idx: int, highlight := "") {
	app.pillar = pillar
	switch pillar {
	case .Guide:
		app.guide_idx = clamp(idx, 0, max(0, len(app.data.guide) - 1))
	case .Verbose:
		app.verbose_idx = clamp(idx, 0, max(0, len(app.data.verbose) - 1))
	case .API:
		app.api_idx = clamp(idx, 0, max(0, len(app.data.api_categories) - 1))
		app.api_page = 0
	}
	app.highlight_sym = highlight
	app.need_scroll_top = true
}

navigate_verbose_by_id :: proc(app: ^Docs_App, vid: string) {
	for ch, i in app.data.verbose {
		if ch.id == vid {
			navigate_to(app, .Verbose, i)
			return
		}
	}
}

draw_ui :: proc(ctx: ^sati.Context) {
	app := &g_app
	p := make_doc_palette(app.dark)

	if app.need_scroll_top {
		app.need_scroll_top = false
		vp_id := sati.scroll_pane_viewport_id(sati.id("docs_main_scroll"), ctx)
		if vp_id.id != 0 {
			sati.set_scroll_offset({0, 0}, vp_id, ctx)
		}
	}

	root := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = p.bg,
	}
	if sati.box(root, sati.id("docs_root"), ctx) {
		draw_header(app, p)

		body := sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.grow(),
			height           = sati.grow(),
		}
		if sati.box(body, sati.id("docs_body"), ctx) {
			draw_sidebar(app, p)
			draw_main_content(app, p)
		}

		// Floating global search dropdown
		q := strings.trim_space(string(app.search_buf[:]))
		if len(q) > 0 {
			draw_search_results_overlay(app, p, q)
		}
	}
}

draw_header :: proc(app: ^Docs_App, p: Doc_Palette) {
	hb := []sati.Border{{width = {bottom = 1}, color = p.border}}
	hdr := sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		height           = sati.fixed(54),
		padding          = {left = 16, right = 16},
		child_gap        = 12,
		color            = p.header_bg,
		border           = hb,
		alignment        = {x = .Start, y = .Center},
	}
	if sati.box(hdr, sati.id("docs_header")) {
		// Brand mark
		if sati.box(sati.Box_Config{
			width         = sati.fixed(28),
			height        = sati.fixed(28),
			corner_radius = sati.corners(7),
			color         = p.accent,
			alignment     = {x = .Center, y = .Center},
		}) {
			doc_text("S", 15, p.accent_text, {}, .None)
		}
		doc_text("Sati Docs", 16, p.text, {}, .None)

		if sati.box(sati.Box_Config{width = sati.fixed(8)}) {}

		// Pillar tabs
		if doc_pill_button("tab_guide", fmt.tprintf("Guide (%d)", len(app.data.guide)), app.pillar == .Guide, p) {
			navigate_to(app, .Guide, app.guide_idx)
		}
		if doc_pill_button("tab_verbose", fmt.tprintf("Verbose (%d)", len(app.data.verbose)), app.pillar == .Verbose, p) {
			navigate_to(app, .Verbose, app.verbose_idx)
		}
		if doc_pill_button("tab_api", fmt.tprintf("API Reference (%d)", app.total_symbols), app.pillar == .API, p) {
			navigate_to(app, .API, app.api_idx)
		}

		if sati.box(sati.Box_Config{width = sati.grow()}) {}

		// Global search input
		sb := []sati.Border{{width = sati.insets(1), color = p.border}}
		_ = sati.text_input(
			&app.search_buf,
			sati.Text_Input_Config{
				box = sati.Box_Config{
					width         = sati.fixed(290),
					height        = sati.fixed(32),
					padding       = {left = 10, right = 10, top = 6, bottom = 6},
					corner_radius = sati.corners(6),
					color         = p.bg,
					border        = sb,
				},
				font_size         = 13,
				text_color        = p.text,
				placeholder       = "Search Guide, Verbose & 2,887 symbols...",
				placeholder_color = p.text_subtle,
				caret_color       = p.accent,
			},
			sati.id("global_search_input"),
		)
		if len(app.search_buf) > 0 {
			if doc_pill_button("btn_clear_search", "Clear", false, p) {
				clear(&app.search_buf)
			}
		}

		// Theme toggle
		if doc_pill_button("btn_theme_toggle", app.dark ? "Light" : "Dark", false, p) {
			app.dark = !app.dark
			sync_docs_theme(make_doc_palette(app.dark), app.dark)
		}
	}
}

draw_sidebar_item :: proc(id_str, label, count_str: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	borders := active ? []sati.Border{{width = {left = 3}, color = p.accent}} : nil
	cfg := sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {left = active ? 9 : 12, right = 10, top = 7, bottom = 7},
		child_gap        = 6,
		corner_radius    = sati.corners(6),
		color            = active ? p.accent_soft : sati.RGBA{},
		border           = borders,
		alignment        = {x = .Start, y = .Center},
	}
	if sati.box(cfg, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered {
			sati.set_cursor(.Pointer)
			if !active {
				sati.draw_rect({0, 0, 1, 1}, p.hover_bg, sati.corners(6), .Normalized)
			}
		}
		if inter.activated do clicked = true
		if sati.box(sati.Box_Config{width = sati.grow()}) {
			doc_text(label, 13, active ? p.accent : p.text, {}, .Words, 17)
		}
		if len(count_str) > 0 {
			doc_text(count_str, 11, p.text_subtle, {}, .None)
		}
	}
	return clicked
}

draw_sidebar :: proc(app: ^Docs_App, p: Doc_Palette) {
	sb := []sati.Border{{width = {right = 1}, color = p.border}}
	sp_cfg := sati.DEFAULT_SCROLL_PANE
	sp_cfg.width = sati.fixed(276)
	sp_cfg.height = sati.grow()
	sp_cfg.layout_direction = .TopToBottom
	sp_cfg.padding = {left = 10, right = 10, top = 12, bottom = 16}
	sp_cfg.child_gap = 3
	sp_cfg.color = p.sidebar_bg
	sp_cfg.border = sb
	if sati.scroll_pane(sp_cfg, sati.id("docs_sidebar_scroll")) {
		switch app.pillar {
		case .Guide:
			if sati.box(sati.Box_Config{padding = {left = 10, bottom = 4}}) {
				doc_text("GENERAL GUIDE", 11, p.text_subtle, {}, .None)
			}
			for page, i in app.data.guide {
				if draw_sidebar_item(fmt.tprintf("sb_g_%d", i), page.title, "", i == app.guide_idx, p) {
					navigate_to(app, .Guide, i)
				}
			}

		case .Verbose:
			last_group := ""
			for ch, i in app.data.verbose {
				if ch.group != last_group {
					last_group = ch.group
					if sati.box(sati.Box_Config{padding = {left = 10, top = i == 0 ? 0 : 12, bottom = 4}}) {
						doc_text(strings.to_upper(ch.group, context.temp_allocator), 11, p.text_subtle, {}, .None)
					}
				}
				lbl := fmt.tprintf("%d. %s", ch.num, ch.short_title)
				if draw_sidebar_item(fmt.tprintf("sb_v_%d", i), lbl, "", i == app.verbose_idx, p) {
					navigate_to(app, .Verbose, i)
				}
			}

		case .API:
			last_group := ""
			for cat, i in app.data.api_categories {
				if cat.group != last_group {
					last_group = cat.group
					if sati.box(sati.Box_Config{padding = {left = 10, top = i == 0 ? 0 : 12, bottom = 4}}) {
						doc_text(strings.to_upper(cat.group, context.temp_allocator), 11, p.text_subtle, {}, .None)
					}
				}
				cnt := fmt.tprintf("%d", len(cat.items))
				if draw_sidebar_item(fmt.tprintf("sb_a_%d", i), cat.title, cnt, i == app.api_idx, p) {
					navigate_to(app, .API, i)
				}
			}
		}
	}
}

draw_blocks :: proc(app: ^Docs_App, prefix: string, blocks: []Doc_Block, p: Doc_Palette) {
	for blk, bi in blocks {
		bid := fmt.tprintf("%s_b_%d", prefix, bi)
		switch blk.kind {
		case "h2":
			if sati.box(sati.Box_Config{
				width   = sati.grow(),
				padding = {top = 14, bottom = 4},
				border  = []sati.Border{{width = {bottom = 1}, color = p.border}},
			}) {
				doc_text(blk.text, 20, p.text, {}, .Words, 26)
			}
		case "h3":
			if sati.box(sati.Box_Config{width = sati.grow(), padding = {top = 8, bottom = 2}}) {
				doc_text(blk.text, 16, p.text, {}, .Words, 22)
			}
		case "p":
			doc_text(blk.text, 14, p.text_muted, {}, .Words, 22)
		case "ul", "ol":
			if sati.box(sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				padding          = {left = 12},
				child_gap        = 5,
			}) {
				for item, li in blk.items {
					if sati.box(sati.Box_Config{
						layout_direction = .LeftToRight,
						width            = sati.grow(),
						child_gap        = 8,
						alignment        = {x = .Start, y = .Start},
					}) {
						bullet := blk.kind == "ol" ? fmt.tprintf("%d.", li + 1) : "•"
						doc_text(bullet, 14, p.accent, {}, .None)
						if sati.box(sati.Box_Config{width = sati.grow()}) {
							doc_text(item, 14, p.text_muted, {}, .Words, 21)
						}
					}
				}
			}
		case "callout":
			doc_callout(blk.variant, blk.title, blk.text, p)
		case "code":
			doc_code_block(bid, blk.code, blk.title, p, app.font_mono)
		case "case_tabs":
			doc_case_tabs(bid, blk.cases, p, app.font_mono)
		case "table":
			doc_table(blk.headers, blk.rows, p)
		case "widget":
			draw_interactive_widget(app, blk.widget_id, blk.title, blk.text, p)
		}
	}
}

draw_main_content :: proc(app: ^Docs_App, p: Doc_Palette) {
	sp_cfg := sati.DEFAULT_SCROLL_PANE
	sp_cfg.width = sati.grow()
	sp_cfg.height = sati.grow()
	sp_cfg.layout_direction = .TopToBottom
	sp_cfg.padding = {left = 36, right = 36, top = 28, bottom = 48}
	sp_cfg.color = p.bg

	if sati.scroll_pane(sp_cfg, sati.id("docs_main_scroll")) {
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.grow(0, 960),
			child_gap        = 12,
		}) {
			switch app.pillar {
			case .Guide:
				draw_guide_page(app, p)
			case .Verbose:
				draw_verbose_page(app, p)
			case .API:
				draw_api_page(app, p)
			}
		}
	}
}

draw_guide_page :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.guide) == 0 do return
	page := app.data.guide[clamp(app.guide_idx, 0, len(app.data.guide) - 1)]

	doc_badge("GENERAL GUIDE", p.accent_soft, p.accent)
	doc_text(page.title, 28, p.text, {}, .Words, 34)
	doc_text(page.summary, 15, p.text_muted, {}, .Words, 23)

	draw_blocks(app, fmt.tprintf("g_%s", page.id), page.blocks, p)

	// Prev / Next footer
	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {top = 20},
		border           = []sati.Border{{width = {top = 1}, color = p.border}},
	}) {
		if app.guide_idx > 0 {
			prev := app.data.guide[app.guide_idx - 1]
			if doc_pill_button("g_prev", fmt.tprintf("<- %s", prev.title), false, p) {
				navigate_to(app, .Guide, app.guide_idx - 1)
			}
		}
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.guide_idx + 1 < len(app.data.guide) {
			next := app.data.guide[app.guide_idx + 1]
			if doc_pill_button("g_next", fmt.tprintf("%s ->", next.title), false, p) {
				navigate_to(app, .Guide, app.guide_idx + 1)
			}
		}
	}
}

draw_verbose_page :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.verbose) == 0 do return
	ch := app.data.verbose[clamp(app.verbose_idx, 0, len(app.data.verbose) - 1)]

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 8, alignment = {x = .Start, y = .Center}}) {
		doc_badge(fmt.tprintf("CHAPTER %d", ch.num), p.accent_soft, p.accent)
		doc_badge(ch.group, p.card_alt_bg, p.text_muted)
	}
	doc_text(ch.title, 28, p.text, {}, .Words, 34)
	doc_text(ch.summary, 15, p.text_muted, {}, .Words, 23)

	if len(ch.files) > 0 {
		if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6}) {
			for f in ch.files {
				doc_badge(f, p.card_alt_bg, p.text_muted, app.font_mono)
			}
		}
	}

	draw_blocks(app, fmt.tprintf("v_%s", ch.id), ch.blocks, p)

	// Prev / Next footer
	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		width            = sati.grow(),
		padding          = {top = 20},
		border           = []sati.Border{{width = {top = 1}, color = p.border}},
	}) {
		if app.verbose_idx > 0 {
			prev := app.data.verbose[app.verbose_idx - 1]
			if doc_pill_button("v_prev", fmt.tprintf("<- %d. %s", prev.num, prev.short_title), false, p) {
				navigate_to(app, .Verbose, app.verbose_idx - 1)
			}
		}
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.verbose_idx + 1 < len(app.data.verbose) {
			next := app.data.verbose[app.verbose_idx + 1]
			if doc_pill_button("v_next", fmt.tprintf("%d. %s ->", next.num, next.short_title), false, p) {
				navigate_to(app, .Verbose, app.verbose_idx + 1)
			}
		}
	}
}

draw_api_page :: proc(app: ^Docs_App, p: Doc_Palette) {
	if len(app.data.api_categories) == 0 do return
	cat := app.data.api_categories[clamp(app.api_idx, 0, len(app.data.api_categories) - 1)]

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8, alignment = {x = .Start, y = .Center}}) {
		doc_badge(fmt.tprintf("API · %s", cat.group), p.accent_soft, p.accent)
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if len(cat.verbose_id) > 0 {
			if doc_pill_button("api_jump_verbose", "Read Verbose Deep-Dive ->", false, p) {
				navigate_verbose_by_id(app, cat.verbose_id)
			}
		}
	}

	doc_text(cat.title, 28, p.text, {}, .Words, 34)
	doc_text(cat.summary, 14, p.text_muted, {}, .Words, 22)

	// Filter bar
	if sati.box(sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = sati.insets(12),
		child_gap        = 8,
		corner_radius    = sati.corners(8),
		color            = p.card_bg,
		border           = []sati.Border{{width = sati.insets(1), color = p.border}},
	}) {
		if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 6, alignment = {x = .Start, y = .Center}}) {
			if doc_pill_button("vis_all", "All", app.api_vis == .All, p) { app.api_vis = .All; app.api_page = 0 }
			if doc_pill_button("vis_pub", "Public", app.api_vis == .Public, p) { app.api_vis = .Public; app.api_page = 0 }
			if doc_pill_button("vis_priv", "Private", app.api_vis == .Private, p) { app.api_vis = .Private; app.api_page = 0 }
			if sati.box(sati.Box_Config{width = sati.fixed(10)}) {}
			kinds := [7]string{"", "proc", "struct", "enum", "const", "shader", "jni"}
			klabels := [7]string{"All kinds", "proc", "struct", "enum", "const", "shader", "jni"}
			for k, ki in kinds {
				if doc_pill_button(fmt.tprintf("kind_%d", ki), klabels[ki], app.api_kind == k, p) {
					app.api_kind = k
					app.api_page = 0
				}
			}
		}

		fres := sati.text_input(
			&app.api_filter,
			sati.Text_Input_Config{
				box = sati.Box_Config{
					width         = sati.grow(),
					height        = sati.fixed(30),
					padding       = {left = 10, right = 10, top = 5, bottom = 5},
					corner_radius = sati.corners(6),
					color         = p.bg,
					border        = []sati.Border{{width = sati.insets(1), color = p.border}},
				},
				font_size         = 13,
				text_color        = p.text,
				placeholder       = "Filter symbols in this category...",
				placeholder_color = p.text_subtle,
				caret_color       = p.accent,
			},
			sati.id("api_cat_filter"),
		)
		if fres.changed {
			app.api_page = 0
		}
	}

	// Collect matching indices
	qf := strings.trim_space(string(app.api_filter[:]))
	matches := make([dynamic]int, 0, len(cat.items), context.temp_allocator)
	for it, idx in cat.items {
		if app.api_vis == .Public && it.is_private do continue
		if app.api_vis == .Private && !it.is_private do continue
		if len(app.api_kind) > 0 && it.kind != app.api_kind do continue
		if len(qf) > 0 && !contains_fold(it.name, qf) && !contains_fold(it.doc, qf) && !contains_fold(it.file, qf) {
			continue
		}
		append(&matches, idx)
	}

	// If a symbol was jumped to via global search, ensure we open the page containing it
	PAGE_SIZE :: 40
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

	// Pagination & count strip
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8, alignment = {x = .Start, y = .Center}}) {
		lbl := total_m == 0 ? "0 matching symbols" : fmt.tprintf("Showing %d–%d of %d matching symbols (%d total in category)", start_i + 1, end_i, total_m, len(cat.items))
		doc_text(lbl, 12, p.text_subtle, {}, .None)
		if sati.box(sati.Box_Config{width = sati.grow()}) {}
		if app.api_page > 0 {
			if doc_pill_button("api_pg_prev", "<- Prev", false, p) {
				app.api_page -= 1
				app.highlight_sym = ""
				app.need_scroll_top = true
			}
		}
		if app.api_page < max_page {
			if doc_pill_button("api_pg_next", "Next ->", false, p) {
				app.api_page += 1
				app.highlight_sym = ""
				app.need_scroll_top = true
			}
		}
	}

	// Render symbol cards
	for mi in start_i ..< end_i {
		item := cat.items[matches[mi]]
		is_hl := len(app.highlight_sym) > 0 && item.name == app.highlight_sym
		cb := []sati.Border{{width = sati.insets(is_hl ? 2 : 1), color = is_hl ? p.accent : p.border}}
		card := sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			padding          = sati.insets(14),
			child_gap        = 8,
			corner_radius    = sati.corners(8),
			color            = is_hl ? p.accent_soft : p.card_bg,
			border           = cb,
		}
		if sati.box(card, sati.id(fmt.tprintf("sym_%s_%d", cat.id, matches[mi]))) {
			if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 6, alignment = {x = .Start, y = .Center}}) {
				doc_text(item.name, 15, p.text, app.font_mono, .None)
				if item.is_private {
					doc_badge("PRIV", p.priv_bg, p.priv_fg, app.font_mono)
				} else {
					doc_badge("PUB", p.pub_bg, p.pub_fg, app.font_mono)
				}
				doc_badge(item.kind, p.kind_bg, p.kind_fg, app.font_mono)
				if len(item.platform) > 0 && item.platform != "All" {
					doc_badge(item.platform, p.warn_bg, p.warn_accent, app.font_mono)
				}
				if sati.box(sati.Box_Config{width = sati.grow()}) {}
				loc := item.line > 0 ? fmt.tprintf("%s:%d", item.file, item.line) : item.file
				doc_text(loc, 11, p.text_subtle, app.font_mono, .None)
			}

			if len(item.sig) > 0 {
				doc_code_block(fmt.tprintf("sig_%s_%d", cat.id, matches[mi]), item.sig, "Signature", p, app.font_mono)
			}
			if len(item.doc) > 0 {
				doc_text(item.doc, 13, p.text_muted, {}, .Words, 20)
			}
			if len(item.cases) > 0 {
				doc_case_tabs(fmt.tprintf("sc_%s_%d", cat.id, matches[mi]), item.cases, p, app.font_mono)
			} else if len(item.example) > 0 {
				doc_code_block(fmt.tprintf("ex_%s_%d", cat.id, matches[mi]), item.example, "Example", p, app.font_mono)
			}
		}
	}
}

draw_search_results_overlay :: proc(app: ^Docs_App, p: Doc_Palette, q: string) {
	hits := make([dynamic]Search_Hit, 0, 28, context.temp_allocator)
	MAX_HITS :: 24

	for g, gi in app.data.guide {
		if len(hits) >= MAX_HITS do break
		if contains_fold(g.title, q) || contains_fold(g.summary, q) || contains_fold(g.keywords, q) {
			append(&hits, Search_Hit{pillar = .Guide, cat_idx = gi, item_idx = -1, title = g.title, subtitle = g.summary, badge = "GUIDE"})
		}
	}
	for v, vi in app.data.verbose {
		if len(hits) >= MAX_HITS do break
		if contains_fold(v.title, q) || contains_fold(v.summary, q) || contains_fold(v.keywords, q) {
			append(&hits, Search_Hit{pillar = .Verbose, cat_idx = vi, item_idx = -1, title = fmt.tprintf("%d. %s", v.num, v.title), subtitle = v.summary, badge = "VERBOSE"})
		}
	}
	// Exact / prefix symbol name matches first
	for cat, ci in app.data.api_categories {
		if len(hits) >= MAX_HITS do break
		for it, ii in cat.items {
			if len(hits) >= MAX_HITS do break
			if contains_fold(it.name, q) {
				append(&hits, Search_Hit{
					pillar   = .API,
					cat_idx  = ci,
					item_idx = ii,
					title    = it.name,
					subtitle = fmt.tprintf("%s · %s:%d", cat.title, it.file, it.line),
					badge    = it.is_private ? "PRIV" : "PUB",
				})
			}
		}
	}

	shadows := []sati.Shadow{{offset = {0, 8}, blur = 24, color = sati.color_hex(0x000000, 0.45)}}
	borders := []sati.Border{{width = sati.insets(1), color = p.border_focus}}
	panel := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.fixed(560),
		height           = sati.fit(60, 480),
		padding          = sati.insets(10),
		child_gap        = 4,
		corner_radius    = sati.corners(10),
		color            = p.card_bg,
		border           = borders,
		shadow           = shadows,
		clip             = {vertical = true},
		scroll           = {vertical = true},
		floating         = sati.Floating_Config{
			anchor           = .Viewport,
			target_alignment = {x = .End, y = .Start},
			self_alignment   = {x = .End, y = .Start},
			offset           = {-16, 60},
			z_index          = 300,
		},
	}
	if sati.box(panel, sati.id("global_search_overlay")) {
		doc_text(fmt.tprintf("%d results for \"%s\" (Esc to close)", len(hits), q), 11, p.text_subtle, {}, .None)
		if len(hits) == 0 {
			if sati.box(sati.Box_Config{padding = sati.insets(14)}) {
				doc_text("No matching pages or symbols found.", 13, p.text_muted, {}, .Words)
			}
		}
		for hit, hi in hits {
			hcfg := sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				padding          = {left = 10, right = 10, top = 7, bottom = 7},
				child_gap        = 8,
				corner_radius    = sati.corners(6),
				alignment        = {x = .Start, y = .Center},
			}
			if sati.box(hcfg, sati.id(fmt.tprintf("sr_%d", hi))) {
				inter := sati.interact()
				if inter.hovered {
					sati.set_cursor(.Pointer)
					sati.draw_rect({0, 0, 1, 1}, p.hover_bg, sati.corners(6), .Normalized)
				}
				if inter.activated {
					sym := hit.pillar == .API ? hit.title : ""
					if hit.pillar == .API {
						app.api_vis = .All
						app.api_kind = ""
						clear(&app.api_filter)
					}
					navigate_to(app, hit.pillar, hit.cat_idx, sym)
					clear(&app.search_buf)
				}
				bg := hit.badge == "PUB" ? p.pub_bg : (hit.badge == "PRIV" ? p.priv_bg : p.accent_soft)
				fg := hit.badge == "PUB" ? p.pub_fg : (hit.badge == "PRIV" ? p.priv_fg : p.accent)
				doc_badge(hit.badge, bg, fg, app.font_mono)
				if sati.box(sati.Box_Config{layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}) {
					doc_text(hit.title, 13, p.text, hit.pillar == .API ? app.font_mono : {}, .None)
					doc_text(hit.subtitle, 11, p.text_subtle, {}, .None)
				}
			}
		}
	}
}

main :: proc() {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)

	data, total_syms, ok := load_docs_data(virtual.arena_allocator(&arena))
	if !ok do return

	g_app.data = data
	g_app.total_symbols = total_syms
	g_app.dark = true
	g_app.w_cl_alpha = 0.65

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

	sati.set_scroll_step(96.0)
	g_app.font_mono = load_monospace_font()
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark)

	sati.run()
}
