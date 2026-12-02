package sati

import CLAY "../clay"
import "base:intrinsics"
import "core:math"

Padding :: CLAY.Padding
Corner_Radius :: CLAY.CornerRadius
Clay_Border_Width :: CLAY.BorderWidth

padding_all :: CLAY.PaddingAll
corner_radius_all :: CLAY.CornerRadiusAll
clay_border_width_all :: CLAY.BorderAll

Uniform_Value :: distinct f64
Edge_Value :: union($T: typeid) {T, int, f32, Uniform_Value}

// Scalars in edge fields apply to every side. all() also remains available.
all :: proc{all_uniform, all_u16, all_f32}

@(private)
all_uniform :: proc "contextless" (value: $N) -> Uniform_Value
	where intrinsics.type_is_integer(N) || intrinsics.type_is_float(N) {
	return Uniform_Value(value)
}

@(private)
all_u16 :: proc($T: typeid, value: u16) -> T where T == Padding || T == Clay_Border_Width {
	when T == Padding {
		return padding_all(value)
	} else {
		return clay_border_width_all(value)
	}
}

@(private)
all_f32 :: proc($T: typeid, value: f32) -> T where T == Corner_Radius || T == Border_Width {
	when T == Corner_Radius {
		return corner_radius_all(value)
	} else {
		return border_width_all(value)
	}
}

@(private)
resolve_edges :: proc(edges: Edge_Value($T)) -> T {
	value: Uniform_Value
	switch scalar in edges {
	case T: return scalar
	case int: value = Uniform_Value(scalar)
	case f32: value = Uniform_Value(scalar)
	case Uniform_Value: value = scalar
	}
	when T == Padding || T == Clay_Border_Width {
		if !(0 <= value && value <= 65535) || Uniform_Value(u16(value)) != value {return {}}
		return all(T, u16(value))
	} else {
		return all(T, f32(value))
	}
}

// Omitted = fit, negative numbers = grow, nonnegative numbers = fixed layout units.
Sizing_Axis :: union {CLAY.SizingAxis, int, f32}
Sizing :: struct {
	width, height: Sizing_Axis,
}

// Nil axes use the widget's alignment defaults.
Child_Alignment :: struct {
	x: Maybe(CLAY.LayoutAlignmentX),
	y: Maybe(CLAY.LayoutAlignmentY),
}

@(private)
sizing_axis_valid :: proc(axis: Sizing_Axis) -> bool {
	switch value in axis {
	case f32: return !math.is_nan(value) && !math.is_inf(value)
	case CLAY.SizingAxis:
		switch value.type {
		case .Percent:
			fraction := value.constraints.sizePercent
			return fraction >= 0 && fraction <= 1
		case .Fit, .Grow, .Fixed:
			limits := value.constraints.sizeMinMax
			return limits.min >= 0 && !math.is_inf(limits.min) &&
				(limits.max == 0 || limits.max >= limits.min)
		}
	case int: return true
	}
	return true
}

@(private)
padding_valid :: proc(edges: Edge_Value(Padding)) -> bool {
	value: Uniform_Value
	switch padding in edges {
	case Padding: return true
	case int: value = Uniform_Value(padding)
	case f32: value = Uniform_Value(padding)
	case Uniform_Value: value = padding
	}
	return value >= 0 && value <= 65535 && value == Uniform_Value(u16(value))
}

@(private)
clay_sizing_axis :: proc(axis: Sizing_Axis) -> CLAY.SizingAxis {
	switch value in axis {
	case CLAY.SizingAxis:
		return value
	case int:
		if value < 0 {return CLAY.SizingGrow()}
		return CLAY.SizingFixed(f32(value))
	case f32:
		if value < 0 {return CLAY.SizingGrow()}
		return CLAY.SizingFixed(value)
	}
	return CLAY.SizingFit()
}

@(private)
clay_sizing :: proc(sizing: Sizing) -> CLAY.Sizing {
	return {width = clay_sizing_axis(sizing.width), height = clay_sizing_axis(sizing.height)}
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return CLAY.SizingFit({min, max})
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return CLAY.SizingGrow({min, max})
}

fixed :: proc(size: f32) -> Sizing_Axis {
	return CLAY.SizingFixed(size)
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	return CLAY.SizingPercent(fraction)
}

Bounds :: CLAY.BoundingBox

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

// Painting and hit testing share resolved clip geometry so
// visually clipped descendants cannot receive pointer input.
Clip_Geometry :: struct {
	bounds: Bounds,
	radii: [4]f32,
	parent_index: u32,
	axes: Clip_Axes,
}

corner_radii :: proc(radius: CLAY.CornerRadius) -> [4]f32 {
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
	// A scroller occupies a rectangle even if its clip only constrains one axis.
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

UI_Clip :: struct {
	id:           u32,
	parent_index: u32,
	axes:         Clip_Axes,
	radius:       CLAY.CornerRadius,
	scrollable:   bool,
}

@(private)
Box_Scope :: struct {
	clip_index: u32,
	accessibility_parent: u32,
	z_index: i16,
}

Layout :: struct {
	viewport: [2]f32,
	clay: ^CLAY.Context,
	clay_memory: []u8,
	grow_elements, grow_words: bool,
	restore_scroll: bool,
	scroll_snapshot: [dynamic]Scroll_Snapshot,
	layout_failed: bool,
	pixel_density: f32,
	ui_clips: [dynamic]UI_Clip,
	ui_clip_indices: map[u32]u32,
	ui_clip_current_index: u32,
	ui_boxes: [dynamic]Box_Scope,
	ui_skipped_boxes: int,
	ui_element_count, ui_element_limit: i32,
	hit_clips: [dynamic]Clip_Geometry,
}

@(private)
layout_box_depth :: proc(layout: ^Layout) -> int {
	return len(layout.ui_boxes) + layout.ui_skipped_boxes
}

ui_clip_index :: proc(layout: ^Layout, id: u32) -> u32 {
	return layout.ui_clip_indices[id]
}

ui_clips_resolve :: proc(layout: ^Layout, clips: []Clip_Geometry) -> bool {
	for clip_index in 1 ..< len(layout.ui_clips) {
		clip := &layout.ui_clips[clip_index]
		data := CLAY.GetElementData({id = clip.id})
		if !data.found {
			log_error("Sati: could not resolve clip geometry", "Clay did not return the clip element", "frame rejected")
			return false
		}
		clips[clip_index] = {
			bounds = data.boundingBox,
			radii = corner_radii(clip.radius), parent_index = clip.parent_index,
			axes = clip.axes,
		}
	}
	return true
}

// This is the only stage that translates Clay IDs and geometry into hit-test data.
ui_hits_resolve :: proc(layout: ^Layout, interaction: ^Interaction) -> bool {
	if resize(&layout.hit_clips, len(layout.ui_clips)) != nil {
		log_error("Sati: cannot publish clip geometry", "allocation failed", "frame rejected")
		return false
	}
	layout.hit_clips[0] = {}
	if !ui_clips_resolve(layout, layout.hit_clips[:]) {return false}
	write := 0
	for target, index in interaction.targets {
		if !CLAY.GetElementData({id = target.id.id}).found {
			delete_key(&interaction.target_indices, target.id)
			continue
		}
		if write != index {
			slot := &interaction.target_indices[target.id]
			if slot == nil {
				log_error("Sati: cannot publish input targets", "index missing", "frame rejected")
				return false
			}
			slot^ = write
		}
		interaction.targets[write] = target
		interaction.targets[write].clip_index = element_clip_index(layout, target.id.id)
		write += 1
	}
	resize(&interaction.targets, write)
	return true
}

@(private)
element_clip_index :: proc(layout: ^Layout, id: u32) -> u32 {
	index := ui_clip_index(layout, id)
	if index != 0 {return index}
	return ui_clip_index(layout, CLAY.GetElementClipId(id))
}

@(private)
scroll_geometry :: proc(element: CLAY.ElementId) -> (position: ^CLAY.Vector2, limit: [2]f32) {
	data := CLAY.GetScrollContainerData(element)
	if !data.found || data.scrollPosition == nil {return}
	position = data.scrollPosition
	if data.config.horizontal {limit.x = max(data.contentDimensions.width - data.scrollContainerDimensions.width, 0)}
	if data.config.vertical {limit.y = max(data.contentDimensions.height - data.scrollContainerDimensions.height, 0)}
	return
}

@(private)
scroll_axis :: proc(layout: ^Layout, clip: u32, position: [2]f32, axis: int, delta: f32, captured := false) {
	clips := layout.hit_clips[:]
	current := clip
	for current != 0 && u64(current) < u64(len(clips)) && u64(current) < u64(len(layout.ui_clips)) {
		entry := layout.ui_clips[current]
		if entry.scrollable && (captured || scroll_viewport_contains(clips, current, position)) {
			offset, limit := scroll_geometry({id = entry.id})
			if offset != nil && limit[axis] > 0 {
				next := -clamp(-offset[axis] - delta, 0, limit[axis])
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

@(private)
Scroll_Snapshot :: struct {
	id: u32,
	info: Scroll_Info,
}

@(private)
scroll_info_read :: proc(element: CLAY.ElementId) -> Scroll_Info {
	data := CLAY.GetScrollContainerData(element)
	if !data.found || data.scrollPosition == nil {return {}}
	return {
		offset = -data.scrollPosition^,
		viewport = {data.scrollContainerDimensions.width, data.scrollContainerDimensions.height},
		content = {data.contentDimensions.width, data.contentDimensions.height},
		found = true,
	}
}

@(private)
scroll_snapshot_save :: proc(layout: ^Layout) -> bool {
	if layout.restore_scroll || layout.layout_failed {return true}
	if reserve(&layout.scroll_snapshot, max(len(layout.ui_clips) - 1, 0)) != nil {
		log_error("Sati: failed to save scroll positions", "allocation failed", "the frame was not started")
		return false
	}
	clear(&layout.scroll_snapshot)
	if len(layout.ui_clips) <= 1 {return true}
	for clip_index in 1 ..< len(layout.ui_clips) {
		entry := layout.ui_clips[clip_index]
		if !entry.scrollable {continue}
		id := entry.id
		info := scroll_info_read({id = id})
		if !info.found {continue}
		append(&layout.scroll_snapshot, Scroll_Snapshot{id = id, info = info})
	}
	return true
}

@(private)
scroll_snapshot_find :: proc(layout: ^Layout, id: u32) -> ^Scroll_Info {
	if !layout.restore_scroll {return nil}
	for &entry in layout.scroll_snapshot {
		if entry.id == id {return &entry.info}
	}
	return nil
}

// Bounds from the last completed layout, in logical window coordinates.
bounds_get :: proc(id: ID = {}, ui: ^Context = nil) -> (Bounds, bool) {
	state := state_find(ui)
	if state == nil || state.layout.restore_scroll || state.layout.layout_failed {return {}, false}
	element := resolve_element_id(state, id)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetElementData(element)
	return data.boundingBox, data.found
}

// Stable child IDs scoped to an element, independent of visible row order.
id_child :: proc(parent: ID, name: string, index: u32 = 0, ui: ^Context = nil) -> CLAY.ElementId {
	state := state_find(ui)
	if state == nil {return {}}
	element := resolve_element_id(state, parent)
	if element.id == 0 {
		if state.in_frame && !state.layout.layout_failed {layout_submit_failed(state, "child ID has no parent")}
		return {}
	}
	return CLAY.ID(name, element.id ~ (index * 0x9e37_79b9))
}

Scroll_Info :: struct {
	offset:   [2]f32, // Positive distance from the top-left.
	viewport: [2]f32,
	content:  [2]f32,
	found:    bool,
}

scroll_get :: proc(id: ID = {}, ui: ^Context = nil) -> Scroll_Info {
	state := state_find(ui)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if saved := scroll_snapshot_find(&state.layout, element.id); saved != nil {return saved^}
	if state.layout.restore_scroll || !CLAY.GetElementData(element).found {return {}}
	return scroll_info_read(element)
}

scroll_set :: proc(offset: [2]f32, id: ID = {}, ui: ^Context = nil) {
	state := state_find(ui)
	if state == nil {
		log_error("Sati: cannot set scroll position", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, id)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if math.is_nan(offset.x) || math.is_nan(offset.y) || math.is_inf(offset.x) || math.is_inf(offset.y) {return}
	if saved := scroll_snapshot_find(&state.layout, element.id); saved != nil {
		next := scroll_clamp(offset, saved.content - saved.viewport)
		if saved.offset == next {return}
		saved.offset = next
	} else {
		if state.layout.restore_scroll || !CLAY.GetElementData(element).found {return}
		position, limit := scroll_geometry(element)
		if position == nil {return}
		next := -scroll_clamp(offset, limit)
		if position^ == next {return}
		position^ = next
	}
	frame_request(ui)
}

@(private)
scroll_clamp :: proc(offset, limit: [2]f32) -> [2]f32 {
	return {clamp(offset.x, 0, max(limit.x, 0)), clamp(offset.y, 0, max(limit.y, 0))}
}

@(private)
scroll_position_write :: proc(layout: ^Layout, element: CLAY.ElementId, offset: [2]f32) {
	if !(offset.x >= 0 && offset.y >= 0) || math.is_inf(offset.x) || math.is_inf(offset.y) {return}
	if layout.restore_scroll {
		if saved := scroll_snapshot_find(layout, element.id); saved != nil {saved.offset = offset}
		return
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(element)
	if data.found && data.scrollPosition != nil {data.scrollPosition^ = -offset}
}

viewport_get :: proc(ui: ^Context = nil) -> [2]f32 {
	state := state_find(ui)
	return state != nil ? state.layout.viewport : {}
}

@(private)
focus_bounds_reveal :: proc(layout: ^Layout, target: Element_ID, clip_index: u32) {
	data := CLAY.GetElementData({id = target.id})
	if !data.found {return}
	bounds := data.boundingBox
	clip := clip_index
	for clip != 0 {
		entry := layout.ui_clips[clip]
		scroll := CLAY.GetScrollContainerData({id = entry.id})
		parent := CLAY.GetElementData({id = entry.id})
		if entry.scrollable && scroll.found && scroll.scrollPosition != nil && parent.found {
			move: [2]f32
			if entry.axes.horizontal {
				if bounds.x < parent.boundingBox.x {move.x = parent.boundingBox.x - bounds.x}
				if bounds.x + bounds.width > parent.boundingBox.x + parent.boundingBox.width {
					move.x = parent.boundingBox.x + parent.boundingBox.width - bounds.x - bounds.width
				}
			}
			if entry.axes.vertical {
				if bounds.y < parent.boundingBox.y {move.y = parent.boundingBox.y - bounds.y}
				if bounds.y + bounds.height > parent.boundingBox.y + parent.boundingBox.height {
					move.y = parent.boundingBox.y + parent.boundingBox.height - bounds.y - bounds.height
				}
			}
			before := scroll.scrollPosition^
			limit := [2]f32{scroll.contentDimensions.width - scroll.scrollContainerDimensions.width,
				scroll.contentDimensions.height - scroll.scrollContainerDimensions.height}
			scroll.scrollPosition^ = -scroll_clamp(-before - move, limit)
			bounds.x += scroll.scrollPosition.x - before.x
			bounds.y += scroll.scrollPosition.y - before.y
		}
		clip = entry.parent_index
	}
}


@(private)
layout_clipped_bounds :: proc(layout: ^Layout, element: CLAY.ElementId) -> (Bounds, Bounds, bool) {
	data := CLAY.GetElementData(element)
	if !data.found {return {}, {}, false}
	box := data.boundingBox
	left, top := max(0, box.x), max(0, box.y)
	right, bottom := min(layout.viewport.x, box.x + box.width), min(layout.viewport.y, box.y + box.height)
	index := element_clip_index(layout, element.id)
	for index != 0 {
		if u64(index) >= u64(len(layout.hit_clips)) {return box, {}, false}
		clip := layout.hit_clips[index]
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
