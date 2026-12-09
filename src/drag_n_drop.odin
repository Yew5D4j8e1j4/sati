package sati

import "core:math"
import "core:mem"

DRAG_START_DISTANCE :: f32(5)

@(private)
Drag_State :: struct {
	active:        bool,
	source:        Element_ID,
	kind:          u32,
	payload:       [dynamic]u8,
	origin:        [2]f32,
	position:      [2]f32,
	dropped:       bool,
	drop_position: [2]f32,
	drop_consumed: bool,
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
	dnd.position = {}
	dnd.dropped = false
	dnd.drop_position = {}
	dnd.drop_consumed = false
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
			dnd_clear(dnd)
			return
		}
	}

	dnd.position = state.interaction.input.pointer.position
	if !state.interaction.input.pointer.down {
		dnd.dropped = true
		dnd.drop_position = dnd.position
		dnd.drop_consumed = false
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
			dnd.position = resp.pointer_position
			set_cursor(.Grabbing, ctx)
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
			dnd.position = resp.pointer_position
			dnd.dropped = false
			dnd.drop_position = {}
			dnd.drop_consumed = false
			set_cursor(.Grabbing, ctx)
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
