#+private
#+feature using-stmt
package sati

// During extraction, using parameters promote the old state names without
// retaining globals. Ownership still travels explicitly through every call.
// Platform input: the per-frame event queue, the pointer level, and focus.
//
// Collecting, routing and layout are three passes, in that order. See the
// pipeline description below for why the order is the design.

import CLAY "../clay"
import "core:c"
import "core:fmt"
import SDL "vendor:sdl3"

// Input ----------------------------------------------------------------------
//
// Input is one pipeline in a fixed order, and the order is the design:
//
//   feed     SDL's events are copied into `input.events` in the order the
//            platform delivered them, and the pointer level (position, button,
//            wheel delta) is updated from them. Collecting decides nothing.
//   route    every queued event is offered to the same short list of consumers,
//            in the order written in input_route: the focused widget, then
//            focus traversal. Application shortcuts remain caller-owned.
//            Focus changes land
//            here, before layout, so the frame that received a click already
//            draws the new focus.
//   layout   focusable elements add themselves to `focus.candidates` as they
//            are declared. Routing uses the list from the frame before, the
//            same one-frame-stale rule Clay's hit testing already follows.
//
// Text editing is deliberately absent. The Text_Input and Text_Editing slots
// exist anyway: the expensive part of text is not the editing model but where a
// text event is offered relative to shortcuts and Tab, and adding that case
// later must not reshuffle the order.
//
// There is no keyboard level state. A key's identity, modifiers and repeat flag
// travel in the event that carried them, because that is the only place they can
// be correct: a snapshot taken at frame start cannot describe "Shift released,
// then Tab". Held-key tracking can be added when something reads it.

// A 60 Hz frame with a 1 kHz mouse carries about 16 motion events. 64 leaves
// room for a burst without reserving memory that a frame never uses.
MAX_INPUT_EVENTS :: 64
// Six layout units tolerate small hand jitter without treating a drag as a click.
CLICK_SLOP_UNITS :: f32(6)
// One pool for the text of every event in a frame, not a buffer per event: one
// IME commit can be far longer than a keystroke, and this bounds a frame either
// way.
INPUT_TEXT_BYTES :: 1024
// The list is rebuilt every frame from the elements that were declared, so it
// only has to hold the focusable widgets on one screen.
MAX_FOCUSABLES :: 128
// A modified Tab belongs to an application shortcut (Ctrl+Tab, Alt+Tab), so
// traversal only claims Tab when none of these are held. Shift is allowed: it is
// what reverses the direction.
TAB_SHORTCUT_MODS :: SDL.KMOD_CTRL | SDL.KMOD_ALT | SDL.KMOD_GUI

Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Pointer_Wheel,
	Key_Down,
	Key_Up,
	// Reserved: text the platform committed, and a composition preview that is
	// replaced when it commits. Both are copied into `input.text` now, so the
	// slot is real rather than a placeholder that would need new plumbing.
	Text_Input,
	Text_Editing,
	Window_Focus,
	Quit,
}

// One platform event, as it arrived. Fields are grouped by which kind reads
// them; a field the current code ignores is still a fact the platform reported
// for this frame.
Input_Event :: struct {
	kind: Input_Event_Kind,
	// Pointer position in layout units, and the wheel delta in notches after the
	// natural-scrolling sign is corrected. Positive is up and right.
	pos:   CLAY.Vector2,
	wheel: CLAY.Vector2,
	// Scancode is the physical key, which is what a shortcut means: "the key
	// above Tab" stays put when the layout changes. Keycode is the logical key,
	// which is what text means. Neither can stand in for the other.
	scancode: SDL.Scancode,
	keycode:  SDL.Keycode,
	mods:     SDL.Keymod,
	// True while the platform is repeating a held key. Traversal ignores it on
	// purpose: holding Tab should keep moving focus, as it does in a browser.
	repeat: bool,
	// SDL.BUTTON_LEFT and friends; zero when the kind is not a button event.
	button: u8,
	clicks: u8, // SDL's platform-timed click count; zero for non-button events
	// Range into `input.text`; set by the two text kinds and read by nothing
	// until a text field exists.
	text_offset: u16,
	text_length: u16,
	// Window focus gained (true) or lost (false).
	focused: bool,
}

// The pointer level. Clay reads it every frame whether or not that frame carried
// an event, because a button held down is still held down in a frame with no
// motion. `input.events` is the ordered log; this is the state it left behind.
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

// One focused element, one hovered element, and the ids that can take focus.
// `visible` is the :focus-visible answer: whether the keyboard was what moved
// focus. A focused element always carries the ring; this flag decides the fill,
// so a click and a Tab are still told apart without a second focus id.
Focus :: struct {
	id:      CLAY.ElementId,
	hovered: CLAY.ElementId,
	visible: bool,
	// Rebuilt during layout, read during routing on the next frame.
	candidates: [MAX_FOCUSABLES]CLAY.ElementId,
	clips:      [MAX_FOCUSABLES]u32,
	count:      u32,
}

// One left-press gesture, resolved during routing. The owner is the element the
// press landed on; the edge lists say what this frame carries. Widgets choose
// their phase, because a tab selects on press while a button acts on release,
// and a frame can carry both a press and its release.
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
	// The two gesture edges are per frame, so the frame's layout is the only
	// reader. A press and its release can both arrive in one frame; clearing
	// here, rather than after each event, keeps both visible to the widgets.
	pointer_gesture.pressed_count = 0
	pointer_gesture.clicked_count = 0
	buttons.key_action_count = 0

	for i in 0 ..< int(input.event_count) {
		event := &input.events[i]

		switch event.kind {
		case .Key_Down, .Key_Up:
			// The focused widget sees keys before focus traversal.
			if button_route_key(ui, event) {
				continue
			}
			// Application shortcuts are caller-owned. Modified Tab is not traversal.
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
			if scrollbar_drag.id.id != 0 {
				scrollbar_pointer_move(ui, event.pos)
			} else {
				pointer_check_slop(ui, event.pos)
			}

		case .Window_Focus:
			if !event.focused {
				// A release routed to another window cannot pair with this press.
				input.pointer.down = false
				pointer_gesture.owner = {}
				pointer_gesture.last_clicked = {}
				scrollbar_drag = {}
				buttons.key_owner = {}
			}

		case .Quit:
			running^ = false

		case .Pointer_Wheel, .Text_Input, .Text_Editing:
			// The pointer kinds were applied by the collector, because the
			// pointer level is state rather than a decision. Text has no
			// consumer yet; once a field exists, offer text to the focused widget
			// before focus traversal, just like keys.
		}
	}
	if scrollbar_drag.id.id != 0 {
		if input.pointer.down {
			scrollbar_pointer_move(ui, input.pointer.pos)
		} else {
			scrollbar_drag = {}
		}
	}
}


input_route_pointer_down :: proc(using ui: ^State, event: ^Input_Event) {
	if event.button != SDL.BUTTON_LEFT {
		return
	}
	assert(event.kind == .Pointer_Down)
	// Hit test this event's position against the previous layout, not the
	// previous frame's pointer or the last position in this frame's queue.
	CLAY.SetPointerState(event.pos, true)
	buttons.key_owner = {}
	if scrollbar_pointer_down(ui, event.pos) {
		return
	}
	candidate := focus_candidate_under_pointer(ui, event.pos)
	focus.id = candidate
	// Focused, but not by the keyboard: the element is focused and the ring
	// stays away until the keyboard moves focus, as :focus-visible specifies.
	focus.visible = false
	// The same hit test answers the gesture, so the element that takes focus and
	// the element that is pressed are always one. Inside nested widgets this is
	// the innermost one, which is the element focus just moved to.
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
	// A click is a press and a release that name the same element. A release
	// over anything else is a drag out of the press or a miss, and activates
	// nothing. Consume the owner so another release cannot reuse this press.
	assert(event.kind == .Pointer_Up)
	CLAY.SetPointerState(event.pos, false)
	if scrollbar_drag.id.id != 0 {
		scrollbar_pointer_move(ui, event.pos)
		scrollbar_drag = {}
		return
	}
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

// Cancellation is sticky: dragging out and returning cannot turn a drag into a click.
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


// Copies committed text into the frame's pool. A cut is walked back to a whole
// codepoint: half a UTF-8 sequence is not text, and an editor that received one
// would have to repair it after undo had already recorded it.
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

// Registers an element as focusable for the frame that is being laid out.
focus_register :: proc(using ui: ^State, id: CLAY.ElementId) {
	assert(id.id != 0, "focus: a focusable element needs a stable, non-empty id")

	// Registering twice would make Tab visit the element twice. Ids are compared
	// by hash, which is the same comparison Clay does, and is why the element's
	// string does not have to outlive the frame.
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

// Routing has already read the previous list, so clearing here starts the next
// frame's list without losing this frame's Tab.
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

// Moves focus one step through the candidates, wrapping at both ends so Tab
// never falls off the list. With nothing focused, the first Tab enters at the
// near end instead of skipping an element. Shift reverses the direction.
focus_step :: proc(using ui: ^State, mods: SDL.Keymod) {
	buttons.key_owner = {}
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

// The innermost focusable under the pointer, or a zero id. Clay's array runs
// outermost to innermost for each root, so the search runs backwards: the card
// under a click wins over the row that contains it.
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

// The three questions a widget asks about the mouse. Each one names the element,
// so a widget never has to know who else the pointer was over.
//
//   pressed  the press landed on this element this frame: what selects.
//   clicked  the release paired with a press on this element this frame: what
//            activates. A release anywhere else is not a click.
//   held     the press that landed on this element is still down. This is a
//            level, not an edge, so a fill survives frames with no events.
pointer_pressed :: proc(using ui: ^State, id: CLAY.ElementId, clicks: u8 = 1) -> bool {
	assert(id.id != 0, "pointer: a widget needs a stable, non-empty id")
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
	assert(id.id != 0, "pointer: a widget needs a stable, non-empty id")
	assert(clicks > 0)
	for i in 0 ..< pointer_gesture.clicked_count {
		if pointer_gesture.clicked[i].id == id.id &&
		   pointer_gesture.click_counts[i] >= clicks {
			return true
		}
	}
	return false
}

// The owner stays set until release, so this answers for the element the
// press started on even after the pointer leaves it. A drag keeps ownership but
// loses click feedback once it exceeds the slop distance.
pointer_held :: proc(using ui: ^State, id: CLAY.ElementId) -> bool {
	assert(id.id != 0, "pointer: a widget needs a stable, non-empty id")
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
