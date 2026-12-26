// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Data and expected outcomes adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp.

package qlineedit

import "core:testing"
import sati "sati:."

Word_Delete_Case :: struct {
	initial: string,
	start, end, cursor: int,
	key: sati.Key,
	expected: string,
	expected_cursor: int,
}

check_word_delete :: proc(t: ^testing.T, row: Word_Delete_Case) {
	edit: Line_Edit
	if !open_line_edit(&edit, row.initial, t) {return}
	defer close_line_edit(&edit)

	// Qt sets the cursor and selection directly; Sati exposes those as input outcomes.
	if !press_key(&edit, .Home, t) {return}
	start := row.cursor
	if row.start != row.end {
		start = row.start
	}
	for _ in 0..<start {
		if !press_key(&edit, .Right, t) {return}
	}
	for _ in row.start..<row.end {
		if !press_key(&edit, .Right, t, {.Shift}) {return}
	}

	expected_anchor, expected_caret := start, start
	if row.start != row.end {
		expected_caret = row.end
	}
	if !testing.expect_value(t, edit.result.selection, sati.Text_Selection{expected_anchor, expected_caret}) {
		return
	}
	if !press_key(&edit, row.key, t, {.Ctrl}) {return}

	testing.expect_value(t, string(edit.value[:]), row.expected)
	testing.expect_value(t, edit.result.selection, sati.Text_Selection{row.expected_cursor, row.expected_cursor})
}

// Qt data tag: Delete start, no selection
@(test)
delete_start_no_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 0, 9, .Backspace, "Some ", 5})
}

// Qt data tag: Delete end, no selection
@(test)
delete_end_no_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 0, 5, .Delete, "Some ", 5})
}

// Qt data tag: Delete start from middle, no selection
@(test)
delete_start_from_middle_no_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 0, 7, .Backspace, "Some xt", 5})
}

// Qt data tag: Delete end from middle, no selection
@(test)
delete_end_from_middle_no_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 0, 7, .Delete, "Some Te", 7})
}

// Qt data tag: Delete end from first, no selection
@(test)
delete_end_from_first_no_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 0, 0, .Delete, "Text", 0})
}

// Qt data tag: Delete start, full selection
@(test)
delete_start_full_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 9, 0, .Backspace, "", 0})
}

// Qt data tag: Delete end, full selection
@(test)
delete_end_full_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 0, 9, 0, .Delete, "", 0})
}

// Qt data tag: Delete start, full selection, single word
@(test)
delete_start_full_selection_single_word :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some", 0, 4, 0, .Backspace, "", 0})
}

// Qt data tag: Delete end, full selection, single word
@(test)
delete_end_full_selection_single_word :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some", 0, 4, 0, .Delete, "", 0})
}

// Qt data tag: Delete start, word selection
@(test)
delete_start_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 5, 9, 0, .Backspace, "Some ", 5})
}

// Qt data tag: Delete end, word selection
@(test)
delete_end_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 5, 9, 0, .Delete, "Some ", 5})
}

// Qt data tag: Delete start, partial word selection
@(test)
delete_start_partial_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 5, 7, 0, .Backspace, "Some xt", 5})
}

// Qt data tag: Delete end, partial word selection
@(test)
delete_end_partial_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 5, 7, 0, .Delete, "Some xt", 5})
}

// Qt data tag: Delete start, partial inner word selection
@(test)
delete_start_partial_inner_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 6, 8, 0, .Backspace, "Some Tt", 6})
}

// Qt data tag: Delete end, partial inner word selection
@(test)
delete_end_partial_inner_word_selection :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 6, 8, 0, .Delete, "Some Tt", 6})
}

// Qt data tag: Delete start, selection with space
@(test)
delete_start_selection_with_space :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 3, 9, 0, .Backspace, "Som", 3})
}

// Qt data tag: Delete end, selection with space
@(test)
delete_end_selection_with_space :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 3, 9, 0, .Delete, "Som", 3})
}

// Qt data tag: Delete start, partial word selection with space
@(test)
delete_start_partial_word_selection_with_space :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 3, 7, 0, .Backspace, "Somxt", 3})
}

// Qt data tag: Delete end, partial selection with space
@(test)
delete_end_partial_selection_with_space :: proc(t: ^testing.T) {
	check_word_delete(t, {"Some Text", 3, 7, 0, .Delete, "Somxt", 3})
}
