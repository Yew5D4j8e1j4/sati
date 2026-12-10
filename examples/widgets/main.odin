package main

import "core:fmt"
import "core:os"
import "core:slice"
import sati "../../src"

Page :: enum {Controls, Text, Collections, Overlays}
page_names := [?]string{"Controls", "Text", "Collections", "Overlays"}
choices := [?]string{"System", "Light", "Dark"}

Demo :: struct {
	page, button_presses, radio, drops: int,
	checked, enabled, expanded: bool,
	level, split: f32,
	name, notes, query, rich_buffer, picker_query: [dynamic]u8,
	rich: sati.Rich_Text,
	number: f64,
	number_edit: sati.Number_Input_State,
	list_selection, table_selection, tree_selection: int,
	sort_column: int,
	sort_descending: bool,
	table_order: [6]int,
	column_widths: [2]f32,
	tree_expanded: [5]bool,
	popover_open, modal_open, picker_open: bool,
	dropdown_choice, modal_choice, picker_choice: int,
	menu_action, toast_action: string,
	toasts: sati.Toast_Queue,
}

demo := Demo{
	checked = true, enabled = true, expanded = true,
	level = 42, split = 160, number = 12,
	list_selection = -1, table_selection = -1, tree_selection = -1,
	sort_column = -1, table_order = {0, 1, 2, 3, 4, 5},
	tree_expanded = {true, false, false, true, false},
	picker_choice = -1,
}

main :: proc() {
	append(&demo.name, "Sample text")
	append(&demo.notes, "Edit this note.\nTry selection, undo, or your input method.")
	append(&demo.rich_buffer, "Select words in this paragraph and use the formatting buttons.")
	_ = sati.rich_text_assign(&demo.rich, {{0, 12, .Bold}})
	defer {
		delete(demo.name)
		delete(demo.notes)
		delete(demo.query)
		delete(demo.rich_buffer)
		delete(demo.picker_query)
		delete(demo.number_edit.draft)
		delete(demo.toasts.items)
		sati.rich_text_destroy(&demo.rich)
	}

	window := sati.DEFAULT_WINDOW
	window.window_flags -= {.TRANSPARENT}
	window.fps = sati.Frame_Mode.OnDemand
	if err := sati.init("Sati Widget Gallery", 960, 760, window, draw); err != .None {
		fmt.eprintln("Could not open the widget gallery:", err)
		os.exit(1)
	}
	if !sati.run() {os.exit(1)}
}

draw :: proc(ctx: ^sati.Context) {
	palette := sati.get_palette(ctx)
	if sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(18),
		layout_direction = .TopToBottom, child_gap = 14, color = palette.color_background}, "gallery", ctx) {
		sati.text("Sati Widget Gallery", {font_size = 24, color = palette.color_text_bright}, ctx)
		_ = sati.tabs(&demo.page, page_names[:], id = "pages", ctx = ctx)

		pane := sati.DEFAULT_SCROLL_PANE
		pane.layout_direction = .TopToBottom
		pane.child_gap = 12
		pane.padding.right = 8
		if sati.scroll_pane(pane, sati.id("page", u64(demo.page)), ctx) {
			switch Page(demo.page) {
			case .Controls: draw_controls(ctx)
			case .Text: draw_text_fields(ctx)
			case .Collections: draw_collections(ctx)
			case .Overlays: draw_overlays(ctx)
			}
		}
	}
	if toast := sati.toast_stack(&demo.toasts, ctx = ctx); toast.action_id != 0 {
		demo.toast_action = "Toast action clicked."
		_ = sati.toast_dismiss(&demo.toasts, toast.action_id)
		sati.request_frame(ctx)
	}
}

section :: proc(title: string, ctx: ^sati.Context) {
	sati.text(title, {font_size = 17, color = sati.get_palette(ctx).color_text_bright}, ctx)
}

draw_controls :: proc(ctx: ^sati.Context) {
	section("Buttons and switches", ctx)
	if sati.box({layout_direction = .LeftToRight, alignment = {y = .Center}, child_gap = 10}, "buttons", ctx) {
		if sati.button("Count clicks", id = "count", ctx = ctx) {demo.button_presses += 1}
		sati.badge(fmt.tprintf("%d clicks", demo.button_presses), id = "count_badge", ctx = ctx)
		if button := sati.button_content(id = "reset", ctx = ctx); button.opened {
			sati.text("Reset count", {font_size = 12, color = button.ink}, ctx)
			if button.response.activated {demo.button_presses = 0; sati.request_frame(ctx)}
		}
	}
	_ = sati.checkbox("Show activity spinner", &demo.checked, id = "checkbox", ctx = ctx)
	_ = sati.toggle("Enable the level slider", &demo.enabled, id = "toggle", ctx = ctx)

	section("Sliders and progress", ctx)
	slider := sati.DEFAULT_SLIDER
	slider.width = sati.fixed(250)
	slider.disabled = !demo.enabled
	_ = sati.slider(&demo.level, 0, 100, 1, slider, "level", ctx)
	if sati.box({layout_direction = .LeftToRight, alignment = {y = .Center}, child_gap = 12}, "progress", ctx) {
		sati.progress(demo.level / 100, id = "bar", ctx = ctx)
		sati.progress_circle(demo.level / 100, id = "ring", ctx = ctx)
		sati.text(fmt.tprintf("%.0f%%", demo.level), {}, ctx)
		if demo.checked {sati.spinner(id = "activity", ctx = ctx)}
	}

	section("Disclosure and radio buttons", ctx)
	if sati.disclosure("Theme preference", &demo.expanded, id = "disclosure", ctx = ctx) {
		if sati.radio_group(&demo.radio, choices[:], id = "theme", ctx = ctx) {
			switch demo.radio {
			case 0: sati.set_theme(sati.Theme_Mode.System, ctx = ctx)
			case 1: sati.set_theme(sati.Theme_Mode.Light, ctx = ctx)
			case 2: sati.set_theme(sati.Theme_Mode.Dark, ctx = ctx)
			}
		}
	}
	section("Splitter", ctx)
	if sati.box({width = sati.grow(), height = sati.fixed(72), child_gap = 8,
		layout_direction = .LeftToRight, alignment = {y = .Center}}, "split_view", ctx) {
		palette := sati.get_palette(ctx)
		if sati.box({width = sati.fixed(demo.split), height = sati.grow(),
			alignment = {x = .Center, y = .Center}, color = palette.color_surface}, "left", ctx) {
			sati.text("Drag the divider", {}, ctx)
		}
		divider := sati.DEFAULT_SPLITTER
		divider.thickness = 10
		divider.resize_target = "left"
		_ = sati.splitter(&demo.split, .Horizontal, 110, 330, divider, "divider", ctx)
		if sati.box({width = sati.grow(), height = sati.grow(),
			alignment = {x = .Center, y = .Center}, color = palette.color_recessed}, "right", ctx) {
			sati.text("Second pane", {}, ctx)
		}
	}
}

draw_text_fields :: proc(ctx: ^sati.Context) {
	section("Text, search, and numbers", ctx)
	_ = sati.text_input(&demo.name, id = "name", ctx = ctx)
	_ = sati.search_input(&demo.query, id = "search", ctx = ctx)
	number := sati.DEFAULT_NUMBER_INPUT
	number.min_value = 0
	number.max_value = 100
	number.show_steppers = true
	_ = sati.number_input(&demo.number, &demo.number_edit, number, "number", ctx)
	_ = sati.selectable_text("This sentence is read-only, but you can select and copy it.", id = "selectable", ctx = ctx)

	section("Multiline and rich text", ctx)
	editor := sati.DEFAULT_TEXT_INPUT
	editor.width = sati.grow()
	editor.height = sati.fixed(80)
	editor.multiline = true
	_ = sati.text_input(&demo.notes, editor, "notes", ctx)
	editor.rich = &demo.rich
	_ = sati.text_input(&demo.rich_buffer, editor, "rich", ctx)
	rich_id := sati.get_element_id("rich", ctx)
	if sati.box({layout_direction = .LeftToRight, child_gap = 8}, "formatting", ctx) {
		toolbar := sati.DEFAULT_BUTTON
		toolbar.keep_focus = true
		if sati.button("Bold", toolbar, "bold", ctx) {
			_ = sati.rich_text_toggle(&demo.rich, .Bold, rich_id, ctx)
		}
		if sati.button("Italic", toolbar, "italic", ctx) {
			_ = sati.rich_text_toggle(&demo.rich, .Italic, rich_id, ctx)
		}
	}
	sati.text("Read-only preview", {}, ctx)
	sati.rich_text_view(string(demo.rich_buffer[:]), &demo.rich, editor, "preview", ctx)
}

table_names := [?]string{"Willow", "Cedar", "Ash", "Pine", "Birch", "Maple"}
table_counts := [?]int{14, 8, 21, 3, 12, 5}
columns := [?]sati.Table_Column{
	{title = "Species", width = 230, sortable = true, resizable = true},
	{title = "Count", width = 130, sortable = true, resizable = true},
}
tree_labels := [?]string{"Documents", "Notes", "Drafts", "Pictures", "Portraits"}
tree_nodes := [?]sati.Tree_Node{
	{parent = -1, has_children = true}, {parent = 0}, {parent = 0},
	{parent = -1, has_children = true}, {parent = 3},
}

draw_collections :: proc(ctx: ^sati.Context) {
	section("Virtual list", ctx)
	list_cfg := sati.DEFAULT_VIRTUAL_LIST
	list_cfg.height = sati.fixed(145)
	list: sati.Virtual_List_Scope
	{
		result := sati.virtual_list(&list, 1000, &demo.list_selection, list_cfg, "items", ctx)
		for row in result.first ..< result.last {
			ink: sati.RGBA
			if sati.list_row(&list, row, &ink) {
				sati.text(fmt.tprintf("Item %d", row + 1), {color = ink}, ctx)
			}
		}
	}

	section("Sortable, resizable table", ctx)
	table_cfg := sati.DEFAULT_TABLE
	table_cfg.height = sati.fixed(175)
	table_cfg.columns = columns[:]
	table_cfg.column_widths = demo.column_widths[:]
	table_cfg.source_rows = demo.table_order[:]
	table: sati.Table_Scope
	sort_changed := false
	{
		result := sati.table(&table, len(demo.table_order), &demo.table_selection,
			&demo.sort_column, &demo.sort_descending, table_cfg, "inventory", ctx)
		sort_changed = result.sort_changed
		for row in result.first ..< result.last {
			ink: sati.RGBA
			if sati.table_row(&table, row, &ink) {
				source := sati.table_source_row(&table, row)
				if sati.table_cell(&table, 0) {sati.text(table_names[source], {color = ink}, ctx)}
				if sati.table_cell(&table, 1) {sati.text(fmt.tprintf("%d", table_counts[source]), {color = ink}, ctx)}
			}
		}
	}
	if sort_changed {
		slice.sort_by(demo.table_order[:], proc(a, b: int) -> bool {
			left, right := a, b
			if demo.sort_descending {left, right = right, left}
			return demo.sort_column == 0 ? table_names[left] < table_names[right] : table_counts[left] < table_counts[right]
		})
		sati.request_frame(ctx)
	}

	section("Tree", ctx)
	tree_cfg := sati.DEFAULT_TREE
	tree_cfg.height = sati.fixed(140)
	tree: sati.Tree_Scope
	{
		result := sati.tree(&tree, tree_nodes[:], demo.tree_expanded[:], &demo.tree_selection, tree_cfg, "folders", ctx)
		for row in result.first ..< result.last {
			ink: sati.RGBA
			if sati.tree_row(&tree, row, &ink) {
				sati.text(tree_labels[sati.tree_node_index(&tree, row)], {color = ink}, ctx)
			}
		}
	}

	section("Two-axis scroll pane", ctx)
	sati.text("Drag either scrollbar, or use Shift+wheel to scroll sideways.", {}, ctx)
	pane := sati.DEFAULT_SCROLL_PANE
	pane.width = sati.fixed(400)
	pane.height = sati.fixed(125)
	pane.scroll = {horizontal = true, vertical = true, handoff = true}
	pane.layout_direction = .TopToBottom
	if sati.scroll_pane(pane, "sheet", ctx) {
		palette := sati.get_palette(ctx)
		for row in 0 ..< 10 {
			if sati.box({width = sati.fixed(720), height = sati.fixed(28), padding = sati.insets(4),
				layout_direction = .LeftToRight, alignment = {x = .Space_Between},
				color = row % 2 == 0 ? palette.color_surface : palette.color_recessed}, sati.id("sheet_row", u64(row)), ctx) {
				sati.text(fmt.tprintf("Row %d", row + 1), {}, ctx)
				sati.text("Right edge", {}, ctx)
			}
		}
	}

	section("Standalone scrollbar", ctx)
	if sati.box({width = sati.fixed(400), height = sati.fixed(100), layout_direction = .LeftToRight}, "log", ctx) {
		if sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(8),
			layout_direction = .TopToBottom, child_gap = 6, scroll = {vertical = true}}, "log_entries", ctx) {
			for entry in 1 ..= 12 {
				sati.text(fmt.tprintf("Log entry %d", entry), {}, ctx)
			}
		}
		_ = sati.scrollbar("log_entries", id = "log_scrollbar", ctx = ctx)
	}
}

picker_options := [?]sati.Picker_Option{
	{key = 1, label = "Cedar", detail = "Evergreen"},
	{key = 2, label = "Birch", detail = "Deciduous"},
	{key = 3, label = "Maple", detail = "Deciduous"},
	{key = 4, label = "Unavailable species", disabled = true},
}
menu_items := [?]sati.Menu_Item{
	{label = "Rename"},
	{label = "Duplicate"},
	{separator = true},
	{label = "Delete", disabled = true},
}

draw_overlays :: proc(ctx: ^sati.Context) {
	section("Menus and pickers", ctx)
	_ = sati.dropdown(&demo.dropdown_choice, choices[:], id = "dropdown", ctx = ctx)
	if sati.button("Search species", id = "picker_trigger", ctx = ctx) {
		demo.picker_open = !demo.picker_open
		sati.request_frame(ctx)
	}
	if chosen := sati.searchable_picker(&demo.picker_open, &demo.picker_query, "picker_trigger", picker_options[:],
		current = demo.picker_choice, id = "picker", ctx = ctx); chosen >= 0 {
		demo.picker_choice = chosen
	}
	if demo.picker_choice >= 0 {sati.text(picker_options[demo.picker_choice].label, {}, ctx)}
	_ = sati.button("Right-click for a menu", id = "menu_trigger", ctx = ctx)
	if item, clicked := sati.context_menu("menu_trigger", menu_items[:], id = "menu", ctx = ctx); clicked {
		demo.menu_action = menu_items[item].label
	}
	if demo.menu_action != "" {sati.text(demo.menu_action, {}, ctx)}

	section("Popovers, modals, and notifications", ctx)
	if sati.button("Open popover", id = "popover_trigger", ctx = ctx) {demo.popover_open = true}
	if demo.popover_open {
		if panel := sati.popover(&demo.popover_open, "popover_trigger", id = "popover", ctx = ctx); panel.opened {
			sati.text("This panel is anchored to its button.", {}, ctx)
			if sati.button("Close popover", ctx = ctx) {demo.popover_open = false; sati.request_frame(ctx)}
		}
	}
	if sati.button("Open modal", id = "modal_trigger", ctx = ctx) {demo.modal_open = true}
	if demo.modal_open {
		if dialog := sati.modal(&demo.modal_open, id = "dialog", ctx = ctx); dialog.opened {
			section("Modal", ctx)
			_ = sati.dropdown(&demo.modal_choice, choices[:], id = "modal_dropdown", ctx = ctx)
			if sati.button("Close dialog", ctx = ctx) {demo.modal_open = false; sati.request_frame(ctx)}
		}
	}
	if sati.button("Show toast", id = "toast_trigger", ctx = ctx) {
		_ = sati.toast_push(&demo.toasts, "Settings saved.", "Undo", ctx = ctx)
	}
	if demo.toast_action != "" {sati.text(demo.toast_action, {}, ctx)}
	_ = sati.button("Hover for a tooltip", id = "tip_trigger", ctx = ctx)
	sati.tooltip("tip_trigger", "Tooltips appear after a short delay.", ctx = ctx)
	if sati.box({width = sati.fixed(170), clip = {horizontal = true}}, "narrow_label", ctx) {
		_ = sati.truncated_text("Quarterly inventory report — December 2026", ctx = ctx)
	}

	section("Drag and drop", ctx)
	palette := sati.get_palette(ctx)
	if sati.box({layout_direction = .LeftToRight, child_gap = 10}, "drag_and_drop", ctx) {
		surface := sati.Box_Config{width = sati.fixed(140), height = sati.fixed(54),
			color = palette.color_surface, alignment = {x = .Center, y = .Center}}
		if sati.box(surface, "source", ctx) {
			_ = sati.interact(config = {pointer_only = true}, ctx = ctx)
			drag := sati.drag_source(1, transmute([]u8)string("sample"), ctx = ctx)
			sati.text(drag.dragging ? "Dragging…" : "Drag sample", {}, ctx)
		}
		if sati.box(surface, "target", ctx) {
			drop := sati.drop_target(1, ctx = ctx)
			if drop.dropped {demo.drops += 1}
			sati.text(drop.hovered ? "Release to drop" : fmt.tprintf("Drops: %d", demo.drops), {}, ctx)
		}
	}
}
