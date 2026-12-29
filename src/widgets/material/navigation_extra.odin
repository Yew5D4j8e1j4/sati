package material

import "core:math"
import sati "../.."

Drawer_Item :: struct {
	label:         string,
	icon:          string,
	badge:         string,
	section_title: string, // non-empty renders a section header instead of a clickable item
	divider_above: bool,
}

// M3 Navigation Drawer: Standard (persistent 280-300dp panel) or Modal (scrim overlay).
// Returns true when selected index changes.
navigation_drawer :: proc(
	open: ^bool,
	items: []Drawer_Item,
	selected: ^int,
	title: string = "",
	modal: bool = true,
	id: sati.ID = "m3_drawer",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil || len(items) == 0 {return false}
	if modal && (open == nil || !open^) {return false}
	if modal && sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}

	s := scheme(ctx)
	changed := false

	draw_panel :: proc(
		items: []Drawer_Item,
		selected: ^int,
		title: string,
		modal: bool,
		open: ^bool,
		s: Color_Scheme,
		changed: ^bool,
		id: sati.ID,
		ctx: ^sati.Context,
	) {
		shadows, shadow_count := elevation_shadows(.Level_1, s.shadow)
		borders := [1]sati.Border{{width = {right = 1}, color = s.outline_variant}}
		if sati.rich_box({
			layout_direction = .TopToBottom,
			width            = sati.fixed(288),
			height           = sati.grow(),
			padding          = {left = 12, right = 12, top = 16, bottom = 16},
			child_gap        = 4,
			color            = s.surface_container_low,
			corner_radius    = modal ? sati.Corner_Radius{top_right = 16, bottom_right = 16} : {},
			border           = modal ? nil : borders[:],
			shadow           = modal ? shadows[:shadow_count] : nil,
			consume_pointer  = modal,
			scroll           = {vertical = true},
			clip             = {vertical = true},
		}, id, ctx) {
			if len(title) > 0 {
				if sati.box({width = sati.grow(), padding = {left = 16, right = 16, top = 8, bottom = 12}}, "hdr", ctx) {
					text(title, .Title_Small, s.on_surface_variant, ctx = ctx)
				}
			}
			item_idx := 0
			for item, i in items {
				if item.divider_above {
					if sati.box({width = sati.grow(), padding = {left = 16, right = 16, top = 6, bottom = 6}}, sati.id("dd", u64(i)), ctx) {
						divider(id = "l", ctx = ctx)
					}
				}
				if len(item.section_title) > 0 {
					if sati.box({width = sati.grow(), padding = {left = 16, right = 16, top = 10, bottom = 6}}, sati.id("ds", u64(i)), ctx) {
						text(item.section_title, .Title_Small, s.on_surface_variant, ctx = ctx)
					}
					continue
				}
				cur := item_idx
				item_idx += 1
				active := selected^ == cur
				row_id := sati.id("di", u64(cur))
				prev := sati.get_element_id(row_id, ctx)
				r := prev.id != 0 ? sati.interact(prev, {}, ctx) : sati.Response{}
				bg: sati.Color
				if active {
					bg = s.secondary_container
				} else if r.held || r.captured {
					bg = with_alpha(s.on_surface, STATE_PRESS_ALPHA)
				} else if r.hovered {
					bg = with_alpha(s.on_surface, STATE_HOVER_ALPHA)
				}
				fg := active ? s.on_secondary_container : s.on_surface_variant

				if sati.box({
					width         = sati.grow(),
					height        = sati.fixed(48),
					padding       = {left = 16, right = 20},
					child_gap     = 12,
					alignment     = {.Start, .Center},
					color         = bg,
					corner_radius = shape_corners(.Full),
				}, row_id, ctx) {
					el := sati.get_element_id(ctx = ctx)
					resp := sati.interact(el, {}, ctx)
					if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
					if resp.activated {
						if selected^ != cur {
							selected^ = cur
							changed^ = true
						}
						if modal && open != nil {open^ = false}
						sati.request_frame(ctx)
					}
					if len(item.icon) > 0 {
						text(item.icon, .Title_Medium, fg, ctx = ctx)
					}
					if sati.box({width = sati.grow()}, "lbl", ctx) {
						text(item.label, .Label_Large, fg, ellipsis = true, ctx = ctx)
					}
					if len(item.badge) > 0 {
						text(item.badge, .Label_Large, fg, ctx = ctx)
					}
				}
			}
		}
	}

	if modal {
		if sati.rich_box({
			width           = sati.grow(),
			height          = sati.grow(),
			alignment       = {.Start, .Start},
			color           = with_alpha(s.scrim, 0.32),
			consume_pointer = true,
			floating = {
				anchor           = .Viewport,
				target_alignment = {.Start, .Start},
				self_alignment   = {.Start, .Start},
				z_index          = 94,
			},
		}, id, ctx) {
			scrim_el := sati.get_element_id(ctx = ctx)
			if sati.interact(scrim_el, {pointer_only = true}, ctx).activated {
				open^ = false
				sati.request_frame(ctx)
				return false
			}
			draw_panel(items, selected, title, true, open, s, &changed, "panel", ctx)
		}
	} else {
		draw_panel(items, selected, title, false, open, s, &changed, id, ctx)
	}
	return changed
}

// M3 Bottom App Bar: 80dp surface_container bar with up to 4 icon actions + embedded secondary FAB.
// Returns (action_index or -1, fab_clicked).
bottom_app_bar :: proc(
	action_icons: []string,
	fab_icon: string = "+",
	id: sati.ID = "m3_bottom_app_bar",
	ctx: ^sati.Context = nil,
) -> (action_idx: int, fab_clicked: bool) {
	action_idx = -1
	s := scheme(ctx)
	shadows, shadow_count := elevation_shadows(.Level_2, s.shadow)
	if sati.rich_box({
		width     = sati.grow(),
		height    = sati.fixed(72),
		padding   = {left = 12, right = 16},
		child_gap = 4,
		alignment = {.Start, .Center},
		color     = s.surface_container,
		shadow    = shadows[:shadow_count],
	}, id, ctx) {
		for ico, i in action_icons {
			if icon_button(ico, {variant = .Standard}, sati.id("ba", u64(i)), ctx) {
				action_idx = i
			}
		}
		if sati.box({width = sati.grow()}, "sp", ctx) {}
		if len(fab_icon) > 0 {
			fab_clicked = fab(fab_icon, {size = .Regular, color_role = .Secondary}, "bar_fab", ctx)
		}
	}
	return action_idx, fab_clicked
}

// M3 Expressive Docked Toolbar: full-width 64dp edge-docked toolbar (Standard or Vibrant).
@(private)
close_docked_toolbar_if :: proc(
	vibrant: bool = false,
	id: sati.ID = "m3_docked_tb",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {sati.close_box(ctx)}
}

@(deferred_in_out = close_docked_toolbar_if)
docked_toolbar :: proc(
	vibrant: bool = false,
	id: sati.ID = "m3_docked_tb",
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	bg := vibrant ? s.primary_container : s.surface_container
	top_b := [1]sati.Border{{width = {top = 1}, color = s.outline_variant}}
	return sati.open_rich_box({
		width     = sati.grow(),
		height    = sati.fixed(64),
		padding   = {left = 16, right = 16},
		child_gap = 8,
		alignment = {.Center, .Center},
		color     = bg,
		border    = vibrant ? nil : top_b[:],
	}, id, ctx)
}

// M3 Search View: expanded docked/full search surface with back button, live input, and suggestion rows.
// Returns index of clicked suggestion or -1.
search_view :: proc(
	open: ^bool,
	buffer: ^[dynamic]u8,
	suggestions: []string,
	placeholder: string = "Search…",
	id: sati.ID = "m3_search_view",
	ctx: ^sati.Context = nil,
) -> int {
	if open == nil || !open^ || buffer == nil {return -1}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return -1
	}

	s := scheme(ctx)
	t := get_theme(ctx)
	picked := -1
	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)

	if sati.rich_box({
		width           = sati.grow(),
		height          = sati.grow(),
		alignment       = {.Center, .Start},
		padding         = {top = 36, left = 24, right = 24},
		color           = with_alpha(s.scrim, 0.32),
		consume_pointer = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 95,
		},
	}, id, ctx) {
		scrim_el := sati.get_element_id(ctx = ctx)
		if sati.interact(scrim_el, {pointer_only = true}, ctx).activated {
			open^ = false
			sati.request_frame(ctx)
			return -1
		}

		if sati.rich_box({
			layout_direction = .TopToBottom,
			width            = sati.grow(max = 580),
			height           = sati.fit(max = 440),
			color            = s.surface_container_high,
			corner_radius    = shape_corners(.Extra_Large),
			shadow           = shadows[:shadow_count],
			consume_pointer  = true,
			clip             = {horizontal = true, vertical = true},
		}, "card", ctx) {
			// Header bar with back arrow, text_input, and clear button.
			if sati.box({
				width     = sati.grow(),
				height    = sati.fixed(56),
				padding   = {left = 8, right = 8},
				child_gap = 6,
				alignment = {.Start, .Center},
			}, "hdr", ctx) {
				if icon_button("←", {variant = .Standard}, "back", ctx) {
					open^ = false
					sati.request_frame(ctx)
				}
				in_cfg := sati.DEFAULT_TEXT_INPUT
				in_cfg.explicit_style = true
				in_cfg.width = sati.grow()
				in_cfg.height = sati.fixed(28)
				in_cfg.padding = {}
				in_cfg.color = nil
				in_cfg.border = {}
				in_cfg.font = t.font_regular
				in_cfg.font_size = TYPE_SCALE[.Body_Large].font_size
				in_cfg.line_height = TYPE_SCALE[.Body_Large].line_height
				in_cfg.text_color = s.on_surface
				in_cfg.placeholder = placeholder
				in_cfg.placeholder_color = s.on_surface_variant
				in_cfg.caret_color = s.primary
				in_cfg.selection_color = with_alpha(s.primary, 0.28)
				res := sati.text_input(buffer, in_cfg, "in", ctx)
				if res.submitted {
					open^ = false
					sati.request_frame(ctx)
				}
				if len(buffer^) > 0 {
					if icon_button("✕", {variant = .Standard}, "clr", ctx) {
						clear(buffer)
						sati.request_frame(ctx)
					}
				}
			}
			divider(id = "d", ctx = ctx)
			// Suggestion list.
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.fit(max = 360),
				padding          = {top = 6, bottom = 8},
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "list", ctx) {
				for sug, i in suggestions {
					if list_item(sug, {leading_icon = "⌕"}, sati.id("sg", u64(i)), ctx) {
						clear(buffer)
						append(buffer, sug)
						picked = i
						open^ = false
						sati.request_frame(ctx)
					}
				}
			}
		}
	}
	return picked
}

Carousel_Item :: struct {
	title:    string,
	subtitle: string,
	color:    sati.RGBA,
	fg:       sati.RGBA,
}

@(private)
Carousel_State :: struct {
	offset:   f32,
	dragging: bool,
	start_x:  f32,
	start_of: f32,
}

// M3 Multi-Browse / Hero Carousel: horizontal drag-scrollable card strip with dynamic focus sizing.
// Returns clicked card index or -1.
carousel :: proc(
	items: []Carousel_Item,
	height: f32 = 160,
	id: sati.ID = "m3_carousel",
	ctx: ^sati.Context = nil,
) -> int {
	if len(items) == 0 {return -1}
	clicked := -1

	if sati.box({
		width     = sati.grow(),
		height    = sati.fixed(height),
		child_gap = 10,
		clip      = {horizontal = true, vertical = true},
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Carousel_State, el, ctx)
		resp := sati.interact(el, {pointer_only = true}, ctx)
		max_off := max(f32(len(items) - 1) * 140, 0)
		if st != nil {
			if resp.pressed {
				st.dragging = true
				st.start_x = resp.pointer_position.x
				st.start_of = st.offset
			}
			if resp.released && st.dragging {
				st.dragging = false
			} else if (resp.captured || resp.dragging) && st.dragging {
				st.offset = clamp(st.start_of - (resp.pointer_position.x - st.start_x), 0, max_off)
				sati.request_frame(ctx)
			}
		}

		cur_focus := st != nil ? st.offset / 140 : 0
		for item, i in items {
			dist := abs(f32(i) - cur_focus)
			// Hero card widens to 220dp when focused, medium 150dp, compact 72dp when far.
			card_w := clamp(220 - dist * 70, 72, 220)
			c_id := sati.id("cc", u64(i))
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.fixed(card_w),
				height           = sati.grow(),
				padding          = sati.insets(16),
				alignment        = {.Start, .End},
				color            = item.color,
				corner_radius    = shape_corners(.Extra_Large),
				clip             = {horizontal = true, vertical = true},
			}, c_id, ctx) {
				c_el := sati.get_element_id(ctx = ctx)
				c_r := sati.interact(c_el, {}, ctx)
				if c_r.hovered || c_r.held {sati.set_cursor(.Pointer, ctx)}
				if c_r.activated {
					clicked = i
					if st != nil {
						st.offset = clamp(f32(i) * 140, 0, max_off)
						sati.request_frame(ctx)
					}
				}
				if card_w >= 115 {
					text(item.title, .Title_Medium, item.fg, ellipsis = true, ctx = ctx)
					if len(item.subtitle) > 0 {
						text(item.subtitle, .Body_Small, with_alpha(item.fg, 0.80), ellipsis = true, ctx = ctx)
					}
				}
			}
		}
	}
	return clicked
}

@(private)
Pull_Refresh_State :: struct {
	dragging: bool,
	start_y:  f32,
	pull_y:   f32,
}

// M3 Pull-to-Refresh header: drag down >= 64px (mouse or touch) to trigger refreshing^ = true.
// Returns true on the frame a refresh is triggered.
pull_to_refresh :: proc(
	refreshing: ^bool,
	label: string = "Pull down to refresh",
	id: sati.ID = "m3_ptr",
	ctx: ^sati.Context = nil,
) -> bool {
	if refreshing == nil {return false}
	s := scheme(ctx)
	triggered := false
	THRESHOLD :: f32(64)

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.fit(min = 52),
		padding          = {top = 8, bottom = 8},
		alignment        = {.Center, .Center},
		color            = s.surface_container_low,
		corner_radius    = shape_corners(.Medium),
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Pull_Refresh_State, el, ctx)
		resp := sati.interact(el, {pointer_only = true}, ctx)
		if resp.hovered || resp.captured || resp.dragging {
			sati.set_cursor(.Resize_Vertical, ctx)
		}
		if st != nil {
			if resp.pressed {
				st.dragging = true
				st.start_y = resp.pointer_position.y
				st.pull_y = 0
			}
			if resp.released && st.dragging {
				if st.pull_y >= THRESHOLD {
					refreshing^ = true
					triggered = true
				}
				st.dragging = false
				st.pull_y = 0
				sati.request_frame(ctx)
			} else if (resp.captured || resp.dragging) && st.dragging {
				st.pull_y = clamp(resp.pointer_position.y - st.start_y, 0, 100)
				sati.request_frame(ctx)
			}
		}

		pull := st != nil ? st.pull_y : 0
		if refreshing^ {
			if sati.box({child_gap = 12, alignment = {.Center, .Center}}, "ref", ctx) {
				loading_indicator(36, true, "ld", ctx)
				text("Refreshing…", .Label_Large, s.primary, ctx = ctx)
				if button("Stop", {variant = .Text}, "stp", ctx) {
					refreshing^ = false
					sati.request_frame(ctx)
				}
			}
		} else if pull > 4 {
			frac := clamp(pull / THRESHOLD, 0, 1)
			if sati.box({child_gap = 10, alignment = {.Center, .Center}}, "chg", ctx) {
				circular_progress(frac, false, 28, id = "cp", ctx = ctx)
				text(frac >= 1 ? "Release to refresh" : label, .Label_Large, s.on_surface_variant, ctx = ctx)
			}
		} else {
			_ = math.PI
			text(label, .Label_Medium, s.on_surface_variant, ctx = ctx)
		}
	}
	return triggered
}
