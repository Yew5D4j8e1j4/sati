package material

import "core:fmt"
import sati "../.."

Menu_Item :: struct {
	label:         string,
	leading_icon:  string,
	trailing_text: string,
	disabled:      bool,
	divider_after: bool,
	selected:      bool,
}

@(private)
Menu_Nav_State :: struct {
	focus_idx: int,
}

// Standalone M3 Menu anchored to the parent box (or Viewport when anchor_parent = false).
// Supports leading icons, trailing shortcuts, dividers, disabled rows, keyboard navigation,
// Escape and click-outside dismissal. Returns clicked item index or -1.
menu :: proc(
	open: ^bool,
	items: []Menu_Item,
	width: f32 = 220,
	id: sati.ID = "m3_menu",
	ctx: ^sati.Context = nil,
) -> int {
	if open == nil || !open^ || len(items) == 0 {return -1}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return -1
	}

	s := scheme(ctx)
	picked := -1

	// Full-viewport transparent backdrop to dismiss on click outside.
	if sati.rich_box({
		width           = sati.grow(),
		height          = sati.grow(),
		consume_pointer = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 88,
		},
	}, sati.id("m3_menu_bg", u64(sati.get_element_id(id, ctx).id)), ctx) {
		bg_el := sati.get_element_id(ctx = ctx)
		if sati.interact(bg_el, {pointer_only = true}, ctx).activated {
			open^ = false
			sati.request_frame(ctx)
			return -1
		}
	}

	shadows, shadow_count := elevation_shadows(.Level_2, s.shadow)
	if sati.rich_box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(width),
		height           = sati.fit(max = 360),
		padding          = {top = 8, bottom = 8},
		color            = s.surface_container,
		corner_radius    = shape_corners(.Extra_Small),
		shadow           = shadows[:shadow_count],
		consume_pointer  = true,
		scroll           = {vertical = true},
		clip             = {vertical = true},
		floating = {
			anchor           = .Parent,
			target_alignment = {.Start, .End},
			self_alignment   = {.Start, .Start},
			offset           = {0, 4},
			z_index          = 89,
		},
	}, id, ctx) {
		menu_el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Menu_Nav_State, menu_el, ctx)
		if st != nil {
			if sati.shortcut_pressed(.Down, {}, ctx) {
				st.focus_idx = (st.focus_idx + 1) % len(items)
				sati.request_frame(ctx)
			} else if sati.shortcut_pressed(.Up, {}, ctx) {
				st.focus_idx = (st.focus_idx - 1 + len(items)) % len(items)
				sati.request_frame(ctx)
			} else if sati.shortcut_pressed(.Enter, {}, ctx) {
				idx := clamp(st.focus_idx, 0, len(items) - 1)
				if !items[idx].disabled {
					picked = idx
					open^ = false
					sati.request_frame(ctx)
				}
			}
		}

		for item, i in items {
			row_id := sati.id("mi", u64(i))
			prev := sati.get_element_id(row_id, ctx)
			r := prev.id != 0 ? sati.interact(prev, {disabled = item.disabled}, ctx) : sati.Response{}
			is_kbd := st != nil && st.focus_idx == i
			row_bg: sati.Color
			if item.selected {
				row_bg = s.secondary_container
			} else if !item.disabled && (r.held || r.captured) {
				row_bg = with_alpha(s.on_surface, STATE_PRESS_ALPHA)
			} else if !item.disabled && (r.hovered || is_kbd) {
				row_bg = with_alpha(s.on_surface, STATE_HOVER_ALPHA)
			}
			fg := item.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (item.selected ? s.on_secondary_container : s.on_surface)
			ico_col := item.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (item.selected ? s.on_secondary_container : s.on_surface_variant)

			if sati.box({
				width     = sati.grow(),
				height    = sati.fixed(44),
				padding   = {left = 12, right = 12},
				child_gap = 12,
				alignment = {.Start, .Center},
				color     = row_bg,
			}, row_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {disabled = item.disabled}, ctx)
				if !item.disabled && (resp.hovered || resp.held) {
					sati.set_cursor(.Pointer, ctx)
					if st != nil {st.focus_idx = i}
				}
				if resp.activated && !item.disabled {
					picked = i
					open^ = false
					sati.request_frame(ctx)
				}
				if len(item.leading_icon) > 0 {
					if sati.box({width = sati.fixed(20), alignment = {.Center, .Center}}, "ico", ctx) {
						text(item.leading_icon, .Title_Medium, ico_col, ctx = ctx)
					}
				}
				if sati.box({width = sati.grow()}, "lbl", ctx) {
					text(item.label, .Body_Large, fg, ellipsis = true, ctx = ctx)
				}
				if len(item.trailing_text) > 0 {
					text(item.trailing_text, .Label_Medium, ico_col, ctx = ctx)
				}
			}
			if item.divider_after && i + 1 < len(items) {
				if sati.box({width = sati.grow(), padding = {top = 4, bottom = 4}}, sati.id("md", u64(i)), ctx) {
					divider(id = "l", ctx = ctx)
				}
			}
		}
	}
	return picked
}

@(private)
Dropdown_State :: struct {
	open: bool,
}

// M3 Exposed Dropdown Menu (outlined/filled field trigger + full-width menu).
exposed_dropdown_menu :: proc(
	label: string,
	options: []string,
	selected: ^int,
	outlined: bool = true,
	width: sati.Axis_Sizing = {},
	surface_color: sati.Color = nil,
	disabled: bool = false,
	id: sati.ID = "m3_dropdown",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil || len(options) == 0 {return false}
	s := scheme(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.fixed(240)
	h := max(52 + density_delta(ctx) * 1.5, 42)
	changed := false

	if sati.box({width = w, height = sati.fit()}, id, ctx) {
		root_el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Dropdown_State, root_el, ctx)
		is_open := st != nil && st.open

		trig_prev := sati.get_element_id("trig", ctx)
		trig_r := trig_prev.id != 0 ? sati.interact(trig_prev, {disabled = disabled}, ctx) : sati.Response{}
		accent_col := is_open ? s.primary : ((trig_r.hovered || trig_r.held || trig_r.captured) ? s.on_surface : s.outline)
		border_w: f32 = is_open ? 2 : 1
		bg := outlined ? nil : sati.Color(s.surface_container_highest)
		borders := [1]sati.Border{{width = sati.insets(border_w), color = accent_col}}
		notch_bg := surface_color != nil ? surface_color : sati.Color(s.surface)

		if sati.rich_box({
			width         = sati.grow(),
			height        = sati.fixed(h),
			padding       = {left = 16, right = 14},
			child_gap     = 8,
			alignment     = {.Start, .Center},
			color         = bg,
			corner_radius = outlined ? shape_corners(.Extra_Small) : sati.Corner_Radius{top_left = 4, top_right = 4},
			border        = outlined ? borders[:] : nil,
		}, "trig", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = disabled}, ctx)
			if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			if resp.activated && !disabled && st != nil {
				st.open = !st.open
				is_open = st.open
				sati.request_frame(ctx)
			}
			if !outlined {
				if b, ok := sati.previous_bounds(el, ctx); ok && b.width > 0 {
					sati.draw_rect({0, b.height - border_w, b.width, border_w}, accent_col, layer = .Foreground, ctx = ctx)
				}
			}
			if outlined && len(label) > 0 {
				if sati.rich_box({
					width   = sati.fit(),
					height  = sati.fit(),
					padding = {left = 4, right = 4},
					color   = notch_bg,
					floating = {
						anchor           = .Parent,
						target_alignment = {.Start, .Start},
						self_alignment   = {.Start, .Center},
						offset           = {12, 0},
					},
				}, "lbl", ctx) {
					text(label, .Body_Small, is_open ? s.primary : s.on_surface_variant, ctx = ctx)
				}
			}
			cur_idx := clamp(selected^, 0, len(options) - 1)
			if sati.box({layout_direction = .TopToBottom, width = sati.grow()}, "val", ctx) {
				if !outlined && len(label) > 0 {
					text(label, .Body_Small, is_open ? s.primary : s.on_surface_variant, ctx = ctx)
				}
				text(options[cur_idx], .Body_Large, disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : s.on_surface, ellipsis = true, ctx = ctx)
			}
			if sati.box({width = sati.fixed(12), height = sati.fixed(12)}, "chev", ctx) {
				sati.draw_chevron(is_open ? .Up : .Down, s.on_surface_variant, 1.8, ctx)
			}

			if is_open && st != nil {
				menu_w: f32 = 240
				if b, ok := sati.previous_bounds(el, ctx); ok && b.width > 40 {
					menu_w = b.width
				}
				items := make([]Menu_Item, len(options), context.temp_allocator)
				for opt, i in options {
					items[i] = Menu_Item{
						label        = opt,
						leading_icon = i == cur_idx ? "✓" : "",
						selected     = i == cur_idx,
					}
				}
				picked := menu(&st.open, items, menu_w, "drop_menu", ctx)
				if picked >= 0 && picked != selected^ {
					selected^ = picked
					changed = true
				}
			}
		}
	}
	return changed
}

// M3 Plain Tooltip: dark inverse_surface single-line pill shown on hover/focus of the parent box.
// Call inside the trigger's open box (or right after its content) passing the trigger's Response.
plain_tooltip :: proc(
	trigger_resp: sati.Response,
	tip_text: string,
	id: sati.ID = "m3_tip",
	ctx: ^sati.Context = nil,
) {
	if len(tip_text) == 0 || !(trigger_resp.hovered || trigger_resp.focused) {return}
	s := scheme(ctx)
	if sati.rich_box({
		width         = sati.fit(),
		height        = sati.fixed(24),
		padding       = {left = 8, right = 8},
		alignment     = {.Center, .Center},
		color         = s.inverse_surface,
		corner_radius = shape_corners(.Extra_Small),
		floating = {
			anchor           = .Parent,
			target_alignment = {.Center, .Start},
			self_alignment   = {.Center, .End},
			offset           = {0, -6},
			z_index          = 92,
		},
	}, id, ctx) {
		text(tip_text, .Body_Small, s.inverse_on_surface, ctx = ctx)
	}
}

// M3 Rich Tooltip: elevated surface_container card with subhead, supporting body, and optional action.
// Returns true if the optional action button was clicked.
rich_tooltip :: proc(
	open: ^bool,
	subhead: string,
	body: string,
	action_label: string = "",
	id: sati.ID = "m3_rich_tip",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	s := scheme(ctx)
	action_clicked := false
	shadows, shadow_count := elevation_shadows(.Level_2, s.shadow)
	if sati.rich_box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(280),
		height           = sati.fit(),
		padding          = {left = 16, right = 16, top = 12, bottom = 12},
		child_gap        = 6,
		color            = s.surface_container,
		corner_radius    = shape_corners(.Medium),
		shadow           = shadows[:shadow_count],
		consume_pointer  = true,
		floating = {
			anchor           = .Parent,
			target_alignment = {.Start, .End},
			self_alignment   = {.Start, .Start},
			offset           = {0, 8},
			z_index          = 92,
		},
	}, id, ctx) {
		if len(subhead) > 0 {
			text(subhead, .Title_Small, s.on_surface_variant, ctx = ctx)
		}
		if len(body) > 0 {
			text(body, .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
		}
		if len(action_label) > 0 {
			if sati.box({width = sati.grow(), padding = {top = 4}, alignment = {.Start, .Center}}, "act", ctx) {
				if button(action_label, {variant = .Text}, "btn", ctx) {
					action_clicked = true
					open^ = false
					sati.request_frame(ctx)
				}
			}
		}
	}
	return action_clicked
}

// Helper to keep fmt available for future formatted shortcuts if needed.
@(private)
_menu_fmt_keep :: proc() {
	_ = fmt.tprintf
}
