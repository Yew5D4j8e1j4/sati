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

Box_Config :: struct {
	using sizing:     Sizing,

	padding:          Insets,
	child_gap:        f32,
	alignment:        Alignment,
	layout_direction: Layout_Direction,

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
	scroll:           Scroll_Config,
	pointer_blocker:  bool,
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
		}
		element.floating = {
			expand = floating.expand,
			z_index = floating.z_index,
			inherit_clip = floating.inherit_clip,
		}
	}
	element.scroll_handoff = config.scroll.handoff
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

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}

Element :: struct {
	id:            u64,
	using node:    layout_engine.Node,
	last_child:    int,
	scroll:        Scroll_Info,
	auto_slots:    [Auto_ID_Kind]u64,
	pointer_blocker: bool,
	target_index:  int,
	color, overlay_color: Color,
	borders:       []Border,
	shadows:       []Shadow,
	image:         Image_Handle,
	image_fit:     Image_Fit,
	image_focus:   [2]f32,
	image_zoom:    f32,
	text:          ^Frame_Text,
	clip_axes:     Clip_Axes,
	radii:         Corner_Radius,
	clip_index:    u32,
	parent_clip:   u32,
	scroll_handoff: bool,
	floating:      Floating_Layer,
	paint_root:    int,
	subtree_end:   int,
}

Floating_Layer :: struct {
	expand: [2]f32,
	z_index: i16,
	inherit_clip: bool,
}

Frame_Text :: struct {
	state:  ^State,
	value:  string,
	config: Text_Config,
	lines:  [dynamic]Text_Run,
}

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

Element_Frame :: struct {
	viewport: [2]f32,
	pixel_density: f32,
	elements: [dynamic]Element,
	indices:  map[u64]int,
	order:    [dynamic]int,
	clips:    [dynamic]Clip_Geometry,
}

begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	layout.building.viewport = layout.viewport
	layout.building.pixel_density = layout.pixel_density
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

prepaint :: proc(state: ^State) -> bool {
	frame := &state.layout
	if frame.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	elements := frame.building.elements[:]
	if !layout_engine.compute_layout(elements, {.X = frame.viewport.x, .Y = frame.viewport.y}, frame_text_reflow) {return false}
	for &element in elements {
		if element.text == nil {continue}
		if _, ok := wrap_text(element.text, element.geometry.bounds.width, &element.text.lines); !ok {return false}
	}
	scroll_changed := false
	for &element in elements {
		if element.clip_axes == {} {continue}
		node := &element.rules
		geometry := &element.geometry
		content := geometry.content_size + node.start + node.end
		viewport := geometry.bounds
		if .X in node.overflow {
			offset := clamp(node.child_offset[.X], min(viewport.width - content[.X], 0), 0)
			scroll_changed |= offset != node.child_offset[.X]
			node.child_offset[.X] = offset
		}
		if .Y in node.overflow {
			offset := clamp(node.child_offset[.Y], min(viewport.height - content[.Y], 0), 0)
			scroll_changed |= offset != node.child_offset[.Y]
			node.child_offset[.Y] = offset
		}
	}
	if scroll_changed {layout_engine.position_nodes(elements)}
	return prepare_geometry(&frame.building, &frame.roots)
}

prepare_geometry :: proc(layout: ^Element_Frame, roots: ^[dynamic]Frame_Root) -> bool {
	count := len(layout.elements)
	if reserve(&layout.clips, count) != nil ||
	   reserve(&layout.order, count - 1) != nil ||
	   reserve(roots, count) != nil {return false}
	clear(&layout.clips)
	clear(&layout.order)
	clear(roots)
	append(&layout.clips, Clip_Geometry{})
	append(roots, Frame_Root{})
	elements := layout.elements[:]
	for &element, index in elements {
		if index == 0 {continue}
		node := &element.rules
		geometry := &element.geometry
		bounds := frame_element_bounds(&element)
		parent_clip := elements[element.parent].clip_index
		element.paint_root = elements[element.parent].paint_root
		if attachment := node.attachment; attachment.active {
			element.paint_root = index
			parent_clip = 0
			if element.floating.inherit_clip {
				parent_clip = elements[attachment.target].clip_index
			}
			append(roots, Frame_Root{index, element.floating.z_index})
		}
		element.parent_clip = parent_clip
		element.clip_index = parent_clip
		if element.clip_axes != {} {
			element.clip_index = u32(len(layout.clips))
			append(&layout.clips, Clip_Geometry{
				bounds = bounds, axes = element.clip_axes,
				parent_index = parent_clip, element_id = element.id,
			})
			content := geometry.content_size + node.start + node.end
			element.scroll = {
				found = node.overflow != {}, offset = {-node.child_offset[.X], -node.child_offset[.Y]},
				content = {content[.X], content[.Y]}, viewport = {bounds.width, bounds.height},
			}
		}
	}
	frame_order(layout, roots^[:])
	return true
}

Frame_Root :: struct {
	index: int,
	z:     i16,
}

frame_order :: proc(layout: ^Element_Frame, roots: []Frame_Root) {
	elements := layout.elements[:]
	slice.sort_by(roots, proc(a, b: Frame_Root) -> bool {
		if a.z == b.z {return a.index < b.index}
		return a.z < b.z
	})
	for tree in roots {
		root := tree.index
		index := root
		for {
			if index != 0 {append(&layout.order, index)}
			if child := layout_engine.flow_element(elements, elements[index].first_child); child != 0 {
				index = child
				continue
			}
			for index != root {
				elements[index].subtree_end = len(layout.order)
				if sibling := layout_engine.flow_element(elements, elements[index].next_sibling); sibling != 0 {
					index = sibling
					break
				}
				index = elements[index].parent
			}
			if index == root {
				elements[root].subtree_end = len(layout.order)
				break
			}
		}
	}
}

frame_shape :: proc(text: ^Frame_Text, value: string, glyphs: bool) -> (Text_Run, bool) {
	state := text.state
	if state.headless && text.config.font == FONT_DEFAULT && state.fonts.font_default == FONT_DEFAULT && state.fonts.builtin_font == FONT_DEFAULT {return {}, true}
	allocator := scratch_allocator(&state.scratch)
	if !glyphs {
		scratch_reset(&state.text_scratch)
		allocator = scratch_allocator(&state.text_scratch)
	}
	return shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
		f32(text.config.letter_spacing), value, allocator, glyphs)
}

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

frame_text_reflow :: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) {
	return wrap_text(element.text, width)
}

text_line_height :: proc(text: ^Frame_Text, run: Text_Run) -> f32 {
	return text.config.line_height != 0 ? f32(text.config.line_height) : run.height
}

frame_contains :: proc(layout: ^Layout, index: int, position: [2]f32) -> bool {
	element := &layout.completed.elements[index]
	bounds := frame_element_bounds(element)
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.completed.clips[:], element.parent_clip, position)
}

frame_element_bounds :: proc(element: ^Element) -> Bounds {
	bounds := element.geometry.bounds
	expand := element.floating.expand
	if expand == {} {return bounds}
	return {bounds.x - expand.x, bounds.y - expand.y,
		bounds.width + 2 * expand.x, bounds.height + 2 * expand.y}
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

Auto_ID_Kind :: enum {Box, Control, Leaf, Named}

scoped_hash :: proc(parent: u64, kind: Auto_ID_Kind, key: Element_Key) -> u64 {
	prefix := [3]u64{parent, u64(kind), key.index}
	return hash.fnv64a(transmute([]u8)key.name, hash.fnv64a(mem.slice_to_bytes(prefix[:])))
}

frame_lookup :: proc(frame: ^Element_Frame, parent: int, identifier: ID) -> int {
	if len(frame.elements) == 0 {return 0}
	parent_id := frame.elements[parent].id
	switch value in identifier {
	case string: return frame.indices[scoped_hash(parent_id, .Named, {name = value})]
	case Element_Key: return frame.indices[scoped_hash(parent_id, .Named, value)]
	case Scoped_Element_Key: return frame.indices[scoped_hash(value.parent.id, .Named, value.key)]
	case Element_ID: return frame.indices[value.id]
	}
	return parent
}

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

identify_element :: proc(state: ^State, element: ^Element, identifier: ID, kind: Auto_ID_Kind) -> bool {
	frame := &state.layout.building
	parent := &frame.elements[element.parent]
	if identifier == nil {
		element.id = scoped_hash(parent.id, kind, {index = parent.auto_slots[kind]})
		parent.auto_slots[kind] += 1
	} else {
		switch value in identifier {
		case string: element.id = scoped_hash(parent.id, .Named, {name = value})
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
    width: Insets,
    color: Paint_Color,
}

Paint_Data :: union {
    Paint_Rect,
    Paint_Text,
    Paint_Image,
    Paint_Shadow,
    Paint_Border,
}

Render_Command :: struct {
    bounds: Bounds,
    radii: Corner_Radius,
    clip: Clip_Rect,
    overlay: [4]f32,
    overlay_index: u32,
    data: Paint_Data,
}

Paint_Overlay_Node :: struct {
    parent: u32,
    gradient: u32,
    tint: [4]f32,
}

Render_Commands :: struct {
    commands: [dynamic]Render_Command,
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

Paint_Overlay_State :: struct {
    value: [4]f32,
    index: u32,
    end:   int,
}

Render_Command_Build :: struct {
    frame: ^Render_Commands,
    clip: Clip_Rect,
    overlay: Paint_Overlay_State,
    failed: bool,
}

paint_color :: proc(build: ^Render_Command_Build, color: Color, bounds: Bounds) -> Paint_Color {
    if !validate_color(color) {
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

paint_append :: proc(build: ^Render_Command_Build, command: Render_Command) -> bool {
    frame := build.frame
    if build.failed {return false}
    resolved := command
    resolved.clip = build.clip
    resolved.overlay = build.overlay.value
    resolved.overlay_index = build.overlay.index
    if _, error := append(&frame.commands, resolved); error != nil {
        log_error("Paint: could not allocate a paint command", "frame rejected", "")
        return false
    }
    return true
}

@(private)
paint_overlay_node :: proc(build: ^Render_Command_Build, node: Paint_Overlay_Node) -> (u32, bool) {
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

paint_overlay_start :: proc(build: ^Render_Command_Build, color: Color, bounds: Bounds, subtree_end: int) -> bool {
    if solid, is_solid := color.(RGBA); is_solid && !validate_rgba(solid) {
        log_error("Paint: invalid overlay color", "frame discarded", "use linear RGBA channels from 0 to 1")
        return false
    }
    stack := &build.overlay
    if _, error := append(&build.frame.overlay_stack, stack^); error != nil {
        log_error("Paint: could not allocate an overlay scope", "frame rejected", "")
        return false
    }
    stack.end = subtree_end
    switch value in color {
    case RGBA:
        tint := color_premultiply(value)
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

@(private)
cover_image_uv :: proc(element: ^Element, width, height: f32,
    box: Bounds) -> [4]f32 {
    if width <= 0 || height <= 0 || box.width <= 0 || box.height <= 0 {
        return {0, 0, 1, 1}
    }
    scale := max(box.width / width, box.height / height)
    zoom := max(element.image_zoom, 1)
    crop_width := min(box.width / (scale * zoom), width)
    crop_height := min(box.height / (scale * zoom), height)
    left := clamp(element.image_focus.x, 0, 1) * (width - crop_width)
    top := clamp(element.image_focus.y, 0, 1) * (height - crop_height)
    return {left / width, top / height, (left + crop_width) / width, (top + crop_height) / height}
}

render_command :: proc(box: Bounds, radii: Corner_Radius,
    data: Paint_Data) -> Render_Command {
    return {
        bounds = box, radii = radii,
        data = data,
    }
}

emit_box_shadows :: proc(build: ^Render_Command_Build, element: ^Element, box: Bounds, inset: bool) -> bool {
    for shadow_index := len(element.shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := element.shadows[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_append(build, render_command(box, element.radii,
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

emit_box_image :: proc(build: ^Render_Command_Build, images: ^Images, element: ^Element, box: Bounds) -> bool {
    if element.image == INVALID_IMAGE_HANDLE {
        return true
    }
    entry := image_entry(images, element.image)
    if entry == nil {
        log_error("Paint: invalid image handle", "frame rejected", "")
        return false
    }
    if entry.status != .Ready {
        return true
    }
    uv := [4]f32{0, 0, 1, 1}
    if element.image_fit == .Cover {
        uv = cover_image_uv(element, f32(entry.width), f32(entry.height), box)
    }
    return paint_append(build, render_command(box, element.radii, Paint_Image{handle = element.image, uv = uv}))
}

emit_box_commands :: proc(build: ^Render_Command_Build, images: ^Images, element: ^Element, box: Bounds) -> bool {
    if !emit_box_shadows(build, element, box, false) {
        return false
    }
    if element.color != nil && box.width > 0 && box.height > 0 {
        fill := paint_color(build, element.color, box)
        if build.failed || (paint_color_visible(fill) &&
           !paint_append(build, render_command(box, element.radii, Paint_Rect{fill = fill}))) {
            return false
        }
    }
    if !emit_box_image(build, images, element, box) {
        return false
    }
    if !emit_box_shadows(build, element, box, true) {
        return false
    }
    for ring in element.borders {
        if !paint_append(build, render_command(box, element.radii,
            Paint_Border{
                inset = ring.inset,
                width = ring.width,
                color = paint_color(build, ring.color, box),
            })) {
            return false
        }
    }
    return true
}

build_render_commands :: proc(state: ^State, frame: ^Render_Commands, viewport: Clip_Rect, layout: ^Element_Frame) -> (built: bool) {
	clear(&frame.commands)
	clear(&frame.gradients)
	clear(&frame.overlay_nodes)
	clear(&frame.overlay_stack)
	defer clear(&frame.overlay_stack)
	if resize(&frame.clip_rects, len(layout.clips)) != nil {return false}
	frame.clip_rects[0] = viewport
	for index in 1 ..< len(layout.clips) {
		clip := &layout.clips[index]
		next := paint_clip_rect(clip.bounds, clip.axes, viewport)
		outer := frame.clip_rects[clip.parent_index]
		frame.clip_rects[index] = {
			max(next.left, outer.left), max(next.top, outer.top),
			min(next.right, outer.right), min(next.bottom, outer.bottom),
		}
	}
	defer if !built {clear(&frame.commands)}
	build := Render_Command_Build{
		frame = frame, clip = viewport, overlay = {value = PAINT_OVERLAY_NONE},
	}
	for index, order_index in layout.order {
		for len(frame.overlay_stack) != 0 && order_index >= build.overlay.end {
			build.overlay = pop(&frame.overlay_stack)
		}
		element := &layout.elements[index]
		build.clip = frame.clip_rects[element.parent_clip]
		bounds := frame_element_bounds(element)
		if element.overlay_color != nil &&
		   !paint_overlay_start(&build, element.overlay_color, bounds, element.subtree_end) {return false}
		if !emit_box_commands(&build, &state.images, element, bounds) {return false}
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
				   !paint_append(&build, render_command(
						{x, y + (height - run.height) / 2, run.width, run.height}, {},
						Paint_Text{run = run, color = color},
					)) {return false}
				y += height
			}
		}

	}
	return !build.failed
}
