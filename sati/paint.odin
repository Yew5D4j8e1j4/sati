package sati

import "core:math"
import CLAY "../clay"
import "core:mem"

PAINT_COMMAND_CAPACITY :: #config(SATI_PAINT_COMMAND_CAPACITY, 4096)
#assert(PAINT_COMMAND_CAPACITY > 0)
PAINT_OVERLAY_DEPTH_MAX :: 16

Clip_Rect :: struct {
    left, top, right, bottom: f32,
}

// Geometry and color are independent. Solids stay inline; gradients are shared by index.
Paint_Color :: struct {
    solid: Solid_Color,
    gradient: u32, // 1-based frame-local index; zero uses solid
}

Paint_Gradient :: struct {
    bounds: Bounds,
    angle_degrees: f32,
    stops: []Gradient_Color_Stop,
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
    overlay_index: u32, // 1-based overlay chain; zero uses the affine overlay
    data: Paint_Data,
}

PAINT_OVERLAY_NODE_CAPACITY :: 1024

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
    commands: [PAINT_COMMAND_CAPACITY]Paint_Command,
    command_count: u32,
    clips: []Clip_Geometry,
    gradients: []Paint_Gradient,
    gradient_stops: []Gradient_Color_Stop,
    gradient_count: u32,
    overlay_nodes: [PAINT_OVERLAY_NODE_CAPACITY]Paint_Overlay_Node,
    overlay_node_count: u32,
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

Paint_Clip_Stack :: struct {
    rects: [CLIP_DEPTH_MAX]Clip_Rect,
    saved_rounded_indices: [CLIP_DEPTH_MAX]u32,
    depth: u32,
    rounded_index: u32,
}

Paint_Overlay_Stack :: struct {
    saved: [PAINT_OVERLAY_DEPTH_MAX][4]f32,
    saved_indices: [PAINT_OVERLAY_DEPTH_MAX]u32,
    depth: u32,
    value: [4]f32, // collapsed solid prefix, before the first gradient
    index: u32, // innermost overlay node, 1-based
}

Paint_Build :: struct {
    frame: ^Paint_Frame,
    viewport: Clip_Rect,
    clips: Paint_Clip_Stack,
    overlays: Paint_Overlay_Stack,
    gradient_stop_limit: int,
    failed: bool,
}

paint_color :: proc(build: ^Paint_Build, #by_ptr color: Color, bounds: Bounds) -> Paint_Color {
    switch value in color {
    case Solid_Color:
        return {solid = value}
    case Gradient:
        if value.kind == .None {return {}}
        assert(value.count >= 2 && value.count <= GRADIENT_STOP_MAX)
        if int(value.count) > build.gradient_stop_limit {
            if !build.failed {
                log_warning("Paint: gradient exceeds the configured stop limit", "frame discarded",
                    "increase Limits.gradient_stops before init")
            }
            build.failed = true
            return {}
        }
        frame := build.frame
        if int(frame.gradient_count) == len(frame.gradients) {
            if !build.failed {
                log_warning("Paint: too many gradient paints", "frame discarded",
                    "increase Limits.gradient_paints before init")
            }
            build.failed = true
            return {}
        }
        start := int(frame.gradient_count) * build.gradient_stop_limit
        stops := frame.gradient_stops[start:start + int(value.count)]
        for &stop, i in stops { stop = value.stops[i] }
        frame.gradients[frame.gradient_count] = {bounds = bounds, angle_degrees = value.angle_degrees, stops = stops}
        frame.gradient_count += 1
        return {gradient = frame.gradient_count}
    }
    return {}
}

paint_color_visible :: proc(color: Paint_Color) -> bool {
    return color.gradient != 0 || color.solid.a > 0
}

// Paint colors use sRGB 0..255. Overlay coefficients and GPU blending use linear light.
srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

paint_color_linear :: proc(color: Solid_Color) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

paint_append :: proc(build: ^Paint_Build, command: Paint_Command) -> bool {
    frame := build.frame
    if build.failed || frame.command_count >= PAINT_COMMAND_CAPACITY { return false }
    resolved := command
    resolved.clip = build.clips.depth > 0 ? build.clips.rects[build.clips.depth - 1] : build.viewport
    resolved.rounded_clip_index = build.clips.rounded_index
    resolved.overlay = build.overlays.value
    resolved.overlay_index = build.overlays.index
    frame.commands[frame.command_count] = resolved
    frame.command_count += 1
    return true
}

paint_clip_start :: proc(build: ^Paint_Build, bounds: Bounds, axes: Clip_Axes, clip_index: u32) -> bool {
    if build.clips.depth == CLIP_DEPTH_MAX || clip_index >= u32(len(build.frame.clips)) {
        return false
    }
    next := paint_clip_rect(bounds, axes, build.viewport)
    if build.clips.depth > 0 {
        outer := build.clips.rects[build.clips.depth - 1]
        next = {max(next.left, outer.left), max(next.top, outer.top),
                min(next.right, outer.right), min(next.bottom, outer.bottom)}
    }
    build.clips.rects[build.clips.depth] = next
    build.clips.saved_rounded_indices[build.clips.depth] = build.clips.rounded_index
    if clip_index != 0 { build.clips.rounded_index = clip_index }
    build.clips.depth += 1
    return true
}

paint_clip_end :: proc(build: ^Paint_Build) -> bool {
    if build.clips.depth == 0 { return false }
    build.clips.depth -= 1
    build.clips.rounded_index = build.clips.saved_rounded_indices[build.clips.depth]
    return true
}

@(private)
paint_overlay_node :: proc(build: ^Paint_Build, node: Paint_Overlay_Node) -> (u32, bool) {
    frame := build.frame
    if frame.overlay_node_count == PAINT_OVERLAY_NODE_CAPACITY {
        log_warning("Paint: too many overlay nodes", "frame discarded", "PAINT_OVERLAY_NODE_CAPACITY exceeded")
        return 0, false
    }
    frame.overlay_nodes[frame.overlay_node_count] = node
    frame.overlay_node_count += 1
    return frame.overlay_node_count, true
}

paint_overlay_start :: proc(build: ^Paint_Build, color: Color, bounds: Bounds) -> bool {
    stack := &build.overlays
    if stack.depth == PAINT_OVERLAY_DEPTH_MAX { return false }
    stack.saved[stack.depth] = stack.value
    stack.saved_indices[stack.depth] = stack.index
    stack.depth += 1
    switch value in color {
    case Solid_Color:
        tint := paint_color_linear(value)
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
    stack := &build.overlays
    if stack.depth == 0 { return false }
    stack.depth -= 1
    stack.value = stack.saved[stack.depth]
    stack.index = stack.saved_indices[stack.depth]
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

paint_radii :: proc(radius: CLAY.CornerRadius) -> [4]f32 {
    return {radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft}
}

ui_paint_command :: proc(box: CLAY.BoundingBox, radius: CLAY.CornerRadius,
    data: Paint_Data) -> Paint_Command {
    return {
        bounds = box, radii = paint_radii(radius),
        data = data,
    }
}

ui_paint_box_shadows :: proc(build: ^Paint_Build, style: ^Box_Style,
    box: CLAY.BoundingBox, radius: CLAY.CornerRadius, inset: bool) -> bool {
    for shadow_index := len(style.shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := style.shadows[shadow_index]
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

ui_paint_image :: proc(build: ^Paint_Build, ui: ^State, box: Bounds,
    radius: CLAY.CornerRadius, image: ^Image_Reference) -> bool {
    if image == nil || image.magic != IMAGE_REFERENCE_MAGIC || image.image == INVALID_IMAGE_HANDLE {
        return true
    }
    uv := [4]f32{0, 0, 1, 1}
    if image.fit == .Cover {
        width, height := image_size(image.image, ui.owner)
        uv = cover_image_uv(image, width, height, box)
    }
    return paint_append(build, ui_paint_command(box, radius, Paint_Image{handle = image.image, uv = uv}))
}

ui_paint_box :: proc(build: ^Paint_Build, ui: ^State, command: CLAY.RenderCommand) -> bool {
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
    if !ui_paint_image(build, ui, box, radius, &style.image) {
        return false
    }
    if !ui_paint_box_shadows(build, style, box, radius, true) {
        return false
    }
    for ring in style.borders {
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

ui_paint_build :: proc(ui: ^State, commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	frame: ^Paint_Frame, viewport: Clip_Rect, geometry: []Clip_Geometry) -> bool {
	frame.command_count = 0
	frame.gradient_count = 0
	frame.gradients = ui.paint_gradients
	frame.gradient_stops = ui.paint_gradient_stops
	frame.overlay_node_count = 0
	frame.clips = geometry
	build := Paint_Build{
		frame = frame, viewport = viewport, overlays = {value = PAINT_OVERLAY_NONE},
		gradient_stop_limit = ui.limits.gradient_stops,
	}
	for i in 0 ..< ui.text_paint_count {
		ui.text_paints[i].paint = {}
	}
	for command_index in 0 ..< int(commands.length) {
		command := CLAY.RenderCommandArray_Get(commands, i32(command_index))^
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
			run, shaped := font_shape(&ui.fonts, data.fontId, data.fontSize, ui.layout.pixel_density,
				f32(data.letterSpacing), value, mem.arena_allocator(&ui.scratch))
			if !shaped { frame.command_count = 0; return false }
			color := Paint_Color{solid = data.textColor}
			if index := clay_paint_marker_index(data.textColor, ui.text_paint_count); index >= 0 {
				style := &ui.text_paints[index]
				if style.paint.gradient == 0 {
					// Each wrapped line shares the layout element's bounds, even
					// when Clay culled the rest of the block.
					element := CLAY.GetElementData({id = style.id})
					if !element.found {frame.command_count = 0; return false}
					style.paint = paint_color(&build, style.color, element.boundingBox)
				}
				color = style.paint
			}
			ok = paint_append(&build, ui_paint_command(command.boundingBox, {},
				Paint_Text{run = run, color = color}))
		case .Image:
			data := command.renderData.image
			ok = ui_paint_image(&build, ui, command.boundingBox, data.cornerRadius, cast(^Image_Reference)data.imageData)
		case .Custom:
			ok = ui_paint_box(&build, ui, command)
		case .ScissorStart:
			clip_index := ui_clip_index(&ui.layout, command.id)
			axes := Clip_Axes{command.renderData.clip.horizontal, command.renderData.clip.vertical}
			if !axes.horizontal && !axes.vertical { axes = {true, true} }
			ok = paint_clip_start(&build, command.boundingBox, axes, clip_index)
		case .ScissorEnd:
			ok = paint_clip_end(&build)
		case .OverlayColorStart:
			tint := command.renderData.overlayColor.color
			if gradient := ui_overlay_paint(ui, tint, command.id); gradient != nil {
				// Clay's overlay start command has no bounding box of its own.
				data := CLAY.GetElementData({id = command.id})
				ok = data.found && paint_overlay_start(&build, gradient^, data.boundingBox)
			} else {
				ok = paint_overlay_start(&build, tint, {})
			}
		case .OverlayColorEnd:
			ok = paint_overlay_end(&build)
		}
		if !ok { frame.command_count = 0; return false }
	}
	if build.clips.depth != 0 || build.overlays.depth != 0 {
		frame.command_count = 0
		log_warning("Paint: unbalanced scopes", "frame discarded", "check scope nesting")
		return false
	}
	return true
}
