// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qspinbox/tst_qspinbox.cpp.

package qspinbox

import "core:testing"
import sati "sati:."
import "sati:platform"

Spin_Fixture :: struct {
	ui:             sati.Context,
	style:          sati.KDE_Style,
	value:          i32,
	minimum:        i32,
	maximum:        i32,
	single_step:    i32,
	wrapping:       bool,
	read_only:      bool,
	config:         sati.KDE_Spin_Config,
	with_dummy:     bool,
	dummy_buf:      [dynamic]u8,
	recorded:       [dynamic]i32,
}

spin_frame :: proc(app: ^Spin_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin spinbox frame") {return false}
	if sati.box({width = sati.fixed(240), height = sati.fixed(100), layout_direction = .TopToBottom}, "root", &app.ui) {
		changed := sati.kde_spin_box(
			&app.value,
			app.minimum,
			app.maximum,
			app.style,
			id = "spin",
			ctx = &app.ui,
			single_step = app.single_step,
			wrapping = app.wrapping,
			read_only = app.read_only,
			config = app.config,
		)
		if changed {
			append(&app.recorded, app.value)
		}
		if app.with_dummy {
			sati.text_input(&app.dummy_buf, id = "dummy", ctx = &app.ui)
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish spinbox frame")
}

open_spin :: proc(app: ^Spin_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(260, 120, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	if app.single_step == 0 {app.single_step = 1}
	if !spin_frame(app, t) {
		sati.deinit(&app.ui)
		return false
	}
	// Focus the spin box through normal Tab navigation.
	sati.push_event({payload = platform.Event_Key{key = .Tab, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Tab, pressed = false}}, &app.ui)
	if !spin_frame(app, t) {
		sati.deinit(&app.ui)
		return false
	}
	clear(&app.recorded)
	return true
}

close_spin :: proc(app: ^Spin_Fixture) {
	delete(app.dummy_buf)
	delete(app.recorded)
	sati.deinit(&app.ui)
}

spin_key :: proc(app: ^Spin_Fixture, key: sati.Key, t: ^testing.T, mods: sati.Modifiers = {}) -> bool {
	sati.push_event({payload = platform.Event_Key{key = key, mods = mods, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = key, mods = mods, pressed = false}}, &app.ui)
	return spin_frame(app, t)
}

spin_text :: proc(app: ^Spin_Fixture, s: string, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Text_Commit{text = s}}, &app.ui)
	return spin_frame(app, t)
}

Step_Action :: union {
	sati.Key,
	string,
}

check_wrapping :: proc(
	t: ^testing.T,
	wrapping: bool,
	minimum, maximum, start_value: i32,
	actions: []Step_Action,
	expected: []i32,
) {
	app := Spin_Fixture{
		value    = start_value,
		minimum  = minimum,
		maximum  = maximum,
		wrapping = wrapping,
	}
	if !open_spin(&app, t) {return}
	defer close_spin(&app)

	for act in actions {
		switch v in act {
		case sati.Key:
			if !spin_key(&app, v, t) {return}
		case string:
			if !spin_text(&app, v, t) {return}
		}
	}
	testing.expect_value(t, len(app.recorded), len(expected))
	n := min(len(app.recorded), len(expected))
	for i in 0..<n {
		testing.expect_value(t, app.recorded[i], expected[i])
	}
}

// Qt tst_QSpinBox::setWrapping / data0
@(test)
set_wrapping_data0 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Up, sati.Key.Up}
	exp := [?]i32{10}
	check_wrapping(t, false, 0, 10, 9, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data1
@(test)
set_wrapping_data1 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Up, sati.Key.Up}
	exp := [?]i32{10, 0}
	check_wrapping(t, true, 0, 10, 9, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data2
@(test)
set_wrapping_data2 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Delete, "1", sati.Key.Down, sati.Key.Down}
	exp := [?]i32{1, 0}
	check_wrapping(t, false, 0, 10, 9, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data3
@(test)
set_wrapping_data3 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Delete, "1", sati.Key.Down, sati.Key.Down}
	exp := [?]i32{1, 0, 10}
	check_wrapping(t, true, 0, 10, 9, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data4
@(test)
set_wrapping_data4 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Page_Down, sati.Key.Down}
	exp := [?]i32{0}
	check_wrapping(t, false, 0, 10, 6, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data5
@(test)
set_wrapping_data5 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{sati.Key.Page_Down, sati.Key.Down}
	exp := [?]i32{0, 10}
	check_wrapping(t, true, 0, 10, 6, acts[:], exp[:])
}

// Qt tst_QSpinBox::setWrapping / data6
@(test)
set_wrapping_data6 :: proc(t: ^testing.T) {
	acts := [?]Step_Action{
		sati.Key.Page_Up,
		sati.Key.Page_Down,
		sati.Key.Down,
		sati.Key.Up,
		sati.Key.Page_Down,
		sati.Key.Page_Down,
	}
	exp := [?]i32{10, 0, 10, 0, 10, 0}
	check_wrapping(t, true, 0, 10, 6, acts[:], exp[:])
}

// Qt tst_QSpinBox::setReadOnly (keyboard stepping portion; Sati has no ReadOnlyChange event or stepBy API)
@(test)
set_read_only :: proc(t: ^testing.T) {
	app := Spin_Fixture{value = 0, minimum = 0, maximum = 99}
	if !open_spin(&app, t) {return}
	defer close_spin(&app)

	if !spin_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(1))

	app.read_only = true
	if !spin_frame(&app, t) {return}
	if !spin_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(1))

	app.read_only = false
	if !spin_frame(&app, t) {return}
	if !spin_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(2))
}

// Qt tst_QSpinBox::adaptiveDecimalStep (driven via Up/Down keys)
@(test)
adaptive_decimal_step :: proc(t: ^testing.T) {
	app := Spin_Fixture{
		value   = 0,
		minimum = -100000,
		maximum = 100000,
		config  = {step_type = .Adaptive_Decimal},
	}
	if !open_spin(&app, t) {return}
	defer close_spin(&app)

	for i: i32 = 0; i < 100; i += 1 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Up, t) {return}
	}
	for i: i32 = 100; i < 1000; i += 10 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Up, t) {return}
	}
	for i: i32 = 1000; i < 10000; i += 100 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Up, t) {return}
	}
	for i: i32 = 10000; i > 1000; i -= 100 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Down, t) {return}
	}
	for i: i32 = 1000; i > 100; i -= 10 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Down, t) {return}
	}

	app.value = 0
	if !spin_frame(&app, t) {return}
	for i: i32 = 0; i > -100; i -= 1 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Down, t) {return}
	}
	for i: i32 = -100; i > -1000; i -= 10 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Down, t) {return}
	}
	for i: i32 = -1000; i > -10000; i -= 100 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Down, t) {return}
	}
	for i: i32 = -10000; i < -1000; i += 100 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Up, t) {return}
	}
	for i: i32 = -1000; i < -100; i += 10 {
		if !testing.expect_value(t, app.value, i) {return}
		if !spin_key(&app, .Up, t) {return}
	}
}

// Qt tst_QSpinBox::interpretOnLosingFocus (QTBUG-55249)
@(test)
interpret_on_losing_focus :: proc(t: ^testing.T) {
	app := Spin_Fixture{
		value      = 10,
		minimum    = 10,
		maximum    = 20,
		with_dummy = true,
	}
	if !open_spin(&app, t) {return}
	defer close_spin(&app)

	// Select all and replace with "1" (below minimum 10), then Tab away to lose focus.
	if !spin_key(&app, .A, t, {.Ctrl}) {return}
	if !spin_key(&app, .Backspace, t) {return}
	if !spin_text(&app, "1", t) {return}
	if !spin_key(&app, .Tab, t) {return}
	testing.expect_value(t, app.value, i32(10))
}
