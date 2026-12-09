package main

import "core:fmt"
import sati "../../src"

demo_active_tab := 0

@(private = "file")
pg_initialized := false
@(private = "file")
pg_rich_buf: [dynamic]u8
@(private = "file")
pg_rich_doc: sati.Rich_Text
@(private = "file")
pg_picker_open := false
@(private = "file")
pg_picker_query: [dynamic]u8
@(private = "file")
pg_picker_selected := 0
@(private = "file")
pg_tab_selected := 0
@(private = "file")
pg_list_selected := 1
@(private = "file")
pg_list_keys: [dynamic]u64
@(private = "file")
pg_list_next_key: u64 = 100
@(private = "file")
pg_menu_checked := [3]bool{true, false, true}
@(private = "file")
pg_toasts: sati.Toast_Queue

widgets_playground_init :: proc() {
	if pg_initialized {return}
	pg_initialized = true
	append(&pg_rich_buf, "Select text and click Bold, Italic, Underline, Strike, or Link.")
	for i in 0 ..< 24 {
		append(&pg_list_keys, u64(i + 1))
	}
}

widgets_playground_deinit :: proc() {
	delete(pg_rich_buf)
	pg_rich_buf = nil
	sati.rich_text_destroy(&pg_rich_doc)
	delete(pg_picker_query)
	pg_picker_query = nil
	delete(pg_list_keys)
	pg_list_keys = nil
	delete(pg_toasts.items)
	pg_toasts = {}
	pg_initialized = false
}

demo_page_switcher :: proc(ctx: ^sati.Context) {
	labels := [?]string{"Gmail", "Widgets"}
	viewport := sati.get_viewport_size(ctx)
	cfg := sati.DEFAULT_TABS
	cfg.tab_height = 24
	cfg.floating = {
		anchor  = .Viewport,
		offset  = {max(8, viewport.x - 168), 8},
		z_index = 200,
	}
	_ = sati.tabs(&demo_active_tab, labels[:], cfg, "demo_page_tabs", ctx)
}

render_widgets_playground :: proc(ctx: ^sati.Context) {
	widgets_playground_init()
	palette := sati.get_palette(ctx)

	if sati.open_box({
		width            = sati.grow(),
		height           = sati.grow(),
		padding          = {left = 24, right = 24, top = 44, bottom = 24},
		child_gap        = 16,
		layout_direction = .TopToBottom,
		color            = palette.color_background,
	}, "pg_root", ctx) {
		// Row 1: Custom-content buttons, badges, spinner, toast trigger, searchable picker.
		if sati.open_box({
			width            = sati.grow(),
			child_gap        = 12,
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
		}, "pg_row1", ctx) {
			{
				bcfg := sati.DEFAULT_BUTTON
				bcfg.layout_direction = .LeftToRight
				bcfg.child_gap = 8
				btn := sati.button_content(bcfg, "pg_custom_btn", ctx)
				if btn.opened {
					sati.text("Notify", {font_size = 13, color = btn.ink}, ctx)
					sati.badge(fmt.tprintf("%d", len(pg_toasts.items)), id = "pg_btn_badge", ctx = ctx)
				}
				if btn.response.activated {
					sati.toast_push(&pg_toasts, "Action completed", "Undo", 4.0, ctx)
				}
			}
			sati.spinner(id = "pg_spinner", ctx = ctx)
			if sati.button("Pick Label", id = "pg_picker_btn", ctx = ctx) {
				pg_picker_open = !pg_picker_open
			}
			options := [?]sati.Picker_Option{
				{key = 1, label = "Inbox", detail = "Primary"},
				{key = 2, label = "Archived", detail = "Disabled", disabled = true},
				{key = 3, label = "Starred", detail = "Important"},
				{key = 4, label = "Snoozed", detail = "Later"},
			}
			if chosen := sati.searchable_picker(&pg_picker_open, &pg_picker_query, "pg_picker_btn", options[:], pg_picker_selected, id = "pg_picker", ctx = ctx); chosen >= 0 {
				pg_picker_selected = chosen
				sati.toast_push(&pg_toasts, fmt.tprintf("Picked: %s", options[chosen].label), "", 3.0, ctx)
			}
			if sati.open_box({
				width            = sati.fixed(180),
				height           = sati.fixed(28),
				padding          = {left = 8, right = 8},
				alignment        = {y = .Center},
				color            = palette.color_recessed,
				corner_radius    = sati.corners(4),
			}, "pg_menu_target", ctx) {
				_ = sati.interact({}, {}, ctx)
				sati.text("Right-click or Shift+F10", {font_size = 12, color = palette.color_text}, ctx)
				sati.close_box(ctx)
			}
			menu_items := [?]sati.Menu_Item{
				{label = "Show badges", checked = pg_menu_checked[0]},
				{label = "Disabled item", disabled = true},
				{label = "Auto-scroll", checked = pg_menu_checked[2]},
			}
			if idx, clicked := sati.context_menu("pg_menu_target", menu_items[:], sati.DEFAULT_CONTEXT_MENU, ctx = ctx); clicked && idx >= 0 && idx < len(pg_menu_checked) {
				pg_menu_checked[idx] = !pg_menu_checked[idx]
			}
			sati.close_box(ctx)
		}

		// Row 2: Rich Compose editor with toolbar.
		if sati.open_box({
			width            = sati.grow(),
			child_gap        = 8,
			layout_direction = .TopToBottom,
		}, "pg_rich_section", ctx) {
			if sati.open_box({layout_direction = .LeftToRight, child_gap = 6}, "pg_rich_bar", ctx) {
				tcfg := sati.DEFAULT_BUTTON
				tcfg.interaction.keep_focus = true
				if sati.button("B", tcfg, "pg_b", ctx) {_ = sati.rich_text_toggle(&pg_rich_doc, .Bold, "pg_rich_input", ctx)}
				if sati.button("I", tcfg, "pg_i", ctx) {_ = sati.rich_text_toggle(&pg_rich_doc, .Italic, "pg_rich_input", ctx)}
				if sati.button("U", tcfg, "pg_u", ctx) {_ = sati.rich_text_toggle(&pg_rich_doc, .Underline, "pg_rich_input", ctx)}
				if sati.button("S", tcfg, "pg_s", ctx) {_ = sati.rich_text_toggle(&pg_rich_doc, .Strike, "pg_rich_input", ctx)}
				if sati.button("Link", tcfg, "pg_l", ctx) {_ = sati.rich_text_toggle(&pg_rich_doc, .Link, "pg_rich_input", ctx)}
				if sati.button("• List", tcfg, "pg_list", ctx) {_ = sati.rich_text_list_item(&pg_rich_doc, false, "pg_rich_input", ctx)}
				sati.close_box(ctx)
			}
			rcfg := sati.DEFAULT_TEXT_INPUT
			rcfg.width = sati.grow()
			rcfg.height = sati.fixed(120)
			rcfg.multiline = true
			rcfg.rich = &pg_rich_doc
			_ = sati.text_input(&pg_rich_buf, rcfg, "pg_rich_input", ctx)
			sati.close_box(ctx)
		}

		// Row 3: Overflow tabs + Virtual list with stable-ID selection, scroll anchor, and truncated text.
		tlabels := [?]string{"Overview", "Activity", "Metrics", "Settings", "Audit"}
		tcfg := sati.DEFAULT_TABS
		tcfg.scroll_overflow = true
		_ = sati.tabs(&pg_tab_selected, tlabels[:], tcfg, "pg_tabs", ctx)

		if sati.button("Prepend Row (Test Anchor)", id = "pg_prepend", ctx = ctx) {
			pg_list_next_key += 1
			inject_at(&pg_list_keys, 0, pg_list_next_key)
		}

		lcfg := sati.DEFAULT_VIRTUAL_LIST
		lcfg.pane.height = sati.fixed(180)
		lcfg.row_keys = pg_list_keys[:]
		lcfg.anchor_scroll = true
		scope: sati.Virtual_List_Scope
		res := sati.virtual_list(&scope, len(pg_list_keys), &pg_list_selected, lcfg, "pg_vlist", ctx)
		for row in res.first ..< res.last {
			ink: sati.RGBA
			if sati.list_row(&scope, row, &ink) {
				label := fmt.tprintf("Row #%d — hover when narrow to verify overflow-only tooltip behavior", pg_list_keys[row])
				_ = sati.truncated_text(label, {font_size = 13, color = ink}, id = "row_text", ctx = ctx)
			}
		}

		sati.close_box(ctx)
	}

	if tres := sati.toast_stack(&pg_toasts, id = "pg_toasts", ctx = ctx); tres.action_id != 0 {
		sati.toast_push(&pg_toasts, "Undo triggered!", "", 2.0, ctx)
	}
}
