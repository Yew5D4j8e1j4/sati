// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Data and expected outcomes adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qabstractslider/tst_qabstractslider.cpp.

package qabstractslider

import "core:testing"
import sati "sati:."

Key_Pressed_Case :: struct {
	initial:             i32,
	minimum:             i32,
	maximum:             i32,
	single_step:         i32,
	page_step:           i32,
	inverted_appearance: bool,
	inverted_controls:   bool,
	keys:                []sati.Key,
	expected:            i32,
}

check_key_pressed :: proc(t: ^testing.T, row: Key_Pressed_Case) {
	app := Slider_Fixture{
		value       = row.initial,
		minimum     = row.minimum,
		maximum     = row.maximum,
		single_step = row.single_step,
		page_step   = row.page_step,
		config      = {
			orientation         = .Horizontal,
			inverted_appearance = row.inverted_appearance,
			inverted_controls   = row.inverted_controls,
		},
	}
	if !open_slider(&app, t) {return}
	defer sati.deinit(&app.ui)
	for key in row.keys {
		if !press_slider_key(&app, key, t) {return}
	}
	testing.expect_value(t, app.value, row.expected)
}

// Qt data tag: Step down once 1, horizontal
@(test)
key_pressed_step_down_once_1_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 7})
}

// Qt data tag: Step down once 1, horizontal, appearance inverted
@(test)
key_pressed_step_down_once_1_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 7})
}

// Qt data tag: Step down once 1, horizontal, controls inverted
@(test)
key_pressed_step_down_once_1_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 13})
}

// Qt data tag: Step down once 1, horizontal, both inverted
@(test)
key_pressed_step_down_once_1_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 13})
}

// Qt data tag: Step down once 1, vertical
@(test)
key_pressed_step_down_once_1_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 7})
}

// Qt data tag: Step down once 1, vertical, appearance inverted
@(test)
key_pressed_step_down_once_1_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 7})
}

// Qt data tag: Step down once 1, vertical, controls inverted
@(test)
key_pressed_step_down_once_1_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 13})
}

// Qt data tag: Step down once 1, vertical, both inverted
@(test)
key_pressed_step_down_once_1_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 13})
}

// Qt data tag: Step up once 2, horizontal
@(test)
key_pressed_step_up_once_2_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 13})
}

// Qt data tag: Step up once 2, horizontal, appearance inverted
@(test)
key_pressed_step_up_once_2_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 13})
}

// Qt data tag: Step up once 2, horizontal, controls inverted
@(test)
key_pressed_step_up_once_2_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 7})
}

// Qt data tag: Step up once 2, horizontal, both inverted
@(test)
key_pressed_step_up_once_2_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 7})
}

// Qt data tag: Step up once 2, vertical
@(test)
key_pressed_step_up_once_2_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 13})
}

// Qt data tag: Step up once 2, vertical, appearance inverted
@(test)
key_pressed_step_up_once_2_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 13})
}

// Qt data tag: Step up once 2, vertical, controls inverted
@(test)
key_pressed_step_up_once_2_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 7})
}

// Qt data tag: Step up once 2, vertical, both inverted
@(test)
key_pressed_step_up_once_2_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 7})
}

// Qt data tag: Step left once 2, horizontal
@(test)
key_pressed_step_left_once_2_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 7})
}

// Qt data tag: Step left once 2, horizontal, appearance inverted
@(test)
key_pressed_step_left_once_2_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 7})
}

// Qt data tag: Step left once 2, horizontal, controls inverted
@(test)
key_pressed_step_left_once_2_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 13})
}

// Qt data tag: Step left once 2, horizontal, both inverted
@(test)
key_pressed_step_left_once_2_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 13})
}

// Qt data tag: Step left once 2, vertical
@(test)
key_pressed_step_left_once_2_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 7})
}

// Qt data tag: Step left once 2, vertical, appearance inverted
@(test)
key_pressed_step_left_once_2_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 7})
}

// Qt data tag: Step left once 2, vertical, controls inverted
@(test)
key_pressed_step_left_once_2_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 13})
}

// Qt data tag: Step left once 2, vertical, both inverted
@(test)
key_pressed_step_left_once_2_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 13})
}

// Qt data tag: Step right once 2, horizontal
@(test)
key_pressed_step_right_once_2_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 13})
}

// Qt data tag: Step right once 2, horizontal, appearance inverted
@(test)
key_pressed_step_right_once_2_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 13})
}

// Qt data tag: Step right once 2, horizontal, controls inverted
@(test)
key_pressed_step_right_once_2_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 7})
}

// Qt data tag: Step right once 2, horizontal, both inverted
@(test)
key_pressed_step_right_once_2_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 7})
}

// Qt data tag: Step right once 2, vertical
@(test)
key_pressed_step_right_once_2_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, false, keys[:], 13})
}

// Qt data tag: Step right once 2, vertical, appearance inverted
@(test)
key_pressed_step_right_once_2_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, false, keys[:], 13})
}

// Qt data tag: Step right once 2, vertical, controls inverted
@(test)
key_pressed_step_right_once_2_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, false, true, keys[:], 7})
}

// Qt data tag: Step right once 2, vertical, both inverted
@(test)
key_pressed_step_right_once_2_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right}
	check_key_pressed(t, {10, 0, 100, 3, 0, true, true, keys[:], 7})
}

// Qt data tag: Page down once, horizontal
@(test)
key_pressed_page_down_once_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 7})
}

// Qt data tag: Page down once, horizontal, appearance inverted
@(test)
key_pressed_page_down_once_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 7})
}

// Qt data tag: Page down once, horizontal, controls inverted
@(test)
key_pressed_page_down_once_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 13})
}

// Qt data tag: Page down once, horizontal, both inverted
@(test)
key_pressed_page_down_once_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 13})
}

// Qt data tag: Page down once, vertical
@(test)
key_pressed_page_down_once_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 7})
}

// Qt data tag: Page down once, vertical, appearance inverted
@(test)
key_pressed_page_down_once_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 7})
}

// Qt data tag: Page down once, vertical, controls inverted
@(test)
key_pressed_page_down_once_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 13})
}

// Qt data tag: Page down once, vertical, both inverted
@(test)
key_pressed_page_down_once_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 13})
}

// Qt data tag: Page up once, horizontal
@(test)
key_pressed_page_up_once_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 13})
}

// Qt data tag: Page up once, horizontal, appearance inverted
@(test)
key_pressed_page_up_once_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 13})
}

// Qt data tag: Page up once, horizontal, controls inverted
@(test)
key_pressed_page_up_once_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 7})
}

// Qt data tag: Page up once, horizontal, both inverted
@(test)
key_pressed_page_up_once_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 7})
}

// Qt data tag: Page up once, vertical
@(test)
key_pressed_page_up_once_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 13})
}

// Qt data tag: Page up once, vertical, appearance inverted
@(test)
key_pressed_page_up_once_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 13})
}

// Qt data tag: Page up once, vertical, controls inverted
@(test)
key_pressed_page_up_once_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 7})
}

// Qt data tag: Page up once, vertical, both inverted
@(test)
key_pressed_page_up_once_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 7})
}

// Qt data tag: Symmetric seq, horizontal
@(test)
key_pressed_symmetric_seq_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, false, false, keys[:], 50})
}

// Qt data tag: Symmetric seq, horizontal, appearance inverted
@(test)
key_pressed_symmetric_seq_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, true, false, keys[:], 50})
}

// Qt data tag: Symmetric seq, horizontal, controls inverted
@(test)
key_pressed_symmetric_seq_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, false, true, keys[:], 50})
}

// Qt data tag: Symmetric seq, horizontal, both inverted
@(test)
key_pressed_symmetric_seq_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, true, true, keys[:], 50})
}

// Qt data tag: Symmetric seq, vertical
@(test)
key_pressed_symmetric_seq_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, false, false, keys[:], 50})
}

// Qt data tag: Symmetric seq, vertical, appearance inverted
@(test)
key_pressed_symmetric_seq_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, true, false, keys[:], 50})
}

// Qt data tag: Symmetric seq, vertical, controls inverted
@(test)
key_pressed_symmetric_seq_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, false, true, keys[:], 50})
}

// Qt data tag: Symmetric seq, vertical, both inverted
@(test)
key_pressed_symmetric_seq_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left}
	check_key_pressed(t, {50, 0, 100, 3, 3, true, true, keys[:], 50})
}

// Qt data tag: Home, horizontal
@(test)
key_pressed_home_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 0})
}

// Qt data tag: Home, horizontal, appearance inverted
@(test)
key_pressed_home_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 0})
}

// Qt data tag: Home, horizontal, controls inverted
@(test)
key_pressed_home_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 0})
}

// Qt data tag: Home, horizontal, both inverted
@(test)
key_pressed_home_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 0})
}

// Qt data tag: Home, vertical
@(test)
key_pressed_home_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 0})
}

// Qt data tag: Home, vertical, appearance inverted
@(test)
key_pressed_home_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 0})
}

// Qt data tag: Home, vertical, controls inverted
@(test)
key_pressed_home_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 0})
}

// Qt data tag: Home, vertical, both inverted
@(test)
key_pressed_home_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 0})
}

// Qt data tag: End, horizontal
@(test)
key_pressed_end_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 100})
}

// Qt data tag: End, horizontal, appearance inverted
@(test)
key_pressed_end_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 100})
}

// Qt data tag: End, horizontal, controls inverted
@(test)
key_pressed_end_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 100})
}

// Qt data tag: End, horizontal, both inverted
@(test)
key_pressed_end_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 100})
}

// Qt data tag: End, vertical
@(test)
key_pressed_end_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, false, keys[:], 100})
}

// Qt data tag: End, vertical, appearance inverted
@(test)
key_pressed_end_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, false, keys[:], 100})
}

// Qt data tag: End, vertical, controls inverted
@(test)
key_pressed_end_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, false, true, keys[:], 100})
}

// Qt data tag: End, vertical, both inverted
@(test)
key_pressed_end_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End}
	check_key_pressed(t, {10, 0, 100, 0, 3, true, true, keys[:], 100})
}

// Qt data tag: Past end, horizontal
@(test)
key_pressed_past_end_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, false, keys[:], 100})
}

// Qt data tag: Past end, horizontal, appearance inverted
@(test)
key_pressed_past_end_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, false, keys[:], 100})
}

// Qt data tag: Past end, horizontal, controls inverted
@(test)
key_pressed_past_end_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, true, keys[:], 97})
}

// Qt data tag: Past end, horizontal, both inverted
@(test)
key_pressed_past_end_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, true, keys[:], 97})
}

// Qt data tag: Past end, vertical
@(test)
key_pressed_past_end_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, false, keys[:], 100})
}

// Qt data tag: Past end, vertical, appearance inverted
@(test)
key_pressed_past_end_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, false, keys[:], 100})
}

// Qt data tag: Past end, vertical, controls inverted
@(test)
key_pressed_past_end_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, true, keys[:], 97})
}

// Qt data tag: Past end, vertical, both inverted
@(test)
key_pressed_past_end_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, true, keys[:], 97})
}

// Qt data tag: Past home, horizontal
@(test)
key_pressed_past_home_horizontal :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, false, keys[:], 0})
}

// Qt data tag: Past home, horizontal, appearance inverted
@(test)
key_pressed_past_home_horizontal_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, false, keys[:], 0})
}

// Qt data tag: Past home, horizontal, controls inverted
@(test)
key_pressed_past_home_horizontal_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, true, keys[:], 3})
}

// Qt data tag: Past home, horizontal, both inverted
@(test)
key_pressed_past_home_horizontal_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, true, keys[:], 3})
}

// Qt data tag: Past home, vertical
@(test)
key_pressed_past_home_vertical :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, false, keys[:], 0})
}

// Qt data tag: Past home, vertical, appearance inverted
@(test)
key_pressed_past_home_vertical_appearance_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, false, keys[:], 0})
}

// Qt data tag: Past home, vertical, controls inverted
@(test)
key_pressed_past_home_vertical_controls_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, false, true, keys[:], 3})
}

// Qt data tag: Past home, vertical, both inverted
@(test)
key_pressed_past_home_vertical_both_inverted :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Down, .Up, .Left, .Right, .Page_Down, .Page_Up, .Up, .Up, .Page_Down, .Page_Down, .Left, .Left, .Home, .End, .End, .Up, .Home, .Down}
	check_key_pressed(t, {10, 0, 100, 3, 3, true, true, keys[:], 3})
}
