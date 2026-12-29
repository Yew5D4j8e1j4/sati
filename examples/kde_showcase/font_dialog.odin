package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import sati "../../src"
import kde "../../src/widgets/kde"

Font_Face :: struct {
	style, path: string,
	index: int,
	sizes: [dynamic]string,
}

Font_Family :: struct {
	name: string,
	systems: bit_set[0..=63; u64],
	faces: [dynamic]Font_Face,
}

Font_System :: struct {name, sample: string}

Font_List_Viewport :: struct {height: f32}

Font_Dialog :: struct {
	open, scroll_to_selection, focus_family: bool,
	catalog: []byte,
	families: [dynamic]Font_Family,
	systems: [dynamic]Font_System,
	filtered: [dynamic]int,
	family, face, system, points: int,
	drafts: [3][dynamic]u8,
	sample: [dynamic]u8,
	underline, strike: kde.KDE_Check_State,
	marks: sati.Rich_Text,
	preview: sati.Font,
	preview_path: string,
	preview_index: int,
	family_width, style_width, width_density: f32,
	viewport: [2]f32,
}

font_catalog_load :: proc(dialog: ^Font_Dialog, path: string) -> bool {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {return false}
	dialog.catalog = data
	lines := string(data)
	for line in strings.split_lines_iterator(&lines) {
		columns := strings.split(line, "\t", context.temp_allocator)
		if len(columns) < 2 {continue}
		switch columns[0] {
		case "system":
			if len(columns) == 4 {
				append(&dialog.systems, Font_System{columns[2], columns[3]})
			}
		case "family":
			family := Font_Family{name = columns[1]}
			for column in columns[2:] {
				if n, ok := strconv.parse_int(column, 10); ok && n >= 0 && n < 64 {family.systems += {n}}
			}
			append(&dialog.families, family)
		case "style", "indexed-style":
			if len(columns) < 3 || len(dialog.families) == 0 {continue}
			face := Font_Face{style = columns[1], path = columns[2]}
			first_size := 3
			if columns[0] == "indexed-style" {
				if len(columns) < 4 {continue}
				index, valid := strconv.parse_int(columns[3], 10)
				if !valid || index < 0 {continue}
				face.index = index
				first_size = 4
			}
			append(&face.sizes, ..columns[first_size:])
			append(&dialog.families[len(dialog.families)-1].faces, face)
		}
	}
	return len(dialog.families) > 0 && len(dialog.systems) > 0
}

Font_Catalog_Entry :: struct {
	family, style, path: string,
	index: int,
}

font_catalog_discover :: proc(dialog: ^Font_Dialog) {
	append(&dialog.systems, Font_System{"Any", "AaBbYyZz"})
	when ODIN_OS == .Windows {
		if font_catalog_discover_windows(dialog) {
			return
		}
	}
	state, data, diagnostics, err := os.process_exec({
		command = {
			"fc-list", ":variable=False", "-f",
			"%{file}\t%{index}\t%{[]family,style,familylang{%{family}\t%{style}\t%{familylang}\t}}\n",
		},
	}, context.allocator)
	defer delete(diagnostics)
	if err == nil && state.exit_code == 0 {
		dialog.catalog = data
		entries := make([dynamic]Font_Catalog_Entry, 0, 256, context.temp_allocator)
		lines := string(data)
		for line in strings.split_lines_iterator(&lines) {
			columns := strings.split(line, "\t", context.temp_allocator)
			if len(columns) < 5 || columns[0] == "" || columns[2] == "" || columns[3] == "" {continue}
			index, valid := strconv.parse_int(columns[1], 10)
			if !valid || index < 0 {continue}
			append(&entries, Font_Catalog_Entry{columns[2], columns[3], columns[0], index})
			// Qt exposes alternate names as separate subfamilies only when
			// the language is the same and the subfamily has its own style.
			for field := 5; field + 2 < len(columns); field += 3 {
				if columns[field] == "" || columns[field+1] == "" || columns[field+1] == columns[3] {continue}
				if columns[field+2] != "" && columns[field+2] != columns[4] {continue}
				append(&entries, Font_Catalog_Entry{columns[field], columns[field+1], columns[0], index})
			}
		}
		slice.sort_by(entries[:], proc(a, b: Font_Catalog_Entry) -> bool {
			if a.family != b.family {return a.family < b.family}
			if a.style != b.style {return a.style < b.style}
			if a.path != b.path {return a.path < b.path}
			return a.index < b.index
		})
		for entry in entries {
			if len(dialog.families) == 0 || dialog.families[len(dialog.families)-1].name != entry.family {
				append(&dialog.families, Font_Family{name = entry.family})
			}
			family := &dialog.families[len(dialog.families)-1]
			if len(family.faces) == 0 || family.faces[len(family.faces)-1].style != entry.style {
				font_catalog_add_face(family, entry.style, entry.path, entry.index)
			}
		}
	} else {
		delete(data)
	}
	if len(dialog.families) == 0 {
		append(&dialog.families, Font_Family{name = "Default"})
		font_catalog_add_face(&dialog.families[0], "Regular", "")
	}
}

font_catalog_add_face :: proc(family: ^Font_Family, style, path: string, index := 0) {
	// The standard point sizes for scalable fonts in Qt's font dialog.
	sizes := [?]string{"6", "7", "8", "9", "10", "11", "12", "14", "16", "18", "20", "22", "24", "26", "28", "36", "48", "72"}
	face := Font_Face{style = style, path = path, index = index}
	append(&face.sizes, ..sizes[:])
	append(&family.faces, face)
}

font_dialog_destroy :: proc(dialog: ^Font_Dialog) {
	for &family in dialog.families {
		for &face in family.faces {delete(face.sizes)}
		delete(family.faces)
	}
	for &draft in dialog.drafts {delete(draft)}
	delete(dialog.families)
	delete(dialog.systems)
	delete(dialog.filtered)
	delete(dialog.catalog)
	delete(dialog.sample)
	sati.rich_text_destroy(&dialog.marks)
}

font_draft :: proc(draft: ^[dynamic]u8, text: string) {
	clear(draft)
	append(draft, text)
}

font_set_face :: proc(dialog: ^Font_Dialog, style: string) {
	faces := dialog.families[dialog.filtered[dialog.family]].faces[:]
	dialog.face = 0
	for face, i in faces {
		if face.style == style {dialog.face = i; break}
	}
	font_draft(&dialog.drafts[1], faces[dialog.face].style)
}

font_filter :: proc(dialog: ^Font_Dialog, family, style: string) {
	clear(&dialog.filtered)
	dialog.family = 0
	for &entry, i in dialog.families {
		if len(entry.faces) == 0 || (dialog.system != 0 && !(dialog.system in entry.systems)) {continue}
		if entry.name == family {dialog.family = len(dialog.filtered)}
		append(&dialog.filtered, i)
	}
	if len(dialog.filtered) > 0 {
		font_draft(&dialog.drafts[0], dialog.families[dialog.filtered[dialog.family]].name)
		font_set_face(dialog, style)
	}
	dialog.scroll_to_selection = true
	dialog.family_width, dialog.style_width = 0, 0
}

font_dialog_open :: proc(dialog: ^Font_Dialog, page_font_path: string) {
	dialog.open = true
	dialog.focus_family = true
	dialog.system = 0
	dialog.points = 10
	dialog.underline, dialog.strike = .Off, .Off
	family_name, style_name := "Noto Sans", "Regular"
	if page_font_path != "" {
		found_font: for family in dialog.families {
			for face in family.faces {
				if face.path == page_font_path && face.index == 0 {
					family_name, style_name = family.name, face.style
					break found_font
				}
			}
		}
	}
	font_filter(dialog, family_name, style_name)
	font_draft(&dialog.drafts[2], "10")
	font_draft(&dialog.sample, "AaBbYyZz")
}

// Font resources are allowed to change only between Sati frames.
font_update_preview :: proc(dialog: ^Font_Dialog, ctx: ^sati.Context) {
	face: Font_Face
	if dialog.open && len(dialog.filtered) > 0 {
		face = dialog.families[dialog.filtered[dialog.family]].faces[dialog.face]
	}
	if face.path == dialog.preview_path && face.index == dialog.preview_index {return}
	if dialog.preview != sati.DEFAULT_FONT {
		_ = sati.destroy_font(dialog.preview, ctx)
		dialog.preview = sati.DEFAULT_FONT
	}
	dialog.preview_path, dialog.preview_index = face.path, face.index
	if face.path != "" {
		raw, _ := strings.clone_to_cstring(face.path, context.temp_allocator)
		if font, err := sati.load_font_face(raw, face.index, ctx = ctx, hinting = .Light); err == .None {
			dialog.preview = font
			if g.trace_input {fmt.printf("font preview=%s index=%d\n", face.path, face.index)}
		}
	}
	sati.request_frame(ctx)
}

font_list :: proc(names: []string, selection: ^int, height, content_width: f32, reveal, initial_focus: bool,
                  focus_id: sati.Element_ID, ctx: ^sati.Context) -> (changed, submitted: bool) {
	cfg := sati.DEFAULT_VIRTUAL_LIST
	p := style_for(ctx).palette
	cfg.height = sati.fixed(height)
	cfg.focus_id = focus_id
	cfg.color = p.view
	cfg.scroll.horizontal = content_width > 0
	cfg.color_row_even, cfg.color_row_odd = p.view, p.view
	cfg.color_row_selected, cfg.color_row_hovered = p.selection, p.window
	cfg.scroll_bar_config.thickness = 16
	cfg.scroll_bar_config.thumb_min = 20
	cfg.scroll_bar_config.thumb_inset = 4
	cfg.scroll_bar_config.thumb_radius = 4
	cfg.scroll_bar_config.color_track = p.view
	cfg.scroll_bar_config.color_thumb = p.outline
	cfg.scroll_bar_config.color_thumb_hovered = p.accent
	cfg.row_padding, cfg.has_row_padding = {left = 5}, true
	cfg.corner_radius = sati.corners(0)
	cfg.row_height = 24
	theme := sati.get_widget_theme(ctx)
	theme.widgets[.Virtual_List].item.corner_radius = 4
	_ = sati.theme_scope(sati.get_palette(ctx), theme, ctx)
	if focus_id.id == 0 {
		list_id := sati.get_element_id("rows", ctx)
		submitted = sati.key_pressed(.Enter, list_id, ctx = ctx) ||
		            sati.key_pressed(.Keypad_Enter, list_id, ctx = ctx)
	}
	scope: sati.Virtual_List_Scope
	result := sati.virtual_list(&scope, len(names), selection, cfg, "rows", ctx)
	if initial_focus && scope.opened {
		sati.set_focus(scope.focus_id, ctx = ctx)
		sati.request_frame(ctx)
	}
	if scope.focused {scope.config.color_row_selected = p.accent}
	if scope.opened {
		saved, _ := sati.element_state(Font_List_Viewport, scope.list_id, ctx)
		info := sati.get_scroll_info(scope.viewport_id, ctx)
		if saved != nil && info.found && info.viewport.y > 0 {
			if selection^ >= 0 && (reveal || saved.height != info.viewport.y) {
				sati.virtual_scroll_to_row(scope.viewport_id, f32(selection^)*cfg.row_height,
				                           cfg.row_height, .Nearest, ctx)
			}
			saved.height = info.viewport.y
		}
	}
	for row in result.first..<result.last {
		if sati.list_row(&scope, row) {label(names[row], ctx)}
	}
	// Virtualization only lays out visible rows; the scroll range still
	// needs to include the widest font name in the entire list.
	if scope.opened && content_width > 0 {
		if sati.box({width = sati.fixed(content_width), height = sati.fixed(0)}, "content-width", ctx) {}
	}
	return result.changed, submitted
}

font_find_prefix :: proc(names: []string, prefix: string) -> int {
	folded := strings.to_lower(prefix, context.temp_allocator)
	for name, i in names {
		if strings.has_prefix(strings.to_lower(name, context.temp_allocator), folded) {return i}
	}
	return -1
}

font_list_field :: proc(title: string, width, list_height: f32, names: []string, draft: ^[dynamic]u8, selection: ^int,
                         widest: ^f32,
                         reveal: bool, numeric: bool, initial_focus: bool, ctx: ^sati.Context) -> (changed, submitted: bool) {
	if !sati.open_box({width = sati.fixed(width), height = sati.grow(), layout_direction = .TopToBottom}, sati.ID(title), ctx) {return}
	defer sati.close_box(ctx)
	font_dialog_label(title, ctx)
	cfg := sati.Text_Input_Config{}
	if numeric {cfg.input_kind = .Number; cfg.max_bytes = 3}
	input := kde.kde_field(draft, style_for(ctx), cfg, "edit", ctx)
	reveal := reveal
	if input.changed && !numeric {
		row := font_find_prefix(names, string(draft[:]))
		if row >= 0 && row != selection^ {selection^ = row; changed, reveal = true, true}
	}
	focus_id := numeric ? sati.get_element_id("edit", ctx) : sati.Element_ID{}
	content_width: f32
	if widest != nil {
		if widest^ == 0 {
			style := style_for(ctx)
			for name in names {widest^ = max(widest^, kde.kde_text_width(name, style, ctx) + 10)}
		}
		content_width = widest^
	}
	list_changed, list_submitted := font_list(names, selection, list_height, content_width, reveal, initial_focus, focus_id, ctx)
	if list_changed {
		font_draft(draft, names[selection^])
		if numeric {kde.kde_select_field("edit", len(draft^), ctx)}
		changed = true
		sati.request_frame(ctx)
	}
	return changed, input.submitted || list_submitted
}

// QFontDialog's grid distributes the available width in a 38:24:10 ratio
// after allocating two 6 px gaps. Style and Size have an 83 px minimum.
font_dialog_columns :: proc(client_width: f32) -> [3]f32 {
	width := max(client_width, 353) - 32
	size := max(f32(83), math.round(width * 10 / 72))
	style := clamp(math.round((width - size) * 24 / 62), 83, width - size - 155)
	return {width - size - style, style, size}
}

font_dialog_points :: proc(draft: string) -> int {
	// Qt's 1–512 validator allows three-digit intermediate text. Return
	// still accepts the dialog, including a preview at e.g. 513 pt.
	if len(draft) > 0 && len(draft) <= 3 {
		for ch in draft {
			if ch < '0' || ch > '9' {return 10}
		}
		if points, valid := strconv.parse_int(draft, 10); valid && points > 0 {return points}
	}
	return 10
}

font_dialog_label :: proc(title: string, ctx: ^sati.Context) {
	if sati.box({width = sati.grow(), height = sati.fixed(18), alignment = {y = .Center}}, ctx = ctx) {
		label(title, ctx)
	}
}

font_dialog_group :: proc(title: string, width, height: sati.Axis_Sizing, ctx: ^sati.Context) -> bool {
	if !surface(width, height, ctx, true) {return false}
	if sati.box({width = sati.grow(), height = sati.fixed(28), alignment = {x = .Center, y = .Center}}, ctx = ctx) {
		label(title, ctx)
	}
	return true
}

draw_font_dialog :: proc(ctx: ^sati.Context) {
	dialog := &g.font_dialog
	if len(dialog.filtered) == 0 {return}
	reveal := dialog.scroll_to_selection
	if reveal {
		// The first submission establishes the scroll viewports.
		_, known := sati.previous_bounds("font-lists", ctx)
		dialog.scroll_to_selection = !known
		if dialog.scroll_to_selection {sati.request_frame(ctx)}
	}
	accept := false
	viewport := sati.get_viewport_size(ctx)
	if dialog.viewport.y != viewport.y {
		// The virtual lists use the previous height to determine their visible rows.
		sati.request_frame(ctx)
	}
	dialog.viewport = viewport
	widths := font_dialog_columns(viewport.x)
	if density := sati.get_pixel_density(ctx); density != dialog.width_density {
		dialog.width_density = density
		dialog.family_width, dialog.style_width = 0, 0
	}
	// The fixed lower rows, margins and gaps leave the lists all extra height.
	list_height := max(viewport.y, 351) - 268
	if sati.box({width = sati.grow(), height = sati.fixed(50 + list_height),
	             layout_direction = .LeftToRight, child_gap = 6}, "font-lists", ctx) {
		families := make([]string, len(dialog.filtered), context.temp_allocator)
		for index, row in dialog.filtered {families[row] = dialog.families[index].name}
		old_face := dialog.families[dialog.filtered[dialog.family]].faces[dialog.face].style
		focus_family := dialog.focus_family && !dialog.scroll_to_selection
		family_changed, family_submit := font_list_field("Font", widths[0], list_height, families, &dialog.drafts[0],
		                                               &dialog.family, &dialog.family_width, reveal, false, focus_family, ctx)
		if focus_family {dialog.focus_family = false}
		if family_changed {
			font_set_face(dialog, old_face)
			dialog.style_width = 0
			reveal = true
		}
		faces := dialog.families[dialog.filtered[dialog.family]].faces[:]
		styles := make([]string, len(faces), context.temp_allocator)
		for face, i in faces {styles[i] = face.style}
		_, style_submit := font_list_field("Font style", widths[1], list_height, styles, &dialog.drafts[1],
		                                  &dialog.face, &dialog.style_width, reveal, false, false, ctx)
		sizes := faces[dialog.face].sizes[:]
		size_row := -1
		for size, i in sizes {
			if size == string(dialog.drafts[2][:]) {size_row = i; break}
		}
		_, size_submit := font_list_field("Size", widths[2], list_height, sizes, &dialog.drafts[2], &size_row, nil, reveal, true, false, ctx)
		points := font_dialog_points(string(dialog.drafts[2][:]))
		if points != dialog.points {
			dialog.points = points
			if g.trace_input {fmt.printf("font size=%d\n", points)}
		}
		accept = family_submit || style_submit || size_submit
	}
	if sati.box({width = sati.grow(), height = sati.fixed(144), layout_direction = .LeftToRight, child_gap = 6}, "font-preview", ctx) {
		if sati.box({width = sati.fixed(widths[0]), height = sati.grow(), layout_direction = .TopToBottom}, "effects-column", ctx) {
			if font_dialog_group("Effects", sati.grow(), sati.fixed(92), ctx) {
				if sati.box({width = sati.grow(), layout_direction = .TopToBottom,
				             padding = {top = 6, left = 8, right = 8}, child_gap = 6}, "effect-fields", ctx) {
					kde.kde_check("Strikeout", &dialog.strike, style_for(ctx), id = "strike", ctx = ctx)
					kde.kde_check("Underline", &dialog.underline, style_for(ctx), id = "underline", ctx = ctx)
				}
				sati.close_box(ctx)
			}
			font_dialog_label("Writing System", ctx)
			if sati.box({height = sati.fixed(2)}, ctx = ctx) {}
			names := make([]string, len(dialog.systems), context.temp_allocator)
			for system, i in dialog.systems {names[i] = system.name}
			cfg := sati.DEFAULT_DROPDOWN
			cfg.width, cfg.height, cfg.font_size, cfg.color = sati.grow(), sati.fixed(32), style_for(ctx).font_size, style_for(ctx).palette.window
			previous_system := dialog.system
			if sati.dropdown(&dialog.system, names, cfg, "writing-system", ctx) {
				family := &dialog.families[dialog.filtered[dialog.family]]
				face := family.faces[dialog.face].style
				font_filter(dialog, family.name, face)
				if len(dialog.filtered) == 0 {
					dialog.system = previous_system
					font_filter(dialog, family.name, face)
				}
				font_draft(&dialog.sample, dialog.systems[dialog.system].sample)
				sati.request_frame(ctx)
			}
		}
		if font_dialog_group("Sample", sati.grow(), sati.grow(), ctx) {
			style := style_for(ctx)
			if dialog.preview != sati.DEFAULT_FONT {style.font = dialog.preview}
			style.font_size = u16((dialog.points*4+1)/3)
			spans: [2]sati.Rich_Span
			count := 0
			if dialog.underline == .On {spans[count] = {start = 0, end = len(dialog.sample), mark = .Underline}; count += 1}
			if dialog.strike == .On {spans[count] = {start = 0, end = len(dialog.sample), mark = .Strike}; count += 1}
			sati.rich_text_assign(&dialog.marks, spans[:count])
			if sati.box({width = sati.grow(), padding = {top = 6, left = 8, right = 8}}, ctx = ctx) {
				sample := kde.kde_field(&dialog.sample, style, {height = sati.fixed(102), text_alignment = .Center,
				                                               rich = &dialog.marks}, "sample", ctx)
				if sample.changed && g.trace_input {fmt.printf("font sample=%s\n", string(dialog.sample[:]))}
				accept = accept || sample.submitted
			}
			sati.close_box(ctx)
		}
	}
	if sati.box({width = sati.grow(), height = sati.fixed(34), layout_direction = .LeftToRight,
	             alignment = {x = .End}, child_gap = 6},
	            "font-actions", ctx) {
		if dialog_button("OK", "accept-font", .Ok, ctx, primary = true) || accept {
			if len(dialog.filtered) > 0 {
				set_dialog_result(fmt.tprintf("%s, %d pt", dialog.families[dialog.filtered[dialog.family]].name, dialog.points))
			}
			dialog.open = false
		}
		if dialog_button("Cancel", "cancel-font", .Cancel, ctx) {dialog.open = false}
	}
}
