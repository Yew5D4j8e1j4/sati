// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qtabbar/tst_qtabbar.cpp.

package qtabbar

import "core:testing"
import sati "sati:."
import "sati:platform"

Tab_Fixture :: struct {
	ui:         sati.Context,
	style:      sati.KDE_Style,
	items:      [3]sati.KDE_Tab,
	count:      int,
	selected:   u64,
	config:     sati.KDE_Tab_Config,
	changed:    int,
	closed_key: u64,
	closes:     int,
}

tab_frame :: proc(app: ^Tab_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin tab frame") {return false}
	if sati.box({width = sati.fixed(300), height = sati.fixed(40)}, "root", &app.ui) {
		changed, _, closed_key := sati.kde_tabs(
			app.items[:app.count],
			&app.selected,
			app.style,
			config = app.config,
			id = "tabs",
			ctx = &app.ui,
		)
		if changed {app.changed += 1}
		if closed_key != 0 {
			app.closed_key = closed_key
			app.closes += 1
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish tab frame")
}

open_tabs :: proc(app: ^Tab_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(320, 80, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	if tab_frame(app, t) {return true}
	sati.deinit(&app.ui)
	return false
}

click_tabs :: proc(app: ^Tab_Fixture, button: platform.Mouse_Button, x, y: f32, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Pointer_Button{x = x, y = y, button = button, pressed = true, clicks = 1}}, &app.ui)
	if !tab_frame(app, t) {return false}
	sati.push_event({payload = platform.Event_Pointer_Button{x = x, y = y, button = button, pressed = false, clicks = 1}}, &app.ui)
	return tab_frame(app, t)
}

// Qt tst_QTabBar::closeButton
@(test)
close_button :: proc(t: ^testing.T) {
	app := Tab_Fixture{
		items = {
			0 = {key = 1, label = "foo", width = 100},
		},
		count    = 1,
		selected = 1,
		config   = sati.KDE_TABS,
	}
	app.config.closable = true
	if !open_tabs(&app, t) {return}
	defer sati.deinit(&app.ui)

	id := sati.child_id("root", "tabs", ctx = &app.ui)
	bounds, ok := sati.previous_bounds(id, &app.ui)
	if !testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "tab bar has valid bounds") {return}

	// kde_tabs close button hit rect: [tab_right - 22, tab_right - 4] x [6, 24].
	if !click_tabs(&app, .Left, bounds.x + 100 - 12, bounds.y + 15, t) {return}
	testing.expect_value(t, app.count, 1)
	testing.expect_value(t, app.closes, 1)
	testing.expect_value(t, app.closed_key, u64(1))
}

// Qt tst_QTabBar::requestCloseOnMiddleClick
@(test)
request_close_on_middle_click :: proc(t: ^testing.T) {
	app := Tab_Fixture{
		items = {
			0 = {key = 1, label = "foo", width = 100},
			1 = {key = 2, label = "bar", width = 100},
		},
		count    = 2,
		selected = 1,
		config   = sati.KDE_TABS,
	}
	app.config.closable = false
	if !open_tabs(&app, t) {return}
	defer sati.deinit(&app.ui)

	id := sati.child_id("root", "tabs", ctx = &app.ui)
	bounds, ok := sati.previous_bounds(id, &app.ui)
	if !testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "tab bar has valid bounds") {return}

	if !click_tabs(&app, .Middle, bounds.x + 50, bounds.y + 15, t) {return}
	testing.expect_value(t, app.closes, 0)

	app.config.closable = true
	if !tab_frame(&app, t) {return}
	if !click_tabs(&app, .Middle, bounds.x + 50, bounds.y + 15, t) {return}
	testing.expect_value(t, app.closes, 1)

	if !click_tabs(&app, .Middle, bounds.x + bounds.width * 1.1, bounds.y + bounds.height * 1.1, t) {return}
	testing.expect_value(t, app.closes, 1)
}
