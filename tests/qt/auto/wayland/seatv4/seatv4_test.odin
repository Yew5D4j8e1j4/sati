// Copyright (C) 2018 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/wayland/seatv4/tst_seatv4.cpp.

package wayland_seatv4

import "core:sync"
import "core:testing"
import sati "sati:."
import mock "../../../support/wayland"

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {

open_seatv4 :: proc(ui: ^sati.Context, t: ^testing.T) -> (^mock.Compositor, bool) {
	cfg := mock.DEFAULT_CONFIG
	cfg.seat_capabilities = 1 | 4
	cfg.seat_version = 4
	comp, ok := mock.start(cfg)
	if !testing.expect(t, ok, "start mock wayland compositor") {return nil, false}
	opts := sati.DEFAULT_WINDOW
	opts.app_id = "org.sati.qt-tests.wayland-seatv4"
	opts.fps = .OnDemand
	opts.gpu = .CPU
	opts.window_flags -= {.TRANSPARENT}
	if !testing.expect_value(t, sati.init("Sati Seat v4 test", 64, 64, opts, ctx = ui), sati.Error.None) {
		mock.destroy(comp)
		return nil, false
	}
	return comp, true
}

// Qt tst_seatv4::bindsToSeat
@(test)
binds_to_seat :: proc(t: ^testing.T) {
	ui: sati.Context
	comp, ok := open_seatv4(&ui, t)
	if !ok {return}
	defer mock.destroy(comp)
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.seat_binds, 1)
	testing.expect_value(t, comp.seat_bound_ver, u32(4))
}

// Qt tst_seatv4::createsPointer
@(test)
creates_pointer :: proc(t: ^testing.T) {
	ui: sati.Context
	comp, ok := open_seatv4(&ui, t)
	if !ok {return}
	defer mock.destroy(comp)
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.pointer_binds, 1)
}

// Qt tst_seatv4::createsTouch
@(test)
creates_touch :: proc(t: ^testing.T) {
	ui: sati.Context
	comp, ok := open_seatv4(&ui, t)
	if !ok {return}
	defer mock.destroy(comp)
	defer sati.deinit(&ui)

	sync.mutex_lock(&comp.mu)
	defer sync.mutex_unlock(&comp.mu)
	testing.expect_value(t, comp.touch_binds, 1)
}

// Qt tst_seatv4::singleTap
@(test)
single_tap :: proc(t: ^testing.T) {
	ui: sati.Context
	comp, ok := open_seatv4(&ui, t)
	if !ok {return}
	defer mock.destroy(comp)
	defer sati.deinit(&ui)

	clicked := 0
	for _ in 0..<4 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			if sati.button("Tap", {width = sati.fixed(64), height = sati.fixed(64)}, "btn", &ui) {clicked += 1}
			_ = sati.end_frame(&ui)
		}
	}

	if !testing.expect(t, mock.send_touch_down(comp, 1, 32, 32), "send wl_touch.down") {return}
	for _ in 0..<4 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			if sati.button("Tap", {width = sati.fixed(64), height = sati.fixed(64)}, "btn", &ui) {clicked += 1}
			_ = sati.end_frame(&ui)
		}
	}
	if !testing.expect(t, mock.send_touch_up(comp, 1), "send wl_touch.up") {return}
	for _ in 0..<4 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			if sati.button("Tap", {width = sati.fixed(64), height = sati.fixed(64)}, "btn", &ui) {clicked += 1}
			_ = sati.end_frame(&ui)
		}
		if clicked >= 1 {break}
	}
	testing.expect_value(t, clicked, 1)
}

// Qt tst_seatv4::cancelTouch
@(test)
cancel_touch :: proc(t: ^testing.T) {
	ui: sati.Context
	comp, ok := open_seatv4(&ui, t)
	if !ok {return}
	defer mock.destroy(comp)
	defer sati.deinit(&ui)

	clicked := 0
	for _ in 0..<3 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			if sati.button("Tap", {width = sati.fixed(64), height = sati.fixed(64)}, "btn", &ui) {clicked += 1}
			_ = sati.end_frame(&ui)
		}
	}
	if !testing.expect(t, mock.send_touch_down(comp, 1, 32, 32), "send wl_touch.down") {return}
	if !testing.expect(t, mock.send_touch_cancel(comp), "send wl_touch.cancel") {return}
	for _ in 0..<4 {
		sati.request_frame(&ui)
		if !sati.next_frame(&ui) {break}
		if sati.begin_frame(&ui) {
			if sati.button("Tap", {width = sati.fixed(64), height = sati.fixed(64)}, "btn", &ui) {clicked += 1}
			_ = sati.end_frame(&ui)
		}
	}
	testing.expect_value(t, clicked, 0)
}

}
