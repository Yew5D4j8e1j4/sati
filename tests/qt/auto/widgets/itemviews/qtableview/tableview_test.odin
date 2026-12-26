// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/itemviews/qtableview/tst_qtableview.cpp.

package qtableview

import "core:testing"
import sati "sati:."
import "sati:platform"

Table_Fixture :: struct {
	ui:              sati.Context,
	count:           int,
	selected:        int,
	sort_column:     int,
	sort_descending: bool,
}

table_frame :: proc(app: ^Table_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin table frame") {return false}
	cols := [?]sati.Table_Column{
		{title = "Name", width = 100, sortable = true},
		{title = "Value", width = 100, sortable = true},
	}
	scope: sati.Table_Scope
	cfg := sati.DEFAULT_TABLE
	cfg.columns = cols[:]
	cfg.width = sati.fixed(220)
	cfg.height = sati.fixed(160)
	if res := sati.table(&scope, app.count, &app.selected, &app.sort_column, &app.sort_descending, cfg, "tbl", &app.ui); scope.opened {
		for row in res.first ..< res.last {
			if sati.table_row(&scope, row) {
				if sati.table_cell(&scope, 0) {sati.text("A", ctx = &app.ui)}
				if sati.table_cell(&scope, 1) {sati.text("1", ctx = &app.ui)}
			}
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish table frame")
}

// Qt tst_QTableView::moveCursor (keyboard Up/Down/Home/End navigation across table rows)
@(test)
move_cursor :: proc(t: ^testing.T) {
	app := Table_Fixture{count = 8, selected = 0}
	if !testing.expect_value(t, sati.init_headless(260, 200, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !table_frame(&app, t) {return}

	sati.set_focus("tbl", ctx = &app.ui)
	press :: proc(app: ^Table_Fixture, k: sati.Key, t: ^testing.T) -> bool {
		sati.push_event({payload = platform.Event_Key{key = k, pressed = true}}, &app.ui)
		sati.push_event({payload = platform.Event_Key{key = k, pressed = false}}, &app.ui)
		return table_frame(app, t)
	}

	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 1)
	if !press(&app, .End, t) {return}
	testing.expect_value(t, app.selected, 7)
	if !press(&app, .Home, t) {return}
	testing.expect_value(t, app.selected, 0)
}
