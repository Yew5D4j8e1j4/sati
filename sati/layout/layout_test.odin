package layout

import "core:testing"

@(test)
row_sizing_contract :: proc(t: ^testing.T) {
	nodes := [3]Node{{first_child = 1}, {next_sibling = 2}, {}}
	left, right := &nodes[1], &nodes[2]
	left.rules.intrinsic.size[.X] = 80
	right.rules.intrinsic.size[.X] = 20
	left.rules.sizing[.X].mode = .Grow
	right.rules.sizing[.X].mode = .Grow
	testing.expect(t, compute_layout(nodes[:], {.X = 200, .Y = 30}))
	testing.expect_value(t, left.geometry.bounds.width, f32(100))
	testing.expect_value(t, right.geometry.bounds.width, f32(100))

	left.rules.sizing[.X].max = 90
	testing.expect(t, compute_layout(nodes[:], {.X = 200, .Y = 30}))
	testing.expect_value(t, left.geometry.bounds.width, f32(90))
	testing.expect_value(t, right.geometry.bounds.width, f32(110))

	nodes[0].rules.start[.X], nodes[0].rules.end[.X], nodes[0].rules.gap = 10, 10, 20
	left.rules.sizing[.X] = {mode = .Percent, value = 0.5}
	right.rules.sizing[.X] = left.rules.sizing[.X]
	testing.expect(t, compute_layout(nodes[:], {.X = 220, .Y = 30}))
	testing.expect_value(t, left.geometry.bounds.width, f32(90))
	testing.expect_value(t, right.geometry.bounds.x, f32(120))
	testing.expect_value(t, right.geometry.bounds.width, f32(90))

	nodes[0].rules = {}
	left.rules.sizing[.X] = {mode = .Fixed, value = 60}
	right.rules.sizing[.X] = left.rules.sizing[.X]
	testing.expect(t, compute_layout(nodes[:], {.X = 100, .Y = 30}))
	testing.expect_value(t, right.geometry.bounds.x, f32(60))
	testing.expect_value(t, nodes[0].geometry.content_size[.X], f32(120))
}
