package sati

import "core:math"
import "core:mem"
import plat "platform"

Mouse_Button :: plat.Mouse_Button
Modifier :: plat.Modifier
Modifiers :: plat.Modifiers

PRIMARY_MODIFIER :: plat.PRIMARY_MODIFIER
WORD_MODIFIER    :: plat.WORD_MODIFIER

Cursor_Kind :: plat.Cursor_Kind
Pointer_Kind :: plat.Pointer_Kind
Text_Input_Kind :: plat.Text_Input_Kind
Text_Capitalization :: plat.Text_Capitalization
Text_Return_Key :: plat.Text_Return_Key

@(private)
Text_Input_Area :: struct {
	active:         bool,
	bounds:         Bounds,
	cursor_x:       f32,
	owner:          Element_ID,
	input_kind:     Text_Input_Kind,
	capitalization: Text_Capitalization,
	autocorrect:    Maybe(bool),
	multiline:      bool,
	return_key:     Text_Return_Key,
	surrounding:    string,
	has_surrounding: bool,
	cursor, anchor: int,
	ime_changed_text: bool,
}

Custom_Cursor :: distinct u32

Custom_Cursor_Frame :: struct {
	rgba:        []u8,
	width:       u32,
	height:      u32,
	duration_ms: u32,
}

@(private)
Platform_Output :: struct {
	cursor:            Cursor_Kind,
	custom_cursor:     Custom_Cursor,
	capture_pointer:   bool,
	clear_composition: bool,
	text_input:        Text_Input_Area,
}

Input_Event_Kind :: enum u8 {
	Pointer_Move,
	Pointer_Down,
	Pointer_Up,
	Touch_Down,
	Touch_Move,
	Touch_Up,
	Touch_Cancel,
	Pinch,
	Key_Down,
	Key_Up,
	Text_Input,
	Text_Edit,
	Wheel,
	Window_Focus,
	Navigation_Back,
}

@(private)
Input_Event :: struct {
	kind:         Input_Event_Kind,
	position:     [2]f32,
	button:       Mouse_Button,
	pointer_kind: Pointer_Kind,
	pointer_id:   u64,
	pinch_scale:  f32,
	timestamp_ns: u64,
	key:          Key,
	scancode:     Scancode,
	modifiers:    Modifiers,
	repeat:       bool,
	click_count:  u8,
	focused:      bool,
	wheel_delta:  [2]f32,
	text_start:   u32,
	text_len:     u32,
	delete_before, delete_after: u32,
	text_owner:   Element_ID,
	edit_start:   i32,
	edit_length:  i32,
	target:       Element_ID,
	consumed:     bool,
	ime_escape:   bool,
	resume_tab_from: Element_ID,
}

Key      :: plat.Key
Scancode :: plat.Scancode

Raw_Key_Event_Kind :: enum u8 {
	Key_Down,
	Key_Up,
	Text_Commit,
}

Raw_Key_Event :: struct {
	kind:         Raw_Key_Event_Kind,
	key:          Key,
	scancode:     Scancode,
	modifiers:    Modifiers,
	repeat:       bool,
	timestamp_ns: u64,
	text:         string,
}

Element_ID :: struct {
	id: u64,
}

@(private)
Pointer_State :: struct {
	position:          [2]f32,
	down, middle_down: bool,
	last_kind:         Pointer_Kind,
}

@(private)
Input :: struct {
	events:               [dynamic]Input_Event,
	text_buffer:          [dynamic]u8,
	external_drops:       [dynamic]External_Drop_Raw,
	drop_buffer:          [dynamic]u8,
	external_drop_cursor: int,
	window_focused:       bool,
	cancel_pending:       bool,
	modifiers:            Modifiers,
	pointer:              Pointer_State,
}

External_Drop_Kind :: enum u8 {
	Begin,
	Position,
	File,
	Text,
	Complete,
	Leave,
}

External_Drop_Event :: struct {
	kind:     External_Drop_Kind,
	position: [2]f32,
	data:     string,
}

@(private)
External_Drop_Raw :: struct {
	kind:       External_Drop_Kind,
	position:   [2]f32,
	data_start: u32,
	data_len:   u32,
}

@(private)
Input_Registrations :: struct {
	targets:            [dynamic]Interaction_Target,
	target_index_by_id: map[Element_ID]int,
	active_scope_id:    Element_ID,
	active_scope_z:     i32,
}

@(private)
Interaction :: struct {
	using registrations:   Input_Registrations,
	input:                 Input,
	focus:                 Focus,
	registration_failed:   bool,
	hovered_target_id:     Element_ID,
	touch_held_target_id:  Element_ID,
	results:               map[Element_ID]Interaction_Result,
	results_failed:        bool,
	pointer_gesture:       Pointer_Gesture,
	registration_scope_id: Element_ID,
	focus_before_scope:    Element_ID,
	focus_scope_returns:      [32]Focus_Scope_Return,
	focus_scope_return_count: int,
	hovered_ancestors:        [32]u64,
	hovered_ancestor_count:   int,
	focused_ancestors:        [32]u64,
	focused_ancestor_count:   int,
}

@(private)
Focus_Scope_Return :: struct { id, parent, focus: Element_ID }

Focus_Scope :: struct {
	previous, previous_active, id: Element_ID,
	previous_z, z: i32,
}

Activation_Trigger :: enum u8 {
	Default,
	Press,
	Release,
}

Touch_Drag_Axis :: enum u8 {Any, Horizontal, Vertical}

Interaction_Config :: struct {
	activate_on:              Activation_Trigger,
	click_count:              u8,
	keep_focus:               bool,
	disabled:                 bool,
	pointer_only:             bool,
	text_input:               bool,
	captures_touch_drag:      bool,
	touch_drag_axis:          Touch_Drag_Axis,
	disable_enter_activation: bool,
	release_on_pointer_exit:  bool,
	captures_wheel:           bool,
	captures_tab:             bool,
	captures_backtab:         bool,
	intercept_drag:           bool, // Ancestor steals pointer capture from children once drag exceeds drag_slop.
	drag_slop:                f32,  // Distance in logical px before intercept_drag fires (defaults to 8px when 0).
}

@(private)
Interaction_Target :: struct {
	using config: Interaction_Config,
	id:           Element_ID,
	clip_index:   u32,
	scope:        Element_ID,
	tab_exit_anchor: Element_ID,
}

@(private)
Activation_Key :: enum u8 {
	None,
	Enter,
	Keypad_Enter,
	Space,
}

@(private)
Focus :: struct {
	id:             Element_ID,
	visible:        bool,
	release_owners: [Activation_Key]Element_ID,
}

@(private)
Pointer_Gesture :: struct {
	captured_target_id:             Element_ID,
	button_press_targets:           [Mouse_Button]Element_ID,
	middle_position:                [2]f32,
	origin:                         [2]f32,
	anchor:                         [2]f32,
	cancelled, activate_on_release: bool,
	release_on_pointer_exit:        bool,
	pointer_inside:                 bool,
	click_count:                    u8,
	last_clicked:                   Element_ID,
	last_click_count:               u8,
	last_sample:                    [2]f32,
	last_sample_ns:                 u64,
	velocity:                       [2]f32,
}

@(private)
Interaction_Result :: struct {
	press_count, click_count:                          u8,
	activated:                                         bool,
	cancelled:                                         bool,
	released:                                          bool,
	release_velocity:                                  [2]f32,
	long_pressed:                                      bool,
	capture_active:                                    bool,
	press_origin:                                      [2]f32,
	capture_position:                                  [2]f32,
	capture_anchor:                                    [2]f32,
	press_modifiers:                                   Modifiers,
	press_pointer_kind:                                Pointer_Kind,
	pinch_scale:                                       f32,
	secondary_pressed, secondary_clicked:              bool,
	middle_pressed, middle_clicked:                    bool,
	middle_released:                                   bool,
	middle_origin, middle_position:                    [2]f32,
	wheel_delta:                                       [2]f32,
	wheel_modifiers:                                   Modifiers,
}

Response :: struct {
	hovered, hovered_within:                              bool,
	pressed, held, activated:                             bool,
	cancelled:                                            bool,
	focused, focused_within, captured:                    bool,
	released:                                             bool,
	release_velocity:                                     [2]f32,
	dragging, long_pressed:                               bool,
	secondary_pressed, secondary_clicked:                 bool,
	middle_pressed, middle_clicked:                       bool,
	middle_held, middle_released:                          bool,
	middle_origin, middle_position:                        [2]f32,
	wheel_delta:                                          [2]f32,
	wheel_modifiers:                                      Modifiers,
	press_count, click_count:                             u8,
	press_modifiers:                                      Modifiers,
	press_pointer_kind:                                   Pointer_Kind,
	pinch_scale:                                          f32,
	press_origin:                                         [2]f32,
	pointer_position:                                     [2]f32,
}

DEFAULT_SCROLL_STEP :: 96.0

set_scroll_step :: proc(step: f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || math.is_nan(step) || math.is_inf(step) {return}
	state.scroll_step = max(step, 0)
}

get_scroll_step :: proc(ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	return state != nil ? state.scroll_step : DEFAULT_SCROLL_STEP
}

@(private)
wheel_delta_units :: proc(ticks: f32, axis: int, step: f32) -> f32 {
	units := ticks * step
	return axis == 0 ? -units : units
}

@(private)
wheel_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	for event in input.events {
		if event.kind != .Wheel || event.consumed {continue}
		if target_id, target := get_target_at_pointer(state, event.position); target != nil {
			if target.captures_wheel && !target.disabled {
				if result := get_or_add_result(&state.interaction, target_id); result != nil {
					result.wheel_delta += event.wheel_delta
					result.wheel_modifiers = event.modifiers
				}
				continue
			}
		}
		clip := scroll_target_clip(state, event.position)
		wheel := event.wheel_delta
		if .Shift in event.modifiers && wheel.x == 0 {
			wheel = {-wheel.y, 0}
		}
		_ = scroll_dispatch(&state.layout, clip, event.position,
			{-wheel_delta_units(wheel.x, 0, state.scroll_step), -wheel_delta_units(wheel.y, 1, state.scroll_step)}, .Wheel)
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
next_pointer_hit :: proc(hits: ^Pointer_Hits, use_hit_slop := false) -> ^Element {
	frame := hits.frame
	for hits.remaining > 0 {
		hits.remaining -= 1
		index := frame.completed.order[hits.remaining]
		element := &frame.completed.elements[index]
		if element.paint_root != hits.paint_root {
			hits.paint_root = element.paint_root
			hits.root_hit = false
		}
		contains_pointer := frame_contains(frame, index, hits.position, use_hit_slop)
		hits.root_hit |= contains_pointer
		if contains_pointer && .Pointer_Blocker in element.flags {hits.remaining = 0}
		if element.rules.attachment.active {
			if hits.root_hit && .Pointer_Blocker in element.flags {hits.remaining = 0}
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

@(private)
get_target_at_pointer :: proc(state: ^State, position: [2]f32) -> (Element_ID, ^Interaction_Target) {
	if state.layout.geometry_stale {return {}, nil}
	frame := &state.layout
	hits := pointer_hits(frame, position)
	for element := next_pointer_hit(&hits, true); element != nil; element = next_pointer_hit(&hits, true) {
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

@(private)
input_reset_batch :: proc(input: ^Input) {
	clear(&input.events)
	clear(&input.text_buffer)
	clear(&input.external_drops)
	clear(&input.drop_buffer)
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
	ev := event
	if !is_finite_f32(ev.position.x) || !is_finite_f32(ev.position.y) {ev.position = {}}
	if !is_finite_f32(ev.wheel_delta.x) || !is_finite_f32(ev.wheel_delta.y) {ev.wheel_delta = {}}
	if ev.kind == .Pinch && (!is_finite_f32(ev.pinch_scale) || !(ev.pinch_scale > 0)) {return}
	if len(input.events) != 0 {
		last := &input.events[len(input.events) - 1]
		#partial switch ev.kind {
		case .Pointer_Move:
			if last.kind == .Pointer_Move && last.pointer_kind == ev.pointer_kind {
				last^ = ev
				return
			}
		case .Wheel:
			// Qt QApplication::compressEvent parity: sum consecutive wheel deltas
			// when position and modifiers match (stops across clicks/keys/moves).
			if last.kind == .Wheel && last.modifiers == ev.modifiers && last.position == ev.position {
				last.wheel_delta += ev.wheel_delta
				last.timestamp_ns = ev.timestamp_ns
				return
			}
		case .Touch_Move:
			// Coalesce consecutive move events for the same finger ID.
			if last.kind == .Touch_Move && last.pointer_id == ev.pointer_id {
				last^ = ev
				return
			}
		case .Pinch:
			// Combine consecutive pinch scale factors at the same anchor.
			if last.kind == .Pinch && last.modifiers == ev.modifiers {
				last.pinch_scale *= ev.pinch_scale
				last.position = ev.position
				last.timestamp_ns = ev.timestamp_ns
				return
			}
		}
	}
	INPUT_MAX_EVENTS_PER_FRAME :: 4096
	if len(input.events) >= INPUT_MAX_EVENTS_PER_FRAME {return}
	if _, err := append(&input.events, ev); err != nil {
		input_cancel_batch(input)
	}
}

@(private)
input_push_text :: proc(interaction: ^Interaction, text: string, owner: Element_ID = {}, before: u32 = 0, after: u32 = 0, timestamp_ns: u64 = 0) {
	input := &interaction.input
	if input.cancel_pending || (text == "" && before == 0 && after == 0) {return}
	if u64(len(text)) > u64(max(u32)) - u64(len(input.text_buffer)) {
		input_cancel_batch(input)
		return
	}
	start := u32(len(input.text_buffer))
	if _, err := append(&input.text_buffer, ..transmute([]u8)text); err != nil {
		input_cancel_batch(input)
		return
	}
	input_push(interaction, {
		kind          = .Text_Input,
		timestamp_ns  = timestamp_ns,
		text_owner    = owner,
		delete_before = before,
		delete_after  = after,
		text_start    = start,
		text_len      = u32(len(text)),
	})
}

@(private)
input_push_text_edit :: proc(interaction: ^Interaction, text: string, start: i32 = -1, length: i32 = -1, owner: Element_ID = {}) {
	input := &interaction.input
	if input.cancel_pending {return}
	if u64(len(text)) > u64(max(u32)) - u64(len(input.text_buffer)) {
		input_cancel_batch(input)
		return
	}
	start_byte := u32(len(input.text_buffer))
	if len(text) > 0 {
		if _, err := append(&input.text_buffer, ..transmute([]u8)text); err != nil {
			input_cancel_batch(input)
			return
		}
	}
	input_push(interaction, {
		kind        = .Text_Edit,
		text_owner  = owner,
		text_start  = start_byte,
		text_len    = u32(len(text)),
		edit_start  = start,
		edit_length = length,
	})
}

@(private)
input_event_text :: proc(input: ^Input, event: Input_Event) -> string {
	if (event.kind != .Text_Input && event.kind != .Text_Edit) || event.text_len == 0 {return ""}
	start := int(event.text_start)
	end := start + int(event.text_len)
	if start < 0 || end > len(input.text_buffer) {return ""}
	return string(input.text_buffer[start:end])
}

@(private)
input_push_external_drop :: proc(
	interaction: ^Interaction,
	kind: External_Drop_Kind,
	position: [2]f32,
	data: string = "",
) {
	input := &interaction.input
	if input.cancel_pending {return}
	if u64(len(data)) > u64(max(u32)) - u64(len(input.drop_buffer)) {
		input_cancel_batch(input)
		return
	}
	start := u32(len(input.drop_buffer))
	if len(data) > 0 {
		if _, err := append(&input.drop_buffer, ..transmute([]u8)data); err != nil {
			input_cancel_batch(input)
			return
		}
	}
	if _, err := append(&input.external_drops, External_Drop_Raw{
		kind       = kind,
		position   = position,
		data_start = start,
		data_len   = u32(len(data)),
	}); err != nil {
		input_cancel_batch(input)
	}
}

poll_external_drop :: proc(ctx: ^Context = nil) -> (event: External_Drop_Event, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}, false}
	input := &state.interaction.input
	if input.external_drop_cursor >= len(input.external_drops) {return {}, false}
	raw := input.external_drops[input.external_drop_cursor]
	input.external_drop_cursor += 1
	data := ""
	if raw.data_len > 0 {
		start := int(raw.data_start)
		end := start + int(raw.data_len)
		if start >= 0 && end <= len(input.drop_buffer) {
			data = string(input.drop_buffer[start:end])
		}
	}
	return {kind = raw.kind, position = raw.position, data = data}, true
}

@(private)
input_discard_pointer :: proc(interaction: ^Interaction) {
	input := &interaction.input
	write := 0
	for event in input.events {
		#partial switch event.kind {
		case .Pointer_Down, .Pointer_Up, .Pointer_Move, .Wheel,
		     .Touch_Down, .Touch_Move, .Touch_Up, .Touch_Cancel, .Pinch:
			continue
		}
		input.events[write] = event
		write += 1
	}
	resize(&input.events, write)
	interaction.pointer_gesture = {}
	interaction.touch_held_target_id = {}
	input.pointer.down = false
	input.pointer.middle_down = false
}

@(private)
route_input_events :: proc(state: ^State) -> bool {
	interaction := &state.interaction
	gesture := &interaction.pointer_gesture
	clear(&interaction.results)
	interaction.results_failed = false
	if interaction.input.cancel_pending {
		interaction.focus.release_owners = {}
		gesture^ = {}
		interaction.touch_held_target_id = {}
		interaction.input.pointer.down = false
		interaction.input.pointer.middle_down = false
		interaction.input.cancel_pending = false
	}
	if keyboard_activation_held(&interaction.focus, interaction.focus.id) &&
	   get_target_index(interaction, interaction.focus.id) < 0 {
		interaction.focus.release_owners = {}
	}

	composing: Element_ID
	if state.text_edit.composition.active {composing = state.text_edit.owner}
	// Reset per-frame multi-touch transform gesture deltas (preserving active state while >=2 fingers down).
	state.touch.transform.pan = {}
	state.touch.transform.zoom = 1
	state.touch.transform.rotation = 0
	state.touch.transform.active = touch_active_finger_count(&state.touch) >= 2
	for event_index in 0 ..< len(interaction.input.events) {
		event := &interaction.input.events[event_index]
		switch event.kind {
		case .Key_Down:
			interaction.input.modifiers = event.modifiers
			#partial switch event.key {
			case .Left_Alt, .Right_Alt:     interaction.input.modifiers += {.Alt}
			case .Left_Ctrl, .Right_Ctrl:   interaction.input.modifiers += {.Ctrl}
			case .Left_Shift, .Right_Shift: interaction.input.modifiers += {.Shift}
			case .Left_Super, .Right_Super: interaction.input.modifiers += {.Super}
			}
			target := focused_target(interaction)
			if event.key == .Escape && event.modifiers == {} && composing.id != 0 &&
			   composing == interaction.focus.id && target != nil && target.text_input {
				event.target = composing
				event.ime_escape = true
				composing = {}
			} else {
				route_key_down(interaction, event, target)
			}

		case .Key_Up:
			interaction.input.modifiers = event.modifiers
			#partial switch event.key {
			case .Left_Alt, .Right_Alt:     interaction.input.modifiers -= {.Alt}
			case .Left_Ctrl, .Right_Ctrl:   interaction.input.modifiers -= {.Ctrl}
			case .Left_Shift, .Right_Shift: interaction.input.modifiers -= {.Shift}
			case .Left_Super, .Right_Super: interaction.input.modifiers -= {.Super}
			}
			if key := activation_key(event.key); key != .None {
				owner := interaction.focus.release_owners[key]
				interaction.focus.release_owners[key] = {}
				if owner.id != 0 && owner == interaction.focus.id {
					if result := get_or_add_result(interaction, owner); result != nil {
						result.activated = true
						result.released = true
					}
				}
			}

		case .Pointer_Down:
			interaction.input.pointer.last_kind = .Mouse
			interaction.input.pointer.position = event.position
			target, entry := get_target_at_pointer(state, event.position)
			if event.button == .Left {
				interaction.input.pointer.down = true
				route_pointer_down(interaction, target, entry, event.position, event.click_count, event.modifiers)
				pointer_sample(gesture, event.position, event.timestamp_ns)
			} else if event.button == .Right || event.button == .Middle {
				gesture.button_press_targets[event.button] = target
				if entry != nil {
					if result := get_or_add_result(interaction, entry.id); result != nil {
						if event.button == .Right {
							result.secondary_pressed = true
						} else {
							result.middle_pressed = true
							result.middle_origin = event.position
							gesture.middle_position = event.position
						}
					}
				}
			}

		case .Pointer_Move:
			interaction.input.pointer.last_kind = .Mouse
			interaction.input.pointer.position = event.position
			if gesture.button_press_targets[.Middle].id != 0 {gesture.middle_position = event.position}
			if gesture.captured_target_id.id != 0 && !gesture.cancelled {
				// Phase 5B: Parent drag-slop pointer-pass disambiguation (Compose PointerEventPass.Initial parity).
				if interaction.input.pointer.down {
					if anc_id, anc := find_drag_intercept_ancestor(state, gesture.captured_target_id); anc != nil {
						slop := anc.drag_slop > 0 ? anc.drag_slop : 8.0
						dist := math.hypot(event.position.x - gesture.origin.x, event.position.y - gesture.origin.y)
						if dist >= slop {
							if child_res := get_or_add_result(interaction, gesture.captured_target_id); child_res != nil {
								child_res.cancelled = true
								child_res.capture_active = false
							}
							gesture.captured_target_id = anc_id
							gesture.origin = event.position
							gesture.anchor = {}
							gesture.activate_on_release = false
							gesture.release_on_pointer_exit = anc.release_on_pointer_exit
							gesture.pointer_inside = true
							if anc_res := get_or_add_result(interaction, anc_id); anc_res != nil {
								anc_res.press_count = max(anc_res.press_count, 1)
								anc_res.capture_active = true
								anc_res.press_origin = event.position
								anc_res.capture_position = event.position
								anc_res.capture_anchor = {}
							}
						}
					}
				}
				pointer_sample(gesture, event.position, event.timestamp_ns)
				if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
					result.capture_active = true
					result.press_origin = gesture.origin
					result.capture_position = event.position
					result.capture_anchor = gesture.anchor
					if gesture.release_on_pointer_exit && interaction.input.pointer.down {
						target, _ := get_target_at_pointer(state, event.position)
						inside := target == gesture.captured_target_id
						if gesture.pointer_inside != inside {
							gesture.pointer_inside = inside
							if inside {
								result.press_count = max(result.press_count, gesture.click_count)
							} else {
								result.released = true
							}
						}
					}
				}
			}

		case .Pointer_Up:
			interaction.input.pointer.last_kind = .Mouse
			interaction.input.pointer.position = event.position
			if event.button == .Left {
				interaction.input.pointer.down = false
				pointer_sample(gesture, event.position, event.timestamp_ns)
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
			} else if event.button == .Right || event.button == .Middle {
				owner := gesture.button_press_targets[event.button]
				gesture.button_press_targets[event.button] = {}
				target, _ := get_target_at_pointer(state, event.position)
				if owner.id != 0 && (owner == target || event.button == .Middle) {
					if result := get_or_add_result(interaction, owner); result != nil {
						if event.button == .Right {
							result.secondary_clicked = true
						} else {
							result.middle_clicked = result.middle_clicked || owner == target
							result.middle_released = true
							result.middle_position = gesture.middle_position
						}
					}
				}
			}

		case .Touch_Down:
			ts := event.timestamp_ns != 0 ? event.timestamp_ns : state.frame_time_ns
			touch_handle_down(state, event.pointer_id, event.position, ts)

		case .Touch_Move:
			ts := event.timestamp_ns != 0 ? event.timestamp_ns : state.frame_time_ns
			touch_handle_move(state, event.pointer_id, event.position, ts)

		case .Touch_Up:
			ts := event.timestamp_ns != 0 ? event.timestamp_ns : state.frame_time_ns
			touch_handle_up(state, event.pointer_id, event.position, ts)

		case .Touch_Cancel:
			touch_handle_cancel(state, event.pointer_id)

		case .Pinch:
			touch_handle_pinch(state, event.position, event.pinch_scale)

		case .Window_Focus:
			interaction.input.window_focused = event.focused
			if !event.focused {
				touch_handle_cancel(state, 0)
				state.touch.momentum = {}
				interaction.focus.release_owners = {}
				interaction.touch_held_target_id = {}
				gesture.captured_target_id = {}
				gesture.button_press_targets = {}
				gesture.anchor = {}
				gesture.last_clicked = {}
			}

		case .Text_Input, .Text_Edit:
			if event.text_owner.id != 0 && event.text_owner != interaction.focus.id {continue}
			if target := focused_target(interaction); target != nil && target.text_input {
				event.target = interaction.focus.id
				if event.kind == .Text_Edit && event.text_len != 0 {
					composing = event.target
				} else {
					composing = {}
				}
			}

		case .Wheel:

		case .Navigation_Back:
			if state.text_edit.composition.active {
				text_composition_clear(&state.text_edit)
				event.consumed = true
				request_frame(state.ctx)
			} else if interaction.active_scope_id.id != 0 {
				event.target = interaction.active_scope_id
			}
		}
		if interaction.results_failed {
			input_cancel_batch(&interaction.input)
			return false
		}
	}
	return true
}

@(private)
KEY_SHORTCUT_MODIFIERS :: Modifiers{.Ctrl, .Alt, .Super}

@(private)
activation_key :: proc(key: Key) -> Activation_Key {
	#partial switch key {
	case .Enter:
		return .Enter
	case .Keypad_Enter:
		return .Keypad_Enter
	case .Space:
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
	if event.key == .None {return}
	if event.key == .Tab && event.modifiers & KEY_SHORTCUT_MODIFIERS == {} {
		is_backtab := .Shift in event.modifiers
		if target != nil && !target.disabled && !target.pointer_only &&
		   ((!is_backtab && target.captures_tab) || (is_backtab && target.captures_backtab)) {
			event.target = target.id
			return
		}
		if event.repeat {return}
		scope_index := get_target_index(interaction, interaction.active_scope_id)
		if scope_index >= 0 {
			anchor := interaction.targets[scope_index].tab_exit_anchor
			if anchor.id != 0 {
				event.target = interaction.active_scope_id
				event.resume_tab_from = anchor
				return
			}
		}
		prev_focus := interaction.focus.id
		focus_step(interaction, event.modifiers)
		if prev_focus.id != 0 && interaction.focus.id != prev_focus {
			gesture := &interaction.pointer_gesture
			if gesture.captured_target_id == prev_focus && !gesture.cancelled {
				gesture.captured_target_id = {}
				gesture.anchor = {}
				gesture.cancelled = true
				if result := get_or_add_result(interaction, prev_focus); result != nil {
					result.released = true
				}
			}
		}
		return
	}
	if event.key == .Escape && event.modifiers == {} {
		had_held_key := keyboard_activation_held(&interaction.focus, interaction.focus.id)
		for &owner in interaction.focus.release_owners {
			if owner == interaction.focus.id {owner = {}}
		}
		if had_held_key {
			if result := get_or_add_result(interaction, interaction.focus.id); result != nil {
				result.released = true
			}
		}
		if interaction.active_scope_id.id != 0 {
			event.target = interaction.active_scope_id
			return
		}
		if target != nil && !target.pointer_only {
			event.target = interaction.focus.id
		}
		return
	}
	if target == nil || target.pointer_only {return}
	event.target = interaction.focus.id
	if target.text_input {
		interaction.focus.visible = true
		return
	}
	if event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {return}
	#partial switch event.key {
	case .Left, .Right, .Up, .Down, .Home, .End:
		interaction.focus.visible = true
		return
	}
	key := activation_key(event.key)
	if key == .None {return}
	if (key == .Enter || key == .Keypad_Enter) && target.disable_enter_activation {return}
	interaction.focus.visible = true
	if event.repeat {return}
	trigger := target.activate_on
	if trigger == .Release || (trigger == .Default && key == .Space) {
		if interaction.focus.release_owners[key] == interaction.focus.id {return}
		interaction.focus.release_owners[key] = interaction.focus.id
		if result := get_or_add_result(interaction, interaction.focus.id); result != nil {
			result.press_count = max(result.press_count, 1)
			result.press_modifiers = event.modifiers
		}
	} else if result := get_or_add_result(interaction, interaction.focus.id); result != nil {
		result.press_count = max(result.press_count, 1)
		result.released = true
		result.activated = true
		result.press_modifiers = event.modifiers
	}
}

key_pressed :: proc(key: Key, id: ID = {}, modifiers: Modifiers = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	if index := get_target_index(&state.interaction, element); index >= 0 && state.interaction.targets[index].disabled {
		return false
	}
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down &&
		   !event.consumed &&
		   !event.ime_escape &&
		   (key != .Escape || !event.repeat) &&
		   event.target == element &&
		   event.key == key &&
		   (event.modifiers & {.Shift, .Ctrl, .Alt, .Super}) == (modifiers & {.Shift, .Ctrl, .Alt, .Super}) {
			event.consumed = true
			return true
		}
	}
	return false
}

shortcut_pressed :: proc(key: Key, modifiers: Modifiers, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down &&
		   !event.consumed &&
		   !event.ime_escape &&
		   event.key == key &&
		   (event.modifiers & {.Shift, .Ctrl, .Alt, .Super}) == (modifiers & {.Shift, .Ctrl, .Alt, .Super}) {
			event.consumed = true
			return true
		}
	}
	return false
}

// Copies all raw keyboard & text-commit events from the current frame into `out`,
// returning the number of events written. Zero allocations.
raw_key_events :: proc(out: []Raw_Key_Event, ctx: ^Context = nil) -> int {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || len(out) == 0 {
		return 0
	}
	count := 0
	text_buf := state.interaction.input.text_buffer[:]
	for event in state.interaction.input.events {
		if count >= len(out) {break}
		#partial switch event.kind {
		case .Key_Down:
			out[count] = Raw_Key_Event{
				kind         = .Key_Down,
				key          = event.key,
				scancode     = event.scancode,
				modifiers    = event.modifiers,
				repeat       = event.repeat,
				timestamp_ns = event.timestamp_ns,
			}
			count += 1
		case .Key_Up:
			out[count] = Raw_Key_Event{
				kind         = .Key_Up,
				key          = event.key,
				scancode     = event.scancode,
				modifiers    = event.modifiers,
				repeat       = event.repeat,
				timestamp_ns = event.timestamp_ns,
			}
			count += 1
		case .Text_Input:
			end := int(event.text_start) + int(event.text_len)
			txt := end <= len(text_buf) ? string(text_buf[event.text_start:end]) : ""
			out[count] = Raw_Key_Event{
				kind         = .Text_Commit,
				modifiers    = event.modifiers,
				timestamp_ns = event.timestamp_ns,
				text         = txt,
			}
			count += 1
		}
	}
	return count
}

navigation_back_targeted :: proc(id: Element_ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || id.id == 0 {return false}
	for &event in state.interaction.input.events {
		if event.kind == .Navigation_Back && !event.consumed && event.target == id {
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
	modifiers: Modifiers = {},
) {
	if target == nil || (!target.keep_focus && (interaction.active_scope_id.id == 0 || !target.pointer_only)) {
		interaction.focus = {id = target_id, visible = target != nil && target.text_input}
	}
	gesture := &interaction.pointer_gesture
	gesture.captured_target_id = target_id
	gesture.origin = position
	gesture.anchor = {}
	gesture.last_sample_ns = 0
	gesture.velocity = {}
	gesture.cancelled = false
	gesture.activate_on_release = false
	gesture.release_on_pointer_exit = target != nil && target.release_on_pointer_exit
	gesture.pointer_inside = target != nil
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
		result.press_modifiers = modifiers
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
pointer_sample :: proc(gesture: ^Pointer_Gesture, position: [2]f32, timestamp: u64) {
	if timestamp == 0 {return}
	if gesture.last_sample_ns != 0 && timestamp > gesture.last_sample_ns {
		elapsed := timestamp - gesture.last_sample_ns
		if elapsed >= TOUCH_VEL_WINDOW_NS {
			gesture.velocity = {}
		} else if position != gesture.last_sample && elapsed >= 1_000_000 {
			gesture.velocity = (position - gesture.last_sample) * (1e9 / f32(elapsed))
		}
	}
	if gesture.last_sample_ns == 0 || position != gesture.last_sample || gesture.velocity == {} {
		gesture.last_sample, gesture.last_sample_ns = position, timestamp
	}
}

@(private)
route_pointer_up :: proc(interaction: ^Interaction, target_id: Element_ID) {
	gesture := &interaction.pointer_gesture
	gesture.last_clicked = {}
	if gesture.captured_target_id.id != 0 && !gesture.cancelled {
		held := !gesture.release_on_pointer_exit || gesture.pointer_inside
		clicked := held && gesture.captured_target_id == target_id
		if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
			if held {
				result.released = true
				result.release_velocity = gesture.velocity
			}
			if clicked {
				result.click_count = max(result.click_count, gesture.click_count)
				if gesture.activate_on_release {result.activated = true}
			}
		}
		if clicked {
			gesture.last_clicked = gesture.captured_target_id
			gesture.last_click_count = gesture.click_count
		}
	}
	gesture.captured_target_id = {}
	gesture.anchor = {}
}

@(private)
is_target_in_scope :: proc(interaction: ^Interaction, target: ^Interaction_Target) -> bool {
	return interaction.active_scope_id.id == 0 || target.scope == interaction.active_scope_id
}

begin_focus_scope :: proc(id: ID, ctx: ^Context = nil, z_index: i32 = 0) -> Focus_Scope {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	if state.interaction.active_scope_id.id == 0 && state.interaction.focus_before_scope.id == 0 {
		state.interaction.focus_before_scope = state.interaction.focus.id
	}
	scope := Focus_Scope{
		previous        = state.interaction.registration_scope_id,
		previous_active = state.interaction.active_scope_id,
		previous_z      = state.interaction.active_scope_z,
		id              = element,
		z               = z_index,
	}
	found := false
	for &entry in state.interaction.focus_scope_returns[:state.interaction.focus_scope_return_count] {
		if entry.id == element {found = true; break}
	}
	if !found && state.interaction.focus_scope_return_count < len(state.interaction.focus_scope_returns) {
		state.interaction.focus_scope_returns[state.interaction.focus_scope_return_count] = {element, scope.previous_active, state.interaction.focus.id}
		state.interaction.focus_scope_return_count += 1
	}
	state.interaction.registration_scope_id = element
	if state.interaction.active_scope_id.id == 0 || z_index >= state.interaction.active_scope_z {
		state.interaction.active_scope_id = element
		state.interaction.active_scope_z = z_index
	}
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
focus_step :: proc(interaction: ^Interaction, modifiers: Modifiers, anchor: Element_ID = {}) {
	if len(interaction.targets) == 0 {return}
	candidate_count := len(interaction.targets)
	step := .Shift in modifiers ? -1 : 1
	previous := interaction.focus.id
	index := get_target_index(interaction, anchor.id != 0 ? anchor : previous)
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
	if entry.disabled || !is_target_in_scope(interaction, entry) {
		gesture := &interaction.pointer_gesture
		if gesture.captured_target_id == entry.id && !gesture.cancelled {
			gesture.captured_target_id = {}
			gesture.anchor = {}
			gesture.cancelled = true
			return Response{released = true}
		}
		return {}
	}
	hw := ancestor_chain_contains(interaction.hovered_ancestors[:interaction.hovered_ancestor_count], entry.id.id)
	fw := interaction.focus.visible && ancestor_chain_contains(interaction.focused_ancestors[:interaction.focused_ancestor_count], entry.id.id)
	return get_resolved_response(interaction, entry.id, hw, fw)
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

@(private)
get_target_index :: proc(interaction: ^Interaction, id: Element_ID) -> int {
	index, found := interaction.target_index_by_id[id]
	return found ? index : -1
}

@(private)
input_targets_reconcile :: proc(interaction: ^Interaction, previous_scope: Element_ID = {}) {
	if previous_scope.id == 0 && interaction.active_scope_id.id != 0 && interaction.focus_before_scope.id == 0 {
		interaction.focus_before_scope = interaction.focus.id
	}

	focus := &interaction.focus
	if previous_scope.id != 0 && previous_scope != interaction.active_scope_id {
		for entry, idx in interaction.focus_scope_returns[:interaction.focus_scope_return_count] {
			if entry.id != previous_scope || entry.parent != interaction.active_scope_id {continue}
			index := get_target_index(interaction, entry.focus)
			if index >= 0 {
				target := &interaction.targets[index]
				if !target.disabled && !target.pointer_only && is_target_in_scope(interaction, target) {
					focus^ = {id = entry.focus, visible = focus.visible}
				}
			}
			last := interaction.focus_scope_return_count - 1
			interaction.focus_scope_returns[idx] = interaction.focus_scope_returns[last]
			interaction.focus_scope_return_count = last
			if interaction.active_scope_id.id == 0 {interaction.focus_before_scope = {}}
			break
		}
	}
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
		restore := interaction.focus_before_scope
		for entry in interaction.focus_scope_returns[:interaction.focus_scope_return_count] {
			if entry.id == previous_scope {restore = entry.focus; break}
		}
		if restore.id != 0 {
			index := get_target_index(interaction, restore)
			if index >= 0 {
				target := &interaction.targets[index]
				if !target.disabled && !target.pointer_only {
					focus^ = {id = restore, visible = focus.visible}
				}
			}
			if previous_scope == interaction.focus_before_scope {interaction.focus_before_scope = {}}
		}
	}

	if focus.id.id != 0 {
		index := get_target_index(interaction, focus.id)
		if index < 0 || interaction.targets[index].disabled || !is_target_in_scope(interaction, &interaction.targets[index]) {
			focus^ = {}
		}
	}

	if previous_scope != interaction.active_scope_id {
		for event in interaction.input.events {
			if !event.consumed || event.target != previous_scope || event.resume_tab_from.id == 0 {continue}
			index := get_target_index(interaction, event.resume_tab_from)
			if index >= 0 && is_target_in_scope(interaction, &interaction.targets[index]) {
				focus_step(interaction, event.modifiers, event.resume_tab_from)
			}
			break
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
	for btn in Mouse_Button {
		held_id := gesture.button_press_targets[btn]
		if held_id.id == 0 {continue}
		index := get_target_index(interaction, held_id)
		if index < 0 || interaction.targets[index].disabled || !is_target_in_scope(interaction, &interaction.targets[index]) {
			gesture.button_press_targets[btn] = {}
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

@(private)
collect_ancestor_chain :: proc(state: ^State, leaf: Element_ID, out: ^[32]u64) -> int {
	if state == nil || leaf.id == 0 {return 0}
	cur := state.layout.completed.indices[leaf.id]
	count: int
	for count < len(out) && cur > 0 && cur < len(state.layout.completed.elements) {
		elem := &state.layout.completed.elements[cur]
		out[count] = elem.id
		count += 1
		cur = elem.parent
	}
	return count
}

@(private)
update_interaction_ancestors :: proc(state: ^State) {
	if state == nil {return}
	interaction := &state.interaction
	interaction.hovered_ancestor_count = collect_ancestor_chain(state, interaction.hovered_target_id, &interaction.hovered_ancestors)
	interaction.focused_ancestor_count = interaction.focus.visible ? collect_ancestor_chain(state, interaction.focus.id, &interaction.focused_ancestors) : 0
}

@(private)
ancestor_chain_contains :: #force_inline proc(chain: []u64, id: u64) -> bool {
	if id == 0 {return false}
	for entry in chain {
		if entry == id {return true}
	}
	return false
}

@(private)
is_element_descendant :: proc(state: ^State, leaf, ancestor: Element_ID) -> bool {
	if state == nil || leaf.id == 0 || ancestor.id == 0 {return false}
	if leaf == ancestor {return true}
	interaction := &state.interaction
	if leaf == interaction.hovered_target_id {
		return ancestor_chain_contains(interaction.hovered_ancestors[:interaction.hovered_ancestor_count], ancestor.id)
	}
	if interaction.focus.visible && leaf == interaction.focus.id {
		return ancestor_chain_contains(interaction.focused_ancestors[:interaction.focused_ancestor_count], ancestor.id)
	}
	cur := state.layout.completed.indices[leaf.id]
	for _ in 0 ..< 256 {
		if cur <= 0 || cur >= len(state.layout.completed.elements) {return false}
		elem := &state.layout.completed.elements[cur]
		if elem.id == ancestor.id {return true}
		cur = elem.parent
	}
	return false
}

@(private)
get_resolved_response :: proc(
	interaction: ^Interaction,
	id: Element_ID,
	hovered_within := false,
	focused_within := false,
) -> Response {
	if id.id == 0 {return {}}
	result := interaction.results[id]
	captured := interaction.input.pointer.down && interaction.pointer_gesture.captured_target_id == id && !interaction.pointer_gesture.cancelled
	dragging := captured || result.capture_active
	pointer_pos := result.capture_active ? result.capture_position : interaction.input.pointer.position
	origin := result.capture_active ? result.press_origin : (captured ? interaction.pointer_gesture.origin : [2]f32{})
	hovered := interaction.hovered_target_id == id
	focused := interaction.focus.visible && interaction.focus.id == id
	middle_held := interaction.pointer_gesture.button_press_targets[.Middle] == id
	return {
		hovered            = hovered,
		hovered_within     = hovered || hovered_within,
		pressed            = result.press_count != 0,
		activated          = result.activated,
		cancelled          = result.cancelled,
		released           = result.released,
		release_velocity   = result.release_velocity,
		held               = (captured && hovered && !interaction.pointer_gesture.cancelled) ||
			interaction.touch_held_target_id == id ||
			keyboard_activation_held(&interaction.focus, id),
		focused            = focused,
		focused_within     = focused || focused_within,
		captured           = captured,
		dragging           = dragging,
		long_pressed       = result.long_pressed,
		secondary_pressed  = result.secondary_pressed,
		secondary_clicked  = result.secondary_clicked,
		middle_pressed     = result.middle_pressed,
		middle_clicked     = result.middle_clicked,
		middle_held        = middle_held,
		middle_released    = result.middle_released,
		middle_origin      = result.middle_origin,
		middle_position    = middle_held ? interaction.pointer_gesture.middle_position : result.middle_position,
		wheel_delta        = result.wheel_delta,
		wheel_modifiers    = result.wheel_modifiers,
		press_count        = result.press_count,
		click_count        = result.click_count,
		press_modifiers    = result.press_modifiers,
		press_pointer_kind = result.press_pointer_kind,
		pinch_scale        = result.pinch_scale,
		press_origin       = origin,
		pointer_position   = pointer_pos,
	}
}

set_capture_anchor :: proc(anchor: [2]f32, id: ID = {}, ctx: ^Context = nil) {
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
	pre_open := frame_lookup(&state.layout.building, state.layout.open, id) == 0
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	index := get_target_index(&state.interaction, {element.id})
	if index >= 0 {
		target := &state.interaction.targets[index]
		if target.disabled || !is_target_in_scope(&state.interaction, target) {return {}}
	}
	elem_id := Element_ID{element.id}
	interaction := &state.interaction
	hw := ancestor_chain_contains(interaction.hovered_ancestors[:interaction.hovered_ancestor_count], elem_id.id)
	fw := interaction.focus.visible && ancestor_chain_contains(interaction.focused_ancestors[:interaction.focused_ancestor_count], elem_id.id)
	resp := get_resolved_response(interaction, elem_id, hw, fw)
	// When read BEFORE the element is opened this frame, the caller can apply the new drag
	// coordinates before configuring the box, so no redundant follow-up frame is needed.
	if pre_open && resp.captured && resp.dragging && state.captured_move_followup == .Pending {
		state.captured_move_followup = .Settled
	}
	return resp
}

@(private = "file")
Drag_Position_State :: struct {
	grab_offset: [2]f32,
	active:      bool,
}

// Zero-lag drag helper: call BEFORE box()/rich_box() with the same ID.
// Tracks grab offset internally, updates pos^ on the exact same frame, optionally clamps
// to [min_pos, max_pos], and settles captured_move_followup for 0 queued frames.
drag_position :: proc(
	pos: ^[2]f32,
	id: ID,
	min_pos: Maybe([2]f32) = nil,
	max_pos: Maybe([2]f32) = nil,
	ctx: ^Context = nil,
) -> Response {
	state := get_context_state(ctx)
	if state == nil || pos == nil || !state.is_frame_open {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	if idx := get_target_index(&state.interaction, element); idx >= 0 {
		state.interaction.targets[idx].captures_touch_drag = true
	}
	resp := get_response(id, ctx)
	drag, _ := element_state(Drag_Position_State, element, ctx)
	if drag == nil {return resp}
	if resp.pressed && resp.captured {
		drag.grab_offset = pos^ - resp.press_origin
		drag.active = true
	}
	if resp.dragging && drag.active {
		next := resp.pointer_position + drag.grab_offset
		if lo, has_lo := min_pos.?; has_lo {
			next.x = max(next.x, lo.x)
			next.y = max(next.y, lo.y)
		}
		if hi, has_hi := max_pos.?; has_hi {
			next.x = min(next.x, hi.x)
			next.y = min(next.y, hi.y)
		}
		pos^ = next
		if state.captured_move_followup == .Pending {
			state.captured_move_followup = .Settled
		}
	} else if !resp.dragging {
		drag.active = false
	}
	return resp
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

get_focus :: proc(ctx: ^Context = nil) -> Element_ID {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.focus.id : {}
}

get_pointer_position :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.input.pointer.position : {}
}

set_cursor :: proc(cursor: Cursor_Kind, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	state.platform_output.cursor = cursor
	state.platform_output.custom_cursor = 0
}

get_cursor :: proc(ctx: ^Context = nil) -> Cursor_Kind {
	state := get_context_state(ctx)
	return state != nil ? state.platform_output.cursor : .Default
}

set_custom_cursor :: proc(cursor: Custom_Cursor, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	if cursor == 0 {
		state.platform_output.custom_cursor = 0
		return
	}
	if _, ok := custom_cursor_slot(&state.cursors, cursor); ok {
		state.platform_output.custom_cursor = cursor
	}
}

get_custom_cursor :: proc(ctx: ^Context = nil) -> Custom_Cursor {
	state := get_context_state(ctx)
	return state != nil ? state.platform_output.custom_cursor : 0
}

set_text_input_area :: proc(
	bounds: Bounds,
	cursor_x: f32,
	owner: Element_ID = {},
	ctx: ^Context = nil,
	input_kind: Text_Input_Kind = .Text,
	capitalization: Text_Capitalization = .Default,
	autocorrect: Maybe(bool) = nil,
	multiline := false,
	return_key: Text_Return_Key = .Default,
) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	state.platform_output.text_input = {
		active         = true,
		bounds         = bounds,
		cursor_x       = cursor_x,
		owner          = owner,
		input_kind     = input_kind,
		capitalization = capitalization,
		autocorrect    = autocorrect,
		multiline      = multiline,
		return_key     = return_key,
	}
}

// Touch gestures and momentum

TOUCH_SLOP_DP      :: 8.0
LONG_PRESS_NS      :: 450_000_000
DOUBLE_TAP_NS      :: 350_000_000
DOUBLE_TAP_MIN_NS  :: 40_000_000
DOUBLE_TAP_SLOP_DP :: 48.0
FLING_MIN_VELOCITY :: 60.0
FLING_MAX_VELOCITY :: 6000.0
FLING_FRICTION     :: 4.2
FLING_STOP_SPEED   :: 10.0
TOUCH_VEL_WINDOW_NS :: 100_000_000
TOUCH_VEL_SAMPLES  :: 8

Touch_Gesture_Phase :: enum u8 {
	Idle,
	Pending_Tap,
	Touch_Track,
	Control_Drag,
	Scroll_Drag,
	Long_Pressed,
}

@(private)
Touch_Velocity_Sample :: struct {
	pos:     [2]f32,
	time_ns: u64,
}

@(private)
Touch_Momentum :: struct {
	active:   bool,
	owner:    Element_ID,
	position: [2]f32,
	velocity: [2]f32,
}

@(private)
Touch_Elastic :: struct {
	owner: Element_ID,
	raw: [2]f32,
	motion: [2]Spring_F32,
	held: bool,
}

@(private)
TOUCH_MAX_FINGERS :: 8

@(private)
Touch_Finger_Slot :: struct {
	id:       u64,
	origin:   [2]f32,
	pos:      [2]f32,
	prev_pos: [2]f32,
	active:   bool,
}

Transform_Gesture_Result :: struct {
	active:   bool,
	pan:      [2]f32,
	zoom:     f32, // Multiplicative scale delta for this frame (1.0 = unchanged).
	rotation: f32, // Clockwise rotation delta in radians for this frame (0.0 = unchanged).
	centroid: [2]f32,
}

Touch_State :: struct {
	phase:                Touch_Gesture_Phase,
	active_finger:        u64,
	fingers:              [TOUCH_MAX_FINGERS]Touch_Finger_Slot,
	transform:            Transform_Gesture_Result,
	origin:               [2]f32,
	last_pos:             [2]f32,
	down_ns:              u64,
	target_id:            Element_ID,
	target_captures_drag: bool,
	target_drag_axis:     Touch_Drag_Axis,
	scroll_owner:         Element_ID,
	stopped_fling:        bool,
	last_tap_target:      Element_ID,
	last_tap_pos:         [2]f32,
	last_tap_ns:          u64,
	last_tap_count:       u8,
	samples:              [TOUCH_VEL_SAMPLES]Touch_Velocity_Sample,
	sample_count:         int,
	sample_head:          int,
	momentum:             Touch_Momentum,
	elastic:              Touch_Elastic,
}

@(private)
touch_reset :: proc(touch: ^Touch_State) {
	touch.phase = .Idle
	touch.active_finger = 0
	touch.target_id = {}
	touch.target_captures_drag = false
	touch.target_drag_axis = .Any
	touch.scroll_owner = {}
	touch.stopped_fling = false
	touch.sample_count = 0
	touch.sample_head = 0
}

@(private)
touch_record_sample :: proc(touch: ^Touch_State, pos: [2]f32, time_ns: u64) {
	touch.samples[touch.sample_head] = {pos = pos, time_ns = time_ns}
	touch.sample_head = (touch.sample_head + 1) % TOUCH_VEL_SAMPLES
	if touch.sample_count < TOUCH_VEL_SAMPLES {
		touch.sample_count += 1
	}
}

@(private)
touch_compute_velocity :: proc(touch: ^Touch_State, now_ns: u64) -> [2]f32 {
	if touch.sample_count < 2 {return {}}
	newest_idx := (touch.sample_head - 1 + TOUCH_VEL_SAMPLES) % TOUCH_VEL_SAMPLES
	newest := touch.samples[newest_idx]
	oldest := newest
	for i in 1 ..< touch.sample_count {
		idx := (newest_idx - i + TOUCH_VEL_SAMPLES) % TOUCH_VEL_SAMPLES
		cand := touch.samples[idx]
		if now_ns >= cand.time_ns && now_ns - cand.time_ns <= TOUCH_VEL_WINDOW_NS {
			oldest = cand
		} else {
			break
		}
	}
	dt_ns := newest.time_ns >= oldest.time_ns ? newest.time_ns - oldest.time_ns : 0
	if dt_ns == 0 {return {}}
	dt := f32(f64(dt_ns) / 1e9)
	if !(dt > 0.001) {return {}}
	vel := (newest.pos - oldest.pos) / dt
	speed := math.hypot(vel.x, vel.y)
	if speed > FLING_MAX_VELOCITY {
		vel *= FLING_MAX_VELOCITY / speed
	}
	return vel
}

@(private)
touch_active_finger_count :: proc(touch: ^Touch_State) -> int {
	count := 0
	for f in touch.fingers {
		if f.active {count += 1}
	}
	return count
}

@(private)
touch_upsert_finger :: proc(touch: ^Touch_State, finger_id: u64, pos: [2]f32, is_down: bool) {
	free_idx := -1
	for &f, i in touch.fingers {
		if f.active && f.id == finger_id {
			f.prev_pos = f.pos
			f.pos = pos
			return
		}
		if !f.active && free_idx < 0 {free_idx = i}
	}
	if is_down && free_idx >= 0 {
		touch.fingers[free_idx] = {
			id       = finger_id,
			origin   = pos,
			pos      = pos,
			prev_pos = pos,
			active   = true,
		}
	}
}

@(private)
touch_remove_finger :: proc(touch: ^Touch_State, finger_id: u64) {
	for &f in touch.fingers {
		if f.active && (finger_id == 0 || f.id == finger_id) {
			f = {}
		}
	}
}

@(private)
touch_update_multitouch_transform :: proc(touch: ^Touch_State) {
	idx0, idx1 := -1, -1
	for f, i in touch.fingers {
		if !f.active {continue}
		if idx0 < 0 {
			idx0 = i
		} else if idx1 < 0 {
			idx1 = i
			break
		}
	}
	if idx0 < 0 || idx1 < 0 {return}
	f0 := &touch.fingers[idx0]
	f1 := &touch.fingers[idx1]

	prev_c := (f0.prev_pos + f1.prev_pos) * 0.5
	cur_c := (f0.pos + f1.pos) * 0.5
	pan_d := cur_c - prev_c

	prev_v := f1.prev_pos - f0.prev_pos
	cur_v := f1.pos - f0.pos
	prev_dist := math.hypot(prev_v.x, prev_v.y)
	cur_dist := math.hypot(cur_v.x, cur_v.y)
	zoom_d := f32(1.0)
	if prev_dist > 1.0 && cur_dist > 1.0 {
		zoom_d = clamp(cur_dist / prev_dist, f32(0.1), f32(10.0))
	}

	rot_d := f32(0.0)
	if prev_dist > 1.0 && cur_dist > 1.0 {
		prev_ang := math.atan2(prev_v.y, prev_v.x)
		cur_ang := math.atan2(cur_v.y, cur_v.x)
		rot_d = cur_ang - prev_ang
		for rot_d > math.PI {rot_d -= math.TAU}
		for rot_d < -math.PI {rot_d += math.TAU}
	}

	touch.transform.active = true
	touch.transform.centroid = cur_c
	touch.transform.pan += pan_d
	if touch.transform.zoom <= 0 {touch.transform.zoom = 1}
	touch.transform.zoom *= zoom_d
	touch.transform.rotation += rot_d

	// Advance prev_pos after consuming delta so moving finger 0 then finger 1 accumulates cleanly.
	f0.prev_pos = f0.pos
	f1.prev_pos = f1.pos
}

@(private)
find_drag_intercept_ancestor :: proc(state: ^State, child_id: Element_ID) -> (Element_ID, ^Interaction_Target) {
	if state == nil || child_id.id == 0 {return {}, nil}
	el_idx := state.layout.completed.indices[child_id.id]
	if el_idx <= 0 || el_idx >= len(state.layout.completed.elements) {return {}, nil}
	cur := state.layout.completed.elements[el_idx].parent
	for cur > 0 && cur < len(state.layout.completed.elements) {
		anc_id := Element_ID{state.layout.completed.elements[cur].id}
		if ti := get_target_index(&state.interaction, anc_id); ti >= 0 {
			target := &state.interaction.targets[ti]
			if !target.disabled && target.intercept_drag && is_target_in_scope(&state.interaction, target) {
				return anc_id, target
			}
		}
		cur = state.layout.completed.elements[cur].parent
	}
	return {}, nil
}

// Jetpack Compose detectTransformGestures parity: returns per-frame multi-touch
// 2-finger pan, zoom, and rotation deltas (plus laptop trackpad pinch zoom) when
// active inside `id` (or globally when `id == {}`).
transform_gesture :: proc(id: ID = {}, ctx: ^Context = nil) -> Transform_Gesture_Result {
	state := get_context_state(ctx)
	if state == nil {return {zoom = 1}}
	tf := state.touch.transform
	if !tf.active {return {zoom = 1}}
	if id != {} {
		b, ok := previous_bounds(id, ctx)
		if !ok {return {zoom = 1}}
		if tf.centroid.x < b.x || tf.centroid.x > b.x + b.width ||
		   tf.centroid.y < b.y || tf.centroid.y > b.y + b.height {
			return {zoom = 1}
		}
	}
	if tf.zoom <= 0 {tf.zoom = 1}
	return tf
}

@(private)
touch_handle_down :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.hovered_target_id = {}

	touch_upsert_finger(touch, finger_id, pos, true)
	if touch_active_finger_count(touch) >= 2 {
		// Multi-touch transform gesture: cancel any single-finger pending tap/drag cleanly.
		if touch.phase != .Idle {
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			touch_reset(touch)
		}
		touch_update_multitouch_transform(touch)
		state.redraw_frames = max(state.redraw_frames, 1)
		return
	}

	if touch.phase != .Idle && touch.active_finger != finger_id {
		return
	}

	stopped_fling := false
	if touch.momentum.active {
		if math.hypot(touch.momentum.velocity.x, touch.momentum.velocity.y) >= FLING_MIN_VELOCITY {
			stopped_fling = true
		}
		touch.momentum = {}
	}

	target_id, entry := get_target_at_pointer(state, pos)
	touch_reset(touch)
	touch.phase = .Pending_Tap
	touch.active_finger = finger_id
	touch.origin = pos
	touch.last_pos = pos
	touch.down_ns = now_ns
	touch.target_id = target_id
	touch.target_captures_drag = entry != nil && entry.captures_touch_drag
	if entry != nil {touch.target_drag_axis = entry.touch_drag_axis}
	if clip := scroll_target_clip(state, pos); clip != 0 {
		touch.scroll_owner = {state.layout.completed.clips[clip].element_id}
	}
	if touch.elastic.owner == touch.scroll_owner && touch.scroll_owner.id != 0 {
		if element := completed_element(&state.layout, touch.scroll_owner.id); element != nil && .Scroll_Elastic in element.flags {
			for &spring, axis in touch.elastic.motion {
				touch.elastic.raw[axis] = rubber_inverse(spring.value, element.scroll.viewport[axis])
				spring.velocity = 0
			}
			touch.elastic.held = true
			stopped_fling = true
		}
	}
	touch.stopped_fling = stopped_fling
	if !stopped_fling && target_id.id != 0 {
		interaction.touch_held_target_id = target_id
		interaction.hovered_target_id = target_id
		if !touch.target_captures_drag {
			if result := get_or_add_result(interaction, target_id); result != nil {
				result.press_count = max(result.press_count, 1)
				result.press_pointer_kind = .Touch
				result.press_origin = pos
			}
		}
	} else {
		interaction.touch_held_target_id = {}
		interaction.hovered_target_id = {}
	}
	touch_record_sample(touch, pos, now_ns)
	state.redraw_frames = max(state.redraw_frames, 1)
	request_frame_at(state, now_ns + LONG_PRESS_NS)
}

@(private)
touch_handle_move :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	touch_upsert_finger(touch, finger_id, pos, false)
	if touch_active_finger_count(touch) >= 2 {
		touch_update_multitouch_transform(touch)
		state.redraw_frames = max(state.redraw_frames, 1)
		return
	}
	if touch.phase == .Idle || touch.active_finger != finger_id {return}
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.hovered_target_id = {}
	touch_record_sample(touch, pos, now_ns)

	switch touch.phase {
	case .Idle:
		return

	case .Pending_Tap:
		delta := pos - touch.origin
		if math.hypot(delta.x, delta.y) < TOUCH_SLOP_DP {
			current_id, _ := get_target_at_pointer(state, pos)
			interaction.hovered_target_id = current_id
			if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
				interaction.touch_held_target_id = touch.target_id
			} else {
				interaction.touch_held_target_id = {}
			}
			touch.last_pos = pos
			state.redraw_frames = max(state.redraw_frames, 1)
			return
		}
		touch.last_tap_target = {}
		if touch_control_claims_drag(state, delta) {
			touch.phase = .Control_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			interaction.input.pointer.down = true
			index := get_target_index(interaction, touch.target_id)
			entry := index >= 0 ? &interaction.targets[index] : nil
			route_pointer_down(interaction, touch.target_id, entry, touch.origin, 1)
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = interaction.pointer_gesture.anchor
			}
		} else if anc_id, anc := find_drag_intercept_ancestor(state, touch.target_id); anc != nil &&
		          math.hypot(delta.x, delta.y) >= (anc.drag_slop > 0 ? anc.drag_slop : TOUCH_SLOP_DP) {
			// Parent intercept_drag steals touch drag from child button/card and cancels child press.
			if child_res := get_or_add_result(interaction, touch.target_id); child_res != nil {
				child_res.cancelled = true
				child_res.capture_active = false
			}
			touch.phase = .Control_Drag
			touch.target_id = anc_id
			touch.target_captures_drag = true
			touch.target_drag_axis = anc.touch_drag_axis
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			interaction.input.pointer.down = true
			route_pointer_down(interaction, anc_id, anc, pos, 1)
			if result := get_or_add_result(interaction, anc_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = pos
				result.capture_position = pos
				result.capture_anchor = interaction.pointer_gesture.anchor
			}
		} else if touch.scroll_owner.id != 0 {
			touch.phase = .Scroll_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			touch_scroll_drag(state, -delta)
			state.redraw_frames = max(state.redraw_frames, 1)
		} else {
			touch.phase = .Touch_Track
			current_id, _ := get_target_at_pointer(state, pos)
			interaction.hovered_target_id = current_id
			if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
				interaction.touch_held_target_id = touch.target_id
			} else {
				interaction.touch_held_target_id = {}
			}
			state.redraw_frames = max(state.redraw_frames, 1)
		}

	case .Touch_Track:
		current_id, _ := get_target_at_pointer(state, pos)
		interaction.hovered_target_id = current_id
		if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
			interaction.touch_held_target_id = touch.target_id
		} else {
			interaction.touch_held_target_id = {}
		}
		state.redraw_frames = max(state.redraw_frames, 1)

	case .Control_Drag:
		gesture := &interaction.pointer_gesture
		if gesture.captured_target_id.id != 0 && !gesture.cancelled {
			if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = gesture.origin
				result.capture_position = pos
				result.capture_anchor = gesture.anchor
			}
		}
		state.redraw_frames = max(state.redraw_frames, 1)

	case .Scroll_Drag:
		touch_scroll_drag(state, touch.last_pos - pos)
		state.redraw_frames = max(state.redraw_frames, 1)

	case .Long_Pressed:
		if touch.target_captures_drag && touch.target_id.id != 0 {
			touch.phase = .Control_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			interaction.input.pointer.down = true
			index := get_target_index(interaction, touch.target_id)
			entry := index >= 0 ? &interaction.targets[index] : nil
			route_pointer_down(interaction, touch.target_id, entry, touch.origin, 1)
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = interaction.pointer_gesture.anchor
			}
		} else if touch.target_id.id != 0 {
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = touch.origin
			}
		}
	}
	touch.last_pos = pos
}

@(private)
touch_control_claims_drag :: proc(state: ^State, delta: [2]f32) -> bool {
	touch := &state.touch
	if !touch.target_captures_drag || touch.target_id.id == 0 {return false}
	axis := abs(delta.x) >= abs(delta.y) ? Touch_Drag_Axis.Horizontal : .Vertical
	if touch.target_drag_axis == .Any || touch.target_drag_axis == axis {return true}
	clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
	clips := state.layout.completed.clips
	for clip != 0 && u64(clip) < u64(len(clips)) {
		_, limit := scroll_geometry(completed_element(&state.layout, clips[clip].element_id))
		if (axis == .Horizontal ? limit.x : limit.y) > 0 {return false}
		if clips[clip].parent_index >= clip {break}
		clip = clips[clip].parent_index
	}
	return true
}

@(private)
touch_handle_up :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	touch_remove_finger(touch, finger_id)
	if touch.phase == .Idle || touch.active_finger != finger_id {return}
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.input.pointer.down = false
	interaction.hovered_target_id = {}
	touch_record_sample(touch, pos, now_ns)

	switch touch.phase {
	case .Idle:

	case .Pending_Tap, .Touch_Track:
		if !touch.stopped_fling {
			target_id, entry := get_target_at_pointer(state, pos)
			if target_id == touch.target_id && target_id.id != 0 {
				click_count: u8 = 1
				if touch.target_id.id != 0 &&
				   touch.target_id == touch.last_tap_target &&
				   touch.down_ns >= touch.last_tap_ns &&
				   touch.down_ns - touch.last_tap_ns >= DOUBLE_TAP_MIN_NS &&
				   touch.down_ns - touch.last_tap_ns <= DOUBLE_TAP_NS &&
				   math.hypot(pos.x - touch.last_tap_pos.x, pos.y - touch.last_tap_pos.y) <= DOUBLE_TAP_SLOP_DP {
					click_count = min(touch.last_tap_count + 1, 3)
				}
				prev_press_count: u8
				if !touch.target_captures_drag {
					if existing, ok := interaction.results[target_id]; ok {
						prev_press_count = existing.press_count
					}
				}
				route_pointer_down(interaction, target_id, entry, touch.origin, click_count)
				if target_id.id != 0 {
					if result := get_or_add_result(interaction, target_id); result != nil {
						is_text := entry != nil && entry.text_input
						if !touch.target_captures_drag && !is_text && click_count == 1 {
							result.press_count = prev_press_count
						} else {
							result.press_count = click_count
						}
						result.press_pointer_kind = .Touch
					}
				}
				route_pointer_up(interaction, target_id)
				if target_id.id != 0 {
					touch.last_tap_target = target_id
					touch.last_tap_pos = pos
					touch.last_tap_ns = now_ns
					touch.last_tap_count = click_count
				} else {
					touch.last_tap_target = {}
					touch.last_tap_count = 0
				}
			} else if target_id == touch.target_id && target_id.id == 0 {
				// Tapping empty background blurs any focused text input and dismisses the soft keyboard.
				route_pointer_down(interaction, {}, nil, touch.origin, 1)
				route_pointer_up(interaction, {})
				touch.last_tap_target = {}
				touch.last_tap_count = 0
			}
		}

	case .Control_Drag:
		gesture := &interaction.pointer_gesture
		if gesture.captured_target_id.id != 0 && !gesture.cancelled {
			if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = gesture.origin
				result.capture_position = pos
				result.capture_anchor = gesture.anchor
			}
		}
		state.redraw_frames = max(state.redraw_frames, 1)
		target_id, _ := get_target_at_pointer(state, pos)
		gesture.velocity = touch_compute_velocity(touch, now_ns)
		route_pointer_up(interaction, target_id)

	case .Scroll_Drag:
		touch_scroll_drag(state, touch.last_pos - pos)
		vel := -touch_compute_velocity(touch, now_ns)
		clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
		if !touch.elastic.held && !state.metrics.reduced_motion && math.hypot(vel.x, vel.y) >= FLING_MIN_VELOCITY && clip != 0 {
			vel = scroll_dispatch(&state.layout, clip, touch.origin, vel, .Momentum, .Pre_Fling)
			touch.momentum = {
				active   = vel != {},
				owner    = touch.scroll_owner,
				position = touch.origin,
				velocity = vel,
			}
			request_frame(state.ctx)
		}

	case .Long_Pressed:
	}
	interaction.touch_held_target_id = {}
	interaction.hovered_target_id = {}
	touch.elastic.held = false
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
}

@(private)
touch_scroll_drag :: proc(state: ^State, delta: [2]f32) {
	touch := &state.touch
	clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
	if clip == 0 {return}
	element := completed_element(&state.layout, touch.scroll_owner.id)
	elastic := &touch.elastic
	enabled := .Scroll_Elastic in element.flags && !state.metrics.reduced_motion
	input := delta
	if enabled && elastic.owner == touch.scroll_owner {
		for raw, axis in elastic.raw {
			if raw*input[axis] < 0 {
				used := clamp(input[axis], min(0, -raw), max(0, -raw))
				elastic.raw[axis] += used
				input[axis] -= used
			}
		}
	}
	left := scroll_dispatch(&state.layout, clip, touch.origin, input, .Touch)
	if !enabled {return}
	if elastic.owner != touch.scroll_owner {
		if left == {} {return}
		elastic^ = {owner = touch.scroll_owner}
	}
	elastic.held = true
	_, limit := scroll_geometry(element)
	for &spring, axis in elastic.motion {
		if limit[axis] <= 0 {
			elastic.raw[axis] = 0
		} else {
			elastic.raw[axis] += left[axis]
		}
		spring = {value = rubber_distance(elastic.raw[axis], element.scroll.viewport[axis])}
	}
	if elastic.raw == {} {elastic^ = {}}
}

@(private)
rubber_distance :: proc(raw, size: f32) -> f32 {
	if size <= 0 {return 0}
	x := abs(raw) * 0.55
	return math.sign(raw) * size * (x / (size + x))
}

@(private)
rubber_inverse :: proc(distance, size: f32) -> f32 {
	if size <= 0 {return 0}
	x := min(abs(distance), size * 0.999)
	return math.sign(distance) * size * x / (0.55 * (size - x))
}

@(private)
touch_elastic_tick :: proc(state: ^State, dt: f32) {
	elastic := &state.touch.elastic
	if elastic.owner.id == 0 {return}
	element := completed_element(&state.layout, elastic.owner.id)
	if element == nil || .Scroll_Elastic not_in element.flags || state.metrics.reduced_motion {
		elastic^ = {}
		return
	}
	if elastic.held {return}
	settled := true
	for &motion in elastic.motion {
		settled &= step_spring(&motion, 0, dt, {duration = 0.45, effect = true})
	}
	if settled {
		elastic^ = {}
	} else {
		request_frame(state.ctx)
	}
}

@(private)
touch_handle_cancel :: proc(state: ^State, finger_id: u64) {
	if state == nil {return}
	touch := &state.touch
	touch_remove_finger(touch, finger_id)
	if touch.phase == .Idle || (finger_id != 0 && touch.active_finger != finger_id) {return}
	interaction := &state.interaction
	interaction.input.pointer.down = false
	interaction.touch_held_target_id = {}
	interaction.hovered_target_id = {}
	if touch.phase == .Control_Drag || touch.phase == .Long_Pressed {
		interaction.pointer_gesture.captured_target_id = {}
		interaction.pointer_gesture.cancelled = true
		interaction.pointer_gesture.anchor = {}
	}
	state.text_edit.long_press_dragging = false
	state.text_edit.handle_drag_active = false
	touch.elastic.held = false
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
}

@(private)
touch_handle_pinch :: proc(state: ^State, pos: [2]f32, scale: f32) {
	if state == nil || !(scale > 0) || !is_finite_f32(scale) {return}
	state.touch.transform.active = true
	state.touch.transform.centroid = pos
	if state.touch.transform.zoom <= 0 {state.touch.transform.zoom = 1}
	state.touch.transform.zoom *= scale
	target_id, _ := get_target_at_pointer(state, pos)
	if target_id.id == 0 {
		target_id = state.interaction.focus.id
	}
	if target_id.id == 0 {return}
	if state.touch.phase == .Pending_Tap || state.touch.phase == .Touch_Track {
		touch_handle_cancel(state, 0)
		state.touch.last_tap_target = {}
	}
	if result := get_or_add_result(&state.interaction, target_id); result != nil {
		result.pinch_scale = result.pinch_scale > 0 ? result.pinch_scale * scale : scale
		result.press_pointer_kind = .Touch
	}
}

@(private)
touch_tick :: proc(state: ^State, now_ns: u64, dt: f32) {
	if state == nil {return}
	touch_elastic_tick(state, dt)
	touch := &state.touch
	if touch.phase == .Pending_Tap {
		deadline := touch.down_ns + LONG_PRESS_NS
		if now_ns >= deadline {
			touch.phase = .Long_Pressed
			if touch.target_id.id != 0 {
				if result := get_or_add_result(&state.interaction, touch.target_id); result != nil {
					result.long_pressed = true
					result.press_pointer_kind = .Touch
				}
			}
			_ = trigger_haptic(.Long_Press, state.ctx)
			state.redraw_frames = max(state.redraw_frames, 1)
		} else {
			request_frame_at(state, deadline)
		}
	} else if touch.phase == .Long_Pressed && !touch.target_captures_drag && touch.target_id.id != 0 {
		if result := get_or_add_result(&state.interaction, touch.target_id); result != nil {
			result.press_pointer_kind = .Touch
			result.capture_active = true
			result.press_origin = touch.origin
			result.capture_position = touch.last_pos
			result.capture_anchor = touch.origin
		}
	}

	if touch.momentum.active {
		clip := scroll_clip_for_owner(&state.layout, touch.momentum.owner)
		if clip == 0 || state.metrics.reduced_motion {
			touch.momentum = {}
			return
		}
		if dt > 0 {
			decay := math.exp(-FLING_FRICTION * dt)
			disp := touch.momentum.velocity * ((1.0 - decay) / FLING_FRICTION)
			touch.momentum.velocity *= decay
			left := scroll_dispatch(&state.layout, clip, touch.momentum.position, disp, .Momentum)
			left_velocity: [2]f32
			for axis in 0 ..< 2 {
				if abs(left[axis]) > 0.0005 {
					left_velocity[axis] = touch.momentum.velocity[axis]
					touch.momentum.velocity[axis] = 0
				}
			}
			_ = scroll_dispatch(&state.layout, clip, touch.momentum.position, left_velocity, .Momentum, .Post_Fling)
		}
		if math.hypot(touch.momentum.velocity.x, touch.momentum.velocity.y) < FLING_STOP_SPEED {
			touch.momentum = {}
		} else {
			state.redraw_frames = max(state.redraw_frames, 1)
		}
	}
}

// Nested scroll routing

Scroll_Source :: enum {Wheel, Touch, Momentum}

Nested_Scroll_Phase :: enum {Pre_Scroll, Post_Scroll, Pre_Fling, Post_Fling}

Nested_Scroll_Event :: struct {
	phase: Nested_Scroll_Phase,
	source: Scroll_Source,
	// Positive components increase the scroll offset. Scroll events use
	// logical units and fling events use logical units per second.
	available, consumed: [2]f32,
}

Nested_Scroll_Connection :: struct {
	// Return the amount consumed. The callback and user_data must remain valid
	// while the completed frame is used for input. Do not declare UI here.
	consume: proc(event: Nested_Scroll_Event, user_data: rawptr) -> [2]f32,
	user_data: rawptr,
}

@(private)
Scroll_Route_Entry :: struct {
	element: ^Element,
	axes:    [2]bool,
}

@(private)
scroll_offer :: proc(frame: ^Element_Frame, entry: Scroll_Route_Entry, phase: Nested_Scroll_Phase, source: Scroll_Source, input, remaining: [2]f32) -> [2]f32 {
	ex := element_extras(frame, entry.element)
	if ex == nil {return remaining}
	connection := ex.nested_scroll
	if connection.consume == nil {return remaining}
	available := remaining
	for axis in 0 ..< 2 {
		if !entry.axes[axis] {available[axis] = 0}
	}
	if available == {} {return remaining}
	used := connection.consume({phase, source, available, input - remaining}, connection.user_data)
	result := remaining
	for amount, axis in used {
		if entry.axes[axis] && is_finite_f32(amount) {
			result[axis] -= clamp(amount, min(available[axis], 0), max(available[axis], 0))
		}
	}
	return result
}

// Resolve the current clip after layout changes rather than retaining a clip
// index from the frame in which the gesture began.
@(private)
scroll_clip_for_owner :: proc(layout: ^Layout, owner: Element_ID) -> u32 {
	if element := completed_element(layout, owner.id); element != nil && element.scroll.found {
		return element.clip_index
	}
	return 0
}

@(private)
scroll_dispatch :: proc(
	layout: ^Layout, clip: u32, position: [2]f32, delta: [2]f32, source: Scroll_Source,
	phase: Nested_Scroll_Phase = .Pre_Scroll,
) -> [2]f32 {
	clips := layout.completed.clips[:]
	if clip == 0 || u64(clip) >= u64(len(clips)) || delta == {} || !is_finite_vec2(delta) {return delta}

	// Most scrolls only visit one viewport. Spill only for deep nesting.
	local: [8]Scroll_Route_Entry
	route := local[:0]
	spill: [dynamic]Scroll_Route_Entry
	spill.allocator = context.allocator
	defer delete(spill)
	axes := [2]bool{delta.x != 0, delta.y != 0}
	for current := clip; current > 0 && (axes.x || axes.y); {
		entry := clips[current]
		element := completed_element(layout, entry.element_id)
		if element != nil && element.scroll.found &&
		   (source != .Wheel || scroll_viewport_contains(clips, current, position)) {
			_, limit := scroll_geometry(element)
			active := [2]bool{axes.x && .X in element.rules.overflow, axes.y && .Y in element.rules.overflow}
			if active.x || active.y {
				candidate := Scroll_Route_Entry{element, active}
				if len(route) < len(local) {
					route = local[:len(route)+1]
					route[len(route)-1] = candidate
				} else {
					if len(spill) == 0 {
						if _, err := append(&spill, ..route); err != nil {return delta}
					}
					if _, err := append(&spill, candidate); err != nil {return delta}
					route = spill[:]
				}
			}
			if .Scroll_Handoff not_in element.flags {
				for axis in 0 ..< 2 {
					if limit[axis] > 0 {axes[axis] = false}
				}
			}
		}
		if entry.parent_index >= current {break}
		current = entry.parent_index
	}
	if len(route) == 0 {return delta}

	left := delta
	if phase != .Post_Fling {
		for index := len(route)-1; index > 0; index -= 1 {
			left = scroll_offer(&layout.completed, route[index], phase, source, delta, left)
		}
	}
	if phase == .Pre_Fling {return left}

	for entry, index in route {
		if index > 0 {
			post: Nested_Scroll_Phase = phase == .Post_Fling ? .Post_Fling : .Post_Scroll
			left = scroll_offer(&layout.completed, entry, post, source, delta, left)
		}
		if left == {} {break}
		if phase == .Post_Fling {continue}
		offset, limit := scroll_geometry(entry.element)
		for axis in 0 ..< 2 {
			if !entry.axes[axis] || limit[axis] <= 0 {continue}
			requested := offset[axis] + left[axis]
			next := clamp(requested, 0, limit[axis])
			offset[axis] = next
			left[axis] = requested - next
		}
	}
	return left
}

// Drag and drop

DRAG_START_DISTANCE :: 5.0

@(private)
Drag_State :: struct {
	active:           bool,
	source:           Element_ID,
	kind:             u32,
	payload:          [dynamic]u8,
	origin:           [2]f32,
	grab_offset:      [2]f32,
	position:         [2]f32,
	dropped:          bool,
	drop_position:    [2]f32,
	drop_consumed:    bool,
	preview_captured: bool,
}

Drag_Preview_Config :: struct {
	hotspot: [2]f32,
	opacity: Maybe(f32),
	z_index: i16,
}

Drag_Source_Result :: struct {
	dragging: bool,
}

Drop_Target_Result :: struct {
	hovered:  bool,
	dropped:  bool,
	payload:  []u8,
	position: [2]f32,
}

@(private)
dnd_state_init :: proc(dnd: ^Drag_State, allocator: mem.Allocator) {
	dnd.payload.allocator = allocator
}

@(private)
dnd_state_destroy :: proc(dnd: ^Drag_State) {
	delete(dnd.payload)
	dnd^ = {}
}

@(private)
dnd_clear :: proc(dnd: ^Drag_State) {
	dnd.active = false
	dnd.source = {}
	dnd.kind = 0
	clear(&dnd.payload)
	dnd.origin = {}
	dnd.grab_offset = {}
	dnd.position = {}
	dnd.dropped = false
	dnd.drop_position = {}
	dnd.drop_consumed = false
	dnd.preview_captured = false
}

@(private)
dnd_prepare_frame :: proc(state: ^State) {
	dnd := &state.dnd
	if dnd.dropped {
		dnd_clear(dnd)
		return
	}
	if !dnd.active {return}

	if !state.interaction.input.window_focused || state.interaction.pointer_gesture.cancelled {
		dnd_clear(dnd)
		return
	}
	for &event in state.interaction.input.events {
		if event.kind == .Key_Down && !event.consumed && event.key == .Escape {
			event.consumed = true
			state.interaction.pointer_gesture.cancelled = true
			dnd_clear(dnd)
			return
		}
	}

	dnd.position = state.interaction.input.pointer.position
	if !state.interaction.input.pointer.down {
		dnd.dropped = true
		dnd.drop_position = dnd.position
		dnd.drop_consumed = false
		state.redraw_frames = max(state.redraw_frames, 1)
	}
}

drag_source :: proc(kind: u32, payload: []u8, id: ID = {}, ctx: ^Context = nil) -> Drag_Source_Result {
	if kind == 0 {return {}}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}

	if idx := get_target_index(&state.interaction, element); idx >= 0 {
		state.interaction.targets[idx].captures_touch_drag = true
	}
	resp := get_response(element, ctx)
	dnd := &state.dnd
	if dnd.active && dnd.source == element {
		if !dnd.dropped {
			if dnd.position != resp.pointer_position {
				dnd.position = resp.pointer_position
			}
			return {dragging = true}
		}
		return {dragging = false}
	}

	if !dnd.active && resp.captured {
		delta := resp.pointer_position - resp.press_origin
		if math.hypot(delta.x, delta.y) >= DRAG_START_DISTANCE {
			clear(&dnd.payload)
			if len(payload) > 0 {
				if _, err := append(&dnd.payload, ..payload); err != nil {
					return {}
				}
			}
			dnd.active = true
			dnd.source = element
			dnd.kind = kind
			dnd.origin = resp.press_origin
			if b, has_b := previous_bounds(element, ctx); has_b {
				dnd.grab_offset = {
					clamp(resp.press_origin.x - b.x, 0, b.width),
					clamp(resp.press_origin.y - b.y, 0, b.height),
				}
			} else {
				dnd.grab_offset = {}
			}
			dnd.position = resp.pointer_position
			dnd.dropped = false
			dnd.drop_position = {}
			dnd.drop_consumed = false
			request_frame(ctx)
			return {dragging = true}
		}
	}
	return {}
}

@(private)
dnd_hit_element :: proc(state: ^State, element_id: Element_ID, position: [2]f32) -> bool {
	if state.layout.geometry_stale || element_id.id == 0 {return false}
	hits := pointer_hits(&state.layout, position)
	for element := next_pointer_hit(&hits); element != nil; element = next_pointer_hit(&hits) {
		if element.id == element_id.id {return true}
	}
	return false
}

drop_target :: proc(kind: u32, id: ID = {}, ctx: ^Context = nil) -> Drop_Target_Result {
	if kind == 0 {return {}}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	dnd := &state.dnd
	if !dnd.active || dnd.kind != kind {return {}}
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}

	pos := dnd.dropped ? dnd.drop_position : dnd.position
	if !dnd_hit_element(state, element, pos) {return {}}
	if dnd.dropped {
		if dnd.drop_consumed {return {}}
		dnd.drop_consumed = true
		return {
			dropped  = true,
			payload  = dnd.payload[:],
			position = pos,
		}
	}
	return {
		hovered  = true,
		position = pos,
	}
}

is_dragging :: proc(kind: u32 = 0, ctx: ^Context = nil) -> (active: bool, position: [2]f32, drag_kind: u32) {
	state := get_context_state(ctx)
	if state == nil {return false, {}, 0}
	dnd := &state.dnd
	if !dnd.active || dnd.dropped {return false, {}, 0}
	if kind != 0 && dnd.kind != kind {return false, {}, 0}
	return true, dnd.position, dnd.kind
}

@(deferred_in_out = drag_preview_end)
drag_preview :: proc(config: Drag_Preview_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_drag_preview(config, id, ctx).render_children
}

@(private)
drag_preview_end :: proc(_: Drag_Preview_Config, _: ID, ctx: ^Context, render_children: bool) {
	if render_children {close_element(get_context_state(ctx))}
}

open_drag_preview :: proc(config: Drag_Preview_Config = {}, id: ID = {}, ctx: ^Context = nil) -> Layer_Scope {
	state := get_context_state(ctx)
	if state == nil || !state.dnd.active || state.dnd.dropped {return {}}
	z := config.z_index != 0 ? config.z_index : i16(2000)
	hotspot := config.hotspot != {} ? config.hotspot : state.dnd.grab_offset
	scope := open_layer_box({
		box = {
			floating = {
				anchor       = .Viewport,
				offset       = state.dnd.position - hotspot,
				z_index      = z,
				inherit_clip = false,
			},
			opacity = config.opacity.? or_else f32(1.0),
		},
		live       = !state.headless,
		invalidate = !state.dnd.preview_captured,
		opacity    = config.opacity.? or_else f32(1.0),
	}, id != nil ? id : ID("sati-drag-preview"), ctx)
	if scope.opened || !state.dnd.preview_captured {
		state.dnd.preview_captured = true
	}
	if scope.opened && state.captured_move_followup == .Pending {
		state.captured_move_followup = .Settled
	}
	return scope
}

close_drag_preview :: proc(scope: Layer_Scope, ctx: ^Context = nil) {
	close_layer_box(scope, ctx)
}

// Public input/window queries for standalone widget kits.

clear_focus :: proc(ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.interaction.focus = {}
	request_frame(ctx)
}

get_modifiers :: proc(ctx: ^Context = nil) -> Modifiers {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.input.modifiers : {}
}

get_hovered_element :: proc(ctx: ^Context = nil) -> Element_ID {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.hovered_target_id : {}
}

get_last_pointer_kind :: proc(ctx: ^Context = nil) -> Pointer_Kind {
	state := get_context_state(ctx)
	return state != nil ? state.interaction.input.pointer.last_kind : .Mouse
}

is_element_descendant_of :: proc(child, ancestor: Element_ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	return state != nil && is_element_descendant(state, child, ancestor)
}

set_pointer_hit_slop :: proc(slop: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || state.layout.open <= 0 {return}
	state.layout.building.elements[state.layout.open].pointer_hit_slop = slop
}

left_pointer_released :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	for ev in state.interaction.input.events {
		if ev.kind == .Pointer_Up && ev.button == .Left {return true}
	}
	return false
}

// Consume the first unconsumed printable Text_Input event (e.g. for combo/list type-ahead search).
consume_typed_text :: proc(ctx: ^Context = nil) -> (typed: string, ok: bool) {
	state := get_context_state(ctx)
	if state == nil {return "", false}
	for &ev in state.interaction.input.events {
		if ev.consumed || ev.kind != .Text_Input {continue}
		txt := input_event_text(&state.interaction.input, ev)
		if len(txt) > 0 && txt[0] >= 0x20 {
			ev.consumed = true
			return txt, true
		}
	}
	return "", false
}

has_pending_text_input :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	for ev in state.interaction.input.events {
		if !ev.consumed && ev.kind == .Text_Input {return true}
	}
	return false
}

Key_Event :: struct {
	down:         bool,
	repeat:       bool,
	key:          Key,
	modifiers:    Modifiers,
	timestamp_ns: u64,
}

// Collect unconsumed Key_Down/Key_Up events for custom shortcut recorders.
consume_key_events :: proc(out: []Key_Event, preserve_tab: bool = true, ctx: ^Context = nil) -> (count: int, lost_focus: bool) {
	state := get_context_state(ctx)
	if state == nil {return 0, false}
	for &ev in state.interaction.input.events {
		if ev.kind == .Window_Focus && !ev.focused {
			lost_focus = true
			continue
		}
		if ev.consumed || (ev.kind != .Key_Down && ev.kind != .Key_Up) {continue}
		if count < len(out) {
			out[count] = {
				down         = ev.kind == .Key_Down,
				repeat       = ev.repeat,
				key          = ev.key,
				modifiers    = ev.modifiers,
				timestamp_ns = ev.timestamp_ns,
			}
			count += 1
		}
		is_tab := ev.kind == .Key_Down && ev.key == .Tab && (ev.modifiers == {} || ev.modifiers == {.Shift})
		if !(preserve_tab && is_tab) {
			ev.consumed = true
		}
	}
	return count, lost_focus
}

// Public headless input injection helpers for external widget test suites.
Headless_Input_Event :: struct {
	kind:         Input_Event_Kind,
	key:          Key,
	button:       Mouse_Button,
	position:     [2]f32,
	wheel_delta:  [2]f32,
	modifiers:    Modifiers,
	click_count:  u8,
	repeat:       bool,
	focused:      bool,
	timestamp_ns: u64,
}

headless_push_input :: proc(ev: Headless_Input_Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {
		kind         = ev.kind,
		key          = ev.key,
		button       = ev.button,
		position     = ev.position,
		wheel_delta  = ev.wheel_delta,
		modifiers    = ev.modifiers,
		click_count  = ev.click_count,
		repeat       = ev.repeat,
		focused      = ev.focused,
		timestamp_ns = ev.timestamp_ns,
	})
}

headless_push_text :: proc(str: string, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push_text(&state.interaction, str)
}


// -----------------------------------------------------------------------------
// Gamepad, Relative Pointer / Lock, and Pen Stylus Public API
// -----------------------------------------------------------------------------

GAMEPAD_MAX     :: plat.GAMEPAD_MAX
Gamepad_Button  :: plat.Gamepad_Button
Gamepad_Buttons :: plat.Gamepad_Buttons
Gamepad_Axis    :: plat.Gamepad_Axis
Gamepad_State   :: plat.Gamepad_State

gamepad_name :: proc(gp: ^Gamepad_State) -> string {
	return plat.gamepad_name(gp)
}

@(private)
poll_state_gamepads :: proc(state: ^State) {
	if state == nil {return}
	_, changed := plat.gamepad_manager_poll(&state.gamepad_mgr, &state.gamepads)
	if !changed {return}
	if state.gamepad_ui_nav {
		for &gp in state.gamepads {
			if !gp.connected {continue}
			if .DPad_Up    in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Up})}
			if .DPad_Down  in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Down})}
			if .DPad_Left  in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Left})}
			if .DPad_Right in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Right})}
			if .A          in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Enter})}
			if .B          in gp.pressed {input_push(&state.interaction, {kind = .Key_Down, key = .Escape})}
		}
	}
	request_frame(state.ctx)
}

@(private)
ensure_gamepad_enabled :: proc(state: ^State) {
	if state == nil || state.gamepad_enabled {return}
	state.gamepad_enabled = true
	if !state.headless {
		poll_state_gamepads(state)
	}
}

get_gamepad_all :: proc(ctx: ^Context = nil) -> []Gamepad_State {
	state := get_context_state(ctx)
	if state == nil {return nil}
	ensure_gamepad_enabled(state)
	return state.gamepads[:]
}

get_gamepad :: proc(index: int, ctx: ^Context = nil) -> (Gamepad_State, bool) {
	state := get_context_state(ctx)
	if state == nil || index < 0 || index >= GAMEPAD_MAX {return {}, false}
	ensure_gamepad_enabled(state)
	gp := state.gamepads[index]
	return gp, gp.connected
}

set_gamepad_ui_navigation :: proc(enabled: bool, ctx: ^Context = nil) {
	if state := get_context_state(ctx); state != nil {
		state.gamepad_ui_nav = enabled
		if enabled {ensure_gamepad_enabled(state)}
	}
}

set_gamepad_rumble :: proc(index: int, low_freq, high_freq: f32, duration_ms: u32 = 250, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.headless {return false}
	ensure_gamepad_enabled(state)
	return plat.gamepad_manager_set_rumble(&state.gamepad_mgr, index, low_freq, high_freq, duration_ms)
}

set_pointer_lock :: proc(locked: bool, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	if state.headless {
		state.pointer_locked = locked
		if !locked {state.pointer_delta = {}}
		return true
	}
	when ODIN_OS == .JS {
		ok := plat.web_set_pointer_lock(&state.web_backend, locked)
		if ok {
			state.pointer_locked = locked
			if !locked {state.pointer_delta = {}}
		}
		return ok
	} else {
		if state.platform_backend.set_pointer_lock == nil {return false}
		ok := state.platform_backend.set_pointer_lock(state.platform_backend.data, window_handle(state), locked)
		if ok {
			state.pointer_locked = locked
			if !locked {state.pointer_delta = {}}
		}
		return ok
	}
}

is_pointer_locked :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	return state != nil && state.pointer_locked
}

// Returns accumulated relative pointer motion since the previous call (and clears it).
get_pointer_delta :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	if state == nil {return {}}
	d := state.pointer_delta
	state.pointer_delta = {}
	return d
}

// Returns normalized pen/stylus pressure (0..1; 0 for standard mouse).
get_pointer_pressure :: proc(ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	return state != nil ? state.pointer_pressure : 0
}

// Returns pen/stylus tilt in degrees (x, y; {0, 0} for standard mouse).
get_pointer_tilt :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	return state != nil ? state.pointer_tilt : {}
}
