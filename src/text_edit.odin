package sati

import "core:hash"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

@(private)
CARET_BLINK_PERIOD_NS :: u64(530_000_000)
@(private)
TEXT_UNDO_MAX         :: 64
@(private)
TEXT_UNDO_COALESCE_NS :: u64(800_000_000)

Text_Selection :: struct {
	anchor, cursor: int,
}

@(private)
Text_Composition :: struct {
	active:                 bool,
	start, end:             int,
	clause_start, clause_end: int,
}

@(private)
Text_Select_Granularity :: enum u8 {
	Char,
	Word,
	Line,
}

@(private)
Text_Edit_Kind :: enum u8 {
	None,
	Insert,
	Delete,
	Replace,
}

@(private)
Text_Undo_Entry :: struct {
	text:      string,
	selection: Text_Selection,
}

@(private)
Text_Input_View_State :: struct {
	scroll:    [2]f32,
	had_focus: bool,
}

@(private)
Text_Edit_State :: struct {
	allocator:        mem.Allocator,
	owner:            Element_ID,
	selection:        Text_Selection,
	composition:      Text_Composition,
	preferred_x:      f32,
	has_preferred_x:  bool,
	granularity:      Text_Select_Granularity,
	drag_anchor:      Text_Selection,
	last_activity_ns: u64,
	revision:         u64,
	tracked_len:      int,
	tracked_hash:     u64,
	undo_entries:     [dynamic]Text_Undo_Entry,
	undo_cursor:      int,
	last_edit_kind:   Text_Edit_Kind,
	last_edit_ns:     u64,
	edit_start, edit_length: int,
	run_buffer:       Text_Run_Buffer,
	preedit_text:     [dynamic]u8,
	masked_scratch:   [dynamic]u8,
}

Text_Input_Config :: struct {
	using box:      Box_Config,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	placeholder:    string,
	text_color:     Color,
	max_bytes:      int,
	multiline:      bool,
	password:       bool,
	read_only:      bool,
	disabled:       bool,
	revision:       u64,
	colors:         Control_Colors,
}

DEFAULT_TEXT_INPUT :: Text_Input_Config{
	box = {
		width   = {mode = .Fixed, value = 220},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 8, top = 5, bottom = 5},
	},
	font_size = 13,
}

Text_Input_Result :: struct {
	changed:      bool,
	submitted:    bool,
	focused:      bool,
	gained_focus: bool,
	lost_focus:   bool,
	composing:    bool,
	selection:    Text_Selection,
	response:     Response,
}

@(private)
Text_Edit_Line :: struct {
	byte_start, byte_end: int,
	y, height:            f32,
	run:                  Text_Run,
}

@(private)
text_edit_state_init :: proc(edit: ^Text_Edit_State, allocator: mem.Allocator) {
	edit.allocator = allocator
	edit.undo_entries.allocator = allocator
	edit.preedit_text.allocator = allocator
	edit.masked_scratch.allocator = allocator
	edit.run_buffer.glyphs.allocator = allocator
	edit.run_buffer.clusters.allocator = allocator
	edit.run_buffer.visual_order.allocator = allocator
}

@(private)
text_undo_reset :: proc(edit: ^Text_Edit_State) {
	for entry in edit.undo_entries {
		if entry.text != "" {delete(entry.text, edit.allocator)}
	}
	clear(&edit.undo_entries)
	edit.undo_cursor = 0
	edit.last_edit_kind = .None
	edit.last_edit_ns = 0
}

@(private)
text_edit_state_destroy :: proc(edit: ^Text_Edit_State) {
	text_undo_reset(edit)
	delete(edit.undo_entries)
	delete(edit.preedit_text)
	delete(edit.masked_scratch)
	delete(edit.run_buffer.glyphs)
	delete(edit.run_buffer.clusters)
	delete(edit.run_buffer.visual_order)
	edit^ = {}
}

@(private)
text_composition_clear :: proc(edit: ^Text_Edit_State) {
	edit.composition = {}
	clear(&edit.preedit_text)
}

@(private)
text_codepoint_offset_to_bytes :: proc(s: string, cp_index: int) -> int {
	if cp_index <= 0 {return 0}
	count := 0
	for _, byte_idx in s {
		if count == cp_index {return byte_idx}
		count += 1
	}
	return len(s)
}

@(private)
text_set_preedit :: proc(edit: ^Text_Edit_State, preedit: string, multiline: bool) {
	if edit.preedit_text.allocator.procedure == nil {
		edit.preedit_text.allocator = edit.allocator
	}
	clear(&edit.preedit_text)
	if preedit == "" {return}
	if multiline {
		append(&edit.preedit_text, ..transmute([]u8)preedit)
		return
	}
	for r in preedit {
		if r == '\r' || r == '\n' {continue}
		buf, n := utf8.encode_rune(r)
		append(&edit.preedit_text, ..buf[:n])
	}
}

@(private)
text_compose_display_source :: proc(real: string, edit: ^Text_Edit_State, alloc: mem.Allocator) -> string {
	if !edit.composition.active || len(edit.preedit_text) == 0 {
		return real
	}
	c_start := text_snap_utf8(real, clamp(edit.composition.start, 0, len(real)))
	c_end := text_snap_utf8(real, clamp(edit.composition.end, c_start, len(real)))
	pre := string(edit.preedit_text[:])
	out, err := make([]u8, c_start + len(pre) + (len(real) - c_end), alloc)
	if err != nil {return real}
	copy(out[:c_start], real[:c_start])
	copy(out[c_start:c_start + len(pre)], pre)
	copy(out[c_start + len(pre):], real[c_end:])
	return string(out)
}

@(private)
text_selection_bounds :: proc(sel: Text_Selection) -> (start, end: int, empty: bool) {
	if sel.anchor <= sel.cursor {
		return sel.anchor, sel.cursor, sel.anchor == sel.cursor
	}
	return sel.cursor, sel.anchor, false
}

@(private)
text_snap_utf8 :: proc(text: string, offset: int) -> int {
	if offset <= 0 {return 0}
	if offset >= len(text) {return len(text)}
	idx := offset
	for idx > 0 && (text[idx] & 0xC0) == 0x80 {
		idx -= 1
	}
	return idx
}

@(private)
text_clamp_selection :: proc(sel: Text_Selection, text: string) -> Text_Selection {
	return {
		anchor = text_snap_utf8(text, sel.anchor),
		cursor = text_snap_utf8(text, sel.cursor),
	}
}

@(private)
text_hash :: proc(text: string) -> u64 {
	return hash.fnv64a(transmute([]u8)text)
}

@(private)
Text_Char_Class :: enum u8 {
	Whitespace,
	Word,
	Punctuation,
}

@(private)
text_classify_rune :: proc(r: rune) -> Text_Char_Class {
	if unicode.is_white_space(r) {return .Whitespace}
	if unicode.is_letter(r) || unicode.is_number(r) || r == '_' {return .Word}
	return .Punctuation
}

@(private)
text_line_span_at :: proc(text: string, offset: int) -> (line_start, line_end: int) {
	pos := text_snap_utf8(text, offset)
	line_start = pos
	for line_start > 0 && text[line_start - 1] != '\n' {
		line_start -= 1
	}
	line_end = pos
	for line_end < len(text) && text[line_end] != '\n' {
		line_end += 1
	}
	return line_start, line_end
}

@(private)
text_rune_prev :: proc(text: string, offset: int) -> int {
	pos := text_snap_utf8(text, offset)
	if pos <= 0 {return 0}
	_, width := utf8.decode_last_rune_in_string(text[:pos])
	return max(pos - max(width, 1), 0)
}

@(private)
text_rune_next :: proc(text: string, offset: int) -> int {
	pos := text_snap_utf8(text, offset)
	if pos >= len(text) {return len(text)}
	_, width := utf8.decode_rune_in_string(text[pos:])
	return min(pos + max(width, 1), len(text))
}

@(private)
text_word_prev :: proc(text: string, offset: int) -> int {
	pos := text_snap_utf8(text, offset)
	if pos <= 0 {return 0}
	if text[pos - 1] == '\n' {return pos - 1}
	line_start, _ := text_line_span_at(text, pos)
	for pos > line_start {
		r, w := utf8.decode_last_rune_in_string(text[line_start:pos])
		if text_classify_rune(r) != .Whitespace {break}
		pos -= max(w, 1)
	}
	if pos == line_start {return line_start}
	r0, w0 := utf8.decode_last_rune_in_string(text[line_start:pos])
	cls := text_classify_rune(r0)
	pos -= max(w0, 1)
	for pos > line_start {
		r, w := utf8.decode_last_rune_in_string(text[line_start:pos])
		if text_classify_rune(r) != cls {break}
		pos -= max(w, 1)
	}
	return pos
}

@(private)
text_word_next :: proc(text: string, offset: int) -> int {
	pos := text_snap_utf8(text, offset)
	if pos >= len(text) {return len(text)}
	if text[pos] == '\n' {return pos + 1}
	_, line_end := text_line_span_at(text, pos)
	for pos < line_end {
		r, w := utf8.decode_rune_in_string(text[pos:line_end])
		if text_classify_rune(r) != .Whitespace {break}
		pos += max(w, 1)
	}
	if pos == line_end {return line_end}
	r0, w0 := utf8.decode_rune_in_string(text[pos:line_end])
	cls := text_classify_rune(r0)
	pos += max(w0, 1)
	for pos < line_end {
		r, w := utf8.decode_rune_in_string(text[pos:line_end])
		if text_classify_rune(r) != cls {break}
		pos += max(w, 1)
	}
	return pos
}

@(private)
text_word_range_at :: proc(text: string, offset: int) -> Text_Selection {
	line_start, line_end := text_line_span_at(text, offset)
	if line_start == line_end {return {line_start, line_end}}
	pos := clamp(text_snap_utf8(text, offset), line_start, line_end)
	cls: Text_Char_Class
	if pos < line_end {
		r, _ := utf8.decode_rune_in_string(text[pos:line_end])
		cls = text_classify_rune(r)
	} else {
		r, w := utf8.decode_last_rune_in_string(text[line_start:pos])
		cls = text_classify_rune(r)
		pos -= max(w, 1)
	}
	start := pos
	for start > line_start {
		r, w := utf8.decode_last_rune_in_string(text[line_start:start])
		if text_classify_rune(r) != cls {break}
		start -= max(w, 1)
	}
	end := pos
	for end < line_end {
		r, w := utf8.decode_rune_in_string(text[end:line_end])
		if text_classify_rune(r) != cls {break}
		end += max(w, 1)
	}
	return {start, end}
}

@(private)
text_select_unit_at :: proc(granularity: Text_Select_Granularity, text: string, offset: int) -> Text_Selection {
	pos := text_snap_utf8(text, offset)
	switch granularity {
	case .Char:
		return {pos, pos}
	case .Word:
		return text_word_range_at(text, pos)
	case .Line:
		ls, le := text_line_span_at(text, pos)
		if le < len(text) && text[le] == '\n' {le += 1}
		return {ls, le}
	}
	return {pos, pos}
}

@(private)
text_extend_granular_select :: proc(
	granularity: Text_Select_Granularity,
	anchor: Text_Selection,
	text: string,
	pos: int,
) -> Text_Selection {
	unit := text_select_unit_at(granularity, text, pos)
	a_min, a_max, a_empty := text_selection_bounds(anchor)
	u_min, u_max, _ := text_selection_bounds(unit)
	if pos < a_min {
		return {anchor = a_max, cursor = u_min}
	}
	if a_max < pos || a_empty {
		return {anchor = a_min, cursor = u_max}
	}
	return anchor
}

@(private)
text_mask_password :: proc(real: string, out: ^[dynamic]u8) -> string {
	clear(out)
	if len(real) == 0 {return ""}
	bullet := "\xe2\x80\xa2"
	for _ in real {
		append(out, ..transmute([]u8)bullet)
	}
	return string(out[:])
}

@(private)
text_real_to_display_offset :: proc(real, display: string, real_offset: int, password: bool) -> int {
	clamped := text_snap_utf8(real, real_offset)
	if !password {return clamped}
	rune_idx := 0
	for _ in real[:clamped] {
		rune_idx += 1
	}
	d := 0
	for count := 0; count < rune_idx && d < len(display); count += 1 {
		_, w := utf8.decode_rune_in_string(display[d:])
		d += max(w, 1)
	}
	return d
}

@(private)
text_display_to_real_offset :: proc(real, display: string, display_offset: int, password: bool) -> int {
	clamped := text_snap_utf8(display, display_offset)
	if !password {return clamped}
	rune_idx := 0
	for _ in display[:clamped] {
		rune_idx += 1
	}
	r := 0
	for count := 0; count < rune_idx && r < len(real); count += 1 {
		_, w := utf8.decode_rune_in_string(real[r:])
		r += max(w, 1)
	}
	return r
}

@(private)
text_clone_run_slices :: proc(run: ^Text_Run, allocator: mem.Allocator) {
	if len(run.glyphs) > 0 {
		if cloned, err := slice.clone(run.glyphs, allocator); err == nil {
			run.glyphs = cloned
		}
	}
	if len(run.clusters) > 0 {
		if cloned, err := slice.clone(run.clusters, allocator); err == nil {
			run.clusters = cloned
		}
	}
	if len(run.visual_order) > 0 {
		if cloned, err := slice.clone(run.visual_order, allocator); err == nil {
			run.visual_order = cloned
		}
	}
}

@(private)
text_edit_shape_line :: proc(
	state: ^State,
	line_text: string,
	font: Font,
	font_size: u16,
	spacing: f32,
	run_buffer: ^Text_Run_Buffer,
	allocator: mem.Allocator,
) -> Text_Run {
	has_real_font := !state.headless || font != DEFAULT_FONT || state.fonts.font_default != DEFAULT_FONT || state.fonts.builtin_font != DEFAULT_FONT
	if has_real_font {
		if run, ok := shape_text(&state.fonts, font, font_size, state.layout.pixel_density, spacing, line_text, allocator, positions = true, editable = run_buffer); ok {
			text_clone_run_slices(&run, allocator)
			return run
		}
	}
	// Deterministic fallback metrics (used in headless tests when no font is loaded).
	glyph_h := f32(font_size > 0 ? font_size : 13)
	glyph_w := max(glyph_h * 0.6 + spacing, 1)
	ascent := glyph_h * 0.8
	if len(line_text) == 0 {
		return {width = 0, height = glyph_h, ascent = ascent}
	}
	rune_count := 0
	for _ in line_text {rune_count += 1}
	clusters, cerr := make([]Text_Cluster, rune_count, allocator)
	order, oerr := make([]int, rune_count, allocator)
	if cerr != nil || oerr != nil {
		return {width = f32(rune_count) * glyph_w, height = glyph_h, ascent = ascent}
	}
	idx := 0
	x: f32 = 0
	for r, offset in line_text {
		w := utf8.rune_size(r)
		clusters[idx] = {
			first        = offset,
			last         = offset + w,
			visual_index = idx,
			left         = x,
			right        = x + glyph_w,
		}
		order[idx] = idx
		x += glyph_w
		idx += 1
	}
	return {
		clusters     = clusters[:idx],
		visual_order = order[:idx],
		width        = x,
		height       = glyph_h,
		ascent       = ascent,
	}
}

@(private)
text_edit_build_lines :: proc(
	state: ^State,
	text: string,
	font: Font,
	font_size: u16,
	line_height_cfg: u16,
	spacing: f32,
	run_buffer: ^Text_Run_Buffer,
	allocator: mem.Allocator,
) -> (lines: [dynamic]Text_Edit_Line, max_width, total_height: f32) {
	lines.allocator = allocator
	y: f32 = 0
	start := 0
	for i := 0; i <= len(text); i += 1 {
		if i < len(text) && text[i] != '\n' {continue}
		slice_str := text[start:i]
		run := text_edit_shape_line(state, slice_str, font, font_size, spacing, run_buffer, allocator)
		lh := line_height_cfg != 0 ? f32(line_height_cfg) : run.height
		if lh <= 0 {lh = f32(font_size)}
		append(&lines, Text_Edit_Line{
			byte_start = start,
			byte_end   = i,
			y          = y,
			height     = lh,
			run        = run,
		})
		max_width = max(max_width, run.width)
		y += lh
		start = i + 1
	}
	return lines, max_width, y
}

@(private)
text_run_x_for_offset :: proc(run: Text_Run, line_byte_offset: int) -> f32 {
	if len(run.clusters) == 0 {return 0}
	if line_byte_offset <= 0 {
		c := run.clusters[0]
		return c.rtl ? c.right : c.left
	}
	for c in run.clusters {
		if line_byte_offset == c.first {
			return c.rtl ? c.right : c.left
		}
		if line_byte_offset < c.last {
			return c.rtl ? c.right : c.left
		}
		if line_byte_offset == c.last {
			return c.rtl ? c.left : c.right
		}
	}
	last := run.clusters[len(run.clusters) - 1]
	return last.rtl ? last.left : run.width
}

@(private)
text_run_offset_for_x :: proc(run: Text_Run, line_len: int, x: f32) -> int {
	if len(run.visual_order) == 0 || len(run.clusters) == 0 || line_len == 0 {return 0}
	if x <= 0 {
		first := run.clusters[run.visual_order[0]]
		return first.rtl ? first.last : first.first
	}
	for ci in run.visual_order {
		c := run.clusters[ci]
		mid := (c.left + c.right) * 0.5
		if x <= mid {return c.rtl ? c.last : c.first}
		if x <= c.right {return c.rtl ? c.first : c.last}
	}
	last := run.clusters[run.visual_order[len(run.visual_order) - 1]]
	return last.rtl ? last.first : last.last
}

@(private)
text_run_selection_rects :: proc(
	run: Text_Run,
	line_start, line_end: int,
	sel_start, sel_end: int,
	y, line_height: f32,
	out: ^[dynamic]Bounds,
) {
	if sel_end <= line_start || sel_start > line_end {return}
	local_start := max(sel_start - line_start, 0)
	local_end := min(sel_end - line_start, line_end - line_start)
	has_span := false
	span_left, span_right: f32
	if local_end > local_start && len(run.clusters) > 0 && len(run.visual_order) > 0 {
		for ci in run.visual_order {
			c := run.clusters[ci]
			if c.last > local_start && c.first < local_end {
				if !has_span {
					span_left, span_right = c.left, c.right
					has_span = true
				} else if c.left <= span_right + 0.01 {
					span_right = max(span_right, c.right)
				} else {
					append(out, Bounds{span_left, y, span_right - span_left, line_height})
					span_left, span_right = c.left, c.right
				}
			}
		}
		if has_span {
			append(out, Bounds{span_left, y, span_right - span_left, line_height})
		}
	}
	if sel_end > line_end && sel_start <= line_end {
		newline_w := max(line_height * 0.35, 5)
		append(out, Bounds{run.width, y, newline_w, line_height})
	}
}

@(private)
text_line_index_for_offset :: proc(lines: []Text_Edit_Line, display_offset: int) -> int {
	for line, idx in lines {
		if display_offset <= line.byte_end || idx == len(lines) - 1 {
			return idx
		}
	}
	return 0
}

@(private)
text_step_cluster_left :: proc(lines: []Text_Edit_Line, display_text: string, display_offset: int) -> int {
	pos := text_snap_utf8(display_text, display_offset)
	if pos <= 0 {return 0}
	line_idx := text_line_index_for_offset(lines, pos)
	line := lines[line_idx]
	if pos == line.byte_start {
		return max(pos - 1, 0)
	}
	local := pos - line.byte_start
	if len(line.run.clusters) > 0 {
		for i := len(line.run.clusters) - 1; i >= 0; i -= 1 {
			c := line.run.clusters[i]
			if c.first < local {return line.byte_start + c.first}
		}
	}
	return text_rune_prev(display_text, pos)
}

@(private)
text_step_cluster_right :: proc(lines: []Text_Edit_Line, display_text: string, display_offset: int) -> int {
	pos := text_snap_utf8(display_text, display_offset)
	if pos >= len(display_text) {return len(display_text)}
	line_idx := text_line_index_for_offset(lines, pos)
	line := lines[line_idx]
	if pos == line.byte_end {
		return min(pos + 1, len(display_text))
	}
	local := pos - line.byte_start
	if len(line.run.clusters) > 0 {
		for c in line.run.clusters {
			if c.last > local {return line.byte_start + c.last}
		}
	}
	return text_rune_next(display_text, pos)
}

@(private)
text_caret_coords :: proc(lines: []Text_Edit_Line, display_offset: int) -> (line_idx: int, x, y, height: f32) {
	if len(lines) == 0 {return 0, 0, 0, 14}
	line_idx = text_line_index_for_offset(lines, display_offset)
	line := lines[line_idx]
	local := clamp(display_offset - line.byte_start, 0, line.byte_end - line.byte_start)
	x = text_run_x_for_offset(line.run, local)
	return line_idx, x, line.y, line.height
}

@(private)
text_hit_test :: proc(
	lines: []Text_Edit_Line,
	real_text, display_text: string,
	password: bool,
	origin: [2]f32,
	scroll: [2]f32,
	pointer: [2]f32,
) -> int {
	if len(lines) == 0 {return 0}
	local_x := pointer.x - origin.x + scroll.x
	local_y := pointer.y - origin.y + scroll.y
	chosen := len(lines) - 1
	if local_y < lines[0].y {
		chosen = 0
	} else {
		for line, i in lines {
			if local_y < line.y + line.height {
				chosen = i
				break
			}
		}
	}
	line := lines[chosen]
	local_off := text_run_offset_for_x(line.run, line.byte_end - line.byte_start, local_x)
	display_off := clamp(line.byte_start + local_off, line.byte_start, line.byte_end)
	return text_display_to_real_offset(real_text, display_text, display_off, password)
}

@(private)
text_buffer_replace :: proc(
	buffer: ^[dynamic]u8,
	start, end: int,
	replacement: string,
	max_bytes: int,
	multiline: bool,
	scratch: mem.Allocator,
) -> (new_cursor: int, changed: bool) {
	if buffer == nil {return start, false}
	cur_str := string(buffer[:])
	s := text_snap_utf8(cur_str, min(start, end))
	e := text_snap_utf8(cur_str, max(start, end))

	clean := make([dynamic]u8, 0, len(replacement), scratch)
	bytes := transmute([]u8)replacement
	for i := 0; i < len(bytes); {
		b := bytes[i]
		if b == '\r' {
			if i + 1 < len(bytes) && bytes[i + 1] == '\n' {i += 1}
			append(&clean, u8(multiline ? '\n' : ' '))
			i += 1
			continue
		}
		if b == '\n' {
			append(&clean, u8(multiline ? '\n' : ' '))
			i += 1
			continue
		}
		if b == '\t' {
			append(&clean, u8(' '))
			i += 1
			continue
		}
		if b < 0x20 || b == 0x7F {
			i += 1
			continue
		}
		if b < 0x80 {
			append(&clean, b)
			i += 1
			continue
		}
		r, w := utf8.decode_rune_in_string(replacement[i:])
		if r == utf8.RUNE_ERROR && w <= 1 {
			i += 1
			continue
		}
		for k in 0 ..< w {append(&clean, bytes[i + k])}
		i += w
	}

	insert_slice := clean[:]
	if max_bytes > 0 {
		remaining_len := len(buffer^) - (e - s)
		avail := max(max_bytes - remaining_len, 0)
		if len(insert_slice) > avail {
			cut := text_snap_utf8(string(insert_slice), avail)
			insert_slice = insert_slice[:cut]
		}
	}

	if e == s && len(insert_slice) == 0 {
		return s, false
	}

	old_len := len(buffer^)
	tail_len := old_len - e
	new_len := old_len - (e - s) + len(insert_slice)
	if new_len > old_len {
		if resize(buffer, new_len) != nil {return s, false}
		if tail_len > 0 {copy(buffer[s + len(insert_slice):new_len], buffer[e:old_len])}
	} else {
		if tail_len > 0 {copy(buffer[s + len(insert_slice):new_len], buffer[e:old_len])}
		resize(buffer, new_len)
	}
	if len(insert_slice) > 0 {
		copy(buffer[s:s + len(insert_slice)], insert_slice)
	}
	return s + len(insert_slice), true
}

@(private)
text_undo_push_snapshot :: proc(edit: ^Text_Edit_State, text: string, sel: Text_Selection) {
	for i := len(edit.undo_entries) - 1; i > edit.undo_cursor && i >= 0; i -= 1 {
		evicted := pop(&edit.undo_entries)
		if evicted.text != "" {delete(evicted.text, edit.allocator)}
	}
	cloned, err := strings.clone(text, edit.allocator)
	if err != nil {return}
	if len(edit.undo_entries) >= TEXT_UNDO_MAX {
		oldest := edit.undo_entries[0]
		if oldest.text != "" {delete(oldest.text, edit.allocator)}
		ordered_remove(&edit.undo_entries, 0)
	}
	if _, aerr := append(&edit.undo_entries, Text_Undo_Entry{text = cloned, selection = sel}); aerr != nil {
		if cloned != "" {delete(cloned, edit.allocator)}
		return
	}
	edit.undo_cursor = len(edit.undo_entries) - 1
}

@(private)
text_undo_ensure_baseline :: proc(edit: ^Text_Edit_State, text: string, sel: Text_Selection) {
	if len(edit.undo_entries) == 0 {
		text_undo_push_snapshot(edit, text, sel)
	}
}

@(private)
text_undo_commit :: proc(
	edit: ^Text_Edit_State,
	new_text: string,
	new_sel: Text_Selection,
	kind: Text_Edit_Kind,
	coalesce_candidate: bool,
	now_ns: u64,
) {
	if len(edit.undo_entries) == 0 {
		text_undo_push_snapshot(edit, new_text, new_sel)
		edit.last_edit_kind = kind
		edit.last_edit_ns = now_ns
		return
	}
	should_coalesce := coalesce_candidate &&
		kind == .Insert &&
		edit.last_edit_kind == .Insert &&
		edit.undo_cursor == len(edit.undo_entries) - 1 &&
		edit.undo_cursor > 0 &&
		now_ns - edit.last_edit_ns <= TEXT_UNDO_COALESCE_NS
	if should_coalesce {
		entry := &edit.undo_entries[edit.undo_cursor]
		cloned, err := strings.clone(new_text, edit.allocator)
		if err == nil {
			if entry.text != "" {delete(entry.text, edit.allocator)}
			entry.text = cloned
			entry.selection = new_sel
			edit.last_edit_ns = now_ns
			return
		}
	}
	text_undo_push_snapshot(edit, new_text, new_sel)
	edit.last_edit_kind = kind
	edit.last_edit_ns = now_ns
}

@(private)
text_buffer_apply_snapshot :: proc(buffer: ^[dynamic]u8, snapshot: string, max_bytes: int) -> bool {
	s := snapshot
	if max_bytes > 0 && len(s) > max_bytes {
		s = s[:text_snap_utf8(s, max_bytes)]
	}
	if resize(buffer, len(s)) != nil {return false}
	if len(s) > 0 {copy(buffer[:], transmute([]u8)s)}
	return true
}

@(private)
text_undo_apply :: proc(edit: ^Text_Edit_State, buffer: ^[dynamic]u8, max_bytes: int) -> bool {
	if edit.undo_cursor <= 0 || edit.undo_cursor >= len(edit.undo_entries) {return false}
	edit.undo_cursor -= 1
	entry := edit.undo_entries[edit.undo_cursor]
	if !text_buffer_apply_snapshot(buffer, entry.text, max_bytes) {return false}
	edit.selection = text_clamp_selection(entry.selection, string(buffer[:]))
	edit.last_edit_kind = .None
	edit.has_preferred_x = false
	return true
}

@(private)
text_redo_apply :: proc(edit: ^Text_Edit_State, buffer: ^[dynamic]u8, max_bytes: int) -> bool {
	if edit.undo_cursor + 1 >= len(edit.undo_entries) {return false}
	edit.undo_cursor += 1
	entry := edit.undo_entries[edit.undo_cursor]
	if !text_buffer_apply_snapshot(buffer, entry.text, max_bytes) {return false}
	edit.selection = text_clamp_selection(entry.selection, string(buffer[:]))
	edit.last_edit_kind = .None
	edit.has_preferred_x = false
	return true
}

@(private)
text_contains_whitespace :: proc(s: string) -> bool {
	for r in s {
		if unicode.is_white_space(r) {return true}
	}
	return false
}

@(private)
text_apply_edit :: proc(
	edit: ^Text_Edit_State,
	buffer: ^[dynamic]u8,
	start, end: int,
	replacement: string,
	kind: Text_Edit_Kind,
	coalesce: bool,
	config: Text_Input_Config,
	now_ns: u64,
	scratch: mem.Allocator,
) -> bool {
	if !config.password {
		text_undo_ensure_baseline(edit, string(buffer[:]), edit.selection)
	}
	next_cursor, changed := text_buffer_replace(buffer, start, end, replacement, config.max_bytes, config.multiline, scratch)
	if !changed {return false}
	edit.selection = {next_cursor, next_cursor}
	edit.has_preferred_x = false
	edit.last_activity_ns = now_ns
	if !config.password {
		text_undo_commit(edit, string(buffer[:]), edit.selection, kind, coalesce && start == end && !text_contains_whitespace(replacement), now_ns)
	}
	return true
}

text_input :: proc(
	buffer: ^[dynamic]u8,
	config: Text_Input_Config = DEFAULT_TEXT_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Text_Input_Result {
	if buffer == nil {return {}}
	if buffer.allocator.procedure == nil {buffer.allocator = context.allocator}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return {}}
	defer close_element(state)

	response := interact(element, {text_input = true, disabled = config.disabled}, ctx)
	if response.hovered {
		set_cursor(config.disabled ? .Not_Allowed : .Text, ctx)
	} else if !config.disabled && (response.captured || response.dragging) {
		set_cursor(.Text, ctx)
	}

	palette := get_palette(ctx)
	style := config.box
	if style.color == nil {
		style.color = config.disabled ? Color(palette.color_sidebar) : Color(palette.color_input)
	}
	border_color := control_border_color(palette, config.colors, config.disabled, response)
	border := [1]Border{{width = insets(1), color = border_color}}
	if len(style.border) == 0 {style.border = border[:]}
	if !configure_open_element(state, style) {return {}}

	font_size := config.font_size > 0 ? config.font_size : 13
	spacing := f32(config.letter_spacing)
	scratch := scratch_allocator(&state.scratch)
	edit := &state.text_edit
	now_ns := state.frame_time_ns

	view, _ := element_state(Text_Input_View_State, element, ctx)
	has_focus := state.interaction.focus.id == element && !config.disabled
	prev_had_focus := view != nil && view.had_focus
	gained_focus := has_focus && !prev_had_focus
	lost_focus := !has_focus && prev_had_focus
	if view != nil {view.had_focus = has_focus}

	real_text := string(buffer[:])
	if has_focus {
		if edit.owner != element {
			edit.owner = element
			text_composition_clear(edit)
			edit.has_preferred_x = false
			edit.granularity = .Char
			edit.drag_anchor = {}
			edit.last_activity_ns = now_ns
			text_undo_reset(edit)
			if !config.multiline && !response.pressed && gained_focus && state.interaction.focus.visible {
				edit.selection = {0, len(real_text)}
			} else {
				edit.selection = {len(real_text), len(real_text)}
			}
			edit.revision = config.revision
			edit.tracked_len = len(real_text)
			edit.tracked_hash = text_hash(real_text)
			if !config.password {
				text_undo_ensure_baseline(edit, real_text, edit.selection)
			}
		} else {
			cur_hash := text_hash(real_text)
			if config.revision != edit.revision || len(real_text) != edit.tracked_len || cur_hash != edit.tracked_hash {
				text_composition_clear(edit)
				edit.selection = text_clamp_selection(edit.selection, real_text)
				edit.granularity = .Char
				edit.drag_anchor = {}
				edit.has_preferred_x = false
				edit.revision = config.revision
				edit.tracked_len = len(real_text)
				edit.tracked_hash = cur_hash
				text_undo_reset(edit)
				if !config.password {
					text_undo_ensure_baseline(edit, real_text, edit.selection)
				}
			}
		}
	} else if edit.owner == element {
		edit.owner = {}
		text_composition_clear(edit)
		text_undo_reset(edit)
	}

	viewport_bounds, has_bounds := previous_bounds("viewport", ctx)
	scroll := view != nil ? view.scroll : [2]f32{}

	shape_display_lines :: proc(
		state: ^State,
		edit: ^Text_Edit_State,
		real: string,
		cfg: Text_Input_Config,
		fs: u16,
		sp: f32,
		alloc: mem.Allocator,
	) -> (src, disp: string, lines: [dynamic]Text_Edit_Line, max_w, total_h: f32) {
		src = text_compose_display_source(real, edit, alloc)
		disp = cfg.password ? text_mask_password(src, &edit.masked_scratch) : src
		lines, max_w, total_h = text_edit_build_lines(state, disp, cfg.font, fs, cfg.line_height, sp, &edit.run_buffer, alloc)
		return
	}

	source_text, display_text, lines, max_width, total_height := shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)

	content_y_offset :: proc(cfg: Text_Input_Config, vp: Bounds, has_vp: bool, total_h: f32) -> f32 {
		if cfg.multiline {return 0}
		vp_h := vp.height
		if !has_vp {
			if cfg.height.mode == .Fixed {
				vp_h = max(cfg.height.value - cfg.padding.top - cfg.padding.bottom, 0)
			} else {
				return 0
			}
		}
		return max((vp_h - total_h) * 0.5, 0)
	}

	y_pad := content_y_offset(config, viewport_bounds, has_bounds, total_height)
	origin := [2]f32{viewport_bounds.x, viewport_bounds.y + y_pad}

	changed := false
	submitted := false
	reveal_caret := gained_focus

	// Mouse wheel scrolling on hovered multiline field.
	if config.multiline && response.hovered && has_bounds && total_height > viewport_bounds.height {
		for &event in state.interaction.input.events {
			if event.kind == .Wheel && !event.consumed {
				scroll.y = clamp(scroll.y - event.wheel_delta.y * state.scroll_step, 0, max(total_height - viewport_bounds.height, 0))
				event.consumed = true
				request_frame(ctx)
			}
		}
	}

	// Pointer press & granular drag selection.
	if has_focus && has_bounds && !config.disabled {
		if response.pressed {
			if edit.composition.active {
				text_composition_clear(edit)
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
			}
			press_real := text_hit_test(lines[:], real_text, display_text, config.password, origin, scroll, response.press_origin)
			is_shift := .Shift in response.press_modifiers
			gran := Text_Select_Granularity.Char
			if response.press_count == 2 {gran = .Word} else if response.press_count >= 3 {gran = .Line}
			if is_shift {
				anchor_min, anchor_max, _ := text_selection_bounds(edit.drag_anchor)
				sel_min, sel_max, _ := text_selection_bounds(edit.selection)
				can_keep_anchor := edit.granularity != .Char &&
					anchor_min < anchor_max &&
					anchor_max <= len(real_text) &&
					sel_min <= anchor_min &&
					anchor_max <= sel_max
				if can_keep_anchor {
					edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, press_real)
				} else if gran == .Char {
					edit.granularity = .Char
					edit.drag_anchor = {}
					edit.selection.cursor = press_real
				} else {
					edit.granularity = gran
					edit.drag_anchor = {edit.selection.anchor, edit.selection.anchor}
					edit.selection = text_extend_granular_select(gran, edit.drag_anchor, real_text, press_real)
				}
			} else if gran == .Char {
				edit.granularity = .Char
				edit.drag_anchor = {}
				edit.selection = {press_real, press_real}
			} else {
				edit.granularity = gran
				edit.drag_anchor = text_select_unit_at(gran, real_text, press_real)
				edit.selection = edit.drag_anchor
			}
			if (response.captured || response.dragging) && response.pointer_position != response.press_origin {
				drag_real := text_hit_test(lines[:], real_text, display_text, config.password, origin, scroll, response.pointer_position)
				if edit.granularity != .Char {
					edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, drag_real)
				} else {
					edit.selection.cursor = drag_real
				}
			}
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal_caret = true
			request_frame(ctx)
		} else if response.captured || response.dragging {
			drag_real := text_hit_test(lines[:], real_text, display_text, config.password, origin, scroll, response.pointer_position)
			if edit.granularity != .Char {
				edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, drag_real)
			} else {
				edit.selection.cursor = drag_real
			}
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal_caret = true
			request_frame(ctx)
		}
	}

	// Chronological keyboard & text-input event stream for focused target.
	if has_focus {
		events := state.interaction.input.events[:]
		for &event in events {
			if event.consumed || event.target != element {continue}
			if event.kind == .Text_Edit {
				event.consumed = true
				if config.read_only {continue}
				preedit := input_event_text(&state.interaction.input, event)
				if preedit == "" {
					if edit.composition.active {
						text_composition_clear(edit)
						edit.last_activity_ns = now_ns
						reveal_caret = true
						request_frame(ctx)
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
					continue
				}
				if !edit.composition.active {
					sel_start, sel_end, _ := text_selection_bounds(edit.selection)
					edit.composition.active = true
					edit.composition.start = sel_start
					edit.composition.end = sel_end
				}
				text_set_preedit(edit, preedit, config.multiline)
				pre_str := string(edit.preedit_text[:])
				if len(pre_str) == 0 {
					text_composition_clear(edit)
				} else if event.edit_start < 0 {
					edit.composition.clause_start = len(pre_str)
					edit.composition.clause_end = len(pre_str)
				} else {
					cs := text_codepoint_offset_to_bytes(pre_str, int(event.edit_start))
					cl := max(int(event.edit_length), 0)
					ce := text_codepoint_offset_to_bytes(pre_str, int(event.edit_start) + cl)
					edit.composition.clause_start = clamp(cs, 0, len(pre_str))
					edit.composition.clause_end = clamp(ce, edit.composition.clause_start, len(pre_str))
				}
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns
				reveal_caret = true
				request_frame(ctx)
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
				continue
			}
			if event.kind == .Text_Input {
				event.consumed = true
				if config.read_only {continue}
				text_in := input_event_text(&state.interaction.input, event)
				if text_in == "" {
					if edit.composition.active {
						text_composition_clear(edit)
						edit.last_activity_ns = now_ns
						reveal_caret = true
						request_frame(ctx)
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
					continue
				}
				sel_start, sel_end, _ := text_selection_bounds(edit.selection)
				if edit.composition.active {
					sel_start = text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
					sel_end = text_snap_utf8(real_text, clamp(edit.composition.end, sel_start, len(real_text)))
					text_composition_clear(edit)
				}
				kind: Text_Edit_Kind = sel_start == sel_end ? .Insert : .Replace
				if text_apply_edit(edit, buffer, sel_start, sel_end, text_in, kind, true, config, now_ns, scratch) {
					changed = true
					reveal_caret = true
					request_frame(ctx)
					real_text = string(buffer[:])
				}
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
				continue
			}
			if event.kind != .Key_Down {continue}
			if edit.composition.active {
				if event.modifiers == {} && event.key == .Escape {
					text_composition_clear(edit)
					edit.last_activity_ns = now_ns
					reveal_caret = true
					event.consumed = true
					request_frame(ctx)
					source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					continue
				}
				text_composition_clear(edit)
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
			}

			mods := event.modifiers
			shift := .Shift in mods
			word := WORD_MODIFIER in mods
			primary := PRIMARY_MODIFIER in mods
			nav_mods_ok := (mods - {.Shift, WORD_MODIFIER, PRIMARY_MODIFIER}) == {}
			del_mods_ok := (mods - {.Shift, WORD_MODIFIER}) == {}
			enter_mods_ok := (mods - {.Shift, PRIMARY_MODIFIER}) == {}
			sel_start, sel_end, sel_empty := text_selection_bounds(edit.selection)
			handled := true
			move_or_edit := true

			switch {
			case mods == {PRIMARY_MODIFIER} && event.key == .A:
				edit.selection = {0, len(real_text)}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case mods == {PRIMARY_MODIFIER} && event.key == .C:
				move_or_edit = false
				if !config.password && !sel_empty {
					_ = set_clipboard_text(real_text[sel_start:sel_end], ctx)
				}

			case mods == {PRIMARY_MODIFIER} && event.key == .X:
				if !config.password && !sel_empty {
					_ = set_clipboard_text(real_text[sel_start:sel_end], ctx)
					if !config.read_only && text_apply_edit(edit, buffer, sel_start, sel_end, "", .Delete, false, config, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
				}

			case mods == {PRIMARY_MODIFIER} && event.key == .V:
				if !config.read_only {
					pasted, ok := get_clipboard_text(scratch, ctx)
					if ok && pasted != "" {
						if text_apply_edit(edit, buffer, sel_start, sel_end, pasted, .Replace, false, config, now_ns, scratch) {
							changed = true
							real_text = string(buffer[:])
							source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
						}
					}
				}

			case mods == {PRIMARY_MODIFIER} && event.key == .Z:
				if !config.read_only && !config.password && text_undo_apply(edit, buffer, config.max_bytes) {
					changed = true
					edit.last_activity_ns = now_ns
					real_text = string(buffer[:])
					source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
				}

			case mods == ({PRIMARY_MODIFIER, .Shift}) && event.key == .Z || (mods == {.Ctrl} && event.key == .Y):
				if !config.read_only && !config.password && text_redo_apply(edit, buffer, config.max_bytes) {
					changed = true
					edit.last_activity_ns = now_ns
					real_text = string(buffer[:])
					source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
				}

			case del_mods_ok && event.key == .Backspace:
				if !config.read_only {
					del_start, del_end := sel_start, sel_end
					if sel_empty && del_start > 0 {
						if word {
							del_start = text_word_prev(real_text, del_end)
						} else if config.password {
							del_start = text_rune_prev(real_text, del_end)
						} else {
							disp_off := text_real_to_display_offset(real_text, display_text, del_end, config.password)
							prev_disp := text_step_cluster_left(lines[:], display_text, disp_off)
							del_start = text_display_to_real_offset(real_text, display_text, prev_disp, config.password)
						}
					}
					if del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, config, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
				}

			case del_mods_ok && event.key == .Delete:
				if !config.read_only {
					del_start, del_end := sel_start, sel_end
					if sel_empty && del_end < len(real_text) {
						if word {
							del_end = text_word_next(real_text, del_start)
						} else if config.password {
							del_end = text_rune_next(real_text, del_start)
						} else {
							disp_off := text_real_to_display_offset(real_text, display_text, del_start, config.password)
							next_disp := text_step_cluster_right(lines[:], display_text, disp_off)
							del_end = text_display_to_real_offset(real_text, display_text, next_disp, config.password)
						}
					}
					if del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, config, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
				}

			case enter_mods_ok && (event.key == .Enter || event.key == .Keypad_Enter):
				if !config.multiline || primary {
					submitted = true
					move_or_edit = false
				} else if !config.read_only {
					if text_apply_edit(edit, buffer, sel_start, sel_end, "\n", .Insert, false, config, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, config, font_size, spacing, scratch)
					}
				}

			case nav_mods_ok && event.key == .Left:
				if !shift && !sel_empty {
					edit.selection = {sel_start, sel_start}
				} else {
					next: int
					if word && !config.password {
						next = text_word_prev(real_text, edit.selection.cursor)
					} else if primary && WORD_MODIFIER != PRIMARY_MODIFIER {
						ls, _ := text_line_span_at(real_text, edit.selection.cursor)
						next = ls
					} else if word && config.password {
						next = 0
					} else if config.password {
						next = text_rune_prev(real_text, edit.selection.cursor)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text, edit.selection.cursor, config.password)
						prev_disp := text_step_cluster_left(lines[:], display_text, disp_off)
						next = text_display_to_real_offset(real_text, display_text, prev_disp, config.password)
					}
					edit.selection.cursor = next
					if !shift {edit.selection.anchor = next}
				}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case nav_mods_ok && event.key == .Right:
				if !shift && !sel_empty {
					edit.selection = {sel_end, sel_end}
				} else {
					next: int
					if word && !config.password {
						next = text_word_next(real_text, edit.selection.cursor)
					} else if primary && WORD_MODIFIER != PRIMARY_MODIFIER {
						_, le := text_line_span_at(real_text, edit.selection.cursor)
						next = le
					} else if word && config.password {
						next = len(real_text)
					} else if config.password {
						next = text_rune_next(real_text, edit.selection.cursor)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text, edit.selection.cursor, config.password)
						next_disp := text_step_cluster_right(lines[:], display_text, disp_off)
						next = text_display_to_real_offset(real_text, display_text, next_disp, config.password)
					}
					edit.selection.cursor = next
					if !shift {edit.selection.anchor = next}
				}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case nav_mods_ok && event.key == .Home:
				next := 0
				if !primary && config.multiline {
					next, _ = text_line_span_at(real_text, edit.selection.cursor)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case nav_mods_ok && event.key == .End:
				next: int
				if primary || !config.multiline {
					next = len(real_text)
				} else {
					_, next = text_line_span_at(real_text, edit.selection.cursor)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case config.multiline && nav_mods_ok && event.key == .Up:
				base_real := (!shift && !sel_empty) ? sel_start : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text, base_real, config.password)
				li, cx, _, _ := text_caret_coords(lines[:], disp_off)
				if !edit.has_preferred_x {
					edit.preferred_x = cx
					edit.has_preferred_x = true
				}
				target_disp: int
				if li == 0 {
					target_disp = lines[0].byte_start
				} else {
					prev_line := lines[li - 1]
					local_off := text_run_offset_for_x(prev_line.run, prev_line.byte_end - prev_line.byte_start, edit.preferred_x)
					target_disp = prev_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text, target_disp, config.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns

			case config.multiline && nav_mods_ok && event.key == .Down:
				base_real := (!shift && !sel_empty) ? sel_end : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text, base_real, config.password)
				li, cx, _, _ := text_caret_coords(lines[:], disp_off)
				if !edit.has_preferred_x {
					edit.preferred_x = cx
					edit.has_preferred_x = true
				}
				target_disp: int
				if li >= len(lines) - 1 {
					target_disp = lines[len(lines) - 1].byte_end
				} else {
					next_line := lines[li + 1]
					local_off := text_run_offset_for_x(next_line.run, next_line.byte_end - next_line.byte_start, edit.preferred_x)
					target_disp = next_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text, target_disp, config.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns

			case:
				handled = false
			}

			if handled {
				event.consumed = true
				if move_or_edit {reveal_caret = true}
				request_frame(ctx)
			}
		}
	}

	// Keep tracked metadata and scroll synced after any pointer/keyboard updates.
	if has_focus {
		edit.selection = text_clamp_selection(edit.selection, real_text)
		edit.tracked_len = len(real_text)
		edit.tracked_hash = text_hash(real_text)
		edit.revision = config.revision
	}

	y_pad = content_y_offset(config, viewport_bounds, has_bounds, total_height)

	is_composing := has_focus && edit.composition.active && len(edit.preedit_text) > 0
	caret_src := edit.selection.cursor
	if is_composing {
		c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
		caret_src = clamp(c_start + edit.composition.clause_end, c_start, len(source_text))
	}
	disp_caret := text_real_to_display_offset(source_text, display_text, caret_src, config.password)
	_, caret_x, caret_y, caret_h := text_caret_coords(lines[:], disp_caret)

	if has_bounds {
		if has_focus && reveal_caret {
			caret_margin: f32 = 2
			if caret_x < scroll.x {
				scroll.x = caret_x
			} else if caret_x + caret_margin > scroll.x + viewport_bounds.width {
				scroll.x = caret_x + caret_margin - viewport_bounds.width
			}
			if config.multiline {
				if caret_y < scroll.y {
					scroll.y = caret_y
				} else if caret_y + caret_h > scroll.y + viewport_bounds.height {
					scroll.y = caret_y + caret_h - viewport_bounds.height
				}
			}
		}
		scroll.x = clamp(scroll.x, 0, max(max_width + 2 - viewport_bounds.width, 0))
		scroll.y = config.multiline ? clamp(scroll.y, 0, max(total_height - viewport_bounds.height, 0)) : 0
		if view != nil {view.scroll = scroll}
	}

	window_focused := state.interaction.input.window_focused
	blink_visible := false
	if has_focus && !config.read_only && window_focused {
		elapsed := now_ns >= edit.last_activity_ns ? now_ns - edit.last_activity_ns : 0
		phase := elapsed / CARET_BLINK_PERIOD_NS
		blink_visible = phase % 2 == 0
		next_blink := edit.last_activity_ns + (phase + 1) * CARET_BLINK_PERIOD_NS
		request_frame_at(state, next_blink)

		area := viewport_bounds
		if has_bounds {
			area = {
				x      = viewport_bounds.x,
				y      = viewport_bounds.y + y_pad + caret_y - scroll.y,
				width  = viewport_bounds.width,
				height = caret_h,
			}
		}
		set_text_input_area(area, caret_x - scroll.x, element, ctx)
	}

	// Build visual subtree: viewport -> canvas (selection + pre-shaped text + caret).
	if open_box({
		width  = grow(),
		height = grow(),
		clip   = {horizontal = true, vertical = true},
	}, "viewport", ctx) {
		defer close_box(ctx)
		if open_box({width = grow(), height = grow()}, "canvas", ctx) {
			defer close_box(ctx)
			canvas_elem := &state.layout.building.elements[state.layout.open]
			fit_w := config.box.width.mode == .Fit ? max_width + 2 : 0
			fit_h := config.box.height.mode == .Fit ? max(total_height, f32(font_size)) : f32(font_size)
			canvas_elem.rules.intrinsic = {
				size          = {.X = fit_w, .Y = fit_h},
				minimum       = {.X = 0, .Y = f32(font_size)},
				reflow_height = false,
			}

			if is_composing {
				c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
				c_end := clamp(c_start + len(edit.preedit_text), c_start, len(source_text))
				disp_s := text_real_to_display_offset(source_text, display_text, c_start, config.password)
				disp_e := text_real_to_display_offset(source_text, display_text, c_end, config.password)
				pre_rects := make([dynamic]Bounds, 0, len(lines), scratch)
				for line in lines {
					text_run_selection_rects(line.run, line.byte_start, line.byte_end, disp_s, disp_e, line.y, line.height, &pre_rects)
				}
				for r in pre_rects {
					draw_rect({r.x - scroll.x, y_pad + r.y + r.height - 1.5 - scroll.y, r.width, 1}, palette.color_text_secondary, layer = .Foreground, ctx = ctx)
				}
				if edit.composition.clause_end > edit.composition.clause_start {
					cl_s := text_real_to_display_offset(source_text, display_text, c_start + edit.composition.clause_start, config.password)
					cl_e := text_real_to_display_offset(source_text, display_text, c_start + edit.composition.clause_end, config.password)
					clause_rects := make([dynamic]Bounds, 0, len(lines), scratch)
					for line in lines {
						text_run_selection_rects(line.run, line.byte_start, line.byte_end, cl_s, cl_e, line.y, line.height, &clause_rects)
					}
					for r in clause_rects {
						draw_rect({r.x - scroll.x, y_pad + r.y + r.height - 2 - scroll.y, r.width, 2}, palette.color_accent, layer = .Foreground, ctx = ctx)
					}
				}
			} else if has_focus {
				sel_start, sel_end, sel_empty := text_selection_bounds(edit.selection)
				if !sel_empty {
					disp_s := text_real_to_display_offset(source_text, display_text, sel_start, config.password)
					disp_e := text_real_to_display_offset(source_text, display_text, sel_end, config.password)
					rects := make([dynamic]Bounds, 0, len(lines), scratch)
					for line in lines {
						text_run_selection_rects(line.run, line.byte_start, line.byte_end, disp_s, disp_e, line.y, line.height, &rects)
					}
					sel_color := window_focused ? palette.color_text_selection : palette.color_selection_inactive
					for r in rects {
						draw_rect(
							{r.x - scroll.x, y_pad + r.y - scroll.y, r.width, r.height},
							sel_color,
							layer = .Background,
							ctx = ctx,
						)
					}
				}
			}

			frame_text := new(Frame_Text, scratch)
			if frame_text != nil {
				text_runs := make([dynamic]Text_Run, len(lines), scratch)
				for line, i in lines {
					if i < len(text_runs) {text_runs[i] = line.run}
				}
				is_placeholder := len(display_text) == 0 && config.placeholder != ""
				if is_placeholder {
					ph_run := text_edit_shape_line(state, config.placeholder, config.font, font_size, spacing, &edit.run_buffer, scratch)
					clear(&text_runs)
					append(&text_runs, ph_run)
				}
				text_color: Color = config.text_color != nil ? config.text_color : Color(palette.color_text)
				if config.disabled {
					text_color = palette.color_text_disabled
				} else if is_placeholder {
					text_color = palette.color_text_secondary
				}
				frame_text^ = {
					state      = state,
					value      = is_placeholder ? config.placeholder : display_text,
					pre_shaped = true,
					offset     = {-scroll.x, y_pad - scroll.y},
					lines      = text_runs,
					config     = {
						font           = config.font,
						font_size      = font_size,
						letter_spacing = config.letter_spacing,
						line_height    = config.line_height,
						color          = text_color,
					},
				}
				canvas_elem.text = frame_text
			}

			if blink_visible {
				caret_w: f32 = 1.5
				draw_rect(
					{caret_x - scroll.x, y_pad + caret_y - scroll.y, caret_w, caret_h},
					palette.color_text_bright,
					layer = .Foreground,
					ctx = ctx,
				)
			}
		}
	}

	return {
		changed      = changed,
		submitted    = submitted,
		focused      = has_focus,
		gained_focus = gained_focus,
		lost_focus   = lost_focus,
		composing    = has_focus && edit.composition.active,
		selection    = has_focus ? edit.selection : Text_Selection{},
		response     = response,
	}
}

Selectable_Text_Config :: struct {
	using text: Text_Config,
	width:      Axis_Sizing,
	height:     Axis_Sizing,
	padding:    Insets,
	multiline:  bool,
}

DEFAULT_SELECTABLE_TEXT :: Selectable_Text_Config{
	text = {font_size = 13},
}

selectable_text :: proc(
	value: string,
	config: Selectable_Text_Config = DEFAULT_SELECTABLE_TEXT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Text_Input_Result {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}
	scratch := scratch_allocator(&state.scratch)
	buf := make([dynamic]u8, 0, len(value), scratch)
	if len(value) > 0 {
		append(&buf, ..transmute([]u8)value)
	}
	transparent_border := [1]Border{{width = insets(0), color = RGBA{}}}
	cfg := Text_Input_Config{
		box = {
			width   = config.width,
			height  = config.height,
			padding = config.padding,
			color   = RGBA{},
			border  = transparent_border[:],
		},
		font           = config.font,
		font_size      = config.font_size > 0 ? config.font_size : 13,
		letter_spacing = config.letter_spacing,
		line_height    = config.line_height,
		text_color     = config.color,
		multiline      = config.multiline,
		read_only      = true,
	}
	return text_input(&buf, cfg, id, ctx)
}
