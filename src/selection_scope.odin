package sati

import "core:strings"

// Cross-element character-accurate document text selection scope (Jetpack Compose SelectionContainer parity).
// Wrap any combination of `sati.text()` and `sati.selectable_text()` calls inside
// `if sati.selection_scope("doc") { ... }` to enable drag-across-elements character-accurate
// selection with live visual highlights, Ctrl+A (select all), and Ctrl+C (copy exact sliced text).

@(private)
Selection_Scope_Item :: struct {
	id:           Element_ID,
	building_idx: int,
	text:         string,
	bounds:       Bounds,
}

@(private)
Selection_Scope_State :: struct {
	active:       bool,
	dragging:     bool,
	select_all:   bool,
	anchor_pos:   [2]f32,
	focus_pos:    [2]f32,
	selected_min: int,
	selected_max: int,
	start_byte:   int, // byte offset within items[selected_min].text
	end_byte:     int, // byte offset within items[selected_max].text
	cached_count: int,
	cached_ids:   [64]Element_ID,
}

@(private)
Selection_Scope_Frame :: struct {
	open:  bool,
	id:    Element_ID,
	items: [dynamic]Selection_Scope_Item,
}

@(private)
selection_scope_register_item :: proc(state: ^State, id: ID, value: string, building_idx: int = 0) {
	if state == nil || !state.selection_scope.open || len(value) == 0 {return}
	elem_id := resolve_element_id(state, id)
	if elem_id.id == 0 && building_idx > 0 && building_idx < len(state.layout.building.elements) {
		elem_id = {state.layout.building.elements[building_idx].id}
	}
	if elem_id.id == 0 {return}
	b, ok := previous_bounds(elem_id, state.ctx)
	if !ok {b = {}}
	append(&state.selection_scope.items, Selection_Scope_Item{
		id           = elem_id,
		building_idx = building_idx,
		text         = value,
		bounds       = b,
	})
}

// Hit-test a pointer position against a completed text element's shaped glyph runs
// to resolve the exact UTF-8 byte offset within `item.text`.
@(private = "file")
selection_scope_hit_byte :: proc(state: ^State, item: Selection_Scope_Item, pos: [2]f32) -> int {
	if len(item.text) == 0 {return 0}
	if pos.y < item.bounds.y {return 0}
	if pos.y > item.bounds.y + item.bounds.height {return len(item.text)}
	el := completed_element(&state.layout, item.id.id)
	if el != nil && el.text != nil && len(el.text.lines) > 0 {
		t := el.text
		y := item.bounds.y + t.offset.y
		for run, li in t.lines {
			lh := text_line_height(t, run)
			x0 := item.bounds.x + t.offset.x
			switch t.config.alignment {
			case .Left:
			case .Center: x0 += (item.bounds.width - run.width) * 0.5
			case .Right:  x0 += item.bounds.width - run.width
			}
			if len(t.line_origins) == len(t.lines) {
				x0 += t.line_origins[li].x
				y = item.bounds.y + t.offset.y + t.line_origins[li].y
			}
			if pos.y <= y + lh || li + 1 == len(t.lines) {
				lx := pos.x - x0
				if lx <= 0 {
					if len(run.glyphs) > 0 {return clamp(int(run.glyphs[0].text_offset), 0, len(item.text))}
					return 0
				}
				best_byte := len(item.text)
				for g in run.glyphs {
					mid := g.bounds.x + g.bounds.width * 0.5
					if lx <= mid {
						return clamp(int(g.text_offset), 0, len(item.text))
					}
					// Next byte after this glyph's start offset
					off := clamp(int(g.text_offset), 0, len(item.text))
					next_off := off + 1
					for next_off < len(item.text) && (item.text[next_off] & 0xC0) == 0x80 {
						next_off += 1
					}
					best_byte = next_off
				}
				return clamp(best_byte, 0, len(item.text))
			}
			y += lh
		}
	}
	// Fallback proportional hit-test when glyph runs are unavailable.
	if item.bounds.width <= 0 {return len(item.text)}
	frac := clamp((pos.x - item.bounds.x) / item.bounds.width, f32(0), f32(1))
	raw := int(frac * f32(len(item.text)))
	for raw > 0 && raw < len(item.text) && (item.text[raw] & 0xC0) == 0x80 {
		raw -= 1
	}
	return clamp(raw, 0, len(item.text))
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

	inter := interact(id, {pointer_only = true}, ctx)
	if inter.pressed && inter.captured {
		sc.dragging = true
		sc.select_all = false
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

	// Ctrl+A selects all items in the scope.
	if (inter.hovered || inter.hovered_within || sc.active) && shortcut_pressed(.A, {.Ctrl}, ctx) {
		sc.active = true
		sc.select_all = true
		sc.selected_min = 0
		sc.selected_max = len(items) - 1
		sc.start_byte = 0
		sc.end_byte = len(items[len(items) - 1].text)
	}

	if (sc.dragging || sc.active) && !sc.select_all {
		// Order endpoints visually (top-to-bottom, then left-to-right).
		p0, p1 := sc.anchor_pos, sc.focus_pos
		if p1.y < p0.y || (abs(p1.y - p0.y) < 1.0 && p1.x < p0.x) {
			p0, p1 = p1, p0
		}
		first_i, last_i := -1, -1
		for it, idx in items {
			if it.bounds.height <= 0 {continue}
			if it.bounds.y + it.bounds.height >= p0.y && it.bounds.y <= p1.y {
				if first_i < 0 {first_i = idx}
				last_i = idx
			}
		}
		if first_i >= 0 && last_i >= first_i {
			sb := selection_scope_hit_byte(state, items[first_i], p0)
			eb := selection_scope_hit_byte(state, items[last_i], p1)
			if first_i == last_i && eb < sb {
				sb, eb = eb, sb
			}
			if last_i > first_i || eb > sb {
				sc.active = true
				sc.selected_min = first_i
				sc.selected_max = last_i
				sc.start_byte = sb
				sc.end_byte = eb
			} else if sc.dragging {
				sc.active = false
			}
		} else if sc.dragging {
			sc.active = false
		}
	}

	// Propagate live character selection ranges onto building Frame_Text elements for visual highlights,
	// and cache selected Element_IDs so selection_scope_get_text works even after selection_scope closes.
	sc.cached_count = 0
	if sc.active && sc.selected_min >= 0 && sc.selected_min < len(items) {
		lo := clamp(sc.selected_min, 0, len(items) - 1)
		hi := clamp(sc.selected_max, lo, len(items) - 1)
		for idx in lo ..= hi {
			it := items[idx]
			if sc.cached_count < len(sc.cached_ids) {
				sc.cached_ids[sc.cached_count] = it.id
				sc.cached_count += 1
			}
			if it.building_idx <= 0 || it.building_idx >= len(state.layout.building.elements) {continue}
			ft := state.layout.building.elements[it.building_idx].text
			if ft == nil {continue}
			s_b := idx == lo ? clamp(sc.start_byte, 0, len(it.text)) : 0
			e_b := idx == hi ? clamp(sc.end_byte, 0, len(it.text)) : len(it.text)
			if e_b > s_b {
				ft.sel_start = i32(s_b)
				ft.sel_end = i32(e_b)
			}
		}
	}

	// Ctrl+C copies exact partial-start + full-middle + partial-end text.
	if sc.active && shortcut_pressed(.C, {.Ctrl}, ctx) {
		if copied, ok := selection_scope_build_string(sc, items); ok {
			_ = set_clipboard_text(copied, ctx)
		}
	}
}

@(private = "file")
selection_scope_build_string :: proc(sc: ^Selection_Scope_State, items: []Selection_Scope_Item) -> (string, bool) {
	if sc == nil || !sc.active || len(items) == 0 {return "", false}
	lo := clamp(sc.selected_min, 0, len(items) - 1)
	hi := clamp(sc.selected_max, lo, len(items) - 1)
	sb := strings.builder_make(context.temp_allocator)
	for idx in lo ..= hi {
		if idx > lo {strings.write_byte(&sb, '\n')}
		txt := items[idx].text
		s_b := idx == lo ? clamp(sc.start_byte, 0, len(txt)) : 0
		e_b := idx == hi ? clamp(sc.end_byte, 0, len(txt)) : len(txt)
		if e_b > s_b {
			strings.write_string(&sb, txt[s_b:e_b])
		}
	}
	res := strings.to_string(sb)
	return res, len(res) > 0
}

selection_scope_get_text :: proc(id: ID, ctx: ^Context = nil) -> (text: string, has_selection: bool) {
	state := get_context_state(ctx)
	if state == nil {return "", false}
	sc, _ := element_state(Selection_Scope_State, id, ctx)
	if sc == nil || !sc.active {return "", false}
	if len(state.selection_scope.items) > 0 {
		return selection_scope_build_string(sc, state.selection_scope.items[:])
	}
	// Fallback when called outside `if selection_scope(...)` after scope closed:
	// reconstruct exact sliced selection from completed elements using cached Element_IDs.
	if sc.cached_count <= 0 {return "", false}
	sb := strings.builder_make(context.temp_allocator)
	for i in 0 ..< sc.cached_count {
		el := completed_element(&state.layout, sc.cached_ids[i].id)
		if el == nil || el.text == nil {continue}
		txt := el.text.value
		if i > 0 {strings.write_byte(&sb, '\n')}
		s_b := i == 0 ? clamp(sc.start_byte, 0, len(txt)) : 0
		e_b := i + 1 == sc.cached_count ? clamp(sc.end_byte, 0, len(txt)) : len(txt)
		if e_b > s_b {
			strings.write_string(&sb, txt[s_b:e_b])
		}
	}
	res := strings.to_string(sb)
	return res, len(res) > 0
}
