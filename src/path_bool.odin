package sati

import "core:math"
import "core:slice"

Path_Bool_Op :: enum u8 {
	Union,
	Difference,
	Intersection,
	Xor,
}

@(private = "file")
P2_D :: [2]f64

@(private = "file")
Poly_Edge :: struct {
	a, b: P2_D,
}

@(private = "file")
Bool_Seg :: struct {
	a, b: P2_D,
	used: bool,
}

// Compute exact 2D boolean set operation (Union, Difference, Intersection, Xor)
// between two arbitrary Path_2D verb slices (supporting curves, holes, concavities,
// and shared/collinear edges). Emits clean Move_To / Line_To / Close verbs.
path_combine :: proc(
	a, b: []Path_Verb,
	op: Path_Bool_Op,
	tolerance: f32 = 0.25,
	allocator := context.temp_allocator,
	max_edges: int = 8192, // <= 0 for unlimited
) -> Path_2D {
	result := path_init(allocator)
	tol_f32 := (math.is_nan(tolerance) || math.is_inf(tolerance)) ? f32(0.25) : tolerance
	tol := f64(max(tol_f32, f32(0.05)))

	edges_a := flatten_verbs_to_edges(a, tol, max_edges)
	defer delete(edges_a)
	edges_b := flatten_verbs_to_edges(b, tol, max_edges)
	defer delete(edges_b)

	if len(edges_a) == 0 && len(edges_b) == 0 {return result}
	if len(edges_a) == 0 {
		if op == .Union || op == .Xor {
			emit_edges_to_path(&result, edges_b[:])
		}
		return result
	}
	if len(edges_b) == 0 {
		if op == .Union || op == .Difference || op == .Xor {
			emit_edges_to_path(&result, edges_a[:])
		}
		return result
	}

	// Collect elementary sub-segments by splitting every edge against all other edges.
	kept := make([dynamic]Bool_Seg, 0, len(edges_a) + len(edges_b))
	defer delete(kept)

	split_and_classify(edges_a[:], edges_a[:], edges_b[:], op, &kept)
	split_and_classify(edges_b[:], edges_a[:], edges_b[:], op, &kept)

	if len(kept) == 0 {return result}

	// Deduplicate coincident oriented boundary segments (from collinear shared edges).
	dedup_boundary_segments(&kept)

	// Stitch oriented boundary segments into closed contours.
	stitch_segments_to_path(&result, kept[:])
	return result
}

@(private = "file")
p2d_finite :: #force_inline proc(p: P2_D) -> bool {
	return !math.is_nan(p.x) && !math.is_inf(p.x) && !math.is_nan(p.y) && !math.is_inf(p.y)
}

@(private = "file")
flatten_verbs_to_edges :: proc(verbs: []Path_Verb, tol: f64, max_edges: int) -> [dynamic]Poly_Edge {
	init_cap := max_edges > 0 ? min(len(verbs) * 2, max_edges) : len(verbs) * 2
	edges := make([dynamic]Poly_Edge, 0, init_cap)
	cur := P2_D{}
	sub_start := P2_D{}
	has_sub := false
	sub_count := 0

	push_edge :: proc(edges: ^[dynamic]Poly_Edge, p0, p1: P2_D, max_edges: int) {
		if max_edges > 0 && len(edges) >= max_edges {return}
		if !p2d_finite(p0) || !p2d_finite(p1) {return}
		dx := p1.x - p0.x
		dy := p1.y - p0.y
		if dx * dx + dy * dy > 1e-10 {
			append(edges, Poly_Edge{a = p0, b = p1})
		}
	}

	close_sub :: proc(edges: ^[dynamic]Poly_Edge, cur, start: P2_D, has_sub: ^bool, sub_count: ^int, max_edges: int) {
		if has_sub^ && sub_count^ >= 2 {
			push_edge(edges, cur, start, max_edges)
		}
		has_sub^ = false
		sub_count^ = 0
	}

	for v in verbs {
		switch v.kind {
		case .Move_To:
			close_sub(&edges, cur, sub_start, &has_sub, &sub_count, max_edges)
			cur = {f64(v.p0.x), f64(v.p0.y)}
			sub_start = cur
			has_sub = true
			sub_count = 0
		case .Line_To:
			p1 := P2_D{f64(v.p0.x), f64(v.p0.y)}
			if !has_sub {
				cur = p1
				sub_start = p1
				has_sub = true
			} else {
				push_edge(&edges, cur, p1, max_edges)
				cur = p1
				sub_count += 1
			}
		case .Cubic_To:
			p0 := cur
			c1 := P2_D{f64(v.p0.x), f64(v.p0.y)}
			c2 := P2_D{f64(v.p1.x), f64(v.p1.y)}
			p3 := P2_D{f64(v.p2.x), f64(v.p2.y)}
			if !has_sub {
				sub_start = p0
				has_sub = true
			}
			flatten_cubic_edges(&edges, p0, c1, c2, p3, tol, 0, max_edges)
			cur = p3
			sub_count += 1
		case .Close:
			close_sub(&edges, cur, sub_start, &has_sub, &sub_count, max_edges)
		}
	}
	close_sub(&edges, cur, sub_start, &has_sub, &sub_count, max_edges)
	return edges
}

@(private = "file")
flatten_cubic_edges :: proc(edges: ^[dynamic]Poly_Edge, p0, c1, c2, p3: P2_D, tol: f64, depth: int, max_edges: int) {
	if max_edges > 0 && len(edges) >= max_edges {return}
	if !p2d_finite(p0) || !p2d_finite(c1) || !p2d_finite(c2) || !p2d_finite(p3) {return}
	dx := p3.x - p0.x
	dy := p3.y - p0.y
	d2 := abs((c1.x - p3.x) * dy - (c1.y - p3.y) * dx)
	d3 := abs((c2.x - p3.x) * dy - (c2.y - p3.y) * dx)
	len_sq := dx * dx + dy * dy
	flat := (d2 + d3) * (d2 + d3) <= tol * tol * max(len_sq, 1.0)
	if flat || depth >= 10 {
		if len_sq > 1e-10 {
			append(edges, Poly_Edge{a = p0, b = p3})
		}
		return
	}
	p01 := (p0 + c1) * 0.5
	p12 := (c1 + c2) * 0.5
	p23 := (c2 + p3) * 0.5
	p012 := (p01 + p12) * 0.5
	p123 := (p12 + p23) * 0.5
	mid := (p012 + p123) * 0.5
	flatten_cubic_edges(edges, p0, p01, p012, mid, tol, depth + 1, max_edges)
	flatten_cubic_edges(edges, mid, p123, p23, p3, tol, depth + 1, max_edges)
}

@(private = "file")
eval_bool_op :: #force_inline proc(op: Path_Bool_Op, in_a, in_b: bool) -> bool {
	switch op {
	case .Union:        return in_a || in_b
	case .Difference:   return in_a && !in_b
	case .Intersection: return in_a && in_b
	case .Xor:          return in_a != in_b
	}
	return false
}

@(private = "file")
point_in_edges :: proc(pt: P2_D, edges: []Poly_Edge) -> bool {
	// Non-zero winding number test.
	winding := 0
	for e in edges {
		if e.a.y <= pt.y {
			if e.b.y > pt.y {
				cross := (e.b.x - e.a.x) * (pt.y - e.a.y) - (pt.x - e.a.x) * (e.b.y - e.a.y)
				if cross > 0 {winding += 1}
			}
		} else {
			if e.b.y <= pt.y {
				cross := (e.b.x - e.a.x) * (pt.y - e.a.y) - (pt.x - e.a.x) * (e.b.y - e.a.y)
				if cross < 0 {winding -= 1}
			}
		}
	}
	return winding != 0
}

@(private = "file")
collect_edge_splits :: proc(e: Poly_Edge, against: []Poly_Edge, splits: ^[dynamic]f64) {
	ex0, ex1 := min(e.a.x, e.b.x) - 1e-6, max(e.a.x, e.b.x) + 1e-6
	ey0, ey1 := min(e.a.y, e.b.y) - 1e-6, max(e.a.y, e.b.y) + 1e-6
	rx := e.b.x - e.a.x
	ry := e.b.y - e.a.y
	r_len_sq := rx * rx + ry * ry
	if r_len_sq <= 1e-12 {return}

	for o in against {
		if max(o.a.x, o.b.x) < ex0 || min(o.a.x, o.b.x) > ex1 ||
		   max(o.a.y, o.b.y) < ey0 || min(o.a.y, o.b.y) > ey1 {
			continue
		}
		sx := o.b.x - o.a.x
		sy := o.b.y - o.a.y
		denom := rx * sy - ry * sx
		qpx := o.a.x - e.a.x
		qpy := o.a.y - e.a.y
		if abs(denom) > 1e-10 {
			t := (qpx * sy - qpy * sx) / denom
			u := (qpx * ry - qpy * rx) / denom
			if t > 1e-7 && t < 1.0 - 1e-7 && u >= -1e-7 && u <= 1.0 + 1e-7 {
				append(splits, t)
			}
		} else {
			// Parallel — check collinearity and project endpoints of `o` onto `e`.
			cross := qpx * ry - qpy * rx
			if abs(cross) <= 1e-6 * math.sqrt(r_len_sq) {
				t0 := ((o.a.x - e.a.x) * rx + (o.a.y - e.a.y) * ry) / r_len_sq
				t1 := ((o.b.x - e.a.x) * rx + (o.b.y - e.a.y) * ry) / r_len_sq
				if t0 > 1e-7 && t0 < 1.0 - 1e-7 {append(splits, t0)}
				if t1 > 1e-7 && t1 < 1.0 - 1e-7 {append(splits, t1)}
			}
		}
	}
}

@(private = "file")
split_and_classify :: proc(
	src_edges: []Poly_Edge,
	edges_a, edges_b: []Poly_Edge,
	op: Path_Bool_Op,
	kept: ^[dynamic]Bool_Seg,
) {
	splits := make([dynamic]f64, 0, 16)
	defer delete(splits)

	for e in src_edges {
		clear(&splits)
		append(&splits, 0.0)
		append(&splits, 1.0)
		collect_edge_splits(e, edges_a, &splits)
		collect_edge_splits(e, edges_b, &splits)
		slice.sort(splits[:])

		for i in 0 ..< len(splits) - 1 {
			t0 := splits[i]
			t1 := splits[i + 1]
			if t1 - t0 <= 1e-6 {continue}
			p0 := P2_D{e.a.x + (e.b.x - e.a.x) * t0, e.a.y + (e.b.y - e.a.y) * t0}
			p1 := P2_D{e.a.x + (e.b.x - e.a.x) * t1, e.a.y + (e.b.y - e.a.y) * t1}
			dx := p1.x - p0.x
			dy := p1.y - p0.y
			seg_len := math.hypot(dx, dy)
			if seg_len <= 1e-5 {continue}

			mid := (p0 + p1) * 0.5
			eps := min(1e-3, seg_len * 0.05)
			nx := -dy / seg_len * eps
			ny := dx / seg_len * eps
			p_left := P2_D{mid.x + nx, mid.y + ny}
			p_right := P2_D{mid.x - nx, mid.y - ny}

			res_l := eval_bool_op(op, point_in_edges(p_left, edges_a), point_in_edges(p_left, edges_b))
			res_r := eval_bool_op(op, point_in_edges(p_right, edges_a), point_in_edges(p_right, edges_b))
			if res_l == res_r {continue}

			// Orient so interior (res == true) is always on the left of (a -> b).
			if res_l {
				append(kept, Bool_Seg{a = p0, b = p1})
			} else {
				append(kept, Bool_Seg{a = p1, b = p0})
			}
		}
	}
}

@(private = "file")
pt_near :: #force_inline proc(a, b: P2_D, eps: f64 = 1e-3) -> bool {
	return abs(a.x - b.x) <= eps && abs(a.y - b.y) <= eps
}

@(private = "file")
dedup_boundary_segments :: proc(segs: ^[dynamic]Bool_Seg) {
	w := 0
	for i in 0 ..< len(segs) {
		s := segs[i]
		dup := false
		for j in 0 ..< w {
			o := segs[j]
			if (pt_near(s.a, o.a) && pt_near(s.b, o.b)) ||
			   (pt_near(s.a, o.b) && pt_near(s.b, o.a)) {
				dup = true
				break
			}
		}
		if !dup {
			segs[w] = s
			w += 1
		}
	}
	resize(segs, w)
}

@(private = "file")
stitch_segments_to_path :: proc(out: ^Path_2D, segs: []Bool_Seg) {
	loop_pts := make([dynamic]P2_D, 0, 32)
	defer delete(loop_pts)

	for start_i in 0 ..< len(segs) {
		if segs[start_i].used {continue}
		clear(&loop_pts)
		segs[start_i].used = true
		start_pt := segs[start_i].a
		cur := segs[start_i].b
		prev := start_pt
		append(&loop_pts, start_pt)
		append(&loop_pts, cur)

		guard := 0
		for !pt_near(cur, start_pt) && guard < len(segs) {
			guard += 1
			in_ang := math.atan2(cur.y - prev.y, cur.x - prev.x)
			best_idx := -1
			best_turn := f64(1e9)
			for j in 0 ..< len(segs) {
				if segs[j].used {continue}
				if !pt_near(segs[j].a, cur) {continue}
				out_ang := math.atan2(segs[j].b.y - segs[j].a.y, segs[j].b.x - segs[j].a.x)
				turn := out_ang - in_ang
				for turn <= -math.PI {turn += math.TAU}
				for turn > math.PI {turn -= math.TAU}
				if turn < best_turn {
					best_turn = turn
					best_idx = j
				}
			}
			if best_idx < 0 {break}
			segs[best_idx].used = true
			prev = cur
			cur = segs[best_idx].b
			if !pt_near(cur, start_pt) {
				append(&loop_pts, cur)
			}
		}

		if len(loop_pts) >= 3 {
			emit_contour_to_path(out, loop_pts[:])
		}
	}
}

@(private = "file")
emit_contour_to_path :: proc(out: ^Path_2D, pts: []P2_D) {
	if len(pts) < 3 {return}
	// Skip collinear intermediate points for clean output verbs.
	emitted := 0
	n := len(pts)
	for i in 0 ..< n {
		prev := pts[(i + n - 1) % n]
		cur := pts[i]
		next := pts[(i + 1) % n]
		cross := (cur.x - prev.x) * (next.y - cur.y) - (cur.y - prev.y) * (next.x - cur.x)
		if abs(cross) <= 1e-6 {continue}
		pt := [2]f32{f32(cur.x), f32(cur.y)}
		if emitted == 0 {
			path_move_to(out, pt)
		} else {
			path_line_to(out, pt)
		}
		emitted += 1
	}
	if emitted >= 3 {
		path_close(out)
	}
}

@(private = "file")
emit_edges_to_path :: proc(out: ^Path_2D, edges: []Poly_Edge) {
	if len(edges) == 0 {return}
	segs := make([dynamic]Bool_Seg, 0, len(edges))
	defer delete(segs)
	for e in edges {
		append(&segs, Bool_Seg{a = e.a, b = e.b})
	}
	stitch_segments_to_path(out, segs[:])
}
