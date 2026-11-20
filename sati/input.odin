#+private
#+feature using-stmt
package sati

import CLAY "../clay"
import "core:c"
import "core:fmt"
import SDL "vendor:sdl3"

MAX_INPUT_EVENTS :: 64

CLICK_SLOP_UNITS :: f32(6)

INPUT_TEXT_BYTES :: 1024

MAX_FOCUSABLES :: 128

TAB_SHORTCUT_MODS :: SDL.KMOD_CTRL | SDL.KMOD_ALT | SDL.KMOD_GUI

Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Pointer_Wheel,
	Key_Down,
	Key_Up,

	Text_Input,
	Text_Editing,
	Window_Focus,
	Quit,
}

Input_Event :: struct {
	kind: Input_Event_Kind,

	pos:   CLAY.Vector2,
	wheel: CLAY.Vector2,

	scancode: SDL.Scancode,
	keycode:  SDL.Keycode,
	mods:     SDL.Keymod,

	repeat: bool,

	button: u8,
	clicks: u8, 

	text_offset: u16,
	text_length: u16,

	focused: bool,
}

Pointer_State :: struct {
	pos:   CLAY.Vector2,
	wheel: CLAY.Vector2,
	down:  bool,
}

Input :: struct {
	events:      [MAX_INPUT_EVENTS]Input_Event,
	event_count: u32,
	text:        [INPUT_TEXT_BYTES]u8,
	text_count:  u16,
	pointer:     Pointer_State,
}

Focus :: struct {
	id:      CLAY.ElementId,
	hovered: CLAY.ElementId,
	visible: bool,

	candidates: [MAX_FOCUSABLES]CLAY.ElementId,
	clips:      [MAX_FOCUSABLES]u32,
	count:      u32,
}

Pointer_Gesture :: struct {
	owner:         CLAY.ElementId,
	pressed:       [MAX_INPUT_EVENTS]CLAY.ElementId,
	clicked:       [MAX_INPUT_EVENTS]CLAY.ElementId,
	pressed_count: u32,
	clicked_count: u32,
	origin:        CLAY.Vector2,
	cancelled:     bool,
	clicks:        u8,
	click_counts:  [MAX_INPUT_EVENTS]u8,
	press_counts:  [MAX_INPUT_EVENTS]u8,
	last_clicked:  CLAY.ElementId,
}

input_route :: proc(using ui: ^State, running: ^bool) {

	pointer_gesture.pressed_count = 0
	pointer_gesture.clicked_count = 0

	for i in 0 ..< int(input.event_count) {
		event := &input.events[i]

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

				input.pointer.down = false
				pointer_gesture.owner = {}
				pointer_gesture.last_clicked = {}
			}

		case .Quit:
			running^ = false

		case .Pointer_Wheel, .Text_Input, .Text_Editing:

		}
	}
}

input_route_pointer_down :: proc(using ui: ^State, event: ^Input_Event) {
	if event.button != SDL.BUTTON_LEFT {
		return
	}
	assert(event.kind == .Pointer_Down)

	CLAY.SetPointerState(event.pos, true)
	candidate := focus_candidate_under_pointer(ui, event.pos)
	focus.id = candidate

	focus.visible = false

	pointer_gesture.owner = candidate
	pointer_gesture.origin = event.pos
	pointer_gesture.cancelled = false
	pointer_gesture.clicks = event.clicks
	if pointer_gesture.last_clicked.id != candidate.id {
		pointer_gesture.clicks = 1
	}
	pointer_gesture.clicks = max(pointer_gesture.clicks, 1)
	assert(pointer_gesture.pressed_count < MAX_INPUT_EVENTS)
	pointer_gesture.pressed[pointer_gesture.pressed_count] = candidate
	pointer_gesture.press_counts[pointer_gesture.pressed_count] = pointer_gesture.clicks
	pointer_gesture.pressed_count += 1
}

input_route_pointer_up :: proc(using ui: ^State, event: ^Input_Event) {
	if event.button != SDL.BUTTON_LEFT {
		return
	}

	assert(event.kind == .Pointer_Up)
	CLAY.SetPointerState(event.pos, false)
	pointer_check_slop(ui, event.pos)
	pointer_gesture.last_clicked = {}
	if pointer_gesture.owner.id != 0 {
		if !pointer_gesture.cancelled &&
		   pointer_gesture.owner.id == focus_candidate_under_pointer(ui, event.pos).id {
			assert(pointer_gesture.clicked_count < MAX_INPUT_EVENTS)
			pointer_gesture.clicked[pointer_gesture.clicked_count] = pointer_gesture.owner
			pointer_gesture.click_counts[pointer_gesture.clicked_count] = pointer_gesture.clicks
			pointer_gesture.clicked_count += 1
			pointer_gesture.last_clicked = pointer_gesture.owner
		}
	}
	pointer_gesture.owner = {}
}

pointer_check_slop :: proc(using ui: ^State, pos: CLAY.Vector2) {
	assert(CLICK_SLOP_UNITS > 0)
	delta := pos - pointer_gesture.origin
	if delta.x * delta.x + delta.y * delta.y > CLICK_SLOP_UNITS * CLICK_SLOP_UNITS {
		pointer_gesture.cancelled = true
	}
}

input_push :: proc(using ui: ^State, event: Input_Event) {
	if int(input.event_count) == MAX_INPUT_EVENTS {
		input_overflow_warn(ui)
		return
	}
	input.events[input.event_count] = event
	input.event_count += 1
}

input_push_text :: proc(using ui: ^State, kind: Input_Event_Kind, text: string) {
	room := min(INPUT_TEXT_BYTES - int(input.text_count), len(text))
	length := room
	if length < len(text) {
		for length > 0 && text[length] & 0xc0 == 0x80 {
			length -= 1
		}
		input_text_overflow_warn(ui, len(text) - length)
	}

	offset := input.text_count
	copy(input.text[offset:], text[:length])
	input.text_count += u16(length)
	input_push(ui, {
		kind = kind,
		text_offset = offset,
		text_length = u16(length),
	})
}

focus_register :: proc(using ui: ^State, id: CLAY.ElementId) {
	assert(id.id != 0, "focus: a focusable element needs a stable, non-empty id")

	for i in 0 ..< int(focus.count) {
		if focus.candidates[i].id == id.id {
			return
		}
	}
	if int(focus.count) == MAX_FOCUSABLES {
		focus_full_warn(ui)
		return
	}
	focus.candidates[focus.count] = id
	focus.clips[focus.count] = ui_clip_current
	focus.count += 1
}

focus_begin_frame :: proc(using ui: ^State) {
	focus.count = 0
}

focus_index_of :: proc(using ui: ^State, id: CLAY.ElementId) -> int {
	for i in 0 ..< int(focus.count) {
		if focus.candidates[i].id == id.id {
			return i
		}
	}
	return -1
}

focus_step :: proc(using ui: ^State, mods: SDL.Keymod) {
	assert(focus.count <= MAX_FOCUSABLES)
	if focus.count == 0 {
		return
	}
	count := int(focus.count)
	step := 1
	if (mods & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {
		step = -1
	}
	index := focus_index_of(ui, focus.id)
	if index < 0 {
		focus.id = focus.candidates[step > 0 ? 0 : count - 1]
	} else {
		focus.id = focus.candidates[(index + step + count) % count]
	}
	focus.visible = true
}

focus_candidate_under_pointer :: proc(using ui: ^State, pos: CLAY.Vector2) -> CLAY.ElementId {
	over := CLAY.GetPointerOverIds()
	assert(over.length >= 0)
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		id := over.internalArray[i]
		index := focus_index_of(ui, id)
		if index >= 0 {
			if ui_clip_contains(ui, focus.clips[index], pos) {
				return id
			}
		}
	}
	return {}
}

pointer_pressed :: proc(using ui: ^State, id: CLAY.ElementId, clicks: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(clicks > 0)
	for i in 0 ..< pointer_gesture.pressed_count {
		if pointer_gesture.pressed[i].id == id.id &&
		   pointer_gesture.press_counts[i] >= clicks {
			return true
		}
	}
	return false
}

pointer_clicked :: proc(using ui: ^State, id: CLAY.ElementId, clicks: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	assert(clicks > 0)
	for i in 0 ..< pointer_gesture.clicked_count {
		if pointer_gesture.clicked[i].id == id.id &&
		   pointer_gesture.click_counts[i] >= clicks {
			return true
		}
	}
	return false
}

pointer_held :: proc(using ui: ^State, id: CLAY.ElementId) -> bool {
	assert(id.id != 0, "pointer: an element needs a stable, non-empty id")
	return input.pointer.down && !pointer_gesture.cancelled && pointer_gesture.owner.id == id.id
}

input_overflow_warn :: proc(using ui: ^State) {
	if .Input_Overflow in warnings {
		return
	}
	warnings += {.Input_Overflow}
	log_warning(
		"input: event queue full",
		fmt.tprintf("more than %v events arrived in one frame; the rest were dropped",
			MAX_INPUT_EVENTS),
		"raise MAX_INPUT_EVENTS if a frame legitimately carries more input",
	)
}

input_text_overflow_warn :: proc(using ui: ^State, dropped_bytes: int) {
	if .Text_Overflow in warnings {
		return
	}
	warnings += {.Text_Overflow}
	log_warning(
		"input: text event truncated",
		fmt.tprintf("%v bytes did not fit in INPUT_TEXT_BYTES this frame", dropped_bytes),
		"raise INPUT_TEXT_BYTES; one IME commit is normally far smaller",
	)
}

focus_full_warn :: proc(using ui: ^State) {
	if .Focus_Overflow in warnings {
		return
	}
	warnings += {.Focus_Overflow}
	log_warning(
		"input: focus list full",
		fmt.tprintf("more than %v elements asked to be focusable in one frame",
			MAX_FOCUSABLES),
		"raise MAX_FOCUSABLES; the list is rebuilt from the declared elements each frame",
	)
}
