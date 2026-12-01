package sati

import "core:math"
import "core:mem"
import "core:slice"

Path_Operation :: enum { Move, Line, Quadratic, Cubic, Close }

Path_Command :: struct {
	operation: Path_Operation,
	end, control, control_end: [2]f32,
}

Path_Fill_Rule :: enum { Non_Zero, Even_Odd }
Path_Join :: enum { Miter, Bevel, Round }
Path_Cap :: enum { Butt, Square, Round }

Path_Stroke :: struct {
	color: Color,
	width: f32,
	join: Path_Join,
	cap: Path_Cap,
	miter_limit: f32,
}

Draw_Path :: struct {
	commands: []Path_Command,
	fill: Color,
	fill_rule: Path_Fill_Rule,
	stroke: Path_Stroke,
}

Draw_Triangles :: struct {
	triangles: [][3][2]f32,
	color: Color,
}

@(private)
Path_Contour :: struct {
	points: [][2]f64,
	closed: bool,
}

@(private)
Path_Edge :: struct {
	low, high: [2]f64,
	slope: f64,
	winding: int,
}

@(private)
Path_Crossing :: struct {
	x, left, right: f64,
	winding: int,
}

@(private)
path_coordinate_valid :: proc(value: f32) -> bool {
	return !math.is_nan(value) && !math.is_inf(value)
}

@(private)
path_point :: proc(point: [2]f32) -> [2]f64 {
	return {f64(point.x), f64(point.y)}
}

@(private)
path_dot :: proc(a, b: [2]f64) -> f64 {
	return a.x * b.x + a.y * b.y
}

@(private)
path_cross :: proc(a, b: [2]f64) -> f64 {
	return a.x * b.y - a.y * b.x
}

@(private)
path_distance_squared :: proc(point, a, b: [2]f64) -> f64 {
	delta := b - a
	length := path_dot(delta, delta)
	projection := length == 0 ? 0 : clamp(path_dot(point - a, delta) / length, 0, 1)
	distance := point - (a + projection * delta)
	return path_dot(distance, distance)
}

@(private)
path_curve_flatten :: proc(points: ^[dynamic][2]f64, p0, p1, p2, p3: [2]f64, tolerance_squared: f64) -> bool {
	if path_distance_squared(p1, p0, p3) <= tolerance_squared &&
	   path_distance_squared(p2, p0, p3) <= tolerance_squared {
		if len(points^) > 0 && points^[len(points^) - 1] == p3 {return true}
		_, err := append(points, p3)
		return err == nil
	}
	a, b, c := (p0 + p1) * 0.5, (p1 + p2) * 0.5, (p2 + p3) * 0.5
	d, e := (a + b) * 0.5, (b + c) * 0.5
	f := (d + e) * 0.5
	if (p1 == a && p2 == d && p3 == f) || (p0 == f && p1 == e && p2 == c) {
		if len(points^) > 0 && points^[len(points^) - 1] == p3 {return true}
		_, err := append(points, p3)
		return err == nil
	}
	return path_curve_flatten(points, p0, a, d, f, tolerance_squared) &&
	       path_curve_flatten(points, f, e, c, p3, tolerance_squared)
}

@(private)
path_edge_append :: proc(edges: ^[dynamic]Path_Edge, a, b: [2]f64) -> bool {
	if a.y == b.y {return true}
	direction := a.y < b.y
	low, high := a, b
	if !direction {low, high = b, a}
	_, err := append(edges, Path_Edge{low, high, (high.x - low.x) / (high.y - low.y), direction ? 1 : -1})
	return err == nil
}

@(private)
path_edges_polygon :: proc(edges: ^[dynamic]Path_Edge, points: [][2]f64, orient: bool) -> bool {
	if len(points) < 3 {return true}
	reverse := false
	if orient {
		area: f64
		previous := points[len(points) - 1]
		for next in points {
			area += path_cross(previous - points[0], next - points[0])
			previous = next
		}
		reverse = area < 0
	}
	previous := points[len(points) - 1]
	for next in points {
		a, b := previous, next
		if reverse {a, b = b, a}
		if !path_edge_append(edges, a, b) {return false}
		previous = next
	}
	return true
}

@(private)
path_disk :: proc(edges: ^[dynamic]Path_Edge, center: [2]f64, radius, tolerance: f64) -> bool {
	angle := 4 * math.asin(math.sqrt(min(tolerance / (2 * radius), 0.5)))
	segments := max(math.ceil(2 * math.PI / angle), 4)
	if segments >= f64(max(int)) {return false}
	previous := center + [2]f64{radius, 0}
	for index in 1 ..= int(segments) {
		theta := 2 * math.PI * f64(index) / segments
		next := center + radius * [2]f64{math.cos(theta), math.sin(theta)}
		if index == int(segments) {next = center + [2]f64{radius, 0}}
		if !path_edge_append(edges, previous, next) {return false}
		previous = next
	}
	return true
}

@(private)
path_stroke_edges :: proc(edges: ^[dynamic]Path_Edge, contour: Path_Contour, stroke: Path_Stroke, tolerance: f64) -> bool {
	points := contour.points
	count := len(points)
	if count < 2 {return true}
	closed := contour.closed
	if closed && points[0] == points[count - 1] {count -= 1}
	if count < 2 {return true}
	radius := f64(stroke.width) * 0.5
	miter_limit := stroke.miter_limit == 0 ? f64(4) : max(f64(stroke.miter_limit), 1)
	segment_count := closed ? count : count - 1
	direction_previous: [2]f64
	for index in 0 ..< segment_count {
		from, to := points[index], points[(index + 1) % count]
		direction := to - from
		length := math.sqrt(path_dot(direction, direction))
		if length == 0 {continue}
		direction /= length
		if closed && index == 0 {
			delta := from - points[count - 1]
			direction_previous = delta / math.sqrt(path_dot(delta, delta))
		}
		normal := [2]f64{-direction.y, direction.x} * radius
		if index != 0 || closed {
			if stroke.join == .Round {
				if !path_disk(edges, from, radius, tolerance) {return false}
			} else {
				turn := path_cross(direction_previous, direction)
				if turn != 0 {
					sign := turn > 0 ? f64(-1) : f64(1)
					before := from + [2]f64{-direction_previous.y, direction_previous.x} * (radius * sign)
					after := from + normal * sign
					polygon := [4][2]f64{from, before, after, from}
					size := 3
					if stroke.join == .Miter {
						tip := before + direction_previous * (path_cross(after - before, direction) / turn)
						if path_dot(tip - from, tip - from) <= radius * radius * miter_limit * miter_limit {
							polygon[2], polygon[3] = tip, after
							size = 4
						}
					}
					if !path_edges_polygon(edges, polygon[:size], true) {return false}
				}
			}
		}
		if !closed {
			if stroke.cap == .Round {
				if index == 0 && !path_disk(edges, from, radius, tolerance) {return false}
				if index == segment_count - 1 && !path_disk(edges, to, radius, tolerance) {return false}
			} else if stroke.cap == .Square {
				if index == 0 {from -= direction * radius}
				if index == segment_count - 1 {to += direction * radius}
			}
		}
		polygon := [4][2]f64{from - normal, to - normal, to + normal, from + normal}
		if !path_edges_polygon(edges, polygon[:], true) {return false}
		direction_previous = direction
	}
	return true
}

@(private)
path_tessellate :: proc(edges: []Path_Edge, rule: Path_Fill_Rule, allocator: mem.Allocator) -> ([][3][2]f32, bool) {
	if len(edges) == 0 {return nil, true}
	levels: [dynamic]f64
	levels.allocator = allocator
	crossings: [dynamic]Path_Crossing
	crossings.allocator = allocator
	active: [dynamic]Path_Edge
	active.allocator = allocator
	triangles: [dynamic][3][2]f32
	triangles.allocator = allocator
	minimum, maximum := edges[0].low, edges[0].high
	span: [2]f64
	for edge in edges {
		if _, err := append(&levels, edge.low.y, edge.high.y); err != nil {return nil, false}
		left, right := min(edge.low.x, edge.high.x), max(edge.low.x, edge.high.x)
		minimum = {min(minimum.x, left), min(minimum.y, edge.low.y)}
		maximum = {max(maximum.x, right), max(maximum.y, edge.high.y)}
		span += [2]f64{right - left, edge.high.y - edge.low.y}
	}
	extent := maximum - minimum
	sweep_x := extent.x > 0 && span.x * extent.y < span.y * extent.x
	if sweep_x {
		slice.sort_by(edges, proc(a, b: Path_Edge) -> bool {
			return min(a.low.x, a.high.x) < min(b.low.x, b.high.x)
		})
	} else {
		slice.sort_by(edges, proc(a, b: Path_Edge) -> bool {return a.low.y < b.low.y})
	}
	for edge, index in edges {
		left, right := min(edge.low.x, edge.high.x), max(edge.low.x, edge.high.x)
		for other in edges[index + 1:] {
			other_left, other_right := min(other.low.x, other.high.x), max(other.low.x, other.high.x)
			if sweep_x {
				if other_left > right {break}
			} else if other.low.y >= edge.high.y {break}
			if other_left > right || other_right < left {continue}
			start, end := max(edge.low.y, other.low.y), min(edge.high.y, other.high.y)
			if end <= start {continue}
			slope := edge.slope - other.slope
			if slope == 0 {continue}
			a := edge.low.x + (start - edge.low.y) * edge.slope
			b := other.low.x + (start - other.low.y) * other.slope
			y := start + (b - a) / slope
			if y > start && y < end {
				if _, err := append(&levels, y); err != nil {return nil, false}
			}
		}
	}
	if sweep_x {
		slice.sort_by(edges, proc(a, b: Path_Edge) -> bool {return a.low.y < b.low.y})
	}
	slice.sort(levels[:])
	next_edge := 0
	for bottom, index in levels[1:] {
		top := levels[index]
		if bottom <= top {continue}
		kept := 0
		for edge in active {
			if edge.high.y > top {active[kept] = edge; kept += 1}
		}
		resize(&active, kept)
		for next_edge < len(edges) && edges[next_edge].low.y <= top {
			edge := edges[next_edge]
			next_edge += 1
			if edge.high.y > top {
				if _, err := append(&active, edge); err != nil {return nil, false}
			}
		}
		clear(&crossings)
		middle := (top + bottom) * 0.5
		for edge in active {
			x := edge.low.x + (middle - edge.low.y) * edge.slope
			x0 := top == edge.low.y ? edge.low.x : edge.low.x + (top - edge.low.y) * edge.slope
			x1 := bottom == edge.high.y ? edge.high.x : edge.low.x + (bottom - edge.low.y) * edge.slope
			if _, err := append(&crossings, Path_Crossing{x, x0, x1, edge.winding}); err != nil {return nil, false}
		}
		slice.sort_by(crossings[:], proc(a, b: Path_Crossing) -> bool {return a.x < b.x})
		winding := 0
		left: Path_Crossing
		for edge in crossings {
			was_inside := winding != 0
			if rule == .Even_Odd {was_inside = winding & 1 != 0}
			winding += edge.winding
			inside := winding != 0
			if rule == .Even_Odd {inside = winding & 1 != 0}
			if !was_inside && inside {left = edge}
			if !was_inside || inside || edge.x <= left.x {continue}
			a := [2]f32{f32(left.left), f32(top)}
			b := [2]f32{f32(edge.left), f32(top)}
			c := [2]f32{f32(left.right), f32(bottom)}
			d := [2]f32{f32(edge.right), f32(bottom)}
			if _, err := append(&triangles, [3][2]f32{a, b, c}, [3][2]f32{c, b, d}); err != nil {return nil, false}
		}
	}
	return triangles[:], true
}

@(private)
path_prepare :: proc(shapes: ^[dynamic]Draw_Primitive, path: Draw_Path, density: f32, allocator: mem.Allocator) -> bool {
	points: [dynamic][2]f64
	points.allocator = allocator
	fill_edges: [dynamic]Path_Edge
	fill_edges.allocator = allocator
	stroke_edges: [dynamic]Path_Edge
	stroke_edges.allocator = allocator
	tolerance := 0.25 / max(f64(density), 0.001)
	stroke := path.stroke.width > 0 && path.stroke.color != nil &&
		path_coordinate_valid(path.stroke.width) && path_coordinate_valid(path.stroke.miter_limit)
	fill := path.fill != nil
	if !fill && !stroke {return true}
	closed_start: Maybe([2]f64)
	for index in 0 ..= len(path.commands) {
		command := index < len(path.commands) ? path.commands[index] : Path_Command{operation = .Move}
		if command.operation == .Move || command.operation == .Close {
			contour := Path_Contour{points[:], command.operation == .Close}
			if fill && !path_edges_polygon(&fill_edges, contour.points, false) {return false}
			if stroke && !path_stroke_edges(&stroke_edges, contour, path.stroke, tolerance) {return false}
			if command.operation == .Move {closed_start = nil}
			if contour.closed && len(points) != 0 {closed_start = points[0]}
			clear(&points)
		}
		if index == len(path.commands) || command.operation == .Close {continue}
		for point in ([3][2]f32{command.end, command.control, command.control_end}) {
			if !path_coordinate_valid(point.x) || !path_coordinate_valid(point.y) {return false}
		}
		if start, ok := closed_start.?; ok {
			if _, err := append(&points, start); err != nil {return false}
			closed_start = nil
		}
		end := path_point(command.end)
		if len(points) == 0 || command.operation == .Line {
			if len(points) == 0 || points[len(points) - 1] != end {
				if _, err := append(&points, end); err != nil {return false}
			}
			continue
		}
		start := points[len(points) - 1]
		c0, c1 := path_point(command.control), path_point(command.control_end)
		if command.operation == .Quadratic {
			c1 = end + (c0 - end) * (2.0 / 3)
			c0 = start + (c0 - start) * (2.0 / 3)
		}
		if !path_curve_flatten(&points, start, c0, c1, end, tolerance * tolerance) {return false}
	}
	if fill {
		mesh, ok := path_tessellate(fill_edges[:], path.fill_rule, allocator)
		if !ok {return false}
		if _, err := append(shapes, Draw_Triangles{mesh, path.fill}); err != nil {return false}
	}
	if stroke {
		mesh, ok := path_tessellate(stroke_edges[:], .Non_Zero, allocator)
		if !ok {return false}
		if _, err := append(shapes, Draw_Triangles{mesh, path.stroke.color}); err != nil {return false}
	}
	return true
}
