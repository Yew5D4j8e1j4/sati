// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Fixture adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qabstractslider/tst_qabstractslider.cpp.

package qabstractslider

import "core:testing"
import sati "sati:."
import "sati:platform"

Slider_Fixture :: struct {
	ui:          sati.Context,
	style:       sati.KDE_Style,
	value:       i32,
	minimum:     i32,
	maximum:     i32,
	single_step: i32,
	page_step:   i32,
	config:      sati.KDE_Slider_Config,
	changed:     int,
}

slider_frame :: proc(app: ^Slider_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin slider frame") {return false}
	if sati.box({width = sati.fixed(200), height = sati.fixed(200)}, "root", &app.ui) {
		if sati.kde_slider(
			&app.value,
			app.minimum,
			app.maximum,
			app.style,
			page_step = app.page_step,
			id = "slider",
			ctx = &app.ui,
			single_step = app.single_step,
			config = app.config,
		) {
			app.changed += 1
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish slider frame")
}

open_slider :: proc(app: ^Slider_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(240, 240, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	if slider_frame(app, t) {
		id := sati.child_id("root", "slider", ctx = &app.ui)
		sati.set_focus(id, ctx = &app.ui)
		return true
	}
	sati.deinit(&app.ui)
	return false
}

press_slider_key :: proc(app: ^Slider_Fixture, key: sati.Key, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Key{key = key, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = key, pressed = false}}, &app.ui)
	return slider_frame(app, t)
}

send_slider_wheel :: proc(
	app: ^Slider_Fixture,
	dx, dy: f32,
	mods: sati.Modifiers,
	t: ^testing.T,
) -> bool {
	id := sati.child_id("root", "slider", ctx = &app.ui)
	bounds, ok := sati.previous_bounds(id, &app.ui)
	if !testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "slider has valid bounds") {return false}
	x := bounds.x + bounds.width * 0.5
	y := bounds.y + bounds.height * 0.5
	sati.push_event({payload = platform.Event_Pointer_Move{x = x, y = y}}, &app.ui)
	sati.push_event({payload = platform.Event_Pointer_Wheel{x = x, y = y, dx = dx, dy = dy, mods = mods}}, &app.ui)
	return slider_frame(app, t)
}
