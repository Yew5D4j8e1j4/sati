package sati

import CLAY "../clay"
import "base:runtime"
import "core:mem"

Color :: CLAY.Color
id :: CLAY.ID

Text_Wrap_Mode :: CLAY.TextWrapMode
Text_Alignment :: CLAY.TextAlignment

Text_Config :: struct {
	color:          Color,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	wrap_mode:      Text_Wrap_Mode,
	alignment:      Text_Alignment,
	user_data:      rawptr,
}

Element_Border :: struct {
	color: Color,
	width: Edge_Value(Clay_Border_Width),
}

// With no explicit ID, target the currently open Sati element.
@(private)
resolve_element_id :: proc(state: ^State, element_id: CLAY.ElementId) -> CLAY.ElementId {
	if element_id.id != 0 {return element_id}
	if !state.in_frame || state.layout.ui_box_depth == 0 {return {}}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	return {id = CLAY.GetOpenElementId()}
}

// Register the current element (or an explicit ID) for focus and pointer routing.
focusable :: proc(id: CLAY.ElementId = {}, ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	element := resolve_element_id(state, id)
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index)
}

Box_Config :: struct {
	using sizing:     Sizing,
	padding:          Edge_Value(Padding),
	child_gap:        u16,
	child_alignment:  CLAY.ChildAlignment,
	layout_direction: CLAY.LayoutDirection,
	background_color: Color,
	overlay_color:    Color,
	corner_radius:    Edge_Value(Corner_Radius),
	aspect_ratio:     CLAY.AspectRatioElementConfig,
	image:            Image_Handle,
	floating:         CLAY.FloatingElementConfig,
	custom:           CLAY.CustomElementConfig,
	clip:             CLAY.ClipElementConfig,
	border:           Element_Border,
	user_data:        rawptr,
	gradient:         Gradient,
	borders:          Border_List,
	shadows:          Shadow_List,
	image_fit:        Image_Fit,
	image_focus:      CLAY.Vector2,
	image_zoom:       f32,
}

@(private)
clay_element :: proc(config: Box_Config) -> CLAY.ElementDeclaration {
	return {
		layout = {
			sizing = config.sizing,
			padding = resolve_edges(config.padding),
			childGap = config.child_gap,
			childAlignment = config.child_alignment,
			layoutDirection = config.layout_direction,
		},
		backgroundColor = config.background_color,
		overlayColor = config.overlay_color,
		cornerRadius = resolve_edges(config.corner_radius),
		aspectRatio = config.aspect_ratio,
		image = {imageData = image_to_rawptr(config.image)},
		floating = config.floating,
		custom = config.custom,
		clip = config.clip,
		border = {color = config.border.color, width = resolve_edges(config.border.width)},
		userData = config.user_data,
	}
}

@(deferred_in = box_end)
box :: proc(config: Box_Config, id: CLAY.ElementId = {}, ui: ^Context = nil) -> bool {
	box_open(config, id, ui)
	return true
}

@(private)
box_end :: proc(_: Box_Config, _: CLAY.ElementId, ui: ^Context) {
	box_close(ui)
}

box_open :: proc(config: Box_Config, id: CLAY.ElementId = {}, ui: ^Context = nil) -> ^Context {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	open_element(id)
	configure_box(state, config)
	return state.owner
}

@(private)
open_element :: proc(id: CLAY.ElementId) -> CLAY.ElementId {
	if id.id != 0 {
		CLAY.OpenElementWithId(id)
		return id
	}
	CLAY.OpenElement()
	return {id = CLAY.GetOpenElementId()}
}

// The element is already open, with this state's Clay context selected.
@(private)
configure_box :: proc(state: ^State, config: Box_Config) {
	element := clay_element(config)

	assert(state.layout.ui_box_depth < UI_BOX_DEPTH_MAX, "ui: box nesting limit exceeded")
	state.layout.ui_box_depth += 1
	if element.clip.horizontal || element.clip.vertical {
		assert(state.layout.ui_clip_count < CLIP_CAPACITY, "ui: clip container limit exceeded")
		parent_index := state.layout.ui_clip_current_index
		depth := state.layout.ui_clips[parent_index].depth + 1
		assert(depth <= CLIP_DEPTH_MAX, "ui: clip nesting limit exceeded")
		state.layout.ui_clip_current_index = state.layout.ui_clip_count
		state.layout.ui_clip_count += 1
		state.layout.ui_clips[state.layout.ui_clip_current_index] = {
			id           = CLAY.GetOpenElementId(),
			parent_index = parent_index,
			depth        = depth,
			box_depth    = state.layout.ui_box_depth,
			axes         = {element.clip.horizontal, element.clip.vertical},
		}

		if element.clip.horizontal && element.clip.vertical {
			state.layout.ui_clips[state.layout.ui_clip_current_index].radius = element.cornerRadius
		}
	}
	image_handle := image_from_rawptr(element.image.imageData)
	if image_handle != INVALID_IMAGE_HANDLE {
		image_reference := new(Image_Reference, mem.arena_allocator(&state.scratch))
		assert(image_reference != nil, "Sati frame scratch exhausted")
		image_reference^ = {
			magic = IMAGE_REFERENCE_MAGIC,
			image = image_handle,
			fit   = config.image_fit,
			focus = config.image_focus,
			zoom  = config.image_zoom,
		}
		element.image.imageData = image_reference
	}

	if config.gradient.kind != .None || config.borders.count > 0 || config.shadows.count > 0 {
		style := new(Box_Style, mem.arena_allocator(&state.scratch))
		assert(style != nil, "Sati frame scratch exhausted")
		style^ = {
			magic    = BOX_STYLE_MAGIC,
			fill     = element.backgroundColor,
			gradient = config.gradient,
			shadows  = config.shadows,
			borders  = config.borders,
		}
		element.custom = {
			customData = style,
		}

		element.backgroundColor = {0, 0, 0, 0}
		element.border = {
			width = {left = 0, top = 0, right = 0, bottom = 0},
		}
	}

	_ = CLAY.ConfigureOpenElement(element)
}

@(private)
box_close :: proc(ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.layout.ui_box_depth > 0, "ui: closing a box that was never opened")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	clip := &state.layout.ui_clips[state.layout.ui_clip_current_index]
	if clip.box_depth == state.layout.ui_box_depth {
		state.layout.ui_clip_current_index = clip.parent_index
	}
	state.layout.ui_box_depth -= 1
	CLAY.CloseElement()
}

@(private)
measure_text :: proc "c" (
	text: CLAY.StringSlice,
	config: ^CLAY.TextElementConfig,
	data: rawptr,
) -> CLAY.Dimensions {
	context = runtime.default_context()
	ui := cast(^State)data
	run, ok := font_shape(
		&ui.fonts,
		config.fontId,
		config.fontSize,
		ui.layout.pixel_density,
		f32(config.letterSpacing),
		string(text.chars[:int(text.length)]),
		context.temp_allocator,
		false,
	)
	if !ok {return {}}
	return {run.width, run.height}
}

text :: proc(value: string, config: Text_Config, ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	CLAY.Text(
		value,
		{
			textColor = config.color,
			fontId = u16(config.font),
			fontSize = config.font_size,
			letterSpacing = config.letter_spacing,
			lineHeight = config.line_height,
			wrapMode = config.wrap_mode,
			textAlignment = config.alignment,
			userData = config.user_data,
		},
	)
}

SHADOW_COUNT_MAX :: 8
BORDER_COUNT_MAX :: 8

Shadow :: struct {
	color:  CLAY.Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Shadow_List :: struct {
	items: [SHADOW_COUNT_MAX]Shadow,
	count: int,
}

shadows :: proc(items: ..Shadow) -> Shadow_List {
	result: Shadow_List
	result.count = min(len(items), SHADOW_COUNT_MAX)
	for index in 0 ..< result.count {
		result.items[index] = items[index]
	}
	return result
}

Gradient_Kind :: enum {
	None,
	Linear,
}

GRADIENT_STOP_MAX :: 4

Gradient_Stop :: struct {
	color:  CLAY.Color,
	offset: f32,
}

Gradient :: struct {
	kind:          Gradient_Kind,
	stops:         [GRADIENT_STOP_MAX]Gradient_Stop,
	count:         u8,
	angle_degrees: f32,
}

gradient_linear :: proc(start, end: CLAY.Color, angle_degrees: f32) -> Gradient {
	return gradient_linear_stops(
		angle_degrees,
		{color = start, offset = 0},
		{color = end, offset = 1},
	)
}

gradient_linear_stops :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient {
	assert(
		len(stops) >= 2 && len(stops) <= GRADIENT_STOP_MAX,
		"ui: a linear gradient needs 2..GRADIENT_STOP_MAX stops",
	)
	result := Gradient{kind = .Linear, count = u8(len(stops)), angle_degrees = angle_degrees}
	for stop, index in stops {
		result.stops[index] = {color = stop.color, offset = clamp(stop.offset, 0, 1)}
	}
	// Keep equal offsets in caller order: the later colour starts at the hard stop.
	for index in 1 ..< int(result.count) {
		stop := result.stops[index]
		previous := index - 1
		for previous >= 0 && result.stops[previous].offset > stop.offset {
			result.stops[previous + 1] = result.stops[previous]
			previous -= 1
		}
		result.stops[previous + 1] = stop
	}
	return result
}

Border_Width :: struct {
	left, top, right, bottom: f32,
}

border_width_all :: proc(width: f32) -> Border_Width {
	return {left = width, top = width, right = width, bottom = width}
}

Border :: struct {
	inset: f32,
	width: Edge_Value(Border_Width),
	color: CLAY.Color,
}

Border_List :: struct {
	items: [BORDER_COUNT_MAX]Border,
	count: int,
}

borders :: proc(items: ..Border) -> Border_List {
	result: Border_List
	result.count = min(len(items), BORDER_COUNT_MAX)
	for index in 0 ..< result.count {
		result.items[index] = items[index]
	}
	return result
}

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}

IMAGE_REFERENCE_MAGIC :: 0x494d_4752

Image_Reference :: struct {
	magic: u32,
	image: Image_Handle,
	fit:   Image_Fit,
	focus: CLAY.Vector2,
	zoom:  f32,
}

BOX_STYLE_MAGIC :: 0x424f_5853

Box_Style :: struct {
	magic:    u32,
	fill:     CLAY.Color,
	gradient: Gradient,
	shadows:  Shadow_List,
	borders:  Border_List,
}
