// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Scenarios adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp.

package qlineedit

import "core:testing"
import sati "sati:."

Key_Stroke :: struct {
	key: sati.Key,
	mods: sati.Modifiers,
}

Editor_Action :: union {
	string,
	sati.Key,
	Key_Stroke,
}

select_right :: Key_Stroke{.Right, {.Shift}}
select_left :: Key_Stroke{.Left, {.Shift}}
undo :: Key_Stroke{.Z, {.Ctrl}}

play_actions :: proc(edit: ^Line_Edit, actions: []Editor_Action, t: ^testing.T) -> bool {
	for action in actions {
		switch step in action {
		case string:
			if !type_ascii(edit, step, t) {return false}
		case sati.Key:
			if !press_key(edit, step, t) {return false}
		case Key_Stroke:
			if !press_key(edit, step.key, t, step.mods) {return false}
		}
	}
	return true
}

check_keyboard_undo :: proc(t: ^testing.T, actions: []Editor_Action, expected: []string) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	if !play_actions(&edit, actions, t) {return}
	for value, index in expected {
		testing.expectf(t, string(edit.value[:]) == value, "after %d undo(s): expected %q, got %q",
			index, value, string(edit.value[:]))
		if !press_key(&edit, undo.key, t, undo.mods) {return}
	}
	testing.expect_value(t, string(edit.value[:]), "")
}

// Qt undo_keypressevents tag: Inserts and moving cursor
@(test)
undo_inserts_and_moving_cursor :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {
		"AFRAID", .Home, "VERY", .Left, .Left, .Left, .Left, "BE", .End, "!",
	}, {"BEVERYAFRAID!", "BEVERYAFRAID", "VERYAFRAID", "AFRAID"})
}

// Qt undo_keypressevents tag: Inserts,moving,selection and delete
@(test)
undo_inserts_moving_selection_and_delete :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {
		"1234", .Home, .Right, .Right, select_right, select_right, .Delete,
	}, {"12", "1234"})
}

// Qt undo_keypressevents tag: Inserts,moving,selection, delete and undo
@(test)
undo_inserts_moving_selection_delete_and_undo :: proc(t: ^testing.T) {
	// The Qt Linux offscreen row uses Left after Right to compensate for selection collapse.
	check_keyboard_undo(t, {
		"AB12", .Home, select_right, select_right, .Delete, undo, .Right, .Left,
		select_right, select_right, .Delete,
	}, {"AB", "AB12"})
}

// Qt undo_keypressevents tag: Inserts,moving,selection and undo, removing selection
@(test)
undo_inserts_moving_selection_and_undo_removing_selection :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {
		"abcd", .Left, .Left, "1234", select_left, select_left, select_left, select_left,
		"5", undo, "6",
	}, {"ab6cd", "ab1234cd", "abcd"})
}

// Qt undo_keypressevents tag: Inserts,backspace
@(test)
undo_inserts_backspace :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {"ABC", .Backspace}, {"AB", "ABC"})
}

// Qt undo_keypressevents tag: Inserts,backspace,inserts
@(test)
undo_inserts_backspace_inserts :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {"ABC", .Backspace, "Z"}, {"ABZ", "AB", "ABC"})
}

// Qt undo_keypressevents tag: Inserts,moving,selection and overwriting
@(test)
undo_inserts_moving_selection_and_overwriting :: proc(t: ^testing.T) {
	check_keyboard_undo(t, {
		"123", .Home, Key_Stroke{.End, {.Shift}}, "ABC",
	}, {"ABC", "123"})
}

// Qt tst_QLineEdit::task248948_redoRemovedSelection
@(test)
redo_removed_selection :: proc(t: ^testing.T) {
	edit: Line_Edit
	if !open_line_edit(&edit, "a", t) {return}
	defer close_line_edit(&edit)

	if !play_actions(&edit, {
		Key_Stroke{.A, {.Ctrl}}, .Delete, undo, Key_Stroke{.Z, {.Ctrl, .Shift}}, "ab",
	}, t) {return}
	testing.expect_value(t, string(edit.value[:]), "ab")
}
