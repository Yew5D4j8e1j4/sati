// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp.

package qlineedit

import "core:testing"

check_max_length :: proc(
	t: ^testing.T,
	limit: int,
	enter_before_limit: bool,
	set_value: bool,
	expected: string,
) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	// Qt measures maxLength in UTF-16 units. The source rows are ASCII,
	// so the same value is also the limit in Sati's UTF-8 bytes.
	input_text :: "this is a test."
	if !enter_before_limit {
		edit.config.max_bytes = limit
		if !line_edit_frame(&edit, t) {return}
	}

	if set_value {
		append(&edit.value, input_text)
		edit.config.revision += 1
		if !line_edit_frame(&edit, t) {return}
	} else if !type_ascii(&edit, input_text, t) {
		return
	}

	if enter_before_limit {
		testing.expect_value(t, string(edit.value[:]), input_text)
		edit.config.max_bytes = limit
		if !line_edit_frame(&edit, t) {return}
		// In the frame contract, changed is how a caller observes an edit.
		// Check both the update frame and its settled successor for an extra change.
		num_changes := int(edit.result.changed)
		if !line_edit_frame(&edit, t) {return}
		num_changes += int(edit.result.changed)
		testing.expect_value(t, num_changes, int(input_text != expected))
	}
	testing.expect_value(t, string(edit.value[:]), expected)
}

// Qt maxLength tag: keyclick before0
@(test)
max_length_keyclick_before0 :: proc(t: ^testing.T) {
	check_max_length(t, 20, true, false, "this is a test.")
}

// Qt maxLength tag: keyclick before1
@(test)
max_length_keyclick_before1 :: proc(t: ^testing.T) {
	check_max_length(t, 10, true, false, "this is a ")
}

// Qt maxLength tag: keyclick after0
@(test)
max_length_keyclick_after0 :: proc(t: ^testing.T) {
	check_max_length(t, 20, false, false, "this is a test.")
}

// Qt maxLength tag: keyclick after1
@(test)
max_length_keyclick_after1 :: proc(t: ^testing.T) {
	check_max_length(t, 10, false, false, "this is a ")
}

// Qt maxLength tag: settext before0
@(test)
max_length_settext_before0 :: proc(t: ^testing.T) {
	check_max_length(t, 20, true, true, "this is a test.")
}

// Qt maxLength tag: settext before1
@(test)
max_length_settext_before1 :: proc(t: ^testing.T) {
	check_max_length(t, 10, true, true, "this is a ")
}

// Qt maxLength tag: settext after0
@(test)
max_length_settext_after0 :: proc(t: ^testing.T) {
	check_max_length(t, 20, false, true, "this is a test.")
}

// Qt maxLength tag: settext after1
@(test)
max_length_settext_after1 :: proc(t: ^testing.T) {
	check_max_length(t, 10, false, true, "this is a ")
}

// Qt tst_QLineEdit::isReadOnly
@(test)
is_read_only :: proc(t: ^testing.T) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	testing.expect(t, !edit.config.read_only)
	if !type_ascii(&edit, "the quick brown fox", t) {return}
	testing.expect_value(t, string(edit.value[:]), "the quick brown fox")

	if !press_key(&edit, .Home, t) {return}
	for _ in 0..<10 {
		if !press_key(&edit, .Right, t) {return}
	}
	if !type_ascii(&edit, "dark ", t) {return}
	expected :: "the quick dark brown fox"
	testing.expect_value(t, string(edit.value[:]), expected)

	edit.config.read_only = true
	if !line_edit_frame(&edit, t) {return}
	testing.expect(t, edit.config.read_only)
	if !press_key(&edit, .Home, t) {return}
	for _ in 0..<10 {
		if !press_key(&edit, .Right, t) {return}
	}
	if !press_key(&edit, .Delete, t) {return}
	testing.expect_value(t, string(edit.value[:]), expected)

	for _ in 0..<10 {
		if !press_key(&edit, .Right, t) {return}
	}
	if !type_ascii(&edit, "this should not have any effect!! ", t) {return}
	testing.expect_value(t, string(edit.value[:]), expected)
}
