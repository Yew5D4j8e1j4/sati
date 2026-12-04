package sati

import "core:math"
import "core:slice"
import "core:strings"
import "base:runtime"
import layout_engine "layout"

RGBA :: [4]f32
Color :: union {
	RGBA,
	Gradient,
}

srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 {return encoded / 12.92}
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

@(private)
linear_to_srgb_f32 :: proc(linear: f32) -> f32 {
	return linear <= 0.0031308 ? linear * 12.92 : 1.055 * math.pow(linear, 1.0 / 2.4) - 0.055
}

color_from_srgb :: proc(encoded: RGBA) -> RGBA {
	return {
		srgb_to_linear_f32(clamp(encoded.r, 0, 1)),
		srgb_to_linear_f32(clamp(encoded.g, 0, 1)),
		srgb_to_linear_f32(clamp(encoded.b, 0, 1)),
		clamp(encoded.a, 0, 1),
	}
}

@(private)
color_premultiply :: proc(color: RGBA) -> [4]f32 {
	return {color.r * color.a, color.g * color.a, color.b * color.a, color.a}
}

@(private)
color_rgba_valid :: proc(color: RGBA) -> bool {
	for value in color {if !(0 <= value && value <= 1) {return false}}
	return true
}

@(private)
color_valid :: proc(color: Color) -> bool {
	switch value in color {
	case RGBA:
		return color_rgba_valid(value)
	case Gradient:
		if value.kind == .None {return true}
		if value.kind != .Linear ||
		   value.count < 2 ||
		   value.count > GRADIENT_STOP_MAX ||
		   math.is_nan(value.angle_degrees) ||
		   math.is_inf(value.angle_degrees) {return false}
		previous := f32(0)
		for i in 0 ..< int(value.count) {
			stop := value.stops[i]
			if !(stop.offset >= previous && stop.offset <= 1) ||
			   !color_rgba_valid(stop.color) {return false}
			previous = stop.offset
		}
	}
	return true
}

Text_Wrap_Mode :: enum {Words, Newlines, None}
Text_Alignment :: enum {Left, Center, Right}

Text_Config :: struct {
	color:          Color,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	wrap_mode:      Text_Wrap_Mode,
	alignment:      Text_Alignment,
}

Box_Layout :: struct {
	padding:          Insets,
	child_gap:        f32,
	alignment:        Alignment,
	layout_direction: Layout_Direction,
}

Box_Config :: struct {
	using sizing:     Sizing,
	using layout:     Box_Layout,
	color:            Color,
	overlay_color:    Color,
	corner_radius:    Corner_Radius,
	border:           []Border,
	shadow:           []Shadow,
	image:            Image_Handle,
	image_fit:        Image_Fit,
	image_focus:      [2]f32,
	image_zoom:       f32,
	aspect_ratio:     f32,
	floating:         Floating_Config,
	clip:             Clip_Config,
}

@(deferred_in_out = box_end)
box :: proc(config: Box_Config = {}, id: ID = {}, ui_context: ^Context = nil, site := #caller_location) -> bool {
	state := require_frame_state(ui_context)
	if state == nil {return false}
	index := frame_add_element(state, id, site)
	if index == 0 {return false}
	configure_box(state, index, config)
	if state.layout.layout_failed {return false}
	state.layout.open = index
	return true
}

@(private)
box_end :: proc(_: Box_Config, _: ID, ui_context: ^Context, _: runtime.Source_Code_Location, opened: bool) {
	if !opened {return}
	state := require_frame_state(ui_context)
	if state == nil {return}
	frame := &state.layout
	frame.open = frame.building.elements[frame.open].parent
}

@(private)
configure_box :: proc(state: ^State, index: int, config: Box_Config) {
	frame := &state.layout
	width, height := config.width, config.height
	if (width.mode == .Percent && width.value > 1) || (height.mode == .Percent && height.value > 1) {
		layout_submit_failed(state, "percent sizing exceeds 1")
		return
	}
	padding := config.padding
	element := &frame.building.elements[index]
	node := &element.rules
	node.sizing = {.X = width, .Y = height}
	node.start = {.X = padding.left, .Y = padding.top}
	node.end = {.X = padding.right, .Y = padding.bottom}
	node.gap = config.child_gap
	node.direction = config.layout_direction == .TopToBottom ? .Y : .X
	node.alignment = config.alignment
	node.aspect_ratio = config.aspect_ratio
	element.clip_axes = {config.clip.horizontal, config.clip.vertical}
	if config.clip.horizontal {node.overflow += {.X}}
	if config.clip.vertical {node.overflow += {.Y}}
	element.radii = config.corner_radius
	floating := config.floating
	if floating.anchor != .None {
		target := element.parent
		switch floating.anchor {
		case .Viewport: target = 0
		case .Element:
			target = frame_lookup(&frame.building, element.parent, floating.target)
			if floating.target == nil || target == 0 || target >= index {
				layout_submit_failed(state, "a floating box must attach to an element declared before it")
				return
			}
		case .None, .Parent:
		}
		node.attachment = layout_engine.Attachment{
			active = true,
			target = target,
			target_alignment = floating.target_alignment,
			node_alignment = floating.self_alignment,
			offset = {.X = floating.offset.x, .Y = floating.offset.y},
		}
		element.floating = {
			expand = floating.expand,
			z_index = floating.z_index,
			capture = !floating.passthrough,
			inherit_clip = floating.inherit_clip,
		}
	}
	element.pass_scroll_to_parent = config.clip.pass_scroll_to_parent
	offset := config.clip.child_offset
	if element.clip_axes != {} {
		if previous_index := element.identity.previous_index; previous_index >= 0 {
			previous := frame.completed.elements[previous_index].scroll
			if previous.found {offset = -previous.offset}
		}
	}
	node.child_offset = {.X = offset.x, .Y = offset.y}
	allocator := scratch_allocator(&state.scratch)
	if len(config.border) != 0 {
		borders, error := slice.clone(config.border, allocator)
		if error != nil {layout_submit_failed(state, "could not copy box borders"); return}
		element.borders = borders
	}
	if len(config.shadow) != 0 {
		shadows, error := slice.clone(config.shadow, allocator)
		if error != nil {layout_submit_failed(state, "could not copy box shadows"); return}
		element.shadows = shadows
	}
	element.color = config.color
	element.overlay_color = config.overlay_color
	element.image = config.image
	element.image_fit = config.image_fit
	element.image_focus = config.image_focus
	element.image_zoom = config.image_zoom
}

@(private)
layout_submit_failed :: proc(state: ^State, cause: string) {
	state.layout.layout_failed = true
	log_error("Sati: layout submission failed", cause, "frame rejected")
}

text :: proc(value: string, config: Text_Config = {}, ui_context: ^Context = nil, site := #caller_location) {
	state := require_frame_state(ui_context)
	if state == nil || state.layout.layout_failed || value == "" {return}
	allocator := scratch_allocator(&state.scratch)
	text := new(Frame_Text, allocator)
	if text == nil {layout_submit_failed(state, "could not allocate text"); return}
	owned, err := strings.clone(value, allocator)
	if err != nil {layout_submit_failed(state, "could not copy text"); return}
	text^ = {state = state, value = owned, config = config}
	text.lines.allocator = allocator
	if text.config.color == nil {text.config.color = get_palette(ui_context).color_text}
	if text.config.font_size == 0 {text.config.font_size = 18}
	intrinsic, shaped := frame_text_intrinsic(text)
	if !shaped {layout_submit_failed(state, "text measurement failed"); return}
	index := frame_add_element(state, nil, site)
	if index == 0 {return}
	element := &state.layout.building.elements[index]
	element.text = text
	element.rules.intrinsic = intrinsic
}

Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Gradient_Kind :: enum {
	None,
	Linear,
}

GRADIENT_STOP_MAX :: 4

Gradient_Stop :: struct {
	color:  Color,
	offset: f32,
}

Gradient_Color_Stop :: struct {
	color:  RGBA,
	offset: f32,
}

Gradient :: struct {
	kind:          Gradient_Kind,
	stops:         [GRADIENT_STOP_MAX]Gradient_Color_Stop,
	count:         u8,
	angle_degrees: f32,
}

linear_gradient :: proc {
	gradient_linear_solids,
	gradient_linear_colors,
	gradient_linear_stops,
}

@(private)
gradient_linear_solids :: proc(start, end: RGBA, angle_degrees: f32) -> Gradient {
	return gradient_linear_colors(start, end, angle_degrees)
}

@(private)
gradient_linear_colors :: proc(start, end: Color, angle_degrees: f32) -> Gradient {
	return gradient_linear_stops(
		angle_degrees,
		{color = start, offset = 0},
		{color = end, offset = 1},
	)
}

@(private)
gradient_linear_stops :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient {
	if !(2 <= len(stops) && len(stops) <= GRADIENT_STOP_MAX) ||
	   math.is_nan(angle_degrees) ||
	   math.is_inf(angle_degrees) {
		log_error("Sati: invalid gradient", "invalid stop count or angle", "")
		return {kind = .Linear}
	}
	result := Gradient {
		kind          = .Linear,
		count         = u8(len(stops)),
		angle_degrees = angle_degrees,
	}
	for stop, index in stops {
		solid, ok := stop.color.(RGBA)
		if !ok || !(0 <= stop.offset && stop.offset <= 1) || !color_rgba_valid(solid) {
			log_error(
				"Sati: invalid gradient stop",
				"expected finite RGBA and an offset in 0..1",
				"",
			)
			return {kind = .Linear}
		}
		result.stops[index] = {
			color  = solid,
			offset = stop.offset,
		}
	}
	for index in 1 ..< int(result.count) {
		stop := result.stops[index]
		previous := index - 1
		for previous >= 0 && result.stops[previous].offset > stop.offset {
			result.stops[previous + 1] = result.stops[previous]
			previous -= 1
		}
		result.stops[previous + 1] = stop
	}
	return result
}

Border :: struct {
	inset: f32,
	width: Insets,
	color: Color,
}

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}
