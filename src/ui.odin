package sati

import "core:math"
import "core:slice"
import "core:strings"
import "core:hash"
import "core:mem"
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
validate_rgba :: proc(color: RGBA) -> bool {
	for value in color {if !(0 <= value && value <= 1) {return false}}
	return true
}

@(private)
validate_color :: proc(color: Color) -> bool {
	switch value in color {
	case RGBA:
		return validate_rgba(value)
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
			   !validate_rgba(stop.color) {return false}
			previous = stop.offset
		}
	}
	return true
}

Bounds         :: layout_engine.Bounds
Axis_Sizing    :: layout_engine.Axis_Sizing
Axis_Alignment :: layout_engine.Axis_Alignment
Alignment      :: layout_engine.Alignment

Insets        :: struct {left, top, right, bottom: f32}
Corner_Radius :: struct {top_left, top_right, bottom_right, bottom_left: f32}

insets :: proc(value: f32) -> Insets {
	return {value, value, value, value}
}

corners :: proc(value: f32) -> Corner_Radius {
	return {value, value, value, value}
}

Layout_Direction :: enum {LeftToRight, TopToBottom}

Clip_Config :: struct {
	horizontal, vertical: bool,
}

Scroll_Config :: struct {
	horizontal, vertical: bool,
	child_offset:         [2]f32,
	handoff:              bool,
	elastic:              bool, // Rubber-band at a touch scroll boundary.
	nested:               Nested_Scroll_Connection,
}

Floating_Anchor :: enum {None, Parent, Viewport, Element}
Floating_Config :: struct {
	anchor:                           Floating_Anchor,
	target:                           ID,
	target_alignment, self_alignment: Alignment,
	offset, expand:                   [2]f32,
	z_index:                          i16,
	inherit_clip:                     bool,
	clamp_to_viewport:                bool,
	flip_on_overflow:                 bool,
}

Sizing :: struct {
	width, height: Axis_Sizing,
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fit, min = min, max = max}
}

grow :: proc(min: f32 = 0, max: f32 = 0, weight: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Grow, min = min, max = max, value = weight}
}

fixed :: proc(size: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fixed, value = size}
}

percent :: proc(fraction: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Percent, value = fraction}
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
	unscaled_text:  bool, // Use logical units rather than the user's text size.
}

Window_Hit_Region :: enum {
	Normal,
	Draggable,
	Resize_Top_Left,
	Resize_Top,
	Resize_Top_Right,
	Resize_Right,
	Resize_Bottom_Right,
	Resize_Bottom,
	Resize_Bottom_Left,
	Resize_Left,
}

Box_Config :: struct {
	using sizing:      Sizing,

	padding:           Insets,
	child_gap:         f32,
	alignment:         Alignment,
	layout_direction:  Layout_Direction,

	color:             Color,
	overlay_color:     Color,
	corner_radius:     Corner_Radius,
	border:            []Border,
	shadow:            []Shadow,
	image:             Image_Handle,
	image_fit:         Image_Fit,
	image_focus:       [2]f32,
	image_zoom:        f32,
	aspect_ratio:      f32,
	floating:          Floating_Config,
	clip:              Clip_Config,
	scroll:            Scroll_Config,
	pointer_blocker:   bool,
	window_hit_region: Window_Hit_Region,
}

@(deferred_in_out = box_end)
box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_box(config, id, ctx)
}

open_box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if open_element(state, id).id == 0 {return false}
	if !configure_open_element(state, config) {
		close_element(state)
		return false
	}
	return true
}

@(private)
box_end :: proc(_: Box_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_box(ctx)}
}

close_box :: proc(ctx: ^Context = nil) {
	close_element(get_context_state(ctx))
}

@(private)
configure_open_element :: proc(state: ^State, config: Box_Config) -> bool {
	frame := &state.layout
	index := frame.open
	width, height := config.width, config.height
	if (width.mode == .Percent && width.value > 1) || (height.mode == .Percent && height.value > 1) {
		layout_submit_failed(state, "percent sizing exceeds 1")
		return false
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
	element.pointer_blocker = config.pointer_blocker
	element.clip_axes = {config.clip.horizontal || config.scroll.horizontal, config.clip.vertical || config.scroll.vertical}
	if config.scroll.horizontal {node.overflow += {.X}}
	if config.scroll.vertical {node.overflow += {.Y}}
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
				return false
			}
		case .None, .Parent:
		}
		node.attachment = layout_engine.Attachment{
			active = true,
			target = target,
			target_alignment = floating.target_alignment,
			node_alignment = floating.self_alignment,
			offset = {.X = floating.offset.x, .Y = floating.offset.y},
			clamp_to_viewport = floating.clamp_to_viewport,
			flip_on_overflow = floating.flip_on_overflow,
		}
		element.floating = {
			expand = floating.expand,
			z_index = floating.z_index,
			inherit_clip = floating.inherit_clip,
		}
	}
	element.scroll_handoff = config.scroll.handoff
	element.scroll_elastic = config.scroll.elastic
	element.nested_scroll = config.scroll.nested
	offset := config.scroll.child_offset
	if node.overflow != {} {
		if previous_index := frame.completed.indices[element.id]; previous_index != 0 {
			previous := frame.completed.elements[previous_index].scroll
			if previous.found {offset = -previous.offset}
		}
	}
	node.child_offset = {.X = offset.x, .Y = offset.y}
	allocator := scratch_allocator(&state.scratch)
	if len(config.border) != 0 {
		borders, error := slice.clone(config.border, allocator)
		if error != nil {layout_submit_failed(state, "could not copy box borders"); return false}
		element.borders = borders
	}
	if len(config.shadow) != 0 {
		shadows, error := slice.clone(config.shadow, allocator)
		if error != nil {layout_submit_failed(state, "could not copy box shadows"); return false}
		element.shadows = shadows
	}
	element.color = config.color
	element.overlay_color = config.overlay_color
	element.image = config.image
	element.image_fit = config.image_fit
	element.image_focus = config.image_focus
	element.image_zoom = config.image_zoom
	element.window_hit_region = config.window_hit_region
	if config.window_hit_region != .Normal {
		frame.building.has_window_hit_regions = true
	}
	return true
}

@(private)
layout_submit_failed :: proc(state: ^State, cause: string) {
	state.layout.layout_failed = true
	log_error("Sati: layout submission failed", cause, "frame rejected")
}

text :: proc(value: string, config: Text_Config = {}, ctx: ^Context = nil) {
	if value == "" {return}
	state := get_context_state(ctx)
	index := add_element(state, nil)
	if index == 0 {return}
	allocator := scratch_allocator(&state.scratch)
	text := new(Frame_Text, allocator)
	if text == nil {layout_submit_failed(state, "could not allocate text"); return}
	owned, err := strings.clone(value, allocator)
	if err != nil {layout_submit_failed(state, "could not copy text"); return}
	text^ = {state = state, value = owned, config = config}
	text.lines.allocator = allocator
	if text.config.color == nil {text.config.color = get_palette(ctx).color_text}
	if text.config.font_size == 0 {text.config.font_size = 18}
	if !config.unscaled_text {
		text.config.font_size = scaled_text_size(text.config.font_size, ctx)
		text.config.line_height = scaled_text_size(text.config.line_height, ctx)
	}
	intrinsic, shaped := frame_text_intrinsic(text)
	if !shaped {layout_submit_failed(state, "text measurement failed"); return}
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
		if !ok || !(0 <= stop.offset && stop.offset <= 1) || !validate_rgba(solid) {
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

Shape_Space :: enum u8 {
	Local,
	Normalized,
}

Shape_Direction :: enum u8 {
	Up,
	Down,
	Left,
	Right,
}

@(private)
Shape_Line :: struct {
	a, b:      [2]f32,
	color:     Color,
	thickness: f32,
	round_cap: bool,
	space:     Shape_Space,
}

@(private)
Shape_Polyline :: struct {
	points:    [][2]f32,
	color:     Color,
	thickness: f32,
	space:     Shape_Space,
}

@(private)
Shape_Triangle :: struct {
	p0, p1, p2:    [2]f32,
	color:         Color,
	stroke_width:  f32,
	corner_radius: f32,
	space:         Shape_Space,
}

@(private)
Shape_Arc :: struct {
	center:                   [2]f32,
	radius:                   f32,
	start_angle, sweep_angle: f32,
	color:                    Color,
	thickness:                f32,
	space:                    Shape_Space,
}

Shape_Layer :: enum u8 {
	Background,
	Foreground,
}

@(private)
Shape_Rect :: struct {
	bounds: Bounds,
	color:  Color,
	radii:  Corner_Radius,
	space:  Shape_Space,
}

@(private)
Shape :: union {
	Shape_Rect,
	Shape_Line,
	Shape_Polyline,
	Shape_Triangle,
	Shape_Arc,
}

@(private)
Element_Shape :: struct {
	shape: Shape,
	layer: Shape_Layer,
}

@(private)
append_open_shape :: proc(state: ^State, shape: Shape, layer: Shape_Layer = .Background) {
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return}
	element := &state.layout.building.elements[state.layout.open]
	if element.shapes.allocator.procedure == nil {
		element.shapes.allocator = scratch_allocator(&state.scratch)
	}
	if _, err := append(&element.shapes, Element_Shape{shape = shape, layer = layer}); err != nil {
		layout_submit_failed(state, "could not record element shape")
	}
}

draw_rect :: proc(
	bounds: Bounds,
	color: Color,
	radii: Corner_Radius = {},
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Rect{bounds = bounds, color = color, radii = radii, space = space}, layer)
}

draw_line :: proc(a, b: [2]f32, color: Color, thickness: f32 = 1, cap: bool = true, space: Shape_Space = .Local, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Line{a = a, b = b, color = color, thickness = thickness, round_cap = cap, space = space})
}

draw_polyline :: proc(points: [][2]f32, color: Color, thickness: f32 = 1, space: Shape_Space = .Local, ctx: ^Context = nil) {
	if len(points) < 2 {return}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return}
	cloned, err := slice.clone(points, scratch_allocator(&state.scratch))
	if err != nil {
		layout_submit_failed(state, "could not copy polyline points")
		return
	}
	append_open_shape(state, Shape_Polyline{points = cloned, color = color, thickness = thickness, space = space})
}

draw_triangle :: proc(p0, p1, p2: [2]f32, color: Color, stroke_width: f32 = 0, corner_radius: f32 = 0, space: Shape_Space = .Local, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Triangle{
		p0 = p0, p1 = p1, p2 = p2, color = color, stroke_width = stroke_width, corner_radius = corner_radius, space = space,
	})
}

draw_arc :: proc(center: [2]f32, radius: f32, start_angle, sweep_angle: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Arc{
		center = center, radius = radius, start_angle = start_angle, sweep_angle = sweep_angle, color = color, thickness = thickness, space = space,
	})
}

draw_checkmark :: proc(color: Color, thickness: f32 = 2, ctx: ^Context = nil) {
	pts := [3][2]f32{{0.22, 0.52}, {0.42, 0.72}, {0.78, 0.30}}
	draw_polyline(pts[:], color, thickness, .Normalized, ctx)
}

draw_chevron :: proc(direction: Shape_Direction, color: Color, thickness: f32 = 1.75, ctx: ^Context = nil) {
	pts: [3][2]f32
	switch direction {
	case .Up:    pts = {{0.25, 0.62}, {0.50, 0.37}, {0.75, 0.62}}
	case .Down:  pts = {{0.25, 0.38}, {0.50, 0.63}, {0.75, 0.38}}
	case .Left:  pts = {{0.62, 0.25}, {0.37, 0.50}, {0.62, 0.75}}
	case .Right: pts = {{0.38, 0.25}, {0.63, 0.50}, {0.38, 0.75}}
	}
	draw_polyline(pts[:], color, thickness, .Normalized, ctx)
}

draw_cross :: proc(color: Color, thickness: f32 = 1.75, ctx: ^Context = nil) {
	draw_line({0.28, 0.28}, {0.72, 0.72}, color, thickness, true, .Normalized, ctx)
	draw_line({0.72, 0.28}, {0.28, 0.72}, color, thickness, true, .Normalized, ctx)
}

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}

@(private)
Element :: struct {
	id:                   u64,
	using node:           layout_engine.Node,
	last_child:           int,
	scroll:               Scroll_Info,
	auto_slots:           [Auto_ID_Kind]u64,
	pointer_blocker:      bool,
	window_hit_region:    Window_Hit_Region,
	target_index:         int,
	color, overlay_color: Color,
	borders:              []Border,
	shadows:              []Shadow,
	shapes:               [dynamic]Element_Shape,
	image:                Image_Handle,
	image_fit:            Image_Fit,
	image_focus:          [2]f32,
	image_zoom:           f32,
	text:                 ^Frame_Text,
	clip_axes:            Clip_Config,
	radii:                Corner_Radius,
	clip_index:           u32,
	parent_clip:          u32,
	scroll_handoff:       bool,
	scroll_elastic:       bool,
	nested_scroll:        Nested_Scroll_Connection,
	floating:             Floating_Layer,
	paint_root:           int,
	subtree_end:          int,
}

@(private)
Floating_Layer :: struct {
	expand:       [2]f32,
	z_index:      i16,
	inherit_clip: bool,
}

@(private)
Frame_Text :: struct {
	state:      ^State,
	value:      string,
	config:     Text_Config,
	lines:      [dynamic]Text_Run,
	pre_shaped: bool,
	offset:     [2]f32,
}

@(private)
next_text_line :: proc(value: string, wrap: Text_Wrap_Mode) -> (line, rest: string, more: bool) {
	if wrap != .None {
		for at in 0 ..< len(value) {
			character := value[at]
			if character != '\n' && character != '\r' {continue}
			next := at + 1
			if character == '\r' && next < len(value) && value[next] == '\n' {next += 1}
			return value[:at], value[next:], true
		}
	}
	return value, "", false
}

@(private)
frame_text_intrinsic :: proc(text: ^Frame_Text) -> (intrinsic: layout_engine.Intrinsic, ok: bool) {
	intrinsic.reflow_height = true
	remaining := text.value
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		run, shaped := frame_shape(text, line, false)
		if !shaped {return {}, false}
		intrinsic.size[.X] = max(intrinsic.size[.X], run.width)
		intrinsic.size[.Y] = max(intrinsic.size[.Y], text_line_height(text, run))
		if text.config.wrap_mode == .Words {
			for words := line; len(words) != 0; {
				word, _, tail := strings.partition(words, " ")
				if word != "" {
					part, measured := frame_shape(text, word, false)
					if !measured {return {}, false}
					intrinsic.minimum[.X] = max(intrinsic.minimum[.X], part.width)
				}
				words = tail
			}
		}
		if !more {break}
		remaining = rest
	}
	if text.config.wrap_mode != .Words {intrinsic.minimum[.X] = intrinsic.size[.X]}
	intrinsic.minimum[.Y] = intrinsic.size[.Y]
	return intrinsic, true
}

@(private)
Element_Frame :: struct {
	viewport:               [2]f32,
	pixel_density:          f32,
	has_window_hit_regions: bool,
	elements:               [dynamic]Element,
	indices:                map[u64]int,
	order:                  [dynamic]int,
	clips:                  [dynamic]Clip_Geometry,
}

@(private)
begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	layout.building.viewport = layout.viewport
	layout.building.pixel_density = layout.pixel_density
	layout.building.has_window_hit_regions = false
	clear(&layout.building.elements)
	clear(&layout.building.indices)
	layout.open = 0
	root := Element{}
	if _, error := append(&layout.building.elements, root); error != nil {
		layout_submit_failed(state, "could not allocate the viewport element")
		return false
	}
	return true
}

@(private)
open_element :: proc(state: ^State, identifier: ID, kind: Auto_ID_Kind = .Box) -> Element_ID {
	index := add_element(state, identifier, kind)
	if index == 0 {return {}}
	state.layout.open = index
	return {state.layout.building.elements[index].id}
}

@(private)
close_element :: proc(state: ^State) {
	if state == nil || !state.is_frame_open {return}
	frame := &state.layout
	if frame.open == 0 {
		layout_submit_failed(state, "close_box has no matching open_box")
		return
	}
	frame.open = frame.building.elements[frame.open].parent
}

@(private)
add_element :: proc(state: ^State, identifier: ID, kind: Auto_ID_Kind = .Leaf) -> int {
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return 0}
	layout := &state.layout
	frame := &layout.building
	element := Element{parent = layout.open}
	if !identify_element(state, &element, identifier, kind) {return 0}
	index := len(frame.elements)
	if _, err := append(&frame.elements, element); err != nil {
		layout_submit_failed(state, "could not allocate frame element")
		return 0
	}
	_, slot, _, error := map_entry(&frame.indices, element.id)
	if error != nil {
		layout_submit_failed(state, "could not index the element handle")
		return 0
	}
	slot^ = index
	parent := &frame.elements[layout.open]
	if parent.last_child != 0 {
		frame.elements[parent.last_child].next_sibling = index
	} else {
		parent.first_child = index
	}
	parent.last_child = index
	return index
}

@(private)
frame_shape :: proc(text: ^Frame_Text, value: string, glyphs: bool) -> (Text_Run, bool) {
	state := text.state
	if state.headless && text.config.font == DEFAULT_FONT && state.fonts.font_default == DEFAULT_FONT && state.fonts.builtin_font == DEFAULT_FONT {return {}, true}
	allocator := scratch_allocator(&state.scratch)
	if !glyphs {
		scratch_reset(&state.text_scratch)
		allocator = scratch_allocator(&state.text_scratch)
	}
	return shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
		f32(text.config.letter_spacing), value, allocator, glyphs)
}

@(private)
wrap_text :: proc(text: ^Frame_Text, width: f32, out_lines: ^[dynamic]Text_Run = nil) -> (height: f32, ok: bool) {
	if out_lines != nil {clear(out_lines)}
	remaining := text.value
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		measure, measured := frame_shape(text, line, false)
		if !measured {return 0, false}
		wrap := text.config.wrap_mode == .Words && measure.width > width
		for {
			visible := line
			take := len(line)
			if wrap {
				last_fit := 0
				for character, at in line {
					if character != ' ' || at == 0 || line[at - 1] == ' ' {continue}
					run, shaped := frame_shape(text, line[:at], false)
					if !shaped {return 0, false}
					if run.width > width {
						take = last_fit == 0 ? at : last_fit
						break
					}
					last_fit = at
				}
				if take == len(line) && last_fit != 0 {
					run, shaped := frame_shape(text, line, false)
					if !shaped {return 0, false}
					if run.width > width {take = last_fit}
				}
				if take != len(line) {visible = strings.trim_right(line[:take], " ")}
			}
			run: Text_Run
			if out_lines != nil {
				shaped: bool
				run, shaped = frame_shape(text, visible, true)
				if !shaped {return 0, false}
				if _, err := append(out_lines, run); err != nil {return 0, false}
			} else if !wrap {
				run = measure
			} else {
				shaped: bool
				run, shaped = frame_shape(text, visible, false)
				if !shaped {return 0, false}
			}
			height += text_line_height(text, run)
			line = strings.trim_left(line[take:], " ")
			if len(line) == 0 {break}
		}
		if !more {break}
		remaining = rest
	}
	return height, true
}

@(private)
frame_text_reflow :: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) {
	return wrap_text(element.text, width)
}

@(private)
text_line_height :: proc(text: ^Frame_Text, run: Text_Run) -> f32 {
	return text.config.line_height != 0 ? f32(text.config.line_height) : run.height
}

Element_Key :: struct {
	name:  string,
	index: u64,
}

Scoped_Element_Key :: struct {
	parent: Element_ID,
	key:    Element_Key,
}

ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}

id :: proc(label: string, index: u64 = 0) -> Element_Key {
	return {name = label, index = index}
}

child_id :: proc(parent: ID, name: string, index: u64 = 0, ctx: ^Context = nil) -> ID {
	state := get_context_state(ctx)
	if state == nil {return nil}
	element := resolve_element_id(state, parent)
	if element.id == 0 {
		if state.is_frame_open && !state.layout.layout_failed {layout_submit_failed(state, "child ID has no parent")}
		return nil
	}
	return Scoped_Element_Key{parent = element, key = id(name, index)}
}

@(private)
Auto_ID_Kind :: enum {Box, Control, Leaf, Named}

@(private)
scoped_hash :: proc(parent: u64, kind: Auto_ID_Kind, key: Element_Key) -> u64 {
	prefix := [3]u64{parent, u64(kind), key.index}
	return hash.fnv64a(transmute([]u8)key.name, hash.fnv64a(mem.slice_to_bytes(prefix[:])))
}

@(private)
frame_lookup :: proc(frame: ^Element_Frame, parent: int, identifier: ID) -> int {
	if len(frame.elements) == 0 {return 0}
	parent_id := frame.elements[parent].id
	switch value in identifier {
	case string:             return frame.indices[scoped_hash(parent_id, .Named, {name = value})]
	case Element_Key:        return frame.indices[scoped_hash(parent_id, .Named, value)]
	case Scoped_Element_Key: return frame.indices[scoped_hash(value.parent.id, .Named, value.key)]
	case Element_ID:         return frame.indices[value.id]
	}
	return parent
}

@(private)
resolve_element_id :: proc(state: ^State, identifier: ID) -> Element_ID {
	layout := &state.layout
	parent := 0
	if state.is_frame_open {
		index := frame_lookup(&layout.building, layout.open, identifier)
		if index != 0 {return {layout.building.elements[index].id}}
		parent_id := layout.building.elements[layout.open].id
		parent = layout.completed.indices[parent_id]
		if parent == 0 && parent_id != 0 {
			switch _ in identifier {
			case Element_ID, Scoped_Element_Key:
			case string, Element_Key: return {}
			}
		}
	}
	if index := frame_lookup(&layout.completed, parent, identifier); index != 0 {
		return {layout.completed.elements[index].id}
	}
	return {}
}

get_element_id :: proc(id: ID = {}, ctx: ^Context = nil) -> Element_ID {
	state := get_context_state(ctx)
	return state != nil ? resolve_element_id(state, id) : Element_ID{}
}

@(private)
identify_element :: proc(state: ^State, element: ^Element, identifier: ID, kind: Auto_ID_Kind) -> bool {
	frame := &state.layout.building
	parent := &frame.elements[element.parent]
	if identifier == nil {
		element.id = scoped_hash(parent.id, kind, {index = parent.auto_slots[kind]})
		parent.auto_slots[kind] += 1
	} else {
		switch value in identifier {
		case string:      element.id = scoped_hash(parent.id, .Named, {name = value})
		case Element_Key: element.id = scoped_hash(parent.id, .Named, value)
		case Scoped_Element_Key:
			if value.parent.id != parent.id {
				layout_submit_failed(state, "a scoped key must be declared under its parent")
				return false
			}
			element.id = scoped_hash(parent.id, .Named, value.key)
		case Element_ID:
			previous := &state.layout.completed
			index := previous.indices[value.id]
			if index == 0 || previous.elements[previous.elements[index].parent].id != parent.id {
				layout_submit_failed(state, "element handle does not belong to this parent")
				return false
			}
			element.id = value.id
		}
	}
	if element.id == 0 || element.id in frame.indices {
		layout_submit_failed(state, "duplicate element key or ID collision")
		return false
	}
	return true
}
