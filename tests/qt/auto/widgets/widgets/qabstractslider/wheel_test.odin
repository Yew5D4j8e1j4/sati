// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Data and expected outcomes adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qabstractslider/tst_qabstractslider.cpp.

package qabstractslider

import "core:testing"
import sati "sati:."

check_fine_grained_wheel :: proc(t: ^testing.T, inverted_controls: bool) {
	app := Slider_Fixture{
		value       = 0,
		minimum     = 0,
		maximum     = 10,
		single_step = 1,
		page_step   = 10,
		config      = {
			orientation       = .Vertical,
			inverted_controls = inverted_controls,
		},
	}
	if !open_slider(&app, t) {return}
	defer sati.deinit(&app.ui)

	// Qt: wheelScrollLines = 3, singleStep = 1, singleStepDelta = ±(WHEEL_DELTA / 3),
	// each wheel event sends singleStepDelta / 2 => ±(1/6) of a wheel notch.
	half_step: f32 = inverted_controls ? (-1.0 / 6.0) : (1.0 / 6.0)

	if !send_slider_wheel(&app, 0, half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(0))
	if !send_slider_wheel(&app, 0, half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(1))

	if !send_slider_wheel(&app, 0, -half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(1))
	if !send_slider_wheel(&app, 0, -half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(0))
	if !send_slider_wheel(&app, 0, -half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(0))
	if !send_slider_wheel(&app, 0, -half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(0))

	if !send_slider_wheel(&app, 0, half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(0))
	if !send_slider_wheel(&app, 0, half_step, {}, t) {return}
	testing.expect_value(t, app.value, i32(1))
}

// Qt data tag: fineGrainedWheelEvent / invertedControls=false
@(test)
fine_grained_wheel_normal :: proc(t: ^testing.T) {
	check_fine_grained_wheel(t, false)
}

// Qt data tag: fineGrainedWheelEvent / invertedControls=true
@(test)
fine_grained_wheel_inverted :: proc(t: ^testing.T) {
	check_fine_grained_wheel(t, true)
}

// Qt data tag: wheelEvent / With modifiers
@(test)
wheel_event_with_modifiers :: proc(t: ^testing.T) {
	app := Slider_Fixture{
		value       = 50,
		minimum     = 0,
		maximum     = 100,
		single_step = 1,
		page_step   = 40,
		config      = {
			orientation = .Horizontal,
		},
	}
	if !open_slider(&app, t) {return}
	defer sati.deinit(&app.ui)

	if !send_slider_wheel(&app, -1, 0, {.Ctrl}, t) {return}
	testing.expect_value(t, app.value, i32(90))

	app.value = 50
	app.changed = 0
	if !slider_frame(&app, t) {return}
	if !send_slider_wheel(&app, -1, 0, {.Shift}, t) {return}
	testing.expect_value(t, app.value, i32(90))
	testing.expect_value(t, app.changed, 1)
}
