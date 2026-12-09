package sati

import "core:testing"
import SDL "../vendor/sdl3"

@(test)
platform_lifecycle_suspend_resume_skips_present_without_failures :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	if !testing.expect(t, end_frame(&ctx)) {return}

	platform_lifecycle_suspend(state)
	testing.expect(t, state.app_backgrounded)
	testing.expect(t, state.surface_suspended)

	_, scheduled := get_frame_deadline(state)
	testing.expect(t, !scheduled)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, !end_frame(&ctx))
	testing.expect(t, state.present_skip_transient)
	testing.expect_value(t, state.frame_failures, u32(0))

	platform_lifecycle_resume(state)
	testing.expect(t, !state.app_backgrounded)
	testing.expect(t, !state.surface_suspended)
	testing.expect_value(t, state.redraw_frames, u8(2))

	_, resumed_scheduled := get_frame_deadline(state)
	testing.expect(t, resumed_scheduled)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, end_frame(&ctx))
	testing.expect_value(t, state.frame_failures, u32(0))
}

@(test)
theme_mode_system_tracks_platform_metrics :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	set_theme(.System, ctx = &ctx)
	set_headless_platform_metrics({system_theme = .Light, ui_scale = 1, font_scale = 1}, &ctx)
	testing.expect_value(t, get_palette(&ctx).color_background, GRUVBOX.light.color_background)

	set_headless_platform_metrics({system_theme = .Dark, ui_scale = 1, font_scale = 1}, &ctx)
	testing.expect_value(t, get_palette(&ctx).color_background, GRUVBOX.dark.color_background)

	set_headless_platform_metrics({system_theme = .Unchanged, ui_scale = 1, font_scale = 1}, &ctx)
	testing.expect_value(t, get_palette(&ctx).color_background, GRUVBOX.dark.color_background)
}

@(test)
navigation_back_precedence_and_intercept :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// 1. Active composition is cleared first and stops Navigation_Back from bubbling.
	state.text_edit.composition = {active = true, start = 0, end = 2}
	input_push(&state.interaction, {kind = .Navigation_Back})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, !state.text_edit.composition.active)
	testing.expect(t, !back_pressed(&ctx))
	testing.expect(t, end_frame(&ctx))
	testing.expect_value(t, state.headless_platform.system_back_sent_count, 0)

	// 2. Active modal focus scope consumes Navigation_Back and sets back_intercept.
	open := true
	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		modal(&open, DEFAULT_MODAL, "dlg", &ctx)
		button("OK", {width = fixed(64), height = fixed(32)}, "ok", &ctx)
	}
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, state.headless_platform.back_intercept)

	input_push(&state.interaction, {kind = .Navigation_Back})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open {
		modal(&open, DEFAULT_MODAL, "dlg", &ctx)
		button("OK", {width = fixed(64), height = fixed(32)}, "ok", &ctx)
	}
	testing.expect(t, !open)
	testing.expect(t, !back_pressed(&ctx))
	testing.expect(t, end_frame(&ctx))
	testing.expect_value(t, state.headless_platform.system_back_sent_count, 0)

	// Reconcile one frame with modal closed so active_scope_id clears.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, !state.headless_platform.back_intercept)

	// 3. Unscoped Navigation_Back delivered to back_pressed(&ctx); app_handles_back sets intercept.
	set_back_navigation_handled(true, &ctx)
	input_push(&state.interaction, {kind = .Navigation_Back})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, back_pressed(&ctx))
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, state.headless_platform.back_intercept)
	testing.expect_value(t, state.headless_platform.system_back_sent_count, 0)

	// 4. Unconsumed Navigation_Back triggers send_system_back at end_frame.
	set_back_navigation_handled(false, &ctx)
	input_push(&state.interaction, {kind = .Navigation_Back})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, !state.headless_platform.back_intercept)
	testing.expect_value(t, state.headless_platform.system_back_sent_count, 1)
}

@(test)
low_memory_trims_renderer_scratch_and_font_runs :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	resize(&state.renderer.atlas.raster_pixels, 1024)
	state.fonts.runs[{pixel_size = 16}] = {}

	platform_handle_low_memory(state)

	testing.expect_value(t, len(state.renderer.atlas.raster_pixels), 0)
	testing.expect_value(t, cap(state.renderer.atlas.raster_pixels), 0)
	testing.expect_value(t, len(state.fonts.runs), 0)
}

@(test)
platform_helpers_and_headless_mocks :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	set_headless_platform_capabilities({.Touch_Screen, .Haptics}, &ctx)
	set_headless_platform_metrics({
		safe_area        = {left = 4, top = 24, right = 4, bottom = 16},
		keyboard_inset   = 280,
		keyboard_visible = true,
		system_theme     = .Light,
		ui_scale         = 2.0,
		font_scale       = 1.25,
	}, &ctx)

	testing.expect(t, .Touch_Screen in get_platform_capabilities(&ctx))
	testing.expect(t, .Haptics in get_platform_capabilities(&ctx))
	testing.expect_value(t, get_safe_area_insets(&ctx), Insets{left = 4, top = 24, right = 4, bottom = 16})
	testing.expect_value(t, get_keyboard_inset(&ctx), f32(280))
	testing.expect(t, is_keyboard_visible(&ctx))

	testing.expect(t, !has_clipboard_text(&ctx))
	testing.expect(t, set_clipboard_text("hello sati", &ctx))
	testing.expect(t, has_clipboard_text(&ctx))
	clip, ok := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect(t, ok)
	testing.expect_value(t, clip, "hello sati")

	testing.expect(t, trigger_haptic(.Confirm, &ctx))
	testing.expect(t, open_url("https://example.com", &ctx))
	testing.expect(t, show_window_system_menu({12, 34}, &ctx))

	state := get_context_state(&ctx)
	testing.expect_value(t, len(state.headless_platform.haptics_triggered), 1)
	testing.expect_value(t, state.headless_platform.haptics_triggered[0], Haptic_Kind.Confirm)
	testing.expect_value(t, state.headless_platform.last_opened_url, "https://example.com")
	testing.expect_value(t, state.headless_platform.system_menu_shown_count, 1)
	testing.expect_value(t, state.headless_platform.last_system_menu_pos, [2]f32{12, 34})
}

@(test)
sdl_ac_back_scancode_translates_to_navigation_back :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	ev: SDL.Event
	ev.type = .KEY_DOWN
	ev.key.scancode = .AC_BACK
	handle_event(&ev, &ctx)

	testing.expect_value(t, len(state.interaction.input.events), 1)
	testing.expect_value(t, state.interaction.input.events[0].kind, Input_Event_Kind.Navigation_Back)
}
