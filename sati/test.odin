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

	// Image handles are 1-based indices, and a cleared slot no longer resolves.
	h1 := images_acquire(&state.images, "handle-a.png")
	h2 := images_acquire(&state.images, "handle-b.png")
	testing.expect(t, h1 == 1 && h2 == 2)
	testing.expect(t, image_entry(&state.images, h1) != nil)
	destroy_image(h1, &ui)
	testing.expect(t, image_entry(&state.images, h1) == nil)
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
