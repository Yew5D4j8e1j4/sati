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
	switch value in edges {
	case T:
		return value
	case int:
		return resolve_edges(Edge_Value(T)(Uniform_Value(value)))
	case f32:
		return resolve_edges(Edge_Value(T)(Uniform_Value(value)))
	case Uniform_Value:
		when T == Padding || T == Clay_Border_Width {
			if !(0 <= value && value <= 65535) || Uniform_Value(u16(value)) != value {
				panic("Sati: uniform padding and Clay border widths must be whole numbers in 0..65535")
			}
			return all(T, u16(value))
		} else {
			return all(T, f32(value))
		}
	}
	return {}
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

// Final, logical-coordinate geometry shared by painting and hit testing.
CLIP_CAPACITY :: 128
CLIP_DEPTH_MAX :: 16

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
	for _ in 0 ..< CLIP_DEPTH_MAX {
		if current == 0 {return true}
		if current >= u32(len(clips)) || !clip_contains_point(clips[current], position) {return false}
		current = clips[current].parent_index
	}
	return current == 0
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

UI_BOX_DEPTH_MAX :: 256

UI_Clip :: struct {
	id:           u32,
	parent_index: u32,
	depth:        u32,
	axes:         Clip_Axes,
	radius:       CLAY.CornerRadius,
}

Layout :: struct {
	viewport: [2]f32,
	clay: ^CLAY.Context,
	clay_memory: []u8,
	layout_failed: bool,
	pixel_density: f32,
	ui_clips: [CLIP_CAPACITY]UI_Clip,
	ui_clip_count: u32,
	ui_clip_current_index: u32,
	ui_clip_stack: [UI_BOX_DEPTH_MAX]u32,
	ui_box_depth, ui_skipped_boxes: u32,
	ui_element_count, ui_element_limit: i32,
	hit_scene: Hit_Scene,
}

Hit_Entry :: struct {
	id: Element_ID,
	clip_index: u32,
	activation: Activation_Policy,
	pointer_only: bool,
	disabled: bool,
	selection_keys, touch_drag, gamepad_arrows: bool,
	cursor: Cursor_Style,
	scope: Element_ID,
}

Hit_Scene :: struct {
	entries: []Hit_Entry,
	entry_count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}

ui_clip_index :: proc(layout: ^Layout, id: u32) -> u32 {
	if id == 0 {return 0}
	for index: u32 = 1; index < layout.ui_clip_count; index += 1 {
		if layout.ui_clips[index].id == id {return index}
	}
	return 0
}

ui_clips_resolve :: proc(ui: ^State, clips: ^[CLIP_CAPACITY]Clip_Geometry) {
	clips[0] = {}
	for clip_index: u32 = 1; clip_index < ui.layout.ui_clip_count; clip_index += 1 {
		clip := &ui.layout.ui_clips[clip_index]
		data := CLAY.GetElementData({id = clip.id})
		clips[clip_index] = {
			bounds = data.found ? data.boundingBox : Bounds{},
			radii = corner_radii(clip.radius), parent_index = clip.parent_index,
			axes = clip.axes,
		}
	}
}

// This is the only stage that translates Clay IDs and geometry into hit-test data.
ui_hits_resolve :: proc(ui: ^State) {
	scene := &ui.layout.hit_scene
	focus := &ui.interaction.focus
	scene.entry_count = 0
	scene.clip_count = ui.layout.ui_clip_count
	ui_clips_resolve(ui, &scene.clips)
	for candidate_index: u32 = 0; candidate_index < focus.candidate_count; candidate_index += 1 {
		candidate := focus.candidates[candidate_index]
		data := CLAY.GetElementData({id = candidate.id.id})
		if !data.found { continue }
		scene.entries[scene.entry_count] = candidate
		scene.entry_count += 1
	}
	if focus.id.id != 0 && focus_index_of(&ui.interaction, focus.id) < 0 {
		focus.id = {}
		focus.visible = false
		focus.release_owners = {}
	}
	if ui.interaction.pointer_gesture.owner.id != 0 &&
	   focus_index_of(&ui.interaction, ui.interaction.pointer_gesture.owner) < 0 {
		ui.interaction.pointer_gesture.owner = {}
		ui.interaction.pointer_gesture.cancelled = true
	}
}

scroll_offset :: proc(id: ID = {}, ui: ^Context = nil) -> CLAY.Vector2 {
	state := get_state(ui)
	assert(state.in_frame)
	element := resolve_element_id(state, id)
	if element.id == 0 {return {}}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(element)
	if !data.found || data.scrollPosition == nil {
		return {}
	}
	return data.scrollPosition^
}

// Bounds from the last completed layout, in logical window coordinates.
bounds_get :: proc(id: ID = {}, ui: ^Context = nil) -> (Bounds, bool) {
	state := get_state(ui)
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
	state := get_state(ui)
	element := resolve_element_id(state, id)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(element)
	if !data.found || data.scrollPosition == nil {return {}}
	return {
		offset = -data.scrollPosition^,
		viewport = {data.scrollContainerDimensions.width, data.scrollContainerDimensions.height},
		content = {data.contentDimensions.width, data.contentDimensions.height},
		found = true,
	}
}

scroll_set :: proc(offset: [2]f32, id: ID = {}, ui: ^Context = nil) {
	state := get_state(ui)
	element := resolve_element_id(state, id)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(element)
	if !data.found || data.scrollPosition == nil {return}
	limit := [2]f32{
		max(data.contentDimensions.width - data.scrollContainerDimensions.width, 0),
		max(data.contentDimensions.height - data.scrollContainerDimensions.height, 0),
	}
	data.scrollPosition^ = {-clamp(offset.x, 0, limit.x), -clamp(offset.y, 0, limit.y)}
}

viewport_get :: proc(ui: ^Context = nil) -> [2]f32 {
	return get_state(ui).layout.viewport
}

@(private)
focus_reveal :: proc(state: ^State) {
	focus := &state.interaction.focus
	if !focus.visible {return}
	index := focus_index_of(&state.interaction, focus.id)
	if index < 0 {return}
	data := CLAY.GetElementData({id = focus.id.id})
	if !data.found {return}
	bounds := data.boundingBox
	clip := focus.candidates[index].clip_index
	for clip != 0 {
		entry := state.layout.ui_clips[clip]
		scroll := CLAY.GetScrollContainerData({id = entry.id})
		parent := CLAY.GetElementData({id = entry.id})
		if scroll.found && scroll.scrollPosition != nil && parent.found {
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
			scroll.scrollPosition^ = {
				clamp(before.x + move.x, min(scroll.scrollContainerDimensions.width - scroll.contentDimensions.width, 0), 0),
				clamp(before.y + move.y, min(scroll.scrollContainerDimensions.height - scroll.contentDimensions.height, 0), 0),
			}
			bounds.x += scroll.scrollPosition.x - before.x
			bounds.y += scroll.scrollPosition.y - before.y
		}
		clip = entry.parent_index
	}
}
