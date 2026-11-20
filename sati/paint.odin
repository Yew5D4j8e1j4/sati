package sati


PAINT_COMMAND_CAPACITY :: #config(SATI_PAINT_COMMAND_CAPACITY, 4096)
#assert(PAINT_COMMAND_CAPACITY > 0)
PAINT_CLIP_DEPTH :: CLIP_DEPTH_MAX
PAINT_OVERLAY_DEPTH :: 16

Paint_Bounds :: Bounds

ClipRect :: struct {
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
    clip: ClipRect,
    rounded_clip: u32,
    overlay: [4]f32,
    data: Paint_Data,
}

Paint_Frame :: struct {
    commands: [PAINT_COMMAND_CAPACITY]Paint_Command,
    count: u32,
    clips: [CLIP_CAPACITY]Paint_Clip,
    clip_count: u32,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}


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
	count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}

paint_source_add :: proc(source: ^Paint_Source, command: Paint_Command) -> bool {
	if source.count == PAINT_COMMAND_CAPACITY { return false }
	source.commands[source.count] = {kind = .Shape, command = command}
	source.count += 1
	return true
}

paint_source_scope :: proc(source: ^Paint_Source, command: Paint_Source_Command) -> bool {
	if source.count == PAINT_COMMAND_CAPACITY { return false }
	source.commands[source.count] = command
	source.count += 1
	return true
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
paint_overlay_color :: proc(c: Paint_Color) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(c.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(c.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(c.b, 0, 255) / 255),
        clamp(c.a / 255, 0, 1),
    }
}

paint_build :: proc(source: ^Paint_Source, frame: ^Paint_Frame, viewport: ClipRect) -> bool {
	assert(source != nil && frame != nil)
	frame.count = 0
	frame.clip_count = source.clip_count
	frame.clips = source.clips
	clips: Paint_Clip_Stack
	overlays := Paint_Overlay_Stack{value = PAINT_OVERLAY_NONE}
	for i: u32 = 0; i < source.count; i += 1 {
		item := &source.commands[i]
		switch item.kind {
		case .Shape:
			command := item.command
			command.clip = clips.depth > 0 ? clips.rects[clips.depth - 1] : viewport
			command.rounded_clip = clips.rounded
			command.overlay = overlays.value
			if !paint_add(frame, command) { frame.count = 0; return false }
		case .Clip_Start:
			if clips.depth == PAINT_CLIP_DEPTH || item.clip_index >= frame.clip_count {
				frame.count = 0; return false
			}
			next := paint_clip_rect(item.command.bounds, item.axes, viewport)
			if clips.depth > 0 {
				outer := clips.rects[clips.depth - 1]
				next = {max(next.left, outer.left), max(next.top, outer.top),
				        min(next.right, outer.right), min(next.bottom, outer.bottom)}
			}
			clips.rects[clips.depth] = next
			clips.saved_rounded[clips.depth] = clips.rounded
			if item.clip_index != 0 { clips.rounded = item.clip_index }
			clips.depth += 1
		case .Clip_End:
			if clips.depth == 0 { frame.count = 0; return false }
			clips.depth -= 1
			clips.rounded = clips.saved_rounded[clips.depth]
		case .Overlay_Start:
			if overlays.depth == PAINT_OVERLAY_DEPTH { frame.count = 0; return false }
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
			if overlays.depth == 0 { frame.count = 0; return false }
			overlays.depth -= 1
			overlays.value = overlays.saved[overlays.depth]
		}
	}
	if clips.depth != 0 || overlays.depth != 0 {
		frame.count = 0
		log_warning("Paint: unbalanced scopes", "frame discarded", "check scope nesting")
		return false
	}
	return true
}
