package sati

import "core:math"
import "core:testing"
import layout_engine "layout"

@(private)
TEST_FONT_DATA :: #load("testdata/Inter-Latin.ttf")

@(test)
declarations_require_an_open_frame :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	testing.expect(test, !box(id = "outside", ctx = &ctx), "box should do nothing before begin_frame")
	button("Outside", ctx = &ctx)
	text("Outside", ctx = &ctx)
	state := get_context_state(&ctx)
	testing.expect_value(test, len(state.layout.building.elements), 0)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{box(id = "inside", ctx = &ctx)}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	testing.expect(test, !box(id = "outside", ctx = &ctx), "box should do nothing after end_frame")
	testing.expect_value(test, get_element_id("outside", &ctx), Element_ID{})
	testing.expect(test, get_element_id("inside", &ctx).id != 0, "the published element should remain")
}

@(test)
wrapped_font_lines_match_painted_runs :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(180, 140, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	font, font_error := load_font("src/testdata/Inter-Latin.ttf", ctx = &ctx)
	if !testing.expect(test, font_error == .None, "real font should load for headless layout") {return}
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		box({width = fixed(96), padding = insets(4)}, "text box", &ctx)
		text("wrapped words should produce several measured lines", {font = font, font_size = 16, wrap_mode = .Words}, &ctx)
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish wrapped text") {return}
	state := get_context_state(&ctx)
	parent := completed_element(&state.layout, get_element_id("text box", &ctx).id)
	if !testing.expect(test, parent != nil && parent.first_child != 0, "text box should publish its text child") {return}
	element := &state.layout.completed.elements[parent.first_child]
	if !testing.expect(test, element.text != nil && len(element.text.lines) > 1, "text should wrap into multiple real-font lines") {return}
	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch), "could not build text paint commands") {return}
	painted := 0
	for command in state.paint_frame.commands {
		if paint, ok := command.data.(Paint_Text); ok {
			expected := element.text.lines[painted]
			testing.expect(test, len(paint.run.glyphs) == len(expected.glyphs) &&
				(len(expected.glyphs) == 0 || &paint.run.glyphs[0] == &expected.glyphs[0]) &&
				paint.run.width == expected.width,
				"painted run should match measured wrapped line")
			painted += 1
		}
	}
	testing.expect_value(test, painted, len(element.text.lines))
}

@(test)
nested_button_wins_clip_hit_and_triggers_one_action :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(160, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		box({width = fixed(120), height = fixed(48), clip = {vertical = true}}, "row", &ctx)
		interact(ctx = &ctx)
		button("Close", {width = fixed(80), height = fixed(32)}, "close", &ctx)
		box({
			width = fixed(80), height = fixed(32), color = RGBA{0.5, 0, 0, 0.2},
			floating = {anchor = .Parent, z_index = 1},
		}, "decoration", &ctx)
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish nested targets") {return}
	state := get_context_state(&ctx)
	row := get_element_id("row", &ctx)
	close_id := get_element_id(child_id("row", "close", ctx = &ctx), &ctx)
	testing.expect(test, close_id.id != 0 && get_target_index(&state.interaction, close_id) >= 0, "nested button target should be registered")
	bounds, found := previous_bounds(child_id("row", "close", ctx = &ctx), &ctx)
	if !testing.expect(test, found, "nested button should have bounds") {return}
	position := [2]f32{bounds.x + bounds.width / 2, bounds.y + bounds.height / 2}
	winner, _ := get_target_at_pointer(state, position)
	testing.expect_value(test, winner, close_id)
	input_push(&state.interaction, {kind = .Pointer_Down, position = position, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = position, click_count = 1})
	testing.expect(test, route_input_events(state), "pointer events should route")
	close_result := get_resolved_response(&state.interaction, close_id)
	row_result := get_resolved_response(&state.interaction, row)
	testing.expect(test, close_result.activated, "nested button should activate")
	testing.expect(test, !row_result.activated, "parent row must not also activate")
	testing.expect_value(test, close_result.press_count, u8(1))
}

@(test)
decorative_insertion_preserves_named_target_identity :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(160, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	previous: Element_ID
	for insert_decoration in ([2]bool{false, true}) {
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		if insert_decoration {
			box({width = fixed(20), height = fixed(20), color = RGBA{1, 0, 0, 1}}, "decoration", &ctx)
		}
		button("Action", id = "action", ctx = &ctx)
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
		current := get_element_id("action", &ctx)
		if insert_decoration {
			testing.expect_value(test, current, previous)
		} else {
			previous = current
		}
	}
}

@(test)
frame_rate_accepts_a_fractional_cap_and_named_modes :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	testing.expect(test, set_fps(59.94, &ctx), "fractional cap should be accepted")
	testing.expect_value(test, state.fps, Frame_Rate(f32(59.94)))
	testing.expect(test, !set_fps(-1, &ctx), "negative caps should be rejected")
	testing.expect_value(test, state.fps, Frame_Rate(f32(59.94)))
	testing.expect(test, set_fps(Frame_Mode.OnDemand, &ctx), "on-demand mode should be accepted")
	testing.expect_value(test, state.fps, Frame_Rate(Frame_Mode.OnDemand))
}

@(test)
focused_button_keeps_supplied_borders :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	style := DEFAULT_BUTTON
	style.border = {{width = insets(3), color = RGBA{1, 0, 0, 1}}}
	for frame in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		button("", style, "action", &ctx)
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
		if frame == 0 {set_focus("action", ctx = &ctx)}
	}
	state := get_context_state(&ctx)
	element := completed_element(&state.layout, get_element_id("action", &ctx).id)
	if !testing.expect(test, element != nil, "button should be published") {return}
	if !testing.expect_value(test, len(element.borders), 1) {return}
	testing.expect_value(test, element.borders[0], style.border[0])
	testing.expect_value(test, state.interaction.focus.id.id, element.id)
}

@(test)
layout_package_measures_nodes_without_a_ui_frame :: proc(test: ^testing.T) {
	nodes: [2]layout_engine.Node
	nodes[0].first_child = 1
	nodes[1].rules.intrinsic = {size = {.X = 100, .Y = 0}, reflow_height = true}
	measure_height :: proc(_: ^layout_engine.Node, width: f32) -> (f32, bool) {
		return width / 2, true
	}
	if !testing.expect(test, layout_engine.compute_layout(nodes[:], {.X = 48, .Y = 100}, measure_height), "standalone layout should complete") {return}
	testing.expect_value(test, nodes[1].geometry.bounds, layout_engine.Bounds{0, 0, 48, 24})
}

@(test)
percent_sizing_above_one_rejects_the_frame :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		box(id = "parent", ctx = &ctx)
		state := get_context_state(&ctx)
		parent_index := state.layout.open
		opened := box({width = percent(1.01)}, ctx = &ctx)
		testing.expect(test, !opened, "a percent above one should be rejected")
		testing.expect_value(test, state.layout.open, parent_index)
	}
	testing.expect(test, !end_frame(&ctx), "an invalid rule should reject the frame")
}

@(test)
button_centers_its_label_unless_alignment_is_set :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	centered := DEFAULT_BUTTON
	centered.width = fixed(80)
	button("Centered", centered, "centered", &ctx)
	button("Top left", {width = fixed(80), height = fixed(32)}, "top left", &ctx)
	button("Direct", {
		width = fixed(80),
		height = fixed(32),
		alignment = Alignment{x = .End, y = .End},
	}, "direct", &ctx)
	button("Default", id = "default", ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}

	layout := &get_context_state(&ctx).layout
	for key, index in ([4]string{"centered", "top left", "direct", "default"}) {
		handle := get_element_id(key, &ctx)
		button_element := completed_element(layout, handle.id)
		if !testing.expect(test, button_element != nil && button_element.first_child != 0, "button should have a label") {continue}
		bounds := button_element.geometry.bounds
		label := layout.completed.elements[button_element.first_child].geometry.bounds
		expected_x, expected_y: f32
		switch index {
		case 0, 3:
			expected_x = bounds.x + (bounds.width - label.width) / 2
			expected_y = bounds.y + (bounds.height - label.height) / 2
		case 1:
			expected_x = bounds.x
			expected_y = bounds.y
		case 2:
			expected_x = bounds.x + bounds.width - label.width
			expected_y = bounds.y + bounds.height - label.height
		}
		testing.expect_value(test, label.x, expected_x)
		testing.expect_value(test, label.y, expected_y)
	}
}

@(test)
empty_box_fits_children_in_normal_flow :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		box(id = "row", ctx = &ctx)
		{box({width = fixed(20), height = fixed(14)}, "first", &ctx)}
		{box({width = fixed(30), height = fixed(10), floating = {}}, "second", &ctx)}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	row, row_found := previous_bounds("row", &ctx)
	second, second_found := previous_bounds(child_id("row", "second", ctx = &ctx), &ctx)
	testing.expect(test, row_found && second_found, "row and its child should publish bounds")
	testing.expect_value(test, row, Bounds{0, 0, 50, 14})
	testing.expect_value(test, second, Bounds{20, 0, 30, 10})
}

@(test)
box_layout_accepts_direct_fields_or_a_preset :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	column := Box_Config{
		sizing = {width = fixed(120), height = fixed(80)},
		padding = insets(5), child_gap = 9, layout_direction = .TopToBottom,
	}
	{
		box({
			width = fixed(100), height = fixed(80),
			layout_direction = .LeftToRight, padding = insets(0), child_gap = 0,
			alignment = {x = .End, y = .End},
		}, "direct", &ctx)
		{box({width = fixed(20), height = fixed(10)}, "direct first", &ctx)}
		{box({width = fixed(30), height = fixed(10)}, "direct second", &ctx)}
	}
	{
		box(column, "grouped", &ctx)
		{box({width = fixed(20), height = fixed(10)}, "grouped first", &ctx)}
		{box({width = fixed(30), height = fixed(10)}, "grouped second", &ctx)}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}

	direct, direct_found := previous_bounds("direct", &ctx)
	first, first_found := previous_bounds(child_id("direct", "direct first", ctx = &ctx), &ctx)
	second, second_found := previous_bounds(child_id("direct", "direct second", ctx = &ctx), &ctx)
	testing.expect(test, direct_found && first_found && second_found, "direct box and children should publish bounds")
	testing.expect_value(test, direct, Bounds{0, 0, 100, 80})
	testing.expect_value(test, first, Bounds{50, 70, 20, 10})
	testing.expect_value(test, second, Bounds{70, 70, 30, 10})
	grouped, grouped_found := previous_bounds("grouped", &ctx)
	grouped_first, grouped_first_found := previous_bounds(child_id("grouped", "grouped first", ctx = &ctx), &ctx)
	grouped_second, grouped_second_found := previous_bounds(child_id("grouped", "grouped second", ctx = &ctx), &ctx)
	testing.expect(test, grouped_found && grouped_first_found && grouped_second_found, "grouped box and children should publish bounds")
	testing.expect_value(test, grouped, Bounds{100, 0, 120, 80})
	testing.expect_value(test, grouped_first, Bounds{105, 5, 20, 10})
	testing.expect_value(test, grouped_second, Bounds{105, 24, 30, 10})
}

@(test)
scoped_keys_keep_identity_when_rows_reorder :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !submit_keyed_rows(test, {1, 2}, &ctx) {return}
	first_key := child_id("rows", "row", 1, &ctx)
	second_key := child_id("rows", "row", 2, &ctx)
	first := get_element_id(first_key, &ctx)
	second := get_element_id(second_key, &ctx)
	other := get_element_id(child_id("other", "row", 1, &ctx), &ctx)
	testing.expect(test, first.id != 0 && second.id != 0 && other.id != 0 &&
		first != second && first != other, "lifetime IDs should distinguish keys and parents")
	set_focus(first, ctx = &ctx)
	if !submit_keyed_rows(test, {2, 1}, &ctx) {return}
	testing.expect_value(test, get_element_id(first_key, &ctx), first)
	testing.expect_value(test, get_element_id(second_key, &ctx), second)
	bounds, found := previous_bounds(first, &ctx)
	testing.expect(test, found, "old handle should resolve after reordering")
	testing.expect_value(test, bounds.y, f32(30))
	testing.expect_value(test, get_context_state(&ctx).interaction.focus.id, first)
}

@(private)
submit_keyed_rows :: proc(test: ^testing.T, order: [2]u64, ctx: ^Context) -> bool {
	if !testing.expect(test, begin_frame(ctx), "could not begin layout") {return false}
	{
		box({width = fixed(80), height = fixed(70), layout_direction = .TopToBottom}, "rows", ctx)
		for key in order {
			button("", {width = fixed(80), height = fixed(30)}, id("row", key), ctx)
		}
	}
	{
		box({width = fixed(80), height = fixed(70)}, "other", ctx)
		{box({width = fixed(80), height = fixed(30)}, id("row", 1), ctx)}
	}
	return testing.expect(test, end_frame(ctx), "could not publish layout")
}

@(test)
unnamed_buttons_keep_identity_when_decoration_is_inserted :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !submit_unnamed_button(test, false, &ctx) {return}
	state := get_context_state(&ctx)
	before, _ := get_target_at_pointer(state, {10, 10})
	testing.expect(test, before.id != 0, "unnamed button should have an identity")
	if !submit_unnamed_button(test, true, &ctx) {return}
	after, _ := get_target_at_pointer(state, {45, 15})
	testing.expect_value(test, after, before)
}

@(private)
submit_unnamed_button :: proc(test: ^testing.T, insert: bool, ctx: ^Context) -> bool {
	if !testing.expect(test, begin_frame(ctx), "could not begin layout") {return false}
	if insert {box({width = fixed(30), height = fixed(30), color = RGBA{1, 0, 0, 1}}, "decorative", ctx)}
	button("", {width = fixed(30), height = fixed(30)}, ctx = ctx)
	return testing.expect(test, end_frame(ctx), "could not publish layout")
}

@(test)
removed_elements_keep_hash_and_clear_capture :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	previous: Element_ID
	for visible in ([3]bool{true, false, true}) {
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		if visible {{box({width = fixed(60), height = fixed(30)}, "panel", &ctx)}}
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
		current := get_element_id("panel", &ctx)
		if visible {
			testing.expect(test, current.id != 0, "a visible panel needs a stable hash")
			if previous.id != 0 {
				testing.expect_value(test, current, previous)
			}
			previous = current
			get_context_state(&ctx).interaction.pointer_gesture.captured_target_id = current
		} else {
			testing.expect_value(test, current, Element_ID{})
			testing.expect_value(test, get_element_id(previous, &ctx), Element_ID{})
			gesture := get_context_state(&ctx).interaction.pointer_gesture
			testing.expect_value(test, gesture.captured_target_id, Element_ID{})
			testing.expect(test, gesture.cancelled, "removed capture should cancel the gesture")
		}
	}
}

@(test)
rejected_frame_keeps_completed_identity :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !submit_keyed_rows(test, {1, 2}, &ctx) {return}
	rows := get_element_id("rows", &ctx)
	first_row := get_element_id(child_id(rows, "row", 1, &ctx), &ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		box({width = fixed(80)}, "rows", &ctx)
		{box({height = fixed(30)}, id("row", 1), &ctx)}
		{box({height = fixed(30)}, id("row", 1), &ctx)}
	}
	if !testing.expect(test, !end_frame(&ctx), "duplicate sibling keys should reject the frame") {return}
	if !submit_keyed_rows(test, {1, 2}, &ctx) {return}
	kept_row := get_element_id(child_id(rows, "row", 1, &ctx), &ctx)
	testing.expect(test, first_row.id != 0, "the first frame should provide a handle")
	testing.expect_value(test, kept_row, first_row)
}

@(test)
floating_anchor_keeps_logical_scope :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 180, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	target: ID
	{
		box({padding = insets(4.5), child_gap = 2.25}, "target panel", &ctx)
		target = child_id(nil, "target", ctx = &ctx)
		{box({width = fixed(20), height = fixed(10)}, "spacer", &ctx)}
		{box({width = fixed(37), height = fixed(23)}, "target", &ctx)}
	}
	{
		box({width = fixed(10), height = fixed(10)}, "overlay panel", &ctx)
		{
			box({
				width = fixed(20), height = fixed(12),
				floating = Floating_Config{
					anchor = .Element, target = target,
					target_alignment = {x = .End, y = .End},
					self_alignment = {x = .Center},
					offset = {1.25, 2.5}, z_index = 1,
				},
			}, "overlay", &ctx)
		}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	overlay := child_id("overlay panel", "overlay", ctx = &ctx)
	bounds, found := previous_bounds(overlay, &ctx)
	testing.expect(test, found, "overlay should resolve under its declared parent")
	testing.expect_value(test, bounds, Bounds{55, 30, 20, 12})
}

@(test)
floating_capture_only_counts_hits_in_its_own_layer :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(120, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{box({width = fixed(40), height = fixed(40)}, ctx = &ctx)}
	{
		box({
			width = fixed(40), height = fixed(40),
			floating = Floating_Config{anchor = .Viewport, z_index = -2},
		}, "back", &ctx)
		interact(ctx = &ctx)
	}
	{
		box({
			width = fixed(40), height = fixed(40),
			floating = Floating_Config{anchor = .Viewport, z_index = -1, offset = {50, 0}},
		}, ctx = &ctx)
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	target, _ := get_target_at_pointer(get_context_state(&ctx), {10, 10})
	testing.expect_value(test, target, get_element_id("back", &ctx))
}

@(test)
floating_boxes_pick_in_paint_order :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	back_color := RGBA{0.00699541, 0.02121901, 0.0451862, 1}
	front_color := RGBA{0.08021982, 0.12743768, 0.18782077, 1}
	{
		opened := box({
			width = fixed(80), height = fixed(60), color = front_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 2},
		}, "front", &ctx)
		if testing.expect(test, opened, "could not declare front box") {interact(ctx = &ctx)}
	}
	{
		opened := box({
			width = fixed(80), height = fixed(60), color = back_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 1},
		}, "back", &ctx)
		if testing.expect(test, opened, "could not declare back box") {interact(ctx = &ctx)}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}

	state := get_context_state(&ctx)
	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch), "could not build paint commands") {return}
	if !testing.expect_value(test, len(state.paint_frame.commands), 2) {return}
	back, painted_back := state.paint_frame.commands[0].data.(Paint_Rect)
	front, painted_front := state.paint_frame.commands[1].data.(Paint_Rect)
	testing.expect(test, painted_back && back.fill.solid == back_color, "back box should paint first")
	testing.expect(test, painted_front && front.fill.solid == front_color, "front box should paint last")
	target, _ := get_target_at_pointer(state, {30, 30})
	testing.expect_value(test, target, get_element_id("front", &ctx))
}

@(test)
box_clip_is_rectangular_even_with_rounded_corners :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	{
		opened := box({
			width = fixed(100), height = fixed(100), corner_radius = corners(30),
			clip = {horizontal = true, vertical = true},
		}, "clipped box", &ctx)
		if testing.expect(test, opened, "could not declare rounded box") {
			button("", {width = fixed(120), height = fixed(120)}, "clipped button", &ctx)
		}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	state := get_context_state(&ctx)
	corner, _ := get_target_at_pointer(state, {2, 2})
	center, _ := get_target_at_pointer(state, {50, 50})
	overflow, _ := get_target_at_pointer(state, {105, 50})
	button_key := child_id("clipped box", "clipped button", ctx = &ctx)
	testing.expect_value(test, corner, get_element_id(button_key, &ctx))
	testing.expect_value(test, center, get_element_id(button_key, &ctx))
	testing.expect_value(test, overflow, Element_ID{})
}

@(test)
box_decorations_paint_in_layer_order :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	shadows := [?]Shadow{
		{color = RGBA{0, 0, 0, 0.47058824}, blur = 3},
		{color = RGBA{0, 0, 0, 0.31372549}, blur = 2, inset = true},
	}
	borders := [?]Border{{width = insets(1), color = RGBA{0.00699541, 0.01298303, 0.02121901, 1}}}
	{
		box({
			width = fixed(80), aspect_ratio = 2, color = RGBA{0.03189603, 0.0451862, 0.06124605, 1},
			shadow = shadows[:], border = borders[:],
		}, "decorated box", &ctx)
	}
	shadows = {}
	borders = {}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	bounds, found := previous_bounds("decorated box", &ctx)
	testing.expect(test, found, "decorated box should publish bounds")
	testing.expect_value(test, bounds, Bounds{0, 0, 80, 40})
	state := get_context_state(&ctx)
	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch), "could not build paint commands") {return}
	commands := state.paint_frame.commands[:]
	if !testing.expect_value(test, len(commands), 4) {return}
	outer, has_outer := commands[0].data.(Paint_Shadow)
	_, has_fill := commands[1].data.(Paint_Rect)
	inner, has_inner := commands[2].data.(Paint_Shadow)
	_, has_border := commands[3].data.(Paint_Border)
	testing.expect(test, has_outer && !outer.inset && has_fill && has_inner && inner.inset && has_border,
		"expected outer shadow, fill, inset shadow, then border")
}

@(test)
overlays_end_at_their_last_descendant :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
	fill := RGBA{0.02121901, 0.03189603, 0.0451862, 1}
	tint := RGBA{0.45641102, 0.06124605, 0.10224173, 0.50196078}
	gradient := linear_gradient(RGBA{1, 0, 0, 0.31372549}, RGBA{0, 0, 1, 0.31372549}, 90)
	{
		box({width = fixed(100), height = fixed(100), color = fill, overlay_color = tint}, ctx = &ctx)
		{
			box({width = fixed(45), height = fixed(45), color = fill, overlay_color = gradient}, ctx = &ctx)
			{box({width = fixed(20), height = fixed(20), color = fill}, ctx = &ctx)}
		}
		{box({width = fixed(35), height = fixed(35), color = fill}, ctx = &ctx)}
	}
	{box({width = fixed(30), height = fixed(30), color = fill}, ctx = &ctx)}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
	state := get_context_state(&ctx)
	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch), "could not build paint commands") {return}
	commands := state.paint_frame.commands[:]
	if !testing.expect_value(test, len(commands), 5) {return}
	testing.expect(test, commands[0].overlay != PAINT_OVERLAY_NONE, "outer box should apply its own tint")
	testing.expect(test, commands[1].overlay_index != 0, "inner box should apply its gradient overlay")
	testing.expect_value(test, commands[2].overlay_index, commands[1].overlay_index)
	testing.expect_value(test, commands[3].overlay_index, u32(0))
	testing.expect_value(test, commands[3].overlay, commands[0].overlay)
	testing.expect_value(test, commands[4].overlay_index, u32(0))
	testing.expect_value(test, commands[4].overlay, PAINT_OVERLAY_NONE)
}

@(test)
floating_capture_applies_to_pointer_and_scroll :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	for passthrough in ([2]bool{false, true}) {
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		{
			opened := box({
				width = fixed(120), height = fixed(80), scroll = {vertical = true},
			}, "scroller", &ctx)
			if testing.expect(test, opened, "could not declare scroll container") {
				button("", {width = fixed(120), height = fixed(160)}, "underlay", &ctx)
			}
		}
		{
			opened := box({
				width = fixed(30), height = fixed(50),
				floating = Floating_Config{anchor = .Viewport, z_index = 1},
				pointer_blocker = !passthrough,
			}, "floating root", &ctx)
			if testing.expect(test, opened, "could not declare floating root") {
				{box({width = fixed(90), height = fixed(50)}, "overflowing child", &ctx)}
			}
		}
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
		state := get_context_state(&ctx)
		position := [2]f32{70, 35}
		target, _ := get_target_at_pointer(state, position)
		scroll_clip := scroll_target_clip(state, position)
		if !passthrough {
			testing.expect_value(test, target, Element_ID{})
			testing.expect_value(test, scroll_clip, u32(0))
		} else {
			underlay := child_id("scroller", "underlay", ctx = &ctx)
			testing.expect_value(test, target, get_element_id(underlay, &ctx))
			scroller := completed_element(&state.layout, get_element_id("scroller", &ctx).id)
			if !testing.expect(test, scroller != nil, "scroll container did not publish an element") {return}
			expected_clip := scroller.clip_index
			testing.expect(test, expected_clip != 0, "scroll container did not publish a clip")
			testing.expect_value(test, scroll_clip, expected_clip)
		}
	}
}

@(test)
nested_scroll_only_passes_remainder_when_enabled :: proc(test: ^testing.T) {
	for pass_to_parent in ([2]bool{false, true}) {
		ctx: Context
		if !testing.expect(test, init_headless(200, 160, ctx = &ctx) == .None, "headless initialization failed") {return}
		defer deinit(&ctx)
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		{
			box({
				width = fixed(120), height = fixed(80),
				scroll = {vertical = true}, layout_direction = .TopToBottom,
			}, "outer", &ctx)
			{
				box({
					width = fixed(100), height = fixed(40),
					scroll = {vertical = true, handoff = pass_to_parent},
				}, "inner", &ctx)
				{box({width = fixed(100), height = fixed(60)}, ctx = &ctx)}
			}
			{box({width = fixed(120), height = fixed(160)}, ctx = &ctx)}
		}
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}

		state := get_context_state(&ctx)
		inner := child_id("outer", "inner", ctx = &ctx)
		input_push(&state.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -3}})
		wheel_route_scroll(state)
		testing.expect_value(test, get_scroll_info(inner, &ctx).offset.y, f32(20))
		testing.expect_value(test, get_scroll_info("outer", &ctx).offset.y, pass_to_parent ? f32(10) : 0)

		clear(&state.interaction.input.events)
		input_push(&state.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -2}})
		wheel_route_scroll(state)
		testing.expect_value(test, get_scroll_info(inner, &ctx).offset.y, f32(20))
		testing.expect_value(test, get_scroll_info("outer", &ctx).offset.y, pass_to_parent ? f32(30) : 0)
	}
}

@(test)
interleaved_contexts_keep_layout_and_scroll_separate :: proc(test: ^testing.T) {
	first, second: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &first) == .None, "first context initialization failed") {return}
	defer deinit(&first)
	if !testing.expect(test, init_headless(200, 160, ctx = &second) == .None, "second context initialization failed") {return}
	defer deinit(&second)
	if !submit_interleaved_scroll_frame(test, &first, &second) {return}
	set_scroll_offset({0, 80}, "viewport", &first)
	if !submit_interleaved_scroll_frame(test, &first, &second) {return}

	first_scroll := get_scroll_info("viewport", &first)
	second_scroll := get_scroll_info("viewport", &second)
	testing.expect(test, first_scroll.found && second_scroll.found, "both contexts should report scroll geometry")
	testing.expect_value(test, first_scroll.offset.y, f32(40))
	testing.expect_value(test, second_scroll.offset.y, f32(0))
	first_child, first_found := previous_bounds(child_id("viewport", "child", ctx = &first), &first)
	second_child, second_found := previous_bounds(child_id("viewport", "child", ctx = &second), &second)
	testing.expect(test, first_found && second_found, "both contexts should publish child bounds")
	testing.expect_value(test, first_child, Bounds{0, -40, 60, 100})
	testing.expect_value(test, second_child, Bounds{0, 0, 90, 100})
}

@(private)
submit_interleaved_scroll_frame :: proc(test: ^testing.T, first, second: ^Context) -> bool {
	if !testing.expect(test, begin_frame(first), "could not begin first context") {return false}
	if !testing.expect(test, begin_frame(second), "could not begin second context") {
		end_frame(first)
		return false
	}
	{
		first_open := box({width = fixed(100), height = fixed(60), scroll = {vertical = true}}, "viewport", first)
		second_open := box({width = fixed(100), height = fixed(60), scroll = {vertical = true}}, "viewport", second)
		if testing.expect(test, first_open && second_open, "could not declare scroll containers") {
			{box({width = fixed(60), height = fixed(100)}, "child", first)}
			{box({width = fixed(90), height = fixed(100)}, "child", second)}
		}
	}
	second_finished := testing.expect(test, end_frame(second), "could not publish second context")
	first_finished := testing.expect(test, end_frame(first), "could not publish first context")
	return first_finished && second_finished
}

@(test)
narrowing_viewport_wraps_text_and_moves_sibling :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(400, 240, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	font, font_error := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_error == .None, "test font data should load") {return}
	state := get_context_state(&ctx)

	declare_col :: proc(font: Font, ctx: ^Context) {
		box({width = grow(), layout_direction = .TopToBottom, child_gap = 8}, "col", ctx)
		text("Words should wrap smoothly across lines and push the sibling downward", {font = font, font_size = 16, wrap_mode = .Words}, ctx)
		{box({width = fixed(60), height = fixed(24)}, "after", ctx)}
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_col(font, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	col_elem := completed_element(&state.layout, get_element_id("col", &ctx).id)
	if !testing.expect(test, col_elem != nil && col_elem.first_child != 0) {return}
	text_elem := &state.layout.completed.elements[col_elem.first_child]
	wide_label := text_elem.geometry.bounds
	wide_lines := len(text_elem.text.lines)
	wide_sibling, wide_ok := previous_bounds(child_id("col", "after", ctx = &ctx), &ctx)
	if !testing.expect(test, wide_ok && wide_lines >= 1) {return}

	wide_first_width := text_elem.text.lines[0].width
	probe_h, probe_ok := frame_text_reflow(text_elem, 40)
	testing.expect(test, probe_ok && probe_h > wide_label.height)
	testing.expect_value(test, len(text_elem.text.lines), wide_lines)
	testing.expect_value(test, text_elem.text.lines[0].width, wide_first_width)

	state.layout.viewport = {120, 240}
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_col(font, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	col_elem = completed_element(&state.layout, get_element_id("col", &ctx).id)
	if !testing.expect(test, col_elem != nil && col_elem.first_child != 0) {return}
	text_elem = &state.layout.completed.elements[col_elem.first_child]
	narrow_label := text_elem.geometry.bounds
	narrow_sibling, narrow_ok := previous_bounds(child_id("col", "after", ctx = &ctx), &ctx)
	if !testing.expect(test, narrow_ok) {return}

	testing.expect(test, narrow_label.height > wide_label.height)
	testing.expect(test, len(text_elem.text.lines) > wide_lines)
	testing.expect(test, narrow_sibling.y > wide_sibling.y)
	testing.expect_value(test, narrow_sibling.y, narrow_label.y + narrow_label.height + 8)

	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch)) {return}
	painted := 0
	for command in state.paint_frame.commands {
		if paint, ok := command.data.(Paint_Text); ok {
			if !testing.expect(test, painted < len(text_elem.text.lines)) {break}
			expected := text_elem.text.lines[painted]
			testing.expect(test, len(paint.run.glyphs) == len(expected.glyphs) &&
				(len(expected.glyphs) == 0 || &paint.run.glyphs[0] == &expected.glyphs[0]) &&
				paint.run.width == expected.width,
				"painted run should match finalized wrapped line")
			painted += 1
		}
	}
	testing.expect_value(test, painted, len(text_elem.text.lines))
}

@(test)
toggling_clip_preserves_bounds_and_blocks_clipped_hits :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare_clip_scene :: proc(clipped: bool, ctx: ^Context) -> bool {
		box({width = fixed(80), height = fixed(40), clip = {horizontal = clipped}}, "clipper", ctx)
		return button("Wide", {width = fixed(140), height = fixed(32)}, "wide", ctx)
	}

	unclipped_bounds: Bounds
	for clipped in ([2]bool{false, true}) {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		{declare_clip_scene(clipped, &ctx)}
		if !testing.expect(test, end_frame(&ctx)) {return}

		wide_key := child_id("clipper", "wide", ctx = &ctx)
		wide_id := get_element_id(wide_key, &ctx)
		bounds, found := previous_bounds(wide_key, &ctx)
		if !testing.expect(test, found) {return}
		testing.expect_value(test, bounds, Bounds{0, 0, 140, 32})
		if !clipped {
			unclipped_bounds = bounds
		} else {
			testing.expect_value(test, bounds, unclipped_bounds)
		}

		hit_overflow, _ := get_target_at_pointer(state, {110, 16})
		testing.expect_value(test, hit_overflow, clipped ? Element_ID{} : wide_id)

		input_push(&state.interaction, {kind = .Pointer_Down, position = {110, 16}, click_count = 1})
		input_push(&state.interaction, {kind = .Pointer_Up, position = {110, 16}, click_count = 1})
		if !testing.expect(test, begin_frame(&ctx)) {return}
		overflow_activated: bool
		{overflow_activated = declare_clip_scene(clipped, &ctx)}
		if !testing.expect(test, end_frame(&ctx)) {return}
		testing.expect_value(test, overflow_activated, !clipped)

		if clipped {
			hit_visible, _ := get_target_at_pointer(state, {40, 16})
			testing.expect_value(test, hit_visible, wide_id)

			input_push(&state.interaction, {kind = .Pointer_Down, position = {40, 16}, click_count = 1})
			input_push(&state.interaction, {kind = .Pointer_Up, position = {40, 16}, click_count = 1})
			if !testing.expect(test, begin_frame(&ctx)) {return}
			visible_activated: bool
			{visible_activated = declare_clip_scene(clipped, &ctx)}
			if !testing.expect(test, end_frame(&ctx)) {return}
			testing.expect(test, visible_activated)

			if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch)) {return}
			rect_clips := 0
			for command in state.paint_frame.commands {
				if _, ok := command.data.(Paint_Rect); ok && command.bounds == bounds {
					testing.expect_value(test, command.clip.right, f32(80))
					rect_clips += 1
				}
			}
			testing.expect(test, rect_clips > 0)
		}
	}
}

@(test)
row_nested_close_decoration_and_half_clip :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare_row :: proc(ctx: ^Context) -> (row_clicked, close_clicked: bool) {
		box({width = fixed(120), height = fixed(48), clip = {horizontal = true}}, "row", ctx)
		row_clicked = interact(ctx = ctx).activated
		{box({width = fixed(90), height = fixed(32)}, "spacer", ctx)}
		close_clicked = button("Close", {width = fixed(60), height = fixed(32)}, "close", ctx)
		{box({
			width = fixed(120), height = fixed(48), color = RGBA{0.5, 0, 0, 0.2},
			floating = {anchor = .Parent, z_index = 1},
		}, "decoration", ctx)}
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_row(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	Probe :: struct {
		pos:          [2]f32,
		expect_row:   bool,
		expect_close: bool,
	}
	for probe in ([3]Probe{
		{pos = {100, 16}, expect_row = false, expect_close = true},
		{pos = {20, 16}, expect_row = true, expect_close = false},
		{pos = {135, 16}, expect_row = false, expect_close = false},
	}) {
		input_push(&state.interaction, {kind = .Pointer_Down, position = probe.pos, click_count = 1})
		input_push(&state.interaction, {kind = .Pointer_Up, position = probe.pos, click_count = 1})
		if !testing.expect(test, begin_frame(&ctx)) {return}
		row_clicked, close_clicked: bool
		{row_clicked, close_clicked = declare_row(&ctx)}
		if !testing.expect(test, end_frame(&ctx)) {return}
		testing.expect_value(test, row_clicked, probe.expect_row)
		testing.expect_value(test, close_clicked, probe.expect_close)
	}
}

@(test)
button_press_leave_return_and_drag_off :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare_buttons :: proc(ctx: ^Context) -> (a, b: bool) {
		box({layout_direction = .LeftToRight}, "row", ctx)
		a = button("A", {width = fixed(60), height = fixed(32)}, "a", ctx)
		b = button("B", {width = fixed(60), height = fixed(32)}, "b", ctx)
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_buttons(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 16}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {150, 16}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 16}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {20, 16}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	a1, b1: bool
	{a1, b1 = declare_buttons(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, a1 && !b1)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 16}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {80, 16}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {80, 16}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	a2, b2: bool
	{a2, b2 = declare_buttons(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !a2 && !b2)
}

@(test)
tab_follows_declaration_order_and_activates_button :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 120, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare_focusables :: proc(ctx: ^Context) -> (first, second: bool) {
		first = button("First", {width = fixed(60), height = fixed(32), floating = {anchor = .Viewport, z_index = 10}}, "first", ctx)
		button("Disabled", {width = fixed(60), height = fixed(32), disabled = true}, "disabled", ctx)
		second = button("Second", {width = fixed(60), height = fixed(32)}, "second", ctx)
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_focusables(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	first_id := get_element_id("first", &ctx)
	second_id := get_element_id("second", &ctx)

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_focusables(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), first_id)

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_focusables(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), second_id)

	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	f_ret, s_ret := declare_focusables(&ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !f_ret && s_ret)

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_focusables(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), first_id)

	input_push(&state.interaction, {kind = .Key_Down, key = .Space})
	input_push(&state.interaction, {kind = .Key_Up, key = .Space})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	f_space, s_space := declare_focusables(&ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, f_space && !s_space)
}

@(test)
builtin_font_fallback_and_override :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 120, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	testing.expect_value(test, init_builtin_font(state), Error.None)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		box(id = "root", ctx = &ctx)
		text("hello", ctx = &ctx)
	}
	if !testing.expect(test, end_frame(&ctx)) {return}
	root := completed_element(&state.layout, get_element_id("root", &ctx).id)
	if !testing.expect(test, root != nil && root.first_child != 0) {return}
	elem := &state.layout.completed.elements[root.first_child]
	testing.expect(test, elem.text != nil && len(elem.text.lines) == 1 && len(elem.text.lines[0].glyphs) > 0)

	testing.expect_value(test, destroy_font(state.fonts.builtin_font, &ctx), Error.Invalid_Options)

	custom, err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect_value(test, err, Error.None) {return}
	testing.expect_value(test, get_default_font(&ctx), custom)
	testing.expect_value(test, destroy_font(custom, &ctx), Error.None)
	testing.expect_value(test, get_default_font(&ctx), Font(DEFAULT_FONT))

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		box(id = "root", ctx = &ctx)
		text("world", ctx = &ctx)
	}
	if !testing.expect(test, end_frame(&ctx)) {return}
	root = completed_element(&state.layout, get_element_id("root", &ctx).id)
	if !testing.expect(test, root != nil && root.first_child != 0) {return}
	elem = &state.layout.completed.elements[root.first_child]
	testing.expect(test, elem.text != nil && len(elem.text.lines) == 1 && len(elem.text.lines[0].glyphs) > 0)
}

@(test)
paint_frame_builds_without_state_or_renderer :: proc(test: ^testing.T) {
	frame: Element_Frame
	frame.viewport = {100, 80}
	frame.pixel_density = 2
	defer delete(frame.elements)
	defer delete(frame.order)
	defer delete(frame.clips)
	append(&frame.elements, Element{}, Element{
		geometry = {bounds = {10, 12, 40, 20}},
		color    = RGBA{0.2, 0.4, 0.6, 1},
		radii    = corners(4),
	})
	append(&frame.order, 1)
	append(&frame.clips, Clip_Geometry{})

	out: Paint_Frame
	scratch: Paint_Scratch
	defer {
		delete(out.commands)
		delete(out.gradients)
		delete(out.overlay_nodes)
		delete(scratch.clip_rects)
		delete(scratch.overlay_stack)
	}

	testing.expect(test, build_paint_frame(&frame, nil, {0, 0, 0, 0}, &out, &scratch))
	testing.expect_value(test, out.viewport, [2]f32{100, 80})
	testing.expect_value(test, out.pixel_density, f32(2))
	testing.expect_value(test, out.clear_color, RGBA{0, 0, 0, 0})
	if !testing.expect_value(test, len(out.commands), 1) {return}
	testing.expect_value(test, out.commands[0].bounds, Bounds{10, 12, 40, 20})
	testing.expect_value(test, out.commands[0].clip, Clip_Rect{0, 0, 100, 80})
	testing.expect_value(test, out.commands[0].radii, corners(4))
	rect, ok := out.commands[0].data.(Paint_Rect)
	testing.expect(test, ok && rect.fill.solid == RGBA{0.2, 0.4, 0.6, 1})
}

@(test)
checkbox_and_toggle_mutate_caller_state_via_pointer_and_keyboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 120, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	checked := false
	toggled := false
	disabled_val := false

	declare :: proc(checked, toggled, disabled_val: ^bool, ctx: ^Context) -> (c_changed, t_changed, d_changed: bool) {
		box({layout_direction = .TopToBottom, child_gap = 8}, "col", ctx)
		c_changed = checkbox("Check", checked, DEFAULT_CHECKBOX, "cb", ctx)
		t_changed = toggle("Toggle", toggled, DEFAULT_TOGGLE, "tg", ctx)
		dis_cfg := DEFAULT_TOGGLE
		dis_cfg.disabled = true
		d_changed = toggle("Disabled", disabled_val, dis_cfg, "tg_dis", ctx)
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&checked, &toggled, &disabled_val, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	cb_bounds, cb_ok := previous_bounds(child_id("col", "cb", ctx = &ctx), &ctx)
	tg_bounds, tg_ok := previous_bounds(child_id("col", "tg", ctx = &ctx), &ctx)
	dis_bounds, dis_ok := previous_bounds(child_id("col", "tg_dis", ctx = &ctx), &ctx)
	if !testing.expect(test, cb_ok && tg_ok && dis_ok) {return}

	cb_center := [2]f32{cb_bounds.x + cb_bounds.width / 2, cb_bounds.y + cb_bounds.height / 2}
	input_push(&state.interaction, {kind = .Pointer_Down, position = cb_center, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = cb_center, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c1, _, _ := declare(&checked, &toggled, &disabled_val, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c1 && checked)

	input_push(&state.interaction, {kind = .Key_Down, key = .Space})
	input_push(&state.interaction, {kind = .Key_Up, key = .Space})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c2, _, _ := declare(&checked, &toggled, &disabled_val, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c2 && !checked)

	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c3, _, _ := declare(&checked, &toggled, &disabled_val, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c3 && checked)

	tg_center := [2]f32{tg_bounds.x + tg_bounds.width / 2, tg_bounds.y + tg_bounds.height / 2}
	input_push(&state.interaction, {kind = .Pointer_Down, position = tg_center, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = tg_center, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, t1, _ := declare(&checked, &toggled, &disabled_val, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, t1 && toggled)

	dis_center := [2]f32{dis_bounds.x + dis_bounds.width / 2, dis_bounds.y + dis_bounds.height / 2}
	input_push(&state.interaction, {kind = .Pointer_Down, position = dis_center, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = dis_center, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, d1 := declare(&checked, &toggled, &disabled_val, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !d1 && !disabled_val)
}

@(test)
slider_thumb_grab_track_jump_overshoot_step_and_keyboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	cfg := DEFAULT_SLIDER
	cfg.width = fixed(112)
	cfg.height = fixed(24)
	cfg.thumb_width = 12
	val: f32 = 50

	if !testing.expect(test, begin_frame(&ctx)) {return}
	slider(&val, 0, 100, 0, cfg, "s", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Grab thumb at x=60 (thumb spans 50..62 -> grab_offset=10): zero jump.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {60, 12}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(50))

	// Drag off-axis vertically and past right end.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {200, 400}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(100))

	// Move back left while still past travel_max + grab_offset (110): must stay clamped at 100.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {150, 400}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(100))

	// Re-enter travel range: 100 - 10 = 90.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {100, 400}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(90))

	input_push(&state.interaction, {kind = .Pointer_Up, position = {100, 400}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	slider(&val, 0, 100, 0, cfg, "s", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(90))

	// Empty track click snaps thumb center to cursor: 26 - 6 = 20.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {26, 12}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {26, 12}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(20))

	// Single-frame fast swipe from thumb center (x=26, grab_offset=6) to x=76 -> 70.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {26, 12}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {76, 12}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {76, 12}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, slider(&val, 0, 100, 0, cfg, "s", &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, val, f32(70))

	// Stepped slider + keyboard navigation.
	val = 50
	set_focus("s", ctx = &ctx)
	Key_Check :: struct {
		key:      Key,
		expected: f32,
	}
	for step_case in ([4]Key_Check{
		{.Right, 60},
		{.Left, 50},
		{.End, 100},
		{.Home, 0},
	}) {
		input_push(&state.interaction, {kind = .Key_Down, key = step_case.key})
		if !testing.expect(test, begin_frame(&ctx)) {return}
		testing.expect(test, slider(&val, 0, 100, 10, cfg, "s", &ctx))
		if !testing.expect(test, end_frame(&ctx)) {return}
		testing.expect_value(test, val, step_case.expected)
	}
}

@(test)
vertical_slider_geometry_grab_and_keyboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(120, 160, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	cfg := DEFAULT_SLIDER
	cfg.width = fixed(24)
	cfg.height = fixed(100)
	cfg.orientation = .Vertical
	value: f32 = 50
	frame := proc(ctx: ^Context, value: ^f32, cfg: Slider_Config) -> bool {
		if !begin_frame(ctx) {return false}
		_ = slider(value, 0, 100, 0, cfg, "vertical", ctx)
		return end_frame(ctx)
	}
	if !testing.expect(test, frame(&ctx, &value, cfg)) {return}
	set_focus("vertical", ctx = &ctx)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {12, 50}, click_count = 1})
	if !testing.expect(test, frame(&ctx, &value, cfg)) {return}
	testing.expect_value(test, value, f32(50))
	input_push(&state.interaction, {kind = .Pointer_Move, position = {12, 94}})
	if !testing.expect(test, frame(&ctx, &value, cfg)) {return}
	testing.expect_value(test, value, f32(0))
	input_push(&state.interaction, {kind = .Pointer_Up, position = {12, 94}, click_count = 1})
	if !testing.expect(test, frame(&ctx, &value, cfg)) {return}
	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	if !testing.expect(test, frame(&ctx, &value, cfg)) {return}
	testing.expect(test, value > 0, "vertical Up must increase the value")
}

@(test)
scrollbar_anchored_drag_overshoot_reentry_and_zero_lag :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare :: proc(ctx: ^Context) -> bool {
		{
			box({width = fixed(100), height = fixed(100), scroll = {vertical = true}}, "vp", ctx)
			{box({width = fixed(100), height = fixed(500)}, "content", ctx)}
		}
		sb_cfg := Scrollbar_Config{
			width     = fixed(10),
			height    = fixed(100),
			thickness = 10,
			thumb_min = 20,
			auto_hide = false,
		}
		return scrollbar("vp", .Vertical, sb_cfg, "sb", ctx)
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	set_scroll_offset({0, 400}, "vp", &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(400))

	// Thumb is 20px tall at bottom (y=80..100). Grab at {105, 90} (grab_offset=10): zero jump.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {105, 90}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(400))

	// Drag down past bottom and far off-axis in X: stays at 400.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {400, 150}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(400))

	// Drag UP while still below anchor y=90: MUST NOT move yet!
	input_push(&state.interaction, {kind = .Pointer_Move, position = {400, 148}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(400))

	// Reach anchor y=90: still 400.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {400, 90}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, !declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(400))

	// Move above anchor to y=82 -> 82-10=72 -> 72/80 * 400 = 360, with 0-frame lag on content bounds.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {400, 82}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(360))
	content_bounds, content_ok := previous_bounds(child_id("vp", "content", ctx = &ctx), &ctx)
	testing.expect(test, content_ok)
	testing.expect_value(test, content_bounds.y, f32(-360))

	input_push(&state.interaction, {kind = .Pointer_Up, position = {400, 82}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Empty track click at top {105, 10} (center 10 - 10 = 0): jumps to 0.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {105, 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {105, 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, declare(&ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info("vp", &ctx).offset.y, f32(0))
}

@(test)
scroll_pane_toggles_scrollbar_and_scrolls_content :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 120, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare :: proc(with_bar: bool, ctx: ^Context) {
		scroll_pane({
			width             = fixed(110),
			height            = fixed(100),
			layout_direction  = .TopToBottom,
			scroll            = {vertical = true},
			scroll_bar        = with_bar,
			scroll_bar_config = {thickness = 10, thumb_min = 20, auto_hide = true},
		}, "pane", ctx)
		{box({width = grow(), height = fixed(500)}, "content", ctx)}
	}

	// scroll_bar = false: no vbar, wheel still scrolls viewport.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(false, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_element_id(child_id(child_id("pane", "row", ctx = &ctx), "vbar", ctx = &ctx), &ctx), Element_ID{})

	input_push(&state.interaction, {kind = .Wheel, position = {50, 50}, wheel_delta = {0, -3}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(false, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	wheel_offset := get_scroll_info(scroll_pane_viewport_id("pane", &ctx), &ctx).offset.y
	testing.expect(test, wheel_offset > 0)

	// Toggling scroll_bar = true must preserve scroll offset (not reset to 0!).
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(true, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info(scroll_pane_viewport_id("pane", &ctx), &ctx).offset.y, wheel_offset)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(true, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	vbar_id := get_element_id(child_id(child_id("pane", "row", ctx = &ctx), "vbar", ctx = &ctx), &ctx)
	testing.expect(test, vbar_id.id != 0)

	// Track is 100px tall, thumb is 20px tall (travel_max=80). Click at y=50 -> center 40 -> offset 200.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {105, 50}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {105, 50}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(true, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info(scroll_pane_viewport_id("pane", &ctx), &ctx).offset.y, f32(200))

	// Hiding and re-showing scrollbar keeps scroll offset at 200.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(false, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info(scroll_pane_viewport_id("pane", &ctx), &ctx).offset.y, f32(200))

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(true, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_scroll_info(scroll_pane_viewport_id("pane", &ctx), &ctx).offset.y, f32(200))
}

@(test)
popover_anchors_consumes_outside_click_and_dismisses_on_escape :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 200, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	open := true
	declare :: proc(open: ^bool, ctx: ^Context) -> (bg_clicked, act_clicked: bool, act_pos: [2]f32) {
		box({layout_direction = .TopToBottom, child_gap = 10}, "col", ctx)
		bg_clicked = button("BG", {width = fixed(80), height = fixed(32)}, "bg", ctx)
		button("Anchor", {width = fixed(80), height = fixed(32)}, "anchor", ctx)
		anchor_id := get_element_id("anchor", ctx)
		if open^ {
			popover(open, anchor_id, DEFAULT_POPOVER, "pop", ctx)
			act_clicked = button("Action", {width = fixed(80), height = fixed(28)}, "act", ctx)
			if b, ok := previous_bounds("act", ctx); ok {
				act_pos = {b.x + b.width / 2, b.y + b.height / 2}
			}
		}
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Click "Action" inside popover -> activates action, stays open.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, act_p := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = act_p, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = act_p, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	bg1, act1, _ := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, act1 && !bg1 && open)

	// Click empty padding inside popover (anchor ends at y=74, offset 4 -> panel starts at y=78, x=0..96).
	input_push(&state.interaction, {kind = .Pointer_Down, position = {2, 82}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {2, 82}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	bg2, act2, _ := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !act2 && !bg2 && open)

	// Click over BG outside popover -> consumes click (bg does NOT activate) and dismisses popover.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {40, 16}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {40, 16}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	bg3, act3, _ := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !bg3 && !act3 && !open)

	// Reopen and dismiss via Escape.
	open = true
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !open)
}

@(test)
modal_traps_focus_blocks_background_and_restores_focus_on_close :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(400, 300, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	open := false
	declare :: proc(open: ^bool, ctx: ^Context) -> (outside_clicked: bool, ok_id, cancel_id: Element_ID) {
		outside_clicked = button("Outside", {width = fixed(80), height = fixed(32)}, "outside", ctx)
		if open^ {
			modal(open, DEFAULT_MODAL, "dlg", ctx)
			button("OK", {width = fixed(80), height = fixed(32)}, "ok", ctx)
			ok_id = get_element_id("ok", ctx)
			button("Cancel", {width = fixed(80), height = fixed(32)}, "cancel", ctx)
			cancel_id = get_element_id("cancel", ctx)
		}
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	outside_id := get_element_id("outside", &ctx)
	set_focus("outside", ctx = &ctx)

	open = true
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, ok_id, cancel_id := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), ok_id)

	// Tab inside modal moves to "cancel".
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), cancel_id)

	// Tab again wraps inside modal back to "ok" (never escapes to "outside").
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), ok_id)

	// Click over "outside" -> blocked from "outside" and closes modal.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 16}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {20, 16}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	out_hit, _, _ := declare(&open, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !out_hit && !open)

	// Next frame without modal restores focus to "outside".
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), outside_id)

	// Reopen modal and dismiss with Escape -> next frame restores focus to "outside".
	open = true
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !open)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&open, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_focus(&ctx), outside_id)
}

@(test)
motion_animate_f32_and_ondemand_timer_settle_to_idle :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, {fps = Frame_Mode.OnDemand}, &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// Warmup the 2 initial frames so OnDemand settles to idle.
	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		{box({width = fixed(40), height = fixed(40)}, "anim", &ctx)}
		_ = animate_f32("anim", 100, 50, &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	_, idle := get_frame_deadline(state)
	testing.expect(test, !idle)

	// Half-life check: advancing 50ms closes half the gap (100 -> 150).
	advance_time(0.05, &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		box({width = fixed(40), height = fixed(40)}, "anim", &ctx)
		half_val := animate_f32({}, 200, 50, &ctx)
		testing.expect(test, abs(half_val - 150) < 0.01)
	}
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Retarget to 200 -> requests frame until settled, then returns to 0% CPU idle.
	previous := f32(150)
	settled := false
	for _ in 0 ..< 80 {
		advance_time(0.02, &ctx)
		if !testing.expect(test, begin_frame(&ctx)) {return}
		{
			box({width = fixed(40), height = fixed(40)}, "anim", &ctx)
			val := animate_f32({}, 200, 50, &ctx)
			testing.expect(test, val > previous && val <= 200)
			previous = val
			if val == 200 {settled = true}
		}
		if !testing.expect(test, end_frame(&ctx)) {return}
		if settled {break}
	}
	testing.expect(test, settled)
	// One extra frame clears any final request_frame edge -> back to idle.
	if state.redraw_frames != 0 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		{box({width = fixed(40), height = fixed(40)}, "anim", &ctx); _ = animate_f32({}, 200, 50, &ctx)}
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	_, after_settle_scheduled := get_frame_deadline(state)
	testing.expect(test, !after_settle_scheduled)

	// half_life_ms == 0 snaps immediately on change.
	advance_time(0.01, &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		box({width = fixed(40), height = fixed(40)}, "anim", &ctx)
		snapped := animate_f32({}, 300, 0, &ctx)
		testing.expect_value(test, snapped, f32(300))
	}
	if !testing.expect(test, end_frame(&ctx)) {return}

	// One-shot timer schedules at exact frame_time + delay.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	schedule_frame_in(0.25, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	deadline, scheduled := get_frame_deadline(state)
	testing.expect(test, scheduled)
	testing.expect_value(test, deadline, state.frame_time_ns + 250_000_000)
}

@(test)
platform_input_shortcuts_secondary_click_cursor_and_clipboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = button("Target", {width = fixed(100), height = fixed(40)}, "btn", &ctx)
	set_cursor(.Resize_Horizontal, &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Resize_Horizontal)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Cursor resets to Default each frame and button hover applies Pointer.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 20}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	_ = button("Target", {width = fixed(100), height = fixed(40)}, "btn", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Pointer)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Secondary (right) press and click + Middle click + Ctrl+R shortcut.
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Right, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Key_Down, key = .R, modifiers = {.Ctrl}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	left_down := button("Target", {width = fixed(100), height = fixed(40)}, "btn", &ctx)
	resp_down := get_response("btn", &ctx)
	ctrl_r := shortcut_pressed(.R, {.Ctrl}, &ctx)
	ctrl_r_twice := shortcut_pressed(.R, {.Ctrl}, &ctx)
	plain_r := shortcut_pressed(.R, {}, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !left_down && resp_down.secondary_pressed && !resp_down.secondary_clicked)
	testing.expect(test, ctrl_r && !ctrl_r_twice && !plain_r)

	input_push(&state.interaction, {kind = .Pointer_Up, button = .Right, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Middle, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, button = .Middle, position = {20, 20}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = button("Target", {width = fixed(100), height = fixed(40)}, "btn", &ctx)
	resp_up := get_response("btn", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, resp_up.secondary_clicked && resp_up.middle_pressed && resp_up.middle_clicked)

	// Headless clipboard roundtrip (0 leaks).
	testing.expect(test, set_clipboard_text("hello sati", &ctx))
	testing.expect(test, set_clipboard_text("updated clipboard", &ctx))
	clip, clip_ok := get_clipboard_text(ctx = &ctx)
	defer delete(clip)
	testing.expect(test, clip_ok && clip == "updated clipboard")
}

@(test)
draggable_cursor_and_sdl_grab_fallback :: proc(test: ^testing.T) {
	// SDL 3.4.20 has no GRAB/GRABBING system cursor; verify it never maps to MOVE.
	testing.expect(test, sdl_system_cursor(.Grab) == .DEFAULT)
	testing.expect(test, sdl_system_cursor(.Grabbing) == .DEFAULT)

	ctx: Context
	if !testing.expect(test, init_headless(200, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	cfg := DEFAULT_SLIDER
	cfg.width = fixed(112)
	cfg.height = fixed(24)
	cfg.thumb_width = 12
	val: f32 = 50

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = slider(&val, 0, 100, 0, cfg, "sld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Hovering a draggable slider requests Grab.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {60, 12}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = slider(&val, 0, 100, 0, cfg, "sld", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Grab)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Pressing/dragging requests Grabbing.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {60, 12}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = slider(&val, 0, 100, 0, cfg, "sld", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Grabbing)
	if !testing.expect(test, end_frame(&ctx)) {return}
}

@(test)
sdf_vector_primitives_emit_paint_commands :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		box({width = fixed(100), height = fixed(80)}, "canvas", &ctx)
		draw_line({0, 0}, {1, 1}, GRUVBOX.dark.color_accent, 2, true, .Normalized, &ctx)
		draw_checkmark(GRUVBOX.dark.color_text, 2, &ctx)
		draw_triangle({10, 10}, {30, 10}, {20, 30}, GRUVBOX.dark.color_primary, 1.5, 2, .Local, &ctx)
		draw_arc({50, 40}, 20, 0, math.PI, GRUVBOX.dark.color_accent, 3, .Local, &ctx)
	}
	if !testing.expect(test, prepaint(state)) {return}
	testing.expect(test, build_paint_frame(&state.layout.building, &state.images, {}, &state.paint_frame, &state.paint_scratch))

	saw_line, saw_poly, saw_tri, saw_arc: bool
	for cmd in state.paint_frame.commands {
		#partial switch d in cmd.data {
		case Paint_Line:
			saw_line = d.a == {0, 0} && d.b == {100, 80} && d.thickness == 2
		case Paint_Polyline:
			pts := state.paint_frame.polyline_points[d.start:d.start + d.count]
			saw_poly = len(pts) == 3 && abs(pts[0].x - 22) < 0.01 && abs(pts[1].y - 57.6) < 0.01
		case Paint_Triangle:
			saw_tri = d.p0 == {10, 10} && d.p1 == {30, 10} && d.p2 == {20, 30} && d.stroke_width == 1.5 && d.corner_radius == 2
		case Paint_Arc:
			saw_arc = d.center == {50, 40} && d.radius == 20 && abs(d.sweep_angle - math.PI) < 0.001
		}
	}
	testing.expect(test, saw_line && saw_poly && saw_tri && saw_arc)
	_ = end_frame(&ctx)
}

@(test)
tooltip_waits_for_delay_and_flips_on_overflow :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	declare :: proc(ctx: ^Context) -> Element_ID {
		box({width = grow(), height = grow(), layout_direction = .TopToBottom}, "col", ctx)
		{box({width = fixed(80), height = fixed(85)}, "spacer", ctx)}
		_ = button("Hover", {width = fixed(80), height = fixed(30)}, "btn", ctx)
		btn_id := get_element_id("btn", ctx)
		tooltip("btn", "Quick tip", DEFAULT_TOOLTIP, ctx = ctx)
		return btn_id
	}

	// Warmup initial 2 frames so OnDemand redraw budget hits 0.
	btn_id: Element_ID
	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		btn_id = declare(&ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}

	// Enter button at t = 0 -> tooltip stays hidden, then settle hover redraw and confirm wake at t = 0.4s.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 95}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	if state.redraw_frames != 0 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		{declare(&ctx)}
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	_, shown0 := previous_bounds(child_id("col", "__tooltip", btn_id.id, ctx = &ctx), &ctx)
	testing.expect(test, !shown0)
	deadline, scheduled := get_frame_deadline(state)
	testing.expect(test, scheduled && deadline == 400_000_000)

	// At t = 0.2s still hidden.
	advance_time(0.2, &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, shown2 := previous_bounds(child_id("col", "__tooltip", btn_id.id, ctx = &ctx), &ctx)
	testing.expect(test, !shown2)

	// At t = 0.4s visible AND flipped above button (since below 85+30+6 would overflow 120px).
	advance_time(0.2, &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	btn_bounds, btn_ok := previous_bounds(child_id("col", "btn", ctx = &ctx), &ctx)
	tip_bounds, shown4 := previous_bounds(child_id("col", "__tooltip", btn_id.id, ctx = &ctx), &ctx)
	testing.expect(test, btn_ok && shown4)
	testing.expect(test, tip_bounds.y >= 0 && tip_bounds.y + tip_bounds.height <= btn_bounds.y)
}

@(test)
text_edit_single_line_typing_utf8_max_bytes_navigation_and_submit :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)

	cfg := DEFAULT_TEXT_INPUT
	cfg.width = fixed(200)
	cfg.height = fixed(30)
	cfg.max_bytes = 8

	if !testing.expect(test, begin_frame(&ctx)) {return}
	r0 := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r0.focused && !r0.gained_focus)

	// Hover checks .Text cursor; focus gain via Tab selects all; typing UTF-8 respects max_bytes without splitting.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 15}})
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	input_push_text(&state.interaction, "hi café🚀")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r1 := text_input(&buf, cfg, "fld", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Text)
	if !testing.expect(test, end_frame(&ctx)) {return}
	// "hi café" is 8 UTF-8 bytes ('é' = 2 bytes), so "🚀" (4 bytes) must be truncated cleanly on rune boundary.
	testing.expect(test, r1.focused && r1.gained_focus && r1.changed && !r1.submitted)
	testing.expect_value(test, string(buf[:]), "hi café")
	testing.expect_value(test, r1.selection, (Text_Selection{8, 8}))

	// Word navigation + Backspace + Delete + Shift+Left + Home + Select All + Enter submit.
	input_push(&state.interaction, {kind = .Key_Down, key = .Left, modifiers = {WORD_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .Right, modifiers = {.Shift}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r2 := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	// WORD_MODIFIER+Left from end moves to start of "café" (offset 3); Shift+Right selects 'c' (3..4).
	testing.expect_value(test, r2.selection, (Text_Selection{3, 4}))

	input_push(&state.interaction, {kind = .Key_Down, key = .Backspace})
	input_push(&state.interaction, {kind = .Key_Down, key = .End})
	input_push(&state.interaction, {kind = .Key_Down, key = .Backspace, modifiers = {WORD_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r3 := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	// Backspace removes 'c' ("hi afé"), End jumps to end, WORD_MODIFIER+Backspace removes "afé" -> "hi ".
	testing.expect(test, r3.changed)
	testing.expect_value(test, string(buf[:]), "hi ")

	input_push(&state.interaction, {kind = .Key_Down, key = .Home})
	input_push(&state.interaction, {kind = .Key_Down, key = .Delete})
	input_push(&state.interaction, {kind = .Key_Down, key = .A, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r4 := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r4.changed && r4.submitted)
	testing.expect_value(test, string(buf[:]), "i ")
	testing.expect_value(test, r4.selection, (Text_Selection{0, 2}))
}

@(test)
text_edit_clipboard_read_only_and_password_mask :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("secret"))

	// Password field: must block Copy/Cut while still editing underlying buffer.
	pw_cfg := DEFAULT_TEXT_INPUT
	pw_cfg.password = true
	testing.expect(test, set_clipboard_text("keep_me", &ctx))
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, pw_cfg, "pw", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	set_focus("pw", ctx = &ctx)

	input_push(&state.interaction, {kind = .Key_Down, key = .A, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .C, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .X, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, pw_cfg, "pw", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	clip, clip_ok := get_clipboard_text(ctx = &ctx)
	defer delete(clip)
	testing.expect(test, clip_ok && clip == "keep_me")
	testing.expect_value(test, string(buf[:]), "secret")

	// Normal read-only field: Copy allowed, Cut/Paste/Text blocked.
	ro_cfg := DEFAULT_TEXT_INPUT
	ro_cfg.read_only = true
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, ro_cfg, "ro", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	set_focus("ro", ctx = &ctx)

	input_push(&state.interaction, {kind = .Key_Down, key = .A, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .C, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .Backspace})
	input_push_text(&state.interaction, "ignored")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_ro := text_input(&buf, ro_cfg, "ro", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r_ro.changed)
	testing.expect_value(test, string(buf[:]), "secret")
	clip2, clip2_ok := get_clipboard_text(ctx = &ctx)
	defer delete(clip2)
	testing.expect(test, clip2_ok && clip2 == "secret")

	// Mutable Copy/Cut/Paste on normal field.
	rw_cfg := DEFAULT_TEXT_INPUT
	input_push(&state.interaction, {kind = .Key_Down, key = .A, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .X, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .V, modifiers = {PRIMARY_MODIFIER}})
	input_push(&state.interaction, {kind = .Key_Down, key = .V, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_rw := text_input(&buf, rw_cfg, "ro", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_rw.changed)
	testing.expect_value(test, string(buf[:]), "secretsecret")
}

@(test)
text_edit_undo_redo_coalescing_and_external_revision :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)

	cfg := DEFAULT_TEXT_INPUT
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	set_focus("fld", ctx = &ctx)

	// Frame 1: type "foo" then " bar" -> space starts next word group ("", "foo", "foo bar").
	input_push_text(&state.interaction, "f")
	input_push_text(&state.interaction, "o")
	input_push_text(&state.interaction, "o")
	input_push_text(&state.interaction, " ")
	input_push_text(&state.interaction, "b")
	input_push_text(&state.interaction, "a")
	input_push_text(&state.interaction, "r")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "foo bar")

	// Pause past TEXT_UNDO_COALESCE_NS (0.8s) -> "!" starts a separate undo group.
	advance_time(0.9, &ctx)
	input_push_text(&state.interaction, "!")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "foo bar!")

	// Undo once removes "!", undo twice removes " bar", undo thrice removes "foo".
	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "foo bar")

	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "foo")

	// Redo restores "foo bar".
	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER, .Shift}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(buf[:]), "foo bar")

	// External buffer shrink clamps selection cleanly without out-of-bounds.
	resize(&buf, 2)
	copy(buf[:], transmute([]u8)string("hi"))
	cfg.revision += 1
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_ext := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_ext.selection, (Text_Selection{2, 2}))
}

@(test)
text_edit_pointer_drag_word_triple_click_and_horizontal_scroll :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("alpha beta gamma"))

	// Padding left=8, font_size=10 -> fallback char width=6px per rune!
	// Viewport x starts at 8. "alpha " is 0..6 (36px), "beta" is 6..10 (36..60px), "gamma" is 11..16 (66..96px).
	cfg := DEFAULT_TEXT_INPUT
	cfg.width = fixed(90)
	cfg.height = fixed(28)
	cfg.font_size = 10

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Single click near 'b' of "beta" (local_x ≈ 36 -> viewport_x ≈ 44).
	input_push(&state.interaction, {kind = .Pointer_Down, position = {44, 14}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {44, 14}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_click := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_click.selection, (Text_Selection{6, 6}))

	// Shift+Click onto "gamma" (~local 72 -> x=80 -> offset 12) extends selection preserving anchor=6.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {80, 14}, modifiers = {.Shift}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {80, 14}, modifiers = {.Shift}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_shift := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_shift.selection, (Text_Selection{6, 12}))

	// Double-click "beta" (anchor word 6..10), then drag backwards into "alpha" -> keeps "beta" selected!
	input_push(&state.interaction, {kind = .Pointer_Down, position = {56, 14}, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_dbl := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_dbl.selection, (Text_Selection{6, 10}))

	input_push(&state.interaction, {kind = .Pointer_Move, position = {14, 14}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_drag_back := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_drag_back.selection, (Text_Selection{10, 0}))

	input_push(&state.interaction, {kind = .Pointer_Up, position = {14, 14}, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Triple-click selects whole line.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 14}, click_count = 3})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 14}, click_count = 3})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_triple := text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_triple.selection, (Text_Selection{0, 16}))

	// Move to end -> horizontal scroll must keep end caret inside 74px inner viewport (96 + 2 - 74 = 24).
	input_push(&state.interaction, {kind = .Key_Down, key = .End})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	view, _ := element_state(Text_Input_View_State, "fld", &ctx)
	testing.expect(test, view != nil && abs(view.scroll.x - 24) < 0.01)
}

@(test)
text_edit_grow_stays_constrained_and_ignores_unrelated_modifiers :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	for _ in 0 ..< 100 {append(&buf, u8('x'))}

	declare :: proc(buf: ^[dynamic]u8, ctx: ^Context) {
		box({width = fixed(160), layout_direction = .LeftToRight}, "row", ctx)
		cfg := DEFAULT_TEXT_INPUT
		cfg.width = grow()
		_ = text_input(buf, cfg, "ti", ctx)
		{box({width = fixed(40), height = fixed(30)}, "sib", ctx)}
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare(&buf, &ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}

	ti_bounds, ti_ok := previous_bounds(child_id("row", "ti", ctx = &ctx), &ctx)
	sib_bounds, sib_ok := previous_bounds(child_id("row", "sib", ctx = &ctx), &ctx)
	testing.expect(test, ti_ok && sib_ok)
	testing.expect(test, ti_bounds.width == 120 && sib_bounds.x == 120 && sib_bounds.width == 40)

	when ODIN_OS != .Darwin {
		set_focus(child_id("row", "ti", ctx = &ctx), ctx = &ctx)
		input_push(&state.interaction, {kind = .Key_Down, key = .Left, modifiers = {.Alt}})
		if !testing.expect(test, begin_frame(&ctx)) {return}
		alt_left_available: bool
		{
			declare(&buf, &ctx)
			alt_left_available = shortcut_pressed(.Left, {.Alt}, &ctx)
		}
		if !testing.expect(test, end_frame(&ctx)) {return}
		testing.expect(test, alt_left_available)
	}
}

@(test)
text_edit_multiline_newline_preferred_x_and_vertical_scroll :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)

	cfg := DEFAULT_TEXT_INPUT
	cfg.width = fixed(180)
	cfg.height = fixed(36) // inner height = 26 -> 2 lines visible at font_size=10
	cfg.font_size = 10
	cfg.multiline = true

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ml", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	set_focus("ml", ctx = &ctx)

	// Build 3 lines with Enter: "abcdef\n\nxyz123"
	input_push_text(&state.interaction, "abcdef")
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	input_push_text(&state.interaction, "xyz123")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_type := text_input(&buf, cfg, "ml", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_type.changed && !r_type.submitted)
	testing.expect_value(test, string(buf[:]), "abcdef\n\nxyz123")

	// Test vertical scroll kept line 3 (y=20..30) visible in 26px viewport -> scroll.y == 4.
	view, _ := element_state(Text_Input_View_State, "ml", &ctx)
	testing.expect(test, view != nil && abs(view.scroll.y - 4) < 0.01)

	// Wheel scroll up must NOT snap back to caret on line 3 across subsequent idle frames.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 15}})
	input_push(&state.interaction, {kind = .Wheel, position = {20, 15}, wheel_delta = {0, 1}})
	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "ml", &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	view_wheel, _ := element_state(Text_Input_View_State, "ml", &ctx)
	testing.expect(test, view_wheel != nil && abs(view_wheel.scroll.y) < 0.01)

	// Move to col 4 on line 2 ("xyz1|23" = offset 12), press Up onto empty line 1 (offset 7),
	// then press Up onto line 0 -> preferred_x must land at col 4 ("abcd|ef" = offset 4)!
	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_nav := text_input(&buf, cfg, "ml", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, r_nav.selection, (Text_Selection{4, 4}))

	// PRIMARY_MODIFIER+Enter submits multiline field without inserting newline.
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_sub := text_input(&buf, cfg, "ml", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_sub.submitted && !r_sub.changed)
	testing.expect_value(test, string(buf[:]), "abcdef\n\nxyz123")
}

@(test)
text_edit_inter_font_cluster_geometry_and_selection_rects :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect_value(test, font_err, Error.None) {return}
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("Hello, Café!"))

	cfg := DEFAULT_TEXT_INPUT
	cfg.font = font
	cfg.font_size = 16

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "real", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	set_focus("real", ctx = &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "real", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Verify cluster-backed run metrics, round-trip hit-testing, and merged selection rects.
	scratch := scratch_allocator(&state.scratch)
	run := text_edit_shape_line(state, string(buf[:]), font, 16, 0, &state.text_edit.run_buffer, scratch)
	testing.expect(test, run.width > 0 && run.height > 0 && len(run.clusters) == 12)
	x_comma := text_run_x_for_offset(run, 5)
	x_cafe := text_run_x_for_offset(run, 10)
	testing.expect(test, x_comma > 0 && x_cafe > x_comma && x_cafe < run.width)
	testing.expect_value(test, text_run_offset_for_x(run, len(buf), x_comma + 0.1), 5)

	sel_rects := make([dynamic]Bounds, 0, 4, scratch)
	text_run_selection_rects(run, 0, len(buf), 2, 7, 0, run.height, &sel_rects)
	testing.expect(test, len(sel_rects) == 1 && sel_rects[0].width > 0)
}

@(test)
text_edit_platform_text_input_area_and_ondemand_blink :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 100, {fps = Frame_Mode.OnDemand}, &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("abc"))
	cfg := DEFAULT_TEXT_INPUT

	// Warmup unfocused frames: text input must stay inactive and idle.
	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "fld", &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	testing.expect(test, !state.platform_output.text_input.active)
	_, sched0 := get_frame_deadline(state)
	testing.expect(test, !sched0)

	// Gain focus: text_input platform area activates and schedules caret blink wake timer.
	set_focus("fld", ctx = &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, state.platform_output.text_input.active)
	deadline, sched1 := get_frame_deadline(state)
	testing.expect(test, sched1 && deadline == CARET_BLINK_PERIOD_NS)

	// Window loses focus -> text input area deactivates and blink stops scheduling wakes.
	input_push(&state.interaction, {kind = .Window_Focus, focused = false})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "fld", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	if state.redraw_frames != 0 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "fld", &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	testing.expect(test, !state.platform_output.text_input.active)
	_, sched2 := get_frame_deadline(state)
	testing.expect(test, !sched2)
}

@(test)
virtual_list_fixed_100k_rows_navigation_selection_and_multi_select :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	multi: Multi_Selection
	multi.items.allocator = context.allocator
	defer delete(multi.items)

	cfg := DEFAULT_VIRTUAL_LIST
	cfg.width = fixed(240)
	cfg.height = fixed(140) // 5 visible rows at 28px (+ overscan 2)
	cfg.row_height = 28
	cfg.overscan = 2
	cfg.load_more_threshold = 20
	cfg.multi_selection = &multi

	selected := -1
	COUNT :: 100_000

	declare :: proc(sel: ^int, cfg: Virtual_List_Config, ctx: ^Context) -> Virtual_List_Result {
		lst: Virtual_List_Scope
		res := virtual_list(&lst, COUNT, sel, cfg, "lst", ctx)
		for row in res.first ..< res.last {
			if list_row(&lst, row) {
				// Empty leaf box inside row keeps allocation tiny while testing layout structure.
				box({width = grow(), height = grow()}, nil, ctx)
			}
		}
		return res
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	r0 := declare(&selected, cfg, &ctx)
	testing.expect(test, r0.first == 0 && r0.last == 7 && !r0.near_end)
	testing.expect(test, len(state.layout.building.elements) < 30)
	if !testing.expect(test, end_frame(&ctx)) {return}

	vp_id := scroll_pane_viewport_id(child_id("lst", "pane", ctx = &ctx), &ctx)
	vp_info := get_scroll_info(vp_id, &ctx)
	testing.expect(test, vp_info.found)
	testing.expect_value(test, vp_info.content.y, f32(COUNT) * 28)

	// Wheel scroll down 280px (28 ticks * 10px = row 10 at top) -> first shifts to 8..17.
	input_push(&state.interaction, {kind = .Wheel, position = {50, 50}, wheel_delta = {0, -28}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r1 := declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r1.first == 8 && r1.last == 17)

	// Click row 11 (y = 28*11 - 280 + 14 = 42): 0-frame selection + focus; double-click activates.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 42}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 42}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r2 := declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r2.changed && r2.clicked_row == 11 && selected == 11 && r2.focused)
	testing.expect(test, len(multi.items) == 1 && multi.items[0] == 11)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 42}, click_count = 2})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 42}, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r2b := declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r2b.activated)

	// Shift+Click row 13 (y = 28*13 - 280 + 14 = 98) selects range 11..=13;
	// PRIMARY_MODIFIER+Click toggles row 10.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 98}, modifiers = {.Shift}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 98}, modifiers = {.Shift}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, multi_selection_contains(&multi, 11) && multi_selection_contains(&multi, 12) && multi_selection_contains(&multi, 13))

	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 14}, modifiers = {PRIMARY_MODIFIER}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 14}, modifiers = {PRIMARY_MODIFIER}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, multi_selection_contains(&multi, 10) && multi_selection_contains(&multi, 12))

	// Keyboard End jumps to row 99,999 -> triggers near_end AND scrolls viewport to bottom; Enter activates.
	input_push(&state.interaction, {kind = .Key_Down, key = .End})
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_end := declare(&selected, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_end.changed && r_end.activated && r_end.near_end && selected == COUNT - 1)
	testing.expect_value(test, get_scroll_info(vp_id, &ctx).offset.y, f32(COUNT)*28 - 140)
}

@(test)
virtual_list_variable_offsets_and_scroll_to_row :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	heights := [10]f32{20, 40, 30, 50, 25, 35, 60, 20, 45, 75} // sum = 400
	offsets: [11]f32
	for h, i in heights {offsets[i + 1] = offsets[i] + h}

	testing.expect_value(test, virtual_total_height(10, 0, offsets[:]), f32(400))
	t3, h3 := virtual_row_span(3, 10, 0, offsets[:])
	testing.expect(test, t3 == 90 && h3 == 50)
	vf, vl := virtual_visible_range(10, 0, offsets[:], 95, 80, 0)
	testing.expect(test, vf == 3 && vl == 6) // 95..175 covers row 3 (90..140), 4 (140..165), 5 (165..200)

	cfg := DEFAULT_VIRTUAL_LIST
	cfg.width = fixed(200)
	cfg.height = fixed(100)
	cfg.row_offsets = offsets[:]
	cfg.overscan = 1
	sel := 0

	declare :: proc(sel: ^int, cfg: Virtual_List_Config, ctx: ^Context) -> Virtual_List_Result {
		lst: Virtual_List_Scope
		res := virtual_list(&lst, 10, sel, cfg, "vl", ctx)
		for row in res.first ..< res.last {
			if list_row(&lst, row) {}
		}
		return res
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(&sel, cfg, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	vp_id := scroll_pane_viewport_id(child_id("vl", "pane", ctx = &ctx), &ctx)
	// Row 6 starts at y=200, height=60.
	r6_top, r6_h := virtual_row_span(6, 10, 0, offsets[:])
	virtual_scroll_to_row(vp_id, r6_top, r6_h, .Center, &ctx)
	testing.expect_value(test, get_scroll_info(vp_id, &ctx).offset.y, f32(180)) // 200 + 30 - 50 = 180

	virtual_scroll_to_row(vp_id, r6_top, r6_h, .Bottom, &ctx)
	testing.expect_value(test, get_scroll_info(vp_id, &ctx).offset.y, f32(160)) // 260 - 100 = 160

	virtual_scroll_to_row(vp_id, r6_top, r6_h, .Top, &ctx)
	testing.expect_value(test, get_scroll_info(vp_id, &ctx).offset.y, f32(200))
}

@(test)
table_virtualized_sorting_column_resize_and_source_rows :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(420, 260, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	COUNT :: 10_000
	src_rows := make([]int, COUNT)
	defer delete(src_rows)
	for i in 0 ..< COUNT {src_rows[i] = COUNT - 1 - i}

	cols := [3]Table_Column{
		{title = "ID", width = 80, min_width = 50, sortable = true, resizable = true},
		{title = "Name", min_width = 80, weight = 1, sortable = true, resizable = true},
		{title = "Value", width = 100, min_width = 60, sortable = true, alignment = .Right},
	}
	col_widths := [3]f32{80, 0, 100}
	sel := -1
	sort_col := -1
	sort_desc := false

	declare :: proc(
		cols: []Table_Column,
		widths: []f32,
		src: []int,
		sel, scol: ^int,
		sdesc: ^bool,
		ctx: ^Context,
	) -> Table_Result {
		cfg := DEFAULT_TABLE
		cfg.width = fixed(400)
		cfg.height = fixed(200)
		cfg.columns = cols
		cfg.column_widths = widths
		cfg.source_rows = src
		tbl: Table_Scope
		res := table(&tbl, len(src), sel, scol, sdesc, cfg, "tbl", ctx)
		for row in res.first ..< res.last {
			if table_row(&tbl, row) {
				if table_cell(&tbl, 0) {}
				if table_cell(&tbl, 1) {}
				if table_cell(&tbl, 2) {}
			}
		}
		return res
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	r0 := declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	testing.expect(test, r0.first == 0 && len(state.layout.building.elements) < 100)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Click column 0 header -> sort_col=0, desc=false; click again -> desc=true.
	col0_b, col0_ok := previous_bounds(child_id(child_id(child_id("tbl", "header", ctx = &ctx), "strip", ctx = &ctx), "col", 0, &ctx), &ctx)
	testing.expect(test, col0_ok && col0_b.width == 80)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {col0_b.x + 20, col0_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {col0_b.x + 20, col0_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_sort1 := declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_sort1.sort_changed && sort_col == 0 && !sort_desc)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {col0_b.x + 20, col0_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {col0_b.x + 20, col0_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_sort2 := declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_sort2.sort_changed && sort_col == 0 && sort_desc)

	// Drag column 0 resize divider +40px -> width becomes 120, cursor becomes .Resize_Horizontal;
	// dragging past min_width clamps cleanly to 50.
	strip_id := child_id(child_id("tbl", "header", ctx = &ctx), "strip", ctx = &ctx)
	col0_id := child_id(strip_id, "col", 0, &ctx)
	div_b, div_ok := previous_bounds(child_id(col0_id, "resize", ctx = &ctx), &ctx)
	testing.expect(test, div_ok)
	drag_x := div_b.x + 2
	drag_y := div_b.y + 10

	input_push(&state.interaction, {kind = .Pointer_Down, position = {drag_x, drag_y}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {drag_x + 40, drag_y}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_res := declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Resize_Horizontal)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_res.column_resized && abs(col_widths[0] - 120) < 0.01)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {drag_x - 100, drag_y}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {drag_x - 100, drag_y}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, col_widths[0], f32(50))

	// Click body row 2 -> selects row 2 and resolves source row 9997.
	vp_id := scroll_pane_viewport_id(child_id(child_id("tbl", "body", ctx = &ctx), "pane", ctx = &ctx), &ctx)
	row2_b, row2_ok := previous_bounds(child_id(vp_id, "row", 2, &ctx), &ctx)
	testing.expect(test, row2_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {row2_b.x + 20, row2_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {row2_b.x + 20, row2_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_row := declare(cols[:], col_widths[:], src_rows, &sel, &sort_col, &sort_desc, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_row.changed && sel == 2 && src_rows[sel] == 9997)
}

@(test)
tree_virtualized_expand_collapse_chevron_and_keyboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	nodes := [?]Tree_Node{
		{parent = -1, has_children = true},  // 0
		{parent = 0,  has_children = false}, // 1
		{parent = 0,  has_children = true},  // 2
		{parent = 2,  has_children = false}, // 3
		{parent = -1, has_children = false}, // 4
	}
	expanded := [5]bool{true, false, false, false, false}
	sel := -1

	declare :: proc(nodes: []Tree_Node, exp: []bool, sel: ^int, ctx: ^Context) -> (Tree_Result, [dynamic]int) {
		cfg := DEFAULT_TREE
		cfg.width = fixed(240)
		cfg.height = fixed(160)
		tr: Tree_Scope
		vis_nodes := make([dynamic]int, context.temp_allocator)
		res := tree(&tr, nodes, exp, sel, cfg, "tr", ctx)
		for row in res.first ..< res.last {
			append(&vis_nodes, tree_node_index(&tr, row))
			if tree_row(&tr, row) {}
		}
		return res, vis_nodes
	}

	// Frame 1: node 2 collapsed -> visible nodes are [0, 1, 2, 4].
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, v0 := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, len(v0) == 4 && v0[2] == 2 && v0[3] == 4)

	// Click chevron on visible row 2 (node 2) -> 0-frame lag expansion -> [0, 1, 2, 3, 4].
	vp_id := scroll_pane_viewport_id(child_id(child_id("tr", "body", ctx = &ctx), "pane", ctx = &ctx), &ctx)
	row2_id := child_id(vp_id, "row", 2, &ctx)
	tog_b, tog_ok := previous_bounds(child_id(row2_id, "toggle", ctx = &ctx), &ctx)
	testing.expect(test, tog_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {tog_b.x + 8, tog_b.y + 8}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {tog_b.x + 8, tog_b.y + 8}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_tog, v1 := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_tog.toggled_node == 2 && expanded[2] && len(v1) == 5 && v1[3] == 3)

	// Click row 3 (node 3) -> sel == 3; then collapse root node 0 -> sel remains durably 3.
	row3_b, row3_ok := previous_bounds(child_id(vp_id, "row", 3, &ctx), &ctx)
	testing.expect(test, row3_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {row3_b.x + 80, row3_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {row3_b.x + 80, row3_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _ = declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, sel, 3)

	row0_id := child_id(vp_id, "row", 0, &ctx)
	tog0_b, tog0_ok := previous_bounds(child_id(row0_id, "toggle", ctx = &ctx), &ctx)
	testing.expect(test, tog0_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {tog0_b.x + 8, tog0_b.y + 8}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {tog0_b.x + 8, tog0_b.y + 8}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_col, v2 := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_col.toggled_node == 0 && !expanded[0] && len(v2) == 2 && sel == 3)

	// Keyboard: focus node 0 -> Right expands -> Right enters child 1 -> Left jumps to 0 -> Left collapses 0.
	sel = 0
	set_focus("tr", ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Right})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rk1, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rk1.toggled_node == 0 && expanded[0] && sel == 0)

	input_push(&state.interaction, {kind = .Key_Down, key = .Right})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rk2, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rk2.changed && sel == 1)

	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rk3, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rk3.changed && sel == 0)

	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rk4, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rk4.toggled_node == 0 && !expanded[0] && sel == 0)

	// Double-click collapsed branch node 0 (on row body away from toggle) -> expands with 0-frame lag.
	row0_body_b, row0_body_ok := previous_bounds(child_id(vp_id, "row", 0, &ctx), &ctx)
	testing.expect(test, row0_body_ok)
	row0_pos := [2]f32{row0_body_b.x + 80, row0_body_b.y + 10}
	input_push(&state.interaction, {kind = .Pointer_Down, position = row0_pos, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = row0_pos, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rd0_c1, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rd0_c1.toggled_node == -1 && !expanded[0])

	input_push(&state.interaction, {kind = .Pointer_Down, position = row0_pos, click_count = 2})
	input_push(&state.interaction, {kind = .Pointer_Up, position = row0_pos, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rd0_c2, vd_exp := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rd0_c2.toggled_node == 0 && expanded[0] && len(vd_exp) == 5)

	// Double-click expanded branch node 0 -> collapses with 0-frame lag.
	input_push(&state.interaction, {kind = .Pointer_Down, position = row0_pos, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = row0_pos, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rd0_c3, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rd0_c3.toggled_node == -1 && expanded[0])

	input_push(&state.interaction, {kind = .Pointer_Down, position = row0_pos, click_count = 2})
	input_push(&state.interaction, {kind = .Pointer_Up, position = row0_pos, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rd0_c4, vd_col := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rd0_c4.toggled_node == 0 && !expanded[0] && len(vd_col) == 2)

	// Double-click leaf node 4 (visible row 1 when node 0 is collapsed) -> activates without toggling.
	leaf_b, leaf_ok := previous_bounds(child_id(vp_id, "row", 1, &ctx), &ctx)
	testing.expect(test, leaf_ok)
	leaf_pos := [2]f32{leaf_b.x + 80, leaf_b.y + 10}
	input_push(&state.interaction, {kind = .Pointer_Down, position = leaf_pos, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = leaf_pos, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rl1, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rl1.toggled_node == -1 && !rl1.activated)

	input_push(&state.interaction, {kind = .Pointer_Down, position = leaf_pos, click_count = 2})
	input_push(&state.interaction, {kind = .Pointer_Up, position = leaf_pos, click_count = 2})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	rl2, _ := declare(nodes[:], expanded[:], &sel, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rl2.toggled_node == -1 && rl2.activated)
	free_all(context.temp_allocator)
}

@(test)
dnd_internal_deadzone_hover_drop_order_independence_and_escape_cancel :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	PAYLOAD_KIND :: u32(7)
	drop_first := false
	modal_open := false
	dropped_copy: string

	declare :: proc(drop_first: bool, modal_open: bool, ctx: ^Context) -> (Drag_Source_Result, Drop_Target_Result) {
		drag_res: Drag_Source_Result
		drop_res: Drop_Target_Result
		src_cfg :: proc() -> Box_Config {
			return {width = fixed(100), height = fixed(60), floating = {anchor = .Viewport, offset = {0, 0}}}
		}
		dst_cfg :: proc() -> Box_Config {
			return {width = fixed(100), height = fixed(60), floating = {anchor = .Viewport, offset = {110, 0}}}
		}
		if drop_first {
			if open_box(dst_cfg(), "dst", ctx) {
				drop_res = drop_target(PAYLOAD_KIND, {}, ctx)
				close_box(ctx)
			}
			if open_box(src_cfg(), "src", ctx) {
				_ = interact({}, {}, ctx)
				drag_res = drag_source(PAYLOAD_KIND, transmute([]u8)string("item-7"), {}, ctx)
				close_box(ctx)
			}
		} else {
			if open_box(src_cfg(), "src", ctx) {
				_ = interact({}, {}, ctx)
				drag_res = drag_source(PAYLOAD_KIND, transmute([]u8)string("item-7"), {}, ctx)
				close_box(ctx)
			}
			if open_box(dst_cfg(), "dst", ctx) {
				drop_res = drop_target(PAYLOAD_KIND, {}, ctx)
				close_box(ctx)
			}
		}
		if modal_open {
			if open_box({width = grow(), height = grow(), floating = {anchor = .Viewport, z_index = 100}, pointer_blocker = true}, "blocker", ctx) {
				close_box(ctx)
			}
		}
		return drag_res, drop_res
	}

	// Layout side-by-side wrapper cleanly in test frame:
	run_frame :: proc(drop_first, modal_open: bool, ctx: ^Context, out_drag: ^Drag_Source_Result, out_drop: ^Drop_Target_Result) -> bool {
		if !begin_frame(ctx) {return false}
		if open_box({width = grow(), height = grow(), layout_direction = .LeftToRight}, "wrap", ctx) {
			out_drag^, out_drop^ = declare(drop_first, modal_open, ctx)
			close_box(ctx)
		}
		return end_frame(ctx)
	}

	dr: Drag_Source_Result
	dp: Drop_Target_Result
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))

	// Move 3px (< DRAG_START_DISTANCE 5px) -> must NOT start dragging.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {23, 20}})
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	active0, _, _ := is_dragging(ctx = &ctx)
	testing.expect(test, !dr.dragging && !active0)

	// Move >= 5px into "dst" (declared BEFORE "src" on next frames -> order-independent!)
	input_push(&state.interaction, {kind = .Pointer_Move, position = {140, 25}})
	testing.expect(test, run_frame(true, false, &ctx, &dr, &dp))
	active1, pos1, kind1 := is_dragging(PAYLOAD_KIND, &ctx)
	testing.expect(test, dr.dragging && active1 && kind1 == PAYLOAD_KIND && pos1.x == 140)

	// Hovered over "dst" even though "dst" is declared BEFORE "src".
	testing.expect(test, run_frame(true, false, &ctx, &dr, &dp))
	testing.expect(test, dp.hovered && !dp.dropped)

	// Pointer_Up over "dst" delivers payload exactly once, then idle frame clears dropped.
	input_push(&state.interaction, {kind = .Pointer_Up, position = {140, 25}, click_count = 1})
	testing.expect(test, run_frame(true, false, &ctx, &dr, &dp))
	if dp.dropped {dropped_copy = string(dp.payload)}
	testing.expect(test, dp.dropped && dropped_copy == "item-7")

	testing.expect(test, run_frame(true, false, &ctx, &dr, &dp))
	testing.expect(test, !dp.dropped && !dp.hovered)

	// Start another drag then cancel with Escape (must not deliver drop).
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {140, 25}})
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	testing.expect(test, dr.dragging)

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {140, 25}, click_count = 1})
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	active_esc, _, _ := is_dragging(ctx = &ctx)
	testing.expect(test, !active_esc && !dp.dropped)

	// Modal pointer_blocker over drop target blocks hovering/dropping behind it.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {140, 25}})
	testing.expect(test, run_frame(false, true, &ctx, &dr, &dp))
	testing.expect(test, run_frame(false, true, &ctx, &dr, &dp))
	testing.expect(test, !dp.hovered)
	input_push(&state.interaction, {kind = .Pointer_Up, position = {140, 25}, click_count = 1})
	testing.expect(test, run_frame(false, true, &ctx, &dr, &dp))
	testing.expect(test, !dp.dropped && !dp.hovered)
}

@(test)
dnd_external_drop_poll_and_ondemand_wake :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	_, idle := get_frame_deadline(state)
	testing.expect(test, !idle)

	input_push_external_drop(&state.interaction, .Begin, {10, 20})
	input_push_external_drop(&state.interaction, .File, {15, 25}, "/tmp/photo.png")
	input_push_external_drop(&state.interaction, .Text, {15, 25}, "hello")
	input_push_external_drop(&state.interaction, .Complete, {15, 25})
	_, wake := get_frame_deadline(state)
	testing.expect(test, wake)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	ev0, ok0 := poll_external_drop(&ctx)
	ev1, ok1 := poll_external_drop(&ctx)
	ev2, ok2 := poll_external_drop(&ctx)
	ev3, ok3 := poll_external_drop(&ctx)
	_, ok4 := poll_external_drop(&ctx)
	testing.expect(test, ok0 && ev0.kind == .Begin)
	testing.expect(test, ok1 && ev1.kind == .File && ev1.data == "/tmp/photo.png" && ev1.position == {15, 25})
	testing.expect(test, ok2 && ev2.kind == .Text && ev2.data == "hello")
	testing.expect(test, ok3 && ev3.kind == .Complete)
	testing.expect(test, !ok4)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Cleared after frame publish.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, ok_next := poll_external_drop(&ctx)
	testing.expect(test, !ok_next)
	if !testing.expect(test, end_frame(&ctx)) {return}
}

@(test)
search_and_number_inputs_clear_parse_step_and_revert :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	sbuf: [dynamic]u8
	sbuf.allocator = context.allocator
	defer delete(sbuf)

	num_val := f64(10)
	num_state: Number_Input_State
	num_state.draft.allocator = context.allocator
	defer delete(num_state.draft)

	ncfg := DEFAULT_NUMBER_INPUT
	ncfg.min_value = 0
	ncfg.max_value = 20
	ncfg.step = 2

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	_ = number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, string(num_state.draft[:]), "10")

	// Type in search_input then click clear button -> clears in 0 frames.
	set_focus(child_id("srch", "input", ctx = &ctx), ctx = &ctx)
	input_push_text(&state.interaction, "query")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	sr1 := search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	_ = number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, sr1.changed && string(sbuf[:]) == "query")

	clr_b, clr_ok := previous_bounds(child_id("srch", "clear", ctx = &ctx), &ctx)
	testing.expect(test, clr_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {clr_b.x + 6, clr_b.y + 6}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {clr_b.x + 6, clr_b.y + 6}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	sr2 := search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	_ = number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, sr2.cleared && sr2.changed && len(sbuf) == 0)

	// Number input: Escape/Up step -> 12, then invalid draft keeps committed value, Escape reverts.
	num_input_id := child_id("num", "input", ctx = &ctx)
	set_focus(num_input_id, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	nr1 := number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, nr1.changed && !nr1.invalid && num_val == 12 && string(num_state.draft[:]) == "12")

	input_push(&state.interaction, {kind = .Key_Down, key = .A, modifiers = {PRIMARY_MODIFIER}})
	input_push_text(&state.interaction, "999")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	nr2 := number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, nr2.invalid && !nr2.changed && num_val == 12)

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	nr3 := number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !nr3.invalid && string(num_state.draft[:]) == "12")

	// Hovering stepper arrows must not change outer border color and steppers stay inside the 1px border.
	set_focus(child_id("srch", "input", ctx = &ctx), ctx = &ctx)
	num_id := resolve_element_id(state, "num")
	num_b, num_ok := previous_bounds("num", &ctx)
	steppers_id := child_id("num", "steppers", ctx = &ctx)
	up_b, up_ok := previous_bounds(child_id(steppers_id, "step_up", ctx = &ctx), &ctx)
	dn_b, dn_ok := previous_bounds(child_id(steppers_id, "step_down", ctx = &ctx), &ctx)
	testing.expect(test, num_ok && up_ok && dn_ok)
	testing.expect(test, up_b.y >= num_b.y + 1 && up_b.x + up_b.width <= num_b.x + num_b.width - 1 && dn_b.y + dn_b.height <= num_b.y + num_b.height - 1)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {up_b.x + up_b.width * 0.5, up_b.y + up_b.height * 0.5}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = search_input(&sbuf, DEFAULT_SEARCH_INPUT, "srch", &ctx)
	_ = number_input(&num_val, &num_state, ncfg, "num", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	num_elem := completed_element(&state.layout, num_id.id)
	testing.expect(test, num_elem != nil && len(num_elem.borders) == 1)
	if num_elem != nil && len(num_elem.borders) == 1 {
		bcol, is_rgba := num_elem.borders[0].color.(RGBA)
		testing.expect(test, is_rgba && bcol == get_palette(&ctx).color_border)
	}
}

@(test)
splitter_anchored_overshoot_safe_drag_and_keyboard :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	split_w := f32(100)
	declare :: proc(w: ^f32, ctx: ^Context) -> bool {
		if !open_box({width = grow(), height = grow(), layout_direction = .LeftToRight}, "row", ctx) {return false}
		defer close_box(ctx)
		{box({width = fixed(w^), height = grow()}, "left", ctx)}
		changed := splitter(w, .Horizontal, 50, 200, DEFAULT_SPLITTER, "spl", ctx)
		{box({width = grow(), height = grow()}, "right", ctx)}
		return changed
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Grab off-center at x=104 (right edge of 6px splitter 100..106) -> zero jump; drag to +300 (overshoot cap 200),
	// drag back left to 250 (still past cap!) -> must remain 200 until crossing back <= 204!
	input_push(&state.interaction, {kind = .Pointer_Down, position = {104, 40}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c0 := declare(&split_w, &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Resize_Horizontal)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !c0 && split_w == 100)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {304, 40}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c1 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c1 && split_w == 200)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {240, 40}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c2 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !c2 && split_w == 200)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {184, 40}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {184, 40}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c3 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c3 && split_w == 180)

	// Keyboard Left step (-16).
	set_focus(child_id("row", "spl", ctx = &ctx), ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c4 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c4 && split_w == 164)
}

@(test)
dropdown_and_context_menu_open_select_escape_and_clamp :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(280, 260, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	opts := [3]string{"Alpha", "Beta", "Gamma"}
	dd_sel := 0
	menu_items := [4]Menu_Item{
		{label = "Copy", shortcut = "Ctrl+C"},
		{separator = true},
		{label = "Blocked", disabled = true},
		{label = "Delete"},
	}

	d_proc :: proc(dd_sel: ^int, opts: []string, mitems: []Menu_Item, ctx: ^Context) -> (bool, int, bool) {
		if !open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 12}, "col", ctx) {
			return false, -1, false
		}
		defer close_box(ctx)
		dd_changed := dropdown(dd_sel, opts, DEFAULT_DROPDOWN, "dd", ctx)
		if open_box({width = fixed(260), height = fixed(40)}, "target", ctx) {
			_ = interact({}, {}, ctx)
			close_box(ctx)
		}
		mi, mc := context_menu("target", mitems, DEFAULT_CONTEXT_MENU, ctx = ctx)
		return dd_changed, mi, mc
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	dd_id := child_id("col", "dd", ctx = &ctx)
	dd_eid := resolve_element_id(state, dd_id)
	pop_panel_id := Element_ID{scoped_hash(dd_eid.id, .Box, {index = 0})}
	trig_b, trig_ok := previous_bounds(child_id(dd_id, "trigger", ctx = &ctx), &ctx)
	testing.expect(test, trig_ok)

	// 1. Click dropdown trigger -> opens popup -> Escape dismisses without changing selection.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {trig_b.x + 20, trig_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {trig_b.x + 20, trig_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	_, pop_ok0 := previous_bounds(pop_panel_id, &ctx)
	testing.expect(test, pop_ok0)

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, pop_ok_esc := previous_bounds(pop_panel_id, &ctx)
	testing.expect(test, !pop_ok_esc && dd_sel == 0)

	// 2. Re-open dropdown via trigger click -> click option 2 ("Gamma") -> selects 2 and closes popup.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {trig_b.x + 20, trig_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {trig_b.x + 20, trig_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	vp_id := scroll_pane_viewport_id(child_id(child_id(pop_panel_id, "list", ctx = &ctx), "pane", ctx = &ctx), &ctx)
	opt2_b, opt2_ok := previous_bounds(child_id(vp_id, "row", 2, &ctx), &ctx)
	testing.expect(test, opt2_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {opt2_b.x + 20, opt2_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {opt2_b.x + 20, opt2_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	ddc, _, _ := d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, ddc && dd_sel == 2)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, pop_ok_closed := previous_bounds(pop_panel_id, &ctx)
	testing.expect(test, !pop_ok_closed)

	// 3. Right-press target near right edge opens context_menu immediately on press (clamped to viewport).
	tgt_id := child_id("col", "target", ctx = &ctx)
	tgt_eid := resolve_element_id(state, tgt_id)
	tgt_b, tgt_ok := previous_bounds(tgt_id, &ctx)
	testing.expect(test, tgt_ok)
	input_push(&state.interaction, {kind = .Pointer_Move, position = {tgt_b.x + 220, tgt_b.y + 20}})
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Right, position = {tgt_b.x + 220, tgt_b.y + 20}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	panel_id := child_id("col", "__menu_panel", tgt_eid.id, &ctx)
	panel_b, panel_ok := previous_bounds(panel_id, &ctx)
	testing.expect(test, panel_ok && panel_b.x + panel_b.width <= 280 && panel_b.y + panel_b.height <= 260 && panel_b.x < 220)
	input_push(&state.interaction, {kind = .Pointer_Up, button = .Right, position = {tgt_b.x + 220, tgt_b.y + 20}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// 4. Disabled item 2 is ignored and menu stays open.
	items_vp := scroll_pane_viewport_id(child_id(panel_id, "items", ctx = &ctx), &ctx)
	dis_b, dis_ok := previous_bounds(child_id(items_vp, "item", 2, &ctx), &ctx)
	testing.expect(test, dis_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {dis_b.x + 20, dis_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {dis_b.x + 20, dis_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, mc_dis := d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, panel_still_open := previous_bounds(panel_id, &ctx)
	testing.expect(test, !mc_dis && panel_still_open)

	// 5. Enabled item 3 clicks and dismisses menu.
	del_b, del_ok := previous_bounds(child_id(items_vp, "item", 3, &ctx), &ctx)
	testing.expect(test, del_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {del_b.x + 20, del_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {del_b.x + 20, del_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, mi, mc := d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, mc && mi == 3)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, panel_closed := previous_bounds(panel_id, &ctx)
	testing.expect(test, !panel_closed)

	// 6. Re-open context menu via right-click -> Escape dismisses it.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {tgt_b.x + 100, tgt_b.y + 20}})
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Right, position = {tgt_b.x + 100, tgt_b.y + 20}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, button = .Right, position = {tgt_b.x + 100, tgt_b.y + 20}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, panel_reopened := previous_bounds(panel_id, &ctx)
	testing.expect(test, panel_reopened)

	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = d_proc(&dd_sel, opts[:], menu_items[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	_, panel_esc_closed := previous_bounds(panel_id, &ctx)
	testing.expect(test, !panel_esc_closed)
}

@(test)
custom_button_and_searchable_picker_keep_one_focus_target :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	open := false
	query: [dynamic]u8
	query.allocator = context.allocator
	defer delete(query)

	frame :: proc(open: ^bool, query: ^[dynamic]u8, ctx: ^Context) -> (int, bool) {
		if !begin_frame(ctx) {return -1, false}
		{
			config := DEFAULT_BUTTON
			config.layout_direction = .LeftToRight
			config.child_gap = 5
			trigger := button_content(config, "trigger", ctx)
			if trigger.response.activated {open^ = true}
			if trigger.opened {
				{box({width = fixed(20), height = fixed(16)}, "icon", ctx)}
				{box({width = fixed(40), height = fixed(16)}, "label", ctx)}
			}
		}
		options := [?]Picker_Option{
			{key = 10, label = "Alpha", detail = "Team"},
			{key = 20, label = "Blocked", detail = "Team", disabled = true},
			{key = 30, label = "Gamma", detail = "Team"},
		}
		config := DEFAULT_PICKER
		config.popup.width = fixed(180)
		chosen := searchable_picker(open, query, "trigger", options[:], config = config, id = "picker", ctx = ctx)
		return chosen, end_frame(ctx)
	}
	_, ok := frame(&open, &query, &ctx)
	if !testing.expect(test, ok) {return}
	bounds, found := previous_bounds("trigger", &ctx)
	if !testing.expect(test, found && bounds.width == 20 + 40 + 5 + 26) {return}
	point := [2]f32{bounds.x + 20, bounds.y + 12}
	input_push(&state.interaction, {kind = .Pointer_Down, position = point})
	input_push(&state.interaction, {kind = .Pointer_Up, position = point})
	_, ok = frame(&open, &query, &ctx)
	if !testing.expect(test, ok && open && get_focus(&ctx) != get_element_id("trigger", &ctx)) {return}

	input_push_text(&state.interaction, " TEAM ")
	input_push_text_edit(&state.interaction, "preedit", 0, 0)
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	chosen: int
	chosen, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && open && chosen == -1 && string(query[:]) == " TEAM ")
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	_, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && open && !state.text_edit.composition.active)

	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	_, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && open)
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	chosen, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && !open && chosen == 2)
	_, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && get_focus(&ctx) == get_element_id("trigger", &ctx))

	input_push(&state.interaction, {kind = .Pointer_Down, position = point})
	input_push(&state.interaction, {kind = .Pointer_Up, position = point})
	_, ok = frame(&open, &query, &ctx)
	if !testing.expect(test, ok && open && len(query) == 0) {return}
	panel := Element_ID{scoped_hash(0, .Box, {index = 0})}
	viewport := scroll_pane_viewport_id(child_id(panel, "results", ctx = &ctx), &ctx)
	option, option_found := previous_bounds(child_id(viewport, "option", 10, &ctx), &ctx)
	if !testing.expect(test, option_found && option.height == DEFAULT_PICKER.row_height) {return}
	next_option, next_found := previous_bounds(child_id(viewport, "option", 20, &ctx), &ctx)
	testing.expect(test, next_found && next_option.y == option.y + option.height)
	point = {option.x + 16, option.y + 12}
	input_push(&state.interaction, {kind = .Pointer_Down, position = point})
	input_push(&state.interaction, {kind = .Pointer_Up, position = point})
	chosen, ok = frame(&open, &query, &ctx)
	testing.expect(test, ok && !open && chosen == 0)
}

@(test)
tabs_radio_group_disclosure_and_progress_primitives :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 220, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	tab_idx := 0
	radio_idx := 0
	disc_open := false
	tab_labels := [3]string{"One", "Two", "Three"}
	rad_labels := [3]string{"Low", "Med", "High"}

	declare :: proc(t, r: ^int, d: ^bool, tlabs, rlabs: []string, ctx: ^Context) -> (bool, bool, bool) {
		if !open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 6}, "root", ctx) {
			return false, false, false
		}
		defer close_box(ctx)
		tc := tabs(t, tlabs, DEFAULT_TABS, "tbs", ctx)
		rc := radio_group(r, rlabs, DEFAULT_RADIO_GROUP, "rad", ctx)
		dc := disclosure("Details", d, DEFAULT_DISCLOSURE, "dsc", ctx)
		progress(0.5, DEFAULT_PROGRESS, "prg", ctx)
		progress_circle(0.75, DEFAULT_PROGRESS_CIRCLE, "pcr", ctx)
		return tc, rc, dc
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, _ = declare(&tab_idx, &radio_idx, &disc_open, tab_labels[:], rad_labels[:], &ctx)
	if !testing.expect(test, prepaint(state)) {return}
	testing.expect(test, build_paint_frame(&state.layout.building, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	arc_count := 0
	for cmd in state.paint_frame.commands {
		if _, is_arc := cmd.data.(Paint_Arc); is_arc {arc_count += 1}
	}
	testing.expect(test, arc_count >= 5) // 3 radio rings + 2 progress circle arcs
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Keyboard Right on tabs, Down on radio_group, click on disclosure.
	set_focus(child_id("root", "tbs", ctx = &ctx), ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Right})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	tc1, _, _ := declare(&tab_idx, &radio_idx, &disc_open, tab_labels[:], rad_labels[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, tc1 && tab_idx == 1)

	set_focus(child_id("root", "rad", ctx = &ctx), ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, rc1, _ := declare(&tab_idx, &radio_idx, &disc_open, tab_labels[:], rad_labels[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, rc1 && radio_idx == 1)

	dsc_b, dsc_ok := previous_bounds(child_id("root", "dsc", ctx = &ctx), &ctx)
	testing.expect(test, dsc_ok)
	input_push(&state.interaction, {kind = .Pointer_Down, position = {dsc_b.x + 12, dsc_b.y + 8}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {dsc_b.x + 12, dsc_b.y + 8}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _, do1 := declare(&tab_idx, &radio_idx, &disc_open, tab_labels[:], rad_labels[:], &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, do1 && disc_open)
}

@(test)
virtual_list_scrollbar_click_and_fast_drag_no_blank_frames :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	COUNT :: 10_000
	sel := -1

	declare :: proc(sel: ^int, ctx: ^Context) -> Virtual_List_Result {
		cfg := DEFAULT_VIRTUAL_LIST
		cfg.width = fixed(300)
		cfg.height = fixed(200)
		cfg.row_height = 26
		scope: Virtual_List_Scope
		res := virtual_list(&scope, COUNT, sel, cfg, "vlist", ctx)
		for r in res.first ..< res.last {
			ink: RGBA
			if list_row(&scope, r, &ink) {
				text("Row", {font_size = 12, color = ink}, ctx)
			}
		}
		return res
	}

	has_visible_row_in_vp :: proc(res: Virtual_List_Result, vp_id: Element_ID, vp_b: Bounds, ctx: ^Context) -> bool {
		for r in res.first ..< res.last {
			rb, rok := previous_bounds(child_id(vp_id, "row", u64(r), ctx), ctx)
			if rok && rb.y + rb.height > vp_b.y && rb.y < vp_b.y + vp_b.height {
				return true
			}
		}
		return false
	}

	for _ in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		_ = declare(&sel, &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}

	pane_id := child_id("vlist", "pane", ctx = &ctx)
	vp_id := scroll_pane_viewport_id(pane_id, &ctx)
	vbar_id := child_id(child_id(pane_id, "row", ctx = &ctx), "vbar", ctx = &ctx)
	vp_b, vp_ok := previous_bounds(vp_id, &ctx)
	vbar_b, vbar_ok := previous_bounds(vbar_id, &ctx)
	testing.expect(test, vp_ok && vbar_ok)

	// Frame 2: click midpoint of 10k scrollbar -> visible range jumps immediately with rows inside viewport.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {vbar_b.x + vbar_b.width * 0.5, vbar_b.y + vbar_b.height * 0.5}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	res2 := declare(&sel, &ctx)
	info2 := get_scroll_info(vp_id, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, res2.first > 4000 && info2.offset.y > 100_000)
	testing.expect(test, has_visible_row_in_vp(res2, vp_id, vp_b, &ctx))

	// Frame 3: fast drag to 90% down scrollbar -> visible range updates on the same frame without blanking out.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {vbar_b.x + vbar_b.width * 0.5, vbar_b.y + vbar_b.height * 0.9}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	res3 := declare(&sel, &ctx)
	info3 := get_scroll_info(vp_id, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, res3.first > 8000 && info3.offset.y > 200_000)
	testing.expect(test, has_visible_row_in_vp(res3, vp_id, vp_b, &ctx))
	free_all(context.temp_allocator)
}

@(test)
paint_culls_offscreen_elements_shapes_text_and_empty_clip_subtrees :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(200, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_err == .None) {return}
	state := get_context_state(&ctx)

	shadow_out := [?]Shadow{{color = RGBA{0, 0, 0, 0.8}, blur = 10, spread = 2}}
	vis_border := [?]Border{{width = insets(1), color = RGBA{1, 1, 1, 1}}}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = fixed(120), height = fixed(80), layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "clip_root", &ctx) {
		if open_box({width = fixed(100), height = fixed(40), color = RGBA{0.1, 0.2, 0.3, 1}, border = vis_border[:]}, "visible", &ctx) {
			text("Hi", {font = font, font_size = 12, color = RGBA{1, 1, 1, 1}}, &ctx)
			draw_line({0, 0}, {1, 1}, RGBA{1, 0, 0, 1}, 1, false, .Normalized, &ctx)
			draw_arc({0.5, 0.5}, 0.25, 0, 3.14, RGBA{0, 1, 0, 1}, 1, .Normalized, &ctx)
			close_box(&ctx)
		}
		if open_box({width = fixed(10), height = fixed(46)}, "sp1", &ctx) {close_box(&ctx)}
		// y = 86..116: box fill + border are below y=80 (culled), but blur=10, spread=2 shadow reaches y<80 (preserved).
		if open_box({width = fixed(80), height = fixed(30), color = RGBA{0.9, 0.1, 0.1, 1}, border = vis_border[:], shadow = shadow_out[:]}, "shadow_reacher", &ctx) {
			close_box(&ctx)
		}
		if open_box({width = fixed(10), height = fixed(84)}, "sp2", &ctx) {close_box(&ctx)}
		// y = 200..240: completely offscreen element with gradient, shapes, and text -> 0 emitted commands & 0 gradient/polyline allocs.
		if open_box({width = fixed(100), height = fixed(40), color = linear_gradient(RGBA{1, 0, 0, 1}, RGBA{0, 0, 1, 1}, 0), border = vis_border[:]}, "offscreen", &ctx) {
			text("Offscreen", {font = font, font_size = 12, color = RGBA{1, 1, 1, 1}}, &ctx)
			poly := [?][2]f32{{0.1, 0.1}, {0.5, 0.9}, {0.9, 0.2}}
			draw_polyline(poly[:], RGBA{1, 1, 0, 1}, 2, .Normalized, &ctx)
			draw_triangle({0.1, 0.1}, {0.9, 0.1}, {0.5, 0.9}, RGBA{0, 1, 1, 1}, 0, 0, .Normalized, &ctx)
			draw_line({0, 0}, {1, 1}, RGBA{1, 0, 0, 1}, 1, false, .Normalized, &ctx)
			draw_arc({0.5, 0.5}, 0.25, 0, 3.14, RGBA{0, 1, 0, 1}, 1, .Normalized, &ctx)
			close_box(&ctx)
		}
		// y = 240..280: nested clipped box whose resolved clip rect is empty -> whole 20-child subtree skipped cleanly.
		if open_box({width = fixed(100), height = fixed(40), clip = {horizontal = true, vertical = true}}, "off_sub", &ctx) {
			for i in 0 ..< 20 {
				if open_box({width = fixed(20), height = fixed(20), color = RGBA{0.5, 0.5, 0.5, 1}}, Element_Key{name = "k", index = u64(i)}, &ctx) {
					close_box(&ctx)
				}
			}
			close_box(&ctx)
		}
		close_box(&ctx)
	}
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect_value(test, len(state.paint_frame.gradients), 0)
	testing.expect_value(test, len(state.paint_frame.polyline_points), 0)

	rect_count, border_count, text_count, line_count, arc_count, tri_count, poly_count, shadow_count := 0, 0, 0, 0, 0, 0, 0, 0
	for cmd in state.paint_frame.commands {
		switch _ in cmd.data {
		case Paint_Rect:     rect_count += 1
		case Paint_Border:   border_count += 1
		case Paint_Text:     text_count += 1
		case Paint_Line:     line_count += 1
		case Paint_Arc:      arc_count += 1
		case Paint_Triangle: tri_count += 1
		case Paint_Polyline: poly_count += 1
		case Paint_Shadow:   shadow_count += 1
		case Paint_Image:
		}
	}
	testing.expect_value(test, rect_count, 1)
	testing.expect_value(test, border_count, 1)
	testing.expect_value(test, text_count, 1)
	testing.expect_value(test, line_count, 1)
	testing.expect_value(test, arc_count, 1)
	testing.expect_value(test, tri_count, 0)
	testing.expect_value(test, poly_count, 0)
	testing.expect_value(test, shadow_count, 1)
}

@(test)
dpi_and_viewport_transitions_reflow_and_update_paint_density :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(160, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_err == .None) {return}
	state := get_context_state(&ctx)

	declare :: proc(font: Font, ctx: ^Context) -> bool {
		if !open_box({width = grow(), layout_direction = .TopToBottom, child_gap = 4}, "root", ctx) {return false}
		defer close_box(ctx)
		text("Scale Probe", {font = font, font_size = 16}, ctx)
		return button("OK", {width = fixed(60), height = fixed(28)}, "ok", ctx)
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, get_pixel_density(&ctx), f32(1))
	testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	px1 := u16(0)
	for cmd in state.paint_frame.commands {
		if pt, ok := cmd.data.(Paint_Text); ok && len(pt.run.glyphs) > 0 {
			px1 = pt.run.glyphs[0].key.pixel_size
			break
		}
	}
	testing.expect_value(test, px1, u16(16))
	ok_b, ok_found := previous_bounds(child_id("root", "ok", ctx = &ctx), &ctx)
	testing.expect(test, ok_found)

	testing.expect(test, set_headless_pixel_density(2.0, &ctx))
	testing.expect(test, set_headless_viewport({240, 140}, &ctx))

	// Pointer clicks are suspended on the stale DPI/viewport transition frame.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {ok_b.x + 10, ok_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {ok_b.x + 10, ok_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	clicked_stale := declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !clicked_stale)

	// Next frame operates at 2.0x density & new viewport cleanly.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {ok_b.x + 10, ok_b.y + 10}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {ok_b.x + 10, ok_b.y + 10}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	clicked_fresh := declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, clicked_fresh)
	testing.expect_value(test, get_pixel_density(&ctx), f32(2))
	testing.expect_value(test, get_viewport_size(&ctx), [2]f32{240, 140})

	testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect_value(test, state.paint_frame.pixel_density, f32(2))
	px2 := u16(0)
	for cmd in state.paint_frame.commands {
		if pt, ok := cmd.data.(Paint_Text); ok && len(pt.run.glyphs) > 0 {
			px2 = pt.run.glyphs[0].key.pixel_size
			break
		}
	}
	testing.expect_value(test, px2, u16(32))
}

@(test)
multi_context_isolation_and_independent_lifecycle :: proc(test: ^testing.T) {
	ctx_a, ctx_b: Context
	if !testing.expect(test, init_headless(200, 120, ctx = &ctx_a) == .None) {return}
	if !testing.expect(test, init_headless(320, 180, ctx = &ctx_b) == .None) {
		deinit(&ctx_a)
		return
	}
	defer deinit(&ctx_b)
	testing.expect(test, set_headless_pixel_density(2.0, &ctx_b))

	Tag_State :: struct {
		val: int,
	}

	build_scene :: proc(btn_name, vp_name: string, init_tag: int, ctx: ^Context) -> (btn_clicked: bool, tag_val: int, tag_created: bool) {
		if open_box({width = fixed(120), height = fixed(80), layout_direction = .TopToBottom, scroll = {vertical = true}}, vp_name, ctx) {
			st, cr := element_state(Tag_State, {}, ctx)
			if cr && st != nil {st.val = init_tag}
			if st != nil {tag_val = st.val}
			tag_created = cr
			btn_clicked = button("Click", {width = fixed(80), height = fixed(30)}, btn_name, ctx)
			if open_box({width = fixed(40), height = fixed(200)}, "tall", ctx) {close_box(ctx)}
			close_box(ctx)
		}
		return
	}

	if !testing.expect(test, begin_frame(&ctx_a)) {deinit(&ctx_a); return}
	_, va1, ca1 := build_scene("btn_a", "vp_a", 10, &ctx_a)
	if !testing.expect(test, end_frame(&ctx_a)) {deinit(&ctx_a); return}
	testing.expect(test, ca1 && va1 == 10)
	set_focus(child_id("vp_a", "btn_a", ctx = &ctx_a), ctx = &ctx_a)

	if !testing.expect(test, begin_frame(&ctx_b)) {deinit(&ctx_a); return}
	_, vb1, cb1 := build_scene("btn_b", "vp_b", 99, &ctx_b)
	if !testing.expect(test, end_frame(&ctx_b)) {deinit(&ctx_a); return}
	testing.expect(test, cb1 && vb1 == 99)
	set_focus(child_id("vp_b", "btn_b", ctx = &ctx_b), ctx = &ctx_b)
	set_scroll_offset({0, 75}, "vp_b", &ctx_b)

	// Destroy ctx_a completely; ctx_b state, viewport, density, focus, scroll, and button remain intact.
	deinit(&ctx_a)
	testing.expect(test, ctx_a.internal == nil)

	state_b := get_context_state(&ctx_b)
	btn_b_b, btn_b_ok := previous_bounds(child_id("vp_b", "btn_b", ctx = &ctx_b), &ctx_b)
	testing.expect(test, btn_b_ok)
	input_push(&state_b.interaction, {kind = .Pointer_Down, position = {btn_b_b.x + 10, btn_b_b.y + 10}, click_count = 1})
	input_push(&state_b.interaction, {kind = .Pointer_Up, position = {btn_b_b.x + 10, btn_b_b.y + 10}, click_count = 1})

	if !testing.expect(test, begin_frame(&ctx_b)) {return}
	clicked_b, vb2, cb2 := build_scene("btn_b", "vp_b", 99, &ctx_b)
	if !testing.expect(test, end_frame(&ctx_b)) {return}
	testing.expect(test, clicked_b && !cb2 && vb2 == 99)
	testing.expect_value(test, get_viewport_size(&ctx_b), [2]f32{320, 180})
	testing.expect_value(test, get_pixel_density(&ctx_b), f32(2))
	testing.expect_value(test, get_scroll_info("vp_b", &ctx_b).offset.y, f32(75))
}

@(test)
window_hit_region_titlebar_buttons_modals_and_resize_edges :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_err == .None) {return}

	declare :: proc(font: Font, modal_open: bool, ctx: ^Context) {
		if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom}, "root", ctx) {
			if open_box({
				width             = grow(),
				height            = fixed(32),
				padding           = {left = 8, right = 8},
				layout_direction  = .LeftToRight,
				alignment         = {y = .Center},
				child_gap         = 8,
				window_hit_region = .Draggable,
			}, "titlebar", ctx) {
				text("App Title", {font = font, font_size = 13}, ctx)
				_ = button("Close", {width = fixed(48), height = fixed(24)}, "tb_close", ctx)
				close_box(ctx)
			}
			if open_box({
				width             = fixed(6),
				height            = grow(),
				floating          = {anchor = .Viewport, target_alignment = {x = .End}, self_alignment = {x = .End}, z_index = 10},
				window_hit_region = .Resize_Right,
			}, "edge_r", ctx) {close_box(ctx)}
			if open_box({
				width             = fixed(12),
				height            = fixed(12),
				floating          = {anchor = .Viewport, target_alignment = {x = .End, y = .End}, self_alignment = {x = .End, y = .End}, z_index = 11},
				window_hit_region = .Resize_Bottom_Right,
			}, "corner_br", ctx) {close_box(ctx)}
			if modal_open {
				if open_box({width = grow(), height = grow(), floating = {anchor = .Viewport, z_index = 100}, pointer_blocker = true}, "modal_bg", ctx) {
					close_box(ctx)
				}
			}
			close_box(ctx)
		}
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	declare(font, false, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	tb_close_id := child_id(child_id("root", "titlebar", ctx = &ctx), "tb_close", ctx = &ctx)
	close_b, close_ok := previous_bounds(tb_close_id, &ctx)
	testing.expect(test, close_ok && close_b.x > 40)

	testing.expect_value(test, get_window_hit_region({150, 16}, &ctx), Window_Hit_Region.Draggable)
	testing.expect_value(test, get_window_hit_region({16, 16}, &ctx), Window_Hit_Region.Draggable)
	testing.expect_value(test, get_window_hit_region({close_b.x + 12, close_b.y + 12}, &ctx), Window_Hit_Region.Normal)
	testing.expect_value(test, get_window_hit_region({297, 100}, &ctx), Window_Hit_Region.Resize_Right)
	testing.expect_value(test, get_window_hit_region({295, 195}, &ctx), Window_Hit_Region.Resize_Bottom_Right)
	testing.expect_value(test, get_window_hit_region({100, 100}, &ctx), Window_Hit_Region.Normal)
	testing.expect_value(test, get_window_hit_region({-5, 10}, &ctx), Window_Hit_Region.Normal)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	declare(font, true, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect_value(test, get_window_hit_region({150, 16}, &ctx), Window_Hit_Region.Normal)
	testing.expect_value(test, get_window_hit_region({295, 195}, &ctx), Window_Hit_Region.Normal)
}

@(test)
text_input_ime_composition_preedit_clause_commit_and_cancel :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_err == .None) {return}
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	buf.allocator = context.allocator
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hello world"))

	cfg := DEFAULT_TEXT_INPUT
	cfg.font = font
	cfg.font_size = 14

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	ti_id := get_element_id("ti", &ctx)
	set_focus(ti_id, ctx = &ctx)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	state.text_edit.selection = {6, 11} // Select "world".

	// Preedit with printable ASCII exercises underline geometry against built-in font glyphs without mutating buffer.
	input_push_text_edit(&state.interaction, "niho", 1, 2)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_pre_ascii := text_input(&buf, cfg, "ti", &ctx)
	testing.expect(test, state.platform_output.text_input.active && state.platform_output.text_input.owner == ti_id)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_pre_ascii.composing && !r_pre_ascii.changed)
	testing.expect_value(test, string(buf[:]), "hello world")
	testing.expect_value(test, state.text_edit.composition.clause_start, 1)
	testing.expect_value(test, state.text_edit.composition.clause_end, 3)

	testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	has_pre_underline := false
	has_clause_underline := false
	for cmd in state.paint_frame.commands {
		if _, is_rect := cmd.data.(Paint_Rect); is_rect {
			if cmd.bounds.height == 1 && cmd.bounds.width > 2 {has_pre_underline = true}
			if cmd.bounds.height == 2 && cmd.bounds.width > 2 {has_clause_underline = true}
		}
	}
	testing.expect(test, has_pre_underline && has_clause_underline)

	// Multi-byte UTF-8 preedit converts codepoint offsets to exact byte offsets.
	input_push_text_edit(&state.interaction, "にほんご", 1, 2)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_pre_mb := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_pre_mb.composing && !r_pre_mb.changed)
	testing.expect_value(test, string(buf[:]), "hello world")
	testing.expect_value(test, state.text_edit.composition.clause_start, 3)
	testing.expect_value(test, state.text_edit.composition.clause_end, 9)

	// Empty preedit cancels active composition cleanly; a duplicate empty preedit is a safe no-op.
	input_push_text_edit(&state.interaction, "", 0, 0)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_clr := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r_clr.composing && !r_clr.changed)
	testing.expect_value(test, string(buf[:]), "hello world")

	input_push_text_edit(&state.interaction, "", 0, 0)
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_noop := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r_noop.composing && !r_noop.changed)

	// Re-enter composition and commit via Text_Input -> replaces snapshotted selection in one undo step.
	state.text_edit.selection = {6, 11}
	input_push_text_edit(&state.interaction, "にほん", 0, 3)
	input_push_text(&state.interaction, "日本")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_commit := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r_commit.composing && r_commit.changed)
	testing.expect_value(test, string(buf[:]), "hello 日本")

	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_undo := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, r_undo.changed)
	testing.expect_value(test, string(buf[:]), "hello world")

	// Escape during composition cancels preedit and consumes Escape without modifying text.
	input_push_text_edit(&state.interaction, "かな", 0, 2)
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_esc := text_input(&buf, cfg, "ti", &ctx)
	esc_consumed := state.interaction.input.events[1].consumed
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !r_esc.composing && !r_esc.changed && esc_consumed)
	testing.expect_value(test, string(buf[:]), "hello world")
}

@(test)
selectable_text_selects_and_copies_without_mutating :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_font_data(TEST_FONT_DATA, ctx = &ctx)
	if !testing.expect(test, font_err == .None) {return}
	state := get_context_state(&ctx)

	TEXT :: "Copyable status line"
	declare :: proc(font: Font, ctx: ^Context) -> Text_Input_Result {
		if !open_box({width = grow(), height = grow(), padding = insets(10)}, "root", ctx) {return {}}
		defer close_box(ctx)
		return selectable_text(TEXT, {font = font, font_size = 13}, "sel_txt", ctx)
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	sel_b, sel_ok := previous_bounds(child_id("root", "sel_txt", ctx = &ctx), &ctx)
	testing.expect(test, sel_ok && sel_b.width > 40 && sel_b.height >= 13)

	// Double-click first word -> copy with Ctrl+C -> verify clipboard; Text_Input is ignored cleanly.
	pos := [2]f32{sel_b.x + 8, sel_b.y + 6}
	input_push(&state.interaction, {kind = .Pointer_Down, position = pos, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = pos, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = pos, click_count = 2})
	input_push(&state.interaction, {kind = .Pointer_Up, position = pos, click_count = 2})
	input_push(&state.interaction, {kind = .Key_Down, key = .C, modifiers = {PRIMARY_MODIFIER}})
	input_push_text(&state.interaction, "xyz")
	if !testing.expect(test, begin_frame(&ctx)) {return}
	r_sel := declare(font, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect(test, r_sel.focused && !r_sel.changed && !r_sel.composing)
	clip, clip_ok := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect(test, clip_ok && clip == "Copyable")
	free_all(context.temp_allocator)
}

@(test)
scroll_step_is_per_context :: proc(test: ^testing.T) {
	first, second: Context
	if !testing.expect(test, init_headless(200, 160, ctx = &first) == .None) {return}
	defer deinit(&first)
	if !testing.expect(test, init_headless(200, 160, ctx = &second) == .None) {return}
	defer deinit(&second)

	testing.expect_value(test, get_scroll_step(&first), DEFAULT_SCROLL_STEP)
	testing.expect_value(test, get_scroll_step(&second), DEFAULT_SCROLL_STEP)

	set_scroll_step(24, &first)
	testing.expect_value(test, get_scroll_step(&first), f32(24))
	testing.expect_value(test, get_scroll_step(&second), DEFAULT_SCROLL_STEP)

	declare_scroll :: proc(ctx: ^Context) {
		box({width = fixed(120), height = fixed(60), scroll = {vertical = true}}, "vp", ctx)
		{box({width = fixed(120), height = fixed(200)}, ctx = ctx)}
	}
	for c in ([2]^Context{&first, &second}) {
		if !testing.expect(test, begin_frame(c)) {return}
		declare_scroll(c)
		if !testing.expect(test, end_frame(c)) {return}
	}

	s1, s2 := get_context_state(&first), get_context_state(&second)
	input_push(&s1.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -1}})
	input_push(&s2.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -1}})
	wheel_route_scroll(s1)
	wheel_route_scroll(s2)

	testing.expect_value(test, get_scroll_info("vp", &first).offset.y, f32(24))
	testing.expect_value(test, get_scroll_info("vp", &second).offset.y, DEFAULT_SCROLL_STEP)
}
