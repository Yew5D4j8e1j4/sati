package sati

import "core:encoding/json"
import "core:hash"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

@(private)
CARET_BLINK_PERIOD_NS :: 530_000_000
@(private)
TEXT_UNDO_MAX         :: 64
@(private)
TEXT_UNDO_COALESCE_NS :: 800_000_000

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
	spans:     []Rich_Span,
	blocks:    []Rich_Block,
}

@(private)
Text_Input_View_State :: struct {
	scroll:    [2]f32,
	had_focus: bool,
}

@(private)
Text_Undo_History :: struct {
	revision:       u64,
	tracked_len:    int,
	tracked_hash:   u64,
	undo_entries:   [dynamic]Text_Undo_Entry,
	undo_cursor:    int,
	last_edit_kind: Text_Edit_Kind,
	last_edit_ns:   u64,
	undo_rich:      ^Rich_Text,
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
	using history:    Text_Undo_History,
	suspended_undo:   map[Element_ID]Text_Undo_History,
	edit_start, edit_length: int,
	run_buffer:       Text_Run_Buffer,
	preedit_text:     [dynamic]u8,
	masked_scratch:   [dynamic]u8,
	handle_drag_active:  bool,
	long_press_dragging: bool,
	handle_drag_kind:    Text_Handle_Kind,
	handle_drag_pos_dp:  [2]f32,
	rich:               ^Rich_Text,
	rich_buffer:        ^[dynamic]u8,
	rich_config:        Text_Input_Config,
	typing_at:          int,
	typing_marks:       Rich_Marks,
	pending_text_drag:        bool,
	pending_text_drag_origin: [2]f32,
	pending_text_drag_byte:   int,
	ext_drag_active:          bool,
	ext_drag_sel:             Text_Selection,
}

Text_Input_Config :: struct {
	using box:      Box_Config,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	text_alignment: Text_Alignment, // Horizontal alignment for single-line input.
	unscaled_text:  bool,
	placeholder:    string,
	text_color:     Color,
	max_bytes:      int,
	multiline:      bool,
	wrap_words:     bool, // Wrap a multiline input to its text viewport.
	password:       bool,
	password_mask:  rune, // Zero uses the default bullet.
	read_only:      bool,
	disabled:       bool,
	revision:       u64,
	input_kind:     Text_Input_Kind,
	capitalization: Text_Capitalization,
	autocorrect:    Maybe(bool),
	return_key:     Text_Return_Key,
	colors:            Control_Colors,
	placeholder_color: Color,
	selection_color:   Color,
	caret_color:       Color,
	explicit_style:       bool,
	captures_wheel:       bool,
	disable_context_menu: bool,
	rich:                 ^Rich_Text,
	rich_layout:          Rich_Text_Layout,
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
	x, y, height:         f32,
	bullet:               bool,
	run:                  Text_Run,
}

@(private)
text_edit_state_init :: proc(edit: ^Text_Edit_State, allocator: mem.Allocator) {
	edit.allocator = allocator
	edit.suspended_undo.allocator = allocator
	edit.undo_entries.allocator = allocator
	edit.preedit_text.allocator = allocator
	edit.masked_scratch.allocator = allocator
	edit.run_buffer.glyphs.allocator = allocator
	edit.run_buffer.clusters.allocator = allocator
	edit.run_buffer.visual_order.allocator = allocator
}

@(private)
text_undo_reset :: proc(edit: ^Text_Edit_State) {
	for entry in edit.undo_entries {text_undo_entry_destroy(entry, edit.allocator)}
	clear(&edit.undo_entries)
	edit.undo_cursor = 0
	edit.last_edit_kind = .None
	edit.last_edit_ns = 0
}

@(private)
text_undo_entry_destroy :: proc(entry: Text_Undo_Entry, allocator: mem.Allocator) {
	if entry.text != "" {delete(entry.text, allocator)}
	delete(entry.spans, allocator)
	delete(entry.blocks, allocator)
}

@(private)
text_undo_suspend :: proc(edit: ^Text_Edit_State) {
	if edit.owner.id == 0 || len(edit.undo_entries) == 0 {return}
	_, slot, _, err := map_entry(&edit.suspended_undo, edit.owner)
	if err != nil {
		text_undo_reset(edit)
		return
	}
	edit.last_edit_kind = .None
	edit.last_edit_ns = 0
	slot^ = edit.history
	edit.history = {}
	edit.undo_entries.allocator = edit.allocator
}

@(private)
text_undo_prune :: proc(state: ^State) {
	edit := &state.text_edit
	views := state.element_states.prev.entries
	active_key := Element_State_Key{id = edit.owner, type = Text_Input_View_State}
	if edit.owner.id != 0 && active_key not_in views {
		edit.owner = {}
		edit.rich = nil
		edit.rich_buffer = nil
		text_composition_clear(edit)
		text_undo_reset(edit)
	}
	for owner, history in edit.suspended_undo {
		key := Element_State_Key{id = owner, type = Text_Input_View_State}
		if key in views {continue}
		for entry in history.undo_entries {text_undo_entry_destroy(entry, edit.allocator)}
		delete(history.undo_entries)
		delete_key(&edit.suspended_undo, owner)
	}
}

@(private)
text_edit_state_destroy :: proc(edit: ^Text_Edit_State) {
	text_undo_reset(edit)
	delete(edit.undo_entries)
	for _, history in edit.suspended_undo {
		for entry in history.undo_entries {text_undo_entry_destroy(entry, edit.allocator)}
		delete(history.undo_entries)
	}
	delete(edit.suspended_undo)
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
text_mask_password :: proc(real: string, out: ^[dynamic]u8, mask: rune = '•') -> string {
	clear(out)
	if len(real) == 0 {return ""}
	encoded, length := utf8.encode_rune(mask == 0 ? '•' : mask)
	for _ in real {
		append(out, ..encoded[:length])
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
			if owned, copied := font_run_clone(run, allocator); copied {return owned}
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
	wrap_width: f32 = 0,
	blocks: []Rich_Block = nil,
	rich_layout: Rich_Text_Layout = {},
	spans: []Rich_Span = nil,
) -> (lines: [dynamic]Text_Edit_Line, max_width, total_height: f32) {
	lines.allocator = allocator
	y: f32 = 0
	start := 0
	block_index := 0
	last_margin: f32
	for i := 0; i <= len(text); i += 1 {
		if i < len(text) && text[i] != '\n' {continue}
		block := block_index < len(blocks) ? blocks[block_index] : Rich_Block{}
		if block_index > 0 {y += max(last_margin, block.margin_top)}
		last_margin = block.margin_bottom
		block_size := font_size
		line_height := line_height_cfg
		if len(blocks) > 0 {
			if rich_layout.body_line_height != 0 {line_height = rich_layout.body_line_height}
			if block.kind == .Heading {
				if rich_layout.heading_size != 0 {block_size = rich_layout.heading_size}
				if rich_layout.heading_line_height != 0 {line_height = rich_layout.heading_line_height}
			}
		}
		indent := block.kind == .Bullet ? rich_layout.bullet_indent : 0
		available := wrap_width > 0 ? max(wrap_width - indent, 1) : 0
		first := true
		for {
			part := text[start:i]
			run := text_edit_shape_line(state, part, font, block_size, spacing, run_buffer, allocator)
			run = rich_shape_line(state, part, start, run, font, rich_layout.bold_font, block_size, spacing, spans, run_buffer, allocator)
			line_end := i
			if available > 0 && run.width > available {
				used: f32
				last_space, last_fit := 0, 0
				for cluster in run.clusters {
					used += cluster.right - cluster.left
					if len(blocks) > 0 && part[cluster.first] == ' ' && last_fit > 0 {last_space = cluster.last}
					if used > available && last_fit > 0 {break}
					last_fit = cluster.last
					if part[cluster.first] == ' ' {last_space = cluster.last}
				}
				take := last_space > 0 ? last_space : last_fit
				if take > 0 && take < len(part) {
					line_end = start + take
					line_text := text[start:line_end]
					run = text_edit_shape_line(state, line_text, font, block_size, spacing, run_buffer, allocator)
					run = rich_shape_line(state, line_text, start, run, font, rich_layout.bold_font, block_size, spacing, spans, run_buffer, allocator)
				}
			}
			lh := line_height != 0 ? f32(line_height) : run.height
			if lh <= 0 {lh = f32(block_size)}
			append(&lines, Text_Edit_Line{byte_start = start, byte_end = line_end, x = indent,
			                             y = y, height = lh, bullet = first && block.kind == .Bullet, run = run})
			width := len(blocks) > 0 && line_end < i ? min(run.width, available) : run.width
			max_width = max(max_width, indent + width)
			y += lh
			if line_end == i {break}
			first = false
			start = line_end
		}
		start = i + 1
		block_index += 1
	}
	return lines, max_width, y + last_margin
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
	x: f32 = 0,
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
					append(out, Bounds{x + span_left, y, span_right - span_left, line_height})
					span_left, span_right = c.left, c.right
				}
			}
		}
		if has_span {
			append(out, Bounds{x + span_left, y, span_right - span_left, line_height})
		}
	}
	if sel_end > line_end && sel_start <= line_end {
		newline_w := max(line_height * 0.35, 5)
		append(out, Bounds{x + run.width, y, newline_w, line_height})
	}
}

@(private)
text_point_in_selection :: proc(
	lines: []Text_Edit_Line,
	sel_start, sel_end: int,
	origin, scroll, pos: [2]f32,
	scratch: mem.Allocator,
) -> bool {
	if sel_start >= sel_end {return false}
	local := pos - origin + scroll
	rects := make([dynamic]Bounds, 0, 4, scratch)
	for line in lines {
		if local.y < line.y || local.y > line.y + line.height {continue}
		clear(&rects)
		text_run_selection_rects(line.run, line.byte_start, line.byte_end, sel_start, sel_end, line.y, line.height, &rects, line.x)
		for rc in rects {
			if local.x >= rc.x && local.x <= rc.x + rc.width && local.y >= rc.y && local.y <= rc.y + rc.height {
				return true
			}
		}
	}
	return false
}

@(private)
text_drag_snippet :: proc(selected: string, scratch: mem.Allocator) -> string {
	max_len :: 48
	truncated := len(selected) > max_len
	cut := truncated ? text_snap_utf8(selected, max_len) : len(selected)
	out := make([dynamic]u8, 0, cut + 4, scratch)
	for b in transmute([]u8)selected[:cut] {
		if b == '\n' || b == '\r' || b == '\t' {
			append(&out, ' ')
		} else {
			append(&out, b)
		}
	}
	if truncated {
		append(&out, "…")
	}
	return string(out[:])
}

@(private)
text_line_index_for_offset :: proc(lines: []Text_Edit_Line, display_offset: int) -> int {
	for line, idx in lines {
		if idx == len(lines) - 1 || display_offset < line.byte_end ||
		   (display_offset == line.byte_end && lines[idx+1].byte_start > line.byte_end) {
			return idx
		}
	}
	return 0
}

@(private = "file")
text_line_has_rtl :: proc(run: Text_Run) -> bool {
	for c in run.clusters {
		if c.rtl {return true}
	}
	return false
}

// Step one cluster visually left (dir = -1) or right (dir = +1) using `run.visual_order`
// on mixed LTR+RTL lines.
@(private = "file")
text_step_cluster_visual :: proc(line: Text_Edit_Line, local: int, dir: int) -> (int, bool) {
	vo := line.run.visual_order
	cls := line.run.clusters
	if len(vo) == 0 || len(cls) == 0 {return 0, false}
	cur_x := text_run_x_for_offset(line.run, local)
	best_vi := -1
	best_dist: f32 = 1e9
	for ci, vi in vo {
		c := cls[ci]
		edge := dir < 0 ? c.left : c.right
		if dir < 0 && edge < cur_x - 0.1 {
			d := cur_x - edge
			if d < best_dist {best_dist = d; best_vi = vi}
		} else if dir > 0 && edge > cur_x + 0.1 {
			d := edge - cur_x
			if d < best_dist {best_dist = d; best_vi = vi}
		}
	}
	if best_vi < 0 {return 0, false}
	c := cls[vo[best_vi]]
	target_local := dir < 0 ? (c.rtl ? c.last : c.first) : (c.rtl ? c.first : c.last)
	return line.byte_start + target_local, true
}

@(private)
text_step_cluster_left :: proc(lines: []Text_Edit_Line, display_text: string, display_offset: int) -> int {
	pos := text_snap_utf8(display_text, display_offset)
	line_idx := text_line_index_for_offset(lines, pos)
	line := lines[line_idx]
	local := pos - line.byte_start
	if text_line_has_rtl(line.run) {
		if next_off, ok := text_step_cluster_visual(line, local, -1); ok {
			return next_off
		}
		if line_idx > 0 {return lines[line_idx - 1].byte_end}
		return pos
	}
	if pos <= 0 {return 0}
	if pos == line.byte_start {
		if line_idx > 0 && lines[line_idx-1].byte_end == pos {
			previous := lines[line_idx-1]
			if len(previous.run.clusters) > 0 {
				return previous.byte_start + previous.run.clusters[len(previous.run.clusters)-1].first
			}
		}
		return text_rune_prev(display_text, pos)
	}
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
	line_idx := text_line_index_for_offset(lines, pos)
	line := lines[line_idx]
	local := pos - line.byte_start
	if text_line_has_rtl(line.run) {
		if next_off, ok := text_step_cluster_visual(line, local, +1); ok {
			return next_off
		}
		if line_idx + 1 < len(lines) {return lines[line_idx + 1].byte_start}
		return pos
	}
	if pos >= len(display_text) {return len(display_text)}
	if pos == line.byte_end {
		return text_rune_next(display_text, pos)
	}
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
	x = line.x + text_run_x_for_offset(line.run, local)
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
	local_off := text_run_offset_for_x(line.run, line.byte_end - line.byte_start, local_x - line.x)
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
		text_undo_entry_destroy(evicted, edit.allocator)
	}
	cloned, err := strings.clone(text, edit.allocator)
	if err != nil {return}
	entry := Text_Undo_Entry{text = cloned, selection = sel}
	if edit.rich != nil && len(edit.rich.spans) > 0 {
		entry.spans, err = slice.clone(edit.rich.spans[:], edit.allocator)
		if err != nil {
			text_undo_entry_destroy(entry, edit.allocator)
			return
		}
	}
	if edit.rich != nil && len(edit.rich.blocks) > 0 {
		entry.blocks, err = slice.clone(edit.rich.blocks[:], edit.allocator)
		if err != nil {
			text_undo_entry_destroy(entry, edit.allocator)
			return
		}
	}
	if len(edit.undo_entries) >= TEXT_UNDO_MAX {
		oldest := edit.undo_entries[0]
		text_undo_entry_destroy(oldest, edit.allocator)
		ordered_remove(&edit.undo_entries, 0)
	}
	if _, aerr := append(&edit.undo_entries, entry); aerr != nil {
		text_undo_entry_destroy(entry, edit.allocator)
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
	should_coalesce := edit.rich == nil && coalesce_candidate &&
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
	return text_undo_restore(edit, buffer, max_bytes, edit.undo_cursor - 1)
}

@(private)
text_redo_apply :: proc(edit: ^Text_Edit_State, buffer: ^[dynamic]u8, max_bytes: int) -> bool {
	if edit.undo_cursor + 1 >= len(edit.undo_entries) {return false}
	return text_undo_restore(edit, buffer, max_bytes, edit.undo_cursor + 1)
}

@(private)
text_undo_restore :: proc(edit: ^Text_Edit_State, buffer: ^[dynamic]u8, max_bytes, index: int) -> bool {
	entry := edit.undo_entries[index]
	if edit.rich != nil && (reserve(&edit.rich.spans, len(entry.spans)) != nil ||
	                        reserve(&edit.rich.blocks, len(entry.blocks)) != nil) {return false}
	if !text_buffer_apply_snapshot(buffer, entry.text, max_bytes) {return false}
	_ = rich_text_assign(edit.rich, entry.spans)
	_ = rich_text_assign_blocks(edit.rich, entry.blocks)
	edit.undo_cursor = index
	edit.typing_at = -1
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
	raw_start, raw_end: int,
	replacement: string,
	kind: Text_Edit_Kind,
	coalesce: bool,
	config: Text_Input_Config,
	now_ns: u64,
	scratch: mem.Allocator,
	pasted: Rich_Clipboard = {},
	force_plain := false,
) -> bool {
	before := string(buffer[:])
	start := text_snap_utf8(before, min(raw_start, raw_end))
	end := text_snap_utf8(before, max(raw_start, raw_end))
	marks: Rich_Marks
	if edit.rich != nil && !force_plain {
		if edit.typing_at == start {
			marks = edit.typing_marks
		} else if start < end {
			marks = rich_marks_at(edit.rich.spans[:], start, start + 1)
		} else {
			marks = rich_marks_at(edit.rich.spans[:], start, start, true)
		}
	}
	if !config.password {
		text_undo_ensure_baseline(edit, string(buffer[:]), edit.selection)
	}
	block_edit: Rich_Block_Edit
	block_format := config.multiline && !config.password && edit.rich != nil && len(edit.rich.blocks) > 0
	at_block_start := start == 0 || before[start-1] == '\n'
	if block_format {
		block_edit = rich_block_edit(before, start, end)
		count := strings.count(replacement, "\n") + strings.count(replacement, "\r")
		if reserve(&edit.rich.blocks, len(edit.rich.blocks) + count) != nil {return false}
		if replacement == "\n" && block_edit.first < len(edit.rich.blocks) &&
		   edit.rich.blocks[block_edit.first].kind == .Heading {
			marks = {}
			edit.typing_at = -1
		}
	}
	next_cursor, changed := text_buffer_replace(buffer, start, end, replacement, config.max_bytes, config.multiline, scratch)
	if !changed {return false}
	if block_format {rich_blocks_replace(&edit.rich.blocks, block_edit, string(buffer^[start:next_cursor]))}
	formatted_paste := edit.rich != nil && (len(pasted.spans) > 0 || len(pasted.blocks) > 0) &&
	                   string(buffer^[start:next_cursor]) == replacement
	rich_replace(edit.rich, start, end, next_cursor - start, formatted_paste ? {} : marks, scratch)
	if formatted_paste {
		for span in pasted.spans {
			rich_append(&edit.rich.spans, start + span.start, start + span.end, span.mark)
		}
		rich_normalize(&edit.rich.spans)
		if block_format && len(pasted.blocks) > 0 {
			first := at_block_start ? 0 : 1
			top := min(block_edit.first + first, len(edit.rich.blocks))
			copy(edit.rich.blocks[top:], pasted.blocks[first:])
		}
	}
	if edit.typing_at == start && next_cursor > start {
		edit.typing_at = next_cursor
	} else {
		edit.typing_at = -1
	}
	edit.selection = {next_cursor, next_cursor}
	edit.has_preferred_x = false
	edit.last_activity_ns = now_ns
	if !config.password {
		text_undo_commit(edit, string(buffer[:]), edit.selection, kind, coalesce && start == end && !text_contains_whitespace(replacement), now_ns)
	}
	return true
}

@(private)
text_shape_display_lines :: proc(
	state: ^State,
	edit: ^Text_Edit_State,
	real: string,
	cfg: Text_Input_Config,
	fs: u16,
	sp: f32,
	alloc: mem.Allocator,
	owner := Element_ID{},
) -> (src, disp: string, lines: [dynamic]Text_Edit_Line, max_w, total_h: f32) {
	if owner.id == 0 || edit.owner == owner {
		src = text_compose_display_source(real, edit, alloc)
	} else {
		src = real
	}
	disp = cfg.password ? text_mask_password(src, &edit.masked_scratch, cfg.password_mask) : src
	wrap_width: f32
	if cfg.multiline && !cfg.password && (cfg.wrap_words || cfg.rich != nil) {
		if bounds, found := previous_bounds("viewport", state.ctx); found {
			wrap_width = bounds.width
		}
	}
	blocks: []Rich_Block
	spans: []Rich_Span
	layout := cfg.rich_layout
	if cfg.rich != nil && cfg.multiline && !cfg.password {
		blocks = rich_blocks_for_display(cfg.rich, real, disp, edit, alloc)
		if !edit.composition.active {spans = cfg.rich.spans[:]}
		if !cfg.unscaled_text {
			layout.heading_size = scaled_text_size(layout.heading_size, state.ctx)
			layout.heading_line_height = scaled_text_size(layout.heading_line_height, state.ctx)
			layout.body_line_height = scaled_text_size(layout.body_line_height, state.ctx)
		}
	}
	lines, max_w, total_h = text_edit_build_lines(state, disp, cfg.font, fs, cfg.line_height, sp,
	                                             &edit.run_buffer, alloc, wrap_width, blocks, layout, spans)
	return
}

@(private)
text_execute_command :: proc(
	state: ^State,
	edit: ^Text_Edit_State,
	buffer: ^[dynamic]u8,
	config: Text_Input_Config,
	cmd: Text_Command,
	real_text_ptr: ^string,
	source_text_ptr: ^string,
	display_text_ptr: ^string,
	lines_ptr: ^[dynamic]Text_Edit_Line,
	max_width_ptr: ^f32,
	total_height_ptr: ^f32,
	origin: [2]f32,
	scroll: [2]f32,
	font_size: u16,
	spacing: f32,
	now_ns: u64,
	scratch: mem.Allocator,
	ctx: ^Context,
) -> (changed, submitted, reveal: bool) {
	real_text := real_text_ptr^
	sel_start, sel_end, sel_empty := text_selection_bounds(edit.selection)

	reshape :: proc(
		state: ^State,
		edit: ^Text_Edit_State,
		buffer: ^[dynamic]u8,
		config: Text_Input_Config,
		real_text_ptr: ^string,
		source_text_ptr: ^string,
		display_text_ptr: ^string,
		lines_ptr: ^[dynamic]Text_Edit_Line,
		max_width_ptr: ^f32,
		total_height_ptr: ^f32,
		font_size: u16, spacing: f32,
		scratch: mem.Allocator,
	) {
		real_text_ptr^ = string(buffer[:])
		source_text_ptr^, display_text_ptr^, lines_ptr^, max_width_ptr^, total_height_ptr^ = text_shape_display_lines(
			state, edit, real_text_ptr^, config, font_size, spacing, scratch,
		)
	}

	switch cmd.kind {
	case .Commit_Text:
		if config.read_only {return}
		c_start, c_end := sel_start, sel_end
		if edit.composition.active {
			c_start = text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
			c_end = text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
			text_composition_clear(edit)
		}
		if cmd.text == "" && c_start == c_end {
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
			return false, false, true
		}
		kind: Text_Edit_Kind = c_start == c_end ? .Insert : .Replace
		if text_apply_edit(edit, buffer, c_start, c_end, cmd.text, kind, true, config, now_ns, scratch) {
			changed = true
			reveal = true
			state.text_bridge.show_handles = false
			state.text_bridge.show_edit_menu = false
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
			if cmd.has_cursor_pos {
				new_real := real_text_ptr^
				end_pos := edit.selection.cursor
				if cmd.cursor_pos_u16 > 0 {
					target := utf16_advance_units(new_real, end_pos, int(cmd.cursor_pos_u16) - 1)
					edit.selection = {target, target}
				} else {
					anchor := clamp(c_start, 0, len(new_real))
					target := utf16_advance_units(new_real, anchor, int(cmd.cursor_pos_u16))
					edit.selection = {target, target}
				}
			}
		}

	case .Set_Composition:
		if config.read_only {return}
		state.text_bridge.show_handles = false
		state.text_bridge.show_edit_menu = false
		if cmd.text == "" {
			if edit.composition.active {
				text_composition_clear(edit)
				edit.last_activity_ns = now_ns
				reveal = true
				reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
			}
			return
		}
		if !edit.composition.active {
			edit.composition.active = true
			edit.composition.start = sel_start
			edit.composition.end = sel_end
		}
		text_set_preedit(edit, cmd.text, config.multiline)
		pre_str := string(edit.preedit_text[:])
		if len(pre_str) == 0 {
			text_composition_clear(edit)
		} else if cmd.has_cursor_pos {
			if cmd.cursor_pos_u16 <= 0 {
				edit.composition.clause_start = 0
				edit.composition.clause_end = 0
			} else {
				edit.composition.clause_start = 0
				edit.composition.clause_end = len(pre_str)
			}
		} else if cmd.start_u16 < 0 {
			edit.composition.clause_start = len(pre_str)
			edit.composition.clause_end = len(pre_str)
		} else {
			cs := utf16_unit_to_utf8_byte(pre_str, int(cmd.start_u16))
			ce := cmd.end_u16 >= cmd.start_u16 ? utf16_unit_to_utf8_byte(pre_str, int(cmd.end_u16), snap_forward = true) : cs
			edit.composition.clause_start = clamp(cs, 0, len(pre_str))
			edit.composition.clause_end = clamp(ce, edit.composition.clause_start, len(pre_str))
		}
		edit.has_preferred_x = false
		edit.last_activity_ns = now_ns
		reveal = true
		reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)

	case .Finish_Composition:
		if config.read_only || !edit.composition.active {return}
		c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
		c_end := text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
		pre_copy, _ := strings.clone(string(edit.preedit_text[:]), scratch)
		text_composition_clear(edit)
		kind: Text_Edit_Kind = c_start == c_end ? .Insert : .Replace
		if text_apply_edit(edit, buffer, c_start, c_end, pre_copy, kind, true, config, now_ns, scratch) {
			changed = true
			reveal = true
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
		}

	case .Replace_Range_UTF16:
		if config.read_only {return}
		text_composition_clear(edit)
		r_start := utf16_unit_to_utf8_byte(real_text, int(cmd.start_u16), snap_forward = false)
		r_end := utf16_unit_to_utf8_byte(real_text, int(cmd.end_u16), snap_forward = true)
		if r_end < r_start {r_start, r_end = r_end, r_start}
		kind: Text_Edit_Kind = len(cmd.text) == 0 ? .Delete : (r_start == r_end ? .Insert : .Replace)
		if text_apply_edit(edit, buffer, r_start, r_end, cmd.text, kind, false, config, now_ns, scratch) {
			changed = true
			reveal = true
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
		}

	case .Delete_Surrounding_UTF16:
		if config.read_only {return}
		if edit.composition.active {
			c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
			c_end := text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
			pre_copy, _ := strings.clone(string(edit.preedit_text[:]), scratch)
			text_composition_clear(edit)
			if len(pre_copy) > 0 || c_start != c_end {
				if text_apply_edit(edit, buffer, c_start, c_end, pre_copy, c_start == c_end ? .Insert : .Replace, true, config, now_ns, scratch) {
					changed = true
					real_text = string(buffer[:])
					sel_start, sel_end, sel_empty = text_selection_bounds(edit.selection)
				}
			}
		}
		before_count := max(int(cmd.start_u16), 0)
		after_count := max(int(cmd.end_u16), 0)
		if after_count > 0 {
			del_after_end := cmd.in_codepoints ? utf16_advance_codepoints(real_text, sel_end, after_count) : utf16_advance_units(real_text, sel_end, after_count)
			if del_after_end > sel_end {
				if text_apply_edit(edit, buffer, sel_end, del_after_end, "", .Delete, false, config, now_ns, scratch) {
					changed = true
					real_text = string(buffer[:])
				}
			}
		}
		if before_count > 0 {
			cur_start, cur_end, _ := text_selection_bounds(edit.selection)
			del_before_start := cmd.in_codepoints ? utf16_advance_codepoints(real_text, cur_start, -before_count) : utf16_advance_units(real_text, cur_start, -before_count)
			if del_before_start < cur_start {
				if text_apply_edit(edit, buffer, del_before_start, cur_start, "", .Delete, false, config, now_ns, scratch) {
					changed = true
					edit.selection = {del_before_start, del_before_start + (cur_end - cur_start)}
				}
			}
		}
		if changed {
			reveal = true
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
		}

	case .Set_Selection_UTF16:
		text_composition_clear(edit)
		a := utf16_unit_to_utf8_byte(real_text, int(cmd.start_u16), snap_forward = false)
		b := utf16_unit_to_utf8_byte(real_text, int(cmd.end_u16), snap_forward = false)
		edit.selection = {a, b}
		edit.granularity = .Char
		edit.has_preferred_x = false
		edit.last_activity_ns = now_ns
		reveal = true
		reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)

	case .Set_Composing_Region_UTF16:
		if config.read_only {return}
		c_start := utf16_unit_to_utf8_byte(real_text, int(cmd.start_u16), snap_forward = false)
		c_end := utf16_unit_to_utf8_byte(real_text, int(cmd.end_u16), snap_forward = true)
		if c_end < c_start {c_start, c_end = c_end, c_start}
		if c_start == c_end {
			text_composition_clear(edit)
		} else {
			edit.composition.active = true
			edit.composition.start = c_start
			edit.composition.end = c_end
			text_set_preedit(edit, real_text[c_start:c_end], config.multiline)
			edit.composition.clause_start = 0
			edit.composition.clause_end = len(edit.preedit_text)
		}
		edit.last_activity_ns = now_ns
		reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)

	case .Drag_Handle:
		edit.handle_drag_active = !cmd.drag_done
		edit.handle_drag_kind = cmd.handle_kind
		edit.handle_drag_pos_dp = cmd.pos_dp
		hit := text_hit_test(lines_ptr^[:], real_text, display_text_ptr^, config.password, origin, scroll, cmd.pos_dp)
		switch cmd.handle_kind {
		case .Caret:
			edit.selection = {hit, hit}
		case .Start:
			if hit != edit.selection.cursor || len(real_text) == 0 {
				edit.selection.anchor = hit
			}
		case .End:
			if hit != edit.selection.anchor || len(real_text) == 0 {
				edit.selection.cursor = hit
			}
		}
		edit.granularity = .Char
		edit.has_preferred_x = false
		edit.last_activity_ns = now_ns
		state.text_bridge.show_handles = true
		state.text_bridge.show_edit_menu = cmd.drag_done
		reveal = true

	case .Cut:
		if !config.password && !sel_empty {
			rich_copy(real_text, sel_start, sel_end, config.rich, scratch, ctx)
			if !config.read_only && text_apply_edit(edit, buffer, sel_start, sel_end, "", .Delete, false, config, now_ns, scratch) {
				changed = true
				reveal = true
				reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
			}
		}
		state.text_bridge.show_handles = false
		state.text_bridge.show_edit_menu = false

	case .Copy:
		if !config.password && !sel_empty {
			rich_copy(real_text, sel_start, sel_end, config.rich, scratch, ctx)
		}
		state.text_bridge.show_handles = false
		state.text_bridge.show_edit_menu = false

	case .Paste, .Paste_Plain:
		if !config.read_only {
			pasted := cmd.text
			ok := pasted != ""
			if !ok {
				pasted, ok = get_clipboard_text(scratch, ctx)
			}
			if ok && pasted != "" {
				c_start, c_end := sel_start, sel_end
				if edit.composition.active {
					c_start = text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
					c_end = text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
					text_composition_clear(edit)
				}
				format := edit.rich != nil && cmd.kind == .Paste ? rich_clipboard_format(pasted, scratch, ctx) : Rich_Clipboard{}
				if text_apply_edit(edit, buffer, c_start, c_end, pasted, .Replace, false, config, now_ns, scratch, format, cmd.kind == .Paste_Plain) {
					changed = true
					reveal = true
					reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
				}
			}
		}
		state.text_bridge.show_handles = false
		state.text_bridge.show_edit_menu = false

	case .Select_All:
		edit.selection = {0, len(real_text)}
		edit.granularity = .Char
		edit.has_preferred_x = false
		edit.last_activity_ns = now_ns
		if state.text_bridge.show_edit_menu {
			state.text_bridge.show_handles = len(real_text) > 0
		}
		reveal = true

	case .Undo:
		if !config.read_only && !config.password && text_undo_apply(edit, buffer, config.max_bytes) {
			changed = true
			edit.last_activity_ns = now_ns
			reveal = true
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
		}

	case .Redo:
		if !config.read_only && !config.password && text_redo_apply(edit, buffer, config.max_bytes) {
			changed = true
			edit.last_activity_ns = now_ns
			reveal = true
			reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
		}

	case .Submit:
		submitted = true

	case .Dismiss_Edit_Menu:
		state.text_bridge.show_edit_menu = false

	case .Key_Left, .Key_Right, .Key_Up, .Key_Down, .Key_Home, .Key_End, .Backspace, .Delete_Forward:
		if edit.composition.active {
			c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
			c_end := text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
			pre_copy, _ := strings.clone(string(edit.preedit_text[:]), scratch)
			text_composition_clear(edit)
			if !config.read_only && (len(pre_copy) > 0 || c_start != c_end) {
				if text_apply_edit(edit, buffer, c_start, c_end, pre_copy, c_start == c_end ? .Insert : .Replace, true, config, now_ns, scratch) {
					changed = true
					reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
					real_text = real_text_ptr^
					sel_start, sel_end, sel_empty = text_selection_bounds(edit.selection)
				}
			}
		}
		shift := (cmd.start_u16 & 1) != 0
		word := (cmd.start_u16 & 2) != 0
		state.text_bridge.show_handles = false
		state.text_bridge.show_edit_menu = false
		#partial switch cmd.kind {
		case .Backspace:
			if !config.read_only {
				if !word && rich_list_unwrap(edit, real_text, false) {
					edit.last_activity_ns = now_ns
					reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
					return true, false, true
				}
				del_start, del_end := sel_start, sel_end
				if sel_empty && del_start > 0 {
					if word {
						del_start = text_word_prev(real_text, del_end)
					} else if config.password {
						del_start = text_rune_prev(real_text, del_end)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text_ptr^, del_end, config.password)
						prev_disp := text_step_cluster_left(lines_ptr^[:], display_text_ptr^, disp_off)
						del_start = text_display_to_real_offset(real_text, display_text_ptr^, prev_disp, config.password)
					}
				}
				if del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, config, now_ns, scratch) {
					changed = true
					reveal = true
					reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
				}
			}
		case .Delete_Forward:
			if !config.read_only {
				del_start, del_end := sel_start, sel_end
				if sel_empty && del_end < len(real_text) {
					if word {
						del_end = text_word_next(real_text, del_start)
					} else if config.password {
						del_end = text_rune_next(real_text, del_start)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text_ptr^, del_start, config.password)
						next_disp := text_step_cluster_right(lines_ptr^[:], display_text_ptr^, disp_off)
						del_end = text_display_to_real_offset(real_text, display_text_ptr^, next_disp, config.password)
					}
				}
				if del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, config, now_ns, scratch) {
					changed = true
					reveal = true
					reshape(state, edit, buffer, config, real_text_ptr, source_text_ptr, display_text_ptr, lines_ptr, max_width_ptr, total_height_ptr, font_size, spacing, scratch)
				}
			}
		case .Key_Left:
			if !shift && !sel_empty {
				edit.selection = {sel_start, sel_start}
			} else {
				next: int
				if word && !config.password {
					next = text_word_prev(real_text, edit.selection.cursor)
				} else if word && config.password {
					next = 0
				} else if config.password {
					next = text_rune_prev(real_text, edit.selection.cursor)
				} else {
					disp_off := text_real_to_display_offset(real_text, display_text_ptr^, edit.selection.cursor, config.password)
					prev_disp := text_step_cluster_left(lines_ptr^[:], display_text_ptr^, disp_off)
					next = text_display_to_real_offset(real_text, display_text_ptr^, prev_disp, config.password)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
			}
			edit.granularity = .Char
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal = true
		case .Key_Right:
			if !shift && !sel_empty {
				edit.selection = {sel_end, sel_end}
			} else {
				next: int
				if word && !config.password {
					next = text_word_next(real_text, edit.selection.cursor)
				} else if word && config.password {
					next = len(real_text)
				} else if config.password {
					next = text_rune_next(real_text, edit.selection.cursor)
				} else {
					disp_off := text_real_to_display_offset(real_text, display_text_ptr^, edit.selection.cursor, config.password)
					next_disp := text_step_cluster_right(lines_ptr^[:], display_text_ptr^, disp_off)
					next = text_display_to_real_offset(real_text, display_text_ptr^, next_disp, config.password)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
			}
			edit.granularity = .Char
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal = true
		case .Key_Home:
			next := 0
			if !word && config.multiline {
				next, _ = text_line_span_at(real_text, edit.selection.cursor)
			}
			edit.selection.cursor = next
			if !shift {edit.selection.anchor = next}
			edit.granularity = .Char
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal = true
		case .Key_End:
			next: int
			if word || !config.multiline {
				next = len(real_text)
			} else {
				_, next = text_line_span_at(real_text, edit.selection.cursor)
			}
			edit.selection.cursor = next
			if !shift {edit.selection.anchor = next}
			edit.granularity = .Char
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal = true
		case .Key_Up:
			if config.multiline && len(lines_ptr^) > 0 {
				base_real := (!shift && !sel_empty) ? sel_start : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text_ptr^, base_real, config.password)
				li, cx, _, _ := text_caret_coords(lines_ptr^[:], disp_off)
				if !edit.has_preferred_x {
					edit.preferred_x = cx
					edit.has_preferred_x = true
				}
				target_disp: int
				if li == 0 {
					target_disp = lines_ptr^[0].byte_start
				} else {
					prev_line := lines_ptr^[li - 1]
					local_off := text_run_offset_for_x(prev_line.run, prev_line.byte_end - prev_line.byte_start, edit.preferred_x - prev_line.x)
					target_disp = prev_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text_ptr^, target_disp, config.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns
				reveal = true
			}
		case .Key_Down:
			if config.multiline && len(lines_ptr^) > 0 {
				base_real := (!shift && !sel_empty) ? sel_end : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text_ptr^, base_real, config.password)
				li, cx, _, _ := text_caret_coords(lines_ptr^[:], disp_off)
				if !edit.has_preferred_x {
					edit.preferred_x = cx
					edit.has_preferred_x = true
				}
				target_disp: int
				if li >= len(lines_ptr^) - 1 {
					target_disp = lines_ptr^[len(lines_ptr^) - 1].byte_end
				} else {
					next_line := lines_ptr^[li + 1]
					local_off := text_run_offset_for_x(next_line.run, next_line.byte_end - next_line.byte_start, edit.preferred_x - next_line.x)
					target_disp = next_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text_ptr^, target_disp, config.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns
				reveal = true
			}
		}
	}
	return
}

text_input :: proc(
	buffer: ^[dynamic]u8,
	config: Text_Input_Config = DEFAULT_TEXT_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Text_Input_Result {
	return text_input_impl(buffer, config, id, ctx, buffer)
}

@(private)
text_input_impl :: proc(
	buffer: ^[dynamic]u8,
	config: Text_Input_Config,
	id: ID,
	ctx: ^Context,
	rich_edit_buffer: ^[dynamic]u8,
) -> Text_Input_Result {
	if buffer == nil {return {}}
	cfg := config
	// Password is a semantic input kind as well as a display/config flag. Normalize
	// before editing, clipboard, accessibility snapshot, and rich-text decisions.
	if cfg.input_kind == .Password {cfg.password = true}
	if buffer.allocator.procedure == nil {buffer.allocator = context.allocator}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return {}}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_accessibility_register_field(state, element, cfg, string(buffer[:]))
	}
	defer close_element(state)

	response := interact(element, {text_input = true, disabled = cfg.disabled, captures_wheel = cfg.captures_wheel}, ctx)
	{
		tf_st: Semantics_State
		if cfg.disabled {tf_st += {.Disabled}}
		if cfg.read_only {tf_st += {.Read_Only}}
		if cfg.password {tf_st += {.Password}}
		if cfg.multiline {tf_st += {.Multiline}}
		semantics({
			role  = .Text_Field,
			label = cfg.placeholder,
			value = cfg.password ? "" : string(buffer[:]),
			state = tf_st,
		}, element, ctx)
	}
	if !cfg.disabled && (response.hovered || response.captured || response.dragging) {
		set_cursor(.Text, ctx)
	}

	palette := get_palette(ctx)
	style := cfg.box
	if !cfg.explicit_style {
		ws := resolve_widget_style(cfg.multiline ? .Text_Area : .Text_Input, ctx)
		embedded := cfg.box.border != {} && cfg.box.color == Color(RGBA{})
		if !embedded {
			def_input := DEFAULT_TEXT_INPUT
			apply_widget_box_defaults(&style, def_input.box, ws)
			cfg.font_size = resolve_widget_font_size(cfg.font_size, DEFAULT_TEXT_INPUT.font_size, ws)
			if cfg.text_color == nil && ws.text_color != nil {cfg.text_color = ws.text_color}
		}
		if style.color == nil {
			style.color = cfg.disabled ? Color(palette.color_sidebar) : Color(palette.color_input)
		}
		border_color := control_border_color(palette, cfg.colors, cfg.disabled, response)
		if style.border == {} {
			if b, ok := resolve_widget_border(ws, border_color, response.focused, cfg.disabled); ok {
				style.border = b
			}
		}
	}
	if !configure_open_box(state, style) {return {}}

	font_size := cfg.font_size > 0 ? cfg.font_size : 13
	if !cfg.unscaled_text {
		font_size = scaled_text_size(font_size, ctx)
		cfg.line_height = scaled_text_size(cfg.line_height, ctx)
	}
	spacing := f32(cfg.letter_spacing)
	scratch := scratch_allocator(state.layout.building.scratch)
	edit := &state.text_edit
	now_ns := state.frame_time_ns

	view, _ := element_state(Text_Input_View_State, element, ctx)
	has_focus := state.interaction.focus.id == element && !cfg.disabled
	prev_had_focus := view != nil && view.had_focus
	gained_focus := has_focus && !prev_had_focus
	lost_focus := !has_focus && prev_had_focus
	if view != nil {view.had_focus = has_focus}

	viewport_bounds, has_bounds := previous_bounds("viewport", ctx)
	if !has_focus && response.long_pressed && has_bounds && !cfg.disabled {
		set_focus(element, visible = true, ctx = ctx)
		has_focus = true
		gained_focus = true
		if view != nil {view.had_focus = true}
	}

	truncated_by_max := false
	if cfg.max_bytes > 0 && len(buffer^) > cfg.max_bytes {
		cut := text_snap_utf8(string(buffer[:]), cfg.max_bytes)
		resize(buffer, cut)
		truncated_by_max = true
	}

	real_text := string(buffer[:])
	if has_focus {
		rich := (!cfg.password && !cfg.read_only) ? cfg.rich : nil
		edit.rich = rich
		edit.rich_buffer = rich != nil ? rich_edit_buffer : nil
		edit.rich_config = {multiline = cfg.multiline, max_bytes = cfg.max_bytes}
		if edit.owner != element {
			text_undo_suspend(edit)
			if history, found := edit.suspended_undo[element]; found {
				delete(edit.undo_entries)
				edit.history = history
				delete_key(&edit.suspended_undo, element)
			}
			edit.owner = element
			edit.handle_drag_active = false
			edit.pending_text_drag = false
			edit.ext_drag_active = false
			text_composition_clear(edit)
			edit.has_preferred_x = false
			edit.granularity = .Char
			edit.drag_anchor = {}
			edit.last_activity_ns = now_ns
			edit.typing_at = -1
			if !cfg.multiline && !response.pressed && gained_focus && state.interaction.focus.visible {
				edit.selection = {0, len(real_text)}
			} else {
				edit.selection = {len(real_text), len(real_text)}
			}
		}
		cur_hash := text_hash(real_text)
		if edit.undo_rich != rich || cfg.revision != edit.revision || len(real_text) != edit.tracked_len ||
		   cur_hash != edit.tracked_hash || (cfg.password && len(edit.undo_entries) > 0) {
			text_composition_clear(edit)
			edit.selection = text_clamp_selection(edit.selection, real_text)
			edit.granularity = .Char
			edit.drag_anchor = {}
			edit.has_preferred_x = false
			text_undo_reset(edit)
			edit.typing_at = -1
		}
		edit.undo_rich = rich
		if !cfg.password {text_undo_ensure_baseline(edit, real_text, edit.selection)}
	} else if edit.owner == element {
		edit.handle_drag_active = false
		edit.long_press_dragging = false
		text_composition_clear(edit)
		if state.interaction.active_scope_id.id == 0 && state.spare_registrations.active_scope_id.id == 0 {
			text_undo_suspend(edit)
			edit.owner = {}
			edit.rich = nil
			edit.rich_buffer = nil
		}
	}

	scroll := view != nil ? view.scroll : [2]f32{}

	shape_display_lines :: text_shape_display_lines
	source_text, display_text, lines, max_width, total_height := shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch, element)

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

	alignment := cfg.multiline ? Text_Alignment.Left : cfg.text_alignment

	y_pad := content_y_offset(cfg, viewport_bounds, has_bounds, total_height)
	origin := [2]f32{
		viewport_bounds.x + text_x_alignment(alignment, viewport_bounds.width, max_width),
		viewport_bounds.y + y_pad,
	}

	changed := truncated_by_max
	submitted := false
	reveal_caret := gained_focus
	prev_selection := edit.selection

	// Middle-click Primary Selection paste on Linux.
	if response.middle_pressed && has_bounds && !cfg.disabled && !cfg.read_only &&
	   .Primary_Selection in get_platform_capabilities(ctx) {
		if !has_focus {
			set_focus(element, visible = true, ctx = ctx)
			has_focus = true
			gained_focus = true
		}
		if edit.composition.active {
			text_composition_clear(edit)
			source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
		}
		click_real := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, response.pointer_position)
		edit.selection = {click_real, click_real}
		pasted, ok := get_primary_selection(scratch, ctx)
		if ok && pasted != "" {
			if text_apply_edit(edit, buffer, click_real, click_real, pasted, .Replace, false, cfg, now_ns, scratch) {
				changed = true
				real_text = string(buffer[:])
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
			}
		}
		edit.has_preferred_x = false
		edit.last_activity_ns = now_ns
		reveal_caret = true
		request_frame(ctx)
	}

	// Mouse wheel scrolling on hovered multiline field.
	if cfg.multiline && response.hovered && has_bounds && total_height > viewport_bounds.height {
		for &event in state.interaction.input.events {
			if event.kind == .Wheel && !event.consumed {
				scroll.y = clamp(scroll.y - event.wheel_delta.y * state.scroll_step, 0, max(total_height - viewport_bounds.height, 0))
				event.consumed = true
				request_frame(ctx)
			}
		}
	}

	// Pointer press & granular drag selection (plus external drag of selected text).
	if has_focus && has_bounds && !cfg.disabled {
		// Handle completion of an active external text drag (delete moved selection on .Move).
		if edit.ext_drag_active {
			if drag_res, done := poll_external_drag_result(ctx); done {
				edit.ext_drag_active = false
				if drag_res.status == .Finished && drag_res.action == .Move && !cfg.read_only {
					d_lo, d_hi, d_empty := text_selection_bounds(text_clamp_selection(edit.ext_drag_sel, real_text))
					if !d_empty && text_apply_edit(edit, buffer, d_lo, d_hi, "", .Delete, true, cfg, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch, element)
						reveal_caret = true
					}
				}
				request_frame(ctx)
			}
		}

		// Show arrow cursor when hovering directly over draggable selected text.
		if !cfg.password && response.hovered && !response.captured && !response.dragging && !edit.pending_text_drag {
			sel_lo, sel_hi, sel_empty := text_selection_bounds(edit.selection)
			if !sel_empty && text_point_in_selection(lines[:], sel_lo, sel_hi, origin, scroll, response.pointer_position, scratch) {
				set_cursor(.Default, ctx)
			}
		}

		if response.pressed {
			if response.press_pointer_kind == .Touch && !cfg.read_only {
				state.text_bridge.ime_show_seq += 1
			}
			edit.long_press_dragging = false
			edit.pending_text_drag = false
			if edit.composition.active {
				c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
				c_end := text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
				pre_copy, _ := strings.clone(string(edit.preedit_text[:]), scratch)
				text_composition_clear(edit)
				if !cfg.read_only && (pre_copy != real_text[c_start:c_end]) {
					if text_apply_edit(edit, buffer, c_start, c_end, pre_copy, c_start == c_end ? .Insert : .Replace, true, cfg, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
					}
				}
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch, element)
			}
			press_real := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, response.press_origin)
			is_shift := .Shift in response.press_modifiers
			gran := Text_Select_Granularity.Char
			if response.press_count == 2 {gran = .Word} else if response.press_count >= 3 {gran = .Line}
			sel_lo, sel_hi, sel_empty := text_selection_bounds(edit.selection)
			if !is_shift && gran == .Char && response.press_pointer_kind != .Touch && !cfg.password && !sel_empty &&
			   text_point_in_selection(lines[:], sel_lo, sel_hi, origin, scroll, response.press_origin, scratch) {
				// Defer collapsing selection until release so dragging past threshold initiates external drag.
				edit.pending_text_drag = true
				edit.pending_text_drag_origin = response.press_origin
				edit.pending_text_drag_byte = press_real
				edit.last_activity_ns = now_ns
				request_frame(ctx)
			} else {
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
				if (response.captured || response.dragging) && response.pointer_position != response.press_origin &&
				   (response.press_pointer_kind != .Touch || edit.granularity != .Char) {
					drag_real := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, response.pointer_position)
					if edit.granularity != .Char {
						edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, drag_real)
					} else {
						edit.selection.cursor = drag_real
					}
				}
				if response.press_pointer_kind == .Touch && (response.press_count >= 2 || response.long_pressed) {
					if response.long_pressed && edit.selection.anchor == edit.selection.cursor && len(real_text) > 0 {
						edit.selection = text_select_unit_at(.Word, real_text, press_real)
					}
					state.text_bridge.show_handles = len(real_text) > 0
					state.text_bridge.show_edit_menu = true
				} else if response.press_pointer_kind == .Touch && response.press_count == 1 && !gained_focus && len(real_text) > 0 {
					state.text_bridge.show_handles = true
					state.text_bridge.show_edit_menu = false
				} else {
					state.text_bridge.show_handles = false
					state.text_bridge.show_edit_menu = false
				}
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns
				reveal_caret = true
				request_frame(ctx)
			}
		} else if response.long_pressed {
			edit.pending_text_drag = false
			if edit.composition.active {
				c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
				c_end := text_snap_utf8(real_text, clamp(edit.composition.end, c_start, len(real_text)))
				pre_copy, _ := strings.clone(string(edit.preedit_text[:]), scratch)
				text_composition_clear(edit)
				if !cfg.read_only && (pre_copy != real_text[c_start:c_end]) {
					if text_apply_edit(edit, buffer, c_start, c_end, pre_copy, c_start == c_end ? .Insert : .Replace, true, cfg, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
					}
				}
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch, element)
			}
			if len(real_text) > 0 {
				press_real := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, response.pointer_position)
				edit.granularity = .Word
				edit.drag_anchor = text_select_unit_at(.Word, real_text, press_real)
				edit.selection = edit.drag_anchor
				edit.long_press_dragging = true
				state.text_bridge.show_handles = false
				state.text_bridge.show_edit_menu = false
				edit.handle_drag_pos_dp = response.pointer_position
			} else {
				edit.long_press_dragging = false
				state.text_bridge.show_handles = false
				state.text_bridge.show_edit_menu = true
			}
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal_caret = true
			request_frame(ctx)
		} else if edit.pending_text_drag && response.released {
			// Released inside selection without dragging: collapse caret to click point.
			edit.pending_text_drag = false
			edit.granularity = .Char
			edit.drag_anchor = {}
			edit.selection = {edit.pending_text_drag_byte, edit.pending_text_drag_byte}
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal_caret = true
			request_frame(ctx)
		} else if response.captured || response.dragging {
			if edit.pending_text_drag {
				delta := response.pointer_position - edit.pending_text_drag_origin
				if delta.x * delta.x + delta.y * delta.y >= 25.0 {
					edit.pending_text_drag = false
					sel_lo, sel_hi, sel_empty := text_selection_bounds(text_clamp_selection(edit.selection, real_text))
					if !sel_empty {
						selected_slice := real_text[sel_lo:sel_hi]
						snippet := text_drag_snippet(selected_slice, scratch)
						if drag_icon_box("__text_drag_icon", {
							padding = {left = 4, right = 4, top = 2, bottom = 2},
						}, ctx) {
							text(snippet, {font = cfg.font, font_size = font_size, color = cfg.text_color}, ctx)
						}
						offers := [2]External_Drag_Offer{
							{mime_type = "text/plain;charset=utf-8", payload = transmute([]u8)selected_slice},
							{mime_type = "text/plain", payload = transmute([]u8)selected_slice},
						}
						if start_external_drag({
							offers       = offers[:],
							actions      = cfg.read_only ? External_Drag_Actions{.Copy} : External_Drag_Actions{.Copy, .Move},
							icon_element = "__text_drag_icon",
							hotspot      = {10, 10},
						}, ctx) {
							edit.ext_drag_active = true
							edit.ext_drag_sel = {sel_lo, sel_hi}
						}
					}
				}
			} else if response.press_pointer_kind != .Touch || edit.long_press_dragging || edit.granularity != .Char {
				drag_real := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, response.pointer_position)
				if edit.long_press_dragging {
					edit.selection = text_extend_granular_select(.Word, edit.drag_anchor, real_text, drag_real)
					edit.handle_drag_pos_dp = response.pointer_position
					state.text_bridge.show_handles = false
					state.text_bridge.show_edit_menu = false
				} else if edit.granularity != .Char {
					edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, drag_real)
				} else {
					edit.selection.cursor = drag_real
				}
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns
				reveal_caret = true
				request_frame(ctx)
			}
		} else if edit.pending_text_drag {
			// Released inside selection without dragging: collapse caret to click point.
			edit.pending_text_drag = false
			edit.granularity = .Char
			edit.drag_anchor = {}
			edit.selection = {edit.pending_text_drag_byte, edit.pending_text_drag_byte}
			edit.has_preferred_x = false
			edit.last_activity_ns = now_ns
			reveal_caret = true
			request_frame(ctx)
		} else if edit.long_press_dragging {
			edit.long_press_dragging = false
			state.text_bridge.show_handles = len(real_text) > 0
			state.text_bridge.show_edit_menu = true
			edit.last_activity_ns = now_ns
			request_frame(ctx)
		}
	}

	ime_changed_text := false
	// Chronological keyboard & text-input event stream for focused target.
	if has_focus {
		events := state.interaction.input.events[:]
		for &event in events {
			if event.consumed || event.target != element {continue}
			if event.kind == .Text_Edit {
				event.consumed = true
				if cfg.read_only {continue}
				preedit := input_event_text(&state.interaction.input, event)
				if preedit == "" {
					if edit.composition.active {
						text_composition_clear(edit)
						edit.last_activity_ns = now_ns
						reveal_caret = true
						request_frame(ctx)
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
					}
					continue
				}
				if !edit.composition.active {
					sel_start, sel_end, _ := text_selection_bounds(edit.selection)
					edit.composition.active = true
					edit.composition.start = sel_start
					edit.composition.end = sel_end
				}
				text_set_preedit(edit, preedit, cfg.multiline)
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
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
				continue
			}
			if event.kind == .Text_Input {
				event.consumed = true
				if cfg.read_only {continue}
				text_in := input_event_text(&state.interaction.input, event)
				if text_in == "" && event.delete_before == 0 && event.delete_after == 0 {
					if edit.composition.active {
						text_composition_clear(edit)
						edit.last_activity_ns = now_ns
						reveal_caret = true
						request_frame(ctx)
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
					}
					continue
				}
				sel_start, sel_end, _ := text_selection_bounds(edit.selection)
				if edit.composition.active {
					sel_start = text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
					sel_end = text_snap_utf8(real_text, clamp(edit.composition.end, sel_start, len(real_text)))
					text_composition_clear(edit)
				}
				start := sel_start - min(int(event.delete_before), sel_start)
				end := sel_end + min(int(event.delete_after), len(real_text) - sel_end)
				// An input method must describe complete UTF-8 code points.
				if text_snap_utf8(real_text, start) != start || text_snap_utf8(real_text, end) != end {continue}
				kind: Text_Edit_Kind = text_in == "" ? .Delete : (start == end ? .Insert : .Replace)
				if text_apply_edit(edit, buffer, start, end, text_in, kind, true, cfg, now_ns, scratch) {
					ime_changed_text = event.text_owner.id != 0
					changed = true
					reveal_caret = true
					request_frame(ctx)
					real_text = string(buffer[:])
				}
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
				continue
			}
			if event.kind != .Key_Down {continue}
			ime_changed_text = false
			if event.ime_escape || (edit.composition.active && event.modifiers == {} && event.key == .Escape) {
				state.platform_output.clear_composition = true
				text_composition_clear(edit)
				edit.last_activity_ns = now_ns
				reveal_caret = true
				event.consumed = true
				request_frame(ctx)
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
				continue
			}
			if edit.composition.active {
				if event.key == .Enter || event.key == .Keypad_Enter {
					// The input method owns Return until it commits or cancels preedit.
					event.consumed = true
					continue
				}
				text_composition_clear(edit)
				source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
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
				_, _, rv := text_execute_command(state, edit, buffer, cfg, {kind = .Select_All}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
				move_or_edit = rv

			case mods == {PRIMARY_MODIFIER} && event.key == .C:
				move_or_edit = false
				_, _, _ = text_execute_command(state, edit, buffer, cfg, {kind = .Copy}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)

			case mods == {PRIMARY_MODIFIER} && event.key == .X:
				ch, _, rv := text_execute_command(state, edit, buffer, cfg, {kind = .Cut}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
				if ch {changed = true}
				move_or_edit = rv

			case mods == {PRIMARY_MODIFIER} && event.key == .V:
				ch, _, rv := text_execute_command(state, edit, buffer, cfg, {kind = .Paste}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
				if ch {changed = true}
				move_or_edit = rv

			case mods == {PRIMARY_MODIFIER} && event.key == .Z:
				ch, _, rv := text_execute_command(state, edit, buffer, cfg, {kind = .Undo}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
				if ch {changed = true}
				move_or_edit = rv

			case mods == ({PRIMARY_MODIFIER, .Shift}) && event.key == .Z || (mods == {.Ctrl} && event.key == .Y):
				ch, _, rv := text_execute_command(state, edit, buffer, cfg, {kind = .Redo}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
				if ch {changed = true}
				move_or_edit = rv

			case del_mods_ok && event.key == .Backspace:
				if !cfg.read_only {
					del_start, del_end := sel_start, sel_end
					if sel_empty && del_start > 0 {
						if word {
							del_start = text_word_prev(real_text, del_end)
						} else if cfg.password {
							del_start = text_rune_prev(real_text, del_end)
						} else {
							disp_off := text_real_to_display_offset(real_text, display_text, del_end, cfg.password)
							prev_disp := text_step_cluster_left(lines[:], display_text, disp_off)
							del_start = text_display_to_real_offset(real_text, display_text, prev_disp, cfg.password)
						}
					}
					if (!word && rich_list_unwrap(edit, real_text, false)) ||
					   (del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, cfg, now_ns, scratch)) {
						edit.last_activity_ns = now_ns
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
					}
				}

			case del_mods_ok && event.key == .Delete:
				if !cfg.read_only {
					del_start, del_end := sel_start, sel_end
					if sel_empty && del_end < len(real_text) {
						if word {
							del_end = text_word_next(real_text, del_start)
						} else if cfg.password {
							del_end = text_rune_next(real_text, del_start)
						} else {
							disp_off := text_real_to_display_offset(real_text, display_text, del_start, cfg.password)
							next_disp := text_step_cluster_right(lines[:], display_text, disp_off)
							del_end = text_display_to_real_offset(real_text, display_text, next_disp, cfg.password)
						}
					}
					if del_start < del_end && text_apply_edit(edit, buffer, del_start, del_end, "", .Delete, false, cfg, now_ns, scratch) {
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
					}
				}

			case enter_mods_ok && (event.key == .Enter || event.key == .Keypad_Enter):
				if !cfg.multiline || primary {
					submitted = submitted || !event.repeat
					move_or_edit = false
				} else if !cfg.read_only {
					if rich_list_unwrap(edit, real_text, true) ||
					   text_apply_edit(edit, buffer, sel_start, sel_end, "\n", .Insert, false, cfg, now_ns, scratch) {
						edit.last_activity_ns = now_ns
						changed = true
						real_text = string(buffer[:])
						source_text, display_text, lines, max_width, total_height = shape_display_lines(state, edit, real_text, cfg, font_size, spacing, scratch)
					}
				}

			case nav_mods_ok && event.key == .Left:
				if !shift && !sel_empty {
					edit.selection = {sel_start, sel_start}
				} else {
					next: int
					if word && !cfg.password {
						next = text_word_prev(real_text, edit.selection.cursor)
					} else if primary && WORD_MODIFIER != PRIMARY_MODIFIER {
						ls, _ := text_line_span_at(real_text, edit.selection.cursor)
						next = ls
					} else if word && cfg.password {
						next = 0
					} else if cfg.password {
						next = text_rune_prev(real_text, edit.selection.cursor)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text, edit.selection.cursor, cfg.password)
						prev_disp := text_step_cluster_left(lines[:], display_text, disp_off)
						next = text_display_to_real_offset(real_text, display_text, prev_disp, cfg.password)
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
					if word && !cfg.password {
						next = text_word_next(real_text, edit.selection.cursor)
					} else if primary && WORD_MODIFIER != PRIMARY_MODIFIER {
						_, le := text_line_span_at(real_text, edit.selection.cursor)
						next = le
					} else if word && cfg.password {
						next = len(real_text)
					} else if cfg.password {
						next = text_rune_next(real_text, edit.selection.cursor)
					} else {
						disp_off := text_real_to_display_offset(real_text, display_text, edit.selection.cursor, cfg.password)
						next_disp := text_step_cluster_right(lines[:], display_text, disp_off)
						next = text_display_to_real_offset(real_text, display_text, next_disp, cfg.password)
					}
					edit.selection.cursor = next
					if !shift {edit.selection.anchor = next}
				}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case nav_mods_ok && event.key == .Home:
				next := 0
				if !primary && cfg.multiline {
					next, _ = text_line_span_at(real_text, edit.selection.cursor)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case nav_mods_ok && event.key == .End:
				next: int
				if primary || !cfg.multiline {
					next = len(real_text)
				} else {
					_, next = text_line_span_at(real_text, edit.selection.cursor)
				}
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.has_preferred_x = false
				edit.last_activity_ns = now_ns

			case cfg.multiline && nav_mods_ok && event.key == .Up:
				base_real := (!shift && !sel_empty) ? sel_start : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text, base_real, cfg.password)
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
					local_off := text_run_offset_for_x(prev_line.run, prev_line.byte_end - prev_line.byte_start, edit.preferred_x - prev_line.x)
					target_disp = prev_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text, target_disp, cfg.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns

			case cfg.multiline && nav_mods_ok && event.key == .Down:
				base_real := (!shift && !sel_empty) ? sel_end : edit.selection.cursor
				disp_off := text_real_to_display_offset(real_text, display_text, base_real, cfg.password)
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
					local_off := text_run_offset_for_x(next_line.run, next_line.byte_end - next_line.byte_start, edit.preferred_x - next_line.x)
					target_disp = next_line.byte_start + local_off
				}
				next := text_display_to_real_offset(real_text, display_text, target_disp, cfg.password)
				edit.selection.cursor = next
				if !shift {edit.selection.anchor = next}
				edit.granularity = .Char
				edit.last_activity_ns = now_ns

			case:
				handled = false
			}

			if handled {
				event.consumed = true
				state.text_bridge.show_handles = false
				state.text_bridge.show_edit_menu = false
				if move_or_edit {reveal_caret = true}
				request_frame(ctx)
			}
		}

		// Drain async OS / Text_Bridge commands targeting this field.
		for cmd in state.text_bridge.frame_commands {
			if cmd.seq > state.text_bridge.last_applied_seq {
				state.text_bridge.last_applied_seq = cmd.seq
			}
			if cmd.target_owner.id != 0 && cmd.target_owner != element {continue}
			if text_bridge_command_is_stale(cmd, state.text_bridge.revision) {continue}
			ch, sub, rv := text_execute_command(state, edit, buffer, cfg, cmd, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
			if ch {changed = true}
			if sub {submitted = true}
			if rv {reveal_caret = true}
			request_frame(ctx)
		}
	}

	// Desktop Edit Context Menu (right-click on text_input or selectable_text).
	if !cfg.disabled && !cfg.disable_context_menu {
		if response.secondary_pressed && !has_focus {
			set_focus(element, visible = true, ctx = ctx)
			has_focus = true
		}
		sel_s, sel_e, sel_emp := text_selection_bounds(edit.selection)
		_ = sel_s; _ = sel_e
		can_undo := !cfg.read_only && !cfg.password && edit.undo_cursor > 0
		can_redo := !cfg.read_only && !cfg.password && edit.undo_cursor + 1 < len(edit.undo_entries)
		can_cut := !cfg.read_only && !cfg.password && !sel_emp
		can_copy := !cfg.password && !sel_emp
		can_paste := !cfg.read_only && has_clipboard_text(ctx)
		can_select_all := len(real_text) > 0

		caps := get_platform_capabilities(ctx)
		if .Native_Edit_Menu in caps || .Native_Context_Menu in caps {
			if response.secondary_pressed {
				native_items := [?]Menu_Entry{
					{id = 1, kind = .Item, label = "Undo", shortcut = "Ctrl+Z", disabled = !can_undo},
					{id = 2, kind = .Item, label = "Redo", shortcut = "Ctrl+Y", disabled = !can_redo},
					{kind = .Separator},
					{id = 3, kind = .Item, label = "Cut", shortcut = "Ctrl+X", disabled = !can_cut},
					{id = 4, kind = .Item, label = "Copy", shortcut = "Ctrl+C", disabled = !can_copy},
					{id = 5, kind = .Item, label = "Paste", shortcut = "Ctrl+V", disabled = !can_paste},
					{kind = .Separator},
					{id = 6, kind = .Item, label = "Select All", shortcut = "Ctrl+A", disabled = !can_select_all},
				}
				if clicked_id, ok := show_native_context_menu(native_items[:], response.pointer_position, ctx = ctx); ok {
					cmd_kind: Text_Command_Kind = .Dismiss_Edit_Menu
					switch clicked_id {
					case 1: cmd_kind = .Undo
					case 2: cmd_kind = .Redo
					case 3: cmd_kind = .Cut
					case 4: cmd_kind = .Copy
					case 5: cmd_kind = .Paste
					case 6: cmd_kind = .Select_All
					}
					if cmd_kind != .Dismiss_Edit_Menu {
						ch, sub, rv := text_execute_command(state, edit, buffer, cfg, {kind = cmd_kind}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
						if ch {changed = true}
						if sub {submitted = true}
						if rv {reveal_caret = true}
						request_frame(ctx)
					}
				}
			}
		} else {
			menu_items := [?]Menu_Item{
				{label = "Undo", shortcut = "Ctrl+Z", disabled = !can_undo},
				{label = "Redo", shortcut = "Ctrl+Y", disabled = !can_redo},
				{separator = true},
				{label = "Cut", shortcut = "Ctrl+X", disabled = !can_cut},
				{label = "Copy", shortcut = "Ctrl+C", disabled = !can_copy},
				{label = "Paste", shortcut = "Ctrl+V", disabled = !can_paste},
				{separator = true},
				{label = "Select All", shortcut = "Ctrl+A", disabled = !can_select_all},
			}
			if idx, clicked := context_menu(element, menu_items[:], ctx = ctx); clicked {
				cmd_kind: Text_Command_Kind = .Dismiss_Edit_Menu
				switch idx {
				case 0: cmd_kind = .Undo
				case 1: cmd_kind = .Redo
				case 3: cmd_kind = .Cut
				case 4: cmd_kind = .Copy
				case 5: cmd_kind = .Paste
				case 7: cmd_kind = .Select_All
				}
				if cmd_kind != .Dismiss_Edit_Menu {
					ch, sub, rv := text_execute_command(state, edit, buffer, cfg, {kind = cmd_kind}, &real_text, &source_text, &display_text, &lines, &max_width, &total_height, origin, scroll, font_size, spacing, now_ns, scratch, ctx)
					if ch {changed = true}
					if sub {submitted = true}
					if rv {reveal_caret = true}
					request_frame(ctx)
				}
			}
		}
	}

	// Keep tracked metadata and scroll synced after any pointer/keyboard updates.
	if has_focus {
		edit.selection = text_clamp_selection(edit.selection, real_text)
		edit.tracked_len = len(real_text)
		edit.tracked_hash = text_hash(real_text)
		edit.revision = cfg.revision
		if !cfg.password && edit.selection != prev_selection &&
		   edit.selection.anchor != edit.selection.cursor &&
		   .Primary_Selection in get_platform_capabilities(ctx) {
			sel_min, sel_max, _ := text_selection_bounds(edit.selection)
			if sel_max <= len(real_text) && sel_min < sel_max {
				_ = set_primary_selection(real_text[sel_min:sel_max], ctx)
			}
		}
	}

	// Edge auto-scroll during pointer or handle drag selection.
	auto_scrolled := false
	if has_focus && has_bounds && !cfg.disabled && (edit.handle_drag_active || edit.long_press_dragging || response.captured || response.dragging) {
		EDGE_ZONE_DP :: 20.0
		AUTO_SCROLL_BASE_SPEED :: 180.0
		drag_pos := (edit.handle_drag_active || edit.long_press_dragging) ? edit.handle_drag_pos_dp : response.pointer_position
		max_sx := max(max_width + 2 - viewport_bounds.width, 0)
		max_sy := cfg.multiline ? max(total_height - viewport_bounds.height, 0) : 0

		vx: f32
		left_over := (viewport_bounds.x + EDGE_ZONE_DP) - drag_pos.x
		right_over := drag_pos.x - (viewport_bounds.x + viewport_bounds.width - EDGE_ZONE_DP)
		if left_over > 0 && scroll.x > 0 {
			vx = -clamp(left_over / EDGE_ZONE_DP, 0.25, 4.0) * AUTO_SCROLL_BASE_SPEED
		} else if right_over > 0 && scroll.x < max_sx {
			vx = clamp(right_over / EDGE_ZONE_DP, 0.25, 4.0) * AUTO_SCROLL_BASE_SPEED
		}

		vy: f32
		if cfg.multiline && max_sy > 0 {
			top_over := (viewport_bounds.y + EDGE_ZONE_DP) - drag_pos.y
			bottom_over := drag_pos.y - (viewport_bounds.y + viewport_bounds.height - EDGE_ZONE_DP)
			if top_over > 0 && scroll.y > 0 {
				vy = -clamp(top_over / EDGE_ZONE_DP, 0.25, 4.0) * AUTO_SCROLL_BASE_SPEED
			} else if bottom_over > 0 && scroll.y < max_sy {
				vy = clamp(bottom_over / EDGE_ZONE_DP, 0.25, 4.0) * AUTO_SCROLL_BASE_SPEED
			}
		}

		if vx != 0 || vy != 0 {
			dt := state.frame_dt > 0 ? state.frame_dt : f32(1.0 / 60.0)
			scroll.x = clamp(scroll.x + vx * dt, 0, max_sx)
			scroll.y = cfg.multiline ? clamp(scroll.y + vy * dt, 0, max_sy) : 0
			clamped_hit := [2]f32{
				clamp(drag_pos.x, viewport_bounds.x, viewport_bounds.x + viewport_bounds.width),
				clamp(drag_pos.y, viewport_bounds.y, viewport_bounds.y + viewport_bounds.height),
			}
			hit := text_hit_test(lines[:], real_text, display_text, cfg.password, origin, scroll, clamped_hit)
			if edit.handle_drag_active && !edit.long_press_dragging {
				switch edit.handle_drag_kind {
				case .Caret: edit.selection = {hit, hit}
				case .Start: edit.selection.anchor = hit
				case .End:   edit.selection.cursor = hit
				}
			} else if edit.granularity != .Char {
				edit.selection = text_extend_granular_select(edit.granularity, edit.drag_anchor, real_text, hit)
			} else {
				edit.selection.cursor = hit
			}
			edit.last_activity_ns = now_ns
			auto_scrolled = true
			request_frame_at(state, now_ns + 16_000_000)
			request_frame(ctx)
		}
	}

	y_pad = content_y_offset(cfg, viewport_bounds, has_bounds, total_height)

	is_composing := has_focus && edit.composition.active && len(edit.preedit_text) > 0
	caret_src := edit.selection.cursor
	if is_composing {
		c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
		caret_src = clamp(c_start + edit.composition.clause_end, c_start, len(source_text))
	}
	disp_caret := text_real_to_display_offset(source_text, display_text, caret_src, cfg.password)
	_, caret_x, caret_y, caret_h := text_caret_coords(lines[:], disp_caret)

	if has_bounds {
		if has_focus && reveal_caret && !auto_scrolled {
			rev_src := (edit.handle_drag_active && edit.handle_drag_kind == .Start) ? edit.selection.anchor : caret_src
			rev_disp := text_real_to_display_offset(source_text, display_text, rev_src, cfg.password)
			_, rev_x, rev_y, rev_h := text_caret_coords(lines[:], rev_disp)
			caret_margin: f32 = 2
			if rev_x < scroll.x {
				scroll.x = rev_x
			} else if rev_x + caret_margin > scroll.x + viewport_bounds.width {
				scroll.x = rev_x + caret_margin - viewport_bounds.width
			}
			if cfg.multiline {
				if rev_y < scroll.y {
					scroll.y = rev_y
				} else if rev_y + rev_h > scroll.y + viewport_bounds.height {
					scroll.y = rev_y + rev_h - viewport_bounds.height
				}
			}
		}
		scroll.x = clamp(scroll.x, 0, max(max_width + 2 - viewport_bounds.width, 0))
		scroll.y = cfg.multiline ? clamp(scroll.y, 0, max(total_height - viewport_bounds.height, 0)) : 0
		if view != nil {view.scroll = scroll}

		// Bring focused text caret into view above soft keyboard when IME is visible.
		if has_focus && state.metrics.keyboard_visible && state.metrics.keyboard_inset > 0 && state.layout.viewport.y > 0 {
			vis_bottom := state.layout.viewport.y - state.metrics.keyboard_inset - 12
			caret_bottom := origin.y + (caret_y - scroll.y) + caret_h
			if caret_bottom > vis_bottom {
				overshoot := caret_bottom - vis_bottom
				clip := scroll_target_clip(state, {origin.x + 1, origin.y + 1})
				if clip != 0 && int(clip) < len(state.layout.completed.clips) {
					owner_id := state.layout.completed.clips[clip].element_id
					if owner_id != element.id {
						_ = scroll_dispatch(&state.layout, clip, {origin.x + 1, origin.y + 1}, {0, overshoot}, .Touch, .Pre_Scroll)
						request_frame(ctx)
					}
				}
			}
		}
	}


	window_focused := state.interaction.input.window_focused
	blink_visible := false
	if has_focus && !cfg.read_only && window_focused {
		elapsed := now_ns >= edit.last_activity_ns ? now_ns - edit.last_activity_ns : 0
		phase := elapsed / CARET_BLINK_PERIOD_NS
		blink_visible = phase % 2 == 0
		next_blink := edit.last_activity_ns + (phase + 1) * CARET_BLINK_PERIOD_NS
		request_frame_at(state, next_blink)

		effective_kind := cfg.input_kind
		if cfg.password && effective_kind == .Text {effective_kind = .Password}
		set_text_input_area(
			{0, caret_y - scroll.y, 0, caret_h},
			caret_x - scroll.x,
			element,
			ctx,
			input_kind = effective_kind,
			capitalization = cfg.capitalization,
			autocorrect = cfg.autocorrect,
			multiline = cfg.multiline,
			return_key = cfg.return_key,
		)
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
			area := &state.platform_output.text_input
			if !cfg.password && effective_kind != .Password {
				area.surrounding = real_text
				area.has_surrounding = true
				area.cursor, area.anchor = edit.selection.cursor, edit.selection.anchor
				area.ime_changed_text = ime_changed_text
			}
		}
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
			canvas_index := state.layout.open
			canvas_elem := &state.layout.building.elements[canvas_index]
			canvas := Text_Canvas{
				width = max_width, height = total_height, alignment = alignment, multiline = cfg.multiline,
			}
			if has_focus {state.text_output_canvas = canvas_index}
			fit_w := cfg.box.width.mode == .Fit ? max_width + 2 : 0
			fit_h := cfg.box.height.mode == .Fit ? max(total_height, f32(font_size)) : f32(font_size)
			canvas_elem.rules.intrinsic = {
				size          = {.X = fit_w, .Y = fit_h},
				minimum       = {.X = 0, .Y = f32(font_size)},
				reflow_height = false,
			}

			if is_composing {
				c_start := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
				c_end := clamp(c_start + len(edit.preedit_text), c_start, len(source_text))
				disp_s := text_real_to_display_offset(source_text, display_text, c_start, cfg.password)
				disp_e := text_real_to_display_offset(source_text, display_text, c_end, cfg.password)
				pre_rects := make([dynamic]Bounds, 0, len(lines), scratch)
				for line in lines {
					text_run_selection_rects(line.run, line.byte_start, line.byte_end, disp_s, disp_e, line.y, line.height, &pre_rects, line.x)
				}
				for r in pre_rects {
					draw_rect({r.x - scroll.x, r.y + r.height - 1.5 - scroll.y, r.width, 1}, palette.color_text_secondary, layer = .Foreground, ctx = ctx)
				}
				if edit.composition.clause_end > edit.composition.clause_start {
					cl_s := text_real_to_display_offset(source_text, display_text, c_start + edit.composition.clause_start, cfg.password)
					cl_e := text_real_to_display_offset(source_text, display_text, c_start + edit.composition.clause_end, cfg.password)
					clause_rects := make([dynamic]Bounds, 0, len(lines), scratch)
					for line in lines {
						text_run_selection_rects(line.run, line.byte_start, line.byte_end, cl_s, cl_e, line.y, line.height, &clause_rects, line.x)
					}
					for r in clause_rects {
						draw_rect({r.x - scroll.x, r.y + r.height - 2 - scroll.y, r.width, 2}, palette.color_accent, layer = .Foreground, ctx = ctx)
					}
				}
			} else if has_focus {
				sel_start, sel_end, sel_empty := text_selection_bounds(edit.selection)
				if !sel_empty {
					disp_s := text_real_to_display_offset(source_text, display_text, sel_start, cfg.password)
					disp_e := text_real_to_display_offset(source_text, display_text, sel_end, cfg.password)
					rects := make([dynamic]Bounds, 0, len(lines), scratch)
					for line in lines {
						text_run_selection_rects(line.run, line.byte_start, line.byte_end, disp_s, disp_e, line.y, line.height, &rects, line.x)
					}
					sel_color: Color = window_focused ? (cfg.selection_color != nil ? cfg.selection_color : Color(palette.color_text_selection)) : Color(palette.color_selection_inactive)
					for r in rects {
						draw_rect(
							{r.x - scroll.x, r.y - scroll.y, r.width, r.height},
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
				structured := cfg.rich != nil && cfg.multiline && !cfg.password && len(cfg.rich.blocks) > 0
				origins: [][2]f32
				if structured {origins = make([][2]f32, len(lines), scratch)}
				for line, i in lines {
					if structured && i < len(origins) {
						height := cfg.line_height != 0 ? f32(cfg.line_height) : line.run.height
						origins[i] = {line.x, line.y + (line.height - height)*0.5}
						if line.bullet && cfg.rich_layout.bullet_radius > 0 {
							ink := cfg.text_color != nil ? cfg.text_color : Color(palette.color_text)
							draw_circle({line.x - cfg.rich_layout.bullet_gap - scroll.x,
							             line.y + line.height*0.5 + y_pad - scroll.y},
							            cfg.rich_layout.bullet_radius, ink, ctx = ctx, layer = .Foreground)
						}
					}
					if cfg.rich != nil && !cfg.password && len(cfg.rich.spans) > 0 {
						ink, _ := cfg.text_color.(RGBA)
						if ink == {} {ink = palette.color_text}
						rich_paint_line(line, cfg.rich.spans[:], edit, is_composing, scroll, 0, cfg.rich_layout.bold_font,
						                ink, palette.color_accent, scratch, ctx)
					}
					if i < len(text_runs) {text_runs[i] = line.run}
				}
				is_placeholder := len(display_text) == 0 && cfg.placeholder != ""
				text_offset := [2]f32{-scroll.x, -scroll.y}
				if is_placeholder {
					ph_run := text_edit_shape_line(state, cfg.placeholder, cfg.font, font_size, spacing, &edit.run_buffer, scratch)
					clear(&text_runs)
					append(&text_runs, ph_run)
					origins = nil
					canvas.placeholder_width = ph_run.width
				}
				text_color: Color = cfg.text_color != nil ? cfg.text_color : Color(palette.color_text)
				if cfg.disabled && !cfg.explicit_style {
					text_color = palette.color_text_disabled
				} else if is_placeholder {
					text_color = cfg.placeholder_color != nil ? cfg.placeholder_color : Color(palette.color_text_secondary)
				}
				frame_text^ = {
					state      = state,
					value      = is_placeholder ? cfg.placeholder : display_text,
					pre_shaped = true,
					offset     = text_offset,
					line_origins = origins,
					lines      = text_runs[:],
					config     = {
						font           = cfg.font,
						font_size      = font_size,
						letter_spacing = cfg.letter_spacing,
						line_height    = cfg.line_height,
						color          = text_color,
					},
				}
				canvas_elem.text = frame_text
			}

			canvas_extras, has_canvas_extras := element_extras_or_add(&state.layout.building, canvas_elem)
			if has_canvas_extras {canvas_extras.text_canvas = canvas}
			if has_canvas_extras && cfg.multiline && !cfg.password && (cfg.wrap_words || cfg.rich != nil) && !has_focus && !is_composing && len(display_text) > 0 {
				if reflow := new(Text_Edit_Reflow, scratch); reflow != nil {
					built_w := has_bounds ? viewport_bounds.width : f32(0)
					r_blocks: []Rich_Block
					r_spans: []Rich_Span
					r_layout := cfg.rich_layout
					if cfg.rich != nil {
						r_blocks = rich_blocks_for_display(cfg.rich, real_text, display_text, edit, scratch)
						r_spans = cfg.rich.spans[:]
						if !cfg.unscaled_text {
							r_layout.heading_size = scaled_text_size(r_layout.heading_size, ctx)
							r_layout.heading_line_height = scaled_text_size(r_layout.heading_line_height, ctx)
							r_layout.body_line_height = scaled_text_size(r_layout.body_line_height, ctx)
						}
					}
					ink_rgba, _ := cfg.text_color.(RGBA)
					if ink_rgba == {} {ink_rgba = palette.color_text}
					reflow^ = {
						display_text = display_text,
						built_width  = built_w,
						font         = cfg.font,
						font_size    = font_size,
						line_height  = cfg.line_height,
						spacing      = spacing,
						blocks       = r_blocks,
						spans        = r_spans,
						rich_layout  = r_layout,
						bullet_color = cfg.text_color != nil ? cfg.text_color : Color(palette.color_text),
						ink          = ink_rgba,
						link_ink     = palette.color_accent,
						scroll       = scroll,
						y_pad        = y_pad,
					}
					canvas.reflow = reflow
					canvas_extras.text_canvas = canvas
				}
			}
			if blink_visible {
				caret_w: f32 = 1.5
				caret_col: Color = cfg.caret_color != nil ? cfg.caret_color : Color(palette.color_text_bright)
				draw_rect(
					{caret_x - scroll.x, caret_y - scroll.y, caret_w, caret_h},
					caret_col,
					layer = .Foreground,
					ctx = ctx,
				)
			}
		}
	}

	// Stage immutable Text_Bridge_Snapshot for IME / Android handles / ActionMode.
	if has_focus {
		scale := get_pixel_density(ctx)
		if !(scale > 0) {scale = 1}
		effective_kind := cfg.input_kind
		if cfg.password && effective_kind == .Text {effective_kind = .Password}
		auto := effective_kind != .Password && effective_kind != .Number
		if cfg_auto, has_auto := cfg.autocorrect.?; has_auto {
			auto = cfg_auto
		}
		if effective_kind == .Password {auto = false}

		sel_min_b, sel_max_b, sel_empty := text_selection_bounds(edit.selection)
		snap_text := is_composing ? source_text : real_text
		sel_start_u16: i32
		sel_end_u16: i32
		comp_start_u16: i32 = -1
		comp_end_u16: i32 = -1
		if is_composing {
			c_s := text_snap_utf8(real_text, clamp(edit.composition.start, 0, len(real_text)))
			comp_start_u16 = i32(utf8_byte_to_utf16_unit(source_text, c_s))
			comp_end_u16 = i32(utf8_byte_to_utf16_unit(source_text, c_s + len(edit.preedit_text)))
			caret_u16 := i32(utf8_byte_to_utf16_unit(source_text, caret_src))
			sel_start_u16 = caret_u16
			sel_end_u16 = caret_u16
		} else {
			sel_start_u16 = i32(utf8_byte_to_utf16_unit(real_text, edit.selection.anchor))
			sel_end_u16 = i32(utf8_byte_to_utf16_unit(real_text, edit.selection.cursor))
		}

		disp_a := text_real_to_display_offset(source_text, display_text, sel_min_b, cfg.password)
		disp_b := text_real_to_display_offset(source_text, display_text, sel_max_b, cfg.password)
		_, ax, ay, ah := text_caret_coords(lines[:], disp_a)
		_, bx, by, bh := text_caret_coords(lines[:], disp_b)

		caret_px := [4]f32{
			(caret_x - scroll.x) * scale, (caret_y - scroll.y) * scale, 1.5 * scale, caret_h * scale,
		}
		start_h_px := [4]f32{
			(ax - scroll.x) * scale, (ay - scroll.y) * scale, 2.0 * scale, ah * scale,
		}
		end_h_px := [4]f32{
			(bx - scroll.x) * scale, (by - scroll.y) * scale, 2.0 * scale, bh * scale,
		}
		ux0 := min(start_h_px[0], end_h_px[0])
		uy0 := min(start_h_px[1], end_h_px[1])
		ux1 := max(start_h_px[0] + start_h_px[2], end_h_px[0] + end_h_px[2])
		uy1 := max(start_h_px[1] + start_h_px[3], end_h_px[1] + end_h_px[3])

		text_bridge_stage_snapshot(state, {
			owner               = element,
			active              = true,
			editable            = !cfg.read_only && !cfg.disabled,
			password            = cfg.password,
			multiline           = cfg.multiline,
			input_kind          = effective_kind,
			capitalization      = cfg.capitalization,
			autocorrect         = auto,
			return_key          = cfg.return_key,
			text_utf8           = snap_text,
			sel_start_u16       = sel_start_u16,
			sel_end_u16         = sel_end_u16,
			comp_start_u16      = comp_start_u16,
			comp_end_u16        = comp_end_u16,
			can_cut             = !cfg.read_only && !cfg.password && !sel_empty,
			can_copy            = !cfg.password && !sel_empty,
			can_paste           = !cfg.read_only && has_clipboard_text(ctx),
			can_select_all      = len(real_text) > 0,
			caret_rect_px       = caret_px,
			sel_start_handle_px = start_h_px,
			sel_end_handle_px   = end_h_px,
			sel_union_rect_px   = {ux0, uy0, max(ux1 - ux0, 1), max(uy1 - uy0, 1)},
			show_handles        = state.text_bridge.show_handles,
			show_edit_menu      = state.text_bridge.show_edit_menu,
			long_press_dragging = edit.long_press_dragging,
		})
	}

	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_accessibility_finish_field(state, element, string(buffer[:]))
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

@(private)
Text_Edit_Reflow :: struct {
	display_text: string,
	built_width:  f32,
	font:         Font,
	font_size:    u16,
	line_height:  u16,
	spacing:      f32,
	blocks:       []Rich_Block,
	spans:        []Rich_Span,
	rich_layout:  Rich_Text_Layout,
	bullet_color: Color,
	ink:          RGBA,
	link_ink:     RGBA,
	scroll:       [2]f32,
	y_pad:        f32,
}

Text_Canvas :: struct {
	width, height:     f32,
	alignment:         Text_Alignment,
	multiline:         bool,
	placeholder_width: Maybe(f32),
	reflow:            ^Text_Edit_Reflow,
}

// Re-wrap multiline text_input canvases against their current solved viewport width
// right after compute_layout so divider drags and resizes wrap on Frame 1 with zero lag.
@(private)
reflow_text_input_canvases :: proc(state: ^State) {
	if state == nil {return}
	frame := &state.layout.building
	scratch := scratch_allocator(frame.scratch)
	for &elem in frame.elements {
		extras := element_extras(frame, &elem)
		if extras == nil {continue}
		canvas, has_canvas := extras.text_canvas.?
		if !has_canvas || canvas.reflow == nil || elem.text == nil {continue}
		r := canvas.reflow
		solved_w := elem.geometry.bounds.width
		if solved_w <= 0 || abs(solved_w - r.built_width) <= 0.5 {continue}

		lines, max_w, total_h := text_edit_build_lines(
			state, r.display_text, r.font, r.font_size, r.line_height, r.spacing,
			&state.text_edit.run_buffer, scratch, solved_w, r.blocks, r.rich_layout, r.spans,
		)
		text_runs := make([dynamic]Text_Run, len(lines), scratch)
		structured := len(r.blocks) > 0
		origins: [][2]f32
		if structured {origins = make([][2]f32, len(lines), scratch)}
		clear(&extras.shapes)
		if extras.shapes.allocator.procedure == nil {extras.shapes.allocator = scratch}
		for &line, i in lines {
			if structured && i < len(origins) {
				lh := r.line_height != 0 ? f32(r.line_height) : line.run.height
				origins[i] = {line.x, line.y + (line.height - lh) * 0.5}
				if line.bullet && r.rich_layout.bullet_radius > 0 {
					append(&extras.shapes, Element_Shape{
						shape = Shape_Circle{
							center = {line.x - r.rich_layout.bullet_gap - r.scroll.x, line.y + line.height * 0.5 + r.y_pad - r.scroll.y},
							radius = r.rich_layout.bullet_radius,
							color  = r.bullet_color,
							space  = .Local,
						},
						layer = .Foreground,
					})
				}
			}
			if len(r.spans) > 0 {
				for &glyph in line.run.glyphs {
					pos := line.byte_start + int(glyph.text_offset)
					marks := rich_marks_at(r.spans, pos, pos + 1)
					if glyph.key.font != SYSTEM_EMOJI_FONT {
						if .Bold in marks && (r.rich_layout.bold_font == DEFAULT_FONT || glyph.key.font != r.rich_layout.bold_font) {glyph.key.style += {.Bold}}
						if .Italic in marks {glyph.key.style += {.Italic}}
					}
					if .Link in marks {glyph.ink = r.link_ink}
					if col, has_col := rich_color_at(r.spans, pos); has_col {glyph.ink = col}
				}
				rects := make([dynamic]Bounds, 0, 4, scratch)
				for span in r.spans {
					if bg, has_bg := span.background.?; has_bg && bg.a > 0 {
						clear(&rects)
						text_run_selection_rects(line.run, line.byte_start, line.byte_end, span.start, span.end, line.y, line.height, &rects, line.x)
						for rc in rects {
							append(&extras.shapes, Element_Shape{
								shape = Shape_Rect{bounds = {rc.x - r.scroll.x - 2, rc.y + r.y_pad - r.scroll.y, rc.width + 4, rc.height}, color = bg, radii = corners(3), space = .Local},
								layer = .Background,
							})
						}
					}
					if span.mark != .Underline && span.mark != .Strike && span.mark != .Link {continue}
					clear(&rects)
					text_run_selection_rects(line.run, line.byte_start, line.byte_end, span.start, span.end, line.y, line.height, &rects, line.x)
					for rc in rects {
						y := span.mark == .Strike ? rc.y + rc.height * 0.55 : rc.y + rc.height - 1.5
						col := span.mark == .Link ? r.link_ink : r.ink
						append(&extras.shapes, Element_Shape{
							shape = Shape_Rect{bounds = {rc.x - r.scroll.x, y + r.y_pad - r.scroll.y, rc.width, 1}, color = col, space = .Local},
							layer = .Foreground,
						})
					}
				}
			}
			if i < len(text_runs) {text_runs[i] = line.run}
		}
		elem.text.lines = text_runs[:]
		elem.text.line_origins = origins
		canvas.width = max_w
		canvas.height = total_h
		extras.text_canvas = canvas
	}
}

@(private)
text_x_alignment :: proc(alignment: Text_Alignment, viewport_width, text_width: f32) -> f32 {
	extra := max(viewport_width - text_width, 0)
	switch alignment {
	case .Left:   return 0
	case .Center: return extra * 0.5
	case .Right:  return extra
	}
	unreachable()
}

@(private)
text_canvas_offset :: proc(canvas: Text_Canvas, bounds: Bounds) -> [2]f32 {
	if canvas.multiline {return {}}
	return {
		text_x_alignment(canvas.alignment, bounds.width, canvas.width),
		max(bounds.height - canvas.height, 0) * 0.5,
	}
}

@(private)
resolve_text_output_geometry :: proc(state: ^State) {
	index := state.text_output_canvas
	if index == 0 || !state.text_bridge.has_pending_snapshot {return}
	frame := &state.layout.building
	canvas := &frame.elements[index]
	canvas_extras := element_extras(frame, canvas)
	if canvas_extras == nil {return}
	bounds := canvas.geometry.bounds
	offset := text_canvas_offset(canvas_extras.text_canvas.?, bounds)
	origin := [2]f32{bounds.x, bounds.y} + offset
	viewport := frame.elements[canvas.parent].geometry.bounds

	snap := &state.text_bridge.pending_snapshot
	area := &state.platform_output.text_input
	if area.active && area.owner == snap.owner {
		area.bounds.x = viewport.x
		area.bounds.y += origin.y
		area.bounds.width = viewport.width
		area.cursor_x += origin.x - viewport.x
	}
	scale := frame.pixel_density
	snap.field_bounds_px = [4]f32{viewport.x, viewport.y, viewport.width, viewport.height} * scale
	delta := [4]f32{origin.x, origin.y, 0, 0} * scale
	snap.caret_rect_px += delta
	snap.sel_start_handle_px += delta
	snap.sel_end_handle_px += delta
	snap.sel_union_rect_px += delta
}

Selectable_Text_Config :: struct {
	using text:  Text_Config,
	width:       Axis_Sizing,
	height:      Axis_Sizing,
	padding:     Insets,
	multiline:   bool,
	wrap_words:  bool,
	rich:        ^Rich_Text,
	rich_layout: Rich_Text_Layout,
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
	selection_scope_register_item(state, id, value)
	scratch := scratch_allocator(state.layout.building.scratch)
	buf := make([dynamic]u8, 0, len(value), scratch)
	if len(value) > 0 {
		append(&buf, ..transmute([]u8)value)
	}
	cfg := Text_Input_Config{
		box = {
			width   = config.width,
			height  = config.height,
			padding = config.padding,
			color   = RGBA{},
			border  = {width = insets(0), color = RGBA{}},
		},
		font           = config.font,
		font_size      = config.font_size > 0 ? config.font_size : 13,
		letter_spacing = config.letter_spacing,
		line_height    = config.line_height,
		unscaled_text  = config.unscaled_text,
		text_color     = config.color,
		multiline      = config.multiline,
		wrap_words     = config.wrap_words,
		read_only      = true,
		rich           = config.rich,
		rich_layout    = config.rich_layout,
	}
	return text_input_impl(&buf, cfg, id, ctx, nil)
}

text_clear_undo :: proc(id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	elem := resolve_element_id(state, id)
	if elem.id == 0 {return}
	if state.text_edit.owner == elem {
		text_undo_reset(&state.text_edit)
	}
}

// Rich text

Rich_Mark :: enum u8 {Bold, Italic, Underline, Strike, Link, Style}
Rich_Marks :: bit_set[Rich_Mark; u8]

// UTF-8 byte ranges into the caller's text. Ranges of different kinds may overlap.
Rich_Span :: struct {
	start, end: int,
	mark:       Rich_Mark,
	color:      Maybe(RGBA),
	background: Maybe(RGBA),
}

rich_text_add_style :: proc(doc: ^Rich_Text, start, end: int, color: Maybe(RGBA) = nil, background: Maybe(RGBA) = nil, mark: Rich_Mark = .Style) {
	if doc == nil || end <= start {return}
	append(&doc.spans, Rich_Span{start = start, end = end, mark = mark, color = color, background = background})
}

@(private)
rich_color_at :: proc(spans: []Rich_Span, pos: int) -> (RGBA, bool) {
	found := false
	res: RGBA
	for span in spans {
		if pos >= span.start && pos < span.end {
			if col, ok := span.color.?; ok {
				res = col
				found = true
			}
		}
	}
	return res, found
}

Rich_Text :: struct {
	spans: [dynamic]Rich_Span,
	blocks: [dynamic]Rich_Block,
}

@(private)
RICH_MIME :: "application/x-sati-rich-text+json"

@(private)
Rich_Clipboard :: struct {text: string, spans: []Rich_Span, blocks: []Rich_Block}

@(private)
rich_copy :: proc(value: string, start, end: int, doc: ^Rich_Text, scratch: mem.Allocator, ctx: ^Context) {
	if doc != nil {
		spans := make([dynamic]Rich_Span, 0, len(doc.spans), scratch)
		for span in doc.spans {
			rich_append(&spans, max(span.start, start) - start, min(span.end, end) - start, span.mark)
		}
		blocks: []Rich_Block
		if len(doc.blocks) > 0 {
			indices := rich_block_edit(value, start, end)
			last := indices.first + indices.removed + 1
			if last <= len(doc.blocks) {blocks = doc.blocks[indices.first:last]}
		}
		if len(spans) > 0 || len(blocks) > 0 {
			payload := Rich_Clipboard{text = value[start:end], spans = spans[:], blocks = blocks}
			mimes := [?]string{"text/plain;charset=utf-8", "text/plain", RICH_MIME}
			if set_clipboard_data(mimes[:], proc(mime: string, value: rawptr, allocator: mem.Allocator) -> ([]u8, bool) {
				item := cast(^Rich_Clipboard)value
				if mime == RICH_MIME {
					bytes, err := json.marshal(item^, allocator = allocator)
					return bytes, err == nil
				}
				bytes, err := slice.clone(transmute([]u8)item.text, allocator)
				return bytes, err == nil
			}, &payload, ctx) {return}
		}
	}
	_ = set_clipboard_text(value[start:end], ctx)
}

@(private)
rich_clipboard_format :: proc(value: string, scratch: mem.Allocator, ctx: ^Context) -> Rich_Clipboard {
	data, ok := get_clipboard_data(RICH_MIME, scratch, ctx)
	if !ok || len(data) > 1024 * 1024 {return {}}
	item: Rich_Clipboard
	if json.unmarshal(data, &item, allocator = scratch) != nil || item.text != value {return {}}
	for span in item.spans {
		if span.start < 0 || span.end > len(value) || span.start >= span.end ||
		   span.mark > .Link || text_snap_utf8(value, span.start) != span.start ||
		   text_snap_utf8(value, span.end) != span.end {return {}}
	}
	if len(item.blocks) > 0 && len(item.blocks) != strings.count(value, "\n") + 1 {return {}}
	for block in item.blocks {
		if block.kind > .Bullet ||
		   !(0 <= block.margin_top && block.margin_top <= 4096) ||
		   !(0 <= block.margin_bottom && block.margin_bottom <= 4096) {return {}}
	}
	return item
}

rich_text_clear :: proc(doc: ^Rich_Text) {
	if doc != nil {
		clear(&doc.spans)
		clear(&doc.blocks)
	}
}

rich_text_destroy :: proc(doc: ^Rich_Text) {
	if doc != nil {
		delete(doc.spans)
		delete(doc.blocks)
		doc^ = {}
	}
}

rich_text_assign :: proc(doc: ^Rich_Text, spans: []Rich_Span) -> bool {
	if doc == nil {return true}
	if reserve(&doc.spans, len(spans)) != nil {return false}
	resize(&doc.spans, len(spans))
	copy(doc.spans[:], spans)
	return true
}

@(private)
rich_append :: proc(spans: ^[dynamic]Rich_Span, start, end: int, mark: Rich_Mark) {
	if start < end {append(spans, Rich_Span{start = start, end = end, mark = mark})}
}

@(private)
rich_normalize :: proc(spans: ^[dynamic]Rich_Span) {
	slice.sort_by(spans[:], proc(a, b: Rich_Span) -> bool {
		return a.mark < b.mark || (a.mark == b.mark && a.start < b.start)
	})
	count := 0
	for span in spans[:] {
		if count > 0 && spans^[count-1].mark == span.mark && span.start <= spans^[count-1].end {
			spans^[count-1].end = max(spans^[count-1].end, span.end)
		} else {
			spans^[count] = span
			count += 1
		}
	}
	resize(spans, count)
}

@(private)
rich_marks_at :: proc(spans: []Rich_Span, start, end: int, typing := false) -> Rich_Marks {
	marks: Rich_Marks
	for span in spans {
		if (typing ? span.start < start : span.start <= start) && end <= span.end {
			marks += {span.mark}
		}
	}
	return marks
}

@(private)
rich_replace :: proc(doc: ^Rich_Text, start, end, inserted: int, marks: Rich_Marks, scratch: mem.Allocator) {
	if doc == nil {return}
	out := make([dynamic]Rich_Span, 0, len(doc.spans), scratch)
	delta := inserted - (end - start)
	for span in doc.spans {
		rich_append(&out, span.start, min(span.end, start), span.mark)
		rich_append(&out, max(span.start, end) + delta, span.end + delta, span.mark)
	}
	for mark in marks {rich_append(&out, start, start + inserted, mark)}
	rich_normalize(&out)
	_ = rich_text_assign(doc, out[:])
}

// Format the current selection in a focused rich text input. An empty selection
// changes the style of subsequent typing at that caret.
rich_text_toggle :: proc(doc: ^Rich_Text, mark: Rich_Mark, id: ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || doc == nil {return false}
	owner := get_element_id(id, ctx)
	edit := &state.text_edit
	if owner.id == 0 || edit.owner != owner || get_focus(ctx) != owner || edit.rich != doc || edit.composition.active {
		return false
	}
	start, end, empty := text_selection_bounds(edit.selection)
	marks := rich_marks_at(doc.spans[:], start, end, empty)
	if empty {
		if edit.typing_at == start {marks = edit.typing_marks}
		edit.typing_at = start
		edit.typing_marks = marks ~ Rich_Marks{mark}
	} else {
		out := make([dynamic]Rich_Span, 0, len(doc.spans) + 1, scratch_allocator(state.layout.building.scratch))
		for span in doc.spans {
			if span.mark != mark {
				append(&out, span)
			} else {
				rich_append(&out, span.start, min(span.end, start), mark)
				rich_append(&out, max(span.start, end), span.end, mark)
			}
		}
		if mark not_in marks {rich_append(&out, start, end, mark)}
		rich_normalize(&out)
		if !rich_text_assign(doc, out[:]) {return false}
		text_undo_push_snapshot(edit, string(edit.rich_buffer^[:]), edit.selection)
	}
	edit.last_edit_kind = .None
	request_frame(ctx)
	return true
}

// Uses the editor's normal selection/caret and undo behavior to insert a list
// marker or local link text. Markers are plain text so they survive plain paste.
rich_text_insert :: proc(doc: ^Rich_Text, value: string, marks: Rich_Marks, id: ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || doc == nil {return false}
	edit := &state.text_edit
	owner := get_element_id(id, ctx)
	if owner.id == 0 || edit.owner != owner || get_focus(ctx) != owner || edit.rich != doc || edit.composition.active {
		return false
	}
	start, end, _ := text_selection_bounds(edit.selection)
	edit.typing_at = start
	edit.typing_marks = marks
	config := edit.rich_config
	if !text_apply_edit(edit, edit.rich_buffer, start, end, value, .Replace, false, config,
	                    state.frame_time_ns, scratch_allocator(state.layout.building.scratch)) {return false}
	edit.tracked_len = len(edit.rich_buffer^)
	edit.tracked_hash = text_hash(string(edit.rich_buffer^[:]))
	edit.typing_at = -1
	request_frame(ctx)
	return true
}

rich_text_list_item :: proc(doc: ^Rich_Text, numbered: bool, id: ID, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || doc == nil || state.text_edit.rich != doc {return false}
	edit := &state.text_edit
	start, _, _ := text_selection_bounds(edit.selection)
	line, _ := text_line_span_at(string(edit.rich_buffer^[:]), start)
	prefix := numbered ? "1. " : "• "
	if start != line {prefix = numbered ? "\n1. " : "\n• "}
	return rich_text_insert(doc, prefix, {}, id, ctx)
}

// A read-only formatted body shares the editable renderer and wrapping.
rich_text_view :: proc(value: string, doc: ^Rich_Text, config: Text_Input_Config, id: ID, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	scratch := scratch_allocator(state.layout.building.scratch)
	buffer := make([dynamic]u8, len(value), scratch)
	copy(buffer[:], transmute([]u8)value)
	cfg := config
	cfg.read_only = true
	cfg.rich = doc
	_ = text_input_impl(&buffer, cfg, id, ctx, nil)
}

@(private)
rich_paint_line :: proc(
	line: Text_Edit_Line, spans: []Rich_Span, edit: ^Text_Edit_State,
	is_composing: bool, scroll: [2]f32, y_pad: f32, bold_font: Font, ink, link_ink: RGBA,
	scratch: mem.Allocator, ctx: ^Context,
) {
	start, end, delta := 0, 0, 0
	if is_composing {
		start = edit.composition.start
		end = start + len(edit.preedit_text)
		delta = end - edit.composition.end
	}
	for &glyph in line.run.glyphs {
		pos := line.byte_start + int(glyph.text_offset)
		if is_composing && start <= pos && pos < end {continue}
		if is_composing && pos >= end {pos -= delta}
		marks := rich_marks_at(spans, pos, pos + 1)
		if glyph.key.font != SYSTEM_EMOJI_FONT {
			if .Bold in marks && (bold_font == DEFAULT_FONT || glyph.key.font != bold_font) {glyph.key.style += {.Bold}}
			if .Italic in marks {glyph.key.style += {.Italic}}
		}
		if .Link in marks {glyph.ink = link_ink}
		if col, has_col := rich_color_at(spans, pos); has_col {glyph.ink = col}
	}
	rects := make([dynamic]Bounds, 0, 4, scratch)
	for span in spans {
		a, b := span.start, span.end
		if is_composing {
			if a >= edit.composition.end {a += delta}
			if b > start {b = max(end, b + delta)}
		}
		if a >= line.byte_end || b <= line.byte_start {continue}
		if bg, has_bg := span.background.?; has_bg && bg.a > 0 {
			clear(&rects)
			text_run_selection_rects(line.run, line.byte_start, line.byte_end, a, b, line.y, line.height, &rects, line.x)
			for r in rects {
				draw_rect({r.x - scroll.x - 2, y_pad + r.y - scroll.y, r.width + 4, r.height},
				          bg, corners(3), layer = .Background, ctx = ctx)
			}
		}
		if span.mark != .Underline && span.mark != .Strike && span.mark != .Link {continue}
		clear(&rects)
		text_run_selection_rects(line.run, line.byte_start, line.byte_end, a, b, line.y, line.height, &rects, line.x)
		for r in rects {
			y := span.mark == .Strike ? r.y + r.height * 0.53 : r.y + r.height - 2
			draw_rect({r.x - scroll.x, y_pad + y - scroll.y, r.width, 1},
			          span.mark == .Link ? link_ink : ink, layer = .Foreground, ctx = ctx)
		}
	}
}

// Public text measurement and editor control helpers for standalone widget kits.

measure_text_width :: proc(str: string, font: Font, font_size: u16, ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	if state == nil || len(str) == 0 {return 0}
	run, ok := shape_text(&state.fonts, font, scaled_text_size(font_size, ctx),
	                      get_pixel_density(ctx), 0, str, context.temp_allocator, positions = false)
	return ok ? run.width : 0
}

get_text_selection :: proc(ctx: ^Context = nil) -> Text_Selection {
	state := get_context_state(ctx)
	return state != nil ? state.text_edit.selection : {}
}

set_text_selection :: proc(field: Element_ID, anchor, cursor: int, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 || state.text_edit.owner != field {return}
	state.text_edit.selection = {anchor = anchor, cursor = cursor}
	request_frame(ctx)
}

set_text_cursor :: proc(field: Element_ID, cursor: int, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 || state.text_edit.owner != field {return}
	state.text_edit.selection.cursor = cursor
	request_frame(ctx)
}

clamp_text_selection :: proc(field: Element_ID, str: string, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 || state.text_edit.owner != field {return}
	state.text_edit.selection = text_clamp_selection(state.text_edit.selection, str)
}

get_text_edit_state :: proc(field: Element_ID, ctx: ^Context = nil) -> (is_owner, has_selection, can_undo, can_redo, rich_bold: bool) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 {return}
	edit := &state.text_edit
	if edit.owner == field {
		is_owner = true
		start, end, empty := text_selection_bounds(edit.selection)
		has_selection = !empty
		can_undo = edit.undo_cursor > 0
		can_redo = edit.undo_cursor + 1 < len(edit.undo_entries)
		if edit.rich != nil {
			marks := rich_marks_at(edit.rich.spans[:], start, end, empty)
			if empty && edit.typing_at == start {marks = edit.typing_marks}
			rich_bold = .Bold in marks
		}
	} else if history, ok := edit.suspended_undo[field]; ok {
		can_undo = history.undo_cursor > 0
		can_redo = history.undo_cursor + 1 < len(history.undo_entries)
	}
	return
}

push_text_command :: proc(field: Element_ID, kind: Text_Command_Kind, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || field.id == 0 {return}
	text_bridge_push_command(state, {kind = kind, target_owner = field})
}
