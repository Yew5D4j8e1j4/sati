// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qcheckbox/tst_qcheckbox.cpp.

package qcheckbox

import "core:testing"
import sati "sati:."
import "sati:platform"

Checkbox :: struct {
	ui: sati.Context,
	checked: bool,
	state: sati.Check_State,
	tri_state: bool,
	presses, releases: int,
}

checkbox_frame :: proc(box: ^Checkbox, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&box.ui), "begin checkbox frame") {return false}
	if box.tri_state {
		sati.tri_state_checkbox("", &box.state, id = "checkbox", ctx = &box.ui)
	} else {
		sati.checkbox("", &box.checked, id = "checkbox", ctx = &box.ui)
	}
	response := sati.get_response("checkbox", &box.ui)
	box.presses += int(response.pressed)
	box.releases += int(response.released)
	return testing.expect(t, sati.end_frame(&box.ui), "publish checkbox frame")
}

open_checkbox :: proc(box: ^Checkbox, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(ctx = &box.ui), sati.Error.None) {return false}
	if checkbox_frame(box, t) {
		id := sati.get_element_id("checkbox", &box.ui)
		sati.set_focus(id, ctx = &box.ui)
		if testing.expect(t, id.id != 0 && sati.get_focus(&box.ui) == id, "checkbox must own keyboard focus") {
			return true
		}
	}
	sati.deinit(&box.ui)
	return false
}

space :: proc(box: ^Checkbox, pressed: bool, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Key{key = .Space, pressed = pressed}}, &box.ui)
	return checkbox_frame(box, t)
}

// Qt tst_QCheckBox::setChecked. The value is supplied by the application;
// the keyboard toggles exercise the same checkbox instance across frames.
@(test)
set_checked :: proc(t: ^testing.T) {
	box: Checkbox
	if !open_checkbox(&box, t) {return}
	defer sati.deinit(&box.ui)

	box.checked = true
	if !checkbox_frame(&box, t) {return}
	testing.expect(t, box.checked, "declaring a checked box preserves its state")

	box.checked = false
	if !checkbox_frame(&box, t) {return}
	testing.expect(t, !box.checked, "declaring an unchecked box preserves its state")

	box.checked = false
	if !checkbox_frame(&box, t) {return}
	if !space(&box, true, t) || !space(&box, false, t) {return}
	testing.expect(t, box.checked, "first Space checks")
	if !space(&box, true, t) || !space(&box, false, t) {return}
	testing.expect(t, !box.checked, "second Space unchecks")
}

// Qt tst_QCheckBox::pressed
@(test)
pressed :: proc(t: ^testing.T) {
	box: Checkbox
	if !open_checkbox(&box, t) {return}
	defer sati.deinit(&box.ui)
	testing.expect(t, !box.checked)

	if !space(&box, true, t) {return}
	testing.expect_value(t, box.presses, 1)
	testing.expect_value(t, box.releases, 0)
	testing.expect(t, !box.checked, "key-down does not toggle")

	if !space(&box, false, t) {return}
	testing.expect_value(t, box.presses, 1)
	testing.expect_value(t, box.releases, 1)
	testing.expect(t, box.checked, "key-up toggles")
}

// Additional comparison measured against installed Qt 6.12.1 offscreen.
// Not a port of tst_QCheckBox::setTriState, which only sets state via its API.
@(test)
qt_tri_state_space_cycle :: proc(t: ^testing.T) {
	box := Checkbox{tri_state = true}
	if !open_checkbox(&box, t) {return}
	defer sati.deinit(&box.ui)
	testing.expect_value(t, box.state, sati.Check_State.Unchecked)

	expected := [?]sati.Check_State{.Indeterminate, .Checked, .Unchecked}
	for state, index in expected {
		if !space(&box, true, t) || !space(&box, false, t) {return}
		testing.expectf(t, box.state == state, "Space activation %d: Qt state %v, Sati state %v", index + 1, state, box.state)
	}
}
