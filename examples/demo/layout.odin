
package main

import sati "../../src"
import SDL "../../vendor/sdl3"
import "core:fmt"
import "core:slice"

window_opacity: f32  = 0.85
stepped_value:  f32  = 50
dark_theme          := true
show_scroll_bar     := true
show_popover        := false
show_modal          := false
active_tab:         int
counter:            int
text_single:        [dynamic]u8
text_multi:         [dynamic]u8
submitted_text:     [dynamic]u8
demo_table_order:   [dynamic]int
demo_table_selected := -1
demo_sort_col:      int
demo_sort_desc:     bool
demo_col_widths     := [4]f32{70, 0, 120, 90}
demo_tree_selected  := 0
demo_tree_expanded  := [?]bool{true, true, false, true, false, false, false, false, false, false}
demo_search:        [dynamic]u8
demo_number_val: f64 = 42.5
demo_number_state:  sati.Number_Input_State
demo_dropdown_idx   := 1
demo_radio_idx      := 0
demo_disclosure     := true
demo_split_w:    f32 = 240.0
demo_dropped_item:  [dynamic]u8
demo_ext_drop:      [dynamic]u8
demo_menu_action:   string = "(none)"
demo_text_ready     := false

DEMO_TABLE_COUNT :: 10_000

DEMO_CATEGORIES := []string{"UI", "Layout", "Paint", "Text", "GPU", "Input"}

DEMO_TREE_NODES := []sati.Tree_Node{
	{parent = -1, has_children = true},  // 0: src/
	{parent = 0,  has_children = true},  // 1: layout/
	{parent = 1,  has_children = false}, // 2: layout.odin
	{parent = 1,  has_children = false}, // 3: layout_test.odin
	{parent = 0,  has_children = false}, // 4: widgets_collections.odin
	{parent = 0,  has_children = false}, // 5: text_edit.odin
	{parent = 0,  has_children = false}, // 6: widgets.odin
	{parent = -1, has_children = true},  // 7: shaders/
	{parent = 7,  has_children = false}, // 8: quad.frag
	{parent = -1, has_children = false}, // 9: build.nu
}

DEMO_TREE_NAMES := [?]string{
	"src/",
	"layout/",
	"layout.odin",
	"layout_test.odin",
	"widgets_collections.odin",
	"text_edit.odin",
	"widgets.odin",
	"shaders/",
	"quad.frag",
	"build.nu",
}

demo_row_value :: proc(src: int) -> int {
	return (src * 37 + 13) % 1000
}

demo_row_category :: proc(src: int) -> string {
	return DEMO_CATEGORIES[src % len(DEMO_CATEGORIES)]
}

demo_sort_table :: proc() {
	Sort_State :: struct {col: int, desc: bool}
	s := Sort_State{col = demo_sort_col, desc = demo_sort_desc}
	slice.sort_by_with_data(demo_table_order[:], proc(a, b: int, data: rawptr) -> bool {
		st := cast(^Sort_State)data
		less := false
		switch st.col {
		case 0: less = a < b
		case 1: less = a < b
		case 2:
			ca := demo_row_category(a)
			cb := demo_row_category(b)
			less = ca == cb ? (a < b) : (ca < cb)
		case 3:
			va := demo_row_value(a)
			vb := demo_row_value(b)
			less = va == vb ? (a < b) : (va < vb)
		}
		return st.desc ? !less : less
	}, &s)
}

demo_init_text :: proc() {
	if demo_text_ready {return}
	demo_text_ready = true
	text_single.allocator = context.allocator
	text_multi.allocator  = context.allocator
	submitted_text.allocator = context.allocator
	demo_table_order.allocator = context.allocator
	demo_search.allocator = context.allocator
	demo_number_state.draft.allocator = context.allocator
	demo_dropped_item.allocator = context.allocator
	demo_ext_drop.allocator = context.allocator
	append(&text_single, ..transmute([]u8)string("Sati Phoenix"))
	append(&text_multi, ..transmute([]u8)string("Line one\nLine two"))
	resize(&demo_table_order, DEMO_TABLE_COUNT)
	for i in 0 ..< DEMO_TABLE_COUNT {demo_table_order[i] = i}
}

demo_deinit :: proc() {
	delete(text_single)
	delete(text_multi)
	delete(submitted_text)
	delete(demo_table_order)
	delete(demo_search)
	delete(demo_number_state.draft)
	delete(demo_dropped_item)
	delete(demo_ext_drop)
	text_single      = nil
	text_multi       = nil
	submitted_text   = nil
	demo_table_order = nil
	demo_search      = nil
	demo_number_state.draft = nil
	demo_dropped_item = nil
	demo_ext_drop    = nil
	demo_text_ready  = false
}

demo_content_padding :: proc(ctx: ^sati.Context) -> sati.Insets {
	padding := sati.insets(20)
	when ODIN_PLATFORM_SUBTARGET == .Android {
		window := SDL.GetWindowFromID(sati.get_window_id(ctx))
		size, ok := sati.get_window_size(ctx)
		safe: SDL.Rect
		if ok && window != nil && SDL.GetWindowSafeArea(window, &safe) {
			scale := SDL.GetDisplayContentScale(SDL.GetDisplayForWindow(window))
			if !(scale > 0) {scale = 1}
			padding.left += f32(max(0, safe.x)) / scale
			padding.top += f32(max(0, safe.y)) / scale
			padding.right += f32(max(0, size.x - safe.x - safe.w)) / scale
			padding.bottom += f32(max(0, size.y - safe.y - safe.h)) / scale
		}
	}
	return padding
}

render_frame :: proc(ctx: ^sati.Context) {
	demo_init_text()
	if sati.shortcut_pressed(.R, {.Ctrl}, ctx) {
		counter = 0
	}
	palette := sati.get_palette(ctx)
	bg := palette.color_background
	when ODIN_PLATFORM_SUBTARGET != .Android {
		bg.a = window_opacity
	}

	{
		sati.box({
			width            = sati.grow(),
			height           = sati.grow(),
			padding          = demo_content_padding(ctx),
			child_gap        = 12,
			layout_direction = .TopToBottom,
			color            = bg,
		}, "root", ctx)

		{
			sati.box({
				width            = sati.grow(),
				layout_direction = .LeftToRight,
				child_gap        = 12,
				alignment        = {x = .Space_Between, y = .Center},
			}, "header", ctx)
			sati.text(
				"Sati Phoenix Milestone 7 — Drag-and-drop, input wrappers, splitter, dropdown, context menu, and composed primitives.",
				{font_size = 15, wrap_mode = .Words, color = palette.color_text},
				ctx,
			)
			{
				smooth := sati.animate_f32("gauge", stepped_value / 100, 60, ctx)
				sati.progress_circle(smooth, id = "gauge_ring", ctx = ctx)
			}
		}

		popover_anchor: sati.Element_ID
		{
			sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 6, alignment = {y = .Center}}, "tab_row", ctx)
			tab_names := [4]string{"Controls", "Table (10k)", "Tree", "Compose & DnD"}
			_ = sati.tabs(&active_tab, tab_names[:], id = "tabs", ctx = ctx)
			{sati.box({width = sati.grow(), height = sati.fixed(1)}, nil, ctx)}
			sati.checkbox("Show scrollbar", &show_scroll_bar, id = "scrollbar_toggle", ctx = ctx)
		}

		if active_tab == 0 {
		{
			sati.box({
				width            = sati.grow(),
				padding          = sati.insets(12),
				child_gap        = 10,
				layout_direction = .TopToBottom,
				color            = palette.color_surface,
				border           = {{width = sati.insets(1), color = palette.color_border}},
			}, "controls", ctx)

			when ODIN_PLATFORM_SUBTARGET != .Android {
				sati.text(fmt.tprintf("Window opacity: %d%%", int(window_opacity * 100 + 0.5)), {font_size = 12, color = palette.color_text_secondary}, ctx)
				sati.slider(&window_opacity, 0, 1, 0, id = "opacity_slider", ctx = ctx)
			}

			sati.text(fmt.tprintf("Stepped value (step 10): %d", int(stepped_value + 0.5)), {font_size = 12, color = palette.color_text_secondary}, ctx)
			sati.slider(&stepped_value, 0, 100, 10, id = "step_slider", ctx = ctx)

			{
				sati.box({width = sati.grow(), height = sati.fixed(6), layout_direction = .LeftToRight, child_gap = 6}, "weight_ratio", ctx)
				{sati.box({width = sati.grow(weight = 1), height = sati.grow(), color = palette.color_primary,  border = {{width = sati.insets(1), color = palette.color_accent_border}}}, "w1", ctx)}
				{sati.box({width = sati.grow(weight = 2), height = sati.grow(), color = palette.color_recessed, border = {{width = sati.insets(1), color = palette.color_border}}}, "w2", ctx)}
			}

			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 20,
					alignment        = {y = .Center},
				}, "toggles", ctx)
				if sati.toggle("Dark theme", &dark_theme, id = "theme_toggle", ctx = ctx) {
					sati.set_theme(dark_theme ? .Dark : .Light, ctx = ctx)
				}
			}

			{
				sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 6}, "editor_section", ctx)
				single_cfg := sati.DEFAULT_TEXT_INPUT
				single_cfg.width = sati.grow()
				single_cfg.placeholder = "Type here and press Enter..."
				res := sati.text_input(&text_single, single_cfg, "demo_single", ctx)
				if res.submitted {
					clear(&submitted_text)
					append(&submitted_text, ..text_single[:])
				}
				sub_label := len(submitted_text) > 0 ? string(submitted_text[:]) : "(none)"
				sati.text(
					fmt.tprintf("Single-line (%d B) · submitted: %s", len(text_single), sub_label),
					{font_size = 11, color = palette.color_text_secondary},
					ctx,
				)

				multi_cfg := sati.DEFAULT_TEXT_INPUT
				multi_cfg.width = sati.grow()
				multi_cfg.height = sati.fixed(72)
				multi_cfg.multiline = true
				multi_cfg.placeholder = "Multiline notes (Ctrl+Enter submits)..."
				_ = sati.text_input(&text_multi, multi_cfg, "demo_multi", ctx)
			}

			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 8,
					alignment        = {y = .Center},
				}, "actions", ctx)
				if sati.button(fmt.tprintf("Increment (%d)", counter), id = "increment", ctx = ctx) {
					counter += 1
				}
				if sati.get_response("increment", ctx).secondary_clicked {
					counter -= 1
				}
				if sati.button("Popover", id = "popover_btn", ctx = ctx) {
					show_popover = !show_popover
				}
				sati.tooltip("popover_btn", "Quick actions (Ctrl+R resets counter, right-click Increment to -1)", ctx = ctx)
				popover_anchor = sati.get_element_id("popover_btn", ctx)
				if sati.button("Modal", id = "modal_btn", ctx = ctx) {
					show_modal = true
				}
				if sati.button("Close", id = "close", ctx = ctx) {
					sati.close_window(ctx)
				}
			}
		}

		{
			sati.scroll_pane({
				width             = sati.grow(),
				height            = sati.grow(),
				padding           = sati.insets(8),
				child_gap         = 4,
				layout_direction  = .TopToBottom,
				color             = palette.color_recessed,
				border            = {{width = sati.insets(1), color = palette.color_border}},
				scroll            = {vertical = true},
				scroll_bar        = show_scroll_bar,
				scroll_bar_config = sati.DEFAULT_SCROLLBAR,
			}, "items", ctx)

			for i in 1 ..= 30 {
				item_cfg := sati.DEFAULT_BUTTON
				item_cfg.width = sati.grow()
				item_cfg.height = sati.fixed(30)
				item_cfg.alignment = {x = .Start, y = .Center}
				if sati.button(fmt.tprintf("Item %02d  (click to add +%d)", i, i), item_cfg, sati.id("item", u64(i)), ctx) {
					counter += i
				}
			}
		}
		} else if active_tab == 1 {
			cols := [?]sati.Table_Column{
				{title = "ID", width = 70, min_width = 50, sortable = true, resizable = true},
				{title = "Entry", min_width = 120, weight = 1, sortable = true, resizable = true},
				{title = "Category", width = 120, min_width = 80, sortable = true, resizable = true},
				{title = "Value", width = 90, min_width = 60, sortable = true, alignment = .Right},
			}
			tbl_cfg := sati.DEFAULT_TABLE
			tbl_cfg.width = sati.grow()
			tbl_cfg.height = sati.grow()
			tbl_cfg.columns = cols[:]
			tbl_cfg.column_widths = demo_col_widths[:]
			tbl_cfg.source_rows = demo_table_order[:]
			tbl_cfg.scroll_bar = show_scroll_bar
			tbl: sati.Table_Scope
			tres := sati.table(&tbl, len(demo_table_order), &demo_table_selected, &demo_sort_col, &demo_sort_desc, tbl_cfg, "table_view", ctx)
			if tres.sort_changed {demo_sort_table()}
			for row in tres.first ..< tres.last {
				ink: sati.RGBA
				if sati.table_row(&tbl, row, &ink) {
					src := sati.table_source_row(&tbl, row)
					if sati.table_cell(&tbl, 0) {sati.text(fmt.tprintf("%04d", src), {font_size = 12, color = ink}, ctx)}
					if sati.table_cell(&tbl, 1) {sati.text(fmt.tprintf("Row #%05d", src + 1), {font_size = 12, color = ink}, ctx)}
					if sati.table_cell(&tbl, 2) {sati.text(demo_row_category(src), {font_size = 12, color = ink}, ctx)}
					if sati.table_cell(&tbl, 3) {sati.text(fmt.tprintf("%d", demo_row_value(src)), {font_size = 12, color = ink}, ctx)}
				}
			}
			sel_src := demo_table_selected >= 0 ? sati.table_source_row(&tbl, demo_table_selected) : -1
			sati.text(
				sel_src >= 0 \
					? fmt.tprintf("Selected source row #%d (ID %04d) · rendered rows %d..<%d of %d", sel_src + 1, sel_src, tres.first, tres.last, DEMO_TABLE_COUNT) \
					: fmt.tprintf("Rendered %d..<%d of %d rows (click header to sort, drag divider to resize)", tres.first, tres.last, DEMO_TABLE_COUNT),
				{font_size = 11, color = palette.color_text_secondary},
				ctx,
			)
		} else if active_tab == 2 {
			tree_cfg := sati.DEFAULT_TREE
			tree_cfg.width = sati.grow()
			tree_cfg.height = sati.grow()
			tree_cfg.scroll_bar = show_scroll_bar
			tr: sati.Tree_Scope
			tr_res := sati.tree(&tr, DEMO_TREE_NODES[:], demo_tree_expanded[:], &demo_tree_selected, tree_cfg, "tree_view", ctx)
			for row in tr_res.first ..< tr_res.last {
				ink: sati.RGBA
				if sati.tree_row(&tr, row, &ink) {
					node_idx := sati.tree_node_index(&tr, row)
					sati.text(DEMO_TREE_NAMES[node_idx], {font_size = 12, color = ink}, ctx)
				}
			}
			sel_name := demo_tree_selected >= 0 && demo_tree_selected < len(DEMO_TREE_NAMES) ? DEMO_TREE_NAMES[demo_tree_selected] : "(none)"
			sati.text(
				fmt.tprintf("Selected node: %s (Left/Right expands/collapses or jumps to parent)", sel_name),
				{font_size = 11, color = palette.color_text_secondary},
				ctx,
			)
		} else {
			for ev, ok := sati.poll_external_drop(ctx); ok; ev, ok = sati.poll_external_drop(ctx) {
				if ev.kind == .File || ev.kind == .Text {
					clear(&demo_ext_drop)
					append(&demo_ext_drop, ..transmute([]u8)ev.data)
				}
			}
			{
				sati.box({
					width            = sati.grow(),
					padding          = sati.insets(12),
					child_gap        = 10,
					layout_direction = .TopToBottom,
					color            = palette.color_surface,
					border           = {{width = sati.insets(1), color = palette.color_border}},
				}, "compose_top", ctx)
				{
					sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 10, alignment = {y = .Center}}, "compose_inputs", ctx)
					scfg := sati.DEFAULT_SEARCH_INPUT
					scfg.width = sati.grow()
					_ = sati.search_input(&demo_search, scfg, "demo_search", ctx)

					ncfg := sati.DEFAULT_NUMBER_INPUT
					ncfg.min_value = 0
					ncfg.max_value = 100
					ncfg.step = 2.5
					nres := sati.number_input(&demo_number_val, &demo_number_state, ncfg, "demo_num", ctx)
					_ = nres

					opts := [?]string{"Gruvbox Dark", "Solar Flare", "Slate Blue", "Amber Mono"}
					dd_cfg := sati.DEFAULT_DROPDOWN
					dd_cfg.width = sati.fixed(160)
					_ = sati.dropdown(&demo_dropdown_idx, opts[:], dd_cfg, "demo_dd", ctx)
				}
				if sati.disclosure("Radio & Progress Details", &demo_disclosure, id = "demo_disc", ctx = ctx) {
					r_opts := [?]string{"Mode Alpha", "Mode Beta", "Mode Gamma"}
					rcfg := sati.DEFAULT_RADIO_GROUP
					rcfg.layout_direction = .LeftToRight
					rcfg.child_gap = 16
					_ = sati.radio_group(&demo_radio_idx, r_opts[:], rcfg, "demo_radio", ctx)
					pcfg := sati.DEFAULT_PROGRESS
					pcfg.width = sati.grow()
					sati.progress(f32(demo_number_val) / 100, pcfg, "demo_prog", ctx)
				}
			}

			{
				sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "split_area", ctx)
				{
					sati.box({
						width            = sati.fixed(demo_split_w),
						height           = sati.grow(),
						padding          = sati.insets(10),
						child_gap        = 6,
						layout_direction = .TopToBottom,
						color            = palette.color_surface,
						border           = {{width = sati.insets(1), color = palette.color_border}},
					}, "drag_pane", ctx)
					sati.text("Drag items to right pane:", {font_size = 12, color = palette.color_text_secondary}, ctx)
					DRAG_KIND :: u32(1)
					for item_idx in 1 ..= 3 {
						label := fmt.tprintf("Draggable Card %d", item_idx)
						did := sati.id("card", u64(item_idx))
						{
							sati.box({
								width     = sati.grow(),
								height    = sati.fixed(30),
				  				padding   = {left = 8, right = 8},
								alignment = {y = .Center},
								color     = palette.color_recessed,
								border    = {{width = sati.insets(1), color = palette.color_border}},
							}, did, ctx)
							_ = sati.interact({}, {}, ctx)
							_ = sati.drag_source(DRAG_KIND, transmute([]u8)label, {}, ctx)
							sati.text(label, {font_size = 12, color = palette.color_text}, ctx)
						}
					}
				}
				_ = sati.splitter(&demo_split_w, .Horizontal, 140, 420, sati.DEFAULT_SPLITTER, "demo_split", ctx)
				{
					DROP_KIND :: u32(1)
					sati.box({
						width            = sati.grow(),
						height           = sati.grow(),
						padding          = sati.insets(12),
						child_gap        = 8,
						layout_direction = .TopToBottom,
						color            = palette.color_recessed,
						border           = {{width = sati.insets(1), color = palette.color_border}},
					}, "drop_zone", ctx)
					drop_zone_id := sati.get_element_id({}, ctx)
					drop := sati.drop_target(DROP_KIND, drop_zone_id, ctx)
					if drop.dropped {
						clear(&demo_dropped_item)
						append(&demo_dropped_item, ..drop.payload)
					}
					_ = sati.interact(drop_zone_id, {pointer_only = true, keep_focus = true}, ctx)
					dropped_str := len(demo_dropped_item) > 0 ? string(demo_dropped_item[:]) : "(drop a card here)"
					ext_str := len(demo_ext_drop) > 0 ? string(demo_ext_drop[:]) : "(drop an OS file)"
					sati.text(fmt.tprintf("Drop target (right-click for menu): %s", dropped_str), {font_size = 12, color = palette.color_text}, ctx)
					sati.text(fmt.tprintf("External drop: %s  ·  Menu: %s", ext_str, demo_menu_action), {font_size = 11, color = palette.color_text_secondary}, ctx)
					menu_items := [?]sati.Menu_Item{
						{label = "Clear Drop", shortcut = "Del"},
						{separator = true},
						{label = "Reset Split", shortcut = "R"},
						{label = "Disabled Action", disabled = true},
					}
					if idx, ok := sati.context_menu(drop_zone_id, menu_items[:], ctx = ctx); ok {
						demo_menu_action = menu_items[idx].label
						if idx == 0 {clear(&demo_dropped_item)}
						if idx == 2 {demo_split_w = 240}
					}
				}
			}
		}

		if show_popover && popover_anchor.id != 0 {
			sati.popover(&show_popover, popover_anchor, id = "demo_popover", ctx = ctx)
			sati.text("Quick actions", {font_size = 13, color = palette.color_text_bright}, ctx)
			if sati.button("Reset counter", id = "pop_reset", ctx = ctx) {
				counter = 0
				show_popover = false
			}
			if sati.button("Opaque (100%)", id = "pop_opaque", ctx = ctx) {
				window_opacity = 1
				show_popover = false
			}
		}

		if show_modal {
			sati.modal(&show_modal, id = "demo_modal", ctx = ctx)
			sati.text("Confirm Action", {font_size = 16, color = palette.color_text_bright}, ctx)
			sati.text(
				"Tab stays trapped inside this modal. Press Escape or click outside to close.",
				{font_size = 13, wrap_mode = .Words, color = palette.color_text_secondary},
				ctx,
			)
			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 8,
					alignment        = {x = .End},
				}, "modal_actions", ctx)
				if sati.button("Cancel", id = "modal_cancel", ctx = ctx) {show_modal = false}
				if sati.button("Add +10", id = "modal_ok", ctx = ctx) {
					counter += 10
					show_modal = false
				}
			}
		}
	}
}
