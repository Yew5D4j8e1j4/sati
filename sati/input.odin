package sati

import CLAY "vendor/clay"
import "core:math"
import "core:mem"
import "core:strings"
import SDL "vendor/sdl3"

@(private)
Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Pointer_Cancel,
	Context_Menu,
	Key_Down,
	Key_Up,
	Wheel,
	Window_Focus,
	Text_Commit,
	Text_Composition,
	External_Drop,
	Drag_Transfer,
}

@(private)
Input_Event :: struct {
	kind:                                   Input_Event_Kind,
	position:                               [2]f32,
	scancode:                               SDL.Scancode,
	keycode:                                SDL.Keycode,
	modifiers:                              SDL.Keymod,
	repeat:                                 bool,
	gamepad:                                bool,
	click_count:                            u8,
	touch:                                  bool,
	focused:                                bool,
	target:                                 Element_ID,
	drag_owner:                             Element_ID,
	drag_delta:                             [2]f32,
	consumed, activated, dragged:           bool,
	focus_before, focus_after:              Element_ID,
	text_offset, text_length:               int,
	composition_start, composition_length:  i32,
	editing, composing, cancel_composition: bool,
	shortcut:                               Maybe(Shortcut_Registration),
	wheel_delta:                            [2]f32,
	drop_kind:                              External_Drop_Kind,
	drop_source, drop_target:               Element_ID,
	drop_source_window:                     SDL.WindowID,
	drop_type:                              u64,
}

@(private)
gamepad_open_available :: proc(state: ^State, exclude: SDL.JoystickID = 0) {
	count: i32
	devices := SDL.GetGamepads(&count)
	if devices == nil {return}
	defer SDL.free(devices)
	for device in devices[:count] {
		if device != exclude {state.gamepad = SDL.OpenGamepad(device)}
		if state.gamepad != nil {return}
	}
}

@(private)
gamepad_event :: proc(state: ^State, event: ^SDL.Event) {
	if !state.gamepad_navigation {return}
	#partial switch event.type {
	case .GAMEPAD_ADDED:
		if state.gamepad_acquired && state.gamepad == nil {gamepad_open_available(state)}
	case .GAMEPAD_REMOVED:
		if state.gamepad != nil && SDL.GetGamepadID(state.gamepad) == event.gdevice.which {
			SDL.CloseGamepad(state.gamepad)
			state.gamepad = nil
			state.interaction.focus.release_owners = {}
			gamepad_open_available(state, event.gdevice.which)
		}
	case .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP:
		if !state.headless &&
		   (state.gamepad == nil ||
				   SDL.GetGamepadID(state.gamepad) != event.gbutton.which ||
				   !state.interaction.input.gamepad_focused) {return}
		key: SDL.Scancode
		mods: SDL.Keymod
		#partial switch SDL.GamepadButton(event.gbutton.button) {
		case .SOUTH:
			key = .RETURN
		case .EAST:
			key = .ESCAPE
		case .DPAD_UP:
			key = .UP
		case .DPAD_DOWN:
			key = .DOWN
		case .DPAD_LEFT:
			key = .LEFT
		case .DPAD_RIGHT:
			key = .RIGHT
		case .LEFT_SHOULDER:
			key, mods = .TAB, SDL.KMOD_SHIFT
		case .RIGHT_SHOULDER:
			key = .TAB
		case:
			return
		}
		down := event.type == .GAMEPAD_BUTTON_DOWN
		if down || key == .RETURN {
			input_push(
				&state.interaction,
				{
					kind = down ? .Key_Down : .Key_Up,
					scancode = key,
					modifiers = mods,
					gamepad = true,
				},
			)
		}
	case:
		unreachable()
	}
}

@(private)
touch_event :: proc(state: ^State, event: ^SDL.Event) {
	finger := event.tfinger
	if finger.touchID == SDL.MOUSE_TOUCHID {return}
	input := &state.interaction.input
	kind: Input_Event_Kind
	if event.type == .FINGER_DOWN {
		if input.touch_active || input.pointer.down {return}
		input.touch_active = true
		input.touch_device, input.touch_finger = finger.touchID, finger.fingerID
		input.pointer.down = true
		kind = .Pointer_Down
	} else {
		if !input.touch_active ||
		   input.touch_device != finger.touchID ||
		   input.touch_finger != finger.fingerID {return}
		#partial switch event.type {
		case .FINGER_MOTION:
			kind = .Pointer_Move
		case .FINGER_UP:
			kind = .Pointer_Up
		case .FINGER_CANCELED:
			kind = .Pointer_Cancel
		case:
			unreachable()
		}
		if kind != .Pointer_Move {
			input.touch_active = false
			input.pointer.down = false
		}
	}
	position := [2]f32{finger.x, finger.y} * state.layout.viewport
	input.pointer.position = position
	input_push(
		&state.interaction,
		{kind = kind, position = position, click_count = 1, touch = true},
	)
}

@(private)
route_touch_pan :: proc(state: ^State, event: ^Input_Event) {
	input := &state.interaction.input
	if input.touch_scroll.id == 0 {return}
	released := event.kind == .Pointer_Up
	delta := event.position - input.touch_scroll_position
	if input.touch_scrolling ||
	   delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		input.touch_scrolling = true
		clip := ui_clip_index(&state.layout, input.touch_scroll.id)
		for units, axis in delta {
			if units !=
			   0 {scroll_axis(&state.layout, clip, event.position, axis, units, captured = true)}
		}
		input.touch_scroll_position = event.position
		event.kind = .Pointer_Cancel
	}
	if released {input.touch_scroll, input.touch_scrolling = {}, false}
}

@(private)
WHEEL_UNITS_PER_TICK :: 10

@(private)
wheel_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	pointer := input.pointer
	for event in input.events {
		if event.kind != .Wheel {continue}
		CLAY.SetPointerState(event.position, pointer.down)
		clip := scroll_target_clip(state, event.position)
		for ticks, axis in event.wheel_delta {
			if ticks !=
			   0 {scroll_axis(&state.layout, clip, event.position, axis, wheel_delta_units(ticks, axis))}
		}
	}
}

// SDL reports the direction the content travels: positive y away from the
// user and positive x to the right. Clay's offset is negative and vertical
// already matches, so only horizontal needs inverting. A positive delta moves
// the offset toward zero.
@(private)
wheel_delta_units :: proc(ticks: f32, axis: int) -> f32 {
	units := ticks * WHEEL_UNITS_PER_TICK
	return axis == 0 ? -units : units
}

@(private)
scroll_target_clip :: proc(state: ^State, position: [2]f32) -> u32 {
	over := CLAY.GetPointerOverIds()
	layout := &state.layout
	clips := layout.hit_clip_geometry[:]
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		clip := element_clip_index(layout, over.internalArray[i].id)
		for clip != 0 && u64(clip) < u64(len(clips)) && u64(clip) < u64(len(layout.ui_clips)) {
			entry := layout.ui_clips[clip]
			if entry.scrollable && scroll_viewport_contains(clips, clip, position) {
				offset, limit := scroll_geometry({id = entry.id})
				if offset != nil && limit != {} {return clip}
			}
			if entry.parent_index >= clip {break}
			clip = entry.parent_index
		}
	}
	return 0
}

@(private)
Input :: struct {
	events:                                                       [dynamic]Input_Event,
	text_bytes:                                                   [dynamic]u8,
	external_drop_cursor:                                         int,
	text_owner:                                                   Element_ID,
	text_session_ns:                                              u64,
	text_session_policy:                                          Keyboard_Policy,
	text_handoff, text_composing, text_awaiting_commit:           bool,
	text_area_owner:                                              Element_ID,
	text_area_view:                                               CLAY.ElementId,
	text_area_caret_x, text_area_caret_y, text_area_caret_height: f32,
	text_area_last:                                               SDL.Rect,
	text_area_last_cursor:                                        i32,
	text_area_known:                                              bool,
	window_focused:                                               bool,
	gamepad_focused:                                              bool,
	cancel_pending:                                               bool,
	pointer:                                                      Pointer_State,
	touch_active:                                                 bool,
	touch_device:                                                 SDL.TouchID,
	touch_finger:                                                 SDL.FingerID,
	touch_scroll:                                                 CLAY.ElementId,
	touch_scroll_position:                                        [2]f32,
	touch_scrolling:                                              bool,
}

@(private)
Element_ID :: struct {
	id: u32,
}

@(private)
Interaction :: struct {
	input:                                  Input,
	focus:                                  Focus,
	focus_restore:                          Element_ID,
	targets:                                [dynamic]Interaction_Target,
	target_index_by_id:                     map[Element_ID]int,
	registration_failed:                    bool,
	hovered_target_id, tooltip_target_id:   Element_ID,
	activations:                            [dynamic]Activation,
	results:                                map[Element_ID]Interaction_Result,
	results_failed:                         bool,
	pointer_gesture:                        Pointer_Gesture,
	drag:                                   Drag_State,
	shortcuts:                              [dynamic]Shortcut_Registration,
	registration_scope_id, active_scope_id: Element_ID,
}

@(private)
route_window_event :: proc(event: ^SDL.Event) {
	#partial switch event.type {
	case .QUIT, .GAMEPAD_ADDED, .GAMEPAD_REMOVED, .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP,
	     .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		// The input handler checks gamepad focus and matches captured fingers by
		// device and finger ID, even if the finger leaves its original window.
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested {handle_event(event, state.ui_context)}
		}
		return
	}
	window := SDL.GetWindowFromEvent(event^)
	if window == nil {return}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.platform_window == window {
			if !state.close_requested {handle_event(event, state.ui_context)}
			return
		}
	}
}

handle_event :: proc(event: ^SDL.Event, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil ||
	   state.in_frame ||
	   state.frame_prepared ||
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
		if event.user.windowID ==
		   state.window_id {state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)}
		return
	}
	if !state.headless &&
	   event.type >= .WINDOW_FIRST &&
	   event.type <= .WINDOW_LAST &&
	   event.window.windowID == state.window_id {
		request_frame(ui)
		pointer := &state.interaction.input.pointer
		if event.type == .WINDOW_MOUSE_LEAVE && !pointer.down {
			pointer.position = {-1, -1}
		} else if event.type == .WINDOW_MOUSE_ENTER &&
		   !state.interaction.input.touch_active &&
		   SDL.GetMouseFocus() == state.platform_window {
			_ = SDL.GetMouseState(&pointer.position.x, &pointer.position.y)
		}
	}
	#partial switch event.type {
	case .GAMEPAD_ADDED, .GAMEPAD_REMOVED, .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP:
		gamepad_event(state, event)
		return
	}
	if !state.headless && event.type != .QUIT {
		window_id: SDL.WindowID
		#partial switch event.type {
		case .KEY_DOWN, .KEY_UP:
			window_id = event.key.windowID
		case .TEXT_INPUT:
			window_id = event.text.windowID
		case .TEXT_EDITING:
			window_id = event.edit.windowID
		case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
			window_id = event.drop.windowID
		case .MOUSE_MOTION:
			window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
			window_id = event.button.windowID
		case .MOUSE_WHEEL:
			window_id = event.wheel.windowID
		case .FINGER_DOWN:
			window_id = event.tfinger.windowID
		case .FINGER_UP, .FINGER_MOTION, .FINGER_CANCELED:
			// A captured finger can leave the window before it is released.
			touch_event(state, event)
			return
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_CLOSE_REQUESTED:
			window_id = event.window.windowID
		case:
			return
		}
		if window_id != state.window_id {
			return
		}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.close_requested = true

	case .KEY_DOWN:
		input_push(
			&state.interaction,
			{
				kind = .Key_Down,
				scancode = event.key.scancode,
				keycode = event.key.key,
				modifiers = event.key.mod,
				repeat = event.key.repeat,
			},
		)

	case .KEY_UP:
		if activation_key(event.key.scancode) != .None {
			input_push(&state.interaction, {kind = .Key_Up, scancode = event.key.scancode})
		}

	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		input := &state.interaction.input
		if input.cancel_pending {return}
		kind: External_Drop_Kind
		#partial switch event.type {
		case .DROP_BEGIN:
			kind = .Begin
		case .DROP_POSITION:
			kind = .Position
		case .DROP_FILE:
			kind = .File
		case .DROP_TEXT:
			kind = .Text
		case .DROP_COMPLETE:
			kind = .Complete
		}
		value := string(event.drop.data)
		offset := len(input.text_bytes)
		if offset > max(int) - len(value) {
			input_cancel_batch(input)
			return
		}
		if _, err := append(&input.text_bytes, ..transmute([]u8)value); err != nil {
			input_cancel_batch(input)
			return
		}
		input_push(
			&state.interaction,
			{
				kind = .External_Drop,
				drop_kind = kind,
				position = {event.drop.x, event.drop.y},
				text_offset = offset,
				text_length = len(value),
			},
		)

	case .TEXT_INPUT:
		input_text_push(&state.interaction, .Text_Commit, event.text.text, event.text.timestamp)

	case .TEXT_EDITING:
		input_text_push(
			&state.interaction,
			.Text_Composition,
			event.edit.text,
			event.edit.timestamp,
			event.edit.start,
			event.edit.length,
		)

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID || state.interaction.input.touch_active {return}
		state.interaction.input.pointer.position = {event.motion.x, event.motion.y}
		input_push(
			&state.interaction,
			{kind = .Pointer_Move, position = state.interaction.input.pointer.position},
		)

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID || state.interaction.input.touch_active {return}
		if event.button.button == 0 {return}
		state.interaction.input.pointer.position = {event.button.x, event.button.y}
		if event.button.button == SDL.BUTTON_RIGHT && event.type == .MOUSE_BUTTON_DOWN {
			input_push(
				&state.interaction,
				{kind = .Context_Menu, position = state.interaction.input.pointer.position},
			)
			return
		}
		if event.button.button != SDL.BUTTON_LEFT {return}
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		state.interaction.input.pointer.down = kind == .Pointer_Down
		input_push(
			&state.interaction,
			{
				kind = kind,
				position = state.interaction.input.pointer.position,
				click_count = event.button.clicks,
				modifiers = SDL.GetModState(),
			},
		)

	case .MOUSE_WHEEL:
		direction: f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := [2]f32{event.wheel.x, event.wheel.y} * direction
		if delta != {} {
			input_push(
				&state.interaction,
				{
					kind = .Wheel,
					wheel_delta = delta,
					position = {event.wheel.mouse_x, event.wheel.mouse_y},
				},
			)
		}

	case .FINGER_DOWN, .FINGER_UP, .FINGER_MOTION, .FINGER_CANCELED:
		touch_event(state, event)

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		state.interaction.input.gamepad_focused = event.type == .WINDOW_FOCUS_GAINED
		if event.type == .WINDOW_FOCUS_LOST {
			state.interaction.input.touch_active = false
			state.interaction.input.pointer.down = false
		}
		input_push(
			&state.interaction,
			{kind = .Window_Focus, focused = event.type == .WINDOW_FOCUS_GAINED},
		)

	case:

	}
}

@(private)
input_targets_clear :: proc(interaction: ^Interaction) {
	clear(&interaction.targets)
	clear(&interaction.target_index_by_id)
	clear(&interaction.activations)
	clear(&interaction.results)
	interaction.focus = {}
	interaction.hovered_target_id, interaction.tooltip_target_id = {}, {}
	interaction.pointer_gesture = {}
	drag_cancel(&interaction.drag)
	clear(&interaction.shortcuts)
	interaction.active_scope_id, interaction.registration_scope_id = {}, {}
	interaction.input.touch_scroll, interaction.input.touch_scroll_position = {}, {}
	interaction.input.touch_scrolling = false
	interaction.input.text_area_owner, interaction.input.text_area_view, interaction.input.text_area_caret_x =
		{}, {}, 0
	interaction.input.text_handoff = true
}

@(private)
input_discard_pointer :: proc(interaction: ^Interaction) {
	input := &interaction.input
	write := 0
	for event in input.events {
		#partial switch event.kind {
		case .Pointer_Down,
		     .Pointer_Up,
		     .Pointer_Move,
		     .Pointer_Cancel,
		     .Context_Menu,
		     .Wheel,
		     .Drag_Transfer:
			continue
		}
		input.events[write] = event
		write += 1
	}
	resize(&input.events, write)
	interaction.pointer_gesture = {}
	input.pointer.down, input.touch_active, input.touch_scrolling = false, false, false
	input.touch_scroll = {}
	drag_cancel(&interaction.drag)
}

@(private)
route_input_events :: proc(state: ^State) -> bool {
	interaction := &state.interaction

	gesture := &interaction.pointer_gesture
	clear(&interaction.activations)
	clear(&interaction.results)
	interaction.results_failed = false
	if reserve(&interaction.activations, len(interaction.input.events)) != nil {
		input_cancel_batch(&interaction.input)
		return false
	}
	if interaction.input.cancel_pending {
		interaction.focus.release_owners = {}
		gesture^ = {}
		interaction.input.pointer.down = false
		interaction.input.touch_active = false
		interaction.input.touch_scroll = {}
		interaction.input.touch_scrolling = false
		interaction.input.text_handoff = true
		drag_cancel(&interaction.drag)
		interaction.input.cancel_pending = false
	}
	if keyboard_activation_held(&interaction.focus, interaction.focus.id) &&
	   get_target_index(interaction, interaction.focus.id) < 0 {
		interaction.focus.release_owners = {}
	}

	ime_commit := false
	for event_index in 0 ..< len(interaction.input.events) {
		event := &interaction.input.events[event_index]
		event.focus_before = interaction.focus.id
		if event.touch {
			#partial switch event.kind {
			case .Pointer_Move, .Pointer_Up:
				route_touch_pan(state, event)
			case .Pointer_Cancel:
				interaction.input.touch_scroll, interaction.input.touch_scrolling = {}, false
			}
		}

		switch event.kind {
		case .Key_Down:
			if event.scancode == .F10 &&
			   event.modifiers & (KEY_SHORTCUT_MODIFIERS | SDL.KMOD_SHIFT) == SDL.KMOD_SHIFT &&
			   !event.repeat {
				if target := focused_target(interaction); target != nil && target.context_menu {
					event.kind = .Context_Menu
					event.target = target.id
					continue
				}
			}
			if event.scancode == .ESCAPE &&
			   interaction.drag.source.id != 0 &&
			   gesture.cancelled &&
			   !interaction.input.text_composing {
				drag_cancel(&interaction.drag)
				event.consumed = true
				continue
			}
			input := &interaction.input
			target := focused_target(interaction)
			if !event.gamepad &&
			   target != nil &&
			   !target.pointer_only &&
			   target.keyboard != .Default &&
			   event.scancode != .TAB {
				pending := input.text_awaiting_commit
				input.text_awaiting_commit = false
				if input.text_composing ||
				   ime_commit && (event.scancode == .RETURN || event.scancode == .KP_ENTER) {
					event.target = interaction.focus.id
					event.editing, event.composing = true, true
					if event.scancode == .ESCAPE {
						event.cancel_composition = true
						input.text_composing = false
						input.text_handoff = true
					}
				} else if pending && !editing_key(event.scancode, event.keycode, event.modifiers) {
					event.target = interaction.focus.id
					event.editing = true
				} else {
					route_key_down(interaction, event, target)
				}
			} else {
				route_key_down(interaction, event, target)
			}

		case .Key_Up:
			if key := activation_key(event.scancode); key != .None {
				owner := interaction.focus.release_owners[key]
				interaction.focus.release_owners[key] = {}
				if owner.id != 0 && owner == interaction.focus.id {
					record_activation(
						interaction,
						owner,
						get_or_add_result(interaction, owner),
						event,
					)
				}
			}

		case .Context_Menu:
			event.target, _ = get_target_at_pointer(state, event.position, context_menu = true)

		case .Pointer_Down:
			if interaction.input.text_composing || interaction.input.text_awaiting_commit {
				interaction.input.text_handoff = true
			}

			target, entry := get_target_at_pointer(state, event.position)
			event.target = target
			if event.touch {
				interaction.input.touch_scroll, interaction.input.touch_scrolling = {}, false
				interaction.input.touch_scroll_position = event.position
				if entry == nil || !entry.touch_drag && entry.drag_type == 0 {
					clip := scroll_target_clip(state, event.position)
					if clip != 0 {interaction.input.touch_scroll = {
							id = state.layout.ui_clips[clip].id,
						}}
				}
			}
			route_pointer_down(interaction, event, entry)
			drag_cancel(&interaction.drag)
			if entry != nil && entry.drag_type != 0 {
				if _, err := append(
					&interaction.drag.payload,
					..interaction.drag.offers[entry.drag_offset:][:entry.drag_length],
				); err != nil {
					input_cancel_batch(&interaction.input)
					return false
				}
				interaction.drag.source, interaction.drag.kind = entry.id, entry.drag_type
			}

		case .Pointer_Up:
			pointer_check_slop(interaction, event.position)
			event.dragged = gesture.captured_target_id.id != 0 && gesture.cancelled
			if gesture.captured_target_id.id != 0 && !gesture.cancelled {
				event.target, _ = get_target_at_pointer(state, event.position)
			}
			route_drag(interaction, event)

			route_pointer_up(interaction, event)
			drag := &interaction.drag
			if gesture.cancelled && drag.source.id != 0 {
				target, _ := get_target_at_pointer(state, event.position, drag.kind)
				if target.id != 0 {
					offset := len(interaction.input.text_bytes)
					if offset > max(int) - len(drag.payload) {
						input_cancel_batch(&interaction.input)
						return false
					}
					if _, err := append(&interaction.input.text_bytes, ..drag.payload[:]);
					   err != nil {
						input_cancel_batch(&interaction.input)
						return false
					}
					event.drop_target, event.drop_source, event.drop_type =
						target, drag.source, drag.kind
					event.drop_source_window = state.window_id
					event.text_offset, event.text_length = offset, len(drag.payload)
				}
			}
			drag_cancel(drag)

		case .Pointer_Cancel:
			drag_cancel(&interaction.drag)
			interaction.pointer_gesture.captured_target_id = {}
			interaction.pointer_gesture.cancelled = true
			interaction.pointer_gesture.last_clicked = {}

		case .Pointer_Move:
			route_drag(interaction, event)

			pointer_check_slop(interaction, event.position)
			if gesture.cancelled && interaction.drag.source.id != 0 {
				interaction.drag.target, _ = get_target_at_pointer(
					state,
					event.position,
					interaction.drag.kind,
				)
			}

		case .Window_Focus:
			if !event.focused {
				drag_cancel(&interaction.drag)
				interaction.input.text_handoff = true
				interaction.focus.release_owners = {}
				interaction.input.touch_scroll, interaction.input.touch_scrolling = {}, false
				interaction.pointer_gesture.captured_target_id = {}
				interaction.pointer_gesture.last_clicked = {}
			}

		case .Drag_Transfer:
			if interaction.drag.source.id == 0 {
				event.drop_target, _ = get_target_at_pointer(
					state,
					event.position,
					event.drop_type,
				)
			}
		case .External_Drop:
		case .Wheel: // Routed after Clay updates its scroll containers.
		case .Text_Commit, .Text_Composition:
			target := focused_target(interaction)
			if !interaction.input.text_handoff &&
			   interaction.focus.id == interaction.input.text_owner &&
			   target != nil &&
			   !target.pointer_only &&
			   target.keyboard >= .Editable &&
			   target.keyboard <= .Masked {
				event.target = interaction.focus.id
				if event.kind == .Text_Composition {
					if event.text_length > 0 {
						interaction.input.text_composing = true
						interaction.input.text_awaiting_commit = false
					} else {
						interaction.input.text_awaiting_commit =
							interaction.input.text_awaiting_commit ||
							interaction.input.text_composing
						interaction.input.text_composing = false
					}
				} else {
					ime_commit =
						interaction.input.text_composing || interaction.input.text_awaiting_commit
					interaction.input.text_composing, interaction.input.text_awaiting_commit =
						false, false
				}
			}
		}
		if interaction.results_failed {
			input_cancel_batch(&interaction.input)
			return false
		}
		event.focus_after = interaction.focus.id
		if event.focus_after != event.focus_before {interaction.input.text_handoff = true}
		if interaction.input.text_handoff {
			interaction.input.text_composing, interaction.input.text_awaiting_commit = false, false
		}
	}
	return true
}

Shortcut_Key :: SDL.Keycode
Shortcut_Modifier :: enum {
	Primary,
	Shift,
	Control,
	Alt,
	Super,
}
Shortcut_Modifiers :: bit_set[Shortcut_Modifier]

Shortcut :: struct {
	key:       Shortcut_Key,
	modifiers: Shortcut_Modifiers,
}

Shortcut_Config :: struct {
	scope:       ID,
	repeat:      bool,
	allow_modal: bool,
}

@(private)
Shortcut_Registration :: struct {
	chord:       Shortcut,
	scope:       Element_ID,
	repeat:      bool,
	allow_modal: bool,
}

@(private)
shortcut_modifiers :: proc(modifiers: SDL.Keymod) -> Shortcut_Modifiers {
	result: Shortcut_Modifiers
	if modifiers & SDL.KMOD_SHIFT != {} {result += {.Shift}}
	if modifiers & SDL.KMOD_ALT != {} {result += {.Alt}}
	if modifiers & SDL.KMOD_CTRL != {} {result += {.Control}}
	if modifiers & SDL.KMOD_GUI != {} {result += {.Super}}
	return result
}

@(private)
shortcut_modifiers_normalize :: proc(modifiers: Shortcut_Modifiers) -> Shortcut_Modifiers {
	result := modifiers
	if .Primary in result {
		result -= {.Primary}
		when ODIN_OS == .Darwin {result += {.Super}} else {result += {.Control}}
	}
	return result
}

@(private)
shortcut_resolve :: proc(
	interaction: ^Interaction,
	event: ^Input_Event,
	target: ^Interaction_Target,
) -> int {
	if event.gamepad || event.keycode == 0 || event.modifiers & SDL.KMOD_MODE != {} {return 0}
	modifiers := shortcut_modifiers(event.modifiers)
	if target != nil &&
	   !target.pointer_only &&
	   target.keyboard != .Default &&
	   (modifiers & {.Control, .Super} == {} || {.Control, .Alt} <= modifiers) {return 0}
	fallback: int
	for entry, entry_index in interaction.shortcuts {
		if entry.chord.key != event.keycode ||
		   entry.chord.modifiers != modifiers ||
		   event.repeat && !entry.repeat {continue}
		if entry.scope.id != 0 {
			if target != nil && entry.scope == target.id {return entry_index + 1}
			if entry.scope == interaction.active_scope_id {fallback = entry_index + 1}
		} else if (interaction.active_scope_id.id == 0 || entry.allow_modal) && fallback == 0 {
			fallback = entry_index + 1
		}
	}
	return fallback
}

shortcut :: proc(binding: Shortcut, config: Shortcut_Config = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || binding.key == 0 {return false}
	scope := explicit_element_id(config.scope)
	if config.scope != nil && scope.id == 0 {return false}
	chord := Shortcut{binding.key, shortcut_modifiers_normalize(binding.modifiers)}
	registration := Shortcut_Registration{chord, {scope.id}, config.repeat, config.allow_modal}
	interaction := &state.interaction
	slot := len(interaction.shortcuts)
	for entry, index in interaction.shortcuts {
		if entry == registration {slot = index; break}
	}
	if slot == len(interaction.shortcuts) {
		if _, err := append(&interaction.shortcuts, registration); err != nil {
			log_error("Sati: could not register a keyboard shortcut", "interaction skipped", "")
			return false
		}
	}
	for &event in interaction.input.events {
		if event.kind == .Key_Down && !event.consumed && event.shortcut == registration {
			event.consumed = true
			return true
		}
	}
	return false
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
	if event.scancode == .ESCAPE &&
	   interaction.active_scope_id.id != 0 &&
	   event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		event.target = interaction.active_scope_id
		return
	}
	if target != nil && !target.pointer_only && target.keyboard != .Default {
		vertical :=
			.Keyboard_Vertical in target.direction_keys &&
			(event.scancode == .UP ||
					event.scancode == .DOWN ||
					event.scancode == .PAGEUP ||
					event.scancode == .PAGEDOWN)
		if !event.gamepad &&
		   (vertical || editing_key(event.scancode, event.keycode, event.modifiers)) {
			event.target = interaction.focus.id
			event.editing = true
			return
		}
		if activation_key(event.scancode) != .None &&
		   event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {return}
	}
	if slot := shortcut_resolve(interaction, event, target); slot != 0 {
		event.shortcut = interaction.shortcuts[slot - 1]
		return
	}
	if !event.gamepad &&
	   activation_key(event.scancode) == .None &&
	   !navigation_key(event.scancode) &&
	   !selection_chord(event.scancode, event.modifiers) {return}
	focus := &interaction.focus
	if event.gamepad &&
	   (target == nil || target.pointer_only || .Gamepad not_in target.direction_keys) &&
	   (event.scancode == .UP ||
			   event.scancode == .DOWN ||
			   event.scancode == .LEFT ||
			   event.scancode == .RIGHT) {
		mods := event.scancode == .UP || event.scancode == .LEFT ? SDL.KMOD_SHIFT : SDL.KMOD_NONE
		focus_step(interaction, mods)
		return
	}
	if target == nil || target.pointer_only {return}
	if event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {
		if target.selection_keys && selection_chord(event.scancode, event.modifiers) {
			event.target = focus.id
			focus.visible = true
		}
		return
	}
	event.target = focus.id
	focus.visible = true
	key := activation_key(event.scancode)
	if key == .None || event.repeat {return}
	trigger := target.activate_on
	if trigger == .Release || (trigger == .Default && key == .Space) {
		focus.release_owners[key] = focus.id
	} else {
		record_activation(interaction, focus.id, get_or_add_result(interaction, focus.id), event)
	}
}

Key :: enum {
	Left,
	Right,
	Up,
	Down,
	Home,
	End,
	Page_Up,
	Page_Down,
	Escape,
}

@(private)
key_scancode :: proc(key: Key) -> SDL.Scancode {
	switch key {
	case .Left:
		return .LEFT
	case .Right:
		return .RIGHT
	case .Up:
		return .UP
	case .Down:
		return .DOWN
	case .Home:
		return .HOME
	case .End:
		return .END
	case .Page_Up:
		return .PAGEUP
	case .Page_Down:
		return .PAGEDOWN
	case .Escape:
		return .ESCAPE
	}
	unreachable()
}

@(private)
navigation_key :: proc(code: SDL.Scancode) -> bool {
	for key in Key {
		if key_scancode(key) == code {return true}
	}
	return false
}

consume_key_press :: proc(key: Key, id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	if state == nil {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	index := get_target_index(&state.interaction, {element.id})
	if index >= 0 && state.interaction.targets[index].disabled {return false}
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down &&
		   !event.consumed &&
		   !event.editing &&
		   event.target.id == element.id &&
		   event.scancode == key_scancode(key) &&
		   (event.modifiers & KEY_SHORTCUT_MODIFIERS) == SDL.KMOD_NONE {
			event.consumed = true
			return true
		}
	}
	return false
}

set_focus :: proc(id: ID, visible := true, ui: ^Context = nil) {
	state := get_context_state(ui)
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
	interaction.focus = {
		id      = target.id,
		visible = visible,
	}
}

get_pointer_position :: proc(ui: ^Context = nil) -> [2]f32 {
	state := get_context_state(ui)
	return state != nil ? state.interaction.input.pointer.position : {}
}

Focus_Scope :: struct {
	previous, id: Element_ID,
}

// Modal focus groups are generic: popup widgets only compose this API.
begin_focus_scope :: proc(id: ID, ui: ^Context = nil) -> Focus_Scope {
	state := get_context_state(ui)
	if state == nil {
		log_error("Sati: cannot begin focus scope", "the context is unavailable", "")
		return {}
	}
	if state.in_frame && state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	scope := Focus_Scope {
		previous = state.interaction.registration_scope_id,
		id       = {element.id},
	}
	state.interaction.registration_scope_id = scope.id
	state.interaction.active_scope_id = scope.id
	return scope
}

end_focus_scope :: proc(scope: Focus_Scope, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil ||
	   scope.id.id == 0 ||
	   state.interaction.registration_scope_id != scope.id {return}
	ui_state := &state.interaction
	focus := &ui_state.focus
	index := get_target_index(ui_state, focus.id)
	if ui_state.active_scope_id == scope.id &&
	   (index < 0 ||
			   ui_state.targets[index].scope != scope.id ||
			   ui_state.targets[index].pointer_only ||
			   ui_state.targets[index].disabled) {
		for candidate in ui_state.targets {
			if candidate.scope == scope.id && !candidate.disabled && !candidate.pointer_only {
				focus^ = {
					id      = candidate.id,
					visible = true,
				}
				break
			}
		}
	}
	state.interaction.registration_scope_id = scope.previous
}

get_focus :: proc(ui: ^Context = nil) -> ID {
	state := get_context_state(ui)
	if state == nil {return {}}
	return CLAY.ElementId{id = state.interaction.focus.id.id}
}

Activation_Trigger :: enum u8 {
	Default, // Enter on press; mouse and Space on release
	Press,
	Release,
}

@(private)
Activation_Key :: enum u8 {
	None,
	Enter,
	Keypad_Enter,
	Space,
}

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
input_reset_batch :: proc(input: ^Input) {
	clear(&input.events)
	clear(&input.text_bytes)
	input.external_drop_cursor = 0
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

@(private)
input_push :: proc(interaction: ^Interaction, event: Input_Event) {
	input := &interaction.input
	if input.cancel_pending {return}
	if event.kind == .Pointer_Move && len(input.events) != 0 {
		last := input.events[len(input.events) - 1]
		if last.kind == .Pointer_Move &&
		   last.touch == event.touch &&
		   last.position == event.position {return}
	}
	if _, err := append(&input.events, event); err != nil {
		input_cancel_batch(input)
		return
	}
}

@(private)
input_text_push :: proc(
	interaction: ^Interaction,
	kind: Input_Event_Kind,
	payload: cstring,
	timestamp: u64,
	start: i32 = -1,
	length: i32 = -1,
) {
	input := &interaction.input
	if input.cancel_pending ||
	   input.text_owner.id == 0 ||
	   timestamp != 0 && timestamp < input.text_session_ns {return}
	value := string(payload)
	offset := len(input.text_bytes)
	if len(value) > max(int) - offset {
		input_cancel_batch(input)
		return
	}
	if _, err := append(&input.text_bytes, ..transmute([]u8)value); err != nil {
		input_cancel_batch(input)
		return
	}
	input_push(
		interaction,
		{
			kind = kind,
			text_offset = offset,
			text_length = len(value),
			composition_start = start,
			composition_length = length,
		},
	)
}

Keyboard_Policy :: enum {
	Default,
	Read_Only,
	Editable,
	Password,
	Masked,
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
editing_shortcut :: proc(modifiers: SDL.Keymod) -> bool {
	if modifiers & (SDL.KMOD_ALT | SDL.KMOD_MODE) != {} {return false}
	when ODIN_OS == .Darwin {return modifiers & SDL.KMOD_GUI != {}}
	return modifiers & SDL.KMOD_CTRL != {}
}

@(private)
editing_key :: proc(code: SDL.Scancode, key: SDL.Keycode, modifiers: SDL.Keymod) -> bool {
	#partial switch code {
	case .LEFT, .RIGHT, .HOME, .END, .BACKSPACE, .DELETE, .RETURN, .KP_ENTER, .ESCAPE:
		return modifiers & SDL.KMOD_MODE == {}
	case .SPACE:
		return true
	case:
		if !editing_shortcut(modifiers) {return false}
		return(
			key == SDL.K_A ||
			key == SDL.K_C ||
			key == SDL.K_X ||
			key == SDL.K_V ||
			key == SDL.K_Z ||
			key == SDL.K_Y \
		)
	}
}

@(private)
input_text_session :: proc(state: ^State, accepted: bool) {
	if state.headless || state.platform_window == nil {return}
	interaction := &state.interaction
	input := &interaction.input
	window := state.platform_window
	desired: Element_ID
	policy: Keyboard_Policy
	target := focused_target(interaction)
	if accepted &&
	   SDL.GetKeyboardFocus() == window &&
	   target != nil &&
	   !target.pointer_only &&
	   target.keyboard >= .Editable &&
	   target.keyboard <= .Masked {
		desired, policy = interaction.focus.id, target.keyboard
	}
	if input.text_owner != desired || input.text_handoff || input.text_session_policy != policy {
		if SDL.TextInputActive(window) {
			if !SDL.ClearComposition(
				window,
			) {log_warning("SDL: could not clear composition", sdl_error(), "")}
			if !SDL.StopTextInput(window) {
				log_error("SDL: could not stop text input", sdl_error(), "")
				input.text_owner = {}
				input.text_handoff = true
				return
			}
		}
		input.text_owner = {}
		input.text_composing, input.text_awaiting_commit = false, false
		input.text_area_known = false
	}
	input.text_handoff = false
	if desired.id != 0 && input.text_area_owner == desired {
		view, clipped, found := layout_clipped_bounds(&state.layout, input.text_area_view)
		area: SDL.Rect
		caret: i32
		if found {
			area.x, area.y = i32(math.floor(clipped.x)), i32(math.floor(clipped.y))
			area.w = i32(math.ceil(clipped.x + clipped.width)) - area.x
			area.h = i32(math.ceil(clipped.y + clipped.height)) - area.y
			caret = clamp(i32(math.round(view.x + input.text_area_caret_x)) - area.x, 0, area.w)
			if input.text_area_caret_height > 0 {
				top := view.y + input.text_area_caret_y
				bottom := min(i32(math.ceil(top + input.text_area_caret_height)), area.y + area.h)
				area.y = clamp(i32(math.floor(top)), area.y, area.y + area.h)
				area.h = max(bottom - area.y, 0)
			}
		}
		if !input.text_area_known ||
		   area != input.text_area_last ||
		   caret != input.text_area_last_cursor {
			rectangle: Maybe(^SDL.Rect)
			if found {rectangle = &area}
			if SDL.SetTextInputArea(window, rectangle, caret) {
				input.text_area_last, input.text_area_last_cursor, input.text_area_known =
					area, caret, true
			} else {log_warning("SDL: could not update text input area", sdl_error(), "")}
		}
	}
	if desired.id != 0 && (input.text_owner != desired || !SDL.TextInputActive(window)) {
		input.text_session_ns = SDL.GetTicksNS()
		started := false
		if policy == .Editable {
			started = SDL.StartTextInput(window)
		} else {
			properties := SDL.CreateProperties()
			if properties != 0 {
				defer SDL.DestroyProperties(properties)
				kind :=
					policy == .Masked ? SDL.TextInputType.TEXT_PASSWORD_HIDDEN : SDL.TextInputType.TEXT_PASSWORD_VISIBLE
				if SDL.SetNumberProperty(properties, SDL.PROP_TEXTINPUT_TYPE_NUMBER, i64(kind)) &&
				   SDL.SetBooleanProperty(
					   properties,
					   SDL.PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN,
					   false,
				   ) {
					started = SDL.StartTextInputWithProperties(window, properties)
				}
			}
		}
		if started {input.text_owner, input.text_session_policy = desired, policy} else {log_error("SDL: could not start text input", sdl_error(), "")}
	} else if desired.id == 0 {
		input.text_session_policy = .Default
	}
}

@(private)
input_clipboard_write :: proc(state: ^State, value: string) -> bool {
	if state.headless || len(value) == max(int) {return false}
	terminated, err := strings.clone_to_cstring(value, state.allocator)
	if err != nil {
		log_error("Sati: could not copy text to the clipboard", "allocation failed", "")
		return false
	}
	defer mem.free(rawptr(terminated), state.allocator)
	if SDL.SetClipboardText(terminated) {return true}
	log_warning("SDL: could not write clipboard", sdl_error(), "")
	return false
}

@(private)
input_clipboard_read :: proc(state: ^State) -> ([^]u8, bool) {
	if state.headless {return nil, false}
	_ = SDL.ClearError()
	data := SDL.GetClipboardText()
	if data != nil && (data[0] != 0 || sdl_error() == "") {return data, true}
	if data != nil {SDL.free(data)}
	log_warning("SDL: could not read clipboard", sdl_error(), "")
	return nil, false
}

@(private)
KEY_SHORTCUT_MODIFIERS :: SDL.KMOD_CTRL | SDL.KMOD_ALT | SDL.KMOD_GUI

@(private)
SELECTION_MODIFIERS :: SDL.KMOD_CTRL | SDL.KMOD_GUI

@(private)
selection_chord :: proc(key: SDL.Scancode, mods: SDL.Keymod) -> bool {
	if mods & SELECTION_MODIFIERS == {} || mods & SDL.KMOD_ALT != {} {return false}
	#partial switch key {
	case .UP, .DOWN, .PAGEUP, .PAGEDOWN, .HOME, .END:
		return true
	case .A, .SPACE:
		return mods & SDL.KMOD_SHIFT == {}
	}
	return false
}

Direction_Key_Ownership :: enum {
	Keyboard_Vertical,
	Gamepad,
}
Direction_Keys :: bit_set[Direction_Key_Ownership]

Interaction_Config :: struct {
	activate_on:    Activation_Trigger,
	click_count:    u8,
	keep_focus:     bool,
	keyboard:       Keyboard_Policy,
	disabled:       bool,
	pointer_only:   bool,
	cursor:         Cursor_Style,
	touch_drag:     bool,
	direction_keys: Direction_Keys,
	selection_keys: bool,
}

@(private)
Interaction_Target :: struct {
	using config:                      Interaction_Config,
	id:                                Element_ID,
	clip_index:                        u32,
	drag_type, drop_type:              u64,
	context_menu, tooltip, hover_only: bool,
	drag_offset, drag_length:          int,
	scope:                             Element_ID,
}

@(private)
Activation :: struct {
	target:    Element_ID,
	modifiers: SDL.Keymod,
}

@(private)
Focus :: struct {
	id:             Element_ID,
	visible:        bool,
	release_owners: [Activation_Key]Element_ID,
}

@(private)
get_target_at_pointer :: proc(
	state: ^State,
	position: CLAY.Vector2,
	drop_type: u64 = 0,
	context_menu := false,
	tooltip_hover: ^Element_ID = nil,
) -> (
	Element_ID,
	^Interaction_Target,
) {
	if tooltip_hover != nil {tooltip_hover^ = {}}
	if state.presentation_stale || state.layout.restore_scroll {return {}, nil}
	CLAY.SetPointerState(position, state.interaction.input.pointer.down)
	over := CLAY.GetPointerOverIds()
	target: ^Interaction_Target
	pointer_resolved := false
	for pointer_over_index := int(over.length) - 1;
	    pointer_over_index >= 0;
	    pointer_over_index -= 1 {
		id := over.internalArray[pointer_over_index]
		index := get_target_index(&state.interaction, {id.id})
		if index < 0 {continue}
		entry := &state.interaction.targets[index]
		if !is_target_in_scope(&state.interaction, entry) ||
		   !clip_chain_contains(
				   state.layout.hit_clip_geometry[:],
				   entry.clip_index,
				   position,
			   ) {continue}
		if tooltip_hover != nil &&
		   tooltip_hover.id == 0 &&
		   entry.tooltip {tooltip_hover^ = entry.id}
		if !pointer_resolved && !entry.hover_only && (!context_menu || entry.context_menu) {
			if entry.disabled {pointer_resolved = true} else if drop_type == 0 || entry.drop_type == drop_type && entry.id != state.interaction.drag.source {
				target, pointer_resolved = entry, true
			}
		}
		if pointer_resolved && (tooltip_hover == nil || tooltip_hover.id != 0) {break}
	}
	if target == nil {return {}, nil}
	return target.id, target
}

interact :: proc(id: ID = {}, config: Interaction_Config = {}, ui: ^Context = nil) -> Response {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {
		log_error("Sati: invalid input target", "an element ID is required", "target skipped")
		return {}
	}
	interaction := &state.interaction
	if config.cursor < min(Cursor_Style) || config.cursor > max(Cursor_Style) {
		log_error("Sati: invalid cursor style", "interaction target skipped", "")
		return {}
	}
	entry, _ := get_or_add_target(interaction, {element.id})
	if entry == nil {return {}}
	keep_drop_focus := entry.drop_type != 0 && entry.keep_focus
	entry.config = config
	entry.hover_only = false
	entry.keep_focus = config.keep_focus || keep_drop_focus
	entry.scope = interaction.registration_scope_id
	if entry.disabled || !is_target_in_scope(interaction, entry) {return {}}
	return get_resolved_response(interaction, entry.id)
}

@(private)
get_or_add_target :: proc(
	interaction: ^Interaction,
	id: Element_ID,
) -> (
	^Interaction_Target,
	bool,
) {
	if interaction.registration_failed {return nil, false}
	_, target_index_entry, inserted, error := map_entry(&interaction.target_index_by_id, id)
	if error == nil {
		if !inserted {return &interaction.targets[target_index_entry^], false}
		entry := Interaction_Target {
			id = id,
			scope = interaction.registration_scope_id,
			config = {pointer_only = true},
		}
		if _, append_error := append(&interaction.targets, entry); append_error == nil {
			target_index_entry^ = len(interaction.targets) - 1
			return &interaction.targets[target_index_entry^], true
		}
		delete_key(&interaction.target_index_by_id, id)
	}
	interaction.registration_failed = true
	log_error("Sati: could not register an input target", "allocation failed", "frame rejected")
	return nil, false
}

@(private)
get_target_index :: proc(interaction: ^Interaction, id: Element_ID) -> int {
	index, found := interaction.target_index_by_id[id]
	return found ? index : -1
}

@(private)
is_target_in_scope :: proc(interaction: ^Interaction, target: ^Interaction_Target) -> bool {
	return interaction.active_scope_id.id == 0 || target.scope == interaction.active_scope_id
}

@(private)
input_targets_reconcile :: proc(interaction: ^Interaction) {
	focus := &interaction.focus
	if focus.id.id != 0 {
		index := get_target_index(interaction, focus.id)
		if index < 0 ||
		   interaction.targets[index].disabled ||
		   !is_target_in_scope(interaction, &interaction.targets[index]) {
			focus^ = {}
		}
	}
	gesture := &interaction.pointer_gesture
	if gesture.captured_target_id.id != 0 {
		index := get_target_index(interaction, gesture.captured_target_id)
		if index < 0 ||
		   interaction.targets[index].disabled ||
		   !is_target_in_scope(interaction, &interaction.targets[index]) {
			gesture.captured_target_id = {}
			gesture.cancelled = true
		}
	}
	if drag := &interaction.drag; drag.source.id != 0 {
		index := get_target_index(interaction, drag.source)
		if drag.source != gesture.captured_target_id ||
		   index < 0 ||
		   interaction.targets[index].drag_type != drag.kind ||
		   !is_target_in_scope(interaction, &interaction.targets[index]) {
			drag_cancel(drag)
		}
	}
}

@(private)
focus_step :: proc(interaction: ^Interaction, modifiers: SDL.Keymod) {
	if len(interaction.targets) == 0 {
		return
	}
	candidate_count := len(interaction.targets)
	step := 1
	if (modifiers & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {
		step = -1
	}
	previous := interaction.focus.id
	index := get_target_index(interaction, previous)
	if index < 0 && step < 0 {index = 0}
	for _ in 0 ..< candidate_count {
		index = (index + step + candidate_count) % candidate_count
		candidate := &interaction.targets[index]
		if candidate.pointer_only ||
		   candidate.disabled ||
		   (interaction.active_scope_id.id != 0 &&
				   candidate.scope != interaction.active_scope_id) {continue}
		if candidate.id != previous {interaction.focus.release_owners = {}}
		interaction.focus.id = candidate.id
		interaction.focus.visible = true
		return
	}
}

@(private)
record_activation :: proc(
	interaction: ^Interaction,
	target: Element_ID,
	result: ^Interaction_Result,
	event: ^Input_Event,
	modifiers: SDL.Keymod = {},
) {
	if result == nil {return}
	event.target, event.activated = target, true
	append(&interaction.activations, Activation{target, modifiers})
	result.activation_index_1based = len(interaction.activations)
}

@(private)
keyboard_activation_held :: proc(focus: ^Focus, id: Element_ID) -> bool {
	if id.id == 0 || focus.id != id {return false}
	for owner in focus.release_owners {
		if owner == id {return true}
	}
	return false
}

@(private)
CLICK_SLOP_UNITS :: f32(6)

@(private)
Pointer_State :: struct {
	position: [2]f32,
	down:     bool,
}

Cursor_Style :: enum {
	Default,
	Pointer,
	Resize_Horizontal,
	Resize_Vertical,
	Text,
	Crosshair,
	Move,
	Not_Allowed,
}

set_cursor :: proc(style: Cursor_Style, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil ||
	   !state.in_frame ||
	   style < min(Cursor_Style) ||
	   style > max(Cursor_Style) {return}
	state.cursor_override = style
}

set_default_cursor_image :: proc(
	surface: ^SDL.Surface,
	hotspot: [2]i32 = {},
	ui: ^Context = nil,
) -> bool {
	state := window_state(ui)
	if state == nil {return false}
	cursor: ^SDL.Cursor
	if surface != nil {
		if hotspot.x < 0 ||
		   hotspot.y < 0 ||
		   hotspot.x >= surface.w ||
		   hotspot.y >= surface.h {return false}
		cursor = SDL.CreateColorCursor(surface, hotspot.x, hotspot.y)
		if cursor == nil {return false}
	}
	previous := state.cursors[.Default]
	state.cursors[.Default] = cursor
	if previous != nil {
		if previous ==
		   SDL.GetCursor() {state.cursor_retired = previous} else {SDL.DestroyCursor(previous)}
	}
	if !state.in_frame && !state.frame_prepared {apply_cursor(state)}
	return true
}

@(private)
resolve_cursor_style :: proc(state: ^State) -> Cursor_Style {
	if style, overridden := state.cursor_override.?; overridden {return style}
	interaction := &state.interaction
	if interaction.input.pointer.down && !interaction.input.cancel_pending {
		index := get_target_index(interaction, interaction.pointer_gesture.captured_target_id)
		if index >= 0 {return interaction.targets[index].cursor}
	}
	if state.presentation_stale || state.layout.restore_scroll {return .Default}
	if index := get_target_index(interaction, interaction.hovered_target_id); index >= 0 {
		return interaction.targets[index].cursor
	}
	return .Default
}

@(private)
apply_cursor :: proc(state: ^State) {
	defer if state.cursor_retired != nil {
		SDL.DestroyCursor(state.cursor_retired)
		state.cursor_retired = nil
	}
	if state.platform_window == nil || SDL.GetMouseFocus() != state.platform_window {return}
	style := resolve_cursor_style(state)
	cursor := state.cursors[.Default]
	if cursor == nil {cursor = SDL.GetDefaultCursor()}
	if style != .Default {
		slot := &state.cursors[style]
		if slot^ == nil {
			system: SDL.SystemCursor
			switch style {
			case .Default:
				system = .DEFAULT
			case .Pointer:
				system = .POINTER
			case .Resize_Horizontal:
				system = .EW_RESIZE
			case .Resize_Vertical:
				system = .NS_RESIZE
			case .Text:
				system = .TEXT
			case .Crosshair:
				system = .CROSSHAIR
			case .Move:
				system = .MOVE
			case .Not_Allowed:
				system = .NOT_ALLOWED
			}
			slot^ = SDL.CreateSystemCursor(system)
		}
		if slot^ != nil {cursor = slot^}
	}
	if cursor != nil && cursor != SDL.GetCursor() {_ = SDL.SetCursor(cursor)}
}

@(private)
Pointer_Gesture :: struct {
	captured_target_id:             Element_ID,
	origin, last_position:          [2]f32,
	cancelled, activate_on_release: bool,
	click_count:                    u8,
	last_clicked:                   Element_ID,
	last_click_count:               u8,
}

@(private)
Pointer_Motion :: struct {
	last_position: Maybe([2]f32),
	frame_delta:   [2]f32,
}

@(private)
Interaction_Result :: struct {
	press_count, click_count: u8,
	activation_index_1based:  int,
	motion:                   Pointer_Motion,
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

Response :: struct {
	hovered, pressed, held, activated, focused, captured: bool,
	press_count, click_count:                             u8,
}

@(private)
get_resolved_response :: proc(interaction: ^Interaction, id: Element_ID) -> Response {
	if id.id == 0 {return {}}
	result := interaction.results[id]
	captured :=
		interaction.input.pointer.down && interaction.pointer_gesture.captured_target_id == id
	return {
		hovered = interaction.hovered_target_id == id,
		pressed = result.press_count != 0,
		activated = result.activation_index_1based != 0,
		held = captured && !interaction.pointer_gesture.cancelled ||
		keyboard_activation_held(&interaction.focus, id),
		focused = interaction.focus.visible && interaction.focus.id == id,
		captured = captured,
		press_count = result.press_count,
		click_count = result.click_count,
	}
}

get_response :: proc(id: ID = {}, ui: ^Context = nil) -> Response {
	state := get_context_state(ui)
	if state == nil || !state.in_frame {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	index := get_target_index(&state.interaction, {element.id})
	if index >= 0 {
		target := &state.interaction.targets[index]
		if target.disabled || !is_target_in_scope(&state.interaction, target) {return {}}
	}
	return get_resolved_response(&state.interaction, {element.id})
}

get_drag_delta :: proc(id: ID = {}, ui: ^Context = nil) -> [2]f32 {
	state := get_context_state(ui)
	if state == nil || !state.in_frame {return {}}
	element := resolve_element_id(state, id)
	return state.interaction.results[Element_ID{element.id}].motion.frame_delta
}

@(private)
route_pointer_down :: proc(
	interaction: ^Interaction,
	event: ^Input_Event,
	target: ^Interaction_Target,
) {
	if target == nil ||
	   !target.keep_focus && (interaction.active_scope_id.id == 0 || !target.pointer_only) {
		interaction.focus = {
			id = event.target,
		}
	}

	gesture := &interaction.pointer_gesture
	gesture.captured_target_id = event.target
	gesture.origin, gesture.last_position = event.position, event.position
	gesture.cancelled = false
	gesture.activate_on_release = false
	gesture.click_count = 1
	if target == nil {return}
	if gesture.last_clicked == target.id {
		gesture.click_count = u8(
			clamp(u16(event.click_count), 1, u16(gesture.last_click_count) + 1),
		)
	}
	event.click_count = gesture.click_count
	if result := get_or_add_result(interaction, target.id); result != nil {
		result.press_count = max(result.press_count, gesture.click_count)
		result.motion.last_position = event.position
		if target.keyboard == .Default && gesture.click_count % max(target.click_count, 1) == 0 {
			if target.activate_on == .Press && target.drag_type == 0 {
				record_activation(interaction, target.id, result, event, event.modifiers)
			} else {
				gesture.activate_on_release = true
			}
		}
	}
}

@(private)
route_drag :: proc(interaction: ^Interaction, event: ^Input_Event) {
	gesture := &interaction.pointer_gesture
	if gesture.captured_target_id.id == 0 {return}
	event.drag_owner = gesture.captured_target_id
	event.drag_delta = event.position - gesture.last_position
	gesture.last_position = event.position
	if event.drag_delta != {} || event.kind == .Pointer_Up {
		if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
			result.motion.frame_delta += event.drag_delta
			result.motion.last_position = event.position
		}
	}
}

@(private)
route_pointer_up :: proc(interaction: ^Interaction, event: ^Input_Event) {
	event.click_count = 0
	interaction.pointer_gesture.last_clicked = {}
	if interaction.pointer_gesture.captured_target_id.id != 0 {
		if !interaction.pointer_gesture.cancelled &&
		   interaction.pointer_gesture.captured_target_id.id == event.target.id {
			if result := get_or_add_result(
				interaction,
				interaction.pointer_gesture.captured_target_id,
			); result != nil {
				result.click_count = max(
					result.click_count,
					interaction.pointer_gesture.click_count,
				)
				if interaction.pointer_gesture.activate_on_release {
					record_activation(
						interaction,
						interaction.pointer_gesture.captured_target_id,
						result,
						event,
						event.modifiers,
					)
				}
			}
			event.click_count = interaction.pointer_gesture.click_count
			interaction.pointer_gesture.last_clicked =
				interaction.pointer_gesture.captured_target_id
			interaction.pointer_gesture.last_click_count = interaction.pointer_gesture.click_count
		}
	}
	interaction.pointer_gesture.captured_target_id = {}
}

@(private)
pointer_check_slop :: proc(interaction: ^Interaction, position: [2]f32) {
	delta := position - interaction.pointer_gesture.origin
	if delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		interaction.pointer_gesture.cancelled = true
	}
}

@(private)
Drag_State :: struct {
	source, target:  Element_ID,
	kind:            u64,
	payload, offers: [dynamic]u8,
}

@(private)
drag_cancel :: proc(drag: ^Drag_State) {
	drag.source, drag.target, drag.kind = {}, {}, 0
	clear(&drag.payload)
}

drag_source :: proc(kind: u64, payload: []u8, id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || kind == 0 {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	interaction := &state.interaction
	entry, _ := get_or_add_target(interaction, {element.id})
	if entry == nil || entry.disabled {return false}
	offers := &interaction.drag.offers
	offset := len(offers)
	if offset > max(int) - len(payload) {
		log_error("Sati: drag payload size overflow", "interaction skipped", "")
		return false
	}
	if _, err := append(offers, ..payload); err != nil {
		log_error("Sati: could not store a drag payload", "interaction skipped", "")
		return false
	}
	entry.drag_type, entry.drag_offset, entry.drag_length = kind, offset, len(payload)
	entry.hover_only = false
	return true
}

is_dragging :: proc(ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	if state == nil ||
	   state.in_frame ||
	   state.close_requested ||
	   state.layout.restore_scroll {return false}
	interaction := &state.interaction
	if interaction.input.cancel_pending {return false}
	return(
		interaction.drag.source.id != 0 &&
		interaction.drag.source == interaction.pointer_gesture.captured_target_id &&
		interaction.pointer_gesture.cancelled \
	)
}

transfer_drag :: proc(source, destination: ^Context, position: [2]f32) -> bool {
	from, to := get_context_state(source), get_context_state(destination)
	if from == nil ||
	   to == nil ||
	   from == to ||
	   from.in_frame ||
	   to.in_frame ||
	   from.frame_prepared ||
	   to.frame_prepared ||
	   from.close_requested ||
	   to.close_requested ||
	   to.layout.restore_scroll ||
	   !is_dragging(source) ||
	   math.is_nan(position.x) ||
	   math.is_nan(position.y) ||
	   math.is_inf(position.x) ||
	   math.is_inf(position.y) {return false}
	if (!from.headless || !to.headless) && !SDL.IsMainThread() {return false}
	input := &to.interaction.input
	if input.cancel_pending || to.interaction.drag.source.id != 0 {return false}
	drag := &from.interaction.drag
	offset := len(input.text_bytes)
	if offset > max(int) - len(drag.payload) || len(input.events) == max(int) {return false}
	if reserve(&input.events, len(input.events) + 1) != nil {return false}
	if _, err := append(&input.text_bytes, ..drag.payload[:]); err != nil {return false}
	if _, err := append(
		&input.events,
		Input_Event {
			kind = .Drag_Transfer,
			position = position,
			drop_source = drag.source,
			drop_source_window = from.window_id,
			drop_type = drag.kind,
			text_offset = offset,
			text_length = len(drag.payload),
		},
	); err != nil {
		resize(&input.text_bytes, offset)
		return false
	}
	drag_cancel(drag)
	from.interaction.pointer_gesture.captured_target_id = {}
	from.interaction.pointer_gesture.cancelled = true
	from.interaction.pointer_gesture.last_clicked = {}
	from.interaction.input.pointer.down = false
	from.interaction.input.touch_active = false
	from.interaction.input.touch_scroll = {}
	from.interaction.input.touch_scrolling = false
	request_frame(source)
	request_frame(destination)
	return true
}

Drop_Result :: struct {
	hovered, dropped: bool,
	source:           CLAY.ElementId,
	source_window:    SDL.WindowID,
	payload:          []u8,
	position:         [2]f32,
}

drop_target :: proc(kind: u64, id: ID = {}, ui: ^Context = nil) -> Drop_Result {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || kind == 0 {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	interaction := &state.interaction
	entry, inserted := get_or_add_target(interaction, {element.id})
	if entry == nil || entry.disabled {return {}}
	if inserted {entry.keep_focus = true}
	entry.drop_type = kind
	entry.hover_only = false
	if !is_target_in_scope(interaction, entry) {return {}}
	result := Drop_Result {
		hovered = interaction.drag.target.id == element.id && interaction.drag.kind == kind,
	}
	for &event in interaction.input.events {
		if event.drop_target.id != element.id ||
		   event.drop_type != kind ||
		   event.consumed {continue}
		event.consumed = true
		return {
			dropped = true,
			source = {id = event.drop_source.id},
			source_window = event.drop_source_window,
			payload = interaction.input.text_bytes[event.text_offset:][:event.text_length],
			position = event.position,
		}
	}
	return result
}

External_Drop_Kind :: enum {
	Begin,
	Position,
	File,
	Text,
	Complete,
}

External_Drop :: struct {
	kind:     External_Drop_Kind,
	position: [2]f32,
	text:     string,
}

poll_external_drop :: proc(ui: ^Context = nil) -> (External_Drop, bool) {
	state := require_frame_state(ui)
	if state == nil {return {}, false}
	input := &state.interaction.input
	for input.external_drop_cursor < len(input.events) {
		event := &input.events[input.external_drop_cursor]
		input.external_drop_cursor += 1
		if event.kind != .External_Drop || event.consumed {continue}
		event.consumed = true
		return {
				event.drop_kind,
				event.position,
				string(input.text_bytes[event.text_offset:][:event.text_length]),
			},
			true
	}
	return {}, false
}
