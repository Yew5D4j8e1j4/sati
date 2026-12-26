// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qtabwidget/tst_qtabwidget.cpp.

package qtabwidget

import "core:testing"
import sati "sati:."
import "sati:platform"

Tab_Widget_Fixture :: struct {
	ui:       sati.Context,
	style:    sati.KDE_Style,
	items:    [3]sati.KDE_Tab,
	selected: u64,
	config:   sati.KDE_Tab_Config,
}

tw_frame :: proc(app: ^Tab_Widget_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin tabwidget frame") {return false}
	if sati.box({width = sati.fixed(320), height = sati.fixed(60)}, "root", &app.ui) {
		_, _, _ = sati.kde_tabs(app.items[:], &app.selected, app.style, config = app.config, id = "tabs", ctx = &app.ui)
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish tabwidget frame")
}

tw_ctrl_tab :: proc(app: ^Tab_Widget_Fixture, shift: bool, t: ^testing.T) -> bool {
	mods: sati.Modifiers = shift ? {.Ctrl, .Shift} : {.Ctrl}
	sati.push_event({payload = platform.Event_Key{key = .Tab, mods = mods, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Tab, mods = mods, pressed = false}}, &app.ui)
	return tw_frame(app, t)
}

// Qt tst_QTabWidget::keyboardNavigation
@(test)
keyboard_navigation :: proc(t: ^testing.T) {
	app := Tab_Widget_Fixture{
		style = {palette = sati.kde_reference_palette()},
		items = {
			0 = {key = 1, label = "Page 0", width = 100},
			1 = {key = 2, label = "Page 1", width = 100},
			2 = {key = 3, label = "Page 2", width = 100},
		},
		selected = 1,
		config   = sati.KDE_TABS,
	}
	app.config.handle_ctrl_tab = true
	if !testing.expect_value(t, sati.init_headless(340, 80, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !tw_frame(&app, t) {return}

	testing.expect_value(t, app.selected, u64(1))
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect_value(t, app.selected, u64(2))
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect_value(t, app.selected, u64(3))
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect_value(t, app.selected, u64(1))

	app.items[1].disabled = true
	if !tw_frame(&app, t) {return}
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect_value(t, app.selected, u64(3))

	if !tw_ctrl_tab(&app, true, t) {return}
	testing.expect_value(t, app.selected, u64(1))
	if !tw_ctrl_tab(&app, true, t) {return}
	testing.expect_value(t, app.selected, u64(3))

	app.items[1].disabled = false
	if !tw_frame(&app, t) {return}
	if !tw_ctrl_tab(&app, true, t) {return}
	testing.expect_value(t, app.selected, u64(2))
	if !tw_ctrl_tab(&app, true, t) {return}
	testing.expect_value(t, app.selected, u64(1))
	if !tw_ctrl_tab(&app, true, t) {return}
	testing.expect_value(t, app.selected, u64(3))
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect_value(t, app.selected, u64(1))

	// Disable all tabs: Ctrl+Tab must not infinite-loop and stays valid.
	app.items[0].disabled = true
	app.items[1].disabled = true
	app.items[2].disabled = true
	if !tw_frame(&app, t) {return}
	if !tw_ctrl_tab(&app, false, t) {return}
	testing.expect(t, app.selected >= 1 && app.selected <= 3, "selected stays within valid tabs")
}
