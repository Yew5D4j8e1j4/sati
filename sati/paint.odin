package sati


Clip_Rect :: struct {
    left, top, right, bottom: f32,
}

Paint_Color :: struct {
    solid: RGBA,
    gradient: u32,
}

Paint_Gradient :: struct {
    value: Gradient,
    bounds: Bounds,
}

Paint_Shadow :: struct {
    color: Paint_Color,
    offset: [2]f32,
    blur, spread: f32,
    inset: bool,
}

Paint_Width :: struct {
    left, top, right, bottom: f32,
}

Paint_Rect :: struct {
    fill: Paint_Color,
}

Paint_Text :: struct {
    run: Text_Run,
    color: Paint_Color,
}

Paint_Image :: struct {
    handle: Image_Handle,
    uv: [4]f32,
}

Paint_Border :: struct {
    inset: f32,
    width: Paint_Width,
    color: Paint_Color,
}

Paint_Data :: union {
    Paint_Rect,
    Paint_Text,
    Paint_Image,
    Paint_Shadow,
    Paint_Border,
}

Paint_Command :: struct {
    bounds: Bounds,
    radii: [4]f32,
    clip: Clip_Rect,
    rounded_clip_index: u32,
    overlay: [4]f32,
    overlay_index: u32,
    data: Paint_Data,
}

Paint_Overlay_Node :: struct {
    parent: u32,
    gradient: u32,
    padding: [2]u32,
    tint: [4]f32,
}

Paint_Frame :: struct {
    commands: [dynamic]Paint_Command,
    clips: []Clip_Geometry,
    gradients: [dynamic]Paint_Gradient,
    overlay_nodes: [dynamic]Paint_Overlay_Node,
    clip_rects: [dynamic]Clip_Rect,
    overlay_stack: [dynamic]Paint_Overlay_State,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}

paint_clip_rect :: proc(box: Bounds, axes: Clip_Axes,
    viewport: Clip_Rect) -> Clip_Rect {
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

Paint_Clip_State :: struct {
    rect: Clip_Rect,
    rounded_index: u32,
}

Paint_Overlay_State :: struct {
    value: [4]f32,
    index: u32,
}

Paint_Build :: struct {
    frame: ^Paint_Frame,
    clip: Paint_Clip_State,
    overlay: Paint_Overlay_State,
    failed: bool,
}

paint_color :: proc(build: ^Paint_Build, color: Color, bounds: Bounds) -> Paint_Color {
    if !color_valid(color) {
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

paint_append :: proc(build: ^Paint_Build, command: Paint_Command) -> bool {
    frame := build.frame
    if build.failed {return false}
    resolved := command
    resolved.clip = build.clip.rect
    resolved.rounded_clip_index = build.clip.rounded_index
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

paint_overlay_start :: proc(build: ^Paint_Build, color: Color, bounds: Bounds) -> bool {
    stack := &build.overlay
    if _, error := append(&build.frame.overlay_stack, stack^); error != nil {
        log_error("Paint: could not allocate an overlay scope", "frame rejected", "")
        return false
    }
    switch value in color {
    case RGBA:
        tint := color_to_linear(value)
        tint.rgb *= tint.a
        if stack.index == 0 {
            keep := 1 - tint.a
            stack.value.rgb = stack.value.rgb * keep + tint.rgb
            stack.value.a *= keep
            return true
        }
        node, ok := paint_overlay_node(build, {
            parent = stack.index,
            tint = tint,
        })
        if !ok { return false }
        stack.index = node
    case Gradient:
        gradient := paint_color(build, value, bounds).gradient
        if gradient == 0 { return !build.failed }
        node, ok := paint_overlay_node(build, {
            parent = stack.index,
            gradient = gradient,
        })
        if !ok { return false }
        stack.index = node
    }
    return true
}

paint_overlay_end :: proc(build: ^Paint_Build) -> bool {
    if len(build.frame.overlay_stack) == 0 {
        log_error("Paint: overlay end without a matching start", "frame rejected", "")
        return false
    }
    build.overlay = pop(&build.frame.overlay_stack)
    return true
}

@(private)
cover_image_uv :: proc(image_reference: ^Image_Reference, width, height: f32,
    box: Bounds) -> [4]f32 {
    if width <= 0 || height <= 0 || box.width <= 0 || box.height <= 0 {
        return {0, 0, 1, 1}
    }
    scale := max(box.width / width, box.height / height)
    zoom := max(image_reference.zoom, 1)
    crop_width := min(box.width / (scale * zoom), width)
    crop_height := min(box.height / (scale * zoom), height)
    left := clamp(image_reference.focus.x, 0, 1) * (width - crop_width)
    top := clamp(image_reference.focus.y, 0, 1) * (height - crop_height)
    return {left / width, top / height, (left + crop_width) / width, (top + crop_height) / height}
}

ui_paint_command :: proc(box: Bounds, radii: [4]f32,
    data: Paint_Data) -> Paint_Command {
    return {
        bounds = box, radii = radii,
        data = data,
    }
}

ui_paint_box_shadows :: proc(build: ^Paint_Build, style: ^Box_Style,
    box: Bounds, inset: bool) -> bool {
    shadows := paint_layers(&style.shadows)
    for shadow_index := len(shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := shadows[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_append(build, ui_paint_command(box, style.radii,
            Paint_Shadow{
                color = paint_color(build, shadow.color, {
                    box.x + shadow.offset.x + (shadow.inset ? shadow.spread : -shadow.spread),
                    box.y + shadow.offset.y + (shadow.inset ? shadow.spread : -shadow.spread),
                    max(box.width + (shadow.inset ? -2 : 2) * shadow.spread, 0),
                    max(box.height + (shadow.inset ? -2 : 2) * shadow.spread, 0),
                }), offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

ui_paint_image :: proc(build: ^Paint_Build, images: ^Images, box: Bounds,
    radii: [4]f32, image: ^Image_Reference) -> bool {
    if image == nil || image.image == INVALID_IMAGE_HANDLE {
        return true
    }
    entry := image_entry(images, image.image)
    if entry == nil {
        log_error("Paint: invalid image handle", "frame rejected", "")
        return false
    }
    if entry.status != .Ready {
        return true
    }
    uv := [4]f32{0, 0, 1, 1}
    if image.fit == .Cover {
        uv = cover_image_uv(image, f32(entry.width), f32(entry.height), box)
    }
    return paint_append(build, ui_paint_command(box, radii, Paint_Image{handle = image.image, uv = uv}))
}

ui_paint_box :: proc(build: ^Paint_Build, images: ^Images, style: ^Box_Style,
    box: Bounds) -> bool {
    if !ui_paint_box_shadows(build, style, box, false) {
        return false
    }
    if box.width > 0 && box.height > 0 {
        fill := paint_color(build, style.color, box)
        if build.failed || (paint_color_visible(fill) &&
           !paint_append(build, ui_paint_command(box, style.radii, Paint_Rect{fill = fill}))) {
            return false
        }
    }
    if !ui_paint_image(build, images, box, style.radii, &style.image) {
        return false
    }
    if !ui_paint_box_shadows(build, style, box, true) {
        return false
    }
    for ring in paint_layers(&style.borders) {
        width := resolve_edges(ring.width)
        if !paint_append(build, ui_paint_command(box, style.radii,
            Paint_Border{
                inset = ring.inset,
                width = {
                    width.left, width.top, width.right, width.bottom,
                },
                color = paint_color(build, ring.color, box),
            })) {
            return false
        }
    }
    return true
}

@(private)
rich_text_paint :: proc(build: ^Paint_Build, rich: ^Rich_Text, bounds: Bounds, state: ^State) -> bool {
    colors, err := make([]Paint_Color, len(rich.ranges), scratch_allocator(&state.scratch))
    if err != nil {return false}
    for range, index in rich.ranges {colors[index] = paint_color(build, range.color, bounds)}
    if build.failed {return false}
    for placed in rich.runs {
        glyphs := placed.run.glyphs
        start := 0
        box := Bounds{bounds.x + placed.x, bounds.y + placed.y, placed.run.width, placed.run.height}
        for start < len(glyphs) {
            color := colors[rich_text_range(rich.ranges, placed.first + int(glyphs[start].text_offset))]
            end := start + 1
            for end < len(glyphs) &&
                colors[rich_text_range(rich.ranges, placed.first + int(glyphs[end].text_offset))] == color {end += 1}
            if paint_color_visible(color) &&
               !paint_append(build, ui_paint_command(box, {},
                    Paint_Text{run = {glyphs = glyphs[start:end]}, color = color})) {return false}
            start = end
        }
    }
    return true
}

build_paint_frame :: proc(state: ^State, frame: ^Paint_Frame, viewport: Clip_Rect) -> (built: bool) {
	clear(&frame.commands)
	clear(&frame.gradients)
	clear(&frame.overlay_nodes)
	clear(&frame.overlay_stack)
	layout := &state.layout
	frame.clips = layout.clips[:]
	if resize(&frame.clip_rects, len(frame.clips)) != nil {return false}
	frame.clip_rects[0] = viewport
	for index in 1 ..< len(frame.clips) {
		clip := &frame.clips[index]
		next := paint_clip_rect(clip.bounds, clip.axes, viewport)
		outer := frame.clip_rects[clip.parent_index]
		frame.clip_rects[index] = {
			max(next.left, outer.left), max(next.top, outer.top),
			min(next.right, outer.right), min(next.bottom, outer.bottom),
		}
	}
	defer if !built {clear(&frame.commands)}
	build := Paint_Build{
		frame = frame, clip = {rect = viewport}, overlay = {value = PAINT_OVERLAY_NONE},
	}
	for event in layout.order {
		index := abs(event)
		element := &layout.elements[index]
		style := element.box
		if event < 0 {
			if style != nil && style.overlay != nil && !paint_overlay_end(&build) {return false}
			continue
		}
		clip := element.parent_clip
		build.clip = {frame.clip_rects[clip], clip}
		bounds := frame_element_bounds(layout, index)
		if style != nil {
			if style.overlay != nil && !paint_overlay_start(&build, style.overlay, bounds) {return false}
			if !ui_paint_box(&build, &state.images, style, bounds) {return false}
		}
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
				   !paint_append(&build, ui_paint_command(
						{x, y + (height - run.height) / 2, run.width, run.height}, {},
						Paint_Text{run = run, color = color},
					)) {return false}
				y += height
			}
		}
		if rich := element.rich_text; rich != nil && !rich_text_paint(&build, rich, bounds, state) {return false}
	}
	if len(frame.overlay_stack) != 0 {
		log_error("Paint: unbalanced scopes", "frame rejected", "check scope nesting")
		return false
	}
	return !build.failed
}
