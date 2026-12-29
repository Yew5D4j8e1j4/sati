package sati

import "core:math"
import "core:mem"
import render "renderer"

Path_Verb_Kind :: render.Path_Verb_Kind
Path_Verb      :: render.Path_Verb
Path_Fill_Rule :: render.Path_Fill_Rule
Path_Line_Cap  :: render.Path_Line_Cap
Path_Line_Join :: render.Path_Line_Join
Path_Stroke    :: render.Path_Stroke

// Immediate-mode 2D vector path builder (Path2D / QPainterPath equivalent).
// Defaults to context.temp_allocator so per-frame paths need zero manual cleanup.
Path_2D :: struct {
	verbs:   [dynamic]Path_Verb,
	current: [2]f32,
	has_cur: bool,
}

path_init :: proc(allocator := context.temp_allocator) -> Path_2D {
	return Path_2D{verbs = make([dynamic]Path_Verb, 0, 16, allocator)}
}

path_destroy :: proc(p: ^Path_2D) {
	if p == nil {return}
	delete(p.verbs)
	p.has_cur = false
}

path_clear :: proc(p: ^Path_2D) {
	if p == nil {return}
	clear(&p.verbs)
	p.has_cur = false
}

path_move_to :: proc(p: ^Path_2D, pt: [2]f32) {
	if p == nil {return}
	append(&p.verbs, Path_Verb{kind = .Move_To, p0 = pt})
	p.current = pt
	p.has_cur = true
}

path_line_to :: proc(p: ^Path_2D, pt: [2]f32) {
	if p == nil {return}
	if !p.has_cur {
		path_move_to(p, pt)
		return
	}
	append(&p.verbs, Path_Verb{kind = .Line_To, p0 = pt})
	p.current = pt
}

// Quadratic Bezier elevated exactly to a cubic Bezier:
// c1 = p0 + 2/3*(q - p0), c2 = p2 + 2/3*(q - p2).
path_quad_to :: proc(p: ^Path_2D, ctrl, end: [2]f32) {
	if p == nil {return}
	start := p.has_cur ? p.current : [2]f32{0, 0}
	if !p.has_cur {path_move_to(p, start)}
	c1 := start + (ctrl - start) * (2.0 / 3.0)
	c2 := end + (ctrl - end) * (2.0 / 3.0)
	append(&p.verbs, Path_Verb{kind = .Cubic_To, p0 = c1, p1 = c2, p2 = end})
	p.current = end
}

path_cubic_to :: proc(p: ^Path_2D, c1, c2, end: [2]f32) {
	if p == nil {return}
	if !p.has_cur {path_move_to(p, {0, 0})}
	append(&p.verbs, Path_Verb{kind = .Cubic_To, p0 = c1, p1 = c2, p2 = end})
	p.current = end
}

// Elliptical/circular arc approximated with <= 90-degree cubic Bezier segments.
path_arc :: proc(p: ^Path_2D, center: [2]f32, rx, ry, start_rad, sweep_rad: f32, move_first := false) {
	if p == nil || rx <= 0 || ry <= 0 || abs(sweep_rad) < 1e-6 {return}
	clamped_sweep := clamp(sweep_rad, -math.TAU, math.TAU)
	n_seg := max(int(math.ceil(abs(clamped_sweep) / (math.PI * 0.5))), 1)
	step := clamped_sweep / f32(n_seg)
	k := (4.0 / 3.0) * math.tan_f32(step * 0.25)

	a0 := start_rad
	sx := center.x + math.cos_f32(a0) * rx
	sy := center.y + math.sin_f32(a0) * ry
	if move_first || !p.has_cur {
		path_move_to(p, {sx, sy})
	} else {
		path_line_to(p, {sx, sy})
	}

	for _ in 0 ..< n_seg {
		a1 := a0 + step
		c0, s0 := math.cos_f32(a0), math.sin_f32(a0)
		c1, s1 := math.cos_f32(a1), math.sin_f32(a1)
		p1 := [2]f32{center.x + (c0 - k * s0) * rx, center.y + (s0 + k * c0) * ry}
		p2 := [2]f32{center.x + (c1 + k * s1) * rx, center.y + (s1 - k * c1) * ry}
		pe := [2]f32{center.x + c1 * rx, center.y + s1 * ry}
		path_cubic_to(p, p1, p2, pe)
		a0 = a1
	}
}

path_close :: proc(p: ^Path_2D) {
	if p == nil || len(p.verbs) == 0 {return}
	append(&p.verbs, Path_Verb{kind = .Close})
}

path_add_rect :: proc(p: ^Path_2D, b: Bounds) {
	if p == nil || b.width <= 0 || b.height <= 0 {return}
	path_move_to(p, {b.x, b.y})
	path_line_to(p, {b.x + b.width, b.y})
	path_line_to(p, {b.x + b.width, b.y + b.height})
	path_line_to(p, {b.x, b.y + b.height})
	path_close(p)
}

path_add_circle :: proc(p: ^Path_2D, center: [2]f32, radius: f32) {
	if p == nil || radius <= 0 {return}
	path_arc(p, center, radius, radius, 0, math.TAU, move_first = true)
	path_close(p)
}

path_add_polygon :: proc(p: ^Path_2D, points: [][2]f32) {
	if p == nil || len(points) < 3 {return}
	path_move_to(p, points[0])
	for pt in points[1:] {
		path_line_to(p, pt)
	}
	path_close(p)
}

path_add_star :: proc(p: ^Path_2D, center: [2]f32, outer_r, inner_r: f32, points_count: int = 5) {
	if p == nil || points_count < 3 || outer_r <= 0 || inner_r <= 0 {return}
	total := points_count * 2
	for i in 0 ..< total {
		ang := -math.PI * 0.5 + f32(i) * (math.TAU / f32(total))
		r := (i % 2 == 0) ? outer_r : inner_r
		pt := [2]f32{center.x + math.cos_f32(ang) * r, center.y + math.sin_f32(ang) * r}
		if i == 0 {
			path_move_to(p, pt)
		} else {
			path_line_to(p, pt)
		}
	}
	path_close(p)
}

draw_path_fill :: proc(
	verbs: []Path_Verb,
	color: Color,
	rule: Path_Fill_Rule = .Non_Zero,
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || len(verbs) == 0 || !validate_color(color) {return}
	cloned, err := slice_clone_path_verbs(state, verbs)
	if err != nil {return}
	append_open_shape(state, Shape_Path{
		verbs     = cloned,
		color     = color,
		fill_rule = rule,
		is_stroke = false,
		space     = space,
	}, layer)
}

draw_path_stroke :: proc(
	verbs: []Path_Verb,
	color: Color,
	stroke: Path_Stroke,
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || len(verbs) == 0 || stroke.width <= 0 || !validate_color(color) {return}
	cloned, err := slice_clone_path_verbs(state, verbs)
	if err != nil {return}
	append_open_shape(state, Shape_Path{
		verbs     = cloned,
		color     = color,
		is_stroke = true,
		stroke    = stroke,
		space     = space,
	}, layer)
}

paint_canvas_path_fill :: proc(
	canvas: ^Paint_Canvas,
	verbs: []Path_Verb,
	color: Color,
	rule: Path_Fill_Rule = .Non_Zero,
	space: Shape_Space = .Local,
) {
	if canvas == nil || !canvas.ok || len(verbs) == 0 || !validate_color(color) {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Path{
		verbs     = verbs,
		color     = color,
		fill_rule = rule,
		is_stroke = false,
		space     = space,
	})
}

paint_canvas_path_stroke :: proc(
	canvas: ^Paint_Canvas,
	verbs: []Path_Verb,
	color: Color,
	stroke: Path_Stroke,
	space: Shape_Space = .Local,
) {
	if canvas == nil || !canvas.ok || len(verbs) == 0 || stroke.width <= 0 || !validate_color(color) {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Path{
		verbs     = verbs,
		color     = color,
		is_stroke = true,
		stroke    = stroke,
		space     = space,
	})
}

@(private)
slice_clone_path_verbs :: proc(state: ^State, verbs: []Path_Verb) -> ([]Path_Verb, mem.Allocator_Error) {
	if len(verbs) == 0 {return nil, nil}
	out, err := make([]Path_Verb, len(verbs), scratch_allocator(state.layout.building.scratch))
	if err != nil {return nil, err}
	copy(out, verbs)
	return out, nil
}
