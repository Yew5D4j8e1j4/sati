// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Scenario adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp.

package qlineedit

import "core:testing"
import sati "sati:."

// Qt tst_QLineEdit::cursorPosition.
@(test)
cursor_position :: proc(t: ^testing.T) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)
	testing.expect_value(t, edit.result.selection.cursor, 0)

	if !type_ascii(&edit, "The", t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 3)
	if !type_ascii(&edit, " quick", t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 9)
	if !type_ascii(&edit, " brown fox jumps over the lazy dog", t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 43)

	Move :: struct {
		key: sati.Key,
		count: int,
		mods: sati.Modifiers,
		expected: int,
	}
	moves := [?]Move{
		{.End,   1, {},      43},
		{.Left,  1, {},      42},
		{.Left,  1, {},      41},
		{.Home,  1, {},       0},
		{.Right, 1, {},       1},
		{.Right, 9, {},      10},
		{.Right, 1, {.Ctrl}, 16},
		{.Right, 1, {.Ctrl}, 20},
		{.Left,  1, {.Ctrl}, 16},
		{.Left,  3, {.Ctrl},  0},
		{.Left,  1, {.Ctrl},  0},
		{.Right, 5, {},       5},
		{.End,   1, {},      43},
		{.Left,  1, {},      42},
		{.Left,  1, {},      41},
		{.Home,  1, {},       0},
	}
	for move, index in moves {
		for _ in 0..<move.count {
			if !press_key(&edit, move.key, t, move.mods) {return}
		}
		testing.expectf(t, edit.result.selection.cursor == move.expected,
			"move %d (%v %v): expected caret %d, got %d",
			index + 1, move.mods, move.key, move.expected, edit.result.selection.cursor)
	}

	// Same limit for the ASCII used by this Qt row: nine characters = nine bytes.
	clear(&edit.value)
	edit.config.revision += 1
	edit.config.max_bytes = 9
	if !line_edit_frame(&edit, t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 0)
	if !type_ascii(&edit, "123ABC123", t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 9)
	if !press_key(&edit, .Home, t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 0)
	if !press_key(&edit, .End, t) {return}
	testing.expect_value(t, edit.result.selection.cursor, 9)
}
