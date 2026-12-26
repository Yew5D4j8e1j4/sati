// Copyright (C) 2019 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/primaryselectionv1/tst_primaryselectionv1.cpp.

package wayland_primaryselectionv1

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_primaryselectionv1::bindsToPrimarySelectionManager
@(test)
binds_to_primary_selection_manager :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-psel"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati PrimarySelection test", 64, 48, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect(t, comp.primary_device_id != 0, "zwp_primary_selection_device_v1 created for seat")
}

}
