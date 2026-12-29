package material

import sati "../.."

// Material Design 3 Navigation Components:
// - Top App Bar (64dp height, surface / scrolled surface_container)
// - Navigation Bar (80dp bottom bar with 64x32dp active pill indicator)
// - Navigation Rail (80dp side rail with 56x32dp active pill indicator)
// - Tabs (Primary & Secondary, 48dp height with 3dp primary active indicator)

Top_App_Bar_Config :: struct {
	nav_icon: string,
	scrolled: bool,
	centered: bool,
}

top_app_bar :: proc(
	title: string,
	config: Top_App_Bar_Config = {},
	id: sati.ID = "top_app_bar",
	ctx: ^sati.Context = nil,
) -> (nav_clicked: bool) {
	s := scheme(ctx)
	bg := config.scrolled ? s.surface_container : s.surface

	bar_h := max(64 + density_delta(ctx) * 2, 48)
	if sati.box({
		width     = sati.grow(),
		height    = sati.fixed(bar_h),
		padding   = {left = 8, right = 16},
		child_gap = 8,
		alignment = {.Start, .Center},
		color     = bg,
	}, id, ctx) {
		if len(config.nav_icon) > 0 {
			nav_clicked = icon_button(config.nav_icon, {variant = .Standard}, "nav", ctx)
		}
		if sati.box({
			width     = sati.grow(),
			height    = sati.grow(),
			padding   = {left = len(config.nav_icon) > 0 ? 4 : 8},
			alignment = {config.centered ? .Center : .Start, .Center},
		}, "title_wrap", ctx) {
			text(title, .Title_Large, s.on_surface, ellipsis = true, ctx = ctx)
		}
	}
	return nav_clicked
}

Nav_Item :: struct {
	label: string,
	icon:  string,
	badge: string,
}

// M3 Bottom Navigation Bar (80dp height, 64x32dp active pill indicator).
navigation_bar :: proc(
	items: []Nav_Item,
	selected: ^int,
	id: sati.ID = "nav_bar",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(items) == 0 {return false}
	s := scheme(ctx)

	if sati.box({
		width     = sati.grow(),
		height    = sati.fixed(80),
		padding   = {left = 8, right = 8},
		child_gap = 8,
		alignment = {.Center, .Center},
		color     = s.surface_container,
	}, id, ctx) {
		for item, i in items {
			active := selected^ == i
			item_id := sati.id("nav_item", u64(i))

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = {top = 12, bottom = 16},
				child_gap        = 4,
				alignment        = {.Center, .Center},
			}, item_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}

				pill_bg := active ? sati.Color(s.secondary_container) : nil
				icon_fg := active ? s.on_secondary_container : s.on_surface_variant
				if sati.rich_box({
					width         = sati.fixed(64),
					height        = sati.fixed(32),
					alignment     = {.Center, .Center},
					color         = pill_bg,
					corner_radius = shape_corners(.Full),
					clip          = {horizontal = true, vertical = true},
				}, "pill", ctx) {
					pill_el := sati.get_element_id(ctx = ctx)
					draw_state_layer(pill_el, resp, icon_fg, false, ctx)
					text(item.icon, .Title_Medium, icon_fg, ctx = ctx)
					if len(item.badge) > 0 {
						if sati.rich_box({
							width  = sati.fit(),
							height = sati.fit(),
							floating = {
								anchor           = .Parent,
								target_alignment = {.End, .Start},
								self_alignment   = {.Center, .Center},
								offset           = {-10, 6},
							},
						}, "bdg_wrap", ctx) {
							badge(item.badge == "•" ? "" : item.badge, "bdg", ctx)
						}
					}
				}
				lbl_fg := active ? s.on_surface : s.on_surface_variant
				text(item.label, .Label_Medium, lbl_fg, ctx = ctx)
			}
		}
	}
	return changed
}

// M3 Navigation Rail (80dp width, 56x32dp active pill indicator).
navigation_rail :: proc(
	items: []Nav_Item,
	selected: ^int,
	id: sati.ID = "nav_rail",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(items) == 0 {return false}
	s := scheme(ctx)

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(80),
		height           = sati.grow(),
		padding          = {top = 16, bottom = 16, left = 4, right = 4},
		child_gap        = 12,
		alignment        = {.Center, .Start},
		color            = s.surface,
	}, id, ctx) {
		for item, i in items {
			active := selected^ == i
			item_id := sati.id("rail_item", u64(i))

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.fit(min = 56),
				child_gap        = 4,
				alignment        = {.Center, .Center},
			}, item_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}

				pill_bg := active ? sati.Color(s.secondary_container) : nil
				icon_fg := active ? s.on_secondary_container : s.on_surface_variant
				if sati.rich_box({
					width         = sati.fixed(56),
					height        = sati.fixed(32),
					alignment     = {.Center, .Center},
					color         = pill_bg,
					corner_radius = shape_corners(.Full),
					clip          = {horizontal = true, vertical = true},
				}, "pill", ctx) {
					pill_el := sati.get_element_id(ctx = ctx)
					draw_state_layer(pill_el, resp, icon_fg, false, ctx)
					text(item.icon, .Title_Medium, icon_fg, ctx = ctx)
					if len(item.badge) > 0 {
						if sati.rich_box({
							width  = sati.fit(),
							height = sati.fit(),
							floating = {
								anchor           = .Parent,
								target_alignment = {.End, .Start},
								self_alignment   = {.Center, .Center},
								offset           = {-10, 6},
							},
						}, "bdg_wrap", ctx) {
							badge(item.badge == "•" ? "" : item.badge, "bdg", ctx)
						}
					}
				}
				if len(item.label) > 0 {
					lbl_fg := active ? s.on_surface : s.on_surface_variant
					text(item.label, .Label_Medium, lbl_fg, ctx = ctx)
				}
			}
		}
	}
	return changed
}

// M3 Tabs (48dp height, outline_variant bottom divider, 3dp primary active indicator).
tabs :: proc(
	labels: []string,
	selected: ^int,
	id: sati.ID = "tabs",
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(labels) == 0 {return false}
	s := scheme(ctx)
	bot_border := [1]sati.Border{{width = {bottom = 1}, color = s.outline_variant}}

	if sati.rich_box({
		width  = sati.grow(),
		height = sati.fixed(48),
		color  = s.surface,
		border = bot_border[:],
	}, id, ctx) {
		for lbl, i in labels {
			active := selected^ == i
			tab_id := sati.id("tab", u64(i))
			fg := active ? s.primary : s.on_surface_variant
			if sati.rich_box({
				width     = sati.grow(),
				height    = sati.grow(),
				alignment = {.Center, .Center},
				clip      = {horizontal = true, vertical = true},
			}, tab_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				draw_state_layer(el, resp, fg, false, ctx)
				text(lbl, .Title_Small, fg, ctx = ctx)
				if active {
					b, has_b := sati.previous_bounds(el, ctx)
					tw := has_b ? b.width : 80
					ind_w := clamp(tw * 0.5, 24, tw - 16)
					sati.draw_rect(
						{(tw - ind_w) * 0.5, 45, ind_w, 3},
						s.primary,
						{top_left = 3, top_right = 3},
						layer = .Foreground,
						ctx = ctx,
					)
				}
			}
		}
	}
	return changed
}
