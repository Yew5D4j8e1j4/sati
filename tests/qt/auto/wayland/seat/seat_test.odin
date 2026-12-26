// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/seat/tst_seat.cpp.

package wayland_seat

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

open_native_window :: proc(ui: ^sati.Context, t: ^testing.T) -> bool {
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-seat"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	return testing.expect_value(t, sati.init("Sati Seat test", 64, 64, opts, ctx = ui), sati.Error.None)
}

// Qt tst_seat::bindsToSeat
@(test)
binds_to_seat :: proc(t: ^testing.T) {
	cfg := mock.DEFAULT_CONFIG
	cfg.seat_capabilities = 1 | 4 // pointer | touch
	cfg.seat_version = 9
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, t) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.seat_binds, 1)
	testing.expect_value(t, comp.seat_bound_ver, u32(9))
}

// Qt tst_seat::createsPointer
@(test)
creates_pointer :: proc(t: ^testing.T) {
	cfg := mock.DEFAULT_CONFIG
	cfg.seat_capabilities = 1 | 4
	cfg.seat_version = 9
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, t) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.pointer_binds, 1)
}

// Qt tst_seat::createsTouch
@(test)
creates_touch :: proc(t: ^testing.T) {
	cfg := mock.DEFAULT_CONFIG
	cfg.seat_capabilities = 1 | 4
	cfg.seat_version = 9
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, t) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.touch_binds, 1)
}

}
