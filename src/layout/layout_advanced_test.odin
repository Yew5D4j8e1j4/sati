#+build !js
package layout

import "core:testing"

@(test)
flex_wrap_breaks_lines_and_computes_wrapped_height :: proc(t: ^testing.T) {
	// Root (0), Wrap container (1: width=220, gap=10, cross_gap=12), 4 children (each 80x30)
	// Row 0: child 2 (0..80) + gap 10 + child 3 (90..170) -> 170 <= 220 (child 4 would be 260 > 220)
	// Row 1: child 4 (0..80) + gap 10 + child 5 (90..170) at y = 30 + 12 = 42
	nodes := [6]Node{
		0 = {first_child = 1},
		1 = {
			parent      = 0,
			first_child = 2,
			rules       = {
				sizing    = {.X = {mode = .Fixed, value = 220}, .Y = {mode = .Fit}},
				direction = .X,
				wrap      = true,
				gap       = 10,
				cross_gap = 12,
			},
		},
		2 = {parent = 1, next_sibling = 3, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 30}}}},
		3 = {parent = 1, next_sibling = 4, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 30}}}},
		4 = {parent = 1, next_sibling = 5, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 30}}}},
		5 = {parent = 1, next_sibling = 0, rules = {sizing = {.X = {mode = .Fixed, value = 80}, .Y = {mode = .Fixed, value = 30}}}},
	}
	testing.expect(t, compute_layout(nodes[:], {.X = 400, .Y = 400}))
	testing.expect_value(t, nodes[1].geometry.bounds.height, f32(72)) // 30 + 12 + 30
	testing.expect_value(t, nodes[2].geometry.bounds.x, f32(0))
	testing.expect_value(t, nodes[2].geometry.bounds.y, f32(0))
	testing.expect_value(t, nodes[3].geometry.bounds.x, f32(90))
	testing.expect_value(t, nodes[3].geometry.bounds.y, f32(0))
	testing.expect_value(t, nodes[4].geometry.bounds.x, f32(0))
	testing.expect_value(t, nodes[4].geometry.bounds.y, f32(42))
	testing.expect_value(t, nodes[5].geometry.bounds.x, f32(90))
	testing.expect_value(t, nodes[5].geometry.bounds.y, f32(42))
}

@(test)
grid_2d_fit_label_column_and_grow_control_column :: proc(t: ^testing.T) {
	// 2-column form grid (width=410, gap=10, cross_gap=8):
	// Col 0 = .Fit (widest label is 140px), Col 1 = .Auto_Grow (gets 410 - 10 - 140 = 260px)
	tracks := [2]Grid_Track{{mode = .Fit}, {mode = .Auto_Grow}}
	nodes := [6]Node{
		0 = {first_child = 1},
		1 = {
			parent      = 0,
			first_child = 2,
			rules       = {
				sizing       = {.X = {mode = .Fixed, value = 410}, .Y = {mode = .Fit}},
				grid_columns = 2,
				grid_tracks  = tracks[:],
				gap          = 10,
				cross_gap    = 8,
			},
		},
		2 = {parent = 1, next_sibling = 3, rules = {sizing = {.X = {mode = .Fixed, value = 60}, .Y = {mode = .Fixed, value = 24}}}},
		3 = {parent = 1, next_sibling = 4, rules = {sizing = {.X = {mode = .Grow}, .Y = {mode = .Fixed, value = 24}}}},
		4 = {parent = 1, next_sibling = 5, rules = {sizing = {.X = {mode = .Fixed, value = 140}, .Y = {mode = .Fixed, value = 32}}}},
		5 = {parent = 1, next_sibling = 0, rules = {sizing = {.X = {mode = .Grow}, .Y = {mode = .Fixed, value = 32}}}},
	}
	testing.expect(t, compute_layout(nodes[:], {.X = 500, .Y = 500}))
	testing.expect_value(t, nodes[1].geometry.bounds.height, f32(64)) // 24 + 8 + 32
	// Both controls start at x = 140 + 10 = 150 and have width 260
	testing.expect_value(t, nodes[3].geometry.bounds.x, f32(150))
	testing.expect_value(t, nodes[3].geometry.bounds.width, f32(260))
	testing.expect_value(t, nodes[5].geometry.bounds.x, f32(150))
	testing.expect_value(t, nodes[5].geometry.bounds.width, f32(260))
	testing.expect_value(t, nodes[5].geometry.bounds.y, f32(32)) // 24 + 8
}

@(test)
shrink_axis_prevents_wide_child_from_expanding_grow_column :: proc(t: ^testing.T) {
	// 300px row: [fixed 100] [grow + shrink .X containing 500px child] [fixed 100]
	// Middle column must stay 100px so right column stays at x=200!
	nodes := [6]Node{
		0 = {first_child = 1},
		1 = {parent = 0, first_child = 2, rules = {sizing = {.X = {mode = .Fixed, value = 300}, .Y = {mode = .Fixed, value = 50}}, direction = .X}},
		2 = {parent = 1, next_sibling = 3, rules = {sizing = {.X = {mode = .Fixed, value = 100}, .Y = {mode = .Fixed, value = 50}}}},
		3 = {parent = 1, next_sibling = 5, first_child = 4, rules = {sizing = {.X = {mode = .Grow}, .Y = {mode = .Fixed, value = 50}}, shrink = {.X}}},
		4 = {parent = 3, rules = {sizing = {.X = {mode = .Fixed, value = 500}, .Y = {mode = .Fixed, value = 50}}}},
		5 = {parent = 1, rules = {sizing = {.X = {mode = .Fixed, value = 100}, .Y = {mode = .Fixed, value = 50}}}},
	}
	testing.expect(t, compute_layout(nodes[:], {.X = 300, .Y = 50}))
	testing.expect_value(t, nodes[3].geometry.bounds.width, f32(100))
	testing.expect_value(t, nodes[5].geometry.bounds.x, f32(200))
}
