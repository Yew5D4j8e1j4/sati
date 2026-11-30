package sati

import CLAY "../clay"
import "base:runtime"
import "core:mem"
import "core:math"

RGBA :: CLAY.Color
Color :: union {RGBA, Gradient}

srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

color_to_linear :: proc(color: RGBA) -> [4]f32 {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

@(private)
color_premultiply :: proc(color: RGBA) -> [4]f32 {
	linear := color_to_linear(color)
	linear.rgb *= linear.a
	return linear
}

@(private)
color_unpremultiply :: proc(linear: [4]f32) -> RGBA {
	if !(linear.a > 0) {return {}}
	color := RGBA{0, 0, 0, min(linear.a, 1) * 255}
	for i in 0 ..< 3 {
		v := clamp(linear[i] / linear.a, 0, 1)
		color[i] = (v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1.0 / 2.4) - 0.055) * 255
	}
	return color
}

@(private)
color_over :: proc(top, bottom: RGBA) -> RGBA {
	if top.a <= 0 {return bottom}
	if top.a >= 255 || bottom.a <= 0 {return top}
	foreground := color_premultiply(top)
	return color_unpremultiply(foreground + color_premultiply(bottom) * (1 - foreground.a))
}

@(private)
color_rgba_valid :: proc(color: RGBA) -> bool {
	for v in color {if math.is_nan(v) || math.is_inf(v) {return false}}
	return true
}

@(private)
color_valid :: proc(color: Color) -> bool {
	switch value in color {
	case RGBA: return color_rgba_valid(value)
	case Gradient:
		if value.kind == .None {return true}
		if value.kind != .Linear || value.count < 2 || value.count > GRADIENT_STOP_MAX ||
		   math.is_nan(value.angle_degrees) || math.is_inf(value.angle_degrees) {return false}
		previous := f32(0)
		for i in 0 ..< int(value.count) {
			stop := value.stops[i]
			if !(stop.offset >= previous && stop.offset <= 1) || !color_rgba_valid(stop.color) {return false}
			previous = stop.offset
		}
	}
	return true
}

id :: CLAY.ID

// A string ID is equivalent to id(string). The zero value leaves the ID automatic.
ID :: union {
	string,
	CLAY.ElementId,
}

Text_Wrap_Mode :: CLAY.TextWrapMode
Text_Alignment :: CLAY.TextAlignment

Text_Config :: struct {
	color:          Color,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	wrap_mode:      Text_Wrap_Mode, // .None keeps a single line; hard breaks become spaces
	alignment:      Text_Alignment,
	user_data:      rawptr,
}

@(private)
explicit_element_id :: proc(arg: ID) -> CLAY.ElementId {
	switch value in arg {
	case string:
		return id(value)
	case CLAY.ElementId:
		return value
	}
	return {}
}

// With no explicit ID, target the currently open Sati element.
@(private)
resolve_element_id :: proc(state: ^State, arg: ID) -> CLAY.ElementId {
	element_id := explicit_element_id(arg)
	if element_id.id != 0 {return element_id}
	if !state.in_frame || state.layout.ui_box_depth == 0 {return {}}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	return {id = CLAY.GetOpenElementId()}
}

// Register the current element (or an explicit ID) for focus and pointer routing.
focusable :: proc(id: ID = {}, ui: ^Context = nil, gamepad_arrows := false) {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {layout_submit_failed(state, "an input target needs an element ID"); return}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index, gamepad_arrows = gamepad_arrows)
}

// Register for hover, clicks, or drag without adding a keyboard Tab stop.
pointer_target :: proc(id: ID = {}, ui: ^Context = nil) {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {layout_submit_failed(state, "an input target needs an element ID"); return}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index, pointer_only = true)
}

Box_Layout :: struct {
	padding:          Edge_Value(Padding),
	child_gap:        Maybe(u16),
	child_alignment:  Child_Alignment,
	layout_direction: Maybe(CLAY.LayoutDirection),
}

Box_Paint :: struct {
	color:         Color,
	overlay_color: Color,
	corner_radius: Edge_Value(Corner_Radius),
	border:        Borders,
	shadow:        Shadows,
	image:         Image_Handle,
	image_fit:     Image_Fit,
	image_focus:   CLAY.Vector2,
	image_zoom:    f32,
}

Box_Config :: struct {
	using sizing: Sizing,
	using layout: Box_Layout,
	using paint:  Box_Paint,
	aspect_ratio: CLAY.AspectRatioElementConfig,
	floating:     CLAY.FloatingElementConfig,
	custom:       CLAY.CustomElementConfig,
	clip:         CLAY.ClipElementConfig,
	user_data:    rawptr,
}

@(private)
clay_element :: proc(config: Box_Config) -> CLAY.ElementDeclaration {
	return {
		layout = {
			sizing = clay_sizing(config.sizing),
			padding = resolve_edges(config.padding),
			childGap = config.child_gap.? or_else 0,
			childAlignment = {
				x = config.child_alignment.x.? or_else CLAY.LayoutAlignmentX.Left,
				y = config.child_alignment.y.? or_else CLAY.LayoutAlignmentY.Top,
			},
			layoutDirection = config.layout_direction.? or_else CLAY.LayoutDirection.LeftToRight,
		},
		backgroundColor = box_solid_color(config.color),
		overlayColor = box_solid_color(config.overlay_color),
		cornerRadius = resolve_edges(config.corner_radius),
		aspectRatio = config.aspect_ratio,
		image = {imageData = image_to_rawptr(config.image)},
		floating = config.floating,
		custom = config.custom,
		clip = config.clip,
		userData = config.user_data,
	}
}

@(private)
box_solid_color :: proc(color: Color) -> RGBA {
	if value, ok := color.(RGBA); ok {return value}
	return {}
}

@(deferred_in_out = box_end)
box :: proc(config: Box_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	return box_open(config, id, ui) != nil
}

@(private)
box_end :: proc(_: Box_Config, _: ID, ui: ^Context, opened: bool) {
	if opened {box_close(ui)}
}

box_open :: proc(config: Box_Config, id: ID = {}, ui: ^Context = nil) -> ^Context {
	state := frame_submit_state(ui)
	if state == nil {return nil}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if open_element(state, id).id != 0 {configure_box(state, config)}
	return state.owner
}

@(private)
layout_element_reserve :: proc(state: ^State) -> bool {
	if state.layout.layout_failed {return false}
	if state.layout.ui_element_count >= state.layout.ui_element_limit {
		state.layout.layout_failed = true
		state.layout.grow_elements = true
		log_warning("Sati: Clay element capacity reached", "frame rejected", "the arena will grow before the next frame")
		return false
	}
	state.layout.ui_element_count += 1
	return true
}

@(private)
open_element :: proc(state: ^State, arg: ID) -> CLAY.ElementId {
	if !state.layout.layout_failed && state.layout.ui_box_depth >= UI_BOX_DEPTH_MAX {
		state.layout.layout_failed = true
		log_error("Sati: box nesting capacity exceeded", "frame rejected", "reduce box nesting")
	}
	if !layout_element_reserve(state) {
		state.layout.ui_skipped_boxes += 1
		state.layout.ui_box_depth += 1
		return {}
	}
	element_id := explicit_element_id(arg)
	if element_id.id != 0 {
		CLAY.OpenElementWithId(element_id)
		return element_id
	}
	CLAY.OpenElement()
	return {id = CLAY.GetOpenElementId()}
}

// The element is already open, with this state's Clay context selected.
@(private)
configure_box :: proc(state: ^State, config: Box_Config) {
	box_depth := state.layout.ui_box_depth
	state.layout.ui_clip_stack[box_depth] = state.layout.ui_clip_current_index
	state.layout.ui_z_stack[box_depth] = box_depth > 0 ? state.layout.ui_z_stack[box_depth - 1] : 0
	if config.floating.attachTo != .None {state.layout.ui_z_stack[box_depth] = config.floating.zIndex}
	state.layout.ui_box_depth += 1
	if !sizing_axis_valid(config.width) || !sizing_axis_valid(config.height) || !padding_valid(config.padding) {
		box_config_failed(state, "invalid sizing or padding")
		return
	}
	element := clay_element(config)
	if gradient, is_gradient := config.overlay_color.(Gradient); is_gradient {
		if gradient.kind != .None {
			// Clay only emits overlay start/end ranges for a positive alpha, so
			// force the range and replace the tint from the typed table later.
			if state.overlay_paints == nil {
				state.overlay_paints = make([]Overlay_Paint_Style, OVERLAY_PAINT_CAPACITY,
					mem.arena_allocator(&state.scratch))
			}
			if state.overlay_paint_count >= len(state.overlay_paints) {
				box_config_failed(state, "gradient overlay storage exhausted")
				return
			}
			style := &state.overlay_paints[state.overlay_paint_count]
			state.overlay_paint_count += 1
			style^ = {id = CLAY.GetOpenElementId(), color = gradient}
			// Outside normal RGB range; Clay passes it through without interpreting RGB.
			element.overlayColor = clay_paint_marker(state.overlay_paint_count)
		}
	}

	border_layers := resolve_borders(config.border)
	shadow_layers := resolve_shadows(config.shadow)
	if border_layers.count < 0 || border_layers.count > len(border_layers.items) ||
	   shadow_layers.count < 0 || shadow_layers.count > len(shadow_layers.items) {
		box_config_failed(state, "invalid border or shadow layer count")
		return
	}
	_, is_gradient := config.color.(Gradient)
	image := Image_Reference{
		magic = IMAGE_REFERENCE_MAGIC,
		image = config.image,
		fit   = config.image_fit,
		focus = config.image_focus,
		zoom  = config.image_zoom,
	}
	has_image := image.image != INVALID_IMAGE_HANDLE
	if is_gradient || border_layers.count > 0 || shadow_layers.count > 0 ||
	   (has_image && element.backgroundColor.a > 0) {
		style := new(Box_Style, mem.arena_allocator(&state.scratch))
		if style == nil {box_config_failed(state, "box paint storage exhausted"); return}
		style^ = {
			magic    = BOX_STYLE_MAGIC,
			color    = config.color,
			shadows  = shadow_layers,
			borders  = border_layers,
			image    = image,
		}
		element.custom = {
			customData = style,
		}

		// Clay emits the native image before custom decoration. Keep all the
		// layers together so the backdrop and outer shadow precede the image.
		element.backgroundColor = {}
		element.image = {}
	} else if has_image {
		image_reference := new(Image_Reference, mem.arena_allocator(&state.scratch))
		if image_reference == nil {box_config_failed(state, "image reference storage exhausted"); return}
		image_reference^ = image
		element.image.imageData = image_reference
	}

	_ = CLAY.ConfigureOpenElement(element)
	if state.layout.layout_failed {return}
	if element.clip.horizontal || element.clip.vertical {
		id := CLAY.GetOpenElementId()
		if saved := scroll_snapshot_find(&state.layout, id); saved != nil {
			data := CLAY.GetScrollContainerData({id = id})
			if data.found && data.scrollPosition != nil {data.scrollPosition^ = -saved.offset}
		}
	}
	if element.floating.attachTo != .None {
		// Floating roots inherit their attachment's clip (or none), not their
		// lexical parent's. Drawing and focus use the same inherited chain.
		clip_id := CLAY.GetElementClipId(CLAY.GetOpenElementId())
		state.layout.ui_clip_current_index = ui_clip_index(&state.layout, clip_id)
	}
	if element.clip.horizontal || element.clip.vertical {
		if state.layout.ui_clip_count >= CLIP_CAPACITY {layout_submit_failed(state, "clip capacity exceeded"); return}
		parent_index := state.layout.ui_clip_current_index
		depth := state.layout.ui_clips[parent_index].depth + 1
		if depth > CLIP_DEPTH_MAX {layout_submit_failed(state, "clip nesting limit exceeded"); return}
		state.layout.ui_clip_current_index = state.layout.ui_clip_count
		state.layout.ui_clip_count += 1
		state.layout.ui_clips[state.layout.ui_clip_current_index] = {
			id           = CLAY.GetOpenElementId(),
			parent_index = parent_index,
			depth        = depth,
			axes         = {element.clip.horizontal, element.clip.vertical},
			radius       = element.clip.horizontal && element.clip.vertical ? element.cornerRadius : {},
		}
	}
}

@(private)
layout_submit_failed :: proc(state: ^State, cause: string) {
	state.layout.layout_failed = true
	log_error("Sati: layout submission failed", cause, "frame rejected")
}

@(private)
box_config_failed :: proc(state: ^State, cause: string) {
	layout_submit_failed(state, cause)
	_ = CLAY.ConfigureOpenElement({})
}

@(private)
box_close :: proc(ui: ^Context = nil) {
	state := frame_submit_state(ui)
	if state == nil {return}
	if state.layout.ui_box_depth == 0 {layout_submit_failed(state, "no box is open"); return}
	if state.layout.ui_skipped_boxes > 0 {
		state.layout.ui_skipped_boxes -= 1
		state.layout.ui_box_depth -= 1
		return
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	state.layout.ui_box_depth -= 1
	state.layout.ui_clip_current_index = state.layout.ui_clip_stack[state.layout.ui_box_depth]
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
	if ui == nil || config == nil || text.length <= 0 || text.chars == nil {return {}}
	if ui.headless && config.fontId == 0 && ui.fonts.font_default == FONT_DEFAULT {return {}}
	temp := mem.begin_arena_temp_memory(&ui.scratch)
	defer mem.end_arena_temp_memory(temp)
	run, ok := font_shape(
		&ui.fonts,
		config.fontId,
		config.fontSize,
		ui.layout.pixel_density,
		f32(config.letterSpacing),
		string(text.chars[:int(text.length)]),
		mem.arena_allocator(&ui.scratch),
		false,
	)
	if !ok {
		if !ui.layout.layout_failed {layout_submit_failed(ui, "text measurement failed")}
		ui.fonts.measure_cache_dirty = true
		return {}
	}
	return {run.width, run.height}
}

@(private)
clay_text_config :: proc(config: Text_Config, default_color := GRUVBOX.dark.color_text) -> CLAY.TextElementConfig {
	color: Color = default_color
	if config.color != nil {color = config.color}
	font_size := config.font_size
	if font_size == 0 {font_size = 18}
	return {
		textColor = box_solid_color(color),
		fontId = u16(config.font),
		fontSize = font_size,
		letterSpacing = config.letter_spacing,
		lineHeight = config.line_height,
		wrapMode = config.wrap_mode,
		textAlignment = config.alignment,
		userData = config.user_data,
	}
}

// Omitted color uses the theme; omitted font size is 18. Explicit transparent colors stay transparent.
text :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	state := frame_submit_state(ui)
	if state == nil || !layout_element_reserve(state) {return}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	clay := clay_text_config(config, theme_get(ui).color_text)
	if gradient, ok := config.color.(Gradient); ok && gradient.kind != .None {
		if state.text_paints == nil {
			state.text_paints = make([]Text_Paint_Style, TEXT_PAINT_CAPACITY, mem.arena_allocator(&state.scratch))
		}
		if state.text_paint_count >= len(state.text_paints) {layout_submit_failed(state, "gradient text storage exhausted"); return}
		style := &state.text_paints[state.text_paint_count]
		state.text_paint_count += 1
		clay.textColor = clay_paint_marker(state.text_paint_count)
		style^ = {color = gradient, id = CLAY.TextWithId(value, clay).id}
		return
	}
	CLAY.Text(value, clay)
}

SHADOW_COUNT_MAX :: 8
BORDER_COUNT_MAX :: 8

Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Shadow_List :: struct {
	items: [SHADOW_COUNT_MAX]Shadow,
	count: int,
}

Shadows :: union {Shadow, Shadow_List}

@(private)
resolve_shadows :: proc(value: Shadows) -> Shadow_List {
	switch layers in value {
	case Shadow:
		return shadows(layers)
	case Shadow_List:
		return layers
	}
	return {}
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
	color:  Color,
	offset: f32,
}

// Gradient storage is normalized to solid stops; nested gradients are not meaningful.
Gradient_Color_Stop :: struct {
	color:  RGBA,
	offset: f32,
}

Gradient :: struct {
	kind:          Gradient_Kind,
	stops:         [GRADIENT_STOP_MAX]Gradient_Color_Stop,
	count:         u8,
	angle_degrees: f32,
}

gradient_linear :: proc {
	gradient_linear_solids,
	gradient_linear_colors,
	gradient_linear_stops,
}

@(private)
gradient_linear_solids :: proc(start, end: RGBA, angle_degrees: f32) -> Gradient {
	return gradient_linear_colors(start, end, angle_degrees)
}

@(private)
gradient_linear_colors :: proc(start, end: Color, angle_degrees: f32) -> Gradient {
	return gradient_linear_stops(
		angle_degrees,
		{color = start, offset = 0},
		{color = end, offset = 1},
	)
}

gradient_linear_stops :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient {
	if !(2 <= len(stops) && len(stops) <= GRADIENT_STOP_MAX) ||
	   math.is_nan(angle_degrees) || math.is_inf(angle_degrees) {
		log_error("Sati: invalid gradient", "invalid stop count or angle", "")
		return {kind = .Linear}
	}
	result := Gradient{kind = .Linear, count = u8(len(stops)), angle_degrees = angle_degrees}
	for stop, index in stops {
		solid, ok := stop.color.(RGBA)
		if !ok || !(0 <= stop.offset && stop.offset <= 1) || !color_rgba_valid(solid) {
			log_error("Sati: invalid gradient stop", "expected finite RGBA and an offset in 0..1", "")
			return {kind = .Linear}
		}
		result.stops[index] = {color = solid, offset = stop.offset}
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
	color: Color,
}

Border_List :: struct {
	items: [BORDER_COUNT_MAX]Border,
	count: int,
}

Borders :: union {Border, Border_List}

@(private)
resolve_borders :: proc(value: Borders) -> Border_List {
	switch layers in value {
	case Border:
		return borders(layers)
	case Border_List:
		return layers
	}
	return {}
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

@(private)
PREPARED_TEXT_MAGIC :: 0x5458_5452

@(private)
Prepared_Text :: struct {
	magic: u32,
	run: Text_Run,
	color: Color,
}

@(private)
text_prepared :: proc(state: ^State, run: Text_Run, color: Color, floating: CLAY.FloatingElementConfig = {}) {
	if len(run.glyphs) == 0 {return}
	paint := new(Prepared_Text, mem.arena_allocator(&state.scratch))
	if paint == nil {
		layout_submit_failed(state, "prepared text storage exhausted")
		return
	}
	paint^ = {magic = PREPARED_TEXT_MAGIC, run = run, color = color}
	{box({width = run.width, height = run.height, floating = floating, custom = {customData = paint}}, ui = state.owner)}
}

BOX_STYLE_MAGIC :: 0x424f_5853

Box_Style :: struct {
	magic:    u32,
	color:    Color,
	shadows:  Shadow_List,
	borders:  Border_List,
	image:    Image_Reference,
}

@(private)
OVERLAY_PAINT_CAPACITY :: #config(SATI_OVERLAY_PAINT_CAPACITY, 256)

@(private)
Overlay_Paint_Style :: struct {
	id: u32,
	color: Gradient,
}

// Decode the marker without touching the caller's Clay userData.
@(private)
ui_overlay_paint :: proc(state: ^State, tint: RGBA, element_id: u32) -> ^Gradient {
	index := clay_paint_marker_index(tint, state.overlay_paint_count)
	if index < 0 {return nil}
	style := &state.overlay_paints[index]
	return style.id == element_id ? &style.color : nil
}

@(private)
TEXT_PAINT_CAPACITY :: #config(SATI_TEXT_PAINT_CAPACITY, 512)

@(private)
Text_Paint_Style :: struct {
	id: u32,
	color: Gradient,
	paint: Paint_Color,
}

// Clay copies text and overlay colors into commands. Use an out-of-range
// marker to carry a typed table index without replacing application userData.
@(private)
clay_paint_marker :: proc(index: int) -> RGBA {
	return {f32(index), -1, -1, 255}
}

@(private)
clay_paint_marker_index :: proc(color: RGBA, count: int) -> int {
	if color.g != -1 || color.b != -1 || color.a != 255 ||
	   !(color.r >= 1 && color.r <= f32(count)) {return -1}
	index := int(color.r)
	return color.r == f32(index) ? index - 1 : -1
}
