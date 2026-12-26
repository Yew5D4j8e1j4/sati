// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qpushbutton/tst_qpushbutton.cpp.

package qpushbutton

import "core:testing"
import sati "sati:."
import "sati:platform"
import fixture "../../../../support/button"

// Qt tst_QPushButton::pressed, on the Linux offscreen theme (Space and Select).
@(test)
pressed :: proc(t: ^testing.T) {
	button := fixture.Button{disable_enter_activation = true}
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space, pressed = true}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 0)
	if !fixture.button_event(&button, platform.Event_Key{key = .Space}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 1)

	enter := platform.Event_Key{key = .Keypad_Enter, pressed = true}
	if !fixture.button_event(&button, enter, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 1)

	// Qt enables autoDefault before sending the next press. Sati expresses
	// the corresponding Enter activation policy in its per-frame declaration.
	button.disable_enter_activation = false
	if !fixture.button_frame(&button, t) {return}
	if !fixture.button_event(&button, enter, t) {return}
	testing.expect_value(t, button.presses, 2)
	testing.expect_value(t, button.releases, 2)
}

// Qt tst_QPushButton::clicked
@(test)
clicked :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	bounds, ok := sati.previous_bounds("button", &button.ui)
	if !testing.expect(t, ok, "button hit geometry must be published") {return}
	down := platform.Event_Pointer_Button{x = bounds.x + bounds.width / 2, y = bounds.y + bounds.height / 2, button = .Left, pressed = true, clicks = 1}
	up := down
	up.pressed = false

	if !fixture.button_event(&button, down, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 0)
	if !fixture.button_event(&button, up, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 1)

	button.presses = 0
	button.releases = 0
	for _ in 0..<10 {
		if !fixture.button_event(&button, down, t) {return}
		if !fixture.button_event(&button, up, t) {return}
	}
	testing.expect_value(t, button.presses, 10)
	testing.expect_value(t, button.releases, 10)
}

// Qt tst_QPushButton::touchTap
@(test)
touch_tap :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	bounds, ok := sati.previous_bounds("button", &button.ui)
	if !testing.expect(t, ok, "button hit geometry must be published") {return}
	down := platform.Event_Touch{id = 1, x = bounds.x + 10, y = bounds.y + 10, phase = .Down}
	up := down
	up.phase = .Up

	if !fixture.button_event(&button, down, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 0)
	if !fixture.button_event(&button, up, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 1)
	testing.expect_value(t, button.clicks, 1)

	button.presses = 0
	button.releases = 0
	button.clicks = 0
	for _ in 0..<10 {
		if !fixture.button_event(&button, down, t) {return}
		if !fixture.button_event(&button, up, t) {return}
	}
	testing.expect_value(t, button.presses, 10)
	testing.expect_value(t, button.releases, 10)
	testing.expect_value(t, button.clicks, 10)
}

Two_Buttons :: struct {
	ui: sati.Context,
	first_disabled: bool,
	first: sati.Response,
}

two_button_frame :: proc(app: ^Two_Buttons, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui)) {return false}
	config := sati.DEFAULT_BUTTON
	config.width = sati.fixed(80)
	config.disabled = app.first_disabled
	first := sati.open_button(config, "first", &app.ui)
	app.first = first.response
	sati.close_button(first, &app.ui)
	config.disabled = false
	sati.button("B", config, "second", &app.ui)
	return testing.expect(t, sati.end_frame(&app.ui))
}

// Qt tst_QPushButton::emitReleasedAfterChange
@(test)
emit_released_after_change :: proc(t: ^testing.T) {
	app: Two_Buttons
	if !testing.expect_value(t, sati.init_headless(ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !two_button_frame(&app, t) {return}

	first := sati.get_element_id("first", &app.ui)
	second := sati.get_element_id("second", &app.ui)
	bounds, ok := sati.previous_bounds("first", &app.ui)
	if !testing.expect(t, ok && first.id != 0 && second.id != 0, "both buttons must exist") {return}
	down := platform.Event_Pointer_Button{x = bounds.x + 10, y = bounds.y + 10, button = .Left, pressed = true, clicks = 1}

	sati.set_focus(first, ctx = &app.ui)
	sati.push_event({payload = down}, &app.ui)
	if !two_button_frame(&app, t) {return}
	testing.expect(t, app.first.held, "first button starts held")

	sati.push_event({payload = platform.Event_Key{key = .Tab, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Tab}}, &app.ui)
	if !two_button_frame(&app, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), second)
	testing.expect(t, !app.first.held, "moving focus away clears held")
	testing.expect(t, app.first.released, "moving focus away emits release")

	if !two_button_frame(&app, t) {return}
	testing.expect(t, !app.first.released, "no second release without input")

	sati.set_focus(first, ctx = &app.ui)
	sati.push_event({payload = down}, &app.ui)
	if !two_button_frame(&app, t) {return}
	testing.expect(t, app.first.held, "first button is held again")

	app.first_disabled = true
	if !two_button_frame(&app, t) {return}
	testing.expect(t, !app.first.held, "disabling clears held")
	testing.expect(t, app.first.released, "disabling a held button emits release")
}

// Qt tst_QPushButton::mousePressAndMove (QTBUG-97937)
@(test)
mouse_press_and_move :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 20, t) {return}
	defer sati.deinit(&button.ui)
	bounds, ok := sati.previous_bounds("button", &button.ui)
	if !testing.expect(t, ok, "button hit geometry must be published") {return}

	if !fixture.button_event(&button, platform.Event_Pointer_Button{
		x = bounds.x + 10, y = bounds.y + 10, button = .Left, pressed = true, clicks = 1,
	}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 0)

	if !fixture.button_event(&button, platform.Event_Pointer_Move{
		x = bounds.x + 100, y = bounds.y + 100, left_down = true,
	}, t) {return}
	testing.expect_value(t, button.presses, 1)
	testing.expect_value(t, button.releases, 1)

	if !fixture.button_event(&button, platform.Event_Pointer_Move{
		x = bounds.x + 10, y = bounds.y + 10, left_down = true,
	}, t) {return}
	testing.expect_value(t, button.presses, 2)
	testing.expect_value(t, button.releases, 1)
}
