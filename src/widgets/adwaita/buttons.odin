package adwaita

import sati "../.."

// GNOME Libadwaita Buttons:
// - button (Default, Suggested, Destructive, Flat, Pill, OSD)
// - icon_button (Flat, Default, Circular, Suggested, Destructive)
// - toggle_group (AdwToggleGroup: segmented bar with smooth spring-sliding active pill)
// - split_button (AdwSplitButton: action + linked chevron dropdown popover)

Button_Style :: enum u8 {
	Default,     // Subtle neutral fill
	Suggested,   // .suggested-action (accent fill)
	Destructive, // .destructive-action (red fill)
	Flat,        // .flat (transparent until hover)
	Pill,        // .pill (full pill, 44px tall, used in StatusPage / welcome)
	OSD,         // .osd (dark translucent overlay)
}

Button_Config :: struct {
	style:    Button_Style,
	icon:     string,
	suggested: bool, // Applies accent color to .Pill as well
	disabled: bool,
	width:    sati.Axis_Sizing,
}

@(private)
button_colors :: proc(
	p: Palette,
	style: Button_Style,
	suggested: bool,
	hovered, held, disabled: bool,
) -> (bg, fg: sati.RGBA) {
	if disabled {
		fg = p.disabled_fg
		bg = style == .Flat ? sati.RGBA{} : with_alpha(p.button_bg, p.button_bg.a * 0.5)
		return
	}
	eff := (style == .Pill && suggested) ? Button_Style.Suggested : style
	switch eff {
	case .Suggested:
		bg = p.accent_bg
		fg = p.accent_fg
		if held {
			bg = blend_over(bg, {0, 0, 0, 0.18})
		} else if hovered {
			bg = blend_over(bg, {1, 1, 1, 0.10})
		}
	case .Destructive:
		bg = p.destructive_bg
		fg = p.destructive_fg
		if held {
			bg = blend_over(bg, {0, 0, 0, 0.18})
		} else if hovered {
			bg = blend_over(bg, {1, 1, 1, 0.10})
		}
	case .Flat:
		fg = p.window_fg
		if held {
			bg = p.button_active_bg
		} else if hovered {
			bg = p.button_bg
		}
	case .OSD:
		bg = {0, 0, 0, held ? 0.85 : (hovered ? 0.78 : 0.65)}
		fg = {1, 1, 1, 1}
	case .Default, .Pill:
		fg = p.window_fg
		if held {
			bg = p.button_active_bg
		} else if hovered {
			bg = p.button_hover_bg
		} else {
			bg = p.button_bg
		}
	}
	return
}

button :: proc(
	label: string,
	config: Button_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	btn_id := id != nil ? id : sati.ID(label)
	prev_el := sati.get_element_id(btn_id, ctx)
	prev_resp := prev_el.id != 0 ? sati.interact(prev_el, {disabled = config.disabled}, ctx) : sati.Response{}

	bg, fg := button_colors(p, config.style, config.suggested, prev_resp.hovered, prev_resp.held, config.disabled)
	is_pill := config.style == .Pill
	h: f32 = is_pill ? 44 : 34
	pad_x: f32 = is_pill ? 28 : 14
	rad := is_pill ? sati.corners(RADIUS_PILL) : sati.corners(RADIUS_BUTTON)
	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fit()

	focus_border := prev_resp.focused && !config.disabled ? sati.Border{width = sati.insets(2), color = with_alpha(p.accent_bg, 0.6)} : sati.Border{}
	activated := false
	if sati.box({
		width         = w,
		height        = sati.fixed(h),
		padding       = {left = pad_x, right = pad_x},
		child_gap     = 8,
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = rad,
		border        = focus_border,
	}, btn_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		if len(config.icon) > 0 {
			draw_icon(config.icon, 16, fg, "ico", ctx)
		}
		if len(label) > 0 {
			text(label, is_pill ? .Heading : .Body, fg, ctx = ctx)
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

Icon_Button_Config :: struct {
	style:    Button_Style, // .Flat (default for headerbar), .Default, .Suggested, .Destructive, .OSD
	circular: bool,
	active:   bool,         // Toggle active state
	disabled: bool,
}

icon_button :: proc(
	icon: string,
	config: Icon_Button_Config = {style = .Flat},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	btn_id := id != nil ? id : sati.ID(icon)
	prev_el := sati.get_element_id(btn_id, ctx)
	prev_resp := prev_el.id != 0 ? sati.interact(prev_el, {disabled = config.disabled}, ctx) : sati.Response{}

	bg, fg := button_colors(p, config.style, false, prev_resp.hovered, prev_resp.held || config.active, config.disabled)
	rad := config.circular ? sati.corners(RADIUS_PILL) : sati.corners(RADIUS_BUTTON)

	activated := false
	if sati.box({
		width         = sati.fixed(34),
		height        = sati.fixed(34),
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = rad,
	}, btn_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_icon(icon, 16, fg, "ico", ctx)
		activated = resp.activated && !config.disabled
	}
	return activated
}

// AdwToggleGroup (Libadwaita 1.7): rounded trough with crisp active pill segment.
toggle_group :: proc(
	labels: []string,
	selected: ^int,
	id: sati.ID = "toggle_group",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(labels) == 0 {return false}
	p := palette(ctx)

	if sati.box({
		width         = sati.fit(),
		height        = sati.fixed(36),
		padding       = sati.insets(3),
		child_gap     = 2,
		alignment     = {.Start, .Center},
		color         = p.button_bg,
		corner_radius = sati.corners(RADIUS_BUTTON + 3),
	}, id, ctx) {
		for lbl, i in labels {
			active := selected^ == i
			item_id := sati.id("tg", u64(i))
			prev_el := sati.get_element_id(item_id, ctx)
			prev_resp := prev_el.id != 0 ? sati.interact(prev_el, {disabled = disabled}, ctx) : sati.Response{}

			bg: sati.Color
			if active {
				bg = p.card_bg
			} else if !disabled && (prev_resp.held || prev_resp.captured) {
				bg = with_alpha(p.window_fg, 0.12)
			} else if !disabled && prev_resp.hovered {
				bg = with_alpha(p.window_fg, 0.06)
			}
			fg := disabled ? p.disabled_fg : (active ? p.window_fg : p.dim_fg)
			sh := active ? sati.Shadow{color = p.card_shade, offset = {0, 1}, blur = 2} : sati.Shadow{}

			if sati.box({
				width         = sati.fit(min = 56),
				height        = sati.grow(),
				padding       = {left = 12, right = 12},
				alignment     = {.Center, .Center},
				color         = bg,
				corner_radius = sati.corners(RADIUS_BUTTON),
				shadow        = sh,
			}, item_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {disabled = disabled}, ctx)
				if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && !disabled && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				text(lbl, active ? .Caption_Heading : .Body, fg, ctx = ctx)
			}
		}
	}
	return changed
}

@(private)
Split_Menu_State :: struct {
	open: bool,
}

// AdwSplitButton: action button + subtle divider + chevron trigger opening a Libadwaita popover menu.
split_button :: proc(
	label: string,
	menu_items: []string,
	style: Button_Style = .Default,
	id: sati.ID = "adw_split",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (primary_clicked: bool, menu_index: int) {
	menu_index = -1
	p := palette(ctx)

	if sati.box({width = sati.fit(), height = sati.fixed(34), alignment = {.Start, .Center}}, id, ctx) {
		root_el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Split_Menu_State, root_el, ctx)
		is_open := st != nil && st.open

		lead_prev := sati.get_element_id("lead", ctx)
		lead_r := lead_prev.id != 0 ? sati.interact(lead_prev, {disabled = disabled}, ctx) : sati.Response{}
		l_bg, l_fg := button_colors(p, style, false, lead_r.hovered, lead_r.held, disabled)

		if sati.box({
			width         = sati.fit(),
			height        = sati.fixed(34),
			padding       = {left = 14, right = 12},
			alignment     = {.Center, .Center},
			color         = l_bg.a > 0 ? sati.Color(l_bg) : nil,
			corner_radius = {top_left = RADIUS_BUTTON, bottom_left = RADIUS_BUTTON},
		}, "lead", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = disabled}, ctx)
			if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			text(label, .Body, l_fg, ctx = ctx)
			primary_clicked = resp.activated && !disabled
		}

		// Subtle 1px divider between halves.
		if sati.box({width = sati.fixed(1), height = sati.fixed(20), color = with_alpha(l_fg, 0.18)}, "sep", ctx) {}

		trail_prev := sati.get_element_id("trail", ctx)
		trail_r := trail_prev.id != 0 ? sati.interact(trail_prev, {disabled = disabled}, ctx) : sati.Response{}
		t_bg, t_fg := button_colors(p, style, false, trail_r.hovered, trail_r.held || is_open, disabled)

		if sati.box({
			width         = sati.fixed(32),
			height        = sati.fixed(34),
			alignment     = {.Center, .Center},
			color         = t_bg.a > 0 ? sati.Color(t_bg) : nil,
			corner_radius = {top_right = RADIUS_BUTTON, bottom_right = RADIUS_BUTTON},
		}, "trail", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = disabled}, ctx)
			if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			if resp.activated && !disabled && st != nil {
				st.open = !st.open
				is_open = st.open
				sati.request_frame(ctx)
			}
			if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, "chev", ctx) {
				sati.draw_chevron(is_open ? .Up : .Down, t_fg, 1.6, ctx)
			}
		}

		if is_open && sati.shortcut_pressed(.Escape, {}, ctx) && st != nil {
			st.open = false
			is_open = false
			sati.request_frame(ctx)
		}
		if is_open && len(menu_items) > 0 {
			if sati.rich_box({
				width           = sati.grow(),
				height          = sati.grow(),
				consume_pointer = true,
				floating = {
					anchor           = .Viewport,
					target_alignment = {.Start, .Start},
					self_alignment   = {.Start, .Start},
					z_index          = 79,
				},
			}, "pop_bg", ctx) {
				bel := sati.get_element_id(ctx = ctx)
				bresp := sati.interact(bel, {pointer_only = true}, ctx)
				if bresp.pressed || bresp.activated {
					if st != nil {st.open = false}
					sati.request_frame(ctx)
				}
			}
			borders := [1]sati.Border{{width = sati.insets(1), color = p.border}}
			shadows := [1]sati.Shadow{{color = {0, 0, 0, p.is_dark ? 0.45 : 0.16}, offset = {0, 4}, blur = 12}}
			if sati.rich_box({
				layout_direction = .TopToBottom,
				width            = sati.fit(min = 160),
				padding          = sati.insets(6),
				color            = p.popover_bg,
				corner_radius    = sati.corners(RADIUS_POPOVER),
				border           = borders[:],
				shadow           = shadows[:],
				consume_pointer  = true,
				floating = {
					anchor            = .Parent,
					target_alignment  = {.End, .End},
					self_alignment    = {.End, .Start},
					offset            = {0, 6},
					z_index           = 80,
					clamp_to_viewport = true,
				},
			}, "popover", ctx) {
				for item, i in menu_items {
					mi_id := sati.id("mi", u64(i))
					mp := sati.get_element_id(mi_id, ctx)
					mr := mp.id != 0 ? sati.interact(mp, {}, ctx) : sati.Response{}
					mbg := mr.held ? sati.Color(p.button_active_bg) : (mr.hovered ? sati.Color(p.button_bg) : nil)
					if sati.box({
						width         = sati.grow(),
						height        = sati.fixed(34),
						padding       = {left = 10, right = 10},
						alignment     = {.Start, .Center},
						color         = mbg,
						corner_radius = sati.corners(RADIUS_BUTTON),
					}, mi_id, ctx) {
						mel := sati.get_element_id(ctx = ctx)
						mresp := sati.interact(mel, {}, ctx)
						if mresp.hovered || mresp.held {sati.set_cursor(.Pointer, ctx)}
						text(item, .Body, p.popover_fg, ctx = ctx)
						if mresp.activated {
							menu_index = i
							if st != nil {st.open = false}
							sati.request_frame(ctx)
						}
					}
				}
			}
		}
	}
	return primary_clicked, menu_index
}
