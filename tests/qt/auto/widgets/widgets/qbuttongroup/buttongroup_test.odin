// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qbuttongroup/tst_qbuttongroup.cpp.

package qbuttongroup

import "core:testing"
import sati "sati:."
import "sati:platform"

Radio_Group_Fixture :: struct {
	ui:       sati.Context,
	style:    sati.KDE_Style,
	selected: int,
	changes:  int,
}

rg_frame :: proc(app: ^Radio_Group_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin radio group frame") {return false}
	labels := [?]string{"One", "Two", "Three"}
	if sati.kde_radio_group(&app.selected, labels[:], app.style, id = "grp", ctx = &app.ui) {
		app.changes += 1
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish radio group frame")
}

// Qt tst_QButtonGroup::exclusive (mutual exclusion across radio group items)
@(test)
exclusive :: proc(t: ^testing.T) {
	app := Radio_Group_Fixture{
		style    = {palette = sati.kde_reference_palette()},
		selected = 0,
	}
	if !testing.expect_value(t, sati.init_headless(240, 120, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !rg_frame(&app, t) {return}

	testing.expect_value(t, app.selected, 0)
	// Click the second radio item (index 1).
	b1, ok1 := sati.previous_bounds(sati.child_id("grp", "radio", 1, &app.ui), &app.ui)
	if !testing.expect(t, ok1 && b1.width > 0 && b1.height > 0, "second radio bounds") {return}
	cx, cy := b1.x + b1.width * 0.5, b1.y + b1.height * 0.5
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = true, clicks = 1}}, &app.ui)
	if !rg_frame(&app, t) {return}
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = false, clicks = 1}}, &app.ui)
	if !rg_frame(&app, t) {return}
	testing.expect_value(t, app.selected, 1)
	testing.expect_value(t, app.changes, 1)

	// Clicking the already-selected radio keeps it selected (no uncheck in exclusive group).
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = true, clicks = 1}}, &app.ui)
	if !rg_frame(&app, t) {return}
	sati.push_event({payload = platform.Event_Pointer_Button{x = cx, y = cy, button = .Left, pressed = false, clicks = 1}}, &app.ui)
	if !rg_frame(&app, t) {return}
	testing.expect_value(t, app.selected, 1)
}

// Qt tst_QButtonGroup::arrowKeyNavigation
@(test)
arrow_key_navigation :: proc(t: ^testing.T) {
	app := Radio_Group_Fixture{
		style    = {palette = sati.kde_reference_palette()},
		selected = 0,
	}
	if !testing.expect_value(t, sati.init_headless(240, 120, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !rg_frame(&app, t) {return}

	r0 := sati.get_element_id(sati.child_id("grp", "radio", 0, &app.ui), &app.ui)
	r1 := sati.get_element_id(sati.child_id("grp", "radio", 1, &app.ui), &app.ui)
	r2 := sati.get_element_id(sati.child_id("grp", "radio", 2, &app.ui), &app.ui)
	sati.set_focus(r0, ctx = &app.ui)

	press :: proc(app: ^Radio_Group_Fixture, k: sati.Key, t: ^testing.T) -> bool {
		sati.push_event({payload = platform.Event_Key{key = k, pressed = true}}, &app.ui)
		sati.push_event({payload = platform.Event_Key{key = k, pressed = false}}, &app.ui)
		return rg_frame(app, t)
	}

	if !press(&app, .Right, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), r1)
	if !press(&app, .Right, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), r2)
	if !press(&app, .Right, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), r2)
	if !press(&app, .Left, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), r1)
	if !press(&app, .Left, t) {return}
	testing.expect_value(t, sati.get_focus(&app.ui), r0)
}
