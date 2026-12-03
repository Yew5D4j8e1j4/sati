package sati

import "core:strings"
import "core:slice"
import L "layout"

Frame_Element :: struct {
	id:            u32,
	child_count:   u32,
	box:           ^Box_Style,
	text:          ^Frame_Text,
	rich_text:     ^Rich_Text,
	clip_axes:     Clip_Axes,
	clip_radii:    [4]f32,
	clip_index:    u32,
	parent_clip:   u32,
	scrollable:    bool,
	floating:      Floating_Config,
	root:          int,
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

frame_text_intrinsic :: proc(text: ^Frame_Text) -> (intrinsic: L.Intrinsic, ok: bool) {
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
	intrinsic.reflow_height = frame_text_reflow
	intrinsic.data = text
	return intrinsic, true
}

Published_Element :: struct {
	bounds: Bounds,
	clip:   u32,
	scroll: Scroll_Info,
}

frame_begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	clear(&layout.nodes)
	clear(&layout.elements)
	clear(&layout.indices)
	layout.open = 0
	frame_add_element(state, 0)
	return !layout.layout_failed
}

frame_add_element :: proc(state: ^State, element_id: u32) -> int {
	layout := &state.layout
	if layout.layout_failed {return 0}
	index := len(layout.nodes)
	if _, err := append(&layout.nodes, L.Node{parent = layout.open}); err != nil {
		layout_submit_failed(state, "could not allocate layout node")
		return 0
	}
	if _, err := append(&layout.elements, Frame_Element{id = element_id}); err != nil {
		layout_submit_failed(state, "could not allocate frame element")
		return 0
	}
	if element_id != 0 {
		_, slot, inserted, err := map_entry(&layout.indices, element_id)
		if err != nil || !inserted {
			layout_submit_failed(state, err != nil ? "could not index layout node" : "duplicate element ID")
			return 0
		}
		slot^ = index
	}
	return index
}

frame_attach_point :: proc(point: Attach_Point) -> [L.Axis]L.Alignment {
	return {.X = L.Alignment(int(point) / 3), .Y = L.Alignment(int(point) % 3)}
}

frame_solve :: proc(state: ^State) -> bool {
	layout := &state.layout
	if layout.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	if resize(&layout.geometry, len(layout.nodes)) != nil {return false}
	for &element, index in layout.elements {
		if index == 0 {continue}
		node := &layout.nodes[index]
		element.root = layout.elements[node.parent].root
		floating := element.floating
		if floating.attachTo != .None {
			target := node.parent
			switch floating.attachTo {
			case .Root: target = 0
			case .ElementWithId:
				found: bool
				target, found = layout.indices[floating.parentId]
				if !found || target >= index {
					layout_submit_failed(state, "a floating box must attach to an element declared before it")
					return false
				}
			case .Parent, .None:
			}
			node.attachment = L.Attachment{
				target = target,
				target_alignment = frame_attach_point(floating.attachment.parent),
				node_alignment = frame_attach_point(floating.attachment.element),
				offset = {.X = floating.offset.x, .Y = floating.offset.y},
			}
			element.root = index
		}
	}
	if !L.solve(layout.nodes[:], layout.geometry[:], {.X = layout.viewport.x, .Y = layout.viewport.y}) {return false}
	scroll_changed := false
	for element, index in layout.elements {
		if !element.scrollable {continue}
		node := &layout.nodes[index]
		geometry := layout.geometry[index]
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
	if scroll_changed {L.position_nodes(layout.nodes[:], layout.geometry[:])}
	return frame_publish(layout)
}

frame_publish :: proc(layout: ^Layout) -> bool {
	if reserve(&layout.published, len(layout.elements)) != nil ||
		reserve(&layout.clips, len(layout.elements)) != nil ||
	   reserve(&layout.order, len(layout.elements) * 2) != nil ||
	   reserve(&layout.roots, len(layout.elements)) != nil {return false}
	clear(&layout.published)
	clear(&layout.clips)
	clear(&layout.order)
	clear(&layout.roots)
	append(&layout.clips, Clip_Geometry{})
	append(&layout.roots, Frame_Root{})
	for &element, index in layout.elements {
		if index == 0 {continue}
		node := &layout.nodes[index]
		geometry := &layout.geometry[index]
		bounds := frame_element_bounds(layout, index)
		parent_clip := layout.elements[node.parent].clip_index
		if attachment, ok := node.attachment.?; ok {
			parent_clip = 0
			if element.floating.clipTo == .AttachedParent {
				parent_clip = layout.elements[attachment.target].clip_index
			}
			append(&layout.roots, Frame_Root{index, element.floating.zIndex})
		}
		element.parent_clip = parent_clip
		element.clip_index = parent_clip
		published := Published_Element{bounds = bounds, clip = parent_clip}
		if element.clip_axes != {} {
			element.clip_index = u32(len(layout.clips))
			published.clip = element.clip_index
			append(&layout.clips, Clip_Geometry{
				bounds = bounds, axes = element.clip_axes,
				radii = element.clip_radii, parent_index = parent_clip,
				element_id = element.id, scrollable = element.scrollable,
			})
			content := geometry.content_size + node.start + node.end
			published.scroll = {
				found = true, offset = {-node.child_offset[.X], -node.child_offset[.Y]},
				content = {content[.X], content[.Y]}, viewport = {bounds.width, bounds.height},
			}
		}
		if element.id != 0 {layout.published[element.id] = published}
	}
	frame_order(layout)
	return true
}

Frame_Root :: struct {
	index: int,
	z:     i16,
}

frame_order :: proc(layout: ^Layout) {
	slice.sort_by(layout.roots[:], proc(a, b: Frame_Root) -> bool {
		if a.z == b.z {return a.index < b.index}
		return a.z < b.z
	})
	for tree in layout.roots {
		root := tree.index
		index := root
		for {
			if index != 0 {append(&layout.order, index)}
			if child := layout.geometry[index].first_child; child != 0 {
				index = child
				continue
			}
			for index != root {
				append(&layout.order, -index)
				if sibling := layout.geometry[index].next_sibling; sibling != 0 {
					index = sibling
					break
				}
				index = layout.nodes[index].parent
			}
			if index == root {
				if root != 0 {append(&layout.order, -root)}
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

frame_text_reflow :: proc(width: f32, data: rawptr) -> (height: f32, ok: bool) {
	text := cast(^Frame_Text)data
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
	bounds := frame_element_bounds(layout, index)
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.clips[:], layout.elements[index].parent_clip, position)
}

frame_element_bounds :: proc(layout: ^Layout, index: int) -> Bounds {
	bounds := layout.geometry[index].bounds
	expand := layout.elements[index].floating.expand
	if layout.elements[index].floating.attachTo == .None {return bounds}
	return {bounds.x - expand.width, bounds.y - expand.height,
		bounds.width + 2 * expand.width, bounds.height + 2 * expand.height}
}
