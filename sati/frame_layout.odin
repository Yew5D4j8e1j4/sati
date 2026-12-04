package sati

import "core:strings"
import "core:slice"
import "base:runtime"

Frame_Element :: struct {
	id:            u64,
	parent, first_child, last_child, next_sibling: int,
	rules:         Layout_Rules,
	geometry:      Layout_Result,
	scroll:        Scroll_Info,
	identity:      Frame_Identity,
	target_index:  int,
	box:           ^Box_Style,
	text:          ^Frame_Text,
	rich_text:     ^Rich_Text,
	clip_axes:     Clip_Axes,
	radii:         Corner_Radius,
	clip_index:    u32,
	parent_clip:   u32,
	scrollable:    bool,
	floating:      Floating_Layer,
	paint_root:    int,
	subtree_end:   int,
}

Floating_Layer :: struct {
	expand: [2]f32,
	z_index: i16,
	capture, inherit_clip: bool,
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

frame_text_intrinsic :: proc(text: ^Frame_Text) -> (intrinsic: Intrinsic, ok: bool) {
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
	elements: [dynamic]Frame_Element,
	indices:  map[u64]int,
	keys:     [dynamic]u8,
}

frame_begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	clear(&layout.building.elements)
	clear(&layout.building.indices)
	clear(&layout.building.keys)
	layout.open = 0
	root := Frame_Element{identity = {previous_index = -1}}
	if len(layout.completed.elements) != 0 {
		root.identity.previous_index = 0
		root.identity.previous_cursor = layout.completed.elements[0].first_child
	}
	if _, error := append(&layout.building.elements, root); error != nil {
		layout_submit_failed(state, "could not allocate the viewport element")
		return false
	}
	return true
}

frame_add_element :: proc(state: ^State, identifier: ID, site: runtime.Source_Code_Location) -> int {
	layout := &state.layout
	frame := &layout.building
	if layout.layout_failed {return 0}
	element := Frame_Element{parent = layout.open}
	if !identify_element(state, &element, identifier, site) {return 0}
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

frame_solve :: proc(state: ^State) -> bool {
	frame := &state.layout
	if frame.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	elements := frame.building.elements[:]
	if !solve_layout(elements, {.X = frame.viewport.x, .Y = frame.viewport.y}) {return false}
	scroll_changed := false
	for &element in elements {
		if !element.scrollable {continue}
		node := &element.rules
		geometry := &element.geometry
		content := geometry.content_size + node.start + node.end
		viewport := geometry.bounds
		if element.clip_axes.horizontal {
			offset := clamp(node.child_offset[.X], min(viewport.width - content[.X], 0), 0)
			scroll_changed |= offset != node.child_offset[.X]
			node.child_offset[.X] = offset
		}
		if element.clip_axes.vertical {
			offset := clamp(node.child_offset[.Y], min(viewport.height - content[.Y], 0), 0)
			scroll_changed |= offset != node.child_offset[.Y]
			node.child_offset[.Y] = offset
		}
	}
	if scroll_changed {position_nodes(elements)}
	return frame_publish(frame)
}

frame_publish :: proc(layout: ^Layout) -> bool {
	count := len(layout.building.elements)
	if reserve(&layout.clips, count) != nil ||
	   reserve(&layout.order, count - 1) != nil ||
	   reserve(&layout.roots, count) != nil {return false}
	layout.completed, layout.building = layout.building, layout.completed
	clear(&layout.clips)
	clear(&layout.order)
	clear(&layout.roots)
	append(&layout.clips, Clip_Geometry{})
	append(&layout.roots, Frame_Root{})
	elements := layout.completed.elements[:]
	for &element, index in elements {
		if index == 0 {continue}
		node := &element.rules
		geometry := &element.geometry
		bounds := frame_element_bounds(&element)
		parent_clip := elements[element.parent].clip_index
		element.paint_root = elements[element.parent].paint_root
		if attachment, ok := node.attachment.?; ok {
			element.paint_root = index
			parent_clip = 0
			if element.floating.inherit_clip {
				parent_clip = elements[attachment.target].clip_index
			}
			append(&layout.roots, Frame_Root{index, element.floating.z_index})
		}
		element.parent_clip = parent_clip
		element.clip_index = parent_clip
		if element.clip_axes != {} {
			element.clip_index = u32(len(layout.clips))
			radii := element.clip_axes.horizontal && element.clip_axes.vertical ? element.radii : Corner_Radius{}
			append(&layout.clips, Clip_Geometry{
				bounds = bounds, axes = element.clip_axes,
				radii = radii, parent_index = parent_clip,
				element_id = element.id, scrollable = element.scrollable,
			})
			content := geometry.content_size + node.start + node.end
			element.scroll = {
				found = true, offset = {-node.child_offset[.X], -node.child_offset[.Y]},
				content = {content[.X], content[.Y]}, viewport = {bounds.width, bounds.height},
			}
		}
	}
	frame_order(layout)
	return true
}

Frame_Root :: struct {
	index: int,
	z:     i16,
}

frame_order :: proc(layout: ^Layout) {
	elements := layout.completed.elements[:]
	slice.sort_by(layout.roots[:], proc(a, b: Frame_Root) -> bool {
		if a.z == b.z {return a.index < b.index}
		return a.z < b.z
	})
	for tree in layout.roots {
		root := tree.index
		index := root
		for {
			if index != 0 {append(&layout.order, index)}
			if child := flow_element(elements, elements[index].first_child); child != 0 {
				index = child
				continue
			}
			for index != root {
				elements[index].subtree_end = len(layout.order)
				if sibling := flow_element(elements, elements[index].next_sibling); sibling != 0 {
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
	if state.headless && text.config.font == FONT_DEFAULT && state.fonts.font_default == FONT_DEFAULT {return {}, true}
	allocator := scratch_allocator(&state.scratch)
	if !glyphs {
		scratch_reset(&state.text_scratch)
		allocator = scratch_allocator(&state.text_scratch)
	}
	return shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
		f32(text.config.letter_spacing), value, allocator, glyphs)
}

frame_text_reflow :: proc(text: ^Frame_Text, width: f32) -> (height: f32, ok: bool) {
	clear(&text.lines)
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
			run, shaped := frame_shape(text, visible, !text.state.headless)
			if !shaped {return 0, false}
			if _, err := append(&text.lines, run); err != nil {return 0, false}
			height += text_line_height(text, run)
			line = strings.trim_left(line[take:], " ")
			if len(line) == 0 {break}
		}
		if !more {break}
		remaining = rest
	}
	return height, true
}

text_line_height :: proc(text: ^Frame_Text, run: Text_Run) -> f32 {
	return text.config.line_height != 0 ? f32(text.config.line_height) : run.height
}

frame_contains :: proc(layout: ^Layout, index: int, position: [2]f32) -> bool {
	element := &layout.completed.elements[index]
	bounds := frame_element_bounds(element)
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.clips[:], element.parent_clip, position)
}

frame_element_bounds :: proc(element: ^Frame_Element) -> Bounds {
	bounds := element.geometry.bounds
	expand := element.floating.expand
	if expand == {} {return bounds}
	return {bounds.x - expand.x, bounds.y - expand.y,
		bounds.width + 2 * expand.x, bounds.height + 2 * expand.y}
}
