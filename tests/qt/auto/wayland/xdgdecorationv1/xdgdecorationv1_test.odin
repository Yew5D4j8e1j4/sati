// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/xdgdecorationv1/tst_xdgdecorationv1.cpp.

package wayland_xdgdecorationv1

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_xdgdecorationv1::initServerSide
@(test)
init_server_side :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-decoration"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Decoration test", 64, 48, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect(t, comp.decoration_id != 0, "zxdg_toplevel_decoration_v1 created")
	// Qt expects client to request server-side mode (2) by default.
	testing.expect_value(t, comp.decoration_req_mode, u32(2))
}

}
