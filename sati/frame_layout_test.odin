package sati

import "core:testing"

@(test)
percent_sizing_above_one_rejects_the_frame :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	{
		opened := box({width = percent(1.01)}, ui_context = &ui_context)
		testing.expect(test, !opened, "a percent above one should be rejected")
	}
	testing.expect(test, !end_frame(&ui_context), "an invalid rule should reject the frame")
}

@(test)
button_centers_its_label_unless_alignment_is_set :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	centered := BUTTON_DEFAULT
	centered.width = fixed(80)
	button("Centered", centered, "centered", &ui_context)
	button("Grouped", {width = fixed(80), height = fixed(32), layout = {alignment = Alignment{}}}, "grouped", &ui_context)
	button("Direct", {
		width = fixed(80),
		height = fixed(32),
		alignment = Alignment{x = .End, y = .End},
	}, "direct", &ui_context)
	button("Default", id = "default", ui_context = &ui_context)
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}

	layout := &get_context_state(&ui_context).layout
	for key, index in ([4]string{"centered", "grouped", "direct", "default"}) {
		handle := get_element_id(key, &ui_context)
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
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	{
		box(id = "row", ui_context = &ui_context)
		{box({width = fixed(20), height = fixed(14)}, "first", &ui_context)}
		{box({width = fixed(30), height = fixed(10), floating = {}}, "second", &ui_context)}
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	row, row_found := get_bounds("row", &ui_context)
	second, second_found := get_bounds(child_id("row", "second", ui_context = &ui_context), &ui_context)
	testing.expect(test, row_found && second_found, "row and its child should publish bounds")
	testing.expect_value(test, row, Bounds{0, 0, 50, 14})
	testing.expect_value(test, second, Bounds{20, 0, 30, 10})
}

@(test)
box_layout_accepts_direct_or_grouped_fields :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	grouped_layout := Box_Layout{padding = insets(5), child_gap = 9, layout_direction = .TopToBottom}
	{
		box({
			width = fixed(100), height = fixed(80),
			layout_direction = .LeftToRight, padding = insets(0), child_gap = 0,
			alignment = {x = .End, y = .End},
		}, "direct", &ui_context)
		{box({width = fixed(20), height = fixed(10)}, "direct first", &ui_context)}
		{box({width = fixed(30), height = fixed(10)}, "direct second", &ui_context)}
	}
	{
		box({sizing = {width = fixed(120), height = fixed(80)}, layout = grouped_layout}, "grouped", &ui_context)
		{box({width = fixed(20), height = fixed(10)}, "grouped first", &ui_context)}
		{box({width = fixed(30), height = fixed(10)}, "grouped second", &ui_context)}
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}

	direct, direct_found := get_bounds("direct", &ui_context)
	first, first_found := get_bounds(child_id("direct", "direct first", ui_context = &ui_context), &ui_context)
	second, second_found := get_bounds(child_id("direct", "direct second", ui_context = &ui_context), &ui_context)
	testing.expect(test, direct_found && first_found && second_found, "direct box and children should publish bounds")
	testing.expect_value(test, direct, Bounds{0, 0, 100, 80})
	testing.expect_value(test, first, Bounds{50, 70, 20, 10})
	testing.expect_value(test, second, Bounds{70, 70, 30, 10})
	grouped, grouped_found := get_bounds("grouped", &ui_context)
	grouped_first, grouped_first_found := get_bounds(child_id("grouped", "grouped first", ui_context = &ui_context), &ui_context)
	grouped_second, grouped_second_found := get_bounds(child_id("grouped", "grouped second", ui_context = &ui_context), &ui_context)
	testing.expect(test, grouped_found && grouped_first_found && grouped_second_found, "grouped box and children should publish bounds")
	testing.expect_value(test, grouped, Bounds{100, 0, 120, 80})
	testing.expect_value(test, grouped_first, Bounds{105, 5, 20, 10})
	testing.expect_value(test, grouped_second, Bounds{105, 24, 30, 10})
}

@(test)
scoped_keys_keep_identity_when_rows_reorder :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !submit_keyed_rows(test, &ui_context, {1, 2}) {return}
	first_key := child_id("rows", "row", 1, &ui_context)
	second_key := child_id("rows", "row", 2, &ui_context)
	first := get_element_id(first_key, &ui_context)
	second := get_element_id(second_key, &ui_context)
	other := get_element_id(child_id("other", "row", 1, &ui_context), &ui_context)
	testing.expect(test, first.id != 0 && second.id != 0 && other.id != 0 &&
		first != second && first != other, "lifetime IDs should distinguish keys and parents")
	set_focus(first, ui_context = &ui_context)
	if !submit_keyed_rows(test, &ui_context, {2, 1}) {return}
	testing.expect_value(test, get_element_id(first_key, &ui_context), first)
	testing.expect_value(test, get_element_id(second_key, &ui_context), second)
	bounds, found := get_bounds(first, &ui_context)
	testing.expect(test, found, "old handle should resolve after reordering")
	testing.expect_value(test, bounds.y, f32(30))
	testing.expect_value(test, get_context_state(&ui_context).interaction.focus.id, first)
}

@(private)
submit_keyed_rows :: proc(test: ^testing.T, ui_context: ^Context, order: [2]u64) -> bool {
	if !testing.expect(test, begin_frame(ui_context), "could not begin layout") {return false}
	{
		box({width = fixed(80), height = fixed(70), layout_direction = .TopToBottom}, "rows", ui_context)
		for key in order {
			button("", {width = fixed(80), height = fixed(30)}, id("row", key), ui_context)
		}
	}
	{
		box({width = fixed(80), height = fixed(70)}, "other", ui_context)
		{box({width = fixed(80), height = fixed(30)}, id("row", 1), ui_context)}
	}
	return testing.expect(test, end_frame(ui_context), "could not publish layout")
}

@(test)
unnamed_buttons_keep_their_call_site_identity :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !submit_unnamed_button(test, &ui_context, false) {return}
	state := get_context_state(&ui_context)
	before, _ := get_target_at_pointer(state, {10, 10})
	testing.expect(test, before.id != 0, "unnamed button should have an identity")
	if !submit_unnamed_button(test, &ui_context, true) {return}
	after, _ := get_target_at_pointer(state, {40, 10})
	testing.expect_value(test, after, before)
}

@(private)
submit_unnamed_button :: proc(test: ^testing.T, ui_context: ^Context, insert: bool) -> bool {
	if !testing.expect(test, begin_frame(ui_context), "could not begin layout") {return false}
	if insert {button("", {width = fixed(30), height = fixed(30)}, ui_context = ui_context)}
	button("", {width = fixed(30), height = fixed(30)}, ui_context = ui_context)
	return testing.expect(test, end_frame(ui_context), "could not publish layout")
}

@(test)
removed_elements_get_new_lifetime_ids :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	previous: Element_ID
	for visible in ([3]bool{true, false, true}) {
		if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
		if visible {{box({width = fixed(60), height = fixed(30)}, "panel", &ui_context)}}
		if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
		current := get_element_id("panel", &ui_context)
		if visible {
			testing.expect(test, current.id != 0 && current != previous, "a newly visible panel needs a fresh lifetime ID")
			previous = current
		} else {
			testing.expect_value(test, current, Element_ID{})
			testing.expect_value(test, get_element_id(previous, &ui_context), Element_ID{})
		}
	}
}

@(test)
rejected_frame_keeps_completed_identity :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !submit_keyed_rows(test, &ui_context, {1, 2}) {return}
	rows := get_element_id("rows", &ui_context)
	first_row := get_element_id(child_id(rows, "row", 1, &ui_context), &ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	{
		box({width = fixed(80)}, "rows", &ui_context)
		{box({height = fixed(30)}, id("row", 1), &ui_context)}
		{box({height = fixed(30)}, id("row", 1), &ui_context)}
	}
	if !testing.expect(test, !end_frame(&ui_context), "duplicate sibling keys should reject the frame") {return}
	if !submit_keyed_rows(test, &ui_context, {1, 2}) {return}
	kept_row := get_element_id(child_id(rows, "row", 1, &ui_context), &ui_context)
	testing.expect(test, first_row.id != 0, "the first frame should provide a handle")
	testing.expect_value(test, kept_row, first_row)
}

@(test)
floating_anchor_keeps_logical_scope :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(240, 180, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	target: ID
	{
		box({padding = insets(4.5), child_gap = 2.25}, "target panel", &ui_context)
		target = child_id(nil, "target", ui_context = &ui_context)
		{box({width = fixed(20), height = fixed(10)}, "spacer", &ui_context)}
		{box({width = fixed(37), height = fixed(23)}, "target", &ui_context)}
	}
	{
		box({width = fixed(10), height = fixed(10)}, "overlay panel", &ui_context)
		{
			box({
				width = fixed(20), height = fixed(12),
				floating = Floating_Config{
					anchor = .Element, target = target,
					target_alignment = {x = .End, y = .End},
					self_alignment = {x = .Center},
					offset = {1.25, 2.5}, z_index = 1,
				},
			}, "overlay", &ui_context)
		}
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	overlay := child_id("overlay panel", "overlay", ui_context = &ui_context)
	bounds, found := get_bounds(overlay, &ui_context)
	testing.expect(test, found, "overlay should resolve under its declared parent")
	testing.expect_value(test, bounds, Bounds{55, 30, 20, 12})
}

@(test)
floating_capture_only_counts_hits_in_its_own_layer :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(120, 100, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	{box({width = fixed(40), height = fixed(40)}, ui_context = &ui_context)}
	{
		box({
			width = fixed(40), height = fixed(40),
			floating = Floating_Config{anchor = .Viewport, z_index = -2},
		}, "back", &ui_context)
		interact(ui_context = &ui_context)
	}
	{
		box({
			width = fixed(40), height = fixed(40),
			floating = Floating_Config{anchor = .Viewport, z_index = -1, offset = {50, 0}},
		}, ui_context = &ui_context)
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	target, _ := get_target_at_pointer(get_context_state(&ui_context), {10, 10})
	testing.expect_value(test, target, get_element_id("back", &ui_context))
}

@(test)
floating_boxes_pick_in_paint_order :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	back_color := RGBA{0.00699541, 0.02121901, 0.0451862, 1}
	front_color := RGBA{0.08021982, 0.12743768, 0.18782077, 1}
	{
		opened := box({
			width = fixed(80), height = fixed(60), color = front_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 2},
		}, "front", &ui_context)
		if testing.expect(test, opened, "could not declare front box") {interact(ui_context = &ui_context)}
	}
	{
		opened := box({
			width = fixed(80), height = fixed(60), color = back_color,
			floating = Floating_Config{anchor = .Viewport, z_index = 1},
		}, "back", &ui_context)
		if testing.expect(test, opened, "could not declare back box") {interact(ui_context = &ui_context)}
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}

	state := get_context_state(&ui_context)
	if !testing.expect(test, build_render_commands(state, &state.render_commands, {0, 0, 200, 160}), "could not build paint commands") {return}
	if !testing.expect_value(test, len(state.render_commands.commands), 2) {return}
	back, painted_back := state.render_commands.commands[0].data.(Paint_Rect)
	front, painted_front := state.render_commands.commands[1].data.(Paint_Rect)
	testing.expect(test, painted_back && back.fill.solid == back_color, "back box should paint first")
	testing.expect(test, painted_front && front.fill.solid == front_color, "front box should paint last")
	target, _ := get_target_at_pointer(state, {30, 30})
	testing.expect_value(test, target, get_element_id("front", &ui_context))
}

@(test)
box_clip_is_rectangular_even_with_rounded_corners :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	{
		opened := box({
			width = fixed(100), height = fixed(100), corner_radius = corners(30),
			clip = {horizontal = true, vertical = true},
		}, "clipped box", &ui_context)
		if testing.expect(test, opened, "could not declare rounded box") {
			button("", {width = fixed(120), height = fixed(120)}, "clipped button", &ui_context)
		}
	}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	state := get_context_state(&ui_context)
	corner, _ := get_target_at_pointer(state, {2, 2})
	center, _ := get_target_at_pointer(state, {50, 50})
	overflow, _ := get_target_at_pointer(state, {105, 50})
	button_key := child_id("clipped box", "clipped button", ui_context = &ui_context)
	testing.expect_value(test, corner, get_element_id(button_key, &ui_context))
	testing.expect_value(test, center, get_element_id(button_key, &ui_context))
	testing.expect_value(test, overflow, Element_ID{})
}

@(test)
box_decorations_paint_in_layer_order :: proc(test: ^testing.T) {
	ui_context: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	shadows := [?]Shadow{
		{color = RGBA{0, 0, 0, 0.47058824}, blur = 3},
		{color = RGBA{0, 0, 0, 0.31372549}, blur = 2, inset = true},
	}
	borders := [?]Border{{width = insets(1), color = RGBA{0.00699541, 0.01298303, 0.02121901, 1}}}
	{
		box({
			width = fixed(80), aspect_ratio = 2, color = RGBA{0.03189603, 0.0451862, 0.06124605, 1},
			shadow = shadows[:], border = borders[:],
		}, "decorated box", &ui_context)
	}
	shadows = {}
	borders = {}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	bounds, found := get_bounds("decorated box", &ui_context)
	testing.expect(test, found, "decorated box should publish bounds")
	testing.expect_value(test, bounds, Bounds{0, 0, 80, 40})
	state := get_context_state(&ui_context)
	if !testing.expect(test, build_render_commands(state, &state.render_commands, {0, 0, 200, 160}), "could not build paint commands") {return}
	commands := state.render_commands.commands[:]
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
	ui_context: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
	fill := RGBA{0.02121901, 0.03189603, 0.0451862, 1}
	tint := RGBA{0.45641102, 0.06124605, 0.10224173, 0.50196078}
	gradient := linear_gradient(RGBA{1, 0, 0, 0.31372549}, RGBA{0, 0, 1, 0.31372549}, 90)
	{
		box({width = fixed(100), height = fixed(100), color = fill, overlay_color = tint}, ui_context = &ui_context)
		{
			box({width = fixed(45), height = fixed(45), color = fill, overlay_color = gradient}, ui_context = &ui_context)
			{box({width = fixed(20), height = fixed(20), color = fill}, ui_context = &ui_context)}
		}
		{box({width = fixed(35), height = fixed(35), color = fill}, ui_context = &ui_context)}
	}
	{box({width = fixed(30), height = fixed(30), color = fill}, ui_context = &ui_context)}
	if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
	state := get_context_state(&ui_context)
	if !testing.expect(test, build_render_commands(state, &state.render_commands, {0, 0, 200, 160}), "could not build paint commands") {return}
	commands := state.render_commands.commands[:]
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
	ui_context: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
	defer deinit(&ui_context)
	for passthrough in ([2]bool{false, true}) {
		if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
		{
			opened := box({
				width = fixed(120), height = fixed(80), clip = {vertical = true},
			}, "scroller", &ui_context)
			if testing.expect(test, opened, "could not declare scroll container") {
				button("", {width = fixed(120), height = fixed(160)}, "underlay", &ui_context)
			}
		}
		{
			opened := box({
				width = fixed(30), height = fixed(50), floating = Floating_Config{anchor = .Viewport, z_index = 1, passthrough = passthrough},
			}, "floating root", &ui_context)
			if testing.expect(test, opened, "could not declare floating root") {
				{box({width = fixed(90), height = fixed(50)}, "overflowing child", &ui_context)}
			}
		}
		if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}
		state := get_context_state(&ui_context)
		position := [2]f32{70, 35}
		target, _ := get_target_at_pointer(state, position)
		scroll_clip := scroll_target_clip(state, position)
		if !passthrough {
			testing.expect_value(test, target, Element_ID{})
			testing.expect_value(test, scroll_clip, u32(0))
		} else {
			underlay := child_id("scroller", "underlay", ui_context = &ui_context)
			testing.expect_value(test, target, get_element_id(underlay, &ui_context))
			expected_clip := ui_clip_index(&state.layout, get_element_id("scroller", &ui_context).id)
			testing.expect(test, expected_clip != 0, "scroll container did not publish a clip")
			testing.expect_value(test, scroll_clip, expected_clip)
		}
	}
}

@(test)
nested_scroll_only_passes_remainder_when_enabled :: proc(test: ^testing.T) {
	for pass_to_parent in ([2]bool{false, true}) {
		ui_context: Context
		if !testing.expect(test, init_headless(200, 160, ui_context = &ui_context) == .None, "headless initialization failed") {return}
		defer deinit(&ui_context)
		if !testing.expect(test, begin_frame(&ui_context), "could not begin layout") {return}
		{
			box({
				width = fixed(120), height = fixed(80),
				clip = {vertical = true}, layout_direction = .TopToBottom,
			}, "outer", &ui_context)
			{
				box({
					width = fixed(100), height = fixed(40),
					clip = {vertical = true, pass_scroll_to_parent = pass_to_parent},
				}, "inner", &ui_context)
				{box({width = fixed(100), height = fixed(60)}, ui_context = &ui_context)}
			}
			{box({width = fixed(120), height = fixed(160)}, ui_context = &ui_context)}
		}
		if !testing.expect(test, end_frame(&ui_context), "could not publish layout") {return}

		state := get_context_state(&ui_context)
		inner := child_id("outer", "inner", ui_context = &ui_context)
		input_push(&state.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -3}})
		wheel_route_scroll(state)
		testing.expect_value(test, get_scroll_info(inner, &ui_context).offset.y, f32(20))
		testing.expect_value(test, get_scroll_info("outer", &ui_context).offset.y, pass_to_parent ? f32(10) : 0)

		clear(&state.interaction.input.events)
		input_push(&state.interaction, {kind = .Wheel, position = {10, 10}, wheel_delta = {0, -2}})
		wheel_route_scroll(state)
		testing.expect_value(test, get_scroll_info(inner, &ui_context).offset.y, f32(20))
		testing.expect_value(test, get_scroll_info("outer", &ui_context).offset.y, pass_to_parent ? f32(30) : 0)
	}
}

@(test)
interleaved_contexts_keep_layout_and_scroll_separate :: proc(test: ^testing.T) {
	first, second: Context
	if !testing.expect(test, init_headless(200, 160, ui_context = &first) == .None, "first context initialization failed") {return}
	defer deinit(&first)
	if !testing.expect(test, init_headless(200, 160, ui_context = &second) == .None, "second context initialization failed") {return}
	defer deinit(&second)
	if !submit_interleaved_scroll_frame(test, &first, &second) {return}
	set_scroll_offset({0, 80}, "viewport", &first)
	if !submit_interleaved_scroll_frame(test, &first, &second) {return}

	first_scroll := get_scroll_info("viewport", &first)
	second_scroll := get_scroll_info("viewport", &second)
	testing.expect(test, first_scroll.found && second_scroll.found, "both contexts should report scroll geometry")
	testing.expect_value(test, first_scroll.offset.y, f32(40))
	testing.expect_value(test, second_scroll.offset.y, f32(0))
	first_child, first_found := get_bounds(child_id("viewport", "child", ui_context = &first), &first)
	second_child, second_found := get_bounds(child_id("viewport", "child", ui_context = &second), &second)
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
		first_open := box({width = fixed(100), height = fixed(60), clip = {vertical = true}}, "viewport", first)
		second_open := box({width = fixed(100), height = fixed(60), clip = {vertical = true}}, "viewport", second)
		if testing.expect(test, first_open && second_open, "could not declare scroll containers") {
			{box({width = fixed(60), height = fixed(100)}, "child", first)}
			{box({width = fixed(90), height = fixed(100)}, "child", second)}
		}
	}
	second_finished := testing.expect(test, end_frame(second), "could not publish second context")
	first_finished := testing.expect(test, end_frame(first), "could not publish first context")
	return first_finished && second_finished
}
