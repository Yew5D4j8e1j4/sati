package sati

import L "layout"
import "core:math"

Padding :: struct {left, right, top, bottom: u16}
Corner_Radius :: struct {topLeft, topRight, bottomLeft, bottomRight: f32}
Layout_Direction :: enum {LeftToRight, TopToBottom}
Align_X :: enum {Left, Right, Center}
Align_Y :: enum {Top, Bottom, Center}
Aspect_Ratio :: struct {aspectRatio: f32}
Clip_Config :: struct {horizontal, vertical: bool, childOffset: [2]f32}

Attach_Point :: enum {
	LeftTop, LeftCenter, LeftBottom,
	CenterTop, CenterCenter, CenterBottom,
	RightTop, RightCenter, RightBottom,
}
Attach_To :: enum {None, Parent, ElementWithId, Root}
Floating_Clip :: enum {None, AttachedParent}
Pointer_Capture :: enum {Capture, Passthrough}
Floating_Config :: struct {
	offset: [2]f32,
	expand: struct {width, height: f32},
	parentId: u32,
	zIndex: i16,
	attachment: struct {element, parent: Attach_Point},
	pointerCaptureMode: Pointer_Capture,
	clipTo: Floating_Clip,
	attachTo: Attach_To,
}

Edge_Value :: union($T: typeid) {T, int, f32}

@(private)
resolve_edges :: proc(edges: Edge_Value($T)) -> T {
	value: f32
	switch scalar in edges {
	case T: return scalar
	case int: value = f32(scalar)
	case f32: value = f32(scalar)
	}
	when T == Padding {
		if !(0 <= value && value <= 65535) || value != value {return {}}
		width := u16(value)
		return {width, width, width, width}
	} else when T == Corner_Radius {
		return {value, value, value, value}
	} else {
		width := f32(value)
		return Border_Width{left = width, top = width, right = width, bottom = width}
	}
}

Sizing_Axis :: union {L.Sizing, int, f32}
Sizing :: struct {
	width, height: Sizing_Axis,
}

Child_Alignment :: struct {
	x: Align_X,
	y: Align_Y,
}

@(private)
sizing_axis_valid :: proc(axis: Sizing_Axis) -> bool {
	switch value in axis {
	case f32: return !math.is_nan(value) && !math.is_inf(value)
	case L.Sizing:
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
padding_valid :: proc(edges: Edge_Value(Padding)) -> bool {
	value: f32
	switch padding in edges {
	case Padding: return true
	case int: value = f32(padding)
	case f32: value = f32(padding)
	}
	return value >= 0 && value <= 65535 && value == value
}

@(private)
resolve_sizing_axis :: proc(axis: Sizing_Axis) -> L.Sizing {
	switch value in axis {
	case L.Sizing:
		return value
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
	return L.Sizing{mode = .Fit, min = min, max = max}
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return L.Sizing{mode = .Grow, min = min, max = max}
}

fixed :: proc(size: f32) -> Sizing_Axis {
	return L.Sizing{mode = .Fixed, value = size}
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	return L.Sizing{mode = .Percent, value = fraction}
}

Bounds :: L.Bounds

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

Clip_Geometry :: struct {
	bounds: Bounds,
	radii: [4]f32,
	parent_index: u32,
	axes: Clip_Axes,
	element_id: u32,
	scrollable: bool,
}

corner_radii :: proc(radius: Corner_Radius) -> [4]f32 {
	return {radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft}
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
	radius := bottom ? clip.radii[3] : clip.radii[0]
	if right { radius = bottom ? clip.radii[2] : clip.radii[1] }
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
	nodes: [dynamic]L.Node,
	elements: [dynamic]Frame_Element,
	geometry: [dynamic]L.Geometry,
	indices: map[u32]int,
	published: map[u32]Published_Element,
	roots: [dynamic]Frame_Root,
	order: [dynamic]int,
	open: int,
	clips: [dynamic]Clip_Geometry,
}

ui_clip_index :: proc(layout: ^Layout, id: u32) -> u32 {
	return layout.published[id].clip
}

publish_hit_geometry :: proc(layout: ^Layout, interaction: ^Interaction) -> bool {
	write := 0
	for target, index in interaction.targets {
		if target.id.id not_in layout.published {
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
		interaction.targets[write].clip_index = ui_clip_index(layout, target.id.id)
		write += 1
	}
	resize(&interaction.targets, write)
	return true
}

@(private)
scroll_geometry :: proc(layout: ^Layout, id: u32) -> (position: ^[2]f32, limit: [2]f32) {
	data := &layout.published[id]
	if data == nil || !data.scroll.found {return}
	position = &data.scroll.offset
	axes := layout.clips[data.clip].axes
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

get_bounds :: proc(id: ID = {}, ui: ^Context = nil) -> (Bounds, bool) {
	state := get_context_state(ui)
	if state == nil || state.layout.geometry_stale || state.layout.layout_failed {return {}, false}
	element := resolve_element_id(state, id)
	data, found := state.layout.published[element.id]
	return data.bounds, found
}

child_id :: proc(parent: ID, name: string, index: u32 = 0, ui: ^Context = nil) -> Element_ID {
	state := get_context_state(ui)
	if state == nil {return {}}
	element := resolve_element_id(state, parent)
	if element.id == 0 {
		if state.in_frame && !state.layout.layout_failed {layout_submit_failed(state, "child ID has no parent")}
		return {}
	}
	return id(name, element.id ~ (index * 0x9e37_79b9))
}

Scroll_Info :: struct {
	offset:   [2]f32,
	viewport: [2]f32,
	content:  [2]f32,
	found:    bool,
}

get_scroll_info :: proc(id: ID = {}, ui: ^Context = nil) -> Scroll_Info {
	state := get_context_state(ui)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	return state.layout.published[element.id].scroll
}

set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ui: ^Context = nil) {
	state := get_context_state(ui)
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
	request_frame(ui)
}

@(private)
scroll_clamp :: proc(offset, limit: [2]f32) -> [2]f32 {
	return {clamp(offset.x, 0, max(limit.x, 0)), clamp(offset.y, 0, max(limit.y, 0))}
}

get_viewport_size :: proc(ui: ^Context = nil) -> [2]f32 {
	state := get_context_state(ui)
	return state != nil ? state.layout.viewport : {}
}

@(private)
focus_bounds_reveal :: proc(layout: ^Layout, target: Element_ID, clip_index: u32) {
	data, found := layout.published[target.id]
	if !found {return}
	bounds := data.bounds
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
	data, found := layout.published[element.id]
	if !found {return {}, {}, false}
	box := data.bounds
	left, top := max(0, box.x), max(0, box.y)
	right, bottom := min(layout.viewport.x, box.x + box.width), min(layout.viewport.y, box.y + box.height)
	index := data.clip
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
