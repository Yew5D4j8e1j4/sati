package main

import sati "../../src"
import "core:fmt"

Gmail_Row_Submenu :: enum {None, Category, Move, Label}

Gmail_Row_Menu_Action :: enum {
	Separator, Move_Tab, Reply, Reply_All, Forward, Forward_Attachment, Archive,
	Delete, Toggle_Read, Snooze, Add_Task, Move, Label, Toggle_Mute, Find_Sender, Open_Window,
}

gmail_row_menu_id := -1
gmail_row_menu_pos: [2]f32
gmail_row_submenu: Gmail_Row_Submenu
gmail_row_submenu_y: f32
gmail_message_window: sati.Context
gmail_message_snapshot: Email_Thread

gmail_row_menu_item :: proc(label, icon: string, gp: Gmail_Palette, ctx: ^sati.Context, submenu := false) -> sati.Response {
	sati.box({
		width = sati.grow(), height = sati.fixed(32),
		padding = {left = 16, right = 6}, child_gap = 14,
		layout_direction = .LeftToRight, alignment = {y = .Center},
	}, label, ctx)
	response := sati.interact({}, {}, ctx)
	if response.hovered || response.focused {
		sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, {}, .Normalized, .Background, ctx)
	}
	draw_ms_icon(icon, 18, gp.text_muted, ctx = ctx)
	{
		sati.box({width = sati.grow()}, ctx = ctx)
		sati.box({width = sati.percent(1), clip = {horizontal = true}}, ctx = ctx)
		sati.text(label, {font_size = 14, wrap_mode = .None, color = gp.text}, ctx)
	}
	if submenu {
		draw_ms_icon(ICON_CHEVRON_RIGHT, 16, gp.text_subtle, ctx = ctx)
	}
	return response
}

gmail_draw_row_menu :: proc(gp: Gmail_Palette, ctx: ^sati.Context) {
	t := gmail_find_thread(gmail_row_menu_id)
	if t == nil {
		gmail_row_menu_id = -1
		return
	}
	viewport := sati.get_viewport_size(ctx)
	items := [?]struct{label, icon: string, action: Gmail_Row_Menu_Action, submenu: Gmail_Row_Submenu}{
		{"Move to tab", "\uE2C8", .Move_Tab, .Category},
		{}, // separator
		{"Reply", ICON_REPLY, .Reply, .None},
		{"Reply all", "\uE15F", .Reply_All, .None},
		{"Forward", ICON_FORWARD, .Forward, .None},
		{"Forward as attachment", ICON_ATTACH_FILE, .Forward_Attachment, .None},
		{},
		{"Archive", ICON_ARCHIVE, .Archive, .None},
		{"Delete", ICON_DELETE, .Delete, .None},
		{t.unread ? "Mark as read" : "Mark as unread", t.unread ? ICON_MARK_READ : ICON_MARK_UNREAD, .Toggle_Read, .None},
		{"Snooze", ICON_SCHEDULE, .Snooze, .None},
		{"Add to Tasks", ICON_TASK_ALT, .Add_Task, .None},
		{},
		{"Move to", "\uE2C8", .Move, .Move},
		{"Label as", ICON_LABEL, .Label, .Label},
		{t.muted ? "Unmute" : "Mute", "\uE04F", .Toggle_Mute, .None},
		{},
		{fmt.tprintf("Find emails from %s", t.sender), ICON_SEARCH, .Find_Sender, .None},
		{},
		{"Open in new window", ICON_OPEN_IN_FULL, .Open_Window, .None},
	}
	width := clamp(f32(156 + len(t.sender) * 8), 224, 340)
	height :: 15 * 32 + 5 * 12 + 16
	x := clamp(gmail_row_menu_pos.x, 0, viewport.x - width)
	y := clamp(gmail_row_menu_pos.y, 0, max(0, viewport.y - height))
	scope: sati.Focus_Scope
	{
		sati.box({
			width = sati.grow(), height = sati.grow(), pointer_blocker = true,
			floating = {anchor = .Viewport, z_index = 80},
		}, "row_menu_backdrop", ctx)
		scope = sati.begin_focus_scope({}, ctx)
		response := sati.interact({}, {pointer_only = true, keep_focus = true}, ctx)
		if response.activated || response.secondary_pressed || sati.shortcut_pressed(.Escape, {}, ctx) {
			gmail_row_menu_id = -1
		}
	}
	defer sati.end_focus_scope(scope, ctx)
	if gmail_row_menu_id < 0 {return}

	shadow := [1]sati.Shadow{{color = sati.RGBA{0, 0, 0, 0.27}, offset = {0, 4}, blur = 12}}
	action := Gmail_Row_Menu_Action.Separator
	{
		sati.box({
			width = sati.fixed(width), height = sati.fixed(min(height, viewport.y)),
			layout_direction = .TopToBottom, color = gp.surface, corner_radius = sati.corners(4),
			pointer_blocker = true, shadow = shadow[:],
			floating = {anchor = .Viewport, z_index = 81, offset = {x, y}},
		}, "row_menu", ctx)
		sati.scroll_pane({
			width = sati.grow(), height = sati.grow(), padding = {top = 8, bottom = 8},
			layout_direction = .TopToBottom, scroll = {vertical = true},
		}, "items", ctx)
		for item, index in items {
			if item.action == .Separator {
				sati.box({width = sati.grow(), height = sati.fixed(12), alignment = {y = .Center}}, sati.id("divider", u64(index)), ctx)
				gmail_divider(gp, ctx)
				continue
			}
			response := gmail_row_menu_item(item.label, item.icon, gp, ctx, item.submenu != .None)
			if response.hovered || response.activated {
				gmail_row_submenu = item.submenu
				if bounds, ok := sati.previous_bounds(item.label, ctx); ok {
					gmail_row_submenu_y = bounds.y
				}
			}
			if response.activated && item.submenu == .None {action = item.action}
		}
	}
	if action != .Separator {
		gmail_row_menu_id = -1
		gmail_apply_row_action(t, action, ctx)
	} else if gmail_row_submenu != .None {
		gmail_draw_row_submenu(t, x, width, viewport, shadow[:], gp, ctx)
	}
}

gmail_draw_row_submenu :: proc(t: ^Email_Thread, x, main_width: f32, viewport: [2]f32, shadow: []sati.Shadow, gp: Gmail_Palette, ctx: ^sati.Context) {
	width :: 168
	sub_x := x + main_width - 1
	if sub_x + width > viewport.x {sub_x = max(0, x - width + 1)}
	options := 4
	if gmail_row_submenu == .Category {options = 3}
	if gmail_row_submenu == .Label {options = max(1, len(account_labels[active_account]))}
	height := min(viewport.y, f32(options * 32 + 16))
	sub_y := clamp(gmail_row_submenu_y, 0, max(0, viewport.y - height))
	sati.box({
		width = sati.fixed(width), height = sati.fixed(height), layout_direction = .TopToBottom,
		corner_radius = sati.corners(4), color = gp.surface, pointer_blocker = true, shadow = shadow,
		floating = {anchor = .Viewport, z_index = 82, offset = {sub_x, sub_y}},
	}, "row_submenu", ctx)
	sati.scroll_pane({
		width = sati.grow(), height = sati.grow(), padding = {top = 8, bottom = 8},
		layout_direction = .TopToBottom, scroll = {vertical = true},
	}, "items", ctx)
	switch gmail_row_submenu {
	case .None:
	case .Category:
		categories := [?]struct{label, icon: string, category: Category_Kind}{
			{"Primary", ICON_INBOX, .Primary}, {"Promotions", ICON_SELL, .Promotions},
			{"Social", ICON_GROUP, .Social}, {"Updates", ICON_INFO, .Updates},
		}
		for item in categories {
			if item.category == t.category {continue}
			if gmail_row_menu_item(item.label, item.icon, gp, ctx).activated {
				gmail_clear_undo()
				gmail_record_undo(t)
				t.category = item.category
				t.selected = false
				gmail_show_snackbar(fmt.tprintf("Moved to %s.", item.label), with_undo = true)
				gmail_row_menu_id = -1
			}
		}
	case .Move:
		ids := [1]int{t.id}
		if gmail_row_menu_item("Inbox", ICON_INBOX, gp, ctx).activated {
			gmail_clear_undo()
			gmail_record_undo(t)
			t.archived, t.snoozed, t.trashed, t.spam, t.muted, t.selected = false, false, false, false, false, false
			gmail_show_snackbar("Moved to Inbox.", with_undo = true)
			gmail_row_menu_id = -1
		}
		if gmail_row_menu_item("Archive", ICON_ARCHIVE, gp, ctx).activated {gmail_archive_threads(ids[:]); gmail_row_menu_id = -1}
		if gmail_row_menu_item("Spam", ICON_REPORT, gp, ctx).activated {gmail_set_spam(ids[:], true); gmail_row_menu_id = -1}
		if gmail_row_menu_item("Trash", ICON_DELETE, gp, ctx).activated {gmail_trash_threads(ids[:]); gmail_row_menu_id = -1}
	case .Label:
		labels := account_labels[active_account]
		if len(labels) == 0 {
			if gmail_row_menu_item("Create new label", ICON_ADD, gp, ctx).activated {
				gmail_show_sidebar_dialog(.Create_Label)
				gmail_row_menu_id = -1
			}
		}
		for item in labels {
			icon := t.label == item.name ? "\uE834" : "\uE835"
			if gmail_row_menu_item(item.name, icon, gp, ctx).activated {
				gmail_clear_undo()
				gmail_record_undo(t)
				t.label = t.label == item.name ? "" : item.name
				t.label_color = gmail_color(item.color)
				gmail_show_snackbar("Label updated.", with_undo = true)
				gmail_row_menu_id = -1
			}
		}
	}
}

gmail_apply_row_action :: proc(t: ^Email_Thread, action: Gmail_Row_Menu_Action, ctx: ^sati.Context) {
	ids := [1]int{t.id}
	switch action {
	case .Separator, .Move_Tab, .Move, .Label:
	case .Reply, .Reply_All:
		gmail_open_message(t)
		reply_open = !t.is_draft
	case .Forward, .Forward_Attachment:
		if action == .Forward_Attachment {
			gmail_show_snackbar("Forwarding as an attachment is unavailable offline.")
		} else {
			if compose_open {gmail_close_compose_save_draft()}
			thread := gmail_find_thread(ids[0])
			gmail_open_compose_new()
			append(&compose_subj_buf, ..transmute([]u8)fmt.tprintf("Fwd: %s", thread.subject))
			append(&compose_body_buf, ..transmute([]u8)thread.body)
		}
	case .Archive: gmail_archive_threads(ids[:])
	case .Delete: gmail_trash_threads(ids[:])
	case .Toggle_Read: gmail_mark_unread_threads(ids[:], !t.unread)
	case .Snooze: gmail_snooze_threads(ids[:])
	case .Add_Task:
		companion_open, companion_panel = true, "Tasks"
	case .Toggle_Mute:
		gmail_clear_undo()
		gmail_record_undo(t)
		t.muted = !t.muted
		t.archived = t.muted
		t.selected = false
		gmail_show_snackbar(t.muted ? "Conversation muted." : "Conversation unmuted.", with_undo = true)
	case .Find_Sender:
		query := fmt.tprintf("from:%s", t.sender_email)
		clear(&search_buf)
		append(&search_buf, ..transmute([]u8)query)
	case .Open_Window:
		sati.close_window(&gmail_message_window)
		gmail_message_snapshot = t^
		t.unread = false
		if sati.open_window(gmail_draw_message_window, "Gmail — Message", 720, 480, ctx = &gmail_message_window) != .None {
			gmail_open_message(t)
		}
	}
}

gmail_draw_message_window :: proc(ctx: ^sati.Context) {
	t := &gmail_message_snapshot
	gp := gmail_palette(gmail_dark)
	sati.scroll_pane({
		width = sati.grow(), height = sati.grow(), color = gp.surface,
		padding = sati.insets(24), child_gap = 14, layout_direction = .TopToBottom, scroll = {vertical = true},
	}, "message", ctx)
	sati.text(t.subject, {font_size = 22, wrap_mode = .Words, color = gp.text}, ctx)
	sati.text(fmt.tprintf("%s <%s>", t.sender, t.sender_email), {font_size = 14, wrap_mode = .Words, color = gp.text_muted}, ctx)
	if t.fixture_format == .Plain {
		sati.text(t.body, {font_size = 14, wrap_mode = .Words, color = gp.text}, ctx)
	} else {
		gmail_render_fixture_body(t, gp, ctx)
	}
}
