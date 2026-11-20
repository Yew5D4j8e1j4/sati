package sati

import CLAY "../clay"
import "core:fmt"

PAINT_COMMAND_CAPACITY :: #config(SATI_PAINT_COMMAND_CAPACITY, 4096)
#assert(PAINT_COMMAND_CAPACITY > 0)
PAINT_CLIP_DEPTH :: UI_CLIP_DEPTH_MAX
PAINT_OVERLAY_DEPTH :: 16

Paint_Bounds :: struct {
    x, y, width, height: f32,
}

ClipRect :: struct {
    left, top, right, bottom: f32,
}

Paint_Axes :: struct {
    horizontal, vertical: bool,
}

Paint_Clip :: struct {
    bounds: Paint_Bounds,
    radii: [4]f32,
    parent: u32,
    axes: Paint_Axes,
}

Paint_Color :: struct {
    r, g, b, a: f32,
}

paint_color :: proc(color: CLAY.Color) -> Paint_Color {
    return {color.r, color.g, color.b, color.a}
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
    value: string,
    font: u16,
    size: u16,
    color: Paint_Color,
    letter_spacing: f32,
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
    clip: ClipRect,
    rounded_clip: u32,
    overlay: [4]f32,
    data: Paint_Data,
}

Paint_Frame :: struct {
    commands: [PAINT_COMMAND_CAPACITY]Paint_Command,
    count: u32,
    clips: [UI_CLIP_CAPACITY]Paint_Clip,
    clip_count: u32,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}

paint_bounds :: proc(box: CLAY.BoundingBox) -> Paint_Bounds {
    return {box.x, box.y, box.width, box.height}
}

paint_radii :: proc(radius: CLAY.CornerRadius) -> [4]f32 {
    return {radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft}
}

paint_clip_rect :: proc(box: Paint_Bounds, axes: Paint_Axes,
    viewport: ClipRect) -> ClipRect {
    rect := ClipRect{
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

paint_add :: proc(frame: ^Paint_Frame, cmd: Paint_Command) -> bool {
    if frame.count >= PAINT_COMMAND_CAPACITY {
        return false
    }
    frame.commands[frame.count] = cmd
    frame.count += 1
    return true
}

paint_make_command :: proc(box: CLAY.BoundingBox, radius: CLAY.CornerRadius,
    clip: ClipRect, rounded: u32, overlay: [4]f32, data: Paint_Data) -> Paint_Command {
    return {
        bounds = paint_bounds(box), radii = paint_radii(radius),
        clip = clip, rounded_clip = rounded,
        overlay = overlay, data = data,
    }
}

paint_prepare_clips :: proc(ui: ^State, frame: ^Paint_Frame) {
    assert(ui.ui_clip_count <= UI_CLIP_CAPACITY)
    frame.clip_count = ui.ui_clip_count
    frame.clips[0] = {}
    for i: u32 = 1; i < frame.clip_count; i += 1 {
        clip := &ui.ui_clips[i]
        data := CLAY.GetElementData(clip.id)
        frame.clips[i] = {
            bounds = data.found ? paint_bounds(data.boundingBox) : Paint_Bounds{},
            radii = paint_radii(clip.radius),
            parent = clip.parent,
            axes = {clip.config.horizontal, clip.config.vertical},
        }
    }
}

paint_scissor_clip_index :: proc(ui: ^State, cmd: CLAY.RenderCommand) -> u32 {
    for i: u32 = 1; i < ui.ui_clip_count; i += 1 {
        if ui.ui_clips[i].id.id == cmd.id {
            return i
        }
    }

    if !cmd.renderData.clip.horizontal && !cmd.renderData.clip.vertical {
        for i: u32 = 1; i < ui.ui_clip_count; i += 1 {
            d := CLAY.GetElementData(ui.ui_clips[i].id)
            if d.found && d.boundingBox == cmd.boundingBox {
                return i
            }
        }
    }
    return 0
}

Paint_Clip_Stack :: struct {
    rects: [PAINT_CLIP_DEPTH]ClipRect,
    saved_rounded: [PAINT_CLIP_DEPTH]u32,
    depth: u32,
    rounded: u32,
}

Paint_Overlay_Stack :: struct {
    saved: [PAINT_OVERLAY_DEPTH][4]f32,
    depth: u32,
    value: [4]f32,
}

paint_scissor_start :: proc(ui: ^State, stack: ^Paint_Clip_Stack,
    cmd: CLAY.RenderCommand, viewport: ClipRect) -> bool {
    if stack.depth >= PAINT_CLIP_DEPTH {
        log_warning("Paint: clip nesting exceeded PAINT_CLIP_DEPTH",
            "frame rejected rather than silently dropping a clip",
            "raise UI_CLIP_DEPTH_MAX")
        return false
    }
    axes := Paint_Axes{cmd.renderData.clip.horizontal, cmd.renderData.clip.vertical}

    if !axes.horizontal && !axes.vertical {
        axes = {true, true}
    }
    next := paint_clip_rect(paint_bounds(cmd.boundingBox), axes, viewport)
    if stack.depth > 0 {
        outer := stack.rects[stack.depth - 1]
        next = {
            max(next.left, outer.left), max(next.top, outer.top),
            min(next.right, outer.right), min(next.bottom, outer.bottom),
        }
    }
    stack.rects[stack.depth] = next
    stack.saved_rounded[stack.depth] = stack.rounded
    index := paint_scissor_clip_index(ui, cmd)
    if index != 0 {
        stack.rounded = index
    }
    stack.depth += 1
    return true
}

paint_overlay_color :: proc(c: CLAY.Color) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(c.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(c.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(c.b, 0, 255) / 255),
        clamp(c.a / 255, 0, 1),
    }
}

paint_overlay_command :: proc(stack: ^Paint_Overlay_Stack,
    cmd: CLAY.RenderCommand) -> bool {
    if cmd.commandType == .OverlayColorStart {
        if stack.depth >= PAINT_OVERLAY_DEPTH {
            return false
        }
        stack.saved[stack.depth] = stack.value
        stack.depth += 1
        tint := paint_overlay_color(cmd.renderData.overlayColor.color)
        keep := 1 - tint[3]
        stack.value = {
            stack.value[0] * keep + tint[0] * tint[3],
            stack.value[1] * keep + tint[1] * tint[3],
            stack.value[2] * keep + tint[2] * tint[3],
            stack.value[3] * keep,
        }
    } else {
        if stack.depth == 0 { return false }
        stack.depth -= 1
        stack.value = stack.saved[stack.depth]
    }
    return true
}

paint_box_shadows :: proc(frame: ^Paint_Frame, style: ^Box_Style,
    box: CLAY.BoundingBox, radius: CLAY.CornerRadius, inset: bool,
    clip: ClipRect, rounded: u32, overlay: [4]f32) -> bool {
    for i := style.shadows.count - 1; i >= 0; i -= 1 {
        shadow := style.shadows.items[i]
        if shadow.inset != inset { continue }
        if !paint_add(frame, paint_make_command(box, radius, clip, rounded, overlay,
            Paint_Shadow{
                color = paint_color(shadow.color), offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

paint_box :: proc(frame: ^Paint_Frame, cmd: CLAY.RenderCommand,
    clip: ClipRect, rounded: u32, overlay: [4]f32) -> bool {
    style := cast(^Box_Style)cmd.renderData.custom.customData
    if style == nil || style.magic != BOX_STYLE_MAGIC {
        log_warning("Paint: unknown custom style", "custom command ignored",
            "BOX_STYLE_MAGIC identifies Sati's box decoration")
        return true
    }
    box := cmd.boundingBox
    radius := cmd.renderData.custom.cornerRadius
    if !paint_box_shadows(frame, style, box, radius, false, clip, rounded, overlay) {
        return false
    }
    if style.gradient.kind == .Linear {
        if !paint_add(frame, paint_make_command(box, radius, clip, rounded,
            overlay, Paint_Gradient{
                start = paint_color(style.gradient.start),
                end = paint_color(style.gradient.end),
                angle_degrees = style.gradient.angle_degrees,
            })) { return false }
    } else if style.fill.a > 0 && box.width > 0 && box.height > 0 {
        if !paint_add(frame, paint_make_command(box, radius, clip, rounded,
            overlay, Paint_Rect{fill = paint_color(style.fill)})) { return false }
    }
    if !paint_box_shadows(frame, style, box, radius, true, clip, rounded, overlay) {
        return false
    }
    for i in 0 ..< style.borders.count {
        ring := style.borders.items[i]
        if !paint_add(frame, paint_make_command(box, radius, clip, rounded, overlay,
            Paint_Border{
                inset = ring.inset,
                width = {
                    ring.width.left, ring.width.top, ring.width.right, ring.width.bottom,
                },
                color = paint_color(ring.color),
            })) {
            return false
        }
    }
    return true
}

paint_build :: proc(ui: ^State, source: ^CLAY.ClayArray(CLAY.RenderCommand),
    frame: ^Paint_Frame, viewport: ClipRect) -> bool {
    assert(ui != nil && source != nil && frame != nil)
    frame.count = 0
    paint_prepare_clips(ui, frame)
    clips: Paint_Clip_Stack
    overlays := Paint_Overlay_Stack{value = PAINT_OVERLAY_NONE}

    for i in 0 ..< int(source.length) {
        cmd := CLAY.RenderCommandArray_Get(source, i32(i))^
        clip := viewport
        if clips.depth > 0 { clip = clips.rects[clips.depth - 1] }
        rounded := clips.rounded
        overlay := overlays.value
        ok := true
        switch cmd.commandType {
        case .None:
        case .Rectangle:
            rect := cmd.renderData.rectangle
            ok = paint_add(frame, paint_make_command(cmd.boundingBox, rect.cornerRadius,
                clip, rounded, overlay, Paint_Rect{fill = paint_color(rect.backgroundColor)}))
        case .Border:
            b := cmd.renderData.border
            if b.width.left != 0 || b.width.top != 0 ||
               b.width.right != 0 || b.width.bottom != 0 {
                ok = paint_add(frame, paint_make_command(cmd.boundingBox, b.cornerRadius,
                    clip, rounded, overlay, Paint_Rect{
                        border_color = paint_color(b.color),
                        border_width = {
                            f32(b.width.left), f32(b.width.top),
                            f32(b.width.right), f32(b.width.bottom),
                        },
                    }))
            }
        case .Text:
            t := cmd.renderData.text
            value := string(t.stringContents.chars[:int(t.stringContents.length)])
            ok = paint_add(frame, paint_make_command(cmd.boundingBox, {}, clip,
                rounded, overlay, Paint_Text{
                    value = value, font = t.fontId, size = t.fontSize,
                    color = paint_color(t.textColor), letter_spacing = f32(t.letterSpacing),
                }))
        case .Image:
            data := cmd.renderData.image
            ref := cast(^Image_Ref)data.imageData
            if ref != nil && ref.magic == IMAGE_REF_MAGIC {
                ok = paint_add(frame, paint_make_command(cmd.boundingBox,
                    data.cornerRadius, clip, rounded, overlay, Paint_Image{
                        handle = ref.image, uv = ref.uv,
                    }))
            }
        case .Custom:
            ok = paint_box(frame, cmd, clip, rounded, overlay)
        case .ScissorStart:
            ok = paint_scissor_start(ui, &clips, cmd, viewport)
        case .ScissorEnd:
            if clips.depth == 0 {
                ok = false
            } else {
                clips.depth -= 1
                clips.rounded = clips.saved_rounded[clips.depth]
            }
        case .OverlayColorStart, .OverlayColorEnd:
            ok = paint_overlay_command(&overlays, cmd)
        }
        if !ok {
            frame.count = 0
            log_warning(fmt.tprintf("Paint: failed while processing Clay command %d", i),
                "the frame is discarded to avoid partially painted UI",
                "check PAINT_COMMAND_CAPACITY or mismatched clip/overlay brackets")
            return false
        }
    }
    if clips.depth != 0 || overlays.depth != 0 {
        frame.count = 0
        log_warning("Paint: unbalanced scopes",
            "the frame is discarded", "check scope nesting")
        return false
    }
    return true
}
