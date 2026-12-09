package sati

import "core:testing"

@(test)
rich_text_formatting_undo_clipboard_and_list :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, "Hello world")

	doc: Rich_Text
	doc.spans.allocator = context.allocator
	defer rich_text_destroy(&doc)

	cfg := DEFAULT_TEXT_INPUT
	cfg.multiline = true
	cfg.rich = &doc
	cfg.width = fixed(240)
	cfg.height = fixed(120)

	// Focus editor and select "Hello" (0..5), then toggle Bold and Italic.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	rt_id := get_element_id("rt", &ctx)
	set_focus(rt_id, ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	state.text_edit.selection = {0, 5}
	testing.expect(test, rich_text_toggle(&doc, .Bold, "rt", &ctx))
	testing.expect(test, rich_text_toggle(&doc, .Italic, "rt", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect_value(test, len(doc.spans), 2)

	// Undo should revert Italic, keeping Bold.
	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, len(doc.spans), 1)
	testing.expect_value(test, doc.spans[0].mark, Rich_Mark.Bold)

	// Copy "Hello" (0..5) with Bold span, move caret to end, and paste -> Bold span preserved.
	state.text_edit.selection = {0, 5}
	input_push(&state.interaction, {kind = .Key_Down, key = .C, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	state.text_edit.selection = {len(buf), len(buf)}
	input_push(&state.interaction, {kind = .Key_Down, key = .V, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect_value(test, string(buf[:]), "Hello worldHello")
	testing.expect_value(test, len(doc.spans), 2)
	testing.expect(test, doc.spans[1].start == 11 && doc.spans[1].end == 16 && doc.spans[1].mark == .Bold)

	// Paste as plain over the bold copy must remove its inherited formatting;
	// undo restores the copied bold span.
	state.text_edit.selection = {11, 16}
	text_bridge_push_command(state, {kind = .Paste_Plain, expected_revision = state.text_bridge.revision})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "Hello worldHello")
	testing.expect_value(test, len(doc.spans), 1)

	text_bridge_push_command(state, {kind = .Undo})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "Hello worldHello")
	testing.expect_value(test, len(doc.spans), 2)
	testing.expect(test, doc.spans[1].start == 11 && doc.spans[1].end == 16 && doc.spans[1].mark == .Bold)

	// Insert bulleted list item.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "rt", &ctx)
	testing.expect(test, rich_text_list_item(&doc, false, "rt", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "Hello worldHello\n• ")
}

@(test)
context_menu_keyboard_invocation_and_checked_items :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	items := [?]Menu_Item{
		{label = "First", checked = true},
		{label = "Disabled", disabled = true},
		{label = "Third", checked = false},
	}

	frame :: proc(items: []Menu_Item, ctx: ^Context) -> (int, bool, bool) {
		if !begin_frame(ctx) {return -1, false, false}
		if open_box({width = fixed(80), height = fixed(30)}, "target", ctx) {
			_ = interact({}, {}, ctx)
			close_box(ctx)
		}
		idx, clicked := context_menu("target", items, DEFAULT_CONTEXT_MENU, ctx = ctx)
		return idx, clicked, end_frame(ctx)
	}

	_, _, ok := frame(items[:], &ctx)
	if !testing.expect(test, ok) {return}

	// Focus target and invoke context menu with Shift+F10.
	set_focus(get_element_id("target", &ctx), ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .F10, modifiers = {.Shift}})
	_, clicked, ok2 := frame(items[:], &ctx)
	testing.expect(test, ok2 && !clicked)

	// Down skips disabled item (index 1) -> lands on index 2, Enter activates it.
	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	_, _, ok3 := frame(items[:], &ctx)
	testing.expect(test, ok3)

	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	idx, clicked4, ok4 := frame(items[:], &ctx)
	testing.expect(test, ok4 && clicked4 && idx == 2)
}

@(test)
tabs_home_end_and_custom_label :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	labels := [?]string{"One", "Two", "Three"}
	selected := 0
	cfg := DEFAULT_TABS
	cfg.scroll_overflow = true
	cfg.draw_label = proc(index: int, ink: RGBA, ctx: ^Context) {
		text("Custom", {font_size = 12, color = ink}, ctx)
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = tabs(&selected, labels[:], cfg, "tabs", &ctx)
	set_focus(get_element_id("tabs", &ctx), ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Key_Down, key = .End})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	changed := tabs(&selected, labels[:], cfg, "tabs", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, changed && selected == 2)

	input_push(&state.interaction, {kind = .Key_Down, key = .Home})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	changed = tabs(&selected, labels[:], cfg, "tabs", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, changed && selected == 0)
}

@(test)
virtual_list_stable_id_selection_and_scroll_anchor :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 180, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	selected := 1 // Initially key 200.
	keys1 := [?]u64{100, 200, 300, 400, 500, 600, 700, 800, 900, 1000}
	keys2 := [?]u64{50, 75, 100, 300, 200, 400, 500, 600, 700, 800, 900, 1000}

	run_list :: proc(keys: []u64, selected: ^int, ctx: ^Context) -> (Element_ID, bool) {
		if !begin_frame(ctx) {return {}, false}
		vp: Element_ID
		{
			cfg := DEFAULT_VIRTUAL_LIST
			cfg.pane.height = fixed(120)
			cfg.row_height = 30
			cfg.row_keys = keys
			cfg.anchor_scroll = true
			scope: Virtual_List_Scope
			res := virtual_list(&scope, len(keys), selected, cfg, "vlist", ctx)
			for row in res.first ..< res.last {
				if list_row(&scope, row) {
					text("Row", {font_size = 12}, ctx)
				}
			}
			vp = scope.viewport_id
		}
		return vp, end_frame(ctx)
	}

	vp, ok := run_list(keys1[:], &selected, &ctx)
	if !testing.expect(test, ok && selected == 1) {return}

	// Scroll down to row 3 (key 400, y = 90).
	set_scroll_offset({0, 90}, vp, &ctx)
	_, ok = run_list(keys1[:], &selected, &ctx)
	if !testing.expect(test, ok) {return}

	// Insert two rows above and reorder key 200 to index 4.
	// Key 200 selection should follow to index 4; key 400 (now index 5, y = 150) should stay anchored!
	_, ok = run_list(keys2[:], &selected, &ctx)
	testing.expect(test, ok)
	testing.expect_value(test, selected, 4)
	info := get_scroll_info(vp, &ctx)
	testing.expect(test, info.found && info.offset.y == 150)
}

@(test)
toast_stack_badge_spinner_and_truncated_text :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	queue: Toast_Queue
	queue.items.allocator = context.allocator
	defer delete(queue.items)

	id1 := toast_push(&queue, "Message archived", "Undo", 2.0, &ctx)
	testing.expect(test, id1 != 0 && len(queue.items) == 1)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	badge("3", ctx = &ctx)
	spinner(ctx = &ctx)
	if open_box({width = fixed(40), height = fixed(24)}, "narrow", &ctx) {
		_ = truncated_text("This text is definitely wider than forty pixels", id = "tt_long", ctx = &ctx)
		close_box(&ctx)
	}
	if open_box({width = fixed(200), height = fixed(24)}, "wide", &ctx) {
		_ = truncated_text("Hi", id = "tt_short", ctx = &ctx)
		close_box(&ctx)
	}
	_ = toast_stack(&queue, ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Second frame has previous_bounds so truncated_text detects overflow accurately.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	long_ov, short_ov: bool
	if open_box({width = fixed(40), height = fixed(24)}, "narrow", &ctx) {
		long_ov = truncated_text("This text is definitely wider than forty pixels", id = "tt_long", ctx = &ctx)
		close_box(&ctx)
	}
	if open_box({width = fixed(200), height = fixed(24)}, "wide", &ctx) {
		short_ov = truncated_text("Hi", id = "tt_short", ctx = &ctx)
		close_box(&ctx)
	}
	_ = toast_stack(&queue, ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, long_ov && !short_ov)

	// Dismissing removes the toast.
	testing.expect(test, toast_dismiss(&queue, id1))
	testing.expect_value(test, len(queue.items), 0)
}
