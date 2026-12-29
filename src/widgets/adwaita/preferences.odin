package adwaita

import "core:fmt"
import sati "../.."

// GNOME Libadwaita Boxed Lists & Preferences Rows:
// - preferences_group (AdwPreferencesGroup: heading + description + 12px-radius .boxed-list card)
// - row_separator (1px hairline divider between boxed-list rows)
// - action_row (AdwActionRow)
// - switch_row (AdwSwitchRow)
// - entry_row (AdwEntryRow: inline borderless sati.text_input with top caption)
// - spin_row (AdwSpinRow: inline linked - / value / + stepper)
// - combo_row (AdwComboRow: inline popover selector)
// - expander_row (AdwExpanderRow: collapsible parent row with chevron)

@(private)
close_prefs_group_if :: proc(
	title: string = "",
	description: string = "",
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx) // boxed-list card
		sati.close_box(ctx) // outer group
	}
}

// AdwPreferencesGroup: optional Heading + dim Description above a 12px-radius .boxed-list card.
@(deferred_in_out = close_prefs_group_if)
preferences_group :: proc(
	title: string = "",
	description: string = "",
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	grp_id := id != nil ? id : (len(title) > 0 ? sati.ID(title) : sati.ID("prefs_group"))

	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(),
		child_gap        = 8,
	}, grp_id, ctx) {
		return false
	}

	if len(title) > 0 || len(description) > 0 {
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2, padding = {left = 4, right = 4}}, "hdr", ctx) {
			if len(title) > 0 {text(title, .Heading, p.window_fg, ctx = ctx)}
			if len(description) > 0 {text(description, .Subtitle, p.dim_fg, wrap_mode = .Words, ctx = ctx)}
		}
	}

	borders := [1]sati.Border{{width = sati.insets(1), color = p.border}}
	shadows := [1]sati.Shadow{{color = p.card_shade, offset = {0, 1}, blur = 3}}
	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(),
		color            = p.card_bg,
		corner_radius    = sati.corners(RADIUS_CARD),
		clip             = {horizontal = true, vertical = true},
		border           = borders[:],
		shadow           = shadows[:],
	}, "list", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

// Crisp 1px hairline divider between rows inside a preferences_group.
row_separator :: proc(id: sati.ID = {}, ctx: ^sati.Context = nil) {
	p := palette(ctx)
	if sati.box({width = sati.grow(), height = sati.fixed(1), color = p.border}, id, ctx) {}
}

Action_Row_Config :: struct {
	subtitle:      string,
	leading_icon:  string,
	trailing_text: string,
	activatable:   bool, // Shows hover highlight + right chevron
	disabled:      bool,
}

// AdwActionRow: 50-60px row with title, optional dim subtitle, leading icon, trailing text/chevron.
action_row :: proc(
	title: string,
	config: Action_Row_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)
	prev_el := sati.get_element_id(row_id, ctx)
	prev_r := (config.activatable && prev_el.id != 0) ? sati.interact(prev_el, {disabled = config.disabled}, ctx) : sati.Response{}

	bg: sati.Color
	if config.activatable && !config.disabled {
		if prev_r.held {
			bg = with_alpha(p.window_fg, 0.08)
		} else if prev_r.hovered {
			bg = with_alpha(p.window_fg, 0.04)
		}
	}

	activated := false
	min_h: f32 = len(config.subtitle) > 0 ? 58 : 50
	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 14, right = 14, top = 8, bottom = 8},
		child_gap = 12,
		alignment = {.Start, .Center},
		color     = bg,
	}, row_id, ctx) {
		if config.activatable {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = config.disabled}, ctx)
			if !config.disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			activated = resp.activated && !config.disabled
		}
		if len(config.leading_icon) > 0 {
			if sati.box({width = sati.fixed(22), height = sati.fixed(22), alignment = {.Center, .Center}}, "ico", ctx) {
				draw_icon(config.leading_icon, 16, config.disabled ? p.disabled_fg : p.dim_fg, "svg", ctx)
			}
		}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "txt", ctx) {
			text(title, .Body, config.disabled ? p.disabled_fg : p.card_fg, ctx = ctx)
			if len(config.subtitle) > 0 {
				text(config.subtitle, .Subtitle, config.disabled ? p.disabled_fg : p.dim_fg, wrap_mode = .Words, ctx = ctx)
			}
		}
		if len(config.trailing_text) > 0 {
			text(config.trailing_text, .Body, p.dim_fg, ctx = ctx)
		}
		if config.activatable {
			if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, "chev", ctx) {
				sati.draw_chevron(.Right, p.dim_fg, 1.6, ctx)
			}
		}
	}
	return activated
}

// AdwSwitchRow: ActionRow with a Libadwaita Switch on the right (clicking anywhere on the row toggles).
switch_row :: proc(
	title: string,
	checked: ^bool,
	subtitle: string = "",
	leading_icon: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	if checked == nil {return false}
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)
	prev_el := sati.get_element_id(row_id, ctx)
	prev_r := prev_el.id != 0 ? sati.interact(prev_el, {disabled = disabled}, ctx) : sati.Response{}

	bg: sati.Color
	if !disabled {
		if prev_r.held {
			bg = with_alpha(p.window_fg, 0.08)
		} else if prev_r.hovered {
			bg = with_alpha(p.window_fg, 0.04)
		}
	}

	changed := false
	min_h: f32 = len(subtitle) > 0 ? 58 : 50
	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 14, right = 14, top = 8, bottom = 8},
		child_gap = 12,
		alignment = {.Start, .Center},
		color     = bg,
	}, row_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
		if resp.activated && !disabled {
			checked^ = !checked^
			changed = true
			sati.request_frame(ctx)
		}
		if len(leading_icon) > 0 {
			if sati.box({width = sati.fixed(22), height = sati.fixed(22), alignment = {.Center, .Center}}, "ico", ctx) {
				draw_icon(leading_icon, 16, disabled ? p.disabled_fg : p.dim_fg, "svg", ctx)
			}
		}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "txt", ctx) {
			text(title, .Body, disabled ? p.disabled_fg : p.card_fg, ctx = ctx)
			if len(subtitle) > 0 {
				text(subtitle, .Subtitle, disabled ? p.disabled_fg : p.dim_fg, wrap_mode = .Words, ctx = ctx)
			}
		}
		if switch_toggle(checked, disabled, "sw", ctx, pointer_only = true) {
			changed = true
		}
	}
	return changed
}

// AdwEntryRow: inline boxed-list text entry with top caption and borderless sati.text_input.
entry_row :: proc(
	title: string,
	buffer: ^[dynamic]u8,
	placeholder: string = "",
	password: bool = false,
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
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(min = 54),
		padding          = {left = 14, right = 14, top = 7, bottom = 7},
		child_gap        = 2,
	}, row_id, ctx) {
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
		cfg.password = password
		cfg.disabled = disabled
		res = sati.text_input(buffer, cfg, "in", ctx)
	}
	return res
}

// AdwSpinRow: ActionRow with linked - / value / + stepper buttons.
spin_row :: proc(
	title: string,
	value: ^int,
	min_val, max_val: int,
	step: int = 1,
	subtitle: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if value == nil {return false}
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)
	min_h: f32 = len(subtitle) > 0 ? 58 : 50

	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 14, right = 14, top = 8, bottom = 8},
		child_gap = 12,
		alignment = {.Start, .Center},
	}, row_id, ctx) {
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "txt", ctx) {
			text(title, .Body, disabled ? p.disabled_fg : p.card_fg, ctx = ctx)
			if len(subtitle) > 0 {
				text(subtitle, .Subtitle, disabled ? p.disabled_fg : p.dim_fg, wrap_mode = .Words, ctx = ctx)
			}
		}
		if sati.box({
			width         = sati.fit(),
			height        = sati.fixed(32),
			alignment     = {.Center, .Center},
			color         = p.button_bg,
			corner_radius = sati.corners(RADIUS_BUTTON),
		}, "spin", ctx) {
			if icon_button("−", {style = .Flat, disabled = disabled || value^ <= min_val}, "dec", ctx) {
				value^ = max(value^ - step, min_val)
				changed = true
				sati.request_frame(ctx)
			}
			if sati.box({width = sati.fit(min = 42), alignment = {.Center, .Center}, padding = {left = 6, right = 6}}, "val", ctx) {
				text(fmt.tprintf("%d", value^), .Body, disabled ? p.disabled_fg : p.card_fg, ctx = ctx)
			}
			if icon_button("+", {style = .Flat, disabled = disabled || value^ >= max_val}, "inc", ctx) {
				value^ = min(value^ + step, max_val)
				changed = true
				sati.request_frame(ctx)
			}
		}
	}
	return changed
}

@(private)
Combo_Row_State :: struct {
	open: bool,
}

// AdwComboRow: ActionRow that opens a Libadwaita popover menu to pick from options.
combo_row :: proc(
	title: string,
	options: []string,
	selected: ^int,
	subtitle: string = "",
	disabled: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(options) == 0 {return false}
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)
	prev_el := sati.get_element_id(row_id, ctx)
	prev_r := prev_el.id != 0 ? sati.interact(prev_el, {disabled = disabled}, ctx) : sati.Response{}

	bg: sati.Color
	if !disabled {
		if prev_r.held {
			bg = with_alpha(p.window_fg, 0.08)
		} else if prev_r.hovered {
			bg = with_alpha(p.window_fg, 0.04)
		}
	}

	min_h: f32 = len(subtitle) > 0 ? 58 : 50
	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 14, right = 14, top = 8, bottom = 8},
		child_gap = 12,
		alignment = {.Start, .Center},
		color     = bg,
	}, row_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = disabled}, ctx)
		if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
		st, _ := sati.element_state(Combo_Row_State, el, ctx)
		if resp.activated && !disabled && st != nil {
			st.open = !st.open
			sati.request_frame(ctx)
		}

		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "txt", ctx) {
			text(title, .Body, disabled ? p.disabled_fg : p.card_fg, ctx = ctx)
			if len(subtitle) > 0 {
				text(subtitle, .Subtitle, disabled ? p.disabled_fg : p.dim_fg, wrap_mode = .Words, ctx = ctx)
			}
		}
		idx := clamp(selected^, 0, len(options) - 1)
		text(options[idx], .Body, disabled ? p.disabled_fg : p.dim_fg, ctx = ctx)
		if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, "chev", ctx) {
			sati.draw_chevron(st != nil && st.open ? .Up : .Down, p.dim_fg, 1.6, ctx)
		}

		if st != nil && st.open && sati.shortcut_pressed(.Escape, {}, ctx) {
			st.open = false
			sati.request_frame(ctx)
		}
		if st != nil && st.open {
			// Invisible viewport backdrop for click-outside dismissal.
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
					st.open = false
					sati.request_frame(ctx)
				}
			}

			borders := [1]sati.Border{{width = sati.insets(1), color = p.border}}
			shadows := [1]sati.Shadow{{color = {0, 0, 0, p.is_dark ? 0.45 : 0.16}, offset = {0, 4}, blur = 12}}
			if sati.rich_box({
				layout_direction = .TopToBottom,
				width            = sati.fit(min = 180),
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
					offset            = {-10, 2},
					z_index           = 80,
					clamp_to_viewport = true,
				},
			}, "pop", ctx) {
				for opt, i in options {
					is_sel := i == idx
					oi_id := sati.id("opt", u64(i))
					op := sati.get_element_id(oi_id, ctx)
					or_r := op.id != 0 ? sati.interact(op, {}, ctx) : sati.Response{}
					obg := or_r.held ? sati.Color(p.button_active_bg) : (or_r.hovered ? sati.Color(p.button_bg) : nil)
					if sati.box({
						width         = sati.grow(),
						height        = sati.fixed(34),
						padding       = {left = 10, right = 10},
						child_gap     = 8,
						alignment     = {.Start, .Center},
						color         = obg,
						corner_radius = sati.corners(RADIUS_BUTTON),
					}, oi_id, ctx) {
						oel := sati.get_element_id(ctx = ctx)
						oresp := sati.interact(oel, {}, ctx)
						if oresp.hovered || oresp.held {sati.set_cursor(.Pointer, ctx)}
						if sati.box({width = sati.grow()}, "ol", ctx) {
							text(opt, .Body, p.popover_fg, ctx = ctx)
						}
						if is_sel {
							if sati.box({width = sati.fixed(12), height = sati.fixed(12)}, "ok", ctx) {
								sati.draw_checkmark(p.accent, 1.8, ctx)
							}
						}
						if oresp.activated {
							if selected^ != i {
								selected^ = i
								changed = true
							}
							st.open = false
							sati.request_frame(ctx)
						}
					}
				}
			}
		}
	}
	return changed
}

// AdwExpanderRow: collapsible row header; returns true while expanded so caller renders nested rows.
// Wraps header + body in a row-scoped container so multiple expander_rows in one group never collide.
@(private)
close_expander_if :: proc(
	title: string,
	expanded: ^bool,
	subtitle: string = "",
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx) // body
		sati.close_box(ctx) // outer row wrapper
	}
}

@(deferred_in_out = close_expander_if)
expander_row :: proc(
	title: string,
	expanded: ^bool,
	subtitle: string = "",
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	if expanded == nil {return false}
	p := palette(ctx)
	row_id := id != nil ? id : sati.ID(title)

	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(),
	}, row_id, ctx) {
		return false
	}

	prev_hdr := sati.get_element_id("hdr", ctx)
	prev_r := prev_hdr.id != 0 ? sati.interact(prev_hdr, {}, ctx) : sati.Response{}
	bg := prev_r.held ? sati.Color(with_alpha(p.window_fg, 0.08)) : (prev_r.hovered ? sati.Color(with_alpha(p.window_fg, 0.04)) : nil)

	min_h: f32 = len(subtitle) > 0 ? 58 : 50
	if sati.box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 14, right = 14, top = 8, bottom = 8},
		child_gap = 12,
		alignment = {.Start, .Center},
		color     = bg,
	}, "hdr", ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {}, ctx)
		if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
		if resp.activated {
			expanded^ = !expanded^
			sati.request_frame(ctx)
		}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "txt", ctx) {
			text(title, .Body, p.card_fg, ctx = ctx)
			if len(subtitle) > 0 {text(subtitle, .Subtitle, p.dim_fg, ctx = ctx)}
		}
		if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, "chev", ctx) {
			sati.draw_chevron(expanded^ ? .Up : .Down, p.dim_fg, 1.6, ctx)
		}
	}

	if !expanded^ {
		sati.close_box(ctx)
		return false
	}
	row_separator("sep", ctx)
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(),
		padding          = {left = 16},
		color            = with_alpha(p.window_fg, p.is_dark ? 0.03 : 0.02),
	}, "body", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}
