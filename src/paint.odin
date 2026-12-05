#+private
package sati

import "core:math"

Clip_Rect :: struct {
	left, top, right, bottom: f32,
}

Paint_Color :: struct {
	solid:    RGBA,
	gradient: u32,
}

Paint_Gradient :: struct {
	value:  Gradient,
	bounds: Bounds,
}

Paint_Shadow :: struct {
	color:        Paint_Color,
	offset:       [2]f32,
	blur, spread: f32,
	inset:        bool,
}

Paint_Rect :: struct {
	fill: Paint_Color,
}

Paint_Text :: struct {
	run:   Text_Run,
	color: Paint_Color,
}

Paint_Image :: struct {
	handle: Image_Handle,
	uv:     [4]f32,
}

Paint_Border :: struct {
	inset: f32,
	width: Insets,
	color: Paint_Color,
}

Paint_Line :: struct {
	a, b:      [2]f32,
	thickness: f32,
	round_cap: bool,
	color:     Paint_Color,
}

Paint_Polyline :: struct {
	start, count: u32,
	thickness:    f32,
	color:        Paint_Color,
}

Paint_Triangle :: struct {
	p0, p1, p2:    [2]f32,
	stroke_width:  f32,
	corner_radius: f32,
	color:         Paint_Color,
}

Paint_Arc :: struct {
	center:                   [2]f32,
	radius:                   f32,
	start_angle, sweep_angle: f32,
	thickness:                f32,
	color:                    Paint_Color,
}

Paint_Data :: union {
	Paint_Rect,
	Paint_Text,
	Paint_Image,
	Paint_Shadow,
	Paint_Border,
	Paint_Line,
	Paint_Polyline,
	Paint_Triangle,
	Paint_Arc,
}

Render_Command :: struct {
	bounds:        Bounds,
	radii:         Corner_Radius,
	clip:          Clip_Rect,
	overlay:       [4]f32,
	overlay_index: u32,
	data:          Paint_Data,
}

Paint_Overlay_Node :: struct {
	parent:   u32,
	gradient: u32,
	tint:     [4]f32,
}

Paint_Frame :: struct {
	commands:        [dynamic]Render_Command,
	gradients:       [dynamic]Paint_Gradient,
	overlay_nodes:   [dynamic]Paint_Overlay_Node,
	polyline_points: [dynamic][2]f32,
	viewport:        [2]f32,
	pixel_density:   f32,
	clear_color:     RGBA,
}

Paint_Scratch :: struct {
	clip_rects:    [dynamic]Clip_Rect,
	overlay_stack: [dynamic]Paint_Overlay_State,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}

@(private)
Paint_Overlay_State :: struct {
	value: [4]f32,
	index: u32,
	end:   int,
}

@(private)
Paint_Build :: struct {
	frame:   ^Paint_Frame,
	scratch: ^Paint_Scratch,
	clip:    Clip_Rect,
	overlay: Paint_Overlay_State,
	failed:  bool,
}

@(private)
paint_clip_rect :: proc(box: Bounds, axes: Clip_Config, viewport: Clip_Rect) -> Clip_Rect {
	rect := Clip_Rect{
		left = box.x, top = box.y,
		right = box.x + box.width, bottom = box.y + box.height,
	}
	if !axes.horizontal {
		rect.left, rect.right = viewport.left, viewport.right
	}
	if !axes.vertical {
		rect.top, rect.bottom = viewport.top, viewport.bottom
	}
	return rect
}

@(private)
is_finite_f32 :: proc(value: f32) -> bool {
	return !math.is_nan(value) && !math.is_inf(value)
}

@(private)
is_finite_vec2 :: proc(point: [2]f32) -> bool {
	return is_finite_f32(point.x) && is_finite_f32(point.y)
}

@(private)
is_finite_bounds :: proc(box: Bounds) -> bool {
	return is_finite_f32(box.x) && is_finite_f32(box.y) &&
		is_finite_f32(box.width) && is_finite_f32(box.height) &&
		is_finite_f32(box.x + box.width) && is_finite_f32(box.y + box.height)
}

@(private)
is_finite_clip :: proc(clip: Clip_Rect) -> bool {
	return is_finite_f32(clip.left) && is_finite_f32(clip.top) &&
		is_finite_f32(clip.right) && is_finite_f32(clip.bottom)
}

@(private)
clip_rect_empty :: proc(clip: Clip_Rect) -> bool {
	return !is_finite_clip(clip) || !(clip.right > clip.left && clip.bottom > clip.top)
}

@(private)
clip_intersects_bounds :: proc(clip: Clip_Rect, box: Bounds) -> bool {
	return is_finite_clip(clip) && is_finite_bounds(box) &&
		box.width > 0 && box.height > 0 &&
		box.x < clip.right && box.x + box.width > clip.left &&
		box.y < clip.bottom && box.y + box.height > clip.top
}

@(private)
paint_color :: proc(build: ^Paint_Build, color: Color, bounds: Bounds) -> Paint_Color {
	if !validate_color(color) {
		if !build.failed {log_error("Paint: invalid color", "frame discarded", "check gradient stops and RGBA values")}
		build.failed = true
		return {}
	}
	switch value in color {
	case RGBA:
		return {solid = value}
	case Gradient:
		if value.kind == .None {return {}}
		frame := build.frame
		if u64(len(frame.gradients)) == u64(max(u32)) {
			log_error("Paint: gradient index exceeds its representation", "frame rejected", "")
			build.failed = true
			return {}
		}
		if _, error := append(&frame.gradients, Paint_Gradient{value, bounds}); error != nil {
			log_error("Paint: could not allocate gradient paint", "frame rejected", "")
			build.failed = true
			return {}
		}
		return {gradient = u32(len(frame.gradients))}
	}
	return {}
}

paint_color_visible :: proc(color: Paint_Color) -> bool {
	return color.gradient != 0 || color.solid.a > 0
}

@(private)
paint_append :: proc(build: ^Paint_Build, command: Render_Command) -> bool {
	frame := build.frame
	if build.failed {return false}
	resolved := command
	resolved.clip = build.clip
	resolved.overlay = build.overlay.value
	resolved.overlay_index = build.overlay.index
	if _, error := append(&frame.commands, resolved); error != nil {
		log_error("Paint: could not allocate a paint command", "frame rejected", "")
		return false
	}
	return true
}

@(private)
paint_overlay_node :: proc(build: ^Paint_Build, node: Paint_Overlay_Node) -> (u32, bool) {
	frame := build.frame
	if u64(len(frame.overlay_nodes)) == u64(max(u32)) {
		log_error("Paint: overlay index exceeds its representation", "frame rejected", "")
		return 0, false
	}
	if _, error := append(&frame.overlay_nodes, node); error != nil {
		log_error("Paint: could not allocate overlay paint", "frame rejected", "")
		return 0, false
	}
	return u32(len(frame.overlay_nodes)), true
}

@(private)
paint_overlay_start :: proc(build: ^Paint_Build, color: Color, bounds: Bounds, subtree_end: int) -> bool {
	if solid, is_solid := color.(RGBA); is_solid && !validate_rgba(solid) {
		log_error("Paint: invalid overlay color", "frame discarded", "use linear RGBA channels from 0 to 1")
		return false
	}
	stack := &build.overlay
	if _, error := append(&build.scratch.overlay_stack, stack^); error != nil {
		log_error("Paint: could not allocate an overlay scope", "frame rejected", "")
		return false
	}
	stack.end = subtree_end
	switch value in color {
	case RGBA:
		tint := color_premultiply(value)
		if stack.index == 0 {
			keep := 1 - tint.a
			stack.value.rgb = stack.value.rgb * keep + tint.rgb
			stack.value.a *= keep
			return true
		}
		node, ok := paint_overlay_node(build, {
			parent = stack.index,
			tint   = tint,
		})
		if !ok {return false}
		stack.index = node
	case Gradient:
		gradient := paint_color(build, value, bounds).gradient
		if gradient == 0 {return !build.failed}
		node, ok := paint_overlay_node(build, {
			parent   = stack.index,
			gradient = gradient,
		})
		if !ok {return false}
		stack.index = node
	}
	return true
}

@(private)
cover_image_uv :: proc(element: ^Element, width, height: f32, box: Bounds) -> [4]f32 {
	if width <= 0 || height <= 0 || box.width <= 0 || box.height <= 0 {
		return {0, 0, 1, 1}
	}
	scale := max(box.width / width, box.height / height)
	zoom := max(element.image_zoom, 1)
	crop_width := min(box.width / (scale * zoom), width)
	crop_height := min(box.height / (scale * zoom), height)
	left := clamp(element.image_focus.x, 0, 1) * (width - crop_width)
	top := clamp(element.image_focus.y, 0, 1) * (height - crop_height)
	return {left / width, top / height, (left + crop_width) / width, (top + crop_height) / height}
}

@(private)
render_command :: proc(box: Bounds, radii: Corner_Radius, data: Paint_Data) -> Render_Command {
	return {
		bounds = box,
		radii  = radii,
		data   = data,
	}
}

@(private)
emit_box_shadows :: proc(build: ^Paint_Build, element: ^Element, box: Bounds, inset: bool) -> bool {
	for shadow_index := len(element.shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
		shadow := element.shadows[shadow_index]
		if shadow.inset != inset {continue}
		if !is_finite_vec2(shadow.offset) || !is_finite_f32(shadow.blur) || !is_finite_f32(shadow.spread) {continue}
		if inset {
			if !clip_intersects_bounds(build.clip, box) {continue}
		} else {
			spread := shadow.spread
			pad := 1.5 * max(shadow.blur, 0) + 1
			shadow_box := Bounds{
				box.x + shadow.offset.x - spread - pad,
				box.y + shadow.offset.y - spread - pad,
				box.width + 2 * (spread + pad),
				box.height + 2 * (spread + pad),
			}
			if !clip_intersects_bounds(build.clip, shadow_box) {continue}
		}
		if !paint_append(build, render_command(box, element.radii,
			Paint_Shadow{
				color = paint_color(build, shadow.color, {
					box.x + shadow.offset.x + (shadow.inset ? shadow.spread : -shadow.spread),
					box.y + shadow.offset.y + (shadow.inset ? shadow.spread : -shadow.spread),
					max(box.width + (shadow.inset ? -2 : 2) * shadow.spread, 0),
					max(box.height + (shadow.inset ? -2 : 2) * shadow.spread, 0),
				}),
				offset = shadow.offset,
				blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
			})) {
			return false
		}
	}
	return true
}

@(private)
emit_box_image :: proc(build: ^Paint_Build, images: ^Images, element: ^Element, box: Bounds) -> bool {
	if element.image == INVALID_IMAGE_HANDLE {return true}
	if images == nil {
		log_error("Paint: missing image registry", "frame rejected", "")
		return false
	}
	entry := image_entry(images, element.image)
	if entry == nil {
		log_error("Paint: invalid image handle", "frame rejected", "")
		return false
	}
	if entry.status != .Ready || !clip_intersects_bounds(build.clip, box) {return true}
	uv := [4]f32{0, 0, 1, 1}
	if element.image_fit == .Cover {
		uv = cover_image_uv(element, f32(entry.width), f32(entry.height), box)
	}
	return paint_append(build, render_command(box, element.radii, Paint_Image{handle = element.image, uv = uv}))
}

@(private)
emit_box_commands :: proc(build: ^Paint_Build, images: ^Images, element: ^Element, box: Bounds) -> bool {
	if !emit_box_shadows(build, element, box, false) {return false}
	if element.color != nil && clip_intersects_bounds(build.clip, box) {
		fill := paint_color(build, element.color, box)
		if build.failed || (paint_color_visible(fill) &&
		   !paint_append(build, render_command(box, element.radii, Paint_Rect{fill = fill}))) {
			return false
		}
	}
	if !emit_box_image(build, images, element, box) {return false}
	if !emit_box_shadows(build, element, box, true) {return false}
	for ring in element.borders {
		if !is_finite_f32(ring.inset) || !is_finite_f32(ring.width.left) ||
		   !is_finite_f32(ring.width.top) || !is_finite_f32(ring.width.right) ||
		   !is_finite_f32(ring.width.bottom) {continue}
		outset := max(-ring.inset, 0)
		border_box := Bounds{
			box.x - outset,
			box.y - outset,
			box.width + 2 * outset,
			box.height + 2 * outset,
		}
		if !clip_intersects_bounds(build.clip, border_box) {continue}
		if !paint_append(build, render_command(box, element.radii,
			Paint_Border{
				inset = ring.inset,
				width = ring.width,
				color = paint_color(build, ring.color, box),
			})) {
			return false
		}
	}
	for item in element.shapes {
		if item.layer != .Background {continue}
		if !emit_box_shape(build, box, item.shape) {return false}
	}
	return true
}

@(private)
emit_box_foreground_shapes :: proc(build: ^Paint_Build, element: ^Element, box: Bounds) -> bool {
	for item in element.shapes {
		if item.layer != .Foreground {continue}
		if !emit_box_shape(build, box, item.shape) {return false}
	}
	return true
}

@(private)
resolve_shape_point :: proc(box: Bounds, point: [2]f32, space: Shape_Space) -> [2]f32 {
	if space == .Normalized {
		return {box.x + point.x * box.width, box.y + point.y * box.height}
	}
	return {box.x + point.x, box.y + point.y}
}

@(private)
emit_box_shape :: proc(build: ^Paint_Build, box: Bounds, shape: Shape) -> bool {
	if !is_finite_bounds(box) || !(box.width > 0 && box.height > 0) {return true}
	switch item in shape {
	case Shape_Rect:
		if !is_finite_bounds(item.bounds) || !(item.bounds.width > 0 && item.bounds.height > 0) {return true}
		resolved := item.bounds
		if item.space == .Normalized {
			resolved = {
				box.x + resolved.x * box.width,
				box.y + resolved.y * box.height,
				resolved.width * box.width,
				resolved.height * box.height,
			}
		} else {
			resolved.x += box.x
			resolved.y += box.y
		}
		if !clip_intersects_bounds(build.clip, resolved) {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !paint_color_visible(color) {return true}
		return paint_append(build, render_command(resolved, item.radii, Paint_Rect{fill = color}))

	case Shape_Line:
		if !is_finite_f32(item.thickness) || !(item.thickness > 0) ||
		   !is_finite_vec2(item.a) || !is_finite_vec2(item.b) {return true}
		pa := resolve_shape_point(box, item.a, item.space)
		pb := resolve_shape_point(box, item.b, item.space)
		if !is_finite_vec2(pa) || !is_finite_vec2(pb) {return true}
		pad := item.thickness * 0.5 + 1
		line_box := Bounds{
			min(pa.x, pb.x) - pad,
			min(pa.y, pb.y) - pad,
			abs(pb.x - pa.x) + 2 * pad,
			abs(pb.y - pa.y) + 2 * pad,
		}
		if !clip_intersects_bounds(build.clip, line_box) {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !paint_color_visible(color) {return true}
		return paint_append(build, render_command(box, {}, Paint_Line{
			a         = pa,
			b         = pb,
			thickness = item.thickness,
			round_cap = item.round_cap,
			color     = color,
		}))

	case Shape_Polyline:
		if !is_finite_f32(item.thickness) || !(item.thickness > 0) || len(item.points) < 2 {return true}
		min_pt := resolve_shape_point(box, item.points[0], item.space)
		if !is_finite_vec2(min_pt) {return true}
		max_pt := min_pt
		for pt in item.points[1:] {
			rp := resolve_shape_point(box, pt, item.space)
			if !is_finite_vec2(rp) {return true}
			min_pt.x = min(min_pt.x, rp.x)
			min_pt.y = min(min_pt.y, rp.y)
			max_pt.x = max(max_pt.x, rp.x)
			max_pt.y = max(max_pt.y, rp.y)
		}
		pad := item.thickness * 0.5 + 1
		poly_box := Bounds{
			min_pt.x - pad,
			min_pt.y - pad,
			(max_pt.x - min_pt.x) + 2 * pad,
			(max_pt.y - min_pt.y) + 2 * pad,
		}
		if !clip_intersects_bounds(build.clip, poly_box) {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !paint_color_visible(color) {return true}
		if u64(len(build.frame.polyline_points)) + u64(len(item.points)) > u64(max(u32)) {
			log_error("Paint: polyline point buffer exceeds its representation", "frame rejected", "")
			return false
		}
		start := u32(len(build.frame.polyline_points))
		for pt in item.points {
			if _, err := append(&build.frame.polyline_points, resolve_shape_point(box, pt, item.space)); err != nil {
				log_error("Paint: could not allocate polyline points", "frame rejected", "")
				return false
			}
		}
		return paint_append(build, render_command(box, {}, Paint_Polyline{
			start     = start,
			count     = u32(len(item.points)),
			thickness = item.thickness,
			color     = color,
		}))

	case Shape_Triangle:
		if !is_finite_vec2(item.p0) || !is_finite_vec2(item.p1) || !is_finite_vec2(item.p2) ||
		   !is_finite_f32(item.stroke_width) || !is_finite_f32(item.corner_radius) {return true}
		p0 := resolve_shape_point(box, item.p0, item.space)
		p1 := resolve_shape_point(box, item.p1, item.space)
		p2 := resolve_shape_point(box, item.p2, item.space)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return true}
		min_x := min(p0.x, min(p1.x, p2.x))
		min_y := min(p0.y, min(p1.y, p2.y))
		max_x := max(p0.x, max(p1.x, p2.x))
		max_y := max(p0.y, max(p1.y, p2.y))
		pad := max(item.stroke_width, 0) * 0.5 + max(item.corner_radius, 0) + 1
		tri_box := Bounds{min_x - pad, min_y - pad, (max_x - min_x) + 2 * pad, (max_y - min_y) + 2 * pad}
		if !clip_intersects_bounds(build.clip, tri_box) {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !paint_color_visible(color) {return true}
		return paint_append(build, render_command(box, {}, Paint_Triangle{
			p0            = p0,
			p1            = p1,
			p2            = p2,
			stroke_width  = item.stroke_width,
			corner_radius = item.corner_radius,
			color         = color,
		}))

	case Shape_Arc:
		if !is_finite_f32(item.thickness) || !(item.thickness > 0) ||
		   !is_finite_f32(item.start_angle) || !is_finite_f32(item.sweep_angle) ||
		   !is_finite_vec2(item.center) || !is_finite_f32(item.radius) {return true}
		radius := item.space == .Normalized ? item.radius * min(box.width, box.height) : item.radius
		if !is_finite_f32(radius) || !(radius > 0) {return true}
		center := resolve_shape_point(box, item.center, item.space)
		if !is_finite_vec2(center) {return true}
		pad := item.thickness * 0.5 + 1
		arc_box := Bounds{center.x - radius - pad, center.y - radius - pad, 2 * (radius + pad), 2 * (radius + pad)}
		if !clip_intersects_bounds(build.clip, arc_box) {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !paint_color_visible(color) {return true}
		return paint_append(build, render_command(box, {}, Paint_Arc{
			center      = center,
			radius      = radius,
			start_angle = item.start_angle,
			sweep_angle = item.sweep_angle,
			thickness   = item.thickness,
			color       = color,
		}))
	}
	return true
}

build_paint_frame :: proc(
	layout: ^Element_Frame,
	images: ^Images,
	clear_color: RGBA,
	out: ^Paint_Frame,
	scratch: ^Paint_Scratch,
) -> (built: bool) {
	if layout == nil || out == nil || scratch == nil {return false}
	clear(&out.commands)
	clear(&out.gradients)
	clear(&out.overlay_nodes)
	clear(&out.polyline_points)
	clear(&scratch.overlay_stack)
	defer clear(&scratch.overlay_stack)
	out.viewport = layout.viewport
	out.pixel_density = layout.pixel_density
	out.clear_color = clear_color
	viewport := Clip_Rect{0, 0, layout.viewport.x, layout.viewport.y}
	clip_count := max(len(layout.clips), 1)
	if resize(&scratch.clip_rects, clip_count) != nil {return false}
	scratch.clip_rects[0] = viewport
	for index in 1 ..< len(layout.clips) {
		clip := &layout.clips[index]
		if !is_finite_bounds(clip.bounds) {
			scratch.clip_rects[index] = {}
			continue
		}
		next := paint_clip_rect(clip.bounds, clip.axes, viewport)
		outer := scratch.clip_rects[clip.parent_index]
		scratch.clip_rects[index] = {
			max(next.left, outer.left), max(next.top, outer.top),
			min(next.right, outer.right), min(next.bottom, outer.bottom),
		}
	}
	defer if !built {clear(&out.commands)}
	build := Paint_Build{
		frame = out, scratch = scratch, clip = viewport, overlay = {value = PAINT_OVERLAY_NONE},
	}
	for order_index := 0; order_index < len(layout.order); {
		for len(scratch.overlay_stack) != 0 && order_index >= build.overlay.end {
			build.overlay = pop(&scratch.overlay_stack)
		}
		index := layout.order[order_index]
		element := &layout.elements[index]
		if int(element.parent_clip) >= len(scratch.clip_rects) {return false}
		build.clip = scratch.clip_rects[element.parent_clip]
		bounds := frame_element_bounds(element)
		skip_subtree := element.clip_index != element.parent_clip &&
			int(element.clip_index) < len(scratch.clip_rects) &&
			clip_rect_empty(scratch.clip_rects[element.clip_index]) &&
			element.subtree_end > order_index
		if !clip_rect_empty(build.clip) {
			if element.overlay_color != nil &&
			   !paint_overlay_start(&build, element.overlay_color, bounds, element.subtree_end) {return false}
			if !emit_box_commands(&build, images, element, bounds) {return false}
			if text := element.text; text != nil {
				color := paint_color(&build, text.config.color, bounds)
				if build.failed {return false}
				y := bounds.y + text.offset.y
				for run in text.lines {
					height := text_line_height(text, run)
					x := bounds.x + text.offset.x
					switch text.config.alignment {
					case .Left:
					case .Center: x += (bounds.width - run.width) / 2
					case .Right: x += bounds.width - run.width
					}
					line_bounds := Bounds{x, y + (height - run.height) / 2, run.width, run.height}
					if len(run.glyphs) != 0 && paint_color_visible(color) &&
					   clip_intersects_bounds(build.clip, line_bounds) &&
					   !paint_append(&build, render_command(
							line_bounds, {},
							Paint_Text{run = run, color = color},
						)) {return false}
					y += height
				}
			}
			if !emit_box_foreground_shapes(&build, element, bounds) {return false}
		}
		if skip_subtree {
			order_index = element.subtree_end
		} else {
			order_index += 1
		}
	}
	return !build.failed
}
