package renderer

import "core:math"
import "core:slice"

// Shared Qt-grade vector path conversion & rasterization used by both CPU_Renderer and VK_Painter.

@(private)
path_verbs_to_elements :: proc(
	verbs: []Path_Verb,
	ox, oy, scale: f64,
	allocator := context.temp_allocator,
) -> (elems: []Path_Element, bbox: Rect) {
	if len(verbs) == 0 {return nil, {}}
	out := make([]Path_Element, len(verbs), allocator)
	min_x, min_y := max(f64), max(f64)
	max_x, max_y := -max(f64), -max(f64)
	any_pt := false

	track := proc(pt: Point, min_x, min_y, max_x, max_y: ^f64, any_pt: ^bool) {
		min_x^ = min(min_x^, pt.x)
		min_y^ = min(min_y^, pt.y)
		max_x^ = max(max_x^, pt.x)
		max_y^ = max(max_y^, pt.y)
		any_pt^ = true
	}

	for v, i in verbs {
		switch v.kind {
		case .Move_To:
			pt := Point{(f64(v.p0.x) - ox) * scale, (f64(v.p0.y) - oy) * scale}
			out[i] = Move_To{pt}
			track(pt, &min_x, &min_y, &max_x, &max_y, &any_pt)
		case .Line_To:
			pt := Point{(f64(v.p0.x) - ox) * scale, (f64(v.p0.y) - oy) * scale}
			out[i] = Line_To{pt}
			track(pt, &min_x, &min_y, &max_x, &max_y, &any_pt)
		case .Cubic_To:
			p0 := Point{(f64(v.p0.x) - ox) * scale, (f64(v.p0.y) - oy) * scale}
			p1 := Point{(f64(v.p1.x) - ox) * scale, (f64(v.p1.y) - oy) * scale}
			p2 := Point{(f64(v.p2.x) - ox) * scale, (f64(v.p2.y) - oy) * scale}
			out[i] = Cubic_To{p0, p1, p2}
			track(p0, &min_x, &min_y, &max_x, &max_y, &any_pt)
			track(p1, &min_x, &min_y, &max_x, &max_y, &any_pt)
			track(p2, &min_x, &min_y, &max_x, &max_y, &any_pt)
		case .Close:
			out[i] = Close_Path{}
		}
	}
	if !any_pt {return out, {}}
	return out, Rect{min_x, min_y, max_x - min_x, max_y - min_y}
}

@(private)
path_fill_rule_to_cpu :: proc(rule: Path_Fill_Rule) -> Fill_Rule {
	return rule == .Even_Odd ? .Odd_Even : .Winding
}

@(private)
path_stroke_to_cpu :: proc(st: Path_Stroke, scale: f64, dash_buf: ^[2]f64) -> Stroke {
	cap: Line_Cap = .Flat
	switch st.cap {
	case .Flat:   cap = .Flat
	case .Square: cap = .Square
	case .Round:  cap = .Round
	}
	join: Line_Join = .Miter
	switch st.join {
	case .Miter: join = .Miter
	case .Bevel: join = .Bevel
	case .Round: join = .Round
	}
	w := max(f64(st.width) * scale, 0.5)
	ml := st.miter_limit > 0 ? f64(st.miter_limit) : 4.0
	dashes: []f64
	if st.dash_len > 0 {
		gap := st.gap_len > 0 ? st.gap_len : st.dash_len
		// cpu.odin Stroke dashes are in units of stroke width.
		dash_buf[0] = max(f64(st.dash_len) / max(f64(st.width), 0.5), 0.1)
		dash_buf[1] = max(f64(gap) / max(f64(st.width), 0.5), 0.1)
		dashes = dash_buf[:]
	}
	return Stroke{
		width       = w,
		cap         = cap,
		join        = join,
		miter_limit = ml,
		dashes      = dashes,
		dash_offset = f64(st.dash_offset) / max(f64(st.width), 0.5),
	}
}

when ODIN_OS == .Linux || ODIN_OS == .Windows {
// Rasterize a Paint_Path into a tight premultiplied RGBA8 bitmap (for Vulkan GPU texture caching).
// Returns pixel rect in device space and premultiplied RGBA8 slice allocated in `allocator`.
@(private)
rasterize_path_rgba8 :: proc(
	frame: ^Paint_Frame,
	cmd: Render_Command,
	d: Paint_Path,
	scale: f64,
	allocator := context.temp_allocator,
) -> (pixels: []u8, dst_rect: VK_FRect, ok: bool) {
	start := int(d.start)
	end := min(len(frame.path_verbs), start + int(d.count))
	if start >= end {return nil, {}, false}
	verbs := frame.path_verbs[start:end]

	// Compute bounds in scaled device coordinates (relative to origin 0, 0).
	_, raw_bbox := path_verbs_to_elements(verbs, 0, 0, scale, context.temp_allocator)
	pad := d.is_stroke ? math.ceil(f64(d.stroke.width) * scale * 0.5) + 2.0 : 2.0
	x0 := math.floor(raw_bbox.x - pad)
	y0 := math.floor(raw_bbox.y - pad)
	x1 := math.ceil(raw_bbox.x + raw_bbox.width + pad)
	y1 := math.ceil(raw_bbox.y + raw_bbox.height + pad)
	w := int(x1 - x0)
	h := int(y1 - y0)
	if w <= 0 || h <= 0 || w > 4096 || h > 4096 {return nil, {}, false}

	// Re-shift verbs into the tight [0..w, 0..h] local buffer space.
	local_elems, _ := path_verbs_to_elements(verbs, x0 / scale, y0 / scale, scale, context.temp_allocator)

	argb := make([]u32, w * h, context.temp_allocator)
	slice.fill(argb, 0)
	target := Target{argb, w, h, w}
	clip := target_clip(target)

	scratch := init_scratch(context.temp_allocator)
	grad: Raster_Gradient
	is_grad := resolve_paint_gradient(frame, d.color, cmd.overlay_index, x0 / scale, y0 / scale, scale, &grad)
	brush := Brush{rgba_to_argb(apply_overlay_rgba(frame, cmd.overlay_index, d.color.solid)), .Source_Over}

	if d.is_stroke {
		dash_buf: [2]f64
		st := path_stroke_to_cpu(d.stroke, scale, &dash_buf)
		_ = stroke_path(target, &scratch, local_elems, st, brush, clip, true, nil)
	} else if is_grad {
		_ = fill_path_gradient(target, &scratch, local_elems, &grad, path_fill_rule_to_cpu(d.fill_rule), clip, true, nil)
	} else {
		_ = fill_path(target, &scratch, local_elems, brush, path_fill_rule_to_cpu(d.fill_rule), clip, true, nil)
	}

	// Convert premultiplied ARGB32 -> premultiplied RGBA8 for Vulkan upload.
	rgba := make([]u8, w * h * 4, allocator)
	for px, i in argb {
		off := i * 4
		rgba[off + 0] = u8((px >> 16) & 0xFF)
		rgba[off + 1] = u8((px >> 8) & 0xFF)
		rgba[off + 2] = u8(px & 0xFF)
		rgba[off + 3] = u8((px >> 24) & 0xFF)
	}
	return rgba, VK_FRect{f32(x0), f32(y0), f32(w), f32(h)}, true
}
}

@(private)
apply_layer_clip_path_cpu :: proc(
	r: ^CPU_Renderer,
	layer: ^Layer_Buffer,
	frame: ^Paint_Frame,
	pass: Paint_Layer_Pass,
	scale: f64,
) {
	start := int(pass.clip_path_start)
	end := min(len(frame.path_verbs), start + int(pass.clip_path_count))
	if start >= end || layer.width <= 0 || layer.height <= 0 {return}
	verbs := frame.path_verbs[start:end]
	elems, _ := path_verbs_to_elements(verbs, f64(pass.origin.x), f64(pass.origin.y), scale, context.temp_allocator)

	mask_buf := make([]u32, layer.width * layer.height, context.temp_allocator)
	slice.fill(mask_buf, 0)
	mask_target := Target{mask_buf, layer.width, layer.height, layer.width}
	_ = fill_path(mask_target, &r.scratch, elems, Brush{0xFFFFFFFF, .Source_Over}, path_fill_rule_to_cpu(pass.clip_path_rule), target_clip(mask_target), true, nil)

	for i in 0 ..< len(layer.pixels) {
		ma := mask_buf[i] >> 24
		if ma == 0 {
			layer.pixels[i] = 0
		} else if ma < 255 {
			layer.pixels[i] = multiply(layer.pixels[i], ma)
		}
	}
}
