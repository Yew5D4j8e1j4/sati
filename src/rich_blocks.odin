package sati

import "core:mem"
import "core:strings"

Rich_Block_Kind :: enum u8 {Paragraph, Heading, Bullet}

// A block describes one newline-delimited paragraph, including empty paragraphs.
Rich_Block :: struct {
	kind: Rich_Block_Kind,
	margin_top, margin_bottom: f32,
}

Rich_Text_Layout :: struct {
	bold_font: Font,
	heading_size, heading_line_height, body_line_height: u16,
	bullet_indent, bullet_gap, bullet_radius: f32,
}

// Assign one record for each paragraph, in order. An empty slice opts out of
// block formatting. Replace the records when replacing the buffer externally.
rich_text_assign_blocks :: proc(doc: ^Rich_Text, blocks: []Rich_Block) -> bool {
	if doc == nil {return len(blocks) == 0}
	if resize(&doc.blocks, len(blocks)) != nil {return false}
	copy(doc.blocks[:], blocks)
	return true
}

@(private)
Rich_Block_Edit :: struct {first, removed: int}

@(private)
rich_block_edit :: proc(text: string, start, end: int) -> Rich_Block_Edit {
	return {strings.count(text[:start], "\n"), strings.count(text[start:end], "\n")}
}

@(private)
rich_blocks_replace :: proc(blocks: ^[dynamic]Rich_Block, change: Rich_Block_Edit, inserted: string) {
	if change.first >= len(blocks^) {return}
	added := strings.count(inserted, "\n")
	if added == 0 && change.removed == 0 {return}
	removed := min(change.removed, len(blocks^) - change.first - 1)
	first := change.first + 1
	last := first + removed
	old_count := len(blocks^)
	new_count := old_count + added - removed
	if new_count > old_count && resize(blocks, new_count) != nil {return}
	copy(blocks^[first+added:new_count], blocks^[last:old_count])
	if new_count < old_count {resize(blocks, new_count)}

	block := blocks^[change.first]
	if block.kind == .Heading {block.kind = .Paragraph}
	if block.kind == .Bullet && added > 0 {
		blocks^[change.first].margin_bottom = 0
	}
	for i in first..<first+added {
		blocks^[i] = block
		if block.kind == .Bullet && i+1 < first+added {blocks^[i].margin_bottom = 0}
	}
}

@(private)
rich_blocks_for_display :: proc(doc: ^Rich_Text, real, display: string, edit: ^Text_Edit_State,
                                alloc: mem.Allocator) -> []Rich_Block {
	if doc == nil || len(doc.blocks) == 0 || !edit.composition.active || len(edit.preedit_text) == 0 {
		return doc != nil ? doc.blocks[:] : nil
	}
	start := text_snap_utf8(real, clamp(edit.composition.start, 0, len(real)))
	end := text_snap_utf8(real, clamp(edit.composition.end, start, len(real)))
	change := rich_block_edit(real, start, end)
	amount := len(display) - (len(real) - (end - start))
	if amount < 0 || start + amount > len(display) {return doc.blocks[:]}
	inserted := display[start:start+amount]
	blocks := make([dynamic]Rich_Block, 0, len(doc.blocks) + strings.count(inserted, "\n"), alloc)
	append(&blocks, ..doc.blocks[:])
	rich_blocks_replace(&blocks, change, inserted)
	return blocks[:]
}

@(private)
rich_list_unwrap :: proc(edit: ^Text_Edit_State, text: string, empty_only: bool) -> bool {
	start, end, empty := text_selection_bounds(edit.selection)
	if !empty || edit.rich == nil || len(edit.rich.blocks) == 0 {return false}
	if start > 0 && text[start-1] != '\n' {return false}
	if empty_only && end < len(text) && text[end] != '\n' {return false}
	block := strings.count(text[:start], "\n")
	if block >= len(edit.rich.blocks) {return false}
	old := edit.rich.blocks[block]
	if empty_only ? old == {} : old.kind != .Bullet {return false}
	text_undo_ensure_baseline(edit, text, edit.selection)
	if empty_only {
		edit.rich.blocks[block] = {}
	} else {
		edit.rich.blocks[block].kind = .Paragraph
	}
	text_undo_push_snapshot(edit, text, edit.selection)
	edit.last_edit_kind = .None
	edit.typing_at = -1
	edit.has_preferred_x = false
	return true
}
@(private)
rich_shape_line :: proc(state: ^State, value: string, start: int, base: Text_Run,
                        font, bold_font: Font, size: u16, spacing: f32, spans: []Rich_Span,
                        buffer: ^Text_Run_Buffer, alloc: mem.Allocator) -> Text_Run {
	if bold_font == DEFAULT_FONT || len(base.clusters) == 0 {return base}
	has_bold := false
	for cluster in base.clusters {
		// Keep the original bidi shaping when splitting at a font boundary
		// would lose the line's visual order.
		if cluster.rtl {return base}
		has_bold = has_bold || .Bold in rich_marks_at(spans, start+cluster.first, start+cluster.last)
	}
	if !has_bold {return base}

	glyphs := make([dynamic]Text_Glyph, 0, len(base.glyphs), alloc)
	clusters := make([dynamic]Text_Cluster, 0, len(base.clusters), alloc)
	order := make([dynamic]int, 0, len(base.visual_order), alloc)
	width, ascent, descent: f32
	first := 0
	for first < len(base.clusters) {
		left := base.clusters[first]
		bold := .Bold in rich_marks_at(spans, start+left.first, start+left.last)
		last := first + 1
		for last < len(base.clusters) {
			next := base.clusters[last]
			if (.Bold in rich_marks_at(spans, start+next.first, start+next.last)) != bold {break}
			last += 1
		}
		i, j := left.first, base.clusters[last-1].last
		part := text_edit_shape_line(state, value[i:j], bold ? bold_font : font, size, spacing, buffer, alloc)
		if part.ascent > ascent {
			for &glyph in glyphs {glyph.bounds.y += part.ascent - ascent}
			ascent = part.ascent
		}
		descent = max(descent, part.height - part.ascent)
		for glyph in part.glyphs {
			g := glyph
			g.text_offset += i32(i)
			g.bounds.x += width
			g.bounds.y += ascent - part.ascent
			append(&glyphs, g)
		}
		for ci in part.visual_order {append(&order, len(clusters)+ci)}
		for cluster in part.clusters {
			c := cluster
			c.first += i
			c.last += i
			c.left += width
			c.right += width
			c.visual_index += len(order) - len(part.visual_order)
			append(&clusters, c)
		}
		width += part.width
		first = last
	}
	return {glyphs = glyphs[:], clusters = clusters[:], visual_order = order[:],
	        width = width, height = ascent + descent, ascent = ascent}
}
