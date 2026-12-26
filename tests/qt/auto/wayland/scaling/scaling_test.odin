// Copyright (C) 2022 David Edmundson <davidedmundson@kde.org>
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/scaling/tst_scaling.cpp.

package wayland_scaling

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

pump_until_buffer :: proc(comp: ^mock.Compositor, ui: ^sati.Context, expect_w, expect_h: i32, t: ^testing.T) -> (w, h, vpw, vph: i32) {
	for _ in 0..<12 {
		sati.request_frame(ui)
		if !sati.next_frame(ui) {break}
		if sati.begin_frame(ui) {
			{sati.box({width = sati.grow(), height = sati.grow(), color = sati.RGBA{0.2, 0.2, 0.2, 1}}, "root", ui)}
			_ = sati.end_frame(ui)
		}
		sync.mutex_lock(&comp.mu)
		st := comp.surfaces[comp.last_surface_id]
		if st != nil {
			w = st.committed_width
			h = st.committed_height
		}
		vpw = comp.viewport_dest_w
		vph = comp.viewport_dest_h
		sync.mutex_unlock(&comp.mu)
		if w == expect_w && h == expect_h {break}
	}
	return
}

// Qt tst_scaling::scaledWindow
@(test)
scaled_window :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-scaling"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Scaling test", 100, 100, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	if !testing.expect(t, mock.send_preferred_scale(comp, 180), "send preferred_scale 1.5x") {return}
	_, sent := mock.send_complete_configure(comp, 100, 100)
	if !testing.expect(t, sent, "send configure 100x100") {return}

	w, h, vpw, vph := pump_until_buffer(comp, &ui, 150, 150, t)
	testing.expect_value(t, w, i32(150))
	testing.expect_value(t, h, i32(150))
	testing.expect_value(t, vpw, i32(100))
	testing.expect_value(t, vph, i32(100))

	// Dynamic scale change to 2.5x (300/120).
	if !testing.expect(t, mock.send_preferred_scale(comp, 300), "send preferred_scale 2.5x") {return}
	w, h, vpw, vph = pump_until_buffer(comp, &ui, 250, 250, t)
	testing.expect_value(t, w, i32(250))
	testing.expect_value(t, h, i32(250))
	testing.expect_value(t, vpw, i32(100))
	testing.expect_value(t, vph, i32(100))
}

check_rounding :: proc(t: ^testing.T, scale_120: u32, exp_w, exp_h: i32) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-scaling"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Scaling rounding", 10, 10, opts, ctx = &ui), sati.Error.None) {return}
	defer sati.deinit(&ui)

	if !testing.expect(t, mock.send_preferred_scale(comp, scale_120), "send preferred_scale") {return}
	_, sent := mock.send_complete_configure(comp, 10, 10)
	if !testing.expect(t, sent, "send configure 10x10") {return}

	w, h, _, _ := pump_until_buffer(comp, &ui, exp_w, exp_h, t)
	testing.expect_value(t, w, exp_w)
	testing.expect_value(t, h, exp_h)
}

// Qt tst_scaling::roundingPolicy / 1.125 - round down
@(test)
rounding_policy_1_125 :: proc(t: ^testing.T) {
	check_rounding(t, 135, 11, 11)
}

// Qt tst_scaling::roundingPolicy / 1.25 - round up
@(test)
rounding_policy_1_25 :: proc(t: ^testing.T) {
	check_rounding(t, 150, 13, 13)
}

// Qt tst_scaling::roundingPolicy / 1.5 - don't round
@(test)
rounding_policy_1_5 :: proc(t: ^testing.T) {
	check_rounding(t, 180, 15, 15)
}

}
