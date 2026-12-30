package renderer

import "core:c"
import "base:intrinsics"
import "core:math"
import "core:mem"
import "core:simd"
import "core:slice"

// --- src/raster/raster.odin ---

// Pixels are native-endian premultiplied 0xAARRGGBB. Stride is in pixels.
Target :: struct {
	pixels: []u32,
	width, height, stride: int,
}

// Integer clips are half-open in device pixels.
Clip :: struct {left, top, right, bottom: int}
Rect :: struct {x, y, width, height: f64}
Point :: [2]f64
Composition :: enum {Source_Over, Source}
Fill_Rule :: enum {Odd_Even, Winding}

Brush :: struct {
	color: u32,
	composition: Composition,
}

Move_To :: struct {point: Point}
Line_To :: struct {point: Point}
Cubic_To :: struct {first, second, end: Point}
Close_Path :: struct {}
Path_Element :: union {Move_To, Line_To, Cubic_To, Close_Path}

// Scratch belongs to the caller and may be reused across frames.
Scratch :: struct {
	cells: [dynamic]Cell,
	row_heads: [dynamic]int,
	row_top: int,
	stroke_outline: [dynamic]Path_Element,
	stroke_segments, dash_segments: [dynamic]Stroke_Segment,
	dash_points: [dynamic]Point,
}

init_scratch :: proc(allocator := context.allocator) -> Scratch {
	scratch: Scratch
	scratch.cells.allocator = allocator
	scratch.row_heads.allocator = allocator
	scratch.stroke_outline.allocator = allocator
	scratch.stroke_segments.allocator = allocator
	scratch.dash_segments.allocator = allocator
	scratch.dash_points.allocator = allocator
	return scratch
}

destroy_scratch :: proc(scratch: ^Scratch) {
	delete(scratch.cells)
	delete(scratch.row_heads)
	delete(scratch.stroke_outline)
	delete(scratch.stroke_segments)
	delete(scratch.dash_segments)
	delete(scratch.dash_points)
	scratch^ = {}
}

argb :: proc(r, g, b: u8, a: u8 = 255) -> u32 {
	if a == 255 {return 0xff000000 | u32(r) << 16 | u32(g) << 8 | u32(b)}
	red := premultiply_channel(r, a)
	green := premultiply_channel(g, a)
	blue := premultiply_channel(b, a)
	return u32(a) << 24 | red << 16 | green << 8 | blue
}

@(private)
premultiply_channel :: proc(channel, alpha: u8) -> u32 {
	// QColor's solid brush is premultiplied at 16 bits, then packed to
	// 8 bits. Coverage is applied later, in the 8-bit blender.
	product := (u32(channel) * 257) * (u32(alpha) * 257)
	value := ((product + (product >> 16) + 32768) >> 16) + 128
	return (value - (value >> 8)) >> 8
}

target_clip :: proc(target: Target) -> Clip {
	return {0, 0, target.width, target.height}
}

@(private)
valid_target :: proc(target: Target) -> bool {
	return valid_rows(len(target.pixels), target.width, target.height, target.stride)
}

@(private)
valid_rows :: proc(length, width, height, stride: int) -> bool {
	return width > 0 && height > 0 && stride >= width &&
	       width <= length && height - 1 <= (length - width) / stride
}

@(private)
clip_target :: proc(target: Target, clip: Clip) -> Clip {
	return {max(0, clip.left), max(0, clip.top), min(target.width, clip.right), min(target.height, clip.bottom)}
}

@(private)
empty_clip :: proc(clip: Clip) -> bool {
	return clip.left >= clip.right || clip.top >= clip.bottom
}

@(private)
multiply :: proc(color, factor: u32) -> u32 {
	// Two independent byte lanes per product. Keep Qt's rounded /255.
	lanes :: u32(0x00ff00ff)
	rb := (color & lanes) * factor
	ag := ((color >> 8) & lanes) * factor
	rb = (rb + ((rb >> 8) & lanes) + 0x00800080) >> 8
	ag = (ag + ((ag >> 8) & lanes) + 0x00800080) >> 8
	return (rb & lanes) | ((ag & lanes) << 8)
}

@(private)
blend_span :: proc(target: Target, brush: Brush, y, left, right: int, coverage: u32) {
	if coverage == 0 || left >= right {return}
	offset := y * target.stride
	row := target.pixels[offset + left : offset + right]
	source := multiply(brush.color, coverage)
	weight := brush.composition == .Source ? 255 - coverage : 255 - (source >> 24)
	if weight == 0 {
		slice.fill(row, source)
	} else if source != 0 || weight != 255 {
		simd_blend_solid(row, source, weight)
	}
}

@(private)
valid_point :: proc(point: Point) -> bool {
	// Bound work and integer products before converting coordinates. Larger
	// device coordinates need Qt's geometric preclip, which is not ported yet.
	return abs(point.x) <= 32767 && abs(point.y) <= 32767
}

@(private)
round_edge :: proc(value: f64) -> int {
	return int(value >= 0 ? value + 0.5 : value - 0.5)
}

// Draws an axis-aligned solid rectangle in device coordinates. Returns false
// for an invalid target or coordinates outside the implemented range.
fill_rect :: proc(target: Target, rect: Rect, brush: Brush, clip: Clip, antialias := false, mask: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) {return false}
	first := Point{rect.x, rect.y}
	last := Point{rect.x + rect.width, rect.y + rect.height}
	if !valid_point(first) || !valid_point(last) {return false}
	clamped := clip_target(target, clip)
	if empty_clip(clamped) {return true}

	start := Point{min(first.x, last.x), min(first.y, last.y)}
	end := Point{max(first.x, last.x), max(first.y, last.y)}
	output := Span_Output{target = target, brush = brush, mask = mask}
	if !antialias {
		left, top := max(round_edge(start.x), clamped.left), max(round_edge(start.y), clamped.top)
		right, bottom := min(round_edge(end.x), clamped.right), min(round_edge(end.y), clamped.bottom)
		for y in top..<bottom {_ = emit_span(&output, y, left, right, 255)}
		return true
	}
	fill_aa_rect(&output, start, end, clamped)
	return true
}

@(private)
fill_aa_rect :: proc(output: ^Span_Output, start, end: Point, clip: Clip) {
	// Qt routes a rectangle through a thick horizontal line. Preserve its
	// clipping and conversion back to a vertical line before quantizing
	// the edges: rounding can otherwise move the edge by one 16.16 unit.
	unit :: i64(1 << 16)
	line_start := max(start.x, f64(clip.left))
	line_end := min(end.x, f64(clip.right))
	length := line_end - line_start
	if length * 64 < 1 || (end.y - start.y) * 64 < 1 {return}
	original := end.x - start.x
	relative_width := (end.y - start.y) / original
	relative_width *= math.sqrt((original * original) / (length * length))
	center_x := (line_start + line_end) * 0.5
	center_y := (start.y + end.y) * 0.5
	half_height := relative_width * (length * 0.5)
	y0, y1 := center_y - half_height, center_y + half_height
	half_width := 0.5 * (1 / relative_width) * (y1 - y0)
	left := max(center_x - half_width, f64(clip.left))
	right := min(center_x + half_width, f64(clip.right))
	top := max(y0, f64(clip.top))
	bottom := min(y1, f64(clip.bottom))
	if (right - left) * 64 < 1 || (bottom - top) * 64 < 1 {return}
	l, r := i64(left * f64(unit)), i64(right * f64(unit))
	t, b := i64(top * f64(unit)), i64(bottom * f64(unit))
	first_x, last_x := int(l >> 16), int((r - 1) >> 16)
	first_y, last_y := int(t >> 16), int((b - 1) >> 16)
	for y in first_y..=last_y {
		y0 := i64(y) << 16
		row_height := min(b, y0 + unit) - max(t, y0)
		if first_x == last_x {
			coverage := u32((row_height * (r - l) * 255) >> 32)
			_ = emit_span(output, y, first_x, first_x + 1, coverage)
			continue
		}
		left_width := ((i64(first_x) + 1) << 16) - l
		right_width := r - (i64(last_x) << 16)
		_ = emit_span(output, y, first_x, first_x + 1, u32((row_height * left_width * 255) >> 32))
		_ = emit_span(output, y, first_x + 1, last_x, u32((row_height * 255) >> 16))
		_ = emit_span(output, y, last_x, last_x + 1, u32((row_height * right_width * 255) >> 32))
	}
}

// --- src/raster/simd.odin ---

@(private)
SIMD4_LANES :: #simd[4]u32{0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff}
@(private)
SIMD4_HALF  :: #simd[4]u32{0x00800080, 0x00800080, 0x00800080, 0x00800080}
@(private)
SIMD4_255   :: #simd[4]u32{255, 255, 255, 255}

@(private)
SIMD8_LANES :: #simd[8]u32{0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff, 0x00ff00ff}
@(private)
SIMD8_HALF  :: #simd[8]u32{0x00800080, 0x00800080, 0x00800080, 0x00800080, 0x00800080, 0x00800080, 0x00800080, 0x00800080}
@(private)
SIMD8_255   :: #simd[8]u32{255, 255, 255, 255, 255, 255, 255, 255}

@(private)
simd_multiply4 :: #force_inline proc(color, factor: #simd[4]u32) -> #simd[4]u32 {
	rb := (color & SIMD4_LANES) * factor
	ag := (simd.shr(color, 8) & SIMD4_LANES) * factor
	rb = simd.shr(rb + (simd.shr(rb, 8) & SIMD4_LANES) + SIMD4_HALF, 8)
	ag = simd.shr(ag + (simd.shr(ag, 8) & SIMD4_LANES) + SIMD4_HALF, 8)
	return (rb & SIMD4_LANES) | simd.shl(ag & SIMD4_LANES, 8)
}

@(private)
simd_multiply8 :: #force_inline proc(color, factor: #simd[8]u32) -> #simd[8]u32 {
	rb := (color & SIMD8_LANES) * factor
	ag := (simd.shr(color, 8) & SIMD8_LANES) * factor
	rb = simd.shr(rb + (simd.shr(rb, 8) & SIMD8_LANES) + SIMD8_HALF, 8)
	ag = simd.shr(ag + (simd.shr(ag, 8) & SIMD8_LANES) + SIMD8_HALF, 8)
	return (rb & SIMD8_LANES) | simd.shl(ag & SIMD8_LANES, 8)
}

// Blend a solid premultiplied source + constant destination weight across a row.
// Bit-for-bit identical to: for &p in row { p = source + multiply(p, weight) }.
@(private)
simd_blend_solid :: proc(row: []u32, source, weight: u32) {
	n := len(row)
	i := 0
	ptr := raw_data(row)
	if n >= 8 {
		src8: #simd[8]u32 = source
		w8: #simd[8]u32 = weight
		for i + 8 <= n {
			p := (^#simd[8]u32)(ptr[i:])
			dst := intrinsics.unaligned_load(p)
			intrinsics.unaligned_store(p, src8 + simd_multiply8(dst, w8))
			i += 8
		}
	}
	if i + 4 <= n {
		src4: #simd[4]u32 = source
		w4: #simd[4]u32 = weight
		p := (^#simd[4]u32)(ptr[i:])
		dst := intrinsics.unaligned_load(p)
		intrinsics.unaligned_store(p, src4 + simd_multiply4(dst, w4))
		i += 4
	}
	for ; i < n; i += 1 {
		row[i] = source + multiply(row[i], weight)
	}
}

// Composite premultiplied Source_Over image span at full coverage (alpha == 255).
// Bit-for-bit identical to: dest[i] = src[i] + multiply(dest[i], 255 - (src[i] >> 24)).
@(private)
simd_blit_source_over :: proc(dest, source: []u32) {
	n := len(source)
	i := 0
	src_ptr := raw_data(source)
	dst_ptr := raw_data(dest)
	for i + 8 <= n {
		s := intrinsics.unaligned_load((^#simd[8]u32)(src_ptr[i:]))
		dp := (^#simd[8]u32)(dst_ptr[i:])
		d := intrinsics.unaligned_load(dp)
		w := SIMD8_255 - simd.shr(s, 24)
		intrinsics.unaligned_store(dp, s + simd_multiply8(d, w))
		i += 8
	}
	if i + 4 <= n {
		s := intrinsics.unaligned_load((^#simd[4]u32)(src_ptr[i:]))
		dp := (^#simd[4]u32)(dst_ptr[i:])
		d := intrinsics.unaligned_load(dp)
		w := SIMD4_255 - simd.shr(s, 24)
		intrinsics.unaligned_store(dp, s + simd_multiply4(d, w))
		i += 4
	}
	for ; i < n; i += 1 {
		s := source[i]
		w := 255 - (s >> 24)
		dest[i] = s + multiply(dest[i], w)
	}
}

// Qt QDrawHelper::qt_alphamapblit_argb32 parity:
// 8-wide SIMD Source_Over composite of an A8 alpha mask (glyphs & cached drop shadows)
// with fast all-zero 8-byte skip. Bit-for-bit identical to scalar blit_mask.
@(private)
simd_blit_mask_source_over :: proc(dest: []u32, alpha: []u8, brush_color: u32) {
	n := len(alpha)
	i := 0
	dst_ptr := raw_data(dest)
	a_ptr := raw_data(alpha)
	if n >= 8 {
		brush8: #simd[8]u32 = brush_color
		for i + 8 <= n {
			if intrinsics.unaligned_load((^u64)(a_ptr[i:])) == 0 {
				i += 8
				continue
			}
			a8 := #simd[8]u32{
				u32(a_ptr[i + 0]), u32(a_ptr[i + 1]), u32(a_ptr[i + 2]), u32(a_ptr[i + 3]),
				u32(a_ptr[i + 4]), u32(a_ptr[i + 5]), u32(a_ptr[i + 6]), u32(a_ptr[i + 7]),
			}
			c8 := simd_multiply8(brush8, a8)
			w8 := SIMD8_255 - simd.shr(c8, 24)
			dp := (^#simd[8]u32)(dst_ptr[i:])
			d8 := intrinsics.unaligned_load(dp)
			intrinsics.unaligned_store(dp, c8 + simd_multiply8(d8, w8))
			i += 8
		}
	}
	if i + 4 <= n {
		if intrinsics.unaligned_load((^u32)(a_ptr[i:])) == 0 {
			i += 4
		} else {
			brush4: #simd[4]u32 = brush_color
			a4 := #simd[4]u32{
				u32(a_ptr[i + 0]), u32(a_ptr[i + 1]), u32(a_ptr[i + 2]), u32(a_ptr[i + 3]),
			}
			c4 := simd_multiply4(brush4, a4)
			w4 := SIMD4_255 - simd.shr(c4, 24)
			dp := (^#simd[4]u32)(dst_ptr[i:])
			d4 := intrinsics.unaligned_load(dp)
			intrinsics.unaligned_store(dp, c4 + simd_multiply4(d4, w4))
			i += 4
		}
	}
	for ; i < n; i += 1 {
		a := u32(a_ptr[i])
		if a == 0 {continue}
		c := a == 255 ? brush_color : multiply(brush_color, a)
		w := 255 - (c >> 24)
		dest[i] = w == 0 ? c : c + multiply(dest[i], w)
	}
}

// --- src/raster/aliased.odin ---

// The non-AA scan converter samples at half-pixel rows. As in Qt's
// QScanConverter, quantize the slope once to 16.16 before stepping.
@(private)
aliased_edge :: proc(scratch: ^Scratch, first, last: Point, clip: Clip) -> bool {
	a, b := grid_point(first), grid_point(last)
	a /= 4
	b /= 4
	if a.y == b.y {return true}
	// A full pixel of winding uses the same units as the area sweep.
	winding := SUBPIXEL
	if a.y > b.y {
		a, b = b, a
		winding = -SUBPIXEL
	}
	top := max(clip.top, int((a.y + 32) >> 6))
	bottom := min(clip.bottom - 1, int((b.y - 32) >> 6))
	if top > bottom {return true}
	slope := i64(f64(b.x - a.x) / f64(b.y - a.y) * 65536)
	x := (a.x << 10) + 32768 + ((slope * ((i64(top) << 16) + 32768 - (a.y << 10))) >> 16)
	for y in top..=bottom {
		if !add_cell(scratch, int(x >> 16), y, winding, 0, clip) {return false}
		x += slope
	}
	return true
}

// --- src/raster/gray.odin ---

// Cell area rasterization derived from Qt 6.12.1 qgrayraster.c (the
// FreeType smooth rasterizer). The license is in FTL.txt.
// Copyright (C) 2016 The Qt Company Ltd.
// Copyright (C) 2000-2016 David Turner, Robert Wilhelm, and Werner Lemberg.
// SPDX-License-Identifier: FTL



@(private)
Cell :: struct {
	x, next: int,
	cover:  i64,
	area:   i64,
}

@(private)
Grid_Point :: [2]i64

@(private)
SUBPIXEL :: i64(256)

// Fill a path. Open contours are implicitly closed, as in
// QPainterPath. Device coordinates are rounded to a 26.6 grid before coverage.
fill_path :: proc(target: Target, scratch: ^Scratch, path: []Path_Element, brush: Brush, rule: Fill_Rule, clip: Clip, antialias := true,
                 mask: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || scratch == nil {return false}
	clamped := clip_target(target, clip)
	if empty_clip(clamped) {return true}
	output := Span_Output{target = target, brush = brush, mask = mask}
	return emit_path(&output, scratch, path, rule, clamped, antialias)
}

@(private)
emit_path :: proc(output: ^Span_Output, scratch: ^Scratch, path: []Path_Element, rule: Fill_Rule, clip: Clip, antialias: bool) -> bool {
	clip := clip
	clip.bottom = min(clip.bottom, 32768)
	if empty_clip(clip) {return true}
	clear(&scratch.cells)
	scratch.row_top = clip.top
	if non_zero_resize(&scratch.row_heads, clip.bottom - clip.top) != nil {return false}
	slice.fill(scratch.row_heads[:], 0)
	emit_edge := antialias ? edge : aliased_edge

	start, current: Point
	open := false
	for element in path {
		switch e in element {
		case Move_To:
			if !valid_point(e.point) {return false}
			if open && !emit_edge(scratch, current, start, clip) {return false}
			start, current = e.point, e.point
			open = true
		case Line_To:
			if !open || !valid_point(e.point) || !emit_edge(scratch, current, e.point, clip) {return false}
			current = e.point
		case Cubic_To:
			if !open || !valid_point(e.first) || !valid_point(e.second) || !valid_point(e.end) {return false}
			if !cubic(scratch, current, e.first, e.second, e.end, clip, 9, emit_edge) {return false}
			current = e.end
		case Close_Path:
			if open && !emit_edge(scratch, current, start, clip) {return false}
			current = start
		case:
			return false
		}
	}
	if open && !emit_edge(scratch, current, start, clip) {return false}
	return sweep(output, scratch, rule, clip)
}

@(private)
cubic :: proc(scratch: ^Scratch, p0, p1, p2, p3: Point, clip: Clip, depth: int, emit_edge: proc(^Scratch, Point, Point, Clip) -> bool) -> bool {
	curve := Curve{p0, p1, p2, p3}
	if depth == 0 || curve_is_flat(curve, 0.25) {return emit_edge(scratch, p0, p3, clip)}

	left, right := split_curve(curve, 0.5)
	return cubic(scratch, left[0], left[1], left[2], left[3], clip, depth - 1, emit_edge) &&
	       cubic(scratch, right[0], right[1], right[2], right[3], clip, depth - 1, emit_edge)
}

@(private)
grid_point :: proc(point: Point) -> Grid_Point {
	return {i64(round_edge(point.x * 64)) * 4, i64(round_edge(point.y * 64)) * 4}
}

@(private)
floor_div :: proc(numerator, denominator: i64) -> i64 {
	quotient := numerator / denominator
	if numerator % denominator < 0 {quotient -= 1}
	return quotient
}

@(private)
edge :: proc(scratch: ^Scratch, first, last: Point, clip: Clip) -> bool {
	a, b := grid_point(first), grid_point(last)
	if a.y == b.y {return true}
	// Keep traversal direction: the division rounds down relative to the
	// original start, so reversing a contour is not the same operation.
	top := max(min(a.y, b.y), i64(clip.top) * SUBPIXEL)
	bottom := min(max(a.y, b.y), i64(clip.bottom) * SUBPIXEL)
	if top >= bottom {return true}

	delta_x, distance_y := b.x - a.x, abs(b.y - a.y)
	previous := a.y < b.y ? top : bottom
	limit := a.y < b.y ? bottom : top
	x0 := a.x + floor_div(abs(previous - a.y) * delta_x, distance_y)
	for previous != limit {
		y, next: i64
		if a.y < b.y {
			y = previous >> 8
			next = min((y + 1) * SUBPIXEL, limit)
		} else {
			y = (previous - 1) >> 8
			next = max(y * SUBPIXEL, limit)
		}
		x1 := a.x + floor_div(abs(next - a.y) * delta_x, distance_y)
		if !scanline(scratch, int(y), x0, x1, next - previous, clip) {return false}
		previous, x0 = next, x1
	}
	return true
}

@(private)
scanline :: proc(scratch: ^Scratch, y: int, x0, x1, delta_y: i64, clip: Clip) -> bool {
	first, last := x0 >> 8, x1 >> 8
	if first == last {
		return add_cell(scratch, int(first), y, delta_y, ((x0 & 255) + (x1 & 255)) * delta_y, clip)
	}

	// Cross x boundaries using the same floor division as the incremental
	// remainder in gray_render_scanline. A pixel left of the clip only
	// contributes winding, and pixels right of the clip cannot contribute.
	step: i64 = x1 > x0 ? 1 : -1
	distance := abs(x1 - x0)
	previous_x, accumulated: i64 = x0, 0
	for cell_x := first; cell_x != last; cell_x += step {
		boundary := (cell_x + (step > 0 ? 1 : 0)) * SUBPIXEL
		next := floor_div(abs(boundary - x0) * delta_y, distance)
		cover := next - accumulated
		area := (previous_x + boundary - 2 * cell_x * SUBPIXEL) * cover
		if !add_cell(scratch, int(cell_x), y, cover, area, clip) {return false}
		previous_x, accumulated = boundary, next
	}
	cover := delta_y - accumulated
	return add_cell(scratch, int(last), y, cover, (previous_x + x1 - 2 * last * SUBPIXEL) * cover, clip)
}

@(private)
add_cell :: proc(scratch: ^Scratch, x, y: int, cover, area: i64, clip: Clip) -> bool {
	if cover == 0 || x >= clip.right {return true}
	cx := max(x, clip.left - 1)
	row := y - scratch.row_top
	// Like Qt's gray raster, keep each row sorted and accumulate repeated
	// hits in place. One-based indices remain valid when the buffer grows.
	previous, next := 0, scratch.row_heads[row]
	for next != 0 && scratch.cells[next - 1].x < cx {
		previous, next = next, scratch.cells[next - 1].next
	}
	if next != 0 && scratch.cells[next - 1].x == cx {
		cell := &scratch.cells[next - 1]
		cell.cover += cover
		cell.area += area
		return true
	}
	_, err := append(&scratch.cells, Cell{cx, next, cover, area})
	if err != nil {return false}
	index := len(scratch.cells)
	if previous == 0 {
		scratch.row_heads[row] = index
	} else {
		scratch.cells[previous - 1].next = index
	}
	return true
}

@(private)
coverage :: proc(area: i64, rule: Fill_Rule) -> u32 {
	value := abs(area >> 9)
	if rule == .Odd_Even {
		value &= 511
		value = min(value, 512 - value)
	}
	return u32(min(value, 255))
}

@(private)
sweep :: proc(output: ^Span_Output, scratch: ^Scratch, rule: Fill_Rule, clip: Clip) -> bool {
	for head, row in scratch.row_heads {
		if head == 0 {continue}
		y := row + scratch.row_top
		left := clip.left
		winding: i64
		for index := head; index != 0; index = scratch.cells[index - 1].next {
			cell := scratch.cells[index - 1]
			x := cell.x
			if !emit_span(output, y, left, x, coverage(winding * 2 * SUBPIXEL, rule)) {return false}
			winding += cell.cover
			if x >= clip.left {
				if !emit_span(output, y, x, x + 1, coverage(winding * 2 * SUBPIXEL - cell.area, rule)) {return false}
			}
			left = x + 1
		}
		if !emit_span(output, y, left, clip.right, coverage(winding * 2 * SUBPIXEL, rule)) {return false}
	}
	return true
}

// --- src/raster/clip.odin ---

@(private)
Span :: struct {
	y, left, right: int,
	alpha: u32,
}

// A sorted set of coverage spans and a row index. Keep the mask alive for
// the draws that use it. A nil mask means no extra clip; an empty mask clips
// everything.
Clip_Mask :: struct {
	spans: [dynamic]Span,
	rows: [dynamic]int,
	top: int,
}

init_clip_mask :: proc(allocator := context.allocator) -> Clip_Mask {
	mask: Clip_Mask
	mask.spans.allocator = allocator
	mask.rows.allocator = allocator
	return mask
}

destroy_clip_mask :: proc(mask: ^Clip_Mask) {
	delete(mask.spans)
	delete(mask.rows)
	mask^ = {}
}

// Rasterize a path clip, optionally intersecting it with an existing mask.
// On failure, mask retains its previous value. previous may point to mask.
build_clip_mask :: proc(mask: ^Clip_Mask, scratch: ^Scratch, path: []Path_Element, rule: Fill_Rule, bounds: Clip,
                        antialias := true, previous: ^Clip_Mask = nil) -> bool {
	if mask == nil || scratch == nil {return false}
	if bounds.left < 0 || bounds.top < 0 || bounds.right > 32768 || bounds.bottom > 32768 {return false}

	result := init_clip_mask(mask.spans.allocator)
	defer destroy_clip_mask(&result)
	output := Span_Output{mask = previous, capture = &result}
	if !empty_clip(bounds) && !emit_path(&output, scratch, path, rule, bounds, antialias) {return false}

	spans := result.spans[:]
	if len(spans) > 0 {
		result.top = spans[0].y
		row_count := spans[len(spans) - 1].y - result.top + 1
		if resize(&result.rows, row_count + 1) != nil {return false}
		cursor := 0
		for &start, row in result.rows {
			y := row + result.top
			for cursor < len(spans) && spans[cursor].y < y {cursor += 1}
			start = cursor
		}
	}
	mask^, result = result, mask^
	return true
}

@(private)
clip_row :: proc(mask: ^Clip_Mask, y: int) -> []Span {
	row := y - mask.top
	if row < 0 || row >= len(mask.rows) - 1 {return nil}
	return mask.spans[mask.rows[row]:mask.rows[row + 1]]
}

@(private)
coverage_product :: proc(a, b: u32) -> u32 {
	product := a * b
	return (product + (product >> 8) + 128) >> 8
}

@(private)
Span_Output :: struct {
	target: Target,
	brush: Brush,
	gradient: ^Raster_Gradient,
	mask, capture: ^Clip_Mask,
}

@(private)
emit_span :: proc(output: ^Span_Output, y, left, right: int, alpha: u32) -> bool {
	if alpha == 0 || left >= right {return true}
	if output.mask == nil {
		return write_span(output, {y, left, right, alpha})
	}
	row := clip_row(output.mask, y)
	// Find the first overlapping span. Rectangular clips still go straight
	// to the unmasked span writer and never consult this index.
	lo, hi := 0, len(row)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if row[mid].right <= left {lo = mid + 1} else {hi = mid}
	}
	for clip_span in row[lo:] {
		if clip_span.left >= right {break}
		span := Span{y, max(left, clip_span.left), min(right, clip_span.right), coverage_product(alpha, clip_span.alpha)}
		if span.alpha > 0 && !write_span(output, span) {return false}
	}
	return true
}

@(private)
write_span :: proc(output: ^Span_Output, span: Span) -> bool {
	if output.capture == nil {
		if output.gradient != nil {
			blend_gradient_span(output.target, output.gradient, span.y, span.left, span.right, span.alpha)
		} else {
			blend_span(output.target, output.brush, span.y, span.left, span.right, span.alpha)
		}
		return true
	}
	spans := &output.capture.spans
	if len(spans) != 0 {
		last := &spans[len(spans) - 1]
		if last.y == span.y && last.right == span.left && last.alpha == span.alpha {
			last.right = span.right
			return true
		}
	}
	_, err := append(spans, span)
	return err == nil
}

// --- src/raster/shapes.odin ---

// Build a closed ellipse path matching QPainterPath::addEllipse (4 cubics
// starting at 3 o'clock, sweeping clockwise). Returns the populated slice of buf.
ellipse_path :: proc(rect: Rect, buf: ^[6]Path_Element) -> []Path_Element {
	x, y, w, h := rect.x, rect.y, rect.width, rect.height
	if w == 0 && h == 0 {return nil}
	rx, ry := w * 0.5, h * 0.5
	cx, cy := x + rx, y + ry
	kx, ky := rx * ARC_KAPPA, ry * ARC_KAPPA
	buf[0] = Move_To{{cx + rx, cy}}
	buf[1] = Cubic_To{{cx + rx, cy + ky}, {cx + kx, cy + ry}, {cx, cy + ry}}
	buf[2] = Cubic_To{{cx - kx, cy + ry}, {cx - rx, cy + ky}, {cx - rx, cy}}
	buf[3] = Cubic_To{{cx - rx, cy - ky}, {cx - kx, cy - ry}, {cx, cy - ry}}
	buf[4] = Cubic_To{{cx + kx, cy - ry}, {cx + rx, cy - ky}, {cx + rx, cy}}
	buf[5] = Close_Path{}
	return buf[:6]
}

// Build a closed rounded-rectangle path matching QPainterPath::addRoundedRect
// (AbsoluteSize mode). Returns the populated slice of buf.
rounded_rect_path :: proc(rect: Rect, rx, ry: f64, buf: ^[10]Path_Element) -> []Path_Element {
	x0 := min(rect.x, rect.x + rect.width)
	y0 := min(rect.y, rect.y + rect.height)
	w := abs(rect.width)
	h := abs(rect.height)
	if w == 0 && h == 0 {return nil}

	rx_clamped := w == 0 ? 0 : min(rx, w * 0.5)
	ry_clamped := h == 0 ? 0 : min(ry, h * 0.5)
	if rx_clamped <= 0 || ry_clamped <= 0 {
		buf[0] = Move_To{{x0, y0}}
		buf[1] = Line_To{{x0 + w, y0}}
		buf[2] = Line_To{{x0 + w, y0 + h}}
		buf[3] = Line_To{{x0, y0 + h}}
		buf[4] = Close_Path{}
		return buf[:5]
	}

	rxx2 := rx_clamped * 2
	ryy2 := ry_clamped * 2
	kx := rx_clamped * ARC_KAPPA
	ky := ry_clamped * ARC_KAPPA

	n := 0
	// Top-left corner: 180 -> 90 (clockwise in screen coords: left -> top)
	buf[n] = Move_To{{x0, y0 + ry_clamped}}; n += 1
	buf[n] = Cubic_To{{x0, y0 + ry_clamped - ky}, {x0 + rx_clamped - kx, y0}, {x0 + rx_clamped, y0}}; n += 1
	// Top edge + top-right corner: 90 -> 0
	if rxx2 < w {
		buf[n] = Line_To{{x0 + w - rx_clamped, y0}}; n += 1
	}
	buf[n] = Cubic_To{{x0 + w - rx_clamped + kx, y0}, {x0 + w, y0 + ry_clamped - ky}, {x0 + w, y0 + ry_clamped}}; n += 1
	// Right edge + bottom-right corner: 0 -> 270
	if ryy2 < h {
		buf[n] = Line_To{{x0 + w, y0 + h - ry_clamped}}; n += 1
	}
	buf[n] = Cubic_To{{x0 + w, y0 + h - ry_clamped + ky}, {x0 + w - rx_clamped + kx, y0 + h}, {x0 + w - rx_clamped, y0 + h}}; n += 1
	// Bottom edge + bottom-left corner: 270 -> 180
	if rxx2 < w {
		buf[n] = Line_To{{x0 + rx_clamped, y0 + h}}; n += 1
	}
	buf[n] = Cubic_To{{x0 + rx_clamped - kx, y0 + h}, {x0, y0 + h - ry_clamped + ky}, {x0, y0 + h - ry_clamped}}; n += 1
	buf[n] = Close_Path{}; n += 1
	return buf[:n]
}

// Draw a non-antialiased integer ellipse matching Qt's drawEllipse_midpoint_i.
// Either fill_brush or pen_brush may be nil.
draw_ellipse_midpoint :: proc(target: Target, rx, ry, rw, rh: int,
                              fill_brush: ^Brush, pen_brush: ^Brush,
                              clip: Clip, mask: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) {return false}
	if rw <= 0 || rh <= 0 {return true}
	cl := clip_target(target, clip)
	if empty_clip(cl) {return true}

	fill_out: Span_Output
	pen_out: Span_Output
	if fill_brush != nil {fill_out = Span_Output{target = target, brush = fill_brush^, mask = mask}}
	if pen_brush != nil {pen_out = Span_Output{target = target, brush = pen_brush^, mask = mask}}

	a := f64(rw) * 0.5
	b := f64(rh) * 0.5
	d := b * b - (a * a * b) + 0.25 * a * a

	x := 0
	y := (rh + 1) / 2
	startx := x

	// Region 1
	for a * a * f64(2 * y - 1) > 2 * b * b * f64(x + 1) {
		if d < 0 {
			d += b * b * f64(2 * x + 3)
			x += 1
		} else {
			d += b * b * f64(2 * x + 3) + a * a * f64(-2 * y + 2)
			emit_ellipse_points(startx, y, x - startx + 1, rx, ry, rw, rh, cl,
			                    fill_brush != nil ? &fill_out : nil,
			                    pen_brush != nil ? &pen_out : nil)
			x += 1
			startx = x
			y -= 1
		}
	}
	emit_ellipse_points(startx, y, x - startx + 1, rx, ry, rw, rh, cl,
	                    fill_brush != nil ? &fill_out : nil,
	                    pen_brush != nil ? &pen_out : nil)

	// Region 2
	d = b * b * (f64(x) + 0.5) * (f64(x) + 0.5) + a * a * (f64((y - 1) * (y - 1)) - b * b)
	miny := rh & 1
	for y > miny {
		if d < 0 {
			d += b * b * f64(2 * x + 2) + a * a * f64(-2 * y + 3)
			x += 1
		} else {
			d += a * a * f64(-2 * y + 3)
		}
		y -= 1
		emit_ellipse_points(x, y, 1, rx, ry, rw, rh, cl,
		                    fill_brush != nil ? &fill_out : nil,
		                    pen_brush != nil ? &pen_out : nil)
	}
	return true
}

@(private)
emit_ellipse_points :: proc(x, y, length, rx, ry, rw, rh: int, clip: Clip,
                            fill_out, pen_out: ^Span_Output) {
	if length == 0 {return}
	midx := rx + (rw + 1) / 2
	midy := ry + (rh + 1) / 2

	px := x + midx
	py := midy - y

	ox0 := midx + (midx - px) - (length - 1) - (rw & 1)
	olen0 := min(length, px - ox0)
	oy2 := midy + (midy - py) - (rh & 1)

	if fill_out != nil && ox0 + olen0 < px {
		fx0 := ox0 + olen0 - 1
		flen0 := max(0, px - fx0)
		emit_clipped_hspan(fill_out, py, fx0, fx0 + flen0, clip)
		if py < oy2 {
			emit_clipped_hspan(fill_out, oy2, fx0, fx0 + flen0, clip)
		}
	}
	if pen_out != nil {
		emit_clipped_hspan(pen_out, py, ox0, ox0 + olen0, clip)
		emit_clipped_hspan(pen_out, py, px, px + length, clip)
		if py < oy2 {
			emit_clipped_hspan(pen_out, oy2, ox0, ox0 + olen0, clip)
			emit_clipped_hspan(pen_out, oy2, px, px + length, clip)
		}
	}
}

@(private)
emit_clipped_hspan :: proc(output: ^Span_Output, y, left, right: int, clip: Clip) {
	if y < clip.top || y >= clip.bottom {return}
	l := max(left, clip.left)
	r := min(right, clip.right)
	if l < r {
		_ = emit_span(output, y, l, r, 255)
	}
}

// --- src/raster/transform.odin ---

// 2D affine transformation matching QTransform's affine subset:
//   x' = m11*x + m21*y + dx
//   y' = m12*x + m22*y + dy
Matrix :: struct {
	m11, m12: f64,
	m21, m22: f64,
	dx, dy:   f64,
}

MATRIX_IDENTITY :: Matrix{1, 0, 0, 1, 0, 0}

matrix_translate :: proc(tx, ty: f64) -> Matrix {
	return {1, 0, 0, 1, tx, ty}
}

matrix_scale :: proc(sx, sy: f64) -> Matrix {
	return {sx, 0, 0, sy, 0, 0}
}

matrix_rotate :: proc(radians: f64) -> Matrix {
	c, s := math.cos(radians), math.sin(radians)
	return {c, s, -s, c, 0, 0}
}

// Compose a * b (apply a first, then b, matching QTransform::operator*).
matrix_multiply :: proc(a, b: Matrix) -> Matrix {
	return {
		m11 = a.m11 * b.m11 + a.m12 * b.m21,
		m12 = a.m11 * b.m12 + a.m12 * b.m22,
		m21 = a.m21 * b.m11 + a.m22 * b.m21,
		m22 = a.m21 * b.m12 + a.m22 * b.m22,
		dx  = a.dx  * b.m11 + a.dy  * b.m21 + b.dx,
		dy  = a.dx  * b.m12 + a.dy  * b.m22 + b.dy,
	}
}

matrix_invert :: proc(m: Matrix) -> (Matrix, bool) {
	det := m.m11 * m.m22 - m.m12 * m.m21
	if abs(det) <= 1e-12 || math.is_nan(det) || math.is_inf(det) {return {}, false}
	inv := 1.0 / det
	return {
		m11 =  m.m22 * inv,
		m12 = -m.m12 * inv,
		m21 = -m.m21 * inv,
		m22 =  m.m11 * inv,
		dx  = (m.m21 * m.dy - m.m22 * m.dx) * inv,
		dy  = (m.m12 * m.dx - m.m11 * m.dy) * inv,
	}, true
}

transform_point :: proc(m: Matrix, p: Point) -> Point {
	return {
		m.m11 * p.x + m.m21 * p.y + m.dx,
		m.m12 * p.x + m.m22 * p.y + m.dy,
	}
}

// Transform all path vertices into dst (which must be at least len(src) long).
transform_path :: proc(m: Matrix, src: []Path_Element, dst: []Path_Element) -> ([]Path_Element, bool) {
	if len(dst) < len(src) {return nil, false}
	for elem, i in src {
		switch e in elem {
		case Move_To:
			dst[i] = Move_To{transform_point(m, e.point)}
		case Line_To:
			dst[i] = Line_To{transform_point(m, e.point)}
		case Cubic_To:
			dst[i] = Cubic_To{
				transform_point(m, e.first),
				transform_point(m, e.second),
				transform_point(m, e.end),
			}
		case Close_Path:
			dst[i] = Close_Path{}
		}
	}
	return dst[:len(src)], true
}

// --- src/raster/blit.odin ---

A8_Mask :: struct {
	pixels: []u8,
	width, height, stride: int,
}

// Composite an already-rasterized coverage mask at an integer origin. This
// is the non-gamma-corrected grayscale glyph operation; it does not shape
// text or rasterize glyph outlines.
blit_mask :: proc(target: Target, mask: A8_Mask, x, y: int, brush: Brush, clip: Clip, path_clip: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || !valid_rows(len(mask.pixels), mask.width, mask.height, mask.stride) {return false}
	region := blit_clip(target, clip, x, y, mask.width, mask.height)
	for row in region.top..<region.bottom {
		whole_row := [1]Span{{row, region.left, region.right, 255}}
		spans := path_clip == nil ? whole_row[:] : clip_row(path_clip, row)
		dst_row := target.pixels[row * target.stride:]
		src_row := mask.pixels[(row - y) * mask.stride:]
		for span in spans {
			l := max(region.left, span.left)
			ri := min(region.right, span.right)
			if l >= ri {continue}
			if span.alpha == 255 && brush.composition == .Source_Over {
				simd_blit_mask_source_over(dst_row[l:ri], src_row[l - x : ri - x], brush.color)
			} else {
				for col in l..<ri {
					alpha := coverage_product(u32(src_row[col - x]), span.alpha)
					if alpha == 0 {continue}
					color := multiply(brush.color, alpha)
					weight := 255 - (brush.composition == .Source ? alpha : color >> 24)
					dst_row[col] = color + multiply(dst_row[col], weight)
				}
			}
		}
	}
	return true
}

// Composite an unscaled premultiplied image at an integer origin. The
// source is borrowed and must not overlap the destination.
blit_image :: proc(target, image: Target, x, y: int, composition: Composition, clip: Clip, path_clip: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || !valid_target(image) {return false}
	region := blit_clip(target, clip, x, y, image.width, image.height)
	for row in region.top..<region.bottom {
		whole_row := [1]Span{{row, region.left, region.right, 255}}
		spans := path_clip == nil ? whole_row[:] : clip_row(path_clip, row)
		for span in spans {
			left, right := max(region.left, span.left), min(region.right, span.right)
			if left >= right {continue}
			src := (row - y) * image.stride + (left - x)
			dst := row * target.stride + left
			length := right - left
			source := image.pixels[src:][:length]
			dest := target.pixels[dst:][:length]
			if composition == .Source && span.alpha == 255 {
				copy(dest, source)
			} else if composition == .Source_Over && span.alpha == 255 {
				simd_blit_source_over(dest, source)
			} else {
				for color, offset in source {
					premultiplied := multiply(color, span.alpha)
					weight := 255 - (composition == .Source ? span.alpha : premultiplied >> 24)
					dest[offset] = premultiplied + multiply(dest[offset], weight)
				}
			}
		}
	}
	return true
}

@(private)
blit_clip :: proc(target: Target, clip: Clip, x, y, width, height: int) -> Clip {
	region := clip_target(target, clip)
	if empty_clip(region) || x <= -width || y <= -height || x >= region.right || y >= region.bottom {return {}}
	region.left = max(region.left, x)
	region.top = max(region.top, y)
	region.right = x < 0 ? min(region.right, x + width) : x + min(width, region.right - x)
	region.bottom = y < 0 ? min(region.bottom, y + height) : y + min(height, region.bottom - y)
	return empty_clip(region) ? {} : region
}

Image_Filter :: enum {
	Nearest,
	Bilinear,
}

@(private)
interpolate_4_pixels :: proc(tl, tr, bl, br: u32, distx, disty: u32) -> u32 {
	idisty := 256 - disty
	idistx := 256 - distx

	interp_v :: proc(t, b, idy, dy: u32) -> (u32, u32, u32, u32) {
		tb := t & 0xff
		tg := (t >> 8) & 0xff
		tr := (t >> 16) & 0xff
		ta := (t >> 24) & 0xff
		bb := b & 0xff
		bg := (b >> 8) & 0xff
		br := (b >> 16) & 0xff
		ba := (b >> 24) & 0xff
		return (tb * idy + bb * dy) >> 8,
		       (tg * idy + bg * dy) >> 8,
		       (tr * idy + br * dy) >> 8,
		       (ta * idy + ba * dy) >> 8
	}

	lb, lg, lr, la := interp_v(tl, bl, idisty, disty)
	rb, rg, rr, ra := interp_v(tr, br, idisty, disty)

	b := (lb * idistx + rb * distx) >> 8
	g := (lg * idistx + rg * distx) >> 8
	r := (lr * idistx + rr * distx) >> 8
	a := (la * idistx + ra * distx) >> 8
	return (a << 24) | (r << 16) | (g << 8) | b
}

// Composite src_rect of a premultiplied image into dst_rect with nearest or
// bilinear filtering (matching Qt's drawImage(QRectF, QImage, QRectF) in
// non-AA mode, with or without SmoothPixmapTransform).
blit_image_scaled :: proc(target, image: Target, dst_rect, src_rect: Rect,
                          filter: Image_Filter, composition: Composition, clip: Clip,
                          opacity: u8 = 255, path_clip: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || !valid_target(image) {return false}
	if !valid_point({dst_rect.x, dst_rect.y}) || !valid_point({dst_rect.x + dst_rect.width, dst_rect.y + dst_rect.height}) {return false}
	if dst_rect.width <= 0 || dst_rect.height <= 0 || src_rect.width <= 0 || src_rect.height <= 0 {return true}
	if opacity == 0 {return true}

	cl := clip_target(target, clip)
	if empty_clip(cl) {return true}

	left := max(round_edge(dst_rect.x), cl.left)
	top := max(round_edge(dst_rect.y), cl.top)
	right := min(round_edge(dst_rect.x + dst_rect.width), cl.right)
	bottom := min(round_edge(dst_rect.y + dst_rect.height), cl.bottom)
	if left >= right || top >= bottom {return true}

	// Source clamp bounds matching Qt's QTextureData x1..x2-1, y1..y2-1.
	sx1 := max(0, int(src_rect.x))
	sy1 := max(0, int(src_rect.y))
	sx2 := min(image.width, sx1 + int(src_rect.width)) - 1
	sy2 := min(image.height, sy1 + int(src_rect.height)) - 1
	if sx1 > sx2 || sy1 > sy2 {return true}

	// Match Qt's QSpanData::setupMatrix: prepend translate(1/65536, 1/65536) before inverting.
	sx := dst_rect.width / src_rect.width
	sy := dst_rect.height / src_rect.height
	fwd := Matrix{sx, 0, 0, sy, dst_rect.x - src_rect.x * sx, dst_rect.y - src_rect.y * sy}
	inv, ok := matrix_invert(matrix_multiply(matrix_translate(1.0 / 65536.0, 1.0 / 65536.0), fwd))
	if !ok {return true}
	m11, m22, dx, dy := inv.m11, inv.m22, inv.dx, inv.dy

	fdx := i64(m11 * 65536.0)
	op_u32 := u32(opacity)

	for row in top..<bottom {
		cy := f64(row) + 0.5
		fy_base := i64((m22 * cy + dy) * 65536.0)
		whole_row := [1]Span{{row, left, right, 255}}
		spans := path_clip == nil ? whole_row[:] : clip_row(path_clip, row)
		for span in spans {
			sleft := max(left, span.left)
			sright := min(right, span.right)
			if sleft >= sright {continue}
			cov := opacity == 255 ? span.alpha : coverage_product(span.alpha, op_u32)
			if cov == 0 {continue}

			cx := f64(sleft) + 0.5
			fx := i64((m11 * cx + dx) * 65536.0)
			dst_row := target.pixels[row * target.stride + sleft : row * target.stride + sright]

			if filter == .Nearest {
				sy := clamp(int(fy_base >> 16), sy1, sy2)
				src_row := image.pixels[sy * image.stride:]
				for &dst_px in dst_row {
					sx := clamp(int(fx >> 16), sx1, sx2)
					color := src_row[sx]
					premul := cov == 255 ? color : multiply(color, cov)
					weight := 255 - (composition == .Source ? cov : premul >> 24)
					dst_px = weight == 0 ? premul : premul + multiply(dst_px, weight)
					fx += fdx
				}
			} else {
				fx -= 32768
				fy := fy_base - 32768
				y1 := int(fy >> 16)
				y2 := clamp(y1 + 1, sy1, sy2)
				y1 = clamp(y1, sy1, sy2)
				disty := u32((fy & 0xffff) >> 8)
				s1 := image.pixels[y1 * image.stride:]
				s2 := image.pixels[y2 * image.stride:]

				for &dst_px in dst_row {
					x1 := int(fx >> 16)
					x2 := clamp(x1 + 1, sx1, sx2)
					x1 = clamp(x1, sx1, sx2)
					distx := u32((fx & 0xffff) >> 8)
					color := interpolate_4_pixels(s1[x1], s1[x2], s2[x1], s2[x2], distx, disty)
					premul := cov == 255 ? color : multiply(color, cov)
					weight := 255 - (composition == .Source ? cov : premul >> 24)
					dst_px = weight == 0 ? premul : premul + multiply(dst_px, weight)
					fx += fdx
				}
			}
		}
	}
	return true
}

// --- src/raster/gradient.odin ---

GRADIENT_TABLE_SIZE :: 1024

Gradient_Spread :: enum {
	Pad,
	Repeat,
	Reflect,
}

Raster_Gradient_Kind :: enum {
	Linear,
	Radial,
	Sweep,
}

Gradient_Stop :: struct {
	position: f64,
	r, g, b, a: u8,
}

Raster_Gradient :: struct {
	kind: Raster_Gradient_Kind,
	spread: Gradient_Spread,
	composition: Composition,
	origin, end: Point,
	center, focal: Point,
	center_radius, focal_radius: f64,

	// Precomputed geometry terms (identity brush transform in device coords).
	lin_dx, lin_dy, lin_l, lin_off: f64,
	rad_dx, rad_dy, rad_dr, rad_sqrfr, rad_a: f64,
	rad_extended: bool,
	sweep_angle: f64,

	// 1024-entry premultiplied 0xAARRGGBB color table.
	table: [GRADIENT_TABLE_SIZE]u32,
}

@(private)
Rgba64 :: struct {
	r, g, b, a: u16,
}

@(private)
rgba64_from_u8 :: proc(r, g, b, a: u8) -> Rgba64 {
	return {u16(r) * 257, u16(g) * 257, u16(b) * 257, u16(a) * 257}
}

@(private)
rgba64_premultiply :: proc(c: Rgba64) -> Rgba64 {
	if c.a == 65535 {return c}
	if c.a == 0 {return {}}
	mul16 :: proc(x, a: u16) -> u16 {
		p := u32(x) * u32(a)
		return u16((p + (p >> 16) + 32768) >> 16)
	}
	return {mul16(c.r, c.a), mul16(c.g, c.a), mul16(c.b, c.a), c.a}
}

@(private)
rgba64_to_argb32 :: proc(c: Rgba64) -> u32 {
	to8 :: proc(v: u16) -> u32 {
		x := u32(v) + 128
		return (x - (x >> 8)) >> 8
	}
	return (to8(c.a) << 24) | (to8(c.r) << 16) | (to8(c.g) << 8) | to8(c.b)
}

@(private)
rgba64_interpolate256 :: proc(c1: Rgba64, w1: int, c2: Rgba64, w2: int) -> Rgba64 {
	mix :: proc(a, b: u16, w1, w2: int) -> u16 {
		return u16(((u32(a) * u32(w1)) >> 8) + ((u32(b) * u32(w2)) >> 8))
	}
	return {
		mix(c1.r, c2.r, w1, w2),
		mix(c1.g, c2.g, w1, w2),
		mix(c1.b, c2.b, w1, w2),
		mix(c1.a, c2.a, w1, w2),
	}
}

@(private)
build_gradient_table :: proc(table: ^[GRADIENT_TABLE_SIZE]u32, stops: []Gradient_Stop) -> bool {
	stop_count := len(stops)
	if stop_count == 0 {return false}
	for s in stops {
		if math.is_nan(s.position) || math.is_inf(s.position) {return false}
	}

	if stop_count == 2 {
		first_color := rgba64_premultiply(rgba64_from_u8(stops[0].r, stops[0].g, stops[0].b, stops[0].a))
		second_color := rgba64_premultiply(rgba64_from_u8(stops[1].r, stops[1].g, stops[1].b, stops[1].a))
		first_stop := stops[0].position
		second_stop := stops[1].position
		if second_stop < first_stop {
			first_color, second_color = second_color, first_color
			first_stop, second_stop = second_stop, first_stop
		}

		first_index := round_edge(first_stop * f64(GRADIENT_TABLE_SIZE - 1))
		second_index := round_edge(second_stop * f64(GRADIENT_TABLE_SIZE - 1))

		red_first := u32(first_color.r) << 16
		green_first := u32(first_color.g) << 16
		blue_first := u32(first_color.b) << 16
		alpha_first := u32(first_color.a) << 16

		red_second := u32(second_color.r) << 16
		green_second := u32(second_color.g) << 16
		blue_second := u32(second_color.b) << 16
		alpha_second := u32(second_color.a) << 16

		first_argb := rgba64_to_argb32(first_color)
		second_argb := rgba64_to_argb32(second_color)

		i := 0
		for i <= min(GRADIENT_TABLE_SIZE - 1, first_index) {
			table[i] = first_argb
			i += 1
		}
		if i < second_index {
			reciprocal := 1.0 / f64(second_index - first_index)
			red_delta := i32(round_edge((f64(red_second) - f64(red_first)) * reciprocal))
			green_delta := i32(round_edge((f64(green_second) - f64(green_first)) * reciprocal))
			blue_delta := i32(round_edge((f64(blue_second) - f64(blue_first)) * reciprocal))
			alpha_delta := i32(round_edge((f64(alpha_second) - f64(alpha_first)) * reciprocal))

			red_first += 1 << 15
			green_first += 1 << 15
			blue_first += 1 << 15
			alpha_first += 1 << 15

			limit := min(GRADIENT_TABLE_SIZE, second_index)
			for i < limit {
				red_first = u32(i32(red_first) + red_delta)
				green_first = u32(i32(green_first) + green_delta)
				blue_first = u32(i32(blue_first) + blue_delta)
				alpha_first = u32(i32(alpha_first) + alpha_delta)
				c := Rgba64{u16(red_first >> 16), u16(green_first >> 16), u16(blue_first >> 16), u16(alpha_first >> 16)}
				table[i] = rgba64_to_argb32(c)
				i += 1
			}
		}
		for i < GRADIENT_TABLE_SIZE {
			table[i] = second_argb
			i += 1
		}
		return true
	}

	current_color := rgba64_premultiply(rgba64_from_u8(stops[0].r, stops[0].g, stops[0].b, stops[0].a))
	if stop_count == 1 {
		c := rgba64_to_argb32(current_color)
		for &entry in table {entry = c}
		return true
	}

	begin_pos := stops[0].position
	end_pos := stops[stop_count - 1].position
	pos := 0
	incr := 1.0 / f64(GRADIENT_TABLE_SIZE)
	dpos := 1.5 * incr

	table[pos] = rgba64_to_argb32(current_color)
	pos += 1
	for dpos <= begin_pos && pos < GRADIENT_TABLE_SIZE {
		table[pos] = table[pos - 1]
		pos += 1
		dpos += incr
	}

	current_stop := 0
	if dpos < end_pos && pos < GRADIENT_TABLE_SIZE {
		for current_stop + 1 < stop_count - 1 && dpos > stops[current_stop + 1].position {
			current_stop += 1
		}
		if current_stop != 0 {
			current_color = rgba64_premultiply(rgba64_from_u8(stops[current_stop].r, stops[current_stop].g, stops[current_stop].b, stops[current_stop].a))
		}
		next_color := rgba64_premultiply(rgba64_from_u8(stops[current_stop + 1].r, stops[current_stop + 1].g, stops[current_stop + 1].b, stops[current_stop + 1].a))

		diff := stops[current_stop + 1].position - stops[current_stop].position
		c := diff == 0 ? 0.0 : 256.0 / diff
		t := (dpos - stops[current_stop].position) * c
		t_delta := incr * c

		for pos < GRADIENT_TABLE_SIZE {
			dist := round_edge(t)
			idist := 256 - dist
			table[pos] = rgba64_to_argb32(rgba64_interpolate256(current_color, idist, next_color, dist))
			pos += 1
			dpos += incr
			if dpos >= end_pos {break}
			t += t_delta

			skip := 0
			for current_stop + skip + 1 < stop_count && dpos > stops[current_stop + skip + 1].position {
				skip += 1
			}
			if skip != 0 {
				current_stop += skip
				if skip == 1 {
					current_color = next_color
				} else {
					current_color = rgba64_premultiply(rgba64_from_u8(stops[current_stop].r, stops[current_stop].g, stops[current_stop].b, stops[current_stop].a))
				}
				next_color = rgba64_premultiply(rgba64_from_u8(stops[current_stop + 1].r, stops[current_stop + 1].g, stops[current_stop + 1].b, stops[current_stop + 1].a))
				diff = stops[current_stop + 1].position - stops[current_stop].position
				c = diff == 0 ? 0.0 : 256.0 / diff
				t = (dpos - stops[current_stop].position) * c
				t_delta = incr * c
			}
		}
	}

	last_color := rgba64_to_argb32(rgba64_premultiply(rgba64_from_u8(stops[stop_count - 1].r, stops[stop_count - 1].g, stops[stop_count - 1].b, stops[stop_count - 1].a)))
	for pos < GRADIENT_TABLE_SIZE {
		table[pos] = last_color
		pos += 1
	}
	table[GRADIENT_TABLE_SIZE - 1] = last_color
	return true
}

// Prepare a linear gradient in device coordinates matching QLinearGradient.
init_linear_gradient :: proc(g: ^Raster_Gradient, origin, end: Point, stops: []Gradient_Stop,
                             spread: Gradient_Spread = .Pad, composition: Composition = .Source_Over) -> bool {
	if g == nil || !valid_point(origin) || !valid_point(end) {return false}
	g^ = {}
	g.kind = .Linear
	g.spread = spread
	g.composition = composition
	g.origin = origin
	g.end = end

	dx := end.x - origin.x
	dy := end.y - origin.y
	l := dx * dx + dy * dy
	g.lin_l = l
	if l != 0 {
		g.lin_dx = dx / l
		g.lin_dy = dy / l
		g.lin_off = -g.lin_dx * origin.x - g.lin_dy * origin.y
	}
	return build_gradient_table(&g.table, stops)
}

// Prepare a radial gradient in device coordinates matching QRadialGradient.
init_radial_gradient :: proc(g: ^Raster_Gradient, center: Point, center_radius: f64,
                             focal: Point, focal_radius: f64, stops: []Gradient_Stop,
                             spread: Gradient_Spread = .Pad, composition: Composition = .Source_Over) -> bool {
	if g == nil || !valid_point(center) || !valid_point(focal) {return false}
	if math.is_nan(center_radius) || math.is_inf(center_radius) || center_radius < 0 {return false}
	if math.is_nan(focal_radius) || math.is_inf(focal_radius) || focal_radius < 0 {return false}
	g^ = {}
	g.kind = .Radial
	g.spread = spread
	g.composition = composition
	g.center = center
	g.focal = focal
	g.center_radius = center_radius
	g.focal_radius = focal_radius

	g.rad_dx = center.x - focal.x
	g.rad_dy = center.y - focal.y
	g.rad_dr = center_radius - focal_radius
	g.rad_sqrfr = focal_radius * focal_radius
	g.rad_a = g.rad_dr * g.rad_dr - g.rad_dx * g.rad_dx - g.rad_dy * g.rad_dy
	g.rad_extended = abs(focal_radius) > 1e-12 || g.rad_a <= 0
	return build_gradient_table(&g.table, stops)
}

@(private)
gradient_clamp :: proc(spread: Gradient_Spread, ipos: int) -> int {
	pos := ipos
	if pos < 0 || pos >= GRADIENT_TABLE_SIZE {
		switch spread {
		case .Repeat:
			pos = pos % GRADIENT_TABLE_SIZE
			if pos < 0 {pos += GRADIENT_TABLE_SIZE}
		case .Reflect:
			limit :: GRADIENT_TABLE_SIZE * 2
			pos = pos % limit
			if pos < 0 {pos += limit}
			if pos >= GRADIENT_TABLE_SIZE {pos = limit - 1 - pos}
		case .Pad:
			if pos < 0 {pos = 0} else {pos = GRADIENT_TABLE_SIZE - 1}
		}
	}
	return pos
}

@(private)
gradient_pixel_fixed :: proc(g: ^Raster_Gradient, fixed_pos: int) -> u32 {
	ipos := (fixed_pos + 128) >> 8
	return g.table[gradient_clamp(g.spread, ipos)]
}

@(private)
gradient_pixel_float :: proc(g: ^Raster_Gradient, pos: f64) -> u32 {
	ipos := int(pos * f64(GRADIENT_TABLE_SIZE - 1) + 0.5)
	return g.table[gradient_clamp(g.spread, ipos)]
}

@(private)
blend_gradient_pixel :: proc(dest: u32, src: u32, coverage: u32, composition: Composition) -> u32 {
	c := coverage == 255 ? src : multiply(src, coverage)
	weight := composition == .Source ? 255 - coverage : 255 - (c >> 24)
	if weight == 0 {return c}
	if c == 0 && weight == 255 {return dest}
	return c + multiply(dest, weight)
}

@(private)
blend_gradient_span :: proc(target: Target, g: ^Raster_Gradient, y, left, right: int, coverage: u32) {
	if coverage == 0 || left >= right {return}
	row := target.pixels[y * target.stride + left : y * target.stride + right]
	length := right - left

	switch g.kind {
	case .Linear:
		t, inc: f64
		if g.lin_l != 0 {
			rx := f64(left) + 0.5
			ry := f64(y) + 0.5
			t = (g.lin_dx * rx + g.lin_dy * ry + g.lin_off) * f64(GRADIENT_TABLE_SIZE - 1)
			inc = g.lin_dx * f64(GRADIENT_TABLE_SIZE - 1)
		}
		FIXPT_MAX :: f64(max(i32) >> 9)
		if inc > -1e-5 && inc < 1e-5 {
			c := abs(t) < FIXPT_MAX ? gradient_pixel_fixed(g, int(t * 256.0)) : gradient_pixel_float(g, t / f64(GRADIENT_TABLE_SIZE))
			src := coverage == 255 ? c : multiply(c, coverage)
			w := g.composition == .Source ? 255 - coverage : 255 - (src >> 24)
			if w == 0 {
				slice.fill(row, src)
			} else if src != 0 || w != 255 {
				simd_blend_solid(row, src, w)
			}
		} else if abs(t) < FIXPT_MAX && abs(inc) < FIXPT_MAX && abs(t + inc * f64(length)) < FIXPT_MAX {
			t_fixed := int(t * 256.0)
			inc_fixed := int(inc * 256.0)
			for &pixel in row {
				c := gradient_pixel_fixed(g, t_fixed)
				pixel = blend_gradient_pixel(pixel, c, coverage, g.composition)
				t_fixed += inc_fixed
			}
		} else {
			for &pixel in row {
				c := gradient_pixel_float(g, t / f64(GRADIENT_TABLE_SIZE))
				pixel = blend_gradient_pixel(pixel, c, coverage, g.composition)
				t += inc
			}
		}

	case .Radial:
		if abs(g.rad_a) <= 1e-12 {
			for &pixel in row {pixel = blend_gradient_pixel(pixel, 0, coverage, g.composition)}
			return
		}
		rx := (f64(left) + 0.5) - g.focal.x
		ry := (f64(y) + 0.5) - g.focal.y
		inv_a := 1.0 / (2.0 * g.rad_a)

		b := 2.0 * (g.rad_dr * g.focal_radius + rx * g.rad_dx + ry * g.rad_dy)
		delta_b := 2.0 * g.rad_dx
		b_delta_b := 2.0 * b * delta_b
		delta_b_delta_b := 2.0 * delta_b * delta_b
		bb := b * b
		delta_bb := delta_b * delta_b

		b *= inv_a
		delta_b *= inv_a

		rxrxryry := rx * rx + ry * ry
		rx_plus_ry := 2.0 * rx
		inv_a2 := inv_a * inv_a

		det := (bb - 4.0 * g.rad_a * (g.rad_sqrfr - rxrxryry)) * inv_a2
		delta_det := (b_delta_b + delta_bb + 4.0 * g.rad_a * (rx_plus_ry + 1.0)) * inv_a2
		delta_delta_det := (delta_b_delta_b + 8.0 * g.rad_a) * inv_a2

		if g.rad_extended {
			for &pixel in row {
				c: u32 = 0
				if det >= 0 {
					w := math.sqrt(det) - b
					if g.focal_radius + g.rad_dr * w >= 0 {
						c = gradient_pixel_float(g, w)
					}
				}
				pixel = blend_gradient_pixel(pixel, c, coverage, g.composition)
				det += delta_det
				delta_det += delta_delta_det
				b += delta_b
			}
		} else {
			for &pixel in row {
				c: u32 = 0
				if det >= 0 {
					w := math.sqrt(det) - b
					c = gradient_pixel_float(g, w)
				}
				pixel = blend_gradient_pixel(pixel, c, coverage, g.composition)
				det += delta_det
				delta_det += delta_delta_det
				b += delta_b
			}
		}

	case .Sweep:
		py := f64(y) + 0.5 - g.center.y
		inv_tau := 1.0 / math.TAU
		for i in 0 ..< len(row) {
			px := f64(left + i) + 0.5 - g.center.x
			ang := math.atan2(py, px) - g.sweep_angle
			t := ang * inv_tau
			t -= math.floor(t)
			c := gradient_pixel_float(g, t)
			row[i] = blend_gradient_pixel(row[i], c, coverage, g.composition)
		}
	}
}

// Fill an axis-aligned rectangle with a linear or radial gradient.
fill_rect_gradient :: proc(target: Target, rect: Rect, gradient: ^Raster_Gradient, clip: Clip,
                           antialias := false, mask: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || gradient == nil {return false}
	first := Point{rect.x, rect.y}
	last := Point{rect.x + rect.width, rect.y + rect.height}
	if !valid_point(first) || !valid_point(last) {return false}
	cl := clip_target(target, clip)
	if empty_clip(cl) {return true}

	start := Point{min(first.x, last.x), min(first.y, last.y)}
	end := Point{max(first.x, last.x), max(first.y, last.y)}
	output := Span_Output{target = target, gradient = gradient, mask = mask}
	if !antialias {
		left, top := max(round_edge(start.x), cl.left), max(round_edge(start.y), cl.top)
		right, bottom := min(round_edge(end.x), cl.right), min(round_edge(end.y), cl.bottom)
		for y in top..<bottom {_ = emit_span(&output, y, left, right, 255)}
		return true
	}
	fill_aa_rect(&output, start, end, cl)
	return true
}

// Fill a path with a linear or radial gradient.
fill_path_gradient :: proc(target: Target, scratch: ^Scratch, path: []Path_Element, gradient: ^Raster_Gradient,
                           rule: Fill_Rule, clip: Clip, antialias := true, mask: ^Clip_Mask = nil) -> bool {
	if !valid_target(target) || scratch == nil || gradient == nil {return false}
	cl := clip_target(target, clip)
	if empty_clip(cl) {return true}
	output := Span_Output{target = target, gradient = gradient, mask = mask}
	return emit_path(&output, scratch, path, rule, cl, antialias)
}

// --- src/raster/stroke.odin ---

// Draw a closed axis-aligned rectangle with a centered, non-cosmetic
// miter-join stroke. The general and one-pixel Qt stroke paths are separate.
stroke_rect :: proc(target: Target, scratch: ^Scratch, rect: Rect, width: f64, brush: Brush, clip: Clip, antialias := true) -> bool {
	if !(width > 1) || !valid_point({rect.x, rect.y}) || !valid_point({rect.x + rect.width, rect.y + rect.height}) {
		return false
	}
	x0, x1 := min(rect.x, rect.x + rect.width), max(rect.x, rect.x + rect.width)
	y0, y1 := min(rect.y, rect.y + rect.height), max(rect.y, rect.y + rect.height)
	if x0 == x1 || y0 == y1 {return false}
	half := width * 0.5
	if width >= min(x1 - x0, y1 - y0) {return false}

	outline := [?]Path_Element{
		Move_To{{x0 - half, y0 - half}},
		Line_To{{x1 + half, y0 - half}},
		Line_To{{x1 + half, y1 + half}},
		Line_To{{x0 - half, y1 + half}},
		Close_Path{},
		// On the inside, Qt connects the two offset sides through the
		// original vertex. Winding cancels the overlap at the corner.
		Move_To{{x0 + half, y0}},
		Line_To{{x0 + half, y1}},
		Line_To{{x0, y1}},
		Line_To{{x0, y1 - half}},
		Line_To{{x1, y1 - half}},
		Line_To{{x1, y1}},
		Line_To{{x1 - half, y1}},
		Line_To{{x1 - half, y0}},
		Line_To{{x1, y0}},
		Line_To{{x1, y0 + half}},
		Line_To{{x0, y0 + half}},
		Line_To{{x0, y0}},
		Close_Path{},
	}
	return fill_path(target, scratch, outline[:], brush, .Winding, clip, antialias)
}

// --- src/raster/stroke_curve.odin ---

@(private)
ARC_KAPPA :: 0.5522847498

@(private)
curve_start_tangent :: proc(curve: Curve) -> Point {
	for i in 1..<len(curve) {
		point := curve[i]
		if point != curve[0] {return point - curve[0]}
	}
	return {}
}

@(private)
curve_is_flat :: proc(curve: Curve, tolerance: f64) -> bool {
	delta := curve[3] - curve[0]
	first, second := curve[1] - curve[0], curve[2] - curve[0]
	length := abs(delta.x) + abs(delta.y)
	if length <= 1 {
		return abs(first.x) + abs(first.y) + abs(second.x) + abs(second.y) < tolerance
	}
	return abs(cross(delta, first)) + abs(cross(delta, second)) < tolerance * length
}

@(private)
split_curve :: proc(curve: Curve, t: f64) -> (Curve, Curve) {
	a := lerp_point(curve[0], curve[1], t)
	b := lerp_point(curve[1], curve[2], t)
	c := lerp_point(curve[2], curve[3], t)
	d := lerp_point(a, b, t)
	e := lerp_point(b, c, t)
	f := lerp_point(d, e, t)
	return {curve[0], a, d, f}, {f, e, c, curve[3]}
}

@(private)
lerp_point :: proc(a, b: Point, t: f64) -> Point {return a * (1 - t) + b * t}

@(private)
curve_range :: proc(curve: Curve, first, last: f64) -> Curve {
	left, _ := split_curve(curve, last)
	_, right := split_curve(left, first / last)
	return right
}

@(private)
curve_at :: proc(curve: Curve, t: f64) -> Point {
	a := lerp_point(curve[0], curve[1], t)
	b := lerp_point(curve[1], curve[2], t)
	c := lerp_point(curve[2], curve[3], t)
	return lerp_point(lerp_point(a, b, t), lerp_point(b, c, t), t)
}

@(private)
fuzzy_point :: proc(a, b: Point) -> bool {
	return abs(a.x - b.x) * 1e12 <= min(abs(a.x), abs(b.x)) &&
	       abs(a.y - b.y) * 1e12 <= min(abs(a.y), abs(b.y))
}

@(private)
shift_curve :: proc(curve: Curve, half: f64) -> (offset: Curve, ok: bool) {
	points: [4]Point
	indices: [4]int
	points[0] = curve[0]
	count := 1
	for i in 1..<len(curve) {
		if !fuzzy_point(curve[i], curve[i-1]) {
			points[count] = curve[i]
			count += 1
		}
		indices[i] = count - 1
	}
	if count == 1 {return {}, false}

	shifted: [4]Point
	normal := right_normal(points[1] - points[0])
	shifted[0] = points[0] + normal * half
	for i in 1..<count-1 {
		next_normal := right_normal(points[i + 1] - points[i])
		scale := 1 + dot(normal, next_normal)
		shift := abs(scale) <= 1e-12 ? normal * half : (normal + next_normal) * (half / scale)
		shifted[i] = points[i] + shift
		normal = next_normal
	}
	shifted[count - 1] = points[count - 1] + normal * half
	for &point, i in offset {point = shifted[indices[i]]}
	return offset, true
}

@(private)
offset_accurate :: proc(original, shifted: Curve, radius, threshold: f64) -> bool {
	for i in 1..<4 {
		t := f64(i) * 0.25
		difference := curve_at(original, t) - curve_at(shifted, t)
		if abs(dot(difference, difference) - radius * radius) > threshold * radius * radius {return false}
		s := 1 - t
		direction := (original[1] - original[0]) * (s * s) +
		             (original[2] - original[1]) * (s * t) +
		             (original[3] - original[2]) * (t * t)
		normal := Point{direction.y, -direction.x}
		length := abs(normal.x) + abs(normal.y)
		if length != 0 && abs(cross(normal, difference)) / length > threshold * radius {return false}
	}
	return true
}

@(private)
offset_curves :: proc(original: Curve, radius, initial_threshold: f64, result: ^[15]Curve) -> int {
	threshold := f64(f32(initial_threshold))
	for {
		stack: [10]Curve
		stack[0] = original
		pending, count := 1, 0
		for pending > 0 {
			if pending == len(stack) || count == len(result) - pending {break}
			curve := stack[pending - 1]
			shifted, exists := shift_curve(curve, radius)
			if !exists {
				pending -= 1
			} else if offset_accurate(curve, shifted, radius, threshold) {
				result[count] = shifted
				count += 1
				pending -= 1
			} else {
				left, right := split_curve(curve, 0.5)
				stack[pending - 1], stack[pending] = right, left
				pending += 1
			}
		}
		if pending == 0 {return count}
		threshold = f64(f32(threshold * 1.5))
		if threshold > 2 {
			for pending > 0 && count < len(result) {
				pending -= 1
				if shifted, exists := shift_curve(stack[pending], radius); exists {
					result[count] = shifted
					count += 1
				}
			}
			return count
		}
	}
}

// Parameter on the standard quarter-circle cubic at the given angle.
// Qt splits these cubics rather than fitting a new arc to each join.
@(private)
arc_parameter :: proc(angle: f64) -> f64 {
	if angle <= 1e-12 {return 0}
	if angle >= math.PI / 2 - 1e-12 {return 1}
	x, y := math.cos(angle), math.sin(angle)
	k :: ARC_KAPPA
	t := angle / (math.PI / 2)
	for _ in 0..<2 {
		t -= (1 + (3 * (k - 1) + (2 - 3 * k) * t) * t * t - x) /
		     (6 * (k - 1) * t + (6 - 9 * k) * t * t)
	}
	u := t
	for _ in 0..<2 {
		u -= (((3 * k - 2) * u + 3 - 6 * k) * u * u + 3 * k * u - y) /
		     (((9 * k - 6) * u + 6 - 12 * k) * u + 3 * k)
	}
	return (t + u) * 0.5
}

@(private)
stroke_round_join :: proc(builder: ^Stroke_Builder, center, previous, next: Point) -> bool {
	old_angle := qt_angle(previous)
	new_angle := qt_angle(next)
	// Qt strokes clockwise by the difference of the two normalized
	// tangent angles. Its seam at 0 degrees is observable in pixels.
	turn := abs(new_angle - old_angle)
	if turn <= 1e-12 {return true}
	start_angle := -(old_angle + math.PI / 2)

	radius := builder.style.width * 0.5
	directions := [4]Point{{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
	quarter :: math.PI / 2
	stop := start_angle + turn
	for angle := start_angle; angle < stop - 1e-12; {
		quadrant := int(math.floor((angle + 1e-12) / quarter))
		base := f64(quadrant) * quarter
		end := min(stop, base + quarter)
		a, b := directions[quadrant & 3], directions[(quadrant + 1) & 3]
		full := Curve{
			center + a * radius,
			center + (a + b * ARC_KAPPA) * radius,
			center + (b + a * ARC_KAPPA) * radius,
			center + b * radius,
		}
		part := curve_range(full, arc_parameter(angle - base), arc_parameter(end - base))
		if end == stop {part[3] = arc_endpoint(center, radius, -stop)}
		if !stroke_cubic(builder, part) {return false}
		angle = end
	}
	return true
}

@(private)
qt_angle :: proc(direction: Point) -> f64 {
	angle := math.atan2(-direction.y, direction.x)
	return angle < 0 ? angle + math.TAU : angle
}

@(private)
arc_endpoint :: proc(center: Point, radius, angle: f64) -> Point {
	quarter :: math.PI / 2
	theta := angle - math.TAU * math.floor(angle / math.TAU)
	quadrant := int(theta / quarter)
	t := arc_parameter(theta - f64(quadrant) * quarter)
	if quadrant & 1 != 0 {t = 1 - t}
	k :: ARC_KAPPA
	point := curve_at(Curve{{1, 0}, {1, k}, {k, 1}, {0, 1}}, t)
	if quadrant == 1 || quadrant == 2 {point.x = -point.x}
	if quadrant < 2 {point.y = -point.y}
	return center + point * radius
}

// --- src/raster/stroke_dash.odin ---

@(private)
dash_stroke :: proc(builder: ^Stroke_Builder, scratch: ^Scratch, segments: []Stroke_Segment) -> bool {
	style := builder.style
	if len(style.dashes) > 32 || len(style.dashes) % 2 != 0 || math.is_nan(style.dash_offset) || math.is_inf(style.dash_offset) {return false}
	lengths: [32]f64
	total: f64
	for dash, i in style.dashes {
		length := dash * style.width
		if !(length > 0 && length <= 1e9) {return false}
		lengths[i] = length
		total += length
	}

	clear(&scratch.dash_points)
	clear(&scratch.dash_segments)
	if _, err := append(&scratch.dash_points, segments[0].curve[0]); err != nil {return false}
	for segment in segments {
		if segment.straight {
			if _, err := append(&scratch.dash_points, segment.curve[3]); err != nil {return false}
		} else if !dash_flatten(&scratch.dash_points, segment.curve, 9) {
			return false
		}
	}

	index := 0
	offset := math.mod(style.dash_offset * style.width, total)
	if math.is_nan(offset) {return false}
	if offset < 0 {offset += total}
	for offset >= lengths[index] {
		offset -= lengths[index]
		index = (index + 1) % len(style.dashes)
	}

	segment_start, position: f64
	points := scratch.dash_points[:]
	for i in 1..<len(points) {
		from, to := points[i - 1], points[i]
		length := vector_length(to - from)
		segment_end := segment_start + length
		if length / total > 10000 {return false}

		start := from
		for position < segment_end {
			end_distance := (position + lengths[index]) - (offset + segment_start)
			on := index % 2 == 0
			continues := end_distance > length
			stop := to
			previous_position := position
			if continues {
				offset = lengths[index] - (end_distance - length)
				position = segment_end
			} else {
				stop = from + (to - from) * (end_distance / length)
				position = end_distance + segment_start
				index = (index + 1) % len(style.dashes)
				offset = 0
			}
			if position <= previous_position {return false}

			if on {
				if !add_stroke_line(&scratch.dash_segments, start, stop) {return false}
				if !continues {
					if !append_stroke(builder, scratch.dash_segments[:]) {return false}
					clear(&scratch.dash_segments)
				}
			}
			start = stop
		}
		segment_start = segment_end
	}
	return append_stroke(builder, scratch.dash_segments[:])
}

@(private)
dash_flatten :: proc(points: ^[dynamic]Point, curve: Curve, depth: int) -> bool {
	if depth == 0 || curve_is_flat(curve, 0.5) {
		_, err := append(points, curve[3])
		return err == nil
	}

	left, right := split_curve(curve, 0.5)
	return dash_flatten(points, left, depth - 1) && dash_flatten(points, right, depth - 1)
}

// --- src/raster/stroke_path.odin ---

Line_Cap :: enum {Flat, Square, Round}
Line_Join :: enum {Bevel, Miter, Round}
Stroke :: struct {
	width: f64,
	cap: Line_Cap,
	join: Line_Join,
	miter_limit: f64,
	// Even on/off pairs and phase, in units of stroke width.
	dashes: []f64,
	dash_offset: f64,
}

@(private)
Curve :: [4]Point
@(private)
Stroke_Segment :: struct {
	curve: Curve,
	straight: bool,
}

@(private)
Stroke_Builder :: struct {
	outline: ^[dynamic]Path_Element,
	tail: [2]Point, // previous tangent point, then current endpoint
	style: Stroke,
}

// Stroke a path in device coordinates by building one winding outline per
// subpath. Cosmetic pens are distinct from this geometric stroker.
stroke_path :: proc(target: Target, scratch: ^Scratch, path: []Path_Element, style: Stroke,
                    brush: Brush, clip: Clip, antialias := true, mask: ^Clip_Mask = nil,
                    gradient: ^Raster_Gradient = nil) -> bool {
	if scratch == nil || !(style.width > 0 && style.width <= 32767) ||
	   !(style.miter_limit >= 0 && style.miter_limit <= 32767) {return false}
	clear(&scratch.stroke_outline)
	clear(&scratch.stroke_segments)
	builder := Stroke_Builder{outline = &scratch.stroke_outline, style = style}
	start, current: Point
	open := false
	for element in path {
		switch e in element {
		case Move_To:
			if !valid_point(e.point) || !finish_stroke(&builder, scratch) {return false}
			start, current = e.point, e.point
			open = true
		case Line_To:
			if !open || !valid_point(e.point) || !add_stroke_line(&scratch.stroke_segments, current, e.point) {return false}
			current = e.point
		case Cubic_To:
			if !open || !valid_point(e.first) || !valid_point(e.second) || !valid_point(e.end) {return false}
			if current != e.first || current != e.second || current != e.end {
				if _, err := append(&scratch.stroke_segments, Stroke_Segment{Curve{current, e.first, e.second, e.end}, false}); err != nil {
					return false
				}
			}
			current = e.end
		case Close_Path:
			if open && (!add_stroke_line(&scratch.stroke_segments, current, start) || !finish_stroke(&builder, scratch)) {return false}
			current = start
		case:
			return false
		}
	}
	if !finish_stroke(&builder, scratch) {return false}
	if gradient != nil {
		return fill_path_gradient(target, scratch, scratch.stroke_outline[:], gradient, .Winding, clip, antialias, mask)
	}
	return fill_path(target, scratch, scratch.stroke_outline[:], brush, .Winding, clip, antialias, mask)
}

@(private)
add_stroke_line :: proc(segments: ^[dynamic]Stroke_Segment, first, last: Point) -> bool {
	if first == last {return true}
	_, err := append(segments, Stroke_Segment{Curve{first, first, last, last}, true})
	return err == nil
}

@(private)
finish_stroke :: proc(builder: ^Stroke_Builder, scratch: ^Scratch) -> bool {
	segments := scratch.stroke_segments[:]
	defer clear(&scratch.stroke_segments)
	if len(segments) == 0 {return true}
	if len(builder.style.dashes) != 0 {return dash_stroke(builder, scratch, segments)}
	return append_stroke(builder, segments)
}

@(private)
append_stroke :: proc(builder: ^Stroke_Builder, segments: []Stroke_Segment) -> bool {
	if len(segments) == 0 {return true}
	closed := segments[0].curve[0] == segments[len(segments)-1].curve[3]
	forward, ok := stroke_side(builder, segments, false, closed)
	if !ok {return false}
	_, ok = stroke_side(builder, segments, true, closed)
	if !ok {return false}
	if !closed && !stroke_cap(builder, segments[0].curve[0], forward[0], forward[1] - forward[0]) {return false}
	_, err := append(builder.outline, Path_Element(Close_Path{}))
	return err == nil
}

@(private)
stroke_side :: proc(builder: ^Stroke_Builder, segments: []Stroke_Segment, reverse, closed: bool) -> ([2]Point, bool) {
	first_tangent: [2]Point
	first := true
	half := builder.style.width * 0.5
	for i in 0..<len(segments) {
		index := reverse ? len(segments) - 1 - i : i
		segment := segments[index]
		curve := segment.curve
		if reverse {curve = {curve[3], curve[2], curve[1], curve[0]}}

		offsets: [15]Curve
		count := 1
		tangent: Point
		if segment.straight {
			tangent = curve[3] - curve[0]
			normal := right_normal(tangent) * half
			offsets[0][0], offsets[0][3] = curve[0] + normal, curve[3] + normal
		} else {
			count = offset_curves(curve, half, clamp(1 / builder.style.width, 0.00025, 0.25), &offsets)
			if count == 0 {continue}
			tangent = curve_start_tangent(curve)
		}
		start := offsets[0][0]
		if first {
			first_tangent = {start, start + tangent}
			if reverse && !closed {
				if !stroke_cap(builder, curve[0], start, tangent) {return {}, false}
			} else {
				if !stroke_point(builder, start, true) {return {}, false}
			}
			first = false
		} else if !stroke_join(builder, curve[0], start, tangent) {
			return {}, false
		}

		if segment.straight {
			if !stroke_point(builder, offsets[0][3]) {return {}, false}
		} else {
			for shifted in offsets[:count] {
				if !stroke_cubic(builder, shifted) {return {}, false}
			}
		}
	}
	if first {return {}, false}
	if closed {
		focal := segments[0].curve[0]
		if !stroke_join(builder, focal, first_tangent[0], first_tangent[1] - first_tangent[0]) {return {}, false}
		_, err := append(builder.outline, Path_Element(Close_Path{}))
		if err != nil {return {}, false}
	}
	return first_tangent, true
}

@(private)
stroke_point :: proc(builder: ^Stroke_Builder, point: Point, move := false) -> bool {
	verb := move ? Path_Element(Move_To{point}) : Path_Element(Line_To{point})
	_, err := append(builder.outline, verb)
	if err != nil {return false}
	builder.tail = {builder.tail[1], point}
	return true
}

@(private)
stroke_cubic :: proc(builder: ^Stroke_Builder, curve: Curve) -> bool {
	_, err := append(builder.outline, Path_Element(Cubic_To{curve[1], curve[2], curve[3]}))
	if err != nil {return false}
	tangent_point := curve[2]
	if tangent_point == curve[3] {
		tangent_point = curve[1] == curve[3] ? builder.tail[1] : curve[1]
	}
	builder.tail = {tangent_point, curve[3]}
	return true
}

@(private)
stroke_join :: proc(builder: ^Stroke_Builder, focal, next, direction: Point) -> bool {
	last := builder.tail[1]
	if last == next {return true}

	previous := last - builder.tail[0]
	shortcut := next - last
	denominator := cross(previous, direction)
	bounded := false
	intersection := last
	if denominator != 0 {
		t := cross(shortcut, direction) / denominator
		u := cross(shortcut, previous) / denominator
		intersection += previous * t
		bounded = t >= -1 && t <= 0 && u >= 0 && u <= 1
	}
	angle := math.atan2(cross(previous, shortcut), dot(previous, shortcut))
	if angle < 0 {angle += math.TAU}
	cutoff := builder.style.join == .Round ? math.PI * (90.01 / 180) : math.PI / 2 + 1e-12
	inside := bounded || angle > cutoff
	if inside && (builder.style.join != .Round || vector_length(direction) > builder.style.width * 0.5) {
		return stroke_point(builder, focal) && stroke_point(builder, next)
	}
	switch builder.style.join {
	case .Bevel:
		return stroke_point(builder, next)
	case .Miter:
		limit := builder.style.width * builder.style.miter_limit
		if denominator != 0 && vector_length(intersection - last) <= limit {
			return stroke_point(builder, intersection) && stroke_point(builder, next)
		}
		return stroke_point(builder, last + unit_vector(previous) * limit) &&
		       stroke_point(builder, next - unit_vector(direction) * limit) && stroke_point(builder, next)
	case .Round:
		return stroke_round_join(builder, focal, previous, direction) && stroke_point(builder, next)
	}
	return false
}

@(private)
stroke_cap :: proc(builder: ^Stroke_Builder, center, next, direction: Point) -> bool {
	last := builder.tail[1]
	half := builder.style.width * 0.5
	back := -unit_vector(direction)
	switch builder.style.cap {
	case .Flat:
		return stroke_point(builder, next)
	case .Square:
		offset := back * half
		return stroke_point(builder, last + offset) &&
		       stroke_point(builder, next + offset) && stroke_point(builder, next)
	case .Round:
		handle := half * ARC_KAPPA
		middle := center + back * half
		normal := right_normal(back)
		return stroke_cubic(builder, {last, last + back * handle, middle + normal * handle, middle}) &&
		       stroke_cubic(builder, {middle, middle - normal * handle, next + back * handle, next})
	}
	return false
}

@(private)
dot :: proc(a, b: Point) -> f64 {return a.x * b.x + a.y * b.y}
@(private)
cross :: proc(a, b: Point) -> f64 {return a.x * b.y - a.y * b.x}
@(private)
vector_length :: proc(a: Point) -> f64 {return math.sqrt(dot(a, a))}
@(private)
unit_vector :: proc(a: Point) -> Point {
	length := vector_length(a)
	return length == 0 ? {} : a / length
}
@(private)
right_normal :: proc(a: Point) -> Point {return unit_vector(Point{a.y, -a.x})}

// --- src/raster/cosmetic.odin ---

Cosmetic_Pen :: struct {
	// Width 0 behaves like Qt's 0-width cosmetic pen (full opacity 1 px).
	// Widths in (0, 1] scale coverage by int(256 * width).
	width: f64,
	cap: Line_Cap,
	dashes: []f64,
	dash_offset: f64,
}

@(private)
Cosmetic_Cap :: enum u8 {
	None  = 0,
	Begin = 1,
	End   = 2,
}

@(private)
Cosmetic_Dir :: enum u8 {
	None          = 0,
	Top_To_Bottom = 1,
	Bottom_To_Top = 2,
	Left_To_Right = 4,
	Right_To_Left = 8,
}

@(private)
COSMETIC_VERTICAL_MASK :: u8(0x3)
@(private)
COSMETIC_HORIZONTAL_MASK :: u8(0xc)

@(private)
Cosmetic_State :: struct {
	output: Span_Output,
	clip: Clip,
	xmin, xmax, ymin, ymax: f64,
	opacity: int,
	draw_caps: bool,
	antialias: bool,
	pattern: [1024]int,
	reverse_pattern: [1024]int,
	pattern_size: int,
	pattern_length: int,
	pattern_offset: int,
	last_pixel: [2]int,
	last_dir: u8,
	last_axis_aligned: bool,
}

@(private)
COSMETIC_INT_MIN :: min(i32)

@(private)
cosmetic_setup :: proc(target: Target, pen: Cosmetic_Pen, brush: Brush, clip: Clip, antialias: bool, mask: ^Clip_Mask) -> (Cosmetic_State, bool) {
	if !valid_target(target) {return {}, false}
	if math.is_nan(pen.width) || math.is_inf(pen.width) || pen.width < 0 || pen.width > 1 {return {}, false}
	if math.is_nan(pen.dash_offset) || math.is_inf(pen.dash_offset) {return {}, false}
	if len(pen.dashes) > 1024 {return {}, false}

	cl := clip_target(target, clip)
	s: Cosmetic_State
	s.output = Span_Output{target = target, brush = brush, mask = mask}
	s.clip = cl
	s.antialias = antialias
	s.draw_caps = pen.cap != .Flat

	if pen.width == 0 {
		s.opacity = 256
	} else {
		s.opacity = clamp(int(256.0 * pen.width), 0, 256)
	}

	if len(pen.dashes) > 0 {
		s.pattern_size = len(pen.dashes)
		total := 0
		for i in 0..<s.pattern_size {
			d := pen.dashes[i]
			if math.is_nan(d) || math.is_inf(d) {return {}, false}
			total += clamp(int(d * 64.0), 1, 65536)
			s.pattern[i] = total
		}
		total = 0
		for i in 0..<s.pattern_size {
			d := pen.dashes[s.pattern_size - 1 - i]
			total += clamp(int(d * 64.0), 1, 65536)
			s.reverse_pattern[i] = total
		}
		s.pattern_length = total
	}

	s.xmin = -1
	s.xmax = f64(target.width) + 1
	s.ymin = -1
	s.ymax = f64(target.height) + 1
	s.last_pixel = {int(COSMETIC_INT_MIN), int(COSMETIC_INT_MIN)}
	s.last_dir = 0
	s.last_axis_aligned = false
	return s, true
}

@(private)
cosmetic_draw_pixel :: proc(s: ^Cosmetic_State, x, y, coverage: int) {
	if x < s.clip.left || x >= s.clip.right || y < s.clip.top || y >= s.clip.bottom {return}
	cov := (coverage * s.opacity) >> 8
	if cov <= 0 {return}
	_ = emit_span(&s.output, y, x, x + 1, u32(cov))
}

@(private)
cosmetic_clip_line :: proc(s: ^Cosmetic_State, x1, y1, x2, y2: ^f64) -> bool {
	if math.is_nan(x1^) || math.is_inf(x1^) || math.is_nan(y1^) || math.is_inf(y1^) ||
	   math.is_nan(x2^) || math.is_inf(x2^) || math.is_nan(y2^) || math.is_inf(y2^) {
		return true
	}
	if x1^ < s.xmin {
		if x2^ <= s.xmin {s.last_pixel.x = int(COSMETIC_INT_MIN); return true}
		y1^ += (y2^ - y1^) / (x2^ - x1^) * (s.xmin - x1^)
		x1^ = s.xmin
	} else if x1^ > s.xmax {
		if x2^ >= s.xmax {s.last_pixel.x = int(COSMETIC_INT_MIN); return true}
		y1^ += (y2^ - y1^) / (x2^ - x1^) * (s.xmax - x1^)
		x1^ = s.xmax
	}
	if x2^ < s.xmin {
		s.last_pixel.x = int(COSMETIC_INT_MIN)
		y2^ += (y2^ - y1^) / (x2^ - x1^) * (s.xmin - x2^)
		x2^ = s.xmin
	} else if x2^ > s.xmax {
		s.last_pixel.x = int(COSMETIC_INT_MIN)
		y2^ += (y2^ - y1^) / (x2^ - x1^) * (s.xmax - x2^)
		x2^ = s.xmax
	}

	if y1^ < s.ymin {
		if y2^ <= s.ymin {s.last_pixel.x = int(COSMETIC_INT_MIN); return true}
		x1^ += (x2^ - x1^) / (y2^ - y1^) * (s.ymin - y1^)
		y1^ = s.ymin
	} else if y1^ > s.ymax {
		if y2^ >= s.ymax {s.last_pixel.x = int(COSMETIC_INT_MIN); return true}
		x1^ += (x2^ - x1^) / (y2^ - y1^) * (s.ymax - y1^)
		y1^ = s.ymax
	}
	if y2^ < s.ymin {
		s.last_pixel.x = int(COSMETIC_INT_MIN)
		x2^ += (x2^ - x1^) / (y2^ - y1^) * (s.ymin - y2^)
		y2^ = s.ymin
	} else if y2^ > s.ymax {
		s.last_pixel.x = int(COSMETIC_INT_MIN)
		x2^ += (x2^ - x1^) / (y2^ - y1^) * (s.ymax - y2^)
		y2^ = s.ymax
	}
	return false
}

@(private)
Cosmetic_Dasher :: struct {
	active: bool,
	pattern: []int,
	pattern_size: int,
	pattern_length: int,
	offset: int,
	dash_index: int,
	dash_on: int,
}

@(private)
cosmetic_dasher_init :: proc(s: ^Cosmetic_State, reverse: bool, start, stop: int) -> Cosmetic_Dasher {
	if s.pattern_size == 0 {return {}}
	d: Cosmetic_Dasher
	d.active = true
	d.pattern_size = s.pattern_size
	d.pattern_length = s.pattern_length
	delta := stop - start
	if reverse {
		d.pattern = s.reverse_pattern[:s.pattern_size]
		d.offset = s.pattern_length - s.pattern_offset - delta - ((start & 63) - 32)
		d.dash_on = 0
	} else {
		d.pattern = s.pattern[:s.pattern_size]
		d.offset = s.pattern_offset - ((start & 63) - 32)
		d.dash_on = 1
	}
	d.offset %= s.pattern_length
	if d.offset < 0 {d.offset += s.pattern_length}

	d.dash_index = 0
	for d.dash_index < s.pattern_size - 1 && d.offset >= d.pattern[d.dash_index] {
		d.dash_index += 1
	}
	s.pattern_offset = (s.pattern_offset + delta) % s.pattern_length
	return d
}

@(private)
cosmetic_dasher_on :: proc(d: ^Cosmetic_Dasher) -> bool {
	if !d.active {return true}
	return ((d.dash_index + d.dash_on) & 1) != 0
}

@(private)
cosmetic_dasher_adjust :: proc(d: ^Cosmetic_Dasher) {
	if !d.active {return}
	d.offset += 64
	if d.offset >= d.pattern[d.dash_index] {
		d.dash_index = (d.dash_index + 1) % d.pattern_size
	}
	d.offset %= d.pattern_length
}

@(private)
fdot16_div :: proc(x, y: int) -> i64 {
	return (i64(x) * (1 << 16)) / i64(y)
}

@(private)
swap_caps :: proc(caps: u8) -> u8 {
	return ((caps & u8(Cosmetic_Cap.Begin)) << 1) | ((caps & u8(Cosmetic_Cap.End)) >> 1)
}

@(private)
cap_adjust :: proc(caps: u8, x1, x2: ^int, y: ^i64, yinc: i64) {
	if (caps & u8(Cosmetic_Cap.Begin)) != 0 {
		x1^ -= 32
		y^ -= yinc >> 1
	}
	if (caps & u8(Cosmetic_Cap.End)) != 0 {
		x2^ += 32
	}
}

@(private)
cosmetic_calculate_last_point :: proc(s: ^Cosmetic_State, rx1, ry1, rx2, ry2: f64) {
	s.last_pixel = {int(COSMETIC_INT_MIN), int(COSMETIC_INT_MIN)}
	rx1, ry1, rx2, ry2 := rx1, ry1, rx2, ry2
	if cosmetic_clip_line(s, &rx1, &ry1, &rx2, &ry2) {return}

	x1, y1 := int(rx1 * 64.0), int(ry1 * 64.0)
	x2, y2 := int(rx2 * 64.0), int(ry2 * 64.0)
	dx, dy := abs(x2 - x1), abs(y2 - y1)

	if dx < dy {
		swapped := false
		if y1 > y2 {
			swapped = true
			y1, y2 = y2, y1
			x1, x2 = x2, x1
		}
		xinc := fdot16_div(x2 - x1, y2 - y1)
		x := i64(x1) * (1 << 10)
		y := (y1 + 32) >> 6
		ys := (y2 + 32) >> 6
		round := xinc > 0 ? 32 : 0
		if y != ys {
			x += (i64(y * 64 + round - y1) * xinc) >> 6
			if swapped {
				s.last_pixel = {int(x >> 16), y}
				s.last_dir = u8(Cosmetic_Dir.Bottom_To_Top)
			} else {
				s.last_pixel = {int((x + i64(ys - y - 1) * xinc) >> 16), ys - 1}
				s.last_dir = u8(Cosmetic_Dir.Top_To_Bottom)
			}
			s.last_axis_aligned = abs(xinc) < (1 << 14)
		}
	} else {
		if dx == 0 {return}
		swapped := false
		if x1 > x2 {
			swapped = true
			x1, x2 = x2, x1
			y1, y2 = y2, y1
		}
		yinc := fdot16_div(y2 - y1, x2 - x1)
		y := i64(y1) * (1 << 10)
		x := (x1 + 32) >> 6
		xs := (x2 + 32) >> 6
		round := yinc > 0 ? 32 : 0
		if x != xs {
			y += (i64(x * 64 + round - x1) * yinc) >> 6
			if swapped {
				s.last_pixel = {x, int(y >> 16)}
				s.last_dir = u8(Cosmetic_Dir.Right_To_Left)
			} else {
				s.last_pixel = {xs - 1, int((y + i64(xs - x - 1) * yinc) >> 16)}
				s.last_dir = u8(Cosmetic_Dir.Left_To_Right)
			}
			s.last_axis_aligned = abs(yinc) < (1 << 14)
		}
	}
}

@(private)
cosmetic_draw_line_aliased :: proc(s: ^Cosmetic_State, rx1, ry1, rx2, ry2: f64, caps: u8) -> bool {
	did_draw := abs(rx2 - rx1) + abs(ry2 - ry1) >= 1.0
	rx1, ry1, rx2, ry2 := rx1, ry1, rx2, ry2
	caps := caps
	if cosmetic_clip_line(s, &rx1, &ry1, &rx2, &ry2) {return true}

	x1, y1 := int(rx1 * 64.0), int(ry1 * 64.0)
	x2, y2 := int(rx2 * 64.0), int(ry2 * 64.0)
	dx, dy := abs(x2 - x1), abs(y2 - y1)
	last := s.last_pixel

	if dx < dy {
		dir := u8(Cosmetic_Dir.Top_To_Bottom)
		swapped := false
		if y1 > y2 {
			swapped = true
			y1, y2 = y2, y1
			x1, x2 = x2, x1
			caps = swap_caps(caps)
			dir = u8(Cosmetic_Dir.Bottom_To_Top)
		}
		xinc := fdot16_div(x2 - x1, y2 - y1)
		x := i64(x1) * (1 << 10)

		if (s.last_dir ~ COSMETIC_VERTICAL_MASK) == dir {
			caps |= swapped ? u8(Cosmetic_Cap.End) : u8(Cosmetic_Cap.Begin)
		}
		cap_adjust(caps, &y1, &y2, &x, xinc)

		y := (y1 + 32) >> 6
		ys := (y2 + 32) >> 6
		round := xinc > 0 ? 32 : 0

		if (caps & u8(Cosmetic_Cap.Begin)) != 0 && s.last_pixel.y == y + 1 {y += 1}

		if y != ys {
			x += (i64(y * 64 + round - y1) * xinc) >> 6
			first := [2]int{int(x >> 16), y}
			last = {int((x + i64(ys - y - 1) * xinc) >> 16), ys - 1}
			if swapped {first, last = last, first}

			axis_aligned := abs(xinc) < (1 << 14)
			if s.last_pixel.x > int(COSMETIC_INT_MIN) {
				if first.x == s.last_pixel.x && first.y == s.last_pixel.y {
					if swapped {
						ys -= 1
					} else {
						y += 1
						x += xinc
					}
				} else if s.last_dir != dir &&
				          (((axis_aligned && s.last_axis_aligned) &&
				            s.last_pixel.x != first.x && s.last_pixel.y != first.y) ||
				           (abs(s.last_pixel.x - first.x) > 1 ||
				            abs(s.last_pixel.y - first.y) > 1)) {
					if swapped {
						ys += 1
					} else {
						y -= 1
						x -= xinc
					}
				} else if s.last_dir == dir &&
				          (abs(s.last_pixel.x - first.x) <= 1 &&
				           abs(s.last_pixel.y - first.y) > 1) {
					x += xinc >> 1
					if swapped {
						last.x = int(x >> 16)
					} else {
						last.x = int((x + i64(ys - y - 1) * xinc) >> 16)
					}
				}
			}
			s.last_dir = dir
			s.last_axis_aligned = axis_aligned

			dasher := cosmetic_dasher_init(s, swapped, y * 64, ys * 64)
			for {
				if cosmetic_dasher_on(&dasher) {
					cosmetic_draw_pixel(s, int(x >> 16), y, 255)
				}
				cosmetic_dasher_adjust(&dasher)
				x += xinc
				y += 1
				if y >= ys {break}
			}
			did_draw = true
		}
	} else {
		if dx == 0 {return true}
		dir := u8(Cosmetic_Dir.Left_To_Right)
		swapped := false
		if x1 > x2 {
			swapped = true
			x1, x2 = x2, x1
			y1, y2 = y2, y1
			caps = swap_caps(caps)
			dir = u8(Cosmetic_Dir.Right_To_Left)
		}
		yinc := fdot16_div(y2 - y1, x2 - x1)
		y := i64(y1) * (1 << 10)

		if (s.last_dir ~ COSMETIC_HORIZONTAL_MASK) == dir {
			caps |= swapped ? u8(Cosmetic_Cap.End) : u8(Cosmetic_Cap.Begin)
		}
		cap_adjust(caps, &x1, &x2, &y, yinc)

		x := (x1 + 32) >> 6
		xs := (x2 + 32) >> 6
		round := yinc > 0 ? 32 : 0

		if (caps & u8(Cosmetic_Cap.Begin)) != 0 && s.last_pixel.x == x + 1 {x += 1}

		if x != xs {
			y += (i64(x * 64 + round - x1) * yinc) >> 6
			first := [2]int{x, int(y >> 16)}
			last = {xs - 1, int((y + i64(xs - x - 1) * yinc) >> 16)}
			if swapped {first, last = last, first}

			axis_aligned := abs(yinc) < (1 << 14)
			if s.last_pixel.x > int(COSMETIC_INT_MIN) {
				if first.x == s.last_pixel.x && first.y == s.last_pixel.y {
					if swapped {
						xs -= 1
					} else {
						x += 1
						y += yinc
					}
				} else if s.last_dir != dir &&
				          (((axis_aligned && s.last_axis_aligned) &&
				            s.last_pixel.x != first.x && s.last_pixel.y != first.y) ||
				           (abs(s.last_pixel.x - first.x) > 1 ||
				            abs(s.last_pixel.y - first.y) > 1)) {
					if swapped {
						xs += 1
					} else {
						x -= 1
						y -= yinc
					}
				} else if s.last_dir == dir &&
				          (abs(s.last_pixel.x - first.x) <= 1 &&
				           abs(s.last_pixel.y - first.y) > 1) {
					y += yinc >> 1
					if swapped {
						last.y = int(y >> 16)
					} else {
						last.y = int((y + i64(xs - x - 1) * yinc) >> 16)
					}
				}
			}
			s.last_dir = dir
			s.last_axis_aligned = axis_aligned

			dasher := cosmetic_dasher_init(s, swapped, x * 64, xs * 64)
			for {
				if cosmetic_dasher_on(&dasher) {
					cosmetic_draw_pixel(s, x, int(y >> 16), 255)
				}
				cosmetic_dasher_adjust(&dasher)
				y += yinc
				x += 1
				if x >= xs {break}
			}
			did_draw = true
		}
	}
	s.last_pixel = last
	return did_draw
}

@(private)
cosmetic_draw_line_aa :: proc(s: ^Cosmetic_State, rx1, ry1, rx2, ry2: f64, caps: u8) -> bool {
	rx1, ry1, rx2, ry2 := rx1, ry1, rx2, ry2
	caps := caps
	if cosmetic_clip_line(s, &rx1, &ry1, &rx2, &ry2) {return true}

	x1, y1 := int(rx1 * 64.0), int(ry1 * 64.0)
	x2, y2 := int(rx2 * 64.0), int(ry2 * 64.0)
	dx, dy := x2 - x1, y2 - y1

	if abs(dx) < abs(dy) {
		xinc := fdot16_div(dx, dy)
		swapped := false
		if y1 > y2 {
			y1, y2 = y2, y1
			x1, x2 = x2, x1
			swapped = true
			caps = swap_caps(caps)
		}
		x := i64(x1 - 32) * (1 << 10)
		x -= (i64((y1 & 63) - 32) * xinc) >> 6
		cap_adjust(caps, &y1, &y2, &x, xinc)

		dasher := cosmetic_dasher_init(s, swapped, y1, y2)
		y := y1 >> 6
		ys := y2 >> 6

		alpha_start, alpha_end: int
		if y == ys {
			alpha_start = y2 - y1
			alpha_end = 0
		} else {
			alpha_start = 64 - (y1 & 63)
			alpha_end = y2 & 63
		}

		if cosmetic_dasher_on(&dasher) {
			alpha := int(u8(x >> 8))
			cosmetic_draw_pixel(s, int(x >> 16), y, ((255 - alpha) * alpha_start) >> 6)
			cosmetic_draw_pixel(s, int(x >> 16) + 1, y, (alpha * alpha_start) >> 6)
		}
		cosmetic_dasher_adjust(&dasher)
		x += xinc
		y += 1
		if y < ys {
			for {
				if cosmetic_dasher_on(&dasher) {
					alpha := int(u8(x >> 8))
					cosmetic_draw_pixel(s, int(x >> 16), y, 255 - alpha)
					cosmetic_draw_pixel(s, int(x >> 16) + 1, y, alpha)
				}
				cosmetic_dasher_adjust(&dasher)
				x += xinc
				y += 1
				if y >= ys {break}
			}
		}
		if alpha_end != 0 && cosmetic_dasher_on(&dasher) {
			alpha := int(u8(x >> 8))
			cosmetic_draw_pixel(s, int(x >> 16), y, ((255 - alpha) * alpha_end) >> 6)
			cosmetic_draw_pixel(s, int(x >> 16) + 1, y, (alpha * alpha_end) >> 6)
		}
	} else {
		if dx == 0 {return true}
		yinc := fdot16_div(dy, dx)
		swapped := false
		if x1 > x2 {
			x1, x2 = x2, x1
			y1, y2 = y2, y1
			swapped = true
			caps = swap_caps(caps)
		}
		y := i64(y1 - 32) * (1 << 10)
		y -= (i64((x1 & 63) - 32) * yinc) >> 6
		cap_adjust(caps, &x1, &x2, &y, yinc)

		dasher := cosmetic_dasher_init(s, swapped, x1, x2)
		x := x1 >> 6
		xs := x2 >> 6

		alpha_start, alpha_end: int
		if x == xs {
			alpha_start = x2 - x1
			alpha_end = 0
		} else {
			alpha_start = 64 - (x1 & 63)
			alpha_end = x2 & 63
		}

		if cosmetic_dasher_on(&dasher) {
			alpha := int(u8(y >> 8))
			cosmetic_draw_pixel(s, x, int(y >> 16), ((255 - alpha) * alpha_start) >> 6)
			cosmetic_draw_pixel(s, x, int(y >> 16) + 1, (alpha * alpha_start) >> 6)
		}
		cosmetic_dasher_adjust(&dasher)
		y += yinc
		x += 1
		if x < xs {
			for {
				if cosmetic_dasher_on(&dasher) {
					alpha := int(u8(y >> 8))
					cosmetic_draw_pixel(s, x, int(y >> 16), 255 - alpha)
					cosmetic_draw_pixel(s, x, int(y >> 16) + 1, alpha)
				}
				cosmetic_dasher_adjust(&dasher)
				y += yinc
				x += 1
				if x >= xs {break}
			}
		}
		if alpha_end != 0 && cosmetic_dasher_on(&dasher) {
			alpha := int(u8(y >> 8))
			cosmetic_draw_pixel(s, x, int(y >> 16), ((255 - alpha) * alpha_end) >> 6)
			cosmetic_draw_pixel(s, x, int(y >> 16) + 1, (alpha * alpha_end) >> 6)
		}
	}
	return true
}

@(private)
cosmetic_stroke_seg :: proc(s: ^Cosmetic_State, rx1, ry1, rx2, ry2: f64, caps: u8) -> bool {
	if s.antialias {
		return cosmetic_draw_line_aa(s, rx1, ry1, rx2, ry2, caps)
	}
	return cosmetic_draw_line_aliased(s, rx1, ry1, rx2, ry2, caps)
}

@(private)
cosmetic_render_cubic :: proc(s: ^Cosmetic_State, p1, p2, p3, p4: Point, caps: u8) {
	MAX_SUBDIV :: 6
	pts: [3 * MAX_SUBDIV + 4]Point
	pts[3] = p1
	pts[2] = p2
	pts[1] = p3
	pts[0] = p4
	cosmetic_render_cubic_subdiv(s, pts[:], 0, MAX_SUBDIV, caps)
}

@(private)
cosmetic_split_cubic :: proc(pts: []Point) {
	pts[6].x = pts[3].x
	cx := pts[1].x
	dx := pts[2].x
	ax := (pts[0].x + cx) * 0.5
	pts[1].x = ax
	bx := (pts[3].x + dx) * 0.5
	pts[5].x = bx
	cx = (cx + dx) * 0.5
	ax = (ax + cx) * 0.5
	pts[2].x = ax
	bx = (bx + cx) * 0.5
	pts[4].x = bx
	pts[3].x = (ax + bx) * 0.5

	pts[6].y = pts[3].y
	cy := pts[1].y
	dy := pts[2].y
	ay := (pts[0].y + cy) * 0.5
	pts[1].y = ay
	by := (pts[3].y + dy) * 0.5
	pts[5].y = by
	cy = (cy + dy) * 0.5
	ay = (ay + cy) * 0.5
	pts[2].y = ay
	by = (by + cy) * 0.5
	pts[4].y = by
	pts[3].y = (ay + by) * 0.5
}

@(private)
cosmetic_render_cubic_subdiv :: proc(s: ^Cosmetic_State, pts: []Point, offset: int, level: int, caps: u8) {
	p := pts[offset:]
	if level > 0 {
		dx := p[3].x - p[0].x
		dy := p[3].y - p[0].y
		length := 0.25 * (abs(dx) + abs(dy))
		if abs(dx * (p[0].y - p[2].y) - dy * (p[0].x - p[2].x)) >= length ||
		   abs(dx * (p[0].y - p[1].y) - dy * (p[0].x - p[1].x)) >= length {
			cosmetic_split_cubic(p)
			cosmetic_render_cubic_subdiv(s, pts, offset + 3, level - 1, caps & u8(Cosmetic_Cap.Begin))
			cosmetic_render_cubic_subdiv(s, pts, offset, level - 1, caps & u8(Cosmetic_Cap.End))
			return
		}
	}
	_ = cosmetic_stroke_seg(s, p[3].x, p[3].y, p[0].x, p[0].y, caps)
}

// Draw a 1-pixel cosmetic line matching Qt's QCosmeticStroker::drawLine.
stroke_cosmetic_line :: proc(target: Target, p1, p2: Point, pen: Cosmetic_Pen, brush: Brush, clip: Clip,
                             antialias := false, mask: ^Clip_Mask = nil) -> bool {
	s, ok := cosmetic_setup(target, pen, brush, clip, antialias, mask)
	if !ok {return false}
	if empty_clip(s.clip) {return true}
	if p1 == p2 {
		cosmetic_draw_pixel(&s, int(math.floor(p1.x)), int(math.floor(p1.y)), 255)
		return true
	}
	s.pattern_offset = int(pen.dash_offset * 64.0)
	caps := s.draw_caps ? (u8(Cosmetic_Cap.Begin) | u8(Cosmetic_Cap.End)) : 0
	_ = cosmetic_stroke_seg(&s, p1.x, p1.y, p2.x, p2.y, caps)
	return true
}

// Draw a path with a 1-pixel cosmetic pen matching Qt's QCosmeticStroker::drawPath.
stroke_cosmetic_path :: proc(target: Target, path: []Path_Element, pen: Cosmetic_Pen, brush: Brush, clip: Clip,
                             antialias := false, mask: ^Clip_Mask = nil) -> bool {
	s, ok := cosmetic_setup(target, pen, brush, clip, antialias, mask)
	if !ok {return false}
	if empty_clip(s.clip) || len(path) == 0 {return true}

	// Process one subpath at a time (starting at each Move_To).
	i := 0
	for i < len(path) {
		mv, is_move := path[i].(Move_To)
		if !is_move {return false}
		start := mv.point
		j := i + 1
		end_point := start
		last_prev := start
		has_close := false
		for j < len(path) {
			if _, next_move := path[j].(Move_To); next_move {break}
			switch e in path[j] {
			case Line_To:
				last_prev = end_point
				end_point = e.point
			case Cubic_To:
				last_prev = e.second
				end_point = e.end
			case Close_Path:
				has_close = true
				if end_point != start {
					last_prev = end_point
					end_point = start
				}
			case Move_To:
			}
			j += 1
		}

		closed := has_close || (j > i + 1 && end_point == start)
		s.pattern_offset = int(pen.dash_offset * 64.0)
		s.last_pixel = {int(COSMETIC_INT_MIN), int(COSMETIC_INT_MIN)}
		s.last_dir = 0
		s.last_axis_aligned = false
		if closed && j > i + 1 {
			cosmetic_calculate_last_point(&s, last_prev.x, last_prev.y, end_point.x, end_point.y)
		}

		caps := (!closed && s.draw_caps) ? u8(Cosmetic_Cap.Begin) : 0
		cur := start
		for k := i + 1; k < j; k += 1 {
			is_last := (k == j - 1)
			switch e in path[k] {
			case Line_To:
				if !closed && s.draw_caps && is_last {caps |= u8(Cosmetic_Cap.End)}
				_ = cosmetic_stroke_seg(&s, cur.x, cur.y, e.point.x, e.point.y, caps)
				cur = e.point
			case Cubic_To:
				if !closed && s.draw_caps && is_last {caps |= u8(Cosmetic_Cap.End)}
				cosmetic_render_cubic(&s, cur, e.first, e.second, e.end, caps)
				cur = e.end
			case Close_Path:
				if cur != start {
					_ = cosmetic_stroke_seg(&s, cur.x, cur.y, start.x, start.y, caps)
					cur = start
				}
			case Move_To:
			}
			caps = 0
		}
		i = j
	}
	return true
}

// --- src/renderer_cpu/cpu_renderer.odin ---

// Offscreen layer buffer cached by Paint_Layer_Pass.key.
Layer_Buffer :: struct {
	pixels:     [dynamic]u32,
	width:      int,
	height:     int,
	last_frame: u64,
}

@(private)
CPU_Cached_Glyph :: struct {
	offset, length: int,
	width, height:  int,
	color:          bool,
}

@(private)
CPU_Cached_Image :: struct {
	src_ptr:  rawptr,
	revision: u32,
	width:    int,
	height:   int,
	pixels:   [dynamic]u32,
}

// Reusable state for rendering Paint_Frame display lists onto any Target.
// Independent of SDL, Wayland, and windowing.
CPU_SHADOW_CACHE_CAP :: 64
CPU_GRADIENT_CACHE_CAP :: 16

@(private)
CPU_Gradient_Key :: struct {
	stops_rgba: [GRADIENT_STOP_MAX]u32,
	stops_pos:  [GRADIENT_STOP_MAX]u16,
	count:      u8,
}

@(private)
CPU_Gradient_Entry :: struct {
	key:      CPU_Gradient_Key,
	table:    [GRADIENT_TABLE_SIZE]u32,
	last_use: u64,
	valid:    bool,
}

@(private)
CPU_Shadow_Key :: struct {
	radii_q:   [4]u16, // quantized to 1/4 px
	sigma_q:   u16,    // quantized to 1/16 px
	box_w:     u16,    // 0 for 9-slice patch, >0 for exact-size small shadow
	box_h:     u16,
	is_9slice: bool,
}

@(private)
CPU_Shadow_Entry :: struct {
	key:      CPU_Shadow_Key,
	pixels:   [dynamic]u8,
	width:    int,
	height:   int,
	slice:    int, // corner width/height for 9-slice
	last_use: u64,
	valid:    bool,
}

CPU_Renderer :: struct {
	allocator:        mem.Allocator,
	scratch:          Scratch,
	clip_mask:        Clip_Mask,
	clip_mask_id:     u32,
	clip_mask_used:   bool,
	glyph_scratch:    [dynamic]u8,
	glyph_arena:      [dynamic]u8,
	glyph_cache:      map[Glyph_Key]CPU_Cached_Glyph,
	shadow_cache:     [CPU_SHADOW_CACHE_CAP]CPU_Shadow_Entry,
	shadow_clock:     u64,
	gradient_cache:   [CPU_GRADIENT_CACHE_CAP]CPU_Gradient_Entry,
	gradient_clock:   u64,
	image_scratch:    [dynamic]u32,
	image_cache:      map[Image_Handle]CPU_Cached_Image,
	path_scratch:     [dynamic]Path_Element,
	layers:           map[u64]Layer_Buffer,
	layer_frame_seq:  u64,
	barrier_stack:    [dynamic]Barrier_State,
	barrier_pool:     [dynamic][dynamic]u32,
	tile_hashes:      [dynamic]u64,
	prev_tile_hashes: [dynamic]u64,
	dirty_rects:      [dynamic]Clip,
	tile_w, tile_h:   int,
	tiles_valid:      bool,
}

@(private)
Barrier_State :: struct {
	saved_target: Target,
	saved_ox:     f64,
	saved_oy:     f64,
	dst_clip:     Clip,
	pixels:       [dynamic]u32,
	opacity:      f32,
	blur:         f32,
}

cpu_init :: proc(allocator := context.allocator) -> CPU_Renderer {
	r: CPU_Renderer
	r.allocator = allocator
	r.scratch = init_scratch(allocator)
	r.clip_mask = init_clip_mask(allocator)
	r.glyph_scratch.allocator = allocator
	r.glyph_arena.allocator = allocator
	r.glyph_cache = make(map[Glyph_Key]CPU_Cached_Glyph, 256, allocator)
	r.image_scratch.allocator = allocator
	r.image_cache = make(map[Image_Handle]CPU_Cached_Image, 16, allocator)
	r.path_scratch.allocator = allocator
	r.layers = make(map[u64]Layer_Buffer, 16, allocator)
	r.barrier_stack.allocator = allocator
	r.barrier_pool.allocator = allocator
	r.tile_hashes.allocator = allocator
	r.prev_tile_hashes.allocator = allocator
	r.dirty_rects.allocator = allocator
	return r
}

cpu_destroy :: proc(r: ^CPU_Renderer) {
	if r == nil {return}
	destroy_scratch(&r.scratch)
	destroy_clip_mask(&r.clip_mask)
	delete(r.glyph_scratch)
	delete(r.glyph_arena)
	delete(r.glyph_cache)
	for &se in r.shadow_cache {
		delete(se.pixels)
	}
	delete(r.image_scratch)
	for _, &ci in r.image_cache {
		delete(ci.pixels)
	}
	delete(r.image_cache)
	delete(r.path_scratch)
	for _, &layer in r.layers {
		delete(layer.pixels)
	}
	delete(r.layers)
	for &b in r.barrier_stack {
		delete(b.pixels)
	}
	delete(r.barrier_stack)
	for &buf in r.barrier_pool {
		delete(buf)
	}
	delete(r.barrier_pool)
	delete(r.tile_hashes)
	delete(r.prev_tile_hashes)
	delete(r.dirty_rects)
	r^ = {}
}

// Render an entire Paint_Frame (or only damage_clip if specified) into a
// caller-owned premultiplied 0xAARRGGBB Target.
cpu_render_frame :: proc(
	r: ^CPU_Renderer,
	target: Target,
	frame: ^Paint_Frame,
	glyphs: Glyph_Rasterizer = {},
	images: Image_Resolver = {},
	damage_clip: Maybe(Clip) = nil,
) -> bool {
	if dc, has_dc := damage_clip.?; has_dc {
		clips := [1]Clip{dc}
		return cpu_render_frame_rects(r, target, frame, clips[:], glyphs, images)
	}
	return cpu_render_frame_rects(r, target, frame, nil, glyphs, images)
}

// Render a Paint_Frame into only the specified disjoint damage_clips (or the
// full target when damage_clips is empty).
cpu_render_frame_rects :: proc(
	r: ^CPU_Renderer,
	target: Target,
	frame: ^Paint_Frame,
	damage_clips: []Clip,
	glyphs: Glyph_Rasterizer = {},
	images: Image_Resolver = {},
) -> bool {
	if r == nil || frame == nil || target.width <= 0 || target.height <= 0 {return false}
	scale := f64(frame.pixel_density > 0 ? frame.pixel_density : 1.0)
	full_clip := target_clip(target)
	single_clip: [1]Clip
	clips := damage_clips
	if len(clips) == 0 {
		single_clip[0] = full_clip
		clips = single_clip[:]
	}

	// Verify at least one clamped clip is non-empty.
	any_non_empty := false
	for dc in clips {
		l := max(0, dc.left)
		t := max(0, dc.top)
		ri := min(target.width, dc.right)
		b := min(target.height, dc.bottom)
		if l < ri && t < b {any_non_empty = true; break}
	}
	if !any_non_empty {return true}

	// 1. Render any offscreen layer passes first.
	r.layer_frame_seq += 1
	for pass in frame.layer_passes {
		w := max(1, int(math.ceil(f64(pass.size.x) * scale)))
		h := max(1, int(math.ceil(f64(pass.size.y) * scale)))
		layer, ok := &r.layers[pass.key]
		if !ok {
			r.layers[pass.key] = Layer_Buffer{}
			layer = &r.layers[pass.key]
			layer.pixels.allocator = r.allocator
		}
		if resize(&layer.pixels, w * h) != nil {return false}
		layer.width = w
		layer.height = h
		layer.last_frame = r.layer_frame_seq
		clear_px := rgba_to_argb(pass.clear_color, pass.opaque)
		slice.fill(layer.pixels[:], clear_px)

		start := int(pass.command_start)
		end := min(len(frame.layer_commands), start + int(pass.command_count))
		if start < end {
			layer_target := Target{layer.pixels[:], w, h, w}
			layer_clip := [1]Clip{target_clip(layer_target)}
			execute_commands(r, layer_target, frame, frame.layer_commands[start:end], pass.origin, scale, glyphs, images, layer_clip[:])
			if pass.clip_path_count > 0 {
				apply_layer_clip_path_cpu(r, layer, frame, pass, scale)
			}
			if pass.blur > 0.1 {
				sigma := pass.blur * f32(scale)
				tmp: [dynamic]u32
				if len(r.barrier_pool) > 0 {
					tmp = pop(&r.barrier_pool)
				} else {
					tmp.allocator = r.allocator
				}
				cpu_gaussian_blur_argb(layer.pixels[:w * h], w, h, sigma, &tmp)
				append(&r.barrier_pool, tmp)
			}
		}
	}
	// Prune unused offscreen layer buffers so dynamic layer keys cannot grow RAM unboundedly.
	CPU_LAYER_CACHE_MAX :: 64
	if len(r.layers) > CPU_LAYER_CACHE_MAX {
		stale := make([dynamic]u64, 0, 16, context.temp_allocator)
		for k, &lb in r.layers {
			if r.layer_frame_seq > lb.last_frame + 120 {
				delete(lb.pixels)
				append(&stale, k)
			}
		}
		for k in stale {delete_key(&r.layers, k)}
	}

	// 2. Clear only the damaged rectangles on the main target and execute intersecting commands.
	clear_px := rgba_to_argb(frame.clear_color, frame.opaque_backdrop)
	for dc in clips {
		l := max(0, dc.left)
		t := max(0, dc.top)
		ri := min(target.width, dc.right)
		b := min(target.height, dc.bottom)
		if l >= ri || t >= b {continue}
		for y in t..<b {
			row := target.pixels[y * target.stride + l : y * target.stride + ri]
			slice.fill(row, clear_px)
		}
	}
	execute_commands(r, target, frame, frame.commands[:], frame.origin, scale, glyphs, images, clips)
	return true
}

// Fast row-wise pixel copy from src to dst for each clamped rect (front-buffer slot repair).
cpu_copy_rects :: proc(dst, src: Target, rects: []Clip) {
	if len(dst.pixels) == 0 || len(src.pixels) == 0 || len(rects) == 0 {return}
	w := min(dst.width, src.width)
	h := min(dst.height, src.height)
	if w <= 0 || h <= 0 {return}
	for rc in rects {
		l := max(0, rc.left)
		t := max(0, rc.top)
		ri := min(w, rc.right)
		b := min(h, rc.bottom)
		if l >= ri || t >= b {continue}
		row_bytes := (ri - l) * size_of(u32)
		for y in t..<b {
			mem.copy(&dst.pixels[y * dst.stride + l], &src.pixels[y * src.stride + l], row_bytes)
		}
	}
}

// Overlap-safe scroll pixel blit: copies src[y - dy][x - dx] -> dst[y][x] for all (x, y) in preserved.
// Safe both for separate front->back targets and for in-place dst == src (e.g. offscreen buffer).
cpu_scroll_blit_rect :: proc(dst, src: Target, preserved: Clip, dx, dy: int) {
	if len(dst.pixels) == 0 || len(src.pixels) == 0 {return}
	w := min(dst.width, src.width)
	h := min(dst.height, src.height)
	l := max(preserved.left, max(0, dx))
	t := max(preserved.top, max(0, dy))
	ri := min(preserved.right, min(w, w + dx))
	b := min(preserved.bottom, min(h, h + dy))
	if l >= ri || t >= b {return}
	row_bytes := (ri - l) * size_of(u32)
	if dy > 0 {
		for y := b - 1; y >= t; y -= 1 {
			mem.copy(&dst.pixels[y * dst.stride + l], &src.pixels[(y - dy) * src.stride + (l - dx)], row_bytes)
		}
	} else {
		for y := t; y < b; y += 1 {
			mem.copy(&dst.pixels[y * dst.stride + l], &src.pixels[(y - dy) * src.stride + (l - dx)], row_bytes)
		}
	}
}

// Geometric rectangle subtraction: out = union(a) \ union(b), clamped to [0, width) x [0, height).
// Output rectangles are disjoint when input a rectangles are disjoint.
cpu_subtract_rects :: proc(a, b: []Clip, width, height: int, out: ^[dynamic]Clip) {
	clear(out)
	if len(a) == 0 || width <= 0 || height <= 0 {return}
	for r in a {
		l := max(0, r.left)
		t := max(0, r.top)
		ri := min(width, r.right)
		bo := min(height, r.bottom)
		if l < ri && t < bo {
			append(out, Clip{l, t, ri, bo})
		}
	}
	for sub in b {
		sl := max(0, sub.left)
		st := max(0, sub.top)
		sr := min(width, sub.right)
		sb := min(height, sub.bottom)
		if sl >= sr || st >= sb {continue}
		i := 0
		for i < len(out^) {
			r := out^[i]
			if r.right <= sl || r.left >= sr || r.bottom <= st || r.top >= sb {
				i += 1
				continue
			}
			last := len(out^) - 1
			out^[i] = out^[last]
			pop(out)
			if r.top < st {
				append(out, Clip{r.left, r.top, r.right, st})
			}
			if r.bottom > sb {
				append(out, Clip{r.left, sb, r.right, r.bottom})
			}
			mid_t := max(r.top, st)
			mid_b := min(r.bottom, sb)
			if r.left < sl {
				append(out, Clip{r.left, mid_t, sl, mid_b})
			}
			if r.right > sr {
				append(out, Clip{sr, mid_t, r.right, mid_b})
			}
		}
	}
}

@(private)
execute_commands :: proc(
	r: ^CPU_Renderer,
	root_target: Target,
	frame: ^Paint_Frame,
	commands: []Render_Command,
	origin: [2]f32,
	scale: f64,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
	damage_clips: []Clip,
) {
	active_target := root_target
	r.clip_mask_id = 0
	r.clip_mask_used = false
	ox, oy := f64(origin.x), f64(origin.y)

	// Compute union of damage_clips clamped to root_target for O(1) fast rejection.
	union_clip := Clip{root_target.width, root_target.height, 0, 0}
	for dc in damage_clips {
		l := max(0, dc.left)
		t := max(0, dc.top)
		ri := min(root_target.width, dc.right)
		b := min(root_target.height, dc.bottom)
		if l < ri && t < b {
			union_clip.left = min(union_clip.left, l)
			union_clip.top = min(union_clip.top, t)
			union_clip.right = max(union_clip.right, ri)
			union_clip.bottom = max(union_clip.bottom, b)
		}
	}
	if union_clip.left >= union_clip.right || union_clip.top >= union_clip.bottom {return}
	multi_clip := len(damage_clips) > 1
	skip_barrier_depth := 0

	for cmd_idx := 0; cmd_idx < len(commands); cmd_idx += 1 {
		cmd := commands[cmd_idx]
		switch d in cmd.data {
		case Paint_Alpha_Barrier_Begin:
			if skip_barrier_depth > 0 {
				skip_barrier_depth += 1
				continue
			}
			parent_clip := len(r.barrier_stack) == 0 ? union_clip : target_clip(active_target)
			raw_b := command_pixel_bounds(frame, cmd, ox, oy, scale, active_target.width, active_target.height)
			bclip := Clip{
				max(raw_b.left, parent_clip.left),
				max(raw_b.top, parent_clip.top),
				min(raw_b.right, parent_clip.right),
				min(raw_b.bottom, parent_clip.bottom),
			}
			bw := bclip.right - bclip.left
			bh := bclip.bottom - bclip.top
			if bw <= 0 || bh <= 0 {
				skip_barrier_depth = 1
				continue
			}
			buf: [dynamic]u32
			if len(r.barrier_pool) > 0 {
				buf = pop(&r.barrier_pool)
			} else {
				buf.allocator = r.allocator
			}
			if resize(&buf, bw * bh) == nil {
				slice.fill(buf[:], 0)
				state := Barrier_State{
					saved_target = active_target,
					saved_ox     = ox,
					saved_oy     = oy,
					dst_clip     = bclip,
					pixels       = buf,
					opacity      = d.opacity,
					blur         = d.blur,
				}
				if _, err := append(&r.barrier_stack, state); err == nil {
					active_target = Target{r.barrier_stack[len(r.barrier_stack) - 1].pixels[:], bw, bh, bw}
					ox += f64(bclip.left) / scale
					oy += f64(bclip.top) / scale
					r.clip_mask_id = 0
					r.clip_mask_used = false
				} else {
					append(&r.barrier_pool, buf)
				}
			} else {
				append(&r.barrier_pool, buf)
			}
			continue
		case Paint_Alpha_Barrier_End:
			if skip_barrier_depth > 0 {
				skip_barrier_depth -= 1
				continue
			}
			if len(r.barrier_stack) > 0 {
				top := pop(&r.barrier_stack)
				op := u8(clamp(int(math.round(f64(top.opacity) * 255.0)), 0, 255))
				bw := top.dst_clip.right - top.dst_clip.left
				bh := top.dst_clip.bottom - top.dst_clip.top
				if top.blur > 0.0 {
					sigma := top.blur * f32(scale)
					tmp: [dynamic]u32
					if len(r.barrier_pool) > 0 {
						tmp = pop(&r.barrier_pool)
					} else {
						tmp.allocator = r.allocator
					}
					cpu_gaussian_blur_argb(top.pixels[:bw * bh], bw, bh, sigma, &tmp)
					append(&r.barrier_pool, tmp)
				}
				src := Target{top.pixels[:bw * bh], bw, bh, bw}
				src_rect := Rect{0, 0, f64(bw), f64(bh)}
				dst_rect := Rect{f64(top.dst_clip.left), f64(top.dst_clip.top), f64(bw), f64(bh)}
				if len(r.barrier_stack) == 0 && multi_clip {
					for dc in damage_clips {
						c := Clip{
							max(top.dst_clip.left, max(0, dc.left)),
							max(top.dst_clip.top, max(0, dc.top)),
							min(top.dst_clip.right, min(top.saved_target.width, dc.right)),
							min(top.dst_clip.bottom, min(top.saved_target.height, dc.bottom)),
						}
						if c.left < c.right && c.top < c.bottom {
							_ = blit_image_scaled(top.saved_target, src, dst_rect, src_rect, .Nearest, .Source_Over, c, op)
						}
					}
				} else {
					_ = blit_image_scaled(top.saved_target, src, dst_rect, src_rect, .Nearest, .Source_Over, top.dst_clip, op)
				}
				active_target = top.saved_target
				ox = top.saved_ox
				oy = top.saved_oy
				r.clip_mask_id = 0
				r.clip_mask_used = false
				if _, err := append(&r.barrier_pool, top.pixels); err != nil {
					delete(top.pixels)
				}
			}
			continue
		case Paint_Shape_Group_Begin:
			if skip_barrier_depth > 0 {continue}
			// Find matching Paint_Shape_Group_End and evaluate CSG SDF group with full Vulkan parity.
			end_idx := -1
			for j := cmd_idx + 1; j < len(commands); j += 1 {
				if _, is_end := commands[j].data.(Paint_Shape_Group_End); is_end {
					end_idx = j
					break
				}
			}
			if end_idx > cmd_idx {
				end_cmd := commands[end_idx]
				end_data := end_cmd.data.(Paint_Shape_Group_End)
				raw_clip := resolve_clip_rect(end_cmd.clip, ox, oy, scale, active_target)
				active_union := len(r.barrier_stack) == 0 ? union_clip : target_clip(active_target)
				uclip := Clip{
					max(raw_clip.left, active_union.left),
					max(raw_clip.top, active_union.top),
					min(raw_clip.right, active_union.right),
					min(raw_clip.bottom, active_union.bottom),
				}
				if uclip.left < uclip.right && uclip.top < uclip.bottom {
					mask := resolve_clip_mask(r, frame, end_cmd.clip_index, ox, oy, scale, active_target)
					members := commands[cmd_idx + 1 : end_idx]
					if !multi_clip || len(r.barrier_stack) != 0 {
						draw_shape_group_cmd(r, active_target, frame, end_cmd, end_data, members, ox, oy, scale, uclip, mask)
					} else {
						for dc in damage_clips {
							sc := Clip{max(uclip.left, dc.left), max(uclip.top, dc.top), min(uclip.right, dc.right), min(uclip.bottom, dc.bottom)}
							if sc.left < sc.right && sc.top < sc.bottom {
								draw_shape_group_cmd(r, active_target, frame, end_cmd, end_data, members, ox, oy, scale, sc, mask)
							}
						}
					}
				}
				cmd_idx = end_idx
			}
			continue
		case Paint_Shape_Group_End:
			continue
		case Paint_Rect, Paint_Border, Paint_Line, Paint_Polyline, Paint_Circle,
		     Paint_Ring, Paint_Triangle, Paint_Diamond, Paint_Path, Paint_Arc, Paint_Shadow,
		     Paint_Text, Paint_Image, Paint_Layer_Draw, Paint_Backdrop_Blur, Paint_Shader:
			if skip_barrier_depth > 0 {continue}
		}

		raw_clip := resolve_clip_rect(cmd.clip, ox, oy, scale, active_target)
		active_union := len(r.barrier_stack) == 0 ? union_clip : target_clip(active_target)
		uclip := Clip{
			max(raw_clip.left, active_union.left),
			max(raw_clip.top, active_union.top),
			min(raw_clip.right, active_union.right),
			min(raw_clip.bottom, active_union.bottom),
		}
		if uclip.left >= uclip.right || uclip.top >= uclip.bottom {continue}
		bbox := command_pixel_bounds(frame, cmd, ox, oy, scale, active_target.width, active_target.height)
		if bbox.right <= uclip.left || bbox.left >= uclip.right || bbox.bottom <= uclip.top || bbox.top >= uclip.bottom {
			continue
		}
		mask := resolve_clip_mask(r, frame, cmd.clip_index, ox, oy, scale, active_target)

		if !multi_clip || len(r.barrier_stack) > 0 {
			dispatch_draw_cmd(r, active_target, frame, cmd, ox, oy, scale, uclip, mask, glyphs, images)
		} else {
			for dc in damage_clips {
				clip := Clip{
					max(raw_clip.left, max(0, dc.left)),
					max(raw_clip.top, max(0, dc.top)),
					min(raw_clip.right, min(active_target.width, dc.right)),
					min(raw_clip.bottom, min(active_target.height, dc.bottom)),
				}
				if clip.left >= clip.right || clip.top >= clip.bottom {continue}
				if bbox.right <= clip.left || bbox.left >= clip.right || bbox.bottom <= clip.top || bbox.top >= clip.bottom {
					continue
				}
				dispatch_draw_cmd(r, active_target, frame, cmd, ox, oy, scale, clip, mask, glyphs, images)
			}
		}
	}

	// Clean up any unmatched barriers safely.
	for len(r.barrier_stack) > 0 {
		top := pop(&r.barrier_stack)
		if _, err := append(&r.barrier_pool, top.pixels); err != nil {
			delete(top.pixels)
		}
	}
}

@(private)
draw_shader_cmd :: proc(
	target: Target,
	frame: ^Paint_Frame,
	cmd: Render_Command,
	d: Paint_Shader,
	ox, oy, scale: f64,
	clip: Clip,
	mask: ^Clip_Mask,
) {
	if frame.shaders.resolve == nil || d.handle == INVALID_SHADER_HANDLE {return}
	desc, ok := frame.shaders.resolve(frame.shaders.data, d.handle)
	if !ok || desc.cpu_fallback == nil {return}
	r := to_raster_rect(cmd.bounds, ox, oy, scale)
	if r.width <= 0 || r.height <= 0 {return}
	x0 := max(clip.left, int(math.floor(r.x)))
	y0 := max(clip.top, int(math.floor(r.y)))
	x1 := min(clip.right, int(math.ceil(r.x + r.width)))
	y1 := min(clip.bottom, int(math.ceil(r.y + r.height)))
	if x0 >= x1 || y0 >= y1 {return}

	w_f := f32(r.width)
	h_f := f32(r.height)
	half_w := w_f * 0.5
	half_h := h_f * 0.5
	cx := f32(r.x) + half_w
	cy := f32(r.y) + half_h
	max_r := min(half_w, half_h)
	r_tl := clamp(cmd.radii.top_left * f32(scale), 0, max_r)
	r_tr := clamp(cmd.radii.top_right * f32(scale), 0, max_r)
	r_br := clamp(cmd.radii.bottom_right * f32(scale), 0, max_r)
	r_bl := clamp(cmd.radii.bottom_left * f32(scale), 0, max_r)
	has_radii := r_tl > 0 || r_tr > 0 || r_br > 0 || r_bl > 0

	for row in y0 ..< y1 {
		whole_row := [1]Span{{row, x0, x1, 255}}
		spans := mask == nil ? whole_row[:] : clip_row(mask, row)
		dst_row := target.pixels[row * target.stride:]
		py := f32(row) + 0.5
		ly := py - f32(r.y)
		for span in spans {
			l := max(x0, span.left)
			ri := min(x1, span.right)
			if l >= ri || span.alpha == 0 {continue}
			for col in l ..< ri {
				px := f32(col) + 0.5
				lx := px - f32(r.x)
				cov := f32(span.alpha) / 255.0
				if has_radii {
					dx := px - cx
					dy := py - cy
					rad := dx < 0 ? (dy < 0 ? r_tl : r_bl) : (dy < 0 ? r_tr : r_br)
					qx := abs(dx) - half_w + rad
					qy := abs(dy) - half_h + rad
					dist := math.hypot(max(qx, f32(0)), max(qy, f32(0))) + min(max(qx, qy), f32(0)) - rad
					rcov := clamp(0.5 - dist, f32(0), f32(1))
					cov *= rcov
					if cov <= 0 {continue}
				}
				rgba := desc.cpu_fallback(lx, ly, w_f, h_f, d.uniforms)
				rgba = apply_overlay_rgba(frame, cmd.overlay_index, rgba)
				a := clamp(rgba.a * cov, f32(0), f32(1))
				if a <= 0 {continue}
				sr := u32(srgb_f32_to_u8(clamp(rgba.r, 0, 1) * a))
				sg := u32(srgb_f32_to_u8(clamp(rgba.g, 0, 1) * a))
				sb := u32(srgb_f32_to_u8(clamp(rgba.b, 0, 1) * a))
				sa := u32(srgb_f32_to_u8(a))
				src_px := (sa << 24) | (sr << 16) | (sg << 8) | sb
				w := 255 - sa
				dst_row[col] = w == 0 ? src_px : src_px + multiply(dst_row[col], w)
			}
		}
	}
}

@(private)
dispatch_draw_cmd :: proc(
	r: ^CPU_Renderer,
	active_target: Target,
	frame: ^Paint_Frame,
	cmd: Render_Command,
	ox, oy, scale: f64,
	clip: Clip,
	mask: ^Clip_Mask,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
) {
	switch d in cmd.data {
	case Paint_Rect:
		draw_rect_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Border:
		draw_border_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Line:
		draw_line_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Polyline:
		draw_polyline_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Circle:
		draw_circle_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Ring:
		draw_ring_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Triangle:
		draw_triangle_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Diamond:
		draw_diamond_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Path:
		draw_path_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Arc:
		draw_arc_cmd(r, active_target, frame, cmd.overlay_index, d, ox, oy, scale, clip, mask)
	case Paint_Shadow:
		draw_shadow_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Text:
		draw_text_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask, glyphs)
	case Paint_Image:
		draw_image_cmd(r, active_target, frame, cmd, d, ox, oy, scale, clip, mask, images)
	case Paint_Layer_Draw:
		if layer, ok := r.layers[d.key]; ok {
			dst := to_raster_rect(cmd.bounds, ox, oy, scale)
			src_target := Target{layer.pixels[:], layer.width, layer.height, layer.width}
			op := u8(clamp(int(math.round(f64(d.opacity) * 255.0)), 0, 255))
			comp: Composition = d.opaque && op == 255 ? .Source : .Source_Over
			has_fx := d.blend_mode != .Normal || color_filter_is_active(d.color_filter) || d.mask_gradient != 0
			if transform_needs_matrix(d.transform) || has_fx {
				blit_layer_transformed(active_target, src_target, frame, cmd, dst, d, ox, oy, scale, op, clip, mask)
			} else {
				dst.x += f64(d.transform.translate.x) * scale
				dst.y += f64(d.transform.translate.y) * scale
				if int(math.round(dst.width)) == layer.width && int(math.round(dst.height)) == layer.height && op == 255 {
					_ = blit_image(active_target, src_target, int(math.round(dst.x)), int(math.round(dst.y)), comp, clip, mask)
				} else {
					_ = blit_image_scaled(active_target, src_target, dst, {0, 0, f64(layer.width), f64(layer.height)}, .Bilinear, comp, clip, op, mask)
				}
			}
		}
	case Paint_Backdrop_Blur:
		draw_backdrop_blur_cmd(r, active_target, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Shader:
		draw_shader_cmd(active_target, frame, cmd, d, ox, oy, scale, clip, mask)
	case Paint_Alpha_Barrier_Begin, Paint_Alpha_Barrier_End, Paint_Shape_Group_Begin, Paint_Shape_Group_End:
	}
}

@(private)
blend_premul_argb :: proc(dst_px, src_px: u32, mode: Blend_Mode) -> u32 {
	if mode == .Normal {
		weight := 255 - (src_px >> 24)
		return weight == 0 ? src_px : src_px + multiply(dst_px, weight)
	}
	sa := f32(src_px >> 24) / 255.0
	sr := f32((src_px >> 16) & 0xFF) / 255.0
	sg := f32((src_px >> 8) & 0xFF) / 255.0
	sb := f32(src_px & 0xFF) / 255.0

	da := f32(dst_px >> 24) / 255.0
	dr := f32((dst_px >> 16) & 0xFF) / 255.0
	dg := f32((dst_px >> 8) & 0xFF) / 255.0
	db := f32(dst_px & 0xFF) / 255.0

	out_r, out_g, out_b, out_a: f32
	switch mode {
	case .Normal:
		inv := 1 - sa
		out_r, out_g, out_b, out_a = sr + dr * inv, sg + dg * inv, sb + db * inv, sa + da * inv
	case .Destination_In:
		out_r, out_g, out_b, out_a = dr * sa, dg * sa, db * sa, da * sa
	case .Destination_Out:
		inv := 1 - sa
		out_r, out_g, out_b, out_a = dr * inv, dg * inv, db * inv, da * inv
	case .Multiply, .Screen, .Overlay, .Darken, .Lighten, .Difference:
		cs_r := sa > 1e-5 ? sr / sa : 0
		cs_g := sa > 1e-5 ? sg / sa : 0
		cs_b := sa > 1e-5 ? sb / sa : 0
		cd_r := da > 1e-5 ? dr / da : 0
		cd_g := da > 1e-5 ? dg / da : 0
		cd_b := da > 1e-5 ? db / da : 0
		br, bg, bb: f32
		#partial switch mode {
		case .Multiply:
			br, bg, bb = cs_r * cd_r, cs_g * cd_g, cs_b * cd_b
		case .Screen:
			br = cs_r + cd_r - cs_r * cd_r
			bg = cs_g + cd_g - cs_g * cd_g
			bb = cs_b + cd_b - cs_b * cd_b
		case .Overlay:
			br = cd_r <= 0.5 ? 2 * cd_r * cs_r : 1 - 2 * (1 - cd_r) * (1 - cs_r)
			bg = cd_g <= 0.5 ? 2 * cd_g * cs_g : 1 - 2 * (1 - cd_g) * (1 - cs_g)
			bb = cd_b <= 0.5 ? 2 * cd_b * cs_b : 1 - 2 * (1 - cd_b) * (1 - cs_b)
		case .Darken:
			br, bg, bb = min(cs_r, cd_r), min(cs_g, cd_g), min(cs_b, cd_b)
		case .Lighten:
			br, bg, bb = max(cs_r, cd_r), max(cs_g, cd_g), max(cs_b, cd_b)
		case .Difference:
			br, bg, bb = abs(cd_r - cs_r), abs(cd_g - cs_g), abs(cd_b - cs_b)
		}
		sada := sa * da
		inv_da := 1 - da
		inv_sa := 1 - sa
		out_r = br * sada + sr * inv_da + dr * inv_sa
		out_g = bg * sada + sg * inv_da + dg * inv_sa
		out_b = bb * sada + sb * inv_da + db * inv_sa
		out_a = sa + da - sada
	}
	ia := u32(clamp(int(math.round(out_a * 255.0)), 0, 255))
	ir := u32(clamp(int(math.round(out_r * 255.0)), 0, 255))
	ig := u32(clamp(int(math.round(out_g * 255.0)), 0, 255))
	ib := u32(clamp(int(math.round(out_b * 255.0)), 0, 255))
	return (ia << 24) | (ir << 16) | (ig << 8) | ib
}

@(private)
apply_color_filter_argb :: proc(px: u32, cm: [3][4]f32) -> u32 {
	a_u := px >> 24
	if a_u == 0 {return 0}
	af := f32(a_u) / 255.0
	r := (f32((px >> 16) & 0xFF) / 255.0) / af
	g := (f32((px >> 8) & 0xFF) / 255.0) / af
	b := (f32(px & 0xFF) / 255.0) / af
	nr := clamp(cm[0][0] * r + cm[0][1] * g + cm[0][2] * b + cm[0][3], 0, 1) * af
	ng := clamp(cm[1][0] * r + cm[1][1] * g + cm[1][2] * b + cm[1][3], 0, 1) * af
	nb := clamp(cm[2][0] * r + cm[2][1] * g + cm[2][2] * b + cm[2][3], 0, 1) * af
	ir := u32(clamp(int(math.round(nr * 255.0)), 0, 255))
	ig := u32(clamp(int(math.round(ng * 255.0)), 0, 255))
	ib := u32(clamp(int(math.round(nb * 255.0)), 0, 255))
	return (a_u << 24) | (ir << 16) | (ig << 8) | ib
}

@(private)
blit_layer_transformed :: proc(
	target, image: Target,
	frame: ^Paint_Frame,
	cmd: Render_Command,
	dst_rect: Rect,
	d: Paint_Layer_Draw,
	ox, oy, scale: f64,
	opacity: u8,
	clip: Clip,
	path_clip: ^Clip_Mask = nil,
) {
	if !valid_target(target) || !valid_target(image) || opacity == 0 {return}
	if dst_rect.width <= 0 || dst_rect.height <= 0 || image.width <= 0 || image.height <= 0 {return}
	xf := d.transform
	h := transform_compute_homography(xf, scale)
	if !h.valid {return}

	cl := clip_target(target, clip)
	if empty_clip(cl) {return}

	has_cf := color_filter_is_active(d.color_filter)
	cm: [3][4]f32
	if has_cf {cm = color_filter_matrix(d.color_filter)}

	mask_grad: Raster_Gradient
	has_mask := false
	if d.mask_gradient != 0 {
		has_mask = resolve_paint_gradient(frame, Paint_Color{gradient = d.mask_gradient}, cmd.overlay_index, ox, oy, scale, &mask_grad)
	}

	orig := transform_resolved_origin(xf)
	psx := dst_rect.x + dst_rect.width * f64(orig.x)
	psy := dst_rect.y + dst_rect.height * f64(orig.y)
	pdx := psx + f64(xf.translate.x) * scale
	pdy := psy + f64(xf.translate.y) * scale

	min_x, min_y, max_x, max_y, proj_ok := transform_project_aabb(
		h,
		dst_rect.x, dst_rect.y, dst_rect.width, dst_rect.height,
		psx, psy, pdx, pdy,
	)
	if !proj_ok {return}

	left := max(int(math.floor(min_x)) - 1, cl.left)
	top := max(int(math.floor(min_y)) - 1, cl.top)
	right := min(int(math.ceil(max_x)) + 1, cl.right)
	bottom := min(int(math.ceil(max_y)) + 1, cl.bottom)
	if left >= right || top >= bottom {return}

	img_w := f64(image.width)
	img_h := f64(image.height)
	max_ix := image.width - 1
	max_iy := image.height - 1
	op_u32 := u32(opacity)

	for row in top ..< bottom {
		whole_row := [1]Span{{row, left, right, 255}}
		spans := path_clip == nil ? whole_row[:] : clip_row(path_clip, row)
		py := f64(row) + 0.5 - pdy
		for span in spans {
			sleft := max(left, span.left)
			sright := min(right, span.right)
			if sleft >= sright {continue}
			span_cov := u32(span.alpha)
			dst_row := target.pixels[row * target.stride:]
			for col in sleft ..< sright {
				px := f64(col) + 0.5 - pdx
				w := h.inv20 * px + h.inv21 * py + 1.0
				if w <= 1e-4 {continue}
				inv_w := 1.0 / w
				num_x := h.inv00 * px + h.inv01 * py
				num_y := h.inv10 * px + h.inv11 * py
				lx := psx + num_x * inv_w
				ly := psy + num_y * inv_w
				u := (lx - dst_rect.x) / dst_rect.width * img_w - 0.5
				v := (ly - dst_rect.y) / dst_rect.height * img_h - 0.5
				if u < -1.0 || u > img_w || v < -1.0 || v > img_h {continue}
				inv_w2 := inv_w * inv_w
				ddx_x := (h.inv00 * w - num_x * h.inv20) * inv_w2
				ddx_y := (h.inv10 * w - num_y * h.inv20) * inv_w2
				ddy_x := (h.inv01 * w - num_x * h.inv21) * inv_w2
				ddy_y := (h.inv11 * w - num_y * h.inv21) * inv_w2
				px_scale := max(0.5 * (math.sqrt(ddx_x * ddx_x + ddx_y * ddx_y) + math.sqrt(ddy_x * ddy_x + ddy_y * ddy_y)), 1e-4)
				edge_d := max(max(-u - 0.5, u - (img_w - 0.5)), max(-v - 0.5, v - (img_h - 0.5))) / px_scale
				edge_cov := clamp(0.5 - edge_d, 0.0, 1.0)
				if edge_cov <= 0 {continue}

				if has_mask {
					mpos := mask_grad.lin_l != 0 ? (mask_grad.lin_dx * lx + mask_grad.lin_dy * ly + mask_grad.lin_off) : 0
					mp := gradient_pixel_float(&mask_grad, mpos)
					edge_cov *= f64(mp >> 24) / 255.0
					if edge_cov <= 0 {continue}
				}

				x1 := int(math.floor(u))
				y1 := int(math.floor(v))
				distx := u32(clamp(int(math.round((u - f64(x1)) * 255.0)), 0, 255))
				disty := u32(clamp(int(math.round((v - f64(y1)) * 255.0)), 0, 255))
				cx1 := clamp(x1, 0, max_ix)
				cx2 := clamp(x1 + 1, 0, max_ix)
				cy1 := clamp(y1, 0, max_iy)
				cy2 := clamp(y1 + 1, 0, max_iy)
				s1 := image.pixels[cy1 * image.stride:]
				s2 := image.pixels[cy2 * image.stride:]
				color := interpolate_4_pixels(s1[cx1], s1[cx2], s2[cx1], s2[cx2], distx, disty)
				if has_cf {
					color = apply_color_filter_argb(color, cm)
				}

				cov := u32(math.round(edge_cov * f64(op_u32) * f64(span_cov) / 255.0))
				if cov == 0 && d.blend_mode != .Destination_In {continue}
				premul := cov == 255 ? color : multiply(color, cov)
				dst_row[col] = blend_premul_argb(dst_row[col], premul, d.blend_mode)
			}
		}
	}
}

@(private)
srgb_u8_to_linear :: proc(v: u8) -> f32 {
	s := f32(v) / 255.0
	return s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4)
}

@(private)
srgb_f32_to_u8 :: proc(v: f32) -> u8 {
	return u8(clamp(int(math.round(f64(clamp(v, 0.0, 1.0)) * 255.0)), 0, 255))
}

// Evaluate Paint_Overlay_Node chain matching shaders/paint_tiles.comp:apply_overlays.
// Node tints are premultiplied sRGB RGBA; returns (keep, add_rgb).
@(private)
resolve_overlay_chain :: proc(frame: ^Paint_Frame, overlay_index: u32) -> (keep: f32, add: [3]f32, active: bool) {
	if overlay_index == 0 || frame == nil || int(overlay_index) > len(frame.overlay_nodes) {
		return 1.0, {}, false
	}
	keep = 1.0
	idx := overlay_index
	steps := 0
	for idx != 0 && int(idx) <= len(frame.overlay_nodes) && keep > 0.0 && steps < 32 {
		node := frame.overlay_nodes[idx - 1]
		tint := node.tint
		if node.gradient != 0 && int(node.gradient) <= len(frame.gradients) {
			pg := frame.gradients[node.gradient - 1]
			if pg.value.count > 0 {
				c := pg.value.stops[0].color
				tint = {c.r * c.a, c.g * c.a, c.b * c.a, c.a}
			}
		}
		add[0] += tint[0] * keep
		add[1] += tint[1] * keep
		add[2] += tint[2] * keep
		keep *= 1.0 - tint[3]
		idx = node.parent
		steps += 1
	}
	return keep, add, true
}

@(private)
apply_overlay_rgba :: proc(frame: ^Paint_Frame, overlay_index: u32, c: RGBA) -> RGBA {
	if c.a <= 0.0 || overlay_index == 0 {return c}
	keep, add, active := resolve_overlay_chain(frame, overlay_index)
	if !active {return c}
	return {c.r * keep + add[0], c.g * keep + add[1], c.b * keep + add[2], c.a}
}

@(private)
rgba_to_argb :: proc(c: RGBA, force_opaque := false) -> u32 {
	r := srgb_f32_to_u8(c.r)
	g := srgb_f32_to_u8(c.g)
	b := srgb_f32_to_u8(c.b)
	a := force_opaque ? u8(255) : srgb_f32_to_u8(c.a)
	return argb(r, g, b, a)
}

@(private)
to_raster_rect :: proc(b: Bounds, ox, oy, scale: f64) -> Rect {
	return {
		(f64(b.x) - ox) * scale,
		(f64(b.y) - oy) * scale,
		f64(b.width) * scale,
		f64(b.height) * scale,
	}
}

@(private)
resolve_clip_rect :: proc(c: Clip_Rect, ox, oy, scale: f64, target: Target) -> Clip {
	left := max(0, int(math.floor((f64(c.left) - ox) * scale)))
	top := max(0, int(math.floor((f64(c.top) - oy) * scale)))
	right := min(target.width, int(math.ceil((f64(c.right) - ox) * scale)))
	bottom := min(target.height, int(math.ceil((f64(c.bottom) - oy) * scale)))
	return {left, top, right, bottom}
}

@(private)
has_radius :: proc(r: Corner_Radius) -> bool {
	return r.top_left > 0 || r.top_right > 0 || r.bottom_right > 0 || r.bottom_left > 0
}

@(private)
resolve_clip_mask :: proc(r: ^CPU_Renderer, frame: ^Paint_Frame, clip_index: u32, ox, oy, scale: f64, target: Target) -> ^Clip_Mask {
	if clip_index == 0 || int(clip_index) > len(frame.clip_nodes) {return nil}
	if r.clip_mask_id == clip_index {
		return r.clip_mask_used ? &r.clip_mask : nil
	}

	// Collect ancestor chain that has non-zero corner radii.
	chain: [16]u32
	count := 0
	idx := clip_index
	for idx != 0 && int(idx) <= len(frame.clip_nodes) && count < len(chain) {
		node := frame.clip_nodes[idx - 1]
		if has_radius(node.radii) {
			chain[count] = idx
			count += 1
		}
		idx = node.parent
	}
	r.clip_mask_id = clip_index
	if count == 0 {
		r.clip_mask_used = false
		return nil
	}

	bounds := target_clip(target)
	first := true
	for i := count - 1; i >= 0; i -= 1 {
		node := frame.clip_nodes[chain[i] - 1]
		rect := to_raster_rect(node.bounds, ox, oy, scale)
		path := build_per_corner_rounded_rect(r, rect, node.radii, scale)
		prev: ^Clip_Mask = first ? nil : &r.clip_mask
		if !build_clip_mask(&r.clip_mask, &r.scratch, path, .Odd_Even, bounds, true, prev) {
			r.clip_mask_used = false
			return nil
		}
		first = false
	}
	r.clip_mask_used = true
	return &r.clip_mask
}

@(private)
build_per_corner_rounded_rect :: proc(r: ^CPU_Renderer, rect: Rect, radii: Corner_Radius, scale: f64) -> []Path_Element {
	clear(&r.path_scratch)
	x, y, w, h := rect.x, rect.y, rect.width, rect.height
	if w <= 0 || h <= 0 {return nil}

	tl := min(max(0.0, f64(radii.top_left) * scale), min(w, h) * 0.5)
	tr := min(max(0.0, f64(radii.top_right) * scale), min(w, h) * 0.5)
	br := min(max(0.0, f64(radii.bottom_right) * scale), min(w, h) * 0.5)
	bl := min(max(0.0, f64(radii.bottom_left) * scale), min(w, h) * 0.5)

	K :: 0.5522847498
	append(&r.path_scratch, Move_To{{x + tl, y}})
	append(&r.path_scratch, Line_To{{x + w - tr, y}})
	if tr > 0 {
		append(&r.path_scratch, Cubic_To{{x + w - tr + tr * K, y}, {x + w, y + tr - tr * K}, {x + w, y + tr}})
	}
	append(&r.path_scratch, Line_To{{x + w, y + h - br}})
	if br > 0 {
		append(&r.path_scratch, Cubic_To{{x + w, y + h - br + br * K}, {x + w - br + br * K, y + h}, {x + w - br, y + h}})
	}
	append(&r.path_scratch, Line_To{{x + bl, y + h}})
	if bl > 0 {
		append(&r.path_scratch, Cubic_To{{x + bl - bl * K, y + h}, {x, y + h - bl + bl * K}, {x, y + h - bl}})
	}
	append(&r.path_scratch, Line_To{{x, y + tl}})
	if tl > 0 {
		append(&r.path_scratch, Cubic_To{{x, y + tl - tl * K}, {x + tl - tl * K, y}, {x + tl, y}})
	}
	append(&r.path_scratch, Close_Path{})
	return r.path_scratch[:]
}

@(private)
resolve_paint_gradient :: proc(frame: ^Paint_Frame, color: Paint_Color, overlay_index: u32, ox, oy, scale: f64, out: ^Raster_Gradient, r: ^CPU_Renderer = nil) -> bool {
	if color.gradient == 0 || int(color.gradient) > len(frame.gradients) {return false}
	pg := frame.gradients[color.gradient - 1]
	if (pg.value.kind != .Linear && pg.value.kind != .Radial && pg.value.kind != .Sweep) || pg.value.count == 0 {return false}

	rect := to_raster_rect(pg.bounds, ox, oy, scale)
	cx := rect.x + rect.width * 0.5
	cy := rect.y + rect.height * 0.5

	stops: [GRADIENT_STOP_MAX]Gradient_Stop
	n := min(int(pg.value.count), GRADIENT_STOP_MAX)
	gkey := CPU_Gradient_Key{count = u8(n)}
	for i in 0..<n {
		s := pg.value.stops[i]
		sc := apply_overlay_rgba(frame, overlay_index, s.color)
		sr := srgb_f32_to_u8(sc.r)
		sg := srgb_f32_to_u8(sc.g)
		sb := srgb_f32_to_u8(sc.b)
		sa := srgb_f32_to_u8(sc.a)
		stops[i] = {
			position = f64(s.offset),
			r = sr, g = sg, b = sb, a = sa,
		}
		gkey.stops_rgba[i] = (u32(sa) << 24) | (u32(sr) << 16) | (u32(sg) << 8) | u32(sb)
		gkey.stops_pos[i] = u16(clamp(math.round(f64(s.offset) * 65535.0), 0.0, 65535.0))
	}

	out.spread = .Pad
	out.composition = .Source_Over
	if pg.value.kind == .Sweep {
		out.kind = .Sweep
		out.center = {cx, cy}
		out.sweep_angle = f64(pg.value.angle_degrees) * math.PI / 180.0
	} else if pg.value.kind == .Radial {
		radius := max(max(rect.width, rect.height) * 0.5, 1.0)
		out.kind = .Radial
		out.center = {cx, cy}
		out.focal = {cx, cy}
		out.center_radius = radius
		out.focal_radius = 0
		out.rad_dx = 0
		out.rad_dy = 0
		out.rad_dr = radius
		out.rad_a = radius * radius
		out.rad_extended = false
	} else {
		rad := f64(pg.value.angle_degrees) * math.PI / 180.0
		dx := math.sin(rad)
		dy := -math.cos(rad)
		half_len := (abs(dx) * rect.width + abs(dy) * rect.height) * 0.5
		origin := Point{cx - dx * half_len, cy - dy * half_len}
		end := Point{cx + dx * half_len, cy + dy * half_len}
		out.kind = .Linear
		gx := end.x - origin.x
		gy := end.y - origin.y
		l := gx * gx + gy * gy
		out.lin_l = l
		if l != 0 {
			inv := 1.0 / l
			out.lin_dx = gx * inv
			out.lin_dy = gy * inv
			out.lin_off = -(origin.x * gx + origin.y * gy) * inv
		} else {
			out.lin_dx = 0
			out.lin_dy = 0
			out.lin_off = 0
		}
	}

	// Qt QSpanData::gradient.colorTable parity: reuse cached 1024-entry LUT on repeated gradients.
	if r != nil {
		r.gradient_clock += 1
		victim := 0
		oldest := max(u64)
		for i in 0 ..< CPU_GRADIENT_CACHE_CAP {
			e := &r.gradient_cache[i]
			if e.valid && e.key == gkey {
				e.last_use = r.gradient_clock
				out.table = e.table
				return true
			}
			if !e.valid {
				victim = i
				oldest = 0
			} else if e.last_use < oldest {
				oldest = e.last_use
				victim = i
			}
		}
		if !build_gradient_table(&out.table, stops[:n]) {return false}
		e := &r.gradient_cache[victim]
		e.key = gkey
		e.table = out.table
		e.last_use = r.gradient_clock
		e.valid = true
		return true
	}
	return build_gradient_table(&out.table, stops[:n])
}

@(private)
draw_path_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Path, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	start := int(d.start)
	end := min(len(frame.path_verbs), start + int(d.count))
	if start >= end {return}
	elems, _ := path_verbs_to_elements(frame.path_verbs[start:end], ox, oy, scale, context.temp_allocator)
	if len(elems) == 0 {return}

	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, cmd.overlay_index, ox, oy, scale, &grad, r)
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, cmd.overlay_index, d.color.solid)), .Source_Over}

	if d.is_stroke {
		dash_buf: [2]f64
		st := path_stroke_to_cpu(d.stroke, scale, &dash_buf)
		_ = stroke_path(target, &r.scratch, elems, st, brush, clip, true, mask)
	} else if is_grad {
		_ = fill_path_gradient(target, &r.scratch, elems, &grad, path_fill_rule_to_cpu(d.fill_rule), clip, true, mask)
	} else {
		_ = fill_path(target, &r.scratch, elems, brush, path_fill_rule_to_cpu(d.fill_rule), clip, true, mask)
	}
}

@(private)
draw_rect_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Rect, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	rect := to_raster_rect(cmd.bounds, ox, oy, scale)
	inset := f64(d.inset) * scale
	if inset != 0 {
		rect.x += inset
		rect.y += inset
		rect.width -= inset * 2
		rect.height -= inset * 2
	}
	if rect.width <= 0 || rect.height <= 0 {return}

	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.fill, cmd.overlay_index, ox, oy, scale, &grad, r)
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, cmd.overlay_index, d.fill.solid)), .Source_Over}

	if has_radius(cmd.radii) {
		path := build_per_corner_rounded_rect(r, rect, cmd.radii, scale)
		if is_grad {
			_ = fill_path_gradient(target, &r.scratch, path, &grad, .Odd_Even, clip, true, mask)
		} else {
			_ = fill_path(target, &r.scratch, path, brush, .Odd_Even, clip, true, mask)
		}
	} else {
		aa := (rect.x != math.floor(rect.x)) || (rect.y != math.floor(rect.y)) ||
		      (rect.width != math.floor(rect.width)) || (rect.height != math.floor(rect.height))
		if is_grad {
			_ = fill_rect_gradient(target, rect, &grad, clip, aa, mask)
		} else {
			_ = fill_rect(target, rect, brush, clip, aa, mask)
		}
	}
}

@(private)
draw_border_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Border, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	rect := to_raster_rect(cmd.bounds, ox, oy, scale)
	inset := f64(d.inset) * scale
	rect.x += inset
	rect.y += inset
	rect.width -= inset * 2
	rect.height -= inset * 2
	if rect.width <= 0 || rect.height <= 0 {return}

	bl := f64(d.width.left) * scale
	bt := f64(d.width.top) * scale
	br := f64(d.width.right) * scale
	bb := f64(d.width.bottom) * scale
	if bl <= 0 && bt <= 0 && br <= 0 && bb <= 0 {return}

	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, cmd.overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, cmd.overlay_index, ox, oy, scale, &grad, r)

	// Uniform rounded or sharp border: stroke along the center of the border band.
	if !has_radius(cmd.radii) {
		if is_grad {
			if bt > 0 {_ = fill_rect_gradient(target, {rect.x, rect.y, rect.width, bt}, &grad, clip, false, mask)}
			if bb > 0 {_ = fill_rect_gradient(target, {rect.x, rect.y + rect.height - bb, rect.width, bb}, &grad, clip, false, mask)}
			mid_h := rect.height - bt - bb
			if mid_h > 0 {
				if bl > 0 {_ = fill_rect_gradient(target, {rect.x, rect.y + bt, bl, mid_h}, &grad, clip, false, mask)}
				if br > 0 {_ = fill_rect_gradient(target, {rect.x + rect.width - br, rect.y + bt, br, mid_h}, &grad, clip, false, mask)}
			}
		} else {
			if bt > 0 {_ = fill_rect(target, {rect.x, rect.y, rect.width, bt}, brush, clip, false, mask)}
			if bb > 0 {_ = fill_rect(target, {rect.x, rect.y + rect.height - bb, rect.width, bb}, brush, clip, false, mask)}
			mid_h := rect.height - bt - bb
			if mid_h > 0 {
				if bl > 0 {_ = fill_rect(target, {rect.x, rect.y + bt, bl, mid_h}, brush, clip, false, mask)}
				if br > 0 {_ = fill_rect(target, {rect.x + rect.width - br, rect.y + bt, br, mid_h}, brush, clip, false, mask)}
			}
		}
		return
	}

	// Rounded border: outer rounded rect minus inner rounded rect with Odd_Even fill.
	outer := build_per_corner_rounded_rect(r, rect, cmd.radii, scale)
	combined: [32]Path_Element
	n := min(len(outer), len(combined))
	copy(combined[:n], outer[:n])

	inner_rect := Rect{rect.x + bl, rect.y + bt, rect.width - bl - br, rect.height - bt - bb}
	if inner_rect.width > 0 && inner_rect.height > 0 {
		inner_radii := Corner_Radius{
			top_left     = max(0, cmd.radii.top_left - max(d.width.left, d.width.top)),
			top_right    = max(0, cmd.radii.top_right - max(d.width.right, d.width.top)),
			bottom_right = max(0, cmd.radii.bottom_right - max(d.width.right, d.width.bottom)),
			bottom_left  = max(0, cmd.radii.bottom_left - max(d.width.left, d.width.bottom)),
		}
		inner := build_per_corner_rounded_rect(r, inner_rect, inner_radii, scale)
		m := min(len(inner), len(combined) - n)
		copy(combined[n:n + m], inner[:m])
		n += m
	}
	if is_grad {
		_ = fill_path_gradient(target, &r.scratch, combined[:n], &grad, .Odd_Even, clip, true, mask)
	} else {
		_ = fill_path(target, &r.scratch, combined[:n], brush, .Odd_Even, clip, true, mask)
	}
}

@(private)
draw_line_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Line, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	p1 := Point{(f64(d.a.x) - ox) * scale, (f64(d.a.y) - oy) * scale}
	p2 := Point{(f64(d.b.x) - ox) * scale, (f64(d.b.y) - oy) * scale}
	w := f64(d.thickness) * scale
	if w <= 0 {return}
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	if !is_grad && w <= 1.0 && !d.round_cap {
		_ = stroke_cosmetic_line(target, p1, p2, {width = w, cap = .Flat}, brush, clip, true, mask)
		return
	}
	path := [?]Path_Element{Move_To{p1}, Line_To{p2}}
	style := Stroke{width = w, cap = d.round_cap ? .Round : .Flat, join = .Miter, miter_limit = 2.0}
	_ = stroke_path(target, &r.scratch, path[:], style, brush, clip, true, mask, is_grad ? &grad : nil)
}

@(private)
draw_polyline_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Polyline, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	start := int(d.start)
	end := min(len(frame.polyline_points), start + int(d.count))
	if end - start < 2 {return}
	w := f64(d.thickness) * scale
	if w <= 0 {return}

	clear(&r.path_scratch)
	for i in start..<end {
		pt := frame.polyline_points[i]
		p := Point{(f64(pt.x) - ox) * scale, (f64(pt.y) - oy) * scale}
		if i == start {
			append(&r.path_scratch, Move_To{p})
		} else {
			append(&r.path_scratch, Line_To{p})
		}
	}
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	style := Stroke{width = w, cap = .Round, join = .Round, miter_limit = 2.0}
	_ = stroke_path(target, &r.scratch, r.path_scratch[:], style, brush, clip, true, mask, is_grad ? &grad : nil)
}

@(private)
draw_circle_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Circle, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	cx := (f64(d.center.x) - ox) * scale
	cy := (f64(d.center.y) - oy) * scale
	rad := f64(d.radius) * scale
	if rad <= 0 {return}
	buf: [6]Path_Element
	path := ellipse_path({cx - rad, cy - rad, rad * 2, rad * 2}, &buf)
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	if d.stroke_width > 0 {
		style := Stroke{width = f64(d.stroke_width) * scale, cap = .Flat, join = .Miter, miter_limit = 2.0}
		_ = stroke_path(target, &r.scratch, path, style, brush, clip, true, mask, is_grad ? &grad : nil)
	} else if is_grad {
		_ = fill_path_gradient(target, &r.scratch, path, &grad, .Odd_Even, clip, true, mask)
	} else {
		_ = fill_path(target, &r.scratch, path, brush, .Odd_Even, clip, true, mask)
	}
}

@(private)
draw_ring_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Ring, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	cx := (f64(d.center.x) - ox) * scale
	cy := (f64(d.center.y) - oy) * scale
	rad := f64(d.radius) * scale
	w := f64(d.thickness) * scale
	if rad <= 0 || w <= 0 {return}
	buf: [6]Path_Element
	path := ellipse_path({cx - rad, cy - rad, rad * 2, rad * 2}, &buf)
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	style := Stroke{width = w, cap = .Flat, join = .Miter, miter_limit = 2.0}
	_ = stroke_path(target, &r.scratch, path, style, brush, clip, true, mask, is_grad ? &grad : nil)
}

@(private)
draw_triangle_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Triangle, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	p0 := Point{(f64(d.p0.x) - ox) * scale, (f64(d.p0.y) - oy) * scale}
	p1 := Point{(f64(d.p1.x) - ox) * scale, (f64(d.p1.y) - oy) * scale}
	p2 := Point{(f64(d.p2.x) - ox) * scale, (f64(d.p2.y) - oy) * scale}
	path := [?]Path_Element{Move_To{p0}, Line_To{p1}, Line_To{p2}, Close_Path{}}
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	if d.stroke_width > 0 {
		style := Stroke{width = f64(d.stroke_width) * scale, cap = .Round, join = .Round, miter_limit = 2.0}
		_ = stroke_path(target, &r.scratch, path[:], style, brush, clip, true, mask, is_grad ? &grad : nil)
	} else if is_grad {
		_ = fill_path_gradient(target, &r.scratch, path[:], &grad, .Odd_Even, clip, true, mask)
	} else {
		_ = fill_path(target, &r.scratch, path[:], brush, .Odd_Even, clip, true, mask)
	}
}

@(private)
draw_diamond_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Diamond, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	cx := (f64(d.center.x) - ox) * scale
	cy := (f64(d.center.y) - oy) * scale
	hx := f64(d.half_size.x) * scale
	hy := f64(d.half_size.y) * scale
	if hx <= 0 || hy <= 0 {return}
	path := [?]Path_Element{
		Move_To{{cx, cy - hy}},
		Line_To{{cx + hx, cy}},
		Line_To{{cx, cy + hy}},
		Line_To{{cx - hx, cy}},
		Close_Path{},
	}
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	if d.stroke_width > 0 {
		style := Stroke{width = f64(d.stroke_width) * scale, cap = .Round, join = .Round, miter_limit = 2.0}
		_ = stroke_path(target, &r.scratch, path[:], style, brush, clip, true, mask, is_grad ? &grad : nil)
	} else if is_grad {
		_ = fill_path_gradient(target, &r.scratch, path[:], &grad, .Odd_Even, clip, true, mask)
	} else {
		_ = fill_path(target, &r.scratch, path[:], brush, .Odd_Even, clip, true, mask)
	}
}

@(private)
draw_arc_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame, overlay_index: u32,
	d: Paint_Arc, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
) {
	cx := (f64(d.center.x) - ox) * scale
	cy := (f64(d.center.y) - oy) * scale
	rad := f64(d.radius) * scale
	w := f64(d.thickness) * scale
	sweep := f64(d.sweep_angle)
	if rad <= 0 || w <= 0 || abs(sweep) < 1e-6 {return}

	clear(&r.path_scratch)
	segs := max(1, int(math.ceil(abs(sweep) / (math.PI * 0.5))))
	step := sweep / f64(segs)
	a0 := f64(d.start_angle)
	append(&r.path_scratch, Move_To{{cx + rad * math.cos(a0), cy + rad * math.sin(a0)}})
	for i in 0..<segs {
		t0 := a0 + f64(i) * step
		t1 := t0 + step
		k := (4.0 / 3.0) * math.tan(step * 0.25)
		c0, s0 := math.cos(t0), math.sin(t0)
		c1, s1 := math.cos(t1), math.sin(t1)
		p1 := Point{cx + rad * (c0 - k * s0), cy + rad * (s0 + k * c0)}
		p2 := Point{cx + rad * (c1 + k * s1), cy + rad * (s1 - k * c1)}
		p3 := Point{cx + rad * c1, cy + rad * s1}
		append(&r.path_scratch, Cubic_To{p1, p2, p3})
	}
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, overlay_index, d.color.solid)), .Source_Over}
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, overlay_index, ox, oy, scale, &grad, r)
	style := Stroke{width = w, cap = .Round, join = .Round, miter_limit = 2.0}
	_ = stroke_path(target, &r.scratch, r.path_scratch[:], style, brush, clip, true, mask, is_grad ? &grad : nil)
}

@(private = "file")
CPU_Prepared_Blurred_Rect :: struct {
	half_size: [2]f32,
	s_inv:     f32,
	min_edge:  f32,
	r1:        [4]f32,
	exponent:  [4]f32,
	scale:     [4]f32,
}

@(private = "file")
cpu_erf7 :: proc "contextless" (value: f32) -> f32 {
	x := clamp(value, f32(-10.0), f32(10.0)) * f32(2.0 / 1.772453850905516) // 2 / sqrt(PI)
	xx := x * x
	y := x + (0.24295 + (0.03395 + 0.0104 * xx) * xx) * (x * xx)
	return y / math.sqrt(1.0 + y * y)
}

@(private = "file")
cpu_pick_radius :: proc "contextless" (p: [2]f32, r: [4]f32) -> f32 {
	// r = {top_left, top_right, bottom_right, bottom_left}
	if p.y < 0 {
		return p.x < 0 ? r[0] : r[1]
	}
	return p.x < 0 ? r[3] : r[2]
}

@(private = "file")
cpu_rounded_box_distance :: proc "contextless" (p: [2]f32, radius: f32, half_size: [2]f32) -> f32 {
	q := [2]f32{abs(p.x) - (half_size.x - radius), abs(p.y) - (half_size.y - radius)}
	ox := max(q.x, f32(0.0))
	oy := max(q.y, f32(0.0))
	return math.sqrt(ox * ox + oy * oy) + min(max(q.x, q.y), f32(0.0)) - radius
}

// Exact 1:1 port of paint_tiles.comp prepare_blurred_rounded_rect().
@(private = "file")
cpu_prepare_blurred_rect :: proc "contextless" (size: [2]f32, radii: [4]f32, sigma: f32) -> CPU_Prepared_Blurred_Rect {
	s := max(sigma * f32(1.4142135623730951), f32(1e-6))
	s_inv := 1.0 / s
	min_edge := min(size.x, size.y)
	r_max := 0.5 * min_edge

	r, r0, r1, exp_v, sc_v: [4]f32
	for i in 0 ..< 4 {
		r[i] = clamp(radii[i], f32(0.0), r_max)
		r0[i] = min(math.sqrt(r[i] * r[i] + 1.15 * 1.15 * s * s), r_max)
		r1[i] = min(math.sqrt(r[i] * r[i] + 4.0 * s * s), r_max)
	}

	hx := 0.5 * s_inv * size.x
	hy := 0.5 * s_inv * size.y
	delta := 1.25 * s * (math.exp(-hx * hx) - math.exp(-hy * hy))
	adj_x := size.x + min(delta, f32(0.0))
	adj_y := size.y - max(delta, f32(0.0))
	max_adj := max(adj_x, adj_y)

	for i in 0 ..< 4 {
		peak := s_inv * 0.5 * (max_adj - 0.5 * r[i])
		exp_v[i] = 2.0 * r1[i] / max(r0[i], f32(1e-6))
		sc_v[i] = 0.5 * cpu_erf7(peak)
	}

	return CPU_Prepared_Blurred_Rect{
		half_size = {0.5 * adj_x, 0.5 * adj_y},
		s_inv     = s_inv,
		min_edge  = min_edge,
		r1        = r1,
		exponent  = exp_v,
		scale     = sc_v,
	}
}

// Exact 1:1 port of paint_tiles.comp blurred_rounded_rect() + shadow_coverage().
@(private = "file")
cpu_shadow_coverage :: proc "contextless" (
	p: [2]f32,
	shape_size: [2]f32,
	radii: [4]f32,
	sigma: f32,
	prep: CPU_Prepared_Blurred_Rect,
) -> f32 {
	if sigma > 0.0 {
		if min(shape_size.x, shape_size.y) <= 0.0 {return 0.0}
		r1 := cpu_pick_radius(p, prep.r1)
		exponent := cpu_pick_radius(p, prep.exponent)
		sc := cpu_pick_radius(p, prep.scale)

		p0x := abs(p.x) - (prep.half_size.x - r1)
		p0y := abs(p.y) - (prep.half_size.y - r1)
		p1x := max(p0x, f32(0.0))
		p1y := max(p0y, f32(0.0))
		d_pos: f32
		if p1x > 0.0 && p1y > 0.0 {
			d_pos = math.pow(math.pow(p1x, exponent) + math.pow(p1y, exponent), 1.0 / exponent)
		} else {
			d_pos = p1x + p1y
		}
		d_neg := min(max(p0x, p0y), f32(0.0))
		d := d_pos + d_neg - r1
		return clamp(sc * (cpu_erf7(prep.s_inv * (prep.min_edge + d)) - cpu_erf7(prep.s_inv * d)), f32(0.0), f32(1.0))
	}
	half_size := shape_size * 0.5
	radius := min(cpu_pick_radius(p, radii), min(half_size.x, half_size.y))
	return clamp(0.5 - cpu_rounded_box_distance(p, radius, half_size), f32(0.0), f32(1.0))
}

@(private)
draw_shadow_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Shadow, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	col := apply_overlay_rgba(frame, cmd.overlay_index, d.color.solid)
	if col.a <= 0 {return}

	base := to_raster_rect(cmd.bounds, ox, oy, scale)
	sf := f32(scale)
	spread := f32(d.spread) * sf
	sigma := max(f32(d.blur) * sf * 0.5, f32(0.0))

	outer_cx := f32(base.x + base.width * 0.5)
	outer_cy := f32(base.y + base.height * 0.5)
	outer_size := [2]f32{f32(base.width), f32(base.height)}
	outer_radii := [4]f32{
		cmd.radii.top_left * sf,
		cmd.radii.top_right * sf,
		cmd.radii.bottom_right * sf,
		cmd.radii.bottom_left * sf,
	}

	cx := outer_cx + f32(d.offset.x) * sf
	cy := outer_cy + f32(d.offset.y) * sf
	sign: f32 = d.inset ? -1.0 : 1.0
	shape_size := [2]f32{
		max(f32(0.0), outer_size.x + sign * spread * 2.0),
		max(f32(0.0), outer_size.y + sign * spread * 2.0),
	}
	shape_radii := [4]f32{
		max(f32(0.0), outer_radii[0] + sign * spread),
		max(f32(0.0), outer_radii[1] + sign * spread),
		max(f32(0.0), outer_radii[2] + sign * spread),
		max(f32(0.0), outer_radii[3] + sign * spread),
	}

	// Tight clipped pixel bounds matching vk_collect.odin blur_pad = 3 * sigma + 1.
	x0, y0, x1, y1: int
	if d.inset {
		x0 = max(clip.left, int(math.floor(base.x)))
		y0 = max(clip.top, int(math.floor(base.y)))
		x1 = min(clip.right, int(math.ceil(base.x + base.width)))
		y1 = min(clip.bottom, int(math.ceil(base.y + base.height)))
	} else {
		pad := math.ceil(3.0 * sigma + 1.0)
		x0 = max(clip.left, int(math.floor(cx - shape_size.x * 0.5 - pad)))
		y0 = max(clip.top, int(math.floor(cy - shape_size.y * 0.5 - pad)))
		x1 = min(clip.right, int(math.ceil(cx + shape_size.x * 0.5 + pad)))
		y1 = min(clip.bottom, int(math.ceil(cy + shape_size.y * 0.5 + pad)))
	}
	x0 = max(x0, 0)
	y0 = max(y0, 0)
	x1 = min(x1, target.width)
	y1 = min(y1, target.height)
	w := x1 - x0
	h := y1 - y0
	if w <= 0 || h <= 0 {return}

	brush := Brush{rgba_to_argb(col), .Source_Over}

	// Qt QPixmapDropShadowFilter / QPixmapCache parity:
	// Cache outer shadows as a minimal 9-slice patch (large rects) or exact A8 mask (small rects)
	// so repeated/large shadows avoid per-pixel erf() evaluation completely.
	if !d.inset && sigma >= 0.5 && shape_size.x >= 1.0 && shape_size.y >= 1.0 {
		left_f := cx - shape_size.x * 0.5
		top_f := cy - shape_size.y * 0.5
		bx := int(math.round(left_f))
		by := int(math.round(top_f))
		bw := max(1, int(math.round(shape_size.x)))
		bh := max(1, int(math.round(shape_size.y)))
		pad := int(math.ceil(3.0 * sigma + 1.0))
		max_r := max(max(shape_radii[0], shape_radii[1]), max(shape_radii[2], shape_radii[3]))
		slice_px := int(math.ceil(max_r)) + 2 * pad
		radii_q := [4]u16{
			u16(clamp(math.round(shape_radii[0] * 4.0), 0, 65535)),
			u16(clamp(math.round(shape_radii[1] * 4.0), 0, 65535)),
			u16(clamp(math.round(shape_radii[2] * 4.0), 0, 65535)),
			u16(clamp(math.round(shape_radii[3] * 4.0), 0, 65535)),
		}
		sigma_q := u16(clamp(math.round(sigma * 16.0), 1, 65535))
		min_9slice_dim := 2 * (int(math.ceil(max_r)) + pad)
		if bw >= min_9slice_dim && bh >= min_9slice_dim && (2 * slice_px + 1) <= 256 {
			key := CPU_Shadow_Key{radii_q = radii_q, sigma_q = sigma_q, is_9slice = true}
			if entry := cpu_shadow_cache_get_or_build(r, key, shape_radii, sigma, pad, slice_px, 0, 0); entry != nil {
				cpu_blit_shadow_9slice(target, entry, bx - pad, by - pad, bw + 2 * pad, bh + 2 * pad, brush, clip, mask)
				return
			}
		} else if bw + 2 * pad <= 256 && bh + 2 * pad <= 256 && bw <= 65535 && bh <= 65535 {
			key := CPU_Shadow_Key{radii_q = radii_q, sigma_q = sigma_q, box_w = u16(bw), box_h = u16(bh), is_9slice = false}
			if entry := cpu_shadow_cache_get_or_build(r, key, shape_radii, sigma, pad, 0, bw, bh); entry != nil {
				a8 := A8_Mask{pixels = entry.pixels[:entry.width * entry.height], width = entry.width, height = entry.height, stride = entry.width}
				_ = blit_mask(target, a8, bx - pad, by - pad, brush, clip, mask)
				return
			}
		}
	}

	if resize(&r.glyph_scratch, w * h) != nil {return}
	prep: CPU_Prepared_Blurred_Rect
	if sigma > 0.0 && min(shape_size.x, shape_size.y) > 0.0 {
		prep = cpu_prepare_blurred_rect(shape_size, shape_radii, sigma)
	}

	outer_half := outer_size * 0.5
	for py in 0 ..< h {
		fy := f32(y0 + py) + 0.5
		row_off := py * w
		for px in 0 ..< w {
			fx := f32(x0 + px) + 0.5
			cov := cpu_shadow_coverage({fx - cx, fy - cy}, shape_size, shape_radii, sigma, prep)
			if d.inset {
				op := [2]f32{fx - outer_cx, fy - outer_cy}
				orad := min(cpu_pick_radius(op, outer_radii), min(outer_half.x, outer_half.y))
				inside := clamp(0.5 - cpu_rounded_box_distance(op, orad, outer_half), f32(0.0), f32(1.0))
				cov = (1.0 - cov) * inside
			}
			r.glyph_scratch[row_off + px] = u8(clamp(math.round(cov * 255.0), f32(0.0), f32(255.0)))
		}
	}

	a8 := A8_Mask{pixels = r.glyph_scratch[:w * h], width = w, height = h, stride = w}
	_ = blit_mask(target, a8, x0, y0, brush, clip, mask)
}

@(private = "file")
cpu_shadow_cache_get_or_build :: proc(
	r: ^CPU_Renderer,
	key: CPU_Shadow_Key,
	radii: [4]f32,
	sigma: f32,
	pad, slice_px, box_w, box_h: int,
) -> ^CPU_Shadow_Entry {
	r.shadow_clock += 1
	victim := 0
	oldest := max(u64)
	for i in 0 ..< CPU_SHADOW_CACHE_CAP {
		e := &r.shadow_cache[i]
		if e.valid && e.key == key {
			e.last_use = r.shadow_clock
			return e
		}
		if !e.valid {
			victim = i
			oldest = 0
		} else if e.last_use < oldest {
			oldest = e.last_use
			victim = i
		}
	}

	e := &r.shadow_cache[victim]
	if e.pixels.allocator.procedure == nil {
		e.pixels.allocator = r.allocator
	}
	pw, ph: int
	synth_w, synth_h: f32
	if key.is_9slice {
		pw = 2 * slice_px + 1
		ph = 2 * slice_px + 1
		synth_w = f32(pw - 2 * pad)
		synth_h = f32(ph - 2 * pad)
	} else {
		pw = box_w + 2 * pad
		ph = box_h + 2 * pad
		synth_w = f32(box_w)
		synth_h = f32(box_h)
	}
	if pw <= 0 || ph <= 0 || resize(&e.pixels, pw * ph) != nil {return nil}

	shape_size := [2]f32{synth_w, synth_h}
	prep := cpu_prepare_blurred_rect(shape_size, radii, sigma)
	cx := f32(pw) * 0.5
	cy := f32(ph) * 0.5
	for py in 0 ..< ph {
		fy := f32(py) + 0.5 - cy
		row_off := py * pw
		for px in 0 ..< pw {
			fx := f32(px) + 0.5 - cx
			cov := cpu_shadow_coverage({fx, fy}, shape_size, radii, sigma, prep)
			e.pixels[row_off + px] = u8(clamp(math.round(cov * 255.0), f32(0.0), f32(255.0)))
		}
	}
	e.key = key
	e.width = pw
	e.height = ph
	e.slice = slice_px
	e.last_use = r.shadow_clock
	e.valid = true
	return e
}

@(private = "file")
cpu_shadow_blend_span :: proc(target: Target, y, x0, x1: int, color: u32, clip: Clip, path_clip: ^Clip_Mask) {
	if y < clip.top || y >= clip.bottom || y < 0 || y >= target.height {return}
	l := max(max(x0, clip.left), 0)
	ri := min(min(x1, clip.right), target.width)
	if l >= ri {return}
	dst_row := target.pixels[y * target.stride:]
	if path_clip == nil {
		weight := 255 - (color >> 24)
		if weight == 0 {
			slice.fill(dst_row[l:ri], color)
		} else {
			simd_blend_solid(dst_row[l:ri], color, weight)
		}
		return
	}
	for span in clip_row(path_clip, y) {
		sl := max(l, span.left)
		sr := min(ri, span.right)
		if sl >= sr {continue}
		c := span.alpha == 255 ? color : multiply(color, span.alpha)
		weight := 255 - (c >> 24)
		for col in sl ..< sr {dst_row[col] = weight == 0 ? c : c + multiply(dst_row[col], weight)}
	}
}

@(private = "file")
cpu_blit_shadow_9slice :: proc(
	target: Target,
	e: ^CPU_Shadow_Entry,
	sx0, sy0, sw, sh: int,
	brush: Brush,
	clip: Clip,
	path_clip: ^Clip_Mask,
) {
	s := e.slice
	pw := e.width
	sx1 := sx0 + sw
	sy1 := sy0 + sh
	mid_l := sx0 + s
	mid_r := sx1 - s
	mid_t := sy0 + s
	mid_b := sy1 - s

	// 1. Four corners via blit_mask (exact corner slices).
	tl := A8_Mask{pixels = e.pixels[0:], width = s, height = s, stride = pw}
	tr := A8_Mask{pixels = e.pixels[s + 1:], width = s, height = s, stride = pw}
	bl := A8_Mask{pixels = e.pixels[(s + 1) * pw:], width = s, height = s, stride = pw}
	br := A8_Mask{pixels = e.pixels[(s + 1) * pw + (s + 1):], width = s, height = s, stride = pw}
	_ = blit_mask(target, tl, sx0, sy0, brush, clip, path_clip)
	_ = blit_mask(target, tr, mid_r, sy0, brush, clip, path_clip)
	_ = blit_mask(target, bl, sx0, mid_b, brush, clip, path_clip)
	_ = blit_mask(target, br, mid_r, mid_b, brush, clip, path_clip)

	// 2. Top and bottom stretched horizontal edges (constant coverage per scanline).
	if mid_r > mid_l {
		for dy in 0 ..< s {
			cov := u32(e.pixels[dy * pw + s])
			if cov != 0 {
				c := cov == 255 ? brush.color : multiply(brush.color, cov)
				cpu_shadow_blend_span(target, sy0 + dy, mid_l, mid_r, c, clip, path_clip)
			}
			bcov := u32(e.pixels[(s + 1 + dy) * pw + s])
			if bcov != 0 {
				c := bcov == 255 ? brush.color : multiply(brush.color, bcov)
				cpu_shadow_blend_span(target, mid_b + dy, mid_l, mid_r, c, clip, path_clip)
			}
		}
	}

	// 3. Left and right stretched vertical edges (reuse single L1-hot middle row).
	if mid_b > mid_t {
		yt := max(max(mid_t, clip.top), 0)
		yb := min(min(mid_b, clip.bottom), target.height)
		mid_row := e.pixels[s * pw:]
		// Left edge
		ll := max(max(sx0, clip.left), 0)
		lr := min(min(mid_l, clip.right), target.width)
		if ll < lr && yt < yb {
			if path_clip == nil {
				alpha_slice := mid_row[ll - sx0 : lr - sx0]
				for y in yt ..< yb {
					dst_row := target.pixels[y * target.stride:]
					simd_blit_mask_source_over(dst_row[ll:lr], alpha_slice, brush.color)
				}
			} else {
				edge_mask := A8_Mask{pixels = mid_row[:s], width = s, height = 1, stride = s}
				for y in yt ..< yb {
					_ = blit_mask(target, edge_mask, sx0, y, brush, clip, path_clip)
				}
			}
		}
		// Right edge
		rl := max(max(mid_r, clip.left), 0)
		rr := min(min(sx1, clip.right), target.width)
		if rl < rr && yt < yb {
			if path_clip == nil {
				alpha_slice := mid_row[s + 1 + (rl - mid_r) : s + 1 + (rr - mid_r)]
				for y in yt ..< yb {
					dst_row := target.pixels[y * target.stride:]
					simd_blit_mask_source_over(dst_row[rl:rr], alpha_slice, brush.color)
				}
			} else {
				edge_mask := A8_Mask{pixels = mid_row[s + 1 : s + 1 + s], width = s, height = 1, stride = s}
				for y in yt ..< yb {
					_ = blit_mask(target, edge_mask, mid_r, y, brush, clip, path_clip)
				}
			}
		}
	}

	// 4. Solid center interior (coverage = 255).
	if mid_r > mid_l && mid_b > mid_t {
		yt := max(max(mid_t, clip.top), 0)
		yb := min(min(mid_b, clip.bottom), target.height)
		for y in yt ..< yb {
			cpu_shadow_blend_span(target, y, mid_l, mid_r, brush.color, clip, path_clip)
		}
	}
}

// Fast 2-pass separable Gaussian blur over premultiplied ARGB8888 pixels.
@(private = "file")
// Qt-style O(1)-per-pixel integer IIR exponential blur (qtbase/src/gui/painting/qimageeffects.cpp:expblur).
// Runs 2 forward+backward passes per axis (improvedQuality) with cache-sequential transpose,
// making CPU blur constant-time regardless of radius (~15-30x faster than O(r) float convolution).
cpu_expblur_row :: proc(row: []u32, alpha: i64) {
	APREC :: 16
	ZPREC :: 7
	n := len(row)
	if n <= 1 {return}

	p0 := row[0]
	zA := i64((p0 >> 24) & 0xFF) << (ZPREC + APREC)
	zR := i64((p0 >> 16) & 0xFF) << (ZPREC + APREC)
	zG := i64((p0 >> 8) & 0xFF) << (ZPREC + APREC)
	zB := i64(p0 & 0xFF) << (ZPREC + APREC)

	for i in 0 ..< n {
		px := row[i]
		zA += alpha * ((i64((px >> 24) & 0xFF) << ZPREC) - (zA >> APREC))
		zR += alpha * ((i64((px >> 16) & 0xFF) << ZPREC) - (zR >> APREC))
		zG += alpha * ((i64((px >> 8) & 0xFF) << ZPREC) - (zG >> APREC))
		zB += alpha * ((i64(px & 0xFF) << ZPREC) - (zB >> APREC))
		row[i] = (u32(clamp(zA >> (ZPREC + APREC), 0, 255)) << 24) |
			(u32(clamp(zR >> (ZPREC + APREC), 0, 255)) << 16) |
			(u32(clamp(zG >> (ZPREC + APREC), 0, 255)) << 8) |
			u32(clamp(zB >> (ZPREC + APREC), 0, 255))
	}

	for i := n - 2; i >= 0; i -= 1 {
		px := row[i]
		zA += alpha * ((i64((px >> 24) & 0xFF) << ZPREC) - (zA >> APREC))
		zR += alpha * ((i64((px >> 16) & 0xFF) << ZPREC) - (zR >> APREC))
		zG += alpha * ((i64((px >> 8) & 0xFF) << ZPREC) - (zG >> APREC))
		zB += alpha * ((i64(px & 0xFF) << ZPREC) - (zB >> APREC))
		row[i] = (u32(clamp(zA >> (ZPREC + APREC), 0, 255)) << 24) |
			(u32(clamp(zR >> (ZPREC + APREC), 0, 255)) << 16) |
			(u32(clamp(zG >> (ZPREC + APREC), 0, 255)) << 8) |
			u32(clamp(zB >> (ZPREC + APREC), 0, 255))
	}
}

@(private)
cpu_gaussian_blur_argb :: proc(pixels: []u32, w, h: int, sigma: f32, scratch: ^[dynamic]u32) {
	if w <= 0 || h <= 0 || sigma <= 0.1 || len(pixels) < w * h {return}
	if resize(scratch, w * h) != nil {return}

	APREC :: 16
	// Match Qt expblur(improvedQuality=true): 2 passes per axis at half-radius.
	radius := max(f64(sigma) * 1.25, 0.25)
	alpha := i64(clamp(math.round(f64(1 << APREC) * (1.0 - math.pow(2.0 / 255.0, 1.0 / radius))), 1, f64((1 << APREC) - 1)))

	// Horizontal 2-pass IIR blur in-place on pixels.
	for y in 0 ..< h {
		row := pixels[y * w : (y + 1) * w]
		cpu_expblur_row(row, alpha)
		cpu_expblur_row(row, alpha)
	}

	// Transpose pixels (w x h) -> scratch (h x w) for cache-sequential vertical sweeps.
	for y in 0 ..< h {
		src_row := y * w
		for x in 0 ..< w {
			scratch[x * h + y] = pixels[src_row + x]
		}
	}

	// Vertical 2-pass IIR blur on transposed scratch.
	for x in 0 ..< w {
		col := scratch[x * h : (x + 1) * h]
		cpu_expblur_row(col, alpha)
		cpu_expblur_row(col, alpha)
	}

	// Transpose back scratch (h x w) -> pixels (w x h).
	for x in 0 ..< w {
		src_col := x * h
		for y in 0 ..< h {
			pixels[y * w + x] = scratch[src_col + y]
		}
	}
}

@(private)
draw_backdrop_blur_cmd :: proc(
	r: ^CPU_Renderer, target: Target,
	cmd: Render_Command, d: Paint_Backdrop_Blur, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	sigma := d.radius * f32(scale)
	if sigma <= 0.1 || !valid_target(target) {return}

	rect := to_raster_rect(cmd.bounds, ox, oy, scale)
	x0 := max(max(clip.left, 0), int(math.floor(rect.x)))
	y0 := max(max(clip.top, 0), int(math.floor(rect.y)))
	x1 := min(min(clip.right, target.width), int(math.ceil(rect.x + rect.width)))
	y1 := min(min(clip.bottom, target.height), int(math.ceil(rect.y + rect.height)))
	if x0 >= x1 || y0 >= y1 {return}

	pad := clamp(int(math.ceil(sigma * 3.0)), 1, 64)
	sx0 := max(0, x0 - pad)
	sy0 := max(0, y0 - pad)
	sx1 := min(target.width, x1 + pad)
	sy1 := min(target.height, y1 + pad)
	sw := sx1 - sx0
	sh := sy1 - sy0
	if sw <= 0 || sh <= 0 {return}

	src_buf: [dynamic]u32
	if len(r.barrier_pool) > 0 {
		src_buf = pop(&r.barrier_pool)
	} else {
		src_buf.allocator = r.allocator
	}
	defer append(&r.barrier_pool, src_buf)

	tmp_buf: [dynamic]u32
	if len(r.barrier_pool) > 0 {
		tmp_buf = pop(&r.barrier_pool)
	} else {
		tmp_buf.allocator = r.allocator
	}
	defer append(&r.barrier_pool, tmp_buf)

	if resize(&src_buf, sw * sh) != nil {return}
	for y in 0 ..< sh {
		src_row := (sy0 + y) * target.stride + sx0
		dst_row := y * sw
		copy(src_buf[dst_row : dst_row + sw], target.pixels[src_row : src_row + sw])
	}

	cpu_gaussian_blur_argb(src_buf[:sw * sh], sw, sh, sigma, &tmp_buf)

	for row in y0 ..< y1 {
		whole_row := [1]Span{{row, x0, x1, 255}}
		spans := mask == nil ? whole_row[:] : clip_row(mask, row)
		for span in spans {
			l := max(x0, span.left)
			ri := min(x1, span.right)
			if l >= ri {continue}
			if span.alpha == 255 {
				src_off := (row - sy0) * sw + (l - sx0)
				dst_off := row * target.stride + l
				copy(target.pixels[dst_off : dst_off + (ri - l)], src_buf[src_off : src_off + (ri - l)])
			} else {
				for col in l ..< ri {
					spx := src_buf[(row - sy0) * sw + (col - sx0)]
					dpx := target.pixels[row * target.stride + col]
					target.pixels[row * target.stride + col] = multiply(spx, span.alpha) + multiply(dpx, 255 - span.alpha)
				}
			}
		}
	}
}

@(private)
draw_text_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Text, ox, oy, scale: f64, clip: Clip, mask: ^Clip_Mask,
	glyphs: Glyph_Rasterizer,
) {
	if glyphs.rasterize == nil || len(d.glyphs) == 0 {return}
	default_color := d.color.solid
	text_grad: Raster_Gradient
	has_text_grad := resolve_paint_gradient(frame, d.color, cmd.overlay_index, ox, oy, scale, &text_grad, r)
	for g in d.glyphs {
		cg, cached := r.glyph_cache[g.key]
		if !cached {
			clear(&r.glyph_scratch)
			bm, ok := glyphs.rasterize(glyphs.data, g.key, &r.glyph_scratch)
			if !ok || bm.width <= 0 || bm.height <= 0 || len(bm.pixels) == 0 {
				r.glyph_cache[g.key] = {}
				continue
			}
			// Guard cache size against unbounded growth (16 MB arena cap).
			if len(r.glyph_arena) + len(bm.pixels) > 16 * 1024 * 1024 {
				clear(&r.glyph_arena)
				clear(&r.glyph_cache)
			}
			off := len(r.glyph_arena)
			if _, err := append(&r.glyph_arena, ..bm.pixels); err != nil {continue}
			cg = {
				offset = off,
				length = len(bm.pixels),
				width  = bm.width,
				height = bm.height,
				color  = bm.color,
			}
			r.glyph_cache[g.key] = cg
		}
		if cg.width <= 0 || cg.height <= 0 || cg.length == 0 {continue}
		bm_pixels := r.glyph_arena[cg.offset : cg.offset + cg.length]

		gx := int(math.round((f64(cmd.bounds.x + g.bounds.x) - ox) * scale))
		gy := int(math.round((f64(cmd.bounds.y + g.bounds.y) - oy) * scale))
		ink := g.ink.? or_else default_color

		if cg.color {
			// Premultiplied RGBA8 color glyph (e.g. CBDT/CBLC color emoji) -> premultiplied 0xAARRGGBB.
			if resize(&r.image_scratch, cg.width * cg.height) != nil {continue}
			for i in 0..<cg.width * cg.height {
				p := bm_pixels[i * 4 : i * 4 + 4]
				r.image_scratch[i] = (u32(p[3]) << 24) | (u32(p[0]) << 16) | (u32(p[1]) << 8) | u32(p[2])
			}
			src := Target{r.image_scratch[:cg.width * cg.height], cg.width, cg.height, cg.width}
			dst_w := f64(g.bounds.width) * scale
			dst_h := f64(g.bounds.height) * scale
			if dst_w > 0 && dst_h > 0 && (int(math.round(dst_w)) != cg.width || int(math.round(dst_h)) != cg.height) {
				dst_rect := Rect{
					x      = (f64(cmd.bounds.x + g.bounds.x) - ox) * scale,
					y      = (f64(cmd.bounds.y + g.bounds.y) - oy) * scale,
					width  = dst_w,
					height = dst_h,
				}
				_ = blit_image_scaled(target, src, dst_rect, {0, 0, f64(cg.width), f64(cg.height)}, .Bilinear, .Source_Over, clip, 255, mask)
			} else {
				_ = blit_image(target, src, gx, gy, .Source_Over, clip, mask)
			}
		} else {
			a8 := A8_Mask{bm_pixels, cg.width, cg.height, cg.width}
			if has_text_grad && g.ink == nil {
				blit_mask_gradient(target, a8, gx, gy, &text_grad, clip, mask)
			} else {
				brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, cmd.overlay_index, ink)), .Source_Over}
				_ = blit_mask(target, a8, gx, gy, brush, clip, mask)
			}
		}
	}
}

@(private)
draw_image_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	cmd: Render_Command, d: Paint_Image, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask, images: Image_Resolver,
) {
	if images.resolve == nil || d.handle == INVALID_IMAGE_HANDLE {return}
	img, ok := images.resolve(images.data, d.handle)
	if !ok || img.pixels == nil || img.width <= 0 || img.height <= 0 {return}

	keep, add, has_overlay := resolve_overlay_chain(frame, cmd.overlay_index)
	src_pixels: []u32
	if !has_overlay {
		entry, exists := &r.image_cache[d.handle]
		if !exists {
			r.image_cache[d.handle] = {}
			entry = &r.image_cache[d.handle]
			entry.pixels.allocator = r.allocator
		}
		if entry.src_ptr != rawptr(img.pixels) || entry.revision != img.revision || entry.width != img.width || entry.height != img.height {
			if resize(&entry.pixels, img.width * img.height) != nil {return}
			for y in 0..<img.height {
				row := img.pixels[y * img.row_pitch_bytes:]
				dst := entry.pixels[y * img.width:]
				if img.premultiplied {
					for x in 0..<img.width {
						off := x * 4
						dst[x] = (u32(row[off + 3]) << 24) | (u32(row[off]) << 16) | (u32(row[off + 1]) << 8) | u32(row[off + 2])
					}
				} else {
					for x in 0..<img.width {
						off := x * 4
						dst[x] = argb(row[off], row[off + 1], row[off + 2], row[off + 3])
					}
				}
			}
			entry.src_ptr = img.pixels
			entry.revision = img.revision
			entry.width = img.width
			entry.height = img.height
		}
		src_pixels = entry.pixels[:img.width * img.height]
	} else {
		if resize(&r.image_scratch, img.width * img.height) != nil {return}
		for y in 0..<img.height {
			row := img.pixels[y * img.row_pitch_bytes:]
			dst := r.image_scratch[y * img.width:]
			if img.premultiplied {
				for x in 0..<img.width {
					off := x * 4
					sr, sg, sb, sa := row[off], row[off + 1], row[off + 2], row[off + 3]
					if sa > 0 {
						a_f := f32(sa) / 255.0
						lr := (f32(sr) / 255.0) * keep + add[0] * a_f
						lg := (f32(sg) / 255.0) * keep + add[1] * a_f
						lb := (f32(sb) / 255.0) * keep + add[2] * a_f
						sr, sg, sb = srgb_f32_to_u8(lr), srgb_f32_to_u8(lg), srgb_f32_to_u8(lb)
					}
					dst[x] = (u32(sa) << 24) | (u32(sr) << 16) | (u32(sg) << 8) | u32(sb)
				}
			} else {
				for x in 0..<img.width {
					off := x * 4
					sr, sg, sb, sa := row[off], row[off + 1], row[off + 2], row[off + 3]
					if sa > 0 {
						lr := (f32(sr) / 255.0) * keep + add[0]
						lg := (f32(sg) / 255.0) * keep + add[1]
						lb := (f32(sb) / 255.0) * keep + add[2]
						sr, sg, sb = srgb_f32_to_u8(lr), srgb_f32_to_u8(lg), srgb_f32_to_u8(lb)
					}
					dst[x] = argb(sr, sg, sb, sa)
				}
			}
		}
		src_pixels = r.image_scratch[:img.width * img.height]
	}

	src_target := Target{src_pixels, img.width, img.height, img.width}
	dst_rect := to_raster_rect(cmd.bounds, ox, oy, scale)
	u0, v0, u1, v1 := f64(d.uv[0]), f64(d.uv[1]), f64(d.uv[2]), f64(d.uv[3])
	if u1 <= u0 && v1 <= v0 {u0, v0, u1, v1 = 0, 0, 1, 1}
	src_rect := Rect{
		u0 * f64(img.width),
		v0 * f64(img.height),
		(u1 - u0) * f64(img.width),
		(v1 - v0) * f64(img.height),
	}

	if int(math.round(dst_rect.width)) == img.width && int(math.round(dst_rect.height)) == img.height &&
	   u0 == 0 && v0 == 0 && u1 == 1 && v1 == 1 {
		_ = blit_image(target, src_target, int(math.round(dst_rect.x)), int(math.round(dst_rect.y)), .Source_Over, clip, mask)
	} else {
		_ = blit_image_scaled(target, src_target, dst_rect, src_rect, .Bilinear, .Source_Over, clip, 255, mask)
	}
}

// --- src/renderer_cpu/dirty.odin ---

CPU_TILE_SIZE :: 64

@(private)
FNV64_OFFSET :: u64(14695981039346656037)
@(private)
FNV64_PRIME :: u64(1099511628211)

@(private)
hash_u64 :: #force_inline proc(h, v: u64) -> u64 {
	return (h ~ v) * FNV64_PRIME
}

@(private)
hash_bytes :: proc(h: u64, data: []byte) -> u64 {
	acc := h
	n := len(data)
	i := 0
	ptr := raw_data(data)
	for i + 8 <= n {
		w := intrinsics.unaligned_load((^u64)(ptr[i:]))
		acc = (acc ~ w) * FNV64_PRIME
		i += 8
	}
	for ; i < n; i += 1 {
		acc = (acc ~ u64(data[i])) * FNV64_PRIME
	}
	return acc
}

@(private)
hash_val :: proc(h: u64, v: $T) -> u64 {
	val := v
	return hash_bytes(h, mem.ptr_to_bytes(&val))
}

@(private)
hash_paint_color :: proc(h: u64, frame: ^Paint_Frame, c: Paint_Color) -> u64 {
	acc := hash_val(h, c)
	if c.gradient > 0 && int(c.gradient) <= len(frame.gradients) {
		acc = hash_val(acc, frame.gradients[c.gradient - 1])
	}
	return acc
}

@(private)
hash_command :: proc(frame: ^Paint_Frame, cmd: Render_Command) -> u64 {
	h := FNV64_OFFSET
	h = hash_val(h, cmd.bounds)
	h = hash_val(h, cmd.radii)
	h = hash_val(h, cmd.clip)
	h = hash_val(h, cmd.clip_index)
	h = hash_val(h, cmd.overlay_index)
	if cmd.clip_index > 0 && int(cmd.clip_index) <= len(frame.clip_nodes) {
		h = hash_val(h, frame.clip_nodes[cmd.clip_index - 1])
	}
	oidx := cmd.overlay_index
	osteps := 0
	for oidx > 0 && int(oidx) <= len(frame.overlay_nodes) && osteps < 32 {
		onode := frame.overlay_nodes[oidx - 1]
		h = hash_val(h, onode)
		if onode.gradient > 0 && int(onode.gradient) <= len(frame.gradients) {
			h = hash_val(h, frame.gradients[onode.gradient - 1])
		}
		oidx = onode.parent
		osteps += 1
	}

	switch d in cmd.data {
	case Paint_Rect:
		h = hash_u64(h, 1)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.fill)
	case Paint_Border:
		h = hash_u64(h, 2)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Line:
		h = hash_u64(h, 3)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Polyline:
		h = hash_u64(h, 4)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
		start := int(d.start)
		end := min(len(frame.polyline_points), start + int(d.count))
		if start < end {
			h = hash_bytes(h, slice.to_bytes(frame.polyline_points[start:end]))
		}
	case Paint_Circle:
		h = hash_u64(h, 5)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Ring:
		h = hash_u64(h, 6)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Triangle:
		h = hash_u64(h, 7)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Diamond:
		h = hash_u64(h, 8)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Path:
		h = hash_u64(h, 18)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
		start := int(d.start)
		end := min(len(frame.path_verbs), start + int(d.count))
		for v in frame.path_verbs[start:end] {
			h = hash_val(h, v)
		}
	case Paint_Arc:
		h = hash_u64(h, 9)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Shadow:
		h = hash_u64(h, 10)
		h = hash_val(h, d)
		h = hash_paint_color(h, frame, d.color)
	case Paint_Text:
		h = hash_u64(h, 11)
		h = hash_paint_color(h, frame, d.color)
		h = hash_u64(h, u64(len(d.glyphs)))
		if len(d.glyphs) > 0 {
			h = hash_bytes(h, slice.to_bytes(d.glyphs))
		}
	case Paint_Image:
		h = hash_u64(h, 12)
		h = hash_val(h, d)
	case Paint_Layer_Draw:
		h = hash_u64(h, 13)
		h = hash_val(h, d)
		for pass in frame.layer_passes {
			if pass.key == d.key {
				h = hash_val(h, pass)
				start := int(pass.command_start)
				end := min(len(frame.layer_commands), start + int(pass.command_count))
				for lcmd in frame.layer_commands[start:end] {
					h = hash_u64(h, hash_command(frame, lcmd))
				}
				break
			}
		}
	case Paint_Alpha_Barrier_Begin:
		h = hash_u64(h, 14)
		h = hash_val(h, d)
	case Paint_Alpha_Barrier_End:
		h = hash_u64(h, 15)
		h = hash_val(h, d)
	case Paint_Shape_Group_Begin:
		h = hash_u64(h, 16)
		h = hash_val(h, d)
	case Paint_Shape_Group_End:
		h = hash_u64(h, 17)
		h = hash_val(h, d)
	case Paint_Backdrop_Blur:
		h = hash_u64(h, 18)
		h = hash_val(h, d)
	case Paint_Shader:
		h = hash_u64(h, 19)
		h = hash_val(h, d)
	}
	return h
}

@(private)
command_pixel_bounds :: proc(frame: ^Paint_Frame, cmd: Render_Command, ox, oy, scale: f64, width, height: int) -> Clip {
	// Clip rect first.
	cl_l := max(0, int(math.floor((f64(cmd.clip.left) - ox) * scale)))
	cl_t := max(0, int(math.floor((f64(cmd.clip.top) - oy) * scale)))
	cl_r := min(width, int(math.ceil((f64(cmd.clip.right) - ox) * scale)))
	cl_b := min(height, int(math.ceil((f64(cmd.clip.bottom) - oy) * scale)))
	if cl_l >= cl_r || cl_t >= cl_b {return {}}

	x0, y0, x1, y1: f64
	switch d in cmd.data {
	case Paint_Rect, Paint_Border, Paint_Image, Paint_Text, Paint_Shader:
		r := to_raster_rect(cmd.bounds, ox, oy, scale)
		pad := 1.0
		if _, is_text := cmd.data.(Paint_Text); is_text {pad = 4.0}
		x0, y0, x1, y1 = r.x - pad, r.y - pad, r.x + r.width + pad, r.y + r.height + pad
	case Paint_Layer_Draw:
		r := to_raster_rect(cmd.bounds, ox, oy, scale)
		if transform_needs_matrix(d.transform) {
			h := transform_compute_homography(d.transform, scale)
			if h.valid {
				orig := transform_resolved_origin(d.transform)
				psx := r.x + r.width * f64(orig.x)
				psy := r.y + r.height * f64(orig.y)
				pdx := psx + f64(d.transform.translate.x) * scale
				pdy := psy + f64(d.transform.translate.y) * scale
				if min_x, min_y, max_x, max_y, ok := transform_project_aabb(h, r.x, r.y, r.width, r.height, psx, psy, pdx, pdy); ok {
					x0, y0, x1, y1 = min_x - 2.0, min_y - 2.0, max_x + 2.0, max_y + 2.0
				} else {
					x0, y0, x1, y1 = r.x - 1.0, r.y - 1.0, r.x + r.width + 1.0, r.y + r.height + 1.0
				}
			} else {
				return {}
			}
		} else {
			tx := f64(d.transform.translate.x) * scale
			ty := f64(d.transform.translate.y) * scale
			x0, y0, x1, y1 = r.x + tx - 1.0, r.y + ty - 1.0, r.x + r.width + tx + 1.0, r.y + r.height + ty + 1.0
		}
	case Paint_Shadow:
		r := to_raster_rect(cmd.bounds, ox, oy, scale)
		ex := (f64(abs(d.spread)) + 1.5 * f64(max(0.0, d.blur)) + 2.0) * scale
		x0 = r.x + f64(d.offset.x) * scale - ex
		y0 = r.y + f64(d.offset.y) * scale - ex
		x1 = r.x + r.width + f64(d.offset.x) * scale + ex
		y1 = r.y + r.height + f64(d.offset.y) * scale + ex
	case Paint_Line:
		ax, ay := (f64(d.a.x) - ox) * scale, (f64(d.a.y) - oy) * scale
		bx, by := (f64(d.b.x) - ox) * scale, (f64(d.b.y) - oy) * scale
		pad := f64(d.thickness) * scale + 2.0
		x0, y0, x1, y1 = min(ax, bx) - pad, min(ay, by) - pad, max(ax, bx) + pad, max(ay, by) + pad
	case Paint_Polyline:
		start := int(d.start)
		end := min(len(frame.polyline_points), start + int(d.count))
		if start >= end {return {}}
		p0 := frame.polyline_points[start]
		x0, y0 = (f64(p0.x) - ox) * scale, (f64(p0.y) - oy) * scale
		x1, y1 = x0, y0
		for i in start + 1..<end {
			pt := frame.polyline_points[i]
			px, py := (f64(pt.x) - ox) * scale, (f64(pt.y) - oy) * scale
			x0, y0 = min(x0, px), min(y0, py)
			x1, y1 = max(x1, px), max(y1, py)
		}
		pad := f64(d.thickness) * scale + 2.0
		x0 -= pad; y0 -= pad; x1 += pad; y1 += pad
	case Paint_Circle:
		cx, cy := (f64(d.center.x) - ox) * scale, (f64(d.center.y) - oy) * scale
		rad := (f64(d.radius) + f64(d.stroke_width) * 0.5) * scale + 2.0
		x0, y0, x1, y1 = cx - rad, cy - rad, cx + rad, cy + rad
	case Paint_Ring:
		cx, cy := (f64(d.center.x) - ox) * scale, (f64(d.center.y) - oy) * scale
		rad := (f64(d.radius) + f64(d.thickness) * 0.5) * scale + 2.0
		x0, y0, x1, y1 = cx - rad, cy - rad, cx + rad, cy + rad
	case Paint_Arc:
		cx, cy := (f64(d.center.x) - ox) * scale, (f64(d.center.y) - oy) * scale
		rad := (f64(d.radius) + f64(d.thickness) * 0.5) * scale + 2.0
		x0, y0, x1, y1 = cx - rad, cy - rad, cx + rad, cy + rad
	case Paint_Triangle:
		p0x, p0y := (f64(d.p0.x) - ox) * scale, (f64(d.p0.y) - oy) * scale
		p1x, p1y := (f64(d.p1.x) - ox) * scale, (f64(d.p1.y) - oy) * scale
		p2x, p2y := (f64(d.p2.x) - ox) * scale, (f64(d.p2.y) - oy) * scale
		pad := f64(d.stroke_width) * scale + 2.0
		x0 = min(p0x, min(p1x, p2x)) - pad
		y0 = min(p0y, min(p1y, p2y)) - pad
		x1 = max(p0x, max(p1x, p2x)) + pad
		y1 = max(p0y, max(p1y, p2y)) + pad
	case Paint_Diamond:
		cx, cy := (f64(d.center.x) - ox) * scale, (f64(d.center.y) - oy) * scale
		hx := f64(d.half_size.x) * scale + f64(d.stroke_width) * scale + 2.0
		hy := f64(d.half_size.y) * scale + f64(d.stroke_width) * scale + 2.0
		x0, y0, x1, y1 = cx - hx, cy - hy, cx + hx, cy + hy
	case Paint_Path:
		start := int(d.start)
		end := min(len(frame.path_verbs), start + int(d.count))
		if start >= end {return {}}
		_, bb := path_verbs_to_elements(frame.path_verbs[start:end], ox, oy, scale, context.temp_allocator)
		pad := d.is_stroke ? f64(d.stroke.width) * scale * 0.5 + 2.0 : 2.0
		x0, y0, x1, y1 = bb.x - pad, bb.y - pad, bb.x + bb.width + pad, bb.y + bb.height + pad
	case Paint_Backdrop_Blur:
		r := to_raster_rect(cmd.bounds, ox, oy, scale)
		pad := f64(max(0.0, d.radius)) * scale * 3.0 + 2.0
		x0, y0, x1, y1 = r.x - pad, r.y - pad, r.x + r.width + pad, r.y + r.height + pad
	case Paint_Alpha_Barrier_Begin, Paint_Alpha_Barrier_End, Paint_Shape_Group_Begin, Paint_Shape_Group_End:
		if cmd.bounds.width > 0 && cmd.bounds.height > 0 {
			r := to_raster_rect(cmd.bounds, ox, oy, scale)
			x0, y0, x1, y1 = r.x - 2.0, r.y - 2.0, r.x + r.width + 2.0, r.y + r.height + 2.0
		} else {
			return {cl_l, cl_t, cl_r, cl_b}
		}
	}

	l := max(cl_l, int(math.floor(x0)))
	t := max(cl_t, int(math.floor(y0)))
	r := min(cl_r, int(math.ceil(x1)))
	b := min(cl_b, int(math.ceil(y1)))
	if l >= r || t >= b {return {}}
	return {l, t, r, b}
}

// Compute the disjoint Y-X banded pixel rectangles covering all 64x64 tiles
// whose command hash changed since the previous frame.
cpu_compute_dirty_rects :: proc(r: ^CPU_Renderer, frame: ^Paint_Frame, width, height: int) -> (rects: []Clip, has_damage: bool) {
	if r == nil || frame == nil || width <= 0 || height <= 0 {return nil, false}
	clear(&r.dirty_rects)
	cols := (width + CPU_TILE_SIZE - 1) / CPU_TILE_SIZE
	rows := (height + CPU_TILE_SIZE - 1) / CPU_TILE_SIZE
	total := cols * rows
	if resize(&r.tile_hashes, total) != nil {
		r.tiles_valid = false
		append(&r.dirty_rects, Clip{0, 0, width, height})
		return r.dirty_rects[:], true
	}

	base := FNV64_OFFSET
	base = hash_val(base, frame.clear_color)
	base = hash_val(base, frame.opaque_backdrop)
	base = hash_val(base, frame.pixel_density)
	base = hash_val(base, frame.origin)
	base = hash_u64(base, u64(width))
	base = hash_u64(base, u64(height))
	slice.fill(r.tile_hashes[:], base)

	scale := f64(frame.pixel_density > 0 ? frame.pixel_density : 1.0)
	ox, oy := f64(frame.origin.x), f64(frame.origin.y)

	for cmd in frame.commands {
		bbox := command_pixel_bounds(frame, cmd, ox, oy, scale, width, height)
		if bbox.left >= bbox.right || bbox.top >= bbox.bottom {continue}
		h := hash_command(frame, cmd)
		tx0 := bbox.left / CPU_TILE_SIZE
		ty0 := bbox.top / CPU_TILE_SIZE
		tx1 := (bbox.right - 1) / CPU_TILE_SIZE
		ty1 := (bbox.bottom - 1) / CPU_TILE_SIZE
		for ty in ty0..=ty1 {
			row_off := ty * cols
			for tx in tx0..=tx1 {
				r.tile_hashes[row_off + tx] = hash_u64(r.tile_hashes[row_off + tx], h)
			}
		}
	}

	full_dirty := !r.tiles_valid || r.tile_w != width || r.tile_h != height || len(r.prev_tile_hashes) != total
	if resize(&r.prev_tile_hashes, total) != nil {
		r.tiles_valid = false
		append(&r.dirty_rects, Clip{0, 0, width, height})
		return r.dirty_rects[:], true
	}

	if full_dirty {
		copy(r.prev_tile_hashes[:], r.tile_hashes[:])
		r.tile_w = width
		r.tile_h = height
		r.tiles_valid = true
		append(&r.dirty_rects, Clip{0, 0, width, height})
		return r.dirty_rects[:], true
	}

	// Y-X banded decomposition: merge contiguous dirty tiles into horizontal spans,
	// and merge adjacent rows that share identical (left, right) spans.
	for ty in 0..<rows {
		row_off := ty * cols
		row_top := ty * CPU_TILE_SIZE
		row_bottom := min(height, (ty + 1) * CPU_TILE_SIZE)
		cur_row_start := len(r.dirty_rects)

		tx := 0
		for tx < cols {
			if r.tile_hashes[row_off + tx] == r.prev_tile_hashes[row_off + tx] {
				tx += 1
				continue
			}
			run_start := tx
			for tx < cols && r.tile_hashes[row_off + tx] != r.prev_tile_hashes[row_off + tx] {
				r.prev_tile_hashes[row_off + tx] = r.tile_hashes[row_off + tx]
				tx += 1
			}
			left := run_start * CPU_TILE_SIZE
			right := min(width, tx * CPU_TILE_SIZE)
			merged := false
			for j := cur_row_start - 1; j >= 0; j -= 1 {
				if r.dirty_rects[j].bottom == row_top &&
				   r.dirty_rects[j].left == left &&
				   r.dirty_rects[j].right == right {
					r.dirty_rects[j].bottom = row_bottom
					merged = true
					break
				}
			}
			if !merged {
				append(&r.dirty_rects, Clip{left, row_top, right, row_bottom})
			}
		}
	}
	if len(r.dirty_rects) == 0 {return nil, false}
	return r.dirty_rects[:], true
}

// Compute the tight pixel bounding box of all 64x64 tiles whose command hash
// changed since the previous frame.
cpu_compute_dirty_rect :: proc(r: ^CPU_Renderer, frame: ^Paint_Frame, width, height: int) -> (damage: Clip, has_damage: bool) {
	rects, ok := cpu_compute_dirty_rects(r, frame, width, height)
	if !ok || len(rects) == 0 {return {}, false}
	bounds := rects[0]
	for rc in rects[1:] {
		bounds.left = min(bounds.left, rc.left)
		bounds.top = min(bounds.top, rc.top)
		bounds.right = max(bounds.right, rc.right)
		bounds.bottom = max(bounds.bottom, rc.bottom)
	}
	return bounds, true
}

cpu_invalidate_tiles :: proc(r: ^CPU_Renderer) {
	if r != nil {r.tiles_valid = false}
}

when ODIN_OS == .Linux {


	// --- src/raster/freetype/api_linux.odin ---

	foreign import ft "system:freetype"

	@(private)
	FT_Generic :: struct {
		data, finalizer: rawptr,
	}

	@(private)
	FT_Size_Metrics :: struct {
		x_ppem, y_ppem: c.ushort,
		x_scale, y_scale: c.long,
		ascender, descender, height, max_advance: c.long,
	}

	@(private)
	FT_Size :: struct {
		face: ^FT_Face,
		generic: FT_Generic,
		metrics: FT_Size_Metrics,
		internal: rawptr,
	}

	@(private)
	FT_Bitmap_Size :: struct {
		height, width: i16,
		size:          c.long,
		x_ppem, y_ppem: c.long,
	}

	@(private)
	FT_Face :: struct {
		num_faces, face_index, face_flags, style_flags, num_glyphs: c.long,
		family_name, style_name: cstring,
		num_fixed_sizes: c.int,
		available_sizes: [^]FT_Bitmap_Size,
		num_charmaps: c.int,
		charmaps: rawptr,
		generic: FT_Generic,
		bbox: [4]c.long,
		units_per_em: c.ushort,
		ascender, descender, height, max_advance_width, max_advance_height, underline_position, underline_thickness: c.short,
		glyph: ^FT_Glyph_Slot,
		size: ^FT_Size,
	}

	@(private)
	FT_Vector :: struct {x, y: c.long}

	@(private)
	FT_Glyph_Slot :: struct {
		library: rawptr,
		face: ^FT_Face,
		next: ^FT_Glyph_Slot,
		glyph_index: c.uint,
		generic: FT_Generic,
		metrics: [8]c.long,
		linear_hori_advance, linear_vert_advance: c.long,
		advance: FT_Vector,
		format: c.uint,
		bitmap: FT_Bitmap,
		bitmap_left, bitmap_top: c.int,
	}

	@(private)
	FT_Bitmap :: struct {
		rows, width: c.uint,
		pitch: c.int,
		buffer: [^]u8,
		num_grays: c.ushort,
		pixel_mode, palette_mode: u8,
		palette: rawptr,
	}

	@(private)
	foreign ft {
		FT_Init_FreeType :: proc "c" (library: ^rawptr) -> c.int ---
		FT_Done_FreeType :: proc "c" (library: rawptr) -> c.int ---
		FT_New_Face :: proc "c" (library: rawptr, filename: cstring, face_index: c.long, face: ^^FT_Face) -> c.int ---
		FT_New_Memory_Face :: proc "c" (library: rawptr, file_base: rawptr, file_size: c.long, face_index: c.long, face: ^^FT_Face) -> c.int ---
		FT_Done_Face :: proc "c" (face: ^FT_Face) -> c.int ---
		FT_Set_Char_Size :: proc "c" (face: ^FT_Face, width, height: c.long, horizontal_dpi, vertical_dpi: c.uint) -> c.int ---
		FT_Select_Size :: proc "c" (face: ^FT_Face, strike_index: c.int) -> c.int ---
		FT_Set_Transform :: proc "c" (face: ^FT_Face, transform: rawptr, delta: ^FT_Vector) ---
		FT_Get_Char_Index :: proc "c" (face: ^FT_Face, char_code: c.ulong) -> c.uint ---
		FT_Load_Glyph :: proc "c" (face: ^FT_Face, glyph: c.uint, flags: i32) -> c.int ---
		FT_Render_Glyph :: proc "c" (slot: ^FT_Glyph_Slot, render_mode: c.int) -> c.int ---
		FT_GlyphSlot_Embolden :: proc "c" (slot: ^FT_Glyph_Slot) ---
		FT_GlyphSlot_Oblique :: proc "c" (slot: ^FT_Glyph_Slot) ---
	}

	// --- src/raster/freetype/font_linux.odin ---

	// A single file, face and 26.6 pixel size, with a bounded cache of A8 masks.
	// Use on the thread that owns the face.
	FT_Font :: struct {
		allocator:    mem.Allocator,
		library:      rawptr,
		face:         ^FT_Face,
		bitmap_scale: f32,
		has_color:    bool,
		cache:        [128]FT_Cache_Entry,
	}

	FT_Glyph :: struct {
		mask: A8_Mask,
		// Bitmap bearing relative to the glyph origin and baseline, respectively.
		left, top: int,
		advance_26_6: int,
		color: bool,
	}

	@(private)
	FT_Cache_Key :: struct {
		glyph: u32,
		phase_x, phase_y: u8,
	}

	@(private)
	FT_Cache_Entry :: struct {
		key: FT_Cache_Key,
		pixels: [dynamic]u8,
		glyph: FT_Glyph,
		valid: bool,
	}

	@(private)
	ft_configure_size :: proc(font: ^FT_Font, pixel_size_26_6: int) -> bool {
		if font == nil || font.face == nil {return false}
		FT_FACE_FLAG_SCALABLE :: c.long(1 << 0)
		FT_FACE_FLAG_COLOR :: c.long(1 << 14)
		font.has_color = (font.face.face_flags & FT_FACE_FLAG_COLOR) != 0
		if (font.face.face_flags & FT_FACE_FLAG_SCALABLE) != 0 {
			font.bitmap_scale = 0
			return FT_Set_Char_Size(font.face, 0, c.long(pixel_size_26_6), 0, 0) == 0
		}
		// Bitmap-only font (e.g. NotoColorEmoji CBDT/CBLC): match Qt QFreetypeFace::computeSize.
		n := int(font.face.num_fixed_sizes)
		if n <= 0 || font.face.available_sizes == nil {return false}
		sizes := font.face.available_sizes[:n]
		best := 0
		desired := c.long(pixel_size_26_6)
		for i in 1 ..< n {
			if sizes[i].y_ppem < desired {
				if sizes[i].y_ppem > sizes[best].y_ppem {best = i}
			} else if sizes[best].y_ppem < desired {
				best = i
			} else if sizes[i].y_ppem < sizes[best].y_ppem {
				best = i
			}
		}
		if FT_Select_Size(font.face, c.int(best)) != 0 {return false}
		strike_h := sizes[best].height > 0 ? f32(sizes[best].height) : f32(sizes[best].y_ppem) / 64.0
		if strike_h > 0 {
			font.bitmap_scale = (f32(pixel_size_26_6) / 64.0) / strike_h
		}
		return true
	}

	ft_open :: proc(filename: cstring, pixel_size_26_6: int, face_index := 0, allocator := context.allocator) -> (^FT_Font, bool) {
		if filename == nil || pixel_size_26_6 <= 0 || pixel_size_26_6 > 512 * 64 || face_index < 0 {return nil, false}
		font, err := new(FT_Font, allocator)
		if err != nil {return nil, false}
		font.allocator = allocator
		opened := false
		defer if !opened {ft_close(font)}
		if FT_Init_FreeType(&font.library) != 0 {return nil, false}
		if FT_New_Face(font.library, filename, c.long(face_index), &font.face) != 0 {return nil, false}
		if !ft_configure_size(font, pixel_size_26_6) {return nil, false}
		opened = true
		return font, true
	}

	ft_open_memory :: proc(data: []u8, pixel_size_26_6: int, face_index := 0, allocator := context.allocator) -> (^FT_Font, bool) {
		if len(data) == 0 || pixel_size_26_6 <= 0 || pixel_size_26_6 > 512 * 64 || face_index < 0 {return nil, false}
		font, err := new(FT_Font, allocator)
		if err != nil {return nil, false}
		font.allocator = allocator
		opened := false
		defer if !opened {ft_close(font)}
		if FT_Init_FreeType(&font.library) != 0 {return nil, false}
		if FT_New_Memory_Face(font.library, raw_data(data), c.long(len(data)), c.long(face_index), &font.face) != 0 {return nil, false}
		if !ft_configure_size(font, pixel_size_26_6) {return nil, false}
		opened = true
		return font, true
	}

	ft_bitmap_scale :: proc(font: ^FT_Font) -> f32 {
		return font != nil ? font.bitmap_scale : 0
	}

	ft_close :: proc(font: ^FT_Font) {
		if font == nil {return}
		for &entry in font.cache {delete(entry.pixels)}
		if font.face != nil {_ = FT_Done_Face(font.face)}
		if font.library != nil {_ = FT_Done_FreeType(font.library)}
		free(font, font.allocator)
	}

	ft_face_raw :: proc(font: ^FT_Font) -> rawptr {
		return font != nil ? font.face : nil
	}

	ft_metrics :: proc(font: ^FT_Font) -> (ascent, height: f32) {
		if font == nil || font.face == nil || font.face.size == nil {return 0, 0}
		m := font.face.size.metrics
		return f32(m.ascender) / 64.0, f32(m.height) / 64.0
	}

	ft_glyph_index :: proc(font: ^FT_Font, codepoint: rune) -> u32 {
		if font == nil || codepoint < 0 {return 0}
		return u32(FT_Get_Char_Index(font.face, c.ulong(codepoint)))
	}

	// The mask stays valid until this cache entry is reused. phase_x and phase_y
	// are already-quantized offsets in 1/64 device pixels; y increases downwards.
	// Pass a shaped glyph ID, not a Unicode codepoint.
	ft_glyph :: proc(font: ^FT_Font, id: u32, phase_x: u8 = 0, phase_y: u8 = 0) -> (FT_Glyph, bool) {
		return ft_glyph_styled(font, id, false, false, phase_x, phase_y)
	}

	ft_glyph_styled :: proc(font: ^FT_Font, id: u32, bold, italic: bool, phase_x: u8 = 0, phase_y: u8 = 0) -> (FT_Glyph, bool) {
		if font == nil || phase_x >= 64 || phase_y >= 64 {return {}, false}
		style_bits := (u8(bold ? 1 : 0) << 6) | (u8(italic ? 1 : 0) << 7)
		key := FT_Cache_Key{id, phase_x | style_bits, phase_y}
		index := (id * 131 + u32(key.phase_x) * 17 + u32(phase_y)) % u32(len(font.cache))
		entry := &font.cache[index]
		if entry.valid && entry.key == key {return entry.glyph, true}

		delta := FT_Vector{c.long(phase_x), -c.long(phase_y)}
		FT_Set_Transform(font.face, nil, &delta)
		// Qt's HintLight A8 load: LIGHT target, NO_BITMAP and IGNORE_GLOBAL_ADVANCE_WIDTH.
		// For color/bitmap fonts (FT_HAS_COLOR), include FT_LOAD_COLOR (0x100000) and allow bitmaps.
		load_flags: i32 = 0x10208
		if font.has_color {
			load_flags = (font.face.face_flags & 1) == 0 ? i32(0x100000) : i32(0x100000 | 0x10200)
		}
		if FT_Load_Glyph(font.face, c.uint(id), load_flags) != 0 {return {}, false}
		slot := font.face.glyph
		if slot == nil {return {}, false}
		if bold && !font.has_color {FT_GlyphSlot_Embolden(slot)}
		if italic && !font.has_color {FT_GlyphSlot_Oblique(slot)}
		if slot.bitmap.pixel_mode != 7 {
			if FT_Render_Glyph(slot, 0) != 0 {return {}, false}
		}

		bitmap := slot.bitmap
		width, height, pitch := int(bitmap.width), int(bitmap.rows), int(bitmap.pitch)
		result := FT_Glyph{
			left = int(slot.bitmap_left),
			top = int(slot.bitmap_top),
			advance_26_6 = int(slot.advance.x),
		}
		if width > 1024 || height > 1024 {return {}, false}
		if width != 0 && height != 0 {
			if bitmap.buffer == nil {return {}, false}
			if bitmap.pixel_mode == 7 { // FT_PIXEL_MODE_BGRA (premultiplied BGRA8)
				if abs(pitch) < width * 4 {return {}, false}
				if entry.pixels.allocator.procedure == nil {entry.pixels.allocator = font.allocator}
				if resize(&entry.pixels, width * height * 4) != nil {return {}, false}
				for row in 0 ..< height {
					offset := pitch >= 0 ? row * pitch : (height - 1 - row) * -pitch
					src := bitmap.buffer[offset:]
					dst := entry.pixels[row * width * 4:]
					for x in 0 ..< width {
						s := x * 4
						dst[s + 0] = src[s + 2] // R
						dst[s + 1] = src[s + 1] // G
						dst[s + 2] = src[s + 0] // B
						dst[s + 3] = src[s + 3] // A (already premultiplied)
					}
				}
				result.color = true
				result.mask = {entry.pixels[:], width, height, width * 4}
			} else {
				if bitmap.pixel_mode != 2 || bitmap.num_grays != 256 || abs(pitch) < width {return {}, false}
				if entry.pixels.allocator.procedure == nil {entry.pixels.allocator = font.allocator}
				if resize(&entry.pixels, width * height) != nil {return {}, false}
				for row in 0..<height {
					offset := pitch >= 0 ? row * pitch : (height - 1 - row) * -pitch
					copy(entry.pixels[row * width:][:width], bitmap.buffer[offset:][:width])
				}
				result.mask = {entry.pixels[:], width, height, width}
			}
		}
		entry.key, entry.glyph, entry.valid = key, result, true
		return result, true
	}

	ft_draw_glyph :: proc(target: Target, font: ^FT_Font, id: u32, x, baseline: int, brush: Brush, clip: Clip,
	                   phase_x: u8 = 0, phase_y: u8 = 0, path_clip: ^Clip_Mask = nil) -> bool {
		value, ok := ft_glyph(font, id, phase_x, phase_y)
		if !ok {return false}
		if len(value.mask.pixels) == 0 {return true}
		if x > max(int) - max(value.left, 0) || x < min(int) - min(value.left, 0) ||
		   baseline > max(int) + min(value.top, 0) || baseline < min(int) + max(value.top, 0) {return false}
		return blit_mask(target, value.mask, x + value.left, baseline - value.top, brush, clip, path_clip)
	}
}


// -----------------------------------------------------------------------------
// Gradient Alpha-Mask Blit (for gradient Paint_Text on CPU)
// -----------------------------------------------------------------------------

@(private = "file")
cpu_sample_gradient_at :: proc(g: ^Raster_Gradient, px, py: f64) -> u32 {
	if g.kind == .Sweep {
		ang := math.atan2(py - g.center.y, px - g.center.x) - g.sweep_angle
		t := ang / math.TAU
		t -= math.floor(t)
		return gradient_pixel_float(g, t)
	}
	if g.kind == .Radial {
		dx := px - g.focal.x
		dy := py - g.focal.y
		r := g.center_radius > 0 ? g.center_radius : 1.0
		return gradient_pixel_float(g, math.hypot(dx, dy) / r)
	}
	if g.lin_l == 0 {return g.table[0]}
	t := g.lin_dx * px + g.lin_dy * py + g.lin_off
	return gradient_pixel_float(g, t)
}

@(private)
blit_mask_gradient :: proc(target: Target, mask: A8_Mask, x, y: int, g: ^Raster_Gradient, clip: Clip, path_clip: ^Clip_Mask = nil) {
	if !valid_target(target) || !valid_rows(len(mask.pixels), mask.width, mask.height, mask.stride) {return}
	region := blit_clip(target, clip, x, y, mask.width, mask.height)
	for row in region.top ..< region.bottom {
		whole_row := [1]Span{{row, region.left, region.right, 255}}
		spans := path_clip == nil ? whole_row[:] : clip_row(path_clip, row)
		dst_row := target.pixels[row * target.stride:]
		src_row := mask.pixels[(row - y) * mask.stride:]
		py := f64(row) + 0.5
		for span in spans {
			l := max(region.left, span.left)
			ri := min(region.right, span.right)
			if l >= ri {continue}
			for col in l ..< ri {
				alpha := coverage_product(u32(src_row[col - x]), span.alpha)
				if alpha == 0 {continue}
				gc := cpu_sample_gradient_at(g, f64(col) + 0.5, py)
				c := alpha == 255 ? gc : multiply(gc, alpha)
				w := 255 - (c >> 24)
				dst_row[col] = w == 0 ? c : c + multiply(dst_row[col], w)
			}
		}
	}
}

// -----------------------------------------------------------------------------
// CPU CSG Shape Group Evaluator (Vulkan paint_tiles.comp::eval_shape_group parity)
// -----------------------------------------------------------------------------

@(private = "file")
cpu_csg_combine :: proc(d1, d2: f32, op: Shape_Combine_Op, k: f32) -> f32 {
	switch op {
	case .Union:
		return min(d1, d2)
	case .Subtract:
		return max(d1, -d2)
	case .Intersect:
		return max(d1, d2)
	case .Smooth_Union:
		if k <= 1e-4 {return min(d1, d2)}
		h := clamp(0.5 + 0.5 * (d2 - d1) / k, f32(0), f32(1))
		return d2 + (d1 - d2) * h - k * h * (1.0 - h)
	case .Smooth_Subtract:
		if k <= 1e-4 {return max(d1, -d2)}
		h := clamp(0.5 - 0.5 * (d1 + d2) / k, f32(0), f32(1))
		return d1 + (-d2 - d1) * h + k * h * (1.0 - h)
	case .Smooth_Intersect:
		if k <= 1e-4 {return max(d1, d2)}
		h := clamp(0.5 - 0.5 * (d2 - d1) / k, f32(0), f32(1))
		return d2 + (d1 - d2) * h + k * h * (1.0 - h)
	}
	return min(d1, d2)
}

@(private = "file")
cpu_sd_segment :: proc(p, a, b: [2]f32) -> f32 {
	pa := p - a
	ba := b - a
	denom := ba.x * ba.x + ba.y * ba.y
	h := denom > 1e-6 ? clamp((pa.x * ba.x + pa.y * ba.y) / denom, f32(0), f32(1)) : f32(0)
	diff := pa - ba * h
	return math.hypot_f32(diff.x, diff.y)
}

@(private = "file")
cpu_eval_shape_group_sdf :: proc(members: []Render_Command, p: [2]f32, ox, oy, scale: f64) -> f32 {
	sf := f32(scale)
	d := f32(1e6)
	has_any := false
	for mc in members {
		sd := f32(1e6)
		op := Shape_Combine_Op.Union
		smooth_k := f32(0)
		#partial switch m in mc.data {
		case Paint_Rect:
			op = m.op
			smooth_k = m.smooth_radius * sf
			r := to_raster_rect(mc.bounds, ox, oy, scale)
			ins := f64(m.inset) * scale
			hw := max(f32(r.width * 0.5 - ins), f32(0))
			hh := max(f32(r.height * 0.5 - ins), f32(0))
			cx := f32(r.x + r.width * 0.5)
			cy := f32(r.y + r.height * 0.5)
			lp := [2]f32{p.x - cx, p.y - cy}
			radii := [4]f32{mc.radii.top_left * sf, mc.radii.top_right * sf, mc.radii.bottom_right * sf, mc.radii.bottom_left * sf}
			rad := min(cpu_pick_radius(lp, radii), min(hw, hh))
			sd = cpu_rounded_box_distance(lp, rad, {hw, hh})
		case Paint_Circle:
			op = m.op
			smooth_k = m.smooth_radius * sf
			cx := f32((f64(m.center.x) - ox) * scale)
			cy := f32((f64(m.center.y) - oy) * scale)
			rad := m.radius * sf
			sd = math.hypot_f32(p.x - cx, p.y - cy) - rad
			if m.stroke_width > 0 {sd = abs(sd) - m.stroke_width * sf * 0.5}
		case Paint_Ring:
			op = m.op
			smooth_k = m.smooth_radius * sf
			cx := f32((f64(m.center.x) - ox) * scale)
			cy := f32((f64(m.center.y) - oy) * scale)
			sd = abs(math.hypot_f32(p.x - cx, p.y - cy) - m.radius * sf) - m.thickness * sf * 0.5
		case Paint_Diamond:
			op = m.op
			smooth_k = m.smooth_radius * sf
			cx := f32((f64(m.center.x) - ox) * scale)
			cy := f32((f64(m.center.y) - oy) * scale)
			hx := max(m.half_size.x * sf, f32(1e-3))
			hy := max(m.half_size.y * sf, f32(1e-3))
			q := [2]f32{abs(p.x - cx), abs(p.y - cy)}
			e := [2]f32{-hx, hy}
			w := q - [2]f32{hx, 0}
			t := clamp((w.x * e.x + w.y * e.y) / (e.x * e.x + e.y * e.y), f32(0), f32(1))
			dist_v := w - e * t
			sign_v := (q.x / hx + q.y / hy - 1.0) >= 0 ? f32(1) : f32(-1)
			sd = sign_v * math.hypot_f32(dist_v.x, dist_v.y) - m.corner_radius * sf
			if m.stroke_width > 0 {sd = abs(sd) - m.stroke_width * sf * 0.5}
		case Paint_Line:
			op = m.op
			smooth_k = m.smooth_radius * sf
			a := [2]f32{f32((f64(m.a.x) - ox) * scale), f32((f64(m.a.y) - oy) * scale)}
			b := [2]f32{f32((f64(m.b.x) - ox) * scale), f32((f64(m.b.y) - oy) * scale)}
			sd = cpu_sd_segment(p, a, b) - m.thickness * sf * 0.5
		case Paint_Triangle:
			op = m.op
			smooth_k = m.smooth_radius * sf
			a := [2]f32{f32((f64(m.p0.x) - ox) * scale), f32((f64(m.p0.y) - oy) * scale)}
			b := [2]f32{f32((f64(m.p1.x) - ox) * scale), f32((f64(m.p1.y) - oy) * scale)}
			c := [2]f32{f32((f64(m.p2.x) - ox) * scale), f32((f64(m.p2.y) - oy) * scale)}
			d0 := cpu_sd_segment(p, a, b)
			d1 := cpu_sd_segment(p, b, c)
			d2 := cpu_sd_segment(p, c, a)
			e0 := b - a; e1 := c - b; e2 := a - c
			s0 := e0.x * (p.y - a.y) - e0.y * (p.x - a.x)
			s1 := e1.x * (p.y - b.y) - e1.y * (p.x - b.x)
			s2 := e2.x * (p.y - c.y) - e2.y * (p.x - c.x)
			inside := (s0 >= 0 && s1 >= 0 && s2 >= 0) || (s0 <= 0 && s1 <= 0 && s2 <= 0)
			sd = (inside ? -1.0 : 1.0) * min(d0, min(d1, d2)) - m.corner_radius * sf
			if m.stroke_width > 0 {sd = abs(sd) - m.stroke_width * sf * 0.5}
		case Paint_Arc:
			op = m.op
			smooth_k = m.smooth_radius * sf
			cx := f32((f64(m.center.x) - ox) * scale)
			cy := f32((f64(m.center.y) - oy) * scale)
			sd = abs(math.hypot_f32(p.x - cx, p.y - cy) - m.radius * sf) - m.thickness * sf * 0.5
		case:
			continue
		}
		if !has_any {
			d = sd
			has_any = true
		} else {
			d = cpu_csg_combine(d, sd, op, smooth_k)
		}
	}
	return d
}

@(private = "file")
cpu_premul_argb_over :: #force_inline proc(dst, src: u32) -> u32 {
	a := src >> 24
	if a == 0 {return dst}
	if a == 255 {return src}
	return src + multiply(dst, 255 - a)
}

@(private)
draw_shape_group_cmd :: proc(
	r: ^CPU_Renderer, target: Target, frame: ^Paint_Frame,
	end_cmd: Render_Command, end_data: Paint_Shape_Group_End,
	members: []Render_Command, ox, oy, scale: f64,
	clip: Clip, mask: ^Clip_Mask,
) {
	if len(members) == 0 {return}
	sf := f32(scale)
	st := end_data.style

	// Compute tight clipped pixel bounds.
	b := to_raster_rect(end_cmd.bounds, ox, oy, scale)
	pad := f64(max(st.outline_width * 0.5 + abs(st.outline_offset), max(st.outer_glow_radius, st.shadow_blur * 1.5 + abs(st.shadow_spread))) * sf + 2.0)
	x0 := max(clip.left, int(math.floor(b.x + min(f64(st.shadow_offset.x) * scale, 0) - pad)))
	y0 := max(clip.top, int(math.floor(b.y + min(f64(st.shadow_offset.y) * scale, 0) - pad)))
	x1 := min(clip.right, int(math.ceil(b.x + b.width + max(f64(st.shadow_offset.x) * scale, 0) + pad)))
	y1 := min(clip.bottom, int(math.ceil(b.y + b.height + max(f64(st.shadow_offset.y) * scale, 0) + pad)))
	x0 = max(x0, 0); y0 = max(y0, 0)
	x1 = min(x1, target.width); y1 = min(y1, target.height)
	if x0 >= x1 || y0 >= y1 {return}

	fill_grad, out_grad: Raster_Gradient
	has_fill_grad := resolve_paint_gradient(frame, st.fill, end_cmd.overlay_index, ox, oy, scale, &fill_grad, r)
	has_out_grad := resolve_paint_gradient(frame, st.outline_color, end_cmd.overlay_index, ox, oy, scale, &out_grad, r)
	fill_argb := rgba_to_argb(apply_overlay_rgba(frame, end_cmd.overlay_index, st.fill.solid))
	out_argb := rgba_to_argb(apply_overlay_rgba(frame, end_cmd.overlay_index, st.outline_color.solid))
	og_argb := rgba_to_argb(apply_overlay_rgba(frame, end_cmd.overlay_index, st.outer_glow_color))
	ig_argb := rgba_to_argb(apply_overlay_rgba(frame, end_cmd.overlay_index, st.inner_glow_color))
	sh_argb := rgba_to_argb(apply_overlay_rgba(frame, end_cmd.overlay_index, st.shadow_color))

	sh_off := [2]f32{st.shadow_offset.x * sf, st.shadow_offset.y * sf}
	sh_sigma := max(st.shadow_blur * sf * 0.5, f32(0))
	sh_spread := st.shadow_spread * sf
	og_rad := st.outer_glow_radius * sf
	ig_rad := st.inner_glow_radius * sf
	out_w := st.outline_width * sf
	out_off := st.outline_offset * sf

	for row in y0 ..< y1 {
		whole_row := [1]Span{{row, x0, x1, 255}}
		spans := mask == nil ? whole_row[:] : clip_row(mask, row)
		dst_row := target.pixels[row * target.stride:]
		fy := f32(row) + 0.5
		for span in spans {
			l := max(x0, span.left)
			ri := min(x1, span.right)
			if l >= ri {continue}
			for col in l ..< ri {
				fx := f32(col) + 0.5
				p := [2]f32{fx, fy}
				d := cpu_eval_shape_group_sdf(members, p, ox, oy, scale)
				res := u32(0)

				if (sh_argb >> 24) != 0 {
					d_sh := cpu_eval_shape_group_sdf(members, p - sh_off, ox, oy, scale) - sh_spread
					sh_a := sh_sigma > 0 ? clamp(0.5 * (1.0 - math.erf_f32(d_sh / (sh_sigma * 1.41421356))), f32(0), f32(1)) : clamp(0.5 - d_sh, f32(0), f32(1))
					if sh_a > 0 {res = cpu_premul_argb_over(res, multiply(sh_argb, u32(math.round(sh_a * 255.0))))}
				}
				if (og_argb >> 24) != 0 && og_rad > 0 {
					t := clamp(1.0 - max(d, f32(0)) / og_rad, f32(0), f32(1))
					ga := t * t * (1.0 - clamp(0.5 - d, f32(0), f32(1)))
					if ga > 0 {res = cpu_premul_argb_over(res, multiply(og_argb, u32(math.round(ga * 255.0))))}
				}
				fill_cov := clamp(0.5 - d, f32(0), f32(1))
				if fill_cov > 0 {
					fc := has_fill_grad ? cpu_sample_gradient_at(&fill_grad, f64(fx), f64(fy)) : fill_argb
					if (fc >> 24) != 0 {
						res = cpu_premul_argb_over(res, multiply(fc, u32(math.round(fill_cov * 255.0))))
					}
					if (ig_argb >> 24) != 0 && ig_rad > 0 {
						t := clamp(1.0 - max(-d, f32(0)) / ig_rad, f32(0), f32(1))
						iga := t * t * fill_cov
						if iga > 0 {res = cpu_premul_argb_over(res, multiply(ig_argb, u32(math.round(iga * 255.0))))}
					}
				}
				if out_w > 0 {
					d_out := abs(d + out_off) - out_w * 0.5
					ocov := clamp(0.5 - d_out, f32(0), f32(1))
					if ocov > 0 {
						oc := has_out_grad ? cpu_sample_gradient_at(&out_grad, f64(fx), f64(fy)) : out_argb
						if (oc >> 24) != 0 {
							res = cpu_premul_argb_over(res, multiply(oc, u32(math.round(ocov * 255.0))))
						}
					}
				}
				if res != 0 {
					if span.alpha != 255 {res = multiply(res, span.alpha)}
					dst_row[col] = cpu_premul_argb_over(dst_row[col], res)
				}
			}
		}
	}
}
