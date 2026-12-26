// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/dialogs/qdialog/tst_qdialog.cpp.

package qdialog

import "core:testing"
import sati "sati:."
import "sati:platform"

Dialog_Fixture :: struct {
	ui:   sati.Context,
	open: bool,
}

dlg_frame :: proc(app: ^Dialog_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin dialog frame") {return false}
	if app.open {
		if scope := sati.dialog(&app.open, id = "dlg", ctx = &app.ui); scope.opened {
			{sati.box({width = sati.fixed(160), height = sati.fixed(80)}, "content", &app.ui)}
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish dialog frame")
}

// Qt tst_QDialog::reject (Escape dismisses dialog)
@(test)
reject :: proc(t: ^testing.T) {
	app := Dialog_Fixture{open = true}
	if !testing.expect_value(t, sati.init_headless(320, 200, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)

	if !dlg_frame(&app, t) {return}
	testing.expect(t, app.open, "dialog starts open")

	sati.push_event({payload = platform.Event_Key{key = .Escape, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Escape, pressed = false}}, &app.ui)
	if !dlg_frame(&app, t) {return}
	testing.expect(t, !app.open, "Escape closes dialog")

	// Re-open and dismiss again.
	app.open = true
	if !dlg_frame(&app, t) {return}
	testing.expect(t, app.open, "dialog reopened")
	sati.push_event({payload = platform.Event_Key{key = .Escape, pressed = true}}, &app.ui)
	sati.push_event({payload = platform.Event_Key{key = .Escape, pressed = false}}, &app.ui)
	if !dlg_frame(&app, t) {return}
	testing.expect(t, !app.open, "second Escape closes dialog")
}
