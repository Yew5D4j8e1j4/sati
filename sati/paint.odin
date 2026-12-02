package sati

import CLAY "../clay"
import "core:math"

Clip_Rect :: struct {
    left, top, right, bottom: f32,
}

// Geometry and color are independent. Solids stay inline; gradients are shared by index.
Paint_Color :: struct {
    solid: RGBA,
    gradient: u32, // 1-based frame-local index; zero uses solid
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

Paint_Line :: struct {
    start, end: [2]f32,
    width: f32,
    color: Paint_Color,
}

Paint_Triangles :: struct {
    triangles: [][3][2]f32,
    origin: [2]f32,
    color: Paint_Color,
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
    Paint_Line,
    Paint_Triangles,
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
    overlay_index: u32, // 1-based overlay chain; zero uses the affine overlay
    data: Paint_Data,
}

// One tint layer in a bounded overlay chain. Chain nodes are shared by every
// command inside the overlay instead of being copied per instance.
Paint_Overlay_Node :: struct {
    parent: u32,
    gradient: u32, // 1-based gradient index; zero uses tint
    padding: [2]u32, // std430 keeps the vec4 tint 16-byte aligned
    tint: [4]f32, // premultiplied linear light
}
#assert(size_of(Paint_Overlay_Node) == 32)

Paint_Frame :: struct {
    commands: [dynamic]Paint_Command,
    clips: []Clip_Geometry,
    gradients: [dynamic]Paint_Gradient,
    overlay_nodes: [dynamic]Paint_Overlay_Node,
    clip_stack: [dynamic]Paint_Clip_State,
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
    value: [4]f32, // collapsed solid prefix, before the first gradient
    index: u32, // innermost overlay node, 1-based
}

Paint_Build :: struct {
    frame: ^Paint_Frame,
    viewport: Clip_Rect,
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

// Paint colors use sRGB 0..255. Overlay coefficients and GPU blending use linear light.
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

paint_clip_start :: proc(build: ^Paint_Build, bounds: Bounds, axes: Clip_Axes, clip_index: u32) -> bool {
    if clip_index != 0 && u64(clip_index) >= u64(len(build.frame.clips)) {
        log_error("Paint: invalid clip geometry index", "frame rejected", "")
        return false
    }
    if _, error := append(&build.frame.clip_stack, build.clip); error != nil {
        log_error("Paint: could not allocate a clip scope", "frame rejected", "")
        return false
    }
    next := paint_clip_rect(bounds, axes, build.viewport)
    outer := build.clip.rect
    build.clip.rect = {max(next.left, outer.left), max(next.top, outer.top),
                       min(next.right, outer.right), min(next.bottom, outer.bottom)}
    if clip_index != 0 {build.clip.rounded_index = clip_index}
    return true
}

paint_clip_end :: proc(build: ^Paint_Build) -> bool {
    if len(build.frame.clip_stack) == 0 {
        log_error("Paint: clip end without a matching start", "frame rejected", "")
        return false
    }
    build.clip = pop(&build.frame.clip_stack)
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
    box: CLAY.BoundingBox) -> [4]f32 {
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

ui_paint_command :: proc(box: CLAY.BoundingBox, radius: CLAY.CornerRadius,
    data: Paint_Data) -> Paint_Command {
    return {
        bounds = box, radii = corner_radii(radius),
        data = data,
    }
}

ui_paint_box_shadows :: proc(build: ^Paint_Build, style: ^Box_Style,
    box: CLAY.BoundingBox, radius: CLAY.CornerRadius, inset: bool) -> bool {
    shadows := paint_layers(&style.shadows)
    for shadow_index := len(shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := shadows[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_append(build, ui_paint_command(box, radius,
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
    radius: CLAY.CornerRadius, image: ^Image_Reference) -> bool {
    if image == nil || image.magic != IMAGE_REFERENCE_MAGIC || image.image == INVALID_IMAGE_HANDLE {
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
    return paint_append(build, ui_paint_command(box, radius, Paint_Image{handle = image.image, uv = uv}))
}

ui_paint_box :: proc(build: ^Paint_Build, images: ^Images, command: CLAY.RenderCommand) -> bool {
    style := cast(^Box_Style)command.renderData.custom.customData
    if style == nil || style.magic != BOX_STYLE_MAGIC {
        log_warning("Paint: unknown custom style", "custom command ignored",
            "BOX_STYLE_MAGIC identifies Sati's box decoration")
        return true
    }
    box := command.boundingBox
    radius := command.renderData.custom.cornerRadius
    if !ui_paint_box_shadows(build, style, box, radius, false) {
        return false
    }
    if box.width > 0 && box.height > 0 {
        fill := paint_color(build, style.color, box)
        if build.failed || (paint_color_visible(fill) &&
           !paint_append(build, ui_paint_command(box, radius, Paint_Rect{fill = fill}))) {
            return false
        }
    }
    if !ui_paint_image(build, images, box, radius, &style.image) {
        return false
    }
    if !ui_paint_box_shadows(build, style, box, radius, true) {
        return false
    }
    for ring in paint_layers(&style.borders) {
        width := resolve_edges(ring.width)
        if !paint_append(build, ui_paint_command(box, radius,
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
canvas_paint :: proc(build: ^Paint_Build, drawing: ^Canvas, bounds: Bounds) -> bool {
    previous := build.clip.rect
    build.clip.rect = {
        max(previous.left, bounds.x), max(previous.top, bounds.y),
        min(previous.right, bounds.x + bounds.width), min(previous.bottom, bounds.y + bounds.height),
    }
    defer build.clip.rect = previous
    origin := [2]f32{bounds.x, bounds.y}
    shapes: for primitive in drawing.primitives {
        rect: Draw_Rect
        switch shape in primitive {
        case Draw_Path:
            return false
        case Draw_Triangles:
            if len(shape.triangles) == 0 {continue}
            low := [2]f32{max(f32), max(f32)}
            high := -low
            for triangle in shape.triangles {
                for vertex in triangle {
                    if !path_coordinate_valid(vertex.x) || !path_coordinate_valid(vertex.y) {continue shapes}
                    low = {min(low.x, vertex.x), min(low.y, vertex.y)}
                    high = {max(high.x, vertex.x), max(high.y, vertex.y)}
                }
            }
            box := Bounds{origin.x + low.x, origin.y + low.y, high.x - low.x, high.y - low.y}
            fill := paint_color(build, shape.color, box)
            if paint_color_visible(fill) &&
               !paint_append(build, {bounds = box, data = Paint_Triangles{shape.triangles, origin, fill}}) {return false}
            continue
        case Draw_Rect:
            rect = shape
        case Draw_Circle:
            rect = {{shape.center.x - shape.radius, shape.center.y - shape.radius,
                shape.radius * 2, shape.radius * 2}, shape.radius, shape.color}
        case Draw_Line:
            if shape.width <= 0 {continue}
            for coordinate in ([5]f32{shape.width, shape.start.x, shape.start.y, shape.end.x, shape.end.y}) {
                if math.is_nan(coordinate) || math.is_inf(coordinate) {continue shapes}
            }
            start, end := origin + shape.start, origin + shape.end
            radius := shape.width * 0.5
            left, top := min(start.x, end.x) - radius, min(start.y, end.y) - radius
            right, bottom := max(start.x, end.x) + radius, max(start.y, end.y) + radius
            box := Bounds{left, top, right - left, bottom - top}
            fill := paint_color(build, shape.color, box)
            if paint_color_visible(fill) &&
               !paint_append(build, {bounds = box, data = Paint_Line{start, end, shape.width, fill}}) {return false}
            continue
        }
        if rect.bounds.width <= 0 || rect.bounds.height <= 0 {continue}
        for coordinate in ([5]f32{rect.bounds.x, rect.bounds.y, rect.bounds.width, rect.bounds.height, rect.radius}) {
            if math.is_nan(coordinate) || math.is_inf(coordinate) {continue shapes}
        }
        box := rect.bounds
        box.x += origin.x
        box.y += origin.y
        radius := max(rect.radius, 0)
        fill := paint_color(build, rect.color, box)
        if paint_color_visible(fill) &&
           !paint_append(build, {bounds = box, radii = {radius, radius, radius, radius}, data = Paint_Rect{fill}}) {
            return false
        }
    }
    return !build.failed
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

build_paint_frame :: proc(state: ^State, commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	frame: ^Paint_Frame, viewport: Clip_Rect, geometry: []Clip_Geometry) -> (built: bool) {
	clear(&frame.commands)
	clear(&frame.gradients)
	clear(&frame.overlay_nodes)
	clear(&frame.clip_stack)
	clear(&frame.overlay_stack)
	frame.clips = geometry
	defer if !built {clear(&frame.commands)}
	build := Paint_Build{
		frame = frame, viewport = viewport, clip = {rect = viewport}, overlay = {value = PAINT_OVERLAY_NONE},
	}
	for command_index in 0 ..< commands.length {
		command := CLAY.RenderCommandArray_Get(commands, command_index)^
		ok := true
		switch command.commandType {
		case .None:
		case .Rectangle:
			data := command.renderData.rectangle
			ok = paint_append(&build, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Rect{fill = {solid = data.backgroundColor}}))
		case .Border:
			data := command.renderData.border
			ok = paint_append(&build, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Border{
					color = {solid = data.color},
					width = {f32(data.width.left), f32(data.width.top),
					                f32(data.width.right), f32(data.width.bottom)},
				}))
		case .Text:
			data := command.renderData.text
			value := string(data.stringContents.chars[:int(data.stringContents.length)])
			run, shaped := shape_text(&state.fonts, data.fontId, data.fontSize, state.layout.pixel_density,
				f32(data.letterSpacing), value, scratch_allocator(&state.scratch))
			if !shaped {
				log_error("Paint: text shaping failed", "frame rejected", "")
				return false
			}
			color := Paint_Color{solid = data.textColor}
			if index := clay_paint_marker_index(data.textColor, len(state.text_paints)); index >= 0 {
				style := &state.text_paints[index]
				if style.paint.gradient == 0 {
					// Each wrapped line shares the layout element's bounds, even
					// when Clay culled the rest of the block.
					element := CLAY.GetElementData({id = style.id})
					if !element.found {
						log_error("Paint: missing gradient text bounds", "frame rejected", "")
						return false
					}
					style.paint = paint_color(&build, style.color, element.boundingBox)
				}
				color = style.paint
			}
			ok = paint_append(&build, ui_paint_command(command.boundingBox, {},
				Paint_Text{run = run, color = color}))
		case .Image:
			data := command.renderData.image
			ok = ui_paint_image(&build, &state.images, command.boundingBox, data.cornerRadius, cast(^Image_Reference)data.imageData)
		case .Custom:
			custom := command.renderData.custom.customData
			if custom != nil && (cast(^u32)custom)^ == PREPARED_TEXT_MAGIC {
				prepared := cast(^Prepared_Text)custom
				bounds := command.boundingBox
				ok = paint_append(&build, ui_paint_command(bounds, {},
					Paint_Text{run = prepared.run, color = paint_color(&build, prepared.color, bounds)}))
			} else if custom != nil && (cast(^u32)custom)^ == RICH_TEXT_MAGIC {
				ok = rich_text_paint(&build, cast(^Rich_Text)custom, command.boundingBox, state)
			} else if custom != nil && (cast(^u32)custom)^ == CANVAS_MAGIC {
				ok = canvas_paint(&build, cast(^Canvas)custom, command.boundingBox)
			} else {
				ok = ui_paint_box(&build, &state.images, command)
			}
		case .ScissorStart:
			clip_index := ui_clip_index(&state.layout, command.id)
			axes := Clip_Axes{command.renderData.clip.horizontal, command.renderData.clip.vertical}
			if !axes.horizontal && !axes.vertical { axes = {true, true} }
			ok = paint_clip_start(&build, command.boundingBox, axes, clip_index)
		case .ScissorEnd:
			ok = paint_clip_end(&build)
		case .OverlayColorStart:
			tint := command.renderData.overlayColor.color
			if gradient := ui_overlay_paint(state, tint, command.id); gradient != nil {
				// Clay's overlay start command has no bounding box of its own.
				data := CLAY.GetElementData({id = command.id})
				if !data.found {
					log_error("Paint: missing gradient overlay bounds", "frame rejected", "")
					return false
				}
				ok = paint_overlay_start(&build, gradient^, data.boundingBox)
			} else {
				ok = paint_overlay_start(&build, tint, {})
			}
		case .OverlayColorEnd:
			ok = paint_overlay_end(&build)
		}
		if !ok {return false}
	}
	if len(frame.clip_stack) != 0 || len(frame.overlay_stack) != 0 {
		log_error("Paint: unbalanced scopes", "frame rejected", "check scope nesting")
		return false
	}
	return !build.failed
}
