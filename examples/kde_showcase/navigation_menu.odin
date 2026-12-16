package main

import "core:fmt"
import sati "../../src"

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
	// A mnemonic and Return may be in one frame, before the menu panel has
	// a target in the published layout. Suppress the old anchor's activation
	// when that Return is selecting a row in the new menu.
	select_row := g.menu != .None && (sati.shortcut_pressed(.Enter, {}, ctx) ||
	              sati.shortcut_pressed(.Keypad_Enter, {}, ctx) || sati.shortcut_pressed(.Space, {}, ctx))

	anchors: [Showcase_Menu]sati.Element_ID
	if sati.box({width = sati.grow(), height = sati.fixed(24), color = sati.kde_menu_bar_color(p, ctx),
	             layout_direction = .LeftToRight, alignment = {y = .Center}, padding = {left = 4}}, "menu", ctx) {
		for title, i in ([2]string{"Go", "View"}) {
			menu := Showcase_Menu(i+1)
			anchor, response, opened := sati.open_control(sati.ID(title), ctx = ctx)
			if !opened {continue}
			anchors[menu] = anchor
			if response.activated && !open_go && !open_view && !select_row {
				g.menu, g.menu_row = g.menu == menu ? .None : menu, -1
				g.menu_pointer = sati.get_pointer_position(ctx)
			}
			fill: sati.Color
			if g.menu == menu || response.hovered {fill = p.selection}
			if sati.configure_box({width = sati.fixed(i == 0 ? 32 : 41), height = sati.grow(),
			                       color = fill, corner_radius = sati.corners(4),
			                       alignment = {x = .Center, y = .Center}}, ctx) {label(title, ctx)}
			sati.close_box(ctx)
		}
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
	appearance.width = sati.fixed(active == .Go ? 158 : 142)
	appearance.padding, appearance.child_gap, appearance.offset = sati.insets(4), 0, {}
	appearance.color, appearance.corner_radius = p.view, sati.corners(4)
	appearance.border = {{width = sati.insets(1), color = p.outline}}
	popup := sati.open_popover(&open, anchors[active], appearance, "menu-popup", ctx)
	if popup.opened {
		panel := sati.get_element_id({}, ctx)
		_ = sati.interact(panel, {}, ctx)
		if sati.get_focus(ctx) != panel {sati.set_focus(panel, false, ctx)}
		n := active == .Go ? len(PAGE_NAMES) : 1
		if sati.shortcut_pressed(.Down, {}, ctx) {g.menu_row = (g.menu_row+1) % n}
		if sati.shortcut_pressed(.Up, {}, ctx) {g.menu_row = g.menu_row <= 0 ? n-1 : g.menu_row-1}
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
	_, response, opened := sati.open_control(sati.id("menu-row", u64(index)), {keep_focus = true, pointer_only = true}, ctx)
	if !opened {return false}
	fill: sati.Color
	if response.hovered || index == g.menu_row {fill = g.style.palette.selection}
	if sati.configure_box({width = sati.grow(), height = sati.fixed(26), color = fill,
	                       layout_direction = .LeftToRight, child_gap = 6, padding = {left = 6, right = 6},
	                       corner_radius = sati.corners(4), alignment = {y = .Center}}, ctx) {
		if menu == .Go {
			sati.kde_icon(g.icons[Icon(index)], 16, ctx)
		} else if sati.box({width = sati.fixed(16), height = sati.fixed(16)}, ctx = ctx) {
			if g.show_inspector {sati.kde_icon(g.icons[.Ok], 16, ctx)}
		}
		label(title, ctx)
	}
	sati.close_box(ctx)
	return response.activated
}

draw_inspector :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	available := sati.get_viewport_size(ctx).x
	dividing_edge := available - g.inspector_width
	split := sati.Splitter_Config{thickness = 4, color = p.window, color_hovered = p.accent}
	if sati.splitter(&dividing_edge, .Horizontal, min(available-136, 560), available-136, split, "inspector-split", ctx) {
		g.inspector_width = available - dividing_edge
	}
	if sati.box({width = sati.fixed(g.inspector_width), height = sati.grow(), color = p.window,
	             layout_direction = .TopToBottom, border = {{width = sati.insets(1), color = p.outline}}}, "inspector", ctx) {
		if sati.box({width = sati.grow(), height = sati.fixed(26), color = p.group, padding = {left = 6, right = 4},
		             layout_direction = .LeftToRight, alignment = {y = .Center}}, "inspector-header", ctx) {
			label("Inspector", ctx)
			if sati.box({width = sati.grow()}, ctx = ctx) {}
			_, close, opened := sati.open_control("inspector-close", ctx = ctx)
			if opened {
				if sati.configure_box({width = sati.fixed(22), height = sati.grow(),
				                       alignment = {x = .Center, y = .Center}}, ctx) {
					sati.kde_icon(g.icons[.Close], 16, ctx)
				}
				sati.close_box(ctx)
				if close.activated {
					g.show_inspector = false
					if g.trace_input {fmt.println("inspector closed")}
					sati.request_frame(ctx)
				}
			}
		}
		if sati.box({width = sati.grow(), padding = sati.insets(12)}, ctx = ctx) {
			label(PAGE_HEADERS[g.page], ctx)
		}
	}
}
