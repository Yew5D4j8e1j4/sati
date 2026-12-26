// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qmenu/tst_qmenu.cpp.

package qmenu

import "core:testing"
import sati "sati:."
import "sati:platform"

Menu_Fixture :: struct {
	ui:            sati.Context,
	items:         [1]sati.Menu_Item,
	clicked_index: int,
	clicks:        int,
}

menu_frame :: proc(app: ^Menu_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin menu frame") {return false}
	if sati.box({width = sati.fixed(300), height = sati.fixed(200)}, "target", &app.ui) {
		sati.interact(ctx = &app.ui)
	}
	if idx, ok := sati.context_menu("target", app.items[:], id = "menu", ctx = &app.ui); ok {
		app.clicked_index = idx
		app.clicks += 1
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish menu frame")
}

click_point :: proc(app: ^Menu_Fixture, btn: platform.Mouse_Button, x, y: f32, t: ^testing.T) -> bool {
	sati.push_event({payload = platform.Event_Pointer_Move{x = x, y = y}}, &app.ui)
	sati.push_event({payload = platform.Event_Pointer_Button{x = x, y = y, button = btn, pressed = true, clicks = 1}}, &app.ui)
	if !menu_frame(app, t) {return false}
	sati.push_event({payload = platform.Event_Pointer_Button{x = x, y = y, button = btn, pressed = false, clicks = 1}}, &app.ui)
	return menu_frame(app, t)
}

// Qt tst_QMenu::mouseActivation (Linux: both left-click and right-click activate and close the menu)
@(test)
mouse_activation :: proc(t: ^testing.T) {
	app := Menu_Fixture{
		items = {0 = {label = "Menu Action"}},
	}
	if !testing.expect_value(t, sati.init_headless(360, 240, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)

	if !menu_frame(&app, t) {return}

	// Open context menu via right-click on target at (20, 20).
	if !click_point(&app, .Right, 20, 20, t) {return}
	// Left-click the first item inside the opened menu (positioned near (20, 20), item height 26).
	if !click_point(&app, .Left, 50, 36, t) {return}
	testing.expect_value(t, app.clicks, 1)
	testing.expect_value(t, app.clicked_index, 0)

	// Pump the post-close redraw frame (requested by context_menu) so the backdrop is dismissed.
	if !menu_frame(&app, t) {return}

	// Reopen context menu via right-click on target, then right-click the item (Linux Qt activates & closes).
	if !click_point(&app, .Right, 20, 20, t) {return}
	if !click_point(&app, .Right, 50, 36, t) {return}
	testing.expect_value(t, app.clicks, 2)
}
