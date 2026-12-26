// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qtoolbutton/tst_qtoolbutton.cpp.

package qtoolbutton

import "core:testing"
import sati "sati:."
import "sati:platform"

Tool_Button_Fixture :: struct {
	ui:      sati.Context,
	style:   sati.KDE_Style,
	alive:   bool,
	clicked: int,
}

tb_frame :: proc(app: ^Tool_Button_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin toolbutton frame") {return false}
	if app.alive {
		if sati.kde_tool_button("Action", app.style, id = "tb", ctx = &app.ui) {
			app.clicked += 1
			app.alive = false
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish toolbutton frame")
}

// Qt tst_QToolButton::deleteInHandler
@(test)
delete_in_handler :: proc(t: ^testing.T) {
	app := Tool_Button_Fixture{
		style = {palette = sati.kde_reference_palette()},
		alive = true,
	}
	if !testing.expect_value(t, sati.init_headless(200, 80, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)

	if !tb_frame(&app, t) {return}
	bounds, ok := sati.previous_bounds("tb", &app.ui)
	if !testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "toolbutton has valid bounds") {return}

	cx, cy := bounds.x + bounds.width * 0.5, bounds.y + bounds.height * 0.5
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = true, clicks = 1}}, &app.ui)
	if !tb_frame(&app, t) {return}
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = false, clicks = 1}}, &app.ui)
	if !tb_frame(&app, t) {return}
	testing.expect_value(t, app.clicked, 1)
	testing.expect(t, !app.alive, "handler removed toolbutton")

	// Advance subsequent frames with the toolbutton gone.
	if !tb_frame(&app, t) {return}
}
