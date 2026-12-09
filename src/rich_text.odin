package sati

import "core:mem"
import "core:slice"
import "core:strings"
import "core:encoding/json"
import "core:unicode/utf8"

Rich_Mark :: enum u8 {Bold, Italic, Underline, Strike, Link}
Rich_Marks :: bit_set[Rich_Mark; u8]

// UTF-8 byte ranges into the caller's text. Ranges of different kinds may overlap.
Rich_Span :: struct {
	start, end: int,
	mark: Rich_Mark,
}

Rich_Text :: struct {
	spans: [dynamic]Rich_Span,
}

@(private)
RICH_MIME :: "application/x-sati-rich-text+json"

@(private)
Rich_Clipboard :: struct {text: string, spans: []Rich_Span}

@(private)
rich_copy :: proc(value: string, start, end: int, doc: ^Rich_Text, scratch: mem.Allocator, ctx: ^Context) {
	if doc != nil {
		spans := make([dynamic]Rich_Span, 0, len(doc.spans), scratch)
		for span in doc.spans {
			rich_append(&spans, max(span.start, start) - start, min(span.end, end) - start, span.mark)
		}
		if len(spans) > 0 {
			payload := Rich_Clipboard{text = value[start:end], spans = spans[:]}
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
rich_clipboard_spans :: proc(value: string, scratch: mem.Allocator, ctx: ^Context) -> []Rich_Span {
	data, ok := get_clipboard_data(RICH_MIME, scratch, ctx)
	if !ok || len(data) > 1024 * 1024 {return nil}
	item: Rich_Clipboard
	if json.unmarshal(data, &item, allocator = scratch) != nil || item.text != value {return nil}
	for span in item.spans {
		if span.start < 0 || span.end > len(value) || span.start >= span.end ||
		   span.mark > .Link || text_snap_utf8(value, span.start) != span.start ||
		   text_snap_utf8(value, span.end) != span.end {return nil}
	}
	return item.spans
}

rich_text_clear :: proc(doc: ^Rich_Text) {
	if doc != nil {clear(&doc.spans)}
}

rich_text_destroy :: proc(doc: ^Rich_Text) {
	if doc != nil {
		delete(doc.spans)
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
	if start < end {append(spans, Rich_Span{start, end, mark})}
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
		out := make([dynamic]Rich_Span, 0, len(doc.spans) + 1, scratch_allocator(&state.scratch))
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
	                    state.frame_time_ns, scratch_allocator(&state.scratch)) {return false}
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
	scratch := scratch_allocator(&state.scratch)
	buffer := make([dynamic]u8, len(value), scratch)
	copy(buffer[:], transmute([]u8)value)
	cfg := config
	cfg.read_only = true
	cfg.rich = doc
	_ = text_input(&buffer, cfg, id, ctx)
}

@(private)
rich_paint_line :: proc(
	line: Text_Edit_Line, spans: []Rich_Span, edit: ^Text_Edit_State,
	is_composing: bool, scroll: [2]f32, y_pad: f32, ink, link_ink: RGBA,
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
			if .Bold in marks {glyph.key.style += {.BOLD}}
			if .Italic in marks {glyph.key.style += {.ITALIC}}
		}
		if .Link in marks {glyph.ink = link_ink}
	}
	rects := make([dynamic]Bounds, 0, 4, scratch)
	for span in spans {
		if span.mark != .Underline && span.mark != .Strike && span.mark != .Link {continue}
		a, b := span.start, span.end
		if is_composing {
			if a >= edit.composition.end {a += delta}
			if b > start {b = max(end, b + delta)}
		}
		if a >= line.byte_end || b <= line.byte_start {continue}
		clear(&rects)
		text_run_selection_rects(line.run, line.byte_start, line.byte_end, a, b, line.y, line.height, &rects)
		for r in rects {
			y := span.mark == .Strike ? r.y + r.height * 0.53 : r.y + r.height - 2
			draw_rect({r.x - scroll.x, y_pad + y - scroll.y, r.width, 1},
			          span.mark == .Link ? link_ink : ink, layer = .Foreground, ctx = ctx)
		}
	}
}
