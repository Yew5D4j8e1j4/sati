package layout

import "core:testing"

@(test)
layout_package_measures_nodes_without_a_ui_frame :: proc(test: ^testing.T) {
	nodes: [2]Node
	nodes[0].first_child = 1
	nodes[1].rules.intrinsic = {size = {.X = 100, .Y = 0}, reflow_height = true}
	measure_height :: proc(_: ^Node, width: f32) -> (f32, bool) {
		return width / 2, true
	}
	if !testing.expect(test, solve(nodes[:], {.X = 48, .Y = 100}, measure_height), "standalone layout should complete") {return}
	testing.expect_value(test, nodes[1].geometry.bounds, Bounds{0, 0, 48, 24})
}
