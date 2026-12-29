package adwaita

import sati "../.."

// GNOME Libadwaita Window Chrome & Navigation:
// - header_bar (AdwHeaderBar: 46px height, centered title+subtitle, flat or bordered)
// - view_switcher (AdwViewSwitcher: centered headerbar view tabs)
// - sidebar_row (NavigationSplitView sidebar list item with 6px highlight pill)
// - banner (AdwBanner: full-width accent-tinted info banner)
// - status_page (AdwStatusPage: centered empty/welcome state)
// - clamp (AdwClamp: centers content up to max_width, default 600px)

Header_Bar_Config :: struct {
	subtitle:  string,
	flat:      bool,
	back_btn:  bool,
	menu_btn:  bool,
}

header_bar :: proc(
	title: string,
	config: Header_Bar_Config = {},
	id: sati.ID = "header_bar",
	ctx: ^sati.Context = nil,
) -> (back_clicked, menu_clicked: bool) {
	p := palette(ctx)
	bg := config.flat ? sati.Color(nil) : sati.Color(p.headerbar_bg)
	bot := [1]sati.Border{{width = {bottom = 1}, color = p.headerbar_border}}

	if sati.rich_box({
		width     = sati.grow(),
		height    = sati.fixed(46),
		padding   = {left = 8, right = 8},
		child_gap = 8,
		alignment = {.Start, .Center},
		color     = bg,
		border    = config.flat ? nil : bot[:],
	}, id, ctx) {
		if config.back_btn {
			back_clicked = icon_button("go-previous-symbolic", {style = .Flat}, "back", ctx)
		} else if config.menu_btn {
			// Balance trailing menu button so title stays visually centered.
			if sati.box({width = sati.fixed(34), height = sati.fixed(34)}, "lpad", ctx) {}
		}

		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.grow(),
			alignment        = {.Center, .Center},
		}, "title_box", ctx) {
			text(title, .Heading, p.headerbar_fg, alignment = .Center, ellipsis = true, ctx = ctx)
			if len(config.subtitle) > 0 {
				text(config.subtitle, .Subtitle, p.dim_fg, alignment = .Center, ellipsis = true, ctx = ctx)
			}
		}

		if config.menu_btn {
			menu_clicked = icon_button("open-menu-symbolic", {style = .Flat}, "menu", ctx)
		} else if config.back_btn {
			if sati.box({width = sati.fixed(34), height = sati.fixed(34)}, "rpad", ctx) {}
		}
	}
	return back_clicked, menu_clicked
}

View_Tab :: struct {
	label: string,
	icon:  string,
}

// AdwViewSwitcher: centered horizontal tab pills for switching views.
view_switcher :: proc(
	tabs: []View_Tab,
	selected: ^int,
	id: sati.ID = "view_switcher",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(tabs) == 0 {return false}
	p := palette(ctx)

	if sati.box({width = sati.fit(), height = sati.fixed(38), child_gap = 4, alignment = {.Center, .Center}}, id, ctx) {
		for tab, i in tabs {
			active := selected^ == i
			tid := sati.id("vt", u64(i))
			prev_el := sati.get_element_id(tid, ctx)
			prev_r := prev_el.id != 0 ? sati.interact(prev_el, {}, ctx) : sati.Response{}

			bg: sati.Color
			if active {
				bg = p.button_hover_bg
			} else if prev_r.held {
				bg = p.button_active_bg
			} else if prev_r.hovered {
				bg = p.button_bg
			}
			fg := active ? p.window_fg : p.dim_fg

			if sati.box({
				width         = sati.fit(min = 96),
				height        = sati.fixed(34),
				padding       = {left = 12, right = 12},
				child_gap     = 6,
				alignment     = {.Center, .Center},
				color         = bg,
				corner_radius = sati.corners(RADIUS_BUTTON),
			}, tid, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				if len(tab.icon) > 0 {draw_icon(tab.icon, 15, fg, "ico", ctx)}
				text(tab.label, active ? .Caption_Heading : .Body, fg, ctx = ctx)
			}
		}
	}
	return changed
}

// Libadwaita NavigationSplitView sidebar row (6px rounded pill highlight, 38px height).
sidebar_row :: proc(
	label: string,
	icon: string = "",
	selected: bool = false,
	badge_text: string = "",
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	rid := id != nil ? id : sati.ID(label)
	prev_el := sati.get_element_id(rid, ctx)
	prev_r := prev_el.id != 0 ? sati.interact(prev_el, {}, ctx) : sati.Response{}

	bg: sati.Color
	if selected {
		bg = with_alpha(p.window_fg, p.is_dark ? 0.11 : 0.08)
	} else if prev_r.held {
		bg = with_alpha(p.window_fg, 0.09)
	} else if prev_r.hovered {
		bg = with_alpha(p.window_fg, 0.05)
	}

	activated := false
	if sati.box({
		width         = sati.grow(),
		height        = sati.fixed(38),
		padding       = {left = 10, right = 10},
		child_gap     = 10,
		alignment     = {.Start, .Center},
		color         = bg,
		corner_radius = sati.corners(RADIUS_BUTTON),
	}, rid, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {}, ctx)
		if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
		activated = resp.activated

		if len(icon) > 0 {
			draw_icon(icon, 16, selected ? p.sidebar_fg : p.dim_fg, "ico", ctx)
		}
		if sati.box({width = sati.grow()}, "lbl", ctx) {
			text(label, selected ? .Caption_Heading : .Body, p.sidebar_fg, ellipsis = true, ctx = ctx)
		}
		if len(badge_text) > 0 {
			text(badge_text, .Caption, p.dim_fg, ctx = ctx)
		}
	}
	return activated
}

// AdwBanner: full-width accent-tinted notification strip below the headerbar.
banner :: proc(
	title: string,
	button_label: string = "",
	id: sati.ID = "adw_banner",
	ctx: ^sati.Context = nil,
) -> (button_clicked: bool) {
	p := palette(ctx)
	bg := blend_over(p.window_bg, with_alpha(p.accent_bg, p.is_dark ? 0.28 : 0.20))

	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = 44),
		padding   = {left = 16, right = 12, top = 6, bottom = 6},
		child_gap = 12,
		alignment = {.Center, .Center},
		color     = bg,
	}, id, ctx) {
		if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "msg", ctx) {
			text(title, .Caption_Heading, p.window_fg, alignment = .Center, wrap_mode = .Words, ctx = ctx)
		}
		if len(button_label) > 0 {
			button_clicked = button(button_label, {style = .Default}, "btn", ctx)
		}
	}
	return button_clicked
}

// AdwStatusPage: centered empty/welcome state with large dim icon, Title 1 heading, dim description, and optional Pill CTA.
status_page :: proc(
	icon: string,
	title: string,
	description: string = "",
	action_label: string = "",
	id: sati.ID = "status_page",
	ctx: ^sati.Context = nil,
) -> (action_clicked: bool) {
	p := palette(ctx)
	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(),
		padding          = {top = 36, bottom = 36, left = 24, right = 24},
		child_gap        = 12,
		alignment        = {.Center, .Center},
	}, id, ctx) {
		if len(icon) > 0 {
			if sati.box({
				width         = sati.fixed(72),
				height        = sati.fixed(72),
				alignment     = {.Center, .Center},
				color         = with_alpha(p.window_fg, 0.06),
				corner_radius = sati.corners(RADIUS_PILL),
			}, "ico", ctx) {
				draw_icon(icon, 36, p.dim_fg, "svg", ctx)
			}
		}
		text(title, .Title_1, p.window_fg, alignment = .Center, ctx = ctx)
		if len(description) > 0 {
			if sati.box({width = sati.fit(max = 420)}, "desc", ctx) {
				text(description, .Body, p.dim_fg, alignment = .Center, wrap_mode = .Words, ctx = ctx)
			}
		}
		if len(action_label) > 0 {
			if sati.box({padding = {top = 8}}, "act_pad", ctx) {
				action_clicked = button(action_label, {style = .Pill, suggested = true}, "cta", ctx)
			}
		}
	}
	return action_clicked
}

// AdwClamp: centers content horizontally and caps width at max_width (default 600px).
@(private)
close_clamp_if :: proc(
	max_width: f32 = 600,
	id: sati.ID = "adw_clamp",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		sati.close_box(ctx)
	}
}

@(deferred_in_out = close_clamp_if)
clamp_box :: proc(
	max_width: f32 = 600,
	id: sati.ID = "adw_clamp",
	ctx: ^sati.Context = nil,
) -> bool {
	if !sati.open_box({
		width     = sati.grow(),
		height    = sati.fit(),
		alignment = {.Center, .Start},
	}, id, ctx) {
		return false
	}
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(max = max_width),
		height           = sati.fit(),
		child_gap        = 20,
	}, "inner", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}
