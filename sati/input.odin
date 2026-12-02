package sati

import CLAY "../clay"
import "core:mem"
import "core:math"
import "core:strings"
import SDL "vendor:sdl3"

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
	kind: Input_Event_Kind,

	position: [2]f32,

	scancode:  SDL.Scancode,
	keycode: SDL.Keycode,
	modifiers: SDL.Keymod,

	repeat: bool,
	gamepad: bool,

	click_count: u8,
	touch: bool,

	focused: bool,
	target: Element_ID,
	drag_owner: Element_ID,
	drag_delta: [2]f32,
	consumed, activated, dragged: bool,
	focus_before, focus_after: Element_ID,
	text_offset, text_length: int,
	composition_start, composition_length: i32,
	editing, composing, cancel_composition: bool,
	shortcut: Maybe(Shortcut_Registration),

	wheel_delta: [2]f32,
	drop_kind: External_Drop_Kind,
	drop_source, drop_target: Element_ID,
	drop_source_window: SDL.WindowID,
	drop_type: u64,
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
			(state.gamepad == nil || SDL.GetGamepadID(state.gamepad) != event.gbutton.which ||
			 !state.interaction.input.gamepad_focused) {return}
		key: SDL.Scancode
		mods: SDL.Keymod
		#partial switch SDL.GamepadButton(event.gbutton.button) {
		case .SOUTH: key = .RETURN
		case .EAST: key = .ESCAPE
		case .DPAD_UP: key = .UP
		case .DPAD_DOWN: key = .DOWN
		case .DPAD_LEFT: key = .LEFT
		case .DPAD_RIGHT: key = .RIGHT
		case .LEFT_SHOULDER: key, mods = .TAB, SDL.KMOD_SHIFT
		case .RIGHT_SHOULDER: key = .TAB
		case: return
		}
		down := event.type == .GAMEPAD_BUTTON_DOWN
		if down || key == .RETURN {
			input_push(&state.interaction, {kind = down ? .Key_Down : .Key_Up, scancode = key, modifiers = mods, gamepad = true})
		}
	case: unreachable()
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
		if !input.touch_active || input.touch_device != finger.touchID || input.touch_finger != finger.fingerID {return}
		#partial switch event.type {
		case .FINGER_MOTION: kind = .Pointer_Move
		case .FINGER_UP: kind = .Pointer_Up
		case .FINGER_CANCELED: kind = .Pointer_Cancel
		case: unreachable()
		}
		if kind != .Pointer_Move {
			input.touch_active = false
			input.pointer.down = false
		}
	}
	position := [2]f32{finger.x, finger.y} * state.layout.viewport
	input.pointer.position = position
	input_push(&state.interaction, {kind = kind, position = position, click_count = 1, touch = true})
}

@(private)
touch_pan_route :: proc(state: ^State, event: ^Input_Event) {
	input := &state.interaction.input
	if input.touch_scroll.id == 0 {return}
	released := event.kind == .Pointer_Up
	delta := event.position - input.touch_scroll_position
	if input.touch_scrolling || delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		input.touch_scrolling = true
		clip := ui_clip_index(&state.layout, input.touch_scroll.id)
		for units, axis in delta {
			if units != 0 {scroll_axis(&state.layout, clip, event.position, axis, units, captured = true)}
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
			if ticks != 0 {scroll_axis(&state.layout, clip, event.position, axis, wheel_delta_units(ticks, axis))}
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
	clips := layout.hit_clips[:]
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
	events:      [dynamic]Input_Event,
	text_bytes: [dynamic]u8,
	external_drop_cursor: int,
	text_owner: Element_ID,
	text_session_ns: u64,
	text_session_policy: Keyboard_Policy,
	text_handoff, text_composing, text_awaiting_commit: bool,
	text_area_owner: Element_ID,
	text_area_view: CLAY.ElementId,
	text_area_caret_x, text_area_caret_y, text_area_caret_height: f32,
	text_area_last: SDL.Rect,
	text_area_last_cursor: i32,
	text_area_known: bool,
	window_focused: bool,
	gamepad_focused: bool,
	cancel_pending: bool,
	pointer:     Pointer_State,
	touch_active: bool,
	touch_device: SDL.TouchID,
	touch_finger: SDL.FingerID,
	touch_scroll: CLAY.ElementId,
	touch_scroll_position: [2]f32,
	touch_scrolling: bool,
}

@(private)
Element_ID :: struct { id: u32 }

@(private)
Interaction :: struct {
	input: Input,
	focus: Focus,
	focus_restore: Element_ID,
	targets: [dynamic]Interaction_Target,
	target_indices: map[Element_ID]int,
	registration_failed: bool,
	hovered, tooltip_hovered: Element_ID,
	activations: [dynamic]Activation,
	results: map[Element_ID]Interaction_Result,
	results_failed: bool,
	pointer_gesture: Pointer_Gesture,
	drag: Drag_State,
	shortcuts: [dynamic]Shortcut_Registration,
	scope_current, scope_active: Element_ID,
}

feed_event :: proc(event: ^SDL.Event, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil || state.in_frame || state.frame_prepared || event == nil || !state.headless && !SDL.IsMainThread() {
		log_error("Sati: cannot feed event", "missing event or context, or a frame is prepared or open", "feed events between frames")
		return
	}
	if !state.headless && frame_wake_event != 0 && u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		if event.user.windowID == state.window_id {state.redraw_frames = max(state.redraw_frames, 1)}
		return
	}
	if !state.headless && event.type >= .WINDOW_FIRST && event.type <= .WINDOW_LAST &&
	   event.window.windowID == state.window_id {
		frame_request(ui)
		pointer := &state.interaction.input.pointer
		if event.type == .WINDOW_MOUSE_LEAVE && !pointer.down {
			pointer.position = {-1, -1}
		} else if event.type == .WINDOW_MOUSE_ENTER && !state.interaction.input.touch_active &&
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
		case .KEY_DOWN, .KEY_UP: window_id = event.key.windowID
		case .TEXT_INPUT: window_id = event.text.windowID
		case .TEXT_EDITING: window_id = event.edit.windowID
		case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE: window_id = event.drop.windowID
		case .MOUSE_MOTION: window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP: window_id = event.button.windowID
		case .MOUSE_WHEEL: window_id = event.wheel.windowID
		case .FINGER_DOWN: window_id = event.tfinger.windowID
		case .FINGER_UP, .FINGER_MOTION, .FINGER_CANCELED:
			// A captured finger can leave the window before it is released.
			touch_event(state, event)
			return
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_CLOSE_REQUESTED:
			window_id = event.window.windowID
		case: return
		}
		if window_id != state.window_id {
			return
		}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.close_requested = true

	case .KEY_DOWN:
		input_push(&state.interaction, {
			kind = .Key_Down,
			scancode = event.key.scancode,
			keycode = event.key.key,
			modifiers = event.key.mod,
			repeat = event.key.repeat,
		})

	case .KEY_UP:
		if activation_key(event.key.scancode) != .None {
			input_push(&state.interaction, {kind = .Key_Up, scancode = event.key.scancode})
		}

	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		input := &state.interaction.input
		if input.cancel_pending {return}
		kind: External_Drop_Kind
		#partial switch event.type {
		case .DROP_BEGIN: kind = .Begin
		case .DROP_POSITION: kind = .Position
		case .DROP_FILE: kind = .File
		case .DROP_TEXT: kind = .Text
		case .DROP_COMPLETE: kind = .Complete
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
		input_push(&state.interaction, {kind = .External_Drop, drop_kind = kind,
			position = {event.drop.x, event.drop.y}, text_offset = offset, text_length = len(value)})

	case .TEXT_INPUT:
		input_text_push(&state.interaction, .Text_Commit, event.text.text, event.text.timestamp)

	case .TEXT_EDITING:
		input_text_push(&state.interaction, .Text_Composition, event.edit.text, event.edit.timestamp, event.edit.start, event.edit.length)

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID || state.interaction.input.touch_active {return}
		state.interaction.input.pointer.position = {event.motion.x, event.motion.y}
		input_push(&state.interaction, {kind = .Pointer_Move, position = state.interaction.input.pointer.position})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID || state.interaction.input.touch_active {return}
		if event.button.button == 0 {return}
		state.interaction.input.pointer.position = {event.button.x, event.button.y}
		if event.button.button == SDL.BUTTON_RIGHT && event.type == .MOUSE_BUTTON_DOWN {
			input_push(&state.interaction, {kind = .Context_Menu, position = state.interaction.input.pointer.position})
			return
		}
		if event.button.button != SDL.BUTTON_LEFT {return}
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		state.interaction.input.pointer.down = kind == .Pointer_Down
		input_push(&state.interaction, {
			kind = kind,
			position = state.interaction.input.pointer.position,
			click_count = event.button.clicks,
			modifiers = SDL.GetModState(),
		})

	case .MOUSE_WHEEL:
		direction : f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := [2]f32{event.wheel.x, event.wheel.y} * direction
		if delta != {} {
			input_push(&state.interaction, {
				kind = .Wheel, wheel_delta = delta,
				position = {event.wheel.mouse_x, event.wheel.mouse_y},
			})
		}

	case .FINGER_DOWN, .FINGER_UP, .FINGER_MOTION, .FINGER_CANCELED:
		touch_event(state, event)

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		state.interaction.input.gamepad_focused = event.type == .WINDOW_FOCUS_GAINED
		if event.type == .WINDOW_FOCUS_LOST {
			state.interaction.input.touch_active = false
			state.interaction.input.pointer.down = false
		}
		input_push(&state.interaction, {
			kind = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})

	case:

	}
}

@(private)
input_targets_clear :: proc(ui: ^Interaction) {
	clear(&ui.targets)
	clear(&ui.target_indices)
	clear(&ui.activations)
	clear(&ui.results)
	ui.focus = {}
	ui.hovered, ui.tooltip_hovered = {}, {}
	ui.pointer_gesture = {}
	drag_cancel(&ui.drag)
	clear(&ui.shortcuts)
	ui.scope_active, ui.scope_current = {}, {}
	ui.input.touch_scroll, ui.input.touch_scroll_position = {}, {}
	ui.input.touch_scrolling = false
	ui.input.text_area_owner, ui.input.text_area_view, ui.input.text_area_caret_x = {}, {}, 0
	ui.input.text_handoff = true
}

@(private)
input_discard_pointer :: proc(ui: ^Interaction) {
	input := &ui.input
	write := 0
	for event in input.events {
		#partial switch event.kind {
		case .Pointer_Down, .Pointer_Up, .Pointer_Move, .Pointer_Cancel, .Context_Menu, .Wheel, .Drag_Transfer:
			continue
		}
		input.events[write] = event
		write += 1
	}
	resize(&input.events, write)
	ui.pointer_gesture = {}
	input.pointer.down, input.touch_active, input.touch_scrolling = false, false, false
	input.touch_scroll = {}
	drag_cancel(&ui.drag)
}

@(private)
input_route :: proc(state: ^State) -> bool {
	ui := &state.interaction

	gesture := &ui.pointer_gesture
	clear(&ui.activations)
	clear(&ui.results)
	ui.results_failed = false
	if reserve(&ui.activations, len(ui.input.events)) != nil {
		input_cancel_batch(&ui.input)
		return false
	}
	if ui.input.cancel_pending {
		ui.focus.release_owners = {}
		gesture^ = {}
		ui.input.pointer.down = false
		ui.input.touch_active = false
		ui.input.touch_scroll = {}
		ui.input.touch_scrolling = false
		ui.input.text_handoff = true
		drag_cancel(&ui.drag)
		ui.input.cancel_pending = false
	}
	if keyboard_activation_held(&ui.focus, ui.focus.id) && target_index_of(ui, ui.focus.id) < 0 {
		ui.focus.release_owners = {}
	}

	ime_commit := false
	for event_index in 0 ..< len(ui.input.events) {
		event := &ui.input.events[event_index]
		event.focus_before = ui.focus.id
		if event.touch {
			#partial switch event.kind {
			case .Pointer_Move, .Pointer_Up: touch_pan_route(state, event)
			case .Pointer_Cancel: ui.input.touch_scroll, ui.input.touch_scrolling = {}, false
			}
		}

		switch event.kind {
		case .Key_Down:
			if event.scancode == .F10 && event.modifiers & (KEY_SHORTCUT_MODIFIERS | SDL.KMOD_SHIFT) == SDL.KMOD_SHIFT && !event.repeat {
				if target := focused_target(ui); target != nil && target.context_menu {
					event.kind = .Context_Menu
					event.target = target.id
					continue
				}
			}
			if event.scancode == .ESCAPE && ui.drag.source.id != 0 && gesture.cancelled && !ui.input.text_composing {
				drag_cancel(&ui.drag)
				event.consumed = true
				continue
			}
			input := &ui.input
			target := focused_target(ui)
			if !event.gamepad && target != nil && !target.pointer_only && target.keyboard != .Default && event.scancode != .TAB {
				pending := input.text_awaiting_commit
				input.text_awaiting_commit = false
				if input.text_composing || ime_commit && (event.scancode == .RETURN || event.scancode == .KP_ENTER) {
					event.target = ui.focus.id
					event.editing, event.composing = true, true
					if event.scancode == .ESCAPE {
						event.cancel_composition = true
						input.text_composing = false
						input.text_handoff = true
					}
				} else if pending && !editing_key(event.scancode, event.keycode, event.modifiers) {
					event.target = ui.focus.id
					event.editing = true
				} else {
					input_route_key_down(ui, event, target)
				}
			} else {
				input_route_key_down(ui, event, target)
			}

		case .Key_Up:
			if key := activation_key(event.scancode); key != .None {
				owner := ui.focus.release_owners[key]
				ui.focus.release_owners[key] = {}
				if owner.id != 0 && owner == ui.focus.id {
					record_activation(ui, owner, result_enter(ui, owner), event)
				}
			}

		case .Context_Menu:
			event.target, _ = target_under_pointer(state, event.position, context_menu = true)

		case .Pointer_Down:
			if ui.input.text_composing || ui.input.text_awaiting_commit {
				ui.input.text_handoff = true
			}

			target, entry := target_under_pointer(state, event.position)
			event.target = target
			if event.touch {
				ui.input.touch_scroll, ui.input.touch_scrolling = {}, false
				ui.input.touch_scroll_position = event.position
				if entry == nil || !entry.touch_drag && entry.drag_type == 0 {
					clip := scroll_target_clip(state, event.position)
					if clip != 0 {ui.input.touch_scroll = {id = state.layout.ui_clips[clip].id}}
				}
			}
			input_route_pointer_down(ui, event, entry)
			drag_cancel(&ui.drag)
			if entry != nil && entry.drag_type != 0 {
				if _, err := append(&ui.drag.payload, ..ui.drag.offers[entry.drag_offset:][:entry.drag_length]); err != nil {
					input_cancel_batch(&ui.input)
					return false
				}
				ui.drag.source, ui.drag.kind = entry.id, entry.drag_type
			}

		case .Pointer_Up:
			pointer_check_slop(ui, event.position)
			event.dragged = gesture.owner.id != 0 && gesture.cancelled
			if gesture.owner.id != 0 && !gesture.cancelled {
				event.target, _ = target_under_pointer(state, event.position)
			}
			input_route_drag(ui, event)

			input_route_pointer_up(ui, event)
			drag := &ui.drag
			if gesture.cancelled && drag.source.id != 0 {
				target, _ := target_under_pointer(state, event.position, drag.kind)
				if target.id != 0 {
					offset := len(ui.input.text_bytes)
					if offset > max(int) - len(drag.payload) {
						input_cancel_batch(&ui.input)
						return false
					}
					if _, err := append(&ui.input.text_bytes, ..drag.payload[:]); err != nil {
						input_cancel_batch(&ui.input)
						return false
					}
					event.drop_target, event.drop_source, event.drop_type = target, drag.source, drag.kind
					event.drop_source_window = state.window_id
					event.text_offset, event.text_length = offset, len(drag.payload)
				}
			}
			drag_cancel(drag)

		case .Pointer_Cancel:
			drag_cancel(&ui.drag)
			ui.pointer_gesture.owner = {}
			ui.pointer_gesture.cancelled = true
			ui.pointer_gesture.last_clicked = {}

		case .Pointer_Move:
			input_route_drag(ui, event)

			pointer_check_slop(ui, event.position)
			if gesture.cancelled && ui.drag.source.id != 0 {
				ui.drag.target, _ = target_under_pointer(state, event.position, ui.drag.kind)
			}

		case .Window_Focus:
			if !event.focused {
				drag_cancel(&ui.drag)
				ui.input.text_handoff = true
				ui.focus.release_owners = {}
				ui.input.touch_scroll, ui.input.touch_scrolling = {}, false
				ui.pointer_gesture.owner = {}
				ui.pointer_gesture.last_clicked = {}
			}

		case .Drag_Transfer:
			if ui.drag.source.id == 0 {
				event.drop_target, _ = target_under_pointer(state, event.position, event.drop_type)
			}
		case .External_Drop:
		case .Wheel: // Routed after Clay updates its scroll containers.
		case .Text_Commit, .Text_Composition:
			target := focused_target(ui)
			if !ui.input.text_handoff && ui.focus.id == ui.input.text_owner && target != nil && !target.pointer_only && target.keyboard >= .Editable && target.keyboard <= .Masked {
				event.target = ui.focus.id
				if event.kind == .Text_Composition {
					if event.text_length > 0 {
						ui.input.text_composing = true
						ui.input.text_awaiting_commit = false
					} else {
						ui.input.text_awaiting_commit = ui.input.text_awaiting_commit || ui.input.text_composing
						ui.input.text_composing = false
					}
				} else {
					ime_commit = ui.input.text_composing || ui.input.text_awaiting_commit
					ui.input.text_composing, ui.input.text_awaiting_commit = false, false
				}
			}
		}
		if ui.results_failed {
			input_cancel_batch(&ui.input)
			return false
		}
		event.focus_after = ui.focus.id
		if event.focus_after != event.focus_before {ui.input.text_handoff = true}
		if ui.input.text_handoff {
			ui.input.text_composing, ui.input.text_awaiting_commit = false, false
		}
	}
	return true
}

Shortcut_Key :: SDL.Keycode
Shortcut_Modifier :: enum { Primary, Shift, Control, Alt, Super }
Shortcut_Modifiers :: bit_set[Shortcut_Modifier]

Shortcut :: struct {
	key: Shortcut_Key,
	modifiers: Shortcut_Modifiers,
}

Shortcut_Config :: struct {
	scope: ID,
	repeat: bool,
	allow_modal: bool,
}

@(private)
Shortcut_Registration :: struct {
	chord: Shortcut,
	scope: Element_ID,
	repeat: bool,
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
shortcut_resolve :: proc(ui: ^Interaction, event: ^Input_Event, target: ^Interaction_Target) -> int {
	if event.gamepad || event.keycode == 0 || event.modifiers & SDL.KMOD_MODE != {} {return 0}
	modifiers := shortcut_modifiers(event.modifiers)
	if target != nil && !target.pointer_only && target.keyboard != .Default &&
	   (modifiers & {.Control, .Super} == {} || {.Control, .Alt} <= modifiers) {return 0}
	fallback: int
	for entry, entry_index in ui.shortcuts {
		if entry.chord.key != event.keycode || entry.chord.modifiers != modifiers ||
		   event.repeat && !entry.repeat {continue}
		if entry.scope.id != 0 {
			if target != nil && entry.scope == target.id {return entry_index + 1}
			if entry.scope == ui.scope_active {fallback = entry_index + 1}
		} else if (ui.scope_active.id == 0 || entry.allow_modal) && fallback == 0 {
			fallback = entry_index + 1
		}
	}
	return fallback
}

shortcut_pressed :: proc(shortcut: Shortcut, config: Shortcut_Config = {}, ui: ^Context = nil) -> bool {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed || shortcut.key == 0 {return false}
	scope := explicit_element_id(config.scope)
	if config.scope != nil && scope.id == 0 {return false}
	chord := Shortcut{shortcut.key, shortcut_modifiers_normalize(shortcut.modifiers)}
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
input_route_key_down :: proc(ui: ^Interaction, event: ^Input_Event, target: ^Interaction_Target) {
	if event.scancode == .TAB && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		if !event.repeat {focus_step(ui, event.modifiers)}
		return
	}
	if event.scancode == .ESCAPE && ui.scope_active.id != 0 && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		event.target = ui.scope_active
		return
	}
	if target != nil && !target.pointer_only && target.keyboard != .Default {
		vertical := .Keyboard_Vertical in target.direction_keys &&
			(event.scancode == .UP || event.scancode == .DOWN || event.scancode == .PAGEUP || event.scancode == .PAGEDOWN)
		if !event.gamepad && (vertical || editing_key(event.scancode, event.keycode, event.modifiers)) {
			event.target = ui.focus.id
			event.editing = true
			return
		}
		if activation_key(event.scancode) != .None && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {return}
	}
	if slot := shortcut_resolve(ui, event, target); slot != 0 {
		event.shortcut = ui.shortcuts[slot - 1]
		return
	}
	if !event.gamepad && activation_key(event.scancode) == .None &&
	   !navigation_key(event.scancode) && !selection_chord(event.scancode, event.modifiers) {return}
	focus := &ui.focus
	if event.gamepad && (target == nil || target.pointer_only || .Gamepad not_in target.direction_keys) &&
		(event.scancode == .UP || event.scancode == .DOWN || event.scancode == .LEFT || event.scancode == .RIGHT) {
		mods := event.scancode == .UP || event.scancode == .LEFT ? SDL.KMOD_SHIFT : SDL.KMOD_NONE
		focus_step(ui, mods)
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
		record_activation(ui, focus.id, result_enter(ui, focus.id), event)
	}
}

// Navigation keys are routed to the focused element, including native repeats.
Key :: enum { Left, Right, Up, Down, Home, End, Page_Up, Page_Down, Escape }

@(private)
key_scancode :: proc(key: Key) -> SDL.Scancode {
	switch key {
	case .Left: return .LEFT
	case .Right: return .RIGHT
	case .Up: return .UP
	case .Down: return .DOWN
	case .Home: return .HOME
	case .End: return .END
	case .Page_Up: return .PAGEUP
	case .Page_Down: return .PAGEDOWN
	case .Escape: return .ESCAPE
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

// Consume a navigation key targeted at this element. Pointer focus also works.
key_pressed :: proc(key: Key, id: ID = {}, ui: ^Context = nil) -> bool {
	state := state_find(ui)
	if state == nil {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	index := target_index_of(&state.interaction, {element.id})
	if index >= 0 && state.interaction.targets[index].disabled {return false}
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down && !event.consumed && !event.editing && event.target.id == element.id &&
		   event.scancode == key_scancode(key) &&
		   (event.modifiers & KEY_SHORTCUT_MODIFIERS) == SDL.KMOD_NONE {
			event.consumed = true
			return true
		}
	}
	return false
}

focus_set :: proc(id: ID, visible := true, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil {
		log_error("Sati: cannot set focus", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, id)
	interaction := &state.interaction
	index := target_index_of(interaction, {element.id})
	if index < 0 {return}
	target := &interaction.targets[index]
	if target.disabled || target.pointer_only || !target_in_scope(interaction, target) {return}
	interaction.focus = {id = target.id, visible = visible}
}

pointer_position :: proc(ui: ^Context = nil) -> [2]f32 {
	state := state_find(ui)
	return state != nil ? state.interaction.input.pointer.position : {}
}

Focus_Scope :: struct {
	previous, id: Element_ID,
}

// Modal focus groups are generic: popup widgets only compose this API.
focus_scope_begin :: proc(id: ID, ui: ^Context = nil) -> Focus_Scope {
	state := state_find(ui)
	if state == nil {
		log_error("Sati: cannot begin focus scope", "the context is unavailable", "")
		return {}
	}
	if state.in_frame && state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	scope := Focus_Scope{previous = state.interaction.scope_current, id = {element.id}}
	state.interaction.scope_current = scope.id
	state.interaction.scope_active = scope.id
	return scope
}

focus_scope_end :: proc(scope: Focus_Scope, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil || scope.id.id == 0 || state.interaction.scope_current != scope.id {return}
	ui_state := &state.interaction
	focus := &ui_state.focus
	index := target_index_of(ui_state, focus.id)
	if ui_state.scope_active == scope.id &&
	   (index < 0 || ui_state.targets[index].scope != scope.id ||
	    ui_state.targets[index].pointer_only || ui_state.targets[index].disabled) {
		for candidate in ui_state.targets {
			if candidate.scope == scope.id && !candidate.disabled && !candidate.pointer_only {
				focus^ = {id = candidate.id, visible = true}
				break
			}
		}
	}
	state.interaction.scope_current = scope.previous
}

focus_get :: proc(ui: ^Context = nil) -> ID {
	state := state_find(ui)
	if state == nil {return {}}
	return CLAY.ElementId{id = state.interaction.focus.id.id}
}

Activation_Trigger :: enum u8 {
	Default, // Enter on press; mouse and Space on release
	Press,
	Release,
}

@(private)
Activation_Key :: enum u8 { None, Enter, Keypad_Enter, Space }

@(private)
activation_key :: proc(scancode: SDL.Scancode) -> Activation_Key {
	#partial switch scancode {
	case .RETURN: return .Enter
	case .KP_ENTER: return .Keypad_Enter
	case .SPACE: return .Space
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
	log_error("Sati: input batch canceled", "event storage exhausted", "the batch was dropped and capture will be released")
}

@(private)
input_push :: proc(ui: ^Interaction, event: Input_Event) {
	input := &ui.input
	if input.cancel_pending {return}
	if event.kind == .Pointer_Move && len(input.events) != 0 {
		last := input.events[len(input.events) - 1]
		if last.kind == .Pointer_Move && last.touch == event.touch && last.position == event.position {return}
	}
	if _, err := append(&input.events, event); err != nil {
		input_cancel_batch(input)
		return
	}
}

@(private)
input_text_push :: proc(ui: ^Interaction, kind: Input_Event_Kind, payload: cstring, timestamp: u64, start: i32 = -1, length: i32 = -1) {
	input := &ui.input
	if input.cancel_pending || input.text_owner.id == 0 ||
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
	input_push(ui, {kind = kind, text_offset = offset, text_length = len(value),
		composition_start = start, composition_length = length})
}

Keyboard_Policy :: enum { Default, Read_Only, Editable, Password, Masked }

@(private)
focused_target :: proc(ui: ^Interaction) -> ^Interaction_Target {
	index := target_index_of(ui, ui.focus.id)
	if index < 0 {return nil}
	target := &ui.targets[index]
	if target.disabled || !target_in_scope(ui, target) {return nil}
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
	case .SPACE: return true
	case:
		if !editing_shortcut(modifiers) {return false}
		return key == SDL.K_A || key == SDL.K_C || key == SDL.K_X ||
			key == SDL.K_V || key == SDL.K_Z || key == SDL.K_Y
	}
}

@(private)
input_text_session :: proc(state: ^State, accepted: bool) {
	if state.headless || state.platform_window == nil {return}
	ui := &state.interaction
	input := &ui.input
	window := state.platform_window
	desired: Element_ID
	policy: Keyboard_Policy
	target := focused_target(ui)
	if accepted && SDL.GetKeyboardFocus() == window && target != nil && !target.pointer_only && target.keyboard >= .Editable && target.keyboard <= .Masked {
		desired, policy = ui.focus.id, target.keyboard
	}
	if input.text_owner != desired || input.text_handoff || input.text_session_policy != policy {
		if SDL.TextInputActive(window) {
			if !SDL.ClearComposition(window) {log_warning("SDL: could not clear composition", sdl_error(), "")}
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
		if !input.text_area_known || area != input.text_area_last || caret != input.text_area_last_cursor {
			rectangle: Maybe(^SDL.Rect)
			if found {rectangle = &area}
			if SDL.SetTextInputArea(window, rectangle, caret) {
				input.text_area_last, input.text_area_last_cursor, input.text_area_known = area, caret, true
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
				kind := policy == .Masked ? SDL.TextInputType.TEXT_PASSWORD_HIDDEN : SDL.TextInputType.TEXT_PASSWORD_VISIBLE
				if SDL.SetNumberProperty(properties, SDL.PROP_TEXTINPUT_TYPE_NUMBER, i64(kind)) &&
				   SDL.SetBooleanProperty(properties, SDL.PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, false) {
					started = SDL.StartTextInputWithProperties(window, properties)
				}
			}
		}
		if started {input.text_owner, input.text_session_policy = desired, policy}
		else {log_error("SDL: could not start text input", sdl_error(), "")}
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
	case .UP, .DOWN, .PAGEUP, .PAGEDOWN, .HOME, .END: return true
	case .A, .SPACE: return mods & SDL.KMOD_SHIFT == {}
	}
	return false
}

Direction_Key_Ownership :: enum { Keyboard_Vertical, Gamepad }
Direction_Keys :: bit_set[Direction_Key_Ownership]

Interaction_Config :: struct {
	activate_on: Activation_Trigger,
	click_count: u8,
	keep_focus: bool,
	keyboard: Keyboard_Policy,
	disabled: bool,
	pointer_only: bool,
	cursor: Cursor_Style,
	touch_drag: bool,
	direction_keys: Direction_Keys,
	selection_keys: bool,
}

@(private)
Interaction_Target :: struct {
	using config: Interaction_Config,
	id: Element_ID,
	clip_index: u32,
	drag_type, drop_type: u64,
	context_menu, tooltip, hover_only: bool,
	drag_offset, drag_length: int,
	scope: Element_ID,
}

@(private)
Activation :: struct {
	target: Element_ID,
	modifiers: SDL.Keymod,
}

@(private)
Focus :: struct {
	id: Element_ID,
	visible: bool,
	release_owners: [Activation_Key]Element_ID,
}

@(private)
target_under_pointer :: proc(ui: ^State, position: CLAY.Vector2, drop_type: u64 = 0, context_menu := false,
	tooltip_hover: ^Element_ID = nil) -> (Element_ID, ^Interaction_Target) {
	if tooltip_hover != nil {tooltip_hover^ = {}}
	if ui.presentation_stale || ui.layout.restore_scroll {return {}, nil}
	CLAY.SetPointerState(position, ui.interaction.input.pointer.down)
	over := CLAY.GetPointerOverIds()
	target: ^Interaction_Target
	pointer_resolved := false
	for pointer_over_index := int(over.length) - 1; pointer_over_index >= 0; pointer_over_index -= 1 {
		id := over.internalArray[pointer_over_index]
		index := target_index_of(&ui.interaction, {id.id})
		if index < 0 {continue}
		entry := &ui.interaction.targets[index]
		if !target_in_scope(&ui.interaction, entry) ||
		   !clip_chain_contains(ui.layout.hit_clips[:], entry.clip_index, position) {continue}
		if tooltip_hover != nil && tooltip_hover.id == 0 && entry.tooltip {tooltip_hover^ = entry.id}
		if !pointer_resolved && !entry.hover_only && (!context_menu || entry.context_menu) {
			if entry.disabled {pointer_resolved = true}
			else if drop_type == 0 || entry.drop_type == drop_type && entry.id != ui.interaction.drag.source {
				target, pointer_resolved = entry, true
			}
		}
		if pointer_resolved && (tooltip_hover == nil || tooltip_hover.id != 0) {break}
	}
	if target == nil {return {}, nil}
	return target.id, target
}

interact :: proc(id: ID = {}, config: Interaction_Config = {}, ui: ^Context = nil) -> Response {
	state := frame_submit_state(ui)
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
	entry, _ := target_enter(interaction, {element.id})
	if entry == nil {return {}}
	keep_drop_focus := entry.drop_type != 0 && entry.keep_focus
	entry.config = config
	entry.hover_only = false
	entry.keep_focus = config.keep_focus || keep_drop_focus
	entry.scope = interaction.scope_current
	if entry.disabled || !target_in_scope(interaction, entry) {return {}}
	return response_get(interaction, entry.id)
}

@(private)
target_enter :: proc(ui: ^Interaction, id: Element_ID) -> (^Interaction_Target, bool) {
	if ui.registration_failed {return nil, false}
	_, slot, inserted, error := map_entry(&ui.target_indices, id)
	if error == nil {
		if !inserted {return &ui.targets[slot^], false}
		entry := Interaction_Target{id = id, scope = ui.scope_current, config = {pointer_only = true}}
		if _, append_error := append(&ui.targets, entry); append_error == nil {
			slot^ = len(ui.targets) - 1
			return &ui.targets[slot^], true
		}
		delete_key(&ui.target_indices, id)
	}
	ui.registration_failed = true
	log_error("Sati: could not register an input target", "allocation failed", "frame rejected")
	return nil, false
}

@(private)
target_index_of :: proc(ui: ^Interaction, id: Element_ID) -> int {
	index, found := ui.target_indices[id]
	return found ? index : -1
}

@(private)
target_in_scope :: proc(ui: ^Interaction, target: ^Interaction_Target) -> bool {
	return ui.scope_active.id == 0 || target.scope == ui.scope_active
}

@(private)
input_targets_reconcile :: proc(interaction: ^Interaction) {
	focus := &interaction.focus
	if focus.id.id != 0 {
		index := target_index_of(interaction, focus.id)
		if index < 0 || interaction.targets[index].disabled || !target_in_scope(interaction, &interaction.targets[index]) {
			focus^ = {}
		}
	}
	gesture := &interaction.pointer_gesture
	if gesture.owner.id != 0 {
		index := target_index_of(interaction, gesture.owner)
		if index < 0 || interaction.targets[index].disabled || !target_in_scope(interaction, &interaction.targets[index]) {
			gesture.owner = {}
			gesture.cancelled = true
		}
	}
	if drag := &interaction.drag; drag.source.id != 0 {
		index := target_index_of(interaction, drag.source)
		if drag.source != gesture.owner || index < 0 || interaction.targets[index].drag_type != drag.kind ||
		   !target_in_scope(interaction, &interaction.targets[index]) {
			drag_cancel(drag)
		}
	}
}

@(private)
focus_step :: proc(ui: ^Interaction, modifiers: SDL.Keymod) {
	if len(ui.targets) == 0 {
		return
	}
	candidate_count := len(ui.targets)
	step := 1
	if (modifiers & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {
		step = -1
	}
	previous := ui.focus.id
	index := target_index_of(ui, previous)
	if index < 0 && step < 0 {index = 0}
	for _ in 0 ..< candidate_count {
		index = (index + step + candidate_count) % candidate_count
		candidate := &ui.targets[index]
		if candidate.pointer_only || candidate.disabled ||
		   (ui.scope_active.id != 0 && candidate.scope != ui.scope_active) {continue}
		if candidate.id != previous {ui.focus.release_owners = {}}
		ui.focus.id = candidate.id
		ui.focus.visible = true
		return
	}
}

@(private)
record_activation :: proc(ui: ^Interaction, target: Element_ID, result: ^Interaction_Result, event: ^Input_Event,
	modifiers: SDL.Keymod = {}) {
	if result == nil {return}
	event.target, event.activated = target, true
	append(&ui.activations, Activation{target, modifiers})
	result.activation_index = len(ui.activations)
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

Cursor_Style :: enum { Default, Pointer, Resize_Horizontal, Resize_Vertical, Text, Crosshair, Move, Not_Allowed }

set_cursor :: proc(style: Cursor_Style, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil || !state.in_frame || style < min(Cursor_Style) || style > max(Cursor_Style) {return}
	state.cursor_override = style
}

cursor_image_set :: proc(surface: ^SDL.Surface, hotspot: [2]i32 = {}, ui: ^Context = nil) -> bool {
	state := window_state(ui)
	if state == nil {return false}
	cursor: ^SDL.Cursor
	if surface != nil {
		if hotspot.x < 0 || hotspot.y < 0 || hotspot.x >= surface.w || hotspot.y >= surface.h {return false}
		cursor = SDL.CreateColorCursor(surface, hotspot.x, hotspot.y)
		if cursor == nil {return false}
	}
	previous := state.cursors[.Default]
	state.cursors[.Default] = cursor
	if previous != nil {
		if previous == SDL.GetCursor() {state.cursor_retired = previous}
		else {SDL.DestroyCursor(previous)}
	}
	if !state.in_frame && !state.frame_prepared {cursor_update(state)}
	return true
}

@(private)
cursor_style_get :: proc(state: ^State) -> Cursor_Style {
	if style, overridden := state.cursor_override.?; overridden {return style}
	interaction := &state.interaction
	if interaction.input.pointer.down && !interaction.input.cancel_pending {
		index := target_index_of(interaction, interaction.pointer_gesture.owner)
		if index >= 0 {return interaction.targets[index].cursor}
	}
	if state.presentation_stale || state.layout.restore_scroll {return .Default}
	if index := target_index_of(interaction, interaction.hovered); index >= 0 {
		return interaction.targets[index].cursor
	}
	return .Default
}

@(private)
cursor_update :: proc(state: ^State) {
	defer if state.cursor_retired != nil {
		SDL.DestroyCursor(state.cursor_retired)
		state.cursor_retired = nil
	}
	if state.platform_window == nil || SDL.GetMouseFocus() != state.platform_window {return}
	style := cursor_style_get(state)
	cursor := state.cursors[.Default]
	if cursor == nil {cursor = SDL.GetDefaultCursor()}
	if style != .Default {
		slot := &state.cursors[style]
		if slot^ == nil {
			system: SDL.SystemCursor
			switch style {
			case .Default: system = .DEFAULT
			case .Pointer: system = .POINTER
			case .Resize_Horizontal: system = .EW_RESIZE
			case .Resize_Vertical: system = .NS_RESIZE
			case .Text: system = .TEXT
			case .Crosshair: system = .CROSSHAIR
			case .Move: system = .MOVE
			case .Not_Allowed: system = .NOT_ALLOWED
			}
			slot^ = SDL.CreateSystemCursor(system)
		}
		if slot^ != nil {cursor = slot^}
	}
	if cursor != nil && cursor != SDL.GetCursor() {_ = SDL.SetCursor(cursor)}
}

@(private)
Pointer_Gesture :: struct {
	owner: Element_ID,
	origin, last_position: [2]f32,
	cancelled, activate_on_release: bool,
	click_count: u8,
	last_clicked: Element_ID,
	last_click_count: u8,
}

@(private)
Pointer_Motion :: struct {
	last: Maybe([2]f32),
	delta: [2]f32,
}

@(private)
Interaction_Result :: struct {
	press_count, click_count: u8,
	activation_index: int,
	motion: Pointer_Motion,
}

@(private)
result_enter :: proc(ui: ^Interaction, id: Element_ID) -> ^Interaction_Result {
	_, result, _, error := map_entry(&ui.results, id)
	if error != nil {
		ui.results_failed = true
		return nil
	}
	return result
}

Response :: struct {
	hovered, pressed, held, clicked, focused, captured: bool,
	press_count, click_count: u8,
}

@(private)
response_get :: proc(ui: ^Interaction, id: Element_ID) -> Response {
	if id.id == 0 {return {}}
	result := ui.results[id]
	captured := ui.input.pointer.down && ui.pointer_gesture.owner == id
	return {
		hovered = ui.hovered == id,
		pressed = result.press_count != 0,
		clicked = result.activation_index != 0,
		held = captured && !ui.pointer_gesture.cancelled || keyboard_activation_held(&ui.focus, id),
		focused = ui.focus.visible && ui.focus.id == id,
		captured = captured,
		press_count = result.press_count,
		click_count = result.click_count,
	}
}

activated :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := state_find(ui)
	if state == nil || !state.in_frame {return false}
	element := resolve_element_id(state, id)
	result := &state.interaction.results[Element_ID{element.id}]
	if result == nil || result.activation_index == 0 {return false}
	index := target_index_of(&state.interaction, {element.id})
	return index < 0 || !state.interaction.targets[index].disabled &&
		target_in_scope(&state.interaction, &state.interaction.targets[index])
}

pointer_drag_delta :: proc(id: ID = {}, ui: ^Context = nil) -> [2]f32 {
	state := state_find(ui)
	if state == nil || !state.in_frame {return {}}
	element := resolve_element_id(state, id)
	return state.interaction.results[Element_ID{element.id}].motion.delta
}

@(private)
input_route_pointer_down :: proc(ui: ^Interaction, event: ^Input_Event, target: ^Interaction_Target) {
	if target == nil || !target.keep_focus && (ui.scope_active.id == 0 || !target.pointer_only) {
		ui.focus = {id = event.target}
	}

	gesture := &ui.pointer_gesture
	gesture.owner = event.target
	gesture.origin, gesture.last_position = event.position, event.position
	gesture.cancelled = false
	gesture.activate_on_release = false
	gesture.click_count = 1
	if target == nil {return}
	if gesture.last_clicked == target.id {
		gesture.click_count = u8(clamp(u16(event.click_count), 1, u16(gesture.last_click_count) + 1))
	}
	event.click_count = gesture.click_count
	if result := result_enter(ui, target.id); result != nil {
		result.press_count = max(result.press_count, gesture.click_count)
		result.motion.last = event.position
		if target.keyboard == .Default && gesture.click_count % max(target.click_count, 1) == 0 {
			if target.activate_on == .Press && target.drag_type == 0 {
				record_activation(ui, target.id, result, event, event.modifiers)
			} else {
				gesture.activate_on_release = true
			}
		}
	}
}

@(private)
input_route_drag :: proc(ui: ^Interaction, event: ^Input_Event) {
	gesture := &ui.pointer_gesture
	if gesture.owner.id == 0 { return }
	event.drag_owner = gesture.owner
	event.drag_delta = event.position - gesture.last_position
	gesture.last_position = event.position
	if event.drag_delta != {} || event.kind == .Pointer_Up {
		if result := result_enter(ui, gesture.owner); result != nil {
			result.motion.delta += event.drag_delta
			result.motion.last = event.position
		}
	}
}

@(private)
input_route_pointer_up :: proc(ui: ^Interaction, event: ^Input_Event) {
	event.click_count = 0
	ui.pointer_gesture.last_clicked = {}
	if ui.pointer_gesture.owner.id != 0 {
		if !ui.pointer_gesture.cancelled &&
		   ui.pointer_gesture.owner.id == event.target.id {
			if result := result_enter(ui, ui.pointer_gesture.owner); result != nil {
				result.click_count = max(result.click_count, ui.pointer_gesture.click_count)
				if ui.pointer_gesture.activate_on_release {
					record_activation(ui, ui.pointer_gesture.owner, result, event, event.modifiers)
				}
			}
			event.click_count = ui.pointer_gesture.click_count
			ui.pointer_gesture.last_clicked = ui.pointer_gesture.owner
			ui.pointer_gesture.last_click_count = ui.pointer_gesture.click_count
		}
	}
	ui.pointer_gesture.owner = {}
}

@(private)
pointer_check_slop :: proc(ui: ^Interaction, position: [2]f32) {
	delta := position - ui.pointer_gesture.origin
	if delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		ui.pointer_gesture.cancelled = true
	}
}

@(private)
Drag_State :: struct {
	source, target: Element_ID,
	kind: u64,
	payload, offers: [dynamic]u8,
}

@(private)
drag_cancel :: proc(drag: ^Drag_State) {
	drag.source, drag.target, drag.kind = {}, {}, 0
	clear(&drag.payload)
}

drag_source :: proc(kind: u64, payload: []u8, id: ID = {}, ui: ^Context = nil) -> bool {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed || kind == 0 {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	interaction := &state.interaction
	entry, _ := target_enter(interaction, {element.id})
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

drag_active :: proc(ui: ^Context = nil) -> bool {
	state := state_find(ui)
	if state == nil || state.in_frame || state.close_requested || state.layout.restore_scroll {return false}
	interaction := &state.interaction
	if interaction.input.cancel_pending {return false}
	return interaction.drag.source.id != 0 && interaction.drag.source == interaction.pointer_gesture.owner &&
		interaction.pointer_gesture.cancelled
}

drag_transfer :: proc(source, destination: ^Context, position: [2]f32) -> bool {
	from, to := state_find(source), state_find(destination)
	if from == nil || to == nil || from == to || from.in_frame || to.in_frame || from.frame_prepared || to.frame_prepared ||
	   from.close_requested || to.close_requested || to.layout.restore_scroll || !drag_active(source) ||
	   math.is_nan(position.x) || math.is_nan(position.y) || math.is_inf(position.x) || math.is_inf(position.y) {return false}
	if (!from.headless || !to.headless) && !SDL.IsMainThread() {return false}
	input := &to.interaction.input
	if input.cancel_pending || to.interaction.drag.source.id != 0 {return false}
	drag := &from.interaction.drag
	offset := len(input.text_bytes)
	if offset > max(int) - len(drag.payload) || len(input.events) == max(int) {return false}
	if reserve(&input.events, len(input.events) + 1) != nil {return false}
	if _, err := append(&input.text_bytes, ..drag.payload[:]); err != nil {return false}
	if _, err := append(&input.events, Input_Event{kind = .Drag_Transfer, position = position,
		drop_source = drag.source, drop_source_window = from.window_id, drop_type = drag.kind,
		text_offset = offset, text_length = len(drag.payload)}); err != nil {
		resize(&input.text_bytes, offset)
		return false
	}
	drag_cancel(drag)
	from.interaction.pointer_gesture.owner = {}
	from.interaction.pointer_gesture.cancelled = true
	from.interaction.pointer_gesture.last_clicked = {}
	from.interaction.input.pointer.down = false
	from.interaction.input.touch_active = false
	from.interaction.input.touch_scroll = {}
	from.interaction.input.touch_scrolling = false
	frame_request(source)
	frame_request(destination)
	return true
}

Drop_Result :: struct {
	hovered, dropped: bool,
	source: CLAY.ElementId,
	source_window: SDL.WindowID,
	payload: []u8,
	position: [2]f32,
}

drop_target :: proc(kind: u64, id: ID = {}, ui: ^Context = nil) -> Drop_Result {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed || kind == 0 {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	interaction := &state.interaction
	entry, inserted := target_enter(interaction, {element.id})
	if entry == nil || entry.disabled {return {}}
	if inserted {entry.keep_focus = true}
	entry.drop_type = kind
	entry.hover_only = false
	if !target_in_scope(interaction, entry) {return {}}
	result := Drop_Result{hovered = interaction.drag.target.id == element.id && interaction.drag.kind == kind}
	for &event in interaction.input.events {
		if event.drop_target.id != element.id || event.drop_type != kind || event.consumed {continue}
		event.consumed = true
		return {dropped = true, source = {id = event.drop_source.id}, source_window = event.drop_source_window,
			payload = interaction.input.text_bytes[event.text_offset:][:event.text_length], position = event.position}
	}
	return result
}

External_Drop_Kind :: enum { Begin, Position, File, Text, Complete }

External_Drop :: struct {
	kind: External_Drop_Kind,
	position: [2]f32,
	text: string,
}

external_drop_next :: proc(ui: ^Context = nil) -> (External_Drop, bool) {
	state := frame_submit_state(ui)
	if state == nil {return {}, false}
	input := &state.interaction.input
	for input.external_drop_cursor < len(input.events) {
		event := &input.events[input.external_drop_cursor]
		input.external_drop_cursor += 1
		if event.kind != .External_Drop || event.consumed {continue}
		event.consumed = true
		return {event.drop_kind, event.position, string(input.text_bytes[event.text_offset:][:event.text_length])}, true
	}
	return {}, false
}
