// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Case adapted from Qt Base 6.12.1,
// tests/auto/widgets/itemviews/qtreeview/tst_qtreeview.cpp.

package qtreeview

import "core:testing"
import sati "sati:."
import "sati:platform"

Tree_Fixture :: struct {
	ui:       sati.Context,
	nodes:    [3]sati.Tree_Node,
	expanded: [3]bool,
	selected: int,
}

tree_frame :: proc(app: ^Tree_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin tree frame") {return false}
	scope: sati.Tree_Scope
	cfg := sati.DEFAULT_TREE
	cfg.width = sati.fixed(220)
	cfg.height = sati.fixed(160)
	if res := sati.tree(&scope, app.nodes[:], app.expanded[:], &app.selected, cfg, "tree", &app.ui); scope.opened {
		for row in res.first ..< res.last {
			if sati.tree_row(&scope, row) {
				sati.text("Node", ctx = &app.ui)
			}
		}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish tree frame")
}

// Qt tst_QTreeView::expandAndCollapse (Right expands, Left collapses, Down navigates into child)
@(test)
expand_and_collapse :: proc(t: ^testing.T) {
	app := Tree_Fixture{
		nodes = {
			0 = {parent = -1, has_children = true},
			1 = {parent = 0, has_children = false},
			2 = {parent = -1, has_children = false},
		},
		expanded = {false, false, false},
		selected = 0,
	}
	if !testing.expect_value(t, sati.init_headless(260, 200, ctx = &app.ui), sati.Error.None) {return}
	defer sati.deinit(&app.ui)
	if !tree_frame(&app, t) {return}

	sati.set_focus("tree", ctx = &app.ui)
	press :: proc(app: ^Tree_Fixture, k: sati.Key, t: ^testing.T) -> bool {
		sati.push_event({payload = platform.Event_Key{key = k, pressed = true}}, &app.ui)
		sati.push_event({payload = platform.Event_Key{key = k, pressed = false}}, &app.ui)
		return tree_frame(app, t)
	}

	// Collapsed: Down skips hidden child 1 and moves directly to sibling 2.
	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 2)
	if !press(&app, .Up, t) {return}
	testing.expect_value(t, app.selected, 0)

	// Right expands node 0; Down now visits child 1.
	if !press(&app, .Right, t) {return}
	testing.expect(t, app.expanded[0], "Right expands node 0")
	if !press(&app, .Down, t) {return}
	testing.expect_value(t, app.selected, 1)

	// Up back to 0, Left collapses node 0.
	if !press(&app, .Up, t) {return}
	testing.expect_value(t, app.selected, 0)
	if !press(&app, .Left, t) {return}
	testing.expect(t, !app.expanded[0], "Left collapses node 0")
}
