package sati

import "core:math"
import CLAY "../clay"
import "core:mem"

PAINT_COMMAND_CAPACITY :: #config(SATI_PAINT_COMMAND_CAPACITY, 4096)
#assert(PAINT_COMMAND_CAPACITY > 0)
PAINT_CLIP_DEPTH_MAX :: CLIP_DEPTH_MAX
PAINT_OVERLAY_DEPTH_MAX :: 16

Paint_Bounds :: Bounds

Clip_Rect :: struct {
    left, top, right, bottom: f32,
}

Paint_Axes :: Clip_Axes

Paint_Clip :: Clip_Geometry

Paint_Color :: struct {
    r, g, b, a: f32,
}

Paint_Gradient :: struct {
    start, end: Paint_Color,
    angle_degrees: f32,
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
    border_color: Paint_Color,
    border_width: Paint_Width,
}

Paint_Text :: struct {
    run: Text_Run,
    color: Paint_Color,
}

Paint_Image :: struct {
    handle: rawptr,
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
    Paint_Gradient,
    Paint_Shadow,
    Paint_Border,
}

Paint_Command :: struct {
    bounds: Paint_Bounds,
    radii: [4]f32,
    clip: Clip_Rect,
    rounded_clip_index: u32,
    overlay: [4]f32,
    data: Paint_Data,
}

Paint_Frame :: struct {
    commands: [PAINT_COMMAND_CAPACITY]Paint_Command,
    command_count: u32,
    clips: [CLIP_CAPACITY]Paint_Clip,
    clip_count: u32,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}


paint_clip_rect :: proc(box: Paint_Bounds, axes: Paint_Axes,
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

paint_add :: proc(frame: ^Paint_Frame, command: Paint_Command) -> bool {
    if frame.command_count >= PAINT_COMMAND_CAPACITY {
        return false
    }
    frame.commands[frame.command_count] = command
    frame.command_count += 1
    return true
}

Paint_Source_Kind :: enum { Shape, Clip_Start, Clip_End, Overlay_Start, Overlay_End }

Paint_Source_Command :: struct {
	kind: Paint_Source_Kind,
	command: Paint_Command,
	clip_index: u32,
	axes: Paint_Axes,
	color: Paint_Color,
}

Paint_Source :: struct {
	commands: [PAINT_COMMAND_CAPACITY]Paint_Source_Command,
	command_count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}

paint_source_add :: proc(source: ^Paint_Source, command: Paint_Command) -> bool {
	if source.command_count == PAINT_COMMAND_CAPACITY { return false }
	source.commands[source.command_count] = {kind = .Shape, command = command}
	source.command_count += 1
	return true
}

paint_source_scope :: proc(source: ^Paint_Source, command: Paint_Source_Command) -> bool {
	if source.command_count == PAINT_COMMAND_CAPACITY { return false }
	source.commands[source.command_count] = command
	source.command_count += 1
	return true
}

Paint_Clip_Stack :: struct {
    rects: [PAINT_CLIP_DEPTH_MAX]Clip_Rect,
    saved_rounded_indices: [PAINT_CLIP_DEPTH_MAX]u32,
    depth: u32,
    rounded_index: u32,
}
Paint_Overlay_Stack :: struct {
    saved: [PAINT_OVERLAY_DEPTH_MAX][4]f32,
    depth: u32,
    value: [4]f32,
}
// Paint colors use sRGB 0..255. Overlay coefficients and GPU blending use linear light.
srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

paint_overlay_color :: proc(color: Paint_Color) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

paint_build :: proc(source: ^Paint_Source, frame: ^Paint_Frame, viewport: Clip_Rect) -> bool {
	assert(source != nil && frame != nil)
	frame.command_count = 0
	frame.clip_count = source.clip_count
	frame.clips = source.clips
	clips: Paint_Clip_Stack
	overlays := Paint_Overlay_Stack{value = PAINT_OVERLAY_NONE}
	for command_index: u32 = 0; command_index < source.command_count; command_index += 1 {
		item := &source.commands[command_index]
		switch item.kind {
		case .Shape:
			command := item.command
			command.clip = clips.depth > 0 ? clips.rects[clips.depth - 1] : viewport
			command.rounded_clip_index = clips.rounded_index
			command.overlay = overlays.value
			if !paint_add(frame, command) { frame.command_count = 0; return false }
		case .Clip_Start:
			if clips.depth == PAINT_CLIP_DEPTH_MAX || item.clip_index >= frame.clip_count {
				frame.command_count = 0; return false
			}
			next := paint_clip_rect(item.command.bounds, item.axes, viewport)
			if clips.depth > 0 {
				outer := clips.rects[clips.depth - 1]
				next = {max(next.left, outer.left), max(next.top, outer.top),
				        min(next.right, outer.right), min(next.bottom, outer.bottom)}
			}
			clips.rects[clips.depth] = next
			clips.saved_rounded_indices[clips.depth] = clips.rounded_index
			if item.clip_index != 0 { clips.rounded_index = item.clip_index }
			clips.depth += 1
		case .Clip_End:
			if clips.depth == 0 { frame.command_count = 0; return false }
			clips.depth -= 1
			clips.rounded_index = clips.saved_rounded_indices[clips.depth]
		case .Overlay_Start:
			if overlays.depth == PAINT_OVERLAY_DEPTH_MAX { frame.command_count = 0; return false }
			overlays.saved[overlays.depth] = overlays.value
			overlays.depth += 1
			tint := paint_overlay_color(item.color)
			keep := 1 - tint[3]
			overlays.value = {
				overlays.value[0] * keep + tint[0] * tint[3],
				overlays.value[1] * keep + tint[1] * tint[3],
				overlays.value[2] * keep + tint[2] * tint[3],
				overlays.value[3] * keep,
			}
		case .Overlay_End:
			if overlays.depth == 0 { frame.command_count = 0; return false }
			overlays.depth -= 1
			overlays.value = overlays.saved[overlays.depth]
		}
	}
	if clips.depth != 0 || overlays.depth != 0 {
		frame.command_count = 0
		log_warning("Paint: unbalanced scopes", "frame discarded", "check scope nesting")
		return false
	}
	return true
}

@(private)
ui_image_uv :: proc(image_reference: ^Image_Reference, width, height: f32,
    box: CLAY.BoundingBox) -> [4]f32 {
    if image_reference.fit != .Cover || width <= 0 || height <= 0 ||
       box.width <= 0 || box.height <= 0 {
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



paint_color :: proc(color: CLAY.Color) -> Paint_Color {
    return {color.r, color.g, color.b, color.a}
}

paint_bounds :: proc(box: CLAY.BoundingBox) -> Paint_Bounds {
    return {box.x, box.y, box.width, box.height}
}

paint_radii :: proc(radius: CLAY.CornerRadius) -> [4]f32 {
    return {radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft}
}

ui_paint_command :: proc(box: CLAY.BoundingBox, radius: CLAY.CornerRadius,
    data: Paint_Data) -> Paint_Command {
    return {
        bounds = paint_bounds(box), radii = paint_radii(radius),
        data = data,
    }
}

ui_paint_box_shadows :: proc(frame: ^Paint_Source, style: ^Box_Style,
    box: CLAY.BoundingBox, radius: CLAY.CornerRadius, inset: bool) -> bool {
    for shadow_index := style.shadows.count - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := style.shadows.items[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Shadow{
                color = paint_color(shadow.color), offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

ui_paint_box :: proc(frame: ^Paint_Source, command: CLAY.RenderCommand) -> bool {
    style := cast(^Box_Style)command.renderData.custom.customData
    if style == nil || style.magic != BOX_STYLE_MAGIC {
        log_warning("Paint: unknown custom style", "custom command ignored",
            "BOX_STYLE_MAGIC identifies Sati's box decoration")
        return true
    }
    box := command.boundingBox
    radius := command.renderData.custom.cornerRadius
    if !ui_paint_box_shadows(frame, style, box, radius, false) {
        return false
    }
    if style.gradient.kind == .Linear {
        if !paint_source_add(frame, ui_paint_command(box, radius, Paint_Gradient{
                start = paint_color(style.gradient.start),
                end = paint_color(style.gradient.end),
                angle_degrees = style.gradient.angle_degrees,
            })) { return false }
    } else if style.fill.a > 0 && box.width > 0 && box.height > 0 {
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Rect{fill = paint_color(style.fill)})) { return false }
    }
    if !ui_paint_box_shadows(frame, style, box, radius, true) {
        return false
    }
    for border_index in 0 ..< style.borders.count {
        ring := style.borders.items[border_index]
        width := resolve_edges(ring.width)
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Border{
                inset = ring.inset,
                width = {
                    width.left, width.top, width.right, width.bottom,
                },
                color = paint_color(ring.color),
            })) {
            return false
        }
    }
    return true
}

ui_paint_build :: proc(ui: ^State, commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	frame: ^Paint_Frame, viewport: Clip_Rect) -> bool {
	source := new(Paint_Source, mem.arena_allocator(&ui.scratch))
	if source == nil { return false }
	source.clip_count = ui.layout.ui_clip_count
	ui_clips_resolve(ui, &source.clips)
	for command_index in 0 ..< int(commands.length) {
		command := CLAY.RenderCommandArray_Get(commands, i32(command_index))^
		ok := true
		switch command.commandType {
		case .None:
		case .Rectangle:
			data := command.renderData.rectangle
			ok = paint_source_add(source, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Rect{fill = paint_color(data.backgroundColor)}))
		case .Border:
			data := command.renderData.border
			ok = paint_source_add(source, ui_paint_command(command.boundingBox, data.cornerRadius,
				Paint_Rect{
					border_color = paint_color(data.color),
					border_width = {f32(data.width.left), f32(data.width.top),
					                f32(data.width.right), f32(data.width.bottom)},
				}))
		case .Text:
			data := command.renderData.text
			value := string(data.stringContents.chars[:int(data.stringContents.length)])
			run, shaped := font_shape(&ui.fonts, data.fontId, data.fontSize, ui.layout.pixel_density,
				f32(data.letterSpacing), value, mem.arena_allocator(&ui.scratch))
			if !shaped { return false }
			ok = paint_source_add(source, ui_paint_command(command.boundingBox, {},
				Paint_Text{run = run, color = paint_color(data.textColor)}))
		case .Image:
			data := command.renderData.image
			image_reference := cast(^Image_Reference)data.imageData
			if image_reference != nil && image_reference.magic == IMAGE_REFERENCE_MAGIC {
				width, height := image_size(image_reference.image, ui.owner)
				ok = paint_source_add(source, ui_paint_command(command.boundingBox, data.cornerRadius,
					Paint_Image{
						handle = image_reference.image, uv = ui_image_uv(image_reference, width, height, command.boundingBox),
					}))
			}
		case .Custom:
			ok = ui_paint_box(source, command)
		case .ScissorStart:
			clip_index: u32
			for candidate_index: u32 = 1; candidate_index < ui.layout.ui_clip_count; candidate_index += 1 {
				if ui.layout.ui_clips[candidate_index].id.id == command.id { clip_index = candidate_index; break }
			}
			axes := Paint_Axes{command.renderData.clip.horizontal, command.renderData.clip.vertical}
			if !axes.horizontal && !axes.vertical { axes = {true, true} }
			ok = paint_source_scope(source, {
				kind = .Clip_Start, command = {bounds = paint_bounds(command.boundingBox)},
				clip_index = clip_index, axes = axes,
			})
		case .ScissorEnd:
			ok = paint_source_scope(source, {kind = .Clip_End})
		case .OverlayColorStart:
			ok = paint_source_scope(source, {
				kind = .Overlay_Start, color = paint_color(command.renderData.overlayColor.color),
			})
		case .OverlayColorEnd:
			ok = paint_source_scope(source, {kind = .Overlay_End})
		}
		if !ok { return false }
	}
	return paint_build(source, frame, viewport)
}
