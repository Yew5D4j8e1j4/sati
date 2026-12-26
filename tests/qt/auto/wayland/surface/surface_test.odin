// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/surface/tst_surface.cpp.

package wayland_surface

import "core:sync"
import "core:testing"
import "core:time"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_surface::createDestroySurface
@(test)
create_destroy_surface :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-surface"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Surface test", 64, 48, opts, ctx = &ui), sati.Error.None) {return}

	sync.mutex_lock(&comp.mu)
	sid := comp.last_surface_id
	st := comp.surfaces[sid]
	created := st != nil && !st.destroyed
	sync.mutex_unlock(&comp.mu)
	testing.expect(t, created, "wl_surface created on init")

	sati.deinit(&ui)

	destroyed := false
	for _ in 0..<20 {
		sync.mutex_lock(&comp.mu)
		st = comp.surfaces[sid]
		destroyed = st != nil && st.destroyed
		sync.mutex_unlock(&comp.mu)
		if destroyed {break}
		time.sleep(5 * time.Millisecond)
	}
	testing.expect(t, destroyed, "wl_surface destroyed on deinit")
}

}
