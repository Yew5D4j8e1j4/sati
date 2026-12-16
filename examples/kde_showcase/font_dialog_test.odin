package main

import "core:testing"

@(test)
font_dialog_measured_columns :: proc(t: ^testing.T) {
	testing.expect(t, font_dialog_columns(353) == [3]f32{155, 83, 83})
	testing.expect(t, font_dialog_columns(500) == [3]f32{236, 149, 83})
	testing.expect(t, font_dialog_columns(720) == [3]f32{363, 229, 96})
}

@(test)
font_dialog_intermediate_sizes :: proc(t: ^testing.T) {
	testing.expect(t, font_dialog_points("") == 10)
	testing.expect(t, font_dialog_points("0") == 10)
	testing.expect(t, font_dialog_points("072") == 72)
	testing.expect(t, font_dialog_points("512") == 512)
	testing.expect(t, font_dialog_points("513") == 513)
	testing.expect(t, font_dialog_points("999") == 999)
}
