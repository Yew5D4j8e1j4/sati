package sati
// all tests go in here
import CLAY "../clay"
import "core:fmt"
import "core:mem"
import "core:math"
import "core:os"
import "core:sync"
import "core:testing"
import "core:time"
import SDL "vendor:sdl3"

// Clay's current context is process-global.
@(private)
test_clay_mutex: sync.Mutex

// Accessed only under test_clay_mutex.
@(private)
test_clock_ns: u64

@(private)
test_clay_elapsed_seconds: f32 // Same lock as test_clock_ns.

@(private)
test_ticks_ns :: proc "c" () -> u64 {
	return test_clock_ns
}

@(private)
test_clay_transition :: proc "c" (args: CLAY.TransitionCallbackArguments) -> bool {
	test_clay_elapsed_seconds = args.elapsedTime
	return false
}

@(private)
Test_Failing_Allocator :: struct {
	backing: mem.Allocator,
	fail_at, attempts, live: int,
}

@(private)
test_fail_allocation :: proc(
	data: rawptr, mode: mem.Allocator_Mode, size, alignment: int,
	old_memory: rawptr, old_size: int, loc := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	state := cast(^Test_Failing_Allocator)data
	allocating := mode == .Alloc || mode == .Alloc_Non_Zeroed
	if allocating {
		state.attempts += 1
		if state.attempts == state.fail_at {return nil, .Out_Of_Memory}
	}
	result, err := state.backing.procedure(
		state.backing.data, mode, size, alignment, old_memory, old_size, loc,
	)
	if err == nil {
		if allocating && result != nil {state.live += 1}
		if mode == .Free && old_memory != nil {state.live -= 1}
	}
	return result, err
}

when #config(SATI_GPU_TESTS, false) {
	@(test)
	async_images_upload_after_first_frame :: proc(t: ^testing.T) {
		test_async_images(t)
	}

	@(test)
	image_batch_uploads_shared_atlas_tiles_and_reuses_cells :: proc(t: ^testing.T) {
		test_image_atlas(t)
	}

	@(test)
	gpu_shared_paint_readback :: proc(t: ^testing.T) {
		test_gpu_paint_readback(t)
	}
}

test_element_center :: proc(state: ^State, element_id: u32) -> [2]f32 {
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetElementData({id = element_id})
	return {data.boundingBox.x + data.boundingBox.width / 2,
	        data.boundingBox.y + data.boundingBox.height / 2}
}

test_wait_for_image_decode :: proc(loader: ^Image_Loader, handle: Image_Handle) -> bool {
	if loader.thread == nil {return false}
	deadline := SDL.GetTicksNS() + u64(2 * time.Second)
	sync.mutex_lock(&loader.mutex)
	defer sync.mutex_unlock(&loader.mutex)
	for {
		for result in loader.results[:loader.result_count] {
			if result.handle == handle {return true}
		}
		now := SDL.GetTicksNS()
		if now >= deadline {return false}
		_ = sync.cond_wait_with_timeout(&loader.changed, &loader.mutex, time.Duration(deadline - now))
	}
}

@(test)
init_allocation_failures_release_partial_context_and_allow_retry :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui, current: Context
	if !testing.expect(t, init({headless = true}, &current) == .None) {return}
	defer deinit(&current)
	previous := get_state(&current).layout.clay
	restore := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(previous)
	defer CLAY.SetCurrentContext(restore)
	for fail_at in 1 ..= 3 {
		fault := Test_Failing_Allocator{backing = context.allocator, fail_at = fail_at}
		options := Options{headless = true, allocator = {test_fail_allocation, &fault}}
		err := init(options, &ui)
		if err == .None {deinit(&ui)}
		testing.expect(t, err == .Out_Of_Memory && fault.attempts == fail_at)
		testing.expect(t, ui.internal == nil && fault.live == 0 && CLAY.GetCurrentContext() == previous)

		fault.attempts, fault.fail_at = 0, 0
		if !testing.expect(t, init(options, &ui) == .None) {return}
		deinit(&ui)
		deinit(&ui)
		testing.expect(t, ui.internal == nil && fault.live == 0 && CLAY.GetCurrentContext() == previous)
	}
}

@(test)
frame_clock_caps_layout_delta_but_animation_keeps_elapsed_time :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	cases := [?]struct{tick_ms: u64, layout_ms: f32, anim_seconds: f64, progress: f32}{
		{1000,   0, 0,     0},     // First frame.
		{1099,  99, 0.099, 0.099}, // Below the cap.
		{1199, 100, 0.100, 0.199}, // At the cap.
		{1300, 100, 0.101, 0.300}, // Past the cap.
		{1550, 100, 0.250, 0.550}, // A long pause still advances animation.
		{1550,   0, 0,     0.550}, // Identical clock reading.
		{1500,   0, 0,     0.550}, // Clock moved backwards; no underflow.
		{1516,  16, 0.016, 0.566}, // Recover from the new reading.
	}
	for item in cases {
		test_clock_ns = item.tick_ms * 1_000_000
		if !testing.expect(t, frame_begin_with_clock(&ui, test_ticks_ns)) {return}
		testing.expect_value(t, state.dt_ms, item.layout_ms)
		testing.expect(t, abs(state.anims.dt - item.anim_seconds) < 1e-9)
		progress := animate(f32(1), tween(1, .Linear), from = f32(0), ui = &ui)
		testing.expect(t, abs(progress - item.progress) < 1e-5)
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
clay_transition_receives_capped_seconds_from_frame_end :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	previous := CLAY.GetCurrentContext()
	defer CLAY.SetCurrentContext(previous)
	element := id("clay.transition.seconds")
	cases := [?]struct{tick_ms: u64, elapsed: f32}{
		{1000, -1},   // Idle; no transition callback.
		{1160, 0},    // Color change starts at zero.
		{1175, 0.1}, // Previous 160 ms step capped to 0.1 s.
		{1175, 0.115},
		{1425, 0.115}, // Repeated tick did not advance the transition.
		{1440, 0.215}, // Previous 250 ms step also capped to 0.1 s.
	}
	for item, i in cases {
		test_clock_ns = item.tick_ms * 1_000_000
		test_clay_elapsed_seconds = -1
		if !testing.expect(t, frame_begin_with_clock(&ui, test_ticks_ns)) {return}
		CLAY.SetCurrentContext(state.layout.clay)
		CLAY.OpenElementWithId(element)
		_ = CLAY.ConfigureOpenElement({
			backgroundColor = i == 0 ? CLAY.Color{255, 0, 0, 255} : CLAY.Color{0, 0, 255, 255},
			transition = {handler = test_clay_transition, duration = 1, properties = {.BackgroundColor}},
		})
		CLAY.CloseElement()
		CLAY.SetCurrentContext(previous)
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect(t, abs(test_clay_elapsed_seconds - item.elapsed) < 1e-6)
	}
}

@(test)
input_queue_keeps_fifo_prefix_at_capacity_and_accepts_next_frame :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	input := &get_state(&ui).interaction.input
	move: SDL.Event
	move.motion = {type = .MOUSE_MOTION}
	for i in 0 ..< INPUT_EVENT_COUNT_MAX + 1 {
		move.motion.x = f32(i)
		feed_event(&move, &ui)
		testing.expect_value(t, input.event_count, u32(min(i + 1, INPUT_EVENT_COUNT_MAX)))
	}
	if !testing.expect(t, frame_begin(&ui)) {return}
	for event, i in input.events[:input.event_count] {
		testing.expect(t, event.kind == .Pointer_Move && event.position.x == f32(i))
	}
	if !testing.expect(t, frame_end(&ui)) {return}
	testing.expect_value(t, input.event_count, u32(0))

	move.motion.x = -1
	feed_event(&move, &ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	testing.expect(t, input.event_count == 1 && input.events[0].position.x == -1)
	if !testing.expect(t, frame_end(&ui)) {return}

	quit: SDL.Event
	for kind in ([2]SDL.EventType{.QUIT, .WINDOW_CLOSE_REQUESTED}) {
		for _ in 0 ..< INPUT_EVENT_COUNT_MAX {feed_event(&move, &ui)}
		quit.type = kind
		feed_event(&quit, &ui)
		testing.expect(t, !frame_begin(&ui))
		testing.expect(t, !get_state(&ui).in_frame && input.event_count == 0 && !input.quit_requested)
	}
	if !testing.expect(t, frame_begin(&ui)) {return}
	testing.expect(t, frame_end(&ui))
}

@(test)
input_overflow_releases_or_cancels_captures_without_false_clicks :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	Scenario :: enum { Release, Evicted_Travel, Dropped_Travel, Focus_Loss, No_Motion }
	for scenario in Scenario {
		ui: Context
		if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
		defer deinit(&ui)
		state := get_state(&ui)
		target := id("overflow.release")
		style := Button_Config{width = 60, height = 40, activate_on = .Release}
		mouse, key, move: SDL.Event
		mouse.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, x = 20, y = 20, clicks = 1}
		key.key = {type = .KEY_DOWN, scancode = .SPACE}
		move.motion = {type = .MOUSE_MOTION, x = 20, y = 20}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{button(style, target, &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}

		feed_event(&mouse, &ui)
		feed_event(&key, &ui)
		if !testing.expect(t, frame_begin(&ui)) {return}
		{button(style, target, &ui)}
		testing.expect(t, pointer_captured(target, &ui))
		testing.expect(t, keyboard_activation_held(&state.interaction.focus, {target.id}))
		if !testing.expect(t, frame_end(&ui)) {return}

		for i in 0 ..< INPUT_EVENT_COUNT_MAX {
			if scenario == .No_Motion {
				key.key = {type = .KEY_DOWN, scancode = .RIGHT}
				feed_event(&key, &ui)
			} else {
				if scenario == .Evicted_Travel && i == INPUT_EVENT_COUNT_MAX - 1 {move.motion.x = 200}
				feed_event(&move, &ui)
			}
		}
		if scenario == .Dropped_Travel {
			move.motion.x = 200
			feed_event(&move, &ui)
		}
		if scenario == .Focus_Loss {
			lost: SDL.Event
			lost.type = .WINDOW_FOCUS_LOST
			feed_event(&lost, &ui)
		} else {
			mouse.type = .MOUSE_BUTTON_UP
			key.key = {type = .KEY_UP, scancode = .SPACE}
			feed_event(&mouse, &ui)
			feed_event(&key, &ui)
		}
		if scenario == .No_Motion {
			mouse.type = .MOUSE_BUTTON_DOWN
			feed_event(&mouse, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{button(style, target, &ui)}
		testing.expect(t, state.interaction.pointer_gesture.owner.id == 0)
		testing.expect(t, !state.interaction.input.pointer.down)
		testing.expect(t, !keyboard_activation_held(&state.interaction.focus, {target.id}))
		expect_click := scenario == .Release
		expect_key_release := scenario != .Focus_Loss && scenario != .No_Motion
		testing.expect(t, pointer_clicked(target, ui = &ui) == expect_click)
		testing.expect_value(t, state.interaction.focus.activation_count, u32(expect_click) + u32(expect_key_release))
		if !testing.expect(t, frame_end(&ui)) {return}

		mouse.type = .MOUSE_BUTTON_DOWN
		feed_event(&mouse, &ui)
		mouse.type = .MOUSE_BUTTON_UP
		feed_event(&mouse, &ui)
		if !testing.expect(t, frame_begin(&ui)) {return}
		{button(style, target, &ui)}
		testing.expect(t, pointer_clicked(target, ui = &ui) && activated(target, &ui))
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
input_overflow_delivers_touch_cancel :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {100, 100}}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	target := id("overflow.touch")
	style := Button_Config{width = 60, height = 40, activate_on = .Release}
	finger: SDL.Event
	finger.tfinger = {type = .FINGER_DOWN, touchID = 1, fingerID = 1, x = 0.2, y = 0.2}
	if !testing.expect(t, frame_begin(&ui)) {return}
	{button(style, target, &ui)}
	if !testing.expect(t, frame_end(&ui)) {return}
	feed_event(&finger, &ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	{button(style, target, &ui)}
	testing.expect(t, pointer_captured(target, &ui))
	if !testing.expect(t, frame_end(&ui)) {return}

	finger.type = .FINGER_MOTION
	for _ in 0 ..< INPUT_EVENT_COUNT_MAX {feed_event(&finger, &ui)}
	finger.type = .FINGER_CANCELED
	feed_event(&finger, &ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	{button(style, target, &ui)}
	testing.expect(t, !state.interaction.input.touch_active)
	testing.expect(t, state.interaction.pointer_gesture.owner.id == 0 && !activated(target, &ui))
	testing.expect(t, frame_end(&ui))
}

@(test)
grid_places_spans_inline_and_preserves_hit_geometry :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 240}}, &ui) == .None) {return}
	defer deinit(&ui)
	columns := [2]f32{40, 70}
	rows := [3]f32{20, 30, 10}
	click: SDL.Event
	for step in 0 ..< 2 {
		if step == 1 {
			click.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, x = 60, y = 15, clicks = 1}
			feed_event(&click, &ui)
			click.type = .MOUSE_BUTTON_UP
			feed_event(&click, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, "grid.parent", &ui)
			{
				scope: Grid_Scope
				opened := grid(&scope, {columns = columns[:], rows = rows[:], column_gap = 6, row_gap = 4},
					"grid.root", &ui)
				if testing.expect(t, opened) {
					{grid_cell(&scope, 2, 0, {column_span = 2}, "grid.footer")}
					{
						grid_cell(&scope, 0, 1, {row_span = 2}, "grid.right")
						picked := button("Pick", {width = 60, height = 30}, "grid.pick", &ui)
						testing.expect(t, picked == (step == 1))
					}
					{grid_cell(&scope, 0, 0, id = "grid.left")}
				}
			}
			{box({width = 10, height = 6}, "grid.after", &ui)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		for item in ([4]struct{name: string, expected: Bounds}{
			{"grid.left", {0, 0, 40, 20}}, {"grid.right", {46, 0, 70, 54}},
			{"grid.footer", {0, 58, 116, 10}}, {"grid.after", {0, 68, 10, 6}},
		}) {
			bounds, found := bounds_get(item.name, &ui)
			testing.expect(t, found)
			testing.expect_value(t, bounds, item.expected)
		}
	}
}

@(test)
tilepane_wraps_at_exact_width_and_reflows_without_changing_ids :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	root := id("tiles.wrap")
	for width in ([2]f32{102, 101}) {
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Tilepane_Scope
			tilepane(&scope, {width = width, tile_width = 48, tile_height = 20, gap = 6}, root, &ui)
			for _ in 0 ..< 3 {
				tile(&scope)
				label("Tile", ui = &ui)
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		for index in 0 ..< 3 {
			element := id_child(root, "tile", u32(index), &ui)
			bounds, found := bounds_get(element, &ui)
			testing.expect(t, found)
			columns := width == 102 ? 2 : 1
			testing.expect_value(t, bounds, Bounds{f32(index % columns) * 54, f32(index / columns) * 26, 48, 20})
		}
	}
}

@(test)
inline_vlist_submits_only_nearby_rows_and_reveals_keyboard_selection :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	const_count :: 100_000
	selected := 0
	for step in 0 ..< 2 {
		if step == 1 {
			key: SDL.Event
			key.key = {type = .KEY_DOWN, scancode = .END}
			feed_event(&key, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: List_Scope
			result := vlist(&scope, const_count, &selected, {width = 200, height = 96, row_height = 24},
				"inline.vlist", &ui)
			if step == 0 {focus_set("inline.vlist", ui = &ui)}
			else {testing.expect(t, result.changed && selected == const_count - 1 && result.last == const_count)}
			testing.expect(t, result.last - result.first <= 6)
			submitted := 0
			for index in result.first ..< result.last {
				list_row(&scope, index)
				label(fmt.tprintf("%d", index), ui = &ui)
				submitted += 1
			}
			testing.expect(t, submitted > 0 && submitted == result.last - result.first)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
inline_table_uses_sort_state_and_source_order_without_cell_callbacks :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	columns := [3]Table_Column{{title = "Sort", sortable = true, width = 60},
		{title = "Hidden", width = 0}, {title = "Data", width = 80}}
	order := make([]int, 100_000)
	defer delete(order)
	for &source, row in order {source = len(order) - 1 - row}
	root := id("inline.table")
	selected, sort_column := order[0], -1
	descending := false
	for step in 0 ..< 2 {
		columns[1].width = f32(step * 40)
		if step == 1 {
			click: SDL.Event
			click.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, x = 20, y = 16, clicks = 1}
			feed_event(&click, &ui)
			click.type = .MOUSE_BUTTON_UP
			feed_event(&click, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Table_Scope
			result := table(&scope, len(order), &selected, &sort_column, &descending,
				{width = 200, height = 120, columns = columns[:], order = order}, root, &ui)
			testing.expect(t, result.sorted == (step == 1))
			testing.expect_value(t, sort_column, step - 1)
			testing.expect(t, result.last - result.first <= 5)
			for row in result.first ..< result.last {
				table_row(&scope, row)
				testing.expect_value(t, table_row_index(&scope, row), order[row])
				for _, column in columns {
					shown := table_column(&scope)
					testing.expect(t, shown == (column != 1 || step == 1))
					if shown {label("Data", ui = &ui)}
				}
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		first_row := id_child(root, "row", u32(order[0]), &ui)
		cell, found := bounds_get(id_child(first_row, "cell", 2, &ui), &ui)
		testing.expect(t, found && cell.x == 60 + f32(step * 40) && cell.width == 80)
	}
}

@(test)
split_panes_enforce_minima_and_support_keyboard_resizing :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	ratio: f32 = 0.5
	drawn := 0
	root := id("split.test")
	divider := id_child(root, "divider", ui = &ui)
	for step in 0 ..< 4 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? SDL.Scancode.HOME : SDL.Scancode.END}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Split_Scope
			split_pane(&scope, &ratio, {width = step == 3 ? 40 : 200, height = 100, disabled = step == 3},
				root, &ui)
			for title in ([2]string{"First", "Second"}) {
				split_section(&scope)
				label(title, ui = &ui)
				drawn += 1
			}
		}
		if step == 0 {focus_set(divider, ui = &ui)}
		expected := step == 1 ? 1 - f32(32) / 192 : step == 2 ? f32(32) / 192 : 0.5
		testing.expect(t, abs(ratio - expected) < 0.001 && drawn == (step + 1) * 2)
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
tree_navigation_expands_collapses_and_uses_one_tab_stop :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	keys := [8]SDL.Scancode{.DOWN, .DOWN, .RIGHT, .RIGHT, .LEFT, .LEFT, .END, .HOME}
	expected := [9]int{0, 1, 2, 2, 3, 2, 2, 4, 0}
	visible := [9]int{4, 4, 4, 5, 5, 5, 4, 4, 4}
	nodes := [6]Tree_Node{
		{"A", -1, false}, {"A1", 0, false}, {"A2", 0, false},
		{"A2a", 2, false}, {"B", -1, false}, {"B1", 4, false},
	}
	expanded := [6]bool{true, false, false, false, false, false}
	selected := 0
	root := id("tree.test")
	for step in 0 ..< 9 {
		if step > 0 {
			input_push(&get_state(&ui).interaction, {
				kind = .Key_Down, scancode = keys[step - 1], target = {root.id},
			})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Tree_Scope
			result := tree(&scope, nodes[:], &selected, expanded[:], {width = 240, height = 160}, root, &ui)
			testing.expect(t, selected == expected[step], fmt.tprintf("step %d selected=%d", step, selected))
			testing.expect_value(t, result.visible, visible[step])
			for row in result.first ..< result.last {
				tree_row(&scope, row)
				label(nodes[tree_node_index(&scope, row)].label, ui = &ui)
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
	testing.expect(t, expanded[2] == false)
	focus := &get_state(&ui).interaction.focus
	stops := 0
	for candidate in focus.candidates[:focus.candidate_count] {
		if !candidate.pointer_only && !candidate.disabled {stops += 1}
	}
	testing.expect(t, stops == 1)
}

@(test)
font_fallback_uses_matching_size_in_measurement_and_glyph_rasterization :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	primary, primary_error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	symbols, symbols_error := load_font({path = "assets/NotoSansSymbols2-UI-Subset.ttf"}, &ui)
	if !testing.expect(t, primary_error == .None && symbols_error == .None) {return}
	if !testing.expect(t, font_fallback_add(FONT_DEFAULT, symbols, &ui)) {return}
	fonts := &get_state(&ui).fonts
	for size in ([2]u16{14, 28}) {
		run, ok := font_shape(fonts, u16(FONT_DEFAULT), size, 1, 0, "A✓Z", context.allocator)
		defer delete(run.glyphs)
		measurement, measured := font_shape(fonts, u16(primary), size, 1, 0, "A✓Z", context.allocator, positions = false)
		if !testing.expect(t, ok && measured && run.width == measurement.width && len(run.glyphs) == 3) {return}
		testing.expect(t, run.glyphs[0].key.font == primary && run.glyphs[2].key.font == primary)
		glyph := run.glyphs[1].key
		testing.expect(t, glyph.font == symbols && glyph.index != 0 && glyph.pixel_size == size)
		bitmap, rasterized := font_rasterize(fonts, glyph, context.allocator)
		defer delete(bitmap.pixels)
		testing.expect(t, rasterized && len(bitmap.pixels) > 0)
	}
	testing.expect(t, destroy_font(symbols, &ui) == .None)
	run, ok := font_shape(fonts, u16(primary), 20, 1, 0, "A✓Z", context.allocator)
	defer delete(run.glyphs)
	testing.expect(t, ok)
	for glyph in run.glyphs {testing.expect(t, glyph.key.font == primary)}
}

@(test)
tree_workspace_failure_rejects_frame_without_losing_selection :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	scratch_bytes :: 512
	if !testing.expect(t, init({headless = true, scratch_bytes = scratch_bytes}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	count :: scratch_bytes / size_of(Tree_Cache_Node) + 1
	nodes: [count]Tree_Node
	expanded, disabled: [count]bool
	for &node in nodes {node = {"Node", -1, false}}
	selected := count
	if !testing.expect(t, frame_begin(&ui)) {return}
	offset := state.scratch.offset
	result := tree(nodes[:], &selected, expanded[:], id = "tree.scratch", ui = &ui)
	testing.expect(t, result == Tree_Result{} && selected == count)
	testing.expect_value(t, state.scratch.offset, offset)
	testing.expect(t, !frame_end(&ui) && !state.in_frame)

	rows: [count]int
	entries: [count]Tree_Cache_Node
	cache := Tree_Cache{rows = rows[:], disabled_rows = disabled[:], entries = entries[:]}
	if !testing.expect(t, frame_begin(&ui)) {return}
	result = tree(nodes[:], &selected, expanded[:], {cache = &cache}, "tree.scratch", &ui)
	testing.expect(t, result.visible == count && selected == count - 1 && cache.valid)
	testing.expect(t, frame_end(&ui))
}

@(test)
tree_cache_reuses_model_and_rebuilds_on_expansion :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	nodes := [4]Tree_Node{{"Parent", -1, false}, {"Child", 0, false}, {"Leaf", 1, false}, {"Other", -1, false}}
	expanded, disabled: [4]bool
	rows: [4]int
	entries: [4]Tree_Cache_Node
	cache := Tree_Cache{rows = rows[:], disabled_rows = disabled[:], entries = entries[:]}
	root := id("tree.cached")
	selected := 0
	for step in 0 ..< 5 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .RIGHT}
			feed_event(&event, &ui)
		}
		// In-place external changes require explicit invalidation.
		if step == 2 {expanded[1] = true}
		if step == 3 {cache.valid = false}
		if step == 4 {nodes[0].label = "Renamed"}
		if !testing.expect(t, frame_begin(&ui)) {return}
		result := tree(nodes[:], &selected, expanded[:], {cache = &cache}, root, &ui)
		if step == 0 {focus_set(root, ui = &ui)}
		want := [5]int{2, 3, 3, 4, 4}
		testing.expect(t, cache.valid && result.visible == want[step])
		testing.expect(t, expanded[0] == (step > 0))
		if step >= 3 {testing.expect(t, rows[2] == 2 && entries[2].row == 2 && entries[2].depth == 2)}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
multi_select_shortcuts_toggle_select_all_and_keep_input_order :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"A", "Disabled", "C", "D"}
	disabled := [4]bool{false, true, false, false}
	flags: [4]bool
	multi := Multi_Selection{items = flags[:]}
	selected := 0
	root := id("keyboard.multi")
	for step in 0 ..< 4 {
		if step == 1 {
			for key in ([3]SDL.Scancode{.SPACE, .DOWN, .SPACE}) {
				event: SDL.Event
				event.key = {type = .KEY_DOWN, scancode = key, mod = SDL.KMOD_CTRL}
				feed_event(&event, &ui)
			}
		}
		if step == 2 || step == 3 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? .A : .SPACE, mod = SDL.KMOD_GUI, repeat = step == 3}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		result := list(labels[:], &selected, {multi = &multi, disabled_items = disabled[:]}, root, &ui)
		if step == 0 {focus_set(root, ui = &ui)}
		testing.expect(t, !result.activated && result.changed == (step == 1 || step == 2))
		testing.expect(t, selected == (step == 0 ? 0 : 2))
		testing.expect(t, flags == [4]bool{step > 0, false, step > 0, step >= 2})
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
gamepad_routes_focus_navigation_and_activation :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, gamepad_navigation = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [2]string{"One", "Two"}
	selected := 0
	keys := [6]SDL.GamepadButton{.DPAD_DOWN, .DPAD_DOWN, .DPAD_DOWN, .SOUTH, .LEFT_SHOULDER, .SOUTH}
	for step in 0 ..< 7 {
		if step > 0 {
			event: SDL.Event
			event.gbutton = {type = .GAMEPAD_BUTTON_DOWN, button = u8(keys[step - 1])}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		clicked := button("First", id = "pad.button", ui = &ui)
		result := list(labels[:], &selected, id = "pad.list", ui = &ui)
		if step == 1 || step >= 5 {testing.expect(t, keyboard_focused("pad.button", &ui))}
		if step >= 2 && step <= 4 {testing.expect(t, keyboard_focused("pad.list", &ui))}
		testing.expect(t, selected == (step >= 3 ? 1 : 0) && result.activated == (step == 4))
		testing.expect(t, clicked == (step == 6))
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
touch_taps_cancel_and_pan_scrollpanes :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {240, 240}}, &ui) == .None) {return}
	defer deinit(&ui)
	root := id("touch.pane")
	viewport := id_child(root, "viewport", ui = &ui)
	center: [2]f32
	send_touch :: proc(ui: ^Context, kind: SDL.EventType, point: [2]f32) {
		event: SDL.Event
		event.tfinger = {type = kind, touchID = 1, fingerID = 2, x = point.x / 240, y = point.y / 240}
		feed_event(&event, ui)
	}
	for step in 0 ..< 6 {
		if step == 1 || step == 2 || step == 3 {send_touch(&ui, .FINGER_DOWN, center)}
		if step == 1 {
			// SDL can synthesize mouse input from touch; it must not double-activate.
			echo: SDL.Event
			echo.button = {type = .MOUSE_BUTTON_UP, which = SDL.TOUCH_MOUSEID, button = SDL.BUTTON_LEFT}
			feed_event(&echo, &ui)
			send_touch(&ui, .FINGER_UP, center)
		}
		if step == 2 {send_touch(&ui, .FINGER_CANCELED, center)}
		if step == 4 {send_touch(&ui, .FINGER_MOTION, center - [2]f32{0, 35})}
		if step == 5 {send_touch(&ui, .FINGER_UP, center - [2]f32{0, 45})}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 180, height = 120, bars = false}, root, &ui)
			clicked := button("Touch", {height = 100}, "touch.button", &ui)
			testing.expect(t, clicked == (step == 1))
			{box({width = 120, height = 240}, ui = &ui)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {center = test_element_center(get_state(&ui), id("touch.button").id)}
		if step < 4 {testing.expect(t, scroll_get(viewport, &ui).offset.y == 0)}
		if step >= 4 {testing.expect(t, abs(scroll_get(viewport, &ui).offset.y - (step == 4 ? 35 : 45)) < 0.1)}
	}
}

@(test)
tab_overflow_page_buttons_move_the_strip_without_selecting :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"One", "Two", "Three", "Four"}
	selected := 0
	root := id("tabs.pages")
	strip := id_child(root, "strip", ui = &ui)
	forward := id_child(root, "page-forward", ui = &ui)
	back := id_child(root, "page-back", ui = &ui)
	for step in 0 ..< 5 {
		if step == 2 || step == 3 {
			target := step == 2 ? forward : back
			point := test_element_center(get_state(&ui), target.id)
			for kind in ([2]SDL.EventType{.MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP}) {
				event: SDL.Event
				event.button = {type = kind, x = point.x, y = point.y, button = SDL.BUTTON_LEFT, clicks = 1}
				feed_event(&event, &ui)
			}
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({width = step == 4 ? 300 : 120, layout_direction = .TopToBottom}, ui = &ui)
			tabs(labels[:], &selected, {item_width = 60}, root, &ui)
		}
		testing.expect(t, selected == 0)
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect(t, scroll_get(strip, &ui).offset.x == (step == 2 ? 120 : 0))
		_, has_controls := bounds_get(forward, &ui)
		if step == 1 {testing.expect(t, has_controls)}
	}
}

@(test)
tree_virtualizes_expanded_rows_and_handles_zero_height :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 240}}, &ui) == .None) {return}
	defer deinit(&ui)
	nodes: [2000]Tree_Node
	nodes[0] = {"Parent", -1, false}
	for &node in nodes[1:] {node = {"Child", 0, false}}
	expanded: [2000]bool
	expanded[0] = true
	draw :: proc(_: int, data: rawptr, _: ^Context) {(cast(^int)data)^ += 1}
	root := id("large.tree")
	selected := 0
	for step in 0 ..< 3 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .END}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		drawn := 0
		result := tree(nodes[:], &selected, expanded[:], {
			height = 100, row_height = step == 2 ? 0 : 20, draw_row = draw, row_data = &drawn,
		}, root, &ui)
		if step == 0 {focus_set(root, ui = &ui)}
		if step < 2 {
			testing.expect(t, result.visible == len(nodes) && drawn == result.last - result.first && drawn <= 7)
		}
		if step == 1 {testing.expect(t, selected == len(nodes) - 1 && result.last == len(nodes))}
		if step == 2 {testing.expect(t, result.visible == 0 && drawn == 0)}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
data_widgets_select_ranges_in_display_order :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {500, 500}}, &ui) == .None) {return}
	defer deinit(&ui)
	nodes := [5]Tree_Node{{"Root", -1, false}, {"Hidden", 0, false}, {"A", -1, false},
		{"Disabled", -1, true}, {"B", -1, false}}
	expanded, node_flags: [5]bool
	row_flags: [4]bool
	nodes_multi := Multi_Selection{items = node_flags[:]}
	rows_multi := Multi_Selection{items = row_flags[:]}
	compare :: proc(a, b, _: int, _: rawptr) -> int {
		rank := [4]int{1, 3, 0, 2}
		return rank[a] - rank[b]
	}
	columns := [1]Table_Column{{title = "Sort", sortable = true}}
	selected_node, selected_row, column := 0, 2, 0
	descending := false
	for step in 0 ..< 3 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, mod = SDL.KMOD_SHIFT, scancode = step == 1 ? .END : .DOWN}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		tree_result := tree(nodes[:], &selected_node, expanded[:], {multi = &nodes_multi}, "multi.tree", &ui)
		table_result := table(4, &selected_row, &column, &descending, {
			columns = columns[:], compare = compare, multi = &rows_multi,
		}, "multi.table", &ui)
		if step == 0 {focus_set("multi.tree", ui = &ui)}
		if step == 1 {
			testing.expect(t, tree_result.changed && selected_node == 4 && node_flags == [5]bool{true, false, true, false, true})
			focus_set("multi.table", ui = &ui)
		}
		if step == 2 {testing.expect(t, table_result.changed && selected_row == 0 && row_flags == [4]bool{true, false, true, false})}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
list_multi_selection_supports_shift_navigation_and_ctrl_click :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"A", "Disabled", "C", "D"}
	disabled := [4]bool{false, true, false, false}
	flags: [4]bool
	multi := Multi_Selection{items = flags[:]}
	selected := 0
	root := id("multi.list")
	row := id_child(root, "row", 2, &ui)
	point: [2]f32
	for step in 0 ..< 4 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .END, mod = SDL.KMOD_SHIFT}
			feed_event(&event, &ui)
		}
		if step >= 2 {
			input_push(&get_state(&ui).interaction, {
				kind = step == 2 ? .Pointer_Down : .Pointer_Up, position = point,
				click_count = 1, modifiers = SDL.KMOD_CTRL,
			})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		result := vlist(labels[:], &selected, {multi = &multi, disabled_items = disabled[:]}, root, &ui)
		if step == 0 {focus_set(root, ui = &ui)}
		if step == 1 {testing.expect(t, result.changed && selected == 3 && flags == [4]bool{true, false, true, true})}
		if step == 3 {testing.expect(t, result.changed && selected == 2 && flags == [4]bool{true, false, false, true})}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 1 {point = test_element_center(get_state(&ui), row.id)}
	}
}

@(test)
table_workspace_failure_preserves_sort_selection_and_disabled_rows :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	scratch_bytes :: 512
	if !testing.expect(t, init({headless = true, scratch_bytes = scratch_bytes}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	columns := [1]Table_Column{{title = "Sort", sortable = true}}
	cmp :: proc(a, b, column: int, data: rawptr) -> int {return a - b}
	limit :: scratch_bytes / size_of(int)
	disabled: [limit + 1]bool
	order: [limit + 1]int
	for count in ([2]int{limit, limit + 1}) {
		// At the limit the index array fits but the disabled-row remap does not.
		// One row past the limit the index array itself cannot fit.
		disabled[count - 1] = true
		selected, sort_column, descending := count, 2, true
		config := Table_Config{columns = columns[:], compare = cmp, disabled_items = disabled[:count]}
		if !testing.expect(t, frame_begin(&ui)) {return}
		offset := state.scratch.offset
		result := table(count, &selected, &sort_column, &descending, config, "table.scratch", &ui)
		testing.expect(t, result == Table_Result{} && selected == count && sort_column == 2 && descending)
		testing.expect_value(t, state.scratch.offset, offset)
		testing.expect(t, !frame_end(&ui) && !state.in_frame)

		cache := Table_Sort_Cache{order = order[:]}
		config.sort_cache = &cache
		if !testing.expect(t, frame_begin(&ui)) {return}
		_ = table(count, &selected, &sort_column, &descending, config, "table.scratch", &ui)
		testing.expect(t, cache.valid && sort_column == 0 && descending)
		testing.expect(t, selected >= 0 && selected < count && !disabled[selected])
		testing.expect(t, frame_end(&ui))
		disabled[count - 1] = false
	}
}

@(test)
tables_sort_virtualize_and_keep_selection_synchronous :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	values := [12]int{5, 3, 9, 1, 7, 2, 8, 4, 6, 0, 11, 10}
	Rows :: struct {values: []int, drawn: [12]int, count, comparisons: int}
	rows := Rows{values = values[:]}
	columns := [3]Table_Column{{title = "Value", sortable = true}, {title = "Name", width = 0}, {title = "Info"}}
	compare := proc(a, b: int, _: int, data: rawptr) -> int {
		rows := cast(^Rows)data
		rows.comparisons += 1
		return rows.values[a] - rows.values[b]
	}
	cell := proc(row, col: int, data: rawptr, ui: ^Context) {
		if col != 0 {return}
		rows := cast(^Rows)data
		rows.drawn[rows.count] = rows.values[row]
		rows.count += 1
		label(fmt.tprintf("%d", rows.values[row]), ui = ui)
	}
	selected, sort_column := 0, -1
	descending := false
	storage: [12]int
	cache := Table_Sort_Cache{order = storage[:]}
	root := id("table.test")
	column0 := id_child(root, "column", 0, &ui)
	for step in 0 ..< 6 {
		if step == 5 {
			values[0], values[10] = values[10], values[0]
			cache.valid = false
		}
		if step > 0 && step < 5 {
			code := step == 1 || step == 4 ? SDL.Scancode.DOWN : SDL.Scancode.RETURN
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = code}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		rows.count, rows.comparisons = 0, 0
		result := table(len(values), &selected, &sort_column, &descending, {
			width = 400, height = 160, columns = columns[:], compare = compare,
			data = &rows, draw_cell = cell, sort_cache = &cache,
		}, root, &ui)
		testing.expect(t, result.sorted == (step == 2 || step == 3))
		testing.expect(t, sort_column == (step >= 2 ? 0 : -1))
		testing.expect(t, descending == (step >= 3))
		testing.expect(t, result.last - result.first <= 10)
		testing.expect(t, (rows.comparisons > 0) == (step == 2 || step == 3 || step == 5))
		testing.expect(t, rows.count == result.last - result.first && rows.count > 0)
		if step >= 2 {
			for v, i in rows.drawn[:rows.count] {
				pos := result.first + i
				testing.expect(t, v == (descending ? len(values) - 1 - pos : pos))
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		_, found := bounds_get(id_child(root, "column", 1, &ui), &ui)
		testing.expect(t, !found)
		if step == 0 || step == 3 {focus_set(root, ui = &ui)}
		if step == 1 || step == 2 {focus_set(column0, ui = &ui)}
	}
}

@(test)
data_widgets_allow_scrolling_away_from_selection :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	nodes: [32]Tree_Node
	for &node in nodes {node = {"Row", -1, false}}
	expanded: [32]bool
	columns := [?]Table_Column{{title = "Row"}}
	selected_node, selected_row, sort := 0, 0, -1
	descending := false
	viewports := [?]CLAY.ElementId{
		id_child(id_child("tree", "scroll", ui = &ui), "viewport", ui = &ui),
		id_child(id_child("table", "scroll", ui = &ui), "viewport", ui = &ui),
	}
	for frame in 0 ..< 3 {
		if !testing.expect(t, frame_begin(&ui)) {return}
		tree(nodes[:], &selected_node, expanded[:], {width = 200, height = 150}, "tree", &ui)
		table(len(nodes), &selected_row, &sort, &descending, {width = 200, height = 150,
			columns = columns[:]}, "table", &ui)
		if !testing.expect(t, frame_end(&ui)) {return}
		for viewport in viewports {
			if frame == 0 {scroll_set({0, 200}, viewport, &ui)}
			else {testing.expect(t, scroll_get(viewport, &ui).offset.y == 200)}
		}
	}
}

@(test)
selection_widgets_skip_disabled_items :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)

	labels := [5]string{"zero", "one", "two", "three", "four"}
	disabled_items := [5]bool{false, true, true, false, false}
	list_selected := 0
	list_root := id("disabled.list")

	nodes := [5]Tree_Node{
		{"A", -1, false}, {"B", 0, true}, {"C", 0, false},
		{"D", -1, false}, {"E", 3, false},
	}
	tree_expanded := [5]bool{true, false, false, false, false}
	tree_selected := 0
	tree_root := id("disabled.tree")

	values := [5]int{0, 1, 2, 3, 4}
	columns := [1]Table_Column{{title = "Value"}}
	table_selected := 0
	table_sort, table_descending := -1, false
	table_root := id("disabled.table")

	targets := [3]u32{list_root.id, tree_root.id, table_root.id}
	for step in 0 ..< 2 {
		if step == 0 {
			for target in targets {
				input_push(&get_state(&ui).interaction, {
					kind = .Key_Down, scancode = .DOWN, target = {target},
				})
			}
		} else {
			list_selected = 2
			tree_selected = 1
			table_selected = 2
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		_ = list(labels[:], &list_selected, {
			width = 200, height = 120, disabled_items = disabled_items[:],
		}, list_root, &ui)
		_ = tree(nodes[:], &tree_selected, tree_expanded[:], {
			width = 200, height = 120,
		}, tree_root, &ui)
		_ = table(len(values), &table_selected, &table_sort, &table_descending, {
			width = 200, height = 120, columns = columns[:], disabled_items = disabled_items[:],
		}, table_root, &ui)
		testing.expect(t, list_selected == 3, fmt.tprintf("list step %d: %d", step, list_selected))
		testing.expect(t, tree_selected == 2, fmt.tprintf("tree step %d: %d", step, tree_selected))
		testing.expect(t, table_selected == 3, fmt.tprintf("table step %d: %d", step, table_selected))
		if !testing.expect(t, frame_end(&ui)) {return}
	}

	interaction := &get_state(&ui).interaction
	for row in 0 ..< len(disabled_items) {
		index := focus_index_of(interaction, {id_child(list_root, "row", u32(row), &ui).id})
		if testing.expect(t, index >= 0) {
			testing.expect(t, interaction.focus.candidates[index].disabled == disabled_items[row])
		}
	}
}

@(test)
image_and_icon_widgets_preserve_aspect_and_do_not_take_focus :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	handle := images_acquire(&state.images, "widget-image", false)
	entry := image_entry(&state.images, handle)
	entry.width, entry.height, entry.status = 200, 100, .Ready
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({child_gap = 8}, ui = &ui)
		image(handle, {width = 120, height = 120}, "contain", &ui)
		image(handle, {width = 120, height = 120, fit = .Cover}, "cover", &ui)
		image(handle, {width = 120, height = 120, fit = .Stretch}, "stretch", &ui)
		icon(handle, id = "icon", ui = &ui)
		spacer(0, 0, &ui)
		separator(ui = &ui)
	}
	testing.expect(t, state.interaction.focus.candidate_count == 0)
	if !testing.expect(t, frame_end(&ui)) {return}
	tests := [3]struct {id: string, width, height: f32}{
		{"contain", 120, 120}, {"cover", 120, 120}, {"stretch", 120, 120},
	}
	for test in tests {
		bounds, found := bounds_get(test.id, &ui)
		testing.expect(t, found && bounds.width == test.width && bounds.height == test.height,
			fmt.tprintf("%s: %v found=%v", test.id, bounds, found))
	}
	icon_box, _ := bounds_get("icon", &ui)
	testing.expect(t, icon_box.width == WIDGETS_DEFAULT.icon_size && icon_box.height == WIDGETS_DEFAULT.icon_size)
}
@(test)
nested_scrollpanes_route_wheel_to_the_inner_viewport :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	outer, inner := id("wheel.outer"), id("wheel.inner")
	inner_view := id_child(inner, "viewport", ui = &ui)
	position: [2]f32
	for step in 0 ..< 2 {
		if step == 1 {
			move, wheel: SDL.Event
			move.motion = {type = .MOUSE_MOTION, x = position.x, y = position.y}
			wheel.wheel = {type = .MOUSE_WHEEL, y = -1, mouse_x = position.x, mouse_y = position.y}
			feed_event(&move, &ui)
			feed_event(&wheel, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 280, height = 180, bars = false}, outer, &ui)
			{
				scrollpane({width = 200, height = 80, bars = false}, inner, &ui)
				for _ in 0 ..< 20 {
					{box({width = 100, height = 24}, ui = &ui)}
				}
			}
			{box({width = 100, height = 300}, ui = &ui)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			bounds, _ := bounds_get(inner_view, &ui)
			position = {bounds.x + 20, bounds.y + 20}
		}
	}
	testing.expect(t, scroll_get(inner_view, &ui).offset.y > 0)
	testing.expect(t, scroll_get(id_child(outer, "viewport", ui = &ui), &ui).offset.y == 0)
}

@(private)
test_wheel :: proc(ui: ^Context, position, delta: [2]f32, timestamp: u64) {
	event: SDL.Event
	event.wheel = {
		type = .MOUSE_WHEEL, timestamp = timestamp, x = delta.x, y = delta.y,
		mouse_x = position.x, mouse_y = position.y,
	}
	feed_event(&event, ui)
}

@(test)
wheel_skips_progress_and_routes_horizontal_and_vertical_independently :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	outer := id_child("wheel.axis.outer", "viewport", ui = &ui)
	strip := id_child("wheel.axis.strip", "viewport", ui = &ui)
	value: f32 = 0.5
	for step in 0 ..< 3 {
		switch step {
		case 1:
			bounds, _ := bounds_get(strip, &ui)
			test_wheel(&ui, {bounds.x + 10, bounds.y + 10}, {2, -1}, 1_000_000_000)
			// A mouse move later in the same frame must not change the wheel's target.
			move: SDL.Event
			move.motion = {type = .MOUSE_MOTION, x = 390, y = 290}
			feed_event(&move, &ui)
		case 2:
			bounds, _ := bounds_get("wheel.axis.progress", &ui)
			test_wheel(&ui, {bounds.x + 10, bounds.y + 5}, {0, -1}, 1_000_000_000 + WHEEL_IDLE_NS)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 300, height = 180, bars = false}, "wheel.axis.outer", &ui)
			slider(&value, {width = 200}, "wheel.axis.slider", &ui)
			progress(value, {width = 200, height = 18}, "wheel.axis.progress", &ui)
			{
				scrollpane({width = 200, height = 60, horizontal = true, vertical = false, bars = false},
					"wheel.axis.strip", &ui)
				box({width = 360, height = 130}, ui = &ui)
			}
			{box({width = 180, height = 300}, ui = &ui)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect_value(t, scroll_get(outer, &ui).offset, [2]f32{0, f32(step * 10)})
		testing.expect_value(t, scroll_get(strip, &ui).offset, [2]f32{step == 0 ? 0 : 20, 0})
	}
}

@(test)
wheel_latch_survives_crossing_nested_and_floating_panes_until_pause :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	outer := id_child("wheel.latch.outer", "viewport", ui = &ui)
	child := id_child("wheel.latch.child", "viewport", ui = &ui)
	floating := id_child("wheel.latch.floating", "viewport", ui = &ui)
	Flag :: enum { Lose_Focus, Hide_Floating }
	cases := [?]struct {
		target: ID,
		elapsed: u64,
		ticks, outer_y, child_y, floating_y: f32,
		flags: bit_set[Flag],
	}{
		{{},        0,                  0,    0,  0,   0, {}},
		{outer,     1_000_000_000,      -1,   10,  0,   0, {}},
		{child,     WHEEL_IDLE_NS - 1,  -1,   20,  0,   0, {}},
		{floating,  WHEEL_IDLE_NS - 1,  -1,   30,  0,   0, {}},
		{floating,  WHEEL_IDLE_NS,      -1,   30,  0,  10, {}},
		{child,     WHEEL_IDLE_NS - 1,  -100, 30,  0, 140, {}},
		{child,     WHEEL_IDLE_NS - 1,  -1,   30,  0, 140, {}},
		{child,     WHEEL_IDLE_NS,      -1,   30, 10, 140, {}},
		{floating,  1,                  1,   30, 10, 130, {.Lose_Focus}},
		{{},        0,                  0,   30, 10,   0, {.Hide_Floating}},
		{child,     1,                 -1,   30, 10,   0, {.Hide_Floating}},
		{child,     WHEEL_IDLE_NS,      -1,   30, 20,   0, {.Hide_Floating}},
		{child,     1,                -100,  30, 160,  0, {.Hide_Floating}},
		{child,     WHEEL_IDLE_NS,      -1,   40, 160,  0, {.Hide_Floating}},
	}
	timestamp: u64
	for item in cases {
		if .Lose_Focus in item.flags {
			event: SDL.Event
			event.type = .WINDOW_FOCUS_LOST
			feed_event(&event, &ui)
		}
		if item.target != nil {
			timestamp += item.elapsed
			bounds, found := bounds_get(item.target, &ui)
			if !testing.expect(t, found) {return}
			test_wheel(&ui, {bounds.x + 10, bounds.y + 10}, {0, item.ticks}, timestamp)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 320, height = 190, bars = false}, "wheel.latch.outer", &ui)
			{box({width = 100, height = 60}, ui = &ui)}
			{
				scrollpane({width = 160, height = 60, bars = false}, "wheel.latch.child", &ui)
				box({width = 120, height = 220}, ui = &ui)
			}
			{box({width = 100, height = 400}, ui = &ui)}
		}
		if .Hide_Floating not_in item.flags {
			scrollpane({width = 90, height = 80, bars = false,
				floating = {attachTo = .Root, offset = {210, 32}, zIndex = 1}},
				"wheel.latch.floating", &ui)
			box({width = 80, height = 220}, ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect_value(t, scroll_get(outer, &ui).offset.y, item.outer_y)
		testing.expect_value(t, scroll_get(child, &ui).offset.y, item.child_y)
		if .Hide_Floating not_in item.flags {
			testing.expect_value(t, scroll_get(floating, &ui).offset.y, item.floating_y)
		}
	}
}

@(test)
wheel_gesture_direction_matches_both_axes :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	area := id("wheel.direction")
	viewport := id_child(area, "viewport", ui = &ui)
	// Scrolling toward the user goes down; scrolling right goes right.
	deltas := [4][2]f32{{2, -1}, {2, -1}, {-1, 1}, {-1, 1}}
	expected := [4][2]f32{{20, 10}, {40, 20}, {30, 10}, {20, 0}}
	position: [2]f32
	for delta, step in deltas {
		if step == 0 {
			if !testing.expect(t, frame_begin(&ui)) {return}
			{
				scrollpane({width = 100, height = 100, horizontal = true, bars = false}, area, &ui)
				box({width = 400, height = 400}, ui = &ui)
			}
			if !testing.expect(t, frame_end(&ui)) {return}
			bounds, _ := bounds_get(viewport, &ui)
			position = {bounds.x + 20, bounds.y + 20}
		}
		test_wheel(&ui, position, delta, u64(step + 1) * 1_000_000_000)
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 100, height = 100, horizontal = true, bars = false}, area, &ui)
			box({width = 400, height = 400}, ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect_value(t, scroll_get(viewport, &ui).offset, expected[step])
	}
}

@(test)
scrollpane_hidden_bars_keep_both_wheel_axes :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	area := id("hidden.bars")
	viewport := id_child(area, "viewport", ui = &ui)
	position: [2]f32
	for step in 0 ..< 2 {
		if step == 1 {
			move, wheel: SDL.Event
			move.motion = {type = .MOUSE_MOTION, x = position.x, y = position.y}
			wheel.wheel = {type = .MOUSE_WHEEL, x = 2, y = -2, mouse_x = position.x, mouse_y = position.y}
			feed_event(&move, &ui)
			feed_event(&wheel, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 200, height = 100, horizontal = true, bars = false}, area, &ui)
			box({width = 400, height = 300}, ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			bounds, _ := bounds_get(viewport, &ui)
			position = {bounds.x + 20, bounds.y + 20}
		}
	}
	info := scroll_get(viewport, &ui)
	testing.expect(t, info.offset.x > 0 && info.offset.y > 0)
	for name in ([2]string{"vertical-bar", "horizontal-bar"}) {
		_, found := bounds_get(id_child(viewport, name, ui = &ui), &ui)
		testing.expect(t, !found)
	}
}

@(test)
scrollpane_bars_can_be_hidden_per_axis :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	area := id("bars.area")
	viewport := id_child(area, "viewport", ui = &ui)
	vertical_bar := id_child(viewport, "vertical-bar", ui = &ui)
	horizontal_bar := id_child(viewport, "horizontal-bar", ui = &ui)
	configs := [3]Scrollpane_Config{
		{width = 200, height = 100, horizontal = true, vertical_bar = false},
		{width = 200, height = 100, horizontal = true, horizontal_bar = false},
		{width = 200, height = 100, horizontal = true, bars = false, vertical_bar = true},
	}
	expected := [3][2]bool{{false, true}, {true, false}, {true, false}}
	for step in 0 ..< len(configs) + 1 {
		index := max(step - 1, 0)
		config := configs[index]
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane(config, area, &ui)
			box({width = 400, height = 300}, ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		_, has_vertical := bounds_get(vertical_bar, &ui)
		_, has_horizontal := bounds_get(horizontal_bar, &ui)
		testing.expect(t, has_vertical == (step > 0 && expected[index][0]), fmt.tprintf("step %d vertical=%v", step, has_vertical))
		testing.expect(t, has_horizontal == (step > 0 && expected[index][1]), fmt.tprintf("step %d horizontal=%v", step, has_horizontal))
	}
}

@(test)
scrollpanes_release_bar_space_when_content_fits_again :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	root := id("auto.bars")
	viewport := id_child(root, "viewport", ui = &ui)
	horizontal := id_child(viewport, "horizontal-bar", ui = &ui)
	vertical := id_child(viewport, "vertical-bar", ui = &ui)
	for step in 0 ..< 5 {
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 200, height = 100, horizontal = true}, root, &ui)
			box({width = step < 2 ? 250 : 195, height = step < 2 ? 150 : 95}, ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		_, has_horizontal := bounds_get(horizontal, &ui)
		_, has_vertical := bounds_get(vertical, &ui)
		testing.expect(t, has_horizontal == (step == 1 || step == 2) && has_vertical == has_horizontal)
		if step >= 3 {testing.expect(t, scroll_get(viewport, &ui).viewport == [2]f32{200, 100})}
	}
}

@(test)
widget_cursor_follows_hover_and_drag_capture :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	offset: f32
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({layout_direction = .TopToBottom}, ui = &ui)
		button("Link", id = "cursor.button", ui = &ui)
		button("Disabled", {disabled = true}, "cursor.disabled", &ui)
		scrollbar(&offset, 100, 200, id = "cursor.bar", ui = &ui)
	}
	if !testing.expect(t, frame_end(&ui)) {return}
	ids := [3]string{"cursor.button", "cursor.disabled", "cursor.bar"}
	expected := [3]Cursor_Style{.Pointer, .Default, .Resize_Horizontal}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	for name, i in ids {
		state.interaction.input.pointer.position = test_element_center(state, id(name).id)
		testing.expect(t, cursor_style_get(state) == expected[i])
	}
	state.interaction.input.pointer.position = {300, 190}
	testing.expect(t, cursor_style_get(state) == .Default)
	state.interaction.pointer_gesture.owner = {id("cursor.bar").id}
	testing.expect(t, cursor_style_get(state) == .Resize_Horizontal)
}

@(test)
slider_capture_survives_resize_and_cancels_when_removed :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	value: f32 = 0.5
	root := id("resize.slider")
	position: [2]f32
	for step in 0 ..< 4 {
		if step == 1 {
			event: SDL.Event
			event.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, clicks = 1, x = position.x, y = position.y}
			feed_event(&event, &ui)
		}
		if step == 2 {
			event: SDL.Event
			event.motion = {type = .MOUSE_MOTION, x = position.x + 190, y = position.y}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		if step < 3 {
			slider(&value, {width = step == 0 ? 360 : 300}, root, &ui)
		}
		testing.expect(t, value >= 0 && value <= 1)
		if step == 2 {testing.expect(t, value == 1 && pointer_captured(root, &ui))}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step < 3 {
			bounds, _ := bounds_get(root, &ui)
			thumb, found := bounds_get(id_child(root, "thumb", ui = &ui), &ui)
			expected := bounds.x + 12 + value * (bounds.width - 24)
			testing.expect(t, found && abs(thumb.x + thumb.width / 2 - expected) < 0.01)
			if step == 0 {position = {expected, bounds.y + bounds.height / 2}}
		}
	}
	testing.expect(t, get_state(&ui).interaction.pointer_gesture.owner.id == 0)
}

@(test)
dropdown_commits_selection_and_escape_restores_trigger_focus :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [3]string{"One", "Two", "Three"}
	selected := 0
	state: Popup_State
	for step in 0 ..< 6 {
		if step > 0 {
			event: SDL.Event
			code := step == 2 ? SDL.Scancode.END : step == 5 ? SDL.Scancode.ESCAPE : SDL.Scancode.RETURN
			event.key = {type = .KEY_DOWN, scancode = code}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		changed := dropdown(labels[:], &selected, &state, id = "dropdown.test", ui = &ui)
		if step == 0 {focus_set("dropdown.test", ui = &ui)}
		testing.expect(t, selected == (step >= 3 ? 2 : 0) && changed == (step == 3))
		testing.expect(t, state.open == (step == 1 || step == 2 || step == 4))
		if step == 3 || step == 5 {testing.expect(t, keyboard_focused("dropdown.test", &ui))}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
menus_skip_disabled_commands_and_outside_clicks_do_not_leak :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	items := [3]Menu_Item{{label = "First"}, {label = "Disabled", disabled = true}, {label = "Last"}}
	state: Popup_State
	position: [2]f32
	for step in 0 ..< 9 {
		if step > 0 && step < 6 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? SDL.Scancode.DOWN : SDL.Scancode.RETURN}
			feed_event(&event, &ui)
		}
		if step == 7 || step == 8 {
			event: SDL.Event
			event.button = {type = step == 7 ? SDL.EventType.MOUSE_BUTTON_DOWN : SDL.EventType.MOUSE_BUTTON_UP,
				button = SDL.BUTTON_LEFT, clicks = 1, x = position.x, y = position.y}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .LeftToRight}, ui = &ui)
			result := menu("Menu", items[:], &state, id = "menu.test", ui = &ui)
			if step == 0 {focus_set("menu.test", ui = &ui)}
			// Step 3 selects Last; step 5 commits Last again.
			testing.expect(t, result == (step == 3 || step == 5 ? 2 : -1))
			testing.expect(t, !button("Outside", id = "outside.target", ui = &ui))
			if step >= 7 {testing.expect(t, !state.open)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 5 {popup_open(&state, "menu.test", &ui)}
		if step == 0 {position = test_element_center(get_state(&ui), id("outside.target").id)}
	}
}

@(test)
radio_progress_and_accordion_are_library_compositions :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [2]string{"One", "Two"}
	selected, expanded, drawn := 0, -1, 0
	for step in 0 ..< 3 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .DOWN}
			feed_event(&event, &ui)
			expanded = 1
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Radio_Scope
			radio_group(&scope, len(labels), &selected, id = "radio.test", ui = &ui)
			for title, index in labels {
				radio_item(&scope, index)
				label(title, ui = &ui)
			}
		}
		if step == 0 {focus_set("radio.test", ui = &ui)}
		testing.expect(t, selected == (step > 0 ? 1 : 0))
		progress(0.5, id = "progress.test", ui = &ui)
		{
			scope: Accordion_Scope
			accordion(&scope, len(labels), &expanded, id = "accordion.test", ui = &ui)
			for title, index in labels {
				if accordion_section(&scope, index, title) {
					label("Section", ui = &ui)
					drawn += 1
				}
			}
		}
		testing.expect(t, drawn == step)
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
focus_scopes_trap_tab_and_scrolling_reveals_focused_controls :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	for step in 0 ..< 3 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .TAB}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		button("Outside", id = "outside", ui = &ui)
		scope := focus_scope_begin("modal", &ui)
		button("One", id = "inside.one", ui = &ui)
		button("Two", id = "inside.two", ui = &ui)
		focus_scope_end(scope, &ui)
		testing.expect(t, keyboard_focused(step == 1 ? ID("inside.two") : ID("inside.one"), &ui))
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
tab_navigation_scrolls_clipped_controls_into_view :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	area := id("reveal")
	for step in 0 ..< 6 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .TAB}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scrollpane({width = 200, height = 80, bars = false}, area, &ui)
			for index in 0 ..< 5 {
				button("Row", {height = 32}, id_child(area, "row", u32(index), &ui), &ui)
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
	info := scroll_get(id_child(area, "viewport", ui = &ui), &ui)
	testing.expect(t, info.offset.y > 0)
}

@(test)
widget_settings_are_context_local_and_mutable :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	first, second: Context
	if !testing.expect(t, init({headless = true}, &first) == .None) {return}
	defer deinit(&first)
	if !testing.expect(t, init({headless = true}, &second) == .None) {return}
	defer deinit(&second)
	settings := widgets_get(&first)
	testing.expect(t, settings^ == WIDGETS_DEFAULT)
	settings.control_height = 60
	settings.padding = 0
	settings.spacing = 0
	settings.corner_radius = 0
	settings.motion = INSTANT
	testing.expect(t, widgets_get(&first) == settings && widgets_get(&first).motion == INSTANT)
	testing.expect(t, settings.row_height == WIDGETS_DEFAULT.row_height)
	testing.expect(t, widgets_get(&second)^ == WIDGETS_DEFAULT)
	style := button_box_config({}, settings^)
	testing.expect(t, resolve_edges(style.padding) == Padding{} && resolve_edges(style.corner_radius) == Corner_Radius{})
	testing.expect(t, clay_element(style).layout.sizing.height.constraints.sizeMinMax.min == 60)
	explicit := button_box_config({height = 20, corner_radius = 3, padding = 2}, settings^)
	testing.expect(t, clay_element(explicit).layout.sizing.height.constraints.sizeMinMax.min == 20)
	testing.expect(t, resolve_edges(explicit.padding) == padding_all(2))
	testing.expect(t, clay_element({}).layout.padding == Padding{})
}

@(test)
zero_widget_row_height_builds_no_virtual_rows :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	settings := widgets_get(&ui)
	settings.row_height = 0
	labels := [1]string{"Row"}
	columns := [1]Table_Column{{title = "Column"}}
	selected, column := 0, -1
	descending := false
	if !testing.expect(t, frame_begin(&ui)) {return}
	list_result := vlist(labels[:], &selected, id = "zero.list", ui = &ui)
	table_result := table(1, &selected, &column, &descending, {columns = columns[:]}, "zero.table", &ui)
	testing.expect(t, list_result.last == 0 && table_result.last == 0)
	testing.expect(t, frame_end(&ui))
}

@(test)
sliders_keep_endpoints_and_capture_the_last_release_position :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	value: f32
	root := id("slider.pointer")
	left, right: [2]f32
	for step in 0 ..< 4 {
		if step == 1 || step == 2 {
			pos := step == 1 ? left : right
			event: SDL.Event
			event.button = {type = step == 1 ? SDL.EventType.MOUSE_BUTTON_DOWN : SDL.EventType.MOUSE_BUTTON_UP,
				button = SDL.BUTTON_LEFT, clicks = 1, x = pos.x, y = pos.y}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		slider(&value, {step = 0.3}, root, &ui)
		testing.expect(t, value == (step >= 2 ? 1 : 0))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			bounds, _ := bounds_get(root, &ui)
			left = {bounds.x + 12, bounds.y + bounds.height / 2}
			right = {bounds.x + bounds.width - 12, left.y}
		}
	}
}

@(test)
lists_select_by_pointer_and_activate_by_keyboard :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [3]string{"Duplicate", "Duplicate", "Last"}
	selected := 0
	root := id("list.test")
	row := id_child(root, "row", 1, &ui)
	pos: [2]f32
	for step in 0 ..< 4 {
		if step == 1 {
			kinds := [2]SDL.EventType{.MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP}
			for kind in kinds {
				event: SDL.Event
				event.button = {type = kind, button = SDL.BUTTON_LEFT, clicks = 1, x = pos.x, y = pos.y}
				feed_event(&event, &ui)
			}
		}
		if step == 2 || step == 3 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .RETURN}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		result := list(labels[:], &selected, {disabled = step == 3}, root, &ui)
		testing.expect(t, selected == (step > 0 ? 1 : 0))
		testing.expect(t, result.changed == (step == 1))
		testing.expect(t, result.activated == (step == 2))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {pos = test_element_center(get_state(&ui), row.id)}
	}
}

@(test)
scrollbar_thumb_bounds_match_offset_on_both_axes :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	for fraction, step in ([3]f32{0, 0.5, 1}) {
		offset := fraction * 400
		length := step == 0 ? 300 : step == 1 ? 200 : 400
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({width = length, height = length, layout_direction = .TopToBottom}, ui = &ui)
			scrollbar(&offset, 100, 500, {width = grow()}, "h", &ui)
			scrollbar(&offset, 100, 500, {axis = .Vertical, height = grow()}, "v", &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		for name in ([2]string{"h", "v"}) {
			bar, ok := bounds_get(name, &ui)
			thumb, found := bounds_get(id_child(name, "thumb", ui = &ui), &ui)
			if !testing.expect(t, ok && found) {return}
			if name == "h" {
				testing.expect(t, abs(thumb.width - bar.width / 5) < 0.01 &&
					abs(thumb.x - bar.x - fraction * (bar.width - thumb.width)) < 0.01)
			} else {
				testing.expect(t, abs(thumb.height - bar.height / 5) < 0.01 &&
					abs(thumb.y - bar.y - fraction * (bar.height - thumb.height)) < 0.01)
			}
		}
	}
}

@(test)
scrollbar_drag_preserves_grab_and_disabled_toggles_reject_keys :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	offset: f32 = 200
	checked: bool
	position: [2]f32
	bar_id := id("drag.bar")
	for step in 0 ..< 7 {
		event: SDL.Event
		switch step {
		case 0:
		case 1, 2, 6:
			event.key = {type = .KEY_DOWN, scancode = step == 6 ? SDL.Scancode.END : SDL.Scancode.RETURN}
			feed_event(&event, &ui)
		case 3:
			event.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, clicks = 1,
				x = position.x, y = position.y}
			feed_event(&event, &ui)
		case 4:
			event.motion = {type = .MOUSE_MOTION, x = position.x + 40, y = position.y}
			feed_event(&event, &ui)
		case 5:
			event.button = {type = .MOUSE_BUTTON_UP, button = SDL.BUTTON_LEFT, clicks = 1,
				x = position.x + 40, y = position.y}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			scrollbar(&offset, 100, 500, {disabled = step == 6}, bar_id, &ui)
			testing.expect(t, abs(offset - (step >= 4 ? 300 : 200)) < 0.01)
			changed := toggle("Toggle", &checked, {disabled = step >= 2}, "toggle.test", &ui)
			testing.expect(t, changed == (step == 1) && checked == (step >= 1))
			if step == 0 {focus_set("toggle.test", ui = &ui)}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			bounds, found := bounds_get(bar_id, &ui)
			testing.expect(t, found)
			position = {bounds.x + 100, bounds.y + bounds.height / 2}
		}
	}
}

@(test)
virtual_lists_build_only_visible_rows_and_follow_keyboard_selection :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	selected, calls := 0, 0
	label :: proc(index: int, data: rawptr) -> string {
		(cast(^int)data)^ += 1
		return "Row"
	}
	root := id("virtual.test")
	for step in 0 ..< 5 {
		if step == 2 || step == 3 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? SDL.Scancode.END : SDL.Scancode.HOME}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		calls = 0
		count := step == 4 ? 0 : 100_000
		result := vlist(count, &selected, label, &calls, {width = 260, height = 160}, root, &ui)
		testing.expect(t, calls == result.last - result.first && calls <= 10)
		testing.expect(t, selected == (step == 2 ? 99_999 : step == 4 ? -1 : 0))
		if step == 2 {testing.expect(t, result.first > 99_980 && result.last == 100_000)}
		if step == 3 {testing.expect(t, result.first == 0)}
		if step == 0 {focus_set(root, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
scrollbars_clamp_and_scrollpanes_own_their_geometry :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {640, 480}}, &ui) == .None) {return}
	defer deinit(&ui)
	area := id("scroll.test")
	viewport := id_child(area, "viewport", ui = &ui)
	offset: f32 = 900
	for step in 0 ..< 3 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .END}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			scrollbar(&offset, 100, 500, id = "bar", ui = &ui)
			testing.expect(t, offset == 400)
			if step == 0 {focus_set("bar", ui = &ui)}
			{
				scrollpane({width = 220, height = 100, bars = false}, area, &ui)
				for _ in 0 ..< 10 {
					{box({width = 100, height = 30}, ui = &ui)}
				}
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		info := scroll_get(viewport, &ui)
		testing.expect(t, info.found && info.content.y >= 300 && info.viewport.y == 100)
		scroll_set({0, 10000}, viewport, &ui)
		info = scroll_get(viewport, &ui)
		testing.expect(t, abs(info.offset.y - (info.content.y - info.viewport.y)) < 0.01)
	}
}

@(test)
tabs_use_one_keyboard_stop_and_scope_their_children :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [3]string{"A", "B", "C"}
	selected, other := 0, 0
	root := id("tabs.test")
	for step in 0 ..< 5 {
		if step > 0 {
			code := step == 1 ? SDL.Scancode.RIGHT : step == 2 ? SDL.Scancode.END : SDL.Scancode.HOME
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = code}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			scope: Tabs_Scope
			tabs(&scope, len(labels), &selected, {disabled = step == 4}, root, &ui)
			for title, index in labels {
				if tab_item(&scope, index) {label(title, ui = &ui)}
			}
		}
		if step == 0 {focus_set(root, ui = &ui)}
		tabs(labels[:], &other, id = "tabs.other", ui = &ui)
		expected := step == 1 ? 1 : step == 2 ? 2 : 0
		testing.expect(t, selected == expected && other == 0)
		focus := &get_state(&ui).interaction.focus
		stops := 0
		for candidate in focus.candidates[:focus.candidate_count] {
			if !candidate.pointer_only && !candidate.disabled {stops += 1}
		}
		testing.expect(t, stops == (step == 4 ? 1 : 2))
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
tab_strip_scrolls_when_narrow_and_reveals_keyboard_selection :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {400, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"One", "Two", "Three", "Four"}
	selected := 0
	root := id("tabs.overflow")
	strip := id_child(root, "strip", ui = &ui)
	for step in 0 ..< 5 {
		if step == 1 {
			move, wheel: SDL.Event
			move.motion = {type = .MOUSE_MOTION, x = 20, y = 20}
			wheel.wheel = {type = .MOUSE_WHEEL, x = 2, mouse_x = 20, mouse_y = 20}
			feed_event(&move, &ui)
			feed_event(&wheel, &ui)
		} else if step == 2 || step == 3 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? .END : .HOME}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({width = step == 4 ? 300 : 120, layout_direction = .TopToBottom}, ui = &ui)
			tabs(labels[:], &selected, {item_width = 60, motion = INSTANT}, root, &ui)
		}
		if step == 0 {focus_set(root, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}
		info := scroll_get(strip, &ui)
		testing.expect(t, info.found && info.content.x == 240)
		testing.expect(t, info.viewport.x == (step == 4 ? 240 : 120))
		testing.expect(t, selected == (step == 2 ? 3 : 0))
		if step == 1 {testing.expect(t, info.offset.x > 0)}
		else {testing.expect(t, info.offset.x == (step == 2 ? 120 : 0))}
		tab, found := bounds_get(id_child(root, "tab", u32(selected), ui = &ui), &ui)
		testing.expect(t, found && tab.width == 60)
		if step == 2 {testing.expect(t, tab.x >= 0 && tab.x + tab.width <= 120)}
	}
}

@(test)
tabs_and_radio_skip_per_item_disabled_entries :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"A", "B", "C", "D"}
	disabled := [4]bool{false, true, false, true}
	selected, radio := 1, 1 // Both start on a disabled entry.
	tabs_root, radio_root := id("tabs.disabled"), id("radio.disabled")
	tab_expected := [10]int{2, 0, 2, 2, 0, 0, 0, 0, 0, 0}
	radio_expected := [10]int{2, 2, 2, 2, 2, 2, 0, 2, 2, 0}
	for step in 0 ..< 10 {
		if step > 0 && step != 5 {
			code := step == 1 || step == 6 ? SDL.Scancode.RIGHT :
				step == 2 || step == 7 ? SDL.Scancode.LEFT :
				step == 3 || step == 8 ? SDL.Scancode.END : SDL.Scancode.HOME
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = code}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		tabs(labels[:], &selected, {disabled_items = disabled[:]}, tabs_root, &ui)
		radio_group(labels[:], &radio, {disabled_items = disabled[:]}, radio_root, &ui)
		if step == 0 {focus_set(tabs_root, ui = &ui)}
		if step == 5 {focus_set(radio_root, ui = &ui)}
		testing.expect(t, selected == tab_expected[step] && radio == radio_expected[step])
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
dropdown_skips_per_item_disabled_entries :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [4]string{"A", "B", "C", "D"}
	disabled := [4]bool{false, true, false, true}
	selected := 1 // Resolves to the first enabled entry, C.
	state: Popup_State
	row_center: [2]f32
	for step in 0 ..< 11 {
		event: SDL.Event
		if step == 8 || step == 9 {
			event.button = {type = step == 8 ? .MOUSE_BUTTON_DOWN : .MOUSE_BUTTON_UP,
				button = SDL.BUTTON_LEFT, clicks = 1, x = row_center.x, y = row_center.y}
			feed_event(&event, &ui)
		} else if step > 0 {
			code := step == 2 ? SDL.Scancode.UP : step == 5 ? SDL.Scancode.DOWN :
				step == 10 ? SDL.Scancode.ESCAPE : SDL.Scancode.RETURN
			event.key = {type = .KEY_DOWN, scancode = code}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		changed := dropdown(labels[:], &selected, &state, {disabled_items = disabled[:]},
			id = "dropdown.disabled", ui = &ui)
		if step == 0 {focus_set("dropdown.disabled", ui = &ui)}
		testing.expect(t, changed == (step == 0 || step == 3 || step == 6))
		testing.expect(t, selected == (step >= 3 && step < 6 ? 0 : 2))
		open_expected := step == 1 || step == 2 || step == 4 || step == 5 ||
			step == 7 || step == 8 || step == 9
		testing.expect(t, state.open == open_expected)
		if !testing.expect(t, frame_end(&ui)) {return}
		if state.open {
			list_id := id_child(state.root, "choices", ui = &ui)
			row_center = test_element_center(get_state(&ui),
				id_child(list_id, "row", 1, ui = &ui).id)
		}
	}
}

@(test)
accordion_ignores_clicks_on_disabled_sections :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	labels := [2]string{"First", "Disabled"}
	disabled := [2]bool{false, true}
	section, drawn := -1, 0
	draw :: proc(index: int, data: rawptr, ui: ^Context) {
		(cast(^int)data)^ += 1
		label("Section", ui = ui)
	}
	root := id("accordion.disabled")
	first_center, disabled_center: [2]f32
	for step in 0 ..< 6 {
		if step == 1 || step == 3 {
			target := step == 1 ? disabled_center : first_center
			event: SDL.Event
			event.button = {type = .MOUSE_BUTTON_DOWN, button = SDL.BUTTON_LEFT, clicks = 1,
				x = target.x, y = target.y}
			feed_event(&event, &ui)
		}
		if step == 2 || step == 4 {
			target := step == 2 ? disabled_center : first_center
			event: SDL.Event
			event.button = {type = .MOUSE_BUTTON_UP, button = SDL.BUTTON_LEFT, clicks = 1,
				x = target.x, y = target.y}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		accordion(labels[:], &section, draw, &drawn, {disabled_items = disabled[:]}, root, &ui)
		expected_section := step >= 4 ? 0 : -1
		testing.expect(t, section == expected_section && drawn == max(step - 3, 0))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			first_center = test_element_center(get_state(&ui), id_child(root, "section", 0, ui = &ui).id)
			disabled_center = test_element_center(get_state(&ui), id_child(root, "section", 1, ui = &ui).id)
		}
	}
}

@(test)
sliders_step_clamp_and_ignore_disabled_input :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	value: f32 = 3
	root := id("slider.test")
	config := Slider_Config{min = 0, max = 10, step = 2}
	for step in 0 ..< 5 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = step == 2 ? SDL.Scancode.END :
				step == 3 ? SDL.Scancode.HOME : SDL.Scancode.RIGHT}
			feed_event(&event, &ui)
		}
		if step == 4 {config.disabled = true}
		if !testing.expect(t, frame_begin(&ui)) {return}
		slider(&value, config, root, &ui)
		if step == 0 {focus_set(root, ui = &ui)}
		expected := [5]f32{4, 6, 10, 0, 0}
		testing.expect(t, value == expected[step])
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
navigation_keys_are_targeted_consumed_and_repeatable :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	first, second := id("navigation.first"), id("navigation.second")
	for step in 0 ..< 3 {
		if step > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .RIGHT, repeat = step == 2}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			button(id = first, ui = &ui)
			if step == 0 {focus_set(first, ui = &ui)}
			testing.expect(t, !key_pressed(.Right, second, &ui))
			testing.expect(t, key_pressed(.Right, first, &ui) == (step > 0))
			testing.expect(t, !key_pressed(.Right, first, &ui))
			child := id_child(first, "child", ui = &ui)
			testing.expect(t, child.id != 0 && child != id_child(first, "child", 1, &ui))
		}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
focused_buttons_activate_with_enter_and_space :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	first, second := id("first-button"), id("second-button")
	key := proc(ui: ^Context, kind: SDL.EventType, scancode: SDL.Scancode, repeat := false, modifiers := SDL.KMOD_NONE) {
		event: SDL.Event
		event.key = {type = kind, scancode = scancode, repeat = repeat, mod = modifiers}
		feed_event(&event, ui)
	}
	for step in 0 ..< 11 {
		switch step {
		case 0: key(&ui, .KEY_DOWN, .RETURN) // Nothing is focused yet.
		case 1:
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_DOWN, .RETURN)
			key(&ui, .KEY_DOWN, .RETURN, repeat = true)
		case 2:
			key(&ui, .KEY_DOWN, .SPACE)
			key(&ui, .KEY_DOWN, .SPACE, repeat = true)
		case 3: key(&ui, .KEY_UP, .SPACE)
		case 4:
			key(&ui, .KEY_DOWN, .SPACE)
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_UP, .SPACE)
		case 5: key(&ui, .KEY_DOWN, .KP_ENTER)
		case 6: key(&ui, .KEY_DOWN, .SPACE)
		case 7:
			event: SDL.Event
			event.window = {type = .WINDOW_FOCUS_LOST}
			feed_event(&event, &ui)
			key(&ui, .KEY_UP, .SPACE)
		case 8: key(&ui, .KEY_DOWN, .RETURN, modifiers = SDL.KMOD_CTRL)
		case 9: key(&ui, .KEY_DOWN, .SPACE)
		case 10: key(&ui, .KEY_UP, .SPACE)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			testing.expect(t, button("First", id = first, ui = &ui) == (step == 1 || step == 3))
			if step != 9 {
				button(id = second, ui = &ui)
				testing.expect(t, activated(ui = &ui) == (step == 5))
			}
		}
		testing.expect(t, !pointer_clicked(first, ui = &ui) && !pointer_clicked(second, ui = &ui))
		focus := &state.interaction.focus
		activate_count: u32 = (step == 1 || step == 3 || step == 5) ? 1 : 0
		testing.expect(t, focus.activation_count == activate_count)
		testing.expect(t, focus.release_owners[.Space].id == (step == 2 ? first.id : (step == 6 || step == 9) ? second.id : 0))
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
checkbox_activation_skips_pointer_only_targets :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	tab, card, toggle := id("tab"), id("card"), id("toggle")
	key :: proc(ui: ^Context, kind: SDL.EventType, code: SDL.Scancode, mods := SDL.KMOD_NONE) {
		event: SDL.Event
		event.key = {type = kind, scancode = code, mod = mods}
		feed_event(&event, ui)
	}
	mouse :: proc(ui: ^Context, kind: SDL.EventType, pos: [2]f32) {
		event: SDL.Event
		event.button = {type = kind, button = SDL.BUTTON_LEFT, clicks = 1, x = pos.x, y = pos.y}
		feed_event(&event, ui)
	}
	checked: bool
	card_pos, toggle_pos: [2]f32
	for step in 0 ..< 9 {
		switch step {
		case 0:
		case 1: key(&ui, .KEY_DOWN, .TAB)
		case 2:
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_DOWN, .RETURN)
		case 3: key(&ui, .KEY_DOWN, .SPACE)
		case 4: key(&ui, .KEY_UP, .SPACE)
		case 5: key(&ui, .KEY_DOWN, .TAB, SDL.KMOD_SHIFT)
		case 6:
			mouse(&ui, .MOUSE_BUTTON_DOWN, card_pos)
			mouse(&ui, .MOUSE_BUTTON_UP, card_pos)
			key(&ui, .KEY_DOWN, .RETURN)
		case 7: mouse(&ui, .MOUSE_BUTTON_DOWN, toggle_pos)
		case 8: mouse(&ui, .MOUSE_BUTTON_UP, toggle_pos)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			testing.expect(t, !button("Tab", id = tab, ui = &ui))
			{
				box({width = 80, height = 40}, card, &ui)
				pointer_target(ui = &ui)
				testing.expect(t, !keyboard_focused(ui = &ui))
			}
			changed := checkbox("Check", &checked, toggle, &ui)
			testing.expect(t, changed == (step == 2 || step == 4 || step == 8))
			testing.expect(t, checked == (step == 2 || step == 3 || step == 8))
		}
		testing.expect(t, keyboard_focused(tab, &ui) == (step == 1 || step == 5))
		testing.expect(t, keyboard_focused(toggle, &ui) == (step >= 2 && step <= 4))
		testing.expect(t, pointer_clicked(card, ui = &ui) == (step == 6))
		if step == 6 {testing.expect(t, state.interaction.focus.activation_count == 1)}
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			card_pos = test_element_center(state, card.id)
			toggle_pos = test_element_center(state, toggle.id)
		}
	}
}

@(test)
button_config_defaults_fill_only_unset_fields :: proc(t: ^testing.T) {
	partial := Button_Config{disabled = true}
	style := clay_element(button_box_config(partial.box))
	testing.expect(t, partial.disabled)
	w, h := style.layout.sizing.width, style.layout.sizing.height
	testing.expect(t, w.type == .Fixed && w.constraints.sizeMinMax == {160, 160})
	testing.expect(t, h.type == .Fixed && h.constraints.sizeMinMax == {44, 44})
	testing.expect(t, style.layout.childAlignment == CLAY.ChildAlignment{.Center, .Center})
	testing.expect(t, style.cornerRadius == corner_radius_all(8))

	explicit := Button_Config{
		width = fit(), height = 0, child_alignment = {x = .Left},
		corner_radius = 0, motion = INSTANT, color = Solid_Color{},
	}
	resolved := button_box_config(explicit.box)
	style = clay_element(resolved)
	w, h = style.layout.sizing.width, style.layout.sizing.height
	testing.expect(t, w.type == .Fit)
	testing.expect(t, h.type == .Fixed && h.constraints.sizeMinMax == {})
	testing.expect(t, style.layout.childAlignment == CLAY.ChildAlignment{.Left, .Center})
	testing.expect(t, style.cornerRadius == Corner_Radius{})
	testing.expect(t, resolved.color == Color(Solid_Color{}))
	testing.expect(t, (explicit.motion.? or_else SNAPPY) == INSTANT)
	testing.expect(t, clay_element({}).layout.childAlignment == CLAY.ChildAlignment{.Left, .Top})
}

@(test)
disabled_buttons_skip_tab_and_reject_activation :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	first, next := id("disabled"), id("next")
	config := button_config_default
	key :: proc(ui: ^Context, code: SDL.Scancode) {
		event: SDL.Event
		event.key = {type = .KEY_DOWN, scancode = code}
		feed_event(&event, ui)
	}
	pos: [2]f32
	for step in 0 ..< 5 {
		switch step {
		case 0:
		case 1: key(&ui, .TAB)
		case 2:
			key(&ui, .RETURN) // Routed against the old layout, then disabled.
			config.disabled = true
		case 3:
			kinds := [2]SDL.EventType{.MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP}
			for kind in kinds {
				event: SDL.Event
				event.button = {type = kind, button = SDL.BUTTON_LEFT, clicks = 1, x = pos.x, y = pos.y}
				feed_event(&event, &ui)
			}
		case 4:
			key(&ui, .TAB)
			key(&ui, .RETURN)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			{
				button(config, first, &ui)
				label("First", ui = &ui)
				testing.expect(t, !activated(ui = &ui))
				testing.expect(t, keyboard_focused(ui = &ui) == (step == 1))
			}
			testing.expect(t, button("Next", id = next, ui = &ui) == (step == 4))
		}
		testing.expect(t, state.interaction.focus.candidate_count == 2)
		testing.expect(t, !pointer_clicked(first, ui = &ui))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {pos = test_element_center(state, first.id)}
	}
}

@(test)
button_background_stretches_and_icon_is_separate :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 200}}, &ui) == .None) {return}
	defer deinit(&ui)
	_, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, error == .None) {return}
	state := get_state(&ui)
	config := Button_Config{
		image = images_acquire(&state.images, "button-background", false),
		icon = images_acquire(&state.images, "button-icon", false),
		disabled = true,
	}

	if !testing.expect(t, frame_begin(&ui)) {return}
	button("Icon label", config, ui = &ui)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	CLAY.SetCurrentContext(previous)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	scene := &state.layout.hit_scene
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 320, 200},
		scene.clips[:scene.clip_count])) {return}

	background_count, icon_count, label_count := 0, 0, 0
	for command in frame.commands[:frame.command_count] {
		if image, ok := command.data.(Paint_Image); ok {
			testing.expect(t, image.uv == [4]f32{0, 0, 1, 1} && command.overlay.a < 1)
			if image.handle == config.image {
				background_count += 1
				testing.expect(t, command.bounds.width == 160 && command.bounds.height == 44)
			} else if image.handle == config.icon {
				icon_count += 1
				testing.expect(t, command.bounds.width == 18 && command.bounds.height == 18)
			}
		}
		if _, ok := command.data.(Paint_Text); ok {
			label_count += 1
			testing.expect(t, command.overlay.a < 1)
		}
	}
	testing.expect(t, background_count == 1 && icon_count == 1 && label_count == 1)
}

@(test)
buttons_can_override_activation_on_press_or_release :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	press_id, release_id := id("press"), id("release")
	press, release := button_config_default, button_config_default
	press.activate_on = .Press
	release.activate_on = .Release
	mouse := proc(ui: ^Context, kind: SDL.EventType, pos: [2]f32) {
		event: SDL.Event
		event.button = {type = kind, button = SDL.BUTTON_LEFT, clicks = 1, x = pos.x, y = pos.y}
		feed_event(&event, ui)
	}
	key := proc(ui: ^Context, kind: SDL.EventType, scancode: SDL.Scancode) {
		event: SDL.Event
		event.key = {type = kind, scancode = scancode}
		feed_event(&event, ui)
	}
	a, b: [2]f32
	for step in 0 ..< 12 {
		switch step {
		case 0:
		case 1: mouse(&ui, .MOUSE_BUTTON_DOWN, a)
		case 2: mouse(&ui, .MOUSE_BUTTON_UP, a)
		case 3: mouse(&ui, .MOUSE_BUTTON_DOWN, b)
		case 4: mouse(&ui, .MOUSE_BUTTON_UP, b)
		case 5: key(&ui, .KEY_DOWN, .RETURN)
		case 6: key(&ui, .KEY_UP, .RETURN)
		case 7:
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_DOWN, .SPACE)
		case 8: key(&ui, .KEY_UP, .SPACE)
		case 9:
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_DOWN, .KP_ENTER)
			key(&ui, .KEY_DOWN, .TAB)
			key(&ui, .KEY_UP, .KP_ENTER)
		case 10: mouse(&ui, .MOUSE_BUTTON_DOWN, b)
		case 11: mouse(&ui, .MOUSE_BUTTON_UP, a)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			testing.expect(t, button("Press", press, press_id, &ui) == (step == 1 || step == 7))
			{
				button(release, release_id, &ui)
				testing.expect(t, activated(ui = &ui) == (step == 4 || step == 6))
			}
		}
		testing.expect(t, pointer_clicked(press_id, ui = &ui) == (step == 2))
		testing.expect(t, pointer_clicked(release_id, ui = &ui) == (step == 4))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			a = test_element_center(state, press_id.id)
			b = test_element_center(state, release_id.id)
		}
	}
}

@(test)
buttons_can_require_a_double_click :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	release_id, press_id := id("double-release"), id("double-press")
	release := button_config_default
	release.click_count = 2
	press := release
	press.activate_on = .Press
	a, b: [2]f32
	mouse :: proc(ui: ^Context, pos: [2]f32, clicks: u8, down: bool) {
		event: SDL.Event
		event.button = {
			type = down ? .MOUSE_BUTTON_DOWN : .MOUSE_BUTTON_UP,
			button = SDL.BUTTON_LEFT, clicks = clicks, x = pos.x, y = pos.y,
		}
		feed_event(&event, ui)
	}
	click := proc(ui: ^Context, pos: [2]f32, clicks: u8) {
		mouse(ui, pos, clicks, true)
		mouse(ui, pos, clicks, false)
	}
	for step in 0 ..< 14 {
		switch step {
		case 0:
		case 1: click(&ui, a, 1)
		case 2: mouse(&ui, a, 2, true)
		case 3: mouse(&ui, a, 2, false)
		case 4: click(&ui, a, 3) // A third click doesn't fire again.
		case 5: click(&ui, a, 4) // The next pair does.
		case 6: click(&ui, b, 5) // Switching elements starts a new pair.
		case 7: mouse(&ui, b, 6, true)
		case 8: mouse(&ui, b, 6, false)
		case 9:
			key: SDL.Event
			key.key = {type = .KEY_DOWN, scancode = .RETURN}
			feed_event(&key, &ui)
		case 10: click(&ui, a, 1)
		case 11:
			mouse(&ui, a, 2, true)
			mouse(&ui, a + [2]f32{20, 0}, 2, false) // Release beyond click slop.
		case 12: click(&ui, a, 3)
		case 13: click(&ui, a, 4)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			fired := button("Double-click on release", release, release_id, &ui)
			testing.expect(t, fired == (step == 3 || step == 5 || step == 13),
				fmt.tprintf("release activation at step %d", step))
			{
				button(press, press_id, &ui)
				testing.expect(t, activated(ui = &ui) == (step == 7 || step == 9),
					fmt.tprintf("press activation at step %d", step))
			}
		}
		testing.expect(t, pointer_clicked(release_id, click_count = 2, ui = &ui) ==
			(step == 3 || step == 4 || step == 5 || step == 13))
		if !testing.expect(t, frame_end(&ui)) {return}
		if step == 0 {
			a = test_element_center(state, release_id.id)
			b = test_element_center(state, press_id.id)
		}
	}
}

@(test)
gpu_preferences_choose_filters_and_fall_back_to_defaults :: proc(t: ^testing.T) {
	testing.expect(t, gpu_preference_filter(.Default) == nil)

	when ODIN_OS == .Linux || ODIN_OS == .Windows {
		testing.expect(t, gpu_preference_filter(.Integrated) != nil)
		testing.expect(t, gpu_preference_filter(.Discrete) != nil)
	} else {
		testing.expect(t, gpu_preference_filter(.Integrated) == nil)
		testing.expect(t, gpu_preference_filter(.Discrete) == nil)
	}

	// A preference supplies a non-explicit filter, so a machine it does not
	// fit falls back to the loader defaults without warning about bad options.
	filter, explicit := effective_vulkan_filter({gpu = .Integrated})
	testing.expect(t, filter == gpu_preference_filter(.Integrated) && !explicit)
	filter, explicit = effective_vulkan_filter(
		{gpu = .Discrete, vulkan_driver_filter = "*radeon*"},
	)
	testing.expect(t, filter == cstring("*radeon*") && explicit)
	filter, explicit = effective_vulkan_filter(
		{gpu = .Integrated, vulkan_driver = "/tmp/nvidia_icd.json"},
	)
	testing.expect(t, filter == nil && explicit)
}

@(test)
window_visibility_options_are_respected :: proc(t: ^testing.T) {
	flags := SDL.WindowFlags{.RESIZABLE}
	testing.expect(t, start_hidden(Options{}, flags))
	testing.expect(t, !start_hidden(Options{show_before_first_frame = true}, flags))
	testing.expect(t, !start_hidden(Options{}, flags + {.HIDDEN}))
	testing.expect(t, !start_hidden(Options{show_before_first_frame = true}, flags + {.MINIMIZED}))
}

@(test)
hit_target_reserve_is_context_local_and_preserves_input :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui, other: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	if !testing.expect(t, init({headless = true}, &other) == .None) {return}
	defer deinit(&other)
	state := get_state(&ui)
	testing.expect(t, len(state.interaction.focus.candidates) == 128 && state.hit_storage == nil)
	if !testing.expect(t, set_hit_targets(150, &ui)) {return}
	testing.expect(t, set_hit_targets(128, &ui) && len(state.interaction.focus.candidates) == 150)
	testing.expect(t, !set_hit_targets(-1, &ui))
	testing.expect(t, len(get_state(&other).interaction.focus.candidates) == 128)
	root := id("reserve.targets")
	last := id_child(root, "target", 139, &ui)
	previous := id_child(root, "target", 138, &ui)
	for step in 0 ..< 2 {
		if step == 1 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = .TAB}
			feed_event(&event, &ui)
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		for index in 0 ..< 140 {
			box({width = 1, height = 1}, id_child(root, "target", u32(index), &ui), &ui)
			focusable(ui = &ui)
		}
		if step == 0 {focus_set(previous, ui = &ui)}
		if step == 1 {testing.expect(t, keyboard_focused(last, &ui))}
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect(t, state.layout.hit_scene.entry_count == 140)
		if step == 0 {
			if !testing.expect(t, set_hit_targets(300, &ui)) {return}
			testing.expect(t, state.layout.hit_scene.entries[139].id.id == last.id)
		}
	}
}

@(test)
hit_target_overflow_and_failed_growth_preserve_completed_targets :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	root := id("hit.limit")
	capacity := DEFAULT_HIT_TARGET_CAPACITY
	last := id_child(root, "target", u32(capacity - 1), &ui)
	excess := id_child(root, "target", u32(capacity), &ui)
	for count in ([4]int{capacity - 1, capacity, capacity + 1, capacity + 1}) {
		if !testing.expect(t, frame_begin(&ui)) {return}
		for i in 0 ..< count {
			box({width = 1, height = 1}, id_child(root, "target", u32(i), &ui), &ui)
			focusable(ui = &ui)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		scene := &state.layout.hit_scene
		testing.expect_value(t, scene.entry_count, u32(min(count, capacity)))
		if count <= capacity {continue}
		testing.expect(t, scene.entries[capacity - 1].id.id == last.id)
		// Force allocation failure without touching existing storage or input.
		small: [16]u8
		arena: mem.Arena
		mem.arena_init(&arena, small[:])
		allocator := state.allocator
		state.allocator = mem.arena_allocator(&arena)
		grew := set_hit_targets(capacity + 1, &ui)
		state.allocator = allocator
		testing.expect(t, !grew && len(scene.entries) == capacity)
		testing.expect(t, scene.entry_count == u32(capacity) && scene.entries[capacity - 1].id.id == last.id)
		if !testing.expect(t, set_hit_targets(capacity + 1, &ui)) {return}
		capacity += 1
	}
	testing.expect(t, state.layout.hit_scene.entries[capacity - 1].id.id == excess.id)
}

@(test)
image_slots_reuse_capacity_without_reviving_stale_handles :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	images := &get_state(&ui).images
	handles: [IMAGE_CAPACITY * 2 + 1]Image_Handle
	for &handle, i in handles {
		path := fmt.ctprintf("image-slot-%d.png", i)
		handle = images_acquire(images, path, false)
		if !testing.expect(t, handle != INVALID_IMAGE_HANDLE) {return}
		if i == IMAGE_CAPACITY - 1 {testing.expect(t, len(images.entries) == IMAGE_CAPACITY)}
		if i == IMAGE_CAPACITY {testing.expect(t, len(images.entries) == IMAGE_CAPACITY * 2)}
	}
	testing.expect(t, len(images.entries) == IMAGE_CAPACITY * 4)
	for handle, i in handles {
		testing.expect(t, image_handle_index(handle) == i && image_entry(images, handle) != nil)
	}
	initial := handles[17]
	handle := initial
	for i in 0 ..< 2 * IMAGE_CAPACITY {
		destroy_image(handle, &ui)
		path := fmt.ctprintf("replacement-%d.png", i)
		replacement := images_acquire(images, path, false)
		if !testing.expect(t, replacement != INVALID_IMAGE_HANDLE && replacement != handle) {return}
		testing.expect(t, image_handle_index(replacement) == image_handle_index(initial))
		testing.expect(t, image_entry(images, initial) == nil && image_entry(images, handle) == nil)
		destroy_image(handle, &ui)
		testing.expect(t, image_entry(images, replacement) != nil)
		handle = replacement
	}
}

@(private)
test_async_images :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({width = 64, height = 64}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	path :: "assets/Graves.png"

	handle := load_image(path, mipmaps = false, ui = &ui)
	if !testing.expect(t, handle != INVALID_IMAGE_HANDLE && image_status(handle, &ui) == .Loading) {return}
	testing.expect(t, load_image(path, mipmaps = false, ui = &ui) == handle)
	width, height := image_size(handle, &ui)
	testing.expect(t, width == 0 && height == 0)
	if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, handle)) {return}

	if !testing.expect(t, frame_begin(&ui)) {return}
	testing.expect(t, !gpu_image_ready(&state.renderer, handle))
	if !testing.expect(t, frame_end(&ui)) {return}
	testing.expect(t, image_status(handle, &ui) == .Loading)
	if !testing.expect(t, frame_begin(&ui)) {return}
	testing.expect(t, image_status(handle, &ui) == .Ready && gpu_image_ready(&state.renderer, handle))
	width, height = image_size(handle, &ui)
	testing.expect(t, width > 0 && height > 0)
	if !testing.expect(t, frame_end(&ui)) {return}

	// A decoded result whose handle was destroyed is freed, never uploaded.
	cancelled := load_image(path, mipmaps = true, ui = &ui)
	if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, cancelled)) {return}
	// Hold the old result as if the worker finished after destroy_image.
	old: [1]Image_Decode_Result
	if !testing.expect(t, image_take_results(&state.images.loader, old[:]) == 1) {return}
	destroy_image(cancelled, &ui)
	replacement := images_acquire(&state.images, path, true)
	testing.expect(t, replacement != cancelled && image_handle_index(replacement) == image_handle_index(cancelled))
	sync.mutex_lock(&state.images.loader.mutex)
	state.images.loader.results[0] = old[0]
	state.images.loader.result_count = 1
	state.images.loader.result_bytes = old[0].bytes
	sync.mutex_unlock(&state.images.loader.mutex)
	images_sync(&state.images, &state.renderer)
	testing.expect(t, image_status(cancelled, &ui) == .Invalid && !gpu_image_ready(&state.renderer, cancelled))
	testing.expect(t, !gpu_image_ready(&state.renderer, replacement))
	testing.expect(t, load_image(path, mipmaps = true, ui = &ui) == replacement)
	if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, replacement)) {return}
	images_sync(&state.images, &state.renderer)
	testing.expect(t, image_status(replacement, &ui) == .Ready && !gpu_image_ready(&state.renderer, cancelled))

	missing := load_image("assets/sati-test-missing-image.png", ui = &ui)
	if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, missing)) {return}
	images_sync(&state.images, &state.renderer)
	testing.expect(t, image_status(missing, &ui) == .Failed && !gpu_image_ready(&state.renderer, missing))
}

when #config(SATI_GPU_RECOVERY_TESTS, false) {
	// Requires a window backend that can reclaim a released swapchain.
	@(test)
	gpu_device_rebuild_reloads_images_without_reviving_old_textures :: proc(t: ^testing.T) {
		sync.mutex_lock(&test_clay_mutex)
		defer sync.mutex_unlock(&test_clay_mutex)
		ui: Context
		options := Options{width = 64, height = 64, show_before_first_frame = true}
		if !testing.expect(t, init(options, &ui) == .None) {return}
		defer deinit(&ui)
		state := get_state(&ui)
		renderer := &state.renderer
		handle := load_image("assets/Graves.png", mipmaps = false, ui = &ui)
		if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, handle)) {return}
		if !testing.expect(t, frame_begin(&ui)) {return}
		testing.expect(t, image_status(handle, &ui) == .Ready && gpu_image_ready(renderer, handle))
		width, height := image_size(handle, &ui)
		{box({width = 32, height = 32, image = handle}, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}

		// Drive SDL teardown/recreation without inducing an actual GPU fault.
		renderer.gpu.device_lost = true
		renderer.gpu_recovery_not_before_ms = max(u64)
		render_frame_before := renderer.atlas.frame_index
		if !testing.expect(t, frame_begin(&ui)) {return}
		{box({width = 32, height = 32, image = handle}, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}
		testing.expect(t, !gpu_available(renderer) && .Frame_Skipped in renderer.warnings)
		testing.expect_value(t, renderer.atlas.frame_index, render_frame_before)

		// An invalid driver forces SDL's creation failure without harming the running GPU.
		saved_driver: cstring
		if hint := SDL.GetHint(SDL.HINT_GPU_DRIVER); hint != nil {
			saved_driver = fmt.ctprintf("%s", string(hint))
		}
		{
			defer if saved_driver == nil {
				_ = SDL.ResetHint(SDL.HINT_GPU_DRIVER)
			} else {
				_ = SDL.SetHintWithPriority(SDL.HINT_GPU_DRIVER, saved_driver, .OVERRIDE)
			}
			if !testing.expect(t, SDL.SetHintWithPriority(SDL.HINT_GPU_DRIVER, "sati-invalid", .OVERRIDE)) {return}
			renderer.gpu_recovery_not_before_ms = 0
			before := SDL.GetTicks()
			testing.expect(t, !gpu_prepare(renderer))
			after := SDL.GetTicks()
			deadline := renderer.gpu_recovery_not_before_ms
			testing.expect(t, before + GPU_RECOVERY_RETRY_MS <= deadline &&
				deadline <= after + GPU_RECOVERY_RETRY_MS)
			testing.expect(t, renderer.gpu.device_lost && !gpu_available(renderer))
		}
		renderer.gpu_recovery_not_before_ms = 0
		if !testing.expect(t, frame_begin(&ui)) {return}
		{box({width = 32, height = 32, image = handle}, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}
		if !testing.expect(t, gpu_available(renderer) && !gpu_image_ready(renderer, handle)) {return}

		if !testing.expect(t, frame_begin(&ui)) {return}
		testing.expect(t, image_status(handle, &ui) == .Loading && !gpu_image_ready(renderer, handle))
		recovering_width, recovering_height := image_size(handle, &ui)
		testing.expect(t, recovering_width == width && recovering_height == height)
		if !testing.expect(t, frame_end(&ui)) {return}
		if !testing.expect(t, test_wait_for_image_decode(&state.images.loader, handle)) {return}
		if !testing.expect(t, frame_begin(&ui)) {return}
		testing.expect(t, image_status(handle, &ui) == .Ready && gpu_image_ready(renderer, handle))
		{box({width = 32, height = 32, image = handle}, ui = &ui)}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
image_upload_budget_drains_large_results_alone :: proc(t: ^testing.T) {
	loader: Image_Loader
	small := SDL.Surface{w = 32, h = 32}
	large := SDL.Surface{w = 2048, h = 2048}
	loader.results[0] = {handle = 1, surface = &small, bytes = 4096}
	loader.results[1] = {handle = 2, surface = &large, bytes = 16 * 1024 * 1024}
	loader.results[2] = {handle = 3, surface = &small, bytes = 4096}
	loader.result_count = 3
	loader.result_bytes = 16 * 1024 * 1024 + 8192
	out: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
	for i in 1 ..= 3 {
		testing.expect(t, image_take_results(&loader, out[:]) == 1 && out[0].handle == i)
	}
	testing.expect(t, loader.result_count == 0 && loader.result_bytes == 0)
}

@(test)
image_worker_cancels_queued_and_ready_jobs_and_drains_in_order :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	images := Images{allocator = context.allocator}
	loader := &images.loader
	defer {
		images_shutdown(&images)
		testing.expect(t, loader.thread == nil)
	}
	entry: Image_Resource
	copy(entry.path[:], "assets/Graves.png")
	full :: IMAGE_DECODE_RESULT_COUNT
	for handle in 1 ..= full {
		image_enqueue(loader, &entry, handle, images.allocator)
	}
	if !testing.expect(t, test_wait_for_image_decode(loader, full)) {return}

	// The full mailbox pins these jobs in the pending ring until a result is removed.
	for handle in full + 1 ..= full + 3 {
		image_enqueue(loader, &entry, handle, images.allocator)
	}
	image_cancel(loader, full + 2)
	image_cancel(loader, 2)
	if !testing.expect(t, test_wait_for_image_decode(loader, full + 1)) {return}

	out: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
	next := 1
	for _ in 0 ..< 3 {
		count := image_take_results(loader, out[:])
		for result in out[:count] {
			if next == 2 || next == full + 2 {next += 1}
			testing.expect(t, result.handle == next && result.surface != nil && result.bytes > 0)
			if result.surface != nil {SDL.DestroySurface(result.surface)}
			next += 1
		}
		if next <= full + 3 && !testing.expect(t, test_wait_for_image_decode(loader, full + 3)) {return}
	}
	testing.expect_value(t, next, full + 4)
	testing.expect_value(t, image_take_results(loader, out[:]), 0)

	// Leave the worker backpressured with another pending job at shutdown.
	for handle in 1 ..= full + 1 {
		image_enqueue(loader, &entry, handle, images.allocator)
	}
	testing.expect(t, test_wait_for_image_decode(loader, full))
}

@(test)
image_worker_applies_byte_backpressure_and_accepts_oversized_result :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	images := Images{allocator = context.allocator}
	defer images_shutdown(&images)
	loader := &images.loader
	loader.result_count = 1
	loader.result_bytes = IMAGE_DECODE_RESULT_BYTES - 4
	testing.expect(t, image_result_fits(loader, 3))
	testing.expect(t, image_result_fits(loader, 4))
	testing.expect(t, !image_result_fits(loader, 5))
	loader.result_count = IMAGE_DECODE_RESULT_COUNT
	testing.expect(t, !image_result_fits(loader, 0))
	loader.result_count, loader.result_bytes = 0, 0
	testing.expect(t, image_result_fits(loader, IMAGE_DECODE_RESULT_BYTES + 1))

	medium :: "assets/wallpapers/wallhaven-g77jge.jpg"
	paths := [?]string{medium, medium, "assets/graves.jpg", medium}
	for path, i in paths {
		entry: Image_Resource
		copy(entry.path[:], path)
		image_enqueue(loader, &entry, i + 1, images.allocator)
	}
	for handle in 1 ..= len(paths) {
		if !testing.expect(t, test_wait_for_image_decode(loader, handle)) {return}
		out: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
		count := image_take_results(loader, out[:])
		testing.expect_value(t, count, 1)
		for result in out[:count] {
			testing.expect_value(t, result.handle, handle)
			testing.expect(t, result.surface != nil)
			if result.surface != nil {SDL.DestroySurface(result.surface)}
			if handle == 3 {
				testing.expect(t, result.bytes > IMAGE_DECODE_RESULT_BYTES)
			} else {
				testing.expect(t, result.bytes * 2 > IMAGE_DECODE_RESULT_BYTES)
				testing.expect(t, result.bytes < IMAGE_DECODE_RESULT_BYTES)
			}
		}
	}
}

@(test)
image_upload_budget_keeps_fifo_at_count_and_byte_limits :: proc(t: ^testing.T) {
	// A 1022 px square plus border costs exactly the upload budget.
	exact := SDL.Surface{w = 1022, h = 1022}
	one_over := SDL.Surface{w = 1023, h = 1022}
	small := SDL.Surface{w = 1, h = 1}
	out: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
	for total in ([3]int{IMAGE_UPLOAD_COUNT - 1, IMAGE_UPLOAD_COUNT, IMAGE_UPLOAD_COUNT + 1}) {
		loader: Image_Loader
		for i in 0 ..< total {
			loader.results[i] = {handle = i + 1, surface = &small, bytes = 4}
		}
		loader.result_count, loader.result_bytes = total, u64(total * 4)
		count := image_take_results(&loader, out[:])
		testing.expect_value(t, count, min(total, len(out)))
		for result, i in out[:count] {testing.expect_value(t, result.handle, i + 1)}
		left := total - count
		testing.expect(t, loader.result_count == left && loader.result_bytes == u64(left * 4))
		if left == 1 {
			testing.expect_value(t, image_take_results(&loader, out[:]), 1)
			testing.expect_value(t, out[0].handle, total)
		}
		testing.expect_value(t, image_take_results(&loader, out[:]), 0)
	}
	for surface in ([2]^SDL.Surface{&exact, &one_over}) {
		// A failed decode carries no upload cost. Test whether the next
		// result fits alongside it, then ensure a large head can drain alone.
		loader: Image_Loader
		bytes := u64(surface.w) * u64(surface.h) * 4
		loader.results[0] = {handle = 1}
		loader.results[1] = {handle = 2, surface = surface, bytes = bytes}
		loader.results[2] = {handle = 3, surface = &small, bytes = 4}
		loader.result_count, loader.result_bytes = 3, bytes + 4
		expected := surface == &exact ? 2 : 1
		testing.expect_value(t, image_take_results(&loader, out[:]), expected)
		testing.expect_value(t, out[0].handle, 1)
		if expected == 1 {
			testing.expect_value(t, image_take_results(&loader, out[:]), 1)
			testing.expect_value(t, out[0].handle, 2)
		} else {
			testing.expect_value(t, out[1].handle, 2)
		}
		testing.expect_value(t, image_take_results(&loader, out[:]), 1)
		testing.expect_value(t, out[0].handle, 3)
		testing.expect(t, loader.result_count == 0 && loader.result_bytes == 0)
	}
}

@(private)
test_image_atlas :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({width = 64, height = 64}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	fill :: proc(r: u8) -> ^SDL.Surface {
		surface := SDL.CreateSurface(2, 2, .RGBA32)
		assert(surface != nil && SDL.LockSurface(surface))
		pixels := cast([^]u8)surface.pixels
		for y in 0 ..< 2 {
			for x in 0 ..< 2 {
				row := pixels[y * int(surface.pitch) + x * 4:]
				row[0], row[1], row[2], row[3] = r, u8(x), u8(y), 255
			}
		}
		SDL.UnlockSurface(surface)
		return surface
	}
	// Place these beyond the original capacity in the renderer lookup, too.
	for i in 0 ..< IMAGE_CAPACITY * 2 {
		assert(images_acquire(&state.images, fmt.ctprintf("held-%d", i), false) != 0)
	}
	a := images_acquire(&state.images, "small-a", false)
	b := images_acquire(&state.images, "small-b", false)
	c := images_acquire(&state.images, "mipmapped", true)
	gpu_store_images(&state.images, &state.renderer, []Image_Decode_Result{
		{handle = a, surface = fill(40), bytes = 16},
		{handle = b, surface = fill(90), bytes = 16},
		{handle = c, surface = fill(120), bytes = 16},
	})
	first, second, mip := gpu_image_slot(&state.renderer, a), gpu_image_slot(&state.renderer, b), gpu_image_slot(&state.renderer, c)
	if !testing.expect(t, first != nil && second != nil && mip != nil && first.page != nil) {return}
	testing.expect(t, image_status(a, &ui) == .Ready && image_status(b, &ui) == .Ready && image_status(c, &ui) == .Ready)
	testing.expect(t, first.page == second.page && first.texture == second.texture && first.cell != second.cell)
	testing.expect(t, mip.page == nil && mip.texture != first.texture)
	page, cell := first.page, first.cell
	destroy_image(a, &ui)
	d := images_acquire(&state.images, "small-d", false)
	gpu_store_images(&state.images, &state.renderer, []Image_Decode_Result{{handle = d, surface = fill(200), bytes = 16}})
	slot := gpu_image_slot(&state.renderer, d)
	if !testing.expect(t, slot != nil && slot.page == page && slot.cell == cell) {return}
	testing.expect(t, !gpu_image_ready(&state.renderer, a))
	testing.expect(t, gpu_image_uv(slot, {0, 0, 1, 1}) == [4]f32{1, 1, 3, 3} / f32(IMAGE_ATLAS_SIZE))

	// Read both tile regions: check reuse did not clobber the adjacent tile,
	// and that edge pixels are replicated for linear filtering.
	device := state.renderer.gpu.device
	width :: 32
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .DOWNLOAD, size = width * 4 * 4})
	if !testing.expect(t, transfer != nil) {return}
	defer SDL.ReleaseGPUTransferBuffer(device, transfer)
	command := SDL.AcquireGPUCommandBuffer(device)
	if !testing.expect(t, command != nil) {return}
	pass := SDL.BeginGPUCopyPass(command)
	SDL.DownloadFromGPUTexture(pass, {texture = page.texture, w = width, h = 4, d = 1},
		{transfer_buffer = transfer, pixels_per_row = width, rows_per_layer = 4})
	SDL.EndGPUCopyPass(pass)
	fence := SDL.SubmitGPUCommandBufferAndAcquireFence(command)
	if !testing.expect(t, fence != nil) {return}
	defer SDL.ReleaseGPUFence(device, fence)
	if !testing.expect(t, SDL.WaitForGPUFences(device, true, &fence, 1)) {return}
	pixels := cast([^]u8)SDL.MapGPUTransferBuffer(device, transfer, false)
	if !testing.expect(t, pixels != nil) {return}
	defer SDL.UnmapGPUTransferBuffer(device, transfer)
	for y in 0 ..< 4 {
		for x in 0 ..< 4 {
			i := (y * width + x) * 4
			testing.expect(t, pixels[i] == 200 && pixels[i+64] == 90)
			testing.expect(t, pixels[i+1] == u8(x >= 2) && pixels[i+2] == u8(y >= 2) && pixels[i+3] == 255)
		}
	}
	destroy_image(b, &ui)
	destroy_image(d, &ui)
	testing.expect(t, state.renderer.image_pages[0] == nil)
}

@(test)
invalid_font_sources_preserve_the_default_and_allow_a_valid_load :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	data, read_err := os.read_entire_file("assets/NotoSans-Regular.ttf", context.allocator)
	if !testing.expect(t, read_err == nil) {return}
	defer delete(data)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	first, err := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, err == .None) {return}
	bad_data := [4]u8{0, 1, 2, 3}
	cases := [?]struct{options: Font_Options, expected: Error}{
		{{}, .Invalid_Options},
		{{path = "assets/NotoSans-Regular.ttf", data = bad_data[:]}, .Invalid_Options},
		{{path = "assets/sati-test-missing-font.ttf"}, .Font_Load},
		{{data = bad_data[:]}, .Font_Load},
	}
	for item in cases {
		handle, load_err := load_font(item.options, &ui)
		testing.expect_value(t, handle, FONT_DEFAULT)
		testing.expect_value(t, load_err, item.expected)
		testing.expect_value(t, default_font(&ui), first)
	}
	embedded, embedded_err := load_font({data = data}, &ui)
	testing.expect(t, embedded_err == .None && embedded != FONT_DEFAULT && embedded != first)
	testing.expect_value(t, get_state(&ui).fonts.font_count, u32(2))
}

@(test)
font_table_rejects_overflow_and_keeps_stale_handles_invalid :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	fonts := &get_state(&ui).fonts
	options := Font_Options{path = "assets/NotoSans-Regular.ttf"}
	handles: [FONT_COUNT_MAX]Font
	for &handle, i in handles {
		loaded, err := load_font(options, &ui)
		if !testing.expect(t, err == .None && loaded != FONT_DEFAULT) {return}
		handle = loaded
		testing.expect(t, fonts.font_count == u32(i + 1) && default_font(&ui) == handles[0])
	}
	refused, err := load_font(options, &ui)
	testing.expect(t, refused == FONT_DEFAULT && err == .Font_Table_Full)
	testing.expect(t, fonts.font_count == len(handles) && default_font(&ui) == handles[0])
	for handle in handles {testing.expect(t, font_entry(fonts, handle) != nil)}

	if !testing.expect(t, destroy_font(handles[0], &ui) == .None) {return}
	testing.expect(t, default_font(&ui) == FONT_DEFAULT && fonts.font_count == len(handles) - 1)
	replacement, replacement_err := load_font(options, &ui)
	if !testing.expect(t, replacement_err == .None && replacement != handles[0]) {return}
	testing.expect(t, set_default_font(handles[0], &ui) == .Font_Not_Loaded)
	testing.expect(t, destroy_font(handles[0], &ui) == .Font_Not_Loaded)
	testing.expect(t, fonts.font_count == len(handles) && default_font(&ui) == replacement)
}

@(test)
text_spacing_counts_spaces_and_utf8_clusters :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	font, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, error == .None) {return}
	fonts := &get_state(&ui).fonts
	samples := [?]struct {value: string, gaps, glyphs, last_shift: int}{
		{"A B", 2, 2, 2},
		{"A  B", 3, 2, 3},
		{"é B", 2, 2, 2},
		{"  A", 2, 1, 2},
		{"A  ", 2, 1, 0},
		{"  ", 1, 0, 0},
	}
	for sample in samples {
		plain, plain_ok := font_shape(fonts, u16(font), 22, 1, 0, sample.value, context.allocator)
		spaced, spaced_ok := font_shape(fonts, u16(font), 22, 1, 7, sample.value, context.allocator)
		defer delete(plain.glyphs)
		defer delete(spaced.glyphs)
		if !testing.expect(t, plain_ok && spaced_ok && len(plain.glyphs) == sample.glyphs &&
			len(spaced.glyphs) == sample.glyphs) {return}
		testing.expect(t, spaced.width == plain.width + f32(sample.gaps * 7))
		if sample.glyphs > 0 {
			last := sample.glyphs - 1
			testing.expect(t, spaced.glyphs[last].bounds.x == plain.glyphs[last].bounds.x + f32(sample.last_shift * 7))
		}
	}
}

@(test)
clay_text_wrap_and_alignment_use_shaped_widths :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	font, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, error == .None) {return}
	state := get_state(&ui)
	plain, plain_ok := font_shape(&state.fonts, u16(font), 22, 1, 0, "A B", context.allocator, positions = false)
	spaced, spaced_ok := font_shape(&state.fonts, u16(font), 22, 1, 7, "A B", context.allocator, positions = false)
	if !testing.expect(t, plain_ok && spaced_ok) {return}
	narrow := (plain.width + spaced.width) / 2
	markers: [4]int
	style := Text_Config{font = font, font_size = 22, letter_spacing = 7, line_height = 35}
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 320, height = 300, layout_direction = .TopToBottom}, ui = &ui)
		{
			box({width = spaced.width}, ui = &ui)
			style.user_data = &markers[0]
			text("A B", style, &ui)
		}
		{
			box({width = narrow}, ui = &ui)
			style.user_data = &markers[1]
			text("A B", style, &ui)
		}
		{
			box({width = 160}, ui = &ui)
			style.user_data = &markers[2]
			style.alignment = .Right
			text("A B\nB", style, &ui)
		}
		{
			box({width = narrow}, ui = &ui)
			style.user_data = &markers[3]
			style.alignment = .Left
			style.wrap_mode = .Newlines
			text("A B", style, &ui)
		}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	lines: [4]int
	aligned_top, aligned_right: f32
	for i in 0 ..< commands.length {
		command := CLAY.RenderCommandArray_Get(&commands, i)
		if command.commandType != .Text {continue}
		data := command.renderData.text
		value := string(data.stringContents.chars[:int(data.stringContents.length)])
		run, shaped := font_shape(&state.fonts, data.fontId, data.fontSize, 1, f32(data.letterSpacing),
			value, context.allocator, positions = false)
		testing.expect(t, shaped && command.boundingBox.width == run.width)
		for &marker, index in markers {
			if command.userData != &marker {continue}
			if index == 0 || index == 3 {testing.expect(t, value == "A B")}
			if index == 1 {testing.expect(t, value == (lines[index] == 0 ? "A" : "B"))}
			if index == 2 {
				bounds := command.boundingBox
				if lines[index] == 0 {
					aligned_top, aligned_right = bounds.y, bounds.x + bounds.width
				} else {
					testing.expect(t, bounds.y - aligned_top == 35)
					testing.expect(t, bounds.x + bounds.width == aligned_right)
				}
			}
			lines[index] += 1
		}
	}
	testing.expect(t, lines == [4]int{1, 2, 2, 1})
}

@(test)
clay_no_wrap_keeps_hard_breaks_on_one_line :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {300, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	font, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, error == .None) {return}
	state := get_state(&ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	value :: "A\r\nB\nC"
	no_wrap, explicit_breaks: int
	{
		box({width = 300, height = 200, layout_direction = .TopToBottom}, ui = &ui)
		{
			box({width = 25}, ui = &ui)
			text(value, {font = font, letter_spacing = 7, wrap_mode = .Newlines, user_data = &explicit_breaks}, &ui)
		}
		{
			box({width = 25}, ui = &ui)
			text(value, {font = font, letter_spacing = 7, wrap_mode = .None, user_data = &no_wrap}, &ui)
		}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	scene := &state.layout.hit_scene
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 300, 300},
		scene.clips[:scene.clip_count])) {return}
	expected, shaped := font_shape(&state.fonts, u16(font), 18, 1, 7, "A B C", context.allocator)
	defer delete(expected.glyphs)
	if !testing.expect(t, shaped && frame.command_count == 4) {return}
	last := &frame.commands[3]
	line, is_text := last.data.(Paint_Text)
	if !testing.expect(t, is_text && last.bounds.width == expected.width &&
		len(line.run.glyphs) == len(expected.glyphs)) {return}
	for glyph, i in line.run.glyphs {
		testing.expect(t, glyph.bounds == expected.glyphs[i].bounds)
	}
	plain_count, multiline_count := 0, 0
	for i in 0 ..< commands.length {
		cmd := CLAY.RenderCommandArray_Get(&commands, i)
		if cmd.commandType != .Text {continue}
		data := cmd.renderData.text.stringContents
		contents := string(data.chars[:int(data.length)])
		if cmd.userData == &no_wrap {
			plain_count += 1
			testing.expect(t, contents == value)
		} else if cmd.userData == &explicit_breaks {
			multiline_count += 1
			testing.expect(t, len(contents) == 1)
		}
	}
	testing.expect(t, plain_count == 1 && multiline_count == 3)
}

@(test)
image_decoration_paints_behind_and_above_the_image :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	handle := images_acquire(&state.images, "image-layer-test", false)
	entry := image_entry(&state.images, handle)
	entry.width, entry.height = 200, 100
	fill := Solid_Color{40, 70, 100, 255}
	gradient := gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 0)
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({layout_direction = .TopToBottom}, ui = &ui)
		{box({width = 60, height = 60, image = handle}, ui = &ui)}
		{box({width = 60, height = 60, image = handle, color = fill}, ui = &ui)}
		{
			box({
				width = 60, height = 60, color = gradient, image = handle, image_fit = .Cover, image_focus = {0.5, 0.5},
				corner_radius = 8, border = Border{width = 2, color = fill},
				shadow = shadows({color = fill, blur = 2}, {color = fill, inset = true}),
			}, ui = &ui)
			{box({width = 10, height = 10, color = fill}, ui = &ui)}
		}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	scene := &state.layout.hit_scene
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 320, 200},
		scene.clips[:scene.clip_count]) && frame.command_count == 9) {return}
	plain, plain_ok := frame.commands[0].data.(Paint_Image)
	backdrop, backdrop_ok := frame.commands[1].data.(Paint_Rect)
	over_fill, over_fill_ok := frame.commands[2].data.(Paint_Image)
	outset, outset_ok := frame.commands[3].data.(Paint_Shadow)
	gradient_fill, gradient_ok := frame.commands[4].data.(Paint_Rect)
	cropped, cropped_ok := frame.commands[5].data.(Paint_Image)
	inset, inset_ok := frame.commands[6].data.(Paint_Shadow)
	_, border_ok := frame.commands[7].data.(Paint_Border)
	_, child_ok := frame.commands[8].data.(Paint_Rect)
	testing.expect(t, plain_ok && plain.handle == handle && plain.uv == [4]f32{0, 0, 1, 1})
	testing.expect(t, backdrop_ok && backdrop.fill.solid == fill && over_fill_ok && over_fill.handle == handle)
	testing.expect(t, outset_ok && !outset.inset && gradient_ok && gradient_fill.fill.gradient == 1)
	testing.expect(t, cropped_ok && cropped.handle == handle)
	expected_uv := [4]f32{0.25, 0, 0.75, 1}
	for uv, i in expected_uv {testing.expect(t, abs(cropped.uv[i] - uv) < 0.0001)}
	testing.expect(t, frame.commands[5].radii == [4]f32{8, 8, 8, 8})
	testing.expect(t, inset_ok && inset.inset && border_ok && child_ok)
}

@(test)
floating_clips_keep_attachment_axes_for_paint_and_hit_testing :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 300}}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	clip_id := id("horizontal-clip")
	fill := Solid_Color{20, 40, 60, 255}
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 300, height = 300}, ui = &ui)
		{
			box({width = 80, height = 60, clip = {horizontal = true}}, clip_id, &ui)
			{
				box({width = 70, height = 20, color = fill,
					floating = {attachTo = .Parent, clipTo = .AttachedParent, offset = {40, 100}}},
					"attached", &ui)
				focusable(ui = &ui)
			}
			{
				box({width = 30, height = 30, clip = {vertical = true},
					floating = {attachTo = .Parent, clipTo = .None, offset = {110, 145}}},
					"detached-clip", &ui)
				{
					box({width = 20, height = 20, color = fill}, "detached", &ui)
					focusable(ui = &ui)
				}
			}
		}
		{
			box({width = 60, height = 30, clip = {vertical = true}}, ui = &ui)
			{
				box({width = 40, height = 20, color = fill,
					floating = {attachTo = .ElementWithId, clipTo = .AttachedParent,
						parentId = clip_id.id, offset = {30, 190}}},
					"attached-by-id", &ui)
				focusable(ui = &ui)
			}
		}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	scene := &state.layout.hit_scene
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 320, 300},
		scene.clips[:scene.clip_count]) && frame.command_count == 3) {return}
	horizontal := ui_clip_index(&state.layout, clip_id.id)
	detached := ui_clip_index(&state.layout, id("detached-clip").id)
	testing.expect(t, horizontal != 0 && detached != 0 && scene.clips[detached].parent_index == 0)
	for cmd in frame.commands[:frame.command_count] {
		switch cmd.bounds.y {
		case 100, 190:
			testing.expect(t, cmd.clip == Clip_Rect{0, 0, 80, 300} && cmd.rounded_clip_index == horizontal)
		case 145:
			testing.expect(t, cmd.clip == Clip_Rect{0, 145, 320, 175} && cmd.rounded_clip_index == detached)
		case:
			testing.expect(t, false)
		}
	}
	testing.expect(t, focus_candidate_under_pointer(state, {70, 110}).id == id("attached").id)
	testing.expect(t, focus_candidate_under_pointer(state, {90, 110}).id == 0)
	testing.expect(t, focus_candidate_under_pointer(state, {120, 155}).id == id("detached").id)
	testing.expect(t, focus_candidate_under_pointer(state, {40, 200}).id == id("attached-by-id").id)
}

@(test)
paint_rejects_partial_frames_and_recovers_after_invalid_scopes :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	frame := new(Paint_Frame)
	defer free(frame)
	items := make([]CLAY.RenderCommand, PAINT_COMMAND_CAPACITY + 1)
	defer delete(items)
	for &item in items {
		item.commandType = .Rectangle
		item.boundingBox = {0, 0, 32, 32}
		item.renderData.rectangle.backgroundColor = {15, 30, 45, 255}
	}
	commands := CLAY.ClayArray(CLAY.RenderCommand){i32(len(items)), 0, raw_data(items)}
	geometry: [1]Clip_Geometry
	viewport := Clip_Rect{0, 0, 64, 64}
	capacity := i32(PAINT_COMMAND_CAPACITY)
	for n in ([3]i32{capacity - 1, capacity, capacity + 1}) {
		commands.length = n
		testing.expect(t, ui_paint_build(state, &commands, frame, viewport, geometry[:]) == (n <= capacity))
		testing.expect_value(t, frame.command_count, u32(n <= capacity ? n : 0))
	}

	commands.length = 2
	markers := [?]CLAY.RenderCommandType{.ScissorStart, .ScissorEnd, .OverlayColorStart, .OverlayColorEnd}
	for marker in markers {
		items[1] = {commandType = marker}
		testing.expect(t, !ui_paint_build(state, &commands, frame, viewport, geometry[:]))
		testing.expect_value(t, frame.command_count, u32(0))
	}
	commands.length = 1
	testing.expect(t, ui_paint_build(state, &commands, frame, viewport, geometry[:]))
	if !testing.expect(t, frame.command_count == 1) {return}
	testing.expect(t, frame.commands[0].clip == viewport && frame.commands[0].overlay == PAINT_OVERLAY_NONE)
}

@(test)
paint_scope_stacks_reject_overflow_without_losing_parents :: proc(t: ^testing.T) {
	frame := new(Paint_Frame)
	defer free(frame)
	geometry: [2]Clip_Geometry
	frame.clips = geometry[:]
	build := Paint_Build{
		frame = frame, viewport = {0, 0, 64, 64},
		overlays = {value = PAINT_OVERLAY_NONE},
	}
	for i in 0 ..< CLIP_DEPTH_MAX {
		clip_index: u32 = i == 0 ? 1 : 0
		if !testing.expect(t, paint_clip_start(&build, {0, 0, 32, 32}, {true, true}, clip_index)) {return}
	}
	testing.expect(t, !paint_clip_start(&build, {}, {true, true}, 0))
	for i in 0 ..< CLIP_DEPTH_MAX {
		testing.expect(t, build.clips.depth == u32(CLIP_DEPTH_MAX - i) && build.clips.rounded_index == 1)
		testing.expect(t, paint_clip_end(&build))
	}
	testing.expect(t, !paint_clip_end(&build) && build.clips.depth == 0 && build.clips.rounded_index == 0)
	testing.expect(t, !paint_clip_start(&build, {}, {true, true}, u32(len(geometry))))

	tint := Solid_Color{200, 100, 50, 128}
	for _ in 0 ..< PAINT_OVERLAY_DEPTH_MAX {
		if !testing.expect(t, paint_overlay_start(&build, tint, {})) {return}
	}
	active := build.overlays.value
	testing.expect(t, !paint_overlay_start(&build, tint, {}))
	testing.expect(t, build.overlays.value == active && build.overlays.depth == PAINT_OVERLAY_DEPTH_MAX)
	for _ in 0 ..< PAINT_OVERLAY_DEPTH_MAX {
		testing.expect(t, paint_overlay_end(&build))
	}
	testing.expect(t, !paint_overlay_end(&build) && build.overlays.depth == 0)
	testing.expect(t, build.overlays.value == PAINT_OVERLAY_NONE)
}

@(test)
paint_tables_refuse_new_entries_at_capacity :: proc(t: ^testing.T) {
	frame := new(Paint_Frame)
	defer free(frame)
	build := Paint_Build{frame = frame}
	gradient := gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 0)
	for i in 0 ..< PAINT_GRADIENT_CAPACITY {
		paint := paint_color(&build, gradient, {f32(i), 0, 1, 1})
		if !testing.expect(t, paint.gradient == u32(i + 1)) {return}
	}
	rejected := paint_color(&build, gradient, {-1, 0, 1, 1})
	testing.expect(t, rejected.gradient == 0 && build.failed)
	testing.expect_value(t, frame.gradient_count, u32(PAINT_GRADIENT_CAPACITY))
	testing.expect(t, frame.gradients[0].bounds.x == 0)
	testing.expect(t, frame.gradients[PAINT_GRADIENT_CAPACITY - 1].bounds.x == PAINT_GRADIENT_CAPACITY - 1)
	testing.expect(t, !paint_append(&build, {}))

	frame.gradient_count = 0
	build = {frame = frame, overlays = {value = PAINT_OVERLAY_NONE}}
	if !testing.expect(t, paint_overlay_start(&build, gradient, {0, 0, 16, 16})) {return}
	tint := Solid_Color{255, 255, 255, 128}
	for i in 1 ..< PAINT_OVERLAY_NODE_CAPACITY {
		if !testing.expect(t, paint_overlay_start(&build, tint, {})) {return}
		testing.expect(t, build.overlays.index == u32(i + 1) && frame.overlay_nodes[i].parent == 1)
		testing.expect(t, paint_overlay_end(&build) && build.overlays.index == 1)
	}
	testing.expect(t, !paint_overlay_start(&build, tint, {}))
	testing.expect_value(t, frame.overlay_node_count, u32(PAINT_OVERLAY_NODE_CAPACITY))
	testing.expect(t, frame.overlay_nodes[0].gradient == 1 && build.overlays.index == 1)
}

@(test)
glyph_atlas_rejects_oversized_rects_and_reuses_only_unpinned_pages :: proc(t: ^testing.T) {
	renderer := new(Renderer)
	defer free(renderer)
	renderer.allocator = context.allocator
	defer gpu_shutdown(renderer)
	renderer.atlas.frame_index = 1
	side :: ATLAS_PAGE_SIZE_PX - ATLAS_GAP_PX
	for i in 0 ..< ATLAS_PAGE_CAPACITY {
		page, index := atlas_select_page(renderer, side, side)
		if !testing.expect(t, page != nil && int(index) == i) {return}
		x, y := atlas_reserve_rect(page, side, side)
		testing.expect(t, x == 0 && y == 0 && page.used_height_px == side)
		page.pixels[0] = 255
		_ = atlas_commit_glyph(renderer, {
			font = 1, font_glyph_index = u32(i), pixel_size = 16,
			width = side, height = side, page_index = index,
		})
	}
	blocked, _ := atlas_select_page(renderer, 1, 1)
	testing.expect(t, blocked == nil)
	renderer.atlas.frame_index += 1
	for i in 1 ..< ATLAS_PAGE_CAPACITY {
		testing.expect(t, atlas_lookup_glyph(renderer, 1, u32(i), 16) >= 0)
	}
	too_wide, _ := atlas_select_page(renderer, side + 1, 1)
	too_tall, _ := atlas_select_page(renderer, 1, side + 1)
	testing.expect(t, too_wide == nil && too_tall == nil)
	first := &renderer.atlas.pages[0]
	testing.expect(t, first.glyph_count == 1 && first.pixels[0] == 255)
	reused, index := atlas_select_page(renderer, side, side)
	testing.expect(t, reused == first && index == 0)
	testing.expect(t, first.glyph_count == 0 && first.pixels[0] == 0)
	testing.expect_value(t, atlas_lookup_glyph(renderer, 1, 0, 16), -1)
	for i in 1 ..< ATLAS_PAGE_CAPACITY {
		testing.expect(t, renderer.atlas.pages[i].pixels[0] == 255)
		testing.expect(t, atlas_lookup_glyph(renderer, 1, u32(i), 16) >= 0)
	}
}

@(test)
glyph_table_keeps_pages_used_this_frame_and_reindexes_after_eviction :: proc(t: ^testing.T) {
	renderer := new(Renderer)
	defer free(renderer)
	renderer.atlas.frame_index = 1
	font := Font(1)
	for i in 0 ..< GLYPH_CAPACITY - 1 {
		page_index := u8(i % 2)
		testing.expect_value(t, atlas_commit_glyph(renderer, {
			font = font, font_glyph_index = u32(i), pixel_size = 16, width = 1, page_index = page_index,
		}), i)
	}
	invisible_index := u32(GLYPH_CAPACITY - 1)
	testing.expect_value(t, atlas_commit_glyph(renderer, {
		font = font, font_glyph_index = invisible_index, pixel_size = 16,
	}), GLYPH_CAPACITY - 1)
	fonts: Fonts
	excess := Glyph_Key{font = font, index = u32(GLYPH_CAPACITY), pixel_size = 16}
	testing.expect_value(t, atlas_add_glyph(renderer, &fonts, excess), -1)
	testing.expect_value(t, renderer.atlas.glyph_count, GLYPH_CAPACITY)
	testing.expect_value(t, atlas_lookup_glyph(renderer, font, 0, 16), 0)

	renderer.atlas.frame_index += 1
	// This frame's lookup pins page 1. The older page 0 is now reusable.
	testing.expect_value(t, atlas_lookup_glyph(renderer, font, 1, 16), 1)
	if !testing.expect(t, atlas_evict_page(renderer)) {return}
	testing.expect_value(t, renderer.atlas.pages[0].glyph_count, 0)
	for i in 0 ..< GLYPH_CAPACITY - 1 {
		hit := atlas_lookup_glyph(renderer, font, u32(i), 16)
		testing.expect_value(t, hit, i % 2 == 0 ? -1 : i / 2)
	}
	testing.expect(t, atlas_lookup_glyph(renderer, font, invisible_index, 16) >= 0)
}

when QUAD_INSTANCE_CAPACITY < PAINT_COMMAND_CAPACITY {
	@(test)
	quad_collection_rejects_overflow_then_accepts_next_frame :: proc(t: ^testing.T) {
		renderer := new(Renderer)
		defer free(renderer)
		frame := new(Paint_Frame)
		defer free(frame)
		viewport := Clip_Rect{0, 0, 64, 64}
		geometry: [1]Clip_Geometry
		frame.clips = geometry[:]
		for &command in frame.commands[:QUAD_INSTANCE_CAPACITY + 1] {
			command = {
				bounds = {4, 4, 16, 16}, clip = viewport,
				data = Paint_Rect{fill = {solid = {255, 255, 255, 255}}},
			}
		}
		capacity := QUAD_INSTANCE_CAPACITY
		for count in ([4]int{capacity - 1, capacity, capacity + 1, 1}) {
			renderer.gpu.batch_count = 0
			gpu_begin_batch(renderer, 0)
			frame.command_count = u32(count)
			result := gpu_collect_instances(renderer, frame, viewport, 1)
			testing.expect_value(t, result, count > QUAD_INSTANCE_CAPACITY ? -1 : count)
			testing.expect(t, renderer.gpu.instance_overflow == (count > QUAD_INSTANCE_CAPACITY))
			testing.expect(t, renderer.gpu.batch_count == 1)
			testing.expect_value(t, renderer.gpu.batches[0].instance_count, u32(min(count, QUAD_INSTANCE_CAPACITY)))
		}
	}
}

when QUAD_INSTANCE_CAPACITY > SAMPLER_SLOT_CAPACITY + 1 {
	@(test)
	texture_batch_splits_only_for_a_new_texture_past_capacity :: proc(t: ^testing.T) {
		renderer := new(Renderer)
		defer free(renderer)
		gpu_begin_batch(renderer, 0)
		count := 0
		// Identity tokens only; these pointers never reach SDL or get dereferenced.
		texture_tokens: [SAMPLER_SLOT_CAPACITY + 1]uintptr
		sampler_token: uintptr
		sampler := cast(^SDL.GPUSampler)&sampler_token
		for i in 0 ..< SAMPLER_SLOT_CAPACITY {
			texture := cast(^SDL.GPUTexture)&texture_tokens[i]
			testing.expect_value(t, gpu_sampler_slot(renderer, texture, sampler, u32(count)), i)
			if !testing.expect(t, gpu_append_instance(renderer, {texture_slot = u32(i)}, &count)) {return}
			testing.expect_value(t, renderer.gpu.batch_count, u32(1))
		}
		duplicate := cast(^SDL.GPUTexture)&texture_tokens[0]
		testing.expect_value(t, gpu_sampler_slot(renderer, duplicate, sampler, u32(count)), 0)
		testing.expect_value(t, renderer.gpu.batch_count, u32(1))
		if !testing.expect(t, gpu_append_instance(renderer, {}, &count)) {return}

		new_texture := cast(^SDL.GPUTexture)&texture_tokens[SAMPLER_SLOT_CAPACITY]
		testing.expect_value(t, gpu_sampler_slot(renderer, new_texture, sampler, u32(count)), 0)
		if !testing.expect(t, gpu_append_instance(renderer, {}, &count)) {return}
		testing.expect_value(t, renderer.gpu.batch_count, u32(2))
		first, second := renderer.gpu.batches[0], renderer.gpu.batches[1]
		testing.expect(t, first.instance_count == SAMPLER_SLOT_CAPACITY + 1 && first.textures[0] == duplicate)
		testing.expect(t, second.instance_start_index == first.instance_count && second.instance_count == 1)
		testing.expect(t, second.texture_count == 1 && second.textures[0] == new_texture)
	}
}

@(test)
shared_gradient_domains_and_premultiplication :: proc(t: ^testing.T) {
	gradient := gradient_linear({255, 0, 0, 0}, {0, 0, 255, 255}, 0)
	prepared := gpu_gradient({gradient, {10, 20, 100, 50}}, 2)
	testing.expect(t, prepared.colors[0] == [4]f32{})
	testing.expect(t, prepared.colors[1] == [4]f32{0, 0, 1, 1})
	testing.expect(t, abs(prepared.axis.x * 20 + prepared.axis.z) < 0.00001)
	testing.expect(t, abs(prepared.axis.x * 220 + prepared.axis.z - 1) < 0.00001)

	frame := new(Paint_Frame)
	defer mem.free(frame)
	build := Paint_Build{frame = frame}
	color := paint_color(&build, gradient, {10, 20, 100, 50})
	border, visible := quad_instance_from_ring({10, 20, 100, 50}, {}, {
		color = color, width = {2, 3, 4, 5}, inset = 4,
	}, {}, 1, PAINT_OVERLAY_NONE)
	testing.expect(t, visible && border.gradient_index == color.gradient && border.kind == KIND_RING)
	testing.expect(t, frame.gradients[color.gradient - 1].bounds == Bounds{10, 20, 100, 50})
	shadow, shadow_visible := quad_instance_from_shadow({10, 20, 100, 50}, {},
		{color = color, blur = 20}, {}, 1, PAINT_OVERLAY_NONE)
	testing.expect(t, shadow_visible && shadow.gradient_index == color.gradient)
}

@(test)
wrapped_text_shares_one_gradient :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	_, error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, error == .None) {return}
	state := get_state(&ui)
	gradient := gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 90)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	marker: int
	bounds: Bounds
	visible_lines: int
	viewport_heights := [2]f32{300, 12}
	for viewport_height in viewport_heights {
		if !testing.expect(t, frame_begin(&ui)) {return}
		CLAY.SetLayoutDimensions({300, viewport_height})
		{
			box({width = 100, height = 200}, ui = &ui)
			{box({floating = {attachTo = .Parent}}, ui = &ui)}
			text("One gradient across several wrapped lines.", {
				color = gradient, font_size = 18, wrap_mode = .Words, user_data = &marker,
			}, &ui)
		}
		commands := CLAY.EndLayout(0)
		state.in_frame = false
		ui_hits_resolve(state)
		for i in 0 ..< commands.length {
			command := CLAY.RenderCommandArray_Get(&commands, i)
			if command.commandType == .Text {testing.expect(t, command.userData == &marker)}
		}
		if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 300, viewport_height},
			state.layout.hit_scene.clips[:state.layout.hit_scene.clip_count])) {return}
		if !testing.expect(t, frame.gradient_count == 1) {return}
		text_count := 0
		for command in frame.commands[:frame.command_count] {
			if data, ok := command.data.(Paint_Text); ok {
				text_count += 1
				testing.expect(t, data.color.gradient == 1)
			}
		}
		if viewport_height == 300 {
			visible_lines = text_count
			bounds = frame.gradients[0].bounds
			testing.expect(t, visible_lines > 1 && bounds.height > 18)
		} else {
			testing.expect(t, text_count > 0 && text_count < visible_lines)
			testing.expect(t, frame.gradients[0].bounds == bounds)
		}
	}
}

@(private)
test_gpu_paint_readback :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({width = 64, height = 64}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	renderer := &state.renderer
	font, font_error := load_font({path = "assets/NotoSans-Regular.ttf"}, &ui)
	if !testing.expect(t, font_error == .None) {return}
	run, shaped := font_shape(&state.fonts, u16(font), 12, 1, 0, "H", context.allocator)
	if !testing.expect(t, shaped) {return}
	defer delete(run.glyphs)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	frame.clips = make([]Clip_Geometry, 1)
	defer delete(frame.clips)
	build := Paint_Build{frame = frame, viewport = {0, 0, 64, 64}, overlays = {value = PAINT_OVERLAY_NONE}}
	color := paint_color(&build, gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 0), {0, 0, 64, 64})
	testing.expect(t, paint_append(&build, {bounds = {0, 0, 64, 16}, data = Paint_Rect{fill = color}}))
	testing.expect(t, paint_append(&build, {bounds = {0, 16, 64, 16},
		data = Paint_Border{color = color, width = {2, 2, 2, 2}}}))
	testing.expect(t, paint_append(&build, {bounds = {43, 18, 12, 12},
		data = Paint_Text{color = color, run = run}}))
	testing.expect(t, paint_append(&build, {bounds = {0, 34, 64, 12},
		data = Paint_Shadow{color = color, blur = 2}}))
	tint := gradient_linear({255, 0, 0, 0}, {0, 0, 255, 255}, 0)
	testing.expect(t, paint_overlay_start(&build, Solid_Color{255, 0, 0, 128}, {}))
	testing.expect(t, paint_overlay_start(&build, tint, {0, 48, 64, 16}))
	testing.expect(t, paint_overlay_start(&build, Solid_Color{0, 255, 0, 128}, {}))
	testing.expect(t, paint_append(&build, {bounds = {0, 48, 64, 16},
		data = Paint_Rect{fill = {solid = {0, 0, 0, 128}}}}))
	target := SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = SCENE_COLOR_FORMAT, usage = {.COLOR_TARGET, .SAMPLER},
		width = 64, height = 64, layer_count_or_depth = 1, num_levels = 1, sample_count = ._1,
	})
	if !testing.expect(t, target != nil) {return}
	defer SDL.ReleaseGPUTexture(renderer.gpu.device, target)
	download := SDL.CreateGPUTransferBuffer(renderer.gpu.device, {usage = .DOWNLOAD, size = 64 * 64 * 4})
	if !testing.expect(t, download != nil) {return}
	defer SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, download)
	renderer.gpu.batch_count = 0
	gpu_begin_batch(renderer, 0)
	count := gpu_collect_instances(renderer, frame, {0, 0, 64, 64}, 1, &state.fonts)
	testing.expect(t, count == 5 && renderer.gpu.batch_count == 1)
	command := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	gpu_render_target(renderer, command, target, 64, 64, count, {0, 0, 0, 0})
	copy_pass := SDL.BeginGPUCopyPass(command)
	SDL.DownloadFromGPUTexture(copy_pass, {texture = renderer.gpu.offscreen_texture, w = 64, h = 64, d = 1},
		{transfer_buffer = download, pixels_per_row = 64, rows_per_layer = 64})
	SDL.EndGPUCopyPass(copy_pass)
	fence := SDL.SubmitGPUCommandBufferAndAcquireFence(command)
	if !testing.expect(t, fence != nil) {return}
	defer SDL.ReleaseGPUFence(renderer.gpu.device, fence)
	if !testing.expect(t, SDL.WaitForGPUFences(renderer.gpu.device, true, &fence, 1)) {return}
	pixels := cast([^]u8)SDL.MapGPUTransferBuffer(renderer.gpu.device, download, false)
	if !testing.expect(t, pixels != nil) {return}
	defer SDL.UnmapGPUTransferBuffer(renderer.gpu.device, download)
	encode := proc(v: f64) -> f64 {
		return v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1.0 / 2.4) - 0.055
	}
	rows := [?]int{8, 16, 40}
	columns := [?]int{8, 32, 55}
	for y in rows {
		for x in columns {
			position := (y * 64 + x) * 4
			fraction := (f64(x) + 0.5) / 64
			alpha := f64(pixels[position + 3]) / 255
			testing.expect(t, abs(f64(pixels[position]) - encode((1 - fraction) * alpha) * 255) < 2)
			testing.expect(t, abs(f64(pixels[position + 2]) - encode(fraction * alpha) * 255) < 2)
			testing.expect(t, y == 40 ? alpha > 0.98 : alpha == 1)
		}
	}
	edge := (40 * 64) * 4
	alpha := f64(pixels[edge + 3]) / 255
	testing.expect(t, alpha > 0.4 && alpha < 0.9)
	testing.expect(t, abs(f64(pixels[edge]) - encode((1 - 0.5 / 64) * alpha) * 255) < 2)
	for x in columns {
		position := (56 * 64 + x) * 4
		fraction := (f64(x) + 0.5) / 64
		alpha :: 128.0 / 255.0
		expected := [3]f64{alpha * (1 - fraction) * (1 - alpha), alpha, fraction * (1 - alpha)} * alpha
		for v, channel in expected {
			testing.expect(t, abs(f64(pixels[position + channel]) - encode(v) * 255) < 2)
		}
		testing.expect(t, pixels[position + 3] == 128)
	}
	glyph_pixels := 0
	for y in 18 ..< 30 {
		for x in 42 ..< 57 {
			position := (y * 64 + x) * 4
			alpha := f64(pixels[position + 3]) / 255
			if alpha == 0 {continue}
			glyph_pixels += 1
			fraction := (f64(x) + 0.5) / 64
			testing.expect(t, abs(f64(pixels[position]) - encode((1 - fraction) * alpha) * 255) < 2)
			testing.expect(t, abs(f64(pixels[position + 2]) - encode(fraction * alpha) * 255) < 2)
		}
	}
	testing.expect(t, glyph_pixels > 0)
	testing.expect(t, pixels[(24 * 64 + 32) * 4 + 3] == 0) // Border interior.
}

@(test)
color_union_reaches_box_and_button_paint :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	fill := gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 90)
	config := button_config_default
	config.color = fill
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 200, height = 200, layout_direction = .TopToBottom}, ui = &ui)
		{box({width = 80, height = 30, color = {32, 64, 96, 255}}, ui = &ui)}
		{box({width = 80, height = 30, color = fill}, ui = &ui)}
		{button(config, ui = &ui)}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 200, 200},
		state.layout.hit_scene.clips[:state.layout.hit_scene.clip_count])) {return}
	if !testing.expect(t, frame.command_count == 3) {return}
	rect, is_rect := frame.commands[0].data.(Paint_Rect)
	testing.expect(t, is_rect && rect.fill.solid == Solid_Color{32, 64, 96, 255})
	for i in 1 ..< 3 {
		rect, is_rect := frame.commands[i].data.(Paint_Rect)
		testing.expect(t, is_rect && rect.fill.gradient != 0)
		testing.expect(t, frame.gradients[rect.fill.gradient - 1].value == fill)
	}
}

@(test)
text_accepts_gradient_color :: proc(t: ^testing.T) {
	config := clay_text_config({color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
	testing.expect(t, config.fontSize == 18)
}

@(test)
gradient_overlay_uses_owning_box_and_restores_parent :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	tint := gradient_linear({0, 0, 0, 255}, {255, 255, 255, 0}, 90)
	fill := Solid_Color{40, 80, 120, 128}
	marker: int
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 200, height = 200, layout_direction = .TopToBottom,
			overlay_color = {255, 0, 0, 128}}, ui = &ui)
		{
			box({width = 120, height = 60, overlay_color = tint, user_data = &marker},
				id = "gradient-tint", ui = &ui)
			{box({width = 30, height = 20, color = fill, overlay_color = {0, 0, 255, 128}}, ui = &ui)}
			{box({width = 30, height = 20, color = fill}, ui = &ui)}
		}
		{box({width = 30, height = 20, color = fill}, ui = &ui)}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	element := CLAY.GetElementData(id("gradient-tint"))
	testing.expect(t, element.found)
	for i in 0 ..< commands.length {
		command := CLAY.RenderCommandArray_Get(&commands, i)
		if command.id == id("gradient-tint").id && command.commandType == .OverlayColorStart {
			testing.expect(t, command.userData == &marker)
		}
	}
	frame := new(Paint_Frame)
	defer mem.free(frame)
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 200, 200},
		state.layout.hit_scene.clips[:state.layout.hit_scene.clip_count])) {return}
	if !testing.expect(t, frame.command_count == 3 && frame.gradient_count == 1 &&
		frame.overlay_node_count == 2) {return}
	testing.expect(t, frame.gradients[0] == Paint_Gradient{tint, element.boundingBox})
	testing.expect(t, frame.commands[0].overlay_index == 2 && frame.overlay_nodes[1].parent == 1)
	testing.expect(t, frame.commands[1].overlay_index == 1 && frame.overlay_nodes[0].gradient == 1)
	testing.expect(t, frame.commands[2].overlay_index == 0)
	testing.expect(t, frame.commands[0].overlay == frame.commands[2].overlay)
}

@(test)
border_accepts_gradient_color :: proc(t: ^testing.T) {
	layers := resolve_borders(Border{color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
	testing.expect(t, layers.count == 1)
}

@(test)
shadow_accepts_gradient_color :: proc(t: ^testing.T) {
	layers := resolve_shadows(Shadow{color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
	testing.expect(t, layers.count == 1)
}

@(test)
gradient_stops_reject_nested_gradients :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: gradient stops must be solid colors")
	nested := gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)
	_ = gradient_linear_stops(90, {color = nested, offset = 0}, {color = {255, 255, 255, 255}, offset = 1})
}

@(test)
animation_morphs_and_retargets_gradients :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)

	start := gradient_linear({255, 0, 0, 0}, {0, 255, 0, 255}, 350)
	goal := gradient_linear_stops(10,
		{color = {0, 0, 255, 255}, offset = 0},
		{color = {0, 255, 0, 255}, offset = 0.5},
		{color = {255, 255, 255, 255}, offset = 1},
	)
	solid := Solid_Color{0, 0, 0, 255}
	motion := tween(0.5, .Linear)
	mid: Color
	for i in 0 ..< 5 {
		if !testing.expect(t, frame_begin(&ui)) {return}
		get_state(&ui).anims.dt = i == 2 ? 0 : 0.25
		target: Color = goal
		if i >= 2 {target = solid}
		value := animate(target, motion, id = "color-morph", from = Color(start), ui = &ui)
		switch i {
		case 1:
			mid = value
			gradient, ok := value.(Gradient)
			testing.expect(t, ok && gradient.angle_degrees == 360)
			testing.expect(t, gradient.stops[1].offset == 0.75)
			stop := gradient.stops[0].color
			testing.expect(t, stop.r == 0 && stop.g == 0 && abs(stop.b - 255) < 0.001 && stop.a == 127.5)
		case 2:
			testing.expect(t, value == mid)
		case 3:
			gradient, ok := value.(Gradient)
			testing.expect(t, ok && gradient.stops[0].color.a == 191.25)
		case 4:
			testing.expect(t, value == Color(solid) && !animating(&ui))
		}
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
theme_switches_variants_per_context :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	first, second: Context
	if !testing.expect(t, init({headless = true}, &first) == .None) {return}
	defer deinit(&first)
	if !testing.expect(t, init({headless = true, theme = .Gruvbox, theme_mode = .Light}, &second) == .None) {return}
	defer deinit(&second)

	testing.expect(t, theme_get(&first) == GRUVBOX.dark)
	testing.expect(t, theme_get(&second) == GRUVBOX.light)
	theme_set(.Light, ui = &first)
	testing.expect(t, theme_get(&first) == GRUVBOX.light)
	theme_set(.Gruvbox, ui = &first)
	testing.expect(t, theme_get(&first) == GRUVBOX.light)
	theme_set(.Gruvbox, .Dark, ui = &first)
	testing.expect(t, theme_get(&first) == GRUVBOX.dark)
	testing.expect(t, theme_get(&second) == GRUVBOX.light)
}

@(test)
button_focus_keeps_fill_and_hover_is_instant :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true, layout_size = {320, 200}}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	element := id("themed-button")
	config := button_config_default
	frame := new(Paint_Frame)
	defer mem.free(frame)

	for step in 0 ..< 6 {
		if step == 4 {
			config.motion = INSTANT
			theme_set(.Light, ui = &ui)
		}
		if step == 5 {config.color_focus_border = Solid_Color{}}
		palette := theme_get(&ui)
		if !testing.expect(t, frame_begin(&ui)) {return}
		state.interaction.focus.hovered = {step == 2 ? element.id : 0}
		state.interaction.focus.id = {element.id}
		state.interaction.focus.visible = step != 0
		{button(config, element, &ui)}

		previous := CLAY.GetCurrentContext()
		CLAY.SetCurrentContext(state.layout.clay)
		commands := CLAY.EndLayout(0)
		state.in_frame = false
		ui_hits_resolve(state)
		CLAY.SetCurrentContext(previous)
		scene := &state.layout.hit_scene
		ring_visible := step > 0 && step < 5
		if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 320, 200},
			scene.clips[:scene.clip_count]) && frame.command_count == (ring_visible ? 2 : 1)) {return}
		fill, fill_ok := frame.commands[0].data.(Paint_Rect)
		testing.expect(t, fill_ok && fill.fill.solid == (step == 2 ? palette.color_hovered : palette.color_surface))
		testing.expect(t, frame.commands[0].bounds.width == 160 && frame.commands[0].bounds.height == 44)
		if ring_visible {
			ring, ring_ok := frame.commands[1].data.(Paint_Border)
			testing.expect(t, ring_ok && ring.color.solid == palette.color_focus_border)
		}
	}
}

@(test)
text_defaults_and_gradient_overloads :: proc(t: ^testing.T) {
	defaults := clay_text_config({})
	testing.expect(t, defaults.fontSize == 18)
	testing.expect(t, defaults.textColor == GRUVBOX.dark.color_text)
	large := clay_text_config({font_size = 24})
	testing.expect(t, large.fontSize == 24 && large.textColor == defaults.textColor)
	transparent := clay_text_config({color = Solid_Color{0, 0, 0, 0}})
	testing.expect(t, transparent.textColor == Solid_Color{})

	a := Solid_Color{255, 0, 0, 255}
	b := Solid_Color{0, 0, 255, 255}
	colors := gradient_linear(a, b, 90)
	stops := gradient_linear(90, {color = a, offset = 0}, {color = b, offset = 1})
	testing.expect(t, colors == stops)
	testing.expect(t, stops == gradient_linear_stops(90, {color = a, offset = 0}, {color = b, offset = 1}))
}

@(test)
decoration_shorthand_preserves_layers :: proc(t: ^testing.T) {
	config := Box_Config {
		border = Border{width = all(2), color = {255, 255, 255, 255}},
		shadow = Shadow{blur = 12, color = {0, 0, 0, 128}},
	}
	border_layers := resolve_borders(config.border)
	shadow_layers := resolve_shadows(config.shadow)
	testing.expect(t, border_layers.count == 1 && shadow_layers.count == 1)
	testing.expect(t, resolve_edges(border_layers.items[0].width) == all(Border_Width, 2))
	testing.expect(t, shadow_layers.items[0].blur == 12)
	multiple := Box_Config{
		border = borders(border_layers.items[0], {width = all(3)}),
		shadow = shadows(shadow_layers.items[0], {inset = true}),
	}
	testing.expect(t, resolve_borders(multiple.border).count == 2)
	testing.expect(t, resolve_shadows(multiple.shadow).count == 2)
	testing.expect(t, resolve_borders(Box_Config{}.border).count == 0)
	testing.expect(t, resolve_shadows(Box_Config{}.shadow).count == 0)

	style := Box_Style{
		magic = BOX_STYLE_MAGIC,
		borders = border_layers,
		shadows = shadow_layers,
	}
	frame := new(Paint_Frame)
	defer mem.free(frame)
	build := Paint_Build{frame = frame, viewport = {0, 0, 100, 100}}
	command := CLAY.RenderCommand{
		boundingBox = {0, 0, 100, 100},
		renderData = {custom = {customData = &style}},
	}
	if !testing.expect(t, ui_paint_box(&build, nil, command)) {return}
	if !testing.expect(t, frame.command_count == 2) {return}
	shadow, is_shadow := frame.commands[0].data.(Paint_Shadow)
	border, is_border := frame.commands[1].data.(Paint_Border)
	testing.expect(t, is_shadow && shadow.blur == 12 && shadow.color.solid == Solid_Color{0, 0, 0, 128})
	testing.expect(t, is_border && border.width == Paint_Width{2, 2, 2, 2} &&
		border.color.solid == Solid_Color{255, 255, 255, 255})
}

@(test)
numeric_layout_sizes :: proc(t: ^testing.T) {
	same := proc(a, b: CLAY.Sizing) -> bool {
		a_axes := [2]CLAY.SizingAxis{a.width, a.height}
		b_axes := [2]CLAY.SizingAxis{b.width, b.height}
		for axis, i in a_axes {
			other := b_axes[i]
			if axis.type != other.type {return false}
			if axis.type == .Percent {
				if axis.constraints.sizePercent != other.constraints.sizePercent {return false}
			} else if axis.constraints.sizeMinMax != other.constraints.sizeMinMax {
				return false
			}
		}
		return true
	}
	testing.expect(t, same(clay_sizing(Sizing{}), CLAY.Sizing{CLAY.SizingFit(), CLAY.SizingFit()}))
	width: int = 120
	height: f32 = 44.5
	numeric := clay_element({width = width, height = height})
	testing.expect(t, same(numeric.layout.sizing, CLAY.Sizing{CLAY.SizingFixed(120), CLAY.SizingFixed(44.5)}))
	testing.expect(t, same(clay_sizing({width = -1, height = -1.0}),
		CLAY.Sizing{CLAY.SizingGrow(), CLAY.SizingGrow()}))
	testing.expect(t, same(clay_sizing({width = -5, height = -0.5}),
		CLAY.Sizing{CLAY.SizingGrow(), CLAY.SizingGrow()}))
	testing.expect(t, same(clay_sizing({width = 0, height = 0.0}),
		CLAY.Sizing{CLAY.SizingFixed(0), CLAY.SizingFixed(0)}))
	testing.expect(t, same(clay_sizing({width = grow(20, 200), height = percent(0.5)}),
		CLAY.Sizing{CLAY.SizingGrow({20, 200}), CLAY.SizingPercent(0.5)}))
	testing.expect(t, same(clay_sizing({width = fit(10, 100), height = fixed(32)}),
		CLAY.Sizing{CLAY.SizingFit({10, 100}), CLAY.SizingFixed(32)}))
}

@(test)
numeric_sizes_reach_layout :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 200, height = 100, layout_direction = .LeftToRight}, ui = &ui)
		{box({width = 50.5, height = -1}, id = "numeric-fixed", ui = &ui)}
		{box({width = -1, height = -1}, id = "numeric-grow", ui = &ui)}
	}
	if !testing.expect(t, frame_end(&ui)) {return}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(get_state(&ui).layout.clay)
	defer CLAY.SetCurrentContext(previous)
	fixed_data := CLAY.GetElementData(id("numeric-fixed"))
	grow_data := CLAY.GetElementData(id("numeric-grow"))
	testing.expect(t, fixed_data.found && fixed_data.boundingBox.width == 50.5 && fixed_data.boundingBox.height == 100)
	testing.expect(t, grow_data.found && grow_data.boundingBox.width == 149.5 && grow_data.boundingBox.height == 100)
}

@(test)
scalar_border_widths :: proc(t: ^testing.T) {
	pixels: int = 2
	fraction: f32 = 1.5
	layers := borders(
		{width = 3},
		{width = pixels},
		{width = fraction},
		{width = {left = 1, top = 2, right = 3, bottom = 4}},
		{width = all(5)},
	)
	testing.expect(t, resolve_edges(layers.items[0].width) == all(Border_Width, 3))
	testing.expect(t, resolve_edges(layers.items[1].width) == all(Border_Width, 2))
	testing.expect(t, resolve_edges(layers.items[2].width) == all(Border_Width, 1.5))
	testing.expect(t, resolve_edges(layers.items[3].width) == Border_Width{1, 2, 3, 4})
	testing.expect(t, resolve_edges(layers.items[4].width) == all(Border_Width, 5))
}

@(test)
uniform_edges :: proc(t: ^testing.T) {
	element := clay_element({
		padding = 12,
		corner_radius = 4.5,
		border = {width = all(2)},
	})
	testing.expect(t, element.layout.padding == Padding{12, 12, 12, 12})
	testing.expect(t, element.cornerRadius == Corner_Radius{4.5, 4.5, 4.5, 4.5})
	testing.expect(t, element.border.width == Clay_Border_Width{})
	testing.expect(t, resolve_edges(resolve_borders(Box_Config{border = {width = all(2)}}.border).items[0].width) ==
		Border_Width{2, 2, 2, 2})

	rings := borders(
		{width = all(1.5)},
		{width = Border_Width{left = 2, bottom = 3}},
	)
	testing.expect(t, resolve_edges(rings.items[0].width) == Border_Width{1.5, 1.5, 1.5, 1.5})
	testing.expect(t, resolve_edges(rings.items[1].width) == Border_Width{left = 2, bottom = 3})
	testing.expect(t, all(Padding, 12) == element.layout.padding)
}

@(test)
animation_overloads_share_one_api_without_sharing_tracks :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)

	track := id("animation-overloads")
	motion := Motion{duration = 0.5, ease = .Linear}
	testing.expect(t, motion == tween(0.5, .Linear))
	testing.expect(t, Motion{duration = 0.5} == spring(0.5))

	for i in 0 ..< 3 {
		if !testing.expect(t, frame_begin(&ui)) {return}
		get_state(&ui).anims.dt = 0.25
		progress := f32(i) * 0.5
		on := animate(true, motion, id = track, from = 0, ui = &ui)
		off := animate(false, motion, id = track, ui = &ui)
		scalar := animate(4, motion, id = track, from = 0, ui = &ui)
		vector := animate([1]f32{8}, motion, id = track, from = [1]f32{2}, ui = &ui)
		color: Color = Solid_Color{8, 4, 2, 1}
		animated_color := animate(color, motion, id = track, from = Color(Solid_Color{}), ui = &ui)
		testing.expect(t, solid_color(animated_color, "expected solid") == Solid_Color{8, 4, 2, 1} * progress)
		testing.expect(t, on == progress && off == 0)
		testing.expect(t, scalar == 4 * progress && vector[0] == 2 + 6 * progress)
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
automatic_ids_route_to_the_right_element :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	element_ids: [3]u32

	for frame in 0 ..< 3 {
		if frame > 0 {
			center := test_element_center(state, element_ids[frame])
			input_push(&state.interaction, {kind = .Pointer_Down, position = center, click_count = 1})
			input_push(&state.interaction, {kind = .Pointer_Up, position = center})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		testing.expect(t, !pointer_hovered(ui = &ui) && !pointer_clicked(ui = &ui))
		testing.expect(t, interaction(ui = &ui) == Interaction_State{})
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			first := button("Same label", ui = &ui)
			second := button("Same label", ui = &ui)
			testing.expect(t, !first && second == (frame == 1))
			{
				box({width = fixed(80), height = fixed(44)}, ui = &ui)
				focusable(ui = &ui)
				testing.expect(t, pointer_pressed(ui = &ui) == (frame == 2))
				testing.expect(t, pointer_clicked(ui = &ui) == (frame == 2))
				snapshot := interaction(ui = &ui)
				testing.expect(t, snapshot.pressed == pointer_pressed(ui = &ui))
				testing.expect(t, snapshot.clicked == pointer_clicked(ui = &ui))
				testing.expect(t, snapshot.held == pointer_held(ui = &ui))
				testing.expect(t, snapshot.hovered == pointer_hovered(ui = &ui))
				testing.expect(t, snapshot.focused == keyboard_focused(ui = &ui))
				testing.expect(t, snapshot.drag_delta == pointer_drag_delta(ui = &ui))
				text("Default text", ui = &ui)
			}
			for i in 0 ..< 2 {
				box({}, ui = &ui)
				// Same animation call site, separate anonymous elements.
				testing.expect(t, animate(f32(i), ui = &ui) == f32(i))
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		scene := &state.layout.hit_scene
		if !testing.expect(t, scene.entry_count == 3) {return}
		for entry, i in scene.entries[:scene.entry_count] {
			if frame == 0 {
				element_ids[i] = entry.id.id
			} else {
				testing.expect(t, entry.id.id == element_ids[i])
			}
		}
		testing.expect(t, element_ids[0] != element_ids[1] && element_ids[1] != element_ids[2])
	}
}

@(test)
string_ids_match_prebuilt_ids :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	draft := id("save-draft")
	indexed := id("save", 7)
	motion := tween(0.5, .Linear)

	for frame in 0 ..< 2 {
		if frame == 1 {
			center := test_element_center(state, draft.id)
			input_push(&state.interaction, {kind = .Pointer_Down, position = center, click_count = 1})
			input_push(&state.interaction, {kind = .Pointer_Up, position = center})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		state.anims.dt = 0.25
		arg: ID = "save-draft"
		if frame == 1 {arg = draft}
		testing.expect(t, animate(true, motion, id = arg, from = 0, ui = &ui) == f32(frame) * 0.5)
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			clicked := button(frame == 0 ? "Save" : "Saving…", id = "save-draft", ui = &ui)
			testing.expect(t, clicked == (frame == 1))
			testing.expect(t, !button("Save", id = indexed, ui = &ui))
			testing.expect(t, pointer_clicked("save-draft", ui = &ui) == clicked)
			testing.expect(t, pointer_clicked(draft, ui = &ui) == clicked)
			testing.expect(t, interaction("save-draft", ui = &ui).clicked == clicked)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		scene := &state.layout.hit_scene
		if !testing.expect(t, scene.entry_count == 2) {return}
		testing.expect(t, scene.entries[0].id.id == draft.id && scene.entries[1].id.id == indexed.id)
	}
}

@(test)
animation_delay_and_idle :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 1, count = 1}
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear, delay = 0.125)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	testing.expect(t, table.active) // An entrance must schedule its next frame.

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 2)
	testing.expect(t, table.active)

	anim_begin_frame(&table, 0.375)
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	testing.expect(t, !table.active)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	testing.expect(t, !table.active)
}

@(test)
animation_retarget_and_duplicate_sample :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 2, count = 1}
	a := [4]f32{8, 0, 0, 0}
	b := [4]f32{16, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, a, INSTANT, {}) == a)
	testing.expect(t, !table.active)

	anim_begin_frame(&table, 4) // Idle time before a new request doesn't age that request.
	testing.expect(t, anim_update(&table, key, b, motion, {}) == a)
	testing.expect(t, anim_update(&table, key, a, INSTANT, {}) == a)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {})[0] == 12)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {})[0] == 10)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {}) == a)
	testing.expect(t, !table.active)
}

@(test)
animation_tracks_are_independent_and_reenter :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 3, count = 1}
	other := key
	other.salt = ANIM_CAPACITY // Same hash bucket, different track.
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 0)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	testing.expect(t, anim_update(&table, other, goal, INSTANT, {}) == goal)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 4)
	anim_begin_frame(&table, 0.25) // Neither track is declared this frame.
	testing.expect(t, !table.active)
	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
}

@(test)
animation_probe_overflow_preserves_existing_tracks :: proc(t: ^testing.T) {
	table := Anim_Table{overflowed = true} // Suppress the expected overflow warning.
	key := Anim_Key{id = 4, count = 1}
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 0)
	for i in 0 ..< ANIM_PROBE_MAX {
		key.salt = u32(i * ANIM_CAPACITY)
		testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	}
	key.salt = ANIM_PROBE_MAX * ANIM_CAPACITY
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	key.salt = 0
	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 4)
}

@(test)
animation_springs_keep_velocity_and_stay_finite :: proc(t: ^testing.T) {
	damping_ratios := [?]f64{0.7, 1, 2}
	for damping in damping_ratios {
		d, v: f32 = -10, 12
		split_d, split_v := d, v
		spring_advance(&d, &v, 20, damping, 0.125)
		spring_advance(&split_d, &split_v, 20, damping, 0.0625)
		spring_advance(&split_d, &split_v, 20, damping, 0.0625)
		testing.expect(t, abs(d - split_d) < 0.0001 && abs(v - split_v) < 0.0001)
	}
	d, v: f32 = -1, 1
	spring_advance(&d, &v, 6000, 10, 0.1)
	testing.expect(t, abs(d) < 0.005 && abs(v) < 0.005)

	slot := Anim_Slot{key = {count = 1}, value = {2, 0, 0, 0}, velocity = {12, 0, 0, 0}}
	anim_retarget(&slot, {}, spring(0.5))
	testing.expect(t, slot.velocity[0] == 12)
	anim_step(&slot, 0.001)
	testing.expect(t, slot.value[0] > 2) // It keeps moving briefly before turning around.
}

@(test)
nested_focus_clips_survive_until_next_frame :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) { return }
	defer deinit(&ui)
	if !testing.expect(t, frame_begin(&ui)) { return }
	{
		box({width = fixed(180), height = fixed(80), clip = {horizontal = true, vertical = true},
		     corner_radius = all(16)}, id("outer"), &ui)
		{
			box({width = grow(), height = grow()}, ui = &ui)
			{
				box({width = grow(), height = grow(), clip = {vertical = true}}, id("inner"), &ui)
				{button(id = id("nested"), ui = &ui)}
			}
		}
		{button(id = id("outer_sibling"), ui = &ui)}
	}
	{button(id = id("unclipped"), ui = &ui)}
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
	testing.expect(t, gradient.stops[0].color == Solid_Color{255, 196, 64, 255})
	testing.expect(t, gradient.stops[1].color == Solid_Color{255, 80, 80, 255})
	testing.expect(t, gradient.stops[2].color == Solid_Color{64, 200, 120, 255})
	testing.expect(t, gradient.stops[3].color == Solid_Color{104, 40, 148, 255})

	prepared := gpu_gradient({value = gradient, bounds = {10, 20, 100, 50}}, 1)
	for stop, i in gradient.stops {
		color := paint_color_linear(stop.color)
		testing.expect(t, prepared.colors[i] == [4]f32{color.r * color.a, color.g * color.a, color.b * color.a, color.a})
	}
	testing.expect(t, prepared.axis.w == 4)
	testing.expect(t, prepared.offsets == [4]f32{0, 0.5, 0.5, 1})

	// Image handles are stable for a live path/mipmap pair.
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
	testing.expect(t, scene.entries[0] == Hit_Entry{id = {id("nested").id}, clip_index = 2, cursor = .Pointer})
	testing.expect(t, scene.entries[1] == Hit_Entry{id = {id("outer_sibling").id}, clip_index = 1, cursor = .Pointer})
	testing.expect(t, scene.entries[2] == Hit_Entry{id = {id("unclipped").id}, cursor = .Pointer})

	// Keyboard routing happens before the now-empty declaration list replaces the old one.
	input_push(&state.interaction, {kind = .Key_Down, scancode = .TAB})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == id("nested").id)
	testing.expect(t, frame_end(&ui))
	testing.expect(t, scene.entry_count == 0 && scene.clip_count == 1)

	// Removing the focused control clears focus and any pending activation.
	nested := id("nested")
	testing.expect(t, !state.interaction.focus.visible)
	testing.expect(t, !keyboard_focused(nested, &ui))
	if !testing.expect(t, frame_begin(&ui)) { return }
	{ button(id = nested, ui = &ui) }
	focus_set(nested, ui = &ui)
	if !testing.expect(t, frame_end(&ui)) { return }

	center := test_element_center(state, nested.id)
	input_push(&state.interaction, {
		kind = .Pointer_Down, position = center, click_count = 1,
	})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == nested.id)
	testing.expect(t, !state.interaction.focus.visible)
	testing.expect(t, !keyboard_focused(nested, &ui))
	{ button(id = nested, ui = &ui) }
	testing.expect(t, frame_end(&ui))

	// Dragging beyond the click slop keeps delivering motion to the press owner,
	// including release outside its bounds, but never later unpressed motion.
	input_push(&state.interaction, {kind = .Pointer_Move, position = center + [2]f32{9, 0}})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{9, 0})
	{ button(id = nested, ui = &ui) }
	if !testing.expect(t, frame_end(&ui)) { return }
	input_push(&state.interaction, {kind = .Pointer_Up, position = center + [2]f32{200, 4}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = center})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{191, 4})
	testing.expect(t, !pointer_clicked(nested, ui = &ui))
	if !testing.expect(t, frame_end(&ui)) { return }

	// Unhandled key releases must not consume queue slots.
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
