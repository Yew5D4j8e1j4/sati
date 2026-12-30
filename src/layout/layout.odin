package layout

import "core:math"

Axis :: enum u8 {X, Y}
Axis_Alignment :: enum u8 {Start, Center, End, Space_Between, Baseline}
Alignment :: struct {x, y: Axis_Alignment}
Sizing_Mode :: enum u8 {Fit, Grow, Fixed, Percent, Intrinsic_Min, Intrinsic_Max}

Axis_Sizing :: struct {
	min, max: f32,
	value:    f32,
	mode:     Sizing_Mode,
}

Bounds :: struct {
	x, y, width, height: f32,
}

Intrinsic :: struct {
	size, minimum: [Axis]f32,
	baseline:      f32, // distance from element top to first typographic baseline (0 = synthesize from first child or bottom edge)
	reflow_height: bool,
}

Attachment :: struct {
	target:                           int,
	offset:                           [Axis]f32,
	target_alignment, node_alignment: Alignment,
	active:                           bool,
	clamp_to_viewport:                bool,
	flip_on_overflow:                 bool,
}

GRID_MAX_COLUMNS :: 8

Grid_Track_Mode :: enum u8 {
	Auto_Grow, // Default: 1fr equal flexible column
	Fit,       // Auto-fit widest child in this column (great for form labels)
	Fixed,     // Exact pixel width (track.value)
	Weight,    // Proportional fr weight (track.value)
}

Grid_Track :: struct {
	value: f32,
	mode:  Grid_Track_Mode,
}

Layout_Rules :: struct {
	grid_tracks:  []Grid_Track,
	attachment:   Attachment,
	sizing:       [Axis]Axis_Sizing,
	intrinsic:    Intrinsic,
	start, end:   [Axis]f32,
	child_offset: [Axis]f32,
	gap:          f32,
	cross_gap:    f32,
	aspect_ratio: f32,
	alignment:    Alignment,
	direction:    Axis,
	wrap:         bool,
	grid_columns: u8,
	overflow:     bit_set[Axis],
	shrink:       bit_set[Axis],
	sticky_top:   Maybe(f32),
}

Layout_Result :: struct {
	bounds:           Bounds,
	content_size:     [Axis]f32,
	origin, size, minimum: [Axis]f32,
	measured_size:    [Axis]f32,
	measured_minimum: [Axis]f32,
	flow_child_count: int,
}

layout_rules_same :: proc(a, b: ^Layout_Rules) -> (same_rules: bool, same_offset: bool) {
	if a.sizing != b.sizing ||
	   a.intrinsic != b.intrinsic ||
	   a.start != b.start ||
	   a.end != b.end ||
	   a.attachment != b.attachment ||
	   a.gap != b.gap ||
	   a.cross_gap != b.cross_gap ||
	   a.aspect_ratio != b.aspect_ratio ||
	   a.alignment != b.alignment ||
	   a.direction != b.direction ||
	   a.wrap != b.wrap ||
	   a.grid_columns != b.grid_columns ||
	   a.overflow != b.overflow ||
	   a.shrink != b.shrink ||
	   a.sticky_top != b.sticky_top ||
	   len(a.grid_tracks) != len(b.grid_tracks) {
		return false, false
	}
	for i in 0 ..< len(a.grid_tracks) {
		if a.grid_tracks[i] != b.grid_tracks[i] {return false, false}
	}
	return true, a.child_offset == b.child_offset
}

Node :: struct {
	parent, first_child, next_sibling: int,
	rules: Layout_Rules,
	geometry: Layout_Result,
}

// Node zero is the viewport. Parents and attachment targets precede their children.
compute_layout :: proc(elements: []$Element, viewport: [Axis]f32,
	measure_height: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) = nil,
	prev_elements: []Element = nil,
	reuse_match: []int = nil,
) -> bool {
	if len(elements) == 0 {return false}
	has_reuse := len(prev_elements) > 0 && len(reuse_match) == len(elements)
	for &element in elements {element.geometry = {}}
	for index in 1 ..< len(elements) {
		element := &elements[index]
		if element.rules.attachment.active {continue}
		elements[element.parent].geometry.flow_child_count += 1
	}

	for index := len(elements) - 1; index > 0; index -= 1 {
		element := &elements[index]
		if has_reuse && reuse_match[index] > 0 {
			pj := reuse_match[index]
			pg := &prev_elements[pj].geometry
			element.geometry.size[.X] = pg.measured_size[.X]
			element.geometry.minimum[.X] = pg.measured_minimum[.X]
			element.geometry.measured_size[.X] = pg.measured_size[.X]
			element.geometry.measured_minimum[.X] = pg.measured_minimum[.X]
			continue
		}
		rules := &element.rules
		measure_node(elements, index, .X)
		if rules.aspect_ratio > 0 && element.geometry.size[.X] == 0 && rules.sizing[.Y].mode == .Fixed {
			element.geometry.size[.X] = rules.sizing[.Y].value * rules.aspect_ratio
		}
		element.geometry.measured_size[.X] = element.geometry.size[.X]
		element.geometry.measured_minimum[.X] = element.geometry.minimum[.X]
	}
	size_axis(elements, .X, viewport[.X], prev_elements, reuse_match)

	for index := len(elements) - 1; index > 0; index -= 1 {
		element := &elements[index]
		if has_reuse && reuse_match[index] > 0 {
			pj := reuse_match[index]
			pg := &prev_elements[pj].geometry
			if element.geometry.size[.X] == pg.size[.X] {
				element.geometry.size[.Y] = pg.measured_size[.Y]
				element.geometry.minimum[.Y] = pg.measured_minimum[.Y]
				element.geometry.measured_size[.Y] = pg.measured_size[.Y]
				element.geometry.measured_minimum[.Y] = pg.measured_minimum[.Y]
				continue
			}
		}
		rules := &element.rules
		measure_node(elements, index, .Y)
		if rules.intrinsic.reflow_height {
			if measure_height == nil {return false}
			height, ok := measure_height(element, element.geometry.size[.X])
			if !ok {return false}
			element.geometry.size[.Y] = constrained(height, rules.sizing[.Y])
			// This is the height required at the assigned width. Shrinking
			// it back to one line would put the next sibling over the text.
			element.geometry.minimum[.Y] = element.geometry.size[.Y]
		}
		if rules.aspect_ratio > 0 {
			item := &element.geometry
			item.size[.Y] = item.size[.X] / rules.aspect_ratio
			item.minimum[.Y] = min(item.minimum[.Y], item.size[.Y])
		}
		element.geometry.measured_size[.Y] = element.geometry.size[.Y]
		element.geometry.measured_minimum[.Y] = element.geometry.minimum[.Y]
	}
	size_axis(elements, .Y, viewport[.Y], prev_elements, reuse_match)
	for &element, index in elements {
		if index != 0 && element.rules.aspect_ratio > 0 {
			element.geometry.size[.X] = element.geometry.size[.Y] * element.rules.aspect_ratio
		}
	}
	position_nodes(elements, prev_elements, reuse_match)
	return true
}

@(private)
constrained :: proc(value: f32, sizing: Axis_Sizing) -> f32 {
	switch sizing.mode {
	case .Fixed: return sizing.value
	case .Percent: return 0
	case .Fit, .Grow, .Intrinsic_Min, .Intrinsic_Max:
		limit := sizing.max > 0 ? sizing.max : math.F32_MAX
		return clamp(value, sizing.min, limit)
	}
	unreachable()
}

@(private)
effective_cross_gap :: proc(node: ^Layout_Rules) -> f32 {
	return node.cross_gap > 0 ? node.cross_gap : node.gap
}

@(private)
grid_resolve_col_widths :: proc(elements: []$Element, parent_idx: int, available_x: f32) -> (col_w: [GRID_MAX_COLUMNS]f32, cols: int) {
	element := &elements[parent_idx]
	node := &element.rules
	cols = clamp(int(node.grid_columns), 1, GRID_MAX_COLUMNS)
	col_max: [GRID_MAX_COLUMNS]f32
	ci := 0
	for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
		c := ci % cols
		col_max[c] = max(col_max[c], elements[child].geometry.size[.X])
		ci += 1
	}
	total_gap := f32(max(cols - 1, 0)) * node.gap
	rem := max(available_x - total_gap, 0)
	total_weight: f32 = 0
	for c in 0 ..< cols {
		tr := c < len(node.grid_tracks) ? node.grid_tracks[c] : Grid_Track{}
		switch tr.mode {
		case .Fixed:
			col_w[c] = max(tr.value, 0)
			rem = max(rem - col_w[c], 0)
		case .Fit:
			col_w[c] = col_max[c]
			rem = max(rem - col_w[c], 0)
		case .Auto_Grow:
			total_weight += 1.0
		case .Weight:
			total_weight += max(tr.value, 0.001)
		}
	}
	if total_weight > 0 {
		for c in 0 ..< cols {
			tr := c < len(node.grid_tracks) ? node.grid_tracks[c] : Grid_Track{}
			switch tr.mode {
			case .Auto_Grow:
				col_w[c] = rem * (1.0 / total_weight)
			case .Weight:
				col_w[c] = rem * (max(tr.value, 0.001) / total_weight)
			case .Fixed, .Fit:
			}
		}
	}
	return col_w, cols
}

@(private)
measure_node :: proc(elements: []$Element, index: int, axis: Axis) {
	element := &elements[index]
	node := &element.rules
	result := &element.geometry
	padding := node.start[axis] + node.end[axis]
	natural, minimum := node.intrinsic.size[axis], node.intrinsic.minimum[axis]

	if result.flow_child_count != 0 {
		if node.grid_columns > 0 {
			cols := clamp(int(node.grid_columns), 1, GRID_MAX_COLUMNS)
			if axis == .X {
				col_max: [GRID_MAX_COLUMNS]f32
				col_min: [GRID_MAX_COLUMNS]f32
				ci := 0
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					c := ci % cols
					col_max[c] = max(col_max[c], elements[child].geometry.size[.X])
					col_min[c] = max(col_min[c], elements[child].geometry.minimum[.X])
					ci += 1
				}
				gaps := f32(max(cols - 1, 0)) * node.gap
				natural, minimum = gaps, gaps
				for c in 0 ..< cols {
					tr := c < len(node.grid_tracks) ? node.grid_tracks[c] : Grid_Track{}
					if tr.mode == .Fixed {
						natural += max(tr.value, 0)
						minimum += max(tr.value, 0)
					} else {
						natural += col_max[c]
						minimum += col_min[c]
					}
				}
			} else {
				cgap := effective_cross_gap(node)
				use_baseline := node.alignment.y == .Baseline
				row_h: f32 = 0
				row_min: f32 = 0
				row_asc: f32 = 0
				row_desc: f32 = 0
				rows := 0
				natural, minimum = 0, 0
				ci := 0
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					c := ci % cols
					if c == 0 && ci > 0 {
						natural += use_baseline ? max(row_h, row_asc + row_desc) : row_h
						minimum += row_min
						rows += 1
						row_h, row_min, row_asc, row_desc = 0, 0, 0, 0
					}
					ch := elements[child].geometry.size[.Y]
					row_h = max(row_h, ch)
					row_min = max(row_min, elements[child].geometry.minimum[.Y])
					if use_baseline {
						b := element_baseline(elements, child)
						row_asc = max(row_asc, b)
						row_desc = max(row_desc, max(ch - b, 0))
					}
					ci += 1
				}
				if ci > 0 {
					natural += use_baseline ? max(row_h, row_asc + row_desc) : row_h
					minimum += row_min
					rows += 1
				}
				if rows > 1 {
					extra := f32(rows - 1) * cgap
					natural += extra
					minimum += extra
				}
			}
		} else if node.wrap && node.direction == .X {
			if axis == .X {
				gaps := f32(max(result.flow_child_count - 1, 0)) * node.gap
				natural, minimum = gaps, 0
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					natural += elements[child].geometry.size[.X]
					minimum = max(minimum, elements[child].geometry.minimum[.X])
				}
			} else {
				avail_x := max(result.size[.X] - node.start[.X] - node.end[.X], 0)
				cgap := effective_cross_gap(node)
				use_baseline := node.alignment.y == .Baseline
				line_x: f32 = 0
				line_h: f32 = 0
				line_min: f32 = 0
				line_asc: f32 = 0
				line_desc: f32 = 0
				lines := 0
				natural, minimum = 0, 0
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					cw := elements[child].geometry.size[.X]
					ch := elements[child].geometry.size[.Y]
					cm := elements[child].geometry.minimum[.Y]
					cb := use_baseline ? element_baseline(elements, child) : f32(0)
					if line_x > 0 && avail_x > 0 && line_x + node.gap + cw > avail_x + 0.01 {
						natural += use_baseline ? max(line_h, line_asc + line_desc) : line_h
						minimum += line_min
						lines += 1
						line_x, line_h, line_min = cw, ch, cm
						line_asc = cb
						line_desc = use_baseline ? max(ch - cb, 0) : 0
					} else {
						if line_x > 0 {line_x += node.gap}
						line_x += cw
						line_h = max(line_h, ch)
						line_min = max(line_min, cm)
						if use_baseline {
							line_asc = max(line_asc, cb)
							line_desc = max(line_desc, max(ch - cb, 0))
						}
					}
				}
				if line_h > 0 || line_x > 0 {
					natural += use_baseline ? max(line_h, line_asc + line_desc) : line_h
					minimum += line_min
					lines += 1
				}
				if lines > 1 {
					extra := f32(lines - 1) * cgap
					natural += extra
					minimum += extra
				}
			}
		} else {
			gaps := node.direction == axis ? f32(max(result.flow_child_count - 1, 0)) * node.gap : 0
			natural, minimum = gaps, gaps
			use_baseline := node.direction == .X && axis == .Y && node.alignment.y == .Baseline
			max_asc: f32 = 0
			max_desc: f32 = 0
			for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
				size, floor := elements[child].geometry.size[axis], elements[child].geometry.minimum[axis]
				if node.direction == axis {
					natural += size
					minimum += floor
				} else {
					natural = max(natural, size)
					minimum = max(minimum, floor)
					if use_baseline {
						cb := element_baseline(elements, child)
						max_asc = max(max_asc, cb)
						max_desc = max(max_desc, max(size - cb, 0))
					}
				}
			}
			if use_baseline {
				natural = max(natural, max_asc + max_desc)
			}
		}
	}
	if axis in node.overflow || axis in node.shrink {minimum = 0}
	if node.sizing[axis].mode == .Intrinsic_Min {
		result.size[axis] = constrained(minimum + padding, node.sizing[axis])
	} else {
		result.size[axis] = constrained(natural + padding, node.sizing[axis])
	}
	result.minimum[axis] = constrained(minimum + padding, node.sizing[axis])
}

@(private)
size_axis :: proc(elements: []$Element, axis: Axis, viewport: f32, prev_elements: []Element = nil, reuse_match: []int = nil) {
	has_reuse := len(prev_elements) > 0 && len(reuse_match) == len(elements)
	elements[0].geometry.size[axis] = viewport
	for &element, parent_idx in elements {
		parent := &element.rules
		result := &element.geometry
		if attachment := parent.attachment; attachment.active {
			target_size := elements[attachment.target].geometry.size[axis]
			sizing := axis_sizing(parent, axis)
			switch sizing.mode {
			case .Grow: result.size[axis] = constrained(target_size, sizing)
			case .Percent: result.size[axis] = target_size * sizing.value
			case .Fit, .Fixed, .Intrinsic_Min, .Intrinsic_Max:
			}
		}
		if result.flow_child_count == 0 {continue}
		if has_reuse && parent_idx > 0 && reuse_match[parent_idx] > 0 {
			pj := reuse_match[parent_idx]
			size_ok := result.size[axis] == prev_elements[pj].geometry.size[axis]
			if axis == .Y {
				size_ok = size_ok && result.size[.X] == prev_elements[pj].geometry.size[.X]
			}
			if size_ok {
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					cj := reuse_match[child]
					elements[child].geometry.size[axis] = prev_elements[cj].geometry.size[axis]
				}
				continue
			}
		}
		first_child := flow_element(elements, element.first_child)

		// 2D Grid child sizing
		if parent.grid_columns > 0 {
			if axis == .X {
				avail_x := max(result.size[.X] - parent.start[.X] - parent.end[.X], 0)
				col_w, cols := grid_resolve_col_widths(elements, parent_idx, avail_x)
				ci := 0
				for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
					cw := col_w[ci % cols]
					sizing := axis_sizing(&elements[child].rules, .X)
					item := &elements[child].geometry
					switch sizing.mode {
					case .Grow:    item.size[.X] = max(item.minimum[.X], constrained(cw, sizing))
					case .Percent: item.size[.X] = cw * sizing.value
					case .Fit, .Intrinsic_Min, .Intrinsic_Max: item.size[.X] = max(item.minimum[.X], min(item.size[.X], cw))
					case .Fixed:
					}
					ci += 1
				}
			} else {
				cols := clamp(int(parent.grid_columns), 1, GRID_MAX_COLUMNS)
				// Measure each row's max height and grow/clamp children within their row
				row_start := first_child
				for row_start != 0 {
					row_h: f32 = 0
					cur := row_start
					for _ in 0 ..< cols {
						if cur == 0 {break}
						row_h = max(row_h, elements[cur].geometry.size[.Y])
						cur = flow_element(elements, elements[cur].next_sibling)
					}
					next_row := cur
					cur = row_start
					for _ in 0 ..< cols {
						if cur == 0 {break}
						sizing := axis_sizing(&elements[cur].rules, .Y)
						item := &elements[cur].geometry
						if sizing.mode == .Grow {
							item.size[.Y] = max(item.minimum[.Y], constrained(row_h, sizing))
						}
						cur = flow_element(elements, elements[cur].next_sibling)
					}
					row_start = next_row
				}
			}
			continue
		}

		// Flex-wrap child sizing on .X: clamp each child to available row width without squishing siblings together
		if parent.wrap && parent.direction == .X {
			if axis == .X {
				avail_x := max(result.size[.X] - parent.start[.X] - parent.end[.X], 0)
				for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
					sizing := axis_sizing(&elements[child].rules, .X)
					item := &elements[child].geometry
					switch sizing.mode {
					case .Percent: item.size[.X] = avail_x * sizing.value
					case .Grow:    item.size[.X] = max(item.minimum[.X], constrained(avail_x, sizing))
					case .Fit, .Intrinsic_Min, .Intrinsic_Max: item.size[.X] = max(item.minimum[.X], min(item.size[.X], avail_x))
					case .Fixed:
					}
				}
			}
			continue
		}

		along_flow := parent.direction == axis
		available := max(result.size[axis] - parent.start[axis] - parent.end[axis], 0)
		if along_flow {available = max(available - f32(result.flow_child_count - 1) * parent.gap, 0)}
		content: f32
		for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			sizing := elements[child].rules.sizing[axis]
			size := &elements[child].geometry.size[axis]
			if sizing.mode == .Percent {size^ = available * sizing.value}
			if along_flow {
				content += size^
			} else {
				content = max(content, size^)
			}
		}
		if along_flow {
			spare := available - content
			if spare > 0 || (spare < 0 && axis not_in parent.overflow) {
				distribute(elements, first_child, axis, spare)
			}
		} else {
			if axis in parent.overflow {available = max(available, content)}
			for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
				sizing := axis_sizing(&elements[child].rules, axis)
				switch sizing.mode {
				case .Grow:
					item := &elements[child].geometry
					item.size[axis] = max(item.minimum[axis], constrained(available, sizing))
				case .Fit, .Intrinsic_Min, .Intrinsic_Max:
					item := &elements[child].geometry
					item.size[axis] = max(item.minimum[axis], min(item.size[axis], available))
				case .Percent, .Fixed:
				}
			}
		}
	}
}

@(private)
axis_sizing :: proc(node: ^Layout_Rules, axis: Axis) -> Axis_Sizing {
	sizing := node.sizing[axis]
	if axis == .Y && node.aspect_ratio > 0 && sizing.mode == .Grow {
		sizing.mode = .Fit
	}
	return sizing
}

@(private)
distribute :: proc(elements: []$Element, first: int, axis: Axis, spare: f32) {
	epsilon :: 0.0001
	level_eps :: 0.00001
	growing := spare > 0
	remaining := abs(spare)
	for remaining > epsilon {
		min_level: f32 = math.F32_MAX
		found := false
		for child := first; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			item := &elements[child].geometry
			lvl, room, _ := distribution_room(axis_sizing(&elements[child].rules, axis), item, axis, growing)
			if room <= epsilon {continue}
			min_level = min(min_level, lvl)
			found = true
		}
		if !found {break}

		next_level: f32 = math.F32_MAX
		min_room_level: f32 = math.F32_MAX
		weight_sum: f32
		for child := first; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			item := &elements[child].geometry
			lvl, room, weight := distribution_room(axis_sizing(&elements[child].rules, axis), item, axis, growing)
			if room <= epsilon {continue}
			if lvl <= min_level + level_eps {
				weight_sum += weight
				min_room_level = min(min_room_level, room / weight)
			} else {
				next_level = min(next_level, lvl)
			}
		}
		if weight_sum <= 0 {break}
		step_level := min(remaining / weight_sum, min(next_level - min_level, min_room_level))
		if step_level <= 0 {break}

		applied: f32
		for child := first; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			item := &elements[child].geometry
			lvl, room, weight := distribution_room(axis_sizing(&elements[child].rules, axis), item, axis, growing)
			if room <= epsilon || lvl > min_level + level_eps {continue}
			delta := min(step_level * weight, room)
			if growing {
				item.size[axis] += delta
			} else {
				item.size[axis] -= delta
			}
			applied += delta
		}
		if applied <= 0 {break}
		remaining -= applied
	}
}

@(private)
grow_weight :: proc(sizing: Axis_Sizing) -> f32 {
	return sizing.value > 0 ? sizing.value : 1
}

@(private)
distribution_room :: proc(sizing: Axis_Sizing, item: ^Layout_Result, axis: Axis, growing: bool) -> (level, room, weight: f32) {
	size := item.size[axis]
	if growing {
		if sizing.mode != .Grow {return size, 0, 0}
		w := grow_weight(sizing)
		limit := sizing.max > 0 ? sizing.max : math.F32_MAX
		return size / w, max(limit - size, 0), w
	}
	if sizing.mode != .Grow && sizing.mode != .Fit {return -size, 0, 1}
	return -size, max(size - item.minimum[axis], 0), 1
}

@(private)
aligned_offset_axis :: proc(align: Axis_Alignment, space: f32) -> f32 {
	switch align {
	case .Start, .Space_Between, .Baseline: return 0
	case .Center:                           return space / 2
	case .End:                              return space
	}
	unreachable()
}

@(private)
mirror_alignment :: proc(align: Axis_Alignment) -> Axis_Alignment {
	switch align {
	case .Start:         return .End
	case .End:           return .Start
	case .Center:        return .Center
	case .Space_Between: return .Space_Between
	case .Baseline:      return .Baseline
	}
	unreachable()
}

// Computes an element's first typographic baseline offset from its top edge.
// Follows CSS Flexbox first-baseline synthesis: explicit intrinsic baseline -> first flow child -> bottom edge.
element_baseline :: proc(elements: []$Element, index: int) -> f32 {
	if index <= 0 || index >= len(elements) {return 0}
	el := &elements[index]
	if el.rules.intrinsic.baseline > 0 {
		return el.rules.intrinsic.baseline
	}
	if el.geometry.flow_child_count > 0 {
		first := flow_element(elements, el.first_child)
		if first != 0 {
			return el.rules.start[.Y] + element_baseline(elements, first)
		}
	}
	return el.geometry.size[.Y]
}

@(private)
aligned_offset :: proc(alignment: Alignment, axis: Axis, space: f32) -> f32 {
	return aligned_offset_axis(axis == .X ? alignment.x : alignment.y, space)
}

@(private)
attachment_axis_overflow :: proc(origin, size, viewport: f32) -> f32 {
	return max(-origin, 0) + max(origin + size - viewport, 0)
}

position_nodes :: proc(elements: []$Element, prev_elements: []Element = nil, reuse_match: []int = nil) {
	has_reuse := len(prev_elements) > 0 && len(reuse_match) == len(elements)
	viewport := elements[0].geometry.size
	for &element, parent_idx in elements {
		node := &element.rules
		result := &element.geometry
		if attachment := node.attachment; attachment.active {
			target := &elements[attachment.target].geometry
			for axis in Axis {
				target_align := axis == .X ? attachment.target_alignment.x : attachment.target_alignment.y
				self_align := axis == .X ? attachment.node_alignment.x : attachment.node_alignment.y
				pos := target.origin[axis] + attachment.offset[axis] +
					aligned_offset_axis(target_align, target.size[axis]) -
					aligned_offset_axis(self_align, result.size[axis])
				if attachment.flip_on_overflow && (pos < 0 || pos + result.size[axis] > viewport[axis]) {
					alt := target.origin[axis] - attachment.offset[axis] +
						aligned_offset_axis(mirror_alignment(target_align), target.size[axis]) -
						aligned_offset_axis(mirror_alignment(self_align), result.size[axis])
					if attachment_axis_overflow(alt, result.size[axis], viewport[axis]) < attachment_axis_overflow(pos, result.size[axis], viewport[axis]) {
						pos = alt
					}
				}
				if attachment.clamp_to_viewport {
					pos = clamp(pos, 0, max(viewport[axis] - result.size[axis], 0))
				}
				result.origin[axis] = pos
			}
		}
		// Sticky section header pinning + next-sibling push-out physics.
		if sticky_offset, is_sticky := node.sticky_top.?; is_sticky && parent_idx > 0 {
			anc := element.parent
			for anc > 0 && (.Y not_in elements[anc].rules.overflow) {
				anc = elements[anc].parent
			}
			if anc > 0 {
				sc := &elements[anc]
				pin_y := sc.geometry.origin[.Y] + sc.rules.start[.Y] + sticky_offset
				pinned_y := max(result.origin[.Y], pin_y)
				// Find next sticky sibling for push-out limit.
				next_sticky := flow_element(elements, element.next_sibling)
				for next_sticky != 0 && elements[next_sticky].rules.sticky_top == nil {
					next_sticky = flow_element(elements, elements[next_sticky].next_sibling)
				}
				if next_sticky != 0 {
					limit_y := elements[next_sticky].geometry.origin[.Y] - result.size[.Y]
					pinned_y = min(pinned_y, limit_y)
				} else if element.parent != anc {
					p := &elements[element.parent]
					parent_bottom := p.geometry.origin[.Y] + p.geometry.size[.Y] - p.rules.end[.Y]
					pinned_y = min(pinned_y, parent_bottom - result.size[.Y])
				}
				result.origin[.Y] = pinned_y
			}
		}
		result.bounds = {result.origin[.X], result.origin[.Y], result.size[.X], result.size[.Y]}
		if result.flow_child_count == 0 {continue}
		if has_reuse && parent_idx > 0 && reuse_match[parent_idx] > 0 {
			pj := reuse_match[parent_idx]
			if result.size == prev_elements[pj].geometry.size {
				result.content_size = prev_elements[pj].geometry.content_size
				delta := result.origin - prev_elements[pj].geometry.origin
				for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
					cj := reuse_match[child]
					elements[child].geometry.origin = prev_elements[cj].geometry.origin + delta
				}
				continue
			}
		}
		inner := result.size - node.start - node.end
		start := result.origin + node.start + node.child_offset
		first_child := flow_element(elements, element.first_child)

		// 2D Grid positioning
		if node.grid_columns > 0 {
			col_w, cols := grid_resolve_col_widths(elements, parent_idx, max(inner[.X], 0))
			col_x: [GRID_MAX_COLUMNS]f32
			cx := start[.X]
			for c in 0 ..< cols {
				col_x[c] = cx
				cx += col_w[c] + node.gap
			}
			cgap := effective_cross_gap(node)
			cy := start[.Y]
			max_x: f32 = 0
			row_start := first_child
			use_baseline := node.alignment.y == .Baseline
			for row_start != 0 {
				row_h: f32 = 0
				row_base: f32 = 0
				row_desc: f32 = 0
				cur := row_start
				for _ in 0 ..< cols {
					if cur == 0 {break}
					ch := elements[cur].geometry.size[.Y]
					row_h = max(row_h, ch)
					if use_baseline {
						b := element_baseline(elements, cur)
						row_base = max(row_base, b)
						row_desc = max(row_desc, max(ch - b, 0))
					}
					cur = flow_element(elements, elements[cur].next_sibling)
				}
				if use_baseline {row_h = max(row_h, row_base + row_desc)}
				next_row := cur
				cur = row_start
				for c in 0 ..< cols {
					if cur == 0 {break}
					item := &elements[cur].geometry
					item.origin[.X] = col_x[c] + aligned_offset(node.alignment, .X, max(col_w[c] - item.size[.X], 0))
					if use_baseline {
						item.origin[.Y] = cy + (row_base - element_baseline(elements, cur))
					} else {
						item.origin[.Y] = cy + aligned_offset(node.alignment, .Y, max(row_h - item.size[.Y], 0))
					}
					max_x = max(max_x, (item.origin[.X] + item.size[.X]) - start[.X])
					cur = flow_element(elements, elements[cur].next_sibling)
				}
				cy += row_h + (next_row != 0 ? cgap : 0)
				row_start = next_row
			}
			result.content_size = {.X = max_x, .Y = cy - start[.Y]}
			continue
		}

		// Flex-wrap positioning (.X main axis, multi-row)
		if node.wrap && node.direction == .X {
			avail_x := max(inner[.X], 0)
			cgap := effective_cross_gap(node)
			use_baseline := node.alignment.y == .Baseline
			cy := start[.Y]
			max_line_w: f32 = 0
			line_start := first_child
			for line_start != 0 {
				line_w: f32 = 0
				line_h: f32 = 0
				line_base: f32 = 0
				line_desc: f32 = 0
				line_count := 0
				cur := line_start
				for cur != 0 {
					cw := elements[cur].geometry.size[.X]
					if line_count > 0 && avail_x > 0 && line_w + node.gap + cw > avail_x + 0.01 {
						break
					}
					if line_count > 0 {line_w += node.gap}
					line_w += cw
					ch := elements[cur].geometry.size[.Y]
					line_h = max(line_h, ch)
					if use_baseline {
						b := element_baseline(elements, cur)
						line_base = max(line_base, b)
						line_desc = max(line_desc, max(ch - b, 0))
					}
					line_count += 1
					cur = flow_element(elements, elements[cur].next_sibling)
				}
				if use_baseline {line_h = max(line_h, line_base + line_desc)}
				next_line := cur
				extra_gap: f32 = 0
				if node.alignment.x == .Space_Between && line_count > 1 {
					extra_gap = max(avail_x - line_w, 0) / f32(line_count - 1)
				}
				cx := start[.X] + aligned_offset(node.alignment, .X, max(avail_x - line_w, 0))
				cur = line_start
				for _ in 0 ..< line_count {
					item := &elements[cur].geometry
					item.origin[.X] = cx
					if use_baseline {
						item.origin[.Y] = cy + (line_base - element_baseline(elements, cur))
					} else {
						item.origin[.Y] = cy + aligned_offset(node.alignment, .Y, max(line_h - item.size[.Y], 0))
					}
					cx += item.size[.X] + node.gap + extra_gap
					cur = flow_element(elements, elements[cur].next_sibling)
				}
				max_line_w = max(max_line_w, line_w)
				cy += line_h + (next_line != 0 ? cgap : 0)
				line_start = next_line
			}
			result.content_size = {.X = max_line_w, .Y = cy - start[.Y]}
			continue
		}

		main := node.direction
		cross: Axis = main == .X ? .Y : .X
		use_baseline := main == .X && node.alignment.y == .Baseline
		content: [Axis]f32
		content[main] = f32(result.flow_child_count - 1) * node.gap
		row_base: f32 = 0
		row_desc: f32 = 0
		for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			content[main] += elements[child].geometry.size[main]
			content[cross] = max(content[cross], elements[child].geometry.size[cross])
			if use_baseline {
				b := element_baseline(elements, child)
				row_base = max(row_base, b)
				row_desc = max(row_desc, max(elements[child].geometry.size[.Y] - b, 0))
			}
		}
		if use_baseline {content[.Y] = max(content[.Y], row_base + row_desc)}
		result.content_size = content
		main_align := main == .X ? node.alignment.x : node.alignment.y
		extra_gap: f32
		if main_align == .Space_Between && result.flow_child_count > 1 {
			extra_gap = max(inner[main] - content[main], 0) / f32(result.flow_child_count - 1)
		}
		cursor := start[main] + aligned_offset(node.alignment, main, max(inner[main] - content[main], 0))
		for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			item := &elements[child].geometry
			item.origin[main] = cursor
			if use_baseline {
				item.origin[.Y] = start[.Y] + (row_base - element_baseline(elements, child))
			} else {
				item.origin[cross] = start[cross] + aligned_offset(node.alignment, cross, inner[cross] - item.size[cross])
			}
			cursor += item.size[main] + node.gap + extra_gap
		}
	}
}

flow_element :: proc(elements: []$Element, index: int) -> int {
	index := index
	for index != 0 && elements[index].rules.attachment.active {index = elements[index].next_sibling}
	return index
}
