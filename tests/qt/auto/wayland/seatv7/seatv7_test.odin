// Copyright (C) 2019 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/seatv7/tst_seatv7.cpp.

package wayland_seatv7

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_seatv7::bindsToSeat
@(test)
binds_to_seat :: proc(t: ^testing.T) {
	cfg := mock.DEFAULT_CONFIG
	cfg.seat_capabilities = 1 | 2 | 4
	cfg.seat_version = 7
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-seatv7"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Seat v7 test", 64, 64, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.seat_binds, 1)
	testing.expect_value(t, comp.seat_bound_ver, u32(7))
	testing.expect_value(t, comp.pointer_binds, 1)
	testing.expect_value(t, comp.keyboard_binds, 1)
}

}
