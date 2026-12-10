package sati

import "core:testing"

@(test)
toggle_commits_drag_at_release_and_accepts_a_flick :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	on := false
	frame :: proc(ctx: ^Context, on: ^bool) -> bool {
		if !begin_frame(ctx) {return false}
		_ = toggle("Sound", on, id = "switch", ctx = ctx)
		return end_frame(ctx)
	}
	if !testing.expect(t, frame(&ctx, &on)) {return}
	track, found := previous_bounds(child_id("switch", "track", ctx = &ctx), &ctx)
	if !testing.expect(t, found) {return}
	start := [2]f32{track.x+6, track.y+track.height*0.5}
	end := start + {25, 0}
	input_push(&state.interaction, {kind = .Pointer_Down, position = start, timestamp_ns = 100_000_000})
	input_push(&state.interaction, {kind = .Pointer_Move, position = end, timestamp_ns = 250_000_000})
	if !testing.expect(t, frame(&ctx, &on)) {return}
	testing.expect(t, !on)
	input_push(&state.interaction, {kind = .Pointer_Up, position = end, timestamp_ns = 400_000_000})
	if !testing.expect(t, frame(&ctx, &on)) {return}
	testing.expect(t, on)
	for _ in 0 ..< 40 {
		advance_time(0.016, &ctx)
		if !testing.expect(t, frame(&ctx, &on)) {return}
	}
	// Only a quarter of the track, but fast enough to turn off.
	start.x = track.x + track.width - 6
	end = start - {4, 0}
	input_push(&state.interaction, {kind = .Pointer_Down, position = start, timestamp_ns = 500_000_000})
	input_push(&state.interaction, {kind = .Pointer_Move, position = end, timestamp_ns = 510_000_000})
	input_push(&state.interaction, {kind = .Pointer_Up, position = end, timestamp_ns = 515_000_000})
	if !testing.expect(t, frame(&ctx, &on)) {return}
	testing.expect(t, !on)
}

@(test)
slider_precision_scrubbing_works_on_both_axes :: proc(t: ^testing.T) {
	for vertical in ([2]bool{false, true}) {
		ctx: Context
		if !testing.expect(t, init_headless(220, 220, ctx = &ctx) == .None) {return}
		defer deinit(&ctx)
		state := get_context_state(&ctx)
		cfg := DEFAULT_SLIDER
		cfg.precision_scrubbing = true
		cfg.width, cfg.height = fixed(112), fixed(24)
		start, far, moved: [2]f32 = {56, 12}, {56, 72}, {76, 72}
		back := [2]f32{76, 12}
		if vertical {
			cfg.orientation = .Vertical
			cfg.width, cfg.height = fixed(24), fixed(112)
			start, far, moved, back = {12, 56}, {72, 56}, {72, 36}, {12, 36}
		}
		value: f32 = 0.5
		draw :: proc(ctx: ^Context, cfg: Slider_Config, value: ^f32) -> bool {
			if !begin_frame(ctx) {return false}
			_ = slider(value, config = cfg, id = "slider", ctx = ctx)
			return end_frame(ctx)
		}
		if !testing.expect(t, draw(&ctx, cfg, &value)) {return}
		input_push(&state.interaction, {kind = .Pointer_Down, position = start})
		input_push(&state.interaction, {kind = .Pointer_Move, position = far})
		if !testing.expect(t, draw(&ctx, cfg, &value)) {return}
		testing.expect_value(t, value, f32(0.5))
		input_push(&state.interaction, {kind = .Pointer_Move, position = moved})
		if !testing.expect(t, draw(&ctx, cfg, &value)) {return}
		testing.expect(t, abs(value - 0.6) < 0.00001)
		input_push(&state.interaction, {kind = .Pointer_Move, position = back})
		if !testing.expect(t, draw(&ctx, cfg, &value)) {return}
		testing.expect(t, abs(value - 0.6) < 0.00001)
	}
}

@(test)
stepped_slider_haptic_only_fires_on_value_changes :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	set_headless_platform_capabilities({.Haptics}, &ctx)
	state := get_context_state(&ctx)
	value: f32 = 0.5
	draw :: proc(ctx: ^Context, value: ^f32) -> bool {
		if !begin_frame(ctx) {return false}
		cfg := DEFAULT_SLIDER
		cfg.width = fixed(112)
		cfg.haptic_steps = true
		_ = slider(value, value_step = 0.1, config = cfg, id = "slider", ctx = ctx)
		return end_frame(ctx)
	}
	if !testing.expect(t, draw(&ctx, &value)) {return}
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 1, position = {56, 12}})
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 1, position = {66, 12}})
	if !testing.expect(t, draw(&ctx, &value)) {return}
	testing.expect(t, abs(value - 0.6) < 0.00001)
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 1, position = {67, 12}})
	if !testing.expect(t, draw(&ctx, &value)) {return}
	if testing.expect_value(t, len(state.headless_platform.haptics_triggered), 1) {
		testing.expect_value(t, state.headless_platform.haptics_triggered[0], Haptic_Kind.Selection_Tick)
	}
}
