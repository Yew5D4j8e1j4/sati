// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qdial/tst_qdial.cpp.

package qdial

import "core:testing"
import sati "sati:."
import "sati:platform"

Dial_Fixture :: struct {
	ui:          sati.Context,
	style:       sati.KDE_Style,
	value:       i32,
	minimum:     i32,
	maximum:     i32,
	single_step: i32,
	wrapping:    bool,
	config:      sati.KDE_Dial_Config,
}

dial_frame :: proc(app: ^Dial_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin dial frame") {return false}
	if sati.box({width = sati.fixed(120), height = sati.fixed(120)}, "root", &app.ui) {
		sati.kde_dial(
			&app.value,
			app.minimum,
			app.maximum,
			app.style,
			id = "dial",
			ctx = &app.ui,
			wrapping = app.wrapping,
			single_step = app.single_step,
			config = app.config,
		)
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish dial frame")
}

open_dial :: proc(app: ^Dial_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(160, 160, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	if dial_frame(app, t) {
		id := sati.child_id("root", "dial", ctx = &app.ui)
		sati.set_focus(id, ctx = &app.ui)
		return true
	}
	sati.deinit(&app.ui)
	return false
}

dial_key :: proc(app: ^Dial_Fixture, key: sati.Key, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Key{key = key, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = key, pressed = false}}, &app.ui)
	return dial_frame(app, t)
}

// Qt tst_QDial::wrappingCheck
@(test)
wrapping_check :: proc(t: ^testing.T) {
	app := Dial_Fixture{
		value       = 99,
		minimum     = 0,
		maximum     = 100,
		single_step = 1,
		wrapping    = true,
	}
	if !open_dial(&app, t) {return}
	defer sati.deinit(&app.ui)

	if !dial_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(100))

	if !dial_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(1))

	if !dial_key(&app, .Down, t) {return}
	testing.expect_value(t, app.value, i32(0))
	if !dial_key(&app, .Down, t) {return}
	testing.expect_value(t, app.value, i32(99))

	app.wrapping = false
	app.value = 100
	if !dial_frame(&app, t) {return}
	if !dial_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(100))

	app.value = 0
	if !dial_frame(&app, t) {return}
	if !dial_key(&app, .Down, t) {return}
	testing.expect_value(t, app.value, i32(0))

	app.wrapping = true
	app.value = app.minimum
	app.single_step = 305
	if !dial_frame(&app, t) {return}
	if !dial_key(&app, .Up, t) {return}
	testing.expect_value(t, app.value, i32(5))

	app.value = app.minimum
	if !dial_frame(&app, t) {return}
	if !dial_key(&app, .Down, t) {return}
	testing.expect_value(t, app.value, i32(95))

	app.minimum = -30
	app.maximum = -4
	app.single_step = 200
	app.value = app.minimum
	if !dial_frame(&app, t) {return}
	if !dial_key(&app, .Down, t) {return}
	testing.expect_value(t, app.value, i32(-22))
}

// Qt tst_QDial::minEqualMaxValueOutsideRange (QTBUG-104641)
@(test)
min_equal_max_value_outside_range :: proc(t: ^testing.T) {
	app := Dial_Fixture{
		value       = 45,
		minimum     = 30,
		maximum     = 30,
		single_step = 1,
		wrapping    = true,
	}
	if !open_dial(&app, t) {return}
	defer sati.deinit(&app.ui)
	if !dial_frame(&app, t) {return}
}
