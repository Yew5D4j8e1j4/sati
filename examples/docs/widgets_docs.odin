package main

import "core:fmt"
import "core:math"
import sati "../../src"

// Reusable styled text helpers
doc_text :: proc(str: string, size: u16, color: sati.RGBA, font: sati.Font = {}, wrap: sati.Text_Wrap_Mode = .Words, line_h: u16 = 0) {
	sati.text(str, sati.Text_Config{
		font        = font,
		font_size   = size,
		line_height = line_h,
		color       = color,
		wrap_mode   = wrap,
	})
}

doc_badge :: proc(label: string, bg, fg: sati.RGBA, font: sati.Font = {}) {
	cfg := sati.Box_Config{
		padding       = {left = 7, right = 7, top = 2, bottom = 2},
		corner_radius = sati.corners(4),
		color         = bg,
		alignment     = {x = .Center, y = .Center},
	}
	if sati.box(cfg) {
		doc_text(label, 11, fg, font, .None)
	}
}

doc_pill_button :: proc(id_str: string, label: string, active: bool, p: Doc_Palette) -> bool {
	clicked := false
	borders := []sati.Border{{width = sati.insets(1), color = active ? p.accent : p.border}}
	cfg := sati.Box_Config{
		padding       = {left = 11, right = 11, top = 5, bottom = 5},
		corner_radius = sati.corners(6),
		color         = active ? p.accent : p.card_bg,
		border        = borders,
		alignment     = {x = .Center, y = .Center},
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
		doc_text(label, 12, active ? p.accent_text : p.text, {}, .None)
	}
	return clicked
}

Copy_State :: struct {
	copied_until: f64,
}

doc_code_block :: proc(id_str: string, code: string, title: string, p: Doc_Palette, mono_font: sati.Font) {
	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	outer := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		corner_radius    = sati.corners(8),
		color            = p.code_bg,
		border           = borders,
		clip             = {horizontal = true, vertical = true},
	}
	if sati.box(outer, sati.id(id_str)) {
		// Header bar
		hdr_b := []sati.Border{{width = {bottom = 1}, color = p.border}}
		hdr := sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.grow(),
			padding          = {left = 12, right = 8, top = 6, bottom = 6},
			color            = p.code_hdr_bg,
			border           = hdr_b,
			alignment        = {x = .Start, y = .Center},
		}
		if sati.box(hdr) {
			doc_text(len(title) > 0 ? title : "odin", 11, sati.color_hex(0x94a3b8), mono_font, .None)
			if sati.box(sati.Box_Config{width = sati.grow()}) {}
			cs, _ := sati.element_state(Copy_State, sati.id(fmt.tprintf("%s_cp", id_str)))
			now := sati.get_frame_time()
			is_copied := cs != nil && now < cs.copied_until
			if is_copied {
				sati.schedule_frame_in(f32(max(0.05, cs.copied_until - now)))
			}
			cb_b := []sati.Border{{width = sati.insets(1), color = is_copied ? p.tip_accent : sati.color_hex(0x334155)}}
			cbtn := sati.Box_Config{
				padding       = {left = 8, right = 8, top = 2, bottom = 2},
				corner_radius = sati.corners(4),
				color         = is_copied ? p.tip_bg : sati.color_hex(0x1e293b),
				border        = cb_b,
			}
			if sati.box(cbtn, sati.id(fmt.tprintf("%s_copy", id_str))) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated {
					_ = sati.set_clipboard_text(code)
					if cs != nil do cs.copied_until = now + 1.2
				}
				doc_text(is_copied ? "Copied!" : "Copy", 11, is_copied ? p.tip_accent : sati.color_hex(0xe2e8f0), {}, .None)
			}
		}

		// Code body
		body := sati.Box_Config{
			width   = sati.grow(),
			padding = sati.insets(12),
		}
		if sati.box(body) {
			doc_text(code, 12, p.code_text, mono_font, .Words, 18)
		}
	}
}

Case_Tab_State :: struct {
	selected: int,
}

doc_case_tabs :: proc(id_str: string, cases: []Code_Case, p: Doc_Palette, mono_font: sati.Font) {
	if len(cases) == 0 do return
	st, _ := sati.element_state(Case_Tab_State, sati.id(id_str))
	sel := st != nil ? clamp(st.selected, 0, len(cases) - 1) : 0

	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	wrap := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = sati.insets(10),
		child_gap        = 8,
		corner_radius    = sati.corners(8),
		color            = p.card_bg,
		border           = borders,
	}
	if sati.box(wrap, sati.id(id_str)) {
		// Tab strip
		row := sati.Box_Config{
			layout_direction = .LeftToRight,
			width            = sati.grow(),
			child_gap        = 6,
			alignment        = {x = .Start, y = .Center},
		}
		if sati.box(row) {
			for cs, i in cases {
				if doc_pill_button(fmt.tprintf("%s_t_%d", id_str, i), cs.label, i == sel, p) {
					sel = i
					if st != nil do st.selected = i
				}
			}
		}
		cur := cases[sel]
		if len(cur.note) > 0 {
			doc_text(cur.note, 13, p.text_muted, {}, .Words, 19)
		}
		doc_code_block(fmt.tprintf("%s_c_%d", id_str, sel), cur.code, cur.lang, p, mono_font)
	}
}

doc_callout :: proc(variant, title, text: string, p: Doc_Palette) {
	bg := p.info_bg
	accent := p.info_accent
	if variant == "tip" {
		bg = p.tip_bg
		accent = p.tip_accent
	} else if variant == "warn" || variant == "warning" || variant == "danger" {
		bg = p.warn_bg
		accent = p.warn_accent
	}
	borders := []sati.Border{{width = {left = 4, top = 1, right = 1, bottom = 1}, color = accent}}
	cfg := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = {left = 14, right = 14, top = 10, bottom = 10},
		child_gap        = 4,
		corner_radius    = sati.corners(6),
		color            = bg,
		border           = borders,
	}
	if sati.box(cfg) {
		doc_text(title, 13, accent, {}, .Words)
		doc_text(text, 13, p.text, {}, .Words, 20)
	}
}

doc_table :: proc(headers: []string, rows: [][]string, p: Doc_Palette) {
	ncols := len(headers)
	if ncols == 0 && len(rows) > 0 do ncols = len(rows[0])
	if ncols == 0 do return

	borders := []sati.Border{{width = sati.insets(1), color = p.border}}
	tbl := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		corner_radius    = sati.corners(6),
		border           = borders,
		clip             = {horizontal = true, vertical = true},
	}
	if sati.box(tbl) {
		if len(headers) > 0 {
			hb := []sati.Border{{width = {bottom = 1}, color = p.border}}
			hrow := sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				color            = p.card_alt_bg,
				border           = hb,
			}
			if sati.box(hrow) {
				for h in headers {
					if sati.box(sati.Box_Config{width = sati.grow(), padding = {left = 10, right = 10, top = 7, bottom = 7}}) {
						doc_text(h, 12, p.text, {}, .Words, 17)
					}
				}
			}
		}
		for row, ri in rows {
			rb := []sati.Border{{width = {bottom = ri + 1 < len(rows) ? 1 : 0}, color = p.border}}
			rcfg := sati.Box_Config{
				layout_direction = .LeftToRight,
				width            = sati.grow(),
				color            = ri % 2 == 0 ? p.bg : p.card_bg,
				border           = rb,
			}
			if sati.box(rcfg) {
				for ci in 0 ..< ncols {
					cell := ci < len(row) ? row[ci] : ""
					if sati.box(sati.Box_Config{width = sati.grow(), padding = {left = 10, right = 10, top = 7, bottom = 7}}) {
						doc_text(cell, 12, ci == 0 ? p.text : p.text_muted, {}, .Words, 18)
					}
				}
			}
		}
	}
}

// ============================================================================
// 4 Native Interactive Sati Widgets (matching docs/verbose/*.js widgets)
// ============================================================================

draw_interactive_widget :: proc(app: ^Docs_App, widget_id, title, subtitle: string, p: Doc_Palette) {
	borders := []sati.Border{{width = sati.insets(1), color = p.accent}}
	box_cfg := sati.Box_Config{
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		padding          = sati.insets(14),
		child_gap        = 10,
		corner_radius    = sati.corners(8),
		color            = p.card_bg,
		border           = borders,
	}
	if sati.box(box_cfg, sati.id(widget_id)) {
		doc_text(title, 15, p.accent, {}, .Words)
		if len(subtitle) > 0 {
			doc_text(subtitle, 12, p.text_muted, {}, .Words, 18)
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
	stages := [6]string{"1. Poll & Wake", "2. Late Sample", "3. Build UI", "4. 2-Pass Layout", "5. Paint Stream", "6. Present"}
	details := [6]string{
		"Waits on Wayland poll() / Win32 MsgWait / Android Choreographer with exact timeout = frame_wake_at_ns - now.",
		"Drains freshest pointer move right before draw_ui() so drags never lag behind the OS hardware cursor.",
		"Runs draw_ui(ctx): builds flat building tree, resolves Element_IDs, updates Element_State, runs sati.interact().",
		"Linear 2-pass solver (X intrinsic fit -> X grow -> wrapped text height -> Y fit/grow -> floating anchor/flip/clamp).",
		"Emits flat Render_Command list (rects, borders, shadows, glyphs, blur barriers) and publishes completed tree.",
		"Vulkan: compute tile bin + paint_tiles.comp + 5-slot DMA-BUF zero-swapchain present. CPU: dirty-tile raster + SHM.",
	}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6}) {
		for m, i in modes {
			if doc_pill_button(fmt.tprintf("wfp_m_%d", i), m, app.w_fp_mode == i, p) {
				app.w_fp_mode = i
			}
		}
	}
	doc_text(notes[app.w_fp_mode], 13, p.text, {}, .Words, 19)

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 6}) {
		for st, i in stages {
			active := app.w_fp_stage == i
			sb := []sati.Border{{width = sati.insets(1), color = active ? p.accent : p.border}}
			scfg := sati.Box_Config{
				width         = sati.grow(),
				padding       = {left = 8, right = 8, top = 8, bottom = 8},
				corner_radius = sati.corners(6),
				color         = active ? p.accent_soft : p.bg,
				border        = sb,
				alignment     = {x = .Center, y = .Center},
			}
			if sati.box(scfg, sati.id(fmt.tprintf("wfp_s_%d", i))) {
				inter := sati.interact()
				if inter.hovered do sati.set_cursor(.Pointer)
				if inter.activated do app.w_fp_stage = i
				doc_text(st, 11, active ? p.accent : p.text, {}, .Words)
			}
		}
	}

	if sati.box(sati.Box_Config{
		width         = sati.grow(),
		padding       = sati.insets(10),
		corner_radius = sati.corners(6),
		color         = p.bg,
		border        = []sati.Border{{width = sati.insets(1), color = p.border}},
	}) {
		doc_text(details[app.w_fp_stage], 13, p.text_muted, {}, .Words, 19)
	}
}

draw_widget_box_scoping :: proc(app: ^Docs_App, p: Doc_Palette) {
	modes := [3]string{"sati.box()", "sati.open_box()", "open_control() + configure_box()"}
	traces := [3]string{
		"1. open_element(id) + configure_open_element(cfg)\n2. Enter if-body -> sati.interact() reads pointer\n3. Pointer drag mutates x/y AFTER cfg was already committed (1-frame lag!)\n4. @(deferred_in_out=box_end) auto-calls close_box()",
		"1. open_box(cfg, id) opens + configures element\n2. Caller MUST manually call close_box() on every exit path\n3. Same 1-frame drag timing as sati.box(); prefer sati.box() unless manual scoping is needed.",
		"1. open_control(id, icfg) opens element + registers interaction + returns fresh Response\n2. Update x/y from inter.pointer_position + grab_offset BEFORE configuring box\n3. configure_box(cfg) commits the NEW x/y in the SAME frame (0-frame lag, glued to cursor!)\n4. close_box() closes the element.",
	}
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6}) {
		for m, i in modes {
			if doc_pill_button(fmt.tprintf("wbs_m_%d", i), m, app.w_bs_mode == i, p) {
				app.w_bs_mode = i
			}
		}
	}
	doc_code_block(fmt.tprintf("wbs_code_%d", app.w_bs_mode), traces[app.w_bs_mode], "Frame Execution Order", p, app.font_mono)
}

draw_widget_color_lab :: proc(app: ^Docs_App, p: Doc_Palette) {
	fg_presets := [5]u32{0x6c8cff, 0x34d399, 0xf59e0b, 0xef4444, 0xffffff}
	fg_names := [5]string{"Indigo", "Emerald", "Amber", "Red", "White"}
	bg_presets := [3]u32{0x181e2a, 0x333333, 0xf4f0f0}
	bg_names := [3]string{"Slate Dark", "Keybr Dark", "Paper Light"}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6, alignment = {x = .Start, y = .Center}}) {
		doc_text("FG:", 12, p.text_muted, {}, .None)
		for name, i in fg_names {
			if doc_pill_button(fmt.tprintf("wcl_fg_%d", i), name, app.w_cl_fg == i, p) do app.w_cl_fg = i
		}
		if sati.box(sati.Box_Config{width = sati.fixed(12)}) {}
		doc_text("BG:", 12, p.text_muted, {}, .None)
		for name, i in bg_names {
			if doc_pill_button(fmt.tprintf("wcl_bg_%d", i), name, app.w_cl_bg == i, p) do app.w_cl_bg = i
		}
	}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 10, alignment = {x = .Start, y = .Center}}) {
		doc_text(fmt.tprintf("Alpha: %.2f", app.w_cl_alpha), 12, p.text, app.font_mono, .None)
		if sati.box(sati.Box_Config{width = sati.fixed(220)}) {
			_ = sati.slider(&app.w_cl_alpha, 0.0, 1.0, id = sati.id("wcl_alpha_slider"))
		}
	}

	fg_hex := fg_presets[app.w_cl_fg]
	bg_hex := bg_presets[app.w_cl_bg]
	fg := sati.color_hex(fg_hex, app.w_cl_alpha)
	bg := sati.color_hex(bg_hex, 1.0)
	// Exact sRGB ARGB32_Premultiplied Porter-Duff SrcOver: out = fg*a + bg*(1-a)
	out := sati.RGBA{
		fg.r * fg.a + bg.r * (1 - fg.a),
		fg.g * fg.a + bg.g * (1 - fg.a),
		fg.b * fg.a + bg.b * (1 - fg.a),
		1.0,
	}
	outr := u32(math.round(out.r * 255))
	outg := u32(math.round(out.g * 255))
	outb := u32(math.round(out.b * 255))

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 12, alignment = {x = .Start, y = .Center}}) {
		// Live blended swatch
		if sati.box(sati.Box_Config{
			width         = sati.fixed(120),
			height        = sati.fixed(56),
			corner_radius = sati.corners(6),
			color         = bg,
			border        = []sati.Border{{width = sati.insets(1), color = p.border}},
			alignment     = {x = .Center, y = .Center},
		}) {
			if sati.box(sati.Box_Config{
				width         = sati.fixed(96),
				height        = sati.fixed(36),
				corner_radius = sati.corners(4),
				color         = fg,
				alignment     = {x = .Center, y = .Center},
			}) {
				doc_text("SrcOver", 11, p.accent_text, {}, .None)
			}
		}
		readout := fmt.tprintf(
			"sati.color_hex(0x%06X, %.2f) -> RGBA{%.3f, %.3f, %.3f, %.2f}\nBlended sRGB ARGB32_Premultiplied: #%02X%02X%02X (RGB %d, %d, %d)",
			fg_hex, app.w_cl_alpha, fg.r, fg.g, fg.b, fg.a, outr, outg, outb, outr, outg, outb,
		)
		doc_text(readout, 12, p.text, app.font_mono, .Words, 18)
	}
}

draw_widget_dmabuf_ring :: proc(app: ^Docs_App, p: Doc_Palette) {
	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, child_gap = 6}) {
		if doc_pill_button("wdr_sub", "Submit Frame", false, p) {
			app.w_ring_gen += 1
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
		if doc_pill_button("wdr_rel", "Compositor Release", false, p) {
			oldest_idx := -1
			oldest_gen := max(int)
			for i in 0 ..< 5 {
				if app.w_ring_state[i] == 1 && app.w_ring_slot_gen[i] < oldest_gen {
					oldest_gen = app.w_ring_slot_gen[i]
					oldest_idx = i
				}
			}
			if oldest_idx >= 0 {
				app.w_ring_state[oldest_idx] = 0
			}
		}
		if doc_pill_button("wdr_rsz", app.w_ring_resized ? "Resize: +70px (Reused!)" : "Resize +70px", app.w_ring_resized, p) {
			app.w_ring_resized = !app.w_ring_resized
		}
		if doc_pill_button("wdr_rst", "Reset", false, p) {
			app.w_ring_state = {}
			app.w_ring_slot_gen = {}
			app.w_ring_gen = 0
			app.w_ring_next = 0
			app.w_ring_resized = false
		}
	}

	if sati.box(sati.Box_Config{layout_direction = .LeftToRight, width = sati.grow(), child_gap = 8}) {
		for i in 0 ..< 5 {
			busy := app.w_ring_state[i] == 1
			sb := []sati.Border{{width = sati.insets(1), color = busy ? p.accent : p.border}}
			scfg := sati.Box_Config{
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				padding          = sati.insets(8),
				child_gap        = 3,
				corner_radius    = sati.corners(6),
				color            = busy ? p.accent_soft : p.bg,
				border           = sb,
				alignment        = {x = .Center, y = .Center},
			}
			if sati.box(scfg) {
				doc_text(fmt.tprintf("Slot %d", i), 12, p.text, app.font_mono, .None)
				doc_text(busy ? "COMPOSITOR" : "FREE", 11, busy ? p.accent : p.tip_accent, app.font_mono, .None)
				doc_text(fmt.tprintf("gen #%d", app.w_ring_slot_gen[i]), 11, p.text_subtle, app.font_mono, .None)
			}
		}
	}
	status := app.w_ring_resized ? "Window resized +70px: still fits inside 256px DMA-BUF headroom -> ZERO reallocations, ZERO vkDeviceWaitIdle()!" : "5-slot DMA-BUF ring with 256px headroom: compositor can hold previous frames while GPU renders ahead without stalling."
	doc_text(status, 12, p.text_muted, {}, .Words, 18)
}
