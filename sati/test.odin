package sati
// all tests go in here
import CLAY "../clay"
import "core:testing"
import SDL "vendor:sdl3"

test_element_center :: proc(state: ^State, element_id: u32) -> [2]f32 {
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetElementData({id = element_id})
	return {data.boundingBox.x + data.boundingBox.width / 2,
	        data.boundingBox.y + data.boundingBox.height / 2}
}

@(test)
nested_focus_clips_survive_until_next_frame :: proc(t: ^testing.T) {
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) { return }
	defer deinit(&ui)
	if !testing.expect(t, frame_begin(&ui)) { return }
	{
		box({width = fixed(180), height = fixed(80), clip = {horizontal = true, vertical = true},
		     corner_radius = corner_radius_all(16)}, id("outer"), &ui)
		{
			box({width = grow(), height = grow()}, ui = &ui)
			{
				box({width = grow(), height = grow(), clip = {vertical = true}}, id("inner"), &ui)
				{button(id("nested"), ui = &ui)}
			}
		}
		{button(id("outer_sibling"), ui = &ui)}
	}
	{button(id("unclipped"), ui = &ui)}
	if !testing.expect(t, frame_end(&ui)) { return }

	state := get_state(&ui)

	// Gradient stops are clamped, sorted, and copied as neutral paint colours.
	two_stop := gradient_linear({1, 2, 3, 4}, {5, 6, 7, 8}, 90)
	testing.expect(t, two_stop.kind == .Linear && two_stop.count == 2)
	testing.expect(t, two_stop.stops[0].offset == 0 && two_stop.stops[1].offset == 1)

	gradient := gradient_linear_stops(
		45,
		{color = {104, 40, 148, 255}, offset = 1.5},
		{color = {255, 196, 64, 255}, offset = -0.5},
		{color = {255, 80, 80, 255}, offset = 0.5},
		{color = {64, 200, 120, 255}, offset = 0.5},
	)
	testing.expect(t, gradient.kind == .Linear && gradient.count == 4)
	testing.expect(t, gradient.stops[0].offset == 0)
	testing.expect(t, gradient.stops[1].offset == 0.5)
	testing.expect(t, gradient.stops[2].offset == 0.5)
	testing.expect(t, gradient.stops[3].offset == 1)
	testing.expect(t, gradient.stops[0].color == Color{255, 196, 64, 255})
	testing.expect(t, gradient.stops[1].color == Color{255, 80, 80, 255})
	testing.expect(t, gradient.stops[2].color == Color{64, 200, 120, 255})
	testing.expect(t, gradient.stops[3].color == Color{104, 40, 148, 255})

	instance := quad_instance_from_gradient(
		{x = 10, y = 20, w = 100, h = 50},
		{8, 8, 8, 8},
		gradient,
		{0, 0, 100, 100},
		1,
		{1, 1, 1, 0},
	)
	testing.expect(t, instance.kind == KIND_GRADIENT)
	testing.expect(t, instance.color0 == color_to_fcolor(gradient.stops[0].color))
	testing.expect(t, instance.color1 == color_to_fcolor(gradient.stops[1].color))
	testing.expect(t, instance.color2 == color_to_fcolor(gradient.stops[2].color))
	testing.expect(t, instance.color3 == color_to_fcolor(gradient.stops[3].color))
	testing.expect(t, instance.uv_rect.z == 4)
	testing.expect(t, instance.effect == [4]f32{0, 0.5, 0.5, 1})

	// Image handles are 1-based indices, and a cleared slot no longer resolves.
	h1 := images_acquire(&state.images, "handle-a.png", false)
	h2 := images_acquire(&state.images, "handle-b.png", false)
	testing.expect(t, h1 == 1 && h2 == 2)
	with_mips := images_acquire(&state.images, "handle-a.png", true)
	testing.expect(t, with_mips != INVALID_IMAGE_HANDLE && with_mips != h1 && with_mips != h2)
	testing.expect(t, images_acquire(&state.images, "handle-a.png", false) == h1)
	testing.expect(t, images_acquire(&state.images, "handle-a.png", true) == with_mips)
	testing.expect(t, image_entry(&state.images, h1) != nil)
	destroy_image(h1, &ui)
	testing.expect(t, image_entry(&state.images, h1) == nil)
	testing.expect(t, image_entry(&state.images, with_mips) != nil)
	testing.expect(t, image_entry(&state.images, h2) != nil)
	testing.expect(t, image_from_rawptr(image_to_rawptr(h2)) == h2)
	testing.expect(t, gpu_image_slot(&state.renderer, INVALID_IMAGE_HANDLE) == nil)

	testing.expect(t, gpu_mip_level_count(1, 1) == 1)
	testing.expect(t, gpu_mip_level_count(2, 1) == 2)
	testing.expect(t, gpu_mip_level_count(3, 3) == 2)
	testing.expect(t, gpu_mip_level_count(4096, 4096) == 13)

	scene := &state.layout.hit_scene
	if !testing.expect(t, scene.entry_count == 3 && scene.clip_count == 3) { return }
	testing.expect(t, scene.clips[2].parent_index == 1)
	testing.expect(t, scene.entries[0] == Hit_Entry{{id("nested").id}, 2})
	testing.expect(t, scene.entries[1] == Hit_Entry{{id("outer_sibling").id}, 1})
	testing.expect(t, scene.entries[2] == Hit_Entry{{id("unclipped").id}, 0})

	// Keyboard routing happens before the now-empty declaration list replaces the old one.
	input_push(&state.interaction, {kind = .Key_Down, scancode = .TAB})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == id("nested").id)
	testing.expect(t, frame_end(&ui))
	testing.expect(t, scene.entry_count == 0 && scene.clip_count == 1)

	// Keyboard focus is queryable and is cleared by pointer focus.
	nested := id("nested")
	testing.expect(t, state.interaction.focus.visible)
	testing.expect(t, keyboard_focused(nested, &ui))
	if !testing.expect(t, frame_begin(&ui)) { return }
	{ button(nested, ui = &ui) }
	if !testing.expect(t, frame_end(&ui)) { return }

	center := test_element_center(state, nested.id)
	input_push(&state.interaction, {
		kind = .Pointer_Down, position = center, click_count = 1,
	})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == nested.id)
	testing.expect(t, !state.interaction.focus.visible)
	testing.expect(t, !keyboard_focused(nested, &ui))
	{ button(nested, ui = &ui) }
	testing.expect(t, frame_end(&ui))

	// Dragging beyond the click slop keeps delivering motion to the press owner,
	// including release outside its bounds, but never later unpressed motion.
	input_push(&state.interaction, {kind = .Pointer_Move, position = center + [2]f32{9, 0}})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{9, 0})
	{ button(nested, ui = &ui) }
	if !testing.expect(t, frame_end(&ui)) { return }
	input_push(&state.interaction, {kind = .Pointer_Up, position = center + [2]f32{200, 4}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = center})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{191, 4})
	testing.expect(t, !pointer_clicked(nested, ui = &ui))
	if !testing.expect(t, frame_end(&ui)) { return }

	// Key releases are not routed, so they must not consume queue slots.
	for _ in 0 ..< INPUT_EVENT_COUNT_MAX {
		event: SDL.Event
		event.key = {
			type = .KEY_UP,
			scancode = .A,
			mod = SDL.KMOD_NONE,
			down = false,
		}
		feed_event(&event, &ui)
	}
	left: SDL.Event
	left.button = {
		type = .MOUSE_BUTTON_DOWN,
		button = SDL.BUTTON_LEFT,
		clicks = 1,
		x = 10,
		y = 10,
		down = true,
	}
	feed_event(&left, &ui)
	testing.expect(t, state.interaction.input.event_count == 1)
	testing.expect(t, .Input_Overflow not_in state.interaction.warnings)

	if !testing.expect(t, frame_begin(&ui)) { return }
	if !testing.expect(t, frame_end(&ui)) { return }

	// Non-left pointer presses are not routed, so they must not consume queue slots.
	for _ in 0 ..< INPUT_EVENT_COUNT_MAX {
		event: SDL.Event
		event.button = {
			type = .MOUSE_BUTTON_DOWN,
			button = SDL.BUTTON_RIGHT,
			clicks = 1,
			x = 10,
			y = 10,
			down = true,
		}
		feed_event(&event, &ui)
	}
	left.button.type = .MOUSE_BUTTON_DOWN
	feed_event(&left, &ui)
	testing.expect(t, state.interaction.input.event_count == 1)
	testing.expect(t, .Input_Overflow not_in state.interaction.warnings)
}
