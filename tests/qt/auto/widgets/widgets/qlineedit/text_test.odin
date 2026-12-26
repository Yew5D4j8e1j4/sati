// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp.

package qlineedit

import "core:testing"
import sati "sati:."

// Qt tst_QLineEdit::upperAndLowercase
@(test)
upper_and_lowercase :: proc(t: ^testing.T) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	value :: `aAzZ` + "`" + `1234567890-=~!@#$%^&*()_+[]{}\|;:'",.<>/?`
	if !type_ascii(&edit, value, t) {return}
	if !line_edit_frame(&edit, t) {return}
	testing.expect_value(t, string(edit.value[:]), value)
}

// Qt sets the text on the existing widget. With Sati the application updates
// the bound buffer and revision, then declares the same field on the next frame.
check_supplied_text :: proc(t: ^testing.T, value: string) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	append(&edit.value, ..transmute([]u8)value)
	edit.config.revision += 1
	if !line_edit_frame(&edit, t) {return}
	testing.expect_value(t, string(edit.value[:]), value)

	// Check that the widget sees the supplied value, not just that the app wrote it.
	if !press_key(&edit, .A, t, {.Ctrl}) {return}
	testing.expect_value(t, edit.result.selection, sati.Text_Selection{0, len(value)})
}

// Qt text tag: Plain text0
@(test)
text_plain_text0 :: proc(t: ^testing.T) {
	check_supplied_text(t, "Hello World")
}

// Qt text tag: Plain text1
@(test)
text_plain_text1 :: proc(t: ^testing.T) {
	check_supplied_text(t, "")
}

// Qt text tag: Plain text2
@(test)
text_plain_text2 :: proc(t: ^testing.T) {
	check_supplied_text(t, "A")
}

// Qt text tag: Plain text3
@(test)
text_plain_text3 :: proc(t: ^testing.T) {
	check_supplied_text(t, "ryyryryryryryryryryryryryryryryryryryryryryryryryryryrryryryryryryryryryryryryryryryryryryryryryryryryryryryryryryryryryrryryryryryryryryryryryryry")
}

// Qt text tag: Plain text4
@(test)
text_plain_text4 :: proc(t: ^testing.T) {
	check_supplied_text(t, "abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ01234567890`~!@#$%^&*()_-+={[}]|\\:;'?/>.<,\"")
}

// Qt text tag: Newlines
@(test)
text_newlines :: proc(t: ^testing.T) {
	check_supplied_text(t, "A\nB\nC\n")
}

// Qt text tag: Text with nbsp
@(test)
text_text_with_nbsp :: proc(t: ^testing.T) {
	check_supplied_text(t, "Hello\u00A0World")
}
