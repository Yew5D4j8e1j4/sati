package sati

import CLAY "../clay"
import "core:math"
import SDL "vendor:sdl3"

@(private)
Text_Edit_Row :: struct {
	first, last: int,
	hard_end: bool,
	width: f32,
}

@(private)
Text_Edit_Row_Run :: struct {
	generation: u64,
	row: int,
	run: Text_Run,
	buffer: Text_Run_Buffer,
}

@(private)
Text_Document :: struct {
	rows: [dynamic]Text_Edit_Row,
	visible: [dynamic]Text_Edit_Row_Run,
	generation, font_revision: u64,
	dirty: bool,
	edit_first, edit_last, edit_delta: int,
	width, density, line_height, widest, scroll_y: f32,
	font: Font,
	size, spacing: u16,
	rtl, wrap, reveal: bool,
	preferred_x: Maybe(f32),
	row_hint: Maybe(int),
}

@(private)
text_document_changed :: proc(field: ^Text_Field, lo, hi, inserted: int) {
	field.document.reveal = true
	field.document.row_hint, field.document.preferred_x = nil, nil
	doc := &field.document
	if !doc.dirty {
		doc.dirty = true
		doc.edit_first, doc.edit_last, doc.edit_delta = lo, hi, inserted - (hi - lo)
	} else {
		doc.edit_first = min(doc.edit_first, lo)
		doc.edit_last = max(doc.edit_last, hi - doc.edit_delta)
		doc.edit_delta += inserted - (hi - lo)
	}
}

@(private)
text_document_row :: proc(rows: []Text_Edit_Row, offset: int, hint: Maybe(int) = nil) -> int {
	if index, ok := hint.?; ok && index >= 0 && index < len(rows) &&
	   offset >= rows[index].first && offset <= rows[index].last {return index}
	lo, hi := 0, len(rows)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if rows[mid].last < offset {lo = mid + 1} else {hi = mid}
	}
	return min(lo, len(rows) - 1)
}

@(private)
text_document_run :: proc(state: ^State, buffer: ^Text_Run_Buffer, value: string,
	row: Text_Edit_Row, style: Text_Input_Config, density: f32, positions := true) -> (Text_Run, bool) {
	if state.headless && state.fonts.font_default == FONT_DEFAULT && style.font == FONT_DEFAULT {
		return {height = f32(style.font_size)}, true
	}
	run, ok := font_shape(&state.fonts, u16(style.font), style.font_size, density,
		f32(style.letter_spacing), value[row.first:row.last], state.allocator,
		positions = positions, editable = buffer, right_to_left = style.right_to_left)
	if !ok {return {}, false}
	for &cluster in run.clusters {
		cluster.first += row.first
		cluster.last += row.first
	}
	return run, true
}

@(private)
text_document_reflow :: proc(state: ^State, field: ^Text_Field, doc: ^Text_Document, value: string,
	style: Text_Input_Config, width: f32, display_stops: []int = nil) -> bool {
	stops := display_stops != nil ? display_stops : field.boundaries[:]
	density := state.layout.pixel_density
	wrap_width := style.wrap ? max(width - 1, 1) : 0
	reset := len(doc.rows) == 0 || doc.width != wrap_width || doc.density != density ||
		doc.font_revision != state.fonts.revision || doc.font != style.font ||
		doc.size != style.font_size || doc.spacing != style.letter_spacing ||
		doc.rtl != style.right_to_left || doc.wrap != style.wrap
	if !reset && !doc.dirty {return true}
	first, last := 0, len(doc.rows) - 1
	start, end := 0, len(value)
	if !reset {
		first = text_document_row(doc.rows[:], doc.edit_first)
		last = text_document_row(doc.rows[:], doc.edit_last)
		for first > 0 && !doc.rows[first - 1].hard_end {first -= 1}
		for last + 1 < len(doc.rows) && !doc.rows[last].hard_end {last += 1}
		start, end = doc.rows[first].first, doc.rows[last].last + doc.edit_delta
	}
	if start < 0 || end < start || end > len(value) {return false}
	lines: [dynamic]Text_Edit_Row
	lines.allocator = scratch_allocator(&state.scratch)
	for line in start ..= end {
		if line != end && value[line] != '\n' {continue}
		if style.wrap && line > start {
			end_stop := text_boundary_index(stops, line)
			if stops[end_stop] != line {return false}
			for start < line {
				begin_stop := text_boundary_index(stops, start)
				if stops[begin_stop] != start || begin_stop >= end_stop {return false}
				chosen := begin_stop + 1
				run, ok := text_document_run(state, &field.run_buffer, value,
					{first = start, last = stops[chosen]}, style, density, positions = false)
				if !ok {return false}
				row_width := run.width
				if row_width <= wrap_width {
					remaining := end_stop - begin_stop
					stride := min(2, remaining)
					for chosen < end_stop {
						candidate := begin_stop + stride
						run, ok = text_document_run(state, &field.run_buffer, value,
							{first = start, last = stops[candidate]}, style, density, positions = false)
						if !ok {return false}
						if run.width <= wrap_width {
							chosen, row_width = candidate, run.width
							if chosen == end_stop {break}
							stride += min(stride, remaining - stride)
							continue
						}
						hi := candidate
						for hi - chosen > 1 {
							mid := chosen + (hi - chosen) / 2
							run, ok = text_document_run(state, &field.run_buffer, value,
								{first = start, last = stops[mid]}, style, density, positions = false)
							if !ok {return false}
							if run.width <= wrap_width {chosen, row_width = mid, run.width} else {hi = mid}
						}
						break
					}
				}
				row := Text_Edit_Row{first = start, last = stops[chosen], hard_end = chosen == end_stop, width = row_width}
				if _, err := append(&lines, row); err != nil {return false}
				start = row.last
			}
			start = line + 1
			continue
		}
		row := Text_Edit_Row{first = start, last = line, hard_end = true}
		if !style.wrap && start != line {
			run, ok := text_document_run(state, &field.run_buffer, value, row, style, density, positions = false)
			if !ok {return false}
			row.width = run.width
		}
		if _, err := append(&lines, row); err != nil {return false}
		start = line + 1
	}
	line_height := doc.line_height
	if reset {
		metrics, ok := text_document_run(state, &field.run_buffer, "", {}, style, density)
		if !ok {return false}
		line_height = max(metrics.height, 1)
	}
	suffix := len(doc.rows) - last - 1
	count := first + len(lines) + suffix
	if reserve(&doc.rows, count) != nil {return false}
	if count > len(doc.rows) {resize(&doc.rows, count)}
	copy(doc.rows[first + len(lines):][:suffix], doc.rows[last + 1:][:suffix])
	copy(doc.rows[first:], lines[:])
	resize(&doc.rows, count)
	if !reset && doc.edit_delta != 0 {
		for &row in doc.rows[first + len(lines):] {
			row.first += doc.edit_delta
			row.last += doc.edit_delta
		}
	}
	doc.line_height = line_height
	if reset {doc.row_hint = nil}
	doc.widest = 0
	if !style.wrap {
		for row in doc.rows {doc.widest = max(doc.widest, row.width)}
	}
	doc.dirty = false
	doc.generation += 1
	doc.width, doc.density, doc.font_revision = wrap_width, density, state.fonts.revision
	doc.font, doc.size, doc.spacing = style.font, style.font_size, style.letter_spacing
	doc.rtl, doc.wrap = style.right_to_left, style.wrap
	return true
}

@(private)
text_document_key :: proc(state: ^State, field: ^Text_Field, buffer: ^[dynamic]u8, event: Input_Event,
	style: Text_Input_Config, width, height: f32, result: ^Text_Input_Result, now: u64) -> bool {
	#partial switch event.scancode {
	case .RETURN, .KP_ENTER:
		if style.read_only {return true}
		head, anchor := field.selection[0], field.selection[1]
		changed, status := text_replace(field, buffer, min(head, anchor), max(head, anchor), "\n", style.max_bytes, .Separate, now)
		result.changed = result.changed || changed
		if status != .OK {result.status = status}
		return true
	case .UP, .DOWN, .PAGEUP, .PAGEDOWN, .HOME, .END:
	case:
		field.document.row_hint, field.document.preferred_x = nil, nil
		return false
	}
	value := string(buffer^[:])
	doc := &field.document
	if !text_document_reflow(state, field, doc, value, style, width) {result.status = .Shape; return true}
	head, anchor := field.selection[0], field.selection[1]
	row := text_document_row(doc.rows[:], head, doc.row_hint)
	#partial switch event.scancode {
	case .HOME, .END:
		if editing_shortcut(event.modifiers) {
			row = event.scancode == .HOME ? 0 : len(doc.rows) - 1
			head = event.scancode == .HOME ? 0 : len(value)
		} else {
			head = event.scancode == .HOME ? doc.rows[row].first : doc.rows[row].last
		}
		doc.preferred_x = nil
	case .UP, .DOWN, .PAGEUP, .PAGEDOWN:
		distance := event.scancode == .PAGEUP || event.scancode == .PAGEDOWN ? max(int(height / doc.line_height) - 1, 1) : 1
		direction := event.scancode == .UP || event.scancode == .PAGEUP ? -1 : 1
		preferred, known := doc.preferred_x.?
		if !known {
			run, ok := text_document_run(state, &field.run_buffer, value, doc.rows[row], style, doc.density)
			if !ok {result.status = .Shape; return true}
			preferred = text_caret_x(run, field.boundaries[:], head)
			doc.preferred_x = preferred
		}
		row = clamp(row + direction * distance, 0, len(doc.rows) - 1)
		target := doc.rows[row]
		run, ok := text_document_run(state, &field.run_buffer, value, target, style, doc.density)
		if !ok {result.status = .Shape; return true}
		head = clamp(text_caret_hit(run, field.boundaries[:], preferred), target.first, target.last)
	case:
	}
	if event.modifiers & SDL.KMOD_SHIFT == {} {anchor = head}
	field.selection = {head, anchor}
	field.edit_kind = .Separate
	doc.row_hint, doc.reveal = row, true
	return true
}

@(private)
text_document_pointer :: proc(state: ^State, field: ^Text_Field, value: string, style: Text_Input_Config,
	event: Input_Event, view: Bounds, dragging: bool) -> bool {
	doc := &field.document
	if !text_document_reflow(state, field, doc, value, style, view.width) {return false}
	row := clamp(int(math.floor((event.position.y - view.y + doc.scroll_y) / doc.line_height)), 0, len(doc.rows) - 1)
	target := doc.rows[row]
	run, ok := text_document_run(state, &field.run_buffer, value, target, style, doc.density)
	if !ok {return false}
	stops := field.boundaries[:]
	head := clamp(text_caret_hit(run, stops, event.position.x - view.x + field.scroll_x,
		word_hit = !dragging && event.click_count == 2), target.first, target.last)
	anchor := field.selection[1]
	if !dragging && event.modifiers & SDL.KMOD_SHIFT == {} {anchor = head}
	if !dragging && event.click_count >= 3 {
		row_start, row_end := row, row
		for row_start > 0 && !doc.rows[row_start - 1].hard_end {row_start -= 1}
		for !doc.rows[row_end].hard_end {row_end += 1}
		head, anchor = doc.rows[row_end].last, doc.rows[row_start].first
		row = row_end
	} else if !dragging && event.click_count == 2 && target.first != target.last {
		index := text_boundary_index(stops, min(head, target.last - 1))
		anchor = stops[text_word_move(value, stops, index + 1, -1, skip_space = false)]
		head = stops[text_word_move(value, stops, index, 1, skip_space = false)]
	}
	field.selection = {head, anchor}
	field.edit_kind = .Separate
	doc.row_hint, doc.preferred_x, doc.reveal = row, nil, true
	return true
}

@(private)
text_document_draw :: proc(state: ^State, field: ^Text_Field, committed: string, style: Text_Input_Config,
	element: Element_ID, view_id: CLAY.ElementId, viewport: [2]f32, text_color: RGBA) -> bool {
	value := committed
	doc := &field.document
	if !text_document_reflow(state, field, doc, value, style, viewport.x) {return false}
	rows := doc.rows[:]
	stops := field.boundaries[:]
	head, anchor := field.selection[0], field.selection[1]
	caret := head
	input := &state.interaction.input
	composing := len(field.preedit) != 0 && !state.headless
	display_doc: Text_Document
	if composing {
		lo, hi := field.preedit_range[0], field.preedit_range[1]
		length := len(value) - (hi - lo) + len(field.preedit)
		allocator := scratch_allocator(&state.scratch)
		display, err := make([]u8, length, allocator)
		if err != nil || !text_reserve(&field.preedit_stops, length + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {return false}
		copy(display, value[:lo])
		copy(display[lo:], field.preedit[:])
		copy(display[lo + len(field.preedit):], value[hi:])
		value = string(display)
		text_boundaries_update(&field.preedit_stops, value)
		stops = field.preedit_stops[:]
		display_doc = doc^
		display_doc.rows = {}
		display_doc.rows.allocator = allocator
		if _, error := append(&display_doc.rows, ..rows); error != nil {return false}
		display_doc.dirty = true
		display_doc.edit_first, display_doc.edit_last = lo, hi
		display_doc.edit_delta = len(field.preedit) - (hi - lo)
		if !text_document_reflow(state, field, &display_doc, value, style, viewport.x, stops) {return false}
		rows = display_doc.rows[:]
		caret = lo + field.preedit_cursor
	}

	width := composing ? display_doc.widest : doc.widest
	line_height := doc.line_height
	content_height := f32(len(rows)) * line_height
	limit_y := max(content_height - viewport.y, 0)
	caret_row := text_document_row(rows, caret, composing ? nil : doc.row_hint)
	now := state.last_frame_ticks_ns
	dragging := field.focused && !composing && state.interaction.pointer_gesture.owner == element && input.pointer.down && !input.touch_active
	if dragging {
		if view, known := bounds_get(view_id, state.owner); known {
			local := input.pointer.position - [2]f32{view.x, view.y}
			overflow := local - [2]f32{clamp(local.x, 0, viewport.x), clamp(local.y, 0, viewport.y)}
			if style.wrap {overflow.x = 0}
			if overflow != {} {
				old_scroll := [2]f32{field.scroll_x, doc.scroll_y}
				delta := [2]f32{clamp(overflow.x * 10, -800, 800), clamp(overflow.y * 10, -800, 800)} * (state.dt_ms / 1000)
				field.scroll_x = clamp(field.scroll_x + delta.x, 0, max(width + 1 - viewport.x, 0))
				doc.scroll_y = clamp(doc.scroll_y + delta.y, 0, limit_y)
				if old_scroll != ([2]f32{field.scroll_x, doc.scroll_y}) {
					frame_timer_set(state, now)
					if !text_document_pointer(state, field, value, style, {position = input.pointer.position}, view, true) {return false}
					head, anchor = field.selection[0], field.selection[1]
					caret = head
					caret_row = text_document_row(rows, caret, doc.row_hint)
				}
			}
		}
	}
	reveal := field.focused && !dragging && (doc.reveal || composing)
	if reveal {
		y := f32(caret_row) * line_height
		doc.scroll_y = clamp(doc.scroll_y, y + line_height - viewport.y, y)
	}
	doc.scroll_y = clamp(doc.scroll_y, 0, limit_y)
	first := max(int(doc.scroll_y / line_height), 0)
	last := min(int(math.ceil((doc.scroll_y + viewport.y) / line_height)), len(rows))
	visible_count := max(last - first, 0)
	if reserve(&doc.visible, visible_count) != nil {return false}
	if visible_count > len(doc.visible) {resize(&doc.visible, visible_count)}
	for row in first ..< last {
		cached := &doc.visible[row % visible_count]
		if cached.generation != doc.generation || cached.row != row || composing {
			cached.buffer.glyphs.allocator, cached.buffer.clusters.allocator, cached.buffer.visual_order.allocator =
				state.allocator, state.allocator, state.allocator
			run, ok := text_document_run(state, &cached.buffer, value, rows[row], style, doc.density)
			if !ok {cached.generation = 0; return false}
			cached.run, cached.row = run, row
			cached.generation = composing ? 0 : doc.generation
		}
	}
	if style.wrap {field.scroll_x = 0}
	if reveal && !style.wrap && caret_row >= first && caret_row < last {
		run := doc.visible[caret_row % visible_count].run
		x := text_caret_x(run, stops, caret)
		field.scroll_x = clamp(field.scroll_x, x + 1 - viewport.x, x)
	}
	field.scroll_x = clamp(field.scroll_x, 0, max(width + 1 - viewport.x, 0))
	doc.reveal = false
	offset := [2]f32{field.scroll_x, doc.scroll_y}
	if saved := scroll_snapshot_find(&state.layout, view_id.id); saved != nil {saved.offset = offset}
	scroll_position_write(&state.layout, view_id, offset)
	ui := state.owner
	box({width = grow(), height = grow(), clip = {horizontal = true, vertical = true, childOffset = -offset},
		scrollable = !style.disabled}, view_id, ui)
	{box({width = max(style.wrap ? viewport.x : width + 1, 1), height = content_height}, ui = ui)}
	theme := theme_get(ui)
	if value == "" {
		floating := CLAY.FloatingElementConfig{attachTo = .Parent, clipTo = .AttachedParent,
			zIndex = state.layout.ui_boxes[len(state.layout.ui_boxes) - 1].z_index, pointerCaptureMode = .Passthrough}
		{box({floating = floating}, ui = ui)
			text(style.placeholder, {font = style.font, font_size = style.font_size, letter_spacing = style.letter_spacing,
				wrap_mode = .None, color = style.disabled ? theme.color_text_disabled : theme.color_text_muted}, ui)
		}
	}
	blink_period :: 500_000_000
	blink_elapsed := now - field.blink_ns
	if field.focused && !composing && !dragging {
		frame_timer_set(state, now + blink_period - blink_elapsed % blink_period)
	}
	for row in first ..< last {
		run := doc.visible[row % visible_count].run
		line := rows[row]
		y := f32(row) * line_height - doc.scroll_y
		floating := CLAY.FloatingElementConfig{attachTo = .Parent, clipTo = .AttachedParent,
			zIndex = state.layout.ui_boxes[len(state.layout.ui_boxes) - 1].z_index,
			offset = {-field.scroll_x, y}, pointerCaptureMode = .Passthrough}
		if composing {
			lo := field.preedit_range[0]
			text_selection_draw(state, run, stops, lo + field.preedit_cursor, lo + field.preedit_end,
				floating, theme.color_text_selection, viewport.x)
		} else if head != anchor && !style.disabled {
			color := field.focused ? theme.color_text_selection : theme.color_selection_inactive
			lo, hi := min(head, anchor), max(head, anchor)
			text_selection_draw(state, run, stops, lo, hi, floating, color, viewport.x)
			if line.hard_end && line.last < hi && line.last >= lo {
				text_field_band(state, run.width, 5, line_height, floating, color)
			}
		}
		text_prepared(state, run, text_color, floating)
		if composing {
			underline := floating
			underline.offset.y += line_height - 1
			lo := field.preedit_range[0]
			text_selection_draw(state, run, stops, lo, lo + len(field.preedit), underline,
				theme.color_focus_border, viewport.x, 1)
		}
		if row == caret_row && field.focused {
			x := text_caret_x(run, stops, caret)
			if !style.read_only {
				input.text_area_owner, input.text_area_view = element, view_id
				input.text_area_caret_x, input.text_area_caret_y, input.text_area_caret_height = x - field.scroll_x, y, line_height
			}
			if composing || dragging || blink_elapsed / blink_period % 2 == 0 {
				text_field_band(state, x, 1, line_height, floating, theme.color_text)
			}
		}
	}
	return !state.layout.layout_failed
}
