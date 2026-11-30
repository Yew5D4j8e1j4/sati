package sati

import CLAY "../clay"
import "core:fmt"
import SDL "vendor:sdl3"

@(private)
INPUT_EVENT_COUNT_MAX :: 64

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
}

@(private)
Input_Event :: struct {
	kind: Input_Event_Kind,

	position: [2]f32,

	scancode:  SDL.Scancode,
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
	for &event in input.events[:input.event_count] {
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
				data := CLAY.GetScrollContainerData(id)
				if !data.found {continue}
				axes := data.config
				if !(axes.horizontal && data.contentDimensions.width > data.scrollContainerDimensions.width) &&
				   !(axes.vertical && data.contentDimensions.height > data.scrollContainerDimensions.height) {continue}
				// Check the clip chain, not just the pointer-over list.
				clipped := false
				for clip in state.layout.ui_clips[1:scene.clip_count] {
					if clip.id != id.id {continue}
					parent := clip.parent_index
					for parent != 0 && clip_contains_point(scene.clips[parent], event.position) {
						parent = scene.clips[parent].parent_index
					}
					clipped = parent != 0
					break
				}
				if clipped {continue}
				input.touch_scroll = id
				break
			}
		case .Pointer_Move, .Pointer_Up:
			if input.touch_scroll.id != 0 {
				delta := event.position - input.touch_scroll_position
				if input.touch_scrolling || delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
					input.touch_scrolling = true
					data := CLAY.GetScrollContainerData(input.touch_scroll)
					if data.found && data.scrollPosition != nil {
						if !data.config.horizontal {delta.x = 0}
						if !data.config.vertical {delta.y = 0}
						scroll_set(-data.scrollPosition^ - delta, input.touch_scroll, state.owner)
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
	for event in input.events[:input.event_count] {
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
	data := CLAY.GetScrollContainerData(latch.owner)
	limit := wheel_scroll_limit(data, axis)
	if limit > 0 {
		offset := data.scrollPosition^
		offset[axis] = clamp(offset[axis] + delta, -limit, 0)
		data.scrollPosition^ = offset
	}
}

@(private)
wheel_target :: proc(state: ^State, position: [2]f32, axis: int, delta: f32) -> CLAY.ElementId {
	pointer := state.interaction.input.pointer
	CLAY.SetPointerState(position, pointer.down)
	defer CLAY.SetPointerState(pointer.position, pointer.down)
	over := CLAY.GetPointerOverIds()
	layout := &state.layout
	// Keep Clay's ordering and floating capture rules. Walk the clip chain so
	// a child that can't consume this axis doesn't hide its scrolled ancestor.
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		element := over.internalArray[i]
		clip := ui_clip_index(layout, element.id)
		if clip == 0 {clip = ui_clip_index(layout, CLAY.GetElementClipId(element.id))}
		for clip != 0 {
			if !wheel_clip_contains(&layout.hit_scene, clip, position) {
				clip = layout.ui_clips[clip].parent_index
				continue
			}
			candidate := CLAY.ElementId{id = layout.ui_clips[clip].id}
			data := CLAY.GetScrollContainerData(candidate)
			limit := wheel_scroll_limit(data, axis)
			if limit > 0 {
				offset := data.scrollPosition^[axis]
				if clamp(offset + delta, -limit, 0) != offset {return candidate}
			}
			clip = layout.ui_clips[clip].parent_index
		}
	}
	return {}
}

@(private)
wheel_clip_contains :: proc(scene: ^Hit_Scene, clip: u32, position: [2]f32) -> bool {
	if clip >= scene.clip_count {return false}
	// A scroller occupies a rectangle even if its clip only constrains one axis.
	bounds := scene.clips[clip].bounds
	if position.x < bounds.x || position.x >= bounds.x + bounds.width ||
		position.y < bounds.y || position.y >= bounds.y + bounds.height {return false}
	index := clip
	for index != 0 && clip_contains_point(scene.clips[index], position) {
		index = scene.clips[index].parent_index
	}
	return index == 0
}

@(private)
wheel_scroll_limit :: proc(data: CLAY.ScrollContainerData, axis: int) -> f32 {
	if !data.found || data.scrollPosition == nil {return 0}
	if axis == 0 && data.config.horizontal {
		return max(data.contentDimensions.width - data.scrollContainerDimensions.width, 0)
	}
	if axis == 1 && data.config.vertical {
		return max(data.contentDimensions.height - data.scrollContainerDimensions.height, 0)
	}
	return 0
}

@(private)
Input :: struct {
	events:      [INPUT_EVENT_COUNT_MAX]Input_Event,
	event_count: u32,
	quit_requested: bool,
	motion_lost: bool,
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
Input_Warning :: enum { Input_Overflow, Focus_Overflow }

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
		   !navigation_key(event.key.scancode) && !selection_chord(event.key.scancode, event.key.mod) {return}
		input_push(&state.interaction, {
			kind = .Key_Down,
			scancode = event.key.scancode,
			modifiers = event.key.mod,
			repeat = event.key.repeat,
		})

	case .KEY_UP:
		if activation_key(event.key.scancode) != .None {
			input_push(&state.interaction, {kind = .Key_Up, scancode = event.key.scancode})
		}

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
		ui.input.cancel_pending = false
	}
	// A dropped position may have moved a gesture beyond click slop.
	defer ui.input.motion_lost = false
	if ui.input.motion_lost {ui.pointer_gesture.cancelled = true}
	if keyboard_activation_held(&ui.focus, ui.focus.id) && focus_index_of(ui, ui.focus.id) < 0 {
		ui.focus.release_owners = {}
	}

	for event_index in 0 ..< int(ui.input.event_count) {
		event := &ui.input.events[event_index]

		switch event.kind {
		case .Key_Down:
			input_route_key_down(ui, event)

		case .Key_Up:
			if key := activation_key(event.scancode); key != .None {
				owner := ui.focus.release_owners[key]
				ui.focus.release_owners[key] = {}
				if owner.id != 0 && owner == ui.focus.id {
					record_activation(&ui.focus, owner)
				}
			}

		case .Pointer_Down:
			input_route_pointer_down(ui, event)
			if ui.input.motion_lost {ui.pointer_gesture.cancelled = true}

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
				ui.focus.release_owners = {}
				ui.input.pointer.down = false
				ui.pointer_gesture.owner = {}
				ui.pointer_gesture.last_clicked = {}
			}

		case .Wheel: // Routed after Clay updates its scroll containers.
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
	for &event in state.interaction.input.events[:state.interaction.input.event_count] {
		if event.kind == .Key_Down && !event.consumed && event.target.id == element.id &&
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
input_push :: proc(ui: ^Interaction, event: Input_Event) {
	input := &ui.input
	if input.cancel_pending {return}
	if int(input.event_count) == INPUT_EVENT_COUNT_MAX {
		input_overflow_warn(ui)
		if !input_make_room(input, event) {return}
	}
	input.events[input.event_count] = event
	input.event_count += 1
}

@(private)
input_same_motion :: proc(a, b: Input_Event) -> bool {
	return a.kind == .Pointer_Move && b.kind == .Pointer_Move &&
		a.touch == b.touch && a.position == b.position
}

@(private)
input_make_room :: proc(input: ^Input, event: Input_Event) -> bool {
	events := input.events[:input.event_count]
	last := len(events) - 1
	if event.kind == .Pointer_Move {
		input.motion_lost = input.motion_lost || !input_same_motion(events[last], event)
		return false
	}
	terminal := event.kind == .Pointer_Up || event.kind == .Pointer_Cancel || event.kind == .Key_Up ||
		(event.kind == .Window_Focus && !event.focused)
	if !terminal && event.kind != .Wheel {return false}

	for i := last; i >= 0; i -= 1 {
		if events[i].kind != .Pointer_Move {continue}
		duplicate := (i > 0 && input_same_motion(events[i - 1], events[i])) ||
			(i < last && input_same_motion(events[i], events[i + 1]))
		input.motion_lost = input.motion_lost || !duplicate
		copy(events[i:], events[i + 1:])
		input.event_count -= 1
		return true
	}

	if !terminal {return false}
	// A saturated queue with no motion cannot preserve this sequence safely.
	// Drop the batch and cancel captures before processing any more input.
	input.event_count = 0
	input.cancel_pending = true
	return false
}

@(private)
input_overflow_warn :: proc(ui: ^Interaction) {
	if .Input_Overflow in ui.warnings {
		return
	}
	ui.warnings += {.Input_Overflow}
	log_warning(
		"input: event queue full",
		fmt.tprintf("more than %v queued events arrived in one frame",
			INPUT_EVENT_COUNT_MAX),
		"raise INPUT_EVENT_COUNT_MAX if a frame legitimately carries more input",
	)
}

@(private)
DEFAULT_HIT_TARGET_CAPACITY :: 128

// Raise this context's per-frame input target limit. Does not shrink.
// Call between frames; false leaves the existing limit intact.
set_hit_targets :: proc(capacity: int, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	assert(!state.in_frame, "Sati: set hit targets between frames")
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
			clip_index := entry.clip_index
			for clip_index != 0 && clip_contains_point(scene.clips[clip_index], position) {
				clip_index = scene.clips[clip_index].parent_index
			}
			if clip_index == 0 {
				// A disabled control blocks hits behind it without receiving them.
				return entry.disabled ? CLAY.ElementId{} : id
			}
		}
	}
	return {}
}

Control_Config :: struct {
	activate_on:       Activation_Trigger,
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
		cursor = config.cursor.? or_else .Pointer, touch_drag = config.touch_drag, gamepad_arrows = config.gamepad_arrows)
}

@(private)
focus_register :: proc(ui: ^Interaction, id: Element_ID, clip_index: u32,
	activation: Maybe(Activation_Policy) = nil, pointer_only := false, disabled := false, cursor: Cursor_Style = .Default,
	selection_keys := false, touch_drag := false, gamepad_arrows := false,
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
		if cursor != .Default {ui.focus.candidates[i].cursor = cursor}
		return
	}
	if int(ui.focus.candidate_count) == len(ui.focus.candidates) {
		focus_full_warn(ui)
		return
	}
	entry := Hit_Entry{id = id, clip_index = clip_index, pointer_only = pointer_only,
		disabled = disabled, scope = ui.scope_current, cursor = cursor,
		selection_keys = selection_keys, touch_drag = touch_drag, gamepad_arrows = gamepad_arrows}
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
focus_step :: proc(ui: ^Interaction, modifiers: SDL.Keymod) {
	assert(int(ui.focus.candidate_count) <= len(ui.focus.candidates))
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
	assert(target.id != 0 && focus.activation_count < INPUT_EVENT_COUNT_MAX)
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

Cursor_Style :: enum { Default, Pointer, Resize_Horizontal, Resize_Vertical }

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
	for event_index: u32 = 0; event_index < ui.interaction.input.event_count; event_index += 1 {
		event := &ui.interaction.input.events[event_index]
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
	for event in input.events[:input.event_count] {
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
	for event in input.events[:input.event_count] {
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
	assert(event.kind == .Pointer_Down)

	candidate := event.target
	index := focus_index_of(ui, candidate)
	if ui.scope_active.id == 0 || index < 0 || !ui.focus.candidates[index].pointer_only {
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
		if gesture.click_count % max(policy.click_count, 1) == 0 {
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
	assert(ui.pointer_gesture.pressed_count < INPUT_EVENT_COUNT_MAX)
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
	assert(event.kind == .Pointer_Up)
	pointer_check_slop(ui, event.position)
	ui.pointer_gesture.last_clicked = {}
	if ui.pointer_gesture.owner.id != 0 {
		if !ui.pointer_gesture.cancelled &&
		   ui.pointer_gesture.owner.id == event.target.id {
			assert(ui.pointer_gesture.clicked_count < INPUT_EVENT_COUNT_MAX)
			ui.pointer_gesture.clicked[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.owner
			ui.pointer_gesture.click_counts[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.click_count
			ui.pointer_gesture.clicked_count += 1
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
