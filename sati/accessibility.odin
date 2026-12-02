package sati

import CLAY "../clay"

Accessibility_Role :: enum {
	Group, Text, Button, Check_Box, Switch, Radio, Tab_List, Tab, Slider, Progress,
	Text_Field, List, List_Item, Tree, Tree_Item, Table, Table_Row, Column_Header,
	Menu, Menu_Item, Dialog, Disclosure,
}

Accessibility_Action :: enum { Focus, Activate, Increment, Decrement }
Accessibility_Actions :: bit_set[Accessibility_Action]
Accessibility_Flag :: enum { Disabled, Focused, Selected, Checked, Expanded, Read_Only, Invalid, Offscreen }
Accessibility_Flags :: bit_set[Accessibility_Flag]

Accessibility_Range :: struct { value, minimum, maximum: f64 }

Accessibility_Info :: struct {
	role: Accessibility_Role,
	name, value: string,
	flags: Accessibility_Flags,
	actions: Accessibility_Actions,
	range: Maybe(Accessibility_Range),
	selection: Maybe([2]int),
}

Accessibility_Node :: struct {
	id, parent: CLAY.ElementId,
	bounds: Bounds,
	info: Accessibility_Info,
}

Accessibility_Snapshot :: struct {
	generation: u64,
	nodes: []Accessibility_Node,
}

@(private)
Accessibility_Strings :: struct {
	name, value: [2]int,
}

@(private)
Accessibility_Buffer :: struct {
	nodes: [dynamic]Accessibility_Node,
	bytes: [dynamic]u8,
}

@(private)
Accessibility :: struct {
	enabled, failed: bool,
	generation: u64,
	current, next: Accessibility_Buffer,
	strings: [dynamic]Accessibility_Strings,
	indices: map[u32]int,
}

accessibility_submit :: proc(info: Accessibility_Info, id: ID = {}, ui: ^Context = nil) -> bool {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if !state.accessibility.enabled || state.accessibility.failed {return false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return false}
	resolved := info
	a := &state.accessibility
	if index, exists := a.indices[element.id]; exists {
		previous := a.next.nodes[index].info
		resolved.flags += previous.flags
		if resolved.actions == {} {resolved.actions = previous.actions}
	}
	return accessibility_add(state, element, resolved)
}

@(private)
accessibility_add :: proc(state: ^State, element: CLAY.ElementId, info: Accessibility_Info) -> bool {
	a := &state.accessibility
	if !a.enabled || a.failed || state.layout.layout_failed || element.id == 0 {return false}
	start := len(a.next.bytes)
	if len(info.name) > max(int) - start || len(info.value) > max(int) - start - len(info.name) ||
	   reserve(&a.next.bytes, start + len(info.name) + len(info.value)) != nil {
		a.failed = true
		log_error("Sati: accessibility snapshot discarded", "could not store accessibility text", "")
		return false
	}
	index, exists := a.indices[element.id]
	parent: u32
	scopes := state.layout.ui_boxes[:]
	if len(scopes) > 0 {
		parent = scopes[len(scopes) - 1].accessibility_parent
		current := resolve_element_id(state, {}).id
		if parent == element.id && exists {parent = a.next.nodes[index].parent.id}
		if current == element.id {scopes[len(scopes) - 1].accessibility_parent = element.id}
	}
	if !exists {
		index = len(a.next.nodes)
		_, slot, _, err := map_entry(&a.indices, element.id)
		if err != nil || reserve(&a.next.nodes, index + 1) != nil || reserve(&a.strings, index + 1) != nil {
			a.failed = true
			log_error("Sati: accessibility snapshot discarded", "could not store an accessibility node", "")
			return false
		}
		slot^ = index
		resize(&a.next.nodes, index + 1)
		resize(&a.strings, index + 1)
	} else {
		if resolved_parent := a.next.nodes[index].parent.id; resolved_parent != 0 {parent = resolved_parent}
	}
	append(&a.next.bytes, ..transmute([]u8)info.name)
	append(&a.next.bytes, ..transmute([]u8)info.value)
	a.strings[index] = {{start, len(info.name)}, {start + len(info.name), len(info.value)}}
	node := &a.next.nodes[index]
	node^ = {id = {id = element.id}, parent = {id = parent}, info = info}
	node.info.name, node.info.value = "", ""
	return true
}

@(private)
accessibility_name :: proc(state: ^State, element: CLAY.ElementId, name: string) {
	a := &state.accessibility
	if !a.enabled || a.failed || state.layout.layout_failed || name == "" {return}
	index, exists := a.indices[element.id]
	if !exists {return}
	start := len(a.next.bytes)
	if len(name) > max(int) - start {
		a.failed = true
		log_error("Sati: accessibility snapshot discarded", "accessibility name length overflow", "")
		return
	}
	if _, err := append(&a.next.bytes, ..transmute([]u8)name); err != nil {
		a.failed = true
		log_error("Sati: accessibility snapshot discarded", "could not store the accessibility name", "")
		return
	}
	a.strings[index].name = {start, len(name)}
}

@(private)
accessibility_publish :: proc(state: ^State) {
	a := &state.accessibility
	if !a.enabled {return}
	if a.failed {
		clear(&a.next.nodes)
		clear(&a.next.bytes)
	}
	focus := &state.interaction.focus
	for &node, index in a.next.nodes {
		offsets := a.strings[index]
		node.info.name = string(a.next.bytes[offsets.name.x:][:offsets.name.y])
		node.info.value = string(a.next.bytes[offsets.value.x:][:offsets.value.y])
		_, clipped, visible := layout_clipped_bounds(&state.layout, node.id)
		node.bounds = clipped
		if !visible {node.info.flags += {.Offscreen}}
		if candidate := target_index_of(&state.interaction, {node.id.id}); candidate >= 0 {
			entry := state.interaction.targets[candidate]
			if entry.disabled {node.info.flags += {.Disabled}}
			if state.interaction.scope_active.id != 0 && entry.scope != state.interaction.scope_active {
				node.info.actions = {}
			}
			if entry.pointer_only {node.info.actions -= {.Focus}}
			if focus.id.id == node.id.id {node.info.flags += {.Focused}}
		} else {
			node.info.actions = {}
		}
		if .Disabled in node.info.flags {node.info.actions = {}}
	}
	a.current, a.next = a.next, a.current
	a.generation += 1
}

accessibility_get :: proc(ui: ^Context = nil) -> Accessibility_Snapshot {
	state := state_find(ui)
	if state == nil || state.layout.restore_scroll || !state.accessibility.enabled {return {}}
	a := &state.accessibility
	return {a.generation, a.current.nodes[:]}
}

accessibility_action_submit :: proc(target: CLAY.ElementId, action: Accessibility_Action, ui: ^Context = nil) -> bool {
	state := state_find(ui)
	if state == nil || state.in_frame || state.frame_prepared || state.layout.restore_scroll || !state.accessibility.enabled {return false}
	interaction := &state.interaction
	for node in state.accessibility.current.nodes {
		if node.id.id != target.id {continue}
		if action not_in node.info.actions || interaction.input.cancel_pending {return false}
		input_push(interaction, {kind = .Accessibility, target = {target.id}, access_action = action})
		return !interaction.input.cancel_pending
	}
	return false
}
