// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qabstractbutton/tst_qabstractbutton.cpp.

package qabstractbutton

import "core:testing"
import sati "sati:."
import "sati:platform"
import fixture "../../../../support/button"

hold_for_one_second :: proc(button: ^fixture.Button, t: ^testing.T) -> bool {
	// Qt observes a full second while the key is held. Build over the same
	// interval so a timer cannot escape the check by running between samples.
	for _ in 0..<100 {
		sati.advance_time(0.01, &button.ui)
		if !fixture.button_frame(button, t) {return false}
	}
	return true
}

// Qt setAutoRepeat tag: mode 2 (Space with autorepeat off).
@(test)
auto_repeat_mode_2 :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space, pressed = true}, t) {return}
	if !hold_for_one_second(&button, t) {return}
	testing.expect_value(t, button.releases, 0)
	testing.expect(t, button.held)
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.clicks, 0)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space}, t) {return}
	testing.expect_value(t, button.clicks, 1)
	testing.expect_value(t, button.releases, 1)
}

// Qt setAutoRepeat tag: mode 4 (Qt::Key_Enter is keypad Enter, not Return).
// The pinned Qt Linux offscreen theme has Space and Select as its button keys.
@(test)
auto_repeat_mode_4 :: proc(t: ^testing.T) {
	button := fixture.Button{disable_enter_activation = true}
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Keypad_Enter, pressed = true}, t) {return}
	if !hold_for_one_second(&button, t) {return}
	testing.expect(t, !button.held)
	testing.expect_value(t, button.presses, 0)
	testing.expect_value(t, button.releases, 0)
	testing.expect_value(t, button.clicks, 0)

	if !fixture.button_event(&button, platform.Event_Key{key = .Keypad_Enter}, t) {return}
	testing.expect_value(t, button.clicks, 0)
}

// Qt tst_QAbstractButton::pressed
@(test)
pressed :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space, pressed = true}, t) {return}
	testing.expect_value(t, button.presses, 1)
}

// Qt tst_QAbstractButton::released
@(test)
released :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space, pressed = true}, t) {return}
	if !fixture.button_event(&button, platform.Event_Key{key = .Space}, t) {return}
	testing.expect_value(t, button.releases, 1)
}

// Qt tst_QAbstractButton::mouseReleased (QTBUG-53244)
@(test)
mouse_released :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 20, t) {return}
	defer sati.deinit(&button.ui)

	bounds, ok := sati.previous_bounds("button", &button.ui)
	if !testing.expect(t, ok, "button hit geometry must be published") {return}
	x := bounds.x + 10
	y := bounds.y + 10

	if !fixture.button_event(&button, platform.Event_Pointer_Button{x = x, y = y, button = .Left, pressed = true, clicks = 1}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect(t, button.held)
	testing.expect_value(t, button.releases, 0)

	if !fixture.button_event(&button, platform.Event_Pointer_Button{x = x, y = y, button = .Right, pressed = true, clicks = 1}, t) {return}
	if !fixture.button_event(&button, platform.Event_Pointer_Button{x = x, y = y, button = .Right}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect(t, button.held)
	testing.expect_value(t, button.releases, 0)

	if !fixture.button_event(&button, platform.Event_Pointer_Move{x = bounds.x + 30, y = bounds.y + 30, left_down = true}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect(t, !button.held)
	testing.expect_value(t, button.releases, 1)
}
