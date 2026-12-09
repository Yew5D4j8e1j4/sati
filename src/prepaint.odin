package sati

import "core:math"
import "core:slice"
import layout_engine "layout"

@(private)
Clip_Geometry :: struct {
	bounds:       Bounds,
	parent_index: u32,
	axes:         Clip_Config,
	element_id:   u64,
}

@(private)
Frame_Root :: struct {
	index: int,
	z:     i16,
}

@(private)
Layout :: struct {
	viewport:       [2]f32,
	geometry_stale: bool,
	layout_failed:  bool,
	pixel_density:  f32,
	completed:      Element_Frame,
	building:       Element_Frame,
	roots:          [dynamic]Frame_Root,
	open:           int,
}

Scroll_Info :: struct {
	offset:   [2]f32,
	viewport: [2]f32,
	content:  [2]f32,
	found:    bool,
}

@(private)
completed_element :: proc(layout: ^Layout, id: u64) -> ^Element {
	index := layout.completed.indices[id]
	return index != 0 ? &layout.completed.elements[index] : nil
}

@(private)
prepaint :: proc(state: ^State) -> bool {
	frame := &state.layout
	if frame.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	elements := frame.building.elements[:]
	if !layout_engine.compute_layout(elements, {.X = frame.viewport.x, .Y = frame.viewport.y}, frame_text_reflow) {return false}
	for &element in elements {
		if element.text == nil || element.text.pre_shaped {continue}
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

@(private)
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
			if u64(len(layout.clips)) > u64(max(u32)) {return false}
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

@(private)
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

@(private)
prepare_hit_geometry :: proc(frame: ^Element_Frame, interaction: ^Interaction) {
	// Registration can occur after declaring a child, e.g. for a composite
	// widget. Tab traverses declaration order, not registration or z-order.
	write := 0
	for &element in frame.elements {
		id := Element_ID{element.id}
		slot := &interaction.target_index_by_id[id]
		if slot == nil {continue}
		index := slot^
		if index != write {
			displaced := interaction.targets[write].id
			interaction.targets[write], interaction.targets[index] = interaction.targets[index], interaction.targets[write]
			interaction.target_index_by_id[displaced] = index
			slot^ = write
		}
		interaction.targets[write].clip_index = element.clip_index
		element.target_index = write + 1
		write += 1
	}
	for target in interaction.targets[write:] {delete_key(&interaction.target_index_by_id, target.id)}
	resize(&interaction.targets, write)
}

@(private)
frame_contains :: proc(layout: ^Layout, index: int, position: [2]f32) -> bool {
	element := &layout.completed.elements[index]
	bounds := frame_element_bounds(element)
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.completed.clips[:], element.parent_clip, position)
}

@(private)
frame_element_bounds :: proc(element: ^Element) -> Bounds {
	bounds := element.geometry.bounds
	expand := element.floating.expand
	if expand == {} {return bounds}
	return {bounds.x - expand.x, bounds.y - expand.y,
		bounds.width + 2 * expand.x, bounds.height + 2 * expand.y}
}

@(private)
clip_chain_contains :: proc(clips: []Clip_Geometry, index: u32, position: [2]f32) -> bool {
	current := index
	for current != 0 {
		if u64(current) >= u64(len(clips)) {return false}
		clip := clips[current]
		if clip.parent_index >= current || !clip_contains_point(clip, position) {return false}
		current = clip.parent_index
	}
	return true
}

@(private)
scroll_viewport_contains :: proc(clips: []Clip_Geometry, clip: u32, position: [2]f32) -> bool {
	if clip == 0 || u64(clip) >= u64(len(clips)) {return false}
	bounds := clips[clip].bounds
	if position.x < bounds.x || position.x >= bounds.x + bounds.width ||
		position.y < bounds.y || position.y >= bounds.y + bounds.height {return false}
	return clip_chain_contains(clips, clip, position)
}

@(private)
clip_contains_point :: proc(clip: Clip_Geometry, position: [2]f32) -> bool {
	box := clip.bounds
	x, y := position.x - box.x, position.y - box.y
	return (!clip.axes.horizontal || (0 <= x && x < box.width)) &&
		(!clip.axes.vertical || (0 <= y && y < box.height))
}

@(private)
scroll_geometry :: proc(data: ^Element) -> (position: ^[2]f32, limit: [2]f32) {
	if data == nil || !data.scroll.found {return}
	position = &data.scroll.offset
	if .X in data.rules.overflow {limit.x = max(data.scroll.content.x - data.scroll.viewport.x, 0)}
	if .Y in data.rules.overflow {limit.y = max(data.scroll.content.y - data.scroll.viewport.y, 0)}
	return
}

@(private)
scroll_axis :: proc(layout: ^Layout, clip: u32, position: [2]f32, axis: int, delta: f32) {
	clips := layout.completed.clips[:]
	current := clip
	remaining := delta
	for current != 0 && u64(current) < u64(len(clips)) {
		entry := clips[current]
		axis_enabled := axis == 0 ? entry.axes.horizontal : entry.axes.vertical
		if axis_enabled && scroll_viewport_contains(clips, current, position) {
			element := completed_element(layout, entry.element_id)
			offset, limit := scroll_geometry(element)
			if offset != nil && limit[axis] > 0 {
				requested := offset[axis] - remaining
				next := clamp(requested, 0, limit[axis])
				offset[axis] = next
				if next == requested || !element.scroll_handoff {return}
				remaining = next - requested
			}
		}
		if entry.parent_index >= current {return}
		current = entry.parent_index
	}
}

previous_bounds :: proc(id: ID = {}, ctx: ^Context = nil) -> (Bounds, bool) {
	state := get_context_state(ctx)
	if state == nil {return {}, false}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	if data == nil {return {}, false}
	return frame_element_bounds(data), true
}

get_scroll_info :: proc(id: ID = {}, ctx: ^Context = nil) -> Scroll_Info {
	state := get_context_state(ctx)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	return data != nil ? data.scroll : {}
}

set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot set scroll position", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, id)
	if math.is_nan(offset.x) || math.is_nan(offset.y) || math.is_inf(offset.x) || math.is_inf(offset.y) {return}
	position, limit := scroll_geometry(completed_element(&state.layout, element.id))
	if position == nil {return}
	next := scroll_clamp(offset, limit)
	if position^ == next {return}
	position^ = next
	if state.is_frame_open {
		if building_index := state.layout.building.indices[element.id]; building_index != 0 {
			state.layout.building.elements[building_index].rules.child_offset = {.X = -next.x, .Y = -next.y}
		}
	}
	request_frame(ctx)
}

@(private)
scroll_clamp :: proc(offset, limit: [2]f32) -> [2]f32 {
	return {clamp(offset.x, 0, max(limit.x, 0)), clamp(offset.y, 0, max(limit.y, 0))}
}

get_viewport_size :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	return state != nil ? state.layout.viewport : {}
}

get_pixel_density :: proc(ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	return state != nil && state.layout.pixel_density > 0 ? state.layout.pixel_density : 1
}

@(private)
hit_test_window_region :: proc(state: ^State, position: [2]f32) -> Window_Hit_Region {
	if state == nil || state.layout.geometry_stale || !state.layout.completed.has_window_hit_regions {
		return .Normal
	}
	hits := pointer_hits(&state.layout, position)
	for element := next_pointer_hit(&hits); element != nil; element = next_pointer_hit(&hits) {
		if element.target_index != 0 {return .Normal}
		if element.window_hit_region != .Normal {return element.window_hit_region}
	}
	return .Normal
}

get_window_hit_region :: proc(position: [2]f32, ctx: ^Context = nil) -> Window_Hit_Region {
	return hit_test_window_region(get_context_state(ctx), position)
}

@(private)
focus_bounds_reveal :: proc(layout: ^Layout, target: Element_ID, clip_index: u32, keyboard_inset: f32 = 0) {
	data := completed_element(layout, target.id)
	if data == nil {return}
	bounds := frame_element_bounds(data)
	clip := clip_index
	for clip != 0 {
		entry := layout.completed.clips[clip]
		position, limit := scroll_geometry(completed_element(layout, entry.element_id))
		parent := entry.bounds
		if keyboard_inset > 0 && entry.axes.vertical {
			visible_bottom := layout.viewport.y - keyboard_inset - 8.0
			if visible_bottom < parent.y + parent.height {
				parent.height = max(visible_bottom - parent.y, 0)
			}
		}
		if position != nil {
			move: [2]f32
			if entry.axes.horizontal {
				if bounds.x < parent.x {move.x = parent.x - bounds.x}
				if bounds.x + bounds.width > parent.x + parent.width {
					move.x = parent.x + parent.width - bounds.x - bounds.width
				}
			}
			if entry.axes.vertical {
				if bounds.y < parent.y {move.y = parent.y - bounds.y}
				if bounds.y + bounds.height > parent.y + parent.height {
					move.y = parent.y + parent.height - bounds.y - bounds.height
				}
			}
			before := position^
			position^ = scroll_clamp(before - move, limit)
			bounds.x += before.x - position.x
			bounds.y += before.y - position.y
		}
		clip = entry.parent_index
	}
}
