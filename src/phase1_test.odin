package sati

import "core:mem"
import "core:testing"

@(test)
touch_slop_distinguishes_tap_from_scroll :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	clicks := 0
	build := proc(ctx: ^Context, clicks: ^int) {
		scroll_pane({width = grow(), height = grow(), layout_direction = .TopToBottom, scroll = {vertical = true}}, "sp", ctx)
		if button("Btn", {width = fixed(120), height = fixed(40)}, "btn", ctx) {
			clicks^ += 1
		}
		box({width = fixed(100), height = fixed(600)}, "spacer", ctx)
	}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Small movement (< 8dp) activates button.
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 20}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 1_000_000})
	input_push(&state.interaction, {kind = .Touch_Move, position = {20, 15}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 20_000_000})
	input_push(&state.interaction, {kind = .Touch_Up, position = {20, 15}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 40_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, clicks, 1)
	testing.expect_value(t, state.interaction.hovered_target_id, Element_ID{})

	// Large movement (>= 8dp) scrolls and does NOT click button.
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 30}, pointer_kind = .Touch, pointer_id = 2, timestamp_ns = 100_000_000})
	input_push(&state.interaction, {kind = .Touch_Move, position = {20, 10}, pointer_kind = .Touch, pointer_id = 2, timestamp_ns = 130_000_000})
	input_push(&state.interaction, {kind = .Touch_Up, position = {20, 10}, pointer_kind = .Touch, pointer_id = 2, timestamp_ns = 150_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, clicks, 1)
	info := get_scroll_info(scroll_pane_viewport_id("sp", &ctx), &ctx)
	testing.expect(t, info.offset.y > 0)
}

@(test)
touch_fling_decays_and_tap_stops_fling_without_click :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	clicks := 0
	build := proc(ctx: ^Context, clicks: ^int) {
		scroll_pane({width = grow(), height = grow(), layout_direction = .TopToBottom, scroll = {vertical = true}}, "sp", ctx)
		if button("Btn", {width = fixed(120), height = fixed(40)}, "btn", ctx) {
			clicks^ += 1
		}
		box({width = fixed(100), height = fixed(2000)}, "spacer", ctx)
	}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Fast upward swipe -> starts fling.
	state.headless_time_ns = 100_000_000
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 150}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 100_000_000})
	input_push(&state.interaction, {kind = .Touch_Move, position = {20, 100}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 120_000_000})
	input_push(&state.interaction, {kind = .Touch_Up, position = {20, 50}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 140_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.touch.momentum.active)
	offset_after_swipe := get_scroll_info(scroll_pane_viewport_id("sp", &ctx), &ctx).offset.y

	// Advance 16ms -> momentum scrolls further.
	state.headless_time_ns += 16_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, get_scroll_info(scroll_pane_viewport_id("sp", &ctx), &ctx).offset.y > offset_after_swipe)
	testing.expect(t, state.touch.momentum.active)

	// Tap while flinging -> stops momentum and absorbs click.
	state.headless_time_ns += 16_000_000
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 20}, pointer_kind = .Touch, pointer_id = 2, timestamp_ns = state.headless_time_ns})
	input_push(&state.interaction, {kind = .Touch_Up, position = {20, 20}, pointer_kind = .Touch, pointer_id = 2, timestamp_ns = state.headless_time_ns + 10_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !state.touch.momentum.active)
	testing.expect_value(t, clicks, 0)

	// Start another fling and let it decay naturally to stop.
	state.headless_time_ns += 50_000_000
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 150}, pointer_kind = .Touch, pointer_id = 3, timestamp_ns = state.headless_time_ns})
	input_push(&state.interaction, {kind = .Touch_Move, position = {20, 100}, pointer_kind = .Touch, pointer_id = 3, timestamp_ns = state.headless_time_ns + 20_000_000})
	input_push(&state.interaction, {kind = .Touch_Up, position = {20, 50}, pointer_kind = .Touch, pointer_id = 3, timestamp_ns = state.headless_time_ns + 40_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx, &clicks)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.touch.momentum.active)

	for _ in 0 ..< 200 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		build(&ctx, &clicks)
		if !testing.expect(t, end_frame(&ctx)) {return}
		if !state.touch.momentum.active {break}
	}
	testing.expect(t, !state.touch.momentum.active)
}

@(test)
touch_long_press_schedules_wake_and_triggers_haptic :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Hold", {width = fixed(120), height = fixed(40)}, "hold", ctx = &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	state.headless_time_ns = 1_000_000_000
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 20}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 1_000_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Hold", {width = fixed(120), height = fixed(40)}, "hold", ctx = &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.frame_wake_at_ns, u64(1_000_000_000) + LONG_PRESS_NS)

	state.headless_time_ns = 1_000_000_000 + LONG_PRESS_NS
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Hold", {width = fixed(120), height = fixed(40)}, "hold", ctx = &ctx)
	resp := get_response("hold", &ctx)
	testing.expect(t, resp.long_pressed)
	testing.expect_value(t, resp.press_pointer_kind, Pointer_Kind.Touch)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, len(state.headless_platform.haptics_triggered), 1)
	testing.expect_value(t, state.headless_platform.haptics_triggered[0], Haptic_Kind.Long_Press)
}

@(test)
keyboard_inset_shifts_focus_bounds_reveal :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	set_headless_platform_metrics({
		keyboard_inset   = 100,
		keyboard_visible = true,
		system_theme     = .Dark,
		ui_scale         = 1,
		font_scale       = 1,
	}, &ctx)

	build := proc(ctx: ^Context) {
		scroll_pane({width = grow(), height = grow(), layout_direction = .TopToBottom, scroll = {vertical = true}}, "sp", ctx)
		_ = button("Top", {width = fixed(120), height = fixed(40)}, "top_btn", ctx)
		{box({width = fixed(100), height = fixed(80)}, "gap", ctx)}
		_ = button("Bottom", {width = fixed(120), height = fixed(40)}, "bottom_btn", ctx)
		{box({width = fixed(100), height = fixed(200)}, "bottom_pad", ctx)}
	}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// First Tab focuses top_btn, second Tab focuses bottom_btn so route_input_events triggers focus_bounds_reveal.
	// bottom_btn is at y=[120..160]. With keyboard_inset=100 on 200px viewport,
	// visible bottom is 200 - 100 - 8 = 92, so focusing it must scroll >= 160 - 92 = 68.
	state := get_context_state(&ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	build(&ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	info := get_scroll_info(scroll_pane_viewport_id("sp", &ctx), &ctx)
	testing.expect(t, info.offset.y >= 68)
}

@(test)
native_dialogs_and_platform_file_roundtrip :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	h := open_file_dialog({title = "Open", allow_many = true}, &ctx)
	testing.expect(t, h != 0)
	_, finished := poll_file_dialog(h, context.temp_allocator, &ctx)
	testing.expect(t, !finished)

	dialog_complete_file(state, h, .Accepted, {"content://doc/1", "/tmp/a.txt"}, selected_filter = 0)
	res, ok := poll_file_dialog(h, context.allocator, &ctx)
	defer destroy_file_dialog_result(&res, context.allocator)
	testing.expect(t, ok)
	testing.expect_value(t, res.status, Dialog_Status.Accepted)
	testing.expect_value(t, len(res.paths), 2)
	testing.expect_value(t, res.paths[0], "content://doc/1")

	payload := transmute([]u8)string("hello content uri")
	testing.expect(t, platform_file_write_all("content://doc/1", payload, &ctx))
	read_back, rok := platform_file_read_all("content://doc/1", context.temp_allocator, &ctx)
	testing.expect(t, rok)
	testing.expect_value(t, string(read_back), "hello content uri")
}

@(test)
menu_bar_and_tray_hash_skip_unchanged_and_deliver_actions :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	file_items := [?]Menu_Entry{
		{id = 1, kind = .Item, label = "Open", shortcut = "Ctrl+O"},
		{id = 2, kind = .Checkbox, label = "Auto Save", checked = false},
	}
	spec := Menu_Bar_Spec{
		menus = {
			{id = 100, kind = .Submenu, label = "File", children = file_items[:]},
		},
	}

	_, trig1 := set_menu_bar(spec, &ctx)
	testing.expect(t, !trig1)
	testing.expect_value(t, state.headless_platform.menu_bar_sync_count, 1)

	// Identical spec skips sync.
	_, trig2 := set_menu_bar(spec, &ctx)
	testing.expect(t, !trig2)
	testing.expect_value(t, state.headless_platform.menu_bar_sync_count, 1)

	// Checked flag change triggers 1 new sync.
	file_items[1].checked = true
	menu_push_bar_action(state, 2)
	id, trig3 := set_menu_bar(spec, &ctx)
	testing.expect(t, trig3)
	testing.expect_value(t, id, u32(2))
	testing.expect_value(t, state.headless_platform.menu_bar_sync_count, 2)

	tray := create_tray("Sati", ctx = &ctx)
	testing.expect(t, tray != 0)
	sync_tray_menu(tray, file_items[:], "Sati", &ctx)
	sync_tray_menu(tray, file_items[:], "Sati", &ctx)
	testing.expect_value(t, state.headless_platform.tray_sync_count, 1)

	file_items[0].disabled = true
	sync_tray_menu(tray, file_items[:], "Sati", &ctx)
	testing.expect_value(t, state.headless_platform.tray_sync_count, 2)

	menu_push_tray_action(state, state.menus.trays[tray].tray_id, 1)
	tid, tok := poll_tray_action(tray, &ctx)
	testing.expect(t, tok)
	testing.expect_value(t, tid, u32(1))
	destroy_tray(tray, &ctx)
}

@(test)
mime_clipboard_and_primary_selection_middle_click_paste :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	set_headless_platform_capabilities({.Clipboard_MIME, .Primary_Selection}, &ctx)

	provide :: proc(mime: string, _: rawptr, allocator: mem.Allocator) -> ([]u8, bool) {
		if mime == "text/plain" {
			s := "mime-hello"
			out, err := make([]u8, len(s), allocator)
			if err != nil {return nil, false}
			copy(out, s)
			return out, true
		}
		return nil, false
	}
	testing.expect(t, set_clipboard_data({"text/plain"}, provide, ctx = &ctx))
	got, gok := get_clipboard_data("text/plain", context.temp_allocator, &ctx)
	testing.expect(t, gok)
	testing.expect_value(t, string(got), "mime-hello")

	testing.expect(t, set_primary_selection("primary-paste", &ctx))
	testing.expect(t, has_primary_selection(&ctx))

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hi "))
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {200, 15}, button = .Middle})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {200, 15}, button = .Middle})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.changed)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi primary-paste")
}

@(test)
touch_held_and_hover_feedback_lifecycle :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Btn1", {width = fixed(120), height = fixed(40)}, "btn1", &ctx)
	_ = button("Btn2", {width = fixed(120), height = fixed(40)}, "btn2", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Finger down on btn1 -> held=true and hovered=true while held.
	input_push(&state.interaction, {kind = .Touch_Down, position = {20, 20}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 1_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Btn1", {width = fixed(120), height = fixed(40)}, "btn1", &ctx)
	_ = button("Btn2", {width = fixed(120), height = fixed(40)}, "btn2", &ctx)
	r1 := get_response("btn1", &ctx)
	testing.expect(t, r1.held)
	testing.expect(t, r1.hovered)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Slide finger onto btn2 (no scroll parent -> .Touch_Track): btn2 hovered, btn1 not held.
	input_push(&state.interaction, {kind = .Touch_Move, position = {140, 20}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 20_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Btn1", {width = fixed(120), height = fixed(40)}, "btn1", &ctx)
	_ = button("Btn2", {width = fixed(120), height = fixed(40)}, "btn2", &ctx)
	r1_after := get_response("btn1", &ctx)
	r2_after := get_response("btn2", &ctx)
	testing.expect(t, !r1_after.held)
	testing.expect(t, r2_after.hovered)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Finger up -> cleared, no sticky hover or held state.
	input_push(&state.interaction, {kind = .Touch_Up, position = {140, 20}, pointer_kind = .Touch, pointer_id = 1, timestamp_ns = 30_000_000})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = button("Btn1", {width = fixed(120), height = fixed(40)}, "btn1", &ctx)
	_ = button("Btn2", {width = fixed(120), height = fixed(40)}, "btn2", &ctx)
	r2_up := get_response("btn2", &ctx)
	testing.expect(t, !r2_up.held)
	testing.expect(t, !r2_up.hovered)
	if !testing.expect(t, end_frame(&ctx)) {return}
}
