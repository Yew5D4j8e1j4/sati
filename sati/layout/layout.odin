package layout

import "core:math"

Axis :: enum {X, Y}
Axis_Alignment :: enum {Start, Center, End, Space_Between}
Alignment :: struct {x, y: Axis_Alignment}
Sizing_Mode :: enum {Fit, Grow, Fixed, Percent}

Axis_Sizing :: struct {
	mode:     Sizing_Mode,
	min, max: f32,
	value:    f32,
}

Bounds :: struct {
	x, y, width, height: f32,
}

Intrinsic :: struct {
	size, minimum: [Axis]f32,
	reflow_height: bool,
}

Attachment :: struct {
	active:                           bool,
	target:                           int,
	target_alignment, node_alignment: Alignment,
	offset:                           [Axis]f32,
	clamp_to_viewport:                bool,
	flip_on_overflow:                 bool,
}

Layout_Rules :: struct {
	sizing:       [Axis]Axis_Sizing,
	direction:    Axis,
	alignment:    Alignment,
	start, end:   [Axis]f32,
	gap:          f32,
	overflow:     bit_set[Axis],
	child_offset: [Axis]f32,
	aspect_ratio: f32,
	attachment:   Attachment,
	intrinsic:    Intrinsic,
}

Layout_Result :: struct {
	bounds:       Bounds,
	content_size: [Axis]f32,
	origin, size, minimum: [Axis]f32,
	flow_child_count: int,
}

Node :: struct {
	parent, first_child, next_sibling: int,
	rules: Layout_Rules,
	geometry: Layout_Result,
}

// Node zero is the viewport. Parents and attachment targets precede their children.
compute_layout :: proc(elements: []$Element, viewport: [Axis]f32,
	measure_height: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) = nil,
) -> bool {
	if len(elements) == 0 {return false}
	for &element in elements {element.geometry = {}}
	for index in 1 ..< len(elements) {
		element := &elements[index]
		if element.rules.attachment.active {continue}
		elements[element.parent].geometry.flow_child_count += 1
	}

	for index := len(elements) - 1; index > 0; index -= 1 {
		element := &elements[index]
		rules := &element.rules
		measure_node(elements, index, .X)
		if rules.aspect_ratio > 0 && element.geometry.size[.X] == 0 && rules.sizing[.Y].mode == .Fixed {
			element.geometry.size[.X] = rules.sizing[.Y].value * rules.aspect_ratio
		}
	}
	size_axis(elements, .X, viewport[.X])

	for index := len(elements) - 1; index > 0; index -= 1 {
		element := &elements[index]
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
	}
	size_axis(elements, .Y, viewport[.Y])
	for &element, index in elements {
		if index != 0 && element.rules.aspect_ratio > 0 {
			element.geometry.size[.X] = element.geometry.size[.Y] * element.rules.aspect_ratio
		}
	}
	position_nodes(elements)
	return true
}

@(private)
constrained :: proc(value: f32, sizing: Axis_Sizing) -> f32 {
	switch sizing.mode {
	case .Fixed: return sizing.value
	case .Percent: return 0
	case .Fit, .Grow:
		limit := sizing.max > 0 ? sizing.max : math.F32_MAX
		return clamp(value, sizing.min, limit)
	}
	unreachable()
}

@(private)
measure_node :: proc(elements: []$Element, index: int, axis: Axis) {
	element := &elements[index]
	node := &element.rules
	result := &element.geometry
	padding := node.start[axis] + node.end[axis]
	gaps := node.direction == axis ? f32(max(result.flow_child_count - 1, 0)) * node.gap : 0
	natural, minimum := node.intrinsic.size[axis], node.intrinsic.minimum[axis]
	if result.flow_child_count != 0 {
		natural, minimum = gaps, gaps
		for child := flow_element(elements, element.first_child); child != 0; child = flow_element(elements, elements[child].next_sibling) {
			size, floor := elements[child].geometry.size[axis], elements[child].geometry.minimum[axis]
			if node.direction == axis {
				natural += size
				minimum += floor
			} else {
				natural = max(natural, size)
				minimum = max(minimum, floor)
			}
		}
	}
	if axis in node.overflow {minimum = 0}
	result.size[axis] = constrained(natural + padding, node.sizing[axis])
	result.minimum[axis] = constrained(minimum + padding, node.sizing[axis])
}

@(private)
size_axis :: proc(elements: []$Element, axis: Axis, viewport: f32) {
	elements[0].geometry.size[axis] = viewport
	for &element in elements {
		parent := &element.rules
		result := &element.geometry
		if attachment := parent.attachment; attachment.active {
			target_size := elements[attachment.target].geometry.size[axis]
			sizing := axis_sizing(parent, axis)
			switch sizing.mode {
			case .Grow: result.size[axis] = constrained(target_size, sizing)
			case .Percent: result.size[axis] = target_size * sizing.value
			case .Fit, .Fixed:
			}
		}
		if result.flow_child_count == 0 {continue}
		along_flow := parent.direction == axis
		available := max(result.size[axis] - parent.start[axis] - parent.end[axis], 0)
		if along_flow {available = max(available - f32(result.flow_child_count - 1) * parent.gap, 0)}
		content: f32
		first_child := flow_element(elements, element.first_child)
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
				case .Fit:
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
	case .Start, .Space_Between: return 0
	case .Center:                return space / 2
	case .End:                   return space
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
	}
	unreachable()
}

@(private)
aligned_offset :: proc(alignment: Alignment, axis: Axis, space: f32) -> f32 {
	return aligned_offset_axis(axis == .X ? alignment.x : alignment.y, space)
}

@(private)
attachment_axis_overflow :: proc(origin, size, viewport: f32) -> f32 {
	return max(-origin, 0) + max(origin + size - viewport, 0)
}

position_nodes :: proc(elements: []$Element) {
	viewport := elements[0].geometry.size
	for &element in elements {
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
		result.bounds = {result.origin[.X], result.origin[.Y], result.size[.X], result.size[.Y]}
		if result.flow_child_count == 0 {continue}
		main := node.direction
		cross: Axis = main == .X ? .Y : .X
		content: [Axis]f32
		content[main] = f32(result.flow_child_count - 1) * node.gap
		first_child := flow_element(elements, element.first_child)
		for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			content[main] += elements[child].geometry.size[main]
			content[cross] = max(content[cross], elements[child].geometry.size[cross])
		}
		result.content_size = content
		inner := result.size - node.start - node.end
		start := result.origin + node.start + node.child_offset
		main_align := main == .X ? node.alignment.x : node.alignment.y
		extra_gap: f32
		if main_align == .Space_Between && result.flow_child_count > 1 {
			extra_gap = max(inner[main] - content[main], 0) / f32(result.flow_child_count - 1)
		}
		cursor := start[main] + aligned_offset(node.alignment, main, max(inner[main] - content[main], 0))
		for child := first_child; child != 0; child = flow_element(elements, elements[child].next_sibling) {
			item := &elements[child].geometry
			item.origin[main] = cursor
			item.origin[cross] = start[cross] + aligned_offset(node.alignment, cross, inner[cross] - item.size[cross])
			cursor += item.size[main] + node.gap + extra_gap
		}
	}
}

flow_element :: proc(elements: []$Element, index: int) -> int {
	index := index
	for index != 0 && elements[index].rules.attachment.active {index = elements[index].next_sibling}
	return index
}
