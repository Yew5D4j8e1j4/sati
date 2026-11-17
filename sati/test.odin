#+test
#+feature using-stmt
package sati

import CLAY "../clay"
import "core:testing"
import "core:math"
import "core:mem"
import SDL "vendor:sdl3"

// Tests use a real Clay context but no window, font, GPU device, or virtual mouse.
// Input is injected at the queue boundary, preserving ordering within a frame.
test_ui_begin :: proc() -> ^State {
	owner := new(Context)
	error := init({headless = true, layout_size = {300, 200}}, owner)
	assert(error == .None)
	ui := get_state(owner)
	CLAY.SetCurrentContext(ui.clay)
	// These legacy contract cases drive the individual layout/router passes.
	ui.in_frame = true
	return ui
}

test_ui_end :: proc(ui: ^State) {
	CLAY.SetCurrentContext(nil)
	ui.in_frame = false
	owner := ui.owner
	deinit(owner)
	mem.free(owner)
}

test_input_frame :: proc(using ui: ^State, events: []Input_Event) {
	assert(len(events) <= MAX_INPUT_EVENTS)
	input.event_count = u32(len(events))
	copy(input.events[:], events)
	for event in events {
		#partial switch event.kind {
		case .Pointer_Down, .Pointer_Up:
			input.pointer.pos = event.pos
			if event.button == SDL.BUTTON_LEFT {
				input.pointer.down = event.kind == .Pointer_Down
			}
		case .Pointer_Move:
			input.pointer.pos = event.pos
		case:
		}
	}
	running := true
	input_route(ui, &running)
	assert(running)
}

test_input_button :: proc(down: bool, x: f32, clicks: u8 = 1) -> Input_Event {
	return {
		kind = down ? .Pointer_Down : .Pointer_Up, pos = {x, 10},
		button = SDL.BUTTON_LEFT, clicks = clicks,
	}
}

test_input_layout :: proc(ui: ^State) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(ui)
	button_begin_frame(ui)
	{
		box_with_id(ui = ui.owner, id = CLAY.ID("test_root"), config = {
		layout = {sizing = {width = CLAY.SizingFixed(300), height = CLAY.SizingFixed(200)}},
		})
		names := [2]string{"test_a", "test_b"}
		for name in names {
			id := CLAY.ID(name)
			focus_register(ui, id)
			{
				box_with_id(ui = ui.owner, id = id, config = {
				layout = {sizing = {
					width = CLAY.SizingFixed(80), height = CLAY.SizingFixed(60),
				}},
				})
			}
		}
	}
	_ = CLAY.EndLayout(0)
}

test_pointer_phases :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	a := CLAY.ID("test_a")
	b := CLAY.ID("test_b")
	down := [1]Input_Event{test_input_button(true, 10)}
	test_input_frame(ui, down[:])
	testing.expect(t, pointer_pressed(ui, a) && pointer_held(ui, a) && !pointer_clicked(ui, a))
	test_input_frame(ui, nil)
	testing.expect(t, !pointer_pressed(ui, a) && pointer_held(ui, a))
	up := [1]Input_Event{test_input_button(false, 10)}
	test_input_frame(ui, up[:])
	testing.expect(t, pointer_clicked(ui, a) && !pointer_held(ui, a))
	events := [4]Input_Event{
		test_input_button(true, 10), test_input_button(false, 10),
		test_input_button(true, 90), test_input_button(false, 90),
	}
	test_input_frame(ui, events[:])
	testing.expect(t, pointer_pressed(ui, a) && pointer_clicked(ui, a))
	testing.expect(t, pointer_pressed(ui, b) && pointer_clicked(ui, b))
	test_input_frame(ui, nil)
	testing.expect(t, !pointer_pressed(ui, a) && !pointer_clicked(ui, b))
}

test_pointer_cancellation :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	a := CLAY.ID("test_a")
	drag := [4]Input_Event{
		test_input_button(true, 10), {kind = .Pointer_Move, pos = {30, 10}},
		{kind = .Pointer_Move, pos = {10, 10}}, test_input_button(false, 10),
	}
	test_input_frame(ui, drag[:])
	testing.expect(t, pointer_pressed(ui, a) && !pointer_clicked(ui, a) && !pointer_held(ui, a))
	lost := [3]Input_Event{
		test_input_button(true, 10), {kind = .Window_Focus, focused = false},
		test_input_button(false, 10),
	}
	test_input_frame(ui, lost[:])
	testing.expect(t, !pointer_clicked(ui, a) && pointer_gesture.owner.id == 0)
	miss := [2]Input_Event{test_input_button(true, 10), test_input_button(false, 90)}
	test_input_frame(ui, miss[:])
	testing.expect(t, !pointer_clicked(ui, a) && !pointer_clicked(ui, CLAY.ID("test_b")))
	pointer_gesture.origin = {10, 10}
	pointer_gesture.cancelled = false
	pointer_check_slop(ui, {10 + CLICK_SLOP_UNITS, 10})
	testing.expect(t, !pointer_gesture.cancelled)
	pointer_check_slop(ui, {11 + CLICK_SLOP_UNITS, 10})
	testing.expect(t, pointer_gesture.cancelled)
}

test_pointer_double_click :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	a := CLAY.ID("test_a")
	first := [2]Input_Event{test_input_button(true, 10), test_input_button(false, 10)}
	test_input_frame(ui, first[:])
	testing.expect(t, pointer_clicked(ui, a) && !pointer_clicked(ui, a, 2))
	second := [2]Input_Event{test_input_button(true, 10, 2), test_input_button(false, 10, 2)}
	test_input_frame(ui, second[:])
	testing.expect(t, pointer_pressed(ui, a, 2) && pointer_clicked(ui, a, 2))
	other := [2]Input_Event{test_input_button(true, 90, 2), test_input_button(false, 90, 2)}
	test_input_frame(ui, other[:])
	testing.expect(t, pointer_clicked(ui, CLAY.ID("test_b")))
	testing.expect(t, !pointer_clicked(ui, CLAY.ID("test_b"), 2))
}

test_rounded_clip_points :: proc(t: ^testing.T) {
	rect := CLAY.BoundingBox{0, 0, 100, 80}
	clip := CLAY.ClipElementConfig{horizontal = true, vertical = true}
	radius := CLAY.CornerRadius{topLeft = 20, bottomRight = 30}
	testing.expect(t, !ui_clip_point_inside(rect, clip, radius, {1, 1}))
	testing.expect(t, ui_clip_point_inside(rect, clip, radius, {20, 1}))
	testing.expect(t, ui_clip_point_inside(rect, clip, radius, {99, 1}))
	testing.expect(t, !ui_clip_point_inside(rect, clip, radius, {99, 79}))
	testing.expect(t, !ui_clip_point_inside(rect, clip, radius, {100, 40}))
	clip.horizontal = false
	testing.expect(t, ui_clip_point_inside(rect, clip, radius, {-20, 1}))
	testing.expect(t, !ui_clip_point_inside(rect, clip, radius, {20, 80}))
}

test_scrollbar_geometry :: proc(t: ^testing.T) {
	start, length, visible := scrollbar_geometry(100, 400, 0, 80, 24)
	testing.expect(t, visible && start == 0 && length == 24)
	start, length, visible = scrollbar_geometry(100, 400, -300, 80, 24)
	testing.expect(t, visible && start == 56 && length == 24)
	start, length, visible = scrollbar_geometry(100, 400, -150, 80, 24)
	testing.expect(t, visible && start == 28)
	start, length, visible = scrollbar_geometry(100, 400, -900, 80, 24)
	testing.expect(t, visible && start == 56)
	_, _, visible = scrollbar_geometry(100, 100, 0, 80, 24)
	testing.expect(t, !visible)
	_, length, visible = scrollbar_geometry(100, 400, 0, 10, 24)
	testing.expect(t, visible && length == 10)
	_, _, visible = scrollbar_geometry(0, 400, 0, 0, 24)
	testing.expect(t, !visible)
}

test_clip_layout :: proc(ui: ^State) -> CLAY.ClayArray(CLAY.RenderCommand) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(ui)
	button_begin_frame(ui)
	{
		box_with_id(ui = ui.owner, id = CLAY.ID("outer_clip"), config = {
		layout = {sizing = {width = CLAY.SizingFixed(100), height = CLAY.SizingFixed(100)}},
		clip = {horizontal = true, vertical = true, childOffset = CLAY.GetScrollOffset()},
		cornerRadius = CLAY.CornerRadiusAll(20),
		scrollbar = scrollbar({30, 30, 30, 255}, {160, 160, 160, 255}),
		})
		{
			box_with_id(ui = ui.owner, id = CLAY.ID("inner_clip"), config = {
			layout = {sizing = {width = CLAY.SizingFixed(80), height = CLAY.SizingFixed(200)}},
			clip = {horizontal = true, vertical = true},
			cornerRadius = CLAY.CornerRadiusAll(10),
			})
			id := CLAY.ID("clipped_child")
			focus_register(ui, id)
			{
				box_with_id(ui = ui.owner, id = id, config = {
				layout = {sizing = {
					width = CLAY.SizingFixed(80), height = CLAY.SizingFixed(200),
				}},
				backgroundColor = {200, 100, 50, 255},
				})
			}
		}
	}
	return CLAY.EndLayout(0)
}

// Three nested scroll containers, each large enough to overflow. Every level
// resolves its own offset by id, so the innermost child must move by the sum of
// the three, and each level owns a visible vertical scrollbar.
test_nested_scroll_layout :: proc(ui: ^State) -> CLAY.ClayArray(CLAY.RenderCommand) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(ui)
	button_begin_frame(ui)
	{
		outer := CLAY.ID("nested_scroll_outer")
		box_with_id(ui = ui.owner, id = outer, config = {
		layout = {sizing = {width = CLAY.SizingFixed(200), height = CLAY.SizingFixed(200)}},
		clip = {
			horizontal = true, vertical = true,
			childOffset = scroll_offset(outer, ui.owner),
		},
		scrollbar = scrollbar({30, 30, 30, 255}, {160, 160, 160, 255}),
		})
		{
			middle := CLAY.ID("nested_scroll_middle")
			box_with_id(ui = ui.owner, id = middle, config = {
			layout = {sizing = {width = CLAY.SizingFixed(150), height = CLAY.SizingFixed(250)}},
			clip = {
				horizontal = true, vertical = true,
				childOffset = scroll_offset(middle, ui.owner),
			},
			scrollbar = scrollbar({30, 30, 30, 255}, {160, 160, 160, 255}),
			})
			{
				inner := CLAY.ID("nested_scroll_inner")
				box_with_id(ui = ui.owner, id = inner, config = {
				layout = {sizing = {
					width = CLAY.SizingFixed(100), height = CLAY.SizingFixed(300),
				}},
				clip = {
					horizontal = true, vertical = true,
					childOffset = scroll_offset(inner, ui.owner),
				},
				scrollbar = scrollbar({30, 30, 30, 255}, {160, 160, 160, 255}),
				})
				{
					box_with_id(ui = ui.owner, id = CLAY.ID("nested_scroll_leaf"), config = {
					layout = {sizing = {
						width = CLAY.SizingFixed(60), height = CLAY.SizingFixed(600),
					}},
					backgroundColor = {200, 100, 50, 255},
					})
				}
			}
		}
	}
	return CLAY.EndLayout(0)
}

test_nested_scroll_offsets :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	_ = test_nested_scroll_layout(ui)
	outer := CLAY.ID("nested_scroll_outer")
	middle := CLAY.ID("nested_scroll_middle")
	inner := CLAY.ID("nested_scroll_inner")
	leaf := CLAY.ID("nested_scroll_leaf")
	before := CLAY.GetElementData(leaf).boundingBox

	// Each level's bar is found by its own id, not by the open-element order.
	outer_index := scrollbar_clip_index(ui, outer)
	middle_index := scrollbar_clip_index(ui, middle)
	inner_index := scrollbar_clip_index(ui, inner)
	testing.expect(t, outer_index != 0 && middle_index != 0 && inner_index != 0)
	testing.expect(t, scrollbar_layout(ui, outer_index, 1).visible)
	testing.expect(t, scrollbar_layout(ui, middle_index, 1).visible)
	testing.expect(t, scrollbar_layout(ui, inner_index, 1).visible)

	outer_data := CLAY.GetScrollContainerData(outer)
	middle_data := CLAY.GetScrollContainerData(middle)
	inner_data := CLAY.GetScrollContainerData(inner)
	testing.expect(t, outer_data.found && middle_data.found && inner_data.found)
	outer_data.scrollPosition.y = -30
	middle_data.scrollPosition.y = -20
	inner_data.scrollPosition.y = -100

	// The helper reads each container's own id while building the config.
	testing.expect(t, scroll_offset(outer, ui.owner).y == -30)
	testing.expect(t, scroll_offset(middle, ui.owner).y == -20)
	testing.expect(t, scroll_offset(inner, ui.owner).y == -100)

	_ = test_nested_scroll_layout(ui)
	after := CLAY.GetElementData(leaf).boundingBox
	testing.expectf(t, math.abs(after.y - (before.y - 150)) < 0.01,
		"nested offsets must sum: before %.2f after %.2f", before.y, after.y)

	// Every bar belongs to its own clip level, and the GPU chain links inward.
	commands := test_nested_scroll_layout(ui)
	testing.expect(t, ui_clip_count == 4)
	gpu.batch_count = 1
	gpu.batches[0] = {}
	count := gpu_collect_instances(ui, &commands, {0, 0, 800, 800}, 2)
	testing.expect(t, gpu_clips[inner_index].link[0] == middle_index)
	testing.expect(t, gpu_clips[middle_index].link[0] == outer_index)
	testing.expect(t, count == 7, "leaf fill plus two quads for each of three bars")
}

test_clip_pipeline :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	commands := test_clip_layout(ui)
	gpu.batch_count = 1
	gpu.batches[0] = {}
	count := gpu_collect_instances(ui, &commands, {0, 0, 600, 400}, 2)
	testing.expect(t, ui_clip_count == 3 && gpu_clips[2].link[0] == 1)
	testing.expect(t, gpu_clips[1].bounds.w == 200 && gpu_clips[1].radii[0] == 40)
	testing.expect(t, count == 3, "one child fill, one track, one thumb")
	testing.expect(t, gpu.instances[0].rounded_clip == 2)
	testing.expect(t, gpu.instances[1].rounded_clip == 1)
	testing.expect(t, gpu.instances[2].rounded_clip == 1)
	CLAY.SetPointerState({1, 1}, false)
	testing.expect(t, focus_candidate_under_pointer(ui, {1, 1}).id == 0)
	CLAY.SetPointerState({40, 40}, false)
	testing.expect(t, focus_candidate_under_pointer(ui, {40, 40}).id == CLAY.ID("clipped_child").id)
	data := CLAY.GetScrollContainerData(CLAY.ID("outer_clip"))
	testing.expect(t, data.found)
	data.scrollPosition.y = -100
	commands = test_clip_layout(ui)
	gpu.batch_count = 1
	gpu.batches[0] = {}
	count = gpu_collect_instances(ui, &commands, {0, 0, 600, 400}, 2)
	testing.expect(t, count == 3)
	testing.expect(t, gpu.instances[2].bounds.y > gpu.instances[1].bounds.y)
}

// Clay's current-context API remains single-threaded, even though Sati state is
// per-context. Keep these direct backend cases in one test.
@(test)
test_ui_foundation :: proc(t: ^testing.T) {
	test_pointer_phases(t)
	test_pointer_cancellation(t)
	test_pointer_double_click(t)
	test_rounded_clip_points(t)
	test_scrollbar_geometry(t)
	test_clip_pipeline(t)
	test_nested_scroll_offsets(t)
	test_button_activation(t)
	test_scrollbar_drag(t)
	test_scrollbar_drag_cancel(t)
	test_frame_lifecycle(t)
}

test_frame_lifecycle :: proc(t: ^testing.T) {
	owner: Context
	if error := init({headless = true}, &owner); error != .None {
		testing.expect(t, false, "headless initialization failed")
		return
	}
	defer deinit(&owner)
	state := get_state(&owner)
	previous := CLAY.GetCurrentContext()

	if !begin_frame(1.0 / 60, &owner) {
		testing.expect(t, false, "frame should begin")
		return
	}
	testing.expect(t, state.in_frame)
	testing.expect(t, CLAY.GetCurrentContext() == previous)
	testing.expect(t, end_frame(&owner))
	testing.expect(t, !state.in_frame)
	testing.expect(t, CLAY.GetCurrentContext() == previous)

	if !begin_frame(1.0 / 60, &owner) {
		testing.expect(t, false, "second frame should begin")
		return
	}
	// Model the failure flag set by Clay's diagnostic callback.
	state.layout_failed = true
	testing.expect(t, !end_frame(&owner))
	testing.expect(t, !state.in_frame)

	quit: SDL.Event
	quit.type = .QUIT
	feed_event(&quit, &owner)
	testing.expect(t, !begin_frame(1.0 / 60, &owner))
	testing.expect(t, !state.in_frame)
	testing.expect(t, CLAY.GetCurrentContext() == previous)
}

test_button_layout :: proc(ui: ^State) -> [2]bool {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(ui)
	button_begin_frame(ui)
	actions: [2]bool
	{
		box_with_id(ui = ui.owner, id = CLAY.ID("buttons"), config = {
		layout = {sizing = {width = CLAY.SizingFixed(300), height = CLAY.SizingFixed(200)}},
		})
		for index in 0 ..< 2 {
			{
				b := button(CLAY.ID("button_test", u32(index)), {
					layout = {sizing = {
						width = CLAY.SizingFixed(80), height = CLAY.SizingFixed(60),
					}},
					activate_on = index == 0 ? .Press : .Release,
				}, ui.owner)
				actions[index] = b.activated
			}
		}
	}
	_ = CLAY.EndLayout(0)
	return actions
}

test_button_activation :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	_ = test_button_layout(ui)
	down := [1]Input_Event{test_input_button(true, 10)}
	test_input_frame(ui, down[:])
	actions := test_button_layout(ui)
	testing.expect(t, actions[0] && !actions[1])
	up := [1]Input_Event{test_input_button(false, 10)}
	test_input_frame(ui, up[:])
	testing.expect(t, test_button_layout(ui) == [2]bool{false, false})
	down[0] = test_input_button(true, 90)
	test_input_frame(ui, down[:])
	testing.expect(t, test_button_layout(ui) == [2]bool{false, false})
	up[0] = test_input_button(false, 90)
	test_input_frame(ui, up[:])
	actions = test_button_layout(ui)
	testing.expect(t, !actions[0] && actions[1])
	key := [1]Input_Event{{kind = .Key_Down, scancode = .SPACE}}
	test_input_frame(ui, key[:])
	testing.expect(t, test_button_layout(ui) == [2]bool{false, false})
	key[0].repeat = true
	test_input_frame(ui, key[:])
	testing.expect(t, test_button_layout(ui) == [2]bool{false, false})
	key[0] = {kind = .Key_Up, scancode = .SPACE}
	test_input_frame(ui, key[:])
	actions = test_button_layout(ui)
	testing.expect(t, actions[1] && buttons.key_owner.id == 0)
	focus.id = CLAY.ID("button_test", 0)
	key[0] = {kind = .Key_Down, scancode = .RETURN}
	test_input_frame(ui, key[:])
	actions = test_button_layout(ui)
	testing.expect(t, actions[0])
	key[0] = {kind = .Key_Up, scancode = .RETURN}
	test_input_frame(ui, key[:])
	testing.expect(t, test_button_layout(ui) == [2]bool{false, false})
}

test_drag_layout :: proc(ui: ^State, content: CLAY.Dimensions) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(ui)
	button_begin_frame(ui)
	{
		box_with_id(ui = ui.owner, id = CLAY.ID("drag_scroll"), config = {
		layout = {sizing = {width = CLAY.SizingFixed(100), height = CLAY.SizingFixed(100)}},
		clip = {horizontal = true, vertical = true, childOffset = CLAY.GetScrollOffset()},
		cornerRadius = CLAY.CornerRadiusAll(12),
		scrollbar = scrollbar({30, 30, 30, 255}, {160, 160, 160, 255}),
		})
		{
			_ = button(CLAY.ID("drag_child"), {
				layout = {sizing = {
					width = CLAY.SizingFixed(content.width),
					height = CLAY.SizingFixed(content.height),
				}},
			}, ui.owner)
		}
	}
	_ = CLAY.EndLayout(0)
}

test_scrollbar_drag :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_drag_layout(ui, {200, 300})
	for axis: u32 = 0; axis < 2; axis += 1 {
		data := CLAY.GetScrollContainerData(CLAY.ID("drag_scroll"))
		data.scrollPosition^ = {}
		layout := scrollbar_layout(ui, 1, axis)
		pos := CLAY.Vector2{
			layout.thumb.x + layout.thumb.width / 2,
			layout.thumb.y + layout.thumb.height / 2,
		}
		down := [1]Input_Event{{kind = .Pointer_Down, pos = pos, button = SDL.BUTTON_LEFT}}
		test_input_frame(ui, down[:])
		testing.expect(t, scrollbar_drag.id.id == CLAY.ID("drag_scroll").id)
		testing.expect(t, !pointer_pressed(ui, CLAY.ID("drag_child")))
		testing.expect(t, math.abs(data.scrollPosition[axis]) < 0.001, "grab must not jump")
		pos[axis] = 1000
		pos[1 - axis] = 400
		move := [1]Input_Event{{kind = .Pointer_Move, pos = pos}}
		test_input_frame(ui, move[:])
		testing.expect(t, math.abs(data.scrollPosition[axis] + layout.extent) < 0.001)
		CLAY.SetPointerState(pos, true)
		CLAY.UpdateScrollContainers(false, {}, 1.0 / 60)
		testing.expect(t, math.abs(data.scrollPosition[axis] + layout.extent) < 0.001)
		pos[axis] = -1000
		move[0].pos = pos
		test_input_frame(ui, move[:])
		testing.expect(t, data.scrollPosition[axis] == 0)
		up := [1]Input_Event{{kind = .Pointer_Up, pos = pos, button = SDL.BUTTON_LEFT}}
		test_input_frame(ui, up[:])
		testing.expect(t, scrollbar_drag.id.id == 0)
		testing.expect(t, !pointer_clicked(ui, CLAY.ID("drag_child")))
		test_drag_layout(ui, {200, 300})
	}
}

test_scrollbar_drag_cancel :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_drag_layout(ui, {200, 300})
	layout := scrollbar_layout(ui, 1, 1)
	pos := CLAY.Vector2{
		layout.thumb.x + layout.thumb.width / 2, layout.thumb.y + layout.thumb.height / 2,
	}
	down := [1]Input_Event{{kind = .Pointer_Down, pos = pos, button = SDL.BUTTON_LEFT}}
	test_input_frame(ui, down[:])
	lost := [1]Input_Event{{kind = .Window_Focus, focused = false}}
	test_input_frame(ui, lost[:])
	testing.expect(t, scrollbar_drag.id.id == 0 && !input.pointer.down)
	test_input_frame(ui, down[:])
	test_drag_layout(ui, {80, 80})
	move := [1]Input_Event{{kind = .Pointer_Move, pos = pos}}
	test_input_frame(ui, move[:])
	testing.expect(t, scrollbar_drag.id.id == 0, "no overflow cancels capture")
	test_drag_layout(ui, {200, 300})
	test_input_frame(ui, down[:])
	test_input_layout(ui)
	test_input_frame(ui, move[:])
	testing.expect(t, scrollbar_drag.id.id == 0, "removing the container cancels capture")
}

@(test)
img_cache_is_per_context :: proc(t: ^testing.T) {
	owners: [2]Context
	textures: [2]SDL.GPUTexture
	for index in 0 ..< len(owners) {
		state := new(State)
		defer mem.free(state)
		owners[index].internal = state
		state.owner = &owners[index]
		state.in_frame = true
		state.image_count = 1
		entry := &state.image_pool[0]
		testing.expect(t, gpu_store_image_path(entry, "assets/test.png"))
		entry.texture = &textures[index]
		entry.width = 120
		entry.height = 160

		// Cached handles remain available even without a live GPU device.
		first := img("assets/test.png", &owners[index])
		second := img("assets/test.png", &owners[index])
		testing.expect(t, first == rawptr(entry))
		testing.expect(t, second == first)
		testing.expect(t, load_image("assets/test.png", &owners[index]) == first)
		testing.expect(t, state.image_count == 1)
		width, height := image_size(first, &owners[index])
		testing.expect(t, width == 120 && height == 160)
	}
}

@(test)
img_cache_remembers_failed_loads :: proc(t: ^testing.T) {
	state := new(State)
	defer mem.free(state)
	owner := Context{internal = state}
	state.owner = &owner
	state.in_frame = true
	state.image_count = 1
	entry := &state.image_pool[0]
	testing.expect(t, gpu_store_image_path(entry, "assets/missing.png"))

	// A recorded failure returns nil without trying to use a GPU device.
	for _ in 0 ..< 3 {
		testing.expect(t, img("assets/missing.png", &owner) == nil)
	}
	testing.expect(t, state.image_count == 1)
}

@(test)
img_device_outage_does_not_cache_or_resurrect :: proc(t: ^testing.T) {
	state := new(State)
	defer mem.free(state)
	owner := Context{internal = state}
	state.owner = &owner
	state.in_frame = true

	// Layout must reach end_frame so it can retry device recovery.
	testing.expect(t, img("assets/test.png", &owner) == nil)
	testing.expect(t, state.image_count == 0)

	// Device release keeps paths for recovery, but explicit destruction must not.
	state.in_frame = false
	state.image_count = 1
	entry := &state.image_pool[0]
	testing.expect(t, gpu_store_image_path(entry, "assets/test.png"))
	entry.width = 120
	entry.height = 160
	destroy_image(entry, &owner)
	testing.expect(t, entry.path_length == 0)
	testing.expect(t, entry.width == 0 && entry.height == 0)
}
