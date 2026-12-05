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

@(test)
start_hidden_only_when_not_explicitly_hidden_or_minimized :: proc(t: ^testing.T) {
	testing.expect(t, start_hidden(DEFAULT_WINDOW.window_flags))
	testing.expect(t, start_hidden({}))
	testing.expect(t, !start_hidden(DEFAULT_WINDOW.window_flags + {.HIDDEN}))
	testing.expect(t, !start_hidden(DEFAULT_WINDOW.window_flags + {.MINIMIZED}))

	ctx: Context
	if !testing.expect(t, init_headless(ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	testing.expect(t, !get_context_state(&ctx).show_on_first_frame)
}

@(test)
element_state_persists_gcs_and_survives_failed_frame :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	Probe :: struct {
		count: int,
	}

	// Frame 1: create state on "keep" and "drop", and verify same-frame lookup reuses the slot.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		if open_box({width = fixed(40), height = fixed(20)}, "keep", &ctx) {
			p, created := element_state(Probe, {}, &ctx)
			testing.expect(t, created && p != nil)
			p.count = 42
			p2, created2 := element_state(Probe, {}, &ctx)
			testing.expect(t, !created2 && p2 == p && p2.count == 42)
			close_box(&ctx)
		}
		if open_box({width = fixed(40), height = fixed(20)}, "drop", &ctx) {
			p, created := element_state(Probe, {}, &ctx)
			testing.expect(t, created && p != nil)
			p.count = 7
			close_box(&ctx)
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Frame 2 omits "drop", mutates "keep", and fails presentation ->
	// failed mutation rolls back and "drop" survives from prev.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(40), height = fixed(20)}, "keep", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, !created && p != nil && p.count == 42)
		p.count = 99
		close_box(&ctx)
	}
	reject :: proc(_: ^State, _: ^Element_Frame) -> bool {return false}
	testing.expect(t, !end_frame_with_present(&ctx, reject))

	// Frame 3 succeeds: verify rollback on "keep", survival of "drop".
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(40), height = fixed(20)}, "keep", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, !created && p != nil && p.count == 42)
		close_box(&ctx)
	}
	if open_box({width = fixed(40), height = fixed(20)}, "drop", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, !created && p != nil && p.count == 7)
		close_box(&ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Frame 4 omits "drop" cleanly so publish swaps prev <- curr and resets untouched entries.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(40), height = fixed(20)}, "keep", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, !created && p != nil && p.count == 42)
		close_box(&ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Frame 5: "drop" was evicted, "keep" remains, and explicit remove resets immediately.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(40), height = fixed(20)}, "keep", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, !created && p != nil && p.count == 42)
		close_box(&ctx)
	}
	if open_box({width = fixed(40), height = fixed(20)}, "drop", &ctx) {
		p, created := element_state(Probe, {}, &ctx)
		testing.expect(t, created && p != nil && p.count == 0)
		p.count = 13
		element_state_remove(Probe, {}, &ctx)
		p2, created2 := element_state(Probe, {}, &ctx)
		testing.expect(t, created2 && p2 != nil && p2.count == 0)
		close_box(&ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, len(state.element_states.prev.arena.blocks), 1)
	testing.expect_value(t, len(state.element_states.curr.arena.blocks), 1)
}
