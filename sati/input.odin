package sati

import SDL "vendor/sdl3"

Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Key_Down,
	Key_Up,
	Wheel,
	Window_Focus,
}

Input_Event :: struct {
	kind:        Input_Event_Kind,
	position:    [2]f32,
	scancode:    SDL.Scancode,
	modifiers:   SDL.Keymod,
	repeat:      bool,
	click_count: u8,
	focused:     bool,
	wheel_delta: [2]f32,
	target:      Element_ID,
	consumed:    bool,
}

Key :: enum u8 {
	Left,
	Right,
	Up,
	Down,
	Home,
	End,
	Escape,
}

@(private)
key_scancode :: proc(key: Key) -> SDL.Scancode {
	switch key {
	case .Left:   return .LEFT
	case .Right:  return .RIGHT
	case .Up:     return .UP
	case .Down:   return .DOWN
	case .Home:   return .HOME
	case .End:    return .END
	case .Escape: return .ESCAPE
	}
	unreachable()
}

Element_ID :: struct {
	id: u64,
}

@(private)
Pointer_State :: struct {
	position: [2]f32,
	down:     bool,
}

Input :: struct {
	events:         [dynamic]Input_Event,
	window_focused: bool,
	cancel_pending: bool,
	pointer:        Pointer_State,
}

Input_Registrations :: struct {
	targets:            [dynamic]Interaction_Target,
	target_index_by_id: map[Element_ID]int,
	active_scope_id:    Element_ID,
}

Interaction :: struct {
	using registrations:   Input_Registrations,
	input:                 Input,
	focus:                 Focus,
	registration_failed:   bool,
	hovered_target_id:     Element_ID,
	results:               map[Element_ID]Interaction_Result,
	results_failed:        bool,
	pointer_gesture:       Pointer_Gesture,
	registration_scope_id: Element_ID,
	focus_before_scope:    Element_ID,
}

Focus_Scope :: struct {
	previous, id: Element_ID,
}

Activation_Trigger :: enum u8 {
	Default,
	Press,
	Release,
}

Interaction_Config :: struct {
	activate_on:  Activation_Trigger,
	click_count:  u8,
	keep_focus:   bool,
	disabled:     bool,
	pointer_only: bool,
}

@(private)
Interaction_Target :: struct {
	using config: Interaction_Config,
	id:           Element_ID,
	clip_index:   u32,
	scope:        Element_ID,
}

@(private)
Activation_Key :: enum u8 {
	None,
	Enter,
	Keypad_Enter,
	Space,
}

Focus :: struct {
	id:             Element_ID,
	visible:        bool,
	release_owners: [Activation_Key]Element_ID,
}

@(private)
Pointer_Gesture :: struct {
	captured_target_id:             Element_ID,
	origin:                         [2]f32,
	anchor:                         [2]f32,
	cancelled, activate_on_release: bool,
	click_count:                    u8,
	last_clicked:                   Element_ID,
	last_click_count:               u8,
}

@(private)
Interaction_Result :: struct {
	press_count, click_count: u8,
	activated:                bool,
	capture_active:           bool,
	press_origin:             [2]f32,
	capture_position:         [2]f32,
	capture_anchor:           [2]f32,
}

Response :: struct {
	hovered, pressed, held, activated, focused, captured: bool,
	dragging:                                             bool,
	press_count, click_count:                             u8,
	press_origin:                                         [2]f32,
	pointer_position:                                     [2]f32,
}

@(private)
WHEEL_UNITS_PER_TICK: f32 = 10

set_scroll_step :: proc(step: f32) {
	WHEEL_UNITS_PER_TICK = max(step, 0)
}

@(private)
wheel_delta_units :: proc(ticks: f32, axis: int) -> f32 {
	units := ticks * WHEEL_UNITS_PER_TICK
	return axis == 0 ? -units : units
}

wheel_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	for event in input.events {
		if event.kind != .Wheel {continue}
		clip := scroll_target_clip(state, event.position)
		for ticks, axis in event.wheel_delta {
			if ticks != 0 {
				scroll_axis(&state.layout, clip, event.position, axis, wheel_delta_units(ticks, axis))
			}
		}
	}
}

@(private)
Pointer_Hits :: struct {
	frame:      ^Layout,
	position:   [2]f32,
	remaining:  int,
	paint_root: int,
	root_hit:   bool,
}

@(private)
pointer_hits :: proc(frame: ^Layout, position: [2]f32) -> Pointer_Hits {
	if position.x < 0 || position.y < 0 ||
	   position.x >= frame.completed.viewport.x || position.y >= frame.completed.viewport.y {return {}}
	return {frame = frame, position = position, remaining = len(frame.completed.order)}
}

@(private)
next_pointer_hit :: proc(hits: ^Pointer_Hits) -> ^Element {
	frame := hits.frame
	for hits.remaining > 0 {
		hits.remaining -= 1
		index := frame.completed.order[hits.remaining]
		element := &frame.completed.elements[index]
		if element.paint_root != hits.paint_root {
			hits.paint_root = element.paint_root
			hits.root_hit = false
		}
		contains_pointer := frame_contains(frame, index, hits.position)
		hits.root_hit |= contains_pointer
		if contains_pointer && element.pointer_blocker {hits.remaining = 0}
		if element.rules.attachment.active {
			if hits.root_hit && element.pointer_blocker {hits.remaining = 0}
		}
		if contains_pointer {return element}
	}
	return nil
}

@(private)
scroll_target_clip :: proc(state: ^State, position: [2]f32) -> u32 {
	frame := &state.layout
	clips := frame.completed.clips[:]
	hits := pointer_hits(frame, position)
	for element := next_pointer_hit(&hits); element != nil; element = next_pointer_hit(&hits) {
		if element.clip_index != element.parent_clip &&
		   !clip_contains_point(frame.completed.clips[element.clip_index], position) {continue}
		clip := element.clip_index
		for clip != 0 && u64(clip) < u64(len(clips)) {
			entry := clips[clip]
			if scroll_viewport_contains(clips, clip, position) {
				_, limit := scroll_geometry(completed_element(frame, entry.element_id))
				if limit != {} {return clip}
			}
			if entry.parent_index >= clip {break}
			clip = entry.parent_index
		}
	}
	return 0
}

get_target_at_pointer :: proc(state: ^State, position: [2]f32) -> (Element_ID, ^Interaction_Target) {
	if state.layout.geometry_stale {return {}, nil}
	frame := &state.layout
	hits := pointer_hits(frame, position)
	for element := next_pointer_hit(&hits); element != nil; element = next_pointer_hit(&hits) {
		if element.clip_index != element.parent_clip &&
		   !clip_contains_point(frame.completed.clips[element.clip_index], position) {continue}
		index := element.target_index - 1
		if index < 0 || index >= len(state.interaction.targets) {continue}
		entry := &state.interaction.targets[index]
		if !is_target_in_scope(&state.interaction, entry) {continue}
		if !entry.disabled {return entry.id, entry}
	}
	return {}, nil
}

route_window_event :: proc(event: ^SDL.Event) {
	#partial switch event.type {
	case .QUIT:
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested {handle_event(event, state.ctx)}
		}
		return
	}
	window := SDL.GetWindowFromEvent(event^)
	if window == nil {return}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.platform_window == window {
			if !state.close_requested {handle_event(event, state.ctx)}
			return
		}
	}
}

handle_event :: proc(event: ^SDL.Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil ||
	   state.is_frame_open ||
	   state.is_frame_prepared ||
	   event == nil ||
	   !state.headless && !SDL.IsMainThread() {
		log_error(
			"Sati: cannot feed event",
			"missing event or context, or a frame is prepared or open",
			"feed events between frames",
		)
		return
	}
	if !state.headless &&
	   frame_wake_event != 0 &&
	   u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		if event.user.windowID == state.window_id {state.redraw_frames = max(state.redraw_frames, 1)}
		return
	}
	if !state.headless &&
	   event.type >= .WINDOW_FIRST &&
	   event.type <= .WINDOW_LAST &&
	   event.window.windowID == state.window_id {
		request_frame(ctx)
		pointer := &state.interaction.input.pointer
		if event.type == .WINDOW_MOUSE_LEAVE && !pointer.down {
			pointer.position = {-1, -1}
		} else if event.type == .WINDOW_MOUSE_ENTER && SDL.GetMouseFocus() == state.platform_window {
			_ = SDL.GetMouseState(&pointer.position.x, &pointer.position.y)
		}
	}
	if !state.headless && event.type != .QUIT {
		window_id: SDL.WindowID
		#partial switch event.type {
		case .KEY_DOWN, .KEY_UP:
			window_id = event.key.windowID
		case .MOUSE_MOTION:
			window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
			window_id = event.button.windowID
		case .MOUSE_WHEEL:
			window_id = event.wheel.windowID
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_CLOSE_REQUESTED:
			window_id = event.window.windowID
		case:
			return
		}
		if window_id != state.window_id {return}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.close_requested = true

	case .KEY_DOWN:
		input_push(&state.interaction, {
			kind      = .Key_Down,
			scancode  = event.key.scancode,
			modifiers = event.key.mod,
			repeat    = event.key.repeat,
		})

	case .KEY_UP:
		if activation_key(event.key.scancode) != .None {
			input_push(&state.interaction, {kind = .Key_Up, scancode = event.key.scancode})
		}

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID {return}
		state.interaction.input.pointer.position = {event.motion.x, event.motion.y}
		input_push(&state.interaction, {
			kind     = .Pointer_Move,
			position = state.interaction.input.pointer.position,
		})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID {return}
		if event.button.button != SDL.BUTTON_LEFT {return}
		state.interaction.input.pointer.position = {event.button.x, event.button.y}
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		state.interaction.input.pointer.down = kind == .Pointer_Down
		if !state.headless {
			_ = SDL.CaptureMouse(kind == .Pointer_Down)
		}
		input_push(&state.interaction, {
			kind        = kind,
			position    = state.interaction.input.pointer.position,
			click_count = event.button.clicks,
		})

	case .MOUSE_WHEEL:
		if event.wheel.which == SDL.TOUCH_MOUSEID {return}
		direction: f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := [2]f32{event.wheel.x, event.wheel.y} * direction
		if delta != {} {
			input_push(&state.interaction, {
				kind        = .Wheel,
				wheel_delta = delta,
				position    = {event.wheel.mouse_x, event.wheel.mouse_y},
			})
		}

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		if event.type == .WINDOW_FOCUS_LOST {
			state.interaction.input.pointer.down = false
			if !state.headless {
				_ = SDL.CaptureMouse(false)
			}
		}
		input_push(&state.interaction, {
			kind    = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})
	}
}

input_reset_batch :: proc(input: ^Input) {
	clear(&input.events)
}

@(private)
input_cancel_batch :: proc(input: ^Input) {
	input_reset_batch(input)
	input.cancel_pending = true
	log_error(
		"Sati: input batch canceled",
		"event storage exhausted",
		"the batch was dropped and capture will be released",
	)
}

input_push :: proc(interaction: ^Interaction, event: Input_Event) {
	input := &interaction.input
	if input.cancel_pending {return}
	if event.kind == .Pointer_Move && len(input.events) != 0 {
		last := input.events[len(input.events) - 1]
		if last.kind == .Pointer_Move && last.position == event.position {return}
	}
	if _, err := append(&input.events, event); err != nil {
		input_cancel_batch(input)
	}
}

input_discard_pointer :: proc(interaction: ^Interaction) {
	input := &interaction.input
	write := 0
	for event in input.events {
		#partial switch event.kind {
		case .Pointer_Down, .Pointer_Up, .Pointer_Move, .Wheel:
			continue
		}
		input.events[write] = event
		write += 1
	}
	resize(&input.events, write)
	interaction.pointer_gesture = {}
	input.pointer.down = false
}

route_input_events :: proc(state: ^State) -> bool {
	interaction := &state.interaction
	gesture := &interaction.pointer_gesture
	clear(&interaction.results)
	interaction.results_failed = false
	if interaction.input.cancel_pending {
		interaction.focus.release_owners = {}
		gesture^ = {}
		interaction.input.pointer.down = false
		interaction.input.cancel_pending = false
	}
	if keyboard_activation_held(&interaction.focus, interaction.focus.id) &&
	   get_target_index(interaction, interaction.focus.id) < 0 {
		interaction.focus.release_owners = {}
	}

	for event_index in 0 ..< len(interaction.input.events) {
		event := &interaction.input.events[event_index]
		switch event.kind {
		case .Key_Down:
			route_key_down(interaction, event, focused_target(interaction))

		case .Key_Up:
			if key := activation_key(event.scancode); key != .None {
				owner := interaction.focus.release_owners[key]
				interaction.focus.release_owners[key] = {}
				if owner.id != 0 && owner == interaction.focus.id {
					if result := get_or_add_result(interaction, owner); result != nil {
						result.activated = true
					}
				}
			}

		case .Pointer_Down:
			interaction.input.pointer.position = event.position
			interaction.input.pointer.down = true
			target, entry := get_target_at_pointer(state, event.position)
			route_pointer_down(interaction, target, entry, event.position, event.click_count)

		case .Pointer_Move:
			interaction.input.pointer.position = event.position
			if gesture.captured_target_id.id != 0 && !gesture.cancelled {
				if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
					result.capture_active = true
					result.press_origin = gesture.origin
					result.capture_position = event.position
					result.capture_anchor = gesture.anchor
				}
			}

		case .Pointer_Up:
			interaction.input.pointer.position = event.position
			interaction.input.pointer.down = false
			if gesture.captured_target_id.id != 0 && !gesture.cancelled {
				if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
					result.capture_active = true
					result.press_origin = gesture.origin
					result.capture_position = event.position
					result.capture_anchor = gesture.anchor
				}
			}
			target: Element_ID
			if gesture.captured_target_id.id != 0 && !gesture.cancelled {
				target, _ = get_target_at_pointer(state, event.position)
			}
			route_pointer_up(interaction, target)

		case .Window_Focus:
			if !event.focused {
				interaction.focus.release_owners = {}
				gesture.captured_target_id = {}
				gesture.anchor = {}
				gesture.last_clicked = {}
			}

		case .Wheel:
		}
		if interaction.results_failed {
			input_cancel_batch(&interaction.input)
			return false
		}
	}
	return true
}

@(private)
KEY_SHORTCUT_MODIFIERS :: SDL.KMOD_CTRL | SDL.KMOD_ALT | SDL.KMOD_GUI

@(private)
activation_key :: proc(scancode: SDL.Scancode) -> Activation_Key {
	#partial switch scancode {
	case .RETURN:
		return .Enter
	case .KP_ENTER:
		return .Keypad_Enter
	case .SPACE:
		return .Space
	}
	return .None
}

@(private)
route_key_down :: proc(
	interaction: ^Interaction,
	event: ^Input_Event,
	target: ^Interaction_Target,
) {
	if event.scancode == .TAB && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		if !event.repeat {focus_step(interaction, event.modifiers)}
		return
	}
	if event.scancode == .ESCAPE && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		if interaction.active_scope_id.id != 0 {
			event.target = interaction.active_scope_id
			return
		}
		if target != nil && !target.pointer_only {
			event.target = interaction.focus.id
		}
		return
	}
	if target == nil || target.pointer_only || event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {return}
	#partial switch event.scancode {
	case .LEFT, .RIGHT, .UP, .DOWN, .HOME, .END:
		event.target = interaction.focus.id
		interaction.focus.visible = true
		return
	}
	key := activation_key(event.scancode)
	if key == .None {return}
	event.target = interaction.focus.id
	interaction.focus.visible = true
	if event.repeat {return}
	trigger := target.activate_on
	if trigger == .Release || (trigger == .Default && key == .Space) {
		interaction.focus.release_owners[key] = interaction.focus.id
	} else if result := get_or_add_result(interaction, interaction.focus.id); result != nil {
		result.activated = true
	}
}

key_pressed :: proc(key: Key, id: ID = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	if index := get_target_index(&state.interaction, element); index >= 0 && state.interaction.targets[index].disabled {
		return false
	}
	scancode := key_scancode(key)
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down &&
		   !event.consumed &&
		   event.target == element &&
		   event.scancode == scancode &&
		   event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
			event.consumed = true
			return true
		}
	}
	return false
}

@(private)
route_pointer_down :: proc(
	interaction: ^Interaction,
	target_id: Element_ID,
	target: ^Interaction_Target,
	position: [2]f32,
	raw_click_count: u8,
) {
	if target == nil || (!target.keep_focus && (interaction.active_scope_id.id == 0 || !target.pointer_only)) {
		interaction.focus = {id = target_id}
	}
	gesture := &interaction.pointer_gesture
	gesture.captured_target_id = target_id
	gesture.origin = position
	gesture.anchor = {}
	gesture.cancelled = false
	gesture.activate_on_release = false
	gesture.click_count = 1
	if target == nil {return}
	if gesture.last_clicked == target.id {
		gesture.click_count = u8(clamp(u16(raw_click_count), 1, u16(gesture.last_click_count) + 1))
	}
	if result := get_or_add_result(interaction, target.id); result != nil {
		result.press_count = max(result.press_count, gesture.click_count)
		result.capture_active = true
		result.press_origin = position
		result.capture_position = position
		result.capture_anchor = {}
		if gesture.click_count % max(target.click_count, 1) == 0 {
			if target.activate_on == .Press {
				result.activated = true
			} else {
				gesture.activate_on_release = true
			}
		}
	}
}

@(private)
route_pointer_up :: proc(interaction: ^Interaction, target_id: Element_ID) {
	gesture := &interaction.pointer_gesture
	gesture.last_clicked = {}
	if gesture.captured_target_id.id != 0 && !gesture.cancelled && gesture.captured_target_id == target_id {
		if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
			result.click_count = max(result.click_count, gesture.click_count)
			if gesture.activate_on_release {result.activated = true}
		}
		gesture.last_clicked = gesture.captured_target_id
		gesture.last_click_count = gesture.click_count
	}
	gesture.captured_target_id = {}
	gesture.anchor = {}
}

@(private)
is_target_in_scope :: proc(interaction: ^Interaction, target: ^Interaction_Target) -> bool {
	return interaction.active_scope_id.id == 0 || target.scope == interaction.active_scope_id
}

begin_focus_scope :: proc(id: ID, ctx: ^Context = nil) -> Focus_Scope {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	scope := Focus_Scope{
		previous = state.interaction.registration_scope_id,
		id       = element,
	}
	state.interaction.registration_scope_id = element
	state.interaction.active_scope_id = element
	return scope
}

end_focus_scope :: proc(scope: Focus_Scope, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || scope.id.id == 0 || state.interaction.registration_scope_id != scope.id {return}
	state.interaction.registration_scope_id = scope.previous
}

@(private)
focused_target :: proc(interaction: ^Interaction) -> ^Interaction_Target {
	index := get_target_index(interaction, interaction.focus.id)
	if index < 0 {return nil}
	target := &interaction.targets[index]
	if target.disabled || !is_target_in_scope(interaction, target) {return nil}
	return target
}

@(private)
focus_step :: proc(interaction: ^Interaction, modifiers: SDL.Keymod) {
	if len(interaction.targets) == 0 {return}
	candidate_count := len(interaction.targets)
	step := (modifiers & SDL.KMOD_SHIFT) != SDL.KMOD_NONE ? -1 : 1
	previous := interaction.focus.id
	index := get_target_index(interaction, previous)
	if index < 0 && step < 0 {index = 0}
	for _ in 0 ..< candidate_count {
		index = (index + step + candidate_count) % candidate_count
		candidate := &interaction.targets[index]
		if candidate.pointer_only || candidate.disabled || !is_target_in_scope(interaction, candidate) {continue}
		if candidate.id != previous {interaction.focus.release_owners = {}}
		interaction.focus.id = candidate.id
		interaction.focus.visible = true
		return
	}
}

@(private)
keyboard_activation_held :: proc(focus: ^Focus, id: Element_ID) -> bool {
	if id.id == 0 || focus.id != id {return false}
	for owner in focus.release_owners {
		if owner == id {return true}
	}
	return false
}

interact :: proc(id: ID = {}, config: Interaction_Config = {}, ctx: ^Context = nil) -> Response {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {
		log_error("Sati: invalid input target", "an element ID is required", "target skipped")
		return {}
	}
	interaction := &state.interaction
	entry := get_or_add_target(interaction, {element.id})
	if entry == nil {return {}}
	entry.config = config
	entry.scope = interaction.registration_scope_id
	if entry.disabled || !is_target_in_scope(interaction, entry) {return {}}
	return get_resolved_response(interaction, entry.id)
}

@(private)
get_or_add_target :: proc(interaction: ^Interaction, id: Element_ID) -> ^Interaction_Target {
	if interaction.registration_failed {return nil}
	_, target_index_entry, inserted, error := map_entry(&interaction.target_index_by_id, id)
	if error == nil {
		if !inserted {return &interaction.targets[target_index_entry^]}
		entry := Interaction_Target{
			id     = id,
			scope  = interaction.registration_scope_id,
			config = {pointer_only = true},
		}
		if _, append_error := append(&interaction.targets, entry); append_error == nil {
			target_index_entry^ = len(interaction.targets) - 1
			return &interaction.targets[target_index_entry^]
		}
		delete_key(&interaction.target_index_by_id, id)
	}
	interaction.registration_failed = true
	log_error("Sati: could not register an input target", "allocation failed", "frame rejected")
	return nil
}

get_target_index :: proc(interaction: ^Interaction, id: Element_ID) -> int {
	index, found := interaction.target_index_by_id[id]
	return found ? index : -1
}

input_targets_reconcile :: proc(interaction: ^Interaction, previous_scope: Element_ID = {}) {
	if previous_scope.id == 0 && interaction.active_scope_id.id != 0 {
		interaction.focus_before_scope = interaction.focus.id
	}

	focus := &interaction.focus
	if interaction.active_scope_id.id != 0 {
		valid := false
		if focus.id.id != 0 {
			index := get_target_index(interaction, focus.id)
			if index >= 0 {
				target := &interaction.targets[index]
				valid = !target.disabled && !target.pointer_only && is_target_in_scope(interaction, target)
			}
		}
		if !valid {
			focus.id = {}
			focus.release_owners = {}
			for &candidate in interaction.targets {
				if !candidate.disabled && !candidate.pointer_only && is_target_in_scope(interaction, &candidate) {
					focus.id = candidate.id
					break
				}
			}
		}
	} else if previous_scope.id != 0 {
		if interaction.focus_before_scope.id != 0 {
			index := get_target_index(interaction, interaction.focus_before_scope)
			if index >= 0 {
				target := &interaction.targets[index]
				if !target.disabled && !target.pointer_only {
					focus^ = {id = interaction.focus_before_scope, visible = focus.visible}
				}
			}
			interaction.focus_before_scope = {}
		}
	}

	if focus.id.id != 0 {
		index := get_target_index(interaction, focus.id)
		if index < 0 || interaction.targets[index].disabled || !is_target_in_scope(interaction, &interaction.targets[index]) {
			focus^ = {}
		}
	}

	gesture := &interaction.pointer_gesture
	if gesture.captured_target_id.id != 0 {
		index := get_target_index(interaction, gesture.captured_target_id)
		if index < 0 || interaction.targets[index].disabled || !is_target_in_scope(interaction, &interaction.targets[index]) {
			gesture.captured_target_id = {}
			gesture.anchor = {}
			gesture.cancelled = true
		}
	}
}

@(private)
get_or_add_result :: proc(interaction: ^Interaction, id: Element_ID) -> ^Interaction_Result {
	_, result, _, error := map_entry(&interaction.results, id)
	if error != nil {
		interaction.results_failed = true
		return nil
	}
	return result
}

get_resolved_response :: proc(interaction: ^Interaction, id: Element_ID) -> Response {
	if id.id == 0 {return {}}
	result := interaction.results[id]
	captured := interaction.input.pointer.down && interaction.pointer_gesture.captured_target_id == id && !interaction.pointer_gesture.cancelled
	dragging := captured || result.capture_active
	pointer_pos := result.capture_active ? result.capture_position : interaction.input.pointer.position
	origin := result.capture_active ? result.press_origin : (captured ? interaction.pointer_gesture.origin : [2]f32{})
	return {
		hovered          = interaction.hovered_target_id == id,
		pressed          = result.press_count != 0,
		activated        = result.activated,
		held             = captured && !interaction.pointer_gesture.cancelled || keyboard_activation_held(&interaction.focus, id),
		focused          = interaction.focus.visible && interaction.focus.id == id,
		captured         = captured,
		dragging         = dragging,
		press_count      = result.press_count,
		click_count      = result.click_count,
		press_origin     = origin,
		pointer_position = pointer_pos,
	}
}

set_capture_anchor :: proc(id: ID = {}, anchor: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {return}
	interaction := &state.interaction
	if interaction.pointer_gesture.captured_target_id == element {
		interaction.pointer_gesture.anchor = anchor
	}
	if result := &interaction.results[element]; result != nil && result.capture_active {
		result.capture_anchor = anchor
	}
}

get_capture_anchor :: proc(id: ID = {}, ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	interaction := &state.interaction
	if interaction.pointer_gesture.captured_target_id == element {
		return interaction.pointer_gesture.anchor
	}
	if result, ok := interaction.results[element]; ok && result.capture_active {
		return result.capture_anchor
	}
	return {}
}

get_response :: proc(id: ID = {}, ctx: ^Context = nil) -> Response {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	index := get_target_index(&state.interaction, {element.id})
	if index >= 0 {
		target := &state.interaction.targets[index]
		if target.disabled || !is_target_in_scope(&state.interaction, target) {return {}}
	}
	return get_resolved_response(&state.interaction, {element.id})
}

set_focus :: proc(id: ID, visible := true, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot set focus", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, id)
	interaction := &state.interaction
	index := get_target_index(interaction, {element.id})
	if index < 0 {return}
	target := &interaction.targets[index]
	if target.disabled || target.pointer_only || !is_target_in_scope(interaction, target) {return}
	interaction.focus = {id = target.id, visible = visible}
}

get_focus :: proc(ctx: ^Context = nil) -> ID {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.focus.id : {}
}

get_pointer_position :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.input.pointer.position : {}
}
