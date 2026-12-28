package main

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import sati "../../src"

// Static non-selectable label (for UI chrome: buttons, badges, sidebar links)
ui_label :: proc(str: string, size: u16, color: sati.RGBA, font: sati.Font = {}, wrap: sati.Text_Wrap_Mode = .None, line_h: u16 = 0) {
	sati.text(str, sati.Text_Config{
		font        = font,
		font_size   = size,
		line_height = line_h,
		color       = color,
		wrap_mode   = wrap,
	})
}

// Selectable document text (drag-select, double-click word, Ctrl+C, right-click Copy)
doc_selectable :: proc(id_str, str: string, size: u16, color: sati.RGBA, font: sati.Font, line_h: u16 = 0) {
	_ = sati.selectable_text(str, sati.Selectable_Text_Config{
		text = sati.Text_Config{
			font        = font,
			font_size   = size,
			line_height = line_h,
			color       = color,
			wrap_mode   = .Words,
		},
		width      = sati.grow(),
		height     = sati.fit(),
		multiline  = true,
		wrap_words = true,
	}, sati.id(id_str))
}

// Rounded pill badge matching .badge in style.css
doc_badge :: proc(label: string, bg, fg: sati.RGBA, font: sati.Font = {}, border_col: sati.RGBA = {}) {
	borders: []sati.Border
	if border_col.a > 0 {
		b := make([]sati.Border, 1, context.temp_allocator)
		b[0] = {width = sati.insets(1), color = border_col}
		borders = b
	}
	cfg := sati.Box_Config{
		padding       = {left = 8, right = 8, top = 2, bottom = 2},
		corner_radius = sati.corners(999),
		color         = bg,
		border        = borders,
		alignment     = {x = .Center, y = .Center},
	}
	if sati.box(cfg) {
		ui_label(label, 11, fg, font, .None)
	}
}

// Filter pill matching .pill / .pill.active in style.css
doc_filter_pill :: proc(app: ^Docs_App, id_str, label: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	borders := []sati.Border{{width = sati.insets(1), color = active ? p.accent : p.border}}
	cfg := sati.Box_Config{
		padding       = {left = 10, right = 10, top = 4, bottom = 4},
		corner_radius = sati.corners(999),
		color         = active ? p.accent : p.bg,
		border        = borders,
		alignment     = {x = .Center, y = .Center},
	}
	if sati.box(cfg, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered {
			sati.set_cursor(.Pointer)
			if !active {
				sati.draw_rect({0, 0, 1, 1}, p.bg_subtle, sati.corners(999), .Normalized)
			}
		}
		if inter.activated do clicked = true
		ui_label(label, 12, active ? p.white : p.ink_secondary, active ? app.font_sans_bold : app.font_sans, .None)
	}
	return clicked
}

// Widget button matching .widget-btn / .widget-btn.active in style.css
doc_widget_btn :: proc(app: ^Docs_App, id_str, label: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	borders := []sati.Border{{width = sati.insets(1), color = active ? p.accent : p.border_strong}}
	cfg := sati.Box_Config{
		padding       = {left = 12, right = 12, top = 5, bottom = 5},
		corner_radius = sati.corners(5),
		color         = active ? p.accent : p.bg_elevated,
		border        = borders,
		alignment     = {x = .Center, y = .Center},
	}
	if sati.box(cfg, sati.id(id_str)) {
		inter := sati.interact()
		if inter.hovered do sati.set_cursor(.Pointer)
		if inter.activated do clicked = true
		ui_label(label, 13, active ? p.white : p.ink, active ? app.font_sans_bold : app.font_sans, .None)
	}
	return clicked
}

// ============================================================================
// Odin Syntax Highlighter (1:1 port of highlightOdin() in docs/assets/app.js)
// ============================================================================

@(private = "file")
is_ident_start :: proc(c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

@(private = "file")
is_ident_char :: proc(c: u8) -> bool {
	return is_ident_start(c) || (c >= '0' && c <= '9')
}

@(private = "file")
is_odin_keyword :: proc(tok: string) -> bool {
	switch tok {
	case "package", "import", "proc", "struct", "enum", "union", "bit_set", "distinct",
	     "if", "else", "for", "in", "switch", "case", "return", "defer", "when", "where",
	     "cast", "transmute", "context", "true", "false", "nil", "or_return", "or_else",
	     "do", "break", "continue", "fallthrough", "foreign", "using", "map", "dynamic", "matrix":
		return true
	}
	return false
}

@(private = "file")
is_odin_type :: proc(tok: string) -> bool {
	switch tok {
	case "bool", "int", "uint", "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64",
	     "f32", "f64", "string", "cstring", "rune", "byte", "rawptr", "uintptr",
	     "RGBA", "Color", "Box_Config", "Context", "ID", "Element_ID", "Response",
	     "Window_Options", "Frame_Rate", "GPU_Preference", "Font", "Image_Handle",
	     "Bounds", "Insets", "Corners", "Border", "Shadow", "Gradient", "Axis_Sizing",
	     "Error", "Theme_Palette", "Window_Flags", "Interaction_Config":
		return true
	}
	return false
}

draw_odin_highlighted_line :: proc(app: ^Docs_App, line: string, p: Doc_Palette, font_size: u16) {
	if len(line) == 0 {
		if sati.box(sati.Box_Config{height = sati.fixed(f32(font_size) + 6)}) {}
		return
	}
	if sati.box(sati.Box_Config{
		layout_direction = .LeftToRight,
		height           = sati.fixed(f32(font_size) + 6),
		alignment        = {x = .Start, y = .Center},
	}) {
		i := 0
		n := len(line)
		for i < n {
			c := line[i]
			// Line comment
			if c == '/' && i + 1 < n && line[i + 1] == '/' {
				ui_label(line[i:], font_size, p.ink_muted, app.font_mono, .None)
				break
			}
			// Double-quoted or backtick string
			if c == '"' || c == '`' {
				q := c
				j := i + 1
				for j < n {
					if q == '"' && line[j] == '\\' && j + 1 < n {
						j += 2
						continue
					}
					if line[j] == q {
						j += 1
						break
					}
					j += 1
				}
				ui_label(line[i:j], font_size, p.green, app.font_mono, .None)
				i = j
				continue
			}
			// Number literal
			if (c >= '0' && c <= '9') && (i == 0 || !is_ident_char(line[i - 1])) {
				j := i + 1
				for j < n && ((line[j] >= '0' && line[j] <= '9') || (line[j] >= 'a' && line[j] <= 'f') || (line[j] >= 'A' && line[j] <= 'F') || line[j] == 'x' || line[j] == 'X' || line[j] == '.' || line[j] == '_') {
					j += 1
				}
				ui_label(line[i:j], font_size, p.amber, app.font_mono, .None)
				i = j
				continue
			}
			// Identifier / keyword / type
			if is_ident_start(c) {
				j := i + 1
				for j < n && is_ident_char(line[j]) {
					j += 1
				}
				tok := line[i:j]
				if is_odin_keyword(tok) {
					ui_label(tok, font_size, p.purple, app.font_mono_bold, .None)
				} else if is_odin_type(tok) {
					ui_label(tok, font_size, p.accent, app.font_mono, .None)
				} else {
					ui_label(tok, font_size, p.ink, app.font_mono, .None)
				}
				i = j
				continue
			}
			// Plain punctuation / whitespace run
			j := i + 1
			for j < n {
				nc := line[j]
				if is_ident_start(nc) || (nc >= '0' && nc <= '9') || nc == '"' || nc == '`' || (nc == '/' && j + 1 < n && line[j + 1] == '/') {
					break
				}
				j += 1
			}
			ui_label(line[i:j], font_size, p.ink, app.font_mono, .None)
			i = j
		}
	}
}

Code_Block_State :: struct {
	copied_until: f64,
	select_mode:  bool,
}

doc_code_block :: proc(app: ^Docs_App, id_str, code, title, lang: string, p: Doc_Palette, show_header := true) {
	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	outer := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		corner_radius    = sati.corners(8),
		color            = p.bg_code,
		border           = borders,
		clip             = {horizontal = true, vertical = true},
	}
	if sati.box(outer, sati.id(id_str)) {
		st, _ := sati.element_state(Code_Block_State, sati.id(fmt.tprintf("%s_st", id_str)))
		now := sati.get_frame_time()
		is_copied := st != nil && now < st.copied_until
		sel_mode := st != nil && st.select_mode
		if is_copied {
			sati.schedule_frame_in(f32(max(0.05, st.copied_until - now)))
		}

		if show_header {
			hdr_b := []sati.Border{{width = {bottom = 1}, color = p.border}}
			hdr := sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				padding          = {left = 12, right = 10, top = 6, bottom = 6},
				child_gap        = 6,
				color            = p.bg_subtle,
				border           = hdr_b,
				alignment        = {x = .Start, y = .Center},
			}
			if sati.box(hdr) {
				ui_label(len(title) > 0 ? title : (len(lang) > 0 ? lang : "odin"), 12, p.ink_muted, app.font_sans, .None)
				if sati.box(sati.Box_Config{width = sati.grow()}) {}

				// Selectable mode toggle so users can drag-select sub-lines just like HTML <pre>
				sel_b := []sati.Border{{width = sati.insets(1), color = sel_mode ? p.accent : p.border}}
				if sati.box(sati.Box_Config{
					padding       = {left = 8, right = 8, top = 3, bottom = 3},
					corner_radius = sati.corners(4),
					color         = sel_mode ? p.accent_soft : p.bg_elevated,
					border        = sel_b,
				}, sati.id(fmt.tprintf("%s_sel", id_str))) {
					inter := sati.interact()
					if inter.hovered do sati.set_cursor(.Pointer)
					if inter.activated && st != nil do st.select_mode = !st.select_mode
					ui_label(sel_mode ? "Highlight" : "Select", 12, sel_mode ? p.accent : p.ink_secondary, app.font_sans, .None)
				}

				// Copy button matching .copy-btn
				cb_b := []sati.Border{{width = sati.insets(1), color = is_copied ? p.green : p.border}}
				if sati.box(sati.Box_Config{
					padding       = {left = 9, right = 9, top = 3, bottom = 3},
					corner_radius = sati.corners(4),
					color         = is_copied ? p.green_soft : p.bg_elevated,
					border        = cb_b,
				}, sati.id(fmt.tprintf("%s_copy", id_str))) {
					inter := sati.interact()
					if inter.hovered do sati.set_cursor(.Pointer)
					if inter.activated {
						_ = sati.set_clipboard_text(code)
						if st != nil do st.copied_until = now + 1.2
					}
					ui_label(is_copied ? "Copied" : "Copy", 12, is_copied ? p.green : p.ink_secondary, app.font_sans, .None)
				}
			}
		}

		// Code body: syntax-highlighted Odin by default, or raw selectable_text when Select is active
		body := sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.grow(0),
			padding          = {left = 16, right = 16, top = 12, bottom = 12},
			child_gap        = 1,
			clip             = {horizontal = true},
			scroll           = {horizontal = true},
		}
		if sati.box(body) {
			if sel_mode || (lang != "odin" && lang != "") {
				doc_selectable(fmt.tprintf("%s_pre", id_str), code, 13, p.ink, app.font_mono, 20)
			} else {
				rest := code
				for {
					nl := strings.index_byte(rest, '\n')
					if nl < 0 {
						draw_odin_highlighted_line(app, rest, p, 13)
						break
					}
					draw_odin_highlighted_line(app, rest[:nl], p, 13)
					rest = rest[nl + 1:]
				}
			}
		}
	}
}

Case_Tab_State :: struct {
	selected: int,
}

doc_case_tabs :: proc(app: ^Docs_App, id_str: string, cases: []Code_Case, p: Doc_Palette) {
	if len(cases) == 0 do return
	st, _ := sati.element_state(Case_Tab_State, sati.id(id_str))
	sel := st != nil ? clamp(st.selected, 0, len(cases) - 1) : 0

	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	wrap := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		corner_radius    = sati.corners(8),
		color            = p.bg_code,
		border           = borders,
		clip             = {horizontal = true, vertical = true},
	}
	if sati.box(wrap, sati.id(id_str)) {
		// .case-tab-bar
		hb := []sati.Border{{width = {bottom = 1}, color = p.border}}
		if sati.box(sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.grow(0),
			padding          = {left = 10, right = 10, top = 6, bottom = 6},
			child_gap        = 4,
			color            = p.bg_subtle,
			border           = hb,
			alignment        = {x = .Start, y = .Center},
			clip             = {horizontal = true},
		}) {
			for cs, i in cases {
				active := i == sel
				tb := active ? []sati.Border{{width = sati.insets(1), color = p.border_strong}} : nil
				if sati.box(sati.Box_Config{
					padding       = {left = 10, right = 10, top = 4, bottom = 4},
					corner_radius = sati.corners(5),
					color         = active ? p.bg_elevated : sati.RGBA{},
					border        = tb,
				}, sati.id(fmt.tprintf("%s_t_%d", id_str, i))) {
					inter := sati.interact()
					if inter.hovered do sati.set_cursor(.Pointer)
					if inter.activated {
						sel = i
						if st != nil do st.selected = i
					}
					ui_label(cs.label, 12, active ? p.accent : p.ink_secondary, active ? app.font_sans_bold : app.font_sans, .None)
				}
			}
			if sati.box(sati.Box_Config{width = sati.grow()}) {}
			cur := cases[sel]
			cst, _ := sati.element_state(Code_Block_State, sati.id(fmt.tprintf("%s_cp", id_str)))
			now := sati.get_frame_time()
			is_copied := cst != nil && now < cst.copied_until
			if is_copied do sati.schedule_frame_in(f32(max(0.05, cst.copied_until - now)))
			cb_b := []sati.Border{{width = sati.insets(1), color = is_copied ? p.green : p.border}}
			if sati.box(sati.Box_Config{
				padding       = {left = 9, right = 9, top = 3, bottom = 3},
				corner_radius = sati.corners(4),
				color         = is_copied ? p.green_soft : p.bg_elevated,
				border        = cb_b,
			}, sati.id(fmt.tprintf("%s_copy", id_str))) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated {
					_ = sati.set_clipboard_text(cur.code)
					if cst != nil do cst.copied_until = now + 1.2
				}
				ui_label(is_copied ? "Copied" : "Copy", 12, is_copied ? p.green : p.ink_secondary, app.font_sans, .None)
			}
		}

		cur := cases[sel]
		if len(cur.note) > 0 {
			nb := []sati.Border{{width = {bottom = 1}, color = p.border}}
			if sati.box(sati.Box_Config{
				width   = sati.grow(),
				padding = {left = 14, right = 14, top = 10, bottom = 10},
				color   = p.bg_elevated,
				border  = nb,
			}) {
				doc_selectable(fmt.tprintf("%s_n_%d", id_str, sel), cur.note, 13, p.ink_secondary, app.font_sans, 20)
			}
		}

		// Code body
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom,
			width            = sati.grow(0),
			padding          = {left = 16, right = 16, top = 12, bottom = 12},
			child_gap        = 1,
			clip             = {horizontal = true},
			scroll           = {horizontal = true},
		}) {
			if cur.lang == "odin" || cur.lang == "" {
				rest := cur.code
				for {
					nl := strings.index_byte(rest, '\n')
					if nl < 0 {
						draw_odin_highlighted_line(app, rest, p, 13)
						break
					}
					draw_odin_highlighted_line(app, rest[:nl], p, 13)
					rest = rest[nl + 1:]
				}
			} else {
				doc_selectable(fmt.tprintf("%s_c_%d", id_str, sel), cur.code, 13, p.ink, app.font_mono, 20)
			}
		}
	}
}

doc_callout :: proc(app: ^Docs_App, id_str, variant, title, text: string, p: Doc_Palette) {
	bg := p.bg_subtle
	accent := p.accent
	if variant == "tip" {
		bg = p.green_soft
		accent = p.green
	} else if variant == "warn" || variant == "warning" {
		bg = p.amber_soft
		accent = p.amber
	} else if variant == "danger" {
		bg = p.red_soft
		accent = p.red
	}
	borders := []sati.Border{
		{width = {top = 1, right = 1, bottom = 1}, color = p.border},
		{width = {left = 4}, color = accent},
	}
	cfg := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = {left = 16, right = 16, top = 12, bottom = 12},
		child_gap        = 4,
		corner_radius    = sati.corners(5),
		color            = bg,
		border           = borders,
	}
	if sati.box(cfg) {
		ui_label(title, 14, p.ink, app.font_sans_bold, .Words)
		doc_selectable(id_str, text, 14, p.ink, app.font_sans, 22)
	}
}

doc_table :: proc(app: ^Docs_App, id_str: string, headers: []string, rows: [][]string, p: Doc_Palette) {
	ncols := len(headers)
	if ncols == 0 && len(rows) > 0 do ncols = len(rows[0])
	if ncols == 0 do return

	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	tbl := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		corner_radius    = sati.corners(5),
		border           = borders,
		clip             = {horizontal = true, vertical = true},
	}
	if sati.box(tbl) {
		if len(headers) > 0 {
			hb := []sati.Border{{width = {bottom = 1}, color = p.border}}
			if sati.box(sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				color            = p.bg_subtle,
				border           = hb,
			}) {
				for h, hi in headers {
					cb := hi + 1 < ncols ? []sati.Border{{width = {right = 1}, color = p.border}} : nil
					if sati.box(sati.Box_Config{width = sati.grow(), padding = {left = 12, right = 12, top = 9, bottom = 9}, border = cb}) {
						ui_label(h, 13, p.ink, app.font_sans_bold, .Words, 18)
					}
				}
			}
		}
		for row, ri in rows {
			rb := ri + 1 < len(rows) ? []sati.Border{{width = {bottom = 1}, color = p.border}} : nil
			if sati.box(sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				color            = ri % 2 == 0 ? p.bg : p.table_stripe,
				border           = rb,
			}) {
				for ci in 0 ..< ncols {
					cell := ci < len(row) ? row[ci] : ""
					cb := ci + 1 < ncols ? []sati.Border{{width = {right = 1}, color = p.border}} : nil
					if sati.box(sati.Box_Config{width = sati.grow(), padding = {left = 12, right = 12, top = 9, bottom = 9}, border = cb}) {
						doc_selectable(fmt.tprintf("%s_r%d_c%d", id_str, ri, ci), cell, 13, p.ink, app.font_sans, 19)
					}
				}
			}
		}
	}
}

// ============================================================================
// 4 Native Interactive Sati Widgets (1:1 parity with docs/assets/app.js)
// ============================================================================

draw_interactive_widget :: proc(app: ^Docs_App, widget_id, title, subtitle: string, p: Doc_Palette) {
	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	if sati.box(sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = sati.insets(16),
		child_gap        = 10,
		corner_radius    = sati.corners(8),
		color            = p.bg_subtle,
		border           = borders,
	}, sati.id(widget_id)) {
		ui_label(title, 15, p.ink, app.font_sans_bold, .Words)
		if len(subtitle) > 0 {
			ui_label(subtitle, 13, p.ink_secondary, app.font_sans, .Words, 19)
		}
		switch widget_id {
		case "widget-frame-pipeline":
			draw_widget_frame_pipeline(app, p)
		case "widget-box-scoping":
			draw_widget_box_scoping(app, p)
		case "widget-color-lab":
			draw_widget_color_lab(app, p)
		case "widget-dmabuf-ring":
			draw_widget_dmabuf_ring(app, p)
		}
	}
}

draw_widget_frame_pipeline :: proc(app: ^Docs_App, p: Doc_Palette) {
	modes := [5]string{".LowLatency", ".OnDemand", ".Adaptive", ".Vsync", ".Uncapped"}
	notes := [5]string{
		"0% idle CPU. Enables late_input_sampling + up to 3 in-flight DMA-BUF frames for glued-to-cursor drags.",
		"0% idle CPU. Sleeps in OS poll() until an input event, request_frame(), or frame_wake_at_ns deadline.",
		"Continuous pacing with adaptive vblank sync; drops to VSync when smooth, uncapped if frame misses.",
		"Locks presentation to display vblank interval (60/120/144 Hz).",
		"Presents as fast as the GPU/CPU can finish frames (benchmarking / stress testing).",
	}
	stages := [6]string{"Poll & Wake", "Late Sample", "Build UI", "2-Pass Layout", "Paint Stream", "Present"}
	details := [6]string{
		"Waits on Wayland poll() / Win32 MsgWait / Android Choreographer with exact timeout = frame_wake_at_ns - now.",
		"Drains freshest pointer move right before draw_ui() so drags never lag behind the OS hardware cursor.",
		"Runs draw_ui(ctx): builds flat building tree, resolves Element_IDs, updates Element_State, runs sati.interact().",
		"Linear 2-pass solver (X intrinsic fit -> X grow -> wrapped text height -> Y fit/grow -> floating anchor/flip/clamp).",
		"Emits flat Render_Command list (rects, borders, shadows, glyphs, blur barriers) and publishes completed tree.",
		"Vulkan: compute tile bin + paint_tiles.comp + 5-slot DMA-BUF zero-swapchain present. CPU: dirty-tile raster + SHM.",
	}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 8}) {
		for m, i in modes {
			if doc_widget_btn(app, fmt.tprintf("wfp_m_%d", i), m, app.w_fp_mode == i, p) {
				app.w_fp_mode = i
			}
		}
	}
	ui_label(notes[app.w_fp_mode], 13, p.ink_secondary, app.font_sans, .Words, 19)

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8}) {
		for st, i in stages {
			active := app.w_fp_stage == i
			sb := []sati.Border{{width = sati.insets(1), color = active ? p.accent : p.border}}
			if sati.box(sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				padding          = sati.insets(10),
				child_gap        = 2,
				corner_radius    = sati.corners(5),
				color            = active ? p.accent_soft : p.bg_elevated,
				border           = sb,
			}, sati.id(fmt.tprintf("wfp_s_%d", i))) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated do app.w_fp_stage = i
				ui_label(fmt.tprintf("Stage %d", i + 1), 11, p.ink_muted, app.font_sans_bold, .None)
				ui_label(st, 12, p.ink, app.font_sans_bold, .Words)
			}
		}
	}

	if sati.box(sati.Box_Config{
		width         = sati.grow(),
		padding       = {left = 14, right = 14, top = 12, bottom = 12},
		corner_radius = sati.corners(5),
		color         = p.bg_elevated,
		border        = []sati.Border{{width = sati.insets(1), color = p.border}},
	}) {
		doc_selectable("wfp_detail", details[app.w_fp_stage], 13, p.ink, app.font_sans, 20)
	}
}

draw_widget_box_scoping :: proc(app: ^Docs_App, p: Doc_Palette) {
	modes := [3]string{"sati.box()", "sati.open_box()", "sati.open_control() + configure_box()"}
	traces := [3]string{
		"1. open_element(id) + configure_open_element(cfg)\n2. Enter if-body -> sati.interact() reads pointer\n3. Pointer drag mutates x/y AFTER cfg was already committed (1-frame lag!)\n4. @(deferred_in_out=box_end) auto-calls close_box()",
		"1. open_box(cfg, id) opens + configures element\n2. Caller MUST manually call close_box() on every exit path\n3. Same 1-frame drag timing as sati.box(); prefer sati.box() unless manual scoping is needed.",
		"1. open_control(id, icfg) opens element + registers interaction + returns fresh Response\n2. Update x/y from inter.pointer_position + grab_offset BEFORE configuring box\n3. configure_box(cfg) commits the NEW x/y in the SAME frame (0-frame lag, glued to cursor!)\n4. close_box() closes the element.",
	}
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 8}) {
		for m, i in modes {
			if doc_widget_btn(app, fmt.tprintf("wbs_m_%d", i), m, app.w_bs_mode == i, p) {
				app.w_bs_mode = i
			}
		}
	}
	doc_code_block(app, fmt.tprintf("wbs_code_%d", app.w_bs_mode), traces[app.w_bs_mode], "Single-Frame Execution Order", "text", p)
}

parse_hex_u32 :: proc(s: string, fallback: u32) -> u32 {
	t := strings.trim_space(s)
	if strings.has_prefix(t, "#") do t = t[1:]
	if strings.has_prefix(t, "0x") || strings.has_prefix(t, "0X") do t = t[2:]
	if len(t) != 6 do return fallback
	if v, ok := strconv.parse_u64_of_base(t, 16); ok {
		return u32(v)
	}
	return fallback
}

draw_widget_color_lab :: proc(app: ^Docs_App, p: Doc_Palette) {
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 12, alignment = {x = .Start, y = .Center}}) {
		ui_label("FG Hex:", 12, p.ink_secondary, app.font_sans_bold, .None)
		_ = sati.text_input(&app.w_cl_fg_hex, sati.Text_Input_Config{
			box = sati.Box_Config{
				width = sati.fixed(92), height = sati.fixed(28),
				padding = {left = 8, right = 8, top = 4, bottom = 4},
				corner_radius = sati.corners(5), color = p.bg,
				border = []sati.Border{{width = sati.insets(1), color = p.border}},
			},
			font = app.font_mono, font_size = 12, text_color = p.ink, caret_color = p.accent,
		}, sati.id("wcl_fg_in"))

		ui_label("BG Hex:", 12, p.ink_secondary, app.font_sans_bold, .None)
		_ = sati.text_input(&app.w_cl_bg_hex, sati.Text_Input_Config{
			box = sati.Box_Config{
				width = sati.fixed(92), height = sati.fixed(28),
				padding = {left = 8, right = 8, top = 4, bottom = 4},
				corner_radius = sati.corners(5), color = p.bg,
				border = []sati.Border{{width = sati.insets(1), color = p.border}},
			},
			font = app.font_mono, font_size = 12, text_color = p.ink, caret_color = p.accent,
		}, sati.id("wcl_bg_in"))

		ui_label(fmt.tprintf("Alpha: %.2f", app.w_cl_alpha), 12, p.ink_secondary, app.font_mono, .None)
		if sati.box(sati.Box_Config{width = sati.fixed(180)}) {
			_ = sati.slider(&app.w_cl_alpha, 0.0, 1.0, id = sati.id("wcl_alpha_slider"))
		}
	}

	fg_hex := parse_hex_u32(string(app.w_cl_fg_hex[:]), 0x0969da)
	bg_hex := parse_hex_u32(string(app.w_cl_bg_hex[:]), 0x0d1117)
	fg := sati.color_hex(fg_hex, app.w_cl_alpha)
	bg := sati.color_hex(bg_hex, 1.0)
	out := sati.RGBA{
		fg.r * fg.a + bg.r * (1 - fg.a),
		fg.g * fg.a + bg.g * (1 - fg.a),
		fg.b * fg.a + bg.b * (1 - fg.a),
		1.0,
	}
	outr := u32(math.round(out.r * 255))
	outg := u32(math.round(out.g * 255))
	outb := u32(math.round(out.b * 255))

	// 2-column swatch row matching .color-swatch-row
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 12}) {
		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom, width = sati.grow(),
			corner_radius = sati.corners(5), color = p.bg_elevated,
			border = []sati.Border{{width = sati.insets(1), color = p.border}},
			clip = {horizontal = true, vertical = true},
		}) {
			if sati.box(sati.Box_Config{width = sati.grow(), height = sati.fixed(54), color = bg, alignment = {x = .Center, y = .Center}}) {
				if sati.box(sati.Box_Config{width = sati.grow(), height = sati.grow(), color = fg, alignment = {x = .Center, y = .Center}}) {
					ui_label("Sati sRGB ARGB32_Premultiplied", 12, p.white, app.font_sans_bold, .None)
				}
			}
			if sati.box(sati.Box_Config{padding = {left = 10, right = 10, top = 7, bottom = 7}}) {
				ui_label(fmt.tprintf("Blended: #%02X%02X%02X (RGB %d, %d, %d)", outr, outg, outb, outr, outg, outb), 12, p.ink_secondary, app.font_mono, .Words)
			}
		}

		if sati.box(sati.Box_Config{
			layout_direction = .TopToBottom, width = sati.grow(),
			corner_radius = sati.corners(5), color = p.bg_elevated,
			border = []sati.Border{{width = sati.insets(1), color = p.border}},
			padding = sati.insets(10), child_gap = 4,
		}) {
			readout := fmt.tprintf(
				"sati.color_hex(0x%06X, %.2f)\nsati.rgba8(%d, %d, %d, %d)\nRGBA{%.3f, %.3f, %.3f, %.2f}",
				fg_hex, app.w_cl_alpha,
				(fg_hex >> 16) & 0xFF, (fg_hex >> 8) & 0xFF, fg_hex & 0xFF, u32(math.round(app.w_cl_alpha * 255)),
				fg.r, fg.g, fg.b, fg.a,
			)
			doc_selectable("wcl_readout", readout, 12, p.ink, app.font_mono, 18)
		}
	}
}

draw_widget_dmabuf_ring :: proc(app: ^Docs_App, p: Doc_Palette) {
	// Slot state: 0 = FREE (green), 1 = GPU (blue), 2 = COMPOSITOR (amber)
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 8}) {
		if doc_widget_btn(app, "wdr_sub", "Submit Frame", false, p) {
			app.w_ring_gen += 1
			// Promote any prior GPU slot to COMPOSITOR
			for i in 0 ..< 5 {
				if app.w_ring_state[i] == 1 do app.w_ring_state[i] = 2
			}
			for i in 0 ..< 5 {
				idx := (app.w_ring_next + i) % 5
				if app.w_ring_state[idx] == 0 {
					app.w_ring_state[idx] = 1
					app.w_ring_slot_gen[idx] = app.w_ring_gen
					app.w_ring_next = (idx + 1) % 5
					break
				}
			}
		}
		if doc_widget_btn(app, "wdr_rel", "Compositor Release Slot", false, p) {
			oldest_idx := -1
			oldest_gen := max(int)
			for i in 0 ..< 5 {
				if app.w_ring_state[i] != 0 && app.w_ring_slot_gen[i] < oldest_gen {
					oldest_gen = app.w_ring_slot_gen[i]
					oldest_idx = i
				}
			}
			if oldest_idx >= 0 do app.w_ring_state[oldest_idx] = 0
		}
		if doc_widget_btn(app, "wdr_rsz", app.w_ring_resized ? "Resize: +70px (Reused!)" : "Toggle Resize (+70px)", app.w_ring_resized, p) {
			app.w_ring_resized = !app.w_ring_resized
		}
		if doc_widget_btn(app, "wdr_rst", "Reset", false, p) {
			app.w_ring_state = {}
			app.w_ring_slot_gen = {}
			app.w_ring_gen = 0
			app.w_ring_next = 0
			app.w_ring_resized = false
		}
	}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8}) {
		for i in 0 ..< 5 {
			st := app.w_ring_state[i]
			bcol := st == 0 ? p.green : (st == 1 ? p.accent : p.amber)
			bg := st == 0 ? p.bg_elevated : (st == 1 ? p.accent_soft : p.amber_soft)
			lbl := st == 0 ? "FREE" : (st == 1 ? "GPU" : "COMPOSITOR")
			if sati.box(sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				padding          = sati.insets(10),
				child_gap        = 3,
				corner_radius    = sati.corners(5),
				color            = bg,
				border           = []sati.Border{{width = sati.insets(1), color = bcol}},
			}) {
				ui_label(fmt.tprintf("Slot %d", i), 12, p.ink, app.font_sans_bold, .None)
				ui_label(lbl, 11, bcol, app.font_mono_bold, .None)
				ui_label(fmt.tprintf("gen #%d", app.w_ring_slot_gen[i]), 11, p.ink_muted, app.font_mono, .None)
			}
		}
	}
	status := app.w_ring_resized ? "Window resized +70px: fits inside 256px DMA-BUF headroom -> ZERO buffer reallocations, ZERO vkDeviceWaitIdle()!" : "5-slot DMA-BUF ring with 256px headroom: compositor holds prior frames while GPU renders ahead without stalling."
	ui_label(status, 12, p.ink_secondary, app.font_sans, .Words, 18)
}
