package main

import "core:fmt"
import "core:strings"
import sati "../../src"
import kde "../../src/widgets/kde"

LIST_DRAG :: u32(1)
DESKTOP_DRAG :: u32(2)
DRAG_ITEM_NAMES := [?]string{"Release notes", "Keyboard shortcuts", "Draft checklist"}
DESKTOP_DRAG_TEXT :: "Sati release notes — ready to review."

Drag_Demo :: struct {
	column: [len(DRAG_ITEM_NAMES)]int,
	preview_item: int,
	incoming, dropped: [dynamic]string,
	over_window: bool,
	outcome: string,
}

drag_demo := Drag_Demo{preview_item = -1}

destroy_drag_demo :: proc() {
	drag_clear_items(&drag_demo.incoming)
	drag_clear_items(&drag_demo.dropped)
	delete(drag_demo.incoming)
	delete(drag_demo.dropped)
}

drag_clear_items :: proc(items: ^[dynamic]string) {
	for item in items^ {delete(item)}
	clear(items)
}

collect_desktop_drops :: proc(ctx: ^sati.Context) {
	for {
		ev, ok := sati.poll_external_drop(ctx)
		if !ok {break}
		switch ev.kind {
		case .Begin:
			drag_clear_items(&drag_demo.incoming)
			drag_demo.over_window = true
			if g.trace_input {fmt.println("external drop entered")}
		case .Position:
		case .Leave:
			drag_clear_items(&drag_demo.incoming)
			drag_demo.over_window = false
			if g.trace_input {fmt.println("external drop left")}
		case .File, .Text:
			append(&drag_demo.incoming, strings.clone(ev.data))
			if g.trace_input {fmt.printf("external drop %v=%q\n", ev.kind, ev.data)}
		case .Complete:
			drag_clear_items(&drag_demo.dropped)
			drag_demo.dropped, drag_demo.incoming = drag_demo.incoming, drag_demo.dropped
			drag_demo.over_window = false
			if g.trace_input {fmt.printf("external drop items=%d\n", len(drag_demo.dropped))}
		}
	}
	if result, ready := sati.poll_external_drag_result(ctx); ready {
		drag_demo.outcome = result.status == .Finished ? "Text dropped in another app" : "Drag cancelled"
		if g.trace_input {fmt.printf("external drag %v %v\n", result.status, result.action)}
	}
}

draw_drag_and_drop :: proc(ctx: ^sati.Context) {
	if group_open("Move between lists", sati.grow(), ctx) {
		label("Drag an item from one list to the other.", ctx)
		if sati.box({width = sati.grow(), child_gap = 10, layout_direction = .LeftToRight}, "drag-lists", ctx) {
			moved, destination := -1, 0
			for title, column in ([2]string{"To review", "Reviewed"}) {
				if item := draw_drag_list(title, column, ctx); item >= 0 {
					moved, destination = item, column
				}
			}
			if moved >= 0 && drag_demo.column[moved] != destination {
				drag_demo.column[moved] = destination
				sati.request_frame(ctx)
				if g.trace_input {fmt.printf("list drag item=%q column=%d\n", DRAG_ITEM_NAMES[moved], destination)}
			}
		}
		sati.close_box(ctx)
	}
	if active, _, _ := sati.is_dragging(LIST_DRAG, ctx); active && drag_demo.preview_item >= 0 && drag_demo.preview_item < len(DRAG_ITEM_NAMES) {
		if sati.drag_preview({opacity = 1.0}, "list-drag-preview", ctx) {
			drag_demo_tile(DRAG_ITEM_NAMES[drag_demo.preview_item], "preview", ctx, interactive = false, dragging = true)
		}
	} else if drag_demo.preview_item >= 0 {
		drag_demo.preview_item = -1
		if g.trace_input {fmt.println("list drag ended")}
	}

	when ODIN_OS == .Windows || (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) {
		collect_desktop_drops(ctx)
		if group_open("Drag to another app", sati.grow(), ctx) {
			label("Drag the text below into a document in another app.", ctx)
			source := drag_demo_tile(DESKTOP_DRAG_TEXT, "desktop-source", ctx)
			if source.id != 0 && sati.drag_source(DESKTOP_DRAG, transmute([]u8)string(DESKTOP_DRAG_TEXT), source, ctx).dragging {
				if sati.start_external_drag({
					mime_type = "text/plain;charset=utf-8",
					payload = transmute([]u8)string(DESKTOP_DRAG_TEXT),
					icon_element = source,
					actions = {.Copy},
				}, ctx) {
					drag_demo.outcome = ""
					if g.trace_input {fmt.println("external drag started")}
				}
			}
			if drag_demo.outcome != "" {label(drag_demo.outcome, ctx)}
			sati.close_box(ctx)
		}
		if group_open("Receive files or text", sati.grow(), ctx) {
			hint := "Drop files or selected text anywhere on this window."
			if drag_demo.over_window {hint = "Release to drop."}
			label(hint, ctx)
			for value, i in drag_demo.dropped {
				sati.selectable_text(value, {font = g.style.font, font_size = g.style.font_size,
					color = g.style.palette.ink, width = sati.grow(), height = sati.fit(),
					multiline = true, wrap_words = true}, sati.id("received-item", u64(i)), ctx)
			}
			sati.close_box(ctx)
		}
	}
}

draw_drag_list :: proc(title: string, column: int, ctx: ^sati.Context) -> int {
	p := g.style.palette
	id := sati.id("drag-list", u64(column))
	config := sati.Box_Config{width = sati.grow(), height = sati.fixed(146), padding = sati.insets(6), child_gap = 4,
		layout_direction = .TopToBottom, color = p.view, border = {width = sati.insets(1), color = p.outline}}
	if !sati.open_box(config, id, ctx) {return -1}
	defer sati.close_box(ctx)
	drop := sati.drop_target(LIST_DRAG, {}, ctx)
	if drop.hovered {
		config.border.color = kde.kde_hover_color(p)
		sati.configure_box(config, ctx)
	}
	label(title, ctx)
	for item, i in DRAG_ITEM_NAMES {
		if drag_demo.column[i] != column {continue}
		is_ghost := drag_demo.preview_item == i
		source := drag_demo_tile(item, sati.id("drag-item", u64(i)), ctx, ghost = is_ghost)
		if source.id == 0 {continue}
		payload := [1]u8{u8(i)}
		if sati.drag_source(LIST_DRAG, payload[:], source, ctx).dragging {
			if g.trace_input && drag_demo.preview_item != i {fmt.printf("list drag started=%q\n", item)}
			drag_demo.preview_item = i
		}
	}
	if drop.dropped && len(drop.payload) == 1 && int(drop.payload[0]) < len(DRAG_ITEM_NAMES) {
		return int(drop.payload[0])
	}
	return -1
}

drag_demo_tile :: proc(value: string, id: sati.ID, ctx: ^sati.Context, interactive := true, dragging := false, ghost := false) -> sati.Element_ID {
	p := g.style.palette
	bg := ghost ? p.view : p.window
	border_col := dragging ? kde.kde_hover_color(p) : (ghost ? sati.RGBA{p.outline[0], p.outline[1], p.outline[2], 0.45} : p.outline)
	if !sati.open_box({width = sati.fit(min = 160), height = sati.fixed(32), padding = {left = 8, right = 8},
		alignment = {y = .Center}, color = bg, border = {width = sati.insets(1), color = border_col}}, id, ctx) {return {}}
	defer sati.close_box(ctx)
	element := sati.get_element_id({}, ctx)
	if interactive {_ = sati.interact(element, {pointer_only = true}, ctx)}
	text_col := ghost ? sati.RGBA{p.ink[0], p.ink[1], p.ink[2], 0.4} : p.ink
	sati.text(value, {font = g.style.font, font_size = g.style.font_size, color = text_col}, ctx = ctx)
	return element
}
