#+test
#+feature using-stmt
package sati

import CLAY "../clay"
import "core:testing"
import "core:math"
import "core:mem"
import "core:sync"
import SDL "vendor:sdl3"

// Clay's current context is process-global. Only fixtures that use Clay are serialized.
layout_test_mutex: sync.Mutex

test_ui_begin :: proc() -> ^State {
	owner := new(Context)
	error := init({headless = true, layout_size = {300, 200}}, owner)
	assert(error == .None)
	ui := get_state(owner)
	CLAY.SetCurrentContext(ui.layout.clay)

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
	ui.interaction.input.event_count = u32(len(events))
	copy(ui.interaction.input.events[:], events)
	for event in events {
		#partial switch event.kind {
		case .Pointer_Down, .Pointer_Up:
			ui.interaction.input.pointer.pos = event.pos
			if event.button == SDL.BUTTON_LEFT {
				ui.interaction.input.pointer.down = event.kind == .Pointer_Down
			}
		case .Pointer_Move:
			ui.interaction.input.pointer.pos = event.pos
		case:
		}
	}
	running := true
	ui_resolve_pointer_targets(ui)
	input_route(&ui.interaction, &running)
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
	focus_begin_frame(&ui.interaction)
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
	commands := CLAY.EndLayout(0)
	ui_resolve_hits(ui)
}

test_pointer_phases :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	a := CLAY.ID("test_a")
	b := CLAY.ID("test_b")
	down := [1]Input_Event{test_input_button(true, 10)}
	test_input_frame(ui, down[:])
	testing.expect(t, pointer_held(a, 1, ui.owner) && pointer_held(a, ui.owner) && !pointer_clicked(a, 1, ui.owner))
	test_input_frame(ui, nil)
	testing.expect(t, !pointer_held(a, 1, ui.owner) && pointer_held(a, ui.owner))
	up := [1]Input_Event{test_input_button(false, 10)}
	test_input_frame(ui, up[:])
	testing.expect(t, pointer_clicked(a, 1, ui.owner) && !pointer_held(a, ui.owner))
	events := [4]Input_Event{
		test_input_button(true, 10), test_input_button(false, 10),
		test_input_button(true, 90), test_input_button(false, 90),
	}
	test_input_frame(ui, events[:])
	testing.expect(t, pointer_held(a, 1, ui.owner) && pointer_clicked(a, 1, ui.owner))
	testing.expect(t, pointer_held(b, 1, ui.owner) && pointer_clicked(b, 1, ui.owner))
	test_input_frame(ui, nil)
	testing.expect(t, !pointer_held(a, 1, ui.owner) && !pointer_clicked(b, 1, ui.owner))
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
	testing.expect(t, pointer_held(a, 1, ui.owner) && !pointer_clicked(a, 1, ui.owner) && !pointer_held(a, ui.owner))
	lost := [3]Input_Event{
		test_input_button(true, 10), {kind = .Window_Focus, focused = false},
		test_input_button(false, 10),
	}
	test_input_frame(ui, lost[:])
	testing.expect(t, !pointer_clicked(a, 1, ui.owner) && ui.interaction.pointer_gesture.owner.id == 0)
	miss := [2]Input_Event{test_input_button(true, 10), test_input_button(false, 90)}
	test_input_frame(ui, miss[:])
	testing.expect(t, !pointer_clicked(a, 1, ui.owner) && !pointer_clicked(CLAY.ID("test_b"), 1, ui.owner))
	ui.interaction.pointer_gesture.origin = {10, 10}
	ui.interaction.pointer_gesture.cancelled = false
	pointer_check_slop(&ui.interaction, {10 + CLICK_SLOP_UNITS, 10})
	testing.expect(t, !ui.interaction.pointer_gesture.cancelled)
	pointer_check_slop(&ui.interaction, {11 + CLICK_SLOP_UNITS, 10})
	testing.expect(t, ui.interaction.pointer_gesture.cancelled)
}

test_pointer_double_click :: proc(t: ^testing.T) {
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	a := CLAY.ID("test_a")
	first := [2]Input_Event{test_input_button(true, 10), test_input_button(false, 10)}
	test_input_frame(ui, first[:])
	testing.expect(t, pointer_clicked(a, 1, ui.owner) && !pointer_clicked(a, 2, ui.owner))
	second := [2]Input_Event{test_input_button(true, 10, 2), test_input_button(false, 10, 2)}
	test_input_frame(ui, second[:])
	testing.expect(t, pointer_held(a, 2, ui.owner) && pointer_clicked(a, 2, ui.owner))
	other := [2]Input_Event{test_input_button(true, 90, 2), test_input_button(false, 90, 2)}
	test_input_frame(ui, other[:])
	testing.expect(t, pointer_clicked(CLAY.ID("test_b"), 1, ui.owner))
	testing.expect(t, !pointer_clicked(CLAY.ID("test_b"), 2, ui.owner))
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

test_clip_layout :: proc(ui: ^State) -> CLAY.ClayArray(CLAY.RenderCommand) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(&ui.interaction)
	{
		box_with_id(ui = ui.owner, id = CLAY.ID("outer_clip"), config = {
		layout = {sizing = {width = CLAY.SizingFixed(100), height = CLAY.SizingFixed(100)}},
		clip = {horizontal = true, vertical = true, childOffset = CLAY.GetScrollOffset()},
		cornerRadius = CLAY.CornerRadiusAll(20),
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
	commands := CLAY.EndLayout(0)
	ui_resolve_hits(ui)
	return commands
}

test_nested_scroll_layout :: proc(ui: ^State) -> CLAY.ClayArray(CLAY.RenderCommand) {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(&ui.interaction)
	{
		outer := CLAY.ID("nested_scroll_outer")
		box_with_id(ui = ui.owner, id = outer, config = {
		layout = {sizing = {width = CLAY.SizingFixed(200), height = CLAY.SizingFixed(200)}},
		clip = {
			horizontal = true, vertical = true,
			childOffset = scroll_offset(outer, ui.owner),
		},
		})
		{
			middle := CLAY.ID("nested_scroll_middle")
			box_with_id(ui = ui.owner, id = middle, config = {
			layout = {sizing = {width = CLAY.SizingFixed(150), height = CLAY.SizingFixed(250)}},
			clip = {
				horizontal = true, vertical = true,
				childOffset = scroll_offset(middle, ui.owner),
			},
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
	commands := CLAY.EndLayout(0)
	ui_resolve_hits(ui)
	return commands
}

test_nested_scroll_offsets :: proc(t: ^testing.T) {
	frame := new(Paint_Frame)
	defer mem.free(frame)
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	_ = test_nested_scroll_layout(ui)
	outer := CLAY.ID("nested_scroll_outer")
	middle := CLAY.ID("nested_scroll_middle")
	inner := CLAY.ID("nested_scroll_inner")
	leaf := CLAY.ID("nested_scroll_leaf")
	before := CLAY.GetElementData(leaf).boundingBox

	outer_data := CLAY.GetScrollContainerData(outer)
	middle_data := CLAY.GetScrollContainerData(middle)
	inner_data := CLAY.GetScrollContainerData(inner)
	testing.expect(t, outer_data.found && middle_data.found && inner_data.found)
	outer_data.scrollPosition.y = -30
	middle_data.scrollPosition.y = -20
	inner_data.scrollPosition.y = -100

	testing.expect(t, scroll_offset(outer, ui.owner).y == -30)
	testing.expect(t, scroll_offset(middle, ui.owner).y == -20)
	testing.expect(t, scroll_offset(inner, ui.owner).y == -100)

	_ = test_nested_scroll_layout(ui)
	after := CLAY.GetElementData(leaf).boundingBox
	testing.expectf(t, math.abs(after.y - (before.y - 150)) < 0.01,
		"nested offsets must sum: before %.2f after %.2f", before.y, after.y)

	commands := test_nested_scroll_layout(ui)
	testing.expect(t, layout.ui_clip_count == 4)
	ui.renderer.gpu.batch_count = 1
	ui.renderer.gpu.batches[0] = {}
	testing.expect(t, ui_paint_build(ui, &commands, frame, {0, 0, 400, 400}))
	count := gpu_collect_instances(&ui.renderer, frame, {0, 0, 800, 800}, 2)
	testing.expect(t, ui.renderer.gpu_clips[3].link[0] == 2)
	testing.expect(t, ui.renderer.gpu_clips[2].link[0] == 1)
	testing.expect(t, count == 1, "one leaf fill")
}

test_clip_pipeline :: proc(t: ^testing.T) {
	frame := new(Paint_Frame)
	defer mem.free(frame)
	using ui := test_ui_begin()
	defer test_ui_end(ui)
	commands := test_clip_layout(ui)
	ui.renderer.gpu.batch_count = 1
	ui.renderer.gpu.batches[0] = {}
	testing.expect(t, ui_paint_build(ui, &commands, frame, {0, 0, 300, 200}))
	count := gpu_collect_instances(&ui.renderer, frame, {0, 0, 600, 400}, 2)
	testing.expect(t, layout.ui_clip_count == 3 && ui.renderer.gpu_clips[2].link[0] == 1)
	testing.expect(t, ui.renderer.gpu_clips[1].bounds.w == 200 && ui.renderer.gpu_clips[1].radii[0] == 40)
	testing.expect(t, count == 1, "one child fill")
	testing.expect(t, ui.renderer.gpu.instances[0].rounded_clip == 2)
	CLAY.SetPointerState({1, 1}, false)
	testing.expect(t, focus_candidate_under_pointer(ui, {1, 1}).id == 0)
	CLAY.SetPointerState({40, 40}, false)
	testing.expect(t, focus_candidate_under_pointer(ui, {40, 40}).id == CLAY.ID("clipped_child").id)
	data := CLAY.GetScrollContainerData(CLAY.ID("outer_clip"))
	testing.expect(t, data.found)
	data.scrollPosition.y = -100
	commands = test_clip_layout(ui)
	ui.renderer.gpu.batch_count = 1
	ui.renderer.gpu.batches[0] = {}
	testing.expect(t, ui_paint_build(ui, &commands, frame, {0, 0, 300, 200}))
	count = gpu_collect_instances(&ui.renderer, frame, {0, 0, 600, 400}, 2)
	testing.expect(t, count == 1)
}

@(test)
test_ui_foundation :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	test_pointer_phases(t)
	test_pointer_cancellation(t)
	test_pointer_double_click(t)
	test_rounded_clip_points(t)
	test_clip_pipeline(t)
	test_nested_scroll_offsets(t)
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

	if !frame_begin(&owner) {
		testing.expect(t, false, "frame should begin")
		return
	}
	testing.expect(t, state.in_frame)
	testing.expect(t, state.delta_seconds == 0)
	testing.expect(t, CLAY.GetCurrentContext() == previous)
	testing.expect(t, frame_end(&owner))
	testing.expect(t, !state.in_frame)
	testing.expect(t, CLAY.GetCurrentContext() == previous)

	if !frame_begin(&owner) {
		testing.expect(t, false, "second frame should begin")
		return
	}

	state.layout.layout_failed = true
	testing.expect(t, !frame_end(&owner))
	testing.expect(t, !state.in_frame)

	quit: SDL.Event
	quit.type = .QUIT
	feed_event(&quit, &owner)
	testing.expect(t, !frame_begin(&owner))
	testing.expect(t, !state.in_frame)
	testing.expect(t, CLAY.GetCurrentContext() == previous)
}

@(test)
img_cache_is_per_context :: proc(t: ^testing.T) {
	stores: [2]Images
	first := images_acquire(&stores[0], "assets/test.png")
	second := images_acquire(&stores[1], "assets/test.png")
	testing.expect(t, first != second)
	testing.expect(t, images_acquire(&stores[0], "assets/test.png") == first)
	testing.expect(t, stores[0].count == 1 && stores[1].count == 1)
	first.width, first.height = 120, 160
	testing.expect(t, second.width == 0 && second.height == 0)
}

@(test)
img_cache_remembers_failed_loads :: proc(t: ^testing.T) {
	images: Images
	renderer := new(Renderer)
	defer mem.free(renderer)
	entry := images_acquire(&images, "assets/missing.png")
	entry.failed = true
	for _ in 0 ..< 3 {
		testing.expect(t, images_acquire(&images, "assets/missing.png") == entry)
		testing.expect(t, !image_upload(entry, renderer))
	}
	testing.expect(t, images.count == 1)
}

@(test)
img_device_outage_does_not_cache_or_resurrect :: proc(t: ^testing.T) {
	state := new(State)
	defer mem.free(state)
	owner := Context{internal = state}
	state.owner = &owner
	state.in_frame = true
	testing.expect(t, img("assets/test.png", &owner) == nil)
	testing.expect(t, state.images.count == 0)
	state.in_frame = false
	entry := images_acquire(&state.images, "assets/test.png")
	entry.width, entry.height = 120, 160
	destroy_image(entry, &owner)
	testing.expect(t, entry.path_length == 0)
	testing.expect(t, entry.width == 0 && entry.height == 0)
}

@(test)
input_uses_resolved_targets_without_clay :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	ui := test_ui_begin()
	defer test_ui_end(ui)
	test_input_layout(ui)
	events := [2]Input_Event{test_input_button(true, 10), test_input_button(false, 10)}
	ui.interaction.input.event_count = 2
	copy(ui.interaction.input.events[:], events[:])
	ui_resolve_pointer_targets(ui)
	CLAY.SetCurrentContext(nil)
	running := true
	input_route(&ui.interaction, &running)
	testing.expect(t, pointer_held(CLAY.ID("test_a"), 1, ui.owner))
	testing.expect(t, pointer_clicked(CLAY.ID("test_a"), 1, ui.owner))
	testing.expect(t, !pointer_clicked(CLAY.ID("test_b"), 1, ui.owner))
}

@(test)
paint_uses_explicit_clip_identity_without_layout :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	source := new(Paint_Source)
	defer mem.free(source)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(nil)
	defer CLAY.SetCurrentContext(previous)
	// Identical rectangles must not collapse two distinct clips into one identity.
	source.clip_count = 3
	source.clips[1] = {bounds = {0, 0, 100, 100}, axes = {true, true}}
	source.clips[2] = {
		bounds = {0, 0, 100, 100}, radii = {20, 20, 20, 20},
		parent = 1, axes = {true, true},
	}
	for index: u32 = 1; index <= 2; index += 1 {
		testing.expect(t, paint_source_scope(source, {
			kind = .Clip_Start, clip_index = index,
			command = {bounds = {0, 0, 100, 100}}, axes = {true, true},
		}))
	}
	testing.expect(t, paint_source_scope(source, {kind = .Overlay_Start, color = {255, 0, 0, 128}}))
	testing.expect(t, paint_source_add(source, {
		bounds = {0, 0, 30, 30}, data = Paint_Rect{fill = {255, 255, 255, 255}},
	}))
	testing.expect(t, paint_source_scope(source, {kind = .Overlay_End}))
	for _ in 0 ..< 2 { testing.expect(t, paint_source_scope(source, {kind = .Clip_End})) }
	testing.expect(t, paint_build(source, frame, {0, 0, 200, 200}))
	testing.expect(t, frame.count == 1 && frame.commands[0].rounded_clip == 2)
	testing.expect(t, frame.clips[2].parent == 1 && frame.clips[2].radii[0] == 20)
	testing.expect(t, frame.commands[0].overlay[0] > 0 && frame.commands[0].overlay[3] < 1)
}

@(test)
glyph_page_storage_is_lazy_and_owned_by_renderer :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	owner: Context
	testing.expect(t, init({headless = true}, &owner) == .None)
	defer deinit(&owner)
	renderer := &get_state(&owner).renderer
	for page in renderer.atlas.pages {
		testing.expect(t, page.pixels == nil && page.texture == nil)
	}
	testing.expect(t, renderer.atlas.transfer == nil)
	testing.expect(t, size_of(State) < 1024 * 1024, "no inline multi-megabyte glyph pages")
	testing.expect(t, atlas_page_ensure_pixels(renderer, 0))
	first := raw_data(renderer.atlas.pages[0].pixels)
	testing.expect(t, atlas_page_ensure_pixels(renderer, 0))
	testing.expect(t, first == raw_data(renderer.atlas.pages[0].pixels))
	for i in 1 ..< ATLAS_PAGE_CAPACITY {
		testing.expect(t, renderer.atlas.pages[i].pixels == nil)
	}
}

@(test)
text_measurement_and_paint_use_the_same_shaping :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	owner: Context
	testing.expect(t, init({headless = true}, &owner) == .None)
	defer deinit(&owner)
	state := get_state(&owner)
	font, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &owner)
	testing.expect(t, error == .None)
	if error != .None { return }
	for density in ([2]f32{1, 2}) {
		for value in ([3]string{"AV office", "café", "a b"}) {
			measured, ok := font_shape(&state.fonts, u16(font), 20, density, 1, value,
				context.allocator, false)
			testing.expect(t, ok)
			run, shaped := font_shape(&state.fonts, u16(font), 20, density, 1, value,
				context.allocator)
			testing.expect(t, shaped)
			testing.expect(t, run.width == measured.width && run.height == measured.height)
			if len(run.glyphs) > 0 {
				bitmap, rasterized := font_rasterize(&state.fonts, run.glyphs[0].key, context.allocator)
				testing.expect(t, rasterized && len(bitmap.pixels) > 0)
				delete(bitmap.pixels)
			}
			delete(run.glyphs)
		}
	}
	// Font changes publish a version; the layout integration owns cache invalidation.
	testing.expect(t, state.fonts.version != state.layout.layout_font_version)
	testing.expect(t, frame_begin(&owner))
	testing.expect(t, state.fonts.version == state.layout.layout_font_version)
	testing.expect(t, frame_end(&owner))
}

@(test)
input_events_live_until_the_end_of_the_frame :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	owner: Context
	testing.expect(t, init({headless = true}, &owner) == .None)
	defer deinit(&owner)
	state := get_state(&owner)
	event: SDL.Event
	event.type = .KEY_DOWN
	event.key.down = true
	event.key.scancode = .A
	feed_event(&event, &owner)
	testing.expect(t, frame_begin(&owner))
	testing.expect(t, state.interaction.input.event_count == 1)
	testing.expect(t, state.interaction.input.events[0].scancode == .A)
	testing.expect(t, frame_end(&owner))
	testing.expect(t, state.interaction.input.event_count == 0)
}

@(test)
pixel_upload_contract_handles_row_pitch :: proc(t: ^testing.T) {
	pixels := [12]u8{1, 2, 3, 4, 99, 99, 5, 6, 7, 8, 99, 99}
	output: [8]u8
	testing.expect(t, gpu_copy_pixel_rows({&pixels[0], 1, 2, 6}, &output[0]))
	testing.expect(t, output == [8]u8{1, 2, 3, 4, 5, 6, 7, 8})
}

test_simple_button_layout :: proc(ui: ^State, config: ButtonConfig) -> CLAY.Color {
	CLAY.BeginLayout()
	ui_begin_frame(ui)
	focus_begin_frame(&ui.interaction)
	{
		button(CLAY.ID("simple_button"), config, ui.owner)
	}
	commands := CLAY.EndLayout(0)
	ui_resolve_hits(ui)
	for i in 0 ..< int(commands.length) {
		command := CLAY.RenderCommandArray_Get(&commands, i32(i))
		if command.commandType == .Rectangle {
			assert(command.boundingBox.width == 80 && command.boundingBox.height == 60)
			assert(command.renderData.rectangle.cornerRadius.topLeft == 8)
			return command.renderData.rectangle.backgroundColor
		}
	}
	assert(false, "button must emit its configured box")
	return {}
}

@(test)
button_selects_only_normal_hover_and_pressed_colors :: proc(t: ^testing.T) {
	sync.mutex_lock(&layout_test_mutex)
	defer sync.mutex_unlock(&layout_test_mutex)
	ui := test_ui_begin()
	defer test_ui_end(ui)
	config := ButtonConfig{
		layout = {sizing = {width = CLAY.SizingFixed(80), height = CLAY.SizingFixed(60)}},
		cornerRadius = CLAY.CornerRadiusAll(8),
		backgroundColor = {20, 30, 40, 255},
		ButtonConfig = {50, 60, 70, 255},
		ButtonConfig = {80, 90, 100, 255},
	}
	testing.expect(t, test_simple_button_layout(ui, config) == config.backgroundColor)

	move := [1]Input_Event{{kind = .Pointer_Move, pos = {10, 10}}}
	test_input_frame(ui, move[:])
	ui.interaction.focus.hovered = {focus_candidate_under_pointer(ui, {10, 10}).id}
	testing.expect(t, test_simple_button_layout(ui, config) == config.color_hovered)

	down := [1]Input_Event{test_input_button(true, 10)}
	test_input_frame(ui, down[:])
	testing.expect(t, test_simple_button_layout(ui, config) == config.color_pressed)
	test_input_frame(ui, nil)
	testing.expect(t, test_simple_button_layout(ui, config) == config.color_pressed)

	up := [1]Input_Event{test_input_button(false, 10)}
	test_input_frame(ui, up[:])
	testing.expect(t, test_simple_button_layout(ui, config) == config.color_hovered)

	move[0].pos = {200, 100}
	test_input_frame(ui, move[:])
	ui.interaction.focus.hovered = {focus_candidate_under_pointer(ui, move[0].pos).id}
	testing.expect(t, test_simple_button_layout(ui, config) == config.backgroundColor)
	testing.expect(t, ui.layout.ui_box_depth == 0, "button scope must close its box")
}
