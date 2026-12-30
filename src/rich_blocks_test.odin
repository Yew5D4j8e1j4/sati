#+build !js
package sati

import "core:testing"

@(test)
rich_blocks_split_unlist_undo :: proc(t: ^testing.T) {
	doc: Rich_Text
	defer rich_text_destroy(&doc)
	testing.expect(t, rich_text_assign_blocks(&doc, {{.Heading, 16, 12}, {.Bullet, 12, 0}}))
	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, "Heading\nExample")
	edit: Text_Edit_State
	text_edit_state_init(&edit, context.allocator)
	defer text_edit_state_destroy(&edit)
	edit.rich = &doc
	edit.selection = {len(buf), len(buf)}
	cfg := Text_Input_Config{multiline = true}
	testing.expect(t, text_apply_edit(&edit, &buf, len(buf), len(buf), "\n", .Insert, false, cfg, 0, context.temp_allocator))
	if !testing.expect_value(t, len(doc.blocks), 3) {return}
	testing.expect_value(t, doc.blocks[2].kind, Rich_Block_Kind.Bullet)
	testing.expect_value(t, doc.blocks[2].margin_top, f32(12))
	testing.expect(t, rich_list_unwrap(&edit, string(buf[:]), true))
	testing.expect_value(t, doc.blocks[2].kind, Rich_Block_Kind.Paragraph)
	testing.expect(t, text_undo_apply(&edit, &buf, 0))
	testing.expect_value(t, doc.blocks[2].kind, Rich_Block_Kind.Bullet)
	testing.expect(t, text_undo_apply(&edit, &buf, 0))
	testing.expect_value(t, len(doc.blocks), 2)
	testing.expect_value(t, string(buf[:]), "Heading\nExample")
	testing.expect(t, text_redo_apply(&edit, &buf, 0))
	if !testing.expect_value(t, len(doc.blocks), 3) {return}
	testing.expect_value(t, doc.blocks[2].kind, Rich_Block_Kind.Bullet)
	testing.expect(t, text_redo_apply(&edit, &buf, 0))
	testing.expect_value(t, doc.blocks[2].kind, Rich_Block_Kind.Paragraph)
}

@(test)
rich_block_wrap_hit_testing :: proc(t: ^testing.T) {
	state := State{headless = true}
	buffer: Text_Run_Buffer
	value := "Head\nA long bullet with two lines"
	blocks := [?]Rich_Block{{.Heading, 16, 12}, {.Bullet, 12, 0}}
	style := Rich_Text_Layout{heading_size = 20, heading_line_height = 28,
	                          body_line_height = 18, bullet_indent = 40}
	lines, _, _ := text_edit_build_lines(&state, value, DEFAULT_FONT, 13, 0, 0, &buffer,
	                                      context.temp_allocator, 130, blocks[:], style)
	if !testing.expect(t, len(lines) > 2) {return}
	testing.expect_value(t, lines[1].y, f32(40))
	testing.expect(t, lines[1].bullet && !lines[2].bullet)
	testing.expect_value(t, lines[2].x, f32(40))
	hit := text_hit_test(lines[:], value, value, false, {}, {}, {40, lines[2].y + 1})
	testing.expect_value(t, hit, lines[2].byte_start)
	_, x, _, _ := text_caret_coords(lines[:], hit)
	testing.expect_value(t, x, f32(40))
}
