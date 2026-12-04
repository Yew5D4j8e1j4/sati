package sati

import "base:runtime"
import "core:sync"

Element_Key :: struct {
	name:  string,
	index: u64,
}

Scoped_Element_Key :: struct {
	parent: Element_ID,
	key:    Element_Key,
}

ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}

id :: proc(label: string, index: u64 = 0) -> Element_Key {
	return {name = label, index = index}
}

Frame_Identity :: struct {
	keyed: bool,
	key_start, key_length: int,
	key_index: u64,
	site: runtime.Source_Code_Location,
	previous_index, previous_cursor: int,
	matched_frame: u64,
}

@(private)
next_element_id: u64

@(private)
frame_key_matches :: proc(frame: ^Element_Frame, identity: ^Frame_Identity, key: Element_Key) -> bool {
	if !identity.keyed || identity.key_index != key.index || identity.key_length != len(key.name) {return false}
	start := identity.key_start
	return string(frame.keys[start:start + identity.key_length]) == key.name
}

@(private)
frame_key_child :: proc(frame: ^Element_Frame, parent: int, key: Element_Key) -> int {
	if len(frame.elements) == 0 {return 0}
	for child := frame.elements[parent].first_child; child != 0; child = frame.elements[child].next_sibling {
		if frame_key_matches(frame, &frame.elements[child].identity, key) {return child}
	}
	return 0
}

@(private)
frame_lookup :: proc(frame: ^Element_Frame, parent: int, identifier: ID) -> int {
	switch value in identifier {
	case string: return frame_key_child(frame, parent, {name = value})
	case Element_Key: return frame_key_child(frame, parent, value)
	case Scoped_Element_Key:
		parent_index, found := frame.indices[value.parent.id]
		if !found {return 0}
		return frame_key_child(frame, parent_index, value.key)
	case Element_ID: return frame.indices[value.id]
	}
	return parent
}

@(private)
resolve_element_id :: proc(state: ^State, identifier: ID) -> Element_ID {
	layout := &state.layout
	completed_parent := 0
	if state.in_frame {
		if layout.layout_failed {return {}}
		index := frame_lookup(&layout.building, layout.open, identifier)
		if index != 0 {return {layout.building.elements[index].id}}
		completed_parent = layout.building.elements[layout.open].identity.previous_index
		if completed_parent < 0 {
			switch _ in identifier {
			case Element_ID, Scoped_Element_Key: completed_parent = 0
			case string, Element_Key: return {}
			}
			if completed_parent < 0 {return {}}
		}
	}
	if index := frame_lookup(&layout.completed, completed_parent, identifier); index != 0 {
		return {layout.completed.elements[index].id}
	}
	return {}
}

get_element_id :: proc(id: ID = {}, ui_context: ^Context = nil) -> Element_ID {
	state := get_context_state(ui_context)
	return state != nil ? resolve_element_id(state, id) : {}
}

@(private)
identify_element :: proc(state: ^State, element: ^Frame_Element, identifier: ID, site: runtime.Source_Code_Location) -> bool {
	layout := &state.layout
	building := &layout.building
	completed := &layout.completed
	parent := &building.elements[element.parent]
	identity := &element.identity
	identity.previous_index = -1
	identity.site = site
	key: Element_Key
	handle: Element_ID
	switch value in identifier {
	case string:
		key, identity.keyed = {name = value}, true
	case Element_Key:
		key, identity.keyed = value, true
	case Scoped_Element_Key:
		if value.parent.id != parent.id {
			layout_submit_failed(state, "a scoped key must be declared under its parent")
			return false
		}
		key, identity.keyed = value.key, true
	case Element_ID:
		handle = value
	}

	match := 0
	if handle.id != 0 {
		match = completed.indices[handle.id]
		if match == 0 || completed.elements[match].parent != parent.identity.previous_index ||
		   completed.elements[match].identity.matched_frame == state.frame_number {
			layout_submit_failed(state, "an element handle must refer to an unmatched child of this parent")
			return false
		}
		previous := &completed.elements[match].identity
		if previous.keyed {
			identity.keyed = true
			start := previous.key_start
			key = {string(completed.keys[start:start + previous.key_length]), previous.key_index}
		}
	} else if parent.identity.previous_index >= 0 {
		match = match_previous_child(state, parent, identity, key)
	}
	if identity.keyed {
		if frame_key_child(building, element.parent, key) != 0 {
			layout_submit_failed(state, "duplicate element key under the same parent")
			return false
		}
		start := len(building.keys)
		if len(key.name) > max(int) - start || resize(&building.keys, start + len(key.name)) != nil {
			layout_submit_failed(state, "could not store the element key")
			return false
		}
		copy(building.keys[start:], key.name)
		identity.key_start, identity.key_length, identity.key_index = start, len(key.name), key.index
	}
	if match != 0 {
		previous := &completed.elements[match]
		previous.identity.matched_frame = state.frame_number
		if match == parent.identity.previous_cursor {
			parent.identity.previous_cursor = previous.next_sibling
		}
		element.id = previous.id
		identity.previous_index = match
		identity.previous_cursor = previous.first_child
	} else {
		element.id = sync.atomic_add(&next_element_id, 1) + 1
		if element.id == 0 {
			layout_submit_failed(state, "element handles exhausted")
			return false
		}
	}
	return true
}

@(private)
match_previous_child :: proc(state: ^State, parent: ^Frame_Element, identity: ^Frame_Identity, key: Element_Key) -> int {
	completed := &state.layout.completed
	cursor := parent.identity.previous_cursor
	if cursor != 0 && previous_child_matches(completed, cursor, identity, key, state.frame_number) {return cursor}
	previous_parent := &completed.elements[parent.identity.previous_index]
	for child := previous_parent.first_child; child != 0; child = completed.elements[child].next_sibling {
		if previous_child_matches(completed, child, identity, key, state.frame_number) {return child}
	}
	return 0
}

@(private)
previous_child_matches :: proc(frame: ^Element_Frame, child: int, identity: ^Frame_Identity, key: Element_Key, frame_number: u64) -> bool {
	previous := &frame.elements[child].identity
	if previous.matched_frame == frame_number {return false}
	if identity.keyed {return frame_key_matches(frame, previous, key)}
	return !previous.keyed && previous.site == identity.site
}
