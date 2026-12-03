package layout

import "core:math"

Axis :: enum {X, Y}
Alignment :: enum {Start, Center, End}
Sizing_Mode :: enum {Fit, Grow, Fixed, Percent}

Sizing :: struct {
	mode:     Sizing_Mode,
	min, max: f32,
	value:    f32,
}

Bounds :: struct {
	x, y, width, height: f32,
}

Intrinsic :: struct {
	size, minimum: [Axis]f32,
	reflow_height: proc(width: f32, data: rawptr) -> (height: f32, ok: bool),
	data:          rawptr,
}

Attachment :: struct {
	target: int,
	target_alignment, node_alignment: [Axis]Alignment,
	offset: [Axis]f32,
}

Node :: struct {
	parent:       int,
	size:         [Axis]Sizing,
	direction:    Axis,
	alignment:    [Axis]Alignment,
	start, end:   [Axis]f32,
	gap:          f32,
	overflow:     bit_set[Axis],
	child_offset: [Axis]f32,
	aspect_ratio: f32,
	attachment:   Maybe(Attachment),
	intrinsic:    Intrinsic,
}

Geometry :: struct {
	bounds:       Bounds,
	content_size: [Axis]f32,
	origin, size, minimum: [Axis]f32,
	first_child, last_child, next_sibling, child_count: int,
}

solve :: proc(nodes: []Node, geometry: []Geometry, viewport: [Axis]f32) -> bool {
	if len(nodes) == 0 || len(nodes) != len(geometry) {return false}
	for node, index in nodes {
		if index != 0 && (node.parent < 0 || node.parent >= index) {return false}
		if attachment, ok := node.attachment.?; ok {
			if attachment.target < 0 || attachment.target >= index {return false}
		}
	}
	for &result in geometry {result = {}}
	for index in 1 ..< len(nodes) {
		if nodes[index].attachment != nil {continue}
		parent := &geometry[nodes[index].parent]
		if parent.first_child == 0 {
			parent.first_child = index
		} else {
			geometry[parent.last_child].next_sibling = index
		}
		parent.last_child = index
		parent.child_count += 1
	}

	for index := len(nodes) - 1; index > 0; index -= 1 {
		node := nodes[index]
		measure_node(node, geometry, index, .X)
		if node.aspect_ratio > 0 && geometry[index].size[.X] == 0 && node.size[.Y].mode == .Fixed {
			geometry[index].size[.X] = node.size[.Y].value * node.aspect_ratio
		}
	}
	size_axis(nodes, geometry, .X, viewport[.X])

	for index := len(nodes) - 1; index > 0; index -= 1 {
		node := nodes[index]
		measure_node(node, geometry, index, .Y)
		if reflow := node.intrinsic.reflow_height; reflow != nil {
			height, ok := reflow(geometry[index].size[.X], node.intrinsic.data)
			if !ok {return false}
			geometry[index].size[.Y] = constrained(height, node.size[.Y])
		}
		if node.aspect_ratio > 0 {
			item := &geometry[index]
			item.size[.Y] = item.size[.X] / node.aspect_ratio
			item.minimum[.Y] = min(item.minimum[.Y], item.size[.Y])
		}
	}
	size_axis(nodes, geometry, .Y, viewport[.Y])
	for node, index in nodes {
		if index != 0 && node.aspect_ratio > 0 {
			geometry[index].size[.X] = geometry[index].size[.Y] * node.aspect_ratio
		}
	}
	position_nodes(nodes, geometry)
	return true
}

@(private)
constrained :: proc(value: f32, sizing: Sizing) -> f32 {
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
measure_node :: proc(node: Node, geometry: []Geometry, index: int, axis: Axis) {
	result := &geometry[index]
	padding := node.start[axis] + node.end[axis]
	gaps := node.direction == axis ? f32(max(result.child_count - 1, 0)) * node.gap : 0
	natural, minimum := node.intrinsic.size[axis], node.intrinsic.minimum[axis]
	if result.child_count != 0 {
		natural, minimum = gaps, gaps
		for child := result.first_child; child != 0; child = geometry[child].next_sibling {
			size, floor := geometry[child].size[axis], geometry[child].minimum[axis]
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
	result.size[axis] = constrained(natural + padding, node.size[axis])
	result.minimum[axis] = constrained(minimum + padding, node.size[axis])
}

@(private)
size_axis :: proc(nodes: []Node, geometry: []Geometry, axis: Axis, viewport: f32) {
	geometry[0].size[axis] = viewport
	for parent, index in nodes {
		result := &geometry[index]
		if attachment, ok := parent.attachment.?; ok {
			target_size := geometry[attachment.target].size[axis]
			sizing := axis_sizing(parent, axis)
			switch sizing.mode {
			case .Grow: result.size[axis] = constrained(target_size, sizing)
			case .Percent: result.size[axis] = target_size * sizing.value
			case .Fit, .Fixed:
			}
		}
		if result.child_count == 0 {continue}
		along_flow := parent.direction == axis
		available := max(result.size[axis] - parent.start[axis] - parent.end[axis], 0)
		if along_flow {available = max(available - f32(result.child_count - 1) * parent.gap, 0)}
		content: f32
		for child := result.first_child; child != 0; child = geometry[child].next_sibling {
			sizing := nodes[child].size[axis]
			size := &geometry[child].size[axis]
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
				distribute(nodes, geometry, result.first_child, axis, spare)
			}
		} else {
			if axis in parent.overflow {available = max(available, content)}
			for child := result.first_child; child != 0; child = geometry[child].next_sibling {
				sizing := axis_sizing(nodes[child], axis)
				switch sizing.mode {
				case .Grow:
					item := &geometry[child]
					item.size[axis] = max(item.minimum[axis], constrained(available, sizing))
				case .Fit:
					item := &geometry[child]
					item.size[axis] = max(item.minimum[axis], min(item.size[axis], available))
				case .Percent, .Fixed:
				}
			}
		}
	}
}

@(private)
axis_sizing :: proc(node: Node, axis: Axis) -> Sizing {
	sizing := node.size[axis]
	if axis == .Y && node.aspect_ratio > 0 && sizing.mode == .Grow {
		sizing.mode = .Fit
	}
	return sizing
}

@(private)
distribute :: proc(nodes: []Node, geometry: []Geometry, first: int, axis: Axis, spare: f32) {
	epsilon :: f32(0.0001)
	growing := spare > 0
	direction: f32 = growing ? 1 : -1
	remaining := abs(spare)
	for remaining > epsilon {
		level: f32 = math.F32_MAX
		next_level: f32 = math.F32_MAX
		count := 0
		for child := first; child != 0; child = geometry[child].next_sibling {
			item := &geometry[child]
			size, room := distribution_room(axis_sizing(nodes[child], axis), item, axis, growing)
			if room <= epsilon {continue}
			if size < level {
				next_level = level
				level = size
				count = 1
			} else if size == level {
				count += 1
			} else {
				next_level = min(next_level, size)
			}
		}
		if count == 0 {break}
		step := min(remaining / f32(count), next_level - level)
		applied: f32
		for child := first; child != 0; child = geometry[child].next_sibling {
			item := &geometry[child]
			size, room := distribution_room(axis_sizing(nodes[child], axis), item, axis, growing)
			if size != level || room <= epsilon {continue}
			before := item.size[axis]
			item.size[axis] += direction * min(step, room)
			applied += abs(item.size[axis] - before)
		}
		if applied == 0 {break}
		remaining -= applied
	}
}

@(private)
distribution_room :: proc(sizing: Sizing, item: ^Geometry, axis: Axis, growing: bool) -> (level, room: f32) {
	size := item.size[axis]
	if growing {
		if sizing.mode != .Grow {return size, 0}
		limit := sizing.max > 0 ? sizing.max : math.F32_MAX
		return size, limit - size
	}
	if sizing.mode != .Grow && sizing.mode != .Fit {return -size, 0}
	return -size, size - item.minimum[axis]
}

@(private)
aligned_offset :: proc(alignment: Alignment, space: f32) -> f32 {
	switch alignment {
	case .Start: return 0
	case .Center: return space / 2
	case .End: return space
	}
	unreachable()
}

position_nodes :: proc(nodes: []Node, geometry: []Geometry) {
	for node, index in nodes {
		result := &geometry[index]
		if attachment, ok := node.attachment.?; ok {
			target := &geometry[attachment.target]
			for axis in Axis {
				result.origin[axis] = target.origin[axis] + attachment.offset[axis] +
					aligned_offset(attachment.target_alignment[axis], target.size[axis]) -
					aligned_offset(attachment.node_alignment[axis], result.size[axis])
			}
		}
		result.bounds = {result.origin[.X], result.origin[.Y], result.size[.X], result.size[.Y]}
		if result.child_count == 0 {continue}
		main := node.direction
		cross: Axis = main == .X ? .Y : .X
		content: [Axis]f32
		content[main] = f32(result.child_count - 1) * node.gap
		for child := result.first_child; child != 0; child = geometry[child].next_sibling {
			content[main] += geometry[child].size[main]
			content[cross] = max(content[cross], geometry[child].size[cross])
		}
		result.content_size = content
		inner := result.size - node.start - node.end
		start := result.origin + node.start + node.child_offset
		cursor := start[main] + aligned_offset(node.alignment[main], max(inner[main] - content[main], 0))
		for child := result.first_child; child != 0; child = geometry[child].next_sibling {
			item := &geometry[child]
			item.origin[main] = cursor
			item.origin[cross] = start[cross] + aligned_offset(node.alignment[cross], inner[cross] - item.size[cross])
			cursor += item.size[main] + node.gap
		}
	}
}
