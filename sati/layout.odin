package sati

import "core:math"

Insets :: struct {left, top, right, bottom: f32}
Corner_Radius :: struct {top_left, top_right, bottom_right, bottom_left: f32}

insets :: proc(value: f32) -> Insets {
	return {value, value, value, value}
}

corners :: proc(value: f32) -> Corner_Radius {
	return {value, value, value, value}
}
Layout_Direction :: enum {LeftToRight, TopToBottom}
Align_X :: enum {Left, Right, Center}
Align_Y :: enum {Top, Bottom, Center}
Clip_Config :: struct {horizontal, vertical: bool, child_offset: [2]f32}

Floating_Anchor :: enum {Parent, Viewport, Element}
Floating_Config :: struct {
	anchor: Floating_Anchor,
	target: ID,
	target_alignment, self_alignment: Alignment,
	offset, expand: [2]f32,
	z_index: i16,
	passthrough, inherit_clip: bool,
}

Sizing_Axis :: union {Axis_Sizing, int, f32}

Sizing :: struct {
	width, height: Sizing_Axis,
}

Alignment :: struct {
	x: Align_X,
	y: Align_Y,
}

@(private)
layout_alignment :: proc(alignment: Alignment) -> [Axis]Axis_Alignment {
	horizontal := [Align_X]Axis_Alignment{.Left = .Start, .Center = .Center, .Right = .End}
	vertical := [Align_Y]Axis_Alignment{.Top = .Start, .Center = .Center, .Bottom = .End}
	return {.X = horizontal[alignment.x], .Y = vertical[alignment.y]}
}

@(private)
sizing_axis_valid :: proc(axis: Sizing_Axis) -> bool {
	switch value in axis {
	case f32: return !math.is_nan(value) && !math.is_inf(value)
	case Axis_Sizing:
		switch value.mode {
		case .Percent:
			return value.value >= 0 && value.value <= 1
		case .Fixed:
			return value.value >= 0 && !math.is_inf(value.value)
		case .Fit, .Grow:
			return value.min >= 0 && !math.is_inf(value.min) &&
				(value.max == 0 || value.max >= value.min)
		}
	case int: return true
	}
	return true
}

@(private)
padding_valid :: proc(edges: Insets) -> bool {
	for value in ([4]f32{edges.left, edges.top, edges.right, edges.bottom}) {
		if !(value >= 0) || math.is_inf(value) {return false}
	}
	return true
}

@(private)
resolve_sizing_axis :: proc(axis: Sizing_Axis) -> Axis_Sizing {
	switch value in axis {
	case Axis_Sizing:
		return {mode = value.mode, min = value.min, max = value.max, value = value.value}
	case int:
		if value < 0 {return {mode = .Grow}}
		return {mode = .Fixed, value = f32(value)}
	case f32:
		if value < 0 {return {mode = .Grow}}
		return {mode = .Fixed, value = value}
	}
	return {}
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return Axis_Sizing{mode = .Fit, min = min, max = max}
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return Axis_Sizing{mode = .Grow, min = min, max = max}
}

fixed :: proc(size: f32) -> Sizing_Axis {
	return Axis_Sizing{mode = .Fixed, value = size}
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	return Axis_Sizing{mode = .Percent, value = fraction}
}

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

Clip_Geometry :: struct {
	bounds: Bounds,
	radii: Corner_Radius,
	parent_index: u32,
	axes: Clip_Axes,
	element_id: u64,
	scrollable: bool,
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
	if clip.axes.horizontal && (x < 0 || x >= box.width) { return false }
	if clip.axes.vertical && (y < 0 || y >= box.height) { return false }
	if !clip.axes.horizontal || !clip.axes.vertical { return true }
	right, bottom := x >= box.width / 2, y >= box.height / 2
	radius := bottom ? clip.radii.bottom_left : clip.radii.top_left
	if right { radius = bottom ? clip.radii.bottom_right : clip.radii.top_right }
	radius = clamp(radius, 0, min(box.width, box.height) / 2)
	distance_x := max(radius - (right ? box.width - x : x), 0)
	distance_y := max(radius - (bottom ? box.height - y : y), 0)
	return distance_x * distance_x + distance_y * distance_y <= radius * radius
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
scroll_geometry :: proc(layout: ^Layout, id: u64) -> (position: ^[2]f32, limit: [2]f32) {
	data := completed_element(layout, id)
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
	for current != 0 && u64(current) < u64(len(clips)) {
		entry := clips[current]
		if entry.scrollable && (captured || scroll_viewport_contains(clips, current, position)) {
			offset, limit := scroll_geometry(layout, entry.element_id)
			if offset != nil && limit[axis] > 0 {
				next := clamp(offset[axis] - delta, 0, limit[axis])
				if next != offset[axis] {
					offset[axis] = next
					return
				}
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
	position, limit := scroll_geometry(&state.layout, element.id)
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
		position, limit := scroll_geometry(layout, entry.element_id)
		parent := entry.bounds
		if entry.scrollable && position != nil {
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
