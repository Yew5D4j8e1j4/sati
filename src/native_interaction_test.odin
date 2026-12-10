package sati

import "core:testing"

@(test)
spring_preserves_spatial_velocity_and_bounds_effects :: proc(t: ^testing.T) {
	for bounce in ([3]f32{-0.3, 0, 0.3}) {
		config := Spring_Config{duration = 0.4, bounce = bounce}
		single, divided := Spring_F32{}, Spring_F32{}
		_ = step_spring(&single, 1, 0.050, config)
		for _ in 0 ..< 5 {_ = step_spring(&divided, 1, 0.010, config)}
		testing.expect(t, abs(single.value - divided.value) < 0.00001)
		testing.expect(t, abs(single.velocity - divided.velocity) < 0.00001)
		before := single
		_ = step_spring(&single, -1, 0.0001, config)
		testing.expect(t, single.value > before.value, "retargeting must retain incoming momentum")
	}

	effect := Spring_F32{value = 0.95, velocity = 100}
	for _ in 0 ..< 32 {
		before := effect.value
		_ = step_spring(&effect, 1, 0.02, {duration = 0.2, bounce = 0.4, effect = true})
		testing.expect(t, effect.value >= before && effect.value <= 1)
	}
	testing.expect_value(t, effect, Spring_F32{value = 1})
}

@(test)
scaled_text_is_applied_once_and_can_be_disabled :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	set_headless_platform_metrics({font_scale = 2, ui_scale = 1, reduced_motion = true}, &ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		box(id = "label", ctx = &ctx)
		text("A", {font_size = 12, line_height = 14}, &ctx)
	}
	{
		box(id = "icon", ctx = &ctx)
		text("B", {font_size = 12, unscaled_text = true}, &ctx)
	}
	_ = animate_spring_f32("label", 0, ctx = &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	label := completed_element(&state.layout, get_element_id("label", &ctx).id)
	icon := completed_element(&state.layout, get_element_id("icon", &ctx).id)
	label_text := state.layout.completed.elements[label.first_child].text
	icon_text := state.layout.completed.elements[icon.first_child].text
	testing.expect_value(t, label_text.config.font_size, u16(24))
	testing.expect_value(t, label_text.config.line_height, u16(28))
	testing.expect_value(t, icon_text.config.font_size, u16(12))
	state.text_size_curve[30] = 38
	state.text_size_curve[100] = 100
	testing.expect_value(t, scaled_text_size(30, &ctx), u16(38))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	{box(id = "label", ctx = &ctx)}
	testing.expect_value(t, animate_spring_f32("label", 1, ctx = &ctx), f32(1))
	testing.expect(t, end_frame(&ctx))
}

@(test)
nested_scroll_allocates_delta_in_pre_child_and_post_order :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 160, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	Trace :: struct {events: [4]Nested_Scroll_Event, count: int}
	trace: Trace
	offer :: proc(event: Nested_Scroll_Event, user_data: rawptr) -> [2]f32 {
		trace := cast(^Trace)user_data
		trace.events[trace.count] = event
		trace.count += 1
		return event.phase == .Pre_Scroll ? {0, 5} : {0, -500}
	}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		box({
			width = fixed(120), height = fixed(80), layout_direction = .TopToBottom,
			scroll = {vertical = true, nested = {offer, &trace}},
		}, "outer", &ctx)
		{
			box({width = fixed(100), height = fixed(40), scroll = {vertical = true, handoff = true}}, "inner", &ctx)
			{box({width = fixed(100), height = fixed(60)}, ctx = &ctx)}
		}
		{box({width = fixed(120), height = fixed(160)}, ctx = &ctx)}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	state := get_context_state(&ctx)
	input_push(&state.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -3}})
	wheel_route_scroll(state)
	inner := child_id("outer", "inner", ctx = &ctx)
	testing.expect_value(t, trace.count, 2)
	testing.expect_value(t, trace.events[0], Nested_Scroll_Event{.Pre_Scroll, .Wheel, {0, 30}, {}})
	testing.expect_value(t, trace.events[1], Nested_Scroll_Event{.Post_Scroll, .Wheel, {0, 5}, {0, 25}})
	testing.expect_value(t, get_scroll_info(inner, &ctx).offset.y, f32(20))
	testing.expect_value(t, get_scroll_info("outer", &ctx).offset.y, f32(5))
}

@(test)
nested_fling_offers_velocity_before_motion_and_at_edge :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(120, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	Velocity_Trace :: struct {pre, post: [2]f32}
	trace: Velocity_Trace
	offer :: proc(event: Nested_Scroll_Event, data: rawptr) -> [2]f32 {
		trace := cast(^Velocity_Trace)data
		if event.phase == .Pre_Fling {
			trace.pre = event.available
			return event.available / 2
		}
		if event.phase == .Post_Fling {trace.post = event.available}
		return {}
	}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		box({width = fixed(100), height = fixed(100),
			scroll = {vertical = true, nested = {offer, &trace}}}, "outer", &ctx)
		{
			box({width = fixed(90), height = fixed(90), scroll = {vertical = true, handoff = true}}, "inner", &ctx)
			{box({width = fixed(90), height = fixed(150)}, ctx = &ctx)}
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	touch_handle_down(state, 1, {20, 75}, 100_000_000)
	touch_handle_move(state, 1, {20, 42}, 120_000_000)
	touch_handle_up(state, 1, {20, 18}, 135_000_000)
	testing.expect(t, trace.pre.y > 0)
	testing.expect_value(t, state.touch.momentum.velocity, trace.pre / 2)
	touch_tick(state, 185_000_000, 0.050)
	testing.expect(t, trace.post.y > 0 && trace.post.y < trace.pre.y / 2)
	testing.expect(t, !state.touch.momentum.active)
}

@(test)
elastic_scroll_clamps_offset_and_can_be_caught_mid_rebound :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 160, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	draw :: proc(ctx: ^Context) -> bool {
		if !begin_frame(ctx) {return false}
		{
			box({width = fixed(120), height = fixed(100), scroll = {vertical = true, elastic = true}}, "pane", ctx)
			{box({width = fixed(120), height = fixed(300)}, "content", ctx)}
		}
		return end_frame(ctx)
	}
	if !testing.expect(t, draw(&ctx)) {return}
	position := [2]f32{50, 83}
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 1, position = {50, 40}})
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 1, position = position})
	if !testing.expect(t, draw(&ctx)) {return}
	content := child_id("pane", "content", ctx = &ctx)
	bounds, _ := previous_bounds(content, &ctx)
	testing.expect(t, abs(bounds.y - rubber_distance(43, 100)) < 0.001)
	testing.expect_value(t, get_scroll_info("pane", &ctx).offset.y, f32(0))

	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = 1, position = position})
	advance_time(0.032, &ctx)
	if !testing.expect(t, draw(&ctx)) {return}
	rebound, _ := previous_bounds(content, &ctx)
	testing.expect(t, rebound.y > 0 && rebound.y < bounds.y)
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 2, position = position})
	advance_time(0.016, &ctx)
	if !testing.expect(t, draw(&ctx)) {return}
	caught, _ := previous_bounds(content, &ctx)
	testing.expect_value(t, caught.y, rebound.y)
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 2, position = {50, 20}})
	if !testing.expect(t, draw(&ctx)) {return}
	testing.expect(t, get_scroll_info("pane", &ctx).offset.y > 0)
	testing.expect_value(t, state.touch.elastic.owner, Element_ID{})
}

@(test)
horizontal_slider_and_vertical_scroll_arbitrate_by_drag_axis :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 160, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	value: f32 = 0.5
	draw :: proc(ctx: ^Context, value: ^f32) -> bool {
		if !begin_frame(ctx) {return false}
		{
			box({width = fixed(120), height = fixed(100), layout_direction = .TopToBottom,
				scroll = {vertical = true}}, "pane", ctx)
			cfg := DEFAULT_SLIDER
			cfg.width = fixed(100)
			_ = slider(value, config = cfg, id = "slider", ctx = ctx)
			{box({width = fixed(100), height = fixed(200)}, "content", ctx)}
		}
		return end_frame(ctx)
	}
	if !testing.expect(t, draw(&ctx, &value)) {return}
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 1, position = {50, 14}})
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 1, position = {52, 2}})
	if !testing.expect(t, draw(&ctx, &value)) {return}
	testing.expect_value(t, value, f32(0.5))
	testing.expect_value(t, get_scroll_info("pane", &ctx).offset.y, f32(12))
	input_push(&state.interaction, {kind = .Window_Focus, focused = false})
	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = 1, position = {52, 2}})
	if !testing.expect(t, draw(&ctx, &value)) {return}
	testing.expect_value(t, state.touch.phase, Touch_Gesture_Phase.Idle)
	testing.expect(t, !state.touch.momentum.active)
	set_scroll_offset({}, "pane", &ctx)
	if !testing.expect(t, draw(&ctx, &value)) {return}
	input_push(&state.interaction, {kind = .Window_Focus, focused = true})
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 2, position = {50, 14}})
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 2, position = {72, 16}})
	if !testing.expect(t, draw(&ctx, &value)) {return}
	testing.expect(t, value > 0.5)
	testing.expect_value(t, get_scroll_info("pane", &ctx).offset.y, f32(0))
}
