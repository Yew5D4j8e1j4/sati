#+private
#+feature using-stmt
package sati

import "core:fmt"
import SDL "vendor:sdl3"

MAX_INPUT_EVENTS :: 64

CLICK_SLOP_UNITS :: f32(6)


MAX_FOCUSABLES :: 128

TAB_SHORTCUT_MODS :: SDL.KMOD_CTRL | SDL.KMOD_ALT | SDL.KMOD_GUI

Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Pointer_Wheel,
	Key_Down,
	Key_Up,

	Window_Focus,
	Quit,
}

Input_Event :: struct {
	kind: Input_Event_Kind,

	pos:   [2]f32,
	wheel: [2]f32,

	scancode: SDL.Scancode,
	keycode:  SDL.Keycode,
	mods:     SDL.Keymod,

	repeat: bool,

	button: u8,
	clicks: u8, 


	focused: bool,
	target: Element_ID,
}

Pointer_State :: struct {
	pos:   [2]f32,
	wheel: [2]f32,
	down:  bool,
}

Input :: struct {
	events:      [MAX_INPUT_EVENTS]Input_Event,
	event_count: u32,
	pointer:     Pointer_State,
}

Focus :: struct {
	id:      Element_ID,
	hovered: Element_ID,
	visible: bool,

	candidates: [MAX_FOCUSABLES]Element_ID,
	count:      u32,
}

Pointer_Gesture :: struct {
	owner:         Element_ID,
	pressed:       [MAX_INPUT_EVENTS]Element_ID,
	clicked:       [MAX_INPUT_EVENTS]Element_ID,
	pressed_count: u32,
	clicked_count: u32,
	origin:        [2]f32,
	cancelled:     bool,
	clicks:        u8,
	click_counts:  [MAX_INPUT_EVENTS]u8,
	press_counts:  [MAX_INPUT_EVENTS]u8,
	last_clicked:  Element_ID,
}

input_route :: proc(ui: ^Interaction, running: ^bool) {

	ui.pointer_gesture.pressed_count = 0
	ui.pointer_gesture.clicked_count = 0

	for i in 0 ..< int(ui.input.event_count) {
		event := &ui.input.events[i]

		switch event.kind {
		case .Key_Down, .Key_Up:

			if event.kind == .Key_Down && event.scancode == .TAB {
				if (event.mods & TAB_SHORTCUT_MODS) == SDL.KMOD_NONE {
					focus_step(ui, event.mods)
				}
			}

		case .Pointer_Down:
			input_route_pointer_down(ui, event)

		case .Pointer_Up:
			input_route_pointer_up(ui, event)

		case .Pointer_Move:
			pointer_check_slop(ui, event.pos)

		case .Window_Focus:
			if !event.focused {

				ui.input.pointer.down = false
				ui.pointer_gesture.owner = {}
				ui.pointer_gesture.last_clicked = {}
			}

		case .Quit:
			running^ = false

		case .Pointer_Wheel:

		}
	}
}

input_route_pointer_down :: proc(ui: ^Interaction, event: ^Input_Event) {
	if event.button != SDL.BUTTON_LEFT {
		return
	}
	assert(event.kind == .Pointer_Down)

	candidate := event.target
	ui.focus.id = candidate

	ui.focus.visible = false

	ui.pointer_gesture.owner = candidate
	ui.pointer_gesture.origin = event.pos
	ui.pointer_gesture.cancelled = false
	ui.pointer_gesture.clicks = event.clicks
	if ui.pointer_gesture.last_clicked.id != candidate.id {
	   ui.pointer_gesture.clicks = 1
	}
	ui.pointer_gesture.clicks = max(ui.pointer_gesture.clicks, 1)
	assert(ui.pointer_gesture.pressed_count < MAX_INPUT_EVENTS)
	ui.pointer_gesture.pressed[ui.pointer_gesture.pressed_count] = candidate
	ui.pointer_gesture.press_counts[ui.pointer_gesture.pressed_count] = ui.pointer_gesture.clicks
	ui.pointer_gesture.pressed_count += 1
}

input_route_pointer_up :: proc(ui: ^Interaction, event: ^Input_Event) {
	if event.button != SDL.BUTTON_LEFT {
		return
	}

	assert(event.kind == .Pointer_Up)
	pointer_check_slop(ui, event.pos)
	ui.pointer_gesture.last_clicked = {}
	if ui.pointer_gesture.owner.id != 0 {
		if !ui.pointer_gesture.cancelled &&
		   ui.pointer_gesture.owner.id == event.target.id {
			assert(ui.pointer_gesture.clicked_count < MAX_INPUT_EVENTS)
			ui.pointer_gesture.clicked[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.owner
			ui.pointer_gesture.click_counts[ui.pointer_gesture.clicked_count] = ui.pointer_gesture.clicks
			ui.pointer_gesture.clicked_count += 1
			ui.pointer_gesture.last_clicked = ui.pointer_gesture.owner
		}
	}
	ui.pointer_gesture.owner = {}
}

pointer_check_slop :: proc(ui: ^Interaction, pos: [2]f32) {
	assert(CLICK_SLOP_UNITS > 0)
	delta := pos - ui.pointer_gesture.origin
	if delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		ui.pointer_gesture.cancelled = true
	}
}

input_push :: proc(ui: ^Interaction, event: Input_Event) {
	if int(ui.input.event_count) == MAX_INPUT_EVENTS {
		input_overflow_warn(ui)
		return
	}
	ui.input.events[ui.input.event_count] = event
	ui.input.event_count += 1
}

interaction_register :: proc(ui: ^Interaction, id: Element_ID) {
	assert(id.id != 0, "focus: a focusable element needs a stable, non-empty id")

	for i in 0 ..< int(ui.focus.count) {
		if ui.focus.candidates[i].id == id.id {
			return
		}
	}
	if int(ui.focus.count) == MAX_FOCUSABLES {
		focus_full_warn(ui)
		return
	}
	ui.focus.candidates[ui.focus.count] = id
	ui.focus.count += 1
}

focus_begin_frame :: proc(ui: ^Interaction) {
	ui.focus.count = 0
}

focus_index_of :: proc(ui: ^Interaction, id: Element_ID) -> int {
	for i in 0 ..< int(ui.focus.count) {
		if ui.focus.candidates[i].id == id.id {
			return i
		}
	}
	return -1
}

focus_step :: proc(ui: ^Interaction, mods: SDL.Keymod) {
	assert(ui.focus.count <= MAX_FOCUSABLES)
	if ui.focus.count == 0 {
		return
	}
	count := int(ui.focus.count)
	step := 1
	if (mods & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {
		step = -1
	}
	index := focus_index_of(ui, ui.focus.id)
	if index < 0 {
		ui.focus.id = ui.focus.candidates[step > 0 ? 0 : count - 1]
	} else {
		ui.focus.id = ui.focus.candidates[(index + step + count) % count]
	}
	ui.focus.visible = true
}

interaction_pressed :: proc(ui: ^Interaction, id: Element_ID, clicks: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(clicks > 0)
	for i in 0 ..< ui.pointer_gesture.pressed_count {
		if ui.pointer_gesture.pressed[i].id == id.id &&
		   ui.pointer_gesture.press_counts[i] >= clicks {
			return true
		}
	}
	return false
}

interaction_clicked :: proc(ui: ^Interaction, id: Element_ID, clicks: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(clicks > 0)
	for i in 0 ..< ui.pointer_gesture.clicked_count {
		if ui.pointer_gesture.clicked[i].id == id.id &&
		   ui.pointer_gesture.click_counts[i] >= clicks {
			return true
		}
	}
	return false
}

interaction_held :: proc(ui: ^Interaction, id: Element_ID) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	return ui.input.pointer.down && !ui.pointer_gesture.cancelled && ui.pointer_gesture.owner.id == id.id
}

input_overflow_warn :: proc(ui: ^Interaction) {
	if .Input_Overflow in ui.warnings {
		return
	}
	ui.warnings += {.Input_Overflow}
	log_warning(
		"input: event queue full",
		fmt.tprintf("more than %v events arrived in one frame; the rest were dropped",
			MAX_INPUT_EVENTS),
		"raise MAX_INPUT_EVENTS if a frame legitimately carries more input",
	)
}

focus_full_warn :: proc(ui: ^Interaction) {
	if .Focus_Overflow in ui.warnings {
		return
	}
	ui.warnings += {.Focus_Overflow}
	log_warning(
		"input: focus list full",
		fmt.tprintf("more than %v elements asked to be focusable in one frame",
			MAX_FOCUSABLES),
		"raise MAX_FOCUSABLES; the list is rebuilt from the declared elements each frame",
	)
}

Element_ID :: struct { id: u32 }

Interaction :: struct {
	input: Input,
	focus: Focus,
	pointer_gesture: Pointer_Gesture,
	warnings: bit_set[Input_Warning],
}

Input_Warning :: enum { Input_Overflow, Focus_Overflow }
