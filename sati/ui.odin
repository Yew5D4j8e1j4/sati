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

Element_Config :: struct {
	using sizing:     Sizing,
	padding:          Edge_Value(Padding),
	child_gap:        u16,
	child_alignment:  CLAY.ChildAlignment,
	layout_direction: CLAY.LayoutDirection,

	background_color: Color,
	overlay_color:    Color,
	corner_radius:    Edge_Value(Corner_Radius),
	aspect_ratio:     CLAY.AspectRatioElementConfig,
	image:            rawptr,
	floating:         CLAY.FloatingElementConfig,
	custom:           CLAY.CustomElementConfig,
	clip:             CLAY.ClipElementConfig,
	border:           Element_Border,
	transition:       CLAY.TransitionElementConfig,
	user_data:        rawptr,
}

@(private)
clay_element :: proc(config: Element_Config) -> CLAY.ElementDeclaration {

	return {
		layout = {
			sizing          = clay_sizing(config.sizing),
			padding         = resolve_edges(config.padding),
			childGap        = config.child_gap,
			childAlignment  = config.child_alignment,
			layoutDirection = config.layout_direction,
		},
		backgroundColor = config.background_color,
		overlayColor    = config.overlay_color,
		cornerRadius    = resolve_edges(config.corner_radius),
		aspectRatio     = config.aspect_ratio,
		image           = {imageData = config.image},
		floating        = config.floating,
		custom          = config.custom,
		clip            = config.clip,
		border          = {color = config.border.color, width = resolve_edges(config.border.width)},
		transition      = config.transition,
		userData        = config.user_data,
	}
}

Box_Config :: struct {
	using element: Element_Config,
	gradient:      Gradient,
	borders:       Border_List,
	shadows:       Shadow_List,

	image_fit:   Image_Fit,
	image_focus: CLAY.Vector2,
	image_zoom:  f32,
}

@(deferred_out = box_close)
box_auto_id :: proc(config: Box_Config, ui: ^Context = nil) -> ^Context {
	return box_open(config, {}, ui)
}

@(deferred_out = box_close)
box_with_id :: proc(config: Box_Config, id: CLAY.ElementId,
	ui: ^Context = nil) -> ^Context {
	return box_open(config, id, ui)
}

box :: proc {
	box_auto_id,
	box_with_id,
}

// Same arguments as box(), without the deferred close. Composition helpers own box_close.
box_open :: proc(config: Box_Config, id: CLAY.ElementId,
	ui: ^Context = nil) -> ^Context {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if id.id == 0 {
		CLAY.OpenElement()
	} else {
		CLAY.OpenElementWithId(id)
	}
	element := clay_element(config.element)

	assert(state.layout.ui_box_depth < UI_BOX_DEPTH_MAX, "ui: box nesting limit exceeded")
	state.layout.ui_box_clip_indices[state.layout.ui_box_depth] = state.layout.ui_clip_current_index
	state.layout.ui_box_depth += 1
	if element.clip.horizontal || element.clip.vertical {
		assert(state.layout.ui_clip_count < UI_CLIP_COUNT_MAX, "ui: clip container limit exceeded")
		parent_index := state.layout.ui_clip_current_index
		depth := state.layout.ui_clips[parent_index].depth + 1
		assert(depth <= UI_CLIP_DEPTH_MAX, "ui: clip nesting limit exceeded")
		state.layout.ui_clip_current_index = state.layout.ui_clip_count
		state.layout.ui_clip_count += 1
		state.layout.ui_clips[state.layout.ui_clip_current_index] = {
			id = {id = CLAY.GetOpenElementId()}, parent_index = parent_index, depth = depth,
			config = element.clip,
		}

		if element.clip.horizontal && element.clip.vertical {
			state.layout.ui_clips[state.layout.ui_clip_current_index].radius = element.cornerRadius
		}
	}
	if element.image.imageData != nil {
		image_reference := new(Image_Reference, mem.arena_allocator(&state.scratch))
		assert(image_reference != nil, "Sati frame scratch exhausted")
		image_reference^ = {
			magic = IMAGE_REFERENCE_MAGIC,
			image = element.image.imageData,
			fit = config.image_fit,
			focus = config.image_focus,
			zoom = max(config.image_zoom, 1),
		}
		element.image.imageData = image_reference
	}

	if config.gradient.kind != .None || config.borders.count > 0 || config.shadows.count > 0 {
		style := new(Box_Style, mem.arena_allocator(&state.scratch))
		assert(style != nil, "Sati frame scratch exhausted")
		style^ = {
			magic = BOX_STYLE_MAGIC,
			fill = element.backgroundColor,
			gradient = config.gradient,
			shadows = config.shadows,
			borders = config.borders,
		}
		element.custom = {customData = style}

		element.backgroundColor = {0, 0, 0, 0}
		element.border = {width = {left = 0, top = 0, right = 0, bottom = 0}}
	}
	
	_ = CLAY.ConfigureOpenElement(element)
	return state.owner
}

@(private)
box_close :: proc(ui: ^Context) {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.layout.ui_box_depth > 0, "ui: closing a box that was never opened")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	state.layout.ui_box_depth -= 1
	state.layout.ui_clip_current_index = state.layout.ui_box_clip_indices[state.layout.ui_box_depth]
	CLAY.CloseElement()
}

@(private)
measure_text :: proc "c" (text: CLAY.StringSlice,
	config: ^CLAY.TextElementConfig, data: rawptr) -> CLAY.Dimensions {
	context = runtime.default_context()
	ui := cast(^State)data
	run, ok := font_shape(&ui.fonts, config.fontId, config.fontSize, ui.layout.pixel_density,
		f32(config.letterSpacing), string(text.chars[:int(text.length)]),
		context.temp_allocator, false)
	if !ok { return {} }
	return {run.width, run.height}
}

text :: proc(value: string, config: Text_Config, ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	CLAY.Text(value, {
			textColor = config.color, fontId = u16(config.font), fontSize = config.font_size,
			letterSpacing = config.letter_spacing, lineHeight = config.line_height,
			wrapMode = config.wrap_mode, textAlignment = config.alignment, userData = config.user_data,
		})
}

SHADOW_COUNT_MAX :: 4
BORDER_COUNT_MAX :: 4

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

Gradient :: struct {
	kind:          Gradient_Kind,
	start:         CLAY.Color,
	end:           CLAY.Color,
	angle_degrees: f32, 
}

gradient_linear :: proc(start, end: CLAY.Color, angle_degrees: f32) -> Gradient {
	return {
		kind          = .Linear,
		start         = start,
		end           = end,
		angle_degrees = angle_degrees,
	}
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
	image: rawptr,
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
