// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qsplitter/tst_qsplitter.cpp.

package qsplitter

import "core:testing"
import sati "sati:."
import "sati:platform"

// Qt sends to its hidden handle(0) directly. Sati has only a visible
// divider; deliver the move through its real hit region without a press.
@(test)
task_qtbug_102249_move_non_pressed :: proc(t: ^testing.T) {
	app := Splitter_Fixture{mode = .Live}
	if !open_splitter_test(&app, t) {return}
	defer sati.deinit(&app.ui)
	expect_splitter(&app, 200, 0, t)

	x, y, ok := divider_center(&app, t)
	if !ok {return}
	if !splitter_event(&app, platform.Event_Pointer_Move{x = x, y = y, left_down = true}, t) {return}
	expect_splitter(&app, 200, 0, t)
}
