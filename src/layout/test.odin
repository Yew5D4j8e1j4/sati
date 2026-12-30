#+build !js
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

@(test)
weighted_grow_and_space_between_contract :: proc(t: ^testing.T) {
	nodes := [3]Node{{first_child = 1}, {next_sibling = 2}, {}}
	a, b := &nodes[1], &nodes[2]
	a.rules.sizing[.X] = {mode = .Grow, value = 1}
	b.rules.sizing[.X] = {mode = .Grow, value = 2}
	testing.expect(t, compute_layout(nodes[:], {.X = 300, .Y = 40}))
	testing.expect_value(t, a.geometry.bounds.width, f32(100))
	testing.expect_value(t, b.geometry.bounds.width, f32(200))

	a.rules.sizing[.X].max = 60
	testing.expect(t, compute_layout(nodes[:], {.X = 300, .Y = 40}))
	testing.expect_value(t, a.geometry.bounds.width, f32(60))
	testing.expect_value(t, b.geometry.bounds.width, f32(240))

	sb := [4]Node{{first_child = 1}, {next_sibling = 2}, {next_sibling = 3}, {}}
	sb[0].rules.start[.X], sb[0].rules.end[.X] = 10, 10
	sb[0].rules.alignment.x = .Space_Between
	for i in 1 ..= 3 {
		sb[i].rules.sizing[.X] = {mode = .Fixed, value = 40}
		sb[i].rules.sizing[.Y] = {mode = .Fixed, value = 20}
	}
	testing.expect(t, compute_layout(sb[:], {.X = 300, .Y = 40}))
	testing.expect_value(t, sb[1].geometry.bounds.x, f32(10))
	testing.expect_value(t, sb[2].geometry.bounds.x, f32(130))
	testing.expect_value(t, sb[3].geometry.bounds.x, f32(250))
}

@(test)
floating_flip_and_clamp_contract :: proc(t: ^testing.T) {
	nodes := [4]Node{
		{first_child = 1, rules = {direction = .Y}},
		{next_sibling = 2, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 165}}}},
		{next_sibling = 3, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 30}}}},
		{rules = {
			sizing = {.X = {mode = .Fixed, value = 100}, .Y = {mode = .Fixed, value = 60}},
			attachment = {
				active            = true,
				target            = 2,
				target_alignment  = {x = .Start, y = .End},
				node_alignment    = {x = .Start, y = .Start},
				offset            = {.X = -10, .Y = 4},
				flip_on_overflow  = true,
				clamp_to_viewport = true,
			},
		}},
	}
	testing.expect(t, compute_layout(nodes[:], {.X = 200, .Y = 200}))
	testing.expect_value(t, nodes[3].geometry.bounds.x, f32(0))
	testing.expect_value(t, nodes[3].geometry.bounds.y, f32(101))
}
