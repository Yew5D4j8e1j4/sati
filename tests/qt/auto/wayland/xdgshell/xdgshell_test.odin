// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/xdgshell/tst_xdgshell.cpp.

package wayland_xdgshell

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

open_native_window :: proc(ui: ^sati.Context, w, h: i32, t: ^testing.T) -> bool {
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	return testing.expect_value(t, sati.init("Sati Wayland test", w, h, opts, ctx = ui), sati.Error.None)
}

pump_frame :: proc(ui: ^sati.Context, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(ui), "begin native frame") {return false}
	{sati.box({width = sati.grow(), height = sati.grow(), color = sati.RGBA{0.2, 0.2, 0.2, 1}}, "root", ui)}
	return testing.expect(t, sati.end_frame(ui), "end native frame")
}

// Qt tst_xdgshell::pongs
@(test)
pongs :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, 64, 48, t) {return}
	defer sati.deinit(&ui)

	serial := mock.next_serial(comp)
	if !testing.expect(t, mock.send_ping(comp, serial), "send xdg_wm_base.ping") {return}

	for _ in 0..<10 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if !pump_frame(&ui, t) {break}
		sync.mutex_lock(&comp.mu)
		got := len(comp.pong_serials) > 0
		sync.mutex_unlock(&comp.mu)
		if got {break}
	}

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	if testing.expect(t, len(comp.pong_serials) >= 1, "client replied with xdg_wm_base.pong") {
		testing.expect_value(t, comp.pong_serials[0], serial)
	}
}

// Qt tst_xdgshell::basicConfigure
@(test)
basic_configure :: proc(t: ^testing.T) {
	cfg := mock.DEFAULT_CONFIG
	cfg.auto_configure = true
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, 64, 48, t) {return}
	defer sati.deinit(&ui)

	for _ in 0..<10 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		_ = pump_frame(&ui, t)
		sync.mutex_lock(&comp.mu)
		st := comp.surfaces[comp.last_surface_id]
		done := len(comp.acked_serials) >= 1 && st != nil && st.buffer_commits >= 1
		sync.mutex_unlock(&comp.mu)
		if done {break}
	}

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect(t, comp.last_toplevel_id != 0, "xdg_toplevel created")
	testing.expect(t, len(comp.acked_serials) >= 1, "client acked initial configure")
	st := comp.surfaces[comp.last_surface_id]
	if testing.expect(t, st != nil && st.buffer_commits >= 1, "client committed a buffer") {
		testing.expect_value(t, st.committed_width, i32(64))
		testing.expect_value(t, st.committed_height, i32(48))
	}
}

// Qt tst_xdgshell::configureSize
@(test)
configure_size :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, 64, 48, t) {return}
	defer sati.deinit(&ui)

	for _ in 0..<5 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if pump_frame(&ui, t) {break}
	}

	serial, sent := mock.send_complete_configure(comp, 60, 40)
	if !testing.expect(t, sent, "send xdg_toplevel configure 60x40") {return}

	for _ in 0..<10 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		for _ in 0..<5 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if pump_frame(&ui, t) {break}
	}
		sync.mutex_lock(&comp.mu)
		acked := false
		for s in comp.acked_serials {
			if s == serial {acked = true; break}
		}
		st := comp.surfaces[comp.last_surface_id]
		resized := st != nil && st.committed_width == 60 && st.committed_height == 40
		sync.mutex_unlock(&comp.mu)
		if acked && resized {break}
	}

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	found_ack := false
	for s in comp.acked_serials {
		if s == serial {found_ack = true; break}
	}
	testing.expect(t, found_ack, "client acked 60x40 configure serial")
	st := comp.surfaces[comp.last_surface_id]
	if testing.expect(t, st != nil, "surface exists") {
		testing.expect_value(t, st.committed_width, i32(60))
		testing.expect_value(t, st.committed_height, i32(40))
	}
}

// Qt tst_xdgshell::configureBounds
@(test)
configure_bounds :: proc(t: ^testing.T) {
	comp, ok := mock.start()
	if !testing.expect(t, ok, "start mock wayland compositor") {return}
	defer mock.destroy(comp)

	ui: sati.Context
	if !open_native_window(&ui, 100, 80, t) {return}
	defer sati.deinit(&ui)

	if !testing.expect(t, mock.send_configure_bounds(comp, 50, 40), "send configure_bounds 50x40") {return}
	serial, sent := mock.send_complete_configure(comp, 0, 0)
	if !testing.expect(t, sent, "send configure 0x0") {return}

	for _ in 0..<10 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		_ = pump_frame(&ui, t)
		sync.mutex_lock(&comp.mu)
		st := comp.surfaces[comp.last_surface_id]
		done := st != nil && st.committed_width == 50 && st.committed_height == 40
		sync.mutex_unlock(&comp.mu)
		if done {break}
	}

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	found_ack := false
	for s in comp.acked_serials {
		if s == serial {found_ack = true; break}
	}
	testing.expect(t, found_ack, "client acked configure_bounds serial")
	st := comp.surfaces[comp.last_surface_id]
	if testing.expect(t, st != nil, "surface exists") {
		testing.expect_value(t, st.committed_width, i32(50))
		testing.expect_value(t, st.committed_height, i32(40))
	}
}

}
