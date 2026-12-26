// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Native counterpart of Qt Base 6.12.1 tst_QLineEdit::noCursorBlinkWhenReadOnly.

package qlineedit_native

import "core:fmt"
import "core:testing"
import sati "sati:."

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	no_cursor_blink_when_read_only :: proc(t: ^testing.T) {
		ui: sati.Context
		options := sati.DEFAULT_WINDOW
		options.app_id = "org.sati.qt-tests.cursor-blink"
		options.fps = .OnDemand
		options.gpu = .CPU
		options.window_flags -= {.TRANSPARENT}

		err := sati.init("Sati Qt test: read-only cursor blink", 320, 140, options, ctx = &ui)
		if !testing.expect_value(t, err, sati.Error.None) {return}
		defer sati.deinit(&ui)

		value: [dynamic]u8
		defer delete(value)
		config := sati.DEFAULT_TEXT_INPUT

		Phase :: enum {Editable, Read_Only, Editable_Again}
		painted: [Phase]int
		phase := Phase.Editable
		phase_deadline: f64
		focus_deadline: f64
		// A single observation deadline per phase. This covers two 530 ms
		// Sati caret intervals and is separate from the editor's own wakeups.
		observation_seconds :: 1.25

		for sati.next_frame(&ui) {
			if !testing.expect(t, sati.begin_frame(&ui), "begin native frame") {return}
			now := sati.get_frame_time(&ui)
			if focus_deadline == 0 {focus_deadline = now + 4}

			window_focused := sati.is_window_focused(&ui)
			observing := phase_deadline != 0
			stop := observing && !window_focused || !observing && now >= focus_deadline
			checkpoint := observing && now >= phase_deadline
			finished := checkpoint && phase == .Editable_Again

			if checkpoint && !finished {
				phase = Phase(int(phase) + 1)
				config.read_only = phase == .Read_Only
				phase_deadline = now + observation_seconds
			}

			field := sati.text_input(&value, config, "editor", &ui)
			if !stop && !finished {
				if !observing && window_focused && field.focused {
					phase_deadline = now + observation_seconds
				}
				deadline := phase_deadline != 0 ? phase_deadline : focus_deadline
				sati.schedule_frame_in(f32(deadline - now), &ui)
			}
			if !testing.expect(t, sati.end_frame(&ui), "publish native frame") {return}

			if stop {
				testing.expect(t, false, "native window must gain and retain keyboard focus")
				return
			}
			if observing && !testing.expect(t, field.focused, "editor must retain keyboard focus") {
				return
			}
			if finished {
				fmt.printf("Native CPU pixel repaints: editable=%d read-only=%d editable-again=%d\n",
					painted[.Editable], painted[.Read_Only], painted[.Editable_Again])
				testing.expect(t, painted[.Editable] > 0, "editable caret must repaint")
				testing.expect_value(t, painted[.Read_Only], 0)
				testing.expect(t, painted[.Editable_Again] > 0, "caret repaint must resume")
				return
			}
			if !observing && window_focused && !field.focused {
				sati.set_focus("editor", ctx = &ui)
				sati.request_frame(&ui)
			}
			// Exclude the initial/transition and observation checkpoint frames.
			// Count actual CPU pixels submitted, not idle wakeups or no-damage frames.
			if observing && !checkpoint && sati.get_internal_stats(&ui).timings.cpu_output == .Pixels {
				painted[phase] += 1
			}
		}
		testing.expect(t, false, "native window closed before the observation completed")
	}
}
