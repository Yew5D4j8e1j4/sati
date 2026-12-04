package sati

import "core:math"
import layout_engine "layout"

Bounds :: layout_engine.Bounds
Axis_Sizing :: layout_engine.Axis_Sizing
Axis_Alignment :: layout_engine.Axis_Alignment
Alignment :: layout_engine.Alignment

Insets :: struct {left, top, right, bottom: f32}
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
	child_offset: [2]f32,
	pass_scroll_to_parent: bool,
}

Floating_Anchor :: enum {None, Parent, Viewport, Element}
Floating_Config :: struct {
	anchor: Floating_Anchor,
	target: ID,
	target_alignment, self_alignment: Alignment,
	offset, expand: [2]f32,
	z_index: i16,
	passthrough, inherit_clip: bool,
}

Sizing :: struct {
	width, height: Axis_Sizing,
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fit, min = min, max = max}
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Grow, min = min, max = max}
}

fixed :: proc(size: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fixed, value = size}
}

percent :: proc(fraction: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Percent, value = fraction}
}

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

Clip_Geometry :: struct {
	bounds: Bounds,
	parent_index: u32,
	axes: Clip_Axes,
	element_id: u64,
}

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

clip_contains_point :: proc(clip: Clip_Geometry, position: [2]f32) -> bool {
	box := clip.bounds
	x, y := position.x - box.x, position.y - box.y
	return (!clip.axes.horizontal || (0 <= x && x < box.width)) &&
		(!clip.axes.vertical || (0 <= y && y < box.height))
}

Layout :: struct {
	viewport: [2]f32,
	geometry_stale: bool,
	layout_failed: bool,
	pixel_density: f32,
	completed, building: Element_Frame,
	roots: [dynamic]Frame_Root,
	order: [dynamic]int,
	open: int,
	clips: [dynamic]Clip_Geometry,
}

completed_element :: proc(layout: ^Layout, id: u64) -> ^Frame_Element {
	index := layout.completed.indices[id]
	return index != 0 ? &layout.completed.elements[index] : nil
}

ui_clip_index :: proc(layout: ^Layout, id: u64) -> u32 {
	element := completed_element(layout, id)
	return element != nil ? element.clip_index : 0
}

publish_hit_geometry :: proc(layout: ^Layout, interaction: ^Interaction) -> bool {
	write := 0
	for target, index in interaction.targets {
		element := completed_element(layout, target.id.id)
		if element == nil {
			delete_key(&interaction.target_index_by_id, target.id)
			continue
		}
		if write != index {
			slot := &interaction.target_index_by_id[target.id]
			if slot == nil {
				log_error("Sati: cannot publish input targets", "index missing", "frame rejected")
				return false
			}
			slot^ = write
		}
		interaction.targets[write] = target
		interaction.targets[write].clip_index = element.clip_index
		element.target_index = write + 1
		write += 1
	}
	resize(&interaction.targets, write)
	return true
}

@(private)
scroll_geometry :: proc(data: ^Frame_Element) -> (position: ^[2]f32, limit: [2]f32) {
	if data == nil || !data.scroll.found {return}
	position = &data.scroll.offset
	axes := data.clip_axes
	if axes.horizontal {limit.x = max(data.scroll.content.x - data.scroll.viewport.x, 0)}
	if axes.vertical {limit.y = max(data.scroll.content.y - data.scroll.viewport.y, 0)}
	return
}

@(private)
scroll_axis :: proc(layout: ^Layout, clip: u32, position: [2]f32, axis: int, delta: f32, captured := false) {
	clips := layout.clips[:]
	current := clip
	remaining := delta
	for current != 0 && u64(current) < u64(len(clips)) {
		entry := clips[current]
		axis_enabled := axis == 0 ? entry.axes.horizontal : entry.axes.vertical
		if axis_enabled && (captured || scroll_viewport_contains(clips, current, position)) {
			element := completed_element(layout, entry.element_id)
			offset, limit := scroll_geometry(element)
			if offset != nil && limit[axis] > 0 {
				requested := offset[axis] - remaining
				next := clamp(requested, 0, limit[axis])
				offset[axis] = next
				if next == requested || !element.pass_scroll_to_parent {return}
				remaining = next - requested
			}
		}
		if entry.parent_index >= current {return}
		current = entry.parent_index
	}
}

get_bounds :: proc(id: ID = {}, ui_context: ^Context = nil) -> (Bounds, bool) {
	state := get_context_state(ui_context)
	if state == nil || state.layout.geometry_stale || state.layout.layout_failed {return {}, false}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	if data == nil {return {}, false}
	return frame_element_bounds(data), true
}

child_id :: proc(parent: ID, name: string, index: u64 = 0, ui_context: ^Context = nil) -> ID {
	state := get_context_state(ui_context)
	if state == nil {return nil}
	element := resolve_element_id(state, parent)
	if element.id == 0 {
		if state.in_frame && !state.layout.layout_failed {layout_submit_failed(state, "child ID has no parent")}
		return nil
	}
	return Scoped_Element_Key{parent = element, key = id(name, index)}
}

Scroll_Info :: struct {
	offset:   [2]f32,
	viewport: [2]f32,
	content:  [2]f32,
	found:    bool,
}

get_scroll_info :: proc(id: ID = {}, ui_context: ^Context = nil) -> Scroll_Info {
	state := get_context_state(ui_context)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	return data != nil ? data.scroll : {}
}

set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ui_context: ^Context = nil) {
	state := get_context_state(ui_context)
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
	request_frame(ui_context)
}

@(private)
scroll_clamp :: proc(offset, limit: [2]f32) -> [2]f32 {
	return {clamp(offset.x, 0, max(limit.x, 0)), clamp(offset.y, 0, max(limit.y, 0))}
}

get_viewport_size :: proc(ui_context: ^Context = nil) -> [2]f32 {
	state := get_context_state(ui_context)
	return state != nil ? state.layout.viewport : {}
}

@(private)
focus_bounds_reveal :: proc(layout: ^Layout, target: Element_ID, clip_index: u32) {
	data := completed_element(layout, target.id)
	if data == nil {return}
	bounds := frame_element_bounds(data)
	clip := clip_index
	for clip != 0 {
		entry := layout.clips[clip]
		position, limit := scroll_geometry(completed_element(layout, entry.element_id))
		parent := entry.bounds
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


@(private)
layout_clipped_bounds :: proc(layout: ^Layout, element: Element_ID) -> (Bounds, Bounds, bool) {
	data := completed_element(layout, element.id)
	if data == nil {return {}, {}, false}
	box := frame_element_bounds(data)
	left, top := max(0, box.x), max(0, box.y)
	right, bottom := min(layout.viewport.x, box.x + box.width), min(layout.viewport.y, box.y + box.height)
	index := data.clip_index
	for index != 0 {
		if u64(index) >= u64(len(layout.clips)) {return box, {}, false}
		clip := layout.clips[index]
		if clip.parent_index >= index {return box, {}, false}
		if clip.axes.horizontal {
			left = max(left, clip.bounds.x)
			right = min(right, clip.bounds.x + clip.bounds.width)
		}
		if clip.axes.vertical {
			top = max(top, clip.bounds.y)
			bottom = min(bottom, clip.bounds.y + clip.bounds.height)
		}
		index = clip.parent_index
	}
	if right <= left || bottom <= top {return box, {}, false}
	return box, {left, top, right - left, bottom - top}, true
}
