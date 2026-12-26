// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/gui/kernel/qmouseevent_modal/tst_qmouseevent_modal.cpp.

package qmouseevent_modal

import "core:testing"
import sati "sati:."
import "sati:platform"

Modal_Fixture :: struct {
	ui:          sati.Context,
	dialog_open: bool,
	open_count:  int,
	btn_held:    bool,
}

modal_frame :: proc(app: ^Modal_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin modal frame") {return false}
	cfg := sati.DEFAULT_BUTTON
	cfg.width = sati.fixed(100)
	cfg.height = sati.fixed(40)
	btn := sati.open_button(cfg, "pb", &app.ui)
	app.btn_held = btn.response.held
	if btn.response.pressed {
		app.dialog_open = true
		app.open_count += 1
	}
	sati.close_button(btn, &app.ui)

	if app.dialog_open {
		if scope := sati.dialog(&app.dialog_open, id = "dlg", ctx = &app.ui); scope.opened {
			{sati.box({width = sati.fixed(120), height = sati.fixed(60)}, "body", &app.ui)}
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish modal frame")
}

// Qt tst_qmouseevent_modal::mousePressRelease (task 22500)
@(test)
mouse_press_release :: proc(t: ^testing.T) {
	app: Modal_Fixture
	if !testing.expect_value(t, sati.init_headless(240, 160, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)

	if !modal_frame(&app, t) {return}
	testing.expect(t, !app.dialog_open)
	testing.expect_value(t, app.open_count, 0)

	bounds, ok := sati.previous_bounds("pb", &app.ui)
	if !testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "button has bounds") {return}
	cx, cy := bounds.x + bounds.width * 0.5, bounds.y + bounds.height * 0.5

	for expected in 1..=4 {
		// Press opens modal dialog; release + close dialog; button must not stay held.
		sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = true, clicks = 1}}, &app.ui)
		if !modal_frame(&app, t) {return}
		testing.expect(t, app.dialog_open, "dialog opened on press")
		testing.expect_value(t, app.open_count, expected)

		// Close modal dialog and release pointer (mirroring TstDialog::releaseMouse + closeDialog).
		app.dialog_open = false
		sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = false, clicks = 1}}, &app.ui)
		if !modal_frame(&app, t) {return}
		testing.expect(t, !app.dialog_open)
		testing.expect(t, !app.btn_held, "button must not remain held after modal dialog closes")
	}
}
