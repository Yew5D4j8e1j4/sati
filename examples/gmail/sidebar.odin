package main

import sati "../../src"
import "core:fmt"
import "core:strings"

Gmail_Sidebar_Mode :: enum {Expanded, Compact, Drawer}
Gmail_Folder_Link :: struct {name, icon: string, folder: Folder_Kind, show_count: bool}

GMAIL_MAIN_FOLDERS :: [?]Gmail_Folder_Link{
	{"Inbox", ICON_INBOX, .Inbox, true},
	{"Starred", ICON_STAR, .Starred, false},
	{"Snoozed", ICON_SCHEDULE, .Snoozed, false},
	{"Sent", ICON_SEND, .Sent, false},
	{"Drafts", ICON_DRAFT, .Drafts, true},
	{"Purchases", ICON_SHOPPING_BAG, .Purchases, false},
}

GMAIL_MORE_FOLDERS :: [?]Gmail_Folder_Link{
	{"Important", ICON_IMPORTANT, .Important, true},
	{"Scheduled", ICON_SCHEDULE_SEND, .Scheduled, false},
	{"All Mail", ICON_ALL_INBOX, .All_Mail, false},
	{"Spam", ICON_REPORT, .Spam, false},
	{"Trash", ICON_DELETE, .Trash, false},
}

Gmail_Label :: struct {name: string, color: u32}
GMAIL_DEFAULT_LABELS :: [?]Gmail_Label{
	{"Pediatric Care", 0x00897b}, {"Schedules", 0x1a73e8}, {"Urgent", 0xd93025}, {"Updates", 0x3f51b5},
}
account_labels: [len(DEMO_ACCOUNTS)][dynamic]Gmail_Label

Gmail_Sidebar_Dialog :: enum {Create_Label, Manage_Labels, Rename_Label, Remove_Label, Subscriptions}
sidebar_dialog_open: bool
sidebar_dialog: Gmail_Sidebar_Dialog
sidebar_dialog_focus: bool
label_edit_name: string
label_edit_error: string
label_name_buf: [dynamic]u8

gmail_init_sidebar :: proc() {
	for &labels in account_labels {
		labels.allocator = context.allocator
		for label in GMAIL_DEFAULT_LABELS {append(&labels, label)}
	}
	label_name_buf.allocator = context.allocator
}

gmail_deinit_sidebar :: proc() {
	for &labels in account_labels {
		delete(labels)
		labels = nil
	}
	delete(label_name_buf)
	label_name_buf = nil
}

gmail_sidebar_folder :: proc(link: Gmail_Folder_Link, mode: Gmail_Sidebar_Mode, gp: Gmail_Palette, ctx: ^sati.Context) {
	active := active_folder == link.folder && active_label_filter == ""
	count := link.show_count ? gmail_unread_count(link.folder) : 0
	if gmail_sidebar_row(link.name, link.icon, mode, gp, sati.id("nav", u64(link.folder)), ctx, active, count) {
		gmail_change_view(link.folder)
	}
}

Gmail_Sidebar_Hover :: struct {
	entered_at: f64,
	hovering, expanded: bool,
}
gmail_sidebar_shadow := [1]sati.Shadow{{color = sati.RGBA{0, 0, 0, 0.18}, offset = {3, 3}, blur = 14}}

gmail_desktop_sidebar :: proc(gp: Gmail_Palette, viewport: [2]f32, ctx: ^sati.Context) {
	rail_width :: 72
	panel_width :: 256
	pinned := sidebar_open && (companion_panel == "" || viewport.x >= 1120)
	state, _ := sati.element_state(Gmail_Sidebar_Hover, {}, ctx)
	id :: "d_sidebar_slot"
	slot_id := sati.get_element_id(id, ctx)
	bounds, laid_out := sati.previous_bounds(slot_id, ctx)
	if state != nil {
		point := sati.get_pointer_position(ctx)
		hover_width: f32 = state.expanded ? panel_width : rail_width
		hover := !pinned && !sidebar_dialog_open && gmail_row_menu_id < 0 && laid_out &&
			point.x >= bounds.x && point.x < bounds.x + hover_width &&
			point.y >= bounds.y && point.y < bounds.y + bounds.height
		if !hover {
			state^ = {}
		} else {
			now := sati.get_frame_time(ctx)
			if !state.hovering {
				state.hovering = true
				state.entered_at = now
				sati.schedule_frame_in(0.18, ctx)
			}
			state.expanded = now >= state.entered_at + 0.18
		}
	}

	overlay := !pinned && state != nil && state.expanded
	{
		sati.box({width = sati.fixed(pinned ? panel_width : rail_width), height = sati.grow()}, id, ctx)
		if !overlay {
			sati.scroll_pane({
				width = sati.grow(), height = sati.grow(), padding = {top = 8}, child_gap = 16,
				layout_direction = .TopToBottom, scroll = {vertical = true},
			}, "navigation", ctx)
			gmail_sidebar_contents(gp, pinned ? .Expanded : .Compact, ctx)
		}
	}
	if overlay {
		sati.scroll_pane({
			width = sati.fixed(panel_width), height = sati.fixed(bounds.height), padding = {top = 8},
			child_gap = 16, layout_direction = .TopToBottom, scroll = {vertical = true},
			color = gp.shell_bg, shadow = gmail_sidebar_shadow[:], pointer_blocker = true,
			floating = {anchor = .Element, target = sati.get_element_id(id, ctx), z_index = 20},
		}, "d_sidebar_overlay", ctx)
		gmail_sidebar_contents(gp, .Expanded, ctx)
	}
}

gmail_show_sidebar_dialog :: proc(mode: Gmail_Sidebar_Dialog, label := "") {
	sidebar_dialog_open, sidebar_dialog = true, mode
	sidebar_dialog_focus = mode == .Create_Label || mode == .Rename_Label
	label_edit_name, label_edit_error = label, ""
	clear(&label_name_buf)
	if mode == .Rename_Label {append(&label_name_buf, ..transmute([]u8)label)}
	mobile_drawer_open = false
}

gmail_save_label :: proc() {
	name := strings.trim_space(string(label_name_buf[:]))
	if name == "" {
		label_edit_error = "Enter a label name."
		return
	}
	labels := &account_labels[active_account]
	previous := -1
	for label, i in labels^ {
		if sidebar_dialog == .Rename_Label && label.name == label_edit_name {
			previous = i
		} else if strings.equal_fold(label.name, name) {
			label_edit_error = "A label with that name already exists."
			return
		}
	}

	saved_name := gmail_clone_str(name)
	if previous < 0 {
		append(labels, Gmail_Label{saved_name, 0x5f6368})
		sidebar_dialog_open = false
		gmail_show_snackbar("Label created.")
		return
	}
	labels^[previous].name = saved_name
	for &t in threads {
		if t.label == label_edit_name {t.label = saved_name}
	}
	if active_label_filter == label_edit_name {active_label_filter = saved_name}
	gmail_show_sidebar_dialog(.Manage_Labels)
	gmail_show_snackbar("Label renamed.")
}

gmail_remove_label :: proc() {
	labels := &account_labels[active_account]
	for label, i in labels^ {
		if label.name != label_edit_name {continue}
		ordered_remove(labels, i)
		break
	}
	for &t in threads {
		if t.label == label_edit_name {t.label = ""}
	}
	if active_label_filter == label_edit_name {gmail_change_view(active_folder)}
	gmail_show_sidebar_dialog(.Manage_Labels)
	gmail_show_snackbar("Label removed.")
}

gmail_sidebar_dialog_button :: proc(label: string, gp: Gmail_Palette, id: sati.ID, ctx: ^sati.Context, primary := false) -> bool {
	sati.box({
		height = sati.fixed(36), padding = {left = 12, right = 12},
		alignment = {x = .Center, y = .Center}, corner_radius = sati.corners(18),
		color = primary ? gp.primary : sati.RGBA{},
	}, id, ctx)
	response := sati.interact({}, {}, ctx)
	if response.hovered || response.focused {
		fill := primary ? sati.RGBA{1, 1, 1, 0.14} : gp.surface_hover
		sati.draw_rect({0, 0, 1, 1}, fill, sati.corners(18), .Normalized, .Background, ctx)
	}
	ink := !primary ? gp.primary : (gmail_dark ? gp.fab_fg : gp.surface)
	sati.text(label, {font_size = 14, wrap_mode = .None, color = ink}, ctx)
	return response.activated
}

gmail_sidebar_dialog_ui :: proc(gp: Gmail_Palette, ctx: ^sati.Context) {
	viewport := sati.get_viewport_size(ctx)
	config := sati.DEFAULT_MODAL
	config.width = sati.fixed(min(460, viewport.x - 32))
	config.padding = sati.insets(24)
	config.corner_radius = sati.corners(16)
	config.color = gp.surface
	config.color_backdrop = sati.RGBA{0, 0, 0, 0.32}
	border := [1]sati.Border{{}}
	config.border = border[:]
	scope := sati.modal(&sidebar_dialog_open, config, "sidebar_dialog", ctx)
	if !scope.opened || !sidebar_dialog_open {return}
	switch sidebar_dialog {
	case .Create_Label, .Rename_Label:
		renaming := sidebar_dialog == .Rename_Label
		sati.text(renaming ? "Rename label" : "New label", {font_size = 22, color = gp.text}, ctx)
		sati.text("Please enter a label name:", {font_size = 14, color = gp.text_muted}, ctx)
		input := sati.DEFAULT_TEXT_INPUT
		input.width = sati.grow()
		input.height = sati.fixed(40)
		input.color = gp.surface
		input.corner_radius = sati.corners(4)
		input.colors.color_focus_border = gp.primary
		input.text_color = gp.text
		input_border := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
		input.border = input_border[:]
		input.max_bytes = 120
		result := sati.text_input(&label_name_buf, input, "label_name", ctx)
		if sidebar_dialog_focus {
			sati.set_focus("label_name", visible = true, ctx = ctx)
			sidebar_dialog_focus = false
		}
		if result.changed {label_edit_error = ""}
		if label_edit_error != "" {
			sati.text(label_edit_error, {font_size = 13, color = gp.error_red}, ctx)
		}
		{
			sati.box({width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight, alignment = {x = .End}}, nil, ctx)
			if gmail_sidebar_dialog_button("Cancel", gp, "cancel", ctx) {
				if renaming {gmail_show_sidebar_dialog(.Manage_Labels)} else {sidebar_dialog_open = false}
			}
			save := gmail_sidebar_dialog_button(renaming ? "Save" : "Create", gp, "save", ctx, primary = true)
			if sidebar_dialog_open && (sidebar_dialog == .Rename_Label || sidebar_dialog == .Create_Label) &&
				(save || result.submitted) {gmail_save_label()}
		}
	case .Manage_Labels:
		sati.text("Manage labels", {font_size = 22, color = gp.text}, ctx)
		{
			sati.scroll_pane({
				width = sati.grow(), height = sati.fixed(min(250, max(70, viewport.y - 154))),
				layout_direction = .TopToBottom, child_gap = 4, scroll = {vertical = true},
			}, "label_list", ctx)
			for label, i in account_labels[active_account] {
				sati.box({
					width = sati.grow(), height = sati.fixed(36), child_gap = 6,
					layout_direction = .LeftToRight, alignment = {y = .Center},
				}, sati.id("manage_label", u64(i)), ctx)
				{
					sati.box({width = sati.grow()}, nil, ctx)
					sati.box({width = sati.percent(1), clip = {horizontal = true}}, nil, ctx)
					sati.text(label.name, {font_size = 14, color = gp.text, wrap_mode = .None}, ctx)
				}
				if gmail_sidebar_dialog_button("Rename", gp, "rename", ctx) {gmail_show_sidebar_dialog(.Rename_Label, label.name)}
				if gmail_sidebar_dialog_button("Remove", gp, "remove", ctx) {gmail_show_sidebar_dialog(.Remove_Label, label.name)}
			}
		}
		if gmail_sidebar_dialog_button("Create new label", gp, "new", ctx) {gmail_show_sidebar_dialog(.Create_Label)}
		if gmail_sidebar_dialog_button("Done", gp, "done", ctx, primary = true) {sidebar_dialog_open = false}
	case .Remove_Label:
		sati.text("Remove label?", {font_size = 22, color = gp.text}, ctx)
		sati.text(fmt.tprintf("“%s” will be removed from conversations. Messages will be kept.", label_edit_name),
			{font_size = 14, color = gp.text_muted, wrap_mode = .Words}, ctx)
		{
			sati.box({width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight, alignment = {x = .End}}, nil, ctx)
			if gmail_sidebar_dialog_button("Cancel", gp, "cancel", ctx) {gmail_show_sidebar_dialog(.Manage_Labels)}
			if gmail_sidebar_dialog_button("Remove", gp, "confirm", ctx, primary = true) {gmail_remove_label()}
		}
	case .Subscriptions:
		sati.text("Manage subscriptions", {font_size = 22, color = gp.text}, ctx)
		sati.text("Changes apply to this demo mailbox only.", {font_size = 14, color = gp.text_muted}, ctx)
		seen := make(map[string]bool, context.temp_allocator)
		for &t in threads {
			if t.category != .Promotions || t.trashed || t.spam || seen[t.sender_email] {continue}
			seen[t.sender_email] = true
			sati.box({
				width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight,
				alignment = {x = .Space_Between, y = .Center},
			}, sati.id("subscription", u64(t.id)), ctx)
			sati.text(t.sender, {font_size = 14, color = gp.text}, ctx)
			if gmail_sidebar_dialog_button(t.unsubscribed ? "Resubscribe" : "Unsubscribe", gp, "subscription_toggle", ctx) {
				unsubscribed := !t.unsubscribed
				for &item in threads {
					if item.sender_email == t.sender_email {item.unsubscribed = unsubscribed}
				}
			}
		}
		if len(seen) == 0 {sati.text("No subscriptions in this mailbox.", {font_size = 14, color = gp.text_muted}, ctx)}
		if gmail_sidebar_dialog_button("Done", gp, "done", ctx, primary = true) {sidebar_dialog_open = false}
	}
}
