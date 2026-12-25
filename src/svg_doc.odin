package sati

// Qt qdrawhelper.cpp-derived SVG linear/radial gradient evaluator + streaming
// W3C SVG 1.1 document rasterizer (supporting <svg>, <defs>, <style>, <g>,
// <linearGradient>, <radialGradient>, <stop>, xlink:href, gradientTransform,
// transform, <path>, <circle>, <ellipse>, <rect>).

import "core:math"
import "core:strconv"
import "core:strings"

// 2D affine matrix: x' = a*x + c*y + e, y' = b*x + d*y + f
Svg_Affine :: struct {
	a, b, c, d, e, f: f64,
}

Svg_Gradient_Kind :: enum u8 {
	None,
	Linear,
	Radial,
}

Svg_Gradient_Stop :: struct {
	offset: f64,
	color:  [4]f32, // sRGB RGBA in [0, 1]
}

Svg_Gradient :: struct {
	kind:          Svg_Gradient_Kind,
	id:            string,
	href:          string,
	has_x1, has_y1, has_x2, has_y2: bool,
	x1, y1, x2, y2: f64,
	has_cx, has_cy, has_r: bool,
	cx, cy, r:     f64,
	has_transform: bool,
	transform:     Svg_Affine,
	stops:         [dynamic]Svg_Gradient_Stop,
}

@(private)
svg_affine_identity :: #force_inline proc "contextless" () -> Svg_Affine {
	return {1, 0, 0, 1, 0, 0}
}

@(private)
svg_affine_mul :: #force_inline proc "contextless" (m1, m2: Svg_Affine) -> Svg_Affine {
	return {
		a = m1.a * m2.a + m1.c * m2.b,
		b = m1.b * m2.a + m1.d * m2.b,
		c = m1.a * m2.c + m1.c * m2.d,
		d = m1.b * m2.c + m1.d * m2.d,
		e = m1.a * m2.e + m1.c * m2.f + m1.e,
		f = m1.b * m2.e + m1.d * m2.f + m1.f,
	}
}

@(private)
svg_affine_apply :: #force_inline proc "contextless" (m: Svg_Affine, x, y: f64) -> (f64, f64) {
	return m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f
}

@(private)
svg_affine_invert :: proc "contextless" (m: Svg_Affine) -> (Svg_Affine, bool) {
	det := m.a * m.d - m.b * m.c
	if abs(det) < 1e-18 {
		return svg_affine_identity(), false
	}
	inv := 1.0 / det
	return {
		a =  m.d * inv,
		b = -m.b * inv,
		c = -m.c * inv,
		d =  m.a * inv,
		e = (m.c * m.f - m.d * m.e) * inv,
		f = (m.b * m.e - m.a * m.f) * inv,
	}, true
}

@(private)
svg_parse_transform :: proc(str: string) -> Svg_Affine {
	res := svg_affine_identity()
	i := 0
	n := len(str)
	for i < n {
		for i < n && (str[i] <= ' ' || str[i] == ',') {
			i += 1
		}
		if i >= n { break }
		name_start := i
		for i < n && str[i] != '(' && str[i] > ' ' {
			i += 1
		}
		name := str[name_start:i]
		for i < n && str[i] != '(' {
			i += 1
		}
		if i >= n { break }
		i += 1 // skip '('
		args_start := i
		for i < n && str[i] != ')' {
			i += 1
		}
		args_str := str[args_start:i]
		if i < n { i += 1 } // skip ')'

		p := Svg_Parser{src = args_str, pos = 0}
		nums: [6]f64
		cnt := 0
		for cnt < 6 {
			v, ok := svg_read_number(&p)
			if !ok { break }
			nums[cnt] = v
			cnt += 1
		}

		m := svg_affine_identity()
		switch name {
		case "matrix":
			if cnt == 6 {
				m = {nums[0], nums[1], nums[2], nums[3], nums[4], nums[5]}
			}
		case "translate":
			tx := cnt >= 1 ? nums[0] : 0
			ty := cnt >= 2 ? nums[1] : 0
			m = {1, 0, 0, 1, tx, ty}
		case "scale":
			sx := cnt >= 1 ? nums[0] : 1
			sy := cnt >= 2 ? nums[1] : sx
			m = {sx, 0, 0, sy, 0, 0}
		case "rotate":
			if cnt >= 1 {
				rad := nums[0] * (math.PI / 180.0)
				cs := math.cos(rad)
				sn := math.sin(rad)
				if cnt >= 3 {
					cx, cy := nums[1], nums[2]
					m = svg_affine_mul({1, 0, 0, 1, cx, cy}, svg_affine_mul({cs, sn, -sn, cs, 0, 0}, {1, 0, 0, 1, -cx, -cy}))
				} else {
					m = {cs, sn, -sn, cs, 0, 0}
				}
			}
		}
		res = svg_affine_mul(res, m)
	}
	return res
}

// ============================================================================
// Qt qdrawhelper.cpp-derived Linear & Radial Gradient Scanline Blending
// ============================================================================

@(private)
svg_gradient_sample_stops :: #force_inline proc "contextless" (stops: []Svg_Gradient_Stop, t_in: f64) -> [4]f32 {
	if len(stops) == 0 {
		return {0, 0, 0, 0}
	}
	t := clamp(t_in, 0.0, 1.0)
	if len(stops) == 1 || t <= stops[0].offset {
		return stops[0].color
	}
	last := stops[len(stops) - 1]
	if t >= last.offset {
		return last.color
	}
	for i in 0 ..< len(stops) - 1 {
		s0 := stops[i]
		s1 := stops[i + 1]
		if t <= s1.offset {
			span := s1.offset - s0.offset
			f := span > 1e-9 ? f32((t - s0.offset) / span) : f32(0)
			return {
				s0.color.r + (s1.color.r - s0.color.r) * f,
				s0.color.g + (s1.color.g - s0.color.g) * f,
				s0.color.b + (s1.color.b - s0.color.b) * f,
				s0.color.a + (s1.color.a - s0.color.a) * f,
			}
		}
	}
	return last.color
}

// Sweeps accumulated Gray_Worker cells and composites a Qt-style linear or radial
// gradient over `dst` (RGBA8 straight alpha).
@(private)
gray_sweep_blend_gradient :: proc(
	w: ^Gray_Worker,
	dst: []u8,
	width, height: i32,
	grad: ^Svg_Gradient,
	alpha: f32,
	rule: Svg_Fill_Rule,
	ox, oy, inv_sx, inv_sy: f64,
) {
	gray_close_contour(w)
	if !w.invalid {
		gray_record_cell(w)
	}
	if len(w.cells) == 0 || len(grad.stops) == 0 {
		return
	}

	inv_xf, inv_ok := svg_affine_invert(grad.transform)
	if !inv_ok {
		inv_xf = svg_affine_identity()
	}

	// Qt qdrawhelper.cpp getLinearGradientValues:
	// dx = end.x - origin.x; dy = end.y - origin.y; l = dx*dx + dy*dy;
	// dx /= l; dy /= l; off = -dx * origin.x - dy * origin.y;
	lin_dx := grad.x2 - grad.x1
	lin_dy := grad.y2 - grad.y1
	lin_l  := lin_dx * lin_dx + lin_dy * lin_dy
	lin_off := f64(0)
	if lin_l > 1e-18 {
		lin_dx /= lin_l
		lin_dy /= lin_l
		lin_off = -lin_dx * grad.x1 - lin_dy * grad.y1
	}

	rad_inv_r := grad.r > 1e-12 ? (1.0 / grad.r) : f64(0)
	stops := grad.stops[:]

	blend_span_grad :: proc(
		dst: []u8,
		y, row_off, x0, x1: i32,
		cov: u8,
		kind: Svg_Gradient_Kind,
		stops: []Svg_Gradient_Stop,
		inv_xf: Svg_Affine,
		lin_dx, lin_dy, lin_off: f64,
		cx, cy, rad_inv_r: f64,
		ox, oy, inv_sx, inv_sy: f64,
		alpha: f32,
	) {
		if cov == 0 || x1 <= x0 {
			return
		}
		cov_a := (f32(cov) / 255.0) * alpha
		if cov_a <= 0 {
			return
		}
		uy := oy + (f64(y) + 0.5) * inv_sy
		for x := x0; x < x1; x += 1 {
			ux := ox + (f64(x) + 0.5) * inv_sx
			gx, gy := svg_affine_apply(inv_xf, ux, uy)
			t: f64 = 0
			if kind == .Linear {
				t = lin_dx * gx + lin_dy * gy + lin_off
			} else {
				ddx := gx - cx
				ddy := gy - cy
				t = math.sqrt(ddx * ddx + ddy * ddy) * rad_inv_r
			}
			sc := svg_gradient_sample_stops(stops, t)
			sa := cov_a * sc.a
			if sa <= 0 { continue }
			inv_sa := 1.0 - sa
			idx := int(row_off + x * 4)
			dr := f32(dst[idx + 0]) / 255.0
			dg := f32(dst[idx + 1]) / 255.0
			db := f32(dst[idx + 2]) / 255.0
			da := f32(dst[idx + 3]) / 255.0
			out_a := sa + da * inv_sa
			if out_a > 0.0001 {
				out_r := (sc.r * sa + dr * da * inv_sa) / out_a
				out_g := (sc.g * sa + dg * da * inv_sa) / out_a
				out_b := (sc.b * sa + db * da * inv_sa) / out_a
				dst[idx + 0] = u8(clamp(out_r * 255.0 + 0.5, 0, 255))
				dst[idx + 1] = u8(clamp(out_g * 255.0 + 0.5, 0, 255))
				dst[idx + 2] = u8(clamp(out_b * 255.0 + 0.5, 0, 255))
				dst[idx + 3] = u8(clamp(out_a * 255.0 + 0.5, 0, 255))
			}
		}
	}

	for y := i32(0); y < height; y += 1 {
		cell_idx := w.ycells[y]
		if cell_idx < 0 { continue }
		row_off := y * width * 4
		cover: i32 = 0
		x: i32 = 0
		for cell_idx >= 0 {
			cell := w.cells[cell_idx]
			if cell.x > x && cover != 0 {
				x0 := max(x, i32(0))
				x1 := min(cell.x, width)
				cov := gray_coverage(i64(cover) * (GRAY_ONE_PIXEL * 2), rule)
				blend_span_grad(dst, y, row_off, x0, x1, cov, grad.kind, stops, inv_xf, lin_dx, lin_dy, lin_off, grad.cx, grad.cy, rad_inv_r, ox, oy, inv_sx, inv_sy, alpha)
			}
			cover += cell.cover
			area := i64(cover) * (GRAY_ONE_PIXEL * 2) - cell.area
			if area != 0 && cell.x >= 0 && cell.x < width {
				cov := gray_coverage(area, rule)
				blend_span_grad(dst, y, row_off, cell.x, cell.x + 1, cov, grad.kind, stops, inv_xf, lin_dx, lin_dy, lin_off, grad.cx, grad.cy, rad_inv_r, ox, oy, inv_sx, inv_sy, alpha)
			}
			x = cell.x + 1
			cell_idx = cell.next
		}
		if cover != 0 && x < width {
			x0 := max(x, i32(0))
			cov := gray_coverage(i64(cover) * (GRAY_ONE_PIXEL * 2), rule)
			blend_span_grad(dst, y, row_off, x0, width, cov, grad.kind, stops, inv_xf, lin_dx, lin_dy, lin_off, grad.cx, grad.cy, rad_inv_r, ox, oy, inv_sx, inv_sy, alpha)
		}
	}
}

// ============================================================================
// Transformed Shape Rasterizers (ellipse, rect, transformed path)
// ============================================================================

@(private)
svg_to_fixed_xf :: #force_inline proc "contextless" (x, y: f64, xf: Svg_Affine, ox, oy, sx, sy: f64) -> (i64, i64) {
	tx, ty := svg_affine_apply(xf, x, y)
	return i64(math.round((tx - ox) * sx * f64(GRAY_ONE_PIXEL))),
	       i64(math.round((ty - oy) * sy * f64(GRAY_ONE_PIXEL)))
}

@(private)
svg_rasterize_ellipse_affine :: proc(w: ^Gray_Worker, cx, cy, rx, ry: f64, xf: Svg_Affine, ox, oy, sx, sy: f64) {
	if rx <= 0 || ry <= 0 { return }
	K :: 0.5522847498307936
	kx := rx * K
	ky := ry * K
	x0, y0 := svg_to_fixed_xf(cx + rx, cy, xf, ox, oy, sx, sy)
	gray_move_to(w, x0, y0)

	c1x, c1y := svg_to_fixed_xf(cx + rx, cy + ky, xf, ox, oy, sx, sy)
	c2x, c2y := svg_to_fixed_xf(cx + kx, cy + ry, xf, ox, oy, sx, sy)
	px,  py  := svg_to_fixed_xf(cx, cy + ry, xf, ox, oy, sx, sy)
	gray_render_cubic(w, c1x, c1y, c2x, c2y, px, py)

	c1x, c1y = svg_to_fixed_xf(cx - kx, cy + ry, xf, ox, oy, sx, sy)
	c2x, c2y = svg_to_fixed_xf(cx - rx, cy + ky, xf, ox, oy, sx, sy)
	px,  py  = svg_to_fixed_xf(cx - rx, cy, xf, ox, oy, sx, sy)
	gray_render_cubic(w, c1x, c1y, c2x, c2y, px, py)

	c1x, c1y = svg_to_fixed_xf(cx - rx, cy - ky, xf, ox, oy, sx, sy)
	c2x, c2y = svg_to_fixed_xf(cx - kx, cy - ry, xf, ox, oy, sx, sy)
	px,  py  = svg_to_fixed_xf(cx, cy - ry, xf, ox, oy, sx, sy)
	gray_render_cubic(w, c1x, c1y, c2x, c2y, px, py)

	c1x, c1y = svg_to_fixed_xf(cx + kx, cy - ry, xf, ox, oy, sx, sy)
	c2x, c2y = svg_to_fixed_xf(cx + rx, cy - ky, xf, ox, oy, sx, sy)
	gray_render_cubic(w, c1x, c1y, c2x, c2y, x0, y0)
	gray_close_contour(w)
}

@(private)
svg_rasterize_rect_affine :: proc(w: ^Gray_Worker, x, y, rw, rh: f64, xf: Svg_Affine, ox, oy, sx, sy: f64) {
	if rw <= 0 || rh <= 0 { return }
	x0, y0 := svg_to_fixed_xf(x, y, xf, ox, oy, sx, sy)
	x1, y1 := svg_to_fixed_xf(x + rw, y, xf, ox, oy, sx, sy)
	x2, y2 := svg_to_fixed_xf(x + rw, y + rh, xf, ox, oy, sx, sy)
	x3, y3 := svg_to_fixed_xf(x, y + rh, xf, ox, oy, sx, sy)
	gray_move_to(w, x0, y0)
	gray_render_line(w, x1, y1)
	gray_render_line(w, x2, y2)
	gray_render_line(w, x3, y3)
	gray_close_contour(w)
}

// ============================================================================
// Streaming SVG 1.1 XML Document Parser & Rasterizer
// ============================================================================

@(private)
Svg_Css_Rule :: struct {
	has_fill:    bool,
	fill:        string,
	has_opacity: bool,
	opacity:     f32,
}

@(private)
Svg_Group_State :: struct {
	fill:      string,
	opacity:   f32,
	transform: Svg_Affine,
	fill_rule: Svg_Fill_Rule,
}

@(private)
svg_parse_hex_color :: proc(raw: string) -> ([4]f32, bool) {
	s := strings.trim_space(raw)
	if len(s) == 0 || s == "none" || s == "transparent" {
		return {0, 0, 0, 0}, false
	}
	if s[0] == '#' {
		hex := s[1:]
		if len(hex) == 3 {
			r, ok0 := strconv.parse_u64_of_base(hex[0:1], 16)
			g, ok1 := strconv.parse_u64_of_base(hex[1:2], 16)
			b, ok2 := strconv.parse_u64_of_base(hex[2:3], 16)
			if ok0 && ok1 && ok2 {
				return {f32(r * 17) / 255.0, f32(g * 17) / 255.0, f32(b * 17) / 255.0, 1.0}, true
			}
		} else if len(hex) == 6 {
			v, ok := strconv.parse_u64_of_base(hex, 16)
			if ok {
				return {
					f32((v >> 16) & 0xFF) / 255.0,
					f32((v >> 8) & 0xFF) / 255.0,
					f32(v & 0xFF) / 255.0,
					1.0,
				}, true
			}
		}
	}
	switch s {
	case "white": return {1, 1, 1, 1}, true
	case "black": return {0, 0, 0, 1}, true
	}
	return {0, 0, 0, 1}, true
}

@(private)
svg_parse_f64 :: proc(raw: string, fallback: f64 = 0) -> (f64, bool) {
	s := strings.trim_space(raw)
	if len(s) == 0 { return fallback, false }
	is_pct := false
	if s[len(s) - 1] == '%' {
		is_pct = true
		s = s[:len(s) - 1]
	}
	v, ok := strconv.parse_f64(s)
	if !ok { return fallback, false }
	if is_pct { v *= 0.01 }
	return v, true
}

@(private)
svg_parse_css_rules :: proc(css: string, rules: ^map[string]Svg_Css_Rule) {
	i := 0
	n := len(css)
	for i < n {
		for i < n && css[i] <= ' ' { i += 1 }
		if i >= n { break }
		sel_start := i
		for i < n && css[i] != '{' { i += 1 }
		if i >= n { break }
		sel_part := strings.trim_space(css[sel_start:i])
		i += 1 // skip '{'
		body_start := i
		for i < n && css[i] != '}' { i += 1 }
		body_part := css[body_start:i]
		if i < n { i += 1 } // skip '}'

		// Parse declarations in body_part
		rule: Svg_Css_Rule
		decls := body_part
		for decl in strings.split_iterator(&decls, ";") {
			colon := strings.index_byte(decl, ':')
			if colon < 0 { continue }
			k := strings.trim_space(decl[:colon])
			v := strings.trim_space(decl[colon + 1:])
			switch k {
			case "fill":
				rule.has_fill = true
				rule.fill = v
			case "opacity":
				if ov, ok := svg_parse_f64(v, 1.0); ok {
					rule.has_opacity = true
					rule.opacity = f32(clamp(ov, 0.0, 1.0))
				}
			}
		}

		sels := sel_part
		for sel in strings.split_iterator(&sels, ",") {
			name := strings.trim_space(sel)
			if len(name) > 1 && name[0] == '.' {
				name = name[1:]
				existing := rules[name]
				if rule.has_fill {
					existing.has_fill = true
					existing.fill = rule.fill
				}
				if rule.has_opacity {
					existing.has_opacity = true
					existing.opacity = rule.opacity
				}
				rules[name] = existing
			}
		}
	}
}

@(private)
svg_resolve_gradient :: proc(grads: ^map[string]Svg_Gradient, id: string) -> (Svg_Gradient, bool) {
	g, ok := grads[id]
	if !ok { return {}, false }
	// Resolve chained xlink:href inheritance (stops + missing geometry attributes)
	cur_href := g.href
	for depth := 0; depth < 8 && len(cur_href) > 0; depth += 1 {
		ref_id := cur_href
		if len(ref_id) > 0 && ref_id[0] == '#' {
			ref_id = ref_id[1:]
		}
		parent, pok := grads[ref_id]
		if !pok { break }
		if len(g.stops) == 0 && len(parent.stops) > 0 {
			g.stops = parent.stops
		}
		if !g.has_x1 && parent.has_x1 { g.x1 = parent.x1; g.has_x1 = true }
		if !g.has_y1 && parent.has_y1 { g.y1 = parent.y1; g.has_y1 = true }
		if !g.has_x2 && parent.has_x2 { g.x2 = parent.x2; g.has_x2 = true }
		if !g.has_y2 && parent.has_y2 { g.y2 = parent.y2; g.has_y2 = true }
		if !g.has_cx && parent.has_cx { g.cx = parent.cx; g.has_cx = true }
		if !g.has_cy && parent.has_cy { g.cy = parent.cy; g.has_cy = true }
		if !g.has_r  && parent.has_r  { g.r  = parent.r;  g.has_r  = true }
		if !g.has_transform && parent.has_transform {
			g.transform = parent.transform
			g.has_transform = true
		}
		cur_href = parent.href
	}
	if !g.has_transform {
		g.transform = svg_affine_identity()
	}
	return g, true
}

@(private)
Svg_Attr :: struct {
	name:  string,
	value: string,
}

@(private)
svg_find_attr :: proc(attrs: []Svg_Attr, key: string) -> (string, bool) {
	for a in attrs {
		if a.name == key {
			return a.value, true
		}
	}
	return "", false
}

// Rasterizes a complete SVG 1.1 XML document string into a straight-alpha 8-bit sRGB RGBA buffer.
rasterize_svg_document :: proc(
	svg_data: string,
	width, height: i32,
	allocator := context.allocator,
) -> []u8 {
	if width <= 0 || height <= 0 || len(svg_data) == 0 {
		return nil
	}

	pixels := make([]u8, int(width) * int(height) * 4, allocator)
	worker: Gray_Worker
	gray_worker_init(&worker, width, height, context.temp_allocator)

	viewbox := Svg_ViewBox{0, 0, f32(width), f32(height)}
	sx := f64(1.0)
	sy := f64(1.0)
	ox := f64(0.0)
	oy := f64(0.0)
	inv_sx := f64(1.0)
	inv_sy := f64(1.0)

	grads := make(map[string]Svg_Gradient, 64, context.temp_allocator)
	css_rules := make(map[string]Svg_Css_Rule, 32, context.temp_allocator)

	group_stack: [32]Svg_Group_State
	group_depth := 1
	group_stack[0] = {
		fill      = "#000000",
		opacity   = 1.0,
		transform = svg_affine_identity(),
		fill_rule = .Non_Zero,
	}

	in_defs := false
	cur_grad_id := ""
	has_cur_grad := false
	attrs_buf: [24]Svg_Attr

	i := 0
	n := len(svg_data)
	for i < n {
		// Find next '<'
		for i < n && svg_data[i] != '<' { i += 1 }
		if i >= n { break }
		i += 1
		if i >= n { break }

		// Skip XML comments <!-- ... --> and <?...?> / <!...>
		if svg_data[i] == '!' {
			if i + 2 < n && svg_data[i + 1] == '-' && svg_data[i + 2] == '-' {
				end_c := strings.index(svg_data[i + 3:], "-->")
				if end_c < 0 { break }
				i += 3 + end_c + 3
			} else {
				for i < n && svg_data[i] != '>' { i += 1 }
				if i < n { i += 1 }
			}
			continue
		}
		if svg_data[i] == '?' {
			end_p := strings.index(svg_data[i + 1:], "?>")
			if end_p < 0 { break }
			i += 1 + end_p + 2
			continue
		}

		// Closing tag </...>
		if svg_data[i] == '/' {
			i += 1
			tstart := i
			for i < n && svg_data[i] != '>' && svg_data[i] > ' ' { i += 1 }
			tname := svg_data[tstart:i]
			for i < n && svg_data[i] != '>' { i += 1 }
			if i < n { i += 1 }
			switch tname {
			case "defs":
				in_defs = false
			case "linearGradient", "radialGradient":
				has_cur_grad = false
				cur_grad_id = ""
			case "g":
				if group_depth > 1 { group_depth -= 1 }
			}
			continue
		}

		// Opening / self-closing tag
		tstart := i
		for i < n && svg_data[i] > ' ' && svg_data[i] != '/' && svg_data[i] != '>' {
			i += 1
		}
		tname := svg_data[tstart:i]

		attr_count := 0
		self_closing := false
		for i < n {
			for i < n && svg_data[i] <= ' ' { i += 1 }
			if i >= n { break }
			if svg_data[i] == '/' {
				self_closing = true
				i += 1
				if i < n && svg_data[i] == '>' { i += 1 }
				break
			}
			if svg_data[i] == '>' {
				i += 1
				break
			}
			kstart := i
			for i < n && svg_data[i] != '=' && svg_data[i] > ' ' && svg_data[i] != '>' && svg_data[i] != '/' {
				i += 1
			}
			kname := svg_data[kstart:i]
			// Strip XML namespace prefix like xlink:href -> href
			if colon := strings.index_byte(kname, ':'); colon >= 0 {
				kname = kname[colon + 1:]
			}
			for i < n && svg_data[i] <= ' ' { i += 1 }
			val := ""
			if i < n && svg_data[i] == '=' {
				i += 1
				for i < n && svg_data[i] <= ' ' { i += 1 }
				if i < n && (svg_data[i] == '"' || svg_data[i] == '\'') {
					quote := svg_data[i]
					i += 1
					vstart := i
					for i < n && svg_data[i] != quote { i += 1 }
					val = svg_data[vstart:i]
					if i < n { i += 1 }
				}
			}
			if attr_count < len(attrs_buf) {
				attrs_buf[attr_count] = {name = kname, value = val}
				attr_count += 1
			}
		}
		attrs := attrs_buf[:attr_count]

		switch tname {
		case "svg":
			if vb_str, ok := svg_find_attr(attrs, "viewBox"); ok {
				p := Svg_Parser{src = vb_str, pos = 0}
				vx, ok0 := svg_read_number(&p)
				vy, ok1 := svg_read_number(&p)
				vw, ok2 := svg_read_number(&p)
				vh, ok3 := svg_read_number(&p)
				if ok0 && ok1 && ok2 && ok3 && vw > 0 && vh > 0 {
					viewbox = {f32(vx), f32(vy), f32(vw), f32(vh)}
					ox = vx
					oy = vy
					sx = f64(width) / vw
					sy = f64(height) / vh
					inv_sx = vw / f64(width)
					inv_sy = vh / f64(height)
				}
			}

		case "style":
			if !self_closing {
				end_style := strings.index(svg_data[i:], "</style>")
				if end_style >= 0 {
					svg_parse_css_rules(svg_data[i:i + end_style], &css_rules)
					i += end_style + len("</style>")
				}
			}

		case "defs":
			if !self_closing { in_defs = true }

		case "linearGradient", "radialGradient":
			g: Svg_Gradient
			g.kind = tname == "linearGradient" ? .Linear : .Radial
			g.id, _ = svg_find_attr(attrs, "id")
			g.href, _ = svg_find_attr(attrs, "href")
			g.transform = svg_affine_identity()
			if s, ok := svg_find_attr(attrs, "x1"); ok { g.x1, g.has_x1 = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "y1"); ok { g.y1, g.has_y1 = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "x2"); ok { g.x2, g.has_x2 = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "y2"); ok { g.y2, g.has_y2 = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "cx"); ok { g.cx, g.has_cx = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "cy"); ok { g.cy, g.has_cy = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "r");  ok { g.r,  g.has_r  = svg_parse_f64(s) }
			if s, ok := svg_find_attr(attrs, "gradientTransform"); ok {
				g.transform = svg_parse_transform(s)
				g.has_transform = true
			}
			g.stops = make([dynamic]Svg_Gradient_Stop, 0, 4, context.temp_allocator)
			if len(g.id) > 0 {
				grads[g.id] = g
				if !self_closing {
					cur_grad_id = g.id
					has_cur_grad = true
				}
			}

		case "stop":
			if has_cur_grad {
				if gp, exists := &grads[cur_grad_id]; exists {
					off := f64(0)
					if s, ok := svg_find_attr(attrs, "offset"); ok {
						off, _ = svg_parse_f64(s, 0)
					}
					sc := [4]f32{0, 0, 0, 1}
					if s, ok := svg_find_attr(attrs, "stop-color"); ok {
						if parsed, cok := svg_parse_hex_color(s); cok {
							sc = parsed
						}
					}
					if s, ok := svg_find_attr(attrs, "stop-opacity"); ok {
						if oa, ook := svg_parse_f64(s, 1.0); ook {
							sc.a *= f32(clamp(oa, 0.0, 1.0))
						}
					}
					append(&gp.stops, Svg_Gradient_Stop{offset = off, color = sc})
				}
			}

		case "g":
			if !self_closing && group_depth < len(group_stack) {
				st := group_stack[group_depth - 1]
				if s, ok := svg_find_attr(attrs, "fill"); ok { st.fill = s }
				if s, ok := svg_find_attr(attrs, "opacity"); ok {
					if ov, ook := svg_parse_f64(s, 1.0); ook {
						st.opacity *= f32(clamp(ov, 0.0, 1.0))
					}
				}
				if s, ok := svg_find_attr(attrs, "transform"); ok {
					st.transform = svg_affine_mul(st.transform, svg_parse_transform(s))
				}
				if s, ok := svg_find_attr(attrs, "fill-rule"); ok && s == "evenodd" {
					st.fill_rule = .Even_Odd
				}
				group_stack[group_depth] = st
				group_depth += 1
			}

		case "path", "circle", "ellipse", "rect":
			if in_defs { continue }
			st := group_stack[group_depth - 1]
			fill_str := st.fill
			opacity := st.opacity
			xf := st.transform
			rule := st.fill_rule

			// Apply CSS class rule if present
			if cls, ok := svg_find_attr(attrs, "class"); ok {
				if cr, rok := css_rules[strings.trim_space(cls)]; rok {
					if cr.has_fill { fill_str = cr.fill }
					if cr.has_opacity { opacity *= cr.opacity }
				}
			}
			// Explicit attributes override CSS class
			if s, ok := svg_find_attr(attrs, "fill"); ok { fill_str = s }
			if s, ok := svg_find_attr(attrs, "opacity"); ok {
				if ov, ook := svg_parse_f64(s, 1.0); ook {
					opacity *= f32(clamp(ov, 0.0, 1.0))
				}
			}
			if s, ok := svg_find_attr(attrs, "fill-opacity"); ok {
				if ov, ook := svg_parse_f64(s, 1.0); ook {
					opacity *= f32(clamp(ov, 0.0, 1.0))
				}
			}
			if s, ok := svg_find_attr(attrs, "fill-rule"); ok {
				rule = s == "evenodd" ? .Even_Odd : .Non_Zero
			}
			if s, ok := svg_find_attr(attrs, "transform"); ok {
				xf = svg_affine_mul(xf, svg_parse_transform(s))
			}

			if fill_str == "none" || opacity <= 0 { continue }

			gray_worker_reset(&worker)
			switch tname {
			case "path":
				if d, ok := svg_find_attr(attrs, "d"); ok && len(d) > 0 {
					svg_rasterize_path(&worker, d, ox, oy, sx, sy)
				}
			case "circle":
				cx_s, _ := svg_find_attr(attrs, "cx")
				cy_s, _ := svg_find_attr(attrs, "cy")
				r_s, _  := svg_find_attr(attrs, "r")
				cx, _ := svg_parse_f64(cx_s, 0)
				cy, _ := svg_parse_f64(cy_s, 0)
				r, _  := svg_parse_f64(r_s, 0)
				svg_rasterize_ellipse_affine(&worker, cx, cy, r, r, xf, ox, oy, sx, sy)
			case "ellipse":
				cx_s, _ := svg_find_attr(attrs, "cx")
				cy_s, _ := svg_find_attr(attrs, "cy")
				rx_s, _ := svg_find_attr(attrs, "rx")
				ry_s, _ := svg_find_attr(attrs, "ry")
				cx, _ := svg_parse_f64(cx_s, 0)
				cy, _ := svg_parse_f64(cy_s, 0)
				rx, _ := svg_parse_f64(rx_s, 0)
				ry, _ := svg_parse_f64(ry_s, 0)
				svg_rasterize_ellipse_affine(&worker, cx, cy, rx, ry, xf, ox, oy, sx, sy)
			case "rect":
				x_s, _ := svg_find_attr(attrs, "x")
				y_s, _ := svg_find_attr(attrs, "y")
				w_s, _ := svg_find_attr(attrs, "width")
				h_s, _ := svg_find_attr(attrs, "height")
				rx, _ := svg_parse_f64(x_s, 0)
				ry, _ := svg_parse_f64(y_s, 0)
				rw, _ := svg_parse_f64(w_s, 0)
				rh, _ := svg_parse_f64(h_s, 0)
				svg_rasterize_rect_affine(&worker, rx, ry, rw, rh, xf, ox, oy, sx, sy)
			}

			if strings.has_prefix(fill_str, "url(#") && strings.has_suffix(fill_str, ")") {
				gid := fill_str[5:len(fill_str) - 1]
				if resolved, gok := svg_resolve_gradient(&grads, gid); gok {
					g_copy := resolved
					gray_sweep_blend_gradient(&worker, pixels, width, height, &g_copy, opacity, rule, ox, oy, inv_sx, inv_sy)
				}
			} else if sc, cok := svg_parse_hex_color(fill_str); cok {
				gray_sweep_blend(&worker, pixels, width, height, sc.r, sc.g, sc.b, sc.a * opacity, rule)
			}
		}
	}
	_ = viewbox
	return pixels
}

// Rasterizes a full SVG 1.1 XML document string and uploads it as a ready Sati Image_Handle.
load_svg_document :: proc(
	svg_data: string,
	width, height: i32,
	ctx: ^Context = nil,
) -> Image_Handle {
	pixels := rasterize_svg_document(svg_data, width, height, context.temp_allocator)
	if len(pixels) == 0 {
		return INVALID_IMAGE_HANDLE
	}
	return load_image_rgba(pixels, width, height, false, ctx)
}
