package main

import "core:fmt"
import "core:math"
import sati "../../src"
import kde "../../src/widgets/kde"

Showcase_Menu :: enum {None, Go, View}

draw_menu_bar :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	previous_menu := g.menu
	open_go := sati.shortcut_pressed(.G, {.Alt}, ctx) || sati.shortcut_pressed(.F10, {}, ctx)
	open_view := sati.shortcut_pressed(.V, {.Alt}, ctx)
	if open_go {
		g.menu, g.menu_row = .Go, 0
		g.menu_pointer = sati.get_pointer_position(ctx)
	}
	if open_view {
		g.menu, g.menu_row = .View, 0
		g.menu_pointer = sati.get_pointer_position(ctx)
	}
	if g.menu != .None {
		if sati.shortcut_pressed(.Left, {}, ctx) || sati.shortcut_pressed(.Right, {}, ctx) {
			g.menu, g.menu_row = g.menu == .Go ? .View : .Go, 0
		}
		if sati.shortcut_pressed(.Escape, {}, ctx) {g.menu = .None}
	}
	// Breeze SH_Menu_SpaceActivatesItem is false; only Enter/Keypad_Enter activate.
	select_row := g.menu != .None && (sati.shortcut_pressed(.Enter, {}, ctx) ||
	              sati.shortcut_pressed(.Keypad_Enter, {}, ctx))

	anchors: [Showcase_Menu]sati.Element_ID
	// Breeze QMainWindow tools area: header bg + 1px bottom separator, 0 bar margins.
	if sati.box({width = sati.grow(), height = sati.fit(min = 28), color = kde.kde_menu_bar_color(p, ctx),
	             layout_direction = .LeftToRight, alignment = {y = .Center},
	             border = {width = {bottom = 1}, color = p.outline}}, "menu", ctx) {
		for raw_title, i in ([2]string{"&Go", "&View"}) {
			menu := Showcase_Menu(i+1)
			m := kde.kde_parse_mnemonic(raw_title)
			opened := sati.open_box({}, sati.ID(m.display), ctx)
			if !opened {continue}
			anchor := sati.get_element_id({}, ctx)
			response := sati.interact({}, {activate_on = .Press}, ctx)
			anchors[menu] = anchor
			if response.pressed && !open_go && !open_view && !select_row {
				g.menu, g.menu_row = g.menu == menu ? .None : menu, -1
				g.menu_pointer = sati.get_pointer_position(ctx)
			}
			is_open := g.menu == menu
			is_hot := response.hovered
			fill: sati.Color
			ink := p.ink
			if is_open {
				fill = kde.kde_focus_color(p)
				ink = kde.kde_highlighted_text_color(p)
			} else if is_hot {
				fill = kde.kde_hover_color(p)
				ink = kde.kde_highlighted_text_color(p)
			}
			// Breeze MenuBarItem_MarginWidth = 10, MenuBarItem_MarginHeight = 6, radius 4.5.
			item_w := math.ceil(kde.kde_text_width(m.display, g.style, ctx)) + 20
			if sati.configure_box({width = sati.fixed(item_w), height = sati.fixed(f32(g.style.font_size) + 14),
			                       color = fill, corner_radius = sati.corners(4.5),
			                       alignment = {x = .Center, y = .Center}}, ctx) {
				kde.kde_mnemonic_text(raw_title, g.style, ctx, ink)
			}
			sati.close_box(ctx)
		}
		if g.menu == .None {sati.window_drag_region(ctx)}
	}
	if g.menu == .None {return}

	pointer := sati.get_pointer_position(ctx)
	if pointer != g.menu_pointer {
		g.menu_pointer = pointer
		for menu in Showcase_Menu {
			if menu == .None || menu == g.menu {continue}
			if b, ok := sati.previous_bounds(anchors[menu], ctx); ok &&
			   pointer.x >= b.x && pointer.x < b.x+b.width && pointer.y >= b.y && pointer.y < b.y+b.height {
				g.menu, g.menu_row = menu, -1
				break
			}
		}
	}
	active := g.menu
	if g.trace_input && active != previous_menu {fmt.printf("menu opened=%v\n", active)}
	open := true
	appearance := sati.DEFAULT_POPOVER
	appearance.width = sati.fixed(active == .Go ? 168 : 150)
	appearance.padding, appearance.child_gap, appearance.offset = sati.insets(4), 0, {}
	appearance.color, appearance.corner_radius = p.group, sati.corners(5)
	appearance.border = {width = sati.insets(1), color = p.outline}
	popup := sati.open_popover(&open, anchors[active], appearance, "menu-popup", ctx)
	if popup.opened {
		panel := sati.get_element_id({}, ctx)
		_ = sati.interact(panel, {}, ctx)
		if sati.get_focus(ctx) != panel {sati.set_focus(panel, false, ctx)}
		n := active == .Go ? len(PAGE_NAMES) : 1
		if sati.shortcut_pressed(.Down, {}, ctx) || sati.shortcut_pressed(.Tab, {}, ctx) {
			g.menu_row = (g.menu_row + 1) % n
		}
		if sati.shortcut_pressed(.Up, {}, ctx) || sati.shortcut_pressed(.Tab, {.Shift}, ctx) {
			g.menu_row = g.menu_row <= 0 ? n - 1 : g.menu_row - 1
		}
		if sati.shortcut_pressed(.Home, {}, ctx) {g.menu_row = 0}
		if sati.shortcut_pressed(.End, {}, ctx)  {g.menu_row = n - 1}
		for i in 0..<n {
			title := active == .Go ? PAGE_NAMES[Page(i)] : "Inspector"
			if draw_menu_row(title, active, i, ctx) || (select_row && i == g.menu_row) {
				if active == .Go {g.page = Page(i)}
				else {g.show_inspector = !g.show_inspector}
				if g.trace_input {fmt.printf("menu chosen=%s inspector=%v\n", title, g.show_inspector)}
				open = false
			}
		}
		sati.close_popover(popup, ctx)
	}
	if !open {g.menu = .None; sati.request_frame(ctx)}
}

draw_menu_row :: proc(title: string, menu: Showcase_Menu, index: int, ctx: ^sati.Context) -> bool {
	opened := sati.open_box({}, sati.id("menu-row", u64(index)), ctx)
	response := opened ? sati.interact({}, {keep_focus = true, pointer_only = true}, ctx) : sati.Response{}
	if !opened {return false}
	if response.hovered {g.menu_row = index}
	p := g.style.palette
	focus := kde.kde_focus_color(p)
	is_selected := index == g.menu_row || response.hovered
	is_sunken := response.held
	fill: sati.Color
	bd := sati.Border{width = sati.insets(1), color = focus}
	ink := p.ink
	if is_sunken {
		fill = focus
		ink = kde.kde_highlighted_text_color(p)
	} else if is_selected {
		fill = kde.kde_alpha(focus, 0.3)
	}
	if sati.configure_box({width = sati.grow(), height = sati.fixed(29), color = fill,
	                       border = (is_selected || is_sunken) ? bd : {},
	                       layout_direction = .LeftToRight, child_gap = 6, padding = {left = 8, right = 8},
	                       corner_radius = sati.corners(4.5), alignment = {y = .Center}}, ctx) {
		if menu == .Go {
			kde.kde_icon(g.icons[Icon(index)], 16, ctx)
		} else {
			// Breeze checkable QMenu item: 20x20 Breeze checkbox indicator (not checkmark icon).
			if sati.box({width = sati.fixed(20), height = sati.fixed(20), padding = sati.insets(2)}, ctx = ctx) {
				base_btn := p.button.a > 0 ? p.button : p.window
				chk_fill := g.show_inspector ? kde.kde_alpha(focus, 0.3) : base_btn
				chk_bd := g.show_inspector ? focus : p.outline
				if sati.box({width = sati.fixed(16), height = sati.fixed(16), color = chk_fill,
				             corner_radius = sati.corners(4),
				             border = {width = sati.insets(1), color = chk_bd}}, ctx = ctx) {
					if g.show_inspector {
						sati.draw_polyline({{4, 8}, {7, 11}, {12.5, 5.5}}, p.ink, 2.0, ctx = ctx)
					}
				}
			}
		}
		kde.kde_text(title, g.style, ctx, ink)
	}
	sati.close_box(ctx)
	return response.activated
}

draw_inspector :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	available := sati.get_viewport_size(ctx).x
	dividing_edge := available - g.inspector_width
	min_edge := max(f32(200), available - 560)
	max_edge := max(min_edge, available - 136)
	split := sati.Splitter_Config{thickness = 1, color = p.outline, color_hovered = p.outline, color_pressed = p.outline}
	if sati.splitter(&dividing_edge, .Horizontal, min_edge, max_edge, split, "inspector-split", ctx) {
		g.inspector_width = available - dividing_edge
	}
	// Breeze docked QDockWidget: 0px outer frame, transparent p.window title bar + 1px bottom line.
	if sati.box({width = sati.fixed(g.inspector_width), height = sati.grow(), color = p.window,
	             layout_direction = .TopToBottom}, "inspector", ctx) {
		if sati.box({width = sati.grow(), height = sati.fixed(30), color = p.window, padding = {left = 6, right = 2},
		             layout_direction = .LeftToRight, alignment = {y = .Center},
		             border = {width = {bottom = 1}, color = p.outline}}, "inspector-header", ctx) {
			label("Inspector", ctx)
			if sati.box({width = sati.grow()}, ctx = ctx) {}
			if kde.kde_button("", g.style, {width = sati.fixed(28), icon = g.icons[.Close], flat = true}, "inspector-close", ctx) {
				g.show_inspector = false
				if g.trace_input {fmt.println("inspector closed")}
				sati.request_frame(ctx)
			}
		}
		if sati.box({width = sati.grow(), padding = sati.insets(12)}, ctx = ctx) {
			label(PAGE_HEADERS[g.page], ctx)
		}
	}
}
