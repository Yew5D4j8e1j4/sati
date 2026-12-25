package sati

// Analytic 256-level anti-aliased SVG path parser & rasterizer for Sati.
// Rasterizer ported directly from Qt's qtbase/src/gui/painting/qgrayraster.c
// (FreeType smooth scan-converter: gray_render_scanline, gray_render_line,
// gray_render_conic, gray_render_cubic, gray_sweep).
// SVG path parser implements full W3C SVG 1.1 path grammar including compact
// arc flags (e.g. "a10 10 0 01-2 5") and F.6.5/F.6.6 elliptical arc-to-cubic.

import "core:math"
import "core:slice"
import "core:strconv"

Svg_Fill_Rule :: enum u8 {
	Non_Zero,
	Even_Odd,
}

Svg_Layer :: struct {
	path:      string,
	color:     RGBA,          // Linear RGBA (converted via color_from_srgb)
	opacity:   f32,           // 0..1; 0 defaults to 1.0 when color.a > 0
	fill_rule: Svg_Fill_Rule,
}

Svg_ViewBox :: struct {
	x, y, width, height: f32,
}

// ============================================================================
// Part 1: Qt qgrayraster.c port (exact 24.8 fixed-point analytic scan-converter)
// ============================================================================

@(private)
GRAY_PIXEL_BITS :: 8
@(private)
GRAY_ONE_PIXEL  :: i64(1 << GRAY_PIXEL_BITS)

@(private)
Gray_Cell :: struct {
	x:     i32,
	cover: i32,
	area:  i64,
	next:  i32, // index into worker.cells, -1 = nil
}

@(private)
Gray_Worker :: struct {
	min_ex, max_ex: i32,
	min_ey, max_ey: i32,
	count_ex:       i32,
	count_ey:       i32,

	ex, ey:         i32,
	area:           i64,
	cover:          i32,
	invalid:        bool,

	x, y:           i64, // current pen position in 24.8 fixed point
	start_x:        i64,
	start_y:        i64,
	contour_open:   bool,

	ycells:         []i32,
	cells:          [dynamic]Gray_Cell,
}

@(private)
gray_trunc :: #force_inline proc "contextless" (x: i64) -> i32 {
	return i32(x >> GRAY_PIXEL_BITS)
}

@(private)
gray_fract :: #force_inline proc "contextless" (x: i64) -> i32 {
	return i32(x & (GRAY_ONE_PIXEL - 1))
}

@(private)
gray_div_mod :: #force_inline proc "contextless" (dividend, divisor: i64) -> (q: i32, r: i32) {
	q64 := dividend / divisor
	r64 := dividend % divisor
	if r64 < 0 {
		q64 -= 1
		r64 += divisor
	}
	return i32(q64), i32(r64)
}

@(private)
gray_hypot :: #force_inline proc "contextless" (dx, dy: i64) -> i64 {
	ax := dx < 0 ? -dx : dx
	ay := dy < 0 ? -dy : dy
	return ax > ay ? ax + ((3 * ay) >> 3) : ay + ((3 * ax) >> 3)
}

@(private)
gray_worker_init :: proc(w: ^Gray_Worker, width, height: i32, allocator := context.temp_allocator) {
	w.min_ex = 0
	w.min_ey = 0
	w.max_ex = width
	w.max_ey = height
	w.count_ex = width
	w.count_ey = height
	w.invalid = true
	w.ycells = make([]i32, int(height), allocator)
	slice.fill(w.ycells, -1)
	w.cells = make([dynamic]Gray_Cell, 0, int(height) * 8, allocator)
}

@(private)
gray_worker_reset :: proc(w: ^Gray_Worker) {
	slice.fill(w.ycells, -1)
	clear(&w.cells)
	w.area = 0
	w.cover = 0
	w.invalid = true
	w.contour_open = false
}

@(private)
gray_record_cell :: proc(w: ^Gray_Worker) {
	if w.area == 0 && w.cover == 0 {
		return
	}
	if w.ey < 0 || w.ey >= w.count_ey {
		return
	}
	x := w.ex
	if x > w.count_ex {
		x = w.count_ex
	}

	prev_idx := i32(-1)
	cur_idx := w.ycells[w.ey]
	for cur_idx >= 0 {
		cell := &w.cells[cur_idx]
		if cell.x > x {
			break
		}
		if cell.x == x {
			cell.area += w.area
			cell.cover += w.cover
			return
		}
		prev_idx = cur_idx
		cur_idx = cell.next
	}

	new_idx := i32(len(w.cells))
	append(&w.cells, Gray_Cell{
		x     = x,
		cover = w.cover,
		area  = w.area,
		next  = cur_idx,
	})
	if prev_idx < 0 {
		w.ycells[w.ey] = new_idx
	} else {
		w.cells[prev_idx].next = new_idx
	}
}

@(private)
gray_set_cell :: proc(w: ^Gray_Worker, ex_in, ey_in: i32) {
	ey := ey_in - w.min_ey
	ex := ex_in
	if ex > w.max_ex {
		ex = w.max_ex
	}
	ex -= w.min_ex
	if ex < 0 {
		ex = -1
	}

	if ex != w.ex || ey != w.ey {
		if !w.invalid {
			gray_record_cell(w)
		}
		w.area = 0
		w.cover = 0
		w.ex = ex
		w.ey = ey
	}
	w.invalid = (u32(ey) >= u32(w.count_ey)) || (ex >= w.count_ex)
}

@(private)
gray_start_cell :: proc(w: ^Gray_Worker, ex_in, ey_in: i32) {
	ex := ex_in
	if ex > w.max_ex {
		ex = w.max_ex
	}
	if ex < w.min_ex {
		ex = w.min_ex - 1
	}
	w.area = 0
	w.cover = 0
	w.ex = ex - w.min_ex
	w.ey = ey_in - w.min_ey
	w.invalid = false
	gray_set_cell(w, ex, ey_in)
}

@(private)
gray_render_scanline :: proc(w: ^Gray_Worker, ey: i32, x1: i64, y1_in: i32, x2: i64, y2: i32) {
	ex1 := gray_trunc(x1)
	ex2 := gray_trunc(x2)
	y1 := y1_in

	if y1 == y2 {
		gray_set_cell(w, ex2, ey)
		return
	}

	fx1 := gray_fract(x1)
	fx2 := gray_fract(x2)

	if ex1 == ex2 {
		dy := y2 - y1
		w.area += i64(fx1 + fx2) * i64(dy)
		w.cover += dy
		return
	}

	dx := x2 - x1
	dy := i64(y2 - y1)
	p: i64
	first: i32
	incr: i32
	if dx > 0 {
		p = i64(GRAY_ONE_PIXEL - i64(fx1)) * dy
		first = i32(GRAY_ONE_PIXEL)
		incr = 1
	} else {
		p = i64(fx1) * dy
		first = 0
		incr = -1
		dx = -dx
	}

	delta, mod := gray_div_mod(p, dx)
	w.area += i64(fx1 + first) * i64(delta)
	w.cover += delta
	y1 += delta
	ex1 += incr
	gray_set_cell(w, ex1, ey)

	if ex1 != ex2 {
		p = GRAY_ONE_PIXEL * dy
		lift, rem := gray_div_mod(p, dx)
		for ex1 != ex2 {
			delta = lift
			mod += rem
			if i64(mod) >= dx {
				mod -= i32(dx)
				delta += 1
			}
			w.area += GRAY_ONE_PIXEL * i64(delta)
			w.cover += delta
			y1 += delta
			ex1 += incr
			gray_set_cell(w, ex1, ey)
		}
	}
	fx1 = i32(GRAY_ONE_PIXEL) - first

	rem_dy := y2 - y1
	w.area += i64(fx1 + fx2) * i64(rem_dy)
	w.cover += rem_dy
}

@(private)
gray_render_line :: proc(w: ^Gray_Worker, to_x, to_y: i64) {
	ey1 := gray_trunc(w.y)
	ey2 := gray_trunc(to_y)

	if (ey1 >= w.max_ey && ey2 >= w.max_ey) || (ey1 < w.min_ey && ey2 < w.min_ey) {
		w.x = to_x
		w.y = to_y
		return
	}

	fy1 := gray_fract(w.y)
	fy2 := gray_fract(to_y)

	if ey1 == ey2 {
		gray_render_scanline(w, ey1, w.x, fy1, to_x, fy2)
		w.x = to_x
		w.y = to_y
		return
	}

	dx := to_x - w.x
	dy := to_y - w.y

	if dx == 0 {
		ex := gray_trunc(w.x)
		two_fx := i64(gray_fract(w.x)) << 1
		first: i32 = dy > 0 ? i32(GRAY_ONE_PIXEL) : 0
		delta := first - fy1
		w.area += two_fx * i64(delta)
		w.cover += delta

		delta = first + first - i32(GRAY_ONE_PIXEL)
		area := two_fx * i64(delta)
		max_ey1 := w.count_ey + w.min_ey

		if dy < 0 {
			if ey1 > max_ey1 {
				ey1 = max_ey1 > ey2 ? max_ey1 : ey2
			} else {
				ey1 -= 1
			}
			gray_set_cell(w, ex, ey1)
			for ey1 > ey2 && ey1 >= w.min_ey {
				w.area += area
				w.cover += delta
				ey1 -= 1
				gray_set_cell(w, ex, ey1)
			}
			if ey1 != ey2 {
				ey1 = ey2
				gray_set_cell(w, ex, ey1)
			}
		} else {
			if ey1 < w.min_ey {
				ey1 = w.min_ey < ey2 ? w.min_ey : ey2
			} else {
				ey1 += 1
			}
			gray_set_cell(w, ex, ey1)
			for ey1 < ey2 && ey1 < max_ey1 {
				w.area += area
				w.cover += delta
				ey1 += 1
				gray_set_cell(w, ex, ey1)
			}
			if ey1 != ey2 {
				ey1 = ey2
				gray_set_cell(w, ex, ey1)
			}
		}

		delta = fy2 - i32(GRAY_ONE_PIXEL) + first
		w.area += two_fx * i64(delta)
		w.cover += delta
		w.x = to_x
		w.y = to_y
		return
	}

	p: i64
	first: i32
	incr: i32
	if dy > 0 {
		p = i64(GRAY_ONE_PIXEL - i64(fy1)) * dx
		first = i32(GRAY_ONE_PIXEL)
		incr = 1
	} else {
		p = i64(fy1) * dx
		first = 0
		incr = -1
		dy = -dy
	}

	delta, mod := gray_div_mod(p, dy)
	x := w.x + i64(delta)
	gray_render_scanline(w, ey1, w.x, fy1, x, first)
	ey1 += incr
	gray_set_cell(w, gray_trunc(x), ey1)

	if ey1 != ey2 {
		p = GRAY_ONE_PIXEL * dx
		lift, rem := gray_div_mod(p, dy)
		for ey1 != ey2 {
			delta = lift
			mod += rem
			if i64(mod) >= dy {
				mod -= i32(dy)
				delta += 1
			}
			x2 := x + i64(delta)
			gray_render_scanline(w, ey1, x, i32(GRAY_ONE_PIXEL) - first, x2, first)
			x = x2
			ey1 += incr
			gray_set_cell(w, gray_trunc(x), ey1)
		}
	}

	gray_render_scanline(w, ey1, x, i32(GRAY_ONE_PIXEL) - first, to_x, fy2)
	w.x = to_x
	w.y = to_y
}

@(private)
gray_move_to :: proc(w: ^Gray_Worker, x, y: i64) {
	if w.contour_open {
		if w.x != w.start_x || w.y != w.start_y {
			gray_render_line(w, w.start_x, w.start_y)
		}
	}
	if !w.invalid {
		gray_record_cell(w)
	}
	gray_start_cell(w, gray_trunc(x), gray_trunc(y))
	w.x = x
	w.y = y
	w.start_x = x
	w.start_y = y
	w.contour_open = true
}

@(private)
gray_close_contour :: proc(w: ^Gray_Worker) {
	if w.contour_open {
		if w.x != w.start_x || w.y != w.start_y {
			gray_render_line(w, w.start_x, w.start_y)
		}
		w.contour_open = false
	}
}

@(private)
gray_split_conic :: proc(base: [][2]i64) {
	base[4].x = base[2].x
	b := base[1].x
	a := (base[2].x + b) / 2
	base[3].x = a
	b = (base[0].x + b) / 2
	base[1].x = b
	base[2].x = (a + b) / 2

	base[4].y = base[2].y
	b = base[1].y
	a = (base[2].y + b) / 2
	base[3].y = a
	b = (base[0].y + b) / 2
	base[1].y = b
	base[2].y = (a + b) / 2
}

@(private)
gray_render_conic :: proc(w: ^Gray_Worker, cx, cy, tx, ty: i64) {
	bez_stack: [16 * 2 + 1][2]i64
	top := 0
	bez_stack[0] = {tx, ty}
	bez_stack[1] = {cx, cy}
	bez_stack[2] = {w.x, w.y}

	if (gray_trunc(bez_stack[0].y) >= w.max_ey && gray_trunc(bez_stack[1].y) >= w.max_ey && gray_trunc(bez_stack[2].y) >= w.max_ey) ||
	   (gray_trunc(bez_stack[0].y) < w.min_ey && gray_trunc(bez_stack[1].y) < w.min_ey && gray_trunc(bez_stack[2].y) < w.min_ey) {
		w.x = tx
		w.y = ty
		return
	}

	dx := abs(bez_stack[2].x + bez_stack[0].x - 2 * bez_stack[1].x)
	dy := abs(bez_stack[2].y + bez_stack[0].y - 2 * bez_stack[1].y)
	if dx < dy {
		dx = dy
	}

	draw := u32(1)
	for dx > GRAY_ONE_PIXEL / 4 && draw < (1 << 16) {
		dx >>= 2
		draw <<= 1
	}

	for {
		split := u32(1)
		for (draw & split) == 0 && top + 4 < len(bez_stack) {
			gray_split_conic(bez_stack[top:])
			top += 2
			split <<= 1
		}
		gray_render_line(w, bez_stack[top].x, bez_stack[top].y)
		draw -= 1
		if draw == 0 {
			break
		}
		top -= 2
	}
}

@(private)
gray_split_cubic :: proc(base: [][2]i64) {
	base[6].x = base[3].x
	c := base[1].x
	d := base[2].x
	a := (base[0].x + c) / 2
	base[1].x = a
	b := (base[3].x + d) / 2
	base[5].x = b
	c = (c + d) / 2
	a = (a + c) / 2
	base[2].x = a
	b = (b + c) / 2
	base[4].x = b
	base[3].x = (a + b) / 2

	base[6].y = base[3].y
	c = base[1].y
	d = base[2].y
	a = (base[0].y + c) / 2
	base[1].y = a
	b = (base[3].y + d) / 2
	base[5].y = b
	c = (c + d) / 2
	a = (a + c) / 2
	base[2].y = a
	b = (b + c) / 2
	base[4].y = b
	base[3].y = (a + b) / 2
}

@(private)
gray_render_cubic :: proc(w: ^Gray_Worker, c1x, c1y, c2x, c2y, tx, ty: i64) {
	bez_stack: [16 * 3 + 1][2]i64
	top := 0
	bez_stack[0] = {tx, ty}
	bez_stack[1] = {c2x, c2y}
	bez_stack[2] = {c1x, c1y}
	bez_stack[3] = {w.x, w.y}

	if (gray_trunc(bez_stack[0].y) >= w.max_ey && gray_trunc(bez_stack[1].y) >= w.max_ey &&
	    gray_trunc(bez_stack[2].y) >= w.max_ey && gray_trunc(bez_stack[3].y) >= w.max_ey) ||
	   (gray_trunc(bez_stack[0].y) < w.min_ey && gray_trunc(bez_stack[1].y) < w.min_ey &&
	    gray_trunc(bez_stack[2].y) < w.min_ey && gray_trunc(bez_stack[3].y) < w.min_ey) {
		w.x = tx
		w.y = ty
		return
	}

	for {
		arc := bez_stack[top:]
		dx := arc[3].x - arc[0].x
		dy := arc[3].y - arc[0].y
		L := gray_hypot(dx, dy)

		need_split := false
		if L >= (1 << 23) {
			need_split = true
		} else {
			s_limit := L * (GRAY_ONE_PIXEL / 6)
			dx1 := arc[1].x - arc[0].x
			dy1 := arc[1].y - arc[0].y
			dx2 := arc[2].x - arc[0].x
			dy2 := arc[2].y - arc[0].y
			s1 := abs(dy * dx1 - dx * dy1)
			s2 := abs(dy * dx2 - dx * dy2)
			if s1 > s_limit || s2 > s_limit {
				need_split = true
			} else if dx1 * (dx1 - dx) + dy1 * (dy1 - dy) > 0 ||
			          dx2 * (dx2 - dx) + dy2 * (dy2 - dy) > 0 {
				need_split = true
			}
		}

		if need_split && top + 6 < len(bez_stack) {
			gray_split_cubic(bez_stack[top:])
			top += 3
			continue
		}

		gray_render_line(w, arc[0].x, arc[0].y)
		if top == 0 {
			return
		}
		top -= 3
	}
}

@(private)
gray_coverage :: #force_inline proc "contextless" (area: i64, rule: Svg_Fill_Rule) -> u8 {
	cov := int(area >> (GRAY_PIXEL_BITS * 2 + 1 - 8))
	if cov < 0 {
		cov = -cov
	}
	if rule == .Even_Odd {
		cov &= 511
		if cov > 256 {
			cov = 512 - cov
		} else if cov == 256 {
			cov = 255
		}
	} else {
		if cov >= 256 {
			cov = 255
		}
	}
	return u8(cov)
}

// Sweeps accumulated cells and composites straight sRGB color over `dst` (RGBA8 straight alpha).
@(private)
gray_sweep_blend :: proc(
	w: ^Gray_Worker,
	dst: []u8,
	width, height: i32,
	sr, sg, sb: f32,
	alpha: f32,
	rule: Svg_Fill_Rule,
) {
	gray_close_contour(w)
	if !w.invalid {
		gray_record_cell(w)
	}
	if len(w.cells) == 0 {
		return
	}

	blend_span :: #force_inline proc(dst: []u8, row_off, x0, x1: i32, cov: u8, sr, sg, sb, alpha: f32) {
		if cov == 0 || x1 <= x0 {
			return
		}
		sa := (f32(cov) / 255.0) * alpha
		if sa <= 0 {
			return
		}
		inv_sa := 1.0 - sa
		for x := x0; x < x1; x += 1 {
			idx := int(row_off + x * 4)
			dr := f32(dst[idx + 0]) / 255.0
			dg := f32(dst[idx + 1]) / 255.0
			db := f32(dst[idx + 2]) / 255.0
			da := f32(dst[idx + 3]) / 255.0

			out_a := sa + da * inv_sa
			if out_a > 0.0001 {
				out_r := (sr * sa + dr * da * inv_sa) / out_a
				out_g := (sg * sa + dg * da * inv_sa) / out_a
				out_b := (sb * sa + db * da * inv_sa) / out_a
				dst[idx + 0] = u8(clamp(out_r * 255.0 + 0.5, 0, 255))
				dst[idx + 1] = u8(clamp(out_g * 255.0 + 0.5, 0, 255))
				dst[idx + 2] = u8(clamp(out_b * 255.0 + 0.5, 0, 255))
				dst[idx + 3] = u8(clamp(out_a * 255.0 + 0.5, 0, 255))
			}
		}
	}

	for y := i32(0); y < height; y += 1 {
		cell_idx := w.ycells[y]
		if cell_idx < 0 {
			continue
		}
		row_off := y * width * 4
		cover: i32 = 0
		x: i32 = 0
		for cell_idx >= 0 {
			cell := w.cells[cell_idx]
			if cell.x > x && cover != 0 {
				x0 := max(x, i32(0))
				x1 := min(cell.x, width)
				cov := gray_coverage(i64(cover) * (GRAY_ONE_PIXEL * 2), rule)
				blend_span(dst, row_off, x0, x1, cov, sr, sg, sb, alpha)
			}
			cover += cell.cover
			area := i64(cover) * (GRAY_ONE_PIXEL * 2) - cell.area
			if area != 0 && cell.x >= 0 && cell.x < width {
				cov := gray_coverage(area, rule)
				blend_span(dst, row_off, cell.x, cell.x + 1, cov, sr, sg, sb, alpha)
			}
			x = cell.x + 1
			cell_idx = cell.next
		}
		if cover != 0 && x < width {
			x0 := max(x, i32(0))
			cov := gray_coverage(i64(cover) * (GRAY_ONE_PIXEL * 2), rule)
			blend_span(dst, row_off, x0, width, cov, sr, sg, sb, alpha)
		}
	}
}

// ============================================================================
// Part 2: W3C SVG 1.1 Path Parser (all commands M/L/H/V/C/S/Q/T/A/Z)
// ============================================================================

@(private)
Svg_Parser :: struct {
	src: string,
	pos: int,
}

@(private)
svg_skip_ws_comma :: proc(p: ^Svg_Parser) {
	for p.pos < len(p.src) {
		c := p.src[p.pos]
		if c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ',' {
			p.pos += 1
		} else {
			break
		}
	}
}

@(private)
svg_is_cmd :: proc(c: u8) -> bool {
	switch c {
	case 'M', 'm', 'L', 'l', 'H', 'h', 'V', 'v', 'C', 'c', 'S', 's', 'Q', 'q', 'T', 't', 'A', 'a', 'Z', 'z':
		return true
	}
	return false
}

@(private)
svg_read_number :: proc(p: ^Svg_Parser) -> (val: f64, ok: bool) {
	svg_skip_ws_comma(p)
	if p.pos >= len(p.src) {
		return 0, false
	}
	start := p.pos
	if p.src[p.pos] == '+' || p.src[p.pos] == '-' {
		p.pos += 1
	}
	has_digits := false
	for p.pos < len(p.src) && p.src[p.pos] >= '0' && p.src[p.pos] <= '9' {
		p.pos += 1
		has_digits = true
	}
	if p.pos < len(p.src) && p.src[p.pos] == '.' {
		p.pos += 1
		for p.pos < len(p.src) && p.src[p.pos] >= '0' && p.src[p.pos] <= '9' {
			p.pos += 1
			has_digits = true
		}
	}
	if !has_digits {
		p.pos = start
		return 0, false
	}
	if p.pos < len(p.src) && (p.src[p.pos] == 'e' || p.src[p.pos] == 'E') {
		exp_start := p.pos
		p.pos += 1
		if p.pos < len(p.src) && (p.src[p.pos] == '+' || p.src[p.pos] == '-') {
			p.pos += 1
		}
		exp_digits := false
		for p.pos < len(p.src) && p.src[p.pos] >= '0' && p.src[p.pos] <= '9' {
			p.pos += 1
			exp_digits = true
		}
		if !exp_digits {
			p.pos = exp_start
		}
	}
	return strconv.parse_f64(p.src[start:p.pos])
}

// Arc flags in SVG can be single '0'/'1' characters with NO separator (e.g. "01-2.28").
@(private)
svg_read_flag :: proc(p: ^Svg_Parser) -> (flag: bool, ok: bool) {
	svg_skip_ws_comma(p)
	if p.pos >= len(p.src) {
		return false, false
	}
	c := p.src[p.pos]
	if c == '0' {
		p.pos += 1
		return false, true
	}
	if c == '1' {
		p.pos += 1
		return true, true
	}
	return false, false
}

// Converts an SVG elliptical arc to 1..4 cubic Bezier segments (W3C SVG 1.1 F.6.5/F.6.6).
@(private)
svg_emit_arc :: proc(
	w: ^Gray_Worker,
	x1, y1, rx_in, ry_in, x_rot_deg: f64,
	large_arc, sweep: bool,
	x2, y2: f64,
	to_fixed: proc(x, y: f64, ox, oy, sx, sy: f64) -> (i64, i64),
	ox, oy, sx, sy: f64,
) {
	if x1 == x2 && y1 == y2 {
		return
	}
	rx := abs(rx_in)
	ry := abs(ry_in)
	if rx < 1e-9 || ry < 1e-9 {
		fx, fy := to_fixed(x2, y2, ox, oy, sx, sy)
		gray_render_line(w, fx, fy)
		return
	}

	phi := x_rot_deg * math.PI / 180.0
	cos_phi := math.cos(phi)
	sin_phi := math.sin(phi)

	dx2 := (x1 - x2) * 0.5
	dy2 := (y1 - y2) * 0.5
	x1p := cos_phi * dx2 + sin_phi * dy2
	y1p := -sin_phi * dx2 + cos_phi * dy2

	// Ensure radii are large enough
	lam := (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
	if lam > 1.0 {
		sl := math.sqrt(lam)
		rx *= sl
		ry *= sl
	}

	rx2 := rx * rx
	ry2 := ry * ry
	x1p2 := x1p * x1p
	y1p2 := y1p * y1p

	num := max(0.0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
	den := rx2 * y1p2 + ry2 * x1p2
	coef := den > 1e-12 ? math.sqrt(num / den) : 0.0
	if large_arc == sweep {
		coef = -coef
	}
	cxp := coef * (rx * y1p / ry)
	cyp := coef * -(ry * x1p / rx)

	cx := cos_phi * cxp - sin_phi * cyp + (x1 + x2) * 0.5
	cy := sin_phi * cxp + cos_phi * cyp + (y1 + y2) * 0.5

	vec_angle :: proc(ux, uy, vx, vy: f64) -> f64 {
		dot := ux * vx + uy * vy
		len_p := math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
		if len_p < 1e-12 {
			return 0
		}
		ang := math.acos(clamp(dot / len_p, -1.0, 1.0))
		if ux * vy - uy * vx < 0 {
			ang = -ang
		}
		return ang
	}

	ux := (x1p - cxp) / rx
	uy := (y1p - cyp) / ry
	vx := (-x1p - cxp) / rx
	vy := (-y1p - cyp) / ry

	theta1 := vec_angle(1, 0, ux, uy)
	dtheta := vec_angle(ux, uy, vx, vy)
	if !sweep && dtheta > 0 {
		dtheta -= math.TAU
	} else if sweep && dtheta < 0 {
		dtheta += math.TAU
	}

	segs := max(1, int(math.ceil(abs(dtheta) / (math.PI * 0.5))))
	delta := dtheta / f64(segs)
	alpha := (4.0 / 3.0) * math.tan(delta * 0.25)

	for i in 0 ..< segs {
		t1 := theta1 + f64(i) * delta
		t2 := t1 + delta
		cos1, sin1 := math.cos(t1), math.sin(t1)
		cos2, sin2 := math.cos(t2), math.sin(t2)

		p1x := cos1 - alpha * sin1
		p1y := sin1 + alpha * cos1
		p2x := cos2 + alpha * sin2
		p2y := sin2 - alpha * cos2

		c1x := cos_phi * (rx * p1x) - sin_phi * (ry * p1y) + cx
		c1y := sin_phi * (rx * p1x) + cos_phi * (ry * p1y) + cy
		c2x := cos_phi * (rx * p2x) - sin_phi * (ry * p2y) + cx
		c2y := sin_phi * (rx * p2x) + cos_phi * (ry * p2y) + cy
		ex := cos_phi * (rx * cos2) - sin_phi * (ry * sin2) + cx
		ey := sin_phi * (rx * cos2) + cos_phi * (ry * sin2) + cy

		fc1x, fc1y := to_fixed(c1x, c1y, ox, oy, sx, sy)
		fc2x, fc2y := to_fixed(c2x, c2y, ox, oy, sx, sy)
		fex, fey := to_fixed(ex, ey, ox, oy, sx, sy)
		gray_render_cubic(w, fc1x, fc1y, fc2x, fc2y, fex, fey)
	}
}

@(private)
svg_rasterize_path :: proc(w: ^Gray_Worker, d: string, ox, oy, sx, sy: f64) {
	to_fixed :: proc(x, y, ox, oy, sx, sy: f64) -> (i64, i64) {
		px := (x - ox) * sx * f64(GRAY_ONE_PIXEL)
		py := (y - oy) * sy * f64(GRAY_ONE_PIXEL)
		return i64(math.round(px)), i64(math.round(py))
	}

	p := Svg_Parser{src = d}
	cx, cy: f64 = 0, 0
	start_x, start_y: f64 = 0, 0
	last_cx, last_cy: f64 = 0, 0
	last_cmd: u8 = 0
	cmd: u8 = 0

	for {
		svg_skip_ws_comma(&p)
		if p.pos >= len(p.src) {
			break
		}
		if svg_is_cmd(p.src[p.pos]) {
			cmd = p.src[p.pos]
			p.pos += 1
		} else if cmd == 0 {
			break
		}

		switch cmd {
		case 'M', 'm':
			x, ok1 := svg_read_number(&p)
			y, ok2 := svg_read_number(&p)
			if !(ok1 && ok2) { return }
			if cmd == 'm' {
				x += cx
				y += cy
			}
			cx, cy = x, y
			start_x, start_y = x, y
			fx, fy := to_fixed(cx, cy, ox, oy, sx, sy)
			gray_move_to(w, fx, fy)
			last_cmd = cmd
			cmd = cmd == 'm' ? 'l' : 'L' // Subsequent coordinate pairs are implicit L/l

		case 'L', 'l':
			x, ok1 := svg_read_number(&p)
			y, ok2 := svg_read_number(&p)
			if !(ok1 && ok2) { return }
			if cmd == 'l' {
				x += cx
				y += cy
			}
			cx, cy = x, y
			fx, fy := to_fixed(cx, cy, ox, oy, sx, sy)
			gray_render_line(w, fx, fy)
			last_cmd = cmd

		case 'H', 'h':
			x, ok1 := svg_read_number(&p)
			if !ok1 { return }
			if cmd == 'h' { x += cx }
			cx = x
			fx, fy := to_fixed(cx, cy, ox, oy, sx, sy)
			gray_render_line(w, fx, fy)
			last_cmd = cmd

		case 'V', 'v':
			y, ok1 := svg_read_number(&p)
			if !ok1 { return }
			if cmd == 'v' { y += cy }
			cy = y
			fx, fy := to_fixed(cx, cy, ox, oy, sx, sy)
			gray_render_line(w, fx, fy)
			last_cmd = cmd

		case 'C', 'c':
			x1, ok1 := svg_read_number(&p)
			y1, ok2 := svg_read_number(&p)
			x2, ok3 := svg_read_number(&p)
			y2, ok4 := svg_read_number(&p)
			x,  ok5 := svg_read_number(&p)
			y,  ok6 := svg_read_number(&p)
			if !(ok1 && ok2 && ok3 && ok4 && ok5 && ok6) { return }
			if cmd == 'c' {
				x1 += cx; y1 += cy
				x2 += cx; y2 += cy
				x  += cx; y  += cy
			}
			fc1x, fc1y := to_fixed(x1, y1, ox, oy, sx, sy)
			fc2x, fc2y := to_fixed(x2, y2, ox, oy, sx, sy)
			fx, fy := to_fixed(x, y, ox, oy, sx, sy)
			gray_render_cubic(w, fc1x, fc1y, fc2x, fc2y, fx, fy)
			last_cx, last_cy = x2, y2
			cx, cy = x, y
			last_cmd = cmd

		case 'S', 's':
			x2, ok1 := svg_read_number(&p)
			y2, ok2 := svg_read_number(&p)
			x,  ok3 := svg_read_number(&p)
			y,  ok4 := svg_read_number(&p)
			if !(ok1 && ok2 && ok3 && ok4) { return }
			x1, y1 := cx, cy
			if last_cmd == 'C' || last_cmd == 'c' || last_cmd == 'S' || last_cmd == 's' {
				x1 = 2 * cx - last_cx
				y1 = 2 * cy - last_cy
			}
			if cmd == 's' {
				x2 += cx; y2 += cy
				x  += cx; y  += cy
			}
			fc1x, fc1y := to_fixed(x1, y1, ox, oy, sx, sy)
			fc2x, fc2y := to_fixed(x2, y2, ox, oy, sx, sy)
			fx, fy := to_fixed(x, y, ox, oy, sx, sy)
			gray_render_cubic(w, fc1x, fc1y, fc2x, fc2y, fx, fy)
			last_cx, last_cy = x2, y2
			cx, cy = x, y
			last_cmd = cmd

		case 'Q', 'q':
			x1, ok1 := svg_read_number(&p)
			y1, ok2 := svg_read_number(&p)
			x,  ok3 := svg_read_number(&p)
			y,  ok4 := svg_read_number(&p)
			if !(ok1 && ok2 && ok3 && ok4) { return }
			if cmd == 'q' {
				x1 += cx; y1 += cy
				x  += cx; y  += cy
			}
			fcx, fcy := to_fixed(x1, y1, ox, oy, sx, sy)
			fx, fy := to_fixed(x, y, ox, oy, sx, sy)
			gray_render_conic(w, fcx, fcy, fx, fy)
			last_cx, last_cy = x1, y1
			cx, cy = x, y
			last_cmd = cmd

		case 'T', 't':
			x, ok1 := svg_read_number(&p)
			y, ok2 := svg_read_number(&p)
			if !(ok1 && ok2) { return }
			x1, y1 := cx, cy
			if last_cmd == 'Q' || last_cmd == 'q' || last_cmd == 'T' || last_cmd == 't' {
				x1 = 2 * cx - last_cx
				y1 = 2 * cy - last_cy
			}
			if cmd == 't' {
				x += cx; y += cy
			}
			fcx, fcy := to_fixed(x1, y1, ox, oy, sx, sy)
			fx, fy := to_fixed(x, y, ox, oy, sx, sy)
			gray_render_conic(w, fcx, fcy, fx, fy)
			last_cx, last_cy = x1, y1
			cx, cy = x, y
			last_cmd = cmd

		case 'A', 'a':
			rx, ok1 := svg_read_number(&p)
			ry, ok2 := svg_read_number(&p)
			rot, ok3 := svg_read_number(&p)
			large_arc, ok4 := svg_read_flag(&p)
			sweep, ok5 := svg_read_flag(&p)
			x, ok6 := svg_read_number(&p)
			y, ok7 := svg_read_number(&p)
			if !(ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7) { return }
			if cmd == 'a' {
				x += cx; y += cy
			}
			svg_emit_arc(w, cx, cy, rx, ry, rot, large_arc, sweep, x, y, to_fixed, ox, oy, sx, sy)
			cx, cy = x, y
			last_cmd = cmd

		case 'Z', 'z':
			gray_close_contour(w)
			cx, cy = start_x, start_y
			last_cmd = cmd
			cmd = 0
		}
	}
}

// ============================================================================
// Part 3: Public Sati SVG Rasterization & Image Upload API
// ============================================================================

// Rasterizes one or more SVG path layers into a straight-alpha 8-bit sRGB RGBA buffer.
rasterize_svg_layers :: proc(
	layers: []Svg_Layer,
	viewbox: Svg_ViewBox,
	width, height: i32,
	allocator := context.allocator,
) -> []u8 {
	if width <= 0 || height <= 0 || viewbox.width <= 0 || viewbox.height <= 0 {
		return nil
	}
	pixels := make([]u8, int(width) * int(height) * 4, allocator)
	worker: Gray_Worker
	gray_worker_init(&worker, width, height, context.temp_allocator)

	sx := f64(width) / f64(viewbox.width)
	sy := f64(height) / f64(viewbox.height)
	ox := f64(viewbox.x)
	oy := f64(viewbox.y)

	for layer in layers {
		if len(layer.path) == 0 {
			continue
		}
		gray_worker_reset(&worker)
		svg_rasterize_path(&worker, layer.path, ox, oy, sx, sy)
		sr := linear_to_srgb_f32(clamp(layer.color.r, 0, 1))
		sg := linear_to_srgb_f32(clamp(layer.color.g, 0, 1))
		sb := linear_to_srgb_f32(clamp(layer.color.b, 0, 1))
		op := layer.opacity > 0 ? layer.opacity : f32(1.0)
		alpha := clamp(layer.color.a * op, 0, 1)
		gray_sweep_blend(&worker, pixels, width, height, sr, sg, sb, alpha, layer.fill_rule)
	}
	return pixels
}

// Rasterizes multi-layer SVG paths and uploads them as a ready Sati Image_Handle.
load_svg_layers :: proc(
	layers: []Svg_Layer,
	viewbox: Svg_ViewBox,
	width, height: i32,
	ctx: ^Context = nil,
) -> Image_Handle {
	pixels := rasterize_svg_layers(layers, viewbox, width, height, context.temp_allocator)
	if len(pixels) == 0 {
		return INVALID_IMAGE_HANDLE
	}
	return load_image_rgba(pixels, width, height, false, ctx)
}

// Convenience helper for single-path SVG icons (e.g. 24x24 MDI icon paths).
load_svg_path :: proc(
	path: string,
	color: RGBA,
	width, height: i32,
	viewbox: Svg_ViewBox = {0, 0, 24, 24},
	fill_rule: Svg_Fill_Rule = .Non_Zero,
	ctx: ^Context = nil,
) -> Image_Handle {
	layers := [1]Svg_Layer{{path = path, color = color, opacity = 1.0, fill_rule = fill_rule}}
	return load_svg_layers(layers[:], viewbox, width, height, ctx)
}
