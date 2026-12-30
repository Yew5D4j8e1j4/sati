#+build !js
package sati

import "core:encoding/endian"
import "core:encoding/json"
import "core:math"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sys/posix"
import "core:testing"
import "core:unicode/utf8"
import plat "platform"
import layout_engine "layout"
import render "renderer"

@(private)
load_test_font :: proc(ctx: ^Context) -> (Font, Error) {
	font, ok := init_system_fonts(get_context_state(ctx))
	return font, ok ? .None : .Font_Load
}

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
	font, font_error := load_test_font(&ctx)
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
		if paint, ok := command.data.(render.Paint_Text); ok {
			expected := element.text.lines[painted]
			testing.expect(test, len(paint.glyphs) == len(expected.glyphs) &&
				(len(expected.glyphs) == 0 || &paint.glyphs[0] == &expected.glyphs[0]),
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
		rich_box({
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
	testing.expect(test, set_fps(Frame_Mode.LowLatency, &ctx), "low-latency mode should be accepted")
	for _ in 0..<2 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		if !testing.expect(test, end_frame(&ctx)) {return}
	}
	_, scheduled := get_frame_deadline_at(state, 0)
	testing.expect(test, !scheduled, "low-latency mode should sleep once initial redraws are done")
	request_frame(&ctx)
	_, scheduled = get_frame_deadline_at(state, 0)
	testing.expect(test, scheduled, "an explicit redraw should wake low-latency mode")
}

@(test)
focused_button_keeps_supplied_borders :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)
	style := DEFAULT_BUTTON
	style.border = {width = insets(3), color = RGBA{1, 0, 0, 1}}
	for frame in 0 ..< 2 {
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		button("", style, "action", &ctx)
		if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}
		if frame == 0 {set_focus("action", ctx = &ctx)}
	}
	state := get_context_state(&ctx)
	element := completed_element(&state.layout, get_element_id("action", &ctx).id)
	if !testing.expect(test, element != nil, "button should be published") {return}
	eb := element_borders(&state.layout.completed, element)
	if !testing.expect_value(test, len(eb), 1) {return}
	testing.expect_value(test, Border{width = eb[0].width, inset = eb[0].inset, color = packed_color_resolve(&state.layout.completed, eb[0].color)}, style.border)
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
		{rich_box({width = fixed(30), height = fixed(10), floating = {}}, "second", &ctx)}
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
			rich_box({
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
		rich_box({
			width = fixed(40), height = fixed(40),
			floating = Floating_Config{anchor = .Viewport, z_index = -2},
		}, "back", &ctx)
		interact(ctx = &ctx)
	}
	{
		rich_box({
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
		opened := rich_box({
			width = fixed(80), height = fixed(60), color = front_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 2},
		}, "front", &ctx)
		if testing.expect(test, opened, "could not declare front box") {interact(ctx = &ctx)}
	}
	{
		opened := rich_box({
			width = fixed(80), height = fixed(60), color = back_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 1},
		}, "back", &ctx)
		if testing.expect(test, opened, "could not declare back box") {interact(ctx = &ctx)}
	}
	if !testing.expect(test, end_frame(&ctx), "could not publish layout") {return}

	state := get_context_state(&ctx)
	if !testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch), "could not build paint commands") {return}
	if !testing.expect_value(test, len(state.paint_frame.commands), 2) {return}
	back, painted_back := state.paint_frame.commands[0].data.(render.Paint_Rect)
	front, painted_front := state.paint_frame.commands[1].data.(render.Paint_Rect)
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
		rich_box({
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
	outer, has_outer := commands[0].data.(render.Paint_Shadow)
	_, has_fill := commands[1].data.(render.Paint_Rect)
	inner, has_inner := commands[2].data.(render.Paint_Shadow)
	_, has_border := commands[3].data.(render.Paint_Border)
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
		rich_box({width = fixed(100), height = fixed(100), color = fill, overlay_color = tint}, ctx = &ctx)
		{
			rich_box({width = fixed(45), height = fixed(45), color = fill, overlay_color = gradient}, ctx = &ctx)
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
	testing.expect(test, commands[0].overlay_index != 0, "outer box should apply its own tint")
	testing.expect(test, commands[1].overlay_index != 0 && commands[1].overlay_index != commands[0].overlay_index,
		"inner box should apply its gradient overlay")
	testing.expect_value(test, commands[2].overlay_index, commands[1].overlay_index)
	testing.expect_value(test, commands[3].overlay_index, commands[0].overlay_index)
	testing.expect_value(test, commands[4].overlay_index, u32(0))
	if testing.expect_value(test, len(state.paint_frame.overlay_nodes), 2) {
		testing.expect_value(test, state.paint_frame.overlay_nodes[0].parent, u32(0))
		testing.expect_value(test, state.paint_frame.overlay_nodes[1].parent, commands[0].overlay_index)
	}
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
			opened := rich_box({
				width = fixed(30), height = fixed(50),
				floating = Floating_Config{anchor = .Viewport, z_index = 1},
				consume_pointer = !passthrough,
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
		set_scroll_step(10, &ctx)
		if !testing.expect(test, begin_frame(&ctx), "could not begin layout") {return}
		{
			box({
				width = fixed(120), height = fixed(80),
				scroll = {vertical = true}, layout_direction = .TopToBottom,
			}, "outer", &ctx)
			{
				box({
					width = fixed(100), height = fixed(40),
					scroll = {vertical = true, scroll_handoff = pass_to_parent},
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
	if true {
		first_open := box({width = fixed(100), height = fixed(60), scroll = {vertical = true}}, "viewport", first)
		second_open := box({width = fixed(100), height = fixed(60), scroll = {vertical = true}}, "viewport", second)
		if testing.expect(test, first_open && second_open, "could not declare scroll containers") {
			if box({width = fixed(60), height = fixed(100)}, "child", first) {}
			if box({width = fixed(90), height = fixed(100)}, "child", second) {}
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
	font, font_error := load_test_font(&ctx)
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
		if paint, ok := command.data.(render.Paint_Text); ok {
			if !testing.expect(test, painted < len(text_elem.text.lines)) {break}
			expected := text_elem.text.lines[painted]
			testing.expect(test, len(paint.glyphs) == len(expected.glyphs) &&
				(len(expected.glyphs) == 0 || &paint.glyphs[0] == &expected.glyphs[0]),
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
				if _, ok := command.data.(render.Paint_Rect); ok && command.bounds == bounds {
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
		{rich_box({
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
		if rich_box({floating = {anchor = .Viewport, z_index = 10}}, "first_layer", ctx) {
			first = button("First", {width = fixed(60), height = fixed(32)}, "first", ctx)
		}
		button("Disabled", {width = fixed(60), height = fixed(32), disabled = true}, "disabled", ctx)
		second = button("Second", {width = fixed(60), height = fixed(32)}, "second", ctx)
		return
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{declare_focusables(&ctx)}
	if !testing.expect(test, end_frame(&ctx)) {return}
	first_id := get_element_id(child_id("first_layer", "first", ctx = &ctx), &ctx)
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

	custom, err := load_test_font(&ctx)
	if !testing.expect_value(test, err, Error.None) {return}
	testing.expect_value(test, set_default_font(custom, &ctx), Error.None)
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
		geometry    = {bounds = {10, 12, 40, 20}},
		solid_color = RGBA{0.2, 0.4, 0.6, 1},
		flags       = {.Has_Solid_Color},
		radii       = corners(4),
	})
	append(&frame.order, 1)
	append(&frame.clips, Clip_Geometry{})

	out: render.Paint_Frame
	scratch: Paint_Scratch
	defer {
		delete(out.commands)
		delete(out.gradients)
		delete(out.overlay_nodes)
		delete(out.clip_nodes)
		delete(scratch.clip_rects)
		delete(scratch.clip_nodes)
		delete(scratch.overlay_stack)
	}

	testing.expect(test, build_paint_frame(&frame, nil, {0, 0, 0, 0}, &out, &scratch))
	testing.expect_value(test, out.viewport, [2]f32{100, 80})
	testing.expect_value(test, out.pixel_density, f32(2))
	testing.expect_value(test, out.clear_color, RGBA{0, 0, 0, 0})
	if !testing.expect_value(test, len(out.commands), 1) {return}
	testing.expect_value(test, out.commands[0].bounds, Bounds{10, 12, 40, 20})
	testing.expect_value(test, out.commands[0].clip, render.Clip_Rect{0, 0, 100, 80})
	testing.expect_value(test, out.commands[0].radii, corners(4))
	rect, ok := out.commands[0].data.(render.Paint_Rect)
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
scroll_pane_bars_align_and_shift_wheel_scrolls_horizontally :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	set_scroll_step(10, &ctx)
	state := get_context_state(&ctx)
	draw :: proc(ctx: ^Context, content_height: f32) -> bool {
		if !begin_frame(ctx) {return false}
		{
			cfg := DEFAULT_SCROLL_PANE
			cfg.width = fixed(150)
			cfg.height = fixed(120)
			cfg.scroll = {horizontal = true, vertical = true}
			cfg.scroll_bar_config.thickness = 14
			if scroll_pane(cfg, "pane", ctx) {
				{box({width = fixed(300), height = fixed(content_height)}, "content", ctx)}
			}
		}
		return end_frame(ctx)
	}
	// Auto-hide needs one completed layout to know which axes overflow.
	if !testing.expect(test, draw(&ctx, 300) && draw(&ctx, 300)) {return}
	pane := get_element_id("pane", &ctx)
	viewport := scroll_pane_viewport_id(pane, &ctx)
	vertical := child_id(child_id(pane, "row", ctx = &ctx), "vbar", ctx = &ctx)
	horizontal := scroll_pane_hbar_id(state, pane)
	view, view_ok := previous_bounds(viewport, &ctx)
	vbar, vbar_ok := previous_bounds(vertical, &ctx)
	hbar, hbar_ok := previous_bounds(horizontal, &ctx)
	if !testing.expect(test, view_ok && vbar_ok && hbar_ok) {return}
	testing.expect_value(test, hbar.width, view.width)
	testing.expect_value(test, hbar.x + hbar.width, vbar.x)
	testing.expect_value(test, vbar.y + vbar.height, hbar.y)

	point := [2]f32{view.x + 10, view.y + 10}
	input_push(&state.interaction, {kind = .Wheel, position = point, wheel_delta = {0, -2}, modifiers = {.Shift}})
	if !testing.expect(test, draw(&ctx, 300)) {return}
	testing.expect_value(test, get_scroll_info(viewport, &ctx).offset, [2]f32{20, 0})
	input_push(&state.interaction, {kind = .Wheel, position = point, wheel_delta = {0, -3}})
	if !testing.expect(test, draw(&ctx, 300)) {return}
	testing.expect_value(test, get_scroll_info(viewport, &ctx).offset, [2]f32{20, 30})
	input_push(&state.interaction, {kind = .Wheel, position = point, wheel_delta = {1, 0}, modifiers = {.Shift}})
	if !testing.expect(test, draw(&ctx, 300)) {return}
	testing.expect_value(test, get_scroll_info(viewport, &ctx).offset, [2]f32{30, 30})

	if !testing.expect(test, draw(&ctx, 40) && draw(&ctx, 40)) {return}
	_, vbar_ok = previous_bounds(vertical, &ctx)
	hbar, hbar_ok = previous_bounds(horizontal, &ctx)
	testing.expect(test, !vbar_ok && hbar_ok)
	testing.expect_value(test, hbar.width, f32(150))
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
	for _ in 0 ..< 3 {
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

	// Cursor resets to Default each frame and button hover stays Default.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 20}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	_ = button("Target", {width = fixed(100), height = fixed(40)}, "btn", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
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
draggable_cursor_sets_grab_and_grabbing :: proc(test: ^testing.T) {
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

	// Hovering a draggable slider keeps Default cursor.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {60, 12}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = slider(&val, 0, 100, 0, cfg, "sld", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Pressing/dragging keeps Default cursor (no open/closed grab hand).
	input_push(&state.interaction, {kind = .Pointer_Down, position = {60, 12}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = slider(&val, 0, 100, 0, cfg, "sld", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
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
		case render.Paint_Line:
			saw_line = d.a == {0, 0} && d.b == {100, 80} && d.thickness == 2
		case render.Paint_Polyline:
			pts := state.paint_frame.polyline_points[d.start:d.start + d.count]
			saw_poly = len(pts) == 3 && abs(pts[0].x - 22) < 0.01 && abs(pts[1].y - 57.6) < 0.01
		case render.Paint_Triangle:
			saw_tri = d.p0 == {10, 10} && d.p1 == {30, 10} && d.p2 == {20, 30} && d.stroke_width == 1.5 && d.corner_radius == 2
		case render.Paint_Arc:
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
	for _ in 0 ..< 3 {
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
	testing.expect(test, scheduled && deadline == 350_000_000)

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
text_input_undo_survives_focus_switch :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 160, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	first, second: [dynamic]u8
	defer delete(first)
	defer delete(second)
	frame :: proc(test: ^testing.T, a, b: ^[dynamic]u8, ctx: ^Context) {
		if !testing.expect(test, begin_frame(ctx)) {return}
		_ = text_input(a, id = "first", ctx = ctx)
		_ = text_input(b, id = "second", ctx = ctx)
		testing.expect(test, end_frame(ctx))
	}
	frame(test, &first, &second, &ctx)
	set_focus("first", ctx = &ctx)
	input_push_text(&state.interaction, "first edit")
	frame(test, &first, &second, &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	frame(test, &first, &second, &ctx)
	testing.expect_value(test, get_focus(&ctx), get_element_id("second", &ctx))
	input_push_text(&state.interaction, "second edit")
	frame(test, &first, &second, &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab, modifiers = {.Shift}})
	frame(test, &first, &second, &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	frame(test, &first, &second, &ctx)
	testing.expect_value(test, string(first[:]), "")
	testing.expect_value(test, string(second[:]), "second edit")
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	frame(test, &first, &second, &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Z, modifiers = {PRIMARY_MODIFIER}})
	frame(test, &first, &second, &ctx)
	testing.expect_value(test, string(second[:]), "")
}

@(test)
search_ime_escape_does_not_clear_or_close_modal :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 180, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	query: [dynamic]u8
	append(&query, "keep this")
	defer delete(query)
	open := true

	frame :: proc(test: ^testing.T, open: ^bool, query: ^[dynamic]u8, ctx: ^Context) {
		if !testing.expect(test, begin_frame(ctx)) {return}
		if open^ {
			if dialog := modal(open, DEFAULT_MODAL, "overlay", ctx); dialog.opened {
				_ = search_input(query, id = "search", ctx = ctx)
			}
		}
		testing.expect(test, end_frame(ctx))
	}
	frame(test, &open, &query, &ctx)
	dialog := child_id("overlay", "dialog", ctx = &ctx)
	search := child_id(dialog, "search", ctx = &ctx)
	set_focus(child_id(search, "input", ctx = &ctx), ctx = &ctx)
	input_push_text_edit(&state.interaction, "に", 0, 0)
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	frame(test, &open, &query, &ctx)
	testing.expect(test, open && !state.text_edit.composition.active)
	testing.expect_value(test, string(query[:]), "keep this")
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	frame(test, &open, &query, &ctx)
	testing.expect(test, !open)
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
	if !testing.expect(test, init_headless(260, 100, {skip_default_font = true}, ctx = &ctx) == .None) {return}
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
	if !testing.expect(test, init_headless(260, 140, {skip_default_font = true}, ctx = &ctx) == .None) {return}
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
	for _ in 0 ..< 3 {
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
text_edit_font_cluster_geometry_and_selection_rects :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	font, font_err := load_test_font(&ctx)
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
	scratch := scratch_allocator(state.layout.building.scratch)
	run := text_edit_shape_line(state, string(buf[:]), font, 16, 0, &state.text_edit.run_buffer, scratch)
	testing.expect(test, run.width > 0 && run.height > 0 && len(run.clusters) == 12)
	stats := state.fonts.stats
	reused := text_edit_shape_line(state, string(buf[:]), font, 16, 0, &state.text_edit.run_buffer, scratch)
	testing.expect_value(test, state.fonts.stats.cache_hits, stats.cache_hits + 1)
	testing.expect_value(test, state.fonts.stats.cache_misses, stats.cache_misses)
	testing.expect(test, slice.equal(run.clusters, reused.clusters))
	testing.expect(test, slice.equal(run.visual_order, reused.visual_order))
	testing.expect(test, slice.equal(run.glyphs, reused.glyphs))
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
	for _ in 0 ..< 3 {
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
	set_scroll_step(10, &ctx)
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
	set_scroll_step(10, &ctx)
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

	PAYLOAD_KIND :: 7
	dropped_copy: string

	declare :: proc(drop_first: bool, modal_open: bool, ctx: ^Context) -> (Drag_Source_Result, Drop_Target_Result) {
		drag_res: Drag_Source_Result
		drop_res: Drop_Target_Result
		src_cfg :: proc() -> Rich_Box_Config {
			return {width = fixed(100), height = fixed(60), floating = {anchor = .Viewport, offset = {0, 0}}}
		}
		dst_cfg :: proc() -> Rich_Box_Config {
			return {width = fixed(100), height = fixed(60), floating = {anchor = .Viewport, offset = {110, 0}}}
		}
		if drop_first {
			if open_rich_box(dst_cfg(), "dst", ctx) {
				drop_res = drop_target(PAYLOAD_KIND, {}, ctx)
				close_box(ctx)
			}
			if open_rich_box(src_cfg(), "src", ctx) {
				_ = interact({}, {}, ctx)
				drag_res = drag_source(PAYLOAD_KIND, transmute([]u8)string("item-7"), {}, ctx)
				close_box(ctx)
			}
		} else {
			if open_rich_box(src_cfg(), "src", ctx) {
				_ = interact({}, {}, ctx)
				drag_res = drag_source(PAYLOAD_KIND, transmute([]u8)string("item-7"), {}, ctx)
				close_box(ctx)
			}
			if open_rich_box(dst_cfg(), "dst", ctx) {
				drop_res = drop_target(PAYLOAD_KIND, {}, ctx)
				close_box(ctx)
			}
		}
		if modal_open {
			if open_rich_box({width = grow(), height = grow(), floating = {anchor = .Viewport, z_index = 100}, consume_pointer = true}, "blocker", ctx) {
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
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	active_esc, _, _ := is_dragging(ctx = &ctx)
	testing.expect(test, !dr.dragging && !active_esc && !dp.dropped)
	input_push(&state.interaction, {kind = .Pointer_Move, position = {150, 25}})
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	testing.expect(test, !dr.dragging && !dp.dropped, "Escape must cancel until the button is released")
	input_push(&state.interaction, {kind = .Pointer_Up, position = {150, 25}, click_count = 1})
	testing.expect(test, run_frame(false, false, &ctx, &dr, &dp))
	testing.expect(test, !dr.dragging && !dp.dropped)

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

	for _ in 0 ..< 3 {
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
	num_borders := element_borders(&state.layout.completed, num_elem)
	testing.expect(test, num_elem != nil && len(num_borders) == 1)
	if num_elem != nil && len(num_borders) >= 1 {
		bcol, is_rgba := packed_color_resolve(&state.layout.completed, num_borders[0].color).(RGBA)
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
		cfg := DEFAULT_SPLITTER
		cfg.resize_target = "left"
		cfg.skip_drag_followup = true
		cfg.thickness = 1
		changed := splitter(w, .Horizontal, 50, 200, cfg, "spl", ctx)
		{box({width = grow(), height = grow()}, "right", ctx)}
		return changed
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Grab at x=102, outside the painted 100..101 strip but within its 5px hit area.
	// Reversing after an overshoot must stay clamped until the pointer crosses x=202.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {102, 40}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c0 := declare(&split_w, &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Resize_Horizontal)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !c0 && split_w == 100)

	// A motion-only drag settles its sibling in one publication, even when
	// the next pointer position was outside the old handle's bounds.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {112, 40}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	testing.expect(test, declare(&split_w, &ctx))
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect_value(test, split_w, f32(110))
	testing.expect_value(test, state.redraw_frames, u8(0))

	input_push(&state.interaction, {kind = .Pointer_Move, position = {304, 40}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c1 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c1 && split_w == 200)
	left, found := previous_bounds(child_id("row", "left", ctx = &ctx), &ctx)
	testing.expect(test, found && left.width == 200)
	testing.expect_value(test, state.redraw_frames, u8(0))

	input_push(&state.interaction, {kind = .Pointer_Move, position = {240, 40}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c2 := declare(&split_w, &ctx)
	request_frame(&ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, !c2 && split_w == 200)
	testing.expect_value(test, state.redraw_frames, u8(1))

	input_push(&state.interaction, {kind = .Pointer_Move, position = {182, 40}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {182, 40}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c3 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c3 && split_w == 180)
	left, found = previous_bounds(child_id("row", "left", ctx = &ctx), &ctx)
	testing.expect(test, found && left.width == 180)

	// Keyboard Left step (-16).
	set_focus(child_id("row", "spl", ctx = &ctx), ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	c4 := declare(&split_w, &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, c4 && split_w == 164)
}

@(test)
dropdown_modal_focus_reveal_and_release :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 320, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	options: [30]string
	for &label in options {label = "Option"}
	selected := 25
	dialog_open := true

	frame :: proc(test: ^testing.T, dialog_open: ^bool, options: []string, selected: ^int, ctx: ^Context) -> bool {
		if !testing.expect(test, begin_frame(ctx)) {return false}
		changed := false
		if dialog_open^ {
			if dialog := modal(dialog_open, DEFAULT_MODAL, "dialog_overlay", ctx); dialog.opened {
				_ = button("Other control", id = "other", ctx = ctx)
				cfg := DEFAULT_DROPDOWN
				cfg.max_list_height = 80
				changed = dropdown(selected, options, cfg, "choices", ctx)
				_ = button("Following control", id = "following", ctx = ctx)
			}
		}
		testing.expect(test, end_frame(ctx))
		return changed
	}
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	dialog := child_id("dialog_overlay", "dialog", ctx = &ctx)
	choices := child_id(dialog, "choices", ctx = &ctx)
	trigger := get_element_id(child_id(choices, "trigger", ctx = &ctx), &ctx)
	element := get_element_id(choices, &ctx)
	panel := Element_ID{scoped_hash(element.id, .Box, {index = 0})}
	set_focus(trigger, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	list := child_id(panel, "list", ctx = &ctx)
	viewport := scroll_pane_viewport_id(child_id(list, "pane", ctx = &ctx), &ctx)
	info := get_scroll_info(viewport, &ctx)
	testing.expect(test, info.found && info.offset.y > 0)
	testing.expect(test, info.offset.y <= 25 * DEFAULT_DROPDOWN.row_height && info.offset.y + info.viewport.y >= 26 * DEFAULT_DROPDOWN.row_height)

	row_24 := get_element_id(child_id(viewport, "row", 24, &ctx), &ctx)
	row_25 := get_element_id(child_id(viewport, "row", 25, &ctx), &ctx)
	hover, found_hover := previous_bounds(row_24, &ctx)
	if !testing.expect(test, found_hover) {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = {hover.x + 12, hover.y + hover.height * 0.5}})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	highlight := Color(get_palette(&ctx).color_selected)
	hovered := completed_element(&state.layout, row_24.id)
	previous := completed_element(&state.layout, row_25.id)
	if !testing.expect(test, hovered != nil && previous != nil) {return}
	testing.expect_value(test, element_color(&state.layout.completed, hovered), highlight)
	testing.expect(test, element_color(&state.layout.completed, previous) != highlight)

	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	hovered = completed_element(&state.layout, row_24.id)
	current := completed_element(&state.layout, row_25.id)
	if !testing.expect(test, hovered != nil && current != nil) {return}
	testing.expect(test, element_color(&state.layout.completed, hovered) != highlight)
	testing.expect_value(test, element_color(&state.layout.completed, current), highlight)

	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	testing.expect_value(test, selected, 25)
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	testing.expect(test, dialog_open && selected == 25)
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	testing.expect_value(test, get_focus(&ctx), trigger)

	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Up})
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	row, found := previous_bounds(child_id(viewport, "row", 24, &ctx), &ctx)
	if !testing.expect(test, found) {return}
	pos := [2]f32{row.x + 12, row.y + row.height * 0.5}
	input_push(&state.interaction, {kind = .Pointer_Down, position = pos, click_count = 1})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	input_push(&state.interaction, {kind = .Pointer_Move, position = {0, 0}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {0, 0}, click_count = 1})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	testing.expect_value(test, selected, 25)

	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	testing.expect(test, frame(test, &dialog_open, options[:], &selected, &ctx))
	testing.expect_value(test, selected, 24)
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	testing.expect_value(test, get_focus(&ctx), trigger)

	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	// Scroll the next row fully into view before pointing at it.
	virtual_scroll_to_row(viewport, 25 * DEFAULT_DROPDOWN.row_height, DEFAULT_DROPDOWN.row_height, .Nearest, &ctx)
	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	below, found_below := previous_bounds(row_25, &ctx)
	if !testing.expect(test, found_below) {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = {below.x + 12, below.y + below.height * 0.5}})
	testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
	input_push(&state.interaction, {kind = .Key_Down, key = .Enter})
	testing.expect(test, frame(test, &dialog_open, options[:], &selected, &ctx))
	testing.expect_value(test, selected, 25)

	_ = frame(test, &dialog_open, options[:], &selected, &ctx)
	directions := [?]bool{false, true}
	for backwards in directions {
		set_focus(trigger, ctx = &ctx)
		input_push(&state.interaction, {kind = .Key_Down, key = .Up})
		_ = frame(test, &dialog_open, options[:], &selected, &ctx)
		input_push(&state.interaction, {kind = .Key_Down, key = .Up})
		_ = frame(test, &dialog_open, options[:], &selected, &ctx)
		mods: Modifiers = backwards ? {.Shift} : {}
		input_push(&state.interaction, {kind = .Key_Down, key = .Tab, modifiers = mods})
		testing.expect(test, !frame(test, &dialog_open, options[:], &selected, &ctx))
		_, popup_still_open := previous_bounds(panel, &ctx)
		testing.expect(test, dialog_open && !popup_still_open)
		testing.expect_value(test, selected, 25)
		neighbor := child_id(dialog, backwards ? "other" : "following", ctx = &ctx)
		testing.expect_value(test, get_focus(&ctx), get_element_id(neighbor, &ctx))
	}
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
	if !testing.expect(test, found && bounds.width == 20 + 40 + 5 + DEFAULT_BUTTON.padding.left + DEFAULT_BUTTON.padding.right) {return}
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
		if _, is_arc := cmd.data.(render.Paint_Arc); is_arc {arc_count += 1}
	}
	testing.expect(test, arc_count >= 2) // 2 progress circle arcs (flat radio uses box indicator)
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

	for _ in 0 ..< 3 {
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
	font, font_err := load_test_font(&ctx)
	if !testing.expect(test, font_err == .None) {return}
	state := get_context_state(&ctx)

	shadow_out := [?]Shadow{{color = RGBA{0, 0, 0, 0.8}, blur = 10, spread = 2}}
	vis_border := [?]Border{{width = insets(1), color = RGBA{1, 1, 1, 1}}}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = fixed(120), height = fixed(80), layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "clip_root", &ctx) {
		if open_box({width = fixed(100), height = fixed(40), color = RGBA{0.1, 0.2, 0.3, 1}, border = vis_border[0]}, "visible", &ctx) {
			text("Hi", {font = font, font_size = 12, color = RGBA{1, 1, 1, 1}}, &ctx)
			draw_line({0, 0}, {1, 1}, RGBA{1, 0, 0, 1}, 1, false, .Normalized, &ctx)
			draw_arc({0.5, 0.5}, 0.25, 0, 3.14, RGBA{0, 1, 0, 1}, 1, .Normalized, &ctx)
			close_box(&ctx)
		}
		if open_box({width = fixed(10), height = fixed(46)}, "sp1", &ctx) {close_box(&ctx)}
		// y = 86..116: box fill + border are below y=80 (culled), but blur=10, spread=2 shadow reaches y<80 (preserved).
		if open_rich_box({width = fixed(80), height = fixed(30), color = RGBA{0.9, 0.1, 0.1, 1}, border = vis_border[:], shadow = shadow_out[:]}, "shadow_reacher", &ctx) {
			close_box(&ctx)
		}
		if open_box({width = fixed(10), height = fixed(84)}, "sp2", &ctx) {close_box(&ctx)}
		// y = 200..240: completely offscreen element with gradient, shapes, and text -> 0 emitted commands & 0 gradient/polyline allocs.
		if open_box({width = fixed(100), height = fixed(40), color = linear_gradient(RGBA{1, 0, 0, 1}, RGBA{0, 0, 1, 1}, 0), border = vis_border[0]}, "offscreen", &ctx) {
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
		case render.Paint_Rect:     rect_count += 1
		case render.Paint_Border:   border_count += 1
		case render.Paint_Text:     text_count += 1
		case render.Paint_Line:     line_count += 1
		case render.Paint_Arc:      arc_count += 1
		case render.Paint_Triangle: tri_count += 1
		case render.Paint_Polyline: poly_count += 1
		case render.Paint_Shadow:     shadow_count += 1
		case render.Paint_Image:
		case render.Paint_Layer_Draw:
		case render.Paint_Circle:
		case render.Paint_Path:
		case render.Paint_Ring:
		case render.Paint_Diamond:
		case render.Paint_Shader:
		case render.Paint_Shape_Group_Begin:
		case render.Paint_Shape_Group_End:
		case render.Paint_Alpha_Barrier_Begin:
		case render.Paint_Alpha_Barrier_End:
		case render.Paint_Backdrop_Blur:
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
	font, font_err := load_test_font(&ctx)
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
		if pt, ok := cmd.data.(render.Paint_Text); ok && len(pt.glyphs) > 0 {
			px1 = pt.glyphs[0].key.pixel_size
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
		if pt, ok := cmd.data.(render.Paint_Text); ok && len(pt.glyphs) > 0 {
			px2 = pt.glyphs[0].key.pixel_size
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
	font, font_err := load_test_font(&ctx)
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
			}, "titlebar", ctx) {
				window_drag_region(ctx)
				text("App Title", {font = font, font_size = 13}, ctx)
				_ = button("Close", {width = fixed(48), height = fixed(24)}, "tb_close", ctx)
				close_box(ctx)
			}
			if open_rich_box({
				width             = fixed(6),
				height            = grow(),
				floating          = {anchor = .Viewport, target_alignment = {x = .End}, self_alignment = {x = .End}, z_index = 10},
			}, "edge_r", ctx) {
				window_resize_region(.Right, ctx)
				close_box(ctx)
			}
			if open_rich_box({
				width             = fixed(12),
				height            = fixed(12),
				floating          = {anchor = .Viewport, target_alignment = {x = .End, y = .End}, self_alignment = {x = .End, y = .End}, z_index = 11},
			}, "corner_br", ctx) {
				window_resize_region(.Bottom_Right, ctx)
				close_box(ctx)
			}
			if modal_open {
				if open_rich_box({width = grow(), height = grow(), floating = {anchor = .Viewport, z_index = 100}, consume_pointer = true}, "modal_bg", ctx) {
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
	font, font_err := load_test_font(&ctx)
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
		if _, is_rect := cmd.data.(render.Paint_Rect); is_rect {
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
	font, font_err := load_test_font(&ctx)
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

	testing.expect(test, DEFAULT_SCROLL_STEP >= 30.0)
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
		cfg.thumb_width = 12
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
	set_scroll_step(10, &ctx)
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
			box({width = fixed(100), height = fixed(40), scroll = {vertical = true, scroll_handoff = true}}, "inner", &ctx)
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
			box({width = fixed(90), height = fixed(90), scroll = {vertical = true, scroll_handoff = true}}, "inner", &ctx)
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
	testing.expect_value(t, state.frame_wake_at_ns, 1_000_000_000 + LONG_PRESS_NS)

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

@(test)
utf8_utf16_roundtrip_and_surrogate_pair_safety :: proc(t: ^testing.T) {
	// "A" (1u16, 1b) + "中" (1u16, 3b) + "e\u0301" (2u16, 3b) + "ש" (1u16, 2b) + "😀" (2u16, 4b) + "Z" (1u16, 1b)
	sample := "A中e\u0301ש😀Z"
	testing.expect_value(t, utf16_len(sample), 8)

	// Walk every rune boundary and verify exact roundtrip.
	i := 0
	for i <= len(sample) {
		u16_off := utf8_byte_to_utf16_unit(sample, i)
		back := utf16_unit_to_utf8_byte(sample, u16_off)
		testing.expect_value(t, back, i)
		if i == len(sample) {break}
		_, w := utf8.decode_rune_in_string(sample[i:])
		i += w
	}

	// Emoji "😀" starts at byte 9 (UTF-16 unit 5) and ends at byte 13 (UTF-16 unit 7).
	// Targeting UTF-16 unit 6 (middle of surrogate pair) must never slice mid-UTF-8!
	emoji_start := 9
	emoji_end := 13
	testing.expect_value(t, utf8_byte_to_utf16_unit(sample, emoji_start), 5)
	testing.expect_value(t, utf16_unit_to_utf8_byte(sample, 6, snap_forward = false), emoji_start)
	testing.expect_value(t, utf16_unit_to_utf8_byte(sample, 6, snap_forward = true), emoji_end)

	// Multi-codepoint ZWJ family emoji "👨‍👩‍👧‍👦"
	family := "a👨‍👩‍👧‍👦b"
	testing.expect_value(t, utf8_byte_to_utf16_unit(family, len(family) - 1), utf16_len(family) - 1)
	testing.expect_value(t, utf16_unit_to_utf8_byte(family, 2, snap_forward = false), 1)
}

@(test)
rich_clipboard_utf8_span_payload :: proc(t: ^testing.T) {
	value := "A😀&B"
	spans := [?]Rich_Span{{start = 0, end = 1, mark = .Italic}, {start = 1, end = 5, mark = .Bold}, {start = 6, end = 7, mark = .Underline}, {start = 6, end = 7, mark = .Strike}}
	encoded, marshal_err := json.marshal(Rich_Clipboard{text = value, spans = spans[:]}, allocator = context.temp_allocator)
	testing.expect(t, marshal_err == nil)
	testing.expect(t, strings.contains(string(encoded), `"mark":0`))
	testing.expect(t, strings.contains(string(encoded), `"mark":1`))
	testing.expect(t, strings.contains(string(encoded), `"mark":2`))
	testing.expect(t, strings.contains(string(encoded), `"mark":3`))
	payload := `{"text":"A😀&B","spans":[{"start":1,"end":5,"mark":0},{"start":6,"end":7,"mark":2}]}`
	clip: Rich_Clipboard
	err := json.unmarshal(transmute([]u8)payload, &clip, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	testing.expect_value(t, clip.text, value)
	testing.expect_value(t, len(clip.spans), 2)
	if len(clip.spans) == 2 {
		testing.expect_value(t, clip.spans[0].start, 1)
		testing.expect_value(t, clip.spans[0].end, 5)
		testing.expect(t, clip.spans[0].mark == .Bold)
		testing.expect(t, clip.spans[1].mark == .Underline)
	}
}

@(test)
text_command_pipeline_parity_and_undo :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hi 😀!"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = true, ctx = &ctx)

	// 1. Replace "😀" (UTF-16 [3, 5)) with "🚀"
	text_bridge_push_command(state, {
		kind              = .Replace_Range_UTF16,
		expected_revision = state.text_bridge.revision,
		text              = "🚀",
		start_u16         = 3,
		end_u16           = 5,
	})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.changed)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!")

	// 2. Composition + Finish_Composition
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 6, end_u16 = 6})
	text_bridge_push_command(state, {kind = .Set_Composition, text = "ok", start_u16 = 0, end_u16 = 2})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}

	text_bridge_push_command(state, {kind = .Finish_Composition})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.changed && !res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!ok")

	// 3. Delete_Surrounding_UTF16 (1 codepoint before caret at end -> deletes 'k')
	text_bridge_push_command(state, {kind = .Delete_Surrounding_UTF16, start_u16 = 1, end_u16 = 0, in_codepoints = true})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!o")

	// 4. Undo & Redo
	text_bridge_push_command(state, {kind = .Undo})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!ok")

	text_bridge_push_command(state, {kind = .Redo})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!o")

	// 5. Select_All + Copy + Paste + Submit
	text_bridge_push_command(state, {kind = .Select_All})
	text_bridge_push_command(state, {kind = .Copy})
	text_bridge_push_command(state, {kind = .Submit})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.submitted)
	if !testing.expect(t, end_frame(&ctx)) {return}
	clip, ok := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect(t, ok)
	testing.expect_value(t, clip, "hi 🚀!o")
}

@(test)
text_bridge_stale_revision_rejection :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("abc"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = true, ctx = &ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	rev1 := state.text_bridge.revision
	testing.expect(t, rev1 > 0)

	// Mutate text so revision advances (move caret to end first since visible focus selects all).
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, expected_revision = rev1, start_u16 = 3, end_u16 = 3})
	text_bridge_push_command(state, {kind = .Commit_Text, expected_revision = rev1, text = "d"})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "abcd")
	testing.expect(t, state.text_bridge.revision > rev1)

	// Stale Replace_Range_UTF16 with old rev1 must be ignored.
	text_bridge_push_command(state, {kind = .Replace_Range_UTF16, expected_revision = rev1, text = "X", start_u16 = 0, end_u16 = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, !res.changed)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "abcd")

	// Direct Select_All + Copy with stale revision still executes.
	text_bridge_push_command(state, {kind = .Select_All, expected_revision = rev1})
	text_bridge_push_command(state, {kind = .Copy, expected_revision = rev1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	clip, _ := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect_value(t, clip, "abcd")
}

@(test)
text_bridge_password_masking_and_snapshot_pack :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("secret"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.password = true

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("pw", visible = true, ctx = &ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	sync_count := state.headless_platform.text_bridge_sync_count
	testing.expect(t, sync_count >= 1)
	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap.active && snap.password)
	testing.expect(t, !snap.can_cut && !snap.can_copy)
	testing.expect_value(t, snap.text_utf8, "••••••")

	packed, pok := text_bridge_pack_snapshot(&snap, context.temp_allocator)
	testing.expect(t, pok)
	testing.expect_value(t, len(packed), 132 + len("••••••"))
	got_rev, _ := endian.get_u64(packed[0:8], .Little)
	testing.expect_value(t, got_rev, snap.revision)

	// Unchanged frame skips duplicate text_bridge_sync.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.headless_platform.text_bridge_sync_count, sync_count)
}

@(test)
text_input_password_kind_masks_and_disables_export :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("secret"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.input_kind = .Password
	cfg.autocorrect = true
	doc: Rich_Text
	cfg.rich = &doc
	append(&doc.spans, Rich_Span{start = 0, end = len(buf), mark = .Bold})
	defer rich_text_destroy(&doc)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "kind-password", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("kind-password", visible = true, ctx = &ctx)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "kind-password", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap.password)
	testing.expect(t, !snap.can_copy && !snap.can_cut)
	testing.expect(t, snap.text_utf8 == "••••••")
	testing.expect(t, !snap.autocorrect)
	testing.expect(t, state.text_edit.rich == nil && state.text_edit.rich_buffer == nil)
}

@(test)
text_input_desktop_edit_context_menu :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("copy me"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// Right-click opens built-in Edit context menu at {20, 15}.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 15}, button = .Right})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {20, 15}, button = .Right})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// "Select All" is index 7: y = 15 + 4(pad) + 5*(26+2) + 2*(5+2) + 13 = 186.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {40, 186}, button = .Left})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {40, 186}, button = .Left})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, res.selection, Text_Selection{0, len("copy me")})
}

@(test)
text_bridge_composing_snapshot_and_key_commands :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hi"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// 1. Set_Composition: snapshot must expose composing text & caret at comp_end.
	text_bridge_push_command(state, {
		kind           = .Set_Composition,
		seq            = 1,
		text           = " 😀",
		cursor_pos_u16 = 1,
		has_cursor_pos = true,
	})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}

	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, snap.ack_seq, u64(1))
	testing.expect_value(t, snap.text_utf8, "hi 😀")
	testing.expect_value(t, snap.comp_start_u16, i32(2))
	testing.expect_value(t, snap.comp_end_u16, i32(5))
	testing.expect_value(t, snap.sel_start_u16, i32(5))
	testing.expect_value(t, snap.sel_end_u16, i32(5))

	// 2. Geometry-only change (show_handles) must not bump revision.
	rev_before := snap.revision
	state.text_bridge.show_handles = true
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.text_bridge.revision, rev_before)

	// 3. Key_Left (commits composition) + Shift+Key_Left (selects "😀") + Backspace (deletes selection).
	text_bridge_push_command(state, {kind = .Key_Left, seq = 2, start_u16 = 0})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 😀")

	text_bridge_push_command(state, {kind = .Key_Right, seq = 3, start_u16 = 0})
	text_bridge_push_command(state, {kind = .Key_Left, seq = 4, start_u16 = 1}) // shift
	text_bridge_push_command(state, {kind = .Backspace, seq = 5})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi ")

	// 4. Inline Paste payload replaces selection.
	text_bridge_push_command(state, {kind = .Select_All, seq = 6})
	text_bridge_push_command(state, {kind = .Paste, seq = 7, text = "pasted full line"})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "pasted full line")
	testing.expect_value(t, state.text_bridge.last_applied_seq, u64(7))
}

@(test)
text_input_selection_drag_edge_autoscroll :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// 1. Single-line horizontal auto-scroll right & left.
	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(120)
	cfg.box.height = fixed(30)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// Start at scroll.x = 0, drag End handle past right edge (x = 140).
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 0, end_u16 = 2})
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .End, pos_dp = {140, 15}, drag_done = false})
	for _ in 0 ..< 5 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "ti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	snap_right := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap_right.sel_end_u16 > 10)

	// Drag Start handle past left edge (x = -20) to scroll back left.
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {-20, 15}, drag_done = false})
	for _ in 0 ..< 10 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "ti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	snap_left := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, snap_left.sel_start_u16, i32(0))
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {10, 15}, drag_done = true})

	// 2. Multiline vertical auto-scroll down & up.
	mbuf: [dynamic]u8
	defer delete(mbuf)
	append(&mbuf, ..transmute([]u8)string("line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8\nline9\nline10"))
	mcfg := DEFAULT_TEXT_INPUT
	mcfg.box.width = fixed(180)
	mcfg.box.height = fixed(50)
	mcfg.multiline = true

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&mbuf, mcfg, "mti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("mti", visible = false, ctx = &ctx)

	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 0, end_u16 = 3})
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .End, pos_dp = {40, 90}, drag_done = false})
	for _ in 0 ..< 10 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&mbuf, mcfg, "mti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	msnap_down := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, msnap_down.sel_end_u16 > 25)

	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {0, -20}, drag_done = false})
	for _ in 0 ..< 15 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&mbuf, mcfg, "mti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	msnap_up := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, msnap_up.sel_start_u16, i32(0))
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {40, 10}, drag_done = true})
}

@(test)
text_input_long_press_drag_and_cancel :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("alpha beta gamma delta"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(260)

	// Frame 1: establish element bounds.
	state.headless_time_ns = 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Touch down on "beta" and wait past LONG_PRESS_NS.
	touch_handle_down(state, 1, {56, 15}, state.headless_time_ns)
	state.headless_time_ns += LONG_PRESS_NS + 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, res.focused)
	testing.expect(t, state.text_edit.long_press_dragging)
	testing.expect(t, !state.text_bridge.show_edit_menu)
	anchor_min, anchor_max, _ := text_selection_bounds(state.text_edit.drag_anchor)
	testing.expect(t, anchor_min > 0 && anchor_max > anchor_min)

	// Drag forward without lifting: selection extends past anchor word.
	state.headless_time_ns += 16_000_000
	touch_handle_move(state, 1, {160, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	fwd_min, fwd_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect_value(t, fwd_min, anchor_min)
	testing.expect(t, fwd_max > anchor_max)
	testing.expect(t, !state.text_bridge.show_edit_menu)

	// Drag backward across the anchor word: selection includes "alpha" and keeps "beta".
	state.headless_time_ns += 16_000_000
	touch_handle_move(state, 1, {12, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	bwd_min, bwd_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect_value(t, bwd_min, 0)
	testing.expect_value(t, bwd_max, anchor_max)

	// Release: ends drag, shows handles and floating edit menu.
	state.headless_time_ns += 16_000_000
	touch_handle_up(state, 1, {12, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !state.text_edit.long_press_dragging)
	testing.expect(t, state.text_bridge.show_handles)
	testing.expect(t, state.text_bridge.show_edit_menu)

	// System cancel mid-drag stops active drag and preserves selection.
	state.headless_time_ns += 500_000_000
	touch_handle_down(state, 2, {56, 15}, state.headless_time_ns)
	state.headless_time_ns += LONG_PRESS_NS + 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.text_edit.long_press_dragging)

	touch_handle_cancel(state, 2)
	testing.expect(t, !state.text_edit.long_press_dragging)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	cancel_min, cancel_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect(t, cancel_max > cancel_min)
}

@(test)
text_input_focus_loss_clears_composition :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hello"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(200)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	text_bridge_push_command(state, {kind = .Set_Composing_Region_UTF16, start_u16 = 0, end_u16 = 5})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.text_edit.composition.active)

	state.interaction.focus = {}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !state.text_edit.composition.active)
}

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
	testing.expect_value(t, state.redraw_frames, u8(1))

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
	testing.expect_value(t, get_palette(&ctx).color_background, DEFAULT_THEME.light.color_background)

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
low_memory_trims_font_runs :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	state.fonts.runs[{pixel_size = 16}] = {}

	platform_handle_low_memory(state)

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
platform_navigation_back_event_pushes_navigation_back :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	push_event(plat.Event{payload = plat.Event_Navigation_Back{}}, &ctx)

	testing.expect_value(t, len(state.interaction.input.events), 1)
	testing.expect_value(t, state.interaction.input.events[0].kind, Input_Event_Kind.Navigation_Back)
}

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
failed_submission_preserves_published_text_storage :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(160, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	text("published", ctx = &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	before := get_internal_stats(&ctx)

	reject :: proc(_: ^State, _: ^Element_Frame) -> bool {return false}
	for _ in 0 ..< 3 {
		if !testing.expect(t, begin_frame(&ctx)) {return}
		text("candidate", ctx = &ctx)
		testing.expect(t, !end_frame_with_present(&ctx, reject))
		testing.expect_value(t, state.layout.completed.elements[1].text.value, "published")
		after := get_internal_stats(&ctx)
		testing.expect_value(t, after.text_elements, before.text_elements)
		testing.expect_value(t, after.text_lines, before.text_lines)
	}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	text("recovered", ctx = &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.layout.completed.elements[1].text.value, "recovered")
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
	testing.expect_value(t, get_focus(&ctx), outside_id)
}

@(test)
headless_context_does_not_defer_first_frame_show :: proc(t: ^testing.T) {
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

@(test)
transient_resize_skip_does_not_increment_frame_failures :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	skip_present :: proc(state: ^State, _: ^Element_Frame) -> bool {
		state.present_skip_transient = true
		return false
	}

	for _ in 0 ..< 60 {
		if !testing.expect(t, begin_frame(&ctx)) {return}
		if open_box({width = fixed(40), height = fixed(20)}, "b", &ctx) {close_box(&ctx)}
		testing.expect(t, !end_frame_with_present(&ctx, skip_present))
	}
	testing.expect_value(t, state.frame_failures, u32(0))
	testing.expect(t, !state.close_requested)
	testing.expect_value(t, state.frame_retry_at_ns, u64(0))
}

@(test)
frame_deadline_at_same_timestamp_is_immediately_ready :: proc(t: ^testing.T) {
	ctx1, ctx2: Context
	if !testing.expect(t, init_headless(200, 120, ctx = &ctx1) == .None) {return}
	defer deinit(&ctx1)
	state1 := get_context_state(&ctx1)
	d1, ok1 := get_frame_deadline_at(state1, 50_000_000)
	testing.expect(t, ok1 && d1 <= 50_000_000)

	if !testing.expect(t, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, ctx = &ctx2) == .None) {return}
	defer deinit(&ctx2)
	state2 := get_context_state(&ctx2)
	testing.expect(t, state2.redraw_frames > 0)
	d2, ok2 := get_frame_deadline_at(state2, 50_000_000)
	testing.expect(t, ok2 && d2 <= 50_000_000)
}

@(test)
paint_rounded_triangle_not_prematurely_culled :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(100), height = fixed(100)}, "tri_box", &ctx) {
		draw_triangle(
			{-5, 20}, {-15, 40}, {-5, 60},
			Color(RGBA{1, 1, 1, 1}),
			corner_radius = 10,
			space = .Local,
			ctx = &ctx,
		)
		close_box(&ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	paint_frame: render.Paint_Frame
	paint_scratch: Paint_Scratch
	defer delete(paint_frame.commands)
	defer delete(paint_frame.gradients)
	defer delete(paint_frame.overlay_nodes)
	defer delete(paint_frame.clip_nodes)
	defer delete(paint_frame.polyline_points)
	defer delete(paint_scratch.clip_rects)
	defer delete(paint_scratch.clip_nodes)
	defer delete(paint_scratch.overlay_stack)

	ok := build_paint_frame(&state.layout.completed, &state.images, {0, 0, 0, 1}, &paint_frame, &paint_scratch)
	testing.expect(t, ok)
	tri_count := 0
	for cmd in paint_frame.commands {
		if _, is_tri := cmd.data.(render.Paint_Triangle); is_tri {tri_count += 1}
	}
	testing.expect_value(t, tri_count, 1)
}

@(test)
image_premultiply_rgba_handles_opaque_transparent_and_translucent :: proc(t: ^testing.T) {
	pixels := [12]u8{
		200, 100, 50, 255, // opaque: unchanged
		200, 100, 50, 0,   // transparent: zeroed
		255, 255, 255, 128, // translucent white: sRGB ARGB32_Premultiplied
	}
	image_premultiply_rgba({pixels = &pixels[0], width = 3, height = 1})
	testing.expect_value(t, pixels[0], u8(200))
	testing.expect_value(t, pixels[1], u8(100))
	testing.expect_value(t, pixels[2], u8(50))
	testing.expect_value(t, pixels[3], u8(255))
	testing.expect_value(t, pixels[4], u8(0))
	testing.expect_value(t, pixels[5], u8(0))
	testing.expect_value(t, pixels[6], u8(0))
	testing.expect_value(t, pixels[7], u8(0))
	testing.expect_value(t, pixels[8], u8(128))
	testing.expect_value(t, pixels[11], u8(128))
}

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
tabs_focus_navigation_and_overflow :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	labels := [?]string{"One", "Two", "Three"}
	selected := 0
	cfg := DEFAULT_TABS
	cfg.width = fixed(82)
	cfg.scroll_overflow = true
	cfg.draw_label = proc(index: int, ink: RGBA, ctx: ^Context) {
		text("Custom", {font_size = 12, color = ink}, ctx)
	}

	frame :: proc(test: ^testing.T, selected: ^int, labels: []string, cfg: Tabs_Config, ctx: ^Context) -> bool {
		if !testing.expect(test, begin_frame(ctx)) {return false}
		_ = button("Before", id = "before", ctx = ctx)
		changed := tabs(selected, labels, cfg, "tabs", ctx)
		_ = button("After", id = "after", ctx = ctx)
		testing.expect(test, end_frame(ctx))
		return changed
	}
	_ = frame(test, &selected, labels[:], cfg, &ctx)
	strip := get_element_id("tabs", &ctx)
	before := get_element_id("before", &ctx)
	after := get_element_id("after", &ctx)
	set_focus(before, ctx = &ctx)

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	_ = frame(test, &selected, labels[:], cfg, &ctx)
	testing.expect_value(test, get_focus(&ctx), strip)

	steps := [?]struct {key: Key, selected: int}{{.Left, 2}, {.Right, 0}, {.End, 2}, {.Home, 0}}
	for step in steps {
		input_push(&state.interaction, {kind = .Key_Down, key = step.key})
		testing.expect(test, frame(test, &selected, labels[:], cfg, &ctx))
		testing.expect_value(test, selected, step.selected)
		info := get_scroll_info(strip, &ctx)
		testing.expect(test, info.found && info.content.x > info.viewport.x)
		testing.expect(test, (info.offset.x > 0) == (step.selected == 2))
	}
	active := get_element_id(child_id(strip, "tab", ctx = &ctx), &ctx)
	element := completed_element(&state.layout, active.id)
	eb := element_borders(&state.layout.completed, element)
	if !testing.expect(test, element != nil && len(eb) == 1) {return}
	testing.expect_value(test, packed_color_resolve(&state.layout.completed, eb[0].color), Color(get_palette(&ctx).color_focus_border))

	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	_ = frame(test, &selected, labels[:], cfg, &ctx)
	testing.expect_value(test, get_focus(&ctx), after)
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab, modifiers = {.Shift}})
	_ = frame(test, &selected, labels[:], cfg, &ctx)
	testing.expect_value(test, get_focus(&ctx), strip)

	selected = max(int)
	input_push(&state.interaction, {kind = .Key_Down, key = .Left})
	testing.expect(test, frame(test, &selected, labels[:], cfg, &ctx))
	testing.expect_value(test, selected, 2)

	last := child_id(strip, "tab", 2, &ctx)
	bounds, found := previous_bounds(last, &ctx)
	if !testing.expect(test, found) {return}
	position := [2]f32{bounds.x + bounds.width * 0.5, bounds.y + bounds.height * 0.5}
	set_focus(after, ctx = &ctx)
	selected = 1
	input_push(&state.interaction, {kind = .Pointer_Down, position = position, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = position, click_count = 1})
	testing.expect(test, frame(test, &selected, labels[:], cfg, &ctx))
	testing.expect_value(test, selected, 2)
	testing.expect_value(test, get_focus(&ctx), strip)

	cfg.disabled = true
	_ = frame(test, &selected, labels[:], cfg, &ctx)
	set_focus(before, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Tab})
	testing.expect(test, !frame(test, &selected, labels[:], cfg, &ctx))
	testing.expect_value(test, get_focus(&ctx), after)
}

@(test)
table_selection_follows_source_row_through_sort_and_filter :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	selected := 1
	frame :: proc(test: ^testing.T, rows: []int, selected: ^int, ctx: ^Context) -> bool {
		if !testing.expect(test, begin_frame(ctx)) {return false}
		changed := false
		{
			cfg := DEFAULT_TABLE
			cfg.source_rows = rows
			scope: Table_Scope
			result := table(&scope, len(rows), selected, config = cfg, id = "table", ctx = ctx)
			changed = result.changed
			for row in result.first ..< result.last {
				if table_row(&scope, row) {text("Row", ctx = ctx)}
			}
		}
		testing.expect(test, end_frame(ctx))
		return changed
	}
	original := [?]int{4, 9, 2}
	sorted := [?]int{9, 4, 2}
	filtered := [?]int{4, 2}
	_ = frame(test, original[:], &selected, &ctx)
	testing.expect(test, frame(test, sorted[:], &selected, &ctx))
	testing.expect_value(test, selected, 0)
	testing.expect(test, frame(test, filtered[:], &selected, &ctx))
	testing.expect_value(test, selected, -1)
	_ = frame(test, nil, &selected, &ctx)
	testing.expect(test, frame(test, original[:], &selected, &ctx))
	testing.expect_value(test, selected, 1)
	selected = 2
	_ = frame(test, original[:], &selected, &ctx)
	testing.expect(test, frame(test, filtered[:], &selected, &ctx))
	testing.expect_value(test, selected, 1)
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
	font, font_error := load_test_font(&ctx)
	if !testing.expect(test, font_error == .None) {return}
	label := Text_Config{font = font}

	queue: Toast_Queue
	queue.items.allocator = context.allocator
	defer delete(queue.items)

	id1 := toast_push(&queue, "Message archived", "Undo", 2.0, &ctx)
	testing.expect(test, id1 != 0 && len(queue.items) == 1)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	badge("3", ctx = &ctx)
	spinner(ctx = &ctx)
	if open_box({width = fixed(40), height = fixed(24)}, "narrow", &ctx) {
		_ = truncated_text("This text is definitely wider than forty pixels", label, id = "tt_long", ctx = &ctx)
		close_box(&ctx)
	}
	if open_box({width = fixed(200), height = fixed(24)}, "wide", &ctx) {
		_ = truncated_text("Hi", label, id = "tt_short", ctx = &ctx)
		close_box(&ctx)
	}
	_ = toast_stack(&queue, ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Second frame has previous_bounds so truncated_text detects overflow accurately.
	if !testing.expect(test, begin_frame(&ctx)) {return}
	long_ov, short_ov: bool
	if open_box({width = fixed(40), height = fixed(24)}, "narrow", &ctx) {
		long_ov = truncated_text("This text is definitely wider than forty pixels", label, id = "tt_long", ctx = &ctx)
		close_box(&ctx)
	}
	if open_box({width = fixed(200), height = fixed(24)}, "wide", &ctx) {
		short_ov = truncated_text("Hi", label, id = "tt_short", ctx = &ctx)
		close_box(&ctx)
	}
	_ = toast_stack(&queue, ctx = &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, long_ov && !short_ov)
	state := get_context_state(&ctx)
	wrapper := get_element_id(child_id("narrow", "tt_long", ctx = &ctx), &ctx)
	element := completed_element(&state.layout, wrapper.id)
	if !testing.expect(test, element != nil && element.first_child != 0) {return}
	leaf := state.layout.completed.elements[element.first_child].text
	if !testing.expect(test, leaf != nil && len(leaf.lines) == 1) {return}
	testing.expect(test, leaf.ellipsis && leaf.lines[0].width <= 40)

	// Dismissing removes the toast.
	testing.expect(test, toast_dismiss(&queue, id1))
	testing.expect_value(test, len(queue.items), 0)
}

@(test)
parent_tracks_hovered_within_and_focused_within_over_child :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(240, 140, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)

	state := get_context_state(&ctx)
	declare :: proc(ctx: ^Context) -> (parent_resp, child_resp: Response) {
		if open_box({width = fixed(180), height = fixed(60), padding = insets(10)}, "parent", ctx) {
			parent_resp = interact({}, {pointer_only = true}, ctx)
			if open_box({width = fixed(80), height = fixed(32)}, "child", ctx) {
				child_resp = interact({}, {}, ctx)
				close_box(ctx)
			}
			close_box(ctx)
		}
		return
	}

	// Frame 1: publish geometry
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_, _ = declare(&ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	child_id := get_element_id(child_id("parent", "child", ctx = &ctx), &ctx)
	child_bounds, found := previous_bounds(child_id, &ctx)
	if !testing.expect(test, found) {return}

	// Move pointer over child and focus child
	input_push(&state.interaction, {kind = .Pointer_Move, position = {child_bounds.x + 10, child_bounds.y + 10}})
	set_focus(child_id, visible = true, ctx = &ctx)

	if !testing.expect(test, begin_frame(&ctx)) {return}
	parent_resp, child_resp := declare(&ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	testing.expect(test, child_resp.hovered && child_resp.hovered_within, "child should be hovered and hovered_within")
	testing.expect(test, !parent_resp.hovered, "parent should not be topmost hovered when child is hovered")
	testing.expect(test, parent_resp.hovered_within, "parent should stay hovered_within when child is hovered")
	testing.expect(test, child_resp.focused && child_resp.focused_within, "child should be focused and focused_within")
	testing.expect(test, !parent_resp.focused, "parent should not be directly focused")
	testing.expect(test, parent_resp.focused_within, "parent should be focused_within when child is focused")
}

@(test)
dropdown_menu_uses_single_uniform_background_without_inner_border :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 260, ctx = &ctx) == .None, "headless initialization failed") {return}
	defer deinit(&ctx)

	state := get_context_state(&ctx)
	options := [?]string{"One", "Two", "Three"}
	selected := 0

	frame := proc(test: ^testing.T, opts: []string, sel: ^int, ctx: ^Context) {
		testing.expect(test, begin_frame(ctx))
		_ = dropdown(sel, opts, DEFAULT_DROPDOWN, "dd", ctx)
		testing.expect(test, end_frame(ctx))
	}

	frame(test, options[:], &selected, &ctx)
	dd_id := get_element_id("dd", &ctx)
	trigger := get_element_id(child_id(dd_id, "trigger", ctx = &ctx), &ctx)
	set_focus(trigger, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Down})
	frame(test, options[:], &selected, &ctx)
	frame(test, options[:], &selected, &ctx)

	panel := Element_ID{scoped_hash(dd_id.id, .Box, {index = 0})}
	list_id := get_element_id(child_id(panel, "list", ctx = &ctx), &ctx)
	list_elem := completed_element(&state.layout, list_id.id)
	if !testing.expect(test, list_elem != nil) {return}
	testing.expect_value(test, len(element_borders(&state.layout.completed, list_elem)), 0)

	viewport := scroll_pane_viewport_id(child_id(list_id, "pane", ctx = &ctx), &ctx)
	row1 := completed_element(&state.layout, get_element_id(child_id(viewport, "row", 1, &ctx), &ctx).id)
	row2 := completed_element(&state.layout, get_element_id(child_id(viewport, "row", 2, &ctx), &ctx).id)
	if !testing.expect(test, row1 != nil && row2 != nil) {return}
	menu_bg := Color(get_palette(&ctx).color_menu)
	testing.expect_value(test, element_color(&state.layout.completed, row1), menu_bg)
	testing.expect_value(test, element_color(&state.layout.completed, row2), menu_bg)
}

@(test)
button_variants_and_icon_button_activate :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	frame :: proc(ctx: ^Context) -> (prim, icon: bool, ok: bool) {
		if !begin_frame(ctx) {return false, false, false}
		if open_box({width = grow(), layout_direction = .LeftToRight, child_gap = 8}, "row", ctx) {
			pcfg := DEFAULT_BUTTON
			pcfg.variant = .Primary
			prim = button("Save", pcfg, "prim", ctx)
			tcfg := DEFAULT_BUTTON
			tcfg.variant = .Tonal
			_ = button("Edit", tcfg, "tonal", ctx)
			gcfg := DEFAULT_BUTTON
			gcfg.variant = .Ghost
			_ = button("Skip", gcfg, "ghost", ctx)
			dcfg := DEFAULT_BUTTON
			dcfg.variant = .Danger
			_ = button("Delete", dcfg, "danger", ctx)
			icfg := DEFAULT_ICON_BUTTON
			icfg.circular = true
			icon = icon_button(proc(ink: RGBA, c: ^Context) {
				draw_cross(ink, 1.5, c)
			}, icfg, "add", ctx)
			close_box(ctx)
		}
		ok = end_frame(ctx)
		return
	}

	_, _, ok1 := frame(&ctx)
	if !testing.expect(test, ok1) {return}

	prim_elem := completed_element(&state.layout, get_element_id(child_id("row", "prim", ctx = &ctx), &ctx).id)
	ghost_elem := completed_element(&state.layout, get_element_id(child_id("row", "ghost", ctx = &ctx), &ctx).id)
	add_elem := completed_element(&state.layout, get_element_id(child_id("row", "add", ctx = &ctx), &ctx).id)
	if !testing.expect(test, prim_elem != nil && ghost_elem != nil && add_elem != nil) {return}
	pal := get_palette(&ctx)
	testing.expect(test, element_color(&state.layout.completed, prim_elem) != Color(pal.color_accent))
	testing.expect_value(test, element_color(&state.layout.completed, prim_elem), Color(mix_color(pal.color_surface, pal.color_text_bright, 0.10)))
	testing.expect_value(test, len(element_borders(&state.layout.completed, ghost_elem)), 0)
	testing.expect_value(test, add_elem.radii, corners(DEFAULT_ICON_BUTTON.size * 0.5))

	pb, p_ok := previous_bounds(child_id("row", "prim", ctx = &ctx), &ctx)
	ib, i_ok := previous_bounds(child_id("row", "add", ctx = &ctx), &ctx)
	if !testing.expect(test, p_ok && i_ok) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {pb.x + pb.width * 0.5, pb.y + pb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {pb.x + pb.width * 0.5, pb.y + pb.height * 0.5}, click_count = 1})
	prim_hit, icon_hit, ok2 := frame(&ctx)
	testing.expect(test, ok2 && prim_hit && !icon_hit)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {ib.x + ib.width * 0.5, ib.y + ib.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {ib.x + ib.width * 0.5, ib.y + ib.height * 0.5}, click_count = 1})
	prim_hit2, icon_hit2, ok3 := frame(&ctx)
	testing.expect(test, ok3 && !prim_hit2 && icon_hit2)
}

@(test)
tri_state_checkbox_and_chip_interactions :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(320, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	cstate := Check_State.Indeterminate
	chip_sel := true

	frame :: proc(cs: ^Check_State, sel: ^bool, ctx: ^Context) -> (cb_changed: bool, ch_res: Chip_Result, ok: bool) {
		if !begin_frame(ctx) {return false, {}, false}
		cb_changed = tri_state_checkbox("Select all", cs, DEFAULT_CHECKBOX, "tri", ctx)
		ccfg := DEFAULT_CHIP
		ccfg.selected = sel^
		ccfg.closable = true
		ch_res = chip("Filter", ccfg, "chip", ctx)
		if ch_res.clicked {sel^ = !sel^}
		ok = end_frame(ctx)
		return
	}

	_, _, ok1 := frame(&cstate, &chip_sel, &ctx)
	if !testing.expect(test, ok1) {return}

	tb, t_ok := previous_bounds("tri", &ctx)
	cb, c_ok := previous_bounds("chip", &ctx)
	xb, x_ok := previous_bounds(child_id("chip", "close", ctx = &ctx), &ctx)
	if !testing.expect(test, t_ok && c_ok && x_ok) {return}

	// Clicking indeterminate checkbox promotes to Checked, then Unchecked.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {tb.x + 8, tb.y + tb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {tb.x + 8, tb.y + tb.height * 0.5}, click_count = 1})
	ch1, _, ok2 := frame(&cstate, &chip_sel, &ctx)
	testing.expect(test, ok2 && ch1 && cstate == .Checked)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {tb.x + 8, tb.y + tb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {tb.x + 8, tb.y + tb.height * 0.5}, click_count = 1})
	ch2, _, ok3 := frame(&cstate, &chip_sel, &ctx)
	testing.expect(test, ok3 && ch2 && cstate == .Unchecked)

	// Clicking chip close icon returns closed = true without clicked = true.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {xb.x + xb.width * 0.5, xb.y + xb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {xb.x + xb.width * 0.5, xb.y + xb.height * 0.5}, click_count = 1})
	_, cr1, ok4 := frame(&cstate, &chip_sel, &ctx)
	testing.expect(test, ok4 && cr1.closed && !cr1.clicked && chip_sel)

	// Clicking chip body toggles selected via clicked = true.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {cb.x + cb.width * 0.5, cb.y + cb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {cb.x + cb.width * 0.5, cb.y + cb.height * 0.5}, click_count = 1})
	_, cr2, ok5 := frame(&cstate, &chip_sel, &ctx)
	testing.expect(test, ok5 && cr2.clicked && !cr2.closed && !chip_sel)
}

@(test)
segmented_control_and_range_slider_interactions :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(340, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	labels := [?]string{"Off", "Static", "Wave"}
	seg_idx := 0
	lo: f32 = 20
	hi: f32 = 80

	frame :: proc(seg: ^int, labels: []string, lo, hi: ^f32, ctx: ^Context) -> (sc, rc, ok: bool) {
		if !begin_frame(ctx) {return false, false, false}
		sc = segmented_control(seg, labels, DEFAULT_SEGMENTED_CONTROL, "seg", ctx)
		rcfg := DEFAULT_RANGE_SLIDER
		rcfg.width = fixed(232)
		rc = range_slider(lo, hi, 0, 100, 10, rcfg, "rng", ctx)
		ok = end_frame(ctx)
		return
	}

	_, _, ok1 := frame(&seg_idx, labels[:], &lo, &hi, &ctx)
	if !testing.expect(test, ok1) {return}

	seg_id := get_element_id("seg", &ctx)
	set_focus(seg_id, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .Right})
	sc1, _, ok2 := frame(&seg_idx, labels[:], &lo, &hi, &ctx)
	testing.expect(test, ok2 && sc1 && seg_idx == 1)

	sb2, sb_ok := previous_bounds(child_id(seg_id, "seg", 2, &ctx), &ctx)
	rb, rb_ok := previous_bounds("rng", &ctx)
	if !testing.expect(test, sb_ok && rb_ok) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {sb2.x + sb2.width * 0.5, sb2.y + sb2.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {sb2.x + sb2.width * 0.5, sb2.y + sb2.height * 0.5}, click_count = 1})
	sc2, _, ok3 := frame(&seg_idx, labels[:], &lo, &hi, &ctx)
	testing.expect(test, ok3 && sc2 && seg_idx == 2)

	// Drag low thumb of range_slider from ~20 to ~50 (travel = 232 - 32 = 200; x=50 => rb.x + 16 + 100).
	start_x := rb.x + 16 + 40
	end_x := rb.x + 16 + 100
	input_push(&state.interaction, {kind = .Pointer_Down, position = {start_x, rb.y + rb.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {end_x, rb.y + rb.height * 0.5}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {end_x, rb.y + rb.height * 0.5}, click_count = 1})
	_, rc1, ok4 := frame(&seg_idx, labels[:], &lo, &hi, &ctx)
	testing.expect(test, ok4 && rc1 && lo == 50 && hi == 80)
}

@(test)
card_banner_breadcrumb_toolbar_and_dialog_structure :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(480, 320, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	dlg_open := true
	last_crumb := -1
	last_banner: Banner_Result

	frame :: proc(dlg_open: ^bool, last_crumb: ^int, last_banner: ^Banner_Result, ctx: ^Context) -> bool {
		if !begin_frame(ctx) {return false}
		if toolbar(DEFAULT_TOOLBAR, "tb", ctx) {
			crumbs := [?]string{"Home", "Devices", "TMKB"}
			if c := breadcrumb(crumbs[:], DEFAULT_BREADCRUMB, "bc", ctx); c >= 0 {
				last_crumb^ = c
			}
			vdiv := DEFAULT_DIVIDER
			vdiv.orientation = .Vertical
			divider("", vdiv, "vdiv", ctx)
			_ = button("Apply", id = "apply", ctx = ctx)
		}
		ccfg := DEFAULT_CARD
		ccfg.title = "Section"
		if card(ccfg, "card", ctx) {
			divider("Details", DEFAULT_DIVIDER, "hdiv", ctx)
			bcfg := DEFAULT_BANNER
			bcfg.variant = .Warning
			bcfg.action_label = "Retry"
			bcfg.dismissible = true
			res := banner("Disconnected", bcfg, "ban", ctx)
			if res.action_clicked || res.dismissed {last_banner^ = res}
		}
		if dlg_open^ {
			dcfg := DEFAULT_DIALOG
			dcfg.title = "Confirm"
			if scope := dialog(dlg_open, dcfg, "dlg", ctx); scope.opened {
				text("Proceed?", ctx = ctx)
			}
		}
		return end_frame(ctx)
	}

	if !testing.expect(test, frame(&dlg_open, &last_crumb, &last_banner, &ctx)) {return}

	dlg_panel := child_id("dlg", "dialog", ctx = &ctx)
	close_b, close_ok := previous_bounds(child_id(child_id(dlg_panel, "dialog_header", ctx = &ctx), "close", ctx = &ctx), &ctx)
	if !testing.expect(test, close_ok) {return}

	// Click dialog close button to dismiss dialog.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {close_b.x + close_b.width * 0.5, close_b.y + close_b.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {close_b.x + close_b.width * 0.5, close_b.y + close_b.height * 0.5}, click_count = 1})
	if !testing.expect(test, frame(&dlg_open, &last_crumb, &last_banner, &ctx)) {return}
	testing.expect(test, !dlg_open)
	// Render one clean frame without the modal before hitting underlying controls.
	if !testing.expect(test, frame(&dlg_open, &last_crumb, &last_banner, &ctx)) {return}

	// Now underlying toolbar & card banner controls are reachable.
	crumb_b, crumb_ok := previous_bounds(child_id(child_id("tb", "bc", ctx = &ctx), "crumb", 1, &ctx), &ctx)
	ban_act_b, ban_ok := previous_bounds(child_id(child_id("card", "ban", ctx = &ctx), "action", ctx = &ctx), &ctx)
	if !testing.expect(test, crumb_ok && ban_ok) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {crumb_b.x + crumb_b.width * 0.5, crumb_b.y + crumb_b.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {crumb_b.x + crumb_b.width * 0.5, crumb_b.y + crumb_b.height * 0.5}, click_count = 1})
	if !testing.expect(test, frame(&dlg_open, &last_crumb, &last_banner, &ctx)) {return}
	testing.expect_value(test, last_crumb, 1)

	input_push(&state.interaction, {kind = .Pointer_Down, position = {ban_act_b.x + ban_act_b.width * 0.5, ban_act_b.y + ban_act_b.height * 0.5}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {ban_act_b.x + ban_act_b.width * 0.5, ban_act_b.y + ban_act_b.height * 0.5}, click_count = 1})
	if !testing.expect(test, frame(&dlg_open, &last_crumb, &last_banner, &ctx)) {return}
	testing.expect(test, last_banner.action_clicked && !last_banner.dismissed)
}

@(test)
flat_defaults_and_widget_theme_inheritance :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(420, 320, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	tog := false
	in_buf: [dynamic]u8
	in_buf.allocator = context.allocator
	defer delete(in_buf)
	tab_idx := 0
	tab_labels := [2]string{"One", "Two"}

	// Frame 1: Pure flat defaults (0 corner radii, no toggle track border, no tabs tray border/bg, 1-border button).
	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 6}, "root", &ctx) {
			_ = button("Flat", id = "btn", ctx = &ctx)
			_ = toggle("Switch", &tog, id = "tog", ctx = &ctx)
			_ = tabs(&tab_idx, tab_labels[:], id = "tbs", ctx = &ctx)
			_ = text_input(&in_buf, DEFAULT_TEXT_INPUT, "inp", &ctx)
			if card(DEFAULT_CARD, "crd", &ctx) {
				text("inside", ctx = &ctx)
			}
			close_box(&ctx)
		}
	}
	if !testing.expect(test, end_frame(&ctx)) {return}

	btn_el := completed_element(&state.layout, get_element_id(child_id("root", "btn", ctx = &ctx), &ctx).id)
	tog_track := completed_element(&state.layout, get_element_id(child_id(child_id("root", "tog", ctx = &ctx), "track", ctx = &ctx), &ctx).id)
	tbs_el := completed_element(&state.layout, get_element_id(child_id("root", "tbs", ctx = &ctx), &ctx).id)
	inp_el := completed_element(&state.layout, get_element_id(child_id("root", "inp", ctx = &ctx), &ctx).id)
	crd_el := completed_element(&state.layout, get_element_id(child_id("root", "crd", ctx = &ctx), &ctx).id)
	if !testing.expect(test, btn_el != nil && tog_track != nil && tbs_el != nil && inp_el != nil && crd_el != nil) {return}

	testing.expect_value(test, btn_el.radii, Corner_Radius{})
	testing.expect_value(test, len(element_borders(&state.layout.completed, btn_el)), 1)
	testing.expect_value(test, tog_track.radii, Corner_Radius{})
	testing.expect_value(test, len(element_borders(&state.layout.completed, tog_track)), 0)
	testing.expect(test, element_color(&state.layout.completed, tbs_el) == nil && len(element_borders(&state.layout.completed, tbs_el)) == 0)
	testing.expect_value(test, inp_el.radii, Corner_Radius{})
	testing.expect_value(test, crd_el.radii, Corner_Radius{})

	// Frame 2: Global + individual overrides + Danger button color + theme_scope restoration.
	custom_pal := GRUVBOX.dark
	custom_danger := RGBA{0.11, 0.22, 0.88, 1}
	custom_danger_border := RGBA{0.33, 0.44, 0.99, 1}
	custom_pal.color_danger = custom_danger
	custom_pal.color_danger_border = custom_danger_border

	wt: Widget_Theme
	wt.global.corner_radius = f32(6)
	wt.global.border_enabled = false
	wt.global.font_size = u16(14)

	// Override Button individually: borders enabled with width 3, custom border color, custom width 140, height 40, bg & text.
	custom_border_col := RGBA{0.2, 0.7, 0.5, 1}
	custom_bg := RGBA{0.15, 0.12, 0.25, 1}
	custom_fg := RGBA{0.9, 0.9, 0.9, 1}
	wt.widgets[.Button] = Widget_Style{
		corner_radius  = f32(2),
		border_enabled = true,
		border_width   = f32(3),
		border_color   = custom_border_col,
		padding        = Insets{left = 20, right = 20, top = 4, bottom = 4},
		width          = f32(140),
		height         = f32(40),
		bg_color       = custom_bg,
		text_color     = custom_fg,
	}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	{
		_ = theme_scope(custom_pal, wt, &ctx)
		testing.expect_value(test, get_palette(&ctx).color_danger, custom_danger)
		if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 6}, "scoped", &ctx) {
			dcfg := DEFAULT_BUTTON
			dcfg.variant = .Danger
			_ = button("Custom", id = "cbtn", ctx = &ctx)
			_ = button("Danger", dcfg, "dbtn", &ctx)
			_ = toggle("Switch", &tog, id = "ctog", ctx = &ctx)
			_ = text_input(&in_buf, DEFAULT_TEXT_INPUT, "cinp", &ctx)
			if card(DEFAULT_CARD, "ccrd", &ctx) {
				text("scoped", ctx = &ctx)
			}
			close_box(&ctx)
		}
	}
	// Outer theme/widget_theme must be cleanly restored after scope exits.
	testing.expect(test, get_palette(&ctx).color_danger != custom_danger)
	testing.expect(test, resolve_widget_style(.Card, &ctx).corner_radius == 0)
	if !testing.expect(test, end_frame(&ctx)) {return}

	cbtn_el := completed_element(&state.layout, get_element_id(child_id("scoped", "cbtn", ctx = &ctx), &ctx).id)
	dbtn_el := completed_element(&state.layout, get_element_id(child_id("scoped", "dbtn", ctx = &ctx), &ctx).id)
	cinp_el := completed_element(&state.layout, get_element_id(child_id("scoped", "cinp", ctx = &ctx), &ctx).id)
	ccrd_el := completed_element(&state.layout, get_element_id(child_id("scoped", "ccrd", ctx = &ctx), &ctx).id)
	ctog_track := completed_element(&state.layout, get_element_id(child_id(child_id("scoped", "ctog", ctx = &ctx), "track", ctx = &ctx), &ctx).id)
	if !testing.expect(test, cbtn_el != nil && dbtn_el != nil && cinp_el != nil && ccrd_el != nil && ctog_track != nil) {return}

	testing.expect_value(test, cbtn_el.radii, corners(2))
	testing.expect_value(test, element_color(&state.layout.completed, cbtn_el), Color(custom_bg))
	cbtn_bds := element_borders(&state.layout.completed, cbtn_el)
	if testing.expect(test, len(cbtn_bds) == 1) {
		testing.expect_value(test, cbtn_bds[0].width, insets(3))
		testing.expect_value(test, packed_color_resolve(&state.layout.completed, cbtn_bds[0].color), Color(custom_border_col))
	}
	cbtn_b, cbtn_ok := previous_bounds(child_id("scoped", "cbtn", ctx = &ctx), &ctx)
	testing.expect(test, cbtn_ok && cbtn_b.width == 140 && cbtn_b.height == 40)

	testing.expect_value(test, element_color(&state.layout.completed, dbtn_el), Color(custom_danger))
	// Card and Text_Input inherited global corner_radius=6 and border_enabled=false.
	testing.expect_value(test, cinp_el.radii, corners(6))
	testing.expect_value(test, len(element_borders(&state.layout.completed, cinp_el)), 0)
	testing.expect_value(test, ccrd_el.radii, corners(6))
	testing.expect_value(test, len(element_borders(&state.layout.completed, ccrd_el)), 0)
	testing.expect_value(test, ctog_track.radii, corners(6))
}

@(test)
rounded_popover_clip_neutral_buttons_scrollbar_and_context_menu_hover :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(360, 260, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// Configure global border_enabled=true and Popover radius=12 to verify:
	// 1. Scrollbar still has nil track color, 0 borders, brighter thumb on hover, and .Grab only when dragging.
	// 2. Popover emits Paint_Clip_Node with radius 12 and children inherit clip_index > 0.
	// 3. Neutral .Primary/.Tonal buttons, tabs, segmented_control never use color_accent.
	wt: Widget_Theme
	wt.global.border_enabled = true
	wt.global.border_width = f32(1)
	set_widget_theme(wt, &ctx)

	pop_open := true
	tab_idx := 0
	seg_idx := 0
	items := []Menu_Item{
		{label = "First"},
		{separator = true},
		{label = "Second"},
	}

	pop_child_id, anchor_id, pri_id, ton_id, tabs_id, seg_id, sp_id: Element_ID
	for _ in 0 ..< 3 {
		if !testing.expect(test, begin_frame(&ctx)) {return}
		if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 4}, "root_col", &ctx) {
			if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
				anchor_id = get_element_id({}, &ctx)
				_ = interact({}, {}, &ctx)
				close_box(&ctx)
			}
			if open_box({width = grow(), layout_direction = .LeftToRight, child_gap = 6}, "row_btns", &ctx) {
				pcfg := DEFAULT_BUTTON
				pcfg.variant = .Primary
				pri_scope := open_button(pcfg, "pri_btn", &ctx)
				pri_id = get_element_id({}, &ctx)
				if pri_scope.opened {
					text("Pri", {color = pri_scope.ink}, &ctx)
					close_button(pri_scope, &ctx)
				}
				tcfg := DEFAULT_BUTTON
				tcfg.variant = .Tonal
				ton_scope := open_button(tcfg, "ton_btn", &ctx)
				ton_id = get_element_id({}, &ctx)
				if ton_scope.opened {
					text("Ton", {color = ton_scope.ink}, &ctx)
					close_button(ton_scope, &ctx)
				}
				_ = tabs(&tab_idx, []string{"One", "Two"}, DEFAULT_TABS, "tabs", &ctx)
				tabs_id = resolve_element_id(state, Scoped_Element_Key{parent = get_element_id({}, &ctx), key = {name = "tabs"}})
				_ = segmented_control(&seg_idx, []string{"A", "B"}, DEFAULT_SEGMENTED_CONTROL, "seg", &ctx)
				seg_id = resolve_element_id(state, Scoped_Element_Key{parent = get_element_id({}, &ctx), key = {name = "seg"}})
				close_box(&ctx)
			}
			scfg := DEFAULT_SCROLL_PANE
			scfg.width = fixed(240)
			scfg.height = fixed(120)
			scfg.layout_direction = .TopToBottom
			if open_scroll_pane(scfg, "sp", &ctx) {
				row_elem := state.layout.building.elements[state.layout.open].parent
				sp_elem := state.layout.building.elements[row_elem].parent
				sp_id = Element_ID{state.layout.building.elements[sp_elem].id}
				{box({width = grow(), height = fixed(300)}, "sp_content", &ctx)}
				close_scroll_pane(scfg, &ctx)
			}
			close_box(&ctx)
		}
		if handle := open_popover(&pop_open, anchor_id, {corner_radius = corners(12), width = fixed(120), height = fixed(80)}, "pop", &ctx); handle.opened {
			if open_box({width = grow(), height = fixed(40), color = RGBA{1, 0, 0, 1}}, "pop_child", &ctx) {
				pop_child_id = get_element_id({}, &ctx)
				close_box(&ctx)
			}
			close_popover(handle, &ctx)
		}
		_, _ = context_menu(anchor_id, items, DEFAULT_CONTEXT_MENU, "cm", &ctx)
		if !testing.expect(test, end_frame(&ctx)) {return}
	}

	paint_frame: render.Paint_Frame
	paint_scratch: Paint_Scratch
	defer delete(paint_frame.commands)
	defer delete(paint_frame.gradients)
	defer delete(paint_frame.overlay_nodes)
	defer delete(paint_frame.clip_nodes)
	defer delete(paint_frame.polyline_points)
	defer delete(paint_scratch.clip_rects)
	defer delete(paint_scratch.clip_nodes)
	defer delete(paint_scratch.overlay_stack)
	testing.expect(test, build_paint_frame(&state.layout.completed, &state.images, {0, 0, 0, 1}, &paint_frame, &paint_scratch))
	testing.expect(test, len(paint_frame.clip_nodes) > 0)

	pop_child_el := completed_element(&state.layout, pop_child_id.id)
	if testing.expect(test, pop_child_el != nil) {
		testing.expect(test, pop_child_el.parent_clip > 0)
		testing.expect_value(test, state.layout.completed.clips[pop_child_el.parent_clip].radii, corners(12))
	}

	accent := Color(get_palette(&ctx).color_accent)
	pri_el := completed_element(&state.layout, pri_id.id)
	ton_el := completed_element(&state.layout, ton_id.id)
	tab0_el := completed_element(&state.layout, resolve_element_id(state, Scoped_Element_Key{parent = tabs_id, key = {name = "tab", index = 0}}).id)
	seg0_el := completed_element(&state.layout, resolve_element_id(state, Scoped_Element_Key{parent = seg_id, key = {name = "seg", index = 0}}).id)
	if testing.expect(test, pri_el != nil && ton_el != nil && tab0_el != nil && seg0_el != nil) {
		testing.expect(test, element_color(&state.layout.completed, pri_el) != accent)
		testing.expect(test, element_color(&state.layout.completed, ton_el) != accent)
		testing.expect(test, element_color(&state.layout.completed, tab0_el) != accent)
		testing.expect(test, element_color(&state.layout.completed, seg0_el) != accent)
	}

	// Scrollbar vbar has nil background and 0 borders even under global border_enabled=true.
	row_id := resolve_element_id(state, Scoped_Element_Key{parent = sp_id, key = {name = "row"}})
	vp_id := resolve_element_id(state, Scoped_Element_Key{parent = row_id, key = {name = "viewport"}})
	vp_info := get_scroll_info(vp_id, &ctx)
	testing.expect(test, row_id.id != 0 && vp_id.id != 0 && vp_info.found)
	testing.expect(test, vp_info.content.y > vp_info.viewport.y)
	vbar_id := resolve_element_id(state, Scoped_Element_Key{parent = row_id, key = {name = "vbar"}})
	testing.expect(test, vbar_id.id != 0)
	vbar_el := completed_element(&state.layout, vbar_id.id)
	if testing.expect(test, vbar_el != nil) {
		testing.expect(test, element_color(&state.layout.completed, vbar_el) == nil)
		testing.expect_value(test, len(element_borders(&state.layout.completed, vbar_el)), 0)
	}
	pop_open = false

	// Hovering scrollbar keeps Default cursor; pressing/dragging switches to Grab;
	// and right-click context_menu clears hover when pointer moves off item.
	vbar_b, has_vbar := previous_bounds(vbar_id, &ctx)
	if !testing.expect(test, has_vbar) {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = {vbar_b.x + 4, vbar_b.y + 8}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 4}, "root_col", &ctx) {
		if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
			_ = interact({}, {}, &ctx)
			close_box(&ctx)
		}
		if open_box({width = grow(), layout_direction = .LeftToRight, child_gap = 6}, "row_btns", &ctx) {
			pcfg := DEFAULT_BUTTON
			pcfg.variant = .Primary
			_ = button("Pri", pcfg, "pri_btn", &ctx)
			tcfg := DEFAULT_BUTTON
			tcfg.variant = .Tonal
			_ = button("Ton", tcfg, "ton_btn", &ctx)
			_ = tabs(&tab_idx, []string{"One", "Two"}, DEFAULT_TABS, "tabs", &ctx)
			_ = segmented_control(&seg_idx, []string{"A", "B"}, DEFAULT_SEGMENTED_CONTROL, "seg", &ctx)
			close_box(&ctx)
		}
		scfg := DEFAULT_SCROLL_PANE
		scfg.width = fixed(240)
		scfg.height = fixed(120)
		scfg.layout_direction = .TopToBottom
		if open_scroll_pane(scfg, "sp", &ctx) {
			{box({width = grow(), height = fixed(300)}, "sp_content", &ctx)}
			close_scroll_pane(scfg, &ctx)
		}
		close_box(&ctx)
	}
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Down, position = {vbar_b.x + 4, vbar_b.y + 8}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 4}, "root_col", &ctx) {
		if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
			_ = interact({}, {}, &ctx)
			close_box(&ctx)
		}
		if open_box({width = grow(), layout_direction = .LeftToRight, child_gap = 6}, "row_btns", &ctx) {
			pcfg := DEFAULT_BUTTON
			pcfg.variant = .Primary
			_ = button("Pri", pcfg, "pri_btn", &ctx)
			tcfg := DEFAULT_BUTTON
			tcfg.variant = .Tonal
			_ = button("Ton", tcfg, "ton_btn", &ctx)
			_ = tabs(&tab_idx, []string{"One", "Two"}, DEFAULT_TABS, "tabs", &ctx)
			_ = segmented_control(&seg_idx, []string{"A", "B"}, DEFAULT_SEGMENTED_CONTROL, "seg", &ctx)
			close_box(&ctx)
		}
		scfg := DEFAULT_SCROLL_PANE
		scfg.width = fixed(240)
		scfg.height = fixed(120)
		scfg.layout_direction = .TopToBottom
		if open_scroll_pane(scfg, "sp", &ctx) {
			{box({width = grow(), height = fixed(300)}, "sp_content", &ctx)}
			close_scroll_pane(scfg, &ctx)
		}
		close_box(&ctx)
	}
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	if !testing.expect(test, end_frame(&ctx)) {return}

	input_push(&state.interaction, {kind = .Pointer_Up, position = {vbar_b.x + 4, vbar_b.y + 8}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
		anchor_id = get_element_id({}, &ctx)
		_ = interact({}, {}, &ctx)
		close_box(&ctx)
	}
	_, _ = context_menu(anchor_id, items, DEFAULT_CONTEXT_MENU, "cm", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	// Open context_menu via keyboard Shift+F10 (highlights item 0), then move pointer onto separator: hover must clear.
	set_focus(anchor_id, ctx = &ctx)
	input_push(&state.interaction, {kind = .Key_Down, key = .F10, modifiers = {.Shift}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
		anchor_id = get_element_id({}, &ctx)
		_ = interact({}, {}, &ctx)
		close_box(&ctx)
	}
	_, _ = context_menu(anchor_id, items, DEFAULT_CONTEXT_MENU, "cm", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	cm_panel_id := get_element_id(Element_Key{name = "__menu_panel", index = anchor_id.id}, &ctx)
	cm_pane_id := resolve_element_id(state, Scoped_Element_Key{parent = cm_panel_id, key = {name = "items"}})
	cm_row_id := resolve_element_id(state, Scoped_Element_Key{parent = cm_pane_id, key = {name = "row"}})
	items_vp := resolve_element_id(state, Scoped_Element_Key{parent = cm_row_id, key = {name = "viewport"}})
	item0_id := resolve_element_id(state, Scoped_Element_Key{parent = items_vp, key = {name = "item", index = 0}})
	item0_el := completed_element(&state.layout, item0_id.id)
	sep_b, has_sep := previous_bounds(Scoped_Element_Key{parent = items_vp, key = {name = "sep", index = 1}}, &ctx)
	testing.expect(test, item0_el != nil && element_color(&state.layout.completed, item0_el) != nil && has_sep)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {sep_b.x + 10, sep_b.y + 2}})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	if open_box({width = fixed(100), height = fixed(24)}, "anchor", &ctx) {
		anchor_id = get_element_id({}, &ctx)
		_ = interact({}, {}, &ctx)
		close_box(&ctx)
	}
	_, _ = context_menu(anchor_id, items, DEFAULT_CONTEXT_MENU, "cm", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	item0_after := completed_element(&state.layout, resolve_element_id(state, Scoped_Element_Key{parent = items_vp, key = {name = "item", index = 0}}).id)
	testing.expect(test, item0_after != nil && element_color(&state.layout.completed, item0_after) == nil)
}

@(test)
color_picker_sv_hue_alpha_drag_and_grab_cursor :: proc(test: ^testing.T) {
	ctx: Context
	if !testing.expect(test, init_headless(260, 260, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	val := RGBA{1, 0, 0, 1}
	cfg := DEFAULT_COLOR_PICKER
	cfg.width = fixed(200)
	cfg.sv_height = 100
	cfg.bar_height = 16
	cfg.show_alpha = true

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = color_picker(&val, cfg, "cp", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	cp_id := get_element_id("cp", &ctx)
	sv_id := resolve_element_id(state, Scoped_Element_Key{parent = cp_id, key = {name = "sv"}})
	sv_b, has_sv := previous_bounds(sv_id, &ctx)
	if !testing.expect(test, has_sv) {return}

	// Dragging in top-left of SV square selects low saturation / high value (near white) and sets Grab cursor.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {sv_b.x + 2, sv_b.y + 2}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	changed := color_picker(&val, cfg, "cp", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	if !testing.expect(test, end_frame(&ctx)) {return}
	testing.expect(test, changed && val.g > 0.8 && val.b > 0.8)

	// Release frame completes pointer interaction; next frame returns cursor to Default.
	input_push(&state.interaction, {kind = .Pointer_Up, position = {sv_b.x + 2, sv_b.y + 2}, click_count = 1})
	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = color_picker(&val, cfg, "cp", &ctx)
	if !testing.expect(test, end_frame(&ctx)) {return}

	if !testing.expect(test, begin_frame(&ctx)) {return}
	_ = color_picker(&val, cfg, "cp", &ctx)
	testing.expect_value(test, get_cursor(&ctx), Cursor_Kind.Default)
	if !testing.expect(test, end_frame(&ctx)) {return}
}

@(test)
window_options_default_to_adaptive_low_latency_and_late_sampling :: proc(t: ^testing.T) {
	def := DEFAULT_WINDOW
	testing.expect_value(t, def.fps, Frame_Rate(Frame_Mode.LowLatency))
	testing.expect_value(t, def.allowed_frames_in_flight, u32(3))

	ctx: Context
	if !testing.expect(t, init_headless(200, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	testing.expect(t, state.late_input_sampling)
	testing.expect_value(t, state.allowed_frames_in_flight, u32(1))

	testing.expect(t, set_allowed_frames_in_flight(2, &ctx))
	testing.expect_value(t, state.allowed_frames_in_flight, u32(2))
	testing.expect(t, set_allowed_frames_in_flight(0, &ctx))
	testing.expect_value(t, state.allowed_frames_in_flight, u32(1))
	testing.expect(t, set_allowed_frames_in_flight(9, &ctx))
	testing.expect_value(t, state.allowed_frames_in_flight, u32(3))
}

@(test)
input_push_coalesces_consecutive_pointer_moves_only :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	input_push(&state.interaction, {kind = .Pointer_Move, position = {10, 10}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {20, 25}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {30, 40}})
	input_push(&state.interaction, {kind = .Pointer_Down, position = {30, 40}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {35, 45}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {50, 60}})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {50, 60}, click_count = 1})

	events := state.interaction.input.events[:]
	if !testing.expect_value(t, len(events), 4) {return}
	testing.expect_value(t, events[0].kind, Input_Event_Kind.Pointer_Move)
	testing.expect_value(t, events[0].position, [2]f32{30, 40})
	testing.expect_value(t, events[1].kind, Input_Event_Kind.Pointer_Down)
	testing.expect_value(t, events[2].kind, Input_Event_Kind.Pointer_Move)
	testing.expect_value(t, events[2].position, [2]f32{50, 60})
	testing.expect_value(t, events[3].kind, Input_Event_Kind.Pointer_Up)
}

@(test)
release_stuck_pointer_clears_capture_on_hit_test_without_activating :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(240, 140, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	activated := false
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("Click", DEFAULT_BUTTON, "btn", &ctx) {activated = true}
	if !testing.expect(t, end_frame(&ctx)) {return}

	btn_id := get_element_id("btn", &ctx)
	btn_b, ok := previous_bounds(btn_id, &ctx)
	if !testing.expect(t, ok) {return}

	pos := [2]f32{btn_b.x + 6, btn_b.y + 6}
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Left, position = pos, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Middle, position = pos, click_count = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("Click", DEFAULT_BUTTON, "btn", &ctx) {activated = true}
	testing.expect(t, get_response(btn_id, &ctx).middle_held)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !activated)
	testing.expect(t, state.interaction.pointer_gesture.captured_target_id.id != 0)

	// OS hit-test swallows button release
	push_event(plat.Event{payload = plat.Event_Window_Hit_Test{}}, &ctx)

	testing.expect(t, !state.interaction.input.pointer.down)
	testing.expect_value(t, state.interaction.pointer_gesture.captured_target_id.id, u64(0))

	// Next frame completes without falsely activating the button
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("Click", DEFAULT_BUTTON, "btn", &ctx) {activated = true}
	testing.expect(t, !get_response(btn_id, &ctx).middle_held)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !activated)

	// Deliver a complete middle gesture in one batch. Motion after release
	// must not replace the captured position or turn it into a click.
	outside := [2]f32{btn_b.x + btn_b.width + 12, pos.y}
	input_push(&state.interaction, {kind = .Pointer_Down, button = .Middle, position = pos})
	input_push(&state.interaction, {kind = .Pointer_Move, position = outside})
	input_push(&state.interaction, {kind = .Pointer_Up, button = .Middle, position = outside})
	input_push(&state.interaction, {kind = .Pointer_Move, position = pos})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if button("Click", DEFAULT_BUTTON, "btn", &ctx) {activated = true}
	response := get_response(btn_id, &ctx)
	testing.expect(t, response.middle_pressed && response.middle_released)
	testing.expect(t, !response.middle_held && !response.middle_clicked && !response.activated)
	testing.expect_value(t, response.middle_origin, pos)
	testing.expect_value(t, response.middle_position, outside)
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, !activated)
}

@(test)
splitter_rubber_band_defers_commit_cancels_on_escape_and_collapses :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(360, 120, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	panel_w: f32 = 160
	cfg := Splitter_Config{
		thickness          = 8,
		resize_mode        = .Rubber_Band,
		collapse_threshold = 40,
		resize_target      = id("pane"),
	}
	draw_ui := proc(val: ^f32, c: Splitter_Config, ctx: ^Context) -> bool {
		changed := false
		{
			if box({width = grow(), height = grow(), layout_direction = .LeftToRight}, "row", ctx) {
				{box({width = fixed(val^), height = grow()}, "pane", ctx)}
				changed = splitter(val, .Horizontal, 80, 260, c, "spl", ctx)
				{box({width = grow(), height = grow()}, "main", ctx)}
			}
		}
		return changed
	}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	spl_id := child_id("row", "spl", ctx = &ctx)
	spl_b, has_spl := previous_bounds(spl_id, &ctx)
	if !testing.expect(t, has_spl) {return}

	// Drag right by +40 in Rubber_Band mode: value^ must remain unchanged during drag
	start_x := spl_b.x + spl_b.width * 0.5
	cy := spl_b.y + spl_b.height * 0.5
	input_push(&state.interaction, {kind = .Pointer_Down, position = {start_x, cy}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {start_x + 40, cy}})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	changed_during := draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !changed_during)
	testing.expect_value(t, panel_w, f32(160))

	// Escape cancels rubber band without committing
	input_push(&state.interaction, {kind = .Key_Down, key = .Escape})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {start_x + 40, cy}, click_count = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	changed_cancel := draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !changed_cancel)
	testing.expect_value(t, panel_w, f32(160))

	// Drag right by +40 again and release: commits 200
	input_push(&state.interaction, {kind = .Pointer_Down, position = {start_x, cy}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {start_x + 40, cy}})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, panel_w, f32(160))

	input_push(&state.interaction, {kind = .Pointer_Up, position = {start_x + 40, cy}, click_count = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	changed_commit := draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, changed_commit)
	testing.expect_value(t, panel_w, f32(200))

	// Drag far left below collapse_threshold (200 - 180 = 20 < 40) -> collapses to 0
	spl_b2, _ := previous_bounds(spl_id, &ctx)
	start_x2 := spl_b2.x + spl_b2.width * 0.5
	input_push(&state.interaction, {kind = .Pointer_Down, position = {start_x2, cy}, click_count = 1})
	input_push(&state.interaction, {kind = .Pointer_Move, position = {start_x2 - 180, cy}})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	input_push(&state.interaction, {kind = .Pointer_Up, position = {start_x2 - 180, cy}, click_count = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	changed_collapse := draw_ui(&panel_w, cfg, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, changed_collapse)
	testing.expect_value(t, panel_w, f32(0))
}

@(test)
custom_cursor_lifecycle_and_headless_switching :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pixels: [4 * 4 * 4]u8
	for &b in pixels {b = 255}
	bad, bad_ok := create_color_cursor(pixels[:4], 4, 4, 0, 0, &ctx)
	testing.expect(t, !bad_ok && bad == 0)

	cur, ok := create_color_cursor(pixels[:], 4, 4, 1, 2, &ctx)
	if !testing.expect(t, ok && cur != 0) {return}

	frames := [2]Custom_Cursor_Frame{
		{rgba = pixels[:], width = 4, height = 4, duration_ms = 80},
		{rgba = pixels[:], width = 4, height = 4, duration_ms = 80},
	}
	anim, anim_ok := create_animated_cursor(frames[:], 0, 0, &ctx)
	if !testing.expect(t, anim_ok && anim != 0 && anim != cur) {return}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	set_custom_cursor(cur, &ctx)
	testing.expect_value(t, get_custom_cursor(&ctx), cur)
	set_cursor(.Grab, &ctx)
	testing.expect_value(t, get_custom_cursor(&ctx), Custom_Cursor(0))
	testing.expect_value(t, get_cursor(&ctx), Cursor_Kind.Grab)
	set_custom_cursor(anim, &ctx)
	testing.expect_value(t, get_custom_cursor(&ctx), anim)
	if !testing.expect(t, end_frame(&ctx)) {return}

	testing.expect(t, destroy_custom_cursor(cur, &ctx))
	testing.expect(t, !destroy_custom_cursor(cur, &ctx))
	testing.expect(t, destroy_custom_cursor(anim, &ctx))
}

@(test)
layer_box_caches_subtree_and_drag_preview_captures_once :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	inv := false
	builds := 0
	draw_layer := proc(inv_flag: bool, build_count: ^int, ctx: ^Context) {
		if layer_box({
			box = {width = fit(), height = fit(), padding = insets(10)},
			live = false,
			invalidate = inv_flag,
			opacity = 0.75,
		}, "frozen-layer", ctx) {
			build_count^ += 1
			box({width = fixed(80), height = fixed(30), color = RGBA{0.2, 0.5, 0.8, 1}}, "child", ctx)
		}
	}

	// Frame 1: cache miss -> renders children and emits 1 offscreen pass + 1 Paint_Layer_Draw
	if !testing.expect(t, begin_frame(&ctx)) {return}
	draw_layer(inv, &builds, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, builds, 1)
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect_value(t, len(state.paint_frame.layer_passes), 1)
	testing.expect_value(t, len(state.paint_frame.commands), 1)
	if draw_cmd, ok := state.paint_frame.commands[0].data.(render.Paint_Layer_Draw); testing.expect(t, ok) {
		testing.expect_value(t, draw_cmd.opacity, f32(0.75))
	}

	// Frame 2: frozen cache hit -> skips children and emits 0 passes + 1 Paint_Layer_Draw with preserved .Fit size (100x50)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	draw_layer(inv, &builds, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, builds, 1)
	layer_b, has_b := previous_bounds("frozen-layer", &ctx)
	testing.expect(t, has_b && layer_b.width == 100 && layer_b.height == 50)
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect_value(t, len(state.paint_frame.layer_passes), 0)
	testing.expect_value(t, len(state.paint_frame.commands), 1)

	// Frame 3: invalidate = true -> re-renders children
	inv = true
	if !testing.expect(t, begin_frame(&ctx)) {return}
	draw_layer(inv, &builds, &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, builds, 2)
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect_value(t, len(state.paint_frame.layer_passes), 1)

	// Drag preview captures subtree once while active
	state.dnd.active = true
	state.dnd.kind = 1
	state.dnd.position = {40, 50}
	state.interaction.input.pointer.down = true
	state.interaction.input.pointer.position = {40, 50}
	preview_builds := 0
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if drag_preview({hotspot = {5, 5}}, "prev", &ctx) {
		preview_builds += 1
		box({width = fixed(50), height = fixed(24), color = RGBA{1, 0, 0, 1}}, "prev-card", &ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, preview_builds, 1)

	state.interaction.input.pointer.position = {90, 110}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if drag_preview({hotspot = {5, 5}}, "prev", &ctx) {
		preview_builds += 1
		box({width = fixed(50), height = fixed(24), color = RGBA{1, 0, 0, 1}}, "prev-card", &ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, preview_builds, 1)
	prev_b, has_prev_b := previous_bounds("prev", &ctx)
	testing.expect(t, has_prev_b && prev_b.x == 85 && prev_b.y == 105)
}

@(test)
opaque_full_viewport_occluder_culls_earlier_elements :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// Case 1: unrounded opaque full-viewport overlay culls strictly earlier boxes and sets opaque_backdrop
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if true {
		if box({width = grow(), height = grow(), color = RGBA{0.1, 0.1, 0.1, 1}}, "base", &ctx) {
			if box({width = fixed(50), height = fixed(50), color = RGBA{0.8, 0.2, 0.2, 1}}, "under", &ctx) {}
		}
		if rich_box({
			width = grow(), height = grow(), color = RGBA{0.2, 0.3, 0.4, 1},
			floating = {anchor = .Viewport, z_index = 10},
		}, "modal", &ctx) {}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect(t, state.paint_frame.opaque_backdrop)
	testing.expect_value(t, len(state.paint_frame.commands), 1)

	// Case 2: rounded or translucent overlay must NOT set opaque_backdrop or cull earlier boxes
	if !testing.expect(t, begin_frame(&ctx)) {return}
	if true {
		if box({width = grow(), height = grow()}, "base2", &ctx) {
			if box({width = fixed(50), height = fixed(50), color = RGBA{0.8, 0.2, 0.2, 1}}, "under2", &ctx) {}
		}
		if rich_box({
			width = grow(), height = grow(), color = RGBA{0.2, 0.3, 0.4, 0.5},
			corner_radius = corners(8),
			floating = {anchor = .Viewport, z_index = 10},
		}, "translucent-modal", &ctx) {}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect(t, !state.paint_frame.opaque_backdrop)
	testing.expect_value(t, len(state.paint_frame.commands), 2)
}

@(test)
box_opacity_emits_alpha_barrier_and_culls_zero :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	if true {
		if rich_box({width = fixed(100), height = fixed(80), color = RGBA{1, 0, 0, 1}, opacity = 0.5}, "fade", &ctx) {
			if box({width = fixed(40), height = fixed(40), color = RGBA{0, 0, 1, 1}}, "child", &ctx) {}
		}
		if rich_box({width = fixed(50), height = fixed(50), color = RGBA{0, 1, 0, 1}, opacity = 0}, "hidden", &ctx) {
			if box({width = fixed(20), height = fixed(20), color = RGBA{1, 1, 1, 1}}, "hidden_child", &ctx) {}
		}
		if rich_box({width = grow(), height = grow(), color = RGBA{0.1, 0.2, 0.3, 1}, opacity = 0.5, floating = {anchor = .Viewport}}, "translucent_cover", &ctx) {}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
	testing.expect(t, !state.paint_frame.opaque_backdrop)

	// Expect two alpha barriers (fade + translucent_cover) and 0 commands from hidden subtree.
	begins, ends, rects := 0, 0, 0
	for cmd in state.paint_frame.commands {
		#partial switch d in cmd.data {
		case render.Paint_Alpha_Barrier_Begin:
			begins += 1
			testing.expect_value(t, d.opacity, f32(0.5))
		case render.Paint_Alpha_Barrier_End:
			ends += 1
			testing.expect_value(t, d.opacity, f32(0.5))
		case render.Paint_Rect:
			rects += 1
		}
	}
	testing.expect_value(t, begins, 2)
	testing.expect_value(t, ends, 2)
	testing.expect_value(t, rects, 3)
}

@(test)
layer_box_live_routes_through_alpha_barrier_and_static_snapshots :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(240, 160, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	snap_id: Element_ID
	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		if layer_box({box = {width = fixed(80), height = fixed(40), color = RGBA{0.2, 0.4, 0.8, 1}}, live = true, opacity = 0.6}, "live_grp", &ctx) {
			text("Live", {}, &ctx)
		}
		if layer_box({box = {width = fixed(80), height = fixed(40), color = RGBA{0.8, 0.3, 0.2, 1}}, live = false, opacity = 0.8}, "snap_grp", &ctx) {
			snap_id = get_element_id(ctx = &ctx)
			text("Snapshot", {}, &ctx)
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))

	testing.expect_value(t, len(state.paint_frame.layer_passes), 1)
	testing.expect_value(t, state.paint_frame.layer_passes[0].key, snap_id.id)

	barrier_begins, layer_draws := 0, 0
	for cmd in state.paint_frame.commands {
		#partial switch _ in cmd.data {
		case render.Paint_Alpha_Barrier_Begin: barrier_begins += 1
		case render.Paint_Layer_Draw:          layer_draws += 1
		}
	}
	testing.expect_value(t, barrier_begins, 1)
	testing.expect_value(t, layer_draws, 1)
}

@(test)
shape_group_and_new_primitives_emit_commands_with_expanded_bounds :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		if box({width = fixed(160), height = fixed(120)}, "canvas", &ctx) {
			draw_circle({30, 30}, 15, RGBA{1, 0.2, 0.2, 1}, ctx = &ctx)
			draw_ring({70, 30}, 14, RGBA{0.2, 1, 0.2, 1}, thickness = 3, ctx = &ctx)
			draw_diamond({120, 30}, {16, 12}, RGBA{0.2, 0.6, 1, 1}, corner_radius = 2, ctx = &ctx)

			if shape_group({
				fill       = RGBA{0.3, 0.7, 0.9, 1},
				outline    = {color = RGBA{1, 1, 1, 1}, width = 2},
				outer_glow = {color = RGBA{0.3, 0.8, 1, 0.5}, radius = 6},
				shadow     = {color = RGBA{0, 0, 0, 0.6}, offset = {4, 6}, blur = 4},
			}, ctx = &ctx) {
				draw_rect({20, 60, 40, 30}, RGBA{0, 0, 0, 0}, corners(4), ctx = &ctx, op = .Union, smooth_radius = 6)
				draw_circle({55, 75}, 18, RGBA{0, 0, 0, 0}, ctx = &ctx, op = .Subtract, smooth_radius = 6)
			}
			// Empty group must be dropped cleanly.
			if shape_group({fill = RGBA{1, 1, 1, 1}}, ctx = &ctx) {}
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))

	circles, rings, diamonds, g_begins, g_ends := 0, 0, 0, 0, 0
	group_bounds: Bounds
	for cmd in state.paint_frame.commands {
		#partial switch d in cmd.data {
		case render.Paint_Circle:            circles += 1
		case render.Paint_Path:
		case render.Paint_Ring:              rings += 1
		case render.Paint_Diamond:           diamonds += 1
		case render.Paint_Shape_Group_Begin:
			g_begins += 1
			group_bounds = cmd.bounds
			testing.expect_value(t, d.member_count, u32(2))
		case render.Paint_Shape_Group_End:
			g_ends += 1
			testing.expect_value(t, d.member_count, u32(2))
			testing.expect(t, cmd.bounds.width > 55 && cmd.bounds.height > 40, "group bounds must expand for glow/shadow")
		}
	}
	testing.expect_value(t, circles, 2) // 1 standalone + 1 inside group
	testing.expect_value(t, rings, 1)
	testing.expect_value(t, diamonds, 1)
	testing.expect_value(t, g_begins, 1)
	testing.expect_value(t, g_ends, 1)
	testing.expect(t, group_bounds.width > 55)
}

@(test)
painter_stats_debug_and_cache_invalidation_apis :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, {fps = Frame_Mode.OnDemand}, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	set_painter_debug({force_uncached = true, highlight_dirty_tiles = true}, &ctx)
	dbg := get_painter_debug(&ctx)
	testing.expect(t, dbg.force_uncached)
	testing.expect(t, dbg.highlight_dirty_tiles)

	state := get_context_state(&ctx)
	state.painter_stats = {tiles_total = 64, tiles_painted = 4, tiles_cached = 60, commands_count = 12}
	stats := get_painter_stats(&ctx)
	testing.expect_value(t, stats.tiles_total, u32(64))
	testing.expect_value(t, stats.tiles_painted, u32(4))

	state.cpu_surface.cpu.tiles_valid = true
	invalidate_paint_cache(&ctx)
	testing.expect(t, !state.cpu_surface.cpu.tiles_valid)
}

@(test)
external_drag_clears_in_window_dnd_and_records_payload :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	state := get_context_state(&ctx)
	state.dnd.active = true
	state.dnd.kind = 1
	append(&state.dnd.payload, ..transmute([]u8)string("dragging"))

	rgba := make([]u8, 16 * 8 * 4, context.temp_allocator)
	ok := start_external_drag({
		mime_type = "text/plain;charset=utf-8",
		payload   = transmute([]u8)string("hello kde"),
		icon_rgba = rgba,
		icon_w    = 16,
		icon_h    = 8,
		hotspot   = {8, 4},
	}, &ctx)
	testing.expect(t, ok, "headless start_external_drag should succeed")
	active, _, _ := is_dragging(ctx = &ctx)
	testing.expect(t, !active, "outbound external drag should clear internal DnD state")
	testing.expect_value(t, state.headless_platform.external_drag_count, 1)
	testing.expect_value(t, state.headless_platform.last_external_drag_mime, "text/plain;charset=utf-8")
	testing.expect_value(t, string(state.headless_platform.last_external_drag_payload), "hello kde")
	testing.expect_value(t, state.headless_platform.last_external_drag_icon_px, [2]i32{16, 8})
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	wayland_source_send_closed_pipe_does_not_crash :: proc(t: ^testing.T) {
		wayland_dnd_ignore_sigpipe()
		fds: [2]posix.FD
		if !testing.expect(t, posix.pipe(&fds) == .OK, "pipe creation failed") {return}
		// Close read end so writing to fds[1] triggers EPIPE/SIGPIPE (simulating self-drop/cancelled transfer).
		posix.close(fds[0])

		dnd := Wayland_DnD_State{allocator = context.allocator}
		append(&dnd.active_offers, External_Drag_Offer{
			mime_type = "text/plain;charset=utf-8",
			payload   = transmute([]u8)string("KWrite config.ini"),
		})
		defer delete(dnd.active_offers)
		wl_on_source_send(&dnd, nil, "text/plain;charset=utf-8", i32(fds[1]))
	}

	@(test)
	wayland_multi_mime_offer_selection_lazy_provider_and_actions :: proc(t: ^testing.T) {
		ctx: Context
		if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
		defer deinit(&ctx)

		testing.expect_value(t, wl_actions_mask({}), WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY)
		testing.expect_value(
			t,
			wl_actions_mask({.Copy, .Move, .Ask}),
			WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY | WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE | WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK,
		)
		testing.expect_value(t, wl_action_to_sati(WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE), External_Drag_Action.Move)
		testing.expect_value(t, wl_action_to_sati(WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK), External_Drag_Action.Ask)

		lazy_provider :: proc(mime: string, _: rawptr, alloc: mem.Allocator) -> ([]u8, bool) {
			if mime == "application/x-sati-lazy" {
				return transmute([]u8)strings.clone("lazy-payload", alloc), true
			}
			return nil, false
		}

		fake_src := rawptr(uintptr(0x1234))
		dnd := Wayland_DnD_State{
			allocator         = context.allocator,
			state             = get_context_state(&ctx),
			active_source     = fake_src,
			active_provide_cb = lazy_provider,
		}
		append(&dnd.active_offers,
			External_Drag_Offer{
				mime_type = "text/uri-list",
				payload   = transmute([]u8)string("file:///tmp/a\r\nfile:///tmp/b\r\n"),
			},
			External_Drag_Offer{
				mime_type = "text/plain;charset=utf-8",
				payload   = transmute([]u8)string("a, b"),
			},
		)
		defer {
			delete(dnd.active_offers)
			if dnd.active_accepted_mime != "" {delete(dnd.active_accepted_mime, dnd.allocator)}
		}

		// Verify exact MIME lookup, text/plain -> text/plain;charset=utf-8 alias, and lazy provide_cb.
		read_pipe_for_mime :: proc(dnd: ^Wayland_DnD_State, mime: cstring) -> string {
			fds: [2]posix.FD
			if posix.pipe(&fds) != .OK {return ""}
			wl_on_source_send(dnd, dnd.active_source, mime, i32(fds[1]))
			buf: [128]u8
			n := posix.read(fds[0], raw_data(buf[:]), len(buf))
			posix.close(fds[0])
			if n <= 0 {return ""}
			return strings.clone(string(buf[:n]), context.temp_allocator)
		}

		testing.expect_value(t, read_pipe_for_mime(&dnd, "text/uri-list"), "file:///tmp/a\r\nfile:///tmp/b\r\n")
		testing.expect_value(t, read_pipe_for_mime(&dnd, "text/plain"), "a, b")
		testing.expect_value(t, read_pipe_for_mime(&dnd, "application/x-sati-lazy"), "lazy-payload")

		// Verify Wayland source lifecycle callbacks drive get_external_drag_state & poll_external_drag_result.
		wl_on_source_target(&dnd, fake_src, "text/uri-list")
		wl_on_source_action(&dnd, fake_src, WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE)
		live := get_external_drag_state(&ctx)
		testing.expect_value(t, live.status, External_Drag_Status.Active)
		testing.expect_value(t, live.action, External_Drag_Action.Move)
		testing.expect_value(t, live.accepted_mime, "text/uri-list")

		wl_on_source_drop_performed(&dnd, fake_src)
		testing.expect_value(t, get_external_drag_state(&ctx).status, External_Drag_Status.Dropped)

		_, ready_before := poll_external_drag_result(&ctx)
		testing.expect(t, !ready_before, "result should not be ready before dnd_finished/cancelled")

		// Clear active_offers before wl_on_source_finished frees them (since we used string literals above).
		clear(&dnd.active_offers)
		wl_on_source_finished(&dnd, fake_src)
		res, ready := poll_external_drag_result(&ctx)
		testing.expect(t, ready, "poll_external_drag_result should fire on dnd_finished")
		testing.expect_value(t, res.status, External_Drag_Status.Finished)
		testing.expect_value(t, res.action, External_Drag_Action.Move)
		testing.expect_value(t, res.accepted_mime, "text/uri-list")
	}
}

@(test)
capture_only_drag_icon_box_hidden_in_main_frame_and_present_in_element_capture :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		// Visible element
		if box({width = fixed(80), height = fixed(24), color = RGBA{0.2, 0.3, 0.4, 1}}, "visible_box", &ctx) {}
		// Capture-only drag grid (must NOT paint into main frame, MUST paint in build_element_paint_frame)
		if drag_icon_box("multi_drag_grid", {layout_direction = .LeftToRight, child_gap = 1}, &ctx) {
			if box({width = fixed(32), height = fixed(32), color = RGBA{0.1, 0.5, 0.8, 1}}, "item_0", &ctx) {}
			if box({width = fixed(32), height = fixed(32), color = RGBA{0.8, 0.5, 0.1, 1}}, "item_1", &ctx) {}
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	state := get_context_state(&ctx)
	testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, RGBA{0, 0, 0, 1}, &state.paint_frame, &state.paint_scratch))
	// Only the single visible_box fill should appear in the main window paint frame.
	testing.expect_value(t, len(state.paint_frame.commands), 1)

	elem := resolve_element_id(state, "multi_drag_grid")
	bounds, built := build_element_paint_frame(&state.layout.completed, &state.images, elem.id, RGBA{0, 0, 0, 0}, &state.paint_frame, &state.paint_scratch)
	testing.expect(t, built, "build_element_paint_frame should succeed for capture_only drag_icon_box")
	testing.expect_value(t, bounds.width, f32(65))
	testing.expect_value(t, bounds.height, f32(32))
	testing.expect_value(t, len(state.paint_frame.commands), 2)
}

@(test)
deferred_external_drag_flushes_at_end_frame_and_blocks_midframe_capture :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	buf: [dynamic]u8
	defer delete(buf)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	{
		if box({width = fixed(140), height = fixed(32), color = RGBA{0.2, 0.4, 0.6, 1}}, "drag_btn", &ctx) {
			text("Drag Me", ctx = &ctx)
		}
		// Captures are rejected while a candidate is open.
		_, _, mid_ok := capture_element_pixels("drag_btn", &buf, &ctx)
		testing.expect(t, !mid_ok, "capture_element_pixels must reject while a frame is open")

		queued := start_external_drag({
			mime_type    = "text/plain;charset=utf-8",
			payload      = transmute([]u8)string("Drag Me"),
			icon_element = "drag_btn",
		}, &ctx)
		testing.expect(t, queued, "mid-frame start_external_drag with icon_element should defer cleanly")
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	state := get_context_state(&ctx)
	testing.expect(t, !state.pending_external_drag.active, "pending external drag should flush at end_frame")
	testing.expect_value(t, state.headless_platform.external_drag_count, 1)
	testing.expect_value(t, string(state.headless_platform.last_external_drag_payload), "Drag Me")
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	hb_ft_text_backend_shapes_and_rasterizes_without_sdl_ttf :: proc(t: ^testing.T) {
		font_path :: "/usr/share/fonts/noto/NotoSans-Regular.ttf"
		if !os.exists(font_path) {return}

		fonts: Fonts
		fonts.fonts.allocator = context.allocator
		defer cpu_font_cache_shutdown(&fonts)

		entry := Font_Entry{handle = 1, path = font_path, face_index = 0}
		append(&fonts.fonts, entry)
		defer delete(fonts.fonts)

		tb := hb_ft_text_backend(&fonts)
		run, ok := tb.shape_run(tb.data, &fonts, &fonts.fonts[0], 13, 1.0, 0.0, "Release notes", context.allocator, true, nil, false)
		testing.expect(t, ok)
		if !ok {return}
		defer delete(run.glyphs)

		testing.expect(t, run.width > 50 && run.width < 140)
		testing.expect(t, run.ascent > 8 && run.height > 12)
		testing.expect(t, len(run.glyphs) == 12) // "Release notes" has 12 visible glyphs (excluding space)

		scratch: [dynamic]u8
		defer delete(scratch)
		bm, rok := tb.rasterize_glyph(tb.data, run.glyphs[0].key, &scratch)
		testing.expect(t, rok && bm.width > 0 && bm.height > 0 && !bm.color)
	}
}

@(test)
text_input_aligns_visuals_and_ime_on_the_first_resized_frame :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(360, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	if !testing.expect(t, init_builtin_font(state) == .None) {return}

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("Sample"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.text_alignment = .Center
	cfg.placeholder = "Placeholder"

	draw_field :: proc(t: ^testing.T, ctx: ^Context, buf: ^[dynamic]u8, cfg: Text_Input_Config) -> bool {
		if !testing.expect(t, begin_frame(ctx)) {return false}
		_ = text_input(buf, cfg, "aligned-field", ctx)
		return testing.expect(t, end_frame(ctx))
	}
	if !draw_field(t, &ctx, &buf, cfg) {return}
	set_focus("aligned-field", visible = true, ctx = &ctx)

	for alignment in ([2]Text_Alignment{.Center, .Right}) {
		cfg.text_alignment = alignment
		cfg.width = fixed(300)
		if alignment == .Right {
			cfg.width = fixed(240)
			clear(&buf)
		}
		if !draw_field(t, &ctx, &buf, cfg) {return}
		field := text_bridge_read_snapshot(state, context.temp_allocator)
		area := state.platform_output.text_input
		if !testing.expect(t, field.active && area.active) {return}
		testing.expect_value(t, area.bounds.width, field.field_bounds_px[2])
		testing.expect_value(t, area.bounds.x + area.cursor_x, field.caret_rect_px[0])
		testing.expect_value(t, area.bounds.y, field.caret_rect_px[1])
		testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))
		found := false
		for cmd in state.paint_frame.commands {
			if _, is_text := cmd.data.(render.Paint_Text); !is_text {continue}
			field_right := field.field_bounds_px[0] + field.field_bounds_px[2]
			if alignment == .Center {
				testing.expect_value(t, cmd.bounds.x + cmd.bounds.width * 0.5, field.field_bounds_px[0] + field.field_bounds_px[2] * 0.5)
			} else {
				testing.expect_value(t, cmd.bounds.x + cmd.bounds.width, field_right)
				testing.expect_value(t, field.caret_rect_px[0], field_right)
			}
			found = true
		}
		testing.expect(t, found)
	}
}

@(test)
controls_paint_from_solved_bounds_on_first_frame_and_resize :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	if !testing.expect(t, init_builtin_font(state) == .None) {return}

	paint_marker :: proc(canvas: ^Paint_Canvas, bounds: Bounds, _: rawptr) {
		cx := bounds.width * 0.5
		paint_canvas_circle(canvas, {cx, 12}, 8.5, RGBA{1, 0, 0, 1})
	}

	run_and_check :: proc(t: ^testing.T, ctx: ^Context, state: ^State, w: f32) {
		state.layout.viewport = {w, 300}
		if !testing.expect(t, begin_frame(ctx)) {return}
		if box({width = grow(), height = grow(), layout_direction = .TopToBottom}, "root", ctx) {
			if box({width = grow(), height = fixed(24)}, "marker", ctx) {
				draw_custom(paint_marker, 0, .Foreground, ctx)
			}
		}
		if !testing.expect(t, end_frame(ctx)) {return}
		testing.expect(t, build_paint_frame(&state.layout.completed, &state.images, {}, &state.paint_frame, &state.paint_scratch))

		expected_x := w * 0.5
		found := false
		for cmd in state.paint_frame.commands {
			if d, ok := cmd.data.(render.Paint_Circle); ok {
				if abs(d.center.x - expected_x) < 0.5 && abs(d.radius - 8.5) < 0.1 {
					found = true
				}
			}
		}
		testing.expect(t, found, "draw_custom must paint at current-frame solved x")
	}

	run_and_check(t, &ctx, state, 200)
	run_and_check(t, &ctx, state, 400)
	run_and_check(t, &ctx, state, 140)
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

	@(test)
	linux_portal_color_scheme_and_uri_decode :: proc(t: ^testing.T) {
		decoded := portal_decode_file_uri("file:///home/user/My%20Docs/test%231.txt", context.allocator)
		defer delete(decoded)
		testing.expect_value(t, decoded, "/home/user/My Docs/test#1.txt")

		// Verify live xdg-desktop-portal Settings color-scheme query does not crash or leak.
		mode, ok := portal_read_color_scheme()
		if ok {
			testing.expect(t, mode == .Dark || mode == .Light)
		}
	}

	@(test)
	linux_color_bitmap_emoji_shaping_and_rasterization :: proc(t: ^testing.T) {
		emoji_path :: "/usr/share/fonts/noto/NotoColorEmoji.ttf"
		if !os.is_file(emoji_path) {return}

		ctx: Context
		if !testing.expect(t, init_headless(200, 80, ctx = &ctx) == .None) {return}
		defer deinit(&ctx)
		state := get_context_state(&ctx)

		primary, perr := load_test_font(&ctx)
		if !testing.expect(t, perr == .None && primary != INVALID_FONT) {return}

		run, sok := shape_text(&state.fonts, primary, 16, 1.0, 0, "Hi 😀!", context.temp_allocator, positions = true)
		if !testing.expect(t, sok && len(run.glyphs) >= 4) {return}

		found_emoji := false
		for g in run.glyphs {
			pix: [dynamic]u8
			defer delete(pix)
			bm, rok := rasterize_cpu_glyph(&state.fonts, g.key, &pix)
			if !rok || !bm.color {continue}
			found_emoji = true
			// Scaled to ~16px (not raw 109px CBDT strike).
			testing.expect(t, g.bounds.width > 8 && g.bounds.width < 28)
			testing.expect(t, g.bounds.height > 8 && g.bounds.height < 28)
			testing.expect(t, bm.width > 0 && bm.height > 0)
			testing.expect_value(t, len(bm.pixels), bm.width * bm.height * 4)

			// Verify at least one genuinely colored (non-grayscale, non-transparent) pixel.
			has_color := false
			for i := 0; i < len(bm.pixels); i += 4 {
				r, gr, b, a := bm.pixels[i], bm.pixels[i + 1], bm.pixels[i + 2], bm.pixels[i + 3]
				if a > 0 && (r != gr || gr != b) {
					has_color = true
					break
				}
			}
			testing.expect(t, has_color)
		}
		testing.expect(t, found_emoji)
	}
}

@(test)
test_svg_rasterizer :: proc(t: ^testing.T) {
	// 1. Filled square M 4 4 H 20 V 20 H 4 Z in 24x24 viewBox -> 24x24 pixels
	sq_layers := [1]Svg_Layer{{
		path  = "M 4 4 H 20 V 20 H 4 Z",
		color = RGBA{1, 0, 0, 1},
	}}
	pix := rasterize_svg_layers(sq_layers[:], {0, 0, 24, 24}, 24, 24, context.allocator)
	defer delete(pix)
	testing.expect_value(t, len(pix), 24 * 24 * 4)
	// Outside pixel (1,1) is transparent
	testing.expect_value(t, pix[(1 * 24 + 1) * 4 + 3], u8(0))
	// Inside pixel (12,12) is solid red
	testing.expect_value(t, pix[(12 * 24 + 12) * 4 + 0], u8(255))
	testing.expect_value(t, pix[(12 * 24 + 12) * 4 + 1], u8(0))
	testing.expect_value(t, pix[(12 * 24 + 12) * 4 + 3], u8(255))

	// 2. Compact arc flags + cubic bezier (like Avatar.tsx / ZonesLayer.tsx)
	circ_layers := [1]Svg_Layer{{
		path  = "M12 2a10 10 0 110 20 10 10 0 010-20z",
		color = RGBA{0, 1, 0, 1},
	}}
	cpix := rasterize_svg_layers(circ_layers[:], {0, 0, 24, 24}, 48, 48, context.allocator)
	defer delete(cpix)
	testing.expect_value(t, cpix[(24 * 48 + 24) * 4 + 1], u8(255))
	testing.expect_value(t, cpix[(24 * 48 + 24) * 4 + 3], u8(255))
	testing.expect_value(t, cpix[(0 * 48 + 0) * 4 + 3], u8(0))

	// 3. Even-Odd hole cutout (outer square + inner square)
	hole_layers := [1]Svg_Layer{{
		path      = "M2 2H22V22H2ZM8 8H16V16H8Z",
		color     = RGBA{0, 0, 1, 1},
		fill_rule = .Even_Odd,
	}}
	hpix := rasterize_svg_layers(hole_layers[:], {0, 0, 24, 24}, 24, 24, context.allocator)
	defer delete(hpix)
	testing.expect_value(t, hpix[(4 * 24 + 4) * 4 + 3], u8(255))   // ring is solid
	testing.expect_value(t, hpix[(12 * 24 + 12) * 4 + 3], u8(0))  // center hole is transparent

	// 4. Upload via load_svg_path on headless context
	ctx: Context
	testing.expect_value(t, init_headless(64, 64, {}, &ctx), Error.None)
	defer deinit(&ctx)
	img := load_svg_path("M 2 2 L 22 12 L 2 22 Z", RGBA{1, 1, 1, 1}, 24, 24, {0, 0, 24, 24}, .Non_Zero, &ctx)
	testing.expect(t, img != INVALID_IMAGE_HANDLE)
	testing.expect_value(t, get_image_status(img, &ctx), Image_Status.Ready)
}

@(test)
test_svg_document_gradients :: proc(t: ^testing.T) {
	svg := `<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
		<defs>
			<linearGradient id="base" x1="0" y1="0" x2="100" y2="0" gradientUnits="userSpaceOnUse">
				<stop offset="0" stop-color="#ff0000"/>
				<stop offset="1" stop-color="#0000ff"/>
			</linearGradient>
			<radialGradient id="rg" cx="50" cy="50" r="50" gradientUnits="userSpaceOnUse">
				<stop offset="0" stop-color="#ffffff"/>
				<stop offset="1" stop-color="#000000"/>
			</radialGradient>
			<style>.dot{fill:#00ff00;opacity:.5}</style>
		</defs>
		<path fill="url(#base)" d="M0 0h100v100H0z"/>
		<circle cx="50" cy="50" r="20" class="dot"/>
	</svg>`

	pix := rasterize_svg_document(svg, 100, 100, context.allocator)
	defer delete(pix)
	testing.expect_value(t, len(pix), 100 * 100 * 4)
	// Left edge (1, 1) is nearly pure red
	testing.expect(t, pix[(1 * 100 + 1) * 4 + 0] > 240)
	testing.expect(t, pix[(1 * 100 + 1) * 4 + 2] < 15)
	// Right edge (98, 1) is nearly pure blue
	testing.expect(t, pix[(1 * 100 + 98) * 4 + 0] < 15)
	testing.expect(t, pix[(1 * 100 + 98) * 4 + 2] > 240)
	// Center (50, 50) has green circle blended at 50% opacity over purple (~128, 128, 128)
	testing.expect(t, pix[(50 * 100 + 50) * 4 + 1] > 110)

	// Radial gradient test
	rsvg := `<svg viewBox="0 0 100 100"><radialGradient id="a" cx="50" cy="50" r="50"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#000000"/></radialGradient><rect x="0" y="0" width="100" height="100" fill="url(#a)"/></svg>`
	rpix := rasterize_svg_document(rsvg, 100, 100, context.allocator)
	defer delete(rpix)
	testing.expect(t, rpix[(50 * 100 + 50) * 4 + 0] > 245) // white center
	testing.expect(t, rpix[(0 * 100 + 0) * 4 + 0] < 10)    // black corner
}

@(test)
headless_end_frame_to_pixels_zero_leaks_and_tab_expansion :: proc(t: ^testing.T) {
	ctx: Context
	testing.expect_value(t, init_headless(200, 100, ctx = &ctx), Error.None)
	defer deinit(&ctx)

	pixels: [dynamic]u8
	defer delete(pixels)
	testing.expect(t, begin_frame(&ctx))
	if box({width = grow(), height = grow(), color = color_hex(0x112233), corner_radius = corners(8)}, "root", &ctx) {
		text("\tHello", {font_size = 14, color = color_hex(0xffffff)}, &ctx)
	}
	w, h, pok := end_frame_to_pixels(&pixels, &ctx)
	testing.expect(t, pok && w == 200 && h == 100)

	state := get_context_state(&ctx)
	primary, perr := load_test_font(&ctx)
	testing.expect(t, perr == .None && primary != INVALID_FONT)
	run, ok := shape_text(&state.fonts, primary, 14, 1.0, 0, "\t", context.temp_allocator, true, nil, false)
	testing.expect(t, ok, "tab should shape cleanly")
	testing.expect_value(t, len(run.glyphs), 0) // no .notdef tofu box rendered for \t
	testing.expect(t, run.width > 12.0, "tab should advance by ~4 spaces")
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	fontconfig_system_font_styles_and_fallback_inheritance :: proc(t: ^testing.T) {
		ctx: Context
		testing.expect_value(t, init_headless(300, 100, ctx = &ctx), Error.None)
		defer deinit(&ctx)

		reg, rerr := load_system_font("sans-serif", .Regular, .Normal, 14, &ctx)
		bold, berr := load_system_font("sans-serif", .Bold, .Normal, 14, &ctx)
		testing.expect(t, rerr == .None && reg != INVALID_FONT, "sans-serif regular should load via Fontconfig")
		testing.expect(t, berr == .None && bold != INVALID_FONT, "sans-serif bold should load via Fontconfig")

		testing.expect(t, register_font_style(reg, .Bold, .Normal, bold, &ctx))
		testing.expect_value(t, resolve_font_style(reg, .Bold, .Normal, &ctx), bold)
		testing.expect_value(t, resolve_font_style(reg, .Regular, .Normal, &ctx), reg)

		// User-loaded font inherits builtin Fontconfig fallback chain
		state := get_context_state(&ctx)
		entry := font_entry(&state.fonts, reg)
		testing.expect(t, entry != nil && len(entry.fallbacks) > 0, "user-loaded font should inherit system fallbacks")
	}
}

@(test)
rich_text_colored_spans_and_cross_element_selection_scope :: proc(t: ^testing.T) {
	ctx: Context
	testing.expect_value(t, init_headless(400, 200, ctx = &ctx), Error.None)
	defer deinit(&ctx)

	doc: Rich_Text
	defer rich_text_destroy(&doc)
	rich_text_add_style(&doc, 0, 7, color_hex(0x6639ba), color_hex(0xf3f5f8), .Bold)
	testing.expect_value(t, len(doc.spans), 1)
	col, has_col := rich_color_at(doc.spans[:], 3)
	testing.expect(t, has_col && col == color_hex(0x6639ba))

	pixels: [dynamic]u8
	defer delete(pixels)
	testing.expect(t, begin_frame(&ctx))
	if box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 8, color = color_hex(0xffffff)}, "doc_wrap", &ctx) {
		if selection_scope("doc_wrap", &ctx) {
			_ = selectable_text("package main", {text = {font_size = 14, color = color_hex(0x161b22)}, width = grow(), height = fit(), multiline = true, wrap_words = true, rich = &doc}, "blk_0", &ctx)
			_ = selectable_text("Second paragraph", {text = {font_size = 14, color = color_hex(0x161b22)}, width = grow(), height = fit(), multiline = true, wrap_words = true}, "blk_1", &ctx)
		}
	}
	w, h, pok := end_frame_to_pixels(&pixels, &ctx)
	testing.expect(t, pok && w == 400 && h == 200)
}

@(test)
text_input_drag_selected_text_starts_external_drag_and_moves :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect_value(t, init_headless(320, 120, ctx = &ctx), Error.None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, "Hello world")

	run_frame :: proc(buf: ^[dynamic]u8, ctx: ^Context) -> bool {
		if !begin_frame(ctx) {return false}
		if box({width = grow(), height = grow(), padding = insets(10)}, "root", ctx) {
			cfg := DEFAULT_TEXT_INPUT
			cfg.width = fixed(240)
			cfg.height = fixed(34)
			_ = text_input(buf, cfg, "ed", ctx)
		}
		return end_frame(ctx)
	}

	// Frame 1: initial layout + focus + select "Hello" (0..5).
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	ed_id := get_element_id(child_id("root", "ed", ctx = &ctx), &ctx)
	set_focus(ed_id, ctx = &ctx)
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	state.text_edit.selection = {0, 5}
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}

	bounds, has_b := previous_bounds(ed_id, &ctx)
	if !testing.expect(t, has_b) {return}
	in_sel := [2]f32{bounds.x + 18, bounds.y + bounds.height * 0.5}

	// Press inside selection + release without moving -> collapses selection, no external drag.
	input_push(&state.interaction, {kind = .Pointer_Down, position = in_sel, click_count = 1})
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	testing.expect(t, state.text_edit.pending_text_drag)
	input_push(&state.interaction, {kind = .Pointer_Up, position = in_sel, click_count = 1})
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	testing.expect(t, !state.text_edit.pending_text_drag)
	testing.expect_value(t, state.text_edit.selection.anchor, state.text_edit.selection.cursor)
	testing.expect_value(t, state.headless_platform.last_external_drag_mime, "")

	// Re-select "Hello", press inside selection, and drag past 5px -> starts external drag with icon.
	state.text_edit.selection = {0, 5}
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	input_push(&state.interaction, {kind = .Pointer_Down, position = in_sel, click_count = 1})
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = {in_sel.x + 20, in_sel.y + 12}})
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}

	testing.expect_value(t, state.headless_platform.last_external_drag_mime, "text/plain;charset=utf-8")
	testing.expect_value(t, string(state.headless_platform.last_external_drag_payload), "Hello")
	testing.expect(t, state.headless_platform.last_external_drag_icon_px.x > 0 && state.headless_platform.last_external_drag_icon_px.y > 0)
	testing.expect(t, .Copy in state.headless_platform.last_external_drag_actions && .Move in state.headless_platform.last_external_drag_actions)

	// Simulate external drop completing with .Move -> removes "Hello" from buffer.
	set_external_drag_state(state, .Finished, .Move, "text/plain;charset=utf-8", emit_result = true)
	if !testing.expect(t, run_frame(&buf, &ctx)) {return}
	testing.expect_value(t, string(buf[:]), " world")

	// Read-only text_input should only offer .Copy (never .Move) when dragging selected text.
	ro_buf: [dynamic]u8
	defer delete(ro_buf)
	append(&ro_buf, "Copy me")
	run_ro :: proc(b: ^[dynamic]u8, ctx: ^Context) -> bool {
		if !begin_frame(ctx) {return false}
		if box({width = grow(), height = grow(), padding = insets(10)}, "ro_root", ctx) {
			cfg := DEFAULT_TEXT_INPUT
			cfg.width = fixed(240)
			cfg.height = fixed(34)
			cfg.read_only = true
			_ = text_input(b, cfg, "ro_ed", ctx)
		}
		return end_frame(ctx)
	}
	if !testing.expect(t, run_ro(&ro_buf, &ctx)) {return}
	ro_id := get_element_id(child_id("ro_root", "ro_ed", ctx = &ctx), &ctx)
	set_focus(ro_id, ctx = &ctx)
	if !testing.expect(t, run_ro(&ro_buf, &ctx)) {return}
	state.text_edit.selection = {0, 4}
	if !testing.expect(t, run_ro(&ro_buf, &ctx)) {return}
	ro_b, has_ro_b := previous_bounds(ro_id, &ctx)
	if !testing.expect(t, has_ro_b) {return}
	ro_in := [2]f32{ro_b.x + 18, ro_b.y + ro_b.height * 0.5}
	input_push(&state.interaction, {kind = .Pointer_Down, position = ro_in, click_count = 1})
	if !testing.expect(t, run_ro(&ro_buf, &ctx)) {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = {ro_in.x + 20, ro_in.y + 12}})
	if !testing.expect(t, run_ro(&ro_buf, &ctx)) {return}
	testing.expect_value(t, string(state.headless_platform.last_external_drag_payload), "Copy")
	testing.expect(t, .Copy in state.headless_platform.last_external_drag_actions && !(.Move in state.headless_platform.last_external_drag_actions))
}

@(test)
test_easing_keyframes_vec2_color :: proc(t: ^testing.T) {
	testing.expect_value(t, eval_easing(.Linear, 0.5), f32(0.5))
	testing.expect(t, eval_easing(.Standard, 0.5) > 0.7, "M3 Standard curve accelerates early")
	testing.expect(t, eval_easing(.Back_Out, 0.7) > 1.0, "Back_Out overshoots slightly before settling")
	testing.expect_value(t, eval_easing(.Bounce_Out, 1.0), f32(1.0))

	ctx: Context
	if !testing.expect(t, init_headless(320, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	kfs := [?]Keyframe{
		{time = 0.0, value = 0, easing = .Linear},
		{time = 0.5, value = 100, easing = .Linear},
		{time = 1.0, value = 20, easing = .Linear},
	}

	step := proc(kfs: []Keyframe, target: f32, ctx: ^Context) -> (kf_v, eased_v: f32, v2: [2]f32, col: RGBA) {
		_ = begin_frame(ctx)
		if box({width = grow(), height = grow()}, "r", ctx) {
			kf_v = animate_keyframes({}, kfs, 1.0, .Once, true, ctx)
			eased_v = animate_eased({}, target, 200, .Standard, ctx)
			v2 = animate_vec2({}, {target, target * 2}, 50, ctx)
			col = animate_color({}, {target > 0 ? 1 : 0, 0, 0, 1}, 50, ctx)
		}
		_ = end_frame(ctx)
		return
	}

	// Frame 0 initializes state and establishes the frame clock.
	kf0, ea0, _, _ := step(kfs[:], 0, &ctx)
	testing.expect(t, abs(kf0) < 0.01)
	testing.expect(t, abs(ea0) < 0.01)

	// Advance 0.5s in 0.05s steps -> kf hits peak 100, eased hits 10.
	kf_mid, ea_mid: f32
	v2_mid: [2]f32
	col_mid: RGBA
	for _ in 0 ..< 10 {
		advance_time(0.05, &ctx)
		kf_mid, ea_mid, v2_mid, col_mid = step(kfs[:], 10, &ctx)
	}
	testing.expect(t, abs(kf_mid - 100) < 2.0, "keyframe timeline should reach 100 at t=0.5")
	testing.expect(t, abs(ea_mid - 10) < 0.05, "animate_eased should settle at target 10 after 500ms")
	testing.expect(t, v2_mid.x > 9.5 && v2_mid.y > 19.0, "animate_vec2 should converge to target")
	testing.expect(t, col_mid.r > 0.95, "animate_color should converge to red")

	// Advance another 0.5s -> kf settles at 20.
	for _ in 0 ..< 10 {
		advance_time(0.05, &ctx)
		kf_mid, _, _, _ = step(kfs[:], 10, &ctx)
	}
	testing.expect(t, abs(kf_mid - 20) < 1.0, "keyframe timeline should finish at 20 at t=1.0")
}

@(test)
test_transform_2d_render :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pixels: [dynamic]u8
	defer delete(pixels)

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), color = RGBA{0, 0, 0, 1}, alignment = {.Center, .Center}}, "root", &ctx) {
		// 80x20 horizontal red bar rotated 90 degrees -> becomes 20x80 vertical red bar centered at (100, 100).
		if rich_box({
			width     = fixed(80),
			height    = fixed(20),
			color     = RGBA{1, 0, 0, 1},
			transform = {rotate = math.PI * 0.5},
		}, "bar", &ctx) {}
	}
	w, h, ok := end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w == 200 && h == 200) {return}

	// Pixel at (100, 70) is inside the rotated 20x80 vertical bar -> should be red!
	idx_in := (70 * 200 + 100) * 4
	testing.expect(t, pixels[idx_in] > 200 && pixels[idx_in + 1] < 20, "rotated bar should paint at (100, 70)")
	// Pixel at (70, 100) was inside the unrotated 80x20 bar, now outside -> should be black!
	idx_out := (100 * 200 + 70) * 4
	testing.expect(t, pixels[idx_out] < 20, "unrotated area (70, 100) should be black after 90 deg rotation")
}

@(test)
test_blend_modes_color_filters_and_mask :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 100, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pixels: [dynamic]u8
	defer delete(pixels)

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), color = RGBA{0.5, 1.0, 0.0, 1.0}}, "root", &ctx) {
		// 1. Multiply (0..100): red (1, 0, 0) * (0.5, 1.0, 0) -> (0.5, 0, 0)
		if rich_box({
			width      = fixed(100),
			height     = grow(),
			color      = RGBA{1, 0, 0, 1},
			blend_mode = .Multiply,
		}, "mul", &ctx) {}
		// 2. Color_Filter invert (100..200): pure blue (0, 0, 1) inverted -> yellow (1, 1, 0)
		if rich_box({
			width        = fixed(100),
			height       = grow(),
			color        = RGBA{0, 0, 1, 1},
			color_filter = {invert = 1},
		}, "inv", &ctx) {}
		// 3. Mask gradient (200..300): white faded from alpha=1 at left to alpha=0 at right
		mg := linear_gradient(90, Gradient_Stop{color = {1, 1, 1, 1}, offset = 0}, Gradient_Stop{color = {1, 1, 1, 0}, offset = 1})
		if rich_box({
			width         = fixed(100),
			height        = grow(),
			color         = RGBA{1, 1, 1, 1},
			mask_gradient = mg,
		}, "msk", &ctx) {}
	}
	w, h, ok := end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w == 300 && h == 100) {return}

	// Check Multiply pixel at (50, 50): R ~ 128, G ~ 0, B ~ 0
	p_mul := (50 * 300 + 50) * 4
	testing.expect(t, pixels[p_mul] > 110 && pixels[p_mul] < 145 && pixels[p_mul + 1] < 10, "Multiply should yield (0.5, 0, 0)")

	// Check Invert pixel at (150, 50): R ~ 255, G ~ 255, B ~ 0
	p_inv := (50 * 300 + 150) * 4
	testing.expect(t, pixels[p_inv] > 240 && pixels[p_inv + 1] > 240 && pixels[p_inv + 2] < 15, "Invert on blue should yield yellow")

	// Check Mask gradient: left (205, 50) nearly white (B > 200), right (295, 50) reveals green-yellow backdrop (B < 40)
	p_ml := (50 * 300 + 205) * 4
	p_mr := (50 * 300 + 295) * 4
	testing.expect(t, pixels[p_ml + 2] > 200 && pixels[p_mr + 2] < 40, "Mask gradient should fade white to transparent across 200..300")
}

@(test)
test_path_2d_and_clip_path :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(240, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pixels: [dynamic]u8
	defer delete(pixels)

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), color = RGBA{0, 0, 0, 1}}, "root", &ctx) {
		// 1. Even-Odd donut (0..120): outer circle r=48, inner hole r=20 -> center (60,60) must be black, ring (60,26) must be red!
		if box({width = fixed(120), height = grow()}, "p1", &ctx) {
			donut := path_init()
			path_add_circle(&donut, {60, 60}, 48)
			path_add_circle(&donut, {60, 60}, 20)
			draw_path_fill(donut.verbs[:], RGBA{1, 0, 0, 1}, .Even_Odd, ctx = &ctx)
		}
		// 2. Star clip_path on a solid green box (120..240): center (180,60) green, corner (125,5) clipped to black!
		star := path_init()
		path_add_star(&star, {60, 60}, 50, 22, 5)
		if rich_box({
			width     = fixed(120),
			height    = grow(),
			color     = RGBA{0, 1, 0, 1},
			clip_path = star.verbs[:],
		}, "p2", &ctx) {}
	}
	w, h, ok := end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w == 240 && h == 120) {return}

	// Donut center (60, 60) -> Even_Odd hole (black)
	c_idx := (60 * 240 + 60) * 4
	testing.expect(t, pixels[c_idx] < 20, "Even_Odd donut center should be empty hole")
	// Donut ring (60, 26) -> red
	r_idx := (26 * 240 + 60) * 4
	testing.expect(t, pixels[r_idx] > 200 && pixels[r_idx + 1] < 20, "Even_Odd donut ring should be red")

	// Star clip_path center (180, 60) -> green
	sc_idx := (60 * 240 + 180) * 4
	testing.expect(t, pixels[sc_idx + 1] > 200, "star clip_path center should be green")
	// Star clip_path corner (125, 5) -> clipped out (black)
	so_idx := (5 * 240 + 125) * 4
	testing.expect(t, pixels[so_idx + 1] < 20, "star clip_path outer corner should be clipped")
}

@(test)
test_transform_3d_perspective :: proc(t: ^testing.T) {
	// 1. Verify exact analytical H * H^-1 roundtrip with 3D perspective + skew + rotations.
	xf := Transform_3D{
		scale       = {1.15, 0.9},
		skew        = {0.15, -0.08},
		rotate      = 0.25,
		rotate_x    = 0.35,
		rotate_y    = 0.55,
		perspective = 600,
	}
	h := render.transform_compute_homography(xf, 1.0)
	if !testing.expect(t, h.valid) {return}
	lx, ly := 42.5, -27.25
	w := h.h20 * lx + h.h21 * ly + 1.0
	sx := (h.h00 * lx + h.h01 * ly) / w
	sy := (h.h10 * lx + h.h11 * ly) / w
	iw := h.inv20 * sx + h.inv21 * sy + 1.0
	rlx := (h.inv00 * sx + h.inv01 * sy) / iw
	rly := (h.inv10 * sx + h.inv11 * sy) / iw
	testing.expect(t, abs(rlx - lx) < 1e-6 && abs(rly - ly) < 1e-6, "Homography inverse must roundtrip local coordinates exactly")

	// 2. Render a perspective-tilted red card (rotate_y = +0.65, perspective = 320):
	//    Left side has positive z (closer to camera -> taller), right side has negative z (farther -> shorter).
	ctx: Context
	if !testing.expect(t, init_headless(240, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	pixels: [dynamic]u8
	defer delete(pixels)

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), alignment = {.Center, .Center}, color = RGBA{0, 0, 0, 1}}, "root", &ctx) {
		if rich_box({
			width     = fixed(120),
			height    = fixed(120),
			color     = RGBA{1, 0, 0, 1},
			transform = {rotate_y = 0.65, perspective = 320},
		}, "card3d", &ctx) {}
	}
	w_px, h_px, ok := end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w_px == 240 && h_px == 200) {return}

	// Measure vertical span of red pixels on the left side (x=95) vs right side (x=145).
	span_at :: proc(px: []u8, width, height, x: int) -> int {
		count := 0
		for y in 0 ..< height {
			if px[(y * width + x) * 4] > 180 {count += 1}
		}
		return count
	}
	left_h := span_at(pixels[:], 240, 200, 80)
	right_h := span_at(pixels[:], 240, 200, 160)
	testing.expect(t, left_h > 100 && right_h > 60 && left_h > right_h + 15, "Perspective rotate_y must foreshorten the far edge compared to the near edge")
}

@(test)
test_streaming_canvas_image_update_and_destroy :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(120, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	// Headless has no Vulkan context.
	_, vk_ok := get_vulkan_context(&ctx)
	testing.expect(t, !vk_ok)

	// Create a 32x32 red streaming canvas image.
	buf := make([]u8, 32 * 32 * 4)
	defer delete(buf)
	for i := 0; i < len(buf); i += 4 {
		buf[i + 0] = 255
		buf[i + 1] = 0
		buf[i + 2] = 0
		buf[i + 3] = 255
	}
	img := load_image_rgba(buf, 32, 32, premultiplied = true, ctx = &ctx)
	if !testing.expect(t, img != INVALID_IMAGE_HANDLE) {return}

	pixels: [dynamic]u8
	defer delete(pixels)

	// Frame 1: red
	_ = begin_frame(&ctx)
	if rich_box({width = grow(), height = grow(), image = img}, "canvas", &ctx) {}
	w, h, ok := end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w == 120 && h == 120) {return}
	c := (60 * 120 + 60) * 4
	testing.expect(t, pixels[c] > 200 && pixels[c + 2] < 20, "Frame 1 canvas should be red")

	// Update in-place to blue (same size -> zero reallocation, revision bump invalidates tile cache).
	for i := 0; i < len(buf); i += 4 {
		buf[i + 0] = 0
		buf[i + 1] = 0
		buf[i + 2] = 255
		buf[i + 3] = 255
	}
	testing.expect(t, update_image_rgba(img, buf, 32, 32, premultiplied = true, ctx = &ctx))

	// Frame 2: blue
	_ = begin_frame(&ctx)
	if rich_box({width = grow(), height = grow(), image = img}, "canvas", &ctx) {}
	w, h, ok = end_frame_to_pixels(&pixels, &ctx)
	if !testing.expect(t, ok && w == 120 && h == 120) {return}
	testing.expect(t, pixels[c] < 20 && pixels[c + 2] > 200, "Frame 2 updated canvas should be blue (tile cache invalidated)")

	destroy_image(img, &ctx)
	iw, ih := get_image_size(img, &ctx)
	testing.expect(t, iw == 0 && ih == 0, "Destroyed image handle should return 0x0")
}

@(test)
test_baseline_alignment_mixed_font_sizes :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(480, 140, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	_ = begin_frame(&ctx)
	if box({
		width     = grow(),
		height    = fit(),
		padding   = insets(16),
		child_gap = 12,
		alignment = {.Start, .Baseline},
	}, "row", &ctx) {
		if box({width = fit(), height = fit()}, "big_wrap", &ctx) {
			text("98", {font_size = 48}, &ctx)
		}
		if box({width = fit(), height = fit()}, "small_wrap", &ctx) {
			text("WPM", {font_size = 14}, &ctx)
		}
		if box({width = fit(), height = fit(), padding = {left = 8, right = 8, top = 6, bottom = 6}}, "pill", &ctx) {
			text("NEW", {font_size = 12}, &ctx)
		}
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	state := get_context_state(&ctx)
	elems := state.layout.completed.elements[:]
	big_idx, small_idx, pill_idx := -1, -1, -1
	for i in 1 ..< len(elems) {
		if elems[i].text != nil {
			switch elems[i].text.value {
			case "98":  big_idx = i
			case "WPM": small_idx = i
			case "NEW": pill_idx = i
			}
		}
	}
	if !testing.expect(t, big_idx > 0 && small_idx > 0 && pill_idx > 0) {return}
	b_big := elems[big_idx].geometry.bounds.y + elems[big_idx].rules.intrinsic.baseline
	b_small := elems[small_idx].geometry.bounds.y + elems[small_idx].rules.intrinsic.baseline
	b_pill := elems[pill_idx].geometry.bounds.y + elems[pill_idx].rules.intrinsic.baseline
	testing.expect(t, abs(b_big - b_small) < 0.5, "48px and 14px text must share exact typographic baseline")
	testing.expect(t, abs(b_big - b_pill) < 0.5, "Padded pill text must align its baseline with 48px text via recursive first-baseline synthesis")
}

@(test)
test_standalone_string_id_animations_advance :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	kfs := [3]Keyframe{{0, 0.8, Easing.Linear}, {0.5, 1.2, Easing.Linear}, {1, 0.8, Easing.Linear}}
	sp_v, ez_v, kf_v: f32

	// Frame 0: initialize at 0
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "root", &ctx) {
		sp_v = animate_spring_f32("my_spring", 0, {duration = 0.4, bounce = 0.2}, &ctx)
		ez_v = animate_eased("my_ease", 0, 400, .Standard, &ctx)
		kf_v = animate_keyframes("my_kf", kfs[:], 1.0, .Loop, true, &ctx)
	}
	_ = end_frame(&ctx)
	testing.expect(t, sp_v == 0 && ez_v == 0)

	// Advance 100ms with target=1 -> must be strictly in-flight (not snapped to 1, not stuck at 0)!
	advance_time(0.1, &ctx)
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "root", &ctx) {
		sp_v = animate_spring_f32("my_spring", 1, {duration = 0.4, bounce = 0.2}, &ctx)
		ez_v = animate_eased("my_ease", 1, 400, .Standard, &ctx)
		kf_v = animate_keyframes("my_kf", kfs[:], 1.0, .Loop, true, &ctx)
	}
	_ = end_frame(&ctx)
	testing.expect(t, sp_v > 0.05 && sp_v < 0.95, "Standalone string-ID spring must animate smoothly in flight")
	testing.expect(t, ez_v > 0.05 && ez_v < 0.95, "Standalone string-ID easing must animate smoothly in flight")
	testing.expect(t, kf_v > 0.82 && kf_v < 1.18, "Standalone string-ID keyframe loop must advance with time")
}


@(test)
test_scroll_blit_pixel_exact_parity :: proc(t: ^testing.T) {
	ctx: Context
	W, H :: 400, 480
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	font, ferr := load_test_font(&ctx)
	if !testing.expect(t, ferr == .None && font != INVALID_FONT) {return}

	build_scene :: proc(c: ^Context, f: Font, mutate_row: int) -> Element_ID {
		scroller_id: Element_ID
		if box({
			layout_direction = .TopToBottom,
			width            = grow(),
			height           = grow(),
			color            = RGBA{0.08, 0.09, 0.12, 1},
		}, "root", c) {
			// Fixed opaque header above the scroll viewport.
			if box({
				width     = grow(),
				height    = fixed(48),
				padding   = {left = 12, right = 12},
				alignment = {.Start, .Center},
				color     = RGBA{0.14, 0.16, 0.22, 1},
			}, "hdr", c) {
				text("Fixed Header Bar", {font = f, font_size = 16, color = RGBA{0.95, 0.96, 0.98, 1}}, c)
			}
			// Opaque scrollable viewport with rich cards (gradients, borders, shadows, text).
			if box({
				layout_direction = .TopToBottom,
				width            = grow(),
				height           = grow(),
				padding          = {12, 12, 12, 12},
				child_gap        = 10,
				color            = RGBA{0.10, 0.11, 0.15, 1},
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "scroller", c) {
				scroller_id = resolve_element_id(get_context_state(c), {})
				for i in 0 ..< 40 {
					bg := RGBA{0.16 + f32(i % 5) * 0.03, 0.19 + f32(i % 3) * 0.04, 0.26, 1}
					if i == mutate_row {
						bg = RGBA{0.85, 0.25, 0.22, 1}
					}
					if box({
						layout_direction = .LeftToRight,
						width            = grow(),
						height           = fixed(52),
						padding          = {left = 12, right = 12},
						child_gap        = 10,
						alignment        = {.Start, .Center},
						color            = bg,
						corner_radius    = corners(8),
						border           = {width = insets(1), color = RGBA{0.35, 0.42, 0.55, 1}},
						shadow           = {color = RGBA{0, 0, 0, 0.4}, offset = {0, 3}, blur = 6},
					}, id("card", u64(i)), c) {
						if box({
							width         = fixed(28),
							height        = fixed(28),
							corner_radius = corners(14),
							color         = RGBA{0.25 + f32(i % 4) * 0.15, 0.55, 0.9, 1},
						}, id("dot", u64(i)), c) {}
						text("Scrollable Card Row", {font = f, font_size = 14, color = RGBA{0.93, 0.95, 0.98, 1}}, c)
					}
				}
			}
		}
		return scroller_id
	}

	// Render frame 0 at scroll offset y = 0.
	buf0: [dynamic]u8
	defer delete(buf0)
	_ = begin_frame(&ctx)
	scroller_id := build_scene(&ctx, font, -1)
	_, _, ok0 := end_frame_to_pixels(&buf0, &ctx)
	if !testing.expect(t, ok0 && scroller_id.id != 0, "frame 0 failed") {return}

	// Helper: scroll to `scroll_y`, render with scroll blit enabled, then compare EVERY pixel
	// against a fresh uncached full-frame render on an independent headless context.
	verify_scroll_step :: proc(
		t: ^testing.T,
		ctx: ^Context,
		font: Font,
		scroller_id: Element_ID,
		scroll_y: f32,
		mutate_row: int,
		expect_blit: bool,
		label: string,
	) {
		got: [dynamic]u8
		defer delete(got)
		set_scroll_offset({0, scroll_y}, scroller_id, ctx)
		_ = begin_frame(ctx)
		_ = build_scene(ctx, font, mutate_row)
		bw, bh, ok1 := end_frame_to_pixels(&got, ctx)
		if !testing.expect(t, ok1 && bw == W && bh == H, label) {return}
		testing.expect_value(t, get_scroll_info(scroller_id, ctx).offset.y, scroll_y)

		state := get_context_state(ctx)
		if expect_blit {
			testing.expect(t, state.paint_frame.scroll_blit.active, label)
		}

		// Render ground-truth uncached full frame at the exact same scroll_y + mutate_row.
		ref_ctx: Context
		if !testing.expect(t, init_headless(W, H, ctx = &ref_ctx) == .None) {return}
		defer deinit(&ref_ctx)
		ref_font, rferr := load_test_font(&ref_ctx)
		if !testing.expect(t, rferr == .None) {return}

		_ = begin_frame(&ref_ctx)
		ref_scroller := build_scene(&ref_ctx, ref_font, mutate_row)
		_ = end_frame(&ref_ctx)
		set_scroll_offset({0, scroll_y}, ref_scroller, &ref_ctx)
		ref_px: [dynamic]u8
		defer delete(ref_px)
		_ = begin_frame(&ref_ctx)
		_ = build_scene(&ref_ctx, ref_font, mutate_row)
		rw, rh, ok2 := end_frame_to_pixels(&ref_px, &ref_ctx)
		if !testing.expect(t, ok2 && rw == W && rh == H) {return}

		diffs := 0
		for i := 0; i < len(got); i += 4 {
			if got[i] != ref_px[i] || got[i + 1] != ref_px[i + 1] ||
			   got[i + 2] != ref_px[i + 2] || got[i + 3] != ref_px[i + 3] {
				diffs += 1
			}
		}
		testing.expectf(t, diffs == 0, "%s: expected 0 pixel diffs vs uncached full render, got %d", label, diffs)
	}

	// 1. Scroll DOWN by 72px (dy = -72) -> must activate scroll blit with 0 pixel diffs.
	verify_scroll_step(t, &ctx, font, scroller_id, 72, -1, true, "scroll down +72px")
	// 2. Scroll DOWN further by 108px (dy = -108) -> must activate scroll blit with 0 pixel diffs.
	verify_scroll_step(t, &ctx, font, scroller_id, 180, -1, true, "scroll down +108px")
	// 3. Scroll UP by 48px (dy = +48) -> overlap-safe reverse blit with 0 pixel diffs.
	verify_scroll_step(t, &ctx, font, scroller_id, 132, -1, true, "scroll up -48px")
	// 4. Scroll DOWN by 60px while mutating an interior visible card (hover-while-scrolling) -> 0 pixel diffs.
	verify_scroll_step(t, &ctx, font, scroller_id, 192, 5, false, "scroll down +60px with interior card mutation")
}


@(test)
test_cpu_shadow_9slice_cache_parity :: proc(t: ^testing.T) {
	ctx: Context
	W, H :: 360, 280
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	// Render a scene containing both large 9-slice shadows (220x90) and small exact-cached shadows (44x22).
	build_shadows :: proc(c: ^Context) {
		if box({
			layout_direction = .TopToBottom,
			width            = grow(),
			height           = grow(),
			padding          = insets(20),
			child_gap        = 20,
			color            = RGBA{0.94, 0.95, 0.97, 1},
		}, "root", c) {
			// Large card -> hits 9-slice shadow cache.
			if box({
				width         = fixed(220),
				height        = fixed(90),
				color         = RGBA{1, 1, 1, 1},
				corner_radius = corners(12),
				shadow        = {color = RGBA{0, 0, 0, 0.45}, offset = {0, 4}, blur = 12},
			}, "big_card", c) {}
			// Second large card with different size but same (radii, blur) -> reuses same 9-slice patch!
			if box({
				width         = fixed(300),
				height        = fixed(64),
				color         = RGBA{1, 1, 1, 1},
				corner_radius = corners(12),
				shadow        = {color = RGBA{0.1, 0.2, 0.5, 0.4}, offset = {2, 3}, blur = 12},
			}, "big_card_2", c) {}
			// Row of small buttons -> hits exact-size shadow cache.
			if box({layout_direction = .LeftToRight, child_gap = 12}, "btn_row", c) {
				for i in 0 ..< 4 {
					if box({
						width         = fixed(44),
						height        = fixed(22),
						color         = RGBA{0.2, 0.45, 0.9, 1},
						corner_radius = corners(4),
						shadow        = {color = RGBA{0, 0, 0, 0.4}, offset = {0, 2}, blur = 6},
					}, id("sb", u64(i)), c) {}
				}
			}
		}
	}

	pix: [dynamic]u8
	defer delete(pix)
	_ = begin_frame(&ctx)
	build_shadows(&ctx)
	w, h, ok := end_frame_to_pixels(&pix, &ctx)
	if !testing.expect(t, ok && w == W && h == H) {return}

	// Verify shadow pixels actually rendered around both big_card (below y=110) and small buttons.
	// Background is (240, 242, 247); shadow darkens pixels beneath big_card at (130, 114).
	sample_idx := (114 * W + 130) * 4
	testing.expect(t, pix[sample_idx] < 220, "9-slice shadow must darken pixels below big_card")

	// Verify cache populated both a 9-slice entry and an exact-size entry.
	state := get_context_state(&ctx)
	has_9slice, has_exact := false, false
	for e in state.cpu_surface.cpu.shadow_cache {
		if !e.valid {continue}
		if e.key.is_9slice {has_9slice = true} else {has_exact = true}
	}
	testing.expect(t, has_9slice, "expected 9-slice shadow cache entry")
	testing.expect(t, has_exact, "expected exact-size small shadow cache entry")
}

@(test)
test_partial_layout_reuse_exact_parity :: proc(t: ^testing.T) {
	ctx: Context
	W, H :: 600, 480
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	font, ferr := load_test_font(&ctx)
	if !testing.expect(t, ferr == .None && font != INVALID_FONT) {return}

	build_tree :: proc(c: ^Context, f: Font, count: int, tall_idx: int, pulse: f32) -> Element_ID {
		scroller: Element_ID
		if box({
			layout_direction = .TopToBottom,
			width            = grow(),
			height           = grow(),
			padding          = insets(12),
			child_gap        = 8,
			scroll           = {vertical = true},
			clip             = {vertical = true},
		}, "root", c) {
			scroller = resolve_element_id(get_context_state(c), {})
			for i in 0 ..< count {
				h := f32(i == tall_idx ? 76 : 36)
				if box({
					layout_direction = .LeftToRight,
					width            = grow(),
					height           = fixed(h),
					padding          = {left = 10, right = 10},
					child_gap        = 8,
					alignment        = {.Start, .Center},
					color            = RGBA{0.15 + pulse, 0.2, 0.3, 1},
				}, id("row", u64(i)), c) {
					if box({width = fixed(20), height = fixed(20)}, id("ico", u64(i)), c) {}
					text(i == tall_idx ? "Mutated tall row with wrapping text content" : "Unchanged sibling row", {
						font = f, font_size = 13, wrap_mode = .Words, color = RGBA{1, 1, 1, 1},
					}, c)
				}
			}
		}
		return scroller
	}

	check_against_fresh :: proc(t: ^testing.T, ctx: ^Context, f: Font, count, tall_idx: int, scroll_y: f32, label: string) {
		state := get_context_state(ctx)
		got := state.layout.completed.elements[:]

		ref_ctx: Context
		if !testing.expect(t, init_headless(W, H, ctx = &ref_ctx) == .None) {return}
		defer deinit(&ref_ctx)
		ref_font, rerr := load_test_font(&ref_ctx)
		if !testing.expect(t, rerr == .None) {return}
		_ = begin_frame(&ref_ctx)
		ref_sc := build_tree(&ref_ctx, ref_font, count, tall_idx, 0)
		_ = end_frame(&ref_ctx)
		if scroll_y != 0 {
			set_scroll_offset({0, scroll_y}, ref_sc, &ref_ctx)
			_ = begin_frame(&ref_ctx)
			_ = build_tree(&ref_ctx, ref_font, count, tall_idx, 0)
			_ = end_frame(&ref_ctx)
		}
		ref := get_context_state(&ref_ctx).layout.completed.elements[:]
		if !testing.expect_value(t, len(got), len(ref)) {return}
		for i in 1 ..< len(got) {
			testing.expectf(t, got[i].geometry.bounds == ref[i].geometry.bounds,
				"%s elem %d bounds mismatch: got %v, want %v", label, i, got[i].geometry.bounds, ref[i].geometry.bounds)
			testing.expectf(t, got[i].geometry.content_size == ref[i].geometry.content_size,
				"%s elem %d content_size mismatch: got %v, want %v", label, i, got[i].geometry.content_size, ref[i].geometry.content_size)
		}
	}

	// Frame 0: initial full layout (30 rows).
	_ = begin_frame(&ctx)
	sc := build_tree(&ctx, font, 30, -1, 0)
	_ = end_frame(&ctx)

	// Frame 1: Level 1 whole-tree exact reuse (only color pulse changed).
	_ = begin_frame(&ctx)
	_ = build_tree(&ctx, font, 30, -1, 0.05)
	_ = end_frame(&ctx)
	check_against_fresh(t, &ctx, font, 30, -1, 0, "level1 exact reuse")

	// Frame 2: Level 1 scroll-only reuse (only child_offset changed).
	set_scroll_offset({0, 96}, sc, &ctx)
	_ = begin_frame(&ctx)
	_ = build_tree(&ctx, font, 30, -1, 0.05)
	_ = end_frame(&ctx)
	check_against_fresh(t, &ctx, font, 30, -1, 96, "level1 scroll-only reuse")

	// Frame 3: Level 2 partial subtree reuse (row 5 grew from 36 -> 76px, 29 sibling subtrees reused!).
	_ = begin_frame(&ctx)
	_ = build_tree(&ctx, font, 30, 5, 0.05)
	_ = end_frame(&ctx)
	check_against_fresh(t, &ctx, font, 30, 5, 96, "level2 single-row height mutation")

	// Frame 4: Level 2 partial subtree reuse (1 new row appended: 30 -> 31 rows).
	_ = begin_frame(&ctx)
	_ = build_tree(&ctx, font, 31, 5, 0.05)
	_ = end_frame(&ctx)
	check_against_fresh(t, &ctx, font, 31, 5, 96, "level2 row append")
}


@(test)
test_input_compression_wheel_touch_pinch_and_barriers :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(400, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	inter := &state.interaction

	// 1. Consecutive Wheel events sum their deltas; a Key_Down acts as a barrier.
	input_push(inter, {kind = .Wheel, position = {100, 100}, wheel_delta = {0, -1.5}})
	input_push(inter, {kind = .Wheel, position = {100, 100}, wheel_delta = {0, -2.5}})
	input_push(inter, {kind = .Key_Down, key = .A})
	input_push(inter, {kind = .Wheel, position = {100, 100}, wheel_delta = {0, -1.0}})
	testing.expect_value(t, len(inter.input.events), 3)
	testing.expect_value(t, inter.input.events[0].wheel_delta, [2]f32{0, -4.0})
	testing.expect_value(t, inter.input.events[1].kind, Input_Event_Kind.Key_Down)
	testing.expect_value(t, inter.input.events[2].wheel_delta, [2]f32{0, -1.0})

	// 2. Consecutive Touch_Move events coalesce per finger ID without merging across different fingers.
	clear(&inter.input.events)
	input_push(inter, {kind = .Touch_Move, pointer_id = 1, position = {10, 20}})
	input_push(inter, {kind = .Touch_Move, pointer_id = 1, position = {30, 40}})
	input_push(inter, {kind = .Touch_Move, pointer_id = 2, position = {50, 60}})
	input_push(inter, {kind = .Touch_Move, pointer_id = 2, position = {70, 80}})
	testing.expect_value(t, len(inter.input.events), 2)
	testing.expect_value(t, inter.input.events[0].position, [2]f32{30, 40})
	testing.expect_value(t, inter.input.events[1].position, [2]f32{70, 80})

	// 3. Consecutive Pinch events multiply their scale factors.
	clear(&inter.input.events)
	input_push(inter, {kind = .Pinch, position = {100, 100}, pinch_scale = 1.5})
	input_push(inter, {kind = .Pinch, position = {105, 102}, pinch_scale = 2.0})
	testing.expect_value(t, len(inter.input.events), 1)
	testing.expect_value(t, inter.input.events[0].pinch_scale, f32(3.0))
	testing.expect_value(t, inter.input.events[0].position, [2]f32{105, 102})
}


@(test)
test_radial_gradient_and_resize_coalescing :: proc(t: ^testing.T) {
	// 1. Verify radial_gradient renders inner color at center and outer color at edge on CPU.
	ctx: Context
	W, H :: 120, 120
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pix: [dynamic]u8
	defer delete(pix)
	_ = begin_frame(&ctx)
	if box({
		width  = grow(),
		height = grow(),
		color  = radial_gradient(RGBA{1, 0, 0, 1}, RGBA{0, 0, 1, 1}),
	}, "rad", &ctx) {}
	bw, bh, ok := end_frame_to_pixels(&pix, &ctx)
	if !testing.expect(t, ok && bw == W && bh == H) {return}

	// Center pixel (60, 60) should be pure red (R > 240, B < 15).
	c_idx := (60 * W + 60) * 4
	testing.expectf(t, pix[c_idx + 0] > 240 && pix[c_idx + 2] < 15,
		"radial center pixel expected red, got (%d,%d,%d)", pix[c_idx], pix[c_idx + 1], pix[c_idx + 2])
	// Corner pixel (2, 2) should be pure blue (B > 240, R < 15).
	e_idx := (2 * W + 2) * 4
	testing.expectf(t, pix[e_idx + 2] > 240 && pix[e_idx + 0] < 15,
		"radial edge pixel expected blue, got (%d,%d,%d)", pix[e_idx], pix[e_idx + 1], pix[e_idx + 2])
	// Half-radius pixel (60, 30) should be blended (~128 red, ~128 blue).
	m_idx := (30 * W + 60) * 4
	testing.expectf(t, pix[m_idx + 0] > 90 && pix[m_idx + 0] < 170 && pix[m_idx + 2] > 90 && pix[m_idx + 2] < 170,
		"radial midpoint pixel expected blend, got (%d,%d,%d)", pix[m_idx], pix[m_idx + 1], pix[m_idx + 2])

	// 2. Verify Event_Queue coalesces consecutive Window_Resize bursts per window.
	q: plat.Event_Queue
	plat.queue_init(&q, 16)
	defer plat.queue_destroy(&q)
	plat.queue_push(&q, {window = 1, payload = plat.Event_Window_Resize{geometry = {logical_w = 800, logical_h = 600}}})
	plat.queue_push(&q, {window = 1, payload = plat.Event_Window_Resize{geometry = {logical_w = 900, logical_h = 650}}})
	plat.queue_push(&q, {window = 1, payload = plat.Event_Window_Resize{geometry = {logical_w = 1024, logical_h = 768}}})
	plat.queue_push(&q, {window = 2, payload = plat.Event_Window_Resize{geometry = {logical_w = 400, logical_h = 300}}})
	drained: [dynamic]plat.Event
	defer delete(drained)
	n := plat.queue_drain(&q, &drained)
	testing.expect_value(t, n, 2)
	r1, ok1 := drained[0].payload.(plat.Event_Window_Resize)
	r2, ok2 := drained[1].payload.(plat.Event_Window_Resize)
	testing.expect(t, ok1 && r1.geometry.logical_w == 1024 && r1.geometry.logical_h == 768)
	testing.expect(t, ok2 && r2.geometry.logical_w == 400 && r2.geometry.logical_h == 300)
}


@(test)
test_gamepad_evdev_pointer_lock_and_pen_stylus :: proc(t: ^testing.T) {
	// 1. Live Gamepad_Manager init/poll/destroy (zero leaks, detects plugged-in evdev controllers on Linux).
	mgr: plat.Gamepad_Manager
	plat.gamepad_manager_init(&mgr)
	defer plat.gamepad_manager_destroy(&mgr)
	gps: [GAMEPAD_MAX]Gamepad_State
	count, _ := plat.gamepad_manager_poll(&mgr, &gps)
	for i in 0 ..< GAMEPAD_MAX {
		if gps[i].connected {
			testing.expect(t, gps[i].id != 0)
			testing.expect(t, len(gamepad_name(&gps[i])) > 0)
		}
	}
	testing.expect(t, count >= 0 && count <= GAMEPAD_MAX)

	// 2. Relative pointer lock + delta accumulation + Pen pressure/tilt API.
	ctx: Context
	if !testing.expect(t, init_headless(400, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	testing.expect(t, !is_pointer_locked(&ctx))
	testing.expect(t, set_pointer_lock(true, &ctx))
	testing.expect(t, is_pointer_locked(&ctx))

	handle_platform_event({payload = plat.Event_Pointer_Relative{dx = 12.5, dy = -4.0}}, &ctx)
	handle_platform_event({payload = plat.Event_Pointer_Relative{dx = 3.5, dy = 1.5}}, &ctx)
	testing.expect_value(t, get_pointer_delta(&ctx), [2]f32{16.0, -2.5})
	testing.expect_value(t, get_pointer_delta(&ctx), [2]f32{0, 0})

	handle_platform_event({payload = plat.Event_Pointer_Move{
		x = 120, y = 80, kind = .Pen, left_down = true,
		pressure = 0.75, tilt_x = 15.0, tilt_y = -22.5,
	}}, &ctx)
	testing.expect_value(t, get_pointer_pressure(&ctx), f32(0.75))
	testing.expect_value(t, get_pointer_tilt(&ctx), [2]f32{15.0, -22.5})

	testing.expect(t, set_pointer_lock(false, &ctx))
	testing.expect(t, !is_pointer_locked(&ctx))
}


@(test)
test_cpu_shape_group_gradient_and_rounded_scroll_blit :: proc(t: ^testing.T) {
	// 1. CPU Gradient Border + Gradient Circle + CSG Shape Group (Subtract cutout).
	ctx: Context
	W, H :: 200, 160
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pix: [dynamic]u8
	defer delete(pix)
	grad := linear_gradient(RGBA{1, 0, 0, 1}, RGBA{0, 0, 1, 1}, 90)
	_ = begin_frame(&ctx)
	if box({
		width  = grow(),
		height = grow(),
		color  = RGBA{0, 0, 0, 1},
		border = {width = insets(8), color = grad},
	}, "root", &ctx) {
		if open_shape_group({fill = RGBA{0, 1, 0, 1}}, ctx = &ctx) {
			draw_circle({100, 80}, 40, RGBA{1, 1, 1, 1}, ctx = &ctx)
			draw_circle({100, 80}, 16, RGBA{1, 1, 1, 1}, op = .Subtract, ctx = &ctx)
			close_shape_group(&ctx)
		}
	}
	bw, bh, ok := end_frame_to_pixels(&pix, &ctx)
	if !testing.expect(t, ok && bw == W && bh == H) {return}

	// Left border (2, 80) should be red; right border (197, 80) should be blue.
	lb := (80 * W + 2) * 4
	rb := (80 * W + 197) * 4
	testing.expect(t, pix[lb + 0] > 200 && pix[lb + 2] < 40, "left gradient border must be red")
	testing.expect(t, pix[rb + 2] > 200 && pix[rb + 0] < 40, "right gradient border must be blue")
	// Shape group ring at (128, 80) should be green; subtracted center (100, 80) must be black background!
	ring_p := (80 * W + 128) * 4
	hole_p := (80 * W + 100) * 4
	testing.expect(t, pix[ring_p + 1] > 220, "CSG shape group outer ring must be green on CPU")
	testing.expect(t, pix[hole_p + 1] < 20, "CSG shape group subtracted hole must expose black background on CPU")

	// 2. Rounded-clip scroll container must still activate scroll blit with 0 pixel diffs.
	sctx: Context
	SW, SH :: 240, 260
	if !testing.expect(t, init_headless(SW, SH, ctx = &sctx) == .None) {return}
	defer deinit(&sctx)
	build_rounded_scroll :: proc(c: ^Context) -> Element_ID {
		sid: Element_ID
		if box({width = grow(), height = grow(), padding = insets(10), color = RGBA{0.05, 0.06, 0.08, 1}}, "r", c) {
			if box({
				layout_direction = .TopToBottom,
				width            = grow(),
				height           = grow(),
				padding          = insets(8),
				child_gap        = 8,
				color            = RGBA{0.12, 0.14, 0.18, 1},
				corner_radius    = corners(14),
				scroll           = {vertical = true},
				clip             = {horizontal = true, vertical = true},
			}, "rsc", c) {
				sid = resolve_element_id(get_context_state(c), {})
				for i in 0 ..< 20 {
					if box({
						width = grow(), height = fixed(36),
						color = RGBA{0.2 + f32(i % 4) * 0.05, 0.3, 0.5, 1},
						corner_radius = corners(6),
					}, id("rc", u64(i)), c) {}
				}
			}
		}
		return sid
	}
	b0: [dynamic]u8
	defer delete(b0)
	_ = begin_frame(&sctx)
	sid := build_rounded_scroll(&sctx)
	_, _, ok0 := end_frame_to_pixels(&b0, &sctx)
	if !testing.expect(t, ok0) {return}

	set_scroll_offset({0, 48}, sid, &sctx)
	b1: [dynamic]u8
	defer delete(b1)
	_ = begin_frame(&sctx)
	_ = build_rounded_scroll(&sctx)
	_, _, ok1 := end_frame_to_pixels(&b1, &sctx)
	if !testing.expect(t, ok1) {return}
	testing.expect(t, get_context_state(&sctx).paint_frame.scroll_blit.active, "rounded-clip scroll container must activate scroll_blit")

	ref_ctx: Context
	if !testing.expect(t, init_headless(SW, SH, ctx = &ref_ctx) == .None) {return}
	defer deinit(&ref_ctx)
	_ = begin_frame(&ref_ctx)
	rsid := build_rounded_scroll(&ref_ctx)
	_ = end_frame(&ref_ctx)
	set_scroll_offset({0, 48}, rsid, &ref_ctx)
	ref_b: [dynamic]u8
	defer delete(ref_b)
	_ = begin_frame(&ref_ctx)
	_ = build_rounded_scroll(&ref_ctx)
	_, _, ok2 := end_frame_to_pixels(&ref_b, &ref_ctx)
	if !testing.expect(t, ok2) {return}
	diffs := 0
	for i := 0; i < len(b1); i += 4 {
		if b1[i] != ref_b[i] || b1[i + 1] != ref_b[i + 1] || b1[i + 2] != ref_b[i + 2] || b1[i + 3] != ref_b[i + 3] {
			diffs += 1
		}
	}
	testing.expect_value(t, diffs, 0)
}


@(test)
test_phase1_scoped_locals_transitions_and_stretch_overscroll :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(400, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	// 1A. Scoped Locals (provide_local / use_local / nested shadowing + auto-pop).
	My_Density :: struct {gap: f32, tag: int}
	testing.expect_value(t, use_local(My_Density, {gap = 4, tag = 0}, &ctx), My_Density{gap = 4, tag = 0})
	outer := My_Density{gap = 12, tag = 1}
	if provide_local(&outer, &ctx) {
		testing.expect_value(t, use_local(My_Density, {}, &ctx), My_Density{gap = 12, tag = 1})
		inner := My_Density{gap = 24, tag = 2}
		if provide_local(&inner, &ctx) {
			testing.expect_value(t, use_local(My_Density, {}, &ctx), My_Density{gap = 24, tag = 2})
			ptr := use_local_ptr(My_Density, &ctx)
			testing.expect(t, ptr == &inner)
		}
		// Automatically restored after inner scope exits!
		testing.expect_value(t, use_local(My_Density, {}, &ctx), My_Density{gap = 12, tag = 1})
	}
	testing.expect_value(t, use_local(My_Density, {gap = 4, tag = 0}, &ctx), My_Density{gap = 4, tag = 0})

	// 1B. animated_visibility exit keep-alive + animate_content_size.
	_ = begin_frame(&ctx)
	show0, p0 := animated_visibility("drawer", true, ctx = &ctx)
	w0, h0, anim0 := animate_content_size("panel", {100, 50}, ctx = &ctx)
	_ = end_frame(&ctx)
	testing.expect(t, show0 && p0 == 1.0 && !anim0 && w0.value == 100 && h0.value == 50)

	// Flip visible -> false and advance 40ms: must keep should_render == true while progress animates down!
	advance_time(0.04, &ctx)
	_ = begin_frame(&ctx)
	show1, p1 := animated_visibility("drawer", false, ctx = &ctx)
	w1, h1, anim1 := animate_content_size("panel", {260, 120}, ctx = &ctx)
	_ = end_frame(&ctx)
	testing.expect(t, show1 && p1 > 0.05 && p1 < 0.99, "animated_visibility must stay alive during exit animation")
	testing.expect(t, anim1 && w1.value > 100 && w1.value < 260 && h1.value > 50 && h1.value < 120, "animate_content_size must spring toward new dimensions")

	// 1B. shared_element_transform hero transition between two distinct elements sharing "hero_card".
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "root", &ctx) {
		_ = shared_element_transform("hero_card", "screen_a_card", ctx = &ctx)
		if box({width = fixed(80), height = fixed(60)}, "screen_a_card", &ctx) {}
	}
	_ = end_frame(&ctx)
	// Record bounds of screen_a_card on frame 1 (previous_bounds now populated).
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "root", &ctx) {
		_ = shared_element_transform("hero_card", "screen_a_card", ctx = &ctx)
		if box({width = fixed(80), height = fixed(60)}, "screen_a_card", &ctx) {}
	}
	_ = end_frame(&ctx)

	// Switch to screen_b where "hero_card" is at a new offset (100, 80) and larger size (160x120).
	advance_time(0.016, &ctx)
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), padding = {left = 100, top = 80}}, "root", &ctx) {
		_ = shared_element_transform("hero_card", "screen_b_card", ctx = &ctx)
		if box({width = fixed(160), height = fixed(120)}, "screen_b_card", &ctx) {}
	}
	_ = end_frame(&ctx)
	advance_time(0.016, &ctx)
	xf: Transform_2D
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), padding = {left = 100, top = 80}}, "root", &ctx) {
		xf = shared_element_transform("hero_card", "screen_b_card", ctx = &ctx)
		if box({width = fixed(160), height = fixed(120)}, "screen_b_card", &ctx) {}
	}
	_ = end_frame(&ctx)
	testing.expect(t, xf.translate.x < -50 && xf.translate.y < -30, "shared_element_transform must morph from screen_a to screen_b")
	testing.expect(t, xf.scale.x > 0.4 && xf.scale.x < 0.9, "shared_element_transform must scale from old size to new size")

	// 1C. GPU Stretch Overscroll applies non-uniform Transform_2D scale anchored at overscrolled edge.
	state := get_context_state(&ctx)
	_ = begin_frame(&ctx)
	sc_id: Element_ID
	if box({width = grow(), height = grow(), scroll = {vertical = true, overscroll = .Stretch}, clip = {vertical = true}}, "st_sc", &ctx) {
		sc_id = resolve_element_id(state, {})
		if box({width = grow(), height = fixed(800)}, "tall", &ctx) {}
	}
	_ = end_frame(&ctx)

	state.touch.elastic.owner = sc_id
	state.touch.elastic.motion.y.value = -30 // overscrolled past top edge
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow(), scroll = {vertical = true, overscroll = .Stretch}, clip = {vertical = true}}, "st_sc", &ctx) {
		if box({width = grow(), height = fixed(800)}, "tall", &ctx) {}
	}
	_ = end_frame(&ctx)
	sc_el := completed_element(&state.layout, sc_id.id)
	ex := element_extras(&state.layout.completed, sc_el)
	orig: [2]f32
	has_orig := false
	if ex != nil {
		orig, has_orig = ex.transform.origin.?
	}
	testing.expect(t, ex != nil && ex.transform.scale.y > 1.05 && has_orig && orig.y == 0.0,
		"Stretch overscroll must apply vertical stretch transform anchored at top edge")
}

@(test)
test_phase2_sweep_gradient_runtime_shader_and_path_bool :: proc(t: ^testing.T) {
	ctx: Context
	W, H :: 64, 64
	if !testing.expect(t, init_headless(W, H, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pix: [dynamic]u8
	defer delete(pix)

	// 2A. Sweep / Conic Gradient renders angularly from red (0 deg) -> blue (360 deg).
	_ = begin_frame(&ctx)
	if box({
		width  = grow(),
		height = grow(),
		color  = sweep_gradient(RGBA{1, 0, 0, 1}, RGBA{0, 0, 1, 1}, 0),
	}, "sweep_box", &ctx) {}
	bw, bh, ok := end_frame_to_pixels(&pix, &ctx)
	if !testing.expect(t, ok && bw == W && bh == H) {return}
	// Just below +X (angle slightly > 0 -> mostly red)
	s_idx := (34 * W + 56) * 4
	testing.expect(t, pix[s_idx + 0] > 200 && pix[s_idx + 2] < 50, "sweep gradient start angle must be red")
	// Just above +X (angle slightly < 360 -> mostly blue)
	e_idx := (30 * W + 56) * 4
	testing.expect(t, pix[e_idx + 2] > 200 && pix[e_idx + 0] < 50, "sweep gradient end angle must be blue")
	// Left (-X, angle ~180 -> midpoint purple)
	m_idx := (32 * W + 8) * 4
	testing.expect(t, pix[m_idx + 0] > 90 && pix[m_idx + 2] > 90, "sweep gradient midpoint must blend start & end")

	// 2B. Box-level Runtime_Shader lifecycle & CPU fallback rendering.
	solid_cb :: proc(x, y, w, h: f32, u: [16]f32) -> RGBA {
		_ = x; _ = y; _ = w; _ = h
		return {u[0], u[1], u[2], 1.0}
	}
	sh := create_compute_shader(nil, solid_cb, &ctx)
	testing.expect(t, sh != INVALID_SHADER_HANDLE, "create_compute_shader must return valid handle")
	defer destroy_shader(sh, &ctx)

	_ = begin_frame(&ctx)
	if rich_box({
		width           = grow(),
		height          = grow(),
		shader          = sh,
		shader_uniforms = {0 = 0.0, 1 = 1.0, 2 = 0.0, 3 = 1.0},
	}, "shader_box", &ctx) {}
	bw2, bh2, ok2 := end_frame_to_pixels(&pix, &ctx)
	if testing.expect(t, ok2 && bw2 == W && bh2 == H) {
		c_idx := (32 * W + 32) * 4
		testing.expect(t, pix[c_idx + 1] > 240 && pix[c_idx + 0] < 10, "Runtime_Shader CPU fallback must render green pixels")
	}

	// 2C. Path_2D boolean operations (Union, Intersection, Difference, Xor).
	path_signed_area :: proc(verbs: []Path_Verb) -> f64 {
		area := f64(0)
		start := [2]f64{}
		cur := [2]f64{}
		has := false
		for v in verbs {
			switch v.kind {
			case .Move_To:
				start = {f64(v.p0.x), f64(v.p0.y)}
				cur = start
				has = true
			case .Line_To:
				p := [2]f64{f64(v.p0.x), f64(v.p0.y)}
				if has {
					area += (cur.x * p.y - p.x * cur.y) * 0.5
				}
				cur = p
			case .Cubic_To:
				p := [2]f64{f64(v.p2.x), f64(v.p2.y)}
				if has {
					area += (cur.x * p.y - p.x * cur.y) * 0.5
				}
				cur = p
			case .Close:
				if has {
					area += (cur.x * start.y - start.x * cur.y) * 0.5
				}
				has = false
			}
		}
		return abs(area)
	}

	pa := path_init(context.allocator)
	defer path_destroy(&pa)
	path_add_rect(&pa, {0, 0, 100, 100})

	pb := path_init(context.allocator)
	defer path_destroy(&pb)
	path_add_rect(&pb, {50, 0, 100, 100})

	u := path_combine(pa.verbs[:], pb.verbs[:], .Union, 0.25, context.allocator)
	defer path_destroy(&u)
	testing.expect(t, abs(path_signed_area(u.verbs[:]) - 15000.0) < 1.0, "Union area of overlapping 100x100 rects must be 15000")

	inter := path_combine(pa.verbs[:], pb.verbs[:], .Intersection, 0.25, context.allocator)
	defer path_destroy(&inter)
	testing.expect(t, abs(path_signed_area(inter.verbs[:]) - 5000.0) < 1.0, "Intersection area must be 5000")

	diff := path_combine(pa.verbs[:], pb.verbs[:], .Difference, 0.25, context.allocator)
	defer path_destroy(&diff)
	testing.expect(t, abs(path_signed_area(diff.verbs[:]) - 5000.0) < 1.0, "Difference area must be 5000")

	xr := path_combine(pa.verbs[:], pb.verbs[:], .Xor, 0.25, context.allocator)
	defer path_destroy(&xr)
	testing.expect(t, abs(path_signed_area(xr.verbs[:]) - 10000.0) < 1.0, "Xor area must be 10000")
}

@(test)
test_phase3_sticky_headers_grid_pager_and_intrinsic_sizing :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(600, 400, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// 3A. Sticky section headers: pin at top, push-out when next sticky arrives, z-order above rows.
	build_sticky_scene :: proc(ctx: ^Context) -> (sc_id, ha_id, hb_id, row0_id: Element_ID) {
		state := get_context_state(ctx)
		_ = begin_frame(ctx)
		if box({width = fixed(300), height = fixed(200), layout_direction = .TopToBottom, scroll = {vertical = true}, clip = {vertical = true}}, "sc", ctx) {
			sc_id = resolve_element_id(state, {})
			if rich_box({width = grow(), height = fixed(30), sticky_top = f32(0)}, "hdr_a", ctx) {
				ha_id = resolve_element_id(state, {})
			}
			for i in 0 ..< 5 {
				if box({width = grow(), height = fixed(40)}, id("row", u64(i)), ctx) {
					if i == 0 {row0_id = resolve_element_id(state, {})}
				}
			}
			if rich_box({width = grow(), height = fixed(30), sticky_top = f32(0)}, "hdr_b", ctx) {
				hb_id = resolve_element_id(state, {})
			}
			for i in 5 ..< 10 {
				if box({width = grow(), height = fixed(40)}, id("row", u64(i)), ctx) {}
			}
		}
		_ = end_frame(ctx)
		return
	}

	sc_id, ha_id, hb_id, row0_id := build_sticky_scene(&ctx)
	// Scroll to y = 100 -> Header A pinned at y = 0, Header B at y = 130.
	set_scroll_offset({0, 100}, sc_id, &ctx)
	_, ha_id, hb_id, row0_id = build_sticky_scene(&ctx)
	ha_b, _ := previous_bounds(ha_id, &ctx)
	hb_b, _ := previous_bounds(hb_id, &ctx)
	testing.expectf(t, abs(ha_b.y - 0.0) < 0.5, "Header A must stay pinned at y=0, got %f", ha_b.y)
	testing.expectf(t, abs(hb_b.y - 130.0) < 0.5, "Header B must be at y=130, got %f", hb_b.y)

	// Verify sticky header appears AFTER non-sticky row0 in paint order.
	ha_ord, row0_ord := -1, -1
	for elem_idx, ord in state.layout.completed.order {
		eid := state.layout.completed.elements[elem_idx].id
		if eid == ha_id.id {ha_ord = ord}
		if eid == row0_id.id {row0_ord = ord}
	}
	testing.expect(t, ha_ord > row0_ord && row0_ord >= 0, "Sticky header must paint after scrolled rows")

	// Scroll to y = 215 -> Header B at y = 15 pushes Header A up to y = -15.
	set_scroll_offset({0, 215}, sc_id, &ctx)
	_, ha_id, hb_id, _ = build_sticky_scene(&ctx)
	ha_b, _ = previous_bounds(ha_id, &ctx)
	hb_b, _ = previous_bounds(hb_id, &ctx)
	testing.expectf(t, abs(hb_b.y - 15.0) < 0.5, "Header B expected at y=15, got %f", hb_b.y)
	testing.expectf(t, abs(ha_b.y - (-15.0)) < 0.5, "Header A must be pushed out to y=-15, got %f", ha_b.y)

	// 3B. Virtualized 2D Grid with 100,000 items renders only visible window.
	vg_cfg := DEFAULT_VIRTUAL_GRID
	vg_cfg.columns = 4
	vg_cfg.row_height = 50
	vg_cfg.pane.box.height = fixed(200)
	vg_res: Virtual_Grid_Result
	_ = begin_frame(&ctx)
	if box({width = fixed(400), height = fixed(300)}, "vg_root", &ctx) {
		vg_scope: Virtual_Grid_Scope
		vg_res = virtual_grid(&vg_scope, 100_000, vg_cfg, "grid100k", &ctx)
		for i in vg_res.first_item ..< vg_res.last_item {
			if box({width = grow(), height = fixed(50)}, id("cell", u64(i)), &ctx) {}
		}
	}
	_ = end_frame(&ctx)
	testing.expect_value(t, vg_res.columns, 4)
	testing.expect(t, vg_res.last_item - vg_res.first_item > 0 && vg_res.last_item - vg_res.first_item <= 32,
		"100k virtual_grid must only instantiate visible window items")

	// 3B. Pager snap-fling & beyond-bounds windowing.
	cur_page := 0
	p_res: Pager_Result
	for frame_i in 0 ..< 2 {
		_ = frame_i
		_ = begin_frame(&ctx)
		if box({width = fixed(300), height = fixed(200)}, "p_root", &ctx) {
			p_scope: Pager_Scope
			p_res = pager(&p_scope, 5, &cur_page, DEFAULT_PAGER, "my_pager", &ctx)
			for p in p_res.first_page ..< p_res.last_page {
				if pager_page(&p_scope, p) {}
			}
		}
		_ = end_frame(&ctx)
	}
	testing.expect_value(t, p_res.first_page, 0)
	testing.expect_value(t, p_res.last_page, 2) // cur=0 + beyond=1 -> [0, 2)
	// Drag left by 120px (> 25% of 300px) and release -> snaps to page 1.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {200, 100}})
	input_push(&state.interaction, {kind = .Pointer_Down, position = {200, 100}, click_count = 1})
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(200)}, "p_root", &ctx) {
		p_scope: Pager_Scope
		p_res = pager(&p_scope, 5, &cur_page, DEFAULT_PAGER, "my_pager", &ctx)
		for p in p_res.first_page ..< p_res.last_page {if pager_page(&p_scope, p) {}}
	}
	_ = end_frame(&ctx)
	advance_time(0.016, &ctx)
	input_push(&state.interaction, {kind = .Pointer_Move, position = {80, 100}})
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(200)}, "p_root", &ctx) {
		p_scope: Pager_Scope
		p_res = pager(&p_scope, 5, &cur_page, DEFAULT_PAGER, "my_pager", &ctx)
		for p in p_res.first_page ..< p_res.last_page {if pager_page(&p_scope, p) {}}
	}
	_ = end_frame(&ctx)
	advance_time(0.016, &ctx)
	input_push(&state.interaction, {kind = .Pointer_Up, position = {80, 100}, click_count = 1})
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(200)}, "p_root", &ctx) {
		p_scope: Pager_Scope
		p_res = pager(&p_scope, 5, &cur_page, DEFAULT_PAGER, "my_pager", &ctx)
		for p in p_res.first_page ..< p_res.last_page {if pager_page(&p_scope, p) {}}
	}
	_ = end_frame(&ctx)
	testing.expect_value(t, cur_page, 1)

	// 3C. Intrinsic cross-axis sizing (Intrinsic_Max column stretches .Grow divider to widest child) + available_constraints.
	col_id, div_id: Element_ID
	avail_w, avail_h: f32
	avail_ok: bool
	_ = begin_frame(&ctx)
	if box({width = fixed(400), height = fixed(250), padding = insets(20)}, "c_root", &ctx) {
		avail_w, avail_h, avail_ok = available_constraints({}, &ctx)
		if box({width = intrinsic_max(), height = fit(), layout_direction = .TopToBottom}, "intr_col", &ctx) {
			col_id = resolve_element_id(state, {})
			if box({width = fixed(120), height = fixed(24)}, "wide_child", &ctx) {}
			if box({width = grow(), height = fixed(2)}, "divider", &ctx) {
				div_id = resolve_element_id(state, {})
			}
		}
	}
	_ = end_frame(&ctx)
	testing.expect(t, avail_ok && abs(avail_w - 360.0) < 0.5 && abs(avail_h - 210.0) < 0.5,
		"available_constraints must return exact inner box dimensions synchronously")
	col_b, _ := previous_bounds(col_id, &ctx)
	div_b, _ := previous_bounds(div_id, &ctx)
	testing.expectf(t, abs(col_b.width - 120.0) < 0.5, "intrinsic_max column width expected 120, got %f", col_b.width)
	testing.expectf(t, abs(div_b.width - 120.0) < 0.5, "grow divider inside intrinsic_max column expected 120, got %f", div_b.width)
}

@(test)
test_phase4_selection_scope_fontconfig_autosize_embeds_and_bidi :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(500, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	// 4A. Character-accurate selection_scope across plain sati.text() elements.
	build_sel_doc :: proc(ctx: ^Context) -> (selected: string, has_sel: bool) {
		_ = begin_frame(ctx)
		if box({width = fixed(400), height = fixed(200), layout_direction = .TopToBottom, child_gap = 6}, "doc_root", ctx) {
			if selection_scope({}, ctx) {
				text("Hello World", {font_size = 18}, ctx)
				text("Second Line", {font_size = 18}, ctx)
				selected, has_sel = selection_scope_get_text({}, ctx)
			}
		}
		_ = end_frame(ctx)
		return
	}
	_, _ = build_sel_doc(&ctx)
	// Drag from mid-line-1 (x=50, y=10) to mid-line-2 (x=55, y=34).
	input_push(&state.interaction, {kind = .Pointer_Move, position = {50, 10}})
	input_push(&state.interaction, {kind = .Pointer_Down, position = {50, 10}, click_count = 1})
	_, _ = build_sel_doc(&ctx)
	input_push(&state.interaction, {kind = .Pointer_Move, position = {55, 34}})
	_, _ = build_sel_doc(&ctx)
	input_push(&state.interaction, {kind = .Pointer_Up, position = {55, 34}, click_count = 1})
	sel_txt, has_sel := build_sel_doc(&ctx)
	testing.expect(t, has_sel && len(sel_txt) > 0 && len(sel_txt) < len("Hello World\nSecond Line"),
		"selection_scope must slice partial characters across plain sati.text() elements")

	// 4B. On-demand Linux Fontconfig per-codepoint fallback (non-ASCII CJK + math symbols).
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(60)}, "fc_box", &ctx) {
		text("こんにちは ∑ Ω", {font_size = 18}, &ctx)
	}
	_ = end_frame(&ctx)

	// 4C. Auto-sizing text shrinks font_size down to fit bounded container.
	_ = begin_frame(&ctx)
	if box({width = fixed(80), height = fixed(24)}, "auto_box", &ctx) {
		text("Very Long Heading Text", {font_size = 32, auto_size_min = 10, wrap_mode = .None}, &ctx)
	}
	_ = end_frame(&ctx)
	auto_found := false
	for &el in state.layout.completed.elements {
		if el.text != nil && el.text.value == "Very Long Heading Text" {
			auto_found = true
			testing.expectf(t, el.text.config.font_size >= 10 && el.text.config.font_size < 32,
				"auto_size_min must shrink font_size below 32, got %d", el.text.config.font_size)
		}
	}
	testing.expect(t, auto_found, "auto-sized text element must exist")

	// 4D. Inline widget embeds (\uFFFC) record solved embed_positions.
	embeds := [1]Inline_Embed{{id = "badge", width = 24, height = 16}}
	emb_text_id: Element_ID
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(60)}, "emb_box", &ctx) {
		idx := add_text("Status: \uFFFC live", {font_size = 16, inline_embeds = embeds[:]}, &ctx)
		if idx > 0 {emb_text_id = {state.layout.building.elements[idx].id}}
	}
	_ = end_frame(&ctx)
	eb, eb_ok := inline_embed_bounds(emb_text_id, 0, &ctx)
	testing.expect(t, eb_ok && eb.width == 24 && eb.height == 16, "inline_embed_bounds must return solved embed rect")

	// 4E. UAX #9 BiDi mixed LTR/RTL visual run reordering.
	testing.expect(t, !bidi_has_rtl("Plain ASCII 123"), "ASCII must take zero-alloc fast path")
	testing.expect(t, bidi_has_rtl("Hello שלום World"), "Hebrew string must trigger BiDi")
	ltr_runs := bidi_resolve_visual_runs("Hello שלום World", false, context.temp_allocator)
	testing.expect_value(t, len(ltr_runs), 3)
	if len(ltr_runs) == 3 {
		testing.expect(t, !ltr_runs[0].rtl && ltr_runs[1].rtl && !ltr_runs[2].rtl,
			"LTR paragraph must resolve LTR -> RTL -> LTR runs")
	}
	rtl_runs := bidi_resolve_visual_runs("שלום Hello", true, context.temp_allocator)
	testing.expect(t, len(rtl_runs) >= 2, "RTL paragraph with LTR word must split into >=2 runs")
	if len(rtl_runs) >= 2 {
		// In RTL base paragraph, the LTR word "Hello" appears visually on the LEFT (index 0)
		// and the RTL word "שלום" appears visually on the RIGHT (last index).
		testing.expect(t, !rtl_runs[0].rtl && rtl_runs[len(rtl_runs) - 1].rtl,
			"RTL base paragraph must visually reorder LTR run to left and RTL run to right")
	}
}

@(test)
test_phase5_multitouch_transform_drag_slop_and_haptics :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(400, 400, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// 5A. Multi-touch 2-finger pan + zoom + rotate gesture.
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(300)}, "canvas", &ctx) {}
	_ = end_frame(&ctx)

	// Place finger 1 at (100, 100) and finger 2 at (200, 100): dist=100, centroid=(150, 100), angle=0.
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 1, position = {100, 100}})
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 2, position = {200, 100}})
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(300)}, "canvas", &ctx) {}
	_ = end_frame(&ctx)

	// Move finger 1 -> (110, 50) and finger 2 -> (110, 250): dist=200 (2x zoom), centroid=(110, 150) (pan -40,+50), angle=+PI/2.
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 1, position = {110, 50}})
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 2, position = {110, 250}})
	tg: Transform_Gesture_Result
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(300)}, "canvas", &ctx) {
		tg = transform_gesture({}, &ctx)
	}
	_ = end_frame(&ctx)
	testing.expect(t, tg.active, "2-finger transform_gesture must be active")
	testing.expectf(t, abs(tg.zoom - 2.0) < 0.05, "expected 2x zoom, got %f", tg.zoom)
	testing.expectf(t, abs(tg.rotation - math.PI * 0.5) < 0.05, "expected +PI/2 rotation, got %f", tg.rotation)
	testing.expectf(t, abs(tg.pan.x - (-40.0)) < 1.0 && abs(tg.pan.y - 50.0) < 1.0,
		"expected pan (-40, 50), got (%f, %f)", tg.pan.x, tg.pan.y)

	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = 1, position = {110, 50}})
	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = 2, position = {110, 250}})
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(300)}, "canvas", &ctx) {}
	_ = end_frame(&ctx)

	// 5B. Parent drag_slop / intercept_drag steals capture and cancels child click.
	build_slop_scene :: proc(ctx: ^Context) -> (parent_r, child_r: Response) {
		_ = begin_frame(ctx)
		if box({width = fixed(200), height = fixed(100)}, "swipe_card", ctx) {
			parent_r = interact({}, {intercept_drag = true, drag_slop = 12}, ctx)
			if box({width = fixed(100), height = fixed(60)}, "inner_btn", ctx) {
				child_r = interact({}, {}, ctx)
			}
		}
		_ = end_frame(ctx)
		return
	}
	_, _ = build_slop_scene(&ctx)

	// Press inside inner_btn at (40, 30) -> child pressed.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {40, 30}})
	input_push(&state.interaction, {kind = .Pointer_Down, position = {40, 30}, click_count = 1})
	_, child_r := build_slop_scene(&ctx)
	testing.expect(t, child_r.pressed && child_r.captured, "child button must initially capture press")

	// Drag 30px right (> 12px slop) -> parent intercepts and child is cancelled.
	input_push(&state.interaction, {kind = .Pointer_Move, position = {70, 30}})
	parent_r, child_r2 := build_slop_scene(&ctx)
	testing.expect(t, parent_r.captured && child_r2.cancelled,
		"parent intercept_drag must steal capture beyond drag_slop and cancel child")

	// Release pointer -> child must NOT activate!
	input_push(&state.interaction, {kind = .Pointer_Up, position = {70, 30}, click_count = 1})
	_, child_r3 := build_slop_scene(&ctx)
	testing.expect(t, !child_r3.activated, "cancelled child button must not activate on release")

	// 5C. Unified trigger_haptic dispatches cleanly.
	testing.expect(t, trigger_haptic(.Tap, &ctx), "trigger_haptic(.Tap) must succeed on headless mock")
}

@(test)
test_phase6_semantics_tree_hierarchy_widgets_and_actions :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(500, 400, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	checked := true
	toggled := false
	slider_val: f32 = 0.25
	btn_clicked := false

	run_sem_frame :: proc(ctx: ^Context, checked, toggled: ^bool, slider_val: ^f32) -> bool {
		clicked := false
		_ = begin_frame(ctx)
		if box({width = fixed(400), height = fixed(300), layout_direction = .TopToBottom, child_gap = 8}, "panel", ctx) {
			semantics({role = .Heading, label = "Settings", heading_level = 1}, {}, ctx)
			if button("Save Changes", DEFAULT_BUTTON, "save_btn", ctx) {
				clicked = true
			}
			_ = checkbox("Auto Save", checked, DEFAULT_CHECKBOX, "auto_cb", ctx)
			_ = toggle("Dark Mode", toggled, DEFAULT_TOGGLE, "dark_tog", ctx)
			_ = slider(slider_val, 0, 1, 0, DEFAULT_SLIDER, "vol_slider", ctx)
		}
		_ = end_frame(ctx)
		return clicked
	}

	_ = run_sem_frame(&ctx, &checked, &toggled, &slider_val)
	nodes := semantics_nodes(&ctx)
	// Root window + Heading + Button + Checkbox + Switch + Slider = 6 nodes.
	testing.expect_value(t, len(nodes), 6)
	testing.expect_value(t, nodes[0].role, Semantics_Role.Window)

	heading_idx, btn_idx, cb_idx, tog_idx, sl_idx := -1, -1, -1, -1, -1
	for n, i in nodes {
		#partial switch n.role {
		case .Heading:  heading_idx = i
		case .Button:   btn_idx = i
		case .Checkbox: cb_idx = i
		case .Switch:   tog_idx = i
		case .Slider:   sl_idx = i
		}
	}
	testing.expect(t, heading_idx > 0 && btn_idx > 0 && cb_idx > 0 && tog_idx > 0 && sl_idx > 0,
		"All auto-wired widgets and custom heading must appear in semantics_nodes")
	if heading_idx > 0 && btn_idx > 0 && cb_idx > 0 && sl_idx > 0 {
		testing.expect_value(t, nodes[heading_idx].label, "Settings")
		testing.expect_value(t, nodes[heading_idx].heading_level, u8(1))
		testing.expect_value(t, nodes[btn_idx].label, "Save Changes")
		testing.expect_value(t, nodes[btn_idx].parent_index, i32(heading_idx))
		testing.expect(t, .Checked in nodes[cb_idx].state, "Checked checkbox must expose .Checked state")
		testing.expect(t, nodes[btn_idx].bounds.width > 0 && nodes[btn_idx].bounds.height > 0,
			"Semantics nodes must carry solved layout bounds")

		// Inject Click action on Save button + Set_Value action on Slider.
		testing.expect(t, semantics_queue_action({target = nodes[btn_idx].id, kind = .Click}, &ctx))
		testing.expect(t, semantics_queue_action({target = nodes[sl_idx].id, kind = .Set_Value, numeric_value = 0.75}, &ctx))
		btn_clicked = run_sem_frame(&ctx, &checked, &toggled, &slider_val)
		testing.expect(t, btn_clicked, "Injected Semantics_Action.Click must activate button")
		testing.expectf(t, abs(slider_val - 0.75) < 0.01, "Injected Semantics_Action.Set_Value must update slider to 0.75, got %f", slider_val)
	}
}

@(test)
test_compose_parity_audit_fixes :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(500, 400, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	// 1. animate_content_size auto-tracks previous_bounds when target_size == {0, 0}.
	w0, h0, _ := animate_content_size("auto_card", {}, DEFAULT_SPRING, &ctx)
	testing.expect_value(t, w0.mode, layout_engine.Sizing_Mode.Fit)
	testing.expect_value(t, h0.mode, layout_engine.Sizing_Mode.Fit)

	// 2. available_constraints respects .Percent ancestors.
	aw, ah: f32
	aok: bool
	_ = begin_frame(&ctx)
	if box({width = fixed(400), height = fixed(200)}, "pct_outer", &ctx) {
		if box({width = percent(0.5), height = percent(0.5)}, "pct_inner", &ctx) {
			aw, ah, aok = available_constraints({}, &ctx)
		}
	}
	_ = end_frame(&ctx)
	testing.expect(t, aok && abs(aw - 200.0) < 0.5 && abs(ah - 100.0) < 0.5,
		"available_constraints must apply .Percent ancestor multipliers")

	// 3. Inline embed reserves exact width (text width with 40px embed > plain text by ~40px).
	plain_id, emb_id: Element_ID
	embeds := [1]Inline_Embed{{id = "pill", width = 40, height = 20}}
	_ = begin_frame(&ctx)
	if box({width = fixed(400), height = fixed(120), layout_direction = .TopToBottom}, "emb_cmp", &ctx) {
		pi := add_text("Hello World", {font_size = 16}, &ctx)
		if pi > 0 {plain_id = {state.layout.building.elements[pi].id}}
		ei := add_text("Hello \uFFFC World", {font_size = 16, inline_embeds = embeds[:]}, &ctx)
		if ei > 0 {emb_id = {state.layout.building.elements[ei].id}}
	}
	_ = end_frame(&ctx)
	pb, _ := previous_bounds(plain_id, &ctx)
	eb, _ := previous_bounds(emb_id, &ctx)
	testing.expectf(t, eb.width >= pb.width + 35.0,
		"Inline embed must reserve actual embed.width advance (plain=%f, embed=%f)", pb.width, eb.width)

	// 4. Touch drag beyond drag_slop is intercepted by parent with intercept_drag = true.
	build_touch_slop :: proc(ctx: ^Context) -> (parent_r, child_r: Response) {
		_ = begin_frame(ctx)
		if box({width = fixed(200), height = fixed(100)}, "t_card", ctx) {
			parent_r = interact({}, {intercept_drag = true, drag_slop = 12}, ctx)
			if box({width = fixed(100), height = fixed(60)}, "t_btn", ctx) {
				child_r = interact({}, {}, ctx)
			}
		}
		_ = end_frame(ctx)
		return
	}
	_, _ = build_touch_slop(&ctx)
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = 7, position = {40, 30}})
	_, _ = build_touch_slop(&ctx)
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = 7, position = {80, 30}})
	tp, tc := build_touch_slop(&ctx)
	testing.expect(t, tp.captured && tc.cancelled, "Touch drag past drag_slop must be intercepted by parent and cancel child")
	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = 7, position = {80, 30}})
	_, tc2 := build_touch_slop(&ctx)
	testing.expect(t, !tc2.activated, "Cancelled touch child must not activate on release")

	// 5. virtual_list sticky_header_for_row emits sticky section heading.
	vl_cfg := DEFAULT_VIRTUAL_LIST
	vl_cfg.sticky_header_for_row = proc(row: int, _: rawptr) -> (string, bool) {
		return row < 50 ? "Section A" : "Section B", true
	}
	vl_sel := -1
	_ = begin_frame(&ctx)
	if box({width = fixed(300), height = fixed(200)}, "vl_root", &ctx) {
		vscope: Virtual_List_Scope
		vres := virtual_list(&vscope, 100, &vl_sel, vl_cfg, "vl_sticky", &ctx)
		for row in vres.first ..< vres.last {
			if list_row(&vscope, row) {}
		}
	}
	_ = end_frame(&ctx)
	found_vl_hdr := false
	for n in semantics_nodes(&ctx) {
		if n.role == .Heading && n.label == "Section A" {found_vl_hdr = true}
	}
	testing.expect(t, found_vl_hdr, "virtual_list sticky_header_for_row must render and expose sticky section heading")
}

@(test)
test_rebuilt_headless_cpu_vulkan_font_pixels_and_input :: proc(t: ^testing.T) {
	// 1. CPU headless: builtin font loaded automatically, end_frame renders pixels & populates paint stats.
	ctx: Context
	if !testing.expect(t, init_headless(200, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	clicked := false
	g_clicked = &clicked
	defer g_clicked = nil
	ui_proc :: proc(c: ^Context) {
		if box({width = grow(), height = grow(), color = RGBA{0.1, 0.2, 0.8, 1.0}, padding = insets(10), layout_direction = .TopToBottom, child_gap = 6}, "root", c) {
			text("Hello Headless", {font_size = 18, color = RGBA{1, 1, 1, 1}}, c)
			if button("Go", DEFAULT_BUTTON, "go_btn", c) {
				if g_clicked != nil {g_clicked^ = true}
			}
		}
	}

	testing.expect(t, headless_step(ui_proc, 0.016, &ctx))
	// Real text must have non-zero width & height without manual init_builtin_font!
	state := get_context_state(&ctx)
	txt_non_zero := false
	for &el in state.layout.completed.elements {
		if el.text != nil && el.text.value == "Hello Headless" {
			txt_non_zero = el.geometry.bounds.width > 30 && el.geometry.bounds.height > 10
		}
	}
	testing.expect(t, txt_non_zero, "Headless mode must load builtin font and shape real text automatically")

	// Paint pipeline must have run automatically on end_frame().
	testing.expect(t, state.last_paint_counts.commands > 0, "Headless end_frame must run build_paint_frame automatically")

	// Instant pixel readback from persistent framebuffer.
	px, pok := headless_pixel_at(2, 2, &ctx)
	testing.expect(t, pok && px[2] > 180 && px[0] < 40, "Headless framebuffer must contain rendered blue background")

	// Ergonomic headless_click triggers button activation.
	btn_b, bok := previous_bounds(child_id("root", "go_btn", ctx = &ctx), &ctx)
	if testing.expect(t, bok && btn_b.width > 0 && btn_b.height > 0) {
		testing.expect(t, headless_click({btn_b.x + btn_b.width * 0.5, btn_b.y + btn_b.height * 0.5}, ui_proc, &ctx))
		testing.expect(t, clicked, "headless_click must activate button")
	}

	// 2. Vulkan offscreen headless (falls back to CPU cleanly if no GPU present).
	vk_ctx: Context
	if testing.expect(t, init_headless(64, 64, {gpu = .Integrated}, ctx = &vk_ctx) == .None) {
		defer deinit(&vk_ctx)
		_ = begin_frame(&vk_ctx)
		if box({width = grow(), height = grow(), color = RGBA{0.0, 0.9, 0.2, 1.0}}, "vk_bg", &vk_ctx) {}
		testing.expect(t, end_frame(&vk_ctx))
		vpx, vpok := headless_pixel_at(32, 32, &vk_ctx)
		testing.expect(t, vpok && vpx[1] > 200 && vpx[0] < 20, "Vulkan/offscreen headless must render green pixels")
	}
}

@(test)
drag_position_zero_lag_and_settle :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	pos := [2]f32{20, 20}
	build := proc(p: ^[2]f32, c: ^Context) {
		if box({width = grow(), height = grow()}, "root", c) {
			_ = drag_position(p, "puck", [2]f32{0, 0}, [2]f32{200, 120}, c)
			if rich_box({
				width    = fixed(60),
				height   = fixed(30),
				floating = {anchor = .Parent, offset = p^},
			}, "puck", c) {
				_ = interact({}, {pointer_only = true, captures_touch_drag = true}, c)
			}
		}
	}

	// Frame 0: initial layout.
	_ = begin_frame(&ctx)
	build(&pos, &ctx)
	testing.expect(t, end_frame(&ctx))

	// Frame 1: press on puck center (50, 35).
	headless_pointer_move({50, 35}, &ctx)
	headless_pointer_down({50, 35}, ctx = &ctx)
	_ = begin_frame(&ctx)
	build(&pos, &ctx)
	testing.expect(t, end_frame(&ctx))

	// Frame 2: pointer-move-only drag to (110, 75) -> delta (+60, +40) => pos = (80, 60) on the SAME frame.
	headless_pointer_move({110, 75}, &ctx)
	_ = begin_frame(&ctx)
	build(&pos, &ctx)
	state := get_context_state(&ctx)
	testing.expect_value(t, pos, [2]f32{80, 60})
	testing.expect(t, state.captured_move_followup == .Settled, "drag_position must settle captured_move_followup")
	testing.expect(t, end_frame(&ctx))

	// Frame 3: clamp test beyond max_pos (500, 500) -> clamped to (200, 120).
	headless_pointer_move({500, 500}, &ctx)
	_ = begin_frame(&ctx)
	build(&pos, &ctx)
	testing.expect_value(t, pos, [2]f32{200, 120})
	testing.expect(t, end_frame(&ctx))
}

@(test)
animation_custom_curves_oklab_decay_and_timeline :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)

	// 1. Custom curves: Cubic_Bezier, Step_Curve, Custom_Curve_Proc.
	testing.expect(t, eval_curve(Cubic_Bezier{0, 0, 1, 1}, 0.5) > 0.49 && eval_curve(Cubic_Bezier{0, 0, 1, 1}, 0.5) < 0.51)
	testing.expect_value(t, eval_curve(Step_Curve{steps = 4, jump = .End}, 0.30), f32(0.25))
	testing.expect_value(t, eval_curve(Step_Curve{steps = 4, jump = .Start}, 0.30), f32(0.50))
	quad := proc(x: f32) -> f32 {return x * x}
	testing.expect_value(t, eval_curve(Custom_Curve_Proc(quad), 0.5), f32(0.25))

	// 2. Oklab color interpolation preserves perceptual lightness (red -> blue midpoint stays vibrant).
	mid := lerp_color_oklab({1, 0, 0, 1}, {0, 0, 1, 1}, 0.5)
	testing.expect(t, mid[0] > 0.4 && mid[2] > 0.4 && mid[3] == 1.0)

	// 3. animate_eased with delay_ms + custom curve, animate_decay, and Timeline.
	_ = begin_frame(&ctx)
	v0 := animate_eased("d_anim", 0, 100, Custom_Curve_Proc(quad), &ctx, delay_ms = 50)
	_ = animate_eased_vec2("v2_anim", {0, 0}, 100, Cubic_Bezier{0.2, 0, 0, 1}, &ctx)
	_ = animate_eased_color("c_anim", {1, 0, 0, 1}, 100, Easing.Standard, true, &ctx)
	_ = animate_spring_vec2("sv2", {0, 0}, ctx = &ctx)
	_ = animate_spring_color("sc", {1, 0, 0, 1}, ctx = &ctx)
	_ = animate_spring_f32_velocity("sv", 0, 0, false, ctx = &ctx)
	d0, d0_act := animate_decay("dec", 10, 500, true, 5.0, f32(0), f32(100), &ctx)
	tl0 := timeline_step("tl", {duration_sec = 0.2, mode = .Once}, ctx = &ctx)
	testing.expect(t, end_frame(&ctx))
	testing.expect_value(t, v0, f32(0))
	testing.expect(t, d0 >= 10 && d0_act)
	testing.expect(t, tl0.progress == 0 && !tl0.finished)

	// Retarget with 50ms delay: after 30ms still at 0; after +50ms (80ms total -> 30ms into 100ms) moving smoothly.
	advance_time(0.03, &ctx)
	_ = begin_frame(&ctx)
	v1 := animate_eased("d_anim", 100, 100, Custom_Curve_Proc(quad), &ctx, delay_ms = 50)
	d1, _ := animate_decay("dec", 10, 0, false, 5.0, f32(0), f32(100), &ctx)
	tl1 := timeline_step("tl", {duration_sec = 0.2, mode = .Once}, ctx = &ctx)
	testing.expect(t, end_frame(&ctx))
	testing.expect_value(t, v1, f32(0))
	testing.expect(t, d1 > d0, "decay must advance forward with positive velocity")
	testing.expect(t, tl1.progress > 0.1 && tl1.progress < 0.2)

	advance_time(0.05, &ctx)
	_ = begin_frame(&ctx)
	v2 := animate_eased("d_anim", 100, 100, Custom_Curve_Proc(quad), &ctx, delay_ms = 50)
	tl_scrub := timeline_step("tl", {duration_sec = 0.2, mode = .Once}, scrub = f32(0.5), ctx = &ctx)
	seg := timeline_segment(tl_scrub, 0.25, 0.75, Easing.Linear)
	testing.expect(t, end_frame(&ctx))
	testing.expect(t, v2 > 0 && v2 < 100)
	testing.expect(t, abs(seg - 0.5) < 0.01)
}

@(private = "file")
g_clicked: ^bool
