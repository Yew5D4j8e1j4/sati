package sati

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

Paint_Data :: union {
	Paint_Rect,
	Paint_Text,
	Paint_Image,
	Paint_Shadow,
	Paint_Border,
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
	commands:      [dynamic]Render_Command,
	gradients:     [dynamic]Paint_Gradient,
	overlay_nodes: [dynamic]Paint_Overlay_Node,
	viewport:      [2]f32,
	pixel_density: f32,
	clear_color:   RGBA,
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
paint_clip_rect :: proc(box: Bounds, axes: Clip_Axes, viewport: Clip_Rect) -> Clip_Rect {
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
	if entry.status != .Ready {return true}
	uv := [4]f32{0, 0, 1, 1}
	if element.image_fit == .Cover {
		uv = cover_image_uv(element, f32(entry.width), f32(entry.height), box)
	}
	return paint_append(build, render_command(box, element.radii, Paint_Image{handle = element.image, uv = uv}))
}

@(private)
emit_box_commands :: proc(build: ^Paint_Build, images: ^Images, element: ^Element, box: Bounds) -> bool {
	if !emit_box_shadows(build, element, box, false) {return false}
	if element.color != nil && box.width > 0 && box.height > 0 {
		fill := paint_color(build, element.color, box)
		if build.failed || (paint_color_visible(fill) &&
		   !paint_append(build, render_command(box, element.radii, Paint_Rect{fill = fill}))) {
			return false
		}
	}
	if !emit_box_image(build, images, element, box) {return false}
	if !emit_box_shadows(build, element, box, true) {return false}
	for ring in element.borders {
		if !paint_append(build, render_command(box, element.radii,
			Paint_Border{
				inset = ring.inset,
				width = ring.width,
				color = paint_color(build, ring.color, box),
			})) {
			return false
		}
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
	for index, order_index in layout.order {
		for len(scratch.overlay_stack) != 0 && order_index >= build.overlay.end {
			build.overlay = pop(&scratch.overlay_stack)
		}
		element := &layout.elements[index]
		if int(element.parent_clip) >= len(scratch.clip_rects) {return false}
		build.clip = scratch.clip_rects[element.parent_clip]
		bounds := frame_element_bounds(element)
		if element.overlay_color != nil &&
		   !paint_overlay_start(&build, element.overlay_color, bounds, element.subtree_end) {return false}
		if !emit_box_commands(&build, images, element, bounds) {return false}
		if text := element.text; text != nil {
			color := paint_color(&build, text.config.color, bounds)
			y := bounds.y
			for run in text.lines {
				height := text_line_height(text, run)
				x := bounds.x
				switch text.config.alignment {
				case .Left:
				case .Center: x += (bounds.width - run.width) / 2
				case .Right: x += bounds.width - run.width
				}
				if len(run.glyphs) != 0 && paint_color_visible(color) &&
				   !paint_append(&build, render_command(
						{x, y + (height - run.height) / 2, run.width, run.height}, {},
						Paint_Text{run = run, color = color},
					)) {return false}
				y += height
			}
		}
	}
	return !build.failed
}
