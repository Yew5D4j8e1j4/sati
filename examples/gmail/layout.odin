package main

import sati "../../src"
import "core:fmt"
import "core:strings"

Gmail_Palette :: struct {
	shell_bg:       sati.RGBA,
	surface:        sati.RGBA,
	row_read_bg:    sati.RGBA,
	surface_hover:  sati.RGBA,
	search_bg:      sati.RGBA,
	nav_active_bg:  sati.RGBA,
	nav_active_fg:  sati.RGBA,
	fab_bg:         sati.RGBA,
	fab_fg:         sati.RGBA,
	primary:        sati.RGBA,
	text:           sati.RGBA,
	text_muted:     sati.RGBA,
	text_subtle:    sati.RGBA,
	checkbox_idle:  sati.RGBA,
	divider:        sati.RGBA,
	border:         sati.RGBA,
	star_gold:      sati.RGBA,
	snackbar_bg:    sati.RGBA,
	snackbar_fg:    sati.RGBA,
	compose_hdr_bg: sati.RGBA,
	compose_hdr_fg: sati.RGBA,
	error_red:      sati.RGBA,
}

gmail_color :: proc(rgb: u32) -> sati.RGBA {
	return sati.color_from_srgb({
		f32((rgb >> 16) & 255) / 255,
		f32((rgb >> 8) & 255) / 255,
		f32(rgb & 255) / 255,
		1,
	})
}

gmail_palette :: proc(dark: bool) -> Gmail_Palette {
	if dark {
		return {
			shell_bg       = gmail_color(0x111111),
			surface        = gmail_color(0x1f1f1f),
			row_read_bg    = gmail_color(0x18191a),
			surface_hover  = gmail_color(0x2f3032),
			search_bg      = gmail_color(0x282a2c),
			nav_active_bg  = gmail_color(0x004a77),
			nav_active_fg  = gmail_color(0xc2e7ff),
			fab_bg         = gmail_color(0xc2e7ff),
			fab_fg         = gmail_color(0x001d35),
			primary        = gmail_color(0x8ab4f8),
			text           = gmail_color(0xe8eaed),
			text_muted     = gmail_color(0xb9bec3),
			text_subtle    = gmail_color(0x8e9499),
			checkbox_idle  = gmail_color(0x8e9499),
			divider        = gmail_color(0x2f3235),
			border         = gmail_color(0x3c4043),
			star_gold      = gmail_color(0xfbbc04),
			snackbar_bg    = gmail_color(0x333538),
			snackbar_fg    = gmail_color(0xf1f3f5),
			compose_hdr_bg = gmail_color(0x2e3033),
			compose_hdr_fg = gmail_color(0xf1f3f5),
			error_red      = gmail_color(0xf28b82),
		}
	}
	return {
		shell_bg       = gmail_color(0xf6f8fc),
		surface        = gmail_color(0xffffff),
		row_read_bg    = gmail_color(0xf2f6fc),
		surface_hover  = gmail_color(0xeaeef6),
		search_bg      = gmail_color(0xe9eef6),
		nav_active_bg  = gmail_color(0xd3e3fd),
		nav_active_fg  = gmail_color(0x041e49),
		fab_bg         = gmail_color(0xc2e7ff),
		fab_fg         = gmail_color(0x001d35),
		primary        = gmail_color(0x0b57d0),
		text           = gmail_color(0x1f1f1f),
		text_muted     = gmail_color(0x444746),
		text_subtle    = gmail_color(0x5e5e5e),
		checkbox_idle  = gmail_color(0xa9adb1),
		divider        = gmail_color(0xeceff3),
		border         = gmail_color(0xe0e5ed),
		star_gold      = gmail_color(0xf4b400),
		snackbar_bg    = gmail_color(0x202124),
		snackbar_fg    = gmail_color(0xffffff),
		compose_hdr_bg = gmail_color(0xf2f6fc),
		compose_hdr_fg = gmail_color(0x1f1f1f),
		error_red      = gmail_color(0xb3261e),
	}
}

gmail_checkbox :: proc(checked: ^bool, subtle: bool, gp: Gmail_Palette, id: sati.ID, ctx: ^sati.Context) -> bool {
	sati.box({
		width         = sati.fixed(28),
		height        = sati.fixed(28),
		alignment     = {x = .Center, y = .Center},
		corner_radius = sati.corners(14),
	}, id, ctx)
	r := sati.interact({}, {}, ctx)
	if r.hovered {
		sati.draw_rect({0, 0, 28, 28}, gp.surface_hover, sati.corners(14), .Local, .Background, ctx)
	}
	if r.activated {
		checked^ = !checked^
	}
	{
		cb_b := [1]sati.Border{{
			width = sati.insets(checked^ ? 0 : 1.5),
			color = checked^ ? gp.primary : (subtle ? gp.checkbox_idle : gp.text_muted),
		}}
		sati.box({
			width         = sati.fixed(16),
			height        = sati.fixed(16),
			color         = checked^ ? gp.primary : sati.RGBA{},
			border        = cb_b[:],
			corner_radius = sati.corners(2),
		}, nil, ctx)
		if checked^ {
			sati.draw_checkmark(sati.RGBA{1, 1, 1, 1}, 2.0, ctx)
		}
	}
	return r.activated
}

gmail_icon_btn :: proc(
	id: sati.ID,
	glyph: string,
	gp: Gmail_Palette,
	ctx: ^sati.Context,
	size: f32 = 36,
	icon_size: u16 = 20,
	fg_override: sati.RGBA = {},
	filled: bool = false,
	tip: string = "",
	disabled: bool = false,
	quiet: bool = false,
) -> bool {
	radius := sati.corners(size * 0.5)
	focus := sati.get_response(id, ctx).focused && !disabled
	outline := [1]sati.Border{{width = sati.insets(focus ? 2 : 0), color = gp.primary}}
	sati.box({
		width         = sati.fixed(size),
		height        = sati.fixed(size),
		alignment     = {x = .Center, y = .Center},
		corner_radius = radius,
		border        = outline[:],
	}, id, ctx)
	r := sati.interact({}, {disabled = disabled}, ctx)
	if r.hovered && !disabled {sati.set_cursor(.Pointer, ctx)}
	if !disabled && (r.hovered || r.held || r.focused) {
		tint := gmail_dark ? sati.RGBA{1, 1, 1, 0.10} : gmail_color(0x202124)
		tint.a = r.held ? 0.15 : (gmail_dark ? 0.10 : 0.06)
		sati.draw_rect({0, 0, size, size}, tint, radius, .Local, .Background, ctx)
	}
	fg := fg_override.a > 0 ? fg_override : gp.text_muted
	if disabled {fg.a *= 0.36}
	if quiet && !r.hovered && !r.focused && !r.held {fg.a *= 0.71}
	draw_ms_icon(glyph, icon_size, fg, filled, ctx)
	if !disabled {
		gmail_icon_tooltip(tip != "" ? tip : gmail_icon_label(glyph, filled), gp, ctx)
	}
	return r.activated
}

gmail_avatar :: proc(initials: string, bg: sati.RGBA, size: f32, ctx: ^sati.Context, with_ring: bool = false) {
	outer := with_ring ? size + 6 : size
	sati.box({
		width         = sati.fixed(outer),
		height        = sati.fixed(outer),
		alignment     = {x = .Center, y = .Center},
		color         = with_ring ? sati.RGBA{0.824, 0.890, 0.988, 1} : sati.RGBA{},
		corner_radius = sati.corners(outer * 0.5),
	}, nil, ctx)
	{
		sati.box({
			width         = sati.fixed(size),
			height        = sati.fixed(size),
			alignment     = {x = .Center, y = .Center},
			color         = bg,
			corner_radius = sati.corners(size * 0.5),
		}, nil, ctx)
		sati.text(initials, {font_size = size >= 34 ? 14 : 12, wrap_mode = .None, color = sati.RGBA{1, 1, 1, 1}}, ctx)
	}
}

gmail_divider :: proc(gp: Gmail_Palette, ctx: ^sati.Context) {
	sati.box({width = sati.grow(), height = sati.fixed(1), color = gp.divider}, nil, ctx)
}

gmail_scrollbar :: proc(gp: Gmail_Palette) -> sati.Scrollbar_Config {
	cfg := sati.DEFAULT_SCROLLBAR
	cfg.thickness = 8
	cfg.border = gmail_scrollbar_border[:]
	cfg.color_track = sati.RGBA{}
	cfg.color_thumb = gmail_dark ? gmail_color(0x5e6267) : gmail_color(0xc1c7cf)
	cfg.color_thumb_hovered = gp.checkbox_idle
	cfg.color_thumb_pressed = gp.text_subtle
	return cfg
}

gmail_scrollbar_border := [1]sati.Border{{}}

Gmail_Scrollbar_State :: struct {
	offset: f32,
	visible_until: f64,
}

gmail_mail_scrollbar :: proc(gp: Gmail_Palette, ctx: ^sati.Context) {
	target := sati.scroll_pane_viewport_id("d_mail_scroll", ctx)
	bounds, ok := sati.previous_bounds(target, ctx)
	if !ok {return}
	info := sati.get_scroll_info(target, ctx)
	if info.content.y <= info.viewport.y {return}
	id :: "d_mail_scrollbar"
	state, _ := sati.element_state(Gmail_Scrollbar_State, target, ctx)
	now := sati.get_frame_time(ctx)
	response := sati.get_response(id, ctx)
	if state != nil && state.offset != info.offset.y {
		state.offset = info.offset.y
		state.visible_until = now + 0.9
		sati.schedule_frame_in(0.9, ctx)
	}
	engaged := response.hovered || response.held
	visible := engaged || (state != nil && now < state.visible_until)
	cfg := gmail_scrollbar(gp)
	cfg.thumb_inset = 2.5
	cfg.thumb_radius = 2
	cfg.color_thumb = visible ? (gmail_dark ? gp.text_subtle : gmail_color(0x989c9f)) : sati.RGBA{}
	cfg.color_thumb_hovered = gmail_dark ? gp.text_subtle : gmail_color(0x898c8d)
	if engaged {
		cfg.color_track = gmail_dark ? gp.surface_hover : gmail_color(0xeff0f1)
	}
	cfg.height = sati.fixed(bounds.height)
	cfg.floating = {
		anchor = .Element, target = target,
		target_alignment = {x = .End, y = .Start},
		self_alignment = {x = .End, y = .Start},
		z_index = 1,
	}
	_ = sati.scrollbar(target, config = cfg, id = id, ctx = ctx)
}

gmail_send_button :: proc(id: sati.ID, gp: Gmail_Palette, ctx: ^sati.Context) -> bool {
	@(static) border := [1]sati.Border{}
	button := sati.button_content({
		height = sati.fixed(36), padding = {left = 22, right = 22},
		alignment = {x = .Center, y = .Center}, corner_radius = sati.corners(18),
		color = gp.primary, border = border[:],
		color_hovered = gp.primary, color_pressed = gp.primary, color_focused = gp.primary,
	}, id, ctx)
	if !button.opened {return false}
	response := button.response
	label_color := gmail_dark ? gp.fab_fg : gp.surface
	if response.hovered || response.focused {
		sati.draw_rect({0, 0, 1, 1}, sati.RGBA{1, 1, 1, 0.14}, sati.corners(18), .Normalized, .Background, ctx)
	}
	sati.text("Send", {font_size = 14, color = label_color}, ctx)
	return response.activated
}

gmail_change_view :: proc(folder: Folder_Kind, label := "") {
	gmail_row_menu_id = -1
	active_folder = folder
	active_label_filter = label
	open_thread_id = -1
	mobile_drawer_open = false
	mobile_tab = 0
	reply_open = false
	clear(&reply_buf)
	clear(&search_buf)
	page_offset = 0
	for &t in threads {t.selected = false}
}

gmail_sidebar_row :: proc(label, glyph: string, mode: Gmail_Sidebar_Mode, gp: Gmail_Palette, id: sati.ID, ctx: ^sati.Context, active := false, count := 0, icon_color := sati.RGBA{}) -> bool {
	bg := active ? gp.nav_active_bg : sati.RGBA{}
	fg := active ? gp.nav_active_fg : gp.text
	if mode == .Compact {
		sati.box({width = sati.grow(), height = sati.fixed(32), alignment = {x = .Center, y = .Center}}, nil, ctx)
		sati.box({
			width = sati.fixed(32), height = sati.fixed(32),
			alignment = {x = .Center, y = .Center}, color = bg, corner_radius = sati.corners(16),
		}, id, ctx)
		r := sati.interact({}, {}, ctx)
		if r.focused || (r.hovered && !active) {
			sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, sati.corners(16), .Normalized, .Background, ctx)
		}
		draw_ms_icon(glyph, 20, fg, active, ctx)
		return r.activated
	}

	radius := mode == .Drawer ? sati.corners(16) : sati.Corner_Radius{0, 16, 16, 0}
	{
		sati.box({
			width            = sati.grow(),
			height           = sati.fixed(32),
			padding          = {left = mode == .Drawer ? 16 : 26, right = 16},
			child_gap        = 18,
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
			color            = bg,
			corner_radius    = radius,
		}, id, ctx)
		r := sati.interact({}, {}, ctx)
		if r.focused || (r.hovered && !active) {
			sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, radius, .Normalized, .Background, ctx)
		}
		draw_ms_icon(glyph, 20, icon_color.a > 0 ? icon_color : fg, active, ctx)
		{
			sati.box({width = sati.grow()}, nil, ctx)
			sati.box({width = sati.percent(1), clip = {horizontal = true}}, nil, ctx)
			sati.text(label, {font_size = 14, wrap_mode = .None, color = fg}, ctx)
		}
		if count > 0 {
			sati.text(fmt.tprintf("%d", count), {font_size = 12, wrap_mode = .None, color = fg}, ctx)
		}
		return r.activated
	}
}

gmail_sidebar_contents :: proc(gp: Gmail_Palette, mode: Gmail_Sidebar_Mode, ctx: ^sati.Context) {
	compact := mode == .Compact
	if mode != .Drawer {
		sati.box({width = sati.grow(), padding = {left = 8}}, nil, ctx)
		sati.box({
			width            = sati.fixed(compact ? 56 : 142),
			height           = sati.fixed(56),
			padding          = {left = compact ? 0 : 16, right = compact ? 0 : 20},
			child_gap        = 16,
			layout_direction = .LeftToRight,
			alignment        = {x = compact ? .Center : .Start, y = .Center},
			color            = gp.fab_bg,
			corner_radius    = sati.corners(16),
		}, "compose_fab", ctx)
		r := sati.interact({}, {}, ctx)
		if r.hovered || r.focused {
			sati.draw_rect({0, 0, 1, 1}, sati.RGBA{0, 0, 0, 0.05}, sati.corners(16), .Normalized, .Background, ctx)
		}
		if r.activated {gmail_open_compose_new()}
		draw_ms_icon(ICON_EDIT, 24, gp.fab_fg, false, ctx)
		if !compact {sati.text("Compose", {font_size = 14, wrap_mode = .None, color = gp.fab_fg}, ctx)}
	} else {
		sati.box({
			width            = sati.grow(),
			padding          = {left = 16, right = 16, top = 14, bottom = 10},
			child_gap        = 10,
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
		}, "drawer_hdr", ctx)
		{
			sati.box({width = sati.fixed(26), height = sati.fixed(20)}, nil, ctx)
			draw_gmail_logo(ctx)
		}
		sati.text("Gmail", {font_size = 20, wrap_mode = .None, color = gp.text}, ctx)
	}

	{
		sati.box({
			width = sati.grow(), padding = {right = mode == .Expanded ? 16 : 0},
			layout_direction = .TopToBottom, child_gap = mode == .Drawer ? 1 : 0,
		}, "folders", ctx)
		for item in GMAIL_MAIN_FOLDERS {
			gmail_sidebar_folder(item, mode, gp, ctx)
		}
		if gmail_sidebar_row(more_expanded ? "Less" : "More", more_expanded ? ICON_EXPAND_LESS : ICON_EXPAND_MORE,
			mode, gp, "nav_more", ctx) {more_expanded = !more_expanded}
		if more_expanded {
			for item in GMAIL_MORE_FOLDERS {
				gmail_sidebar_folder(item, mode, gp, ctx)
			}
			if mode == .Expanded {
				if gmail_sidebar_row("Manage subscriptions", ICON_UNSUBSCRIBE, mode, gp, "nav_subscriptions", ctx) {
					gmail_show_sidebar_dialog(.Subscriptions)
				}
				if gmail_sidebar_row("Manage labels", ICON_SETTINGS, mode, gp, "nav_manage_labels", ctx) {
					gmail_show_sidebar_dialog(.Manage_Labels)
				}
				if gmail_sidebar_row("Create new label", ICON_ADD, mode, gp, "nav_create_label", ctx) {
					gmail_show_sidebar_dialog(.Create_Label)
				}
			}
		}
	}

	if compact {return}
	{
		sati.box({width = sati.grow(), padding = {right = mode == .Expanded ? 16 : 0}, layout_direction = .TopToBottom}, "labels", ctx)
		{
			sati.box({
				width            = sati.grow(),
				padding          = {left = mode == .Drawer ? 16 : 26, right = 2, top = 8, bottom = 4},
				layout_direction = .LeftToRight,
				alignment        = {x = .Space_Between, y = .Center},
			}, "labels_hdr", ctx)
			sati.text("Labels", {font_size = 16, wrap_mode = .None, color = gp.text}, ctx)
			if gmail_icon_btn("labels_add", ICON_ADD, gp, ctx, 30, 19, gp.text_muted) {
				gmail_show_sidebar_dialog(.Create_Label)
			}
		}
		for label, i in account_labels[active_account] {
			active := active_label_filter == label.name
			if gmail_sidebar_row(label.name, ICON_LABEL, mode, gp, sati.id("label", u64(i)), ctx,
				active, icon_color = gmail_color(label.color)) {
				gmail_change_view(active_folder, active ? "" : label.name)
			}
		}
	}
}

gmail_category_tab :: proc(
	title: string,
	glyph: string,
	cat: Category_Kind,
	accent: sati.RGBA,
	gp: Gmail_Palette,
	id: sati.ID,
	ctx: ^sati.Context,
) {
	active := active_category == cat && active_label_filter == ""
	{
		sati.box({
			width            = sati.grow(),
			height           = sati.fixed(48),
			padding          = {left = 8, right = 8},
			layout_direction = .TopToBottom,
			alignment        = {x = .Start, y = .Center},
		}, id, ctx)
		r := sati.interact({}, {}, ctx)
		if r.hovered && !active {
			sati.draw_rect({0, 0, 1, 1}, gp.row_read_bg, {}, .Normalized, .Background, ctx)
		}
		if r.activated {
			gmail_change_view(.Inbox)
			active_category = cat
		}
		{
			sati.box({width = sati.grow(), height = sati.grow(), padding = {left = 8}, child_gap = 14, layout_direction = .LeftToRight, alignment = {y = .Center}}, nil, ctx)
			draw_ms_icon(glyph, 19, active ? accent : gp.text_muted, active, ctx)
			sati.text(title, {font_size = 14, wrap_mode = .None, color = active ? accent : gp.text_muted}, ctx)
		}
		if active {
			sati.box({width = sati.grow(), height = sati.fixed(3), color = accent, corner_radius = {3, 3, 0, 0}}, nil, ctx)
		}
	}
}

gmail_collect_matching :: proc(query: string, out: ^[dynamic]^Email_Thread) {
	clear(out)
	for &t in threads {
		if gmail_matches_filter(&t, query) {
			append(out, &t)
		}
	}
}

gmail_collect_selected_ids :: proc(matched: []^Email_Thread, out: ^[dynamic]int) {
	clear(out)
	for t in matched {
		if t.selected {append(out, t.id)}
	}
}

gmail_reading_pane :: proc(t: ^Email_Thread, gp: Gmail_Palette, is_mobile: bool, ctx: ^sati.Context) {
	{
		sati.box({
			width            = sati.grow(),
			height           = sati.fixed(48),
			padding          = {left = 10, right = 14},
			child_gap        = 4,
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
		}, "read_toolbar", ctx)

		if gmail_icon_btn("back_btn", ICON_ARROW_BACK, gp, ctx) {
			open_thread_id = -1
			reply_open = false
		}
		if gmail_icon_btn("read_archive", ICON_ARCHIVE, gp, ctx) {
			ids := [1]int{t.id}
			gmail_archive_threads(ids[:])
		}
		if gmail_icon_btn("read_report", ICON_REPORT, gp, ctx, filled = t.spam) {
			ids := [1]int{t.id}
			gmail_set_spam(ids[:], !t.spam)
		}
		if gmail_icon_btn("read_trash", ICON_DELETE, gp, ctx) {
			ids := [1]int{t.id}
			gmail_trash_threads(ids[:])
		}
		if gmail_icon_btn("read_unread", ICON_MARK_UNREAD, gp, ctx) {
			ids := [1]int{t.id}
			gmail_mark_unread_threads(ids[:], true)
		}
		if gmail_icon_btn("read_snooze", ICON_SCHEDULE, gp, ctx) {
			ids := [1]int{t.id}
			gmail_snooze_threads(ids[:])
		}
		{sati.box({width = sati.grow()}, nil, ctx)}
		if gmail_icon_btn("read_star", ICON_STAR, gp, ctx, 36, 20, t.starred ? gp.star_gold : gp.text_muted, t.starred) {
			t.starred = !t.starred
		}
	}

	gmail_divider(gp, ctx)

	{
		read_scroll := sati.Scroll_Pane_Config{
			width             = sati.grow(),
			height            = sati.grow(),
			padding           = {left = is_mobile ? 16 : 28, right = is_mobile ? 16 : 28, top = 16, bottom = 24},
			child_gap         = 18,
			layout_direction  = .TopToBottom,
			scroll            = {vertical = true},
			scroll_bar        = !is_mobile,
			scroll_bar_config = gmail_scrollbar(gp),
		}
		sati.scroll_pane(read_scroll, "read_scroll", ctx)

		{
			sati.box({
				width            = sati.grow(),
				child_gap        = 10,
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
			}, "read_subject_row", ctx)
			{
				sati.box({width = sati.grow()}, nil, ctx)
				sati.text(t.subject, {font_size = is_mobile ? 18 : 22, wrap_mode = .Words, color = gp.text}, ctx)
			}
			if t.label != "" {
				sati.box({
					width         = sati.fit(max = 128),
					padding       = {left = 8, right = 8, top = 3, bottom = 3},
					color         = gp.row_read_bg,
					clip          = {horizontal = true},
					corner_radius = sati.corners(4),
				}, nil, ctx)
				sati.text(t.label, {font_size = 11, wrap_mode = .None, color = t.label_color}, ctx)
			}
		}

		{
			sati.box({
				width            = sati.grow(),
				child_gap        = 12,
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
			}, "read_sender", ctx)
			gmail_avatar(t.initials, t.avatar_color, 40, ctx)
			{
				sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 2}, nil, ctx)
				sati.text(
					fmt.tprintf("%s  <%s>", t.sender, t.sender_email),
					{font_size = 14, wrap_mode = .Words, color = gp.text},
					ctx,
				)
				sati.text(fmt.tprintf("to %s · %s", t.recipient != "" ? t.recipient : "me", t.time), {font_size = 12, color = gp.text_muted}, ctx)
			}
		}

		if t.fixture_format != .Plain {
			gmail_render_fixture_body(t, gp, ctx)
		} else if is_mobile {
			// Read-only text inputs scroll horizontally; use the wrapping text
			// node on phones so the entire message is readable in one column.
			sati.text(t.body, {font_size = 14, wrap_mode = .Words, color = gp.text}, ctx)
		} else {
			sel_cfg := sati.Selectable_Text_Config{
				width     = sati.grow(),
				padding   = sati.insets(2),
				font_size = 14,
				color     = gp.text,
				multiline = true,
			}
			_ = sati.selectable_text(t.body, sel_cfg, "read_body", ctx)
		}

		for rep, ridx in t.replies {
			rep_borders := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
			sati.box({
				width            = sati.grow(),
				padding          = sati.insets(14),
				child_gap        = 8,
				layout_direction = .TopToBottom,
				color            = gp.row_read_bg,
				border           = rep_borders[:],
				corner_radius    = sati.corners(12),
			}, sati.id("reply_card", u64(ridx)), ctx)
			sati.text(fmt.tprintf("%s <%s> · %s", rep.sender, rep.email, rep.time), {font_size = 12, color = gp.text_muted}, ctx)
			sati.text(rep.body, {font_size = 14, wrap_mode = .Words, color = gp.text}, ctx)
		}

		if !reply_open {
			sati.box({
				width            = sati.grow(),
				child_gap        = 10,
				layout_direction = .LeftToRight,
			}, "reply_fwd_btns", ctx)
			{
				btn_b := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
				rcfg := sati.DEFAULT_BUTTON
				rcfg.corner_radius = sati.corners(18)
				rcfg.padding = {left = 18, right = 18, top = 8, bottom = 8}
				rcfg.border = btn_b[:]
				rcfg.color = gp.surface
				if sati.button("Reply", rcfg, "open_reply_btn", ctx) {
					reply_open = true
				}
			}
			{
				btn_b := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
				fcfg := sati.DEFAULT_BUTTON
				fcfg.corner_radius = sati.corners(18)
				fcfg.padding = {left = 18, right = 18, top = 8, bottom = 8}
				fcfg.border = btn_b[:]
				fcfg.color = gp.surface
				if sati.button("Forward", fcfg, "open_fwd_btn", ctx) {
					if compose_open {gmail_close_compose_save_draft()}
					// Use the thread ID after saving a draft, which can grow threads.
					thread := gmail_find_thread(open_thread_id)
					gmail_open_compose_new()
					append(&compose_subj_buf, ..transmute([]u8)fmt.tprintf("Fwd: %s", thread.subject))
					append(&compose_body_buf, ..transmute([]u8)thread.body)
				}
			}
		} else {
			rep_box_borders := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
			sati.box({
				width            = sati.grow(),
				padding          = sati.insets(14),
				child_gap        = 10,
				layout_direction = .TopToBottom,
				border           = rep_box_borders[:],
				corner_radius    = sati.corners(12),
			}, "reply_composer", ctx)
			sati.text(fmt.tprintf("Reply to %s <%s>", t.sender, t.sender_email), {font_size = 12, color = gp.text_muted}, ctx)
			rcfg := sati.DEFAULT_TEXT_INPUT
			rcfg.width = sati.grow()
			rcfg.height = sati.fixed(84)
			rcfg.multiline = true
			rcfg.placeholder = "Write your reply..."
			_ = sati.text_input(&reply_buf, rcfg, "reply_input", ctx)
			{
				sati.box({width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight, alignment = {x = .Space_Between, y = .Center}}, nil, ctx)
				if gmail_icon_btn("reply_discard", ICON_DELETE, gp, ctx) {
					clear(&reply_buf)
					reply_open = false
				}
				if gmail_send_button("reply_send", gp, ctx) {
					gmail_send_reply(t.id)
				}
			}
		}
	}
}

gmail_compose_fields :: proc(gp: Gmail_Palette, is_mobile: bool, ctx: ^sati.Context) {
	if compose_error != "" {
		sati.box({
			width         = sati.grow(),
			padding       = {left = 10, right = 10, top = 6, bottom = 6},
			color         = gp.row_read_bg,
			corner_radius = sati.corners(6),
		}, nil, ctx)
		sati.text(compose_error, {font_size = 12, color = gp.error_red}, ctx)
	}

	noborder := [1]sati.Border{{width = sati.insets(0), color = sati.RGBA{}}}
	{
		sati.box({width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight, alignment = {y = .Center}}, nil, ctx)
		sati.text("To", {font_size = 13, color = gp.text_muted}, ctx)
		to_cfg := sati.DEFAULT_TEXT_INPUT
		to_cfg.width = sati.grow()
		to_cfg.border = noborder[:]
		to_cfg.color = sati.RGBA{}
		to_cfg.text_color = gp.text
		to_cfg.placeholder = "Recipients"
		_ = sati.text_input(&compose_to_buf, to_cfg, "comp_to", ctx)
	}
	gmail_divider(gp, ctx)

	{
		sati.box({width = sati.grow(), child_gap = 8, layout_direction = .LeftToRight, alignment = {y = .Center}}, nil, ctx)
		subj_cfg := sati.DEFAULT_TEXT_INPUT
		subj_cfg.width = sati.grow()
		subj_cfg.border = noborder[:]
		subj_cfg.color = sati.RGBA{}
		subj_cfg.text_color = gp.text
		subj_cfg.placeholder = "Subject"
		_ = sati.text_input(&compose_subj_buf, subj_cfg, "comp_subj", ctx)
	}
	gmail_divider(gp, ctx)

	body_cfg := sati.DEFAULT_TEXT_INPUT
	body_cfg.width = sati.grow()
	// Leave room for the dock header, fields, actions and optional validation.
	dock_chrome_height: f32 = compose_error == "" ? 210 : 248
	body_cfg.height = is_mobile ? sati.grow() : sati.fixed(clamp(sati.get_viewport_size(ctx).y - dock_chrome_height, 32, 210))
	body_cfg.border = noborder[:]
	body_cfg.color = sati.RGBA{}
	body_cfg.text_color = gp.text
	body_cfg.multiline = true
	body_cfg.placeholder = "Compose email"
	_ = sati.text_input(&compose_body_buf, body_cfg, "comp_body", ctx)

	{
		sati.box({
			width            = sati.grow(),
			layout_direction = .LeftToRight,
			child_gap        = 8,
			alignment        = {x = .Space_Between, y = .Center},
		}, "comp_actions", ctx)
		{
			sati.box({layout_direction = .LeftToRight, child_gap = 8, alignment = {y = .Center}}, nil, ctx)
			if gmail_send_button("comp_send", gp, ctx) {
				gmail_send_compose()
			}
			if gmail_icon_btn("comp_attach", ICON_ATTACH_FILE, gp, ctx) {
				gmail_show_snackbar("Attachments are unavailable in this demo.")
			}
		}
		if gmail_icon_btn("comp_discard", ICON_DELETE, gp, ctx) {
			gmail_discard_compose()
		}
	}
}

gmail_menu_item :: proc(label: string, gp: Gmail_Palette, ctx: ^sati.Context, glyph := "") -> bool {
	sati.box({
		width = sati.grow(), height = sati.fixed(32),
		padding = {left = 12, right = 12}, alignment = {y = .Center},
		layout_direction = .LeftToRight, child_gap = 12,
	}, label, ctx)
	response := sati.interact({}, {}, ctx)
	if response.hovered || response.focused {
		sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, sati.corners(4), .Normalized, .Background, ctx)
	}
	if glyph != "" {draw_ms_icon(glyph, 18, gp.text_muted, ctx = ctx)}
	sati.text(label, {font_size = 14, wrap_mode = .None, color = gp.text}, ctx)
	return response.activated
}

gmail_open_message :: proc(t: ^Email_Thread) {
	if t.is_draft {
		pending_draft_id = t.id
		return
	}
	t.unread = false
	open_thread_id = t.id
	reply_open = false
	clear(&reply_buf)
}

gmail_account_button :: proc(gp: Gmail_Palette, ctx: ^sati.Context) -> bool {
	sati.box({width = sati.fixed(36), height = sati.fixed(36), alignment = {x = .Center, y = .Center}}, "account_button", ctx)
	response := sati.interact({}, {}, ctx)
	if response.hovered {
		sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, sati.corners(18), .Normalized, .Background, ctx)
	}
	gmail_avatar(demo_accounts[active_account].initial, gp.primary, 30, ctx)
	return response.activated
}

render_frame :: proc(ctx: ^sati.Context = nil) {
	demo_init(ctx)
	demo_page_switcher(ctx)
	if demo_active_tab == 1 {
		render_widgets_playground(ctx)
		return
	}
	gmail_tick_snackbar(ctx)

	gp := gmail_palette(gmail_dark)
	if active_account < 0 {
		gmail_sign_in(ctx)
		return
	}
	switch_account := false
	safe := sati.get_safe_area_insets(ctx)
	kb := sati.get_keyboard_inset(ctx)
	viewport := sati.get_viewport_size(ctx)
	is_mobile := viewport.x - safe.left - safe.right < 840
	menu_cfg := sati.DEFAULT_POPOVER
	menu_cfg.color = gp.surface
	menu_cfg.corner_radius = sati.corners(8)
	menu_cfg.child_gap = 0
	menu_border := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
	menu_cfg.border = menu_border[:]

	query := strings.clone(strings.trim_space(string(search_buf[:])), context.temp_allocator)
	matched := make([dynamic]^Email_Thread, 0, len(threads), context.temp_allocator)
	gmail_collect_matching(query, &matched)
	page_offset = min(page_offset, max(len(matched) - 1, 0) / PAGE_SIZE * PAGE_SIZE)
	sel_ids := make([dynamic]int, 0, len(matched), context.temp_allocator)
	gmail_collect_selected_ids(matched[:], &sel_ids)

	root_pad := sati.Insets{
		left   = safe.left,
		top    = safe.top,
		right  = safe.right,
		bottom = safe.bottom + kb,
	}

	{
		sati.box({
			width            = sati.grow(),
			height           = sati.grow(),
			padding          = root_pad,
			layout_direction = .TopToBottom,
			color            = gp.shell_bg,
		}, "gmail_root", ctx)

		if is_mobile {
			// ==================== ANDROID GMAIL LAYOUT ====================
			if compose_open {
				sati.box({
					width            = sati.grow(),
					height           = sati.grow(),
					padding          = sati.insets(12),
					child_gap        = 10,
					layout_direction = .TopToBottom,
					color            = gp.surface,
				}, "mobile_compose", ctx)
				{
					sati.box({width = sati.grow(), height = sati.fixed(48), layout_direction = .LeftToRight, alignment = {y = .Center}, child_gap = 8}, nil, ctx)
					if gmail_icon_btn("m_comp_back", ICON_ARROW_BACK, gp, ctx) {
						gmail_close_compose_save_draft()
					}
					{
						sati.box({width = sati.grow()}, nil, ctx)
						sati.text("Compose", {font_size = 18, color = gp.text}, ctx)
					}
					if gmail_icon_btn("m_comp_send", ICON_SEND, gp, ctx, 36, 20, gp.primary) {
						gmail_send_compose()
					}
				}
				gmail_compose_fields(gp, true, ctx)
			} else if open_thread := gmail_find_thread(open_thread_id); open_thread != nil {
				sati.box({
					width            = sati.grow(),
					height           = sati.grow(),
					layout_direction = .TopToBottom,
					color            = gp.surface,
				}, "mobile_read_wrap", ctx)
				gmail_reading_pane(open_thread, gp, true, ctx)
			} else {
				if len(sel_ids) > 0 {
					sati.box({
						width            = sati.grow(),
						height           = sati.fixed(56),
						padding          = {left = 10, right = 10},
						child_gap        = 8,
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
						color            = gp.nav_active_bg,
					}, "m_sel_bar", ctx)
					if gmail_icon_btn("m_sel_clear", ICON_ARROW_BACK, gp, ctx, 36, 20, gp.nav_active_fg) {
						for &t in threads {t.selected = false}
					}
					{
						sati.box({width = sati.grow()}, nil, ctx)
						sati.text(fmt.tprintf("%d", len(sel_ids)), {font_size = 18, color = gp.nav_active_fg}, ctx)
					}
					if gmail_icon_btn("m_sel_arch", ICON_ARCHIVE, gp, ctx, 36, 20, gp.nav_active_fg) {
						gmail_archive_threads(sel_ids[:])
					}
					if gmail_icon_btn("m_sel_trash", ICON_DELETE, gp, ctx, 36, 20, gp.nav_active_fg) {
						gmail_trash_threads(sel_ids[:])
					}
					if gmail_icon_btn("m_sel_read", ICON_MARK_READ, gp, ctx, 36, 20, gp.nav_active_fg) {
						gmail_mark_unread_threads(sel_ids[:], false)
					}
				} else {
					sati.box({
						width   = sati.grow(),
						padding = {left = 14, right = 14, top = 8, bottom = 6},
					}, "m_search_wrap", ctx)
					{
						sati.box({
							width            = sati.grow(),
							height           = sati.fixed(48),
							padding          = {left = 6, right = 10},
							child_gap        = 6,
							layout_direction = .LeftToRight,
							alignment        = {y = .Center},
							color            = gp.search_bg,
							corner_radius    = sati.corners(24),
						}, "m_search_pill", ctx)
						if gmail_icon_btn("m_menu_btn", ICON_MENU, gp, ctx, 38, 22, gp.text) {
							mobile_drawer_open = true
						}
						noborder := [1]sati.Border{{width = sati.insets(0), color = sati.RGBA{}}}
						scfg := sati.DEFAULT_TEXT_INPUT
						scfg.width = sati.grow()
						scfg.height = sati.fixed(34)
						scfg.color = sati.RGBA{}
						scfg.border = noborder[:]
						scfg.text_color = gp.text
						scfg.placeholder = "Search in mail"
						_ = sati.text_input(&search_buf, scfg, "m_search_input", ctx)
						if len(search_buf) > 0 {
							if gmail_icon_btn("m_search_clr", ICON_CLOSE, gp, ctx, 32, 18) {
								clear(&search_buf)
							}
						}
						if gmail_icon_btn("m_theme_btn", gmail_dark ? ICON_LIGHT_MODE : ICON_DARK_MODE, gp, ctx, 32, 18) {
							gmail_dark = !gmail_dark
							sati.set_theme(gmail_dark ? .Dark : .Light, ctx = ctx)
						}
						switch_account = gmail_account_button(gp, ctx)
					}
				}

				if mobile_tab == 1 {
					sati.box({
						width            = sati.grow(),
						height           = sati.grow(),
						padding          = sati.insets(24),
						child_gap        = 12,
						layout_direction = .TopToBottom,
						alignment        = {x = .Center, y = .Center},
					}, "m_meet_view", ctx)
					draw_ms_icon(ICON_VIDEOCAM, 48, gp.primary, false, ctx)
					sati.text("Google Meet", {font_size = 20, color = gp.text}, ctx)
					sati.text("Offline demo — switch to Mail to browse conversations.", {font_size = 13, wrap_mode = .Words, color = gp.text_muted}, ctx)
				} else {
					{
						sati.box({
							width   = sati.grow(),
							padding = {left = 16, right = 16, top = 6, bottom = 6},
						}, "m_folder_hdr", ctx)
						hdr_text := query != "" ? fmt.tprintf("Search results (%d)", len(matched)) : (active_label_filter != "" ? active_label_filter : fmt.tprintf("%v", active_folder))
						sati.text(hdr_text, {font_size = 12, color = gp.text_muted}, ctx)
					}

					{
						m_scroll := sati.Scroll_Pane_Config{
							width             = sati.grow(),
							height            = sati.grow(),
							layout_direction  = .TopToBottom,
							scroll            = {vertical = true},
							scroll_bar        = false,
						}
						sati.scroll_pane(m_scroll, "m_mail_scroll", ctx)
						for t in matched {
							row_bg := t.selected ? gp.nav_active_bg : gp.surface
							{
								sati.box({
									width            = sati.grow(),
									padding          = {left = 14, right = 14, top = 12, bottom = 12},
									child_gap        = 14,
									layout_direction = .LeftToRight,
									alignment        = {y = .Start},
									color            = row_bg,
								}, sati.id("m_row", u64(t.id)), ctx)
								row_r := sati.interact({}, {}, ctx)

								av_clicked := false
								{
									sati.box({
										width         = sati.fixed(40),
										height        = sati.fixed(40),
										alignment     = {x = .Center, y = .Center},
										color         = t.selected ? gp.primary : t.avatar_color,
										corner_radius = sati.corners(20),
									}, sati.id("m_av", u64(t.id)), ctx)
									av_r := sati.interact({}, {}, ctx)
									av_clicked = av_r.activated
									if av_clicked {t.selected = !t.selected}
									if t.selected {
										sati.draw_checkmark(sati.RGBA{1, 1, 1, 1}, 2.2, ctx)
									} else {
										sati.text(t.initials, {font_size = 14, color = sati.RGBA{1, 1, 1, 1}}, ctx)
									}
								}

								{
									sati.box({width = sati.grow()}, nil, ctx)
									sati.box({width = sati.percent(1), layout_direction = .TopToBottom, child_gap = 2, clip = {horizontal = true}}, nil, ctx)
									{
										sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 6, alignment = {y = .Center}}, nil, ctx)
										{
											sati.box({width = sati.grow()}, nil, ctx)
											sati.box({width = sati.percent(1), clip = {horizontal = true}}, nil, ctx)
											sati.text(t.sender, {font_size = 15, wrap_mode = .None, color = t.unread ? gp.text : gp.text_muted}, ctx)
										}
										sati.text(t.time, {font_size = 12, wrap_mode = .None, color = t.unread ? gp.primary : gp.text_muted}, ctx)
									}
									{
										sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 6, alignment = {y = .Center}}, nil, ctx)
										{
											sati.box({width = sati.grow()}, nil, ctx)
											sati.box({width = sati.percent(1), clip = {horizontal = true}}, nil, ctx)
											sati.text(t.subject, {font_size = 13, wrap_mode = .None, color = t.unread ? gp.text : gp.text_muted}, ctx)
										}
								star_clicked := gmail_icon_btn(sati.id("m_star", u64(t.id)), ICON_STAR, gp, ctx, 28, 19, t.starred ? gp.star_gold : gp.checkbox_idle, t.starred)
								if star_clicked {t.starred = !t.starred}
								if row_r.activated && !av_clicked && !star_clicked {
									if len(sel_ids) > 0 {
										t.selected = !t.selected
									} else {
										gmail_open_message(t)
											}
										}
									}
									sati.text(t.snippet, {font_size = 13, wrap_mode = .None, color = gp.text_subtle}, ctx)
								}
							}
						}
					}
				}

				{
					sati.box({
						width            = sati.grow(),
						height           = sati.fixed(60),
						layout_direction = .LeftToRight,
						color            = gp.row_read_bg,
					}, "m_bottom_nav", ctx)
					{
						sati.box({width = sati.grow(weight = 1), height = sati.grow(), alignment = {x = .Center, y = .Center}, child_gap = 2, layout_direction = .TopToBottom}, "m_nav_mail", ctx)
						r := sati.interact({}, {}, ctx)
						if r.activated {mobile_tab = 0}
						draw_ms_icon(ICON_MAIL, 22, mobile_tab == 0 ? gp.nav_active_fg : gp.text_muted, mobile_tab == 0, ctx)
						sati.text(fmt.tprintf("Mail (%d)", gmail_unread_count(.Inbox)), {font_size = 11, color = mobile_tab == 0 ? gp.nav_active_fg : gp.text_muted}, ctx)
					}
					{
						sati.box({width = sati.grow(weight = 1), height = sati.grow(), alignment = {x = .Center, y = .Center}, child_gap = 2, layout_direction = .TopToBottom}, "m_nav_meet", ctx)
						r := sati.interact({}, {}, ctx)
						if r.activated {mobile_tab = 1}
						draw_ms_icon(ICON_VIDEOCAM, 22, mobile_tab == 1 ? gp.nav_active_fg : gp.text_muted, mobile_tab == 1, ctx)
						sati.text("Meet", {font_size = 11, color = mobile_tab == 1 ? gp.nav_active_fg : gp.text_muted}, ctx)
					}
				}

				{
					sati.box({
						padding          = {left = 16, right = 20, top = 14, bottom = 14},
						child_gap        = 10,
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
						color            = gp.fab_bg,
						corner_radius    = sati.corners(16),
						floating         = {
							anchor            = .Viewport,
							target_alignment  = {x = .End, y = .End},
							self_alignment    = {x = .End, y = .End},
							offset            = {-16, -(74 + safe.bottom + kb)},
							z_index           = 35,
							clamp_to_viewport = true,
						},
					}, "m_compose_fab", ctx)
					r := sati.interact({}, {}, ctx)
					if r.activated {gmail_open_compose_new()}
					draw_ms_icon(ICON_EDIT, 20, gp.fab_fg, false, ctx)
					sati.text("Compose", {font_size = 14, color = gp.fab_fg}, ctx)
				}

				if mobile_drawer_open {
					{
						sati.box({
							width           = sati.grow(),
							height          = sati.grow(),
							color           = sati.RGBA{0, 0, 0, 0.45},
							pointer_blocker = true,
							floating        = {anchor = .Viewport, z_index = 55},
						}, "m_drawer_scrim", ctx)
						r := sati.interact({}, {}, ctx)
						if r.activated {mobile_drawer_open = false}
					}
					{
						sati.box({
							width            = sati.fixed(280),
							height           = sati.grow(),
							padding          = {left = 12, right = 12, top = safe.top + 8, bottom = safe.bottom + 12},
							child_gap        = 12,
							layout_direction = .TopToBottom,
							color            = gp.surface,
							pointer_blocker  = true,
							floating         = {anchor = .Viewport, z_index = 60},
						}, "m_drawer", ctx)
						gmail_sidebar_contents(gp, .Drawer, ctx)
					}
				}
			}
		} else {
			// Desktop Gmail layout
			{
				brand_width :: 198
				toolbar_padding :: 12
				toolbar_gap :: 4
				// Reserve the fixed controls and let the search pill use the
				// remaining width before the spacer, up to Gmail's cap.
				fixed_width :: 2 * toolbar_padding + 8 * toolbar_gap + 40 + brand_width + 4 * 38 + 36
				search_width := min(720, viewport.x - safe.left - safe.right - fixed_width)
				sati.box({
					width            = sati.grow(),
					height           = sati.fixed(64),
					padding          = {left = toolbar_padding, right = toolbar_padding},
					child_gap        = toolbar_gap,
					layout_direction = .LeftToRight,
					alignment        = {y = .Center},
				}, "d_top_bar", ctx)

				if gmail_icon_btn("d_menu_btn", ICON_MENU, gp, ctx, 40, 22, gp.text_muted) {
					sidebar_open = !sidebar_open
				}

				{
					sati.box({
						width            = sati.fixed(brand_width),
						padding          = {left = 6, right = 8},
						child_gap        = 10,
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
					}, "d_brand", ctx)
					{
						sati.box({width = sati.fixed(30), height = sati.fixed(22)}, nil, ctx)
						draw_gmail_logo(ctx)
					}
					sati.text("Gmail", {font_size = 22, wrap_mode = .None, color = gp.text_muted}, ctx)
				}

				// "Ask Gmail" Search Pill
				{
					sati.box({
						width            = sati.fixed(search_width),
						height           = sati.fixed(48),
						padding          = {left = 8, right = 8},
						child_gap        = 4,
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
						color            = gp.search_bg,
						corner_radius    = sati.corners(24),
					}, "d_search_pill", ctx)

					focus_search := gmail_icon_btn("d_search_icon", ICON_SEARCH, gp, ctx, 36, 20, gp.text_muted) ||
						sati.shortcut_pressed(.K, {.Ctrl}, ctx)
					noborder := [1]sati.Border{{width = sati.insets(0), color = sati.RGBA{}}}
					scfg := sati.DEFAULT_TEXT_INPUT
					scfg.width = sati.grow()
					scfg.height = sati.fixed(34)
					scfg.color = sati.RGBA{}
					scfg.border = noborder[:]
					scfg.text_color = gp.text
					scfg.font_size = 16
					scfg.placeholder = "Ask Gmail"
					_ = sati.text_input(&search_buf, scfg, "d_search_input", ctx)
					if focus_search {sati.set_focus("d_search_input", ctx = ctx)}

					if len(search_buf) > 0 {
						if gmail_icon_btn("d_search_clear", ICON_CLOSE, gp, ctx, 34, 18) {
							clear(&search_buf)
						}
					}
					if gmail_icon_btn("d_search_tune", ICON_TUNE, gp, ctx, 36, 20, gp.text_muted, tip = "Show search options") {
						search_options_open = !search_options_open
					}
					if search_options_open {
						menu := sati.popover(&search_options_open, "d_search_tune", menu_cfg, "search_options", ctx)
						if menu.opened && search_options_open {
							filters := [?]struct{label, query: string}{
								{"Unread", "is:unread"}, {"Starred", "is:starred"}, {"Spam", "in:spam"}, {"Trash", "in:trash"},
							}
							for filter in filters {
								if gmail_menu_item(filter.label, gp, ctx) {
									clear(&search_buf)
									append(&search_buf, ..transmute([]u8)filter.query)
									search_options_open = false
								}
							}
						}
					}
				}

				{sati.box({width = sati.grow()}, nil, ctx)}

				if gmail_icon_btn("d_help", ICON_HELP, gp, ctx, 38, 22, gp.text_muted) {
					gmail_show_snackbar("Ctrl+K focuses search. Use Tab and Enter to operate controls.")
				}
				if gmail_icon_btn("d_settings", ICON_SETTINGS, gp, ctx, 38, 22, gp.text_muted) {
					gmail_dark = !gmail_dark
					sati.set_theme(gmail_dark ? .Dark : .Light, ctx = ctx)
				}
				// Gemini Sparkle Button
				{
					sati.box({
						width         = sati.fixed(38),
						height        = sati.fixed(38),
						alignment     = {x = .Center, y = .Center},
						corner_radius = sati.corners(19),
					}, "d_gemini", ctx)
					gr := sati.interact({}, {}, ctx)
					if gr.activated {gmail_show_snackbar("Gemini is unavailable offline.")}
					if gr.hovered {
						sati.set_cursor(.Pointer, ctx)
						sati.draw_rect({0, 0, 38, 38}, gp.surface_hover, sati.corners(19), .Local, .Background, ctx)
					}
					{
						sati.box({width = sati.fixed(20), height = sati.fixed(20)}, nil, ctx)
						draw_gemini_sparkle(ctx)
					}
					gmail_icon_tooltip("Ask Gemini", gp, ctx)
				}
				if gmail_icon_btn("d_apps", ICON_APPS, gp, ctx, 38, 22, gp.text_muted) {
					gmail_show_snackbar("Google apps are unavailable offline.")
				}
				switch_account = gmail_account_button(gp, ctx)
			}

			// Desktop Main Body: Animated Sidebar + Center White Card + Right Companion Rail
			{
				sati.box({
					width            = sati.grow(),
					height           = sati.grow(),
					padding          = {bottom = 12},
					layout_direction = .LeftToRight,
				}, "d_body", ctx)

				gmail_desktop_sidebar(gp, viewport, ctx)

				// Center White Mail Card
				{
					card_b := [1]sati.Border{{width = sati.insets(gmail_dark ? 1 : 0), color = gp.border}}
					sati.box({
						width            = sati.grow(),
						height           = sati.grow(),
						layout_direction = .TopToBottom,
						color            = gp.surface,
						border           = card_b[:],
						corner_radius    = sati.corners(16),
						clip             = {horizontal = true, vertical = true},
					}, "d_mail_card", ctx)

					if open_thread := gmail_find_thread(open_thread_id); open_thread != nil {
						gmail_reading_pane(open_thread, gp, false, ctx)
					} else {
						// Toolbar
						{
							sati.box({
								width            = sati.grow(),
								height           = sati.fixed(48),
								padding          = {left = 12, right = 14},
								child_gap        = 2,
								layout_direction = .LeftToRight,
								alignment        = {y = .Center},
							}, "d_list_toolbar", ctx)

							all_sel := len(matched) > 0 && len(sel_ids) == len(matched)
							if gmail_checkbox(&all_sel, false, gp, "d_sel_all", ctx) {
								for t in matched {t.selected = all_sel}
							}
							if gmail_icon_btn("d_select_menu", ICON_ARROW_DROP_DOWN, gp, ctx, 22, 18) {
								select_menu_open = !select_menu_open
							}
							if select_menu_open {
								menu := sati.popover(&select_menu_open, "d_select_menu", menu_cfg, "select_menu", ctx)
								if menu.opened && select_menu_open {
									choices := [?]string{"All", "None", "Read", "Unread", "Starred", "Unstarred"}
									for label, index in choices {
										if gmail_menu_item(label, gp, ctx) {
											for t in matched {
												t.selected = index == 0 || index == 2 && !t.unread || index == 3 && t.unread ||
													index == 4 && t.starred || index == 5 && !t.starred
											}
											select_menu_open = false
										}
									}
								}
							}
							{sati.box({width = sati.fixed(6)}, nil, ctx)}

							if len(sel_ids) > 0 {
								if gmail_icon_btn("d_bulk_arch", ICON_ARCHIVE, gp, ctx) {
									gmail_archive_threads(sel_ids[:])
								}
								if gmail_icon_btn("d_bulk_report", ICON_REPORT, gp, ctx, filled = active_folder == .Spam) {
									gmail_set_spam(sel_ids[:], active_folder != .Spam)
								}
								if gmail_icon_btn("d_bulk_trash", ICON_DELETE, gp, ctx) {
									gmail_trash_threads(sel_ids[:])
								}
								if gmail_icon_btn("d_bulk_read", ICON_MARK_READ, gp, ctx) {
									gmail_mark_unread_threads(sel_ids[:], false)
								}
								if gmail_icon_btn("d_bulk_snooze", ICON_SCHEDULE, gp, ctx) {
									gmail_snooze_threads(sel_ids[:])
								}
							} else {
								if gmail_icon_btn("d_refresh", ICON_REFRESH, gp, ctx, 36, 19) {
									gmail_show_snackbar("Inbox refreshed.")
								}
								if gmail_icon_btn("d_more", ICON_MORE_VERT, gp, ctx, 36, 19) {
									mail_more_open = !mail_more_open
								}
								if mail_more_open {
									more_cfg := menu_cfg
									more_cfg.width = sati.fixed(256)
									menu := sati.popover(&mail_more_open, "d_more", more_cfg, "mail_more", ctx)
									if menu.opened && mail_more_open && gmail_menu_item("Mark all as read", gp, ctx, ICON_MARK_READ) {
										ids := make([dynamic]int, 0, len(threads), context.temp_allocator)
										if active_folder == .Inbox && query == "" && active_label_filter == "" {
											for &t in threads {
												if gmail_in_inbox(&t) && t.unread {append(&ids, t.id)}
											}
										} else {
											for t in matched {
												if t.unread {append(&ids, t.id)}
											}
										}
										if len(ids) > 0 {gmail_mark_unread_threads(ids[:], false)}
										mail_more_open = false
									}
								}
							}

							{sati.box({width = sati.grow()}, nil, ctx)}

							total := len(matched)
							start_idx := total == 0 ? 0 : min(page_offset + 1, total)
							end_idx := min(page_offset + PAGE_SIZE, total)
							sati.text(fmt.tprintf("%d–%d of %d", start_idx, end_idx, total), {font_size = 12, wrap_mode = .None, color = gp.text_subtle}, ctx)
							{sati.box({width = sati.fixed(4)}, nil, ctx)}
							if gmail_icon_btn("d_prev_pg", ICON_CHEVRON_LEFT, gp, ctx, 32, 18,
								tip = "Newer", disabled = page_offset < PAGE_SIZE) {
								page_offset -= PAGE_SIZE
							}
							if gmail_icon_btn("d_next_pg", ICON_CHEVRON_RIGHT, gp, ctx, 32, 18,
								tip = "Older", disabled = page_offset + PAGE_SIZE >= total) {
								page_offset += PAGE_SIZE
							}
							if gmail_icon_btn("d_kbd", ICON_KEYBOARD, gp, ctx, 30, 17) {
								gmail_show_snackbar("Ctrl+K: Search mail")
							}
						}

						// 4 Category Tabs in Inbox
						if active_folder == .Inbox && active_label_filter == "" && query == "" {
							sati.box({width = sati.grow(), layout_direction = .LeftToRight}, "d_cat_tabs", ctx)
							gmail_category_tab("Primary", ICON_INBOX, .Primary, gp.primary, gp, "d_tab_primary", ctx)
							gmail_category_tab("Promotions", ICON_SELL, .Promotions, gp.primary, gp, "d_tab_promo", ctx)
							gmail_category_tab("Social", ICON_GROUP, .Social, gp.primary, gp, "d_tab_social", ctx)
							gmail_category_tab("Updates", ICON_INFO, .Updates, gp.primary, gp, "d_tab_updates", ctx)
						}

						gmail_divider(gp, ctx)

						// Desktop Mail List
						{
							d_scroll := sati.Scroll_Pane_Config{
								width             = sati.grow(),
								height            = sati.grow(),
								layout_direction  = .TopToBottom,
								scroll            = {vertical = true},
							}
							sati.scroll_pane(d_scroll, "d_mail_scroll", ctx)

							shown := 0
							for i := page_offset; i < len(matched) && i < page_offset + PAGE_SIZE; i += 1 {
								t := matched[i]
								shown += 1
								row_bg := t.selected ? gp.nav_active_bg : (t.unread ? gp.surface : gp.row_read_bg)
								{
									sati.box({
										width            = sati.grow(),
										height           = sati.fixed(39),
										padding          = {left = 12, right = 16},
										child_gap        = 8,
										layout_direction = .LeftToRight,
										alignment        = {y = .Center},
										color            = row_bg,
									}, sati.id("d_row", u64(t.id)), ctx)
									row_r := sati.interact({}, {}, ctx)
									row_hovered := row_r.hovered
									right_click := row_r.secondary_pressed
									// A child takes the hit when the pointer enters it. Keep
									// the row's controls present so they remain hit targets.
									row_controls := [?]string{"archive", "delete", "read", "snooze"}
									for child in row_controls {
										response := sati.get_response(child, ctx)
										row_hovered = row_hovered || response.hovered || response.held
										right_click = right_click || response.secondary_pressed
									}
									leading := sati.get_element_id("leading_controls", ctx)
									if leading.id != 0 {
										leading_controls := [?]string{"select", "star"}
										for name in leading_controls {
											response := sati.get_response(sati.child_id(leading, name, ctx = ctx), ctx)
											row_hovered = row_hovered || response.hovered || response.held
											right_click = right_click || response.secondary_pressed
										}
									}
									if right_click {
										gmail_row_menu_id = t.id
										gmail_row_menu_pos = sati.get_pointer_position(ctx)
										gmail_row_submenu = .None
									}
									if gmail_row_menu_id == t.id {
										color := gmail_dark ? gp.nav_active_bg : gmail_color(0xc2dbff)
										sati.draw_rect({0, 0, 1, 1}, color, {}, .Normalized, .Background, ctx)
									} else if row_hovered && !t.selected {
										sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, {}, .Normalized, .Background, ctx)
									}

									cb_changed, star_clicked: bool
									{
										sati.box({layout_direction = .LeftToRight, child_gap = 4, alignment = {y = .Center}}, "leading_controls", ctx)
										cb_changed = gmail_checkbox(&t.selected, true, gp, "select", ctx)
										star_clicked = gmail_icon_btn("star", ICON_STAR, gp, ctx, 24, 18, t.starred ? gp.star_gold : gp.checkbox_idle, t.starred)
										if star_clicked {t.starred = !t.starred}
									}

									{
										sati.box({width = sati.fixed(viewport.x < 1024 ? 136 : 192), clip = {horizontal = true}}, nil, ctx)
										sender := t.is_sent ? fmt.tprintf("To: %s", t.recipient) : t.sender
										sati.text(sender, {font_size = 14, wrap_mode = .None, color = t.unread ? gp.text : gp.text_muted}, ctx)
									}

									if t.label != "" {
										sati.box({
											width         = sati.fit(max = 128),
											padding       = {left = 6, right = 6, top = 2, bottom = 2},
											color         = gp.surface_hover,
											clip          = {horizontal = true},
											corner_radius = sati.corners(4),
										}, nil, ctx)
										sati.text(t.label, {font_size = 11, wrap_mode = .None, color = t.label_color}, ctx)
									}

									{
										sati.box({width = sati.grow()}, nil, ctx)
										// Resolve the clip to the allocated slot, regardless of text width.
										sati.box({width = sati.percent(1), layout_direction = .LeftToRight, alignment = {y = .Center}, clip = {horizontal = true}}, nil, ctx)
										sati.text(t.subject != "" ? t.subject : "(No subject)", {font_size = 14, wrap_mode = .None, color = t.unread ? gp.text : gp.text_muted}, ctx)
										sati.text(fmt.tprintf(" - %s", t.snippet), {font_size = 14, wrap_mode = .None, color = gp.text_subtle}, ctx)
									}

									qa_clicked := false
									if row_hovered && gmail_row_menu_id < 0 {
										if gmail_icon_btn("archive", ICON_ARCHIVE, gp, ctx, 32, 20, quiet = true) {
											qa_clicked = true
											ids := [1]int{t.id}
											gmail_archive_threads(ids[:])
										}
										if gmail_icon_btn("delete", ICON_DELETE, gp, ctx, 32, 20, quiet = true) {
											qa_clicked = true
											ids := [1]int{t.id}
											gmail_trash_threads(ids[:])
										}
										if gmail_icon_btn("read", t.unread ? ICON_MARK_READ : ICON_MARK_UNREAD, gp, ctx, 32, 20, quiet = true) {
											qa_clicked = true
											ids := [1]int{t.id}
											gmail_mark_unread_threads(ids[:], !t.unread)
										}
										if gmail_icon_btn("snooze", ICON_SCHEDULE, gp, ctx, 32, 20, quiet = true) {
											qa_clicked = true
											ids := [1]int{t.id}
											gmail_snooze_threads(ids[:])
										}
									} else {
										sati.box({padding = {left = 12}}, nil, ctx)
										sati.text(t.time, {font_size = 12, wrap_mode = .None, color = t.unread ? gp.text : gp.text_muted}, ctx)
									}

									if row_r.activated && !cb_changed && !star_clicked && !qa_clicked {
										gmail_open_message(t)
									}
								}
								gmail_divider(gp, ctx)
							}

							if shown == 0 {
								sati.box({width = sati.grow(), height = sati.fixed(160), alignment = {x = .Center, y = .Center}}, nil, ctx)
								sati.text("No conversations match this view.", {font_size = 14, color = gp.text_muted}, ctx)
							}
						}
						gmail_mail_scrollbar(gp, ctx)
					}
				}

				if companion_open && companion_panel != "" {
					sati.box({
						width = sati.fixed(248), height = sati.grow(),
						padding = sati.insets(14), child_gap = 14,
						layout_direction = .TopToBottom, color = gp.surface,
						corner_radius = sati.corners(16),
					}, "d_companion_panel", ctx)
					{
						sati.box({width = sati.grow(), layout_direction = .LeftToRight, alignment = {y = .Center, x = .Space_Between}}, nil, ctx)
						sati.text(companion_panel, {font_size = 16, color = gp.text}, ctx)
						if gmail_icon_btn("rail_close_panel", ICON_CLOSE, gp, ctx, 30, 18) {companion_panel = ""}
					}
					sati.text("This Google service is unavailable in the offline demo.", {font_size = 13, wrap_mode = .Words, color = gp.text_muted}, ctx)
				}

				// Right companion app rail
				{
					sati.box({
						width            = sati.fixed(companion_open ? 54 : 28),
						height           = sati.grow(),
						padding          = {top = 8, bottom = 4},
						child_gap        = 12,
						layout_direction = .TopToBottom,
						alignment        = {x = .Center},
					}, "d_companion_rail", ctx)

					if companion_open {
						blue := sati.RGBA{0.102, 0.451, 0.910, 1}
						if gmail_icon_btn("rail_cal", ICON_CALENDAR, gp, ctx, 38, 20, blue, true, tip = "Google Calendar") {
							companion_panel = companion_panel == "Calendar" ? "" : "Calendar"
						}
						if gmail_icon_btn("rail_keep", ICON_LIGHTBULB, gp, ctx, 38, 20, {0.976, 0.671, 0, 1}, true, tip = "Google Keep") {
							companion_panel = companion_panel == "Keep" ? "" : "Keep"
						}
						if gmail_icon_btn("rail_tasks", ICON_TASK_ALT, gp, ctx, 38, 20, blue, true, tip = "Google Tasks") {
							companion_panel = companion_panel == "Tasks" ? "" : "Tasks"
						}
						if gmail_icon_btn("rail_contacts", ICON_PERSON, gp, ctx, 38, 20, blue, true, tip = "Google Contacts") {
							companion_panel = companion_panel == "Contacts" ? "" : "Contacts"
						}
						{sati.box({width = sati.fixed(20), height = sati.fixed(1), color = gp.border}, nil, ctx)}
						if gmail_icon_btn("rail_add", ICON_ADD, gp, ctx, 36, 20, gp.text_muted, tip = "Get add-ons") {
							companion_panel = companion_panel == "Add-ons" ? "" : "Add-ons"
						}
					}
					{sati.box({width = sati.grow(), height = sati.grow()}, nil, ctx)}
					if gmail_icon_btn("rail_toggle", companion_open ? ICON_CHEVRON_RIGHT : ICON_CHEVRON_LEFT, gp, ctx, 28, 18, gp.text_muted,
						tip = companion_open ? "Hide side panel" : "Show side panel") {
						companion_open = !companion_open
						companion_panel = ""
					}
				}
			}

			if gmail_row_menu_id >= 0 {
				gmail_draw_row_menu(gp, ctx)
			}

			// Desktop Docked Bottom-Right Compose Window
			if compose_open {
				comp_b := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
				sati.box({
					width            = sati.fixed(compose_minimized ? 260 : 510),
					layout_direction = .TopToBottom,
					color            = gp.surface,
					border           = comp_b[:],
					corner_radius    = {10, 10, 0, 0},
					pointer_blocker  = true,
					floating         = {
						anchor            = .Viewport,
						target_alignment  = {x = .End, y = .End},
						self_alignment    = {x = .End, y = .End},
						offset            = {-24, 0},
						z_index           = 45,
						clamp_to_viewport = true,
					},
				}, "d_compose_dock", ctx)

				// Compose Header
				{
					sati.box({
						width            = sati.grow(),
						height           = sati.fixed(40),
						padding          = {left = 14, right = 8},
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
						color            = gp.compose_hdr_bg,
						corner_radius    = {10, 10, 0, 0},
					}, "d_comp_hdr", ctx)
					{
						sati.box({width = sati.grow()}, nil, ctx)
						sati.text("New Message", {font_size = 13, color = gp.compose_hdr_fg}, ctx)
					}
					if gmail_icon_btn("d_comp_min", compose_minimized ? ICON_OPEN_IN_FULL : ICON_MINIMIZE, gp, ctx, 28, 16, gp.compose_hdr_fg) {
						compose_minimized = !compose_minimized
					}
					if gmail_icon_btn("d_comp_close", ICON_CLOSE, gp, ctx, 28, 16, gp.compose_hdr_fg) {
						gmail_close_compose_save_draft()
					}
				}

				if !compose_minimized {
					sati.box({
						width            = sati.grow(),
						padding          = sati.insets(12),
						child_gap        = 8,
						layout_direction = .TopToBottom,
					}, "d_comp_body_wrap", ctx)
					gmail_compose_fields(gp, false, ctx)
				}
			}
		}

		// Elapsed-Time Snackbar Toast with Batch Undo
		if snackbar_active && snackbar_msg != "" {
			sati.box({
				padding          = {left = 16, right = 12, top = 8, bottom = 8},
				child_gap        = 16,
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
				color            = gp.snackbar_bg,
				corner_radius    = sati.corners(6),
				floating         = {
					anchor            = .Viewport,
					target_alignment  = {x = .Start, y = .End},
					self_alignment    = {x = .Start, y = .End},
					offset            = {20, -(20 + safe.bottom + kb + (is_mobile ? 60 : 0))},
					z_index           = 50,
					clamp_to_viewport = true,
				},
			}, "snackbar", ctx)
			sati.text(snackbar_msg, {font_size = 13, color = gp.snackbar_fg}, ctx)
			if len(undo_entries) > 0 || send_undo_id >= 0 {
				sati.box({padding = sati.insets(8)}, "snackbar_undo", ctx)
				response := sati.interact({}, {}, ctx)
				color := response.hovered || response.focused ? gp.snackbar_fg : gmail_color(0xa8c7fa)
				sati.text("Undo", {font_size = 13, color = color}, ctx)
				if response.activated {
					gmail_perform_undo()
				}
			}
		}
	}
	if sidebar_dialog_open {gmail_sidebar_dialog_ui(gp, ctx)}
	if switch_account {
		gmail_switch_account(-1)
		return
	}
	if pending_draft_id >= 0 {
		if compose_editing_id == pending_draft_id && compose_open {
			compose_minimized = false
		} else {
			if compose_open {gmail_close_compose_save_draft()}
			if t := gmail_find_thread(pending_draft_id); t != nil {gmail_open_draft(t)}
		}
		pending_draft_id = -1
	}
	if query != strings.trim_space(string(search_buf[:])) {
		page_offset = 0
		open_thread_id = -1
		for &t in threads {t.selected = false}
	}
}
