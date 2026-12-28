package sati

import "core:strings"

// Cross-element document text selection scope.
// Wrap multiple selectable_text() calls in `if sati.selection_scope("doc") { ... }`
// so dragging across elements selects all spanned text and Ctrl+C copies the joined selection.

@(private)
Selection_Scope_Item :: struct {
	id:     Element_ID,
	text:   string,
	bounds: Bounds,
}

@(private)
Selection_Scope_State :: struct {
	active:       bool,
	dragging:     bool,
	anchor_pos:   [2]f32,
	focus_pos:    [2]f32,
	selected_min: int,
	selected_max: int,
}

@(private)
Selection_Scope_Frame :: struct {
	open:  bool,
	id:    Element_ID,
	items: [dynamic]Selection_Scope_Item,
}

@(private)
selection_scope_register_item :: proc(state: ^State, id: ID, value: string) {
	if state == nil || !state.selection_scope.open || len(value) == 0 {return}
	elem_id := resolve_element_id(state, id)
	if elem_id.id == 0 {return}
	b, ok := previous_bounds(elem_id, state.ctx)
	if !ok {b = {}}
	append(&state.selection_scope.items, Selection_Scope_Item{
		id     = elem_id,
		text   = value,
		bounds = b,
	})
}

@(deferred_in_out = selection_scope_end)
selection_scope :: proc(id: ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.selection_scope.open {return false}
	elem_id := resolve_element_id(state, id)
	if elem_id.id == 0 {return false}
	state.selection_scope.open = true
	state.selection_scope.id = elem_id
	clear(&state.selection_scope.items)
	return true
}

@(private)
selection_scope_end :: proc(id: ID, ctx: ^Context, opened: bool) {
	if !opened {return}
	state := get_context_state(ctx)
	if state == nil || !state.selection_scope.open {return}
	defer {
		state.selection_scope.open = false
		clear(&state.selection_scope.items)
	}
	sc, _ := element_state(Selection_Scope_State, id, ctx)
	if sc == nil {return}

	items := state.selection_scope.items[:]
	if len(items) == 0 {return}

	// Detect cross-element pointer drag spanning >= 2 items
	inter := interact(id, {pointer_only = true}, ctx)
	if inter.pressed && inter.captured {
		sc.dragging = true
		sc.anchor_pos = inter.press_origin
		sc.focus_pos = inter.pointer_position
		sc.active = false
	} else if sc.dragging {
		if inter.captured {
			sc.focus_pos = inter.pointer_position
		} else {
			sc.dragging = false
		}
	}

	if sc.dragging || sc.active {
		y0 := min(sc.anchor_pos.y, sc.focus_pos.y)
		y1 := max(sc.anchor_pos.y, sc.focus_pos.y)
		first_i, last_i := -1, -1
		for it, idx in items {
			if it.bounds.height <= 0 {continue}
			if it.bounds.y + it.bounds.height >= y0 && it.bounds.y <= y1 {
				if first_i < 0 {first_i = idx}
				last_i = idx
			}
		}
		if first_i >= 0 && last_i > first_i {
			sc.active = true
			sc.selected_min = first_i
			sc.selected_max = last_i
		} else if sc.dragging {
			sc.active = false
		}
	}

	// Ctrl+C copies all selected items joined by newline
	if sc.active && shortcut_pressed(.C, {.Ctrl}, ctx) {
		sb := strings.builder_make(context.temp_allocator)
		for idx in sc.selected_min ..= min(sc.selected_max, len(items) - 1) {
			if idx > sc.selected_min {strings.write_byte(&sb, '\n')}
			strings.write_string(&sb, items[idx].text)
		}
		_ = set_clipboard_text(strings.to_string(sb), ctx)
	}
}

selection_scope_get_text :: proc(id: ID, ctx: ^Context = nil) -> (text: string, has_selection: bool) {
	state := get_context_state(ctx)
	if state == nil {return "", false}
	sc, ok := element_state(Selection_Scope_State, id, ctx)
	if !ok || sc == nil || !sc.active {return "", false}
	items := state.selection_scope.items[:]
	if len(items) == 0 || sc.selected_min < 0 || sc.selected_max >= len(items) {return "", false}
	sb := strings.builder_make(context.temp_allocator)
	for idx in sc.selected_min ..= sc.selected_max {
		if idx > sc.selected_min {strings.write_byte(&sb, '\n')}
		strings.write_string(&sb, items[idx].text)
	}
	return strings.to_string(sb), true
}
