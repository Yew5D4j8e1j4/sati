package main

import "core:fmt"
import "core:strings"
import sati "../../src"
import kde "../../src/widgets/kde"

trace_geometry :: proc(control: Trace_Control, id: sati.ID, ctx: ^sati.Context) {
	if !g.trace_input {return}
	if bounds, ok := sati.previous_bounds(id, ctx); ok {
		geometry := [4]int{int(bounds.x), int(bounds.y), int(bounds.width), int(bounds.height)}
		if g.traced_bounds[control] != geometry {
			g.traced_bounds[control] = geometry
			fmt.printf("bounds %v %d %d %d %d\n", control, geometry.x, geometry.y, geometry.z, geometry.w)
		}
	} else {
		sati.request_frame(ctx)
	}
}

surface :: proc(width, height: sati.Axis_Sizing, ctx: ^sati.Context, group := false) -> bool {
	p := style_for(ctx).palette
	return sati.open_box({width = width, height = height, color = group ? p.group : p.view,
	                      padding = sati.insets(1),
	                      layout_direction = .TopToBottom, border = {width = sati.insets(1), color = p.outline},
	                      corner_radius = sati.corners(group ? 4 : 0), clip = {vertical = true}}, ctx = ctx)
}

group_open :: proc(title: string, width: sati.Axis_Sizing, ctx: ^sati.Context) -> bool {
	if !surface(width, sati.fit(), ctx, true) {return false}
	if sati.box({width = sati.grow(), height = sati.fixed(28), alignment = {x = .Center,y = .Center}}, ctx = ctx) {
		label(title, ctx)
	}
	return true
}

form_row :: proc(title: string, label_width, height: f32, ctx: ^sati.Context, top_label := false) -> bool {
	if !sati.open_box({width = sati.grow(), height = sati.fixed(height), padding = {left = 8, right = 8},
	                   child_gap = 6, layout_direction = .LeftToRight, alignment = {y = .Center}}, ctx = ctx) {return false}
	if sati.box({width = sati.fixed(label_width), height = top_label ? sati.grow() : sati.fit(),
	             alignment = {x = .End, y = .Start}, padding = {top = top_label ? 8 : 0}}, ctx = ctx) {
		search_label(title, ctx)
	}
	return true
}

row_gap :: proc(ctx: ^sati.Context) {
	if sati.box({height = sati.fixed(6)}, ctx = ctx) {}
}

draw_controls :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	if !sati.open_box({width = sati.grow(), child_gap = 6, layout_direction = .LeftToRight}, "controls", ctx) {return}
	defer sati.close_box(ctx)
	if kde.kde_group_box_open("Buttons and choices", g.style, {width = sati.grow()}, "grp-buttons", ctx) {
		form := kde.kde_form_begin(g.style, "form-buttons", ctx)
		if kde.kde_form_row_open(&form, "Push buttons", ctx, overlay_color = search_highlight("Push buttons")) {
			if kde.kde_button("&Increment", g.style, {icon = g.icons[.Add], overlay_color = search_highlight("Increment")}, "increment", ctx) {
				g.count += 1
			}
			kde.kde_button("Disabled", g.style, {disabled = true, overlay_color = search_highlight("Disabled")}, "disabled", ctx)
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Count", ctx, overlay_color = search_highlight("Count")) {
			search_label(fmt.tprintf("%d", g.count), ctx)
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Tool button", ctx, overlay_color = search_highlight("Tool button")) {
			_ = kde.kde_tool_button("Options", g.style, {
				icon          = g.icons[.Configure],
				popup_mode    = .Instant_Popup,
				has_menu      = true,
				menu_open     = &g.options_open,
				overlay_color = search_highlight("Options"),
			}, "options", ctx)
			if g.options_open {
				cfg := sati.DEFAULT_POPOVER
				cfg.color = p.group
				cfg.width = sati.fixed(130)
				cfg.padding = sati.insets(4)
				cfg.corner_radius = sati.corners(5)
				cfg.border = {width = sati.insets(1), color = p.outline}
				panel := sati.open_popover(&g.options_open, "options", cfg, "options-menu", ctx)
				if panel.opened {
					op := sati.open_box({}, "reset", ctx)
					if op {
						r := sati.interact({}, {pointer_only = true}, ctx)
						focus := kde.kde_focus_color(p)
						row_bg: sati.Color = r.held ? sati.Color(focus) : (r.hovered ? sati.Color(kde.kde_alpha(focus, 0.3)) : nil)
						row_bd := sati.Border{width = sati.insets(1), color = focus}
						if sati.configure_box({
							width = sati.grow(), height = sati.fixed(29), alignment = {y = .Center},
							padding = {left = 8, right = 8}, corner_radius = sati.corners(4.5),
							color = row_bg, border = (r.hovered || r.held) ? row_bd : {},
						}, ctx) {
							kde.kde_text("Reset count", g.style, ctx, r.held ? kde.kde_highlighted_text_color(p) : p.ink)
						}
						sati.close_box(ctx)
						if r.activated {g.count = 0; g.options_open = false}
					}
					sati.close_popover(panel, ctx)
				}
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Checkbox", ctx, overlay_color = search_highlight("Checkbox")) {
			kde.kde_check("Show previews", &g.check, g.style, id = "previews", ctx = ctx, overlay_color = search_highlight("Show previews"))
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Tri-state", ctx, overlay_color = search_highlight("Tri-state")) {
			kde.kde_check("Include subfolders", &g.mixed, g.style, true, "subfolders", ctx, search_highlight("Include subfolders"))
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Radio group", ctx, overlay_color = search_highlight("Radio group")) {
			radio_labels := [2]string{"Compact", "Comfortable"}
			radio_ov := [2]sati.Color{search_highlight("Compact"), search_highlight("Comfortable")}
			kde.kde_radio_group(&g.radio, radio_labels[:], g.style, "density", ctx, overlays = radio_ov[:])
			kde.kde_form_row_close(ctx)
		}
		kde.kde_form_end(&form, ctx)
		kde.kde_group_box_close(ctx)
	}
	if kde.kde_group_box_open("Fields and ranges", g.style, {width = sati.grow()}, "grp-fields", ctx) {
		form := kde.kde_form_begin(g.style, "form-fields", ctx)
		if kde.kde_form_row_open(&form, "&Line edit", ctx, overlay_color = search_highlight("Line edit")) {
			if kde.kde_clearable_field(&g.name, "Enter a name", g.icons[.Clear], g.style, "name", ctx).changed && g.trace_input {
				fmt.printf("name value=%s\n", string(g.name[:]))
			}
			if sati.shortcut_pressed(.L, {.Alt}, ctx) {
				if name_id := sati.get_element_id("name", ctx); name_id.id != 0 {
					sati.set_focus(sati.child_id(name_id, "edit", ctx = ctx), true, ctx)
				}
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Combo box", ctx, overlay_color = search_highlight("Combo box")) {
			overlay: sati.Color
			for value in g.combo_items {
				if overlay = search_highlight(value); overlay != nil {break}
			}
			result := kde.kde_editable_combo(&g.combo_text, &g.combo, g.combo_items[:], g.style, "combo", ctx, overlay)
			if result.submitted && len(g.combo_text) > 0 {
				value := string(g.combo_text[:])
				g.combo = len(g.combo_items)
				for item, i in g.combo_items {
					if strings.equal_fold(value, item) {
						g.combo = i
						clear(&g.combo_text)
						append(&g.combo_text, item)
						value = item
						break
					}
				}
				if g.combo == len(g.combo_items) {append(&g.combo_items, strings.clone(value))}
				if g.trace_input {fmt.printf("combo accepted=%s\n", value)}
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Spin box", ctx, overlay_color = search_highlight("Spin box")) {
			val := i32(g.amount)
			if kde.kde_spin_box(&val, 0, 100, g.style, "Spin box", ctx) {g.amount = f32(val)}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Decimal", ctx, overlay_color = search_highlight("Decimal")) {
			_ = kde.kde_double_spin_box(&g.decimal, 0, 99.99, g.style, "Decimal", ctx, single_step = 0.25, decimals = 2)
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Date", ctx, overlay_color = search_highlight("Date")) {
			trace_geometry(.Date, "date", ctx)
			if kde.kde_date_edit(&g.date, &g.calendar, g.style, "date", ctx) && g.trace_input {
				fmt.printf("date value=%s\n", kde.kde_date_text(g.date))
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Time", ctx, overlay_color = search_highlight("Time")) {
			trace_geometry(.Time, "time", ctx)
			if kde.kde_time_edit(&g.clock, g.style, "time", ctx) && g.trace_input {
				fmt.printf("time value=%s\n", kde.kde_time_text(g.clock))
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Shortcut", ctx, overlay_color = search_highlight("Shortcut")) {
			trace_geometry(.Shortcut, "shortcut", ctx)
			changed, pending := kde.kde_shortcut(&g.shortcut, g.style, "shortcut", ctx)
			if g.trace_input && (changed || pending != g.shortcut_pending) {
				fmt.printf("shortcut pending=%v value=%s\n", pending, kde.kde_shortcut_text(g.shortcut.value))
			}
			g.shortcut_pending = pending
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Slider", ctx, overlay_color = search_highlight("Slider")) {
			trace_geometry(.Slider, "slider", ctx)
			value := i32(g.amount)
			if kde.kde_slider(&value, 0, 100, g.style, id = "slider", ctx = ctx) {
				g.amount = f32(value)
				if g.trace_input {fmt.printf("slider value=%d\n", value)}
				sati.request_frame(ctx)
			}
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Progress", ctx, overlay_color = search_highlight("Progress")) {
			kde.kde_progress(g.amount/100, g.style, "progress", ctx)
			kde.kde_form_row_close(ctx)
		}
		if kde.kde_form_row_open(&form, "Dial", ctx, overlay_color = search_highlight("Dial")) {
			trace_geometry(.Dial, "dial", ctx)
			value := i32(g.amount)
			if kde.kde_dial(&value, 0, 100, g.style, "dial", ctx) {
				g.amount = f32(value)
				if g.trace_input {fmt.printf("dial value=%d\n", value)}
				sati.request_frame(ctx)
			}
			kde.kde_form_row_close(ctx)
		}
		kde.kde_form_end(&form, ctx)
		kde.kde_group_box_close(ctx)
	}
}

draw_editors :: proc(ctx: ^sati.Context) {
	if !sati.open_box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "editors", ctx) {return}
	defer sati.close_box(ctx)
	pane := sati.Box_Config{width = sati.fixed(g.editor_width), height = sati.grow(), layout_direction = .TopToBottom,
	                        padding = sati.insets(6), child_gap = 6}
	cfg := sati.Text_Input_Config{height = sati.grow(), multiline = true, wrap_words = true,
	                              corner_radius = sati.corners(5)}
	if sati.box(pane, "plain-pane", ctx) {
		search_label("Plain text", ctx)
		kde.kde_field(&g.plain, g.style, cfg, "plain", ctx)
		search_label(plain_count_label(), ctx)
	}
	ed_bounds, ed_known := sati.previous_bounds("editors", ctx)
	ed_max := ed_known && ed_bounds.width > 340 ? ed_bounds.width - 160 : f32(710)
	split := sati.Splitter_Config{thickness = 1, color = g.style.palette.outline,
	                              color_hovered = g.style.palette.outline, color_pressed = g.style.palette.outline,
	                              resize_target = "plain-pane", skip_drag_followup = true}
	trace_geometry(.Editor_Split, "editor-split", ctx)
	if sati.splitter(&g.editor_width, .Horizontal, 160, ed_max, split, "editor-split", ctx) && g.trace_input {
		fmt.printf("editor split=%d\n", int(g.editor_width))
	}
	pane.width, pane.child_gap = sati.grow(), 12
	if sati.box(pane, "rich-pane", ctx) {
		search_label("Rich text", ctx)
		field := sati.get_element_id("rich", ctx)
		bold, can_undo := kde.kde_editor_state(field, ctx)
		format, undo := false, false
		if sati.box({width = sati.grow(), layout_direction = .LeftToRight}, "format", ctx) {
			format = kde.kde_button("Bold", g.style, {width = sati.fit(), icon = g.icons[.Bold], icon_size = 22, overlay_color = search_highlight("Bold"),
			                         checked = bold, keep_focus = true, flat = true}, "bold", ctx)
			undo = kde.kde_button("Undo", g.style, {width = sati.fit(), icon = g.icons[.Undo], icon_size = 22, overlay_color = search_highlight("Undo"),
			                       disabled = !can_undo, keep_focus = true, flat = true}, "undo", ctx)
		}
		if format {sati.set_focus(field, true, ctx)}
		if undo {kde.kde_editor_undo(field, ctx)}
		cfg.rich = &g.rich_doc
		cfg.rich_layout = kde.kde_document_layout(g.style)
		cfg.padding = sati.insets(5)
		result := kde.kde_field(&g.rich, g.style, cfg, "rich", ctx)
		if format && sati.rich_text_toggle(&g.rich_doc, .Bold, field, ctx) && g.trace_input {
			fmt.println("rich bold toggled")
		}
		if g.trace_input && result.response.pressed {
			fmt.printf("rich caret=%d\n", result.selection.cursor)
		}
		if g.trace_input && result.focused && result.selection != g.rich_trace_selection {
			g.rich_trace_selection = result.selection
			fmt.printf("rich selection=%d:%d\n", result.selection.anchor, result.selection.cursor)
		}
		if g.trace_input && result.changed {
			fmt.printf("rich text bytes=%d\n", len(g.rich))
			bullets := 0
			for block in g.rich_doc.blocks {if block.kind == .Bullet {bullets += 1}}
			fmt.printf("rich blocks=%d bullets=%d\n", len(g.rich_doc.blocks), bullets)
		}
	}
}

FILE_NAMES := [9]string{"Guide.md","Notes.md","Release.md","Cover.png","Photo.png","Preview.png","main.cpp","pages.cpp","pages.h"}
FOLDERS :: [3]string{"Documents","Images","Source"}
FILE_TYPES := [3]string{"Markdown","PNG image","C++ source"}

item_row :: proc(name: string, selected: bool, id: sati.ID, ctx: ^sati.Context,
                 indent: f32 = 4, icon: Maybe(Icon) = nil, height: f32 = 24) -> bool {
	opened := sati.open_box({}, id, ctx)
	resp := opened ? sati.interact({}, {}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	p := g.style.palette
	accent := kde.kde_active_accent(p, ctx)
	focus := kde.kde_focus_color(p)
	fill: sati.Color
	bd := [1]sati.Border{{width = sati.insets(1), color = kde.kde_alpha(focus, 0.8)}}
	show_bd := false
	if selected {
		fill = resp.hovered ? kde.kde_lighten_srgb(accent, 1.1) : accent
	} else if resp.hovered {
		fill = kde.kde_alpha(focus, 0.3)
		show_bd = true
	}
	ink := selected ? kde.kde_highlighted_text_color(p, accent) : p.ink
	if sati.configure_box({width = sati.grow(), height = sati.fixed(height), layout_direction = .LeftToRight,
	                       alignment = {y = .Center}, padding = {left = indent, right = 4}, child_gap = 5,
	                       corner_radius = sati.corners(5), color = fill,
	                       border = show_bd ? bd[0] : {}}, ctx) {
		if tag, ok := icon.(Icon); ok {kde.kde_icon(g.icons[tag], 16, ctx)}
		kde.kde_text(name, g.style, ctx, ink)
	}
	return resp.pressed || resp.activated
}

table_header :: proc(title: string, column: int, ctx: ^sati.Context) -> bool {
	p := g.style.palette
	opened := sati.open_box({}, sati.ID(title), ctx)
	resp := opened ? sati.interact({}, {}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	if resp.activated {
		g.descending = column == g.sort_column && !g.descending
		g.sort_column = column
	}
	base := p.button.a > 0 ? p.button : p.window
	fill := base
	if resp.held {
		fill = kde.kde_alpha(kde.kde_focus_color(p), 0.2)
	} else if resp.hovered {
		fill = kde.kde_alpha(kde.kde_hover_color(p), 0.2)
	}
	rim := kde.kde_alpha(p.ink, 0.2)
	sorted := g.sort_column == column
	if sati.configure_box({width = sati.grow(), height = sati.fixed(30), color = fill,
	                       padding = {left = 6, right = sorted ? 20 : 6},
	                       border = {width = {bottom = 1, right = column == 0 ? 1 : 0}, color = rim},
	                       alignment = {x = .Center, y = .Center}}, ctx) {
		label(title, ctx)
		if sorted {
			if sati.rich_box({width = sati.fixed(10), height = sati.fixed(10),
			             floating = {anchor = .Parent, target_alignment = {x = .End, y = .Center},
			                         self_alignment = {x = .End, y = .Center}, offset = {-6, 0}, inherit_clip = true}}, ctx = ctx) {
				sati.draw_chevron(g.descending ? .Down : .Up, p.ink, 1, ctx)
			}
		}
	}
	return resp.activated
}

file_table_row :: proc(index, row: int, ctx: ^sati.Context) {
	p := g.style.palette
	opened := sati.open_box({}, sati.ID(FILE_NAMES[index]), ctx)
	resp := opened ? sati.interact({}, {}, ctx) : sati.Response{}
	if !opened {return}
	defer sati.close_box(ctx)
	if resp.pressed {g.file = index}
	alternate := p.alternate_view.a > 0 ? p.alternate_view : p.window
	grid := p.grid.a > 0 ? p.grid : p.outline
	selected := g.file == index
	accent := kde.kde_active_accent(p, ctx)
	focus := kde.kde_focus_color(p)
	fill := row % 2 == 0 ? p.view : alternate
	if selected {
		fill = resp.hovered ? kde.kde_lighten_srgb(accent, 1.1) : accent
	} else if resp.hovered {
		fill = kde.kde_alpha(focus, 0.3)
	}
	ink := selected ? kde.kde_highlighted_text_color(p, accent) : p.ink
	if sati.configure_box({width = sati.grow(), height = sati.fixed(30), layout_direction = .LeftToRight,
	                       padding = {bottom = 1},
	                       color = fill, border = {width = {bottom = 1}, color = grid}}, ctx) {
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight,
		             padding = {left = 5}, child_gap = 6, alignment = {y = .Center},
		             border = {width = {right = 1}, color = grid}}, ctx = ctx) {
			kde.kde_icon(g.icons[.File], 16, ctx)
			kde.kde_text(FILE_NAMES[index], g.style, ctx, ink)
		}
		if sati.box({width = sati.grow(), height = sati.grow(), padding = {left = 5},
		             alignment = {y = .Center}}, ctx = ctx) {
			kde.kde_text(FILE_TYPES[index/3], g.style, ctx, ink)
		}
	}
}

file_order :: proc(a, b: int) -> int {
	if g.sort_column == 1 {
		return strings.compare(FILE_TYPES[a/3], FILE_TYPES[b/3])
	}
	a_name := strings.to_lower(FILE_NAMES[a], context.temp_allocator)
	b_name := strings.to_lower(FILE_NAMES[b], context.temp_allocator)
	return strings.compare(a_name, b_name)
}

tree_branch :: proc(name: string, selected: bool, expanded: ^bool, indent: f32, ctx: ^sati.Context, has_sibling := false) -> bool {
	if !sati.open_box({width = sati.grow(), height = sati.fixed(26), layout_direction = .LeftToRight,
	                   alignment = {y = .Center}}, sati.ID(name), ctx) {return false}
	defer sati.close_box(ctx)
	p := g.style.palette
	branch_col := kde.kde_alpha(p.ink, 0.25)
	if indent > 0 {
		if sati.box({width = sati.fixed(indent), height = sati.grow()}, ctx = ctx) {
			// Breeze branch connector line on folder level (x = indent - 11).
			cx := indent - 11
			sati.draw_rect({cx, 0, 1, has_sibling ? 26 : 14}, branch_col, ctx = ctx)
			sati.draw_rect({cx, 13, 11, 1}, branch_col, ctx = ctx)
		}
	}
	opened := sati.open_box({}, "expand-folder", ctx)
	if opened {
		arrow := sati.interact({}, {pointer_only = true, activate_on = .Press}, ctx)
		if arrow.pressed {expanded^ = !expanded^}
		arr_col := arrow.hovered ? kde.kde_hover_color(p) : p.ink
		if sati.configure_box({width = sati.fixed(20), height = sati.fixed(20), alignment = {.Center, .Center}}, ctx) {
			if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
				sati.draw_chevron(expanded^ ? .Down : .Right, arr_col, 1, ctx)
			}
		}
		sati.close_box(ctx)
	}
	return item_row(name, selected, "folder-label", ctx, 4, .Folder)
}

draw_views :: proc(ctx: ^sati.Context) {
	if !sati.open_box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "views", ctx) {return}
	defer sati.close_box(ctx)
	p := g.style.palette
	if sati.open_box({width = sati.fixed(g.views_width), height = sati.grow(), color = p.view,
	                  layout_direction = .TopToBottom, padding = sati.insets(1),
	                  border = {width = sati.insets(1), color = p.outline}}, "views-tree", ctx) {
		hdr_bg := p.button.a > 0 ? p.button : p.window
		if sati.box({width = sati.grow(), height = sati.fixed(30), padding = {left = 6},
		             color = hdr_bg, border = {width = {bottom = 1}, color = kde.kde_alpha(p.ink, 0.2)},
		             alignment = {y = .Center}}, ctx = ctx) {label("Folders", ctx)}
		if tree_branch("Workspace", g.folder == -1, &g.root_expanded, 0, ctx) {g.folder = -1; g.file = -1; g.tree_file = -1}
		if g.root_expanded {
			branch_col := kde.kde_alpha(p.ink, 0.25)
			for folder, i in FOLDERS {
				has_sib := i != len(FOLDERS) - 1
				if tree_branch(folder, g.folder == i && g.tree_file < 0, &g.folder_expanded[i], 20, ctx, has_sib) {
					g.folder = i; g.file = -1; g.tree_file = -1
				}
				if g.folder_expanded[i] {
					for j in i*3..<i*3+3 {
						if sati.box({width = sati.grow(), height = sati.fixed(26), layout_direction = .LeftToRight,
						             alignment = {y = .Center}}, ctx = ctx) {
							if sati.box({width = sati.fixed(58), height = sati.grow()}, ctx = ctx) {
								sati.draw_rect({49, 0, 1, j == i*3+2 ? 14 : 26}, branch_col, ctx = ctx)
								sati.draw_rect({49, 13, 9, 1}, branch_col, ctx = ctx)
								if has_sib {sati.draw_rect({29, 0, 1, 26}, branch_col, ctx = ctx)}
							}
							if item_row(FILE_NAMES[j], g.folder == i && g.tree_file == j, sati.ID(FILE_NAMES[j]), ctx, 4, .File) {
								g.folder = i
								g.file = -1
								g.tree_file = j
							}
						}
					}
				}
			}
		}
		sati.close_box(ctx)
	}
	vw_bounds, vw_known := sati.previous_bounds("views", ctx)
	vw_max := vw_known && vw_bounds.width > 240 ? vw_bounds.width - 140 : f32(590)
	split := sati.Splitter_Config{thickness = 1, color = p.outline, color_hovered = p.outline, color_pressed = p.outline,
	                              resize_target = "views-tree", skip_drag_followup = true}
	sati.splitter(&g.views_width, .Horizontal, 100, vw_max, split, "views-split", ctx)
	if surface(sati.grow(), sati.grow(), ctx) {
		sort_changed := false
		if sati.box({width = sati.grow(), height = sati.fixed(30), layout_direction = .LeftToRight}, "table-headers", ctx) {
			file_changed := table_header("File", 0, ctx)
			type_changed := table_header("Type", 1, ctx)
			sort_changed = file_changed || type_changed
		}
		order := &g.file_order
		rebuilt := !g.file_order_ready || g.folder != g.ordered_folder || g.tree_file != g.ordered_file
		if rebuilt {
			for &entry, j in order {entry = j}
			g.ordered_folder, g.ordered_file = g.folder, g.tree_file
			g.file_order_ready = true
		}
		if rebuilt || sort_changed {
			for i in 1..<len(order) {
				j := i
				for j > 0 {
					cmp := file_order(order[j-1], order[j])
					if (g.descending && cmp >= 0) || (!g.descending && cmp <= 0) {break}
					order[j-1], order[j] = order[j], order[j-1]
					j -= 1
				}
			}
		}
		names: [len(FILE_NAMES)]string
		row := 0
		for j in order {
			if g.folder >= 0 && j/3 != g.folder {continue}
			if g.tree_file >= 0 && g.tree_file != j {continue}
			file_table_row(j, row, ctx)
			names[row] = FILE_NAMES[j]
			row += 1
		}
		if g.trace_input && (rebuilt || sort_changed) {
			fmt.printf("table order=%s\n", strings.join(names[:row], ",", context.temp_allocator))
		}
		sati.close_box(ctx)
	}
}

set_dialog_result :: proc(value: string) {
	delete(g.dialog_result)
	g.dialog_result = strings.clone(value)
	g.has_dialog_result = true
	if g.trace_input {fmt.printf("dialog result=%s\n", value)}
}

draw_dialogs :: proc(ctx: ^sati.Context) {
	if !group_open("Open a dialog", sati.grow(), ctx) {return}
	defer sati.close_box(ctx)
	row_gap(ctx)
	if form_row("File dialog", 80, 34, ctx) {
		if button("Choose file…", "file-dialog", ctx, 114, .Open, disabled = g.file_dialog != 0) && g.file_dialog == 0 {
			g.file_dialog = sati.open_file_dialog({title = "Choose file"}, ctx)
		}
		sati.close_box(ctx)
	}
	row_gap(ctx)
	if form_row("Color dialog", 80, 34, ctx) {
		if button("Choose color…", "color-dialog", ctx, 124, .Color) {
			color_dialog_open(&g.color_dialog, g.style.palette.accent, false)
		}
		sati.close_box(ctx)
	}
	row_gap(ctx)
	if form_row("Font dialog", 80, 34, ctx) {
		if button("Choose font…", "font-dialog", ctx, 122, .Font) {font_dialog_open(&g.font_dialog, g.page_font_path)}
		sati.close_box(ctx)
	}
	row_gap(ctx)
	if form_row("Input dialog", 80, 34, ctx) {
		if button("Enter a title…", "input-dialog", ctx, 118, .Rename) {
			clear(&g.dialog_text)
			append(&g.dialog_text, "Untitled")
			g.input_dialog, g.title_focused = true, false
		}
		sati.close_box(ctx)
	}
	row_gap(ctx)
	if form_row("Message box", 80, 34, ctx) {
		if button("Ask a question…", "question", ctx, 136, .Question) {g.question = true}
		sati.close_box(ctx)
	}
	if g.file_dialog != 0 {
		result, done := sati.poll_file_dialog(g.file_dialog, ctx = ctx)
		if done {
			g.file_dialog = 0
			if len(result.paths) > 0 {set_dialog_result(result.paths[0])}
			sati.destroy_file_dialog_result(&result)
		}
	}
	row_gap(ctx)
	if sati.box({width = sati.grow(), height = sati.fit(min = 24), layout_direction = .LeftToRight,
	             alignment = {y = .Start}, padding = {left = 8, right = 8}, child_gap = 6}, ctx = ctx) {
		if sati.box({width = sati.fixed(80), height = sati.fixed(24), alignment = {x = .End, y = .Center}}, ctx = ctx) {
			search_label("Result", ctx)
		}
		value := g.dialog_result
		if !g.has_dialog_result {value = "No selection"}
		sati.selectable_text(value, {font = g.style.font, font_size = g.style.font_size, color = g.style.palette.ink,
		                            width = sati.grow(), height = sati.fit(), multiline = true, wrap_words = true}, "result", ctx)
	}
}

draw_title_dialog :: proc(ctx: ^sati.Context) {
	st := style_for(ctx)
	if sati.box({width = sati.grow(), height = sati.fixed(18), alignment = {y = .Center}}, "title-label", ctx) {
		label("Title", ctx)
	}
	field := kde.kde_field(&g.dialog_text, st, {}, "title", ctx)
	if !g.title_focused {
		if field.focused {
			g.title_focused = true
			kde.kde_select_field("title", len(g.dialog_text), ctx)
		} else {
			sati.set_focus("title", true, ctx)
			sati.request_frame(ctx)
		}
	}
	dbb := kde.kde_dialog_button_box_begin(st, "title-actions", ctx)
	if dbb.opened {
		if kde.kde_dialog_button_box_button(&dbb, "OK", true, icon_for(.Ok, ctx), "accept-title", ctx) || field.submitted {
			set_dialog_result(string(g.dialog_text[:]))
			g.input_dialog = false
		}
		if kde.kde_dialog_button_box_button(&dbb, "Cancel", false, icon_for(.Cancel, ctx), "cancel-title", ctx, is_cancel = true) {
			g.input_dialog = false
		}
		kde.kde_dialog_button_box_end(&dbb, ctx)
	}
}

draw_question_dialog :: proc(ctx: ^sati.Context) {
	st := style_for(ctx)
	if sati.box({width = sati.grow(), height = sati.fixed(64), layout_direction = .LeftToRight,
	             alignment = {y = .Center}, child_gap = 19}, "question-content", ctx) {
		kde.kde_icon(icon_for(.Question_Large, ctx), 64, ctx)
		sati.selectable_text("Keep a copy of the draft?", {font = st.font, font_size = st.font_size, color = st.palette.ink,
		                                                   width = sati.grow(), height = sati.fit()}, "question-label", ctx)
	}
	yes_key := sati.shortcut_pressed(.Y, {}, ctx)
	no_key := sati.shortcut_pressed(.N, {}, ctx)
	dbb := kde.kde_dialog_button_box_begin(st, "question-actions", ctx)
	if dbb.opened {
		if kde.kde_dialog_button_box_button(&dbb, "Yes", true, icon_for(.Ok, ctx), "yes", ctx) || yes_key {
			g.question = false; set_dialog_result("Draft kept")
		}
		if kde.kde_dialog_button_box_button(&dbb, "No", false, icon_for(.Cancel, ctx), "no", ctx, is_cancel = true) || no_key {
			g.question = false; set_dialog_result("Draft discarded")
		}
		kde.kde_dialog_button_box_end(&dbb, ctx)
	}
}

draw_layouts :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	trace_geometry(.Tabs, "layout-tabs", ctx)
	for &tab in g.tabs {
		tab.overlay_color = nil
		if tab.key != g.selected_tab && search_tab(tab.key, string(g.search_applied[:])) {tab.overlay_color = search_highlight_ink()}
	}
	changed, moved, _ := kde.kde_tabs(g.tabs[:], &g.selected_tab, g.style, {movable = true, drag_distance = 10, handle_ctrl_tab = true}, "layout-tabs", ctx)
	if g.trace_input && (changed || moved) {
		fmt.printf("tabs selected=%d order=%d,%d,%d moved=%v\n", g.selected_tab, g.tabs[0].key, g.tabs[1].key, g.tabs[2].key, moved)
	}
	// Breeze PE_FrameTabWidget content pane around active tab page.
	if !sati.open_box({width = sati.grow(), height = sati.grow(), color = p.group, padding = sati.insets(3),
	                   corner_radius = {bottom_left = 5, bottom_right = 5, top_right = 5},
	                   border = {width = sati.insets(1), color = p.outline}}, "tab-pane", ctx) {return}
	defer sati.close_box(ctx)
	switch g.selected_tab {
	case 1:
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "splitter-page", ctx) {
			layout_sections(ctx)
			kde.kde_splitter(&g.split_width, .Horizontal, 80, 470, g.style, {thickness = 1, resize_target = "sections-frame", skip_drag_followup = true}, "split", ctx)
			if surface(sati.grow(), sati.grow(), ctx) {
				if sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(8), child_gap = 8,
				             layout_direction = .TopToBottom, clip = {vertical = true}, scroll = {vertical = true}}, "section-browser", ctx) {
					headings := [?]string{"Getting started", "Keyboard shortcuts", "Exporting"}
					sati.selectable_text(headings[g.section], {font = g.style.bold_font, font_size = 20, color = p.ink,
					                                           width = sati.grow(), height = sati.fit()}, "sec-heading", ctx)
					notes := [?]string{"Choose a section in the list. Drag the divider to resize the panes.",
					                "Use the arrow keys to move through the list.",
					                "Choose a location and a name for the exported file."}
					sati.selectable_text(notes[g.section], {font = g.style.font, font_size = g.style.font_size, color = p.ink,
					                                        width = sati.grow(), height = sati.fit(), multiline = true, wrap_words = true}, "sec-body", ctx)
				}
				sati.close_box(ctx)
			}
		}
	case 2:
		draw_toolbox(ctx)
	case 3:
		scroll_layout(ctx)
	}
}

layout_sections :: proc(ctx: ^sati.Context) {
	titles := [3]string{"Getting started", "Keyboard shortcuts", "Exporting"}
	p := g.style.palette
	if !sati.open_box({width = sati.fixed(g.split_width), height = sati.grow(), color = p.view,
	                   padding = sati.insets(1), border = {width = sati.insets(1), color = p.outline}}, "sections-frame", ctx) {return}
	defer sati.close_box(ctx)
	cfg := sati.DEFAULT_VIRTUAL_LIST
	cfg.width, cfg.height = sati.grow(), sati.grow()
	cfg.row_height = 24
	cfg.color, cfg.color_row_even, cfg.color_row_odd = p.view, p.view, p.view
	cfg.color_row_selected, cfg.color_row_hovered = p.selection, p.window
	cfg.corner_radius = sati.corners(0)
	cfg.border = {}
	cfg.row_padding, cfg.has_row_padding = {left = 5}, true
	scope: sati.Virtual_List_Scope
	result := sati.virtual_list(&scope, len(titles), &g.section, cfg, "sections", ctx)
	for row in result.first..<result.last {
		if sati.list_row(&scope, row) {label(titles[row], ctx)}
	}
	if g.trace_input && result.changed {fmt.printf("layout section=%d\n", g.section)}
}

draw_toolbox :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	if !sati.open_box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom},
	                   "toolbox-page", ctx) {return}
	defer sati.close_box(ctx)
	tb_items := [3]kde.KDE_Toolbox_Item{
		{title = "General", overlay_color = search_highlight("General")},
		{title = "Appearance", overlay_color = search_highlight("Appearance")},
		{title = "Advanced", overlay_color = search_highlight("Advanced")},
	}
	for item, i in tb_items {
		kde.kde_toolbox_header(tb_items[:], &g.toolbox, i, g.style, sati.id("toolbox-tab", u64(i)), ctx)
		if g.toolbox == i {
			title := item.title
			if sati.box({width = sati.grow(), height = sati.grow(), padding = {top = 8,left = 6,right = 6},
			             color = p.window}, ctx = ctx) {
				if form_row("Name", 38, 32, ctx) {
					kde.kde_field(&g.toolbox_names[i], g.style, {}, sati.ID(title), ctx)
					sati.close_box(ctx)
				}
			}
		}
	}
}

scroll_checks: [24]kde.KDE_Check_State

scroll_layout :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	if !sati.open_box({width = sati.grow(), height = sati.grow(), color = p.view, padding = sati.insets(1),
	                   border = {width = sati.insets(1), color = p.outline}}, "scroll-frame", ctx) {return}
	defer sati.close_box(ctx)
	cfg := sati.DEFAULT_SCROLL_PANE
	cfg.padding = sati.insets(8)
	cfg.child_gap = 6
	cfg.color = p.view
	if sati.scroll_pane(cfg, "scroll-demo", ctx) {
		for &checked, i in scroll_checks {
			value := fmt.tprintf("Item %d", i+1)
			if kde.kde_check(value, &checked, g.style, id = sati.ID(value), ctx = ctx, overlay_color = search_highlight(value)) && g.trace_input {
				fmt.printf("scroll item=%d checked=%v\n", i+1, checked == .On)
			}
		}
	}
}

draw_kde :: proc(ctx: ^sati.Context) {
	if !sati.open_box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 6}, "kde-page", ctx) {return}
	defer sati.close_box(ctx)
	kde.kde_message_widget(&g.banner, "The draft has unsaved changes.", .Warning, g.style,
	                        g.icons[.Warning], g.icons[.Close], "warning", ctx)
	if !sati.open_box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 6}, "kde-columns", ctx) {return}
	if sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 6}, "kde-controls", ctx) {
		draw_kde_controls(ctx)
	}
	draw_editable_list(ctx)
	sati.close_box(ctx)
}

draw_kde_controls :: proc(ctx: ^sati.Context) {
	if group_open("KDE inputs", sati.grow(), ctx) {
		row_gap(ctx)
		if form_row("Color button", 101, 31, ctx) {
			if kde.kde_color_button(g.kde_color, g.style, "swatch", ctx) {
				color_dialog_open(&g.color_dialog, g.kde_color, true)
			}
			sati.close_box(ctx)
		}
		row_gap(ctx)
		if form_row("Date combo box", 101, 32, ctx) {
			if kde.kde_date_combo(&g.kde_date, &g.kde_date_text, &g.kde_date_popup, g.style, "date-combo", ctx) && g.trace_input {
				fmt.printf("date combo=%s\n", string(g.kde_date_text[:]))
			}
			sati.close_box(ctx)
		}
		row_gap(ctx)
		if form_row("Password field", 101, 32, ctx) {
			kde.kde_password_field(&g.password, g.style, "password", ctx, reveal_mode = .Always)
			sati.close_box(ctx)
		}
		row_gap(ctx)
		if form_row("Rating", 101, 22, ctx) {
			if sati.box({width = sati.grow(), alignment = {x = .Center}}, ctx = ctx) {
				kde.kde_rating(&g.rating, 5, 22, {g.icons[.Rating], g.icons[.Unrated], g.icons[.Rating_Preview]}, "rating", ctx)
			}
			sati.close_box(ctx)
		}
		if sati.box({height = sati.fixed(8)}, ctx = ctx) {}
		sati.close_box(ctx)
	}
	if group_open("KDE indicators", sati.grow(), ctx) {
		row_gap(ctx)
		if form_row("Capacity bar", 141, 18, ctx) {
			kde.kde_progress(.63, g.style, "capacity", ctx, "63 GB of 100 GB", height = 18)
			sati.close_box(ctx)
		}
		row_gap(ctx)
		if form_row("Busy indicator and LED", 141, 22, ctx) {
			now := sati.get_frame_time(ctx)
			if kde.kde_check("Running", &g.running, g.style, id = "running", ctx = ctx, overlay_color = search_highlight("Running")) {
				g.busy_started = now
				if g.trace_input {fmt.printf("indicator running=%v\n", g.running == .On)}
			}
			if g.running == .On {
				frame := max(0, int((now-g.busy_started)*30))%len(g.busy)
				kde.kde_icon(g.busy[frame], 16, ctx)
				sati.schedule_frame_in(1.0/30, ctx)
			}
			kde.kde_icon(g.icons[g.running == .On ? .Led_On : .Led_Off], 16, ctx)
			sati.close_box(ctx)
		}
		row_gap(ctx)
		if form_row("Inline message", 141, 34, ctx) {
			if kde.kde_button("Show message", g.style, {width = sati.grow(), overlay_color = search_highlight("Show message")}, "show-message", ctx) {g.banner = true}
			sati.close_box(ctx)
		}
		if sati.box({height = sati.fixed(8)}, ctx = ctx) {}
		sati.close_box(ctx)
	}
}

draw_editable_list :: proc(ctx: ^sati.Context) {
	if !sati.open_box({width = sati.grow(), padding = {left = 6, right = 6},
	                   layout_direction = .TopToBottom, child_gap = 6}, "editable-list", ctx) {return}
	defer sati.close_box(ctx)
	if !kde.kde_collapsible_group_box_open("Editable list", &g.items_open, g.style, "editable-collapsible", ctx) {return}
	defer kde.kde_collapsible_group_box_close(ctx)
	edit_id := sati.child_id(sati.get_element_id({}, ctx), "entry", ctx = ctx)
	edit := kde.kde_field(&g.item_text, g.style, {}, edit_id, ctx)
	if edit.changed && g.item_selection >= 0 {
		row := g.item_selection
		entered := string(g.item_text[:])
		if g.items[row] != entered {
			if updated, err := strings.clone(entered); err == nil {
				delete(g.items[row])
				g.items[row] = updated
				if g.trace_input {fmt.printf("items renamed=%s row=%d\n", updated, row)}
			}
		}
	}
	if !sati.open_box({width = sati.grow(), height = sati.fixed(192), layout_direction = .LeftToRight, child_gap = 6}, "list-body", ctx) {return}
	defer sati.close_box(ctx)
	p := g.style.palette
	if sati.box({width = sati.grow(), height = sati.grow(), color = p.view, padding = sati.insets(2),
	             layout_direction = .TopToBottom, child_gap = 1, clip = {vertical = true}, scroll = {vertical = true},
	             border = {width = sati.insets(1), color = p.outline}}, "items-scroll", ctx) {
		for value, i in g.items {
			if item_row(value, g.item_selection == i, sati.ID(sati.id("entry", u64(i))), ctx, 8, height = 24) {
				g.item_selection = i
				clear(&g.item_text)
				append(&g.item_text, value)
			}
		}
	}
	if sati.box({width = sati.fixed(108), layout_direction = .TopToBottom, child_gap = 6}, "list-actions", ctx) {
		index := g.item_selection
		selected := index >= 0 && index < len(g.items)
		entered := string(g.item_text[:])
		can_add := len(entered) > 0
		if button("&Add", "add", ctx, 108, .Add, !can_add) || (edit.submitted && can_add) {
			if !selected {
				duplicate := false
				for item in g.items {duplicate = duplicate || item == entered}
				if !duplicate {
					if added, err := strings.clone(entered); err == nil {
						inject_at(&g.items, 0, added)
						if g.trace_input {fmt.printf("items added=%s\n", added)}
					}
				}
			}
			clear(&g.item_text)
			g.item_selection = -1
			sati.set_focus(edit_id, ctx = ctx)
			return
		}
		if button("&Remove", "remove", ctx, 108, .Remove, !selected) && selected {
			if g.trace_input {fmt.printf("items removed=%s\n", g.items[index])}
			delete(g.items[index])
			ordered_remove(&g.items, index)
			g.item_selection = -1
			clear(&g.item_text)
			sati.set_focus(edit_id, ctx = ctx)
			return
		}
		if button("Move &Up", "up", ctx, 108, .Up, !selected || index == 0) && index > 0 {
			g.items[index-1], g.items[index] = g.items[index], g.items[index-1]
			g.item_selection -= 1
			return
		}
		if button("Move &Down", "down", ctx, 108, .Down, !selected || index + 1 >= len(g.items)) && selected && index + 1 < len(g.items) {
			g.items[index+1], g.items[index] = g.items[index], g.items[index+1]
			g.item_selection += 1
			if g.trace_input {fmt.printf("items moved=%s row=%d\n", g.items[g.item_selection], g.item_selection)}
		}
	}
}
