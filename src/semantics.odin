package sati

import "core:mem"
import "core:strings"
import "core:sync"

// ============================================================================
// Cross-Platform Accessibility & Semantics Tree (Jetpack Compose Semantics parity)
// ============================================================================

Semantics_Role :: enum u8 {
	None,
	Window,
	Button,
	Checkbox,
	Radio,
	Switch,
	Slider,
	Text_Field,
	Label,
	Heading,
	List,
	List_Item,
	Tab,
	Tab_List,
	Menu,
	Menu_Item,
	Dialog,
	Scroll_Area,
	Progress_Bar,
	Link,
	Image,
}

Semantics_State_Flag :: enum u8 {
	Focused,
	Disabled,
	Checked,
	Selected,
	Expanded,
	Read_Only,
	Password,
	Multiline,
	Live_Region,
}

Semantics_State :: bit_set[Semantics_State_Flag; u16]

Semantics_Config :: struct {
	role:          Semantics_Role,
	label:         string,
	value:         string,
	hint:          string,
	state:         Semantics_State,
	numeric_value: f32,
	min_value:     f32,
	max_value:     f32,
	heading_level: u8, // 1..6 for .Heading
}

Semantics_Node :: struct {
	id:            Element_ID,
	element_idx:   int,
	parent_index:  i32, // -1 for root
	first_child:   i32, // -1 if none
	next_sibling:  i32, // -1 if none
	bounds:        Bounds,
	role:          Semantics_Role,
	label:         string,
	value:         string,
	hint:          string,
	state:         Semantics_State,
	numeric_value: f32,
	min_value:     f32,
	max_value:     f32,
	heading_level: u8,
}

Semantics_Action_Kind :: enum u8 {
	Click,
	Focus,
	Set_Value,
	Set_Text,
	Scroll_Into_View,
}

Semantics_Action :: struct {
	target:        Element_ID,
	kind:          Semantics_Action_Kind,
	numeric_value: f32,
	text:          string,
}

@(private)
Semantics_Store :: struct {
	allocator:       mem.Allocator,
	mutex:           sync.Mutex,
	building:        [dynamic]Semantics_Node,
	completed:       [dynamic]Semantics_Node,
	completed_arena: [dynamic]u8, // owns string bytes for `completed` across frames
	building_arena:  [dynamic]u8, // owns string bytes for `building` during current frame
	pending_actions: [dynamic]Semantics_Action,
	frame_values:    map[u64]f32, // consumed by sliders/controls during current frame
	prev_focused_id: Element_ID,
}

@(private)
semantics_store_init :: proc(store: ^Semantics_Store, allocator: mem.Allocator) {
	store.allocator = allocator
	store.building.allocator = allocator
	store.completed.allocator = allocator
	store.completed_arena.allocator = allocator
	store.building_arena.allocator = allocator
	store.pending_actions.allocator = allocator
	store.frame_values = make(map[u64]f32, 8, allocator)
}

@(private)
semantics_store_destroy :: proc(store: ^Semantics_Store) {
	if store == nil {return}
	sync.mutex_lock(&store.mutex)
	for act in store.pending_actions {
		if len(act.text) > 0 {delete(act.text, store.allocator)}
	}
	delete(store.pending_actions)
	delete(store.building)
	delete(store.completed)
	delete(store.completed_arena)
	delete(store.building_arena)
	delete(store.frame_values)
	sync.mutex_unlock(&store.mutex)
	store^ = {}
}

@(private)
semantics_arena_dup :: proc(arena: ^[dynamic]u8, s: string) -> string {
	if len(s) == 0 {return ""}
	start := len(arena)
	if _, err := append(arena, ..transmute([]u8)s); err != nil {return ""}
	return string(arena[start : start + len(s)])
}

@(private)
semantics_begin_frame :: proc(state: ^State) {
	if state == nil {return}
	store := &state.semantics
	clear(&store.building)
	clear(&store.building_arena)
	clear(&store.frame_values)

	// Drain queued accessibility actions on the UI thread cleanly.
	sync.mutex_lock(&store.mutex)
	actions := make([dynamic]Semantics_Action, 0, len(store.pending_actions), context.temp_allocator)
	for act in store.pending_actions {
		append(&actions, act)
	}
	clear(&store.pending_actions)
	sync.mutex_unlock(&store.mutex)

	for act in actions {
		defer if len(act.text) > 0 {delete(act.text, store.allocator)}
		if act.target.id == 0 {continue}
		switch act.kind {
		case .Focus:
			state.interaction.focus = {id = act.target, visible = true}
			state.redraw_frames = max(state.redraw_frames, 1)
		case .Click:
			if res := get_or_add_result(&state.interaction, act.target); res != nil {
				res.press_count = max(res.press_count, 1)
				res.click_count = max(res.click_count, 1)
				res.activated = true
			}
			state.interaction.focus = {id = act.target, visible = true}
			state.redraw_frames = max(state.redraw_frames, 1)
		case .Set_Value:
			store.frame_values[act.target.id] = act.numeric_value
			state.redraw_frames = max(state.redraw_frames, 1)
		case .Set_Text:
			state.interaction.focus = {id = act.target, visible = true}
			cmd := Text_Command{
				target_owner = act.target,
				kind         = .Replace_Range_UTF16,
				start_u16    = 0,
				end_u16      = max(i32),
			}
			if len(act.text) > 0 {
				if cloned, err := strings.clone(act.text, state.text_bridge.allocator); err == nil {
					cmd.text = cloned
				}
			}
			_ = append(&state.text_bridge.frame_commands, cmd)
			state.redraw_frames = max(state.redraw_frames, 1)
		case .Scroll_Into_View:
			if ti := get_target_index(&state.interaction, act.target); ti >= 0 {
				focus_bounds_reveal(&state.layout, act.target, state.interaction.targets[ti].clip_index, state.metrics.keyboard_inset)
				state.redraw_frames = max(state.redraw_frames, 1)
			}
		}
	}
}

// Attach semantic accessibility metadata to the currently open box (or explicit `id`).
semantics :: proc(config: Semantics_Config, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	elem_id := resolve_element_id(state, id)
	if elem_id.id == 0 {return}
	elem_idx := state.layout.building.indices[elem_id.id]
	if elem_idx <= 0 || elem_idx >= len(state.layout.building.elements) {return}

	store := &state.semantics
	st := config.state
	if state.interaction.focus.id == elem_id && state.interaction.focus.visible {
		st += {.Focused}
	}

	// Store byte-offset slices temporarily via building_arena; finalize_semantics_frame
	// copies completed strings into completed_arena with stable pointers.
	node := Semantics_Node{
		id            = elem_id,
		element_idx   = elem_idx,
		parent_index  = -1,
		first_child   = -1,
		next_sibling  = -1,
		role          = config.role,
		label         = config.label,
		value         = config.value,
		hint          = config.hint,
		state         = st,
		numeric_value = config.numeric_value,
		min_value     = config.min_value,
		max_value     = config.max_value,
		heading_level = config.heading_level,
	}
	// Replace if already registered for the same element in this frame.
	for &existing in store.building {
		if existing.id == elem_id {
			existing = node
			return
		}
	}
	SEMANTICS_MAX_NODES :: 16384
	if len(store.building) >= SEMANTICS_MAX_NODES {return}
	_ = append(&store.building, node)
}

@(private)
semantics_publish :: proc(state: ^State, frame: ^Element_Frame) {
	if state == nil || frame == nil {return}
	store := &state.semantics

	// 1. Copy building nodes -> completed with solved bounds, parent hierarchy, and stable string arena.
	clear(&store.completed)
	clear(&store.completed_arena)

	// Root window node at index 0.
	win_title := "Sati Window"
	_ = append(&store.completed, Semantics_Node{
		id           = {0},
		element_idx  = 0,
		parent_index = -1,
		first_child  = -1,
		next_sibling = -1,
		bounds       = {0, 0, frame.viewport.x, frame.viewport.y},
		role         = .Window,
		label        = win_title,
	})

	// Map element_idx -> semantics node index for O(depth) parent linking.
	elem_to_sem := make(map[int]i32, len(store.building) + 1, context.temp_allocator)
	elem_to_sem[0] = 0

	for bnode in store.building {
		n := bnode
		if n.element_idx > 0 && n.element_idx < len(frame.elements) {
			el := &frame.elements[n.element_idx]
			n.bounds = frame_element_bounds(frame, el)
		}
		if state.interaction.focus.id == n.id && state.interaction.focus.visible {
			n.state += {.Focused}
		}
		n.parent_index = 0
		n.first_child = -1
		n.next_sibling = -1
		sem_idx := i32(len(store.completed))
		if _, err := append(&store.completed, n); err == nil {
			elem_to_sem[n.element_idx] = sem_idx
		}
	}

	// Copy all strings into completed_arena first, then fix up string slices after arena stops growing.
	String_Span :: struct {off, n: int}
	spans := make([][3]String_Span, len(store.completed), context.temp_allocator)
	for node, i in store.completed {
		push_span :: proc(arena: ^[dynamic]u8, s: string) -> String_Span {
			if len(s) == 0 {return {}}
			off := len(arena)
			_ = append(arena, ..transmute([]u8)s)
			return {off, len(s)}
		}
		spans[i][0] = push_span(&store.completed_arena, node.label)
		spans[i][1] = push_span(&store.completed_arena, node.value)
		spans[i][2] = push_span(&store.completed_arena, node.hint)
	}
	arena_bytes := store.completed_arena[:]
	for &node, i in store.completed {
		if spans[i][0].n > 0 {node.label = string(arena_bytes[spans[i][0].off : spans[i][0].off + spans[i][0].n])} else {node.label = ""}
		if spans[i][1].n > 0 {node.value = string(arena_bytes[spans[i][1].off : spans[i][1].off + spans[i][1].n])} else {node.value = ""}
		if spans[i][2].n > 0 {node.hint  = string(arena_bytes[spans[i][2].off : spans[i][2].off + spans[i][2].n])} else {node.hint  = ""}
	}

	// Link parent -> child -> sibling hierarchy by walking element.parent up to nearest semantic ancestor.
	for i := 1; i < len(store.completed); i += 1 {
		el_idx := store.completed[i].element_idx
		par_sem: i32 = 0
		if el_idx > 0 && el_idx < len(frame.elements) {
			cur := frame.elements[el_idx].parent
			for cur > 0 && cur < len(frame.elements) {
				if found, ok := elem_to_sem[cur]; ok {
					par_sem = found
					break
				}
				cur = frame.elements[cur].parent
			}
		}
		store.completed[i].parent_index = par_sem
		if store.completed[par_sem].first_child == -1 {
			store.completed[par_sem].first_child = i32(i)
		} else {
			sib := store.completed[par_sem].first_child
			for store.completed[sib].next_sibling != -1 {
				sib = store.completed[sib].next_sibling
			}
			store.completed[sib].next_sibling = i32(i)
		}
	}

	// Dispatch to platform accessibility bridge (lazy, 0ms when no screen reader is active).
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		linux_atspi_publish(state)
	} else when ODIN_OS == .Windows {
		windows_uia_publish(state)
	}
	store.prev_focused_id = state.interaction.focus.id
}

// Read the completed accessibility semantics tree for the last finished frame.
semantics_nodes :: proc(ctx: ^Context = nil) -> []Semantics_Node {
	state := get_context_state(ctx)
	if state == nil {return nil}
	return state.semantics.completed[:]
}

// Thread-safe action injection (called by AT-SPI2 / UIA / TalkBack bridges or tests).
semantics_queue_action :: proc(action: Semantics_Action, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || action.target.id == 0 {return false}
	store := &state.semantics
	act := action
	if len(action.text) > 0 {
		cloned, err := strings.clone(action.text, store.allocator)
		if err != nil {return false}
		act.text = cloned
	}
	SEMANTICS_MAX_PENDING_ACTIONS :: 256
	sync.mutex_lock(&store.mutex)
	if len(store.pending_actions) >= SEMANTICS_MAX_PENDING_ACTIONS {
		sync.mutex_unlock(&store.mutex)
		if len(act.text) > 0 {delete(act.text, store.allocator)}
		return false
	}
	_, err := append(&store.pending_actions, act)
	sync.mutex_unlock(&store.mutex)
	if err != nil {
		if len(act.text) > 0 {delete(act.text, store.allocator)}
		return false
	}
	request_frame(ctx)
	return true
}

// Query if an accessibility Set_Value action was injected for `id` on this frame.
semantics_action_value :: proc(id: ID = {}, ctx: ^Context = nil) -> (f32, bool) {
	state := get_context_state(ctx)
	if state == nil {return 0, false}
	elem := resolve_element_id(state, id)
	if elem.id == 0 {return 0, false}
	val, ok := state.semantics.frame_values[elem.id]
	return val, ok
}
