// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qdoublespinbox/tst_qdoublespinbox.cpp.

package qdoublespinbox

import "core:math"
import "core:testing"
import sati "sati:."
import "sati:platform"

Double_Spin_Fixture :: struct {
	ui:          sati.Context,
	style:       sati.KDE_Style,
	value:       f64,
	minimum:     f64,
	maximum:     f64,
	single_step: f64,
	decimals:    int,
	wrapping:    bool,
	read_only:   bool,
	config:      sati.KDE_Spin_Config,
	recorded:    [dynamic]f64,
}

dspin_frame :: proc(app: ^Double_Spin_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin double spinbox frame") {return false}
	if sati.box({width = sati.fixed(240), height = sati.fixed(60)}, "root", &app.ui) {
		changed := sati.kde_double_spin_box(
			&app.value,
			app.minimum,
			app.maximum,
			app.style,
			id = "dspin",
			ctx = &app.ui,
			single_step = app.single_step,
			decimals = app.decimals,
			wrapping = app.wrapping,
			read_only = app.read_only,
			config = app.config,
		)
		if changed {
			append(&app.recorded, app.value)
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish double spinbox frame")
}

open_dspin :: proc(app: ^Double_Spin_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(260, 100, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	if app.single_step == 0 {app.single_step = 1.0}
	if !dspin_frame(app, t) {
		sati.deinit(&app.ui)
		return false
	}
	sati.push_event({payload = platform.Event_Key{key = .Tab, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Tab, pressed = false}}, &app.ui)
	if !dspin_frame(app, t) {
		sati.deinit(&app.ui)
		return false
	}
	clear(&app.recorded)
	return true
}

close_dspin :: proc(app: ^Double_Spin_Fixture) {
	delete(app.recorded)
	sati.deinit(&app.ui)
}

dspin_key :: proc(app: ^Double_Spin_Fixture, key: sati.Key, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Key{key = key, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = key, pressed = false}}, &app.ui)
	return dspin_frame(app, t)
}

fuzzy_eq :: proc(a, b: f64) -> bool {
	return math.abs(a - b) <= 1e-6 * max(1.0, max(math.abs(a), math.abs(b)))
}

check_single_step :: proc(t: ^testing.T, step, start: f64, keys: []sati.Key, expected: []f64) {
	app := Double_Spin_Fixture{
		value       = start,
		minimum     = 0,
		maximum     = 99.99,
		single_step = step,
		decimals    = 2,
	}
	if !open_dspin(&app, t) {return}
	defer close_dspin(&app)

	for k in keys {
		if !dspin_key(&app, k, t) {return}
	}
	testing.expect_value(t, len(app.recorded), len(expected))
	n := min(len(app.recorded), len(expected))
	for i in 0..<n {
		testing.expectf(t, fuzzy_eq(app.recorded[i], expected[i]), "step %d: expected %v, got %v", i, expected[i], app.recorded[i])
	}
}

// Qt tst_QDoubleSpinBox::setSingleStep / data0 & data1
@(test)
set_single_step_data0 :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Up, .Down, .Up}
	exp := [?]f64{11, 10, 11}
	check_single_step(t, 1.0, 10.0, keys[:], exp[:])
}

// Qt tst_QDoubleSpinBox::setSingleStep / data2 & data3
@(test)
set_single_step_data2 :: proc(t: ^testing.T) {
	keys := [?]sati.Key{.Up, .Down, .Up}
	exp := [?]f64{12.5, 10.0, 12.5}
	check_single_step(t, 2.5, 10.0, keys[:], exp[:])
}

// Qt tst_QDoubleSpinBox::setSingleStep / data4 - rounding error
@(test)
set_single_step_data4_rounding :: proc(t: ^testing.T) {
	keys: [10]sati.Key
	for i in 0..<10 {keys[i] = .Down}
	exp := [?]f64{0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.1, 0.0}
	check_single_step(t, 0.1, 1.0, keys[:], exp[:])
}

// Qt tst_QDoubleSpinBox::setSingleStep / data5 - rounding error
@(test)
set_single_step_data5_rounding :: proc(t: ^testing.T) {
	keys: [25]sati.Key
	for i in 0..<25 {keys[i] = .Up}
	exp := [?]f64{
		2.6, 2.7, 2.8, 2.9, 3.0, 3.1, 3.2, 3.3, 3.4, 3.5,
		3.6, 3.7, 3.8, 3.9, 4.0, 4.1, 4.2, 4.3, 4.4, 4.5,
		4.6, 4.7, 4.8, 4.9, 5.0,
	}
	check_single_step(t, 0.1, 2.5, keys[:], exp[:])
}

// Qt tst_QDoubleSpinBox::setReadOnly (keyboard stepping portion)
@(test)
set_read_only :: proc(t: ^testing.T) {
	app := Double_Spin_Fixture{value = 0, minimum = 0, maximum = 99.99, decimals = 2}
	if !open_dspin(&app, t) {return}
	defer close_dspin(&app)

	if !dspin_key(&app, .Up, t) {return}
	testing.expect(t, fuzzy_eq(app.value, 1.0))

	app.read_only = true
	if !dspin_frame(&app, t) {return}
	if !dspin_key(&app, .Up, t) {return}
	testing.expect(t, fuzzy_eq(app.value, 1.0))

	app.read_only = false
	if !dspin_frame(&app, t) {return}
	if !dspin_key(&app, .Up, t) {return}
	testing.expect(t, fuzzy_eq(app.value, 2.0))
}

// Qt tst_QDoubleSpinBox::adaptiveDecimalStep (driven via Up/Down keys)
@(test)
adaptive_decimal_step :: proc(t: ^testing.T) {
	app := Double_Spin_Fixture{
		value    = 0,
		minimum  = -100000,
		maximum  = 100000,
		decimals = 4,
		config   = {step_type = .Adaptive_Decimal},
	}
	if !open_dspin(&app, t) {return}
	defer close_dspin(&app)

	for i: f64 = 0; i < 0.00999; i += 0.0001 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i: f64 = 0.01; i < 0.0999; i += 0.001 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i: f64 = 0.1; i < 0.999; i += 0.01 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i: f64 = 1; i < 9.99; i += 0.1 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i := 10; i < 100; i += 1 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i := 100; i < 1000; i += 10 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i := 1000; i < 10000; i += 100 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i := 10000; i > 1000; i -= 100 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i := 1000; i > 100; i -= 10 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}

	app.value = 0
	if !dspin_frame(&app, t) {return}
	for i: f64 = 0; i > -0.00999; i -= 0.0001 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i: f64 = -0.01; i > -0.0999; i -= 0.001 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i: f64 = -0.1; i > -0.999; i -= 0.01 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i: f64 = -1; i > -9.99; i -= 0.1 {
		if !testing.expectf(t, fuzzy_eq(app.value, i), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i := -10; i > -100; i -= 1 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i := -100; i > -1000; i -= 10 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i := -1000; i > -10000; i -= 100 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Down, t) {return}
	}
	for i := -10000; i < -1000; i += 100 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
	for i := -1000; i < -100; i += 10 {
		if !testing.expectf(t, fuzzy_eq(app.value, f64(i)), "expected %v, got %v", i, app.value) {return}
		if !dspin_key(&app, .Up, t) {return}
	}
}
