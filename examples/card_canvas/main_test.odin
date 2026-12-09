package main

import "core:testing"
import "core:math"

@(test)
wheel_zoom_keeps_cursor_world_point_fixed :: proc(t: ^testing.T) {
	cam := Camera{center_x=8_000_000_000, center_y=-7_000_000_000, fraction_x=0.37, fraction_y=0.82, cell_pixels=120, target_log_pixels=math.ln(120.0)}
	before := world_at(cam, 273, 611, 1440, 900)
	target_zoom(&cam, 1440, 900, 2.5)
	after := world_at(cam, 273, 611, 1440, 900)
	if !testing.expect(t, before[0] == after[0] && before[1] == after[1]) { return }
	smooth_zoom(&cam, 273, 611, 1440, 900, 0.05)
	after = world_at(cam, 273, 611, 1440, 900)
	if !testing.expect(t, math.abs(before[0]-after[0]) < 0.00001) { return }
	if !testing.expect(t, math.abs(before[1]-after[1]) < 0.00001) { return }
	if !testing.expect(t, cam.fraction_x >= 0 && cam.fraction_x < 1 && cam.fraction_y >= 0 && cam.fraction_y < 1) { return }
	target_zoom(&cam, 1440, 900, -5)
	for _ in 0..<300 { smooth_zoom(&cam, 273, 611, 1440, 900, 0.016) }
	after = world_at(cam, 273, 611, 1440, 900)
	if !testing.expect(t, math.abs(before[0]-after[0]) < 0.00002) { return }
	if !testing.expect(t, math.abs(before[1]-after[1]) < 0.00002) { return }
}
