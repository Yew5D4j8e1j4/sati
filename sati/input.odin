package sati

import CLAY "../clay"
import "core:fmt"
import "core:mem"
import "core:math"
import "core:strings"
import SDL "vendor:sdl3"

@(private)
INPUT_EVENT_COUNT_MAX :: 1024

@(private)
INPUT_TEXT_BYTES_MAX :: 1024 * 1024

@(private)
Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Pointer_Cancel,
	Key_Down,
	Key_Up,
	Wheel,

	Window_Focus,
	Text_Commit,
	Text_Composition,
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
	consumed: bool,
	focus_before, focus_after: Element_ID,
	text_offset, text_length: int,
	composition_start, composition_length: i32,
	editing, composing, cancel_composition: bool,

	wheel_delta: [2]f32,
	wheel_ns: u64,
	wheel_mouse: SDL.MouseID,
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
			 SDL.GetKeyboardFocus() != state.platform_window) {return}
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

// Keep the scroll container under the initial touch captured for the gesture.
// A draggable control (such as a slider) takes priority over a swipe.
@(private)
touch_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	for &event in input.events {
		if event.kind == .Window_Focus && !event.focused {input.touch_scroll = {}}
		if !event.touch {continue}
		#partial switch event.kind {
		case .Pointer_Down:
			input.touch_scroll = {}
			input.touch_scrolling = false
			input.touch_scroll_position = event.position
			index := focus_index_of(&state.interaction, event.target)
			if index >= 0 && state.interaction.focus.candidates[index].touch_drag {continue}
			CLAY.SetPointerState(event.position, input.pointer.down)
			over := CLAY.GetPointerOverIds()
			scene := &state.layout.hit_scene
			for i := int(over.length) - 1; i >= 0; i -= 1 {
				id := over.internalArray[i]
				_, limit := scroll_geometry(id)
				if limit.x == 0 && limit.y == 0 {continue}
				clip := ui_clip_index(&state.layout, id.id)
				if !scroll_viewport_contains(scene.clips[:scene.clip_count], clip, event.position) {continue}
				input.touch_scroll = id
				break
			}
		case .Pointer_Move, .Pointer_Up:
			if input.touch_scroll.id != 0 {
				delta := event.position - input.touch_scroll_position
				if input.touch_scrolling || delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
					input.touch_scrolling = true
					offset, limit := scroll_geometry(input.touch_scroll)
					if offset != nil {
						offset^ = {clamp(offset.x + delta.x, -limit.x, 0), clamp(offset.y + delta.y, -limit.y, 0)}
					}
					input.touch_scroll_position = event.position
				}
			}
			if event.kind == .Pointer_Up {input.touch_scroll = {}}
		case .Pointer_Cancel:
			input.touch_scroll = {}
		}
	}
}

// SDL sends deltas, including trackpad momentum, without gesture boundaries.
@(private)
WHEEL_IDLE_NS :: 180_000_000
@(private)
WHEEL_UNITS_PER_TICK :: 10 // Same scale as Clay's wheel handler.

@(private)
Wheel_Axis :: struct {
	owner: CLAY.ElementId,
	mouse: SDL.MouseID,
	last_ns: u64,
}

@(private)
wheel_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	for event in input.events {
		#partial switch event.kind {
		case .Wheel:
			for ticks, axis in event.wheel_delta {
				if ticks != 0 {wheel_scroll_axis(state, event, axis, wheel_delta_units(ticks, axis))}
			}
		case .Window_Focus:
			if !event.focused {input.wheel_axes = {}}
		case:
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
wheel_scroll_axis :: proc(state: ^State, event: Input_Event, axis: int, delta: f32) {
	latch := &state.interaction.input.wheel_axes[axis]
	ongoing := latch.owner.id != 0 && latch.mouse == event.wheel_mouse &&
		event.wheel_ns >= latch.last_ns && event.wheel_ns - latch.last_ns < WHEEL_IDLE_NS
	if !ongoing {
		latch.owner = wheel_target(state, event.position, axis, delta)
		latch.mouse = event.wheel_mouse
	}
	latch.last_ns = event.wheel_ns
	// If an owner disappears or shrinks while scrolling, don't redirect the
	// rest of that gesture to whatever is now underneath the pointer.
	if ui_clip_index(&state.layout, latch.owner.id) == 0 {return}
	offset, limit := scroll_geometry(latch.owner)
	if offset != nil && limit[axis] > 0 {
		offset[axis] = clamp(offset[axis] + delta, -limit[axis], 0)
	}
}

@(private)
wheel_target :: proc(state: ^State, position: [2]f32, axis: int, delta: f32) -> CLAY.ElementId {
	pointer := state.interaction.input.pointer
	CLAY.SetPointerState(position, pointer.down)
	defer CLAY.SetPointerState(pointer.position, pointer.down)
	over := CLAY.GetPointerOverIds()
	layout := &state.layout
	clips := layout.hit_scene.clips[:layout.hit_scene.clip_count]
	// Keep Clay's ordering and floating capture rules. Walk the clip chain so
	// a child that can't consume this axis doesn't hide its scrolled ancestor.
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		element := over.internalArray[i]
		clip := element_clip_index(layout, element.id)
		for clip != 0 {
			if !scroll_viewport_contains(clips, clip, position) {
				clip = layout.ui_clips[clip].parent_index
				continue
			}
			candidate := CLAY.ElementId{id = layout.ui_clips[clip].id}
			offset, limit := scroll_geometry(candidate)
			if offset != nil && limit[axis] > 0 &&
			   clamp(offset[axis] + delta, -limit[axis], 0) != offset[axis] {return candidate}
			clip = layout.ui_clips[clip].parent_index
		}
	}
	return {}
}

@(private)
Input :: struct {
	events:      [dynamic]Input_Event,
	text_bytes: [dynamic]u8,
	text_owner: Element_ID,
	text_session_ns: u64,
	text_handoff, text_composing, text_awaiting_commit: bool,
	text_area_owner: Element_ID,
	text_area_view: CLAY.ElementId,
	text_area_caret_x: f32,
	text_area_last: SDL.Rect,
	text_area_last_cursor: i32,
	text_area_known: bool,
	window_focused: bool,
	quit_requested: bool,
	cancel_pending: bool,
	pointer:     Pointer_State,
	wheel_axes: [2]Wheel_Axis,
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
	pointer_gesture: Pointer_Gesture,
	warnings: bit_set[Input_Warning],
	scope_current, scope_active: Element_ID,
}

@(private)
Input_Warning :: enum { Focus_Overflow }

feed_event :: proc(event: ^SDL.Event, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil || state.in_frame || event == nil {
		log_error("Sati: cannot feed event", "missing event or context, or a frame is open", "feed events between frames")
		return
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
		if window_id != SDL.GetWindowID(state.platform_window) {
			return
		}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.interaction.input.quit_requested = true

	case .KEY_DOWN:
		if event.key.scancode != .TAB && activation_key(event.key.scancode) == .None &&
		   !navigation_key(event.key.scancode) && !selection_chord(event.key.scancode, event.key.mod) &&
		   !editing_key(event.key.scancode, event.key.key, event.key.mod) &&
		   state.interaction.input.text_owner.id == 0 {return}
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
		if event.button.button != SDL.BUTTON_LEFT {
			return
		}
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
			timestamp := event.wheel.timestamp != 0 ? event.wheel.timestamp : SDL.GetTicksNS()
			input_push(&state.interaction, {
				kind = .Wheel, wheel_delta = delta, wheel_ns = timestamp, wheel_mouse = event.wheel.which,
				position = {event.wheel.mouse_x, event.wheel.mouse_y},
			})
		}

	case .FINGER_DOWN, .FINGER_UP, .FINGER_MOTION, .FINGER_CANCELED:
		touch_event(state, event)

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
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
input_route :: proc(ui: ^Interaction) {

	ui.pointer_gesture.pressed_count = 0
	ui.pointer_gesture.clicked_count = 0
	ui.focus.activation_count = 0
	if ui.input.cancel_pending {
		ui.focus.release_owners = {}
		ui.pointer_gesture = {}
		ui.input.pointer.down = false
		ui.input.touch_active = false
		ui.input.touch_scroll = {}
		ui.input.touch_scrolling = false
		ui.input.wheel_axes = {}
		ui.input.text_handoff = true
		ui.input.cancel_pending = false
	}
	if keyboard_activation_held(&ui.focus, ui.focus.id) && focus_index_of(ui, ui.focus.id) < 0 {
		ui.focus.release_owners = {}
	}

	ime_commit := false
	for event_index in 0 ..< len(ui.input.events) {
		event := &ui.input.events[event_index]
		event.focus_before = ui.focus.id

		switch event.kind {
		case .Key_Down:
			input := &ui.input
			if !event.gamepad && input_keyboard_get(ui, ui.focus.id) != .Default && event.scancode != .TAB {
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
					input_route_key_down(ui, event)
				}
			} else {
				input_route_key_down(ui, event)
			}

		case .Key_Up:
			if key := activation_key(event.scancode); key != .None {
				owner := ui.focus.release_owners[key]
				ui.focus.release_owners[key] = {}
				if owner.id != 0 && owner == ui.focus.id {
					record_activation(&ui.focus, owner)
				}
			}

		case .Pointer_Down:
			if ui.input.text_composing || ui.input.text_awaiting_commit {
				ui.input.text_handoff = true
			}
			input_route_pointer_down(ui, event)

		case .Pointer_Up:
			input_route_drag(ui, event)
			input_route_pointer_up(ui, event)

		case .Pointer_Cancel:
			ui.pointer_gesture.owner = {}
			ui.pointer_gesture.cancelled = true
			ui.pointer_gesture.last_clicked = {}

		case .Pointer_Move:
			input_route_drag(ui, event)
			pointer_check_slop(ui, event.position)

		case .Window_Focus:
			if !event.focused {
				ui.input.text_handoff = true
				ui.focus.release_owners = {}
				ui.input.pointer.down = false
				ui.pointer_gesture.owner = {}
				ui.pointer_gesture.last_clicked = {}
			}

		case .Wheel: // Routed after Clay updates its scroll containers.
		case .Text_Commit, .Text_Composition:
			if !ui.input.text_handoff && ui.focus.id == ui.input.text_owner &&
			   input_keyboard_get(ui, ui.focus.id) == .Editable {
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
		event.focus_after = ui.focus.id
		if event.focus_after != event.focus_before {ui.input.text_handoff = true}
		if ui.input.text_handoff {
			ui.input.text_composing, ui.input.text_awaiting_commit = false, false
		}
	}
}

@(private)
input_route_key_down :: proc(ui: ^Interaction, event: ^Input_Event) {
	if event.scancode == .TAB {
		if !event.repeat && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {focus_step(ui, event.modifiers)}
		return
	}
	if event.scancode == .ESCAPE && ui.scope_active.id != 0 && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		event.target = ui.scope_active
		return
	}
	if input_keyboard_get(ui, ui.focus.id) != .Default {
		if !event.gamepad && editing_key(event.scancode, event.keycode, event.modifiers) {
			event.target = ui.focus.id
			event.editing = true
			return
		}
		if activation_key(event.scancode) != .None {return}
	}
	focus := &ui.focus
	index := focus_index_of(ui, focus.id)
	if event.gamepad && (index < 0 || focus.candidates[index].pointer_only ||
		focus.candidates[index].disabled || !focus.candidates[index].gamepad_arrows ||
		ui.scope_active.id != 0 && focus.candidates[index].scope != ui.scope_active) &&
		(event.scancode == .UP || event.scancode == .DOWN || event.scancode == .LEFT || event.scancode == .RIGHT) {
		mods := event.scancode == .UP || event.scancode == .LEFT ? SDL.KMOD_SHIFT : SDL.KMOD_NONE
		focus_step(ui, mods)
		return
	}
	if index < 0 || focus.candidates[index].pointer_only || focus.candidates[index].disabled {return}
	if ui.scope_active.id != 0 && focus.candidates[index].scope != ui.scope_active {return}
	if event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {
		if focus.candidates[index].selection_keys && selection_chord(event.scancode, event.modifiers) {
			event.target = focus.id
			focus.visible = true
		}
		return
	}
	event.target = focus.id
	focus.visible = true
	key := activation_key(event.scancode)
	if key == .None || event.repeat {return}
	trigger := focus.candidates[index].activation.trigger
	if trigger == .Release || (trigger == .Default && key == .Space) {
		focus.release_owners[key] = focus.id
	} else {
		record_activation(focus, focus.id)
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
	state := get_state(ui)
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	index := focus_index_of(&state.interaction, {element.id})
	if index >= 0 && state.interaction.focus.candidates[index].disabled {return false}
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
	state := get_state(ui)
	element := resolve_element_id(state, id)
	index := focus_index_of(&state.interaction, {element.id})
	if index < 0 || state.interaction.focus.candidates[index].disabled ||
	   state.interaction.focus.candidates[index].pointer_only {return}
	state.interaction.focus.id = {element.id}
	state.interaction.focus.visible = visible
	state.interaction.focus.release_owners = {}
}

pointer_position :: proc(ui: ^Context = nil) -> [2]f32 {
	return get_state(ui).interaction.input.pointer.position
}

Focus_Scope :: struct {
	previous, id: Element_ID,
}

// Modal focus groups are generic: popup widgets only compose this API.
focus_scope_begin :: proc(id: ID, ui: ^Context = nil) -> Focus_Scope {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	scope := Focus_Scope{previous = state.interaction.scope_current, id = {element.id}}
	state.interaction.scope_current = scope.id
	state.interaction.scope_active = scope.id
	return scope
}

focus_scope_end :: proc(scope: Focus_Scope, ui: ^Context = nil) {
	state := get_state(ui)
	focus := &state.interaction.focus
	index := focus_index_of(&state.interaction, focus.id)
	if state.interaction.scope_active == scope.id &&
	   (index < 0 || focus.candidates[index].scope != scope.id ||
	    focus.candidates[index].pointer_only || focus.candidates[index].disabled) {
		for candidate in focus.candidates[:focus.candidate_count] {
			if candidate.scope == scope.id && !candidate.disabled && !candidate.pointer_only {
				focus_set(CLAY.ElementId{id = candidate.id.id}, ui = ui)
				break
			}
		}
	}
	state.interaction.scope_current = scope.previous
}

focus_get :: proc(ui: ^Context = nil) -> ID {
	return CLAY.ElementId{id = get_state(ui).interaction.focus.id.id}
}

Activation_Trigger :: enum u8 {
	Default, // Enter on press; mouse and Space on release
	Press,
	Release,
}

@(private)
Activation_Policy :: struct {
	trigger: Activation_Trigger,
	click_count: u8,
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
	if len(input.events) >= INPUT_EVENT_COUNT_MAX {
		input_cancel_batch(input)
		return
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
	if len(value) > INPUT_TEXT_BYTES_MAX - offset {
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

@(private)
Keyboard_Policy :: enum { Default, Read_Only, Editable }

@(private)
input_keyboard_get :: proc(ui: ^Interaction, id: Element_ID) -> Keyboard_Policy {
	index := focus_index_of(ui, id)
	if index < 0 {return .Default}
	entry := ui.focus.candidates[index]
	if entry.disabled || entry.pointer_only || ui.scope_active.id != 0 && entry.scope != ui.scope_active {return .Default}
	return entry.keyboard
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
	if accepted && SDL.GetKeyboardFocus() == window && input_keyboard_get(ui, ui.focus.id) == .Editable {
		desired = ui.focus.id
	}
	if input.text_owner != desired || input.text_handoff {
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
		if SDL.StartTextInput(window) {input.text_owner = desired}
		else {log_error("SDL: could not start text input", sdl_error(), "")}
	}
}

@(private)
input_clipboard_write :: proc(state: ^State, value: string) -> bool {
	if state.headless || len(value) >= INPUT_TEXT_BYTES_MAX {return false}
	terminated, err := strings.clone_to_cstring(value, mem.arena_allocator(&state.scratch))
	if err != nil {return false}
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
DEFAULT_HIT_TARGET_CAPACITY :: 128

// Raise this context's per-frame input target limit. Does not shrink.
// Call between frames; false leaves the existing limit intact.
set_hit_targets :: proc(capacity: int, ui: ^Context = nil) -> bool {
	state := state_find(ui)
	if state == nil || state.in_frame {
		log_error("Sati: cannot set hit targets", "the context is unavailable or a frame is open", "call between frames on a live context")
		return false
	}
	if capacity < 0 || u64(capacity) > u64(max(u32)) ||
		capacity > max(int) / (2 * size_of(Hit_Entry)) {return false}
	focus, scene := &state.interaction.focus, &state.layout.hit_scene
	if capacity <= len(focus.candidates) {return true}
	storage, error := make([]Hit_Entry, capacity * 2, state.allocator)
	if error != nil {return false}
	fresh, completed := storage[:capacity], storage[capacity:]
	copy(fresh, focus.candidates[:focus.candidate_count])
	copy(completed, scene.entries[:scene.entry_count])
	delete(state.hit_storage, state.allocator)
	state.hit_storage = storage
	focus.candidates, scene.entries = fresh, completed
	state.interaction.warnings -= {.Focus_Overflow}
	return true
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

@(private)
Hit_Entry :: struct {
	id: Element_ID,
	clip_index: u32,
	activation: Activation_Policy,
	pointer_only: bool,
	disabled: bool,
	selection_keys, touch_drag, gamepad_arrows: bool,
	keep_focus: bool,
	keyboard: Keyboard_Policy,
	cursor: Cursor_Style,
	scope: Element_ID,
}

@(private)
Hit_Scene :: struct {
	entries: []Hit_Entry,
	entry_count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}

@(private)
Focus :: struct {
	id:      Element_ID,
	hovered: Element_ID,
	visible: bool,
	release_owners: [Activation_Key]Element_ID,
	activated: [INPUT_EVENT_COUNT_MAX]Element_ID,
	activation_modifiers: [INPUT_EVENT_COUNT_MAX]SDL.Keymod,
	activation_count: u32,

	candidates:      []Hit_Entry,
	candidate_count: u32,
	overflowed: bool,
}

focus_candidate_under_pointer :: proc(ui: ^State, position: CLAY.Vector2) -> CLAY.ElementId {
	// Only the Clay integration knows its floating/capture and pointer-over semantics.
	// Interaction receives the resulting ID, not this query or the layout tables.
	CLAY.SetPointerState(position, ui.interaction.input.pointer.down)
	defer CLAY.SetPointerState(ui.interaction.input.pointer.position, ui.interaction.input.pointer.down)
	over := CLAY.GetPointerOverIds()
	scene := &ui.layout.hit_scene
	for pointer_over_index := int(over.length) - 1; pointer_over_index >= 0; pointer_over_index -= 1 {
		id := over.internalArray[pointer_over_index]
		for entry_index: u32 = 0; entry_index < scene.entry_count; entry_index += 1 {
			entry := &scene.entries[entry_index]
			if entry.id.id != id.id { continue }
			if clip_chain_contains(scene.clips[:scene.clip_count], entry.clip_index, position) {
				// A disabled control blocks hits behind it without receiving them.
				return entry.disabled ? CLAY.ElementId{} : id
			}
		}
	}
	return {}
}

Control_Config :: struct {
	activate_on:       Activation_Trigger,
	keep_focus: bool,
	keyboard: Keyboard_Policy,
	click_count:       u8, // Mouse clicks per activation; 0 defaults to 1. Keyboard is unchanged.
	disabled:          bool,
	pointer_only:      bool, // Composite widgets use one keyboard stop for their children.
	cursor:            Maybe(Cursor_Style), // Omitted uses the pointer cursor.
	touch_drag:        bool, // Capture touch drags instead of panning a surrounding scrollpane.
	gamepad_arrows:    bool, // Send D-pad arrows to this control instead of moving focus.
}

@(private)
control_register :: proc(state: ^State, element: CLAY.ElementId, config: Control_Config) {
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index,
		Activation_Policy{trigger = config.activate_on, click_count = config.click_count},
		pointer_only = config.pointer_only, disabled = config.disabled,
		cursor = config.cursor.? or_else .Pointer, touch_drag = config.touch_drag, gamepad_arrows = config.gamepad_arrows, keyboard = config.keyboard, keep_focus = config.keep_focus)
}

@(private)
focus_register :: proc(ui: ^Interaction, id: Element_ID, clip_index: u32,
	activation: Maybe(Activation_Policy) = nil, pointer_only := false, disabled := false, cursor: Cursor_Style = .Default,
	selection_keys := false, touch_drag := false, gamepad_arrows := false, keyboard := Keyboard_Policy.Default, keep_focus := false,
) {
	if id.id == 0 {return}
	if disabled {
		if ui.focus.id == id {
			ui.focus.release_owners = {}
			ui.focus.visible = false
		}
		if ui.pointer_gesture.owner == id {
			ui.pointer_gesture.cancelled = true
			ui.pointer_gesture.owner = {}
		}
	}

	if i := focus_index_of(ui, id); i >= 0 {
		ui.focus.candidates[i].clip_index = clip_index
		// Explicit keyboard registration wins if the same element is registered twice.
		ui.focus.candidates[i].pointer_only = ui.focus.candidates[i].pointer_only && pointer_only
		ui.focus.candidates[i].disabled = ui.focus.candidates[i].disabled || disabled
		ui.focus.candidates[i].selection_keys = ui.focus.candidates[i].selection_keys || selection_keys
		ui.focus.candidates[i].touch_drag = ui.focus.candidates[i].touch_drag || touch_drag
		ui.focus.candidates[i].gamepad_arrows = ui.focus.candidates[i].gamepad_arrows || gamepad_arrows
		if policy, ok := activation.?; ok {ui.focus.candidates[i].activation = policy}
		if keyboard != .Default {ui.focus.candidates[i].keyboard = keyboard}
		ui.focus.candidates[i].keep_focus = ui.focus.candidates[i].keep_focus || keep_focus
		if cursor != .Default {ui.focus.candidates[i].cursor = cursor}
		return
	}
	if int(ui.focus.candidate_count) >= len(ui.focus.candidates) {
		ui.focus.overflowed = true
		focus_full_warn(ui)
		return
	}
	entry := Hit_Entry{id = id, clip_index = clip_index, pointer_only = pointer_only,
		disabled = disabled, scope = ui.scope_current, cursor = cursor,
		selection_keys = selection_keys, touch_drag = touch_drag, gamepad_arrows = gamepad_arrows, keyboard = keyboard, keep_focus = keep_focus}
	if policy, ok := activation.?; ok {entry.activation = policy}
	ui.focus.candidates[ui.focus.candidate_count] = entry
	ui.focus.candidate_count += 1
}

@(private)
focus_index_of :: proc(ui: ^Interaction, id: Element_ID) -> int {
	for candidate_index in 0 ..< int(ui.focus.candidate_count) {
		if ui.focus.candidates[candidate_index].id == id {
			return candidate_index
		}
	}
	return -1
}

@(private)
hit_target_present :: proc(entries: []Hit_Entry, target: Element_ID) -> bool {
	for entry in entries {
		if entry.id == target {return true}
	}
	return false
}

@(private)
input_targets_reconcile :: proc(interaction: ^Interaction, entries: []Hit_Entry) {
	focus := &interaction.focus
	if focus.id.id != 0 && !hit_target_present(entries, focus.id) {
		focus.id = {}
		focus.visible = false
		focus.release_owners = {}
	}
	gesture := &interaction.pointer_gesture
	if gesture.owner.id != 0 && !hit_target_present(entries, gesture.owner) {
		gesture.owner = {}
		gesture.cancelled = true
	}
}

@(private)
focus_step :: proc(ui: ^Interaction, modifiers: SDL.Keymod) {
	if ui.focus.candidate_count == 0 {
		return
	}
	candidate_count := int(ui.focus.candidate_count)
	step := 1
	if (modifiers & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {
		step = -1
	}
	previous := ui.focus.id
	index := focus_index_of(ui, previous)
	if index < 0 && step < 0 {index = 0}
	for _ in 0 ..< candidate_count {
		index = (index + step + candidate_count) % candidate_count
		candidate := &ui.focus.candidates[index]
		if candidate.pointer_only || candidate.disabled ||
		   (ui.scope_active.id != 0 && candidate.scope != ui.scope_active) {continue}
		if candidate.id != previous {ui.focus.release_owners = {}}
		ui.focus.id = candidate.id
		ui.focus.visible = true
		return
	}
}

@(private)
record_activation :: proc(focus: ^Focus, target: Element_ID, modifiers: SDL.Keymod = {}) {
	if target.id == 0 || focus.activation_count >= INPUT_EVENT_COUNT_MAX {return}
	focus.activated[focus.activation_count] = target
	focus.activation_modifiers[focus.activation_count] = modifiers
	focus.activation_count += 1
}

@(private)
activation_modifiers :: proc(id: CLAY.ElementId, ui: ^Context) -> SDL.Keymod {
	focus := &get_state(ui).interaction.focus
	for i := int(focus.activation_count) - 1; i >= 0; i -= 1 {
		if focus.activated[i].id == id.id {return focus.activation_modifiers[i]}
	}
	return {}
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
focus_full_warn :: proc(ui: ^Interaction) {
	if .Focus_Overflow in ui.warnings {
		return
	}
	ui.warnings += {.Focus_Overflow}
	log_warning(
		"input: focus list full",
		fmt.tprintf("more than %v elements asked to be focusable in one frame",
			len(ui.focus.candidates)),
		"call set_hit_targets between frames to raise the context's limit",
	)
}

@(private)
CLICK_SLOP_UNITS :: f32(6)

@(private)
Pointer_State :: struct {
	position: [2]f32,
	down:     bool,
}

Cursor_Style :: enum { Default, Pointer, Resize_Horizontal, Resize_Vertical, Text }

@(private)
cursor_style_get :: proc(state: ^State) -> Cursor_Style {
	interaction := &state.interaction
	target := interaction.pointer_gesture.owner
	if target.id == 0 {
		target = {focus_candidate_under_pointer(state, interaction.input.pointer.position).id}
	}
	if index := focus_index_of(interaction, target); index >= 0 && !interaction.focus.candidates[index].disabled {
		return interaction.focus.candidates[index].cursor
	}
	return .Default
}

@(private)
cursor_update :: proc(state: ^State) {
	if SDL.GetMouseFocus() != state.platform_window {return}
	style := cursor_style_get(state)
	cursor := SDL.GetDefaultCursor()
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
			}
			slot^ = SDL.CreateSystemCursor(system)
		}
		if slot^ != nil {cursor = slot^}
	}
	if cursor != nil && cursor != SDL.GetCursor() {_ = SDL.SetCursor(cursor)}
}

@(private)
Pointer_Gesture :: struct {
	owner:         Element_ID,
	pressed:       [INPUT_EVENT_COUNT_MAX]Element_ID,
	clicked:       [INPUT_EVENT_COUNT_MAX]Element_ID,
	pressed_count: u32,
	clicked_count: u32,
	origin:        [2]f32,
	last_position: [2]f32,
	cancelled:     bool,
	activate_on_release: bool,
	click_count:   u8,
	click_counts:  [INPUT_EVENT_COUNT_MAX]u8,
	press_counts:  [INPUT_EVENT_COUNT_MAX]u8,
	last_clicked:  Element_ID,
	last_click_count: u8,
}

ui_resolve_pointer_targets :: proc(ui: ^State) {
	for &event in ui.interaction.input.events {
		if event.kind == .Pointer_Down || event.kind == .Pointer_Up {
			event.target = {focus_candidate_under_pointer(ui, event.position).id}
		}
	}
	CLAY.SetPointerState(ui.interaction.input.pointer.position, ui.interaction.input.pointer.down)
}

Interaction_State :: struct {
	hovered, pressed, clicked, held, focused: bool,
	drag_delta: [2]f32,
}

// One snapshot of the current element, or an explicitly named element.
interaction :: proc(id: ID = {}, click_count: u8 = 1, ui: ^Context = nil) -> Interaction_State {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	return {
		hovered = pointer_hovered(element, ui),
		pressed = pointer_pressed(element, click_count, ui),
		clicked = pointer_clicked(element, click_count, ui),
		held = pointer_held(element, ui),
		focused = keyboard_focused(element, ui),
		drag_delta = pointer_drag_delta(element, ui),
	}
}

// With no ID, element queries read the currently open element.
pointer_pressed :: proc(id: ID = {}, click_count: u8 = 1, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	return element.id != 0 && interaction_pressed(&state.interaction, {element.id}, click_count)
}

pointer_clicked :: proc(id: ID = {}, click_count: u8 = 1, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	return element.id != 0 && interaction_clicked(&state.interaction, {element.id}, click_count)
}

// True for a pointer or keyboard activation this frame. With no ID,
// targets the currently open element, including a button with custom content.
activated :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	if index := focus_index_of(&state.interaction, {element.id}); index >= 0 &&
	   state.interaction.focus.candidates[index].disabled {return false}
	focus := &state.interaction.focus
	for target in focus.activated[:focus.activation_count] {
		if target.id == element.id {return true}
	}
	return false
}

pointer_held :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	return element.id != 0 && interaction_held(&state.interaction, {element.id})
}

// Drag capture survives moving outside the click slop or the element's bounds.
// Unlike pointer_held, this is not a pending-click query.
pointer_captured :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	return element.id != 0 && state.interaction.input.pointer.down &&
		state.interaction.pointer_gesture.owner.id == element.id
}

@(private)
control_pointer_positions :: proc(state: ^State, element: CLAY.ElementId) -> (press, last: Maybe([2]f32)) {
	input := &state.interaction.input
	for event in input.events {
		if event.consumed {continue}
		if event.kind == .Pointer_Down && event.target.id == element.id {
			press, last = event.position, event.position
		} else if event.drag_owner.id == element.id && event.drag_delta != ([2]f32{}) {
			last = event.position
		}
	}
	return
}

// Motion in layout units this frame, attributed to the element where the press began.
pointer_drag_delta :: proc(id: ID = {}, ui: ^Context = nil) -> [2]f32 {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	input := &state.interaction.input
	delta: [2]f32
	for event in input.events {
		if event.drag_owner.id == element.id { delta += event.drag_delta }
	}
	return delta
}

pointer_hovered :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	return element.id != 0 && state.interaction.focus.hovered.id == element.id
}

keyboard_focused :: proc(id: ID = {}, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	focus := &state.interaction.focus
	if element.id == 0 || !focus.visible || focus.id.id != element.id {return false}
	index := focus_index_of(&state.interaction, {element.id})
	return index < 0 || !focus.candidates[index].disabled
}

@(private)
input_route_pointer_down :: proc(ui: ^Interaction, event: ^Input_Event) {
	if event.kind != .Pointer_Down {return}

	candidate := event.target
	index := focus_index_of(ui, candidate)
	keep_focus := index >= 0 && ui.focus.candidates[index].keep_focus
	if !keep_focus && (ui.scope_active.id == 0 || index < 0 || !ui.focus.candidates[index].pointer_only) {
		ui.focus.id = candidate
		ui.focus.release_owners = {}
		ui.focus.visible = false
	}

	gesture := &ui.pointer_gesture
	gesture.owner = candidate
	gesture.activate_on_release = false
	gesture.click_count = 1
	if candidate.id != 0 {
		// SDL supplies the time/distance grouping. Only completed clicks on
		// this same element can advance its count.
		if gesture.last_clicked == candidate {
			gesture.click_count = u8(clamp(u16(event.click_count), 1, u16(gesture.last_click_count) + 1))
		}
		policy: Activation_Policy
		if index >= 0 {
			policy = ui.focus.candidates[index].activation
		}
		event.click_count = gesture.click_count
		if (index < 0 || ui.focus.candidates[index].keyboard == .Default) && gesture.click_count % max(policy.click_count, 1) == 0 {
			if policy.trigger == .Press {
				record_activation(&ui.focus, candidate, event.modifiers)
			} else {
				gesture.activate_on_release = true
			}
		}
	}
	ui.pointer_gesture.origin = event.position
	ui.pointer_gesture.last_position = event.position
	ui.pointer_gesture.cancelled = false
	if ui.pointer_gesture.pressed_count >= INPUT_EVENT_COUNT_MAX {return}
	ui.pointer_gesture.pressed[ui.pointer_gesture.pressed_count] = candidate
	ui.pointer_gesture.press_counts[ui.pointer_gesture.pressed_count] = ui.pointer_gesture.click_count
	ui.pointer_gesture.pressed_count += 1
}

@(private)
input_route_drag :: proc(ui: ^Interaction, event: ^Input_Event) {
	gesture := &ui.pointer_gesture
	if gesture.owner.id == 0 { return }
	event.drag_owner = gesture.owner
	event.drag_delta = event.position - gesture.last_position
	gesture.last_position = event.position
}

@(private)
input_route_pointer_up :: proc(ui: ^Interaction, event: ^Input_Event) {
	if event.kind != .Pointer_Up {return}
	pointer_check_slop(ui, event.position)
	event.click_count = 0
	ui.pointer_gesture.last_clicked = {}
	if ui.pointer_gesture.owner.id != 0 {
		if !ui.pointer_gesture.cancelled &&
		   ui.pointer_gesture.owner.id == event.target.id && ui.pointer_gesture.clicked_count < INPUT_EVENT_COUNT_MAX {
			ui.pointer_gesture.clicked[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.owner
			ui.pointer_gesture.click_counts[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.click_count
			ui.pointer_gesture.clicked_count += 1
			event.click_count = ui.pointer_gesture.click_count
			ui.pointer_gesture.last_clicked = ui.pointer_gesture.owner
			ui.pointer_gesture.last_click_count = ui.pointer_gesture.click_count
			if ui.pointer_gesture.activate_on_release {record_activation(&ui.focus, ui.pointer_gesture.owner, event.modifiers)}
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
interaction_pressed :: proc(ui: ^Interaction, id: Element_ID, click_count: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(click_count > 0)
	for press_index in 0 ..< ui.pointer_gesture.pressed_count {
		if ui.pointer_gesture.pressed[press_index].id == id.id &&
		   ui.pointer_gesture.press_counts[press_index] >= click_count {
			return true
		}
	}
	return false
}

@(private)
interaction_clicked :: proc(ui: ^Interaction, id: Element_ID, click_count: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(click_count > 0)
	for click_index in 0 ..< ui.pointer_gesture.clicked_count {
		if ui.pointer_gesture.clicked[click_index].id == id.id &&
		   ui.pointer_gesture.click_counts[click_index] >= click_count {
			return true
		}
	}
	return false
}

@(private)
interaction_held :: proc(ui: ^Interaction, id: Element_ID) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	return ui.input.pointer.down && !ui.pointer_gesture.cancelled && ui.pointer_gesture.owner.id == id.id
}
