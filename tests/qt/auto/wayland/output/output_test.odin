// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/output/tst_output.cpp.

package wayland_output

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

// Qt tst_output::primaryScreen + removePrimaryScreen (wl_output v4 bind & global_remove release)
@(test)
primary_screen_and_remove :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-output"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Output test", 64, 48, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	oid := comp.output_id
	over := comp.output_bound_ver
	sync.mutex_unlock(&comp.mu)
	testing.expect(t, oid != 0, "wl_output bound")
	testing.expect_value(t, over, u32(4))

	// Simulate hot-unplug of wl_output (global name 12): client must send wl_output.release.
	if !testing.expect(t, mock.send_global_remove(comp, 12), "send wl_registry.global_remove") {return}
	for _ in 0..<8 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			{sati.box({width = sati.grow(), height = sati.grow()}, "root", &ui)}
			_ = sati.end_frame(&ui)
		}
		sync.mutex_lock(&comp.mu)
		rel := comp.output_released
		sync.mutex_unlock(&comp.mu)
		if rel {break}
	}
	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect(t, comp.output_released, "wl_output.release sent after global_remove")
}

}
