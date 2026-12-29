package adwaita

import "core:strings"
import sati "../.."

// Additional GNOME Libadwaita 1.6/1.7 Widgets:
// - password_entry_row (AdwPasswordEntryRow with show/hide eye toggle)
// - button_row (AdwButtonRow full-row centered action inside a boxed list)
// - avatar (AdwAvatar with deterministic GNOME color hash + initials)
// - search_entry (GtkSearchEntry with magnifying icon + clear button)
// - bottom_sheet (AdwBottomSheet with drag handle pill + scrim + Escape dismiss)
// - popover_menu (Standalone Libadwaita popover menu with Escape dismiss)

@(private)
Password_Row_State :: struct {
	revealed: bool,
}

// AdwPasswordEntryRow: boxed-list password input with built-in reveal/conceal toggle button.
password_entry_row :: proc(
	title: string,
	buffer: ^[dynamic]u8,
	placeholder: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> sati.Text_Input_Result {
	if buffer == nil {return {}}
	p := palette(ctx)
	t := get_theme(ctx)
	row_id := id != nil ? id : sati.ID(title)
	res: sati.Text_Input_Result

	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = 54),
		padding   = {left = 14, right = 10, top = 7, bottom = 7},
		child_gap = 8,
		alignment = {.Start, .Center},
	}, row_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Password_Row_State, el, ctx)
		revealed := st != nil && st.revealed

		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "inner", ctx) {
			if len(title) > 0 {
				text(title, .Subtitle, disabled ? p.disabled_fg : p.dim_fg, ctx = ctx)
			}
			cfg := sati.DEFAULT_TEXT_INPUT
			cfg.explicit_style = true
			cfg.width = sati.grow()
			cfg.height = sati.fixed(22)
			cfg.padding = {}
			cfg.color = nil
			cfg.border = {}
			cfg.font = t.font_regular
			cfg.font_size = TEXT_STYLES[.Body].font_size
			cfg.line_height = TEXT_STYLES[.Body].line_height
			cfg.text_color = disabled ? p.disabled_fg : p.card_fg
			cfg.placeholder = placeholder
			cfg.placeholder_color = p.dim_fg
			cfg.caret_color = p.accent_bg
			cfg.selection_color = with_alpha(p.accent_bg, 0.30)
			cfg.password = !revealed
			cfg.disabled = disabled
			res = sati.text_input(buffer, cfg, "in", ctx)
		}

		eye_icon := revealed ? "view-conceal-symbolic" : "view-reveal-symbolic"
		if icon_button(eye_icon, {style = .Flat, disabled = disabled}, "eye", ctx) && st != nil {
			st.revealed = !st.revealed
			sati.request_frame(ctx)
		}
	}
	return res
}

Button_Row_Style :: enum u8 {
	Default,
	Suggested,
	Destructive,
}

// AdwButtonRow: full-width centered action row inside a preferences_group boxed list.
button_row :: proc(
	title: string,
	style: Button_Row_Style = .Default,
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)
	prev_el := sati.get_element_id(row_id, ctx)
	prev_r := prev_el.id != 0 ? sati.interact(prev_el, {disabled = disabled}, ctx) : sati.Response{}

	fg: sati.RGBA
	switch style {
	case .Default:     fg = p.card_fg
	case .Suggested:   fg = p.accent
	case .Destructive: fg = p.destructive
	}
	if disabled {fg = p.disabled_fg}

	bg: sati.Color
	if !disabled {
		if prev_r.held {
			bg = with_alpha(fg, 0.12)
		} else if prev_r.hovered {
			bg = with_alpha(fg, 0.06)
		}
	}

	activated := false
	if sati.box({
		width     = sati.grow(),
		height    = sati.fixed(50),
		alignment = {.Center, .Center},
		color     = bg,
	}, row_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
		text(title, .Heading, fg, ctx = ctx)
		activated = resp.activated && !disabled
	}
	return activated
}

@(rodata)
AVATAR_PALETTE := [?]u32{
	0x3584E4, 0x2190A4, 0x3A944A, 0xC88800,
	0xED5B00, 0xE62D42, 0xD56199, 0x9141AC,
}

// AdwAvatar: circular avatar with deterministic GNOME color hash and uppercase initials.
avatar :: proc(name: string, size: f32 = 40, id: sati.ID = {}, ctx: ^sati.Context = nil) {
	h := u32(2166136261)
	for b in transmute([]u8)name {
		h ~= u32(b)
		h *= 16777619
	}
	bg := hex_rgb(AVATAR_PALETTE[int(h % u32(len(AVATAR_PALETTE)))])

	// Extract up to 2 uppercase initials.
	initials_buf: [2]u8
	count := 0
	in_word := false
	for b in transmute([]u8)name {
		is_space := b == ' ' || b == '\t' || b == '\n'
		if !is_space && !in_word && count < 2 {
			c := (b >= 'a' && b <= 'z') ? (b - 32) : b
			initials_buf[count] = c
			count += 1
		}
		in_word = !is_space
	}
	initials := count > 0 ? string(initials_buf[:count]) : "?"
	av_id := id != nil ? id : sati.ID(name)

	if sati.box({
		width         = sati.fixed(size),
		height        = sati.fixed(size),
		alignment     = {.Center, .Center},
		color         = bg,
		corner_radius = sati.corners(RADIUS_PILL),
	}, av_id, ctx) {
		role: Text_Style = size >= 48 ? .Title_3 : (size >= 36 ? .Heading : .Caption_Heading)
		text(initials, role, sati.RGBA{1, 1, 1, 1}, ctx = ctx)
	}
}

// GtkSearchEntry: Libadwaita rounded search field with magnifying glass icon and clear button.
search_entry :: proc(
	buffer: ^[dynamic]u8,
	placeholder: string = "Search…",
	width: sati.Axis_Sizing = {},
	id: sati.ID = "adw_search",
	ctx: ^sati.Context = nil,
) -> sati.Text_Input_Result {
	if buffer == nil {return {}}
	p := palette(ctx)
	t := get_theme(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()
	res: sati.Text_Input_Result

	if sati.box({
		width         = w,
		height        = sati.fixed(36),
		padding       = {left = 10, right = 8},
		child_gap     = 8,
		alignment     = {.Start, .Center},
		color         = p.button_bg,
		corner_radius = sati.corners(RADIUS_BUTTON + 2),
	}, id, ctx) {
		draw_icon("edit-find-symbolic", 15, p.dim_fg, "s_ico", ctx)
		cfg := sati.DEFAULT_TEXT_INPUT
		cfg.explicit_style = true
		cfg.width = sati.grow()
		cfg.height = sati.fixed(22)
		cfg.padding = {}
		cfg.color = nil
		cfg.border = {}
		cfg.font = t.font_regular
		cfg.font_size = TEXT_STYLES[.Body].font_size
		cfg.line_height = TEXT_STYLES[.Body].line_height
		cfg.text_color = p.window_fg
		cfg.placeholder = placeholder
		cfg.placeholder_color = p.dim_fg
		cfg.caret_color = p.accent_bg
		cfg.selection_color = with_alpha(p.accent_bg, 0.30)
		res = sati.text_input(buffer, cfg, "in", ctx)

		if len(buffer^) > 0 {
			if sati.box({
				width         = sati.fixed(22),
				height        = sati.fixed(22),
				alignment     = {.Center, .Center},
				color         = p.button_hover_bg,
				corner_radius = sati.corners(RADIUS_PILL),
			}, "clr", ctx) {
				cel := sati.get_element_id(ctx = ctx)
				cresp := sati.interact(cel, {}, ctx)
				if cresp.hovered || cresp.held {sati.set_cursor(.Pointer, ctx)}
				if sati.box({width = sati.fixed(8), height = sati.fixed(8)}, "x", ctx) {
					sati.draw_cross(p.window_fg, 1.5, ctx)
				}
				if cresp.activated {
					clear(buffer)
					res.changed = true
					sati.request_frame(ctx)
				}
			}
		}
	}
	return res
}

// AdwBottomSheet: modal bottom sheet with drag handle pill, dark scrim, and Escape/scrim dismissal.
@(private)
close_bottom_sheet_if :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "adw_sheet",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		sati.close_box(ctx)
	}
}

@(private)
Adw_Sheet_Drag :: struct {
	dragging: bool,
	start_y:  f32,
	drag_y:   f32,
	extra_h:  f32,
}

@(deferred_in_out = close_bottom_sheet_if)
bottom_sheet :: proc(
	open: ^bool,
	title: string = "",
	id: sati.ID = "adw_sheet",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	p := palette(ctx)

	if !sati.open_rich_box({
		width           = sati.grow(),
		height          = sati.grow(),
		alignment       = {.Center, .End},
		color           = {0, 0, 0, 0.38},
		consume_pointer = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 95,
		},
	}, id, ctx) {
		return false
	}

	scrim_el := sati.get_element_id(ctx = ctx)
	st, _ := sati.element_state(Adw_Sheet_Drag, scrim_el, ctx)
	scrim_resp := sati.interact(scrim_el, {pointer_only = true}, ctx)
	if scrim_resp.activated || sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		if st != nil {st^ = {}}
		sati.request_frame(ctx)
		sati.close_box(ctx)
		return false
	}

	drag_down := st != nil ? max(st.drag_y, 0) : 0
	drag_up := st != nil ? max(-st.drag_y, 0) : 0
	min_h := clamp(180 + (st != nil ? st.extra_h : 0) + drag_up, 180, 520)

	shadows := [1]sati.Shadow{{color = {0, 0, 0, p.is_dark ? 0.55 : 0.20}, offset = {0, -4}, blur = 24}}
	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(max = 560),
		height           = sati.fit(min = min_h),
		padding          = {left = 20, right = 20, top = 8, bottom = 24},
		child_gap        = 12,
		alignment        = {.Center, .Start},
		color            = p.dialog_bg,
		corner_radius    = {top_left = 16, top_right = 16},
		shadow           = shadows[:],
		consume_pointer  = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Center, .End},
			self_alignment   = {.Center, .End},
			offset           = {0, drag_down},
			z_index          = 96,
		},
	}, "sheet", ctx) {
		sati.close_box(ctx)
		return false
	}

	// Libadwaita interactive drag handle pill (mouse + touch drag to expand or swipe down to dismiss).
	if sati.box({
		width     = sati.fixed(72),
		height    = sati.fixed(22),
		alignment = {.Center, .Center},
	}, "handle_hit", ctx) {
		hdl_el := sati.get_element_id(ctx = ctx)
		hdl_r := sati.interact(hdl_el, {pointer_only = true}, ctx)
		if hdl_r.hovered || hdl_r.captured || hdl_r.dragging {
			sati.set_cursor(.Resize_Vertical, ctx)
		}
		if st != nil {
			if hdl_r.pressed {
				st.dragging = true
				st.start_y = hdl_r.pointer_position.y
				st.drag_y = 0
			}
			if hdl_r.released && st.dragging {
				if st.drag_y >= 80 {
					open^ = false
					st^ = {}
				} else {
					if st.drag_y < -20 {
						st.extra_h = clamp(st.extra_h - st.drag_y, 0, 320)
					} else if st.drag_y > 20 && st.extra_h > 0 {
						st.extra_h = max(st.extra_h - st.drag_y, 0)
					}
					st.dragging = false
					st.drag_y = 0
				}
				sati.request_frame(ctx)
			} else if (hdl_r.captured || hdl_r.dragging) && st.dragging {
				st.drag_y = hdl_r.pointer_position.y - st.start_y
				sati.request_frame(ctx)
			}
		}
		if sati.box({
			width         = sati.fixed(36),
			height        = sati.fixed(4),
			color         = with_alpha(p.window_fg, (st != nil && st.dragging) ? 0.50 : 0.25),
			corner_radius = sati.corners(2),
		}, "handle", ctx) {}
	}

	if len(title) > 0 {
		text(title, .Title_3, p.dialog_fg, ctx = ctx)
	}
	_ = strings.has_prefix // keep import used cleanly if needed
	return true
}
