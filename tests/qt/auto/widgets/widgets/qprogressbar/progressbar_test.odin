// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/widgets/qprogressbar/tst_qprogressbar.cpp.

package qprogressbar

import "core:testing"
import sati "sati:."

Progress_Fixture :: struct {
	ui:      sati.Context,
	style:   sati.KDE_Style,
	visible: bool,
	value:   f32,
	config:  sati.KDE_Progress_Config,
}

progress_frame :: proc(app: ^Progress_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin progress frame") {return false}
	if app.visible {
		sati.kde_progress(app.value, app.style, id = "bar", ctx = &app.ui, config = app.config)
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish progress frame")
}

open_progress :: proc(app: ^Progress_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(240, 80, ctx = &app.ui), sati.Error.None) {return false}
	app.style = {palette = sati.kde_reference_palette()}
	app.visible = true
	return true
}

// Qt tst_QProgressBar::minMaxSameValue
@(test)
min_max_same_value :: proc(t: ^testing.T) {
	app: Progress_Fixture
	if !open_progress(&app, t) {return}
	defer sati.deinit(&app.ui)

	app.config = {has_range = true, minimum = 10, maximum = 10}
	app.value = 10
	if !progress_frame(&app, t) {return}
	bounds, ok := sati.previous_bounds("bar", &app.ui)
	testing.expect(t, ok && bounds.width > 0 && bounds.height > 0, "equal min/max progress bar publishes valid geometry")
}

// Qt tst_QProgressBar::destroyIndeterminate
@(test)
destroy_indeterminate :: proc(t: ^testing.T) {
	app: Progress_Fixture
	if !open_progress(&app, t) {return}
	defer sati.deinit(&app.ui)

	app.config = {has_range = true, minimum = 0, maximum = 0}
	app.value = 0
	for _ in 0..<3 {
		if !progress_frame(&app, t) {return}
	}
	// Stop declaring the indeterminate bar (Sati equivalent of destroying it)
	// and advance frames to confirm no dangling animation or state crash.
	app.visible = false
	for _ in 0..<3 {
		if !progress_frame(&app, t) {return}
	}
}
