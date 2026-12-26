// Copyright (C) 2016 The Qt Company Ltd.
// SPDX-License-Identifier: GPL-3.0-only
// Cases adapted from Qt Base 6.12.1,
// tests/auto/widgets/kernel/qboxlayout/tst_qboxlayout.cpp.

package qboxlayout

import "core:fmt"
import "core:testing"
import sati "sati:."

Item_Descr :: struct {
	min_size:  f32,
	size_hint: f32,
	max_size:  f32, // <= 0 means unbounded
	expanding: bool,
	stretch:   f32,
	empty:     bool,
}

check_layout_engine :: proc(
	t: ^testing.T,
	items: []Item_Descr,
	container_width: f32,
	spacing: f32,
	expected_pos: []f32,
	expected_size: []f32,
) {
	ctx: sati.Context
	if !testing.expect_value(t, sati.init_headless(container_width, 100, ctx = &ctx), sati.Error.None) {return}
	defer sati.deinit(&ctx)

	if !testing.expect(t, sati.begin_frame(&ctx), "begin layout frame") {return}
	if sati.box({
		width            = sati.fixed(container_width),
		height           = sati.fixed(100),
		layout_direction = .LeftToRight,
		child_gap        = spacing,
	}, "row", &ctx) {
		for item, i in items {
			name := fmt.tprintf("item_%d", i)
			if item.empty {
				{sati.box({width = sati.fixed(0), height = sati.fixed(100)}, name, &ctx)}
				continue
			}
			w: sati.Axis_Sizing
			if item.stretch > 0 {
				w = sati.grow(min = item.min_size, max = item.max_size, weight = item.stretch)
			} else if item.expanding {
				w = sati.grow(min = item.min_size, max = item.max_size)
			} else if item.max_size > 0 && item.max_size <= item.size_hint {
				w = sati.fixed(item.max_size)
			} else {
				w = sati.grow(min = item.min_size, max = item.max_size)
			}
			{sati.box({width = w, height = sati.fixed(100)}, name, &ctx)}
		}
	}
	if !testing.expect(t, sati.end_frame(&ctx), "publish layout frame") {return}

	for i in 0..<len(items) {
		name := fmt.tprintf("item_%d", i)
		bounds, ok := sati.previous_bounds(sati.child_id("row", name, ctx = &ctx), &ctx)
		if !testing.expect(t, ok, name) {continue}
		testing.expect_value(t, bounds.x, expected_pos[i])
		testing.expect_value(t, bounds.width, expected_size[i])
	}
}

// Qt data tag: testLayoutEngine / Just one
@(test)
layout_engine_just_one :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, -1, false, 0, false}}
	pos := [?]f32{0}
	sz := [?]f32{200}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Two non-exp
@(test)
layout_engine_two_non_exp :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, -1, false, 0, false}, {0, 100, -1, false, 0, false}}
	pos := [?]f32{0, 200}
	sz := [?]f32{200, 200}
	check_layout_engine(t, items[:], 400, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Exp + non-exp
@(test)
layout_engine_exp_plus_non_exp :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, -1, true, 0, false}, {0, 100, -1, false, 0, false}}
	pos := [?]f32{0, 300}
	sz := [?]f32{300, 100}
	check_layout_engine(t, items[:], 400, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Stretch
@(test)
layout_engine_stretch :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, -1, false, 1, false}, {0, 100, -1, false, 2, false}}
	pos := [?]f32{0, 100}
	sz := [?]f32{100, 200}
	check_layout_engine(t, items[:], 300, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Spacing
@(test)
layout_engine_spacing :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, -1, false, 0, false}, {0, 100, -1, false, 0, false}}
	pos := [?]f32{0, 205}
	sz := [?]f32{195, 195}
	check_layout_engine(t, items[:], 400, 10, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Less than minimum
@(test)
layout_engine_less_than_minimum :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{100, 100, 100, false, 0, false}, {50, 100, 100, false, 0, false}}
	pos := [?]f32{0, 50}
	sz := [?]f32{50, 50}
	check_layout_engine(t, items[:], 100, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Less than sizehint
@(test)
layout_engine_less_than_sizehint :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{100, 200, 100, false, 0, false}, {50, 200, 100, false, 0, false}}
	pos := [?]f32{0, 100}
	sz := [?]f32{100, 100}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Too much space
@(test)
layout_engine_too_much_space :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{0, 100, 100, false, 0, false}, {0, 100, 100, false, 0, false}}
	pos := [?]f32{100, 300}
	sz := [?]f32{100, 100}
	check_layout_engine(t, items[:], 500, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Empty
@(test)
layout_engine_empty :: proc(t: ^testing.T) {
	items := [?]Item_Descr{
		{0, 100, 100, false, 0, false},
		{0, 0, -1, false, 0, true},
		{0, 100, 100, false, 0, false},
	}
	pos := [?]f32{100, 300, 300}
	sz := [?]f32{100, 0, 100}
	check_layout_engine(t, items[:], 500, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / QTBUG-33104
@(test)
layout_engine_qtbug_33104 :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{11, 75, 75, true, 0, false}, {75, 75, -1, false, 0, false}}
	pos := [?]f32{0, 75}
	sz := [?]f32{75, 125}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Expanding with maximumSize
@(test)
layout_engine_expanding_with_maximum_size :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{11, 75, 100, true, 0, false}, {75, 75, -1, false, 0, false}}
	pos := [?]f32{0, 100}
	sz := [?]f32{100, 100}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Stretch with maximumSize
@(test)
layout_engine_stretch_with_maximum_size :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{11, 75, 100, false, 1, false}, {75, 75, -1, false, 0, false}}
	pos := [?]f32{0, 100}
	sz := [?]f32{100, 100}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}

// Qt data tag: testLayoutEngine / Stretch with maximumSize last
@(test)
layout_engine_stretch_with_maximum_size_last :: proc(t: ^testing.T) {
	items := [?]Item_Descr{{75, 75, -1, false, 0, false}, {11, 75, 100, false, 1, false}}
	pos := [?]f32{0, 100}
	sz := [?]f32{100, 100}
	check_layout_engine(t, items[:], 200, 0, pos[:], sz[:])
}
