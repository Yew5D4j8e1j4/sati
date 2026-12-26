// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/itemviews/qlistview/tst_qlistview.cpp.

package qlistview

import "core:testing"
import sati "sati:."
import "sati:platform"

List_Fixture :: struct {
	ui:       sati.Context,
	count:    int,
	selected: int,
}

list_frame :: proc(app: ^List_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin list frame") {return false}
	scope: sati.Virtual_List_Scope
	cfg := sati.DEFAULT_VIRTUAL_LIST
	cfg.width = sati.fixed(200)
	cfg.height = sati.fixed(160)
	cfg.row_height = 24
	if res := sati.virtual_list(&scope, app.count, &app.selected, cfg, "list", &app.ui); scope.opened {
		_ = res
		for row in scope.first ..< scope.last {
			if sati.list_row(&scope, row) {
				sati.text("Item", ctx = &app.ui)
			}
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish list frame")
}

// Qt tst_QListView::moveCursor (keyboard Up/Down/Home/End navigation across list rows)
@(test)
move_cursor :: proc(t: ^testing.T) {
	app := List_Fixture{count = 10, selected = 0}
	if !testing.expect_value(t, sati.init_headless(240, 200, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !list_frame(&app, t) {return}

	sati.set_focus("list", ctx = &app.ui)
	press :: proc(app: ^List_Fixture, k: sati.Key, t: ^testing.T) -> bool {
		sati.push_event({payload = platform.Event_Key{key = k, pressed = true}}, &app.ui)
		sati.push_event({payload = platform.Event_Key{key = k, pressed = false}}, &app.ui)
		return list_frame(app, t)
	}

	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 1)
	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 2)
	if !press(&app, .Up, t) {return}
	testing.expect_value(t, app.selected, 1)
	if !press(&app, .End, t) {return}
	testing.expect_value(t, app.selected, 9)
	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 9)
	if !press(&app, .Home, t) {return}
	testing.expect_value(t, app.selected, 0)
	if !press(&app, .Up, t) {return}
	testing.expect_value(t, app.selected, 0)
}
