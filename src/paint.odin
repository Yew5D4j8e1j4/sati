#+private
package sati

import render "renderer"
import "core:math"
import "core:mem"

SCROLL_TRACK_MAX :: 4
SCROLL_BAND_SIZE :: 64
SCROLL_BAND_MAX  :: 64

@(private)
Scroll_Track_Entry :: struct {
	id:          u64,
	offset:      [2]f32,
	blit_rect:   render.Clip_Rect,
	band_base:   i32,
	band_count:  u16,
	band_hashes: [SCROLL_BAND_MAX]u64,
	opaque_bg:   bool,
	valid:       bool,
}

@(private)
Scroll_Build_Record :: struct {
	id:                 u64,
	offset:             [2]f32,
	clip_rect:          render.Clip_Rect,
	raw_clip_rect:      render.Clip_Rect,
	clip_node:          u32,
	self_cmd_start:     int,
	children_cmd_start: int,
	children_cmd_end:   int,
	subtree_end:        int,
	sticky_bottom:      f32,
	closed:             bool,
}

Paint_Scratch :: struct {
	clip_rects:           [dynamic]render.Clip_Rect,
	clip_nodes:           [dynamic]u32,
	overlay_stack:        [dynamic]Paint_Overlay_State,
	prev_scrolls:         [SCROLL_TRACK_MAX]Scroll_Track_Entry,
	prev_scroll_count:    int,
	prev_viewport:        [2]f32,
	prev_origin:          [2]f32,
	prev_density:         f32,
	prev_clear_color:     RGBA,
	prev_opaque_backdrop: bool,
	prev_scroll_valid:    bool,
}

@(private)
Paint_Overlay_State :: struct {
	index: u32,
	end:   int,
}

@(private)
Shape_Group_Build :: struct {
	active:        bool,
	begin_cmd_idx: int,
	config:        Shape_Group_Config,
	member_count:  u32,
	union_bounds:  Bounds,
	has_bounds:    bool,
	max_smooth:    f32,
}

@(private)
Paint_Build :: struct {
	frame:           ^render.Paint_Frame,
	scratch:         ^Paint_Scratch,
	target_commands: ^[dynamic]render.Render_Command,
	clip:            render.Clip_Rect,
	clip_index:      u32,
	overlay:            Paint_Overlay_State,
	shape_group:        Shape_Group_Build,
	scrolls:            [SCROLL_TRACK_MAX]Scroll_Build_Record,
	scroll_count:       int,
	allow_capture_only: bool,
	failed:             bool,
}

@(private)
paint_clip_rect :: proc(box: Bounds, axes: Clip_Config, viewport: render.Clip_Rect) -> render.Clip_Rect {
	rect := render.Clip_Rect{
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
clip_intersects_bounds :: proc(clip: render.Clip_Rect, box: Bounds) -> bool {
	return render.is_finite_clip(clip) && render.is_finite_bounds(box) &&
		box.width > 0 && box.height > 0 &&
		box.x < clip.right && box.x + box.width > clip.left &&
		box.y < clip.bottom && box.y + box.height > clip.top
}

@(private)
paint_color :: proc(build: ^Paint_Build, color: Color, bounds: Bounds) -> render.Paint_Color {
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
		if _, error := append(&frame.gradients, render.Paint_Gradient{value, bounds}); error != nil {
			log_error("Paint: could not allocate gradient paint", "frame rejected", "")
			build.failed = true
			return {}
		}
		return {gradient = u32(len(frame.gradients))}
	}
	return {}
}

@(private)
paint_append :: proc(build: ^Paint_Build, command: render.Render_Command) -> bool {
	frame := build.frame
	if build.failed {return false}
	resolved := command
	resolved.clip = build.clip
	resolved.clip_index = build.clip_index
	resolved.overlay_index = build.overlay.index
	target := build.target_commands != nil ? build.target_commands : &frame.commands
	if _, error := append(target, resolved); error != nil {
		log_error("Paint: could not allocate a paint command", "frame rejected", "")
		return false
	}
	return true
}

@(private)
paint_overlay_node :: proc(build: ^Paint_Build, node: render.Paint_Overlay_Node) -> (u32, bool) {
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
	if !validate_color(color) {
		log_error("Paint: invalid overlay color", "frame discarded", "use valid RGBA or gradient stops")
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
		tint := render.color_premultiply(value)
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
paint_color_rgba :: proc(build: ^Paint_Build, color: Color) -> RGBA {
	if color == nil {return {}}
	if !validate_color(color) {
		if !build.failed {log_error("Paint: invalid color", "frame discarded", "check RGBA channels")}
		build.failed = true
		return {}
	}
	switch value in color {
	case RGBA:
		return value
	case Gradient:
		if len(value.stops) > 0 {return value.stops[0].color}
	}
	return {}
}

@(private)
bounds_union :: proc(a, b: Bounds) -> Bounds {
	min_x := min(a.x, b.x)
	min_y := min(a.y, b.y)
	max_x := max(a.x + a.width, b.x + b.width)
	max_y := max(a.y + a.height, b.y + b.height)
	return {min_x, min_y, max_x - min_x, max_y - min_y}
}

@(private)
cmd_visual_bounds :: proc(cmd: render.Render_Command) -> Bounds {
	#partial switch data in cmd.data {
	case render.Paint_Shadow:
		if data.inset {return cmd.bounds}
		pad := 1.5 * max(data.blur, 0) + max(data.spread, 0) + 1
		return {
			cmd.bounds.x + data.offset.x - pad,
			cmd.bounds.y + data.offset.y - pad,
			cmd.bounds.width + 2 * pad,
			cmd.bounds.height + 2 * pad,
		}
	case render.Paint_Border:
		outset := max(-data.inset, 0)
		if outset <= 0 {return cmd.bounds}
		return {
			cmd.bounds.x - outset,
			cmd.bounds.y - outset,
			cmd.bounds.width + 2 * outset,
			cmd.bounds.height + 2 * outset,
		}
	}
	return cmd.bounds
}

@(private)
shape_group_record_member :: proc(build: ^Paint_Build, member_bounds: Bounds, smooth_radius: f32) {
	sg := &build.shape_group
	sg.member_count += 1
	if is_finite_f32(smooth_radius) && smooth_radius > 0 {
		sg.max_smooth = max(sg.max_smooth, smooth_radius)
	}
	if !sg.has_bounds {
		sg.union_bounds = member_bounds
		sg.has_bounds = true
	} else {
		sg.union_bounds = bounds_union(sg.union_bounds, member_bounds)
	}
}

@(private)
finish_shape_group :: proc(build: ^Paint_Build) -> bool {
	if !build.shape_group.active {return true}
	sg := build.shape_group
	build.shape_group = {}
	target := build.target_commands != nil ? build.target_commands : &build.frame.commands
	if sg.member_count == 0 || !sg.has_bounds {
		resize(target, sg.begin_cmd_idx)
		return true
	}
	cfg := sg.config
	outline_w := is_finite_f32(cfg.outline.width) ? max(cfg.outline.width, 0) : 0
	outline_off := is_finite_f32(cfg.outline.offset) ? cfg.outline.offset : 0
	outline_pad := outline_w > 0 ? max(outline_w * 0.5 + abs(outline_off), 0) + 1 : 0
	outer_glow_r := is_finite_f32(cfg.outer_glow.radius) ? max(cfg.outer_glow.radius, 0) : 0
	inner_glow_r := is_finite_f32(cfg.inner_glow.radius) ? max(cfg.inner_glow.radius, 0) : 0
	sh_off_x := is_finite_f32(cfg.shadow.offset.x) ? cfg.shadow.offset.x : 0
	sh_off_y := is_finite_f32(cfg.shadow.offset.y) ? cfg.shadow.offset.y : 0
	sh_blur := is_finite_f32(cfg.shadow.blur) ? max(cfg.shadow.blur, 0) : 0
	sh_spread := is_finite_f32(cfg.shadow.spread) ? cfg.shadow.spread : 0
	sh_pad := 1.5 * sh_blur + max(sh_spread, 0) + 1
	smooth_pad := sg.max_smooth
	base := sg.union_bounds
	extra_pad := max(outline_pad, outer_glow_r + 1) + smooth_pad
	min_x := min(base.x - extra_pad, base.x + sh_off_x - sh_pad - smooth_pad)
	min_y := min(base.y - extra_pad, base.y + sh_off_y - sh_pad - smooth_pad)
	max_x := max(base.x + base.width + extra_pad, base.x + base.width + sh_off_x + sh_pad + smooth_pad)
	max_y := max(base.y + base.height + extra_pad, base.y + base.height + sh_off_y + sh_pad + smooth_pad)
	group_box := Bounds{min_x, min_y, max_x - min_x, max_y - min_y}
	if !clip_intersects_bounds(build.clip, group_box) {
		resize(target, sg.begin_cmd_idx)
		return true
	}
	fill := paint_color(build, cfg.fill, base)
	outline_color := paint_color(build, cfg.outline.color, base)
	outer_glow_color := paint_color_rgba(build, cfg.outer_glow.color)
	inner_glow_color := paint_color_rgba(build, cfg.inner_glow.color)
	shadow_color := paint_color_rgba(build, cfg.shadow.color)
	if build.failed {return false}
	target[sg.begin_cmd_idx].bounds = group_box
	target[sg.begin_cmd_idx].data = render.Paint_Shape_Group_Begin{member_count = sg.member_count}
	return paint_append(build, render_command(group_box, {}, render.Paint_Shape_Group_End{
		member_count = sg.member_count,
		style        = {
			fill              = fill,
			outline_color     = outline_color,
			outline_width     = outline_w,
			outline_offset    = outline_off,
			outer_glow_color  = outer_glow_color,
			outer_glow_radius = outer_glow_r,
			inner_glow_color  = inner_glow_color,
			inner_glow_radius = inner_glow_r,
			shadow_color      = shadow_color,
			shadow_offset     = {sh_off_x, sh_off_y},
			shadow_blur       = sh_blur,
			shadow_spread     = sh_spread,
		},
	}))
}

@(private)
cover_image_uv :: proc(ex: ^Element_Extras, width, height: f32, box: Bounds) -> [4]f32 {
	if ex == nil || width <= 0 || height <= 0 || box.width <= 0 || box.height <= 0 {
		return {0, 0, 1, 1}
	}
	scale := max(box.width / width, box.height / height)
	zoom := max(ex.image_zoom, 1)
	crop_width := min(box.width / (scale * zoom), width)
	crop_height := min(box.height / (scale * zoom), height)
	left := clamp(ex.image_focus.x, 0, 1) * (width - crop_width)
	top := clamp(ex.image_focus.y, 0, 1) * (height - crop_height)
	return {left / width, top / height, (left + crop_width) / width, (top + crop_height) / height}
}

@(private)
render_command :: proc(box: Bounds, radii: Corner_Radius, data: render.Paint_Data) -> render.Render_Command {
	return {
		bounds = box,
		radii  = radii,
		data   = data,
	}
}

@(private)
emit_box_shadows :: proc(build: ^Paint_Build, layout: ^Element_Frame, element: ^Element, box: Bounds, inset: bool) -> bool {
	shadows := element_shadows(layout, element)
	if len(shadows) == 0 {return true}
	for shadow_index := len(shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
		shadow := shadows[shadow_index]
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
			render.Paint_Shadow{
				color = paint_color(build, packed_color_resolve(layout, shadow.color), {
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
emit_box_image :: proc(build: ^Paint_Build, images: ^Images, element: ^Element, ex: ^Element_Extras, box: Bounds) -> bool {
	if ex == nil || ex.image == INVALID_IMAGE_HANDLE {return true}
	if images == nil {
		log_error("Paint: missing image registry", "frame rejected", "")
		return false
	}
	entry := image_entry(images, ex.image)
	if entry == nil {
		log_error("Paint: invalid image handle", "frame rejected", "")
		return false
	}
	if entry.status != .Ready || !clip_intersects_bounds(build.clip, box) {return true}
	uv := [4]f32{0, 0, 1, 1}
	if ex.image_fit == .Cover {
		uv = cover_image_uv(ex, f32(entry.width), f32(entry.height), box)
	}
	return paint_append(build, render_command(box, element.radii, render.Paint_Image{handle = ex.image, uv = uv, revision = entry.revision}))
}

@(private)
emit_box_commands :: proc(build: ^Paint_Build, layout: ^Element_Frame, images: ^Images, element: ^Element, ex: ^Element_Extras, box: Bounds) -> bool {
	if !emit_box_shadows(build, layout, element, box, false) {return false}
	borders := element_borders(layout, element)
	elem_col := element_color(layout, element)
	if elem_col != nil && clip_intersects_bounds(build.clip, box) {
		fill := paint_color(build, elem_col, box)
		fill_inset: f32 = 0
		rounded := element.radii.top_left > 0 || element.radii.top_right > 0 ||
		           element.radii.bottom_right > 0 || element.radii.bottom_left > 0
		if rounded && box.width > 2 && box.height > 2 {
			for ring in borders {
				if ring.inset == 0 &&
				   ring.width.left >= 1 && ring.width.top >= 1 &&
				   ring.width.right >= 1 && ring.width.bottom >= 1 {
					if ring.color.gradient == 0 && ring.color.solid.a >= 0.99 {
						fill_inset = 0.5
						break
					}
				}
			}
		}
		if build.failed || (render.paint_color_visible(fill) &&
		   !paint_append(build, render_command(box, element.radii, render.Paint_Rect{fill = fill, inset = fill_inset}))) {
			return false
		}
	}
	if !emit_box_image(build, images, element, ex, box) {return false}
	if !emit_box_shadows(build, layout, element, box, true) {return false}
	for ring in borders {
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
			render.Paint_Border{
				inset = ring.inset,
				width = ring.width,
				color = paint_color(build, packed_color_resolve(layout, ring.color), box),
			})) {
			return false
		}
	}
	if ex != nil {
		for item in ex.shapes {
			if item.layer != .Background {continue}
			if !emit_box_shape(build, box, item.shape) {return false}
		}
	}
	if !finish_shape_group(build) {return false}
	return true
}

@(private)
emit_box_foreground_shapes :: proc(build: ^Paint_Build, ex: ^Element_Extras, box: Bounds) -> bool {
	if ex == nil {return true}
	for item in ex.shapes {
		if item.layer != .Foreground {continue}
		if !emit_box_shape(build, box, item.shape) {return false}
	}
	if !finish_shape_group(build) {return false}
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
prepare_shape_color :: proc(
	build: ^Paint_Build,
	shape_bounds: Bounds,
	box: Bounds,
	raw_color: Color,
	smooth_radius: f32,
) -> (color: render.Paint_Color, emit: bool, ok: bool) {
	if build.shape_group.active {
		shape_group_record_member(build, shape_bounds, smooth_radius)
		return {}, true, true
	}
	if !clip_intersects_bounds(build.clip, shape_bounds) {return {}, false, true}
	c := paint_color(build, raw_color, box)
	if build.failed {return {}, false, false}
	if !render.paint_color_visible(c) {return {}, false, true}
	return c, true, true
}

@(private)
emit_box_shape :: proc(build: ^Paint_Build, box: Bounds, shape: Shape) -> bool {
	if !render.is_finite_bounds(box) || !(box.width > 0 && box.height > 0) {return true}
	switch item in shape {
	case Shape_Group_Begin:
		if !finish_shape_group(build) {return false}
		target := build.target_commands != nil ? build.target_commands : &build.frame.commands
		begin_idx := len(target^)
		if !paint_append(build, render_command(box, {}, render.Paint_Shape_Group_Begin{})) {return false}
		build.shape_group = {
			active        = true,
			begin_cmd_idx = begin_idx,
			config        = item.config,
		}
		return true

	case Shape_Group_End:
		return finish_shape_group(build)

	case Shape_Rect:
		if !render.is_finite_bounds(item.bounds) || !(item.bounds.width > 0 && item.bounds.height > 0) {return true}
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
		color, emit, ok := prepare_shape_color(build, resolved, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		return paint_append(build, render_command(resolved, item.radii, render.Paint_Rect{
			fill          = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Circle:
		if !is_finite_vec2(item.center) || !is_finite_f32(item.radius) || !(item.radius > 0) ||
		   !is_finite_f32(item.stroke_width) {return true}
		radius := item.space == .Normalized ? item.radius * min(box.width, box.height) : item.radius
		if !is_finite_f32(radius) || !(radius > 0) {return true}
		center := resolve_shape_point(box, item.center, item.space)
		if !is_finite_vec2(center) {return true}
		pad := max(item.stroke_width, 0) * 0.5 + 1
		circle_box := Bounds{center.x - radius - pad, center.y - radius - pad, 2 * (radius + pad), 2 * (radius + pad)}
		color, emit, ok := prepare_shape_color(build, circle_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? circle_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Circle{
			center        = center,
			radius        = radius,
			stroke_width  = item.stroke_width,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Ring:
		if !is_finite_vec2(item.center) || !is_finite_f32(item.radius) || !(item.radius > 0) ||
		   !is_finite_f32(item.thickness) || !(item.thickness > 0) {return true}
		radius := item.space == .Normalized ? item.radius * min(box.width, box.height) : item.radius
		if !is_finite_f32(radius) || !(radius > 0) {return true}
		center := resolve_shape_point(box, item.center, item.space)
		if !is_finite_vec2(center) {return true}
		pad := item.thickness * 0.5 + 1
		ring_box := Bounds{center.x - radius - pad, center.y - radius - pad, 2 * (radius + pad), 2 * (radius + pad)}
		color, emit, ok := prepare_shape_color(build, ring_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? ring_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Ring{
			center        = center,
			radius        = radius,
			thickness     = item.thickness,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Diamond:
		if !is_finite_vec2(item.center) || !is_finite_vec2(item.half_size) ||
		   !(item.half_size.x > 0 && item.half_size.y > 0) ||
		   !is_finite_f32(item.corner_radius) || !is_finite_f32(item.stroke_width) {return true}
		center := resolve_shape_point(box, item.center, item.space)
		half_size := item.space == .Normalized ? [2]f32{item.half_size.x * box.width, item.half_size.y * box.height} : item.half_size
		if !is_finite_vec2(center) || !is_finite_vec2(half_size) || !(half_size.x > 0 && half_size.y > 0) {return true}
		pad := max(item.stroke_width, 0) * 0.5 + max(item.corner_radius, 0) + 1
		diamond_box := Bounds{center.x - half_size.x - pad, center.y - half_size.y - pad, 2 * (half_size.x + pad), 2 * (half_size.y + pad)}
		color, emit, ok := prepare_shape_color(build, diamond_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? diamond_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Diamond{
			center        = center,
			half_size     = half_size,
			corner_radius = item.corner_radius,
			stroke_width  = item.stroke_width,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Path:
		if len(item.verbs) == 0 {return true}
		color := paint_color(build, item.color, box)
		if build.failed {return false}
		if !render.paint_color_visible(color) {return true}
		start := u32(len(build.frame.path_verbs))
		for v in item.verbs {
			rv := v
			if v.kind != .Close {
				rv.p0 = resolve_shape_point(box, v.p0, item.space)
				if v.kind == .Cubic_To {
					rv.p1 = resolve_shape_point(box, v.p1, item.space)
					rv.p2 = resolve_shape_point(box, v.p2, item.space)
				}
			}
			if _, err := append(&build.frame.path_verbs, rv); err != nil {return false}
		}
		return paint_append(build, render_command(box, {}, render.Paint_Path{
			start     = start,
			count     = u32(len(build.frame.path_verbs)) - start,
			color     = color,
			fill_rule = item.fill_rule,
			is_stroke = item.is_stroke,
			stroke    = item.stroke,
		}))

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
		color, emit, ok := prepare_shape_color(build, line_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? line_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Line{
			a             = pa,
			b             = pb,
			thickness     = item.thickness,
			round_cap     = item.round_cap,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Polyline:
		if build.shape_group.active {return true}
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
		if !render.paint_color_visible(color) {return true}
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
		return paint_append(build, render_command(box, {}, render.Paint_Polyline{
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
		color, emit, ok := prepare_shape_color(build, tri_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? tri_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Triangle{
			p0            = p0,
			p1            = p1,
			p2            = p2,
			stroke_width  = item.stroke_width,
			corner_radius = item.corner_radius,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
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
		color, emit, ok := prepare_shape_color(build, arc_box, box, item.color, item.smooth_radius)
		if !ok || !emit {return ok}
		cmd_bounds := build.shape_group.active ? arc_box : box
		return paint_append(build, render_command(cmd_bounds, {}, render.Paint_Arc{
			center        = center,
			radius        = radius,
			start_angle   = item.start_angle,
			sweep_angle   = item.sweep_angle,
			thickness     = item.thickness,
			color         = color,
			op            = item.op,
			smooth_radius = item.smooth_radius,
		}))

	case Shape_Custom:
		if item.paint == nil {return true}
		canvas := Paint_Canvas{build = build, box = box, ok = true}
		item.paint(&canvas, box, item.data)
		return canvas.ok
	}
	return true
}

@(private)
canvas_rect :: proc(canvas: ^Paint_Canvas, bounds: Bounds, color: Color, radii: Corner_Radius = {}, space: Shape_Space = .Local) {
	if canvas == nil || !canvas.ok {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Rect{bounds = bounds, color = color, radii = radii, space = space})
}

@(private)
canvas_border :: proc(canvas: ^Paint_Canvas, bounds: Bounds, radii: Corner_Radius, border: Border) {
	if canvas == nil || !canvas.ok || !render.is_finite_bounds(bounds) || !(bounds.width > 0 && bounds.height > 0) {return}
	resolved := Bounds{canvas.box.x + bounds.x, canvas.box.y + bounds.y, bounds.width, bounds.height}
	if !clip_intersects_bounds(canvas.build.clip, resolved) {return}
	c := paint_color(canvas.build, border.color, resolved)
	if canvas.build.failed {canvas.ok = false; return}
	if !render.paint_color_visible(c) {return}
	canvas.ok = paint_append(canvas.build, render_command(resolved, radii, render.Paint_Border{
		inset = border.inset,
		width = border.width,
		color = c,
	}))
}

@(private)
canvas_line :: proc(canvas: ^Paint_Canvas, a, b: [2]f32, color: Color, thickness: f32 = 1, cap: bool = true, space: Shape_Space = .Local) {
	if canvas == nil || !canvas.ok {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Line{a = a, b = b, color = color, thickness = thickness, round_cap = cap, space = space})
}

@(private)
canvas_arc :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius, start_angle, sweep_angle: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local) {
	if canvas == nil || !canvas.ok {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Arc{center = center, radius = radius, start_angle = start_angle, sweep_angle = sweep_angle, color = color, thickness = thickness, space = space})
}

@(private)
canvas_circle :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius: f32, color: Color, stroke_width: f32 = 0, space: Shape_Space = .Local) {
	if canvas == nil || !canvas.ok {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Circle{center = center, radius = radius, color = color, stroke_width = stroke_width, space = space})
}

canvas_triangle :: proc(canvas: ^Paint_Canvas, p0, p1, p2: [2]f32, color: Color, stroke_width: f32 = 0, corner_radius: f32 = 0, space: Shape_Space = .Local) {
	if canvas == nil || !canvas.ok {return}
	canvas.ok = emit_box_shape(canvas.build, canvas.box, Shape_Triangle{p0 = p0, p1 = p1, p2 = p2, color = color, stroke_width = stroke_width, corner_radius = corner_radius, space = space})
}

@(private)
emit_element_visuals :: proc(
	build: ^Paint_Build,
	layout: ^Element_Frame,
	images: ^Images,
	element: ^Element,
	ex: ^Element_Extras,
	layout_bounds: Bounds,
) -> bool {
	bounds := layout_bounds
	placeholder_delta: f32
	if ex != nil {
		if canvas, is_text_canvas := ex.text_canvas.?; is_text_canvas {
			offset := text_canvas_offset(canvas, bounds)
			bounds.x += offset.x
			bounds.y += offset.y
			if width, placeholder := canvas.placeholder_width.?; placeholder {
				placeholder_delta = text_x_alignment(canvas.alignment, bounds.width, width) - offset.x
			}
		}
		if ex.backdrop_blur > 0 && bounds.width > 0 && bounds.height > 0 {
			if !paint_append(build, render_command(bounds, element.radii, render.Paint_Backdrop_Blur{radius = ex.backdrop_blur})) {
				return false
			}
		}
		if ex.shader != INVALID_SHADER_HANDLE && bounds.width > 0 && bounds.height > 0 {
			if !paint_append(build, render_command(bounds, element.radii, render.Paint_Shader{handle = ex.shader, uniforms = ex.shader_uniforms})) {
				return false
			}
		}
		if ex.overlay_color != nil &&
		   !paint_overlay_start(build, ex.overlay_color, bounds, element.subtree_end) {return false}
	}
	if !emit_box_commands(build, layout, images, element, ex, bounds) {return false}
	if text := element.text; text != nil {
		color := paint_color(build, text.config.color, bounds)
		if build.failed {return false}
		y := bounds.y + text.offset.y
		for run, i in text.lines {
			height := text_line_height(text, run)
			x := bounds.x + text.offset.x + placeholder_delta
			switch text.config.alignment {
			case .Left:
			case .Center: x += (bounds.width - run.width) / 2
			case .Right: x += bounds.width - run.width
			}
			if len(text.line_origins) == len(text.lines) {
				x += text.line_origins[i].x
				y = bounds.y + text.offset.y + text.line_origins[i].y
			}
			line_bounds := Bounds{x, y + (height - run.height) / 2, run.width, run.height}
			// Phase 4A: Emit character-accurate selection_scope highlight behind selected glyphs.
			if text.sel_end > text.sel_start && len(run.glyphs) > 0 && clip_intersects_bounds(build.clip, line_bounds) {
				sel_l: f32 = 1e9
				sel_r: f32 = -1e9
				for g in run.glyphs {
					if g.text_offset >= text.sel_start && g.text_offset < text.sel_end {
						sel_l = min(sel_l, g.bounds.x)
						sel_r = max(sel_r, g.bounds.x + max(g.bounds.width, 4))
					}
				}
				if sel_r > sel_l {
					hl_bounds := Bounds{x + sel_l, y, sel_r - sel_l, height}
					hl_color := render.Paint_Color{solid = RGBA{0.20, 0.48, 0.96, 0.32}}
					_ = paint_append(build, render_command(hl_bounds, {}, render.Paint_Rect{fill = hl_color}))
				}
			}
			if len(run.glyphs) != 0 && render.paint_color_visible(color) &&
			   clip_intersects_bounds(build.clip, line_bounds) {
				line_text := len(text.lines) == 1 ? text.value : ""
				if len(text.lines) > 1 && len(text.value) > 0 {
					lo := len(text.value)
					hi := 0
					for g in run.glyphs {
						off := int(g.text_offset)
						if off >= 0 && off < len(text.value) {
							if off < lo {lo = off}
							if off > hi {hi = off}
						}
					}
					if lo <= hi && lo < len(text.value) {
						end := hi + 1
						for end < len(text.value) && (text.value[end] & 0xC0) == 0x80 {end += 1}
						line_text = text.value[lo:end]
					}
				}
				if !paint_append(build, render_command(
					line_bounds, {},
					render.Paint_Text{
						glyphs    = run.glyphs,
						color     = color,
						text      = line_text,
						font_size = text.config.font_size,
					},
				)) {return false}
			}
			y += height
		}
	}
	if !emit_box_foreground_shapes(build, ex, bounds) {return false}
	return true
}

@(private)
emit_order_range :: proc(
	build: ^Paint_Build,
	layout: ^Element_Frame,
	images: ^Images,
	start_idx, end_idx: int,
	is_layer_pass := false,
	layer_clip := render.Clip_Rect{},
	layer_base_clip_idx := u32(0),
) -> bool {
	scratch := build.scratch
	out := build.frame
	for order_index := start_idx; order_index < end_idx; {
		if !is_layer_pass {
			for si in 0 ..< build.scroll_count {
				rec := &build.scrolls[si]
				if !rec.closed && order_index >= rec.subtree_end {
					rec.children_cmd_end = len(out.commands)
					rec.closed = true
				}
			}
		}
		for len(scratch.overlay_stack) != 0 && order_index >= build.overlay.end {
			build.overlay = pop(&scratch.overlay_stack)
		}
		index := layout.order[order_index]
		element := &layout.elements[index]
		if .Non_Visual in element.flags {
			order_index += 1
			continue
		}
		if !is_layer_pass && element.rules.sticky_top != nil {
			sb := element.geometry.bounds.y + element.geometry.bounds.height
			for si in 0 ..< build.scroll_count {
				rec := &build.scrolls[si]
				if !rec.closed && order_index < rec.subtree_end {
					rec.sticky_bottom = max(rec.sticky_bottom, sb)
				}
			}
		}
		if .Capture_Only in element.flags && !build.allow_capture_only {
			order_index = max(element.subtree_end, order_index + 1)
			continue
		}
		ex := element_extras(layout, element)
		if int(element.parent_clip) >= len(scratch.clip_rects) {return false}
		if is_layer_pass {
			if element.parent_clip == layer_base_clip_idx {
				build.clip = layer_clip
				build.clip_index = 0
			} else {
				cr := scratch.clip_rects[element.parent_clip]
				build.clip = {
					max(cr.left, layer_clip.left), max(cr.top, layer_clip.top),
					min(cr.right, layer_clip.right), min(cr.bottom, layer_clip.bottom),
				}
				build.clip_index = scratch.clip_nodes[element.parent_clip]
			}
		} else {
			build.clip = scratch.clip_rects[element.parent_clip]
			build.clip_index = scratch.clip_nodes[element.parent_clip]
		}
		bounds := frame_element_bounds(layout, element)

		if element.layer_index > 0 {
			layer_pos := int(element.layer_index) - 1
			if layer_pos < len(layout.layers) {
				layer := layout.layers[layer_pos]
				subtree_end := max(element.subtree_end, order_index + 1)
				if bounds.width > 0 && bounds.height > 0 && layer.opacity > 0 &&
				   !render.clip_rect_empty(build.clip) && clip_intersects_bounds(build.clip, bounds) {
					if !paint_append(build, render_command(
						bounds, element.radii,
						render.Paint_Layer_Draw{
							key     = layer.key,
							opacity = layer.opacity,
							opaque  = layer.opaque,
						},
					)) {return false}
				}
				if !layer.cached_hit && bounds.width > 0 && bounds.height > 0 &&
				   u64(len(out.layer_passes)) < u64(max(u32)) {
					prev_target := build.target_commands
					prev_clip := build.clip
					prev_clip_idx := build.clip_index
					prev_overlay := build.overlay
					overlay_depth := len(scratch.overlay_stack)

					sub_clip := render.Clip_Rect{
						bounds.x, bounds.y, bounds.x + bounds.width, bounds.y + bounds.height,
					}
					build.target_commands = &out.layer_commands
					build.overlay = {}
					build.clip = sub_clip
					build.clip_index = 0
					cmd_start := u32(len(out.layer_commands))

					ok := emit_element_visuals(build, layout, images, element, ex, bounds)
					if ok && subtree_end > order_index + 1 {
						ok = emit_order_range(
							build, layout, images,
							order_index + 1, subtree_end,
							true, sub_clip, element.parent_clip,
						)
					}

					resize(&scratch.overlay_stack, overlay_depth)
					build.overlay = prev_overlay
					build.clip = prev_clip
					build.clip_index = prev_clip_idx
					build.target_commands = prev_target
					if !ok {return false}

					if _, err := append(&out.layer_passes, render.Paint_Layer_Pass{
						key           = layer.key,
						origin        = {bounds.x, bounds.y},
						size          = {bounds.width, bounds.height},
						clear_color   = {0, 0, 0, 0},
						opaque        = layer.opaque,
						command_start = cmd_start,
						command_count = u32(len(out.layer_commands)) - cmd_start,
					}); err != nil {return false}
				}
				order_index = subtree_end
				continue
			}
		}

		subtree_end := max(element.subtree_end, order_index + 1)
		element_opacity := ex != nil ? (ex.opacity.? or_else 1) : 1
		if !is_finite_f32(element_opacity) || element_opacity <= 0 {
			order_index = subtree_end
			continue
		}
		skip_subtree := element.clip_index != element.parent_clip &&
			int(element.clip_index) < len(scratch.clip_rects) &&
			render.clip_rect_empty(scratch.clip_rects[element.clip_index]) &&
			subtree_end > order_index
		element_blur := ex != nil ? ex.blur : 0
		element_xf := ex != nil ? ex.transform : {}
		element_blend := ex != nil ? ex.blend_mode : .Normal
		element_cf := ex != nil ? ex.color_filter : {}
		has_mask_grad := ex != nil && ex.mask_gradient != nil
		has_clip_path := ex != nil && len(ex.clip_path) > 0
		has_xf := render.transform_is_active(element_xf)
		has_fx := element_blend != .Normal || render.color_filter_is_active(element_cf) || has_mask_grad || has_clip_path
		if (element_blur > 0.0 || has_xf || has_fx) && !is_layer_pass && u64(len(out.layer_passes)) < u64(max(u32)) {
			// Isolated offscreen layer for blur, 2D/3D transform, blend mode, color filter, gradient mask, or clip_path.
			pad := element_blur > 0.0 ? math.ceil(element_blur * 3.0) : f32(0)
			ub := Bounds{bounds.x - pad, bounds.y - pad, bounds.width + pad * 2.0, bounds.height + pad * 2.0}
			vis_bounds := ub
			if has_xf {
				// Expand culling bounds conservatively for translate/scale/rotate/perspective.
				h := render.transform_compute_homography(element_xf, 1.0)
				if h.valid {
					orig := render.transform_resolved_origin(element_xf)
					psx := f64(ub.x + ub.width * orig.x)
					psy := f64(ub.y + ub.height * orig.y)
					pdx := psx + f64(element_xf.translate.x)
					pdy := psy + f64(element_xf.translate.y)
					if min_x, min_y, max_x, max_y, pok := render.transform_project_aabb(h, f64(ub.x), f64(ub.y), f64(ub.width), f64(ub.height), psx, psy, pdx, pdy); pok {
						vis_bounds = {f32(min_x) - 2, f32(min_y) - 2, f32(max_x - min_x) + 4, f32(max_y - min_y) + 4}
					}
				} else {
					vis_bounds.x += element_xf.translate.x
					vis_bounds.y += element_xf.translate.y
				}
			}
			// Skip off-screen layer passes completely so scrolled-away cards cost zero GPU/CPU work.
			if ub.width > 0 && ub.height > 0 && !clip_intersects_bounds(build.clip, vis_bounds) {
				order_index = subtree_end
				continue
			}
			if ub.width > 0 && ub.height > 0 {
				layer_key := element.id ~ (element_blur > 0.0 ? u64(0xB102_0000_0000_0001) : u64(0x7A4F_0000_0000_0001))
				prev_target := build.target_commands
				prev_clip := build.clip
				prev_clip_idx := build.clip_index
				prev_overlay := build.overlay
				overlay_depth := len(scratch.overlay_stack)

				sub_clip := render.Clip_Rect{ub.x, ub.y, ub.x + ub.width, ub.y + ub.height}
				build.target_commands = &out.layer_commands
				build.overlay = {}
				build.clip = sub_clip
				build.clip_index = 0
				cmd_start := u32(len(out.layer_commands))

				ok := emit_element_visuals(build, layout, images, element, ex, bounds)
				if ok && !skip_subtree && subtree_end > order_index + 1 {
					ok = emit_order_range(build, layout, images, order_index + 1, subtree_end, true, sub_clip, element.parent_clip)
				}

				resize(&scratch.overlay_stack, overlay_depth)
				build.overlay = prev_overlay
				build.clip = prev_clip
				build.clip_index = prev_clip_idx
				build.target_commands = prev_target
				if !ok {return false}

				cmd_count := u32(len(out.layer_commands)) - cmd_start
				if cmd_count > 0 {
					mask_grad_idx: u32 = 0
					if mg, has_mg := ex.mask_gradient.?; has_mg {
						pc := paint_color(build, mg, ub)
						mask_grad_idx = pc.gradient
					}
					cp_start: u32 = 0
					cp_count: u32 = 0
					cp_rule: render.Path_Fill_Rule = .Non_Zero
					if has_clip_path {
						cp_start = u32(len(out.path_verbs))
						for v in ex.clip_path {
							rv := v
							if v.kind != .Close {
								rv.p0 = resolve_shape_point(bounds, v.p0, .Local)
								if v.kind == .Cubic_To {
									rv.p1 = resolve_shape_point(bounds, v.p1, .Local)
									rv.p2 = resolve_shape_point(bounds, v.p2, .Local)
								}
							}
							if _, err := append(&out.path_verbs, rv); err != nil {return false}
						}
						cp_count = u32(len(out.path_verbs)) - cp_start
						cp_rule = ex.clip_path_rule
					}
					if _, err := append(&out.layer_passes, render.Paint_Layer_Pass{
						key             = layer_key,
						origin          = {ub.x, ub.y},
						size            = {ub.width, ub.height},
						clear_color     = {0, 0, 0, 0},
						opaque          = false,
						blur            = element_blur,
						clip_path_start = cp_start,
						clip_path_count = cp_count,
						clip_path_rule  = cp_rule,
						command_start   = cmd_start,
						command_count   = cmd_count,
					}); err != nil {return false}
					if !render.clip_rect_empty(build.clip) {
						if !paint_append(build, render_command(ub, {}, render.Paint_Layer_Draw{
							key           = layer_key,
							opacity       = element_opacity,
							opaque        = false,
							transform     = element_xf,
							blend_mode    = element_blend,
							color_filter  = element_cf,
							mask_gradient = mask_grad_idx,
						})) {return false}
					}
				}
			}
			order_index = subtree_end
			continue
		}
		if element_opacity < 1.0 || element_blur > 0.0 {
			target := build.target_commands != nil ? build.target_commands : &out.commands
			barrier_begin_idx := len(target^)
			if !paint_append(build, render_command(bounds, {}, render.Paint_Alpha_Barrier_Begin{opacity = element_opacity, blur = element_blur})) {
				return false
			}
			if !render.clip_rect_empty(build.clip) {
				if !emit_element_visuals(build, layout, images, element, ex, bounds) {return false}
			}
			if !skip_subtree && subtree_end > order_index + 1 {
				if !emit_order_range(build, layout, images, order_index + 1, subtree_end, is_layer_pass, layer_clip, layer_base_clip_idx) {
					return false
				}
			}
			for len(scratch.overlay_stack) != 0 && subtree_end >= build.overlay.end {
				build.overlay = pop(&scratch.overlay_stack)
			}
			if len(target^) <= barrier_begin_idx + 1 {
				resize(target, barrier_begin_idx)
			} else {
				ub := cmd_visual_bounds(target[barrier_begin_idx + 1])
				for ci in barrier_begin_idx + 2 ..< len(target^) {
					ub = bounds_union(ub, cmd_visual_bounds(target[ci]))
				}
				if element_blur > 0.0 {
					pad := math.ceil(element_blur * 3.0)
					ub.x -= pad
					ub.y -= pad
					ub.width += pad * 2.0
					ub.height += pad * 2.0
				}
				target[barrier_begin_idx].bounds = ub
				if !paint_append(build, render_command(ub, {}, render.Paint_Alpha_Barrier_End{opacity = element_opacity, blur = element_blur})) {
					return false
				}
			}
			order_index = subtree_end
			continue
		}
		self_cmd_start := len(out.commands)
		if !render.clip_rect_empty(build.clip) {
			if !emit_element_visuals(build, layout, images, element, ex, bounds) {return false}
		}
		if !is_layer_pass && !skip_subtree && element.scroll.found && element.clip_index != 0 &&
		   element.clip_index != element.parent_clip && int(element.clip_index) < len(scratch.clip_rects) {
			raw_scroll_rect := scratch.clip_rects[element.clip_index]
			scroll_rect := raw_scroll_rect
			// For rounded-clip scroll containers, inset top/bottom past corner radii
			// so the full-width rectangular middle still scroll-blits cleanly!
			cn_idx := scratch.clip_nodes[element.clip_index]
			for cn_idx != 0 && int(cn_idx) <= len(out.clip_nodes) {
				cn := out.clip_nodes[cn_idx - 1]
				top_r := max(cn.radii.top_left, cn.radii.top_right)
				bot_r := max(cn.radii.bottom_left, cn.radii.bottom_right)
				if top_r > 0 {scroll_rect.top = max(scroll_rect.top, cn.bounds.y + math.ceil(top_r))}
				if bot_r > 0 {scroll_rect.bottom = min(scroll_rect.bottom, cn.bounds.y + cn.bounds.height - math.ceil(bot_r))}
				cn_idx = cn.parent
			}
			paint_record_scroll_open(
				build, element.id, element.scroll.offset,
				scroll_rect, raw_scroll_rect, scratch.clip_nodes[element.clip_index],
				self_cmd_start, len(out.commands), subtree_end,
			)
		}
		if skip_subtree {
			order_index = element.subtree_end
		} else {
			order_index += 1
		}
	}
	if !is_layer_pass {
		for si in 0 ..< build.scroll_count {
			rec := &build.scrolls[si]
			if !rec.closed && end_idx >= rec.subtree_end {
				rec.children_cmd_end = len(out.commands)
				rec.closed = true
			}
		}
	}
	return true
}

build_paint_frame :: proc(
	layout: ^Element_Frame,
	images: ^Images,
	clear_color: RGBA,
	out: ^render.Paint_Frame,
	scratch: ^Paint_Scratch,
) -> (built: bool) {
	if layout == nil || out == nil || scratch == nil {return false}
	clear(&out.commands)
	clear(&out.layer_passes)
	clear(&out.layer_commands)
	clear(&out.gradients)
	clear(&out.overlay_nodes)
	clear(&out.clip_nodes)
	clear(&out.polyline_points)
	clear(&out.path_verbs)
	out.opaque_backdrop = false
	out.scroll_blit = {}
	clear(&scratch.overlay_stack)
	defer clear(&scratch.overlay_stack)
	out.viewport = layout.viewport
	out.pixel_density = layout.pixel_density
	out.clear_color = clear_color
	viewport := render.Clip_Rect{0, 0, layout.viewport.x, layout.viewport.y}
	clip_count := max(len(layout.clips), 1)
	if resize(&scratch.clip_rects, clip_count) != nil ||
	   resize(&scratch.clip_nodes, clip_count) != nil {return false}
	scratch.clip_rects[0] = viewport
	scratch.clip_nodes[0] = 0
	for index in 1 ..< len(layout.clips) {
		clip := &layout.clips[index]
		parent_node := scratch.clip_nodes[clip.parent_index]
		if !render.is_finite_bounds(clip.bounds) {
			scratch.clip_rects[index] = {}
			scratch.clip_nodes[index] = parent_node
			continue
		}
		next := paint_clip_rect(clip.bounds, clip.axes, viewport)
		outer := scratch.clip_rects[clip.parent_index]
		scratch.clip_rects[index] = {
			max(next.left, outer.left), max(next.top, outer.top),
			min(next.right, outer.right), min(next.bottom, outer.bottom),
		}
		clip_node := parent_node
		has_radii := clip.radii.top_left > 0 || clip.radii.top_right > 0 ||
			clip.radii.bottom_right > 0 || clip.radii.bottom_left > 0
		if clip.axes.horizontal && clip.axes.vertical && has_radii &&
		   clip.bounds.width > 0 && clip.bounds.height > 0 &&
		   u64(len(out.clip_nodes)) < u64(max(u32)) {
			if _, err := append(&out.clip_nodes, render.Paint_Clip_Node{
				parent = parent_node,
				bounds = clip.bounds,
				radii  = clip.radii,
			}); err != nil {return false}
			clip_node = u32(len(out.clip_nodes))
		}
		scratch.clip_nodes[index] = clip_node
	}
	defer if !built {
		clear(&out.commands)
		clear(&out.layer_passes)
		clear(&out.layer_commands)
	}

	start_order_index := 0
	if viewport.right > 0 && viewport.bottom > 0 && len(layout.order) > 0 {
		max_overlay_end := 0
		occluder_index := -1
		for oi in 0 ..< len(layout.order) {
			elem_idx := layout.order[oi]
			elem := &layout.elements[elem_idx]
			if .Capture_Only in elem.flags {
				max_overlay_end = max(max_overlay_end, elem.subtree_end)
				continue
			}
			ex := element_extras(layout, elem)
			has_overlay := ex != nil && ex.overlay_color != nil
			if has_overlay {
				max_overlay_end = max(max_overlay_end, elem.subtree_end)
			}
			if oi < max_overlay_end || has_overlay {continue}
			if int(elem.parent_clip) >= len(scratch.clip_rects) {continue}
			pclip := scratch.clip_rects[elem.parent_clip]
			pnode := scratch.clip_nodes[elem.parent_clip]
			if pnode != 0 || pclip.left > 0 || pclip.top > 0 ||
			   pclip.right < viewport.right || pclip.bottom < viewport.bottom {continue}
			b := frame_element_bounds(layout, elem)
			if !render.is_finite_bounds(b) || b.x > 0 || b.y > 0 ||
			   b.x + b.width < viewport.right || b.y + b.height < viewport.bottom {continue}
			r := elem.radii
			if r.top_left > 0 || r.top_right > 0 || r.bottom_right > 0 || r.bottom_left > 0 {continue}
			is_opaque := false
			if elem.layer_index > 0 {
				layer_idx := int(elem.layer_index) - 1
				if layer_idx < len(layout.layers) {
					l := layout.layers[layer_idx]
					is_opaque = l.opaque && l.opacity >= 1.0
				}
			} else if .Has_Solid_Color in elem.flags && (ex == nil || (ex.opacity.? or_else 1) >= 1) {
				is_opaque = validate_rgba(elem.solid_color) && elem.solid_color.a >= 1.0
			}
			if is_opaque {
				occluder_index = oi
			}
		}
		if occluder_index >= 0 {
			out.opaque_backdrop = true
			start_order_index = occluder_index
		}
	}

	build := Paint_Build{
		frame = out, scratch = scratch, target_commands = &out.commands,
		clip = viewport, overlay = {},
	}
	if !emit_order_range(&build, layout, images, start_order_index, len(layout.order)) {return false}
	if build.failed {return false}
	finalize_scroll_blit(&build, out, scratch)
	return true
}

// Build a tight Paint_Frame containing only a single element's subtree from a completed layout,
// anchored at the element's bounds origin with a custom clear color (e.g. transparent for drag icons).
@(private)
build_element_paint_frame :: proc(
	layout: ^Element_Frame,
	images: ^Images,
	element_id: u64,
	clear_color: RGBA,
	out: ^render.Paint_Frame,
	scratch: ^Paint_Scratch,
) -> (bounds: Bounds, built: bool) {
	if layout == nil || out == nil || scratch == nil || element_id == 0 {return {}, false}
	elem_idx := layout.indices[element_id]
	if elem_idx <= 0 || elem_idx >= len(layout.elements) {return {}, false}

	order_index := -1
	for idx, oi in layout.order {
		if idx == elem_idx {
			order_index = oi
			break
		}
	}
	if order_index < 0 {return {}, false}

	elem := &layout.elements[elem_idx]
	bounds = frame_element_bounds(layout, elem)
	if !render.is_finite_bounds(bounds) || !(bounds.width > 0 && bounds.height > 0) {return {}, false}

	clear(&out.commands)
	clear(&out.layer_passes)
	clear(&out.layer_commands)
	clear(&out.gradients)
	clear(&out.overlay_nodes)
	clear(&out.clip_nodes)
	clear(&out.polyline_points)
	clear(&out.path_verbs)
	out.opaque_backdrop = false
	out.scroll_blit = {}
	clear(&scratch.overlay_stack)
	defer clear(&scratch.overlay_stack)

	w := math.ceil(bounds.width)
	h := math.ceil(bounds.height)
	out.viewport = {w, h}
	out.origin = {bounds.x, bounds.y}
	out.pixel_density = layout.pixel_density > 0 ? layout.pixel_density : 1
	out.clear_color = clear_color

	elem_clip := render.Clip_Rect{bounds.x, bounds.y, bounds.x + w, bounds.y + h}
	clip_count := max(len(layout.clips), 1)
	if resize(&scratch.clip_rects, clip_count) != nil ||
	   resize(&scratch.clip_nodes, clip_count) != nil {return {}, false}
	for i in 0 ..< clip_count {
		scratch.clip_rects[i] = elem_clip
		scratch.clip_nodes[i] = 0
	}

	subtree_end := max(elem.subtree_end, order_index + 1)
	build := Paint_Build{
		frame              = out,
		scratch            = scratch,
		target_commands    = &out.commands,
		clip               = elem_clip,
		overlay            = {},
		allow_capture_only = true,
	}
	if !emit_order_range(&build, layout, images, order_index, subtree_end) {return {}, false}
	if build.failed {return {}, false}
	return bounds, true
}


// -----------------------------------------------------------------------------
// Scroll Blitting (QBackingStore::scroll / QWidget::scroll parity)
// -----------------------------------------------------------------------------

@(private)
paint_record_scroll_open :: proc(
	build: ^Paint_Build,
	id: u64,
	offset: [2]f32,
	clip_rect: render.Clip_Rect,
	raw_clip_rect: render.Clip_Rect,
	clip_node: u32,
	self_cmd_start, children_cmd_start, subtree_end: int,
) {
	w := clip_rect.right - clip_rect.left
	h := clip_rect.bottom - clip_rect.top
	if w < 64 || h < 64 || id == 0 {return}
	area := w * h
	slot := -1
	if build.scroll_count < SCROLL_TRACK_MAX {
		slot = build.scroll_count
		build.scroll_count += 1
	} else {
		min_area := area
		for i in 0 ..< SCROLL_TRACK_MAX {
			r := build.scrolls[i].clip_rect
			a := (r.right - r.left) * (r.bottom - r.top)
			if a < min_area {
				min_area = a
				slot = i
			}
		}
	}
	if slot < 0 {return}
	build.scrolls[slot] = Scroll_Build_Record{
		id                 = id,
		offset             = offset,
		clip_rect          = clip_rect,
		raw_clip_rect      = raw_clip_rect,
		clip_node          = clip_node,
		self_cmd_start     = self_cmd_start,
		children_cmd_start = children_cmd_start,
		children_cmd_end   = children_cmd_start,
		subtree_end        = subtree_end,
		closed             = false,
	}
}

@(private)
SCROLL_FNV_OFFSET :: u64(14695981039346656037)
@(private)
SCROLL_FNV_PRIME :: u64(1099511628211)

@(private)
scroll_fnv_bytes :: proc(h: u64, data: []byte) -> u64 {
	acc := h
	for b in data {
		acc = (acc ~ u64(b)) * SCROLL_FNV_PRIME
	}
	return acc
}

@(private)
scroll_fnv_u64 :: proc(h, v: u64) -> u64 {
	return (h ~ v) * SCROLL_FNV_PRIME
}

@(private)
scroll_fnv_f32 :: proc(h: u64, v: f32) -> u64 {
	// Normalize -0.0 to +0.0 for deterministic hashing.
	n := v == 0 ? f32(0) : v
	return scroll_fnv_u64(h, u64(transmute(u32)n))
}

@(private)
scroll_fnv_val :: proc(h: u64, v: $T) -> u64 {
	val := v
	return scroll_fnv_bytes(h, mem.ptr_to_bytes(&val))
}

@(private)
hash_scroll_color :: proc(h: u64, frame: ^render.Paint_Frame, c: render.Paint_Color, offset: [2]f32) -> u64 {
	acc := h
	if c.gradient != 0 && int(c.gradient) <= len(frame.gradients) {
		g := frame.gradients[c.gradient - 1]
		acc = scroll_fnv_u64(acc, 0x67726164)
		acc = scroll_fnv_val(acc, g.value)
		acc = scroll_fnv_f32(acc, g.bounds.x + offset.x)
		acc = scroll_fnv_f32(acc, g.bounds.y + offset.y)
		acc = scroll_fnv_f32(acc, g.bounds.width)
		acc = scroll_fnv_f32(acc, g.bounds.height)
	} else {
		acc = scroll_fnv_u64(acc, 0x736f6c64)
		acc = scroll_fnv_val(acc, c.solid)
	}
	return acc
}

@(private)
hash_scroll_local_command :: proc(
	frame: ^render.Paint_Frame,
	cmd: render.Render_Command,
	offset: [2]f32,
	scroll_clip: render.Clip_Rect,
	scroll_clip_node: u32,
) -> u64 {
	h := SCROLL_FNV_OFFSET
	h = scroll_fnv_f32(h, cmd.bounds.x + offset.x)
	h = scroll_fnv_f32(h, cmd.bounds.y + offset.y)
	h = scroll_fnv_f32(h, cmd.bounds.width)
	h = scroll_fnv_f32(h, cmd.bounds.height)
	h = scroll_fnv_val(h, cmd.radii)

	if cmd.clip == scroll_clip {
		h = scroll_fnv_u64(h, 1)
	} else {
		h = scroll_fnv_u64(h, 2)
		h = scroll_fnv_f32(h, cmd.clip.left + offset.x)
		h = scroll_fnv_f32(h, cmd.clip.top + offset.y)
		h = scroll_fnv_f32(h, cmd.clip.right + offset.x)
		h = scroll_fnv_f32(h, cmd.clip.bottom + offset.y)
	}

	ci := cmd.clip_index
	for ci != 0 && ci != scroll_clip_node && int(ci) <= len(frame.clip_nodes) {
		cn := frame.clip_nodes[ci - 1]
		h = scroll_fnv_f32(h, cn.bounds.x + offset.x)
		h = scroll_fnv_f32(h, cn.bounds.y + offset.y)
		h = scroll_fnv_f32(h, cn.bounds.width)
		h = scroll_fnv_f32(h, cn.bounds.height)
		h = scroll_fnv_val(h, cn.radii)
		ci = cn.parent
	}

	oi := cmd.overlay_index
	for oi != 0 && int(oi) <= len(frame.overlay_nodes) {
		on := frame.overlay_nodes[oi - 1]
		h = scroll_fnv_val(h, on.tint)
		if on.gradient != 0 && int(on.gradient) <= len(frame.gradients) {
			h = hash_scroll_color(h, frame, render.Paint_Color{gradient = on.gradient}, offset)
		}
		oi = on.parent
	}

	switch d in cmd.data {
	case render.Paint_Rect:
		h = scroll_fnv_u64(h, 10)
		h = hash_scroll_color(h, frame, d.fill, offset)
		h = scroll_fnv_f32(h, d.inset)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Text:
		h = scroll_fnv_u64(h, 11)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_u64(h, u64(len(d.glyphs)))
		if len(d.glyphs) > 0 {
			h = scroll_fnv_bytes(h, mem.slice_to_bytes(d.glyphs))
		}
	case render.Paint_Image:
		h = scroll_fnv_u64(h, 12)
		h = scroll_fnv_val(h, d)
	case render.Paint_Shadow:
		h = scroll_fnv_u64(h, 13)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_val(h, d.offset)
		h = scroll_fnv_f32(h, d.blur)
		h = scroll_fnv_f32(h, d.spread)
		h = scroll_fnv_val(h, d.inset)
	case render.Paint_Border:
		h = scroll_fnv_u64(h, 14)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.inset)
		h = scroll_fnv_val(h, d.width)
	case render.Paint_Line:
		h = scroll_fnv_u64(h, 15)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.a.x + offset.x)
		h = scroll_fnv_f32(h, d.a.y + offset.y)
		h = scroll_fnv_f32(h, d.b.x + offset.x)
		h = scroll_fnv_f32(h, d.b.y + offset.y)
		h = scroll_fnv_f32(h, d.thickness)
		h = scroll_fnv_val(h, d.round_cap)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Polyline:
		h = scroll_fnv_u64(h, 16)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.thickness)
		start := int(d.start)
		end := min(len(frame.polyline_points), start + int(d.count))
		h = scroll_fnv_u64(h, u64(max(0, end - start)))
		for i in start ..< end {
			pt := frame.polyline_points[i]
			h = scroll_fnv_f32(h, pt.x + offset.x)
			h = scroll_fnv_f32(h, pt.y + offset.y)
		}
	case render.Paint_Triangle:
		h = scroll_fnv_u64(h, 17)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.p0.x + offset.x)
		h = scroll_fnv_f32(h, d.p0.y + offset.y)
		h = scroll_fnv_f32(h, d.p1.x + offset.x)
		h = scroll_fnv_f32(h, d.p1.y + offset.y)
		h = scroll_fnv_f32(h, d.p2.x + offset.x)
		h = scroll_fnv_f32(h, d.p2.y + offset.y)
		h = scroll_fnv_f32(h, d.stroke_width)
		h = scroll_fnv_f32(h, d.corner_radius)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Arc:
		h = scroll_fnv_u64(h, 18)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.center.x + offset.x)
		h = scroll_fnv_f32(h, d.center.y + offset.y)
		h = scroll_fnv_f32(h, d.radius)
		h = scroll_fnv_f32(h, d.start_angle)
		h = scroll_fnv_f32(h, d.sweep_angle)
		h = scroll_fnv_f32(h, d.thickness)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Circle:
		h = scroll_fnv_u64(h, 19)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.center.x + offset.x)
		h = scroll_fnv_f32(h, d.center.y + offset.y)
		h = scroll_fnv_f32(h, d.radius)
		h = scroll_fnv_f32(h, d.stroke_width)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Ring:
		h = scroll_fnv_u64(h, 20)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.center.x + offset.x)
		h = scroll_fnv_f32(h, d.center.y + offset.y)
		h = scroll_fnv_f32(h, d.radius)
		h = scroll_fnv_f32(h, d.thickness)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Diamond:
		h = scroll_fnv_u64(h, 21)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_f32(h, d.center.x + offset.x)
		h = scroll_fnv_f32(h, d.center.y + offset.y)
		h = scroll_fnv_val(h, d.half_size)
		h = scroll_fnv_f32(h, d.corner_radius)
		h = scroll_fnv_f32(h, d.stroke_width)
		h = scroll_fnv_val(h, d.op)
		h = scroll_fnv_f32(h, d.smooth_radius)
	case render.Paint_Path:
		h = scroll_fnv_u64(h, 22)
		h = hash_scroll_color(h, frame, d.color, offset)
		h = scroll_fnv_val(h, d.fill_rule)
		h = scroll_fnv_val(h, d.is_stroke)
		h = scroll_fnv_val(h, d.stroke)
		start := int(d.start)
		end := min(len(frame.path_verbs), start + int(d.count))
		h = scroll_fnv_u64(h, u64(max(0, end - start)))
		for i in start ..< end {
			v := frame.path_verbs[i]
			h = scroll_fnv_val(h, v.kind)
			if v.kind != .Close {
				h = scroll_fnv_f32(h, v.p0.x + offset.x)
				h = scroll_fnv_f32(h, v.p0.y + offset.y)
				if v.kind == .Cubic_To {
					h = scroll_fnv_f32(h, v.p1.x + offset.x)
					h = scroll_fnv_f32(h, v.p1.y + offset.y)
					h = scroll_fnv_f32(h, v.p2.x + offset.x)
					h = scroll_fnv_f32(h, v.p2.y + offset.y)
				}
			}
		}
	case render.Paint_Shape_Group_Begin:
		h = scroll_fnv_u64(h, 23)
		h = scroll_fnv_u64(h, u64(d.member_count))
	case render.Paint_Shape_Group_End:
		h = scroll_fnv_u64(h, 24)
		h = scroll_fnv_u64(h, u64(d.member_count))
		h = hash_scroll_color(h, frame, d.style.fill, offset)
		h = hash_scroll_color(h, frame, d.style.outline_color, offset)
		h = scroll_fnv_f32(h, d.style.outline_width)
		h = scroll_fnv_f32(h, d.style.outline_offset)
		h = scroll_fnv_val(h, d.style.outer_glow_color)
		h = scroll_fnv_f32(h, d.style.outer_glow_radius)
		h = scroll_fnv_val(h, d.style.inner_glow_color)
		h = scroll_fnv_f32(h, d.style.inner_glow_radius)
		h = scroll_fnv_val(h, d.style.shadow_color)
		h = scroll_fnv_val(h, d.style.shadow_offset)
		h = scroll_fnv_f32(h, d.style.shadow_blur)
		h = scroll_fnv_f32(h, d.style.shadow_spread)
	case render.Paint_Alpha_Barrier_Begin:
		h = scroll_fnv_u64(h, 25)
		h = scroll_fnv_f32(h, d.opacity)
		h = scroll_fnv_f32(h, d.blur)
	case render.Paint_Alpha_Barrier_End:
		h = scroll_fnv_u64(h, 26)
		h = scroll_fnv_f32(h, d.opacity)
		h = scroll_fnv_f32(h, d.blur)
	case render.Paint_Backdrop_Blur, render.Paint_Shader, render.Paint_Layer_Draw:
		h = scroll_fnv_u64(h, 27)
	}
	return h
}

@(private)
rect_covers_clip :: proc(b: Bounds, c: render.Clip_Rect) -> bool {
	return b.x <= c.left && b.y <= c.top && b.x + b.width >= c.right && b.y + b.height >= c.bottom
}

@(private)
finalize_scroll_blit :: proc(build: ^Paint_Build, out: ^render.Paint_Frame, scratch: ^Paint_Scratch) {
	out.scroll_blit = {}
	scale := out.pixel_density > 0 ? out.pixel_density : f32(1)
	cur_scrolls: [SCROLL_TRACK_MAX]Scroll_Track_Entry
	cur_count := 0

	for si in 0 ..< build.scroll_count {
		rec := build.scrolls[si]
		if !rec.closed || rec.children_cmd_end <= rec.children_cmd_start {continue}
		r := rec.clip_rect
		if rec.sticky_bottom > r.top {
			r.top = rec.sticky_bottom
		}
		// Inset by any borders emitted on the scroll container itself.
		for ci in rec.self_cmd_start ..< rec.children_cmd_start {
			if ci >= len(out.commands) {break}
			c := out.commands[ci]
			if bd, is_bd := c.data.(render.Paint_Border); is_bd {
				r.left = max(r.left, c.bounds.x + bd.inset + bd.width.left)
				r.top = max(r.top, c.bounds.y + bd.inset + bd.width.top)
				r.right = min(r.right, c.bounds.x + c.bounds.width - bd.inset - bd.width.right)
				r.bottom = min(r.bottom, c.bounds.y + c.bounds.height - bd.inset - bd.width.bottom)
			}
		}
		// Snap blit rect inward to exact device-pixel boundaries.
		r.left = math.ceil(r.left * scale) / scale
		r.top = math.ceil(r.top * scale) / scale
		r.right = math.floor(r.right * scale) / scale
		r.bottom = math.floor(r.bottom * scale) / scale
		if r.right - r.left < 64 || r.bottom - r.top < 64 {continue}

		// Verify commands emitted AFTER the scroll subtree do not overlap the interior of r.
		// Overlay scrollbars along the right or bottom edge are trimmed cleanly.
		overlay_ok := true
		for ci in rec.children_cmd_end ..< len(out.commands) {
			c := out.commands[ci]
			vb := cmd_visual_bounds(c)
			// Intersect with command's own clip.
			vx0 := max(vb.x, c.clip.left)
			vy0 := max(vb.y, c.clip.top)
			vx1 := min(vb.x + vb.width, c.clip.right)
			vy1 := min(vb.y + vb.height, c.clip.bottom)
			if vx1 <= vx0 || vy1 <= vy0 {continue}
			if vx0 < r.right && vx1 > r.left && vy0 < r.bottom && vy1 > r.top {
				mid_x := r.left + (r.right - r.left) * 0.5
				mid_y := r.top + (r.bottom - r.top) * 0.5
				if vx0 > mid_x && vx0 < r.right {
					r.right = math.floor(vx0 * scale) / scale
				} else if vy0 > mid_y && vy0 < r.bottom {
					r.bottom = math.floor(vy0 * scale) / scale
				} else {
					overlay_ok = false
					break
				}
			}
		}
		if !overlay_ok || r.right - r.left < 64 || r.bottom - r.top < 64 {continue}

		// Verify uniform opaque background behind r so shifting pixels never drags a fixed background pattern.
		bg_hash := SCROLL_FNV_OFFSET
		bg_hash = scroll_fnv_f32(bg_hash, scale)
		bg_hash = scroll_fnv_val(bg_hash, out.origin)
		opaque_bg := false
		for ci in rec.self_cmd_start ..< rec.children_cmd_start {
			if ci >= len(out.commands) {break}
			c := out.commands[ci]
			if pr, is_rect := c.data.(render.Paint_Rect); is_rect {
				top_r := max(c.radii.top_left, c.radii.top_right)
				bot_r := max(c.radii.bottom_left, c.radii.bottom_right)
				radii_outside_r := (r.top >= c.bounds.y + top_r) && (r.bottom <= c.bounds.y + c.bounds.height - bot_r)
				if pr.fill.gradient == 0 && pr.fill.solid.a >= 1.0 &&
				   radii_outside_r && c.clip_index == 0 && c.overlay_index == 0 &&
				   rect_covers_clip(c.bounds, r) {
					opaque_bg = true
					bg_hash = scroll_fnv_val(bg_hash, pr.fill.solid)
				} else if clip_intersects_bounds(r, c.bounds) {
					opaque_bg = false
				}
			} else if _, is_bd := c.data.(render.Paint_Border); !is_bd {
				if clip_intersects_bounds(r, cmd_visual_bounds(c)) {
					opaque_bg = false
				}
			}
		}
		if !opaque_bg && out.clear_color.a >= 1.0 {
			// Check if everything before the scroll container intersecting r is just opaque solid fills covering r.
			clean_behind := true
			bg_hash = scroll_fnv_val(bg_hash, out.clear_color)
			for ci in 0 ..< rec.self_cmd_start {
				c := out.commands[ci]
				vb := cmd_visual_bounds(c)
				if !clip_intersects_bounds(r, vb) {continue}
				if pr, is_rect := c.data.(render.Paint_Rect); is_rect &&
				   pr.fill.gradient == 0 && pr.fill.solid.a >= 1.0 &&
				   c.radii == {} && c.clip_index == 0 && c.overlay_index == 0 &&
				   rect_covers_clip(c.bounds, r) {
					bg_hash = scroll_fnv_val(bg_hash, pr.fill.solid)
				} else {
					clean_behind = false
					break
				}
			}
			opaque_bg = clean_behind
		}
		if !opaque_bg {continue}

		// Verify no backdrop-dependent, offscreen-layer, or sticky-pinned commands break scroll blitting.
		inner_ok := true
		for ci in rec.children_cmd_start ..< rec.children_cmd_end {
			c := out.commands[ci]
			#partial switch d in c.data {
			case render.Paint_Backdrop_Blur, render.Paint_Shader, render.Paint_Layer_Draw:
				inner_ok = false
			case render.Paint_Alpha_Barrier_Begin:
				if d.blur > 0 {inner_ok = false}
			}
			if !inner_ok {break}
		}
		if !inner_ok {continue}

		// Compute 64px scroll-local Y-band hashes.
		local_top := r.top + rec.offset.y
		local_bottom := r.bottom + rec.offset.y
		band_base := i32(math.floor(local_top / SCROLL_BAND_SIZE))
		band_end := i32(math.ceil(local_bottom / SCROLL_BAND_SIZE))
		band_count := int(band_end - band_base)
		if band_count <= 0 || band_count > SCROLL_BAND_MAX {continue}

		entry := Scroll_Track_Entry{
			id         = rec.id,
			offset     = rec.offset,
			blit_rect  = r,
			band_base  = band_base,
			band_count = u16(band_count),
			opaque_bg  = true,
			valid      = true,
		}
		for bi in 0 ..< band_count {
			entry.band_hashes[bi] = bg_hash
		}
		for ci in rec.children_cmd_start ..< rec.children_cmd_end {
			c := out.commands[ci]
			vb := cmd_visual_bounds(c)
			if !clip_intersects_bounds(r, vb) {continue}
			ch := hash_scroll_local_command(out, c, rec.offset, rec.raw_clip_rect, rec.clip_node)
			b0 := clamp(int(math.floor((vb.y + rec.offset.y) / SCROLL_BAND_SIZE)) - int(band_base), 0, band_count - 1)
			b1 := clamp(int(math.floor((vb.y + vb.height + rec.offset.y) / SCROLL_BAND_SIZE)) - int(band_base), 0, band_count - 1)
			for bi in b0 ..= b1 {
				entry.band_hashes[bi] = scroll_fnv_u64(entry.band_hashes[bi], ch)
			}
		}
		cur_scrolls[cur_count] = entry
		cur_count += 1
	}

	// Match against previous frame's scroll containers to emit a single safe Paint_Scroll_Blit.
	if scratch.prev_scroll_valid &&
	   scratch.prev_viewport == out.viewport &&
	   scratch.prev_origin == out.origin &&
	   scratch.prev_density == out.pixel_density &&
	   scratch.prev_clear_color == out.clear_color &&
	   scratch.prev_opaque_backdrop == out.opaque_backdrop {
		moved_count := 0
		moved_cur := -1
		moved_prev := -1
		for ci in 0 ..< cur_count {
			cur := &cur_scrolls[ci]
			for pi in 0 ..< scratch.prev_scroll_count {
				prev := &scratch.prev_scrolls[pi]
				if prev.id == cur.id && prev.valid && cur.valid {
					if prev.offset != cur.offset {
						moved_count += 1
						moved_cur = ci
						moved_prev = pi
					}
					break
				}
			}
		}
		if moved_count == 1 {
			cur := &cur_scrolls[moved_cur]
			prev := &scratch.prev_scrolls[moved_prev]
			if cur.blit_rect == prev.blit_rect {
				r := cur.blit_rect
				delta := prev.offset - cur.offset
				dx_f := delta.x * scale
				dy_f := delta.y * scale
				dx_px := math.round(dx_f)
				dy_px := math.round(dy_f)
				rw_px := (r.right - r.left) * scale
				rh_px := (r.bottom - r.top) * scale
				if abs(dx_f - dx_px) < 1e-3 && abs(dy_f - dy_px) < 1e-3 &&
				   (dx_px != 0 || dy_px != 0) &&
				   abs(dx_px) < rw_px && abs(dy_px) < rh_px {
					pres := render.Clip_Rect{
						left   = max(r.left, r.left + delta.x),
						top    = max(r.top, r.top + delta.y),
						right  = min(r.right, r.right + delta.x),
						bottom = min(r.bottom, r.bottom + delta.y),
					}
					if pres.right > pres.left && pres.bottom > pres.top {
						// Find the largest contiguous run of scroll-local Y-bands overlapping `pres`
						// whose content hashes are bit-identical between prev and cur.
						b_start := i32(math.floor((pres.top + cur.offset.y) / SCROLL_BAND_SIZE))
						b_end := i32(math.ceil((pres.bottom + cur.offset.y) / SCROLL_BAND_SIZE))
						best_s, best_e := i32(0), i32(0)
						run_s := b_start
						in_run := false
						for b := b_start; b < b_end; b += 1 {
							pi := int(b - prev.band_base)
							ci := int(b - cur.band_base)
							match := pi >= 0 && pi < int(prev.band_count) &&
							         ci >= 0 && ci < int(cur.band_count) &&
							         prev.band_hashes[pi] == cur.band_hashes[ci]
							if match {
								if !in_run {
									run_s = b
									in_run = true
								}
								if (b + 1 - run_s) > (best_e - best_s) {
									best_s = run_s
									best_e = b + 1
								}
							} else {
								in_run = false
							}
						}
						if best_e > best_s {
							clean_top := max(pres.top, f32(best_s * SCROLL_BAND_SIZE) - cur.offset.y)
							clean_bottom := min(pres.bottom, f32(best_e * SCROLL_BAND_SIZE) - cur.offset.y)
							clean_left := math.ceil(pres.left * scale) / scale
							clean_right := math.floor(pres.right * scale) / scale
							clean_top = math.ceil(clean_top * scale) / scale
							clean_bottom = math.floor(clean_bottom * scale) / scale
							if (clean_right - clean_left) * scale >= 64 && (clean_bottom - clean_top) * scale >= 64 {
								out.scroll_blit = render.Paint_Scroll_Blit{
									rect      = r,
									preserved = {clean_left, clean_top, clean_right, clean_bottom},
									delta     = delta,
									active    = true,
								}
							}
						}
					}
				}
			}
		}
	}

	scratch.prev_scrolls = cur_scrolls
	scratch.prev_scroll_count = cur_count
	scratch.prev_viewport = out.viewport
	scratch.prev_origin = out.origin
	scratch.prev_density = out.pixel_density
	scratch.prev_clear_color = out.clear_color
	scratch.prev_opaque_backdrop = out.opaque_backdrop
	scratch.prev_scroll_valid = true
}
