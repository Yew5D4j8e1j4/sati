package sati

import CLAY "../clay"

Padding :: CLAY.Padding
Corner_Radius :: CLAY.CornerRadius
Clay_Border_Width :: CLAY.BorderWidth

padding_all :: CLAY.PaddingAll
corner_radius_all :: CLAY.CornerRadiusAll
clay_border_width_all :: CLAY.BorderAll

Sizing_Axis :: CLAY.SizingAxis
Sizing :: CLAY.Sizing

fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: fit minimum cannot be negative")
	assert(max >= 0, "Sati: fit maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: fit minimum cannot exceed its maximum")
	return CLAY.SizingFit({min, max})
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: grow minimum cannot be negative")
	assert(max >= 0, "Sati: grow maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: grow minimum cannot exceed its maximum")
	return CLAY.SizingGrow({min, max})
}

fixed :: proc(size: f32) -> Sizing_Axis {
	assert(size >= 0, "Sati: fixed size cannot be negative")
	return CLAY.SizingFixed(size)
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	assert(fraction >= 0 && fraction <= 1, "Sati: percent must be a 0..1 fraction")
	return CLAY.SizingPercent(fraction)
}

sizing_fit :: fit
sizing_grow :: grow
sizing_fixed :: fixed
sizing_percent :: percent

// Final, logical-coordinate geometry shared by painting and hit testing.
CLIP_CAPACITY :: 128
CLIP_DEPTH_MAX :: 16

Bounds :: CLAY.BoundingBox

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

UI_BOX_DEPTH_MAX :: 256

UI_Clip :: struct {
	id:           u32,
	parent_index: u32,
	depth:        u32,
	box_depth:    u32,
	axes:         Clip_Axes,
	radius:       CLAY.CornerRadius,
}

Layout :: struct {
	clay: ^CLAY.Context,
	clay_memory: []u8,
	layout_failed: bool,
	pixel_density: f32,
	ui_clips: [CLIP_CAPACITY]UI_Clip,
	ui_clip_count: u32,
	ui_clip_current_index: u32,
	ui_box_depth: u32,
	hit_scene: Hit_Scene,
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

ui_clips_resolve :: proc(ui: ^State, clips: ^[CLIP_CAPACITY]Clip_Geometry) {
	clips[0] = {}
	for clip_index: u32 = 1; clip_index < ui.layout.ui_clip_count; clip_index += 1 {
		clip := &ui.layout.ui_clips[clip_index]
		data := CLAY.GetElementData({id = clip.id})
		clips[clip_index] = {
			bounds = data.found ? data.boundingBox : Bounds{},
			radii = paint_radii(clip.radius), parent_index = clip.parent_index,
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
