package sati

import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import L "layout"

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

color_to_linear :: proc(color: RGBA) -> [4]f32 {
	return {
		srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
		srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
		srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
		clamp(color.a / 255, 0, 1),
	}
}

@(private)
color_premultiply :: proc(color: RGBA) -> [4]f32 {
	linear := color_to_linear(color)
	linear.rgb *= linear.a
	return linear
}

@(private)
color_unpremultiply :: proc(linear: [4]f32) -> RGBA {
	if !(linear.a > 0) {return {}}
	color := RGBA{0, 0, 0, min(linear.a, 1) * 255}
	for i in 0 ..< 3 {
		v := clamp(linear[i] / linear.a, 0, 1)
		color[i] = linear_to_srgb_f32(v) * 255
	}
	return color
}

@(private)
color_over :: proc(top, bottom: RGBA) -> RGBA {
	if top.a <= 0 {return bottom}
	if top.a >= 255 || bottom.a <= 0 {return top}
	foreground := color_premultiply(top)
	return color_unpremultiply(foreground + color_premultiply(bottom) * (1 - foreground.a))
}

@(private)
color_rgba_valid :: proc(color: RGBA) -> bool {
	for v in color {if math.is_nan(v) || math.is_inf(v) {return false}}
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

id :: proc(label: string, index: u32 = 0) -> Element_ID {
	hash := index
	for at in 0 ..< len(label) {
		hash += u32(i32(i8(label[at])))
		hash += hash << 10
		hash ~= hash >> 6
	}
	hash += hash << 3
	hash ~= hash >> 11
	hash += hash << 15
	return {hash + 1}
}

ID :: union {
	string,
	Element_ID,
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
	user_data:      rawptr,
}

@(private)
explicit_element_id :: proc(arg: ID) -> Element_ID {
	switch value in arg {
	case string:
		return id(value)
	case Element_ID:
		return value
	}
	return {}
}

@(private)
resolve_element_id :: proc(state: ^State, arg: ID) -> Element_ID {
	element_id := explicit_element_id(arg)
	if element_id.id != 0 {return element_id}
	if !state.in_frame || state.layout.open == 0 || state.layout.layout_failed {return {}}
	return {id = state.layout.elements[state.layout.open].id}
}

Box_Layout :: struct {
	padding:          Edge_Value(Padding),
	child_gap:        u16,
	child_alignment:  Child_Alignment,
	layout_direction: Layout_Direction,
}

Box_Paint :: struct {
	color:         Color,
	overlay_color: Color,
	corner_radius: Edge_Value(Corner_Radius),
	border:        Borders,
	shadow:        Shadows,
	image:         Image_Handle,
	image_fit:     Image_Fit,
	image_focus:   [2]f32,
	image_zoom:    f32,
}

Box_Config :: struct {
	using sizing: Sizing,
	using layout: Box_Layout,
	using paint:  Box_Paint,
	aspect_ratio: Aspect_Ratio,
	floating:     Floating_Config,
	clip:         Clip_Config,
	scrollable:   bool,
	user_data:    rawptr,
}

@(deferred_in_out = box_end)
box :: proc(config: Box_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	return box_open(config, id, ui) != nil
}

@(private)
box_end :: proc(_: Box_Config, _: ID, ui: ^Context, opened: bool) {
	if opened {box_close(ui)}
}

@(private)
box_open :: proc(
	config: Box_Config,
	id: ID = {},
	ui: ^Context = nil,
) -> ^Context {
	state := require_frame_state(ui)
	if state == nil {return nil}
	if open_element(state, id).id == 0 {return nil}
	configure_box(state, config)
	return state.ui_context
}

@(private)
open_element :: proc(state: ^State, arg: ID) -> Element_ID {
	layout := &state.layout
	if layout.layout_failed {return {}}
	element_id := explicit_element_id(arg)
	if element_id.id == 0 {
		parent := &layout.elements[layout.open]
		element_id = id("Sati automatic box", parent.id ~ parent.child_count * 0x9e37_79b9)
		parent.child_count += 1
	}
	index := frame_add_element(state, element_id.id)
	if index == 0 {return {}}
	layout.open = index
	return element_id
}

@(private)
configure_box :: proc(state: ^State, config: Box_Config) {
	layout := &state.layout
	if !sizing_axis_valid(config.width) ||
	   !sizing_axis_valid(config.height) ||
	   !padding_valid(config.padding) {
		layout_submit_failed(state, "invalid sizing or padding")
		return
	}
	element := &layout.elements[layout.open]
	node := &layout.nodes[layout.open]
	padding := resolve_edges(config.padding)
	radius := resolve_edges(config.corner_radius)
	node.size = {.X = resolve_sizing_axis(config.width), .Y = resolve_sizing_axis(config.height)}
	node.start = {.X = f32(padding.left), .Y = f32(padding.top)}
	node.end = {.X = f32(padding.right), .Y = f32(padding.bottom)}
	node.gap = f32(config.child_gap)
	node.direction = config.layout_direction == .TopToBottom ? .Y : .X
	align_x := [Align_X]L.Alignment{.Left = .Start, .Center = .Center, .Right = .End}
	align_y := [Align_Y]L.Alignment{.Top = .Start, .Center = .Center, .Bottom = .End}
	node.alignment = {.X = align_x[config.child_alignment.x], .Y = align_y[config.child_alignment.y]}
	node.aspect_ratio = config.aspect_ratio.aspectRatio
	element.clip_axes = {config.clip.horizontal, config.clip.vertical}
	if config.clip.horizontal {node.overflow += {.X}}
	if config.clip.vertical {node.overflow += {.Y}}
	if config.clip.horizontal && config.clip.vertical {element.clip_radii = corner_radii(radius)}
	element.floating = config.floating
	element.scrollable = config.scrollable
	offset := config.clip.childOffset
	if config.scrollable && (config.clip.horizontal || config.clip.vertical) {
		previous := layout.published[element.id].scroll
		if previous.found {offset = -previous.offset}
	}
	node.child_offset = {.X = offset.x, .Y = offset.y}
	if config.color != nil || config.border != nil || config.shadow != nil ||
	   config.image != INVALID_IMAGE_HANDLE || config.overlay_color != nil {
		allocator := scratch_allocator(&state.scratch)
		style := new(Box_Style, allocator)
		if style == nil {layout_submit_failed(state, "box paint storage exhausted"); return}
		borders, borders_error := paint_layers_copy(config.border, allocator)
		shadows, shadows_error := paint_layers_copy(config.shadow, allocator)
		if borders_error != nil || shadows_error != nil {
			layout_submit_failed(state, "could not copy box paint layers")
			return
		}
		style^ = {
			color   = config.color,
			overlay = config.overlay_color,
			radii   = corner_radii(radius),
			shadows = shadows,
			borders = borders,
			image   = {config.image, config.image_fit, config.image_focus, config.image_zoom},
		}
		element.box = style
	}
}

@(private)
layout_submit_failed :: proc(state: ^State, cause: string) {
	state.layout.layout_failed = true
	log_error("Sati: layout submission failed", cause, "frame rejected")
}

@(private)
box_close :: proc(ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil {return}
	layout := &state.layout
	if layout.open == 0 {layout_submit_failed(state, "no box is open"); return}
	layout.open = layout.nodes[layout.open].parent
}

text :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || value == "" {return}
	allocator := scratch_allocator(&state.scratch)
	text := new(Frame_Text, allocator)
	if text == nil {layout_submit_failed(state, "could not allocate text"); return}
	owned, err := strings.clone(value, allocator)
	if err != nil {layout_submit_failed(state, "could not copy text"); return}
	text^ = {state = state, value = owned, config = config}
	text.lines.allocator = allocator
	if text.config.color == nil {text.config.color = get_palette(ui).color_text}
	if text.config.font_size == 0 {text.config.font_size = 18}
	intrinsic, shaped := frame_text_intrinsic(text)
	if !shaped {layout_submit_failed(state, "text measurement failed"); return}
	index := frame_add_element(state, 0)
	if index == 0 {return}
	state.layout.elements[index].text = text
	state.layout.nodes[index].intrinsic = intrinsic
}

Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Paint_Layers :: union($T: typeid) {
	T,
	[]T,
}
Shadows :: Paint_Layers(Shadow)
Borders :: Paint_Layers(Border)

@(private)
paint_layers :: proc(value: ^Paint_Layers($T)) -> []T {
	switch &layers in value^ {
	case T:
		return mem.slice_ptr(&layers, 1)
	case []T:
		return layers
	}
	return nil
}

@(private)
paint_layers_copy :: proc(
	value: Paint_Layers($T),
	allocator: mem.Allocator,
) -> (
	Paint_Layers(T),
	mem.Allocator_Error,
) {
	switch layers in value {
	case T:
		return layers, nil
	case []T:
		cloned, error := slice.clone(layers, allocator)
		return cloned, error
	}
	return nil, nil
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

Border_Width :: struct {
	left, top, right, bottom: f32,
}

Border :: struct {
	inset: f32,
	width: Edge_Value(Border_Width),
	color: Color,
}

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}

Image_Reference :: struct {
	image: Image_Handle,
	fit:   Image_Fit,
	focus: [2]f32,
	zoom:  f32,
}

Box_Style :: struct {
	color:   Color,
	overlay: Color,
	radii:   [4]f32,
	shadows: Shadows,
	borders: Borders,
	image:   Image_Reference,
}

Text_Span :: struct {
	first, last:    int,
	font:           Maybe(Font),
	font_size:      u16,
	letter_spacing: Maybe(u16),
	color:          Color,
}

Rich_Text_Config :: struct {
	font:                      Font,
	font_size, letter_spacing: u16,
	color:                     Color,
	wrap_width, line_height:   f32,
	alignment:                 Text_Alignment,
}

@(private)
Rich_Text_Style :: struct {
	font:                      Font,
	font_size, letter_spacing: u16,
}

@(private)
Rich_Text_Range :: struct {
	first, last: int,
	style:       Rich_Text_Style,
	color:       Color,
}

@(private)
Rich_Text_Run :: struct {
	run:   Text_Run,
	first: int,
	x, y:  f32,
}

@(private)
Rich_Text :: struct {
	ranges: []Rich_Text_Range,
	runs:   []Rich_Text_Run,
}

@(private)
rich_text_range :: proc(ranges: []Rich_Text_Range, offset: int) -> int {
	lo, hi := 0, len(ranges)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if ranges[mid].last <= offset {lo = mid + 1} else {hi = mid}
	}
	return min(lo, len(ranges) - 1)
}

@(private)
rich_text_shape :: proc(
	state: ^State,
	value: string,
	ranges: []Rich_Text_Range,
	first, last: int,
	runs: ^[dynamic]Rich_Text_Run = nil,
) -> (
	width, ascent, descent: f32,
	ok: bool,
) {
	allocator := scratch_allocator(&state.scratch)
	density := state.layout.pixel_density
	if first == last {
		style := ranges[rich_text_range(ranges, first)].style
		if state.headless &&
		   style.font == FONT_DEFAULT &&
		   state.fonts.font_default == FONT_DEFAULT {
			return 0, f32(style.font_size), 0, true
		}
		run, shaped := shape_text(
			&state.fonts,
			style.font,
			style.font_size,
			density,
			f32(style.letter_spacing),
			"",
			allocator,
		)
		return 0, run.ascent, max(run.height - run.ascent, 0), shaped
	}
	at := first
	index := rich_text_range(ranges, first)
	for at < last {
		style := ranges[index].style
		end := min(ranges[index].last, last)
		for end < last && ranges[index + 1].style == style {
			index += 1
			end = min(ranges[index].last, last)
		}
		if state.headless &&
		   style.font == FONT_DEFAULT &&
		   state.fonts.font_default == FONT_DEFAULT {
			ascent = max(ascent, f32(style.font_size))
		} else {
			run, shaped := shape_text(
				&state.fonts,
				style.font,
				style.font_size,
				density,
				f32(style.letter_spacing),
				value[at:end],
				allocator,
			)
			if !shaped {return width, ascent, descent, false}
			if runs != nil {
				if _, err := append(runs, Rich_Text_Run{run = run, first = at, x = width});
				   err != nil {
					return width, ascent, descent, false
				}
			}
			width += run.width
			ascent = max(ascent, run.ascent)
			descent = max(descent, run.height - run.ascent)
		}
		if end < last {width += f32(style.letter_spacing)}
		at = end
		index += 1
	}
	return width, ascent, descent, true
}

rich_text :: proc(
	value: string,
	spans: []Text_Span,
	config: Rich_Text_Config = {},
	id: ID = {},
	ui: ^Context = nil,
) -> bool {
	state := require_frame_state(ui)
	if state == nil ||
	   state.layout.layout_failed ||
	   len(value) > int(max(i32)) ||
	   !utf8.valid_string(value) ||
	   math.is_nan(config.wrap_width) ||
	   math.is_inf(config.wrap_width) ||
	   config.wrap_width < 0 ||
	   math.is_nan(config.line_height) ||
	   math.is_inf(config.line_height) ||
	   config.line_height < 0 {return false}
	if value == "" {return len(spans) == 0}
	base := Rich_Text_Style {
		config.font,
		config.font_size == 0 ? 18 : config.font_size,
		config.letter_spacing,
	}
	color := config.color
	if color == nil {color = get_palette(ui).color_text}
	allocator := scratch_allocator(&state.scratch)
	ranges: [dynamic]Rich_Text_Range
	ranges.allocator = allocator
	at := 0
	for span in spans {
		if span.first < at ||
		   span.last <= span.first ||
		   span.last > len(value) ||
		   (u8(value[span.first]) & 0xc0) == 0x80 ||
		   (span.last < len(value) && (u8(value[span.last]) & 0xc0) == 0x80) {return false}
		if at < span.first {
			if _, err := append(&ranges, Rich_Text_Range{at, span.first, base, color});
			   err != nil {return false}
		}
		style := Rich_Text_Style {
			span.font.? or_else base.font,
			span.font_size == 0 ? base.font_size : span.font_size,
			span.letter_spacing.? or_else base.letter_spacing,
		}
		fill := span.color
		if fill == nil {fill = color}
		if _, err := append(&ranges, Rich_Text_Range{span.first, span.last, style, fill});
		   err != nil {return false}
		at = span.last
	}
	if at < len(value) {
		if _, err := append(&ranges, Rich_Text_Range{at, len(value), base, color});
		   err != nil {return false}
	}
	if len(ranges) > 1 {
		aligned: [dynamic]Rich_Text_Range
		aligned.allocator = allocator
		index, previous := 0, -1
		iterator := utf8.decode_grapheme_iterator_make(value)
		for grapheme, position in utf8.decode_grapheme_iterate(&iterator) {
			first, last := position.byte_index, position.byte_index + len(grapheme)
			for ranges[index].last <= first {index += 1}
			owner_index := index
			owner := ranges[index]
			for index + 1 < len(ranges) && ranges[index].last < last {
				index += 1
				if ranges[index].style != owner.style {return false}
			}
			if owner_index == previous {
				aligned[len(aligned) - 1].last = last
			} else {
				if _, err := append(
					&aligned,
					Rich_Text_Range{first, last, owner.style, owner.color},
				); err != nil {return false}
				previous = owner_index
			}
		}
		ranges = aligned
	}
	runs: [dynamic]Rich_Text_Run
	runs.allocator = allocator
	width, height: f32
	breaks: [dynamic]int
	breaks.allocator = allocator
	start := 0
	for start <= len(value) {
		end := start
		for end < len(value) && value[end] != '\n' && value[end] != '\r' {end += 1}
		if start == end || config.wrap_width == 0 {
			if _, err := append(&breaks, end); err != nil {return false}
		} else {
			iterator := utf8.decode_grapheme_iterator_make(value[start:end])
			for _, grapheme in utf8.decode_grapheme_iterate(&iterator) {
				offset := start + grapheme.byte_index
				if offset > start && value[offset - 1] == ' ' && value[offset] != ' ' {
					if _, err := append(&breaks, offset); err != nil {return false}
				}
			}
			if _, err := append(&breaks, end); err != nil {return false}
		}
		next := 0
		for next < len(breaks) {
			chosen := next
			if config.wrap_width > 0 {
				remaining := len(breaks) - next - 1
				for stride := min(1, remaining); stride > 0; stride = min(stride * 2, remaining) {
					index := next + stride
					w, _, _, ok := rich_text_shape(state, value, ranges[:], start, breaks[index])
					if !ok {return false}
					if w <= config.wrap_width {
						chosen = index
						if stride == remaining {break}
						continue
					}
					lo, hi := chosen, index
					for hi - lo > 1 {
						mid := lo + (hi - lo) / 2
						w, _, _, ok = rich_text_shape(state, value, ranges[:], start, breaks[mid])
						if !ok {return false}
						if w <= config.wrap_width {lo = mid} else {hi = mid}
					}
					chosen = lo
					break
				}
			}
			end_line := breaks[chosen]
			if chosen + 1 < len(breaks) {
				for end_line > start && value[end_line - 1] == ' ' {end_line -= 1}
			}
			first_run := len(runs)
			line_width, ascent, descent, ok := rich_text_shape(
				state,
				value,
				ranges[:],
				start,
				end_line,
				&runs,
			)
			if !ok {return false}
			line_height := max(ascent + descent, config.line_height)
			left: f32
			if config.wrap_width > line_width {
				switch config.alignment {
				case .Left:
				case .Center:
					left = (config.wrap_width - line_width) * 0.5
				case .Right:
					left = config.wrap_width - line_width
				}
			}
			baseline := height + ascent + (line_height - ascent - descent) * 0.5
			for &placed in runs[first_run:] {placed.x += left; placed.y = baseline - placed.run.ascent}
			width = max(width, line_width)
			height += line_height
			next = chosen + 1
			start = breaks[chosen]
		}
		clear(&breaks)
		if end == len(value) {break}
		start = end + 1
		if value[end] == '\r' && start < len(value) && value[start] == '\n' {start += 1}
	}
	placed := new(Rich_Text, allocator)
	if placed == nil {return false}
	placed^ = {ranges[:], runs[:]}
	index := frame_add_element(state, explicit_element_id(id).id)
	if index == 0 {return false}
	state.layout.elements[index].rich_text = placed
	state.layout.nodes[index].size = {
		.X = {.Fixed, 0, 0, width},
		.Y = {.Fixed, 0, 0, height},
	}
	return true
}
