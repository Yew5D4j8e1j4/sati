package sati

import "core:testing"

@(test)
failed_submission_does_not_publish_or_replay_click :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(160, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	config := Button_Config{width = fixed(64), height = fixed(32)}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	button("", config, "Add", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	add_id := get_element_id("Add", &ctx)

	for kind in ([2]Input_Event_Kind{.Pointer_Down, .Pointer_Up}) {
		input_push(&state.interaction, {kind = kind, position = {16, 16}, click_count = 1})
	}
	count := 0
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("", config, "Add", &ctx) {count += 1}
	button("", config, "new", &ctx)
	reject :: proc(_: ^State, _: ^Element_Frame) -> bool {return false}
	testing.expect(t, !end_frame_with_present(&ctx, reject))
	testing.expect_value(t, count, 1)
	old_target, _ := get_target_at_pointer(state, {16, 16})
	invisible_target, _ := get_target_at_pointer(state, {80, 16})
	testing.expect_value(t, old_target, add_id)
	testing.expect_value(t, invisible_target, Element_ID{})
	_, visible := previous_bounds("new", &ctx)
	testing.expect(t, !visible)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("", config, "Add", &ctx) {count += 1}
	button("", config, "new", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, count, 1)
	new_target, _ := get_target_at_pointer(state, {80, 16})
	testing.expect(t, new_target.id != 0 && new_target == get_element_id("new", &ctx))
}

@(test)
invalid_close_preserves_displayed_bounds :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(50), height = fixed(20)}, "one", &ctx) {close_box(&ctx)}
	if !testing.expect(t, end_frame(&ctx)) {return}
	for extra_close in ([2]bool{true, false}) {
		if !testing.expect(t, begin_frame(&ctx)) {return}
		if extra_close {close_box(&ctx)} else {open_box(id = "unclosed", ctx = &ctx)}
		testing.expect(t, !end_frame(&ctx))
		bounds, found := previous_bounds("one", &ctx)
		testing.expect(t, found)
		testing.expect_value(t, bounds, Bounds{0, 0, 50, 20})
		_, scheduled := get_frame_deadline(get_context_state(&ctx))
		testing.expect(t, !scheduled, "do not spin retrying an invalid declaration")
	}
}

@(test)
resize_suspends_pointer_until_fresh_frame :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(160, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	config := Button_Config{width = fixed(64), height = fixed(32)}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	button("", config, "Add", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	state.layout.viewport = {240, 120}
	for kind in ([2]Input_Event_Kind{.Pointer_Down, .Pointer_Up}) {
		input_push(&state.interaction, {kind = kind, position = {16, 16}, click_count = 1})
	}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	clicked_during_resize := button("", config, "Add", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !clicked_during_resize)

	for kind in ([2]Input_Event_Kind{.Pointer_Down, .Pointer_Up}) {
		input_push(&state.interaction, {kind = kind, position = {16, 16}, click_count = 1})
	}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	clicked_after_publish := button("", config, "Add", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, clicked_after_publish)
}

@(test)
failed_submission_does_not_leak_focus_scope :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	config := Button_Config{width = fixed(64), height = fixed(32)}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	button("", config, "outside", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	outside_id := get_element_id("outside", &ctx)
	set_focus("outside", ctx = &ctx)

	open := true
	if !testing.expect(t, begin_frame(&ctx)) {return}
	button("", config, "outside", &ctx)
	{
		modal(&open, DEFAULT_MODAL, "dlg", &ctx)
		button("", config, "ok", &ctx)
	}
	reject :: proc(_: ^State, _: ^Element_Frame) -> bool {return false}
	testing.expect(t, !end_frame_with_present(&ctx, reject))
	testing.expect_value(t, state.interaction.active_scope_id, Element_ID{})
	testing.expect_value(t, get_focus(&ctx), ID(outside_id))
}
