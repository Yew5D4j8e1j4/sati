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

Paint_Gradient :: struct {
    start, end: CLAY.Color,
    angle_degrees: f32,
}

Paint_Shadow :: struct {
    color: CLAY.Color,
    offset: [2]f32,
    blur, spread: f32,
    inset: bool,
}

Paint_Width :: struct {
    left, top, right, bottom: f32,
}

Paint_Rect :: struct {
    fill: CLAY.Color,
    border_color: CLAY.Color,
    border_width: Paint_Width,
}

Paint_Text :: struct {
    run: Text_Run,
    color: CLAY.Color,
}

Paint_Image :: struct {
    handle: Image_Handle,
    uv: [4]f32,
}

Paint_Border :: struct {
    inset: f32,
    width: Paint_Width,
    color: CLAY.Color,
}

Paint_Data :: union {
    Paint_Rect,
    Paint_Text,
    Paint_Image,
    Paint_Gradient,
    Paint_Shadow,
    Paint_Border,
}

Paint_Command :: struct {
    bounds: Bounds,
    radii: [4]f32,
    clip: Clip_Rect,
    rounded_clip_index: u32,
    overlay: [4]f32,
    data: Paint_Data,
}

Paint_Frame :: struct {
    commands: [PAINT_COMMAND_CAPACITY]Paint_Command,
    command_count: u32,
    clips: []Clip_Geometry,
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
    depth: u32,
    value: [4]f32,
}

Paint_Build :: struct {
    frame: ^Paint_Frame,
    viewport: Clip_Rect,
    clips: Paint_Clip_Stack,
    overlays: Paint_Overlay_Stack,
}

// Paint colors use sRGB 0..255. Overlay coefficients and GPU blending use linear light.
srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

paint_color_linear :: proc(color: CLAY.Color) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

paint_append :: proc(build: ^Paint_Build, command: Paint_Command) -> bool {
    frame := build.frame
    if frame.command_count >= PAINT_COMMAND_CAPACITY { return false }
    resolved := command
    resolved.clip = build.clips.depth > 0 ? build.clips.rects[build.clips.depth - 1] : build.viewport
    resolved.rounded_clip_index = build.clips.rounded_index
    resolved.overlay = build.overlays.value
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

paint_overlay_start :: proc(build: ^Paint_Build, color: CLAY.Color) -> bool {
    if build.overlays.depth == PAINT_OVERLAY_DEPTH_MAX { return false }
    build.overlays.saved[build.overlays.depth] = build.overlays.value
    build.overlays.depth += 1
    tint := paint_color_linear(color)
    keep := 1 - tint[3]
    build.overlays.value = {
        build.overlays.value[0] * keep + tint[0] * tint[3],
        build.overlays.value[1] * keep + tint[1] * tint[3],
        build.overlays.value[2] * keep + tint[2] * tint[3],
        build.overlays.value[3] * keep,
    }
    return true
}

paint_overlay_end :: proc(build: ^Paint_Build) -> bool {
    if build.overlays.depth == 0 { return false }
    build.overlays.depth -= 1
    build.overlays.value = build.overlays.saved[build.overlays.depth]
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
    for shadow_index := style.shadows.count - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := style.shadows.items[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_append(build, ui_paint_command(box, radius,
            Paint_Shadow{
                color = shadow.color, offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

ui_paint_box :: proc(build: ^Paint_Build, command: CLAY.RenderCommand) -> bool {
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
    if style.gradient.kind == .Linear {
        if !paint_append(build, ui_paint_command(box, radius, Paint_Gradient{
                start = style.gradient.start,
                end = style.gradient.end,
                angle_degrees = style.gradient.angle_degrees,
            })) { return false }
    } else if style.fill.a > 0 && box.width > 0 && box.height > 0 {
        if !paint_append(build, ui_paint_command(box, radius,
            Paint_Rect{fill = style.fill})) { return false }
    }
    if !ui_paint_box_shadows(build, style, box, radius, true) {
        return false
    }
    for border_index in 0 ..< style.borders.count {
        ring := style.borders.items[border_index]
        width := ring.width
        if !paint_append(build, ui_paint_command(box, radius,
            Paint_Border{
                inset = ring.inset,
                width = {
                    width.left, width.top, width.right, width.bottom,
                },
                color = ring.color,
            })) {
            return false
        }
    }
    return true
}

ui_paint_build :: proc(ui: ^State, commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	frame: ^Paint_Frame, viewport: Clip_Rect, geometry: []Clip_Geometry) -> bool {
	frame.command_count = 0
	frame.clips = geometry
	build := Paint_Build{
		frame = frame, viewport = viewport, overlays = {value = PAINT_OVERLAY_NONE},
	}
	for command_index in 0 ..< int(commands.length) {
		command := CLAY.RenderCommandArray_Get(commands, i32(command_index))^
		ok := true
		switch command.commandType {
		case .None:
		case .Rectangle:
			data := command.renderData.rectangle
			ok = paint_append(&build, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Rect{fill = data.backgroundColor}))
		case .Border:
			data := command.renderData.border
			ok = paint_append(&build, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Rect{
					border_color = data.color,
					border_width = {f32(data.width.left), f32(data.width.top),
					                f32(data.width.right), f32(data.width.bottom)},
				}))
		case .Text:
			data := command.renderData.text
			value := string(data.stringContents.chars[:int(data.stringContents.length)])
			run, shaped := font_shape(&ui.fonts, data.fontId, data.fontSize, ui.layout.pixel_density,
				f32(data.letterSpacing), value, mem.arena_allocator(&ui.scratch))
			if !shaped { frame.command_count = 0; return false }
			ok = paint_append(&build, ui_paint_command(command.boundingBox, {},
				Paint_Text{run = run, color = data.textColor}))
		case .Image:
			data := command.renderData.image
			image_reference := cast(^Image_Reference)data.imageData
			if image_reference != nil && image_reference.magic == IMAGE_REFERENCE_MAGIC {
				uv := [4]f32{0, 0, 1, 1}
				if image_reference.fit == .Cover {
					width, height := image_size(image_reference.image, ui.owner)
					uv = cover_image_uv(image_reference, width, height, command.boundingBox)
				}
				ok = paint_append(&build, ui_paint_command(command.boundingBox, data.cornerRadius,
					Paint_Image{
						handle = image_reference.image, uv = uv,
					}))
			}
		case .Custom:
			ok = ui_paint_box(&build, command)
		case .ScissorStart:
			clip_index: u32
			for candidate_index: u32 = 1; candidate_index < ui.layout.ui_clip_count; candidate_index += 1 {
				if ui.layout.ui_clips[candidate_index].id == command.id { clip_index = candidate_index; break }
			}
			axes := Clip_Axes{command.renderData.clip.horizontal, command.renderData.clip.vertical}
			if !axes.horizontal && !axes.vertical { axes = {true, true} }
			ok = paint_clip_start(&build, command.boundingBox, axes, clip_index)
		case .ScissorEnd:
			ok = paint_clip_end(&build)
		case .OverlayColorStart:
			ok = paint_overlay_start(&build, command.renderData.overlayColor.color)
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
