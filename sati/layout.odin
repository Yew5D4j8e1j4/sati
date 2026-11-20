package sati

import CLAY "../clay"
import "base:intrinsics"

Padding :: CLAY.Padding
Corner_Radius :: CLAY.CornerRadius
Clay_Border_Width :: CLAY.BorderWidth

padding_all :: CLAY.PaddingAll
corner_radius_all :: CLAY.CornerRadiusAll

Uniform_Value :: distinct f64
Edge_Value :: union($T: typeid) {T, Uniform_Value}

all :: proc{all_uniform, all_u16, all_f32}

@(private)
all_uniform :: proc "contextless" (value: $N) -> Uniform_Value where intrinsics.type_is_integer(N) || intrinsics.type_is_float(N) {
	return Uniform_Value(value)
}

@(private)
resolve_edges :: proc(edges: Edge_Value($T)) -> T {
	switch value in edges {
	case T:
		return value
	case Uniform_Value:
		when T == Padding || T == Clay_Border_Width {
			// Do not silently truncate fractional padding or wrap an out-of-range width.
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

@(private)
all_u16 :: proc($T: typeid, value: u16) -> T where T == Padding || T == Clay_Border_Width {
	when T == Padding {
		return padding_all(value)
	} else {
		return CLAY.BorderAll(value)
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

Sizing_Kind :: enum u8 {
	Fit,
	Grow,
	Percent,
	Fixed,
}

// min/max are only used by .Fit and .Grow; max == 0 means no upper bound.
Sizing_Axis :: struct {
	kind:  Sizing_Kind,
	value: f32,
	min:   f32,
	max:   f32,
}

Sizing :: struct {
	width:  Sizing_Axis,
	height: Sizing_Axis,
}


sizing_fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: fit minimum cannot be negative")
	assert(max >= 0, "Sati: fit maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: fit minimum cannot exceed its maximum")
	return {kind = .Fit, min = min, max = max}
}

sizing_grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: grow minimum cannot be negative")
	assert(max >= 0, "Sati: grow maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: grow minimum cannot exceed its maximum")
	return {kind = .Grow, min = min, max = max}
}

sizing_fixed :: proc(size: f32) -> Sizing_Axis {
	assert(size >= 0, "Sati: fixed size cannot be negative")
	return {kind = .Fixed, value = size}
}

sizing_percent :: proc(fraction: f32) -> Sizing_Axis {
	assert(fraction >= 0 && fraction <= 1, "Sati: percent must be a 0..1 fraction")
	return {kind = .Percent, value = fraction}
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return sizing_fit(min, max)
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return sizing_grow(min, max)
}

fixed :: proc(size: f32) -> Sizing_Axis {
	return sizing_fixed(size)
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	return sizing_percent(fraction)
}

sizing :: proc(width: Sizing_Axis, height: Sizing_Axis) -> Sizing {
	return {width = width, height = height}
}

@(private)
clay_sizing_axis :: proc(axis: Sizing_Axis) -> CLAY.SizingAxis {
	switch axis.kind {
	case .Fit:
		return CLAY.SizingFit({axis.min, axis.max})
	case .Grow:
		return CLAY.SizingGrow({axis.min, axis.max})
	case .Fixed:
		return CLAY.SizingFixed(axis.value)
	case .Percent:
		return CLAY.SizingPercent(axis.value)
	}
	assert(false, "Sati: unknown sizing kind")
	return {}
}

@(private)
clay_sizing :: proc(value: Sizing) -> CLAY.Sizing {
	return {
		width  = clay_sizing_axis(value.width),
		height = clay_sizing_axis(value.height),
	}
}

// Final, logical-coordinate geometry shared by painting and hit testing.
CLIP_CAPACITY :: 128
CLIP_DEPTH_MAX :: 16

Bounds :: struct {
	x, y, width, height: f32,
}

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

Clip_Geometry :: struct {
	bounds: Bounds,
	radii: [4]f32,
	parent_index: u32,
	axes: Clip_Axes,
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

UI_CLIP_COUNT_MAX :: CLIP_CAPACITY
UI_BOX_DEPTH_MAX :: 256
UI_CLIP_DEPTH_MAX :: CLIP_DEPTH_MAX

UI_Clip :: struct {
	id:           CLAY.ElementId,
	parent_index: u32,
	depth:        u32,
	config:       CLAY.ClipElementConfig,
	radius:       CLAY.CornerRadius,
}

Layout :: struct {
	clay: ^CLAY.Context,
	clay_memory: []u8,
	layout_failed: bool,
	layout_font_version: u64,
	pixel_density: f32,
	ui_clips: [UI_CLIP_COUNT_MAX]UI_Clip,
	ui_clip_count: u32,
	ui_clip_current_index: u32,
	ui_box_clip_indices: [UI_BOX_DEPTH_MAX]u32,
	ui_box_depth: u32,
	hit_scene: Hit_Scene,
	focus_clip_indices: [FOCUSABLE_COUNT_MAX]u32,
}

Hit_Entry :: struct {
	id: Element_ID,
	clip_index: u32,
}

Hit_Scene :: struct {
	entries: [FOCUSABLE_COUNT_MAX]Hit_Entry,
	entry_count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}

@(private)
ui_frame_begin :: proc(state: ^State) {
	assert(state.layout.ui_box_depth == 0, "ui: a box was not closed")
	assert(state.layout.ui_clip_current_index == 0)
	state.layout.ui_clip_count = 1
}

@(private)
ui_clip_point_inside :: proc(box: CLAY.BoundingBox,
	config: CLAY.ClipElementConfig, radius: CLAY.CornerRadius, position: CLAY.Vector2) -> bool {
	return clip_contains_point({
		bounds = paint_bounds(box), radii = paint_radii(radius),
		axes = {config.horizontal, config.vertical},
	}, position)
}

layout_fonts_sync :: proc(ui: ^State) {
	if ui.layout.layout_font_version != ui.fonts.version {
		CLAY.ResetMeasureTextCache()
		ui.layout.layout_font_version = ui.fonts.version
	}
}

ui_clips_resolve :: proc(ui: ^State, clips: ^[CLIP_CAPACITY]Clip_Geometry) {
	clips[0] = {}
	for clip_index: u32 = 1; clip_index < ui.layout.ui_clip_count; clip_index += 1 {
		clip := &ui.layout.ui_clips[clip_index]
		data := CLAY.GetElementData(clip.id)
		clips[clip_index] = {
			bounds = data.found ? paint_bounds(data.boundingBox) : Paint_Bounds{},
			radii = paint_radii(clip.radius), parent_index = clip.parent_index,
			axes = {clip.config.horizontal, clip.config.vertical},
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
		id := focus.candidates[candidate_index]
		data := CLAY.GetElementData({id = id.id})
		if !data.found { continue }
		scene.entries[scene.entry_count] = {
			id = id, clip_index = ui.layout.focus_clip_indices[candidate_index],
		}
		scene.entry_count += 1
	}
}

scroll_offset :: proc(id: CLAY.ElementId, ui: ^Context = nil) -> CLAY.Vector2 {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(id)
	if !data.found || data.scrollPosition == nil {
		return {}
	}
	return data.scrollPosition^
}
