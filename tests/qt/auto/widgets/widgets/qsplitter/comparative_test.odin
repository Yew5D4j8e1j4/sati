package qsplitter

import "core:testing"
import sati "sati:."
import "sati:platform"

// Comparative probe, not a tst_QSplitter port. Qt 6.12.1 offscreen with two
// plain widgets, 408x100 and an 8px handle, starts with 200/200 pane widths.
// This checks committed pane/handle geometry and change count, not the
// appearance or placement of Qt's preview widget.
@(test)
comparative_live_resize :: proc(t: ^testing.T) {
	check_pointer_resize(.Live, [3]f32{220, 240, 240}, [3]int{1, 2, 2}, t)
}

@(test)
comparative_rubber_band_resize :: proc(t: ^testing.T) {
	check_pointer_resize(.Rubber_Band, [3]f32{200, 200, 240}, [3]int{0, 0, 1}, t)
}

check_pointer_resize :: proc(mode: sati.Splitter_Resize_Mode, positions: [3]f32, changes: [3]int, t: ^testing.T) {
	app := Splitter_Fixture{mode = mode}
	if !open_splitter_test(&app, t) {return}
	defer sati.deinit(&app.ui)
	expect_splitter(&app, 200, 0, t)

	x, y, ok := divider_center(&app, t)
	if !ok {return}
	down := platform.Event_Pointer_Button{x = x, y = y, button = .Left, pressed = true, clicks = 1}
	if !splitter_event(&app, down, t) {return}
	expect_splitter(&app, 200, 0, t)

	deltas := [2]f32{20, 40}
	for delta, i in deltas {
		if !splitter_event(&app, platform.Event_Pointer_Move{x = x + delta, y = y, left_down = true}, t) {return}
		expect_splitter(&app, positions[i], changes[i], t)
	}

	up := platform.Event_Pointer_Button{x = x + 40, y = y, button = .Left, clicks = 1}
	if !splitter_event(&app, up, t) {return}
	expect_splitter(&app, positions[2], changes[2], t)
}
