package sati

import "core:math"
import "core:slice"

Scroll_Strategy :: enum u8 {
	Nearest,
	Top,
	Center,
	Bottom,
}

Multi_Selection :: struct {
	items:  [dynamic]int,
	anchor: int,
}

multi_selection_contains :: proc(sel: ^Multi_Selection, item: int) -> bool {
	if sel == nil {return false}
	for entry in sel.items {
		if entry == item {return true}
	}
	return false
}

multi_selection_clear :: proc(sel: ^Multi_Selection) {
	if sel == nil {return}
	clear(&sel.items)
	sel.anchor = -1
}

multi_selection_set_single :: proc(sel: ^Multi_Selection, item: int) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	clear(&sel.items)
	append(&sel.items, item)
	sel.anchor = item
}

multi_selection_toggle :: proc(sel: ^Multi_Selection, item: int) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	for entry, idx in sel.items {
		if entry == item {
			ordered_remove(&sel.items, idx)
			return
		}
	}
	append(&sel.items, item)
	sel.anchor = item
}

@(private)
virtual_source_index :: proc(source_rows: []int, display_row: int) -> int {
	if display_row >= 0 && display_row < len(source_rows) {
		return source_rows[display_row]
	}
	return display_row
}

@(private)
virtual_display_index :: proc(source_item: int, count: int, source_rows: []int) -> int {
	if len(source_rows) == 0 {
		return source_item >= 0 && source_item < count ? source_item : -1
	}
	limit := min(count, len(source_rows))
	for i in 0 ..< limit {
		if source_rows[i] == source_item {return i}
	}
	return -1
}

multi_selection_select_range :: proc(
	sel: ^Multi_Selection,
	start_item, end_item: int,
	count: int = 0,
	source_rows: []int = nil,
) {
	if sel == nil {return}
	if sel.items.allocator.procedure == nil {sel.items.allocator = context.allocator}
	clear(&sel.items)
	if len(source_rows) == 0 {
		lo, hi := min(start_item, end_item), max(start_item, end_item)
		for item in lo ..= hi {
			append(&sel.items, item)
		}
		sel.anchor = start_item
		return
	}
	eff_count := count > 0 ? min(count, len(source_rows)) : len(source_rows)
	start_disp := virtual_display_index(start_item, eff_count, source_rows)
	end_disp := virtual_display_index(end_item, eff_count, source_rows)
	if start_disp < 0 || end_disp < 0 {
		append(&sel.items, end_item)
		sel.anchor = end_item
		return
	}
	lo, hi := min(start_disp, end_disp), max(start_disp, end_disp)
	for row in lo ..= hi {
		item := source_rows[row]
		if !multi_selection_contains(sel, item) {
			append(&sel.items, item)
		}
	}
	sel.anchor = start_item
}

DEFAULT_VIRTUAL_ROW_HEIGHT :: f32(28)

@(private)
virtual_use_offsets :: proc(count: int, row_offsets: []f32) -> bool {
	return count > 0 && len(row_offsets) == count + 1
}

virtual_row_span :: proc(row, count: int, row_height: f32, row_offsets: []f32 = nil) -> (top, height: f32) {
	if count <= 0 || row < 0 || row >= count {return 0, 0}
	if virtual_use_offsets(count, row_offsets) {
		base := row_offsets[0]
		return max(row_offsets[row] - base, 0), max(row_offsets[row + 1] - row_offsets[row], 0)
	}
	h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	return f32(row) * h, h
}

virtual_total_height :: proc(count: int, row_height: f32, row_offsets: []f32 = nil) -> f32 {
	if count <= 0 {return 0}
	if virtual_use_offsets(count, row_offsets) {
		return max(row_offsets[count] - row_offsets[0], 0)
	}
	h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	return f32(count) * h
}

virtual_visible_range :: proc(
	count: int,
	row_height: f32,
	row_offsets: []f32,
	scroll_y, viewport_h: f32,
	overscan: int = 2,
) -> (first, last: int) {
	if count <= 0 {return 0, 0}
	pad := max(overscan, 0)
	eff_h := viewport_h > 0 ? viewport_h : 240
	top_edge := max(scroll_y, 0)
	bottom_edge := top_edge + eff_h

	first_raw, last_raw: int
	if virtual_use_offsets(count, row_offsets) {
		base := row_offsets[0]
		lo, hi := 0, count
		for lo < hi {
			mid := lo + (hi - lo) / 2
			if row_offsets[mid + 1] - base > top_edge {
				hi = mid
			} else {
				lo = mid + 1
			}
		}
		first_raw = clamp(lo, 0, count)

		lo = first_raw
		hi = count
		for lo < hi {
			mid := lo + (hi - lo) / 2
			if row_offsets[mid] - base >= bottom_edge {
				hi = mid
			} else {
				lo = mid + 1
			}
		}
		last_raw = clamp(lo, first_raw, count)
		if first_raw < count && last_raw == first_raw {
			last_raw = first_raw + 1
		}
	} else {
		h := row_height > 0 ? row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
		first_raw = clamp(int(math.floor(top_edge / h)), 0, count)
		last_raw = clamp(int(math.ceil(bottom_edge / h)), first_raw, count)
		if first_raw < count && last_raw == first_raw {
			last_raw = first_raw + 1
		}
	}

	first = clamp(first_raw - pad, 0, count)
	last = clamp(last_raw + pad, first, count)
	return first, last
}

virtual_scroll_to_row :: proc(
	viewport_id: Element_ID,
	row_top, row_height: f32,
	strategy: Scroll_Strategy = .Nearest,
	ctx: ^Context = nil,
) {
	if viewport_id.id == 0 {return}
	info := get_scroll_info(viewport_id, ctx)
	if !info.found {return}
	vp_h := info.viewport.y
	cur_y := info.offset.y
	max_y := max(info.content.y - vp_h, 0)

	next_y := cur_y
	switch strategy {
	case .Top:
		next_y = row_top
	case .Bottom:
		next_y = row_top + row_height - vp_h
	case .Center:
		next_y = row_top + row_height * 0.5 - vp_h * 0.5
	case .Nearest:
		if row_top < cur_y {
			next_y = row_top
		} else if row_top + row_height > cur_y + vp_h {
			next_y = row_top + row_height - vp_h
		}
	}
	set_scroll_offset({info.offset.x, clamp(next_y, 0, max_y)}, viewport_id, ctx)
}

Virtual_List_Config :: struct {
	using pane:          Scroll_Pane_Config,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	load_more_threshold: int,
	multi_selection:     ^Multi_Selection,
	source_rows:         []int,
	color_row_even:      Color,
	color_row_odd:       Color,
	color_row_hovered:   Color,
	color_row_selected:  Color,
	row_padding:         Insets,
	has_row_padding:     bool,
	focus_id:            Element_ID,
	row_keys:            []u64, // Optional stable IDs per display row for selection & scroll anchoring.
	anchor_scroll:       bool,  // Keep the top visible row anchored when rows are inserted/removed/reordered.
}

@(private)
Virtual_List_State :: struct {
	selected_key:  Maybe(u64),
	anchor_key:    Maybe(u64),
	anchor_top:    f32,
	anchor_offset: f32,
}

@(private)
virtual_find_key :: proc(keys: []u64, count: int, target: u64) -> int {
	limit := min(count, len(keys))
	for i in 0 ..< limit {
		if keys[i] == target {return i}
	}
	return -1
}

DEFAULT_VIRTUAL_LIST :: Virtual_List_Config{
	pane = {
		box = {
			width            = {mode = .Grow},
			height           = {mode = .Fixed, value = 240},
			layout_direction = .TopToBottom,
		},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = DEFAULT_SCROLLBAR,
	},
	row_height = 28,
	overscan   = 2,
}

Virtual_List_Scope :: struct {
	opened:       bool,
	config:       Virtual_List_Config,
	pane_config:  Scroll_Pane_Config,
	list_id:      Element_ID,
	focus_id:     Element_ID,
	viewport_id:  Element_ID,
	count:        int,
	first, last:  int,
	selected:     ^int,
	row_height:   f32,
	row_offsets:  []f32,
	total_height: f32,
	scroll_y:     f32,
	viewport_h:   f32,
	focused:      bool,
	ctx:          ^Context,
}

Virtual_List_Result :: struct {
	first, last: int,
	changed:     bool,
	activated:   bool,
	near_end:    bool,
	focused:     bool,
	clicked_row: int,
}

@(deferred_in_out = virtual_list_end)
virtual_list :: proc(
	scope: ^Virtual_List_Scope,
	count: int,
	selected: ^int,
	config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST,
	id: ID = {},
	ctx: ^Context = nil,
) -> Virtual_List_Result {
	res, _ := open_virtual_list(scope, count, selected, config, id, ctx)
	return res
}

@(private)
virtual_list_end :: proc(
	scope: ^Virtual_List_Scope,
	_: int,
	_: ^int,
	_: Virtual_List_Config,
	_: ID,
	ctx: ^Context,
	result: Virtual_List_Result,
) {
	if scope != nil && scope.opened {
		close_virtual_list(scope)
	}
}

open_virtual_list :: proc(
	scope: ^Virtual_List_Scope,
	count: int,
	selected: ^int,
	config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Virtual_List_Result, bool) {
	if scope == nil {return {}, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}, false}

	palette := get_palette(ctx)
	own_focus := config.focus_id.id == 0
	outer_box := Box_Config{
		sizing           = config.pane.sizing,
		layout_direction = .TopToBottom,
		color            = config.pane.color != nil ? config.pane.color : Color(palette.color_recessed),
		overlay_color    = config.pane.overlay_color,
		corner_radius    = config.pane.corner_radius,
		border           = config.pane.border,
		shadow           = config.pane.shadow,
		aspect_ratio     = config.pane.aspect_ratio,
		floating         = config.pane.floating,
		pointer_blocker  = config.pane.pointer_blocker,
	}
	if !open_box(outer_box, id, ctx) {return {}, false}
	list_id := get_element_id({}, ctx)
	focus_target := own_focus ? list_id : config.focus_id

	// Update container border if focusing own box.
	if own_focus {
		list_resp := interact(list_id, {}, ctx)
		if len(config.pane.border) == 0 {
			border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, list_resp)}}
			list_elem := &state.layout.building.elements[state.layout.open]
			if cloned, err := slice.clone(border[:], scratch_allocator(&state.scratch)); err == nil {
				list_elem.borders = cloned
			}
		}
	}

	pane_cfg := Scroll_Pane_Config{
		box = {
			width            = grow(),
			height           = grow(),
			layout_direction = .TopToBottom,
		},
		scroll            = config.pane.scroll,
		scroll_bar        = config.pane.scroll_bar,
		scroll_bar_config = config.pane.scroll_bar_config,
	}
	if !pane_cfg.scroll.vertical && !pane_cfg.scroll.horizontal {
		pane_cfg.scroll.vertical = true
	}
	if !open_scroll_pane(pane_cfg, "pane", ctx) {
		close_box(ctx)
		return {}, false
	}
	viewport_id := get_element_id({}, ctx)

	eff_count := max(count, 0)
	row_h := config.row_height > 0 ? config.row_height : DEFAULT_VIRTUAL_ROW_HEIGHT
	total_h := virtual_total_height(eff_count, row_h, config.row_offsets)
	scroll_info := get_scroll_info(viewport_id, ctx)
	scroll_y := scroll_info.found ? scroll_info.offset.y : 0
	fallback_h := config.pane.height.mode == .Fixed && config.pane.height.value > 0 ? config.pane.height.value : 240
	vp_h := scroll_info.found && scroll_info.viewport.y > 0 ? scroll_info.viewport.y : fallback_h

	has_keys := len(config.row_keys) >= eff_count && eff_count > 0
	vstate, _ := element_state(Virtual_List_State, list_id, ctx)
	if has_keys && vstate != nil {
		// Stable-ID selection across filtering/sorting.
		if selected != nil {
			if skey, has_skey := vstate.selected_key.?; has_skey {
				if selected^ < 0 || selected^ >= eff_count || config.row_keys[selected^] != skey {
					selected^ = virtual_find_key(config.row_keys, eff_count, skey)
				}
			} else if selected^ >= 0 && selected^ < eff_count {
				vstate.selected_key = config.row_keys[selected^]
			}
		}
		// Scroll anchoring when rows are inserted/removed/reordered above the viewport.
		if config.anchor_scroll && scroll_info.found {
			if akey, has_akey := vstate.anchor_key.?; has_akey {
				if arow := virtual_find_key(config.row_keys, eff_count, akey); arow >= 0 {
					new_top, _ := virtual_row_span(arow, eff_count, row_h, config.row_offsets)
					if math.abs(new_top - vstate.anchor_top) > 0.5 {
						desired_y := clamp(new_top + vstate.anchor_offset, 0, max(total_h - vp_h, 0))
						if math.abs(desired_y - scroll_y) > 0.5 {
							set_scroll_offset({scroll_info.offset.x, desired_y}, viewport_id, ctx)
							scroll_y = desired_y
						}
					}
				}
			}
		}
	}

	first, last := virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, config.overscan)

	res := Virtual_List_Result{
		clicked_row = -1,
	}

	// Check clicks across previously rendered rows for 0-frame lag selection.
	if eff_count > 0 {
		for row in first ..< last {
			row_key := Scoped_Element_Key{parent = viewport_id, key = {name = "row", index = u64(row)}}
			row_resp := get_response(row_key, ctx)
			if row_resp.pressed {
				set_focus(focus_target, visible = false, ctx = ctx)
				src := virtual_source_index(config.source_rows, row)
				prev_sel := selected != nil ? selected^ : -1
				if selected != nil && selected^ != row {
					selected^ = row
				}
				if config.multi_selection != nil {
					if .Shift in row_resp.press_modifiers {
						anchor := config.multi_selection.anchor >= 0 ? config.multi_selection.anchor : src
						multi_selection_select_range(config.multi_selection, anchor, src, eff_count, config.source_rows)
					} else if PRIMARY_MODIFIER in row_resp.press_modifiers {
						multi_selection_toggle(config.multi_selection, src)
					} else {
						multi_selection_set_single(config.multi_selection, src)
					}
				}
				if selected == nil || prev_sel != row || config.multi_selection != nil {
					res.changed = true
				}
				res.clicked_row = row
				if row_resp.press_count >= 2 {
					res.activated = true
				}
				request_frame(ctx)
				break
			}
		}
	}

	has_focus := state.interaction.focus.id == focus_target

	// Keyboard navigation while focused.
	if has_focus && eff_count > 0 {
		cur := selected != nil ? selected^ : -1
		page_rows := max(int(math.floor(vp_h / max(row_h, 1))) - 1, 1)
		next := cur
		nav_changed := false
		extend_multi := false

		if key_pressed(.Down, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : min(cur + 1, eff_count - 1)
			nav_changed = true
		} else if key_pressed(.Up, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : max(cur - 1, 0)
			nav_changed = true
		} else if key_pressed(.Down, focus_target, {.Shift}, ctx) && config.multi_selection != nil {
			next = cur < 0 ? 0 : min(cur + 1, eff_count - 1)
			nav_changed = true
			extend_multi = true
		} else if key_pressed(.Up, focus_target, {.Shift}, ctx) && config.multi_selection != nil {
			next = cur < 0 ? 0 : max(cur - 1, 0)
			nav_changed = true
			extend_multi = true
		} else if key_pressed(.Page_Down, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : min(cur + page_rows, eff_count - 1)
			nav_changed = true
		} else if key_pressed(.Page_Up, focus_target, ctx = ctx) {
			next = cur < 0 ? 0 : max(cur - page_rows, 0)
			nav_changed = true
		} else if key_pressed(.Home, focus_target, ctx = ctx) {
			next = 0
			nav_changed = true
		} else if key_pressed(.End, focus_target, ctx = ctx) {
			next = eff_count - 1
			nav_changed = true
		} else if config.multi_selection != nil && key_pressed(.A, focus_target, {PRIMARY_MODIFIER}, ctx) {
			first_src := virtual_source_index(config.source_rows, 0)
			last_src := virtual_source_index(config.source_rows, eff_count - 1)
			multi_selection_select_range(config.multi_selection, first_src, last_src, eff_count, config.source_rows)
			res.changed = true
			request_frame(ctx)
		}

		if nav_changed {
			if selected != nil && selected^ != next {
				selected^ = next
				res.changed = true
			}
			src := virtual_source_index(config.source_rows, next)
			if config.multi_selection != nil {
				if extend_multi {
					anchor := config.multi_selection.anchor >= 0 ? config.multi_selection.anchor : src
					multi_selection_select_range(config.multi_selection, anchor, src, eff_count, config.source_rows)
				} else {
					multi_selection_set_single(config.multi_selection, src)
				}
				res.changed = true
			}
			row_top, row_span_h := virtual_row_span(next, eff_count, row_h, config.row_offsets)
			virtual_scroll_to_row(viewport_id, row_top, row_span_h, .Nearest, ctx)
			// Recompute visible range immediately after scrolling so same-frame emission matches.
			updated := get_scroll_info(viewport_id, ctx)
			if updated.found {
				scroll_y = updated.offset.y
				if updated.viewport.y > 0 {vp_h = updated.viewport.y}
				first, last = virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, config.overscan)
			}
			request_frame(ctx)
		}

		if key_pressed(.Enter, focus_target, ctx = ctx) ||
		   key_pressed(.Keypad_Enter, focus_target, ctx = ctx) ||
		   key_pressed(.Space, focus_target, ctx = ctx) {
			res.activated = true
			request_frame(ctx)
		}
	}

	if has_keys && vstate != nil {
		if selected != nil {
			if selected^ >= 0 && selected^ < eff_count {
				vstate.selected_key = config.row_keys[selected^]
			} else if res.changed {
				vstate.selected_key = nil
			}
		}
		if config.anchor_scroll && eff_count > 0 {
			top_row, _ := virtual_visible_range(eff_count, row_h, config.row_offsets, scroll_y, vp_h, 0)
			top_row = clamp(top_row, 0, eff_count - 1)
			top_y, _ := virtual_row_span(top_row, eff_count, row_h, config.row_offsets)
			vstate.anchor_key = config.row_keys[top_row]
			vstate.anchor_top = top_y
			vstate.anchor_offset = scroll_y - top_y
		}
	}

	// Emit top spacer so scrolled rows sit at exact y without child_gap drift.
	top_spacer := f32(0)
	if first > 0 {
		top_spacer, _ = virtual_row_span(first, eff_count, row_h, config.row_offsets)
		if top_spacer > 0 {
			open_box({width = fixed(1), height = fixed(top_spacer)}, "top_spacer", ctx)
			close_box(ctx)
		}
	}

	near_end := false
	if config.load_more_threshold > 0 && eff_count > 0 && last >= max(eff_count - config.load_more_threshold, 0) {
		near_end = true
	}

	scope^ = {
		opened       = true,
		config       = config,
		pane_config  = pane_cfg,
		list_id      = list_id,
		focus_id     = focus_target,
		viewport_id  = viewport_id,
		count        = eff_count,
		first        = first,
		last         = last,
		selected     = selected,
		row_height   = row_h,
		row_offsets  = config.row_offsets,
		total_height = total_h,
		scroll_y     = scroll_y,
		viewport_h   = vp_h,
		focused      = has_focus,
		ctx          = ctx,
	}
	res.first = first
	res.last = last
	res.near_end = near_end
	res.focused = has_focus
	return res, true
}

close_virtual_list :: proc(scope: ^Virtual_List_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	ctx := scope.ctx
	end_top: f32
	if scope.last <= 0 {
		end_top = 0
	} else if scope.last >= scope.count {
		end_top = scope.total_height
	} else {
		end_top, _ = virtual_row_span(scope.last, scope.count, scope.row_height, scope.row_offsets)
	}
	bottom_spacer := max(scope.total_height - end_top, 0)
	if bottom_spacer > 0 {
		open_box({width = fixed(1), height = fixed(bottom_spacer)}, "bottom_spacer", ctx)
		close_box(ctx)
	}
	close_scroll_pane(scope.pane_config, ctx)
	close_box(ctx)
}

@(deferred_in_out = list_row_end)
list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_list_row(scope, row, ink)
}

@(private)
list_row_end :: proc(scope: ^Virtual_List_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_list_row(scope)}
}

// Non-nil scoped close variant kept explicit for callers nesting multiple contexts.
close_list_row :: proc(scope: ^Virtual_List_Scope) {
	if scope != nil {close_box(scope.ctx)}
}

open_list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened || row < 0 || row >= scope.count {return false}
	ctx := scope.ctx
	palette := get_palette(ctx)
	_, h := virtual_row_span(row, scope.count, scope.row_height, scope.row_offsets)
	row_key := Element_Key{name = "row", index = u64(row)}
	if !open_box({}, row_key, ctx) {return false}
	row_id := get_element_id({}, ctx)
	resp := interact(row_id, {pointer_only = true, keep_focus = true}, ctx)
	if resp.hovered {set_cursor(.Pointer, ctx)}

	is_selected := scope.selected != nil && scope.selected^ == row
	if !is_selected && scope.config.multi_selection != nil {
		src := virtual_source_index(scope.config.source_rows, row)
		is_selected = multi_selection_contains(scope.config.multi_selection, src)
	}

	fill: Color = row % 2 == 0 \
		? (scope.config.color_row_even != nil ? scope.config.color_row_even : Color(palette.color_surface)) \
		: (scope.config.color_row_odd != nil ? scope.config.color_row_odd : Color(palette.color_recessed))
	if is_selected {
		fill = scope.config.color_row_selected != nil ? scope.config.color_row_selected : Color(palette.color_selected)
	} else if resp.hovered {
		fill = scope.config.color_row_hovered != nil ? scope.config.color_row_hovered : Color(palette.color_hovered)
	}

	padding := scope.config.has_row_padding ? scope.config.row_padding : Insets{left = 8, right = 8}
	box_cfg := Box_Config{
		width            = grow(),
		height           = fixed(h),
		padding          = padding,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		color            = fill,
	}
	if !configure_open_element(get_context_state(ctx), box_cfg) {
		close_box(ctx)
		return false
	}
	if ink != nil {
		ink^ = (is_selected || resp.hovered) ? palette.color_text_bright : palette.color_text
	}
	return true
}

// ----------------------------------------------------------------------------
// Composable Table (built directly on virtual_list)
// ----------------------------------------------------------------------------

Table_Column :: struct {
	title:     string,
	width:     f32,
	min_width: f32,
	weight:    f32,
	sortable:  bool,
	resizable: bool,
	alignment: Text_Alignment,
}

Table_Config :: struct {
	using box:           Box_Config,
	columns:             []Table_Column,
	column_widths:       []f32,
	source_rows:         []int,
	header_height:       f32,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	scroll_bar:          bool,
	scroll_bar_config:   Scrollbar_Config,
	horizontal_scroll:   bool,
	multi_selection:     ^Multi_Selection,
	load_more_threshold: int,
}

DEFAULT_TABLE :: Table_Config{
	box = {
		width  = {mode = .Grow},
		height = {mode = .Fixed, value = 260},
	},
	header_height     = 28,
	row_height        = 26,
	overscan          = 2,
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

Table_Scope :: struct {
	opened:         bool,
	config:         Table_Config,
	list:           Virtual_List_Scope,
	table_id:       Element_ID,
	row_min_width:  f32,
	has_fixed_only: bool,
	ctx:            ^Context,
}

Table_Result :: struct {
	first, last:    int,
	changed:        bool,
	activated:      bool,
	sort_changed:   bool,
	column_resized: bool,
	near_end:       bool,
	focused:        bool,
}

@(private)
table_col_override :: proc(widths: []f32, col_idx: int) -> f32 {
	return col_idx >= 0 && col_idx < len(widths) ? widths[col_idx] : 0
}

@(private)
table_col_sizing :: proc(col: Table_Column, override_w: f32) -> Axis_Sizing {
	min_w := col.min_width > 0 ? col.min_width : 48
	w := override_w > 0 ? override_w : col.width
	if w > 0 {return fixed(max(w, min_w))}
	return grow(min = min_w, weight = col.weight)
}

table_source_row :: proc(scope: ^Table_Scope, display_row: int) -> int {
	if scope == nil {return display_row}
	return virtual_source_index(scope.config.source_rows, display_row)
}

@(deferred_in_out = table_end)
table :: proc(
	scope: ^Table_Scope,
	count: int,
	selected: ^int,
	sort_column: ^int = nil,
	sort_descending: ^bool = nil,
	config: Table_Config = DEFAULT_TABLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> Table_Result {
	res, _ := open_table(scope, count, selected, sort_column, sort_descending, config, id, ctx)
	return res
}

@(private)
table_end :: proc(
	scope: ^Table_Scope,
	_: int,
	_: ^int,
	_: ^int,
	_: ^bool,
	_: Table_Config,
	_: ID,
	_: ^Context,
	_: Table_Result,
) {
	if scope != nil && scope.opened {
		close_table(scope)
	}
}

open_table :: proc(
	scope: ^Table_Scope,
	count: int,
	selected: ^int,
	sort_column: ^int = nil,
	sort_descending: ^bool = nil,
	config: Table_Config = DEFAULT_TABLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Table_Result, bool) {
	if scope == nil {return {}, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}, false}

	palette := get_palette(ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return {}, false}
	table_id := get_element_id({}, ctx)
	table_resp := interact(table_id, {}, ctx)
	if len(config.box.border) == 0 {
		border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, table_resp)}}
		table_elem := &state.layout.building.elements[state.layout.open]
		if cloned, err := slice.clone(border[:], scratch_allocator(&state.scratch)); err == nil {
			table_elem.borders = cloned
		}
	}

	body_key := Scoped_Element_Key{parent = table_id, key = {name = "body"}}
	body_id := resolve_element_id(state, body_key)
	pane_id := body_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = body_id, key = {name = "pane"}}) : Element_ID{}
	pane_row_id := pane_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "row"}}) : Element_ID{}
	vbar_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "vbar"}}) : Element_ID{}
	vbar_w := f32(0)
	if vbar_id.id != 0 {
		if sb_bounds, ok := previous_bounds(vbar_id, ctx); ok {vbar_w = sb_bounds.width}
	}
	body_vp_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "viewport"}}) : Element_ID{}
	hbar_id := pane_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "hbar"}}) : Element_ID{}
	if config.scroll_bar && hbar_id.id != 0 && body_vp_id.id != 0 {
		scrollbar_apply_input(hbar_id, body_vp_id, .Horizontal, config.scroll_bar_config, ctx)
	}
	body_scroll := body_vp_id.id != 0 ? get_scroll_info(body_vp_id, ctx) : Scroll_Info{}
	body_scroll_x := body_scroll.found ? body_scroll.offset.x : 0

	res := Table_Result{}
	header_h := config.header_height > 0 ? config.header_height : 28

	// Compute total minimum/fixed width to align header and rows cleanly.
	sum_min: f32 = 0
	all_fixed := len(config.columns) > 0
	for col, col_idx in config.columns {
		ovr := table_col_override(config.column_widths, col_idx)
		min_w := col.min_width > 0 ? col.min_width : 48
		w := ovr > 0 ? ovr : col.width
		if w > 0 {
			sum_min += max(w, min_w)
		} else {
			all_fixed = false
			sum_min += min_w
		}
	}

	// Sticky header synced with body viewport width and horizontal scroll offset.
	if len(config.columns) > 0 {
		header_border := [1]Border{{width = {bottom = 1}, color = palette.color_border}}
		if open_box({
			width            = grow(),
			height           = fixed(header_h),
			layout_direction = .LeftToRight,
			color            = palette.color_header,
			border           = header_border[:],
		}, "header", ctx) {
			if open_box({
				width            = grow(),
				height           = grow(),
				layout_direction = .LeftToRight,
				clip             = {horizontal = true},
				scroll           = {child_offset = {-body_scroll_x, 0}},
			}, "strip", ctx) {
				for col, col_idx in config.columns {
					ovr := table_col_override(config.column_widths, col_idx)
					cell_key := Element_Key{name = "col", index = u64(col_idx)}
					if open_box({
						width            = table_col_sizing(col, ovr),
						height           = grow(),
						layout_direction = .LeftToRight,
						alignment        = {y = .Center},
					}, cell_key, ctx) {
						cell_id := get_element_id({}, ctx)
						cell_resp := interact(cell_id, {pointer_only = true, keep_focus = true}, ctx)
						no_capture := state.interaction.pointer_gesture.captured_target_id.id == 0
						if col.sortable {
							if cell_resp.hovered && no_capture {set_cursor(.Pointer, ctx)}
							if (cell_resp.hovered && no_capture) || cell_resp.held {
								cell_elem := &state.layout.building.elements[state.layout.open]
								cell_elem.color = cell_resp.held ? palette.color_pressed : palette.color_hovered
							}
							if cell_resp.activated && sort_column != nil {
								if sort_column^ == col_idx && sort_descending != nil {
									sort_descending^ = !sort_descending^
								} else {
									sort_column^ = col_idx
									if sort_descending != nil {sort_descending^ = false}
								}
								res.sort_changed = true
								request_frame(ctx)
							}
						}

						if open_box({
							width            = grow(),
							height           = grow(),
							padding          = {left = 8, right = 4},
							layout_direction = .LeftToRight,
							alignment        = {y = .Center},
							child_gap        = 4,
							clip             = {horizontal = true},
						}, nil, ctx) {
							label_cfg := Text_Config{
								font_size = 12,
								color     = (col.sortable && cell_resp.hovered) ? palette.color_text_bright : palette.color_text,
								alignment = col.alignment,
							}
							text(col.title, label_cfg, ctx)
							if col.sortable && sort_column != nil && sort_column^ == col_idx {
								desc := sort_descending != nil && sort_descending^
								if open_box({width = fixed(12), height = fixed(12)}, nil, ctx) {
									draw_chevron(desc ? .Down : .Up, palette.color_accent, 1.5, ctx)
									close_box(ctx)
								}
							}
							close_box(ctx)
						}

						can_resize := col.resizable && col_idx < len(config.column_widths)
						div_border := [1]Border{{width = {right = 1}, color = palette.color_line}}
						// Keep a 1px divider line; interactive resize handle spans 6px.
						if can_resize {
							if open_box({width = fixed(6), height = grow(), border = div_border[:]}, "resize", ctx) {
								handle_id := get_element_id({}, ctx)
								h_resp := interact(handle_id, {pointer_only = true, keep_focus = true}, ctx)
								if h_resp.hovered || h_resp.captured || h_resp.dragging {
									set_cursor(.Resize_Horizontal, ctx)
								}
								if h_resp.pressed {
									prev_col_b, has_col_b := previous_bounds(cell_id, ctx)
									start_w := ovr > 0 ? ovr : (has_col_b ? prev_col_b.width : (col.width > 0 ? col.width : 120))
									set_capture_anchor({start_w, h_resp.press_origin.x}, handle_id, ctx)
									delta := h_resp.pointer_position.x - h_resp.press_origin.x
									min_w := max(col.min_width > 0 ? col.min_width : 40, 40)
									next_w := max(start_w + delta, min_w)
									if next_w != config.column_widths[col_idx] {
										config.column_widths[col_idx] = next_w
										res.column_resized = true
										request_frame(ctx)
									}
								} else if h_resp.captured || h_resp.dragging {
									anchor := get_capture_anchor(handle_id, ctx)
									min_w := max(col.min_width > 0 ? col.min_width : 40, 40)
									next_w := max(anchor.x + (h_resp.pointer_position.x - anchor.y), min_w)
									if next_w != config.column_widths[col_idx] {
										config.column_widths[col_idx] = next_w
										res.column_resized = true
										request_frame(ctx)
									}
								}
								close_box(ctx)
							}
						} else if col_idx + 1 < len(config.columns) {
							open_box({width = fixed(1), height = grow(), border = div_border[:]}, nil, ctx)
							close_box(ctx)
						}
						close_box(ctx)
					}
				}
				close_box(ctx)
			}
			if vbar_w > 0 {
				open_box({width = fixed(vbar_w), height = grow(), color = palette.color_header}, nil, ctx)
				close_box(ctx)
			}
			close_box(ctx)
		}
	}

	need_hscroll := config.horizontal_scroll || (all_fixed && body_scroll.found && sum_min > body_scroll.viewport.x)
	body_cfg := Virtual_List_Config{
		pane = {
			box = {
				width  = grow(),
				height = grow(),
				color  = outer_cfg.color,
			},
			scroll            = {vertical = true, horizontal = need_hscroll},
			scroll_bar        = config.scroll_bar,
			scroll_bar_config = config.scroll_bar_config,
		},
		row_height          = config.row_height > 0 ? config.row_height : 26,
		row_offsets         = config.row_offsets,
		overscan            = config.overscan,
		load_more_threshold = config.load_more_threshold,
		multi_selection     = config.multi_selection,
		source_rows         = config.source_rows,
		has_row_padding     = true,
		row_padding         = {},
		focus_id            = table_id,
	}
	list_res, ok := open_virtual_list(&scope.list, count, selected, body_cfg, "body", ctx)
	if !ok {
		close_box(ctx)
		return res, false
	}

	scope.opened = true
	scope.config = config
	scope.table_id = table_id
	scope.row_min_width = sum_min
	scope.has_fixed_only = all_fixed

	res.first = list_res.first
	res.last = list_res.last
	res.changed = list_res.changed
	res.activated = list_res.activated
	res.near_end = list_res.near_end
	res.focused = list_res.focused
	return res, true
}

close_table :: proc(scope: ^Table_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	close_virtual_list(&scope.list)
	close_box(scope.ctx)
}

@(deferred_in_out = table_row_end)
table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_table_row(scope, row, ink)
}

@(private)
table_row_end :: proc(scope: ^Table_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_table_row(scope)}
}

open_table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened {return false}
	return open_list_row(&scope.list, row, ink)
}

close_table_row :: proc(scope: ^Table_Scope) {
	if scope != nil {close_list_row(&scope.list)}
}

@(deferred_in_out = table_cell_end)
table_cell :: proc(scope: ^Table_Scope, col: int) -> bool {
	return open_table_cell(scope, col)
}

@(private)
table_cell_end :: proc(scope: ^Table_Scope, _: int, opened: bool) {
	if opened {close_table_cell(scope)}
}

open_table_cell :: proc(scope: ^Table_Scope, col: int) -> bool {
	if scope == nil || !scope.opened || col < 0 || col >= len(scope.config.columns) {return false}
	column := scope.config.columns[col]
	ovr := table_col_override(scope.config.column_widths, col)
	align := Alignment{x = .Start, y = .Center}
	switch column.alignment {
	case .Left:   align.x = .Start
	case .Center: align.x = .Center
	case .Right:  align.x = .End
	}
	return open_box({
		width            = table_col_sizing(column, ovr),
		height           = grow(),
		padding          = {left = 8, right = 8},
		layout_direction = .LeftToRight,
		alignment        = align,
		clip             = {horizontal = true},
	}, nil, scope.ctx)
}

close_table_cell :: proc(scope: ^Table_Scope) {
	if scope != nil {close_box(scope.ctx)}
}

// ----------------------------------------------------------------------------
// Composable Tree (built directly on virtual_list)
// ----------------------------------------------------------------------------

Tree_Node :: struct {
	parent:       int,
	has_children: bool,
}

Tree_Config :: struct {
	using box:         Box_Config,
	row_height:        f32,
	indent:            f32,
	overscan:          int,
	scroll_bar:        bool,
	scroll_bar_config: Scrollbar_Config,
}

DEFAULT_TREE :: Tree_Config{
	box = {
		width  = {mode = .Grow},
		height = {mode = .Fixed, value = 220},
	},
	row_height        = 26,
	indent            = 16,
	overscan          = 2,
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

@(private)
Tree_Visible_Row :: struct {
	node:  int,
	depth: int,
}

@(private)
Tree_View_Range :: struct {
	first, last: int,
}

Tree_Scope :: struct {
	opened:           bool,
	config:           Tree_Config,
	nodes:            []Tree_Node,
	expanded:         []bool,
	visible:          []Tree_Visible_Row,
	visible_selected: int,
	list:             Virtual_List_Scope,
	tree_id:          Element_ID,
	ctx:              ^Context,
}

Tree_Result :: struct {
	first, last:  int,
	changed:      bool,
	activated:    bool,
	toggled_node: int,
	focused:      bool,
}

tree_node_index :: proc(scope: ^Tree_Scope, visible_row: int) -> int {
	if scope == nil || visible_row < 0 || visible_row >= len(scope.visible) {return -1}
	return scope.visible[visible_row].node
}

tree_node_depth :: proc(scope: ^Tree_Scope, visible_row: int) -> int {
	if scope == nil || visible_row < 0 || visible_row >= len(scope.visible) {return 0}
	return scope.visible[visible_row].depth
}

@(private)
tree_flatten_visible :: proc(
	nodes: []Tree_Node,
	expanded: []bool,
	depths: []int,
	vis_flags: []bool,
	out: ^[dynamic]Tree_Visible_Row,
) {
	clear(out)
	for node, i in nodes {
		if node.parent < 0 {
			depths[i] = 0
			vis_flags[i] = true
		} else if node.parent < i {
			p := node.parent
			depths[i] = depths[p] + 1
			exp := p < len(expanded) && expanded[p]
			vis_flags[i] = vis_flags[p] && exp
		} else {
			depths[i] = 0
			vis_flags[i] = false
		}
		if vis_flags[i] {
			append(out, Tree_Visible_Row{node = i, depth = depths[i]})
		}
	}
}

@(private)
tree_find_visible_row :: proc(visible: []Tree_Visible_Row, node_idx: int) -> int {
	if node_idx < 0 {return -1}
	for entry, i in visible {
		if entry.node == node_idx {return i}
	}
	return -1
}

@(deferred_in_out = tree_end)
tree :: proc(
	scope: ^Tree_Scope,
	nodes: []Tree_Node,
	expanded: []bool,
	selected_node: ^int,
	config: Tree_Config = DEFAULT_TREE,
	id: ID = {},
	ctx: ^Context = nil,
) -> Tree_Result {
	res, _ := open_tree(scope, nodes, expanded, selected_node, config, id, ctx)
	return res
}

@(private)
tree_end :: proc(
	scope: ^Tree_Scope,
	_: []Tree_Node,
	_: []bool,
	_: ^int,
	_: Tree_Config,
	_: ID,
	_: ^Context,
	_: Tree_Result,
) {
	if scope != nil && scope.opened {
		close_tree(scope)
	}
}

open_tree :: proc(
	scope: ^Tree_Scope,
	nodes: []Tree_Node,
	expanded: []bool,
	selected_node: ^int,
	config: Tree_Config = DEFAULT_TREE,
	id: ID = {},
	ctx: ^Context = nil,
) -> (Tree_Result, bool) {
	res := Tree_Result{toggled_node = -1}
	if scope == nil {return res, false}
	scope^ = {ctx = ctx}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return res, false}

	palette := get_palette(ctx)
	outer_cfg := config.box
	outer_cfg.layout_direction = .TopToBottom
	if outer_cfg.color == nil {outer_cfg.color = palette.color_recessed}
	if !open_box(outer_cfg, id, ctx) {return res, false}
	tree_id := get_element_id({}, ctx)
	tree_resp := interact(tree_id, {}, ctx)
	if len(config.box.border) == 0 {
		border := [1]Border{{width = insets(1), color = control_border_color(palette, {}, false, tree_resp)}}
		tree_elem := &state.layout.building.elements[state.layout.open]
		if cloned, err := slice.clone(border[:], scratch_allocator(&state.scratch)); err == nil {
			tree_elem.borders = cloned
		}
	}

	scratch := scratch_allocator(&state.scratch)
	depths, _ := make([]int, len(nodes), scratch)
	vis_flags, _ := make([]bool, len(nodes), scratch)
	visible := make([dynamic]Tree_Visible_Row, 0, len(nodes), scratch)
	tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)

	body_id := resolve_element_id(state, Scoped_Element_Key{parent = tree_id, key = {name = "body"}})
	pane_id := body_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = body_id, key = {name = "pane"}}) : Element_ID{}
	pane_row_id := pane_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_id, key = {name = "row"}}) : Element_ID{}
	vp_id := pane_row_id.id != 0 ? resolve_element_id(state, Scoped_Element_Key{parent = pane_row_id, key = {name = "viewport"}}) : Element_ID{}

	// Inspect chevron clicks from the previously rendered visible range (0-frame lag).
	prev_range, prev_created := element_state(Tree_View_Range, tree_id, ctx)
	if prev_range != nil && !prev_created && vp_id.id != 0 && len(nodes) > 0 {
		lo := max(prev_range.first, 0)
		hi := min(prev_range.last, len(visible))
		for row in lo ..< hi {
			row_id := resolve_element_id(state, Scoped_Element_Key{parent = vp_id, key = {name = "row", index = u64(row)}})
			if row_id.id == 0 {continue}
			row_resp := get_response(row_id, ctx)
			tog_resp := get_response(Scoped_Element_Key{parent = row_id, key = {name = "toggle"}}, ctx)
			double_clicked := row_resp.pressed && row_resp.press_count >= 2 && (row_resp.press_count % 2) == 0
			if tog_resp.pressed || double_clicked {
				node_idx := visible[row].node
				if node_idx >= 0 && node_idx < len(expanded) && nodes[node_idx].has_children {
					expanded[node_idx] = !expanded[node_idx]
					res.toggled_node = node_idx
					set_focus(tree_id, visible = false, ctx = ctx)
					tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
					request_frame(ctx)
				}
				break
			}
		}
	}

	sel_node := selected_node != nil ? selected_node^ : -1
	vis_sel := tree_find_visible_row(visible[:], sel_node)
	sel_changed_by_tree := false

	// Keyboard Left / Right handling on tree_id (expand/collapse + parent/first-child jump).
	if state.interaction.focus.id == tree_id && sel_node >= 0 && sel_node < len(nodes) {
		if key_pressed(.Right, tree_id, ctx = ctx) {
			if nodes[sel_node].has_children && sel_node < len(expanded) {
				if !expanded[sel_node] {
					expanded[sel_node] = true
					res.toggled_node = sel_node
					tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
					vis_sel = tree_find_visible_row(visible[:], sel_node)
					request_frame(ctx)
				} else if vis_sel >= 0 && vis_sel + 1 < len(visible) {
					next_node := visible[vis_sel + 1].node
					if nodes[next_node].parent == sel_node {
						vis_sel += 1
						sel_node = next_node
						sel_changed_by_tree = true
						request_frame(ctx)
					}
				}
			}
		} else if key_pressed(.Left, tree_id, ctx = ctx) {
			if nodes[sel_node].has_children && sel_node < len(expanded) && expanded[sel_node] {
				expanded[sel_node] = false
				res.toggled_node = sel_node
				tree_flatten_visible(nodes, expanded, depths, vis_flags, &visible)
				vis_sel = tree_find_visible_row(visible[:], sel_node)
				request_frame(ctx)
			} else if nodes[sel_node].parent >= 0 {
				parent_node := nodes[sel_node].parent
				if parent_vis := tree_find_visible_row(visible[:], parent_node); parent_vis >= 0 {
					vis_sel = parent_vis
					sel_node = parent_node
					sel_changed_by_tree = true
					request_frame(ctx)
				}
			}
		}
	}

	row_h := config.row_height > 0 ? config.row_height : 26
	if sel_changed_by_tree && vp_id.id != 0 {
		top, h := virtual_row_span(vis_sel, len(visible), row_h)
		virtual_scroll_to_row(vp_id, top, h, .Nearest, ctx)
	}

	body_cfg := Virtual_List_Config{
		pane = {
			box = {
				width  = grow(),
				height = grow(),
				color  = outer_cfg.color,
			},
			scroll            = {vertical = true},
			scroll_bar        = config.scroll_bar,
			scroll_bar_config = config.scroll_bar_config,
		},
		row_height = row_h,
		overscan   = config.overscan,
		focus_id   = tree_id,
	}

	scope.visible_selected = vis_sel
	list_res, ok := open_virtual_list(&scope.list, len(visible), &scope.visible_selected, body_cfg, "body", ctx)
	if !ok {
		close_box(ctx)
		return res, false
	}

	if list_res.changed || sel_changed_by_tree {
		if scope.visible_selected >= 0 && scope.visible_selected < len(visible) && selected_node != nil {
			selected_node^ = visible[scope.visible_selected].node
		}
	}

	if prev_range != nil {
		prev_range.first = list_res.first
		prev_range.last = list_res.last
	}

	scope.opened = true
	scope.config = config
	scope.nodes = nodes
	scope.expanded = expanded
	scope.visible = visible[:]
	scope.tree_id = tree_id

	res.first = list_res.first
	res.last = list_res.last
	res.changed = list_res.changed || sel_changed_by_tree
	res.activated = list_res.activated
	res.focused = list_res.focused
	return res, true
}

close_tree :: proc(scope: ^Tree_Scope) {
	if scope == nil || !scope.opened {return}
	defer scope.opened = false
	close_virtual_list(&scope.list)
	close_box(scope.ctx)
}

@(deferred_in_out = tree_row_end)
tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool {
	return open_tree_row(scope, row, ink)
}

@(private)
tree_row_end :: proc(scope: ^Tree_Scope, _: int, _: ^RGBA, opened: bool) {
	if opened {close_tree_row(scope)}
}

open_tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool {
	if scope == nil || !scope.opened || row < 0 || row >= len(scope.visible) {return false}
	if !open_list_row(&scope.list, row, ink) {return false}
	ctx := scope.ctx
	palette := get_palette(ctx)
	entry := scope.visible[row]
	node := scope.nodes[entry.node]
	indent := scope.config.indent > 0 ? scope.config.indent : 16

	if entry.depth > 0 {
		open_box({width = fixed(f32(entry.depth) * indent), height = fixed(1)}, nil, ctx)
		close_box(ctx)
	}

	toggle_size := f32(16)
	if node.has_children {
		exp := entry.node < len(scope.expanded) && scope.expanded[entry.node]
		if open_box({width = fixed(toggle_size), height = fixed(toggle_size)}, "toggle", ctx) {
			t_id := get_element_id({}, ctx)
			t_resp := interact(t_id, {pointer_only = true, keep_focus = true}, ctx)
			if t_resp.hovered {set_cursor(.Pointer, ctx)}
			chev_color := t_resp.hovered ? palette.color_text_bright : palette.color_text_secondary
			draw_chevron(exp ? .Down : .Right, chev_color, 1.5, ctx)
			close_box(ctx)
		}
	} else {
		open_box({width = fixed(toggle_size), height = fixed(1)}, nil, ctx)
		close_box(ctx)
	}

	open_box({width = fixed(4), height = fixed(1)}, nil, ctx)
	close_box(ctx)
	return true
}

close_tree_row :: proc(scope: ^Tree_Scope) {
	if scope != nil {close_list_row(&scope.list)}
}

// Single-line text clipped to its container that only shows a tooltip when the
// text actually overflows its available width.
truncated_text :: proc(
	content: string,
	config: Text_Config = {},
	tip_config: Tooltip_Config = DEFAULT_TOOLTIP,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	overflowed := false
	if open_box({width = grow(), clip = {horizontal = true}}, id, ctx) {
		box_id := get_element_id({}, ctx)
		_ = interact(box_id, {pointer_only = true, keep_focus = true}, ctx)
		tcfg := config
		tcfg.wrap_mode = .None
		text(content, tcfg, ctx)
		if box_bounds, ok := previous_bounds(box_id, ctx); ok {
			state := get_context_state(ctx)
			if state != nil {
				font := tcfg.font != {} ? tcfg.font : DEFAULT_FONT
				font_size := tcfg.font_size > 0 ? tcfg.font_size : 14
				run := text_edit_shape_line(state, content, font, font_size, f32(tcfg.letter_spacing),
					&state.text_edit.run_buffer, scratch_allocator(&state.scratch))
				if run.width > box_bounds.width + 0.5 {
					overflowed = true
					tooltip(box_id, content, tip_config, ctx = ctx)
				}
			}
		}
		close_box(ctx)
	}
	return overflowed
}
