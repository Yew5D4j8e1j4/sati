// Copyright (C) 2023 David Edmundson <davidedmundson@kde.org>
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/cursor/tst_cursor.cpp.

package wayland_cursor

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_cursor::setCursor
@(test)
set_cursor :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-cursor"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Cursor test", 64, 64, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	has_dev := comp.cursor_shape_dev_id != 0
	sync.mutex_unlock(&comp.mu)
	testing.expect(t, has_dev, "wp_cursor_shape_device_v1 created")

	enter_serial, sent := mock.send_pointer_enter(comp, 32, 32)
	if !testing.expect(t, sent, "send wl_pointer.enter") {return}

	// Pump frame with Default cursor -> should call set_shape(enter_serial, default=1).
	for _ in 0..<8 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			sati.set_cursor(.Default, &ui)
			{sati.box({width = sati.grow(), height = sati.grow()}, "root", &ui)}
			_ = sati.end_frame(&ui)
		}
		sync.mutex_lock(&comp.mu)
		n := len(comp.cursor_shape_calls)
		sync.mutex_unlock(&comp.mu)
		if n >= 1 {break}
	}

	sync.mutex_lock(&comp.mu)
	n_shapes := len(comp.cursor_shape_calls)
	first_shape := n_shapes > 0 ? comp.cursor_shape_calls[0] : mock.Cursor_Shape_Call{}
	sync.mutex_unlock(&comp.mu)
	if testing.expect(t, n_shapes >= 1, "set_shape called on pointer enter") {
		testing.expect_value(t, first_shape.serial, enter_serial)
		testing.expect_value(t, first_shape.shape, u32(1)) // shape_default
	}

	// Hide cursor with .None -> should call wl_pointer.set_cursor(serial, 0, 0, 0).
	for _ in 0..<8 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			sati.set_cursor(.None, &ui)
			{sati.box({width = sati.grow(), height = sati.grow()}, "root", &ui)}
			_ = sati.end_frame(&ui)
		}
		sync.mutex_lock(&comp.mu)
		nc := len(comp.cursor_sets)
		sync.mutex_unlock(&comp.mu)
		if nc >= 1 {break}
	}

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	if testing.expect(t, len(comp.cursor_sets) >= 1, "wl_pointer.set_cursor called to hide cursor") {
		testing.expect_value(t, comp.cursor_sets[len(comp.cursor_sets)-1].surface, u32(0))
	}
}

}
