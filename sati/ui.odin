package sati

import CLAY "../clay"
import "core:mem"
import "core:slice"
import "base:runtime"
import "core:math"
import "core:unicode/utf8"

RGBA :: CLAY.Color
Color :: union {RGBA, Gradient}

srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

@(private)
linear_to_srgb_f32 :: proc(linear: f32) -> f32 {
	return linear <= 0.0031308 ? linear * 12.92 : 1.055 * math.pow(linear, 1.0 / 2.4) - 0.055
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
		color[i] = linear_to_srgb_f32(v) * 255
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
	if !state.in_frame || len(state.layout.ui_boxes) == 0 || state.layout.ui_skipped_boxes != 0 {return {}}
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
	if element.id == 0 {log_error("Sati: invalid input target", "an element ID is required", "target skipped"); return}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index, gamepad_arrows = gamepad_arrows)
}

// Register for hover, clicks, or drag without adding a keyboard Tab stop.
pointer_target :: proc(id: ID = {}, ui: ^Context = nil) {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {log_error("Sati: invalid input target", "an element ID is required", "target skipped"); return}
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
	clip:         CLAY.ClipElementConfig,
	scrollable:   bool,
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
	return box_open_internal(config, id, ui)
}

@(private)
box_open_internal :: proc(config: Box_Config, id: ID, ui: ^Context, custom: rawptr = nil) -> ^Context {
	state := frame_submit_state(ui)
	if state == nil {return nil}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if open_element(state, id).id != 0 {configure_box(state, config, custom)}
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
	layout := &state.layout
	if !layout_element_reserve(state) {
		layout.ui_skipped_boxes += 1
		return {}
	}
	scope := Box_Scope{clip_index = layout.ui_clip_current_index}
	if len(layout.ui_boxes) > 0 {
		parent := layout.ui_boxes[len(layout.ui_boxes) - 1]
		scope.z_index = parent.z_index
		scope.accessibility_parent = parent.accessibility_parent
	}
	if _, error := append(&layout.ui_boxes, scope); error != nil {
		layout_submit_failed(state, "could not allocate box scope")
		layout.ui_skipped_boxes += 1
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
configure_box :: proc(state: ^State, config: Box_Config, custom: rawptr = nil) {
	layout := &state.layout
	if config.floating.attachTo != .None {layout.ui_boxes[len(layout.ui_boxes) - 1].z_index = config.floating.zIndex}
	if !sizing_axis_valid(config.width) || !sizing_axis_valid(config.height) || !padding_valid(config.padding) {
		box_config_failed(state, "invalid sizing or padding")
		return
	}
	element := clay_element(config)
	element.custom.customData = custom
	if config.scrollable {
		if saved := scroll_snapshot_find(layout, CLAY.GetOpenElementId()); saved != nil {
			element.clip.childOffset = -saved.offset
		}
	}
	if gradient, is_gradient := config.overlay_color.(Gradient); is_gradient {
		if gradient.kind != .None {
			// Clay only emits overlay start/end ranges for a positive alpha, so
			// force the range and replace the tint from the typed table later.
			style := Overlay_Paint_Style{id = CLAY.GetOpenElementId(), color = gradient}
			if u64(len(state.overlay_paints)) == u64(max(u32)) {
				box_config_failed(state, "gradient overlay index exceeds its representation")
				return
			}
			if _, error := append(&state.overlay_paints, style); error != nil {
				box_config_failed(state, "could not allocate gradient overlay style")
				return
			}
			// Outside normal RGB range; Clay passes it through without interpreting RGB.
			element.overlayColor = clay_paint_marker(u32(len(state.overlay_paints)))
		}
	}

	border, shadow := config.border, config.shadow
	_, is_gradient := config.color.(Gradient)
	image := Image_Reference{
		magic = IMAGE_REFERENCE_MAGIC,
		image = config.image,
		fit   = config.image_fit,
		focus = config.image_focus,
		zoom  = config.image_zoom,
	}
	has_image := image.image != INVALID_IMAGE_HANDLE
	if is_gradient || len(paint_layers(&border)) > 0 || len(paint_layers(&shadow)) > 0 ||
	   (has_image && element.backgroundColor.a > 0) {
		allocator := scratch_allocator(&state.scratch)
		style := new(Box_Style, allocator)
		if style == nil {box_config_failed(state, "box paint storage exhausted"); return}
		borders, borders_error := paint_layers_copy(border, allocator)
		shadows, shadows_error := paint_layers_copy(shadow, allocator)
		if borders_error != nil || shadows_error != nil {
			box_config_failed(state, "could not copy box paint layers")
			return
		}
		style^ = {
			magic    = BOX_STYLE_MAGIC,
			color    = config.color,
			shadows  = shadows,
			borders  = borders,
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
		image_reference := new(Image_Reference, scratch_allocator(&state.scratch))
		if image_reference == nil {box_config_failed(state, "image reference storage exhausted"); return}
		image_reference^ = image
		element.image.imageData = image_reference
	}

	_ = CLAY.ConfigureOpenElement(element)
	if state.layout.layout_failed {return}
	if config.scrollable && layout.restore_scroll && (element.clip.horizontal || element.clip.vertical) {
		id := CLAY.GetOpenElementId()
		data := CLAY.GetScrollContainerData({id = id})
		if data.found && data.scrollPosition != nil {data.scrollPosition^ = element.clip.childOffset}
	}
	if element.floating.attachTo != .None {
		// Floating roots inherit their attachment's clip (or none), not their
		// lexical parent's. Drawing and focus use the same inherited chain.
		clip_id := CLAY.GetElementClipId(CLAY.GetOpenElementId())
		layout.ui_clip_current_index = ui_clip_index(layout, clip_id)
	}
	if element.clip.horizontal || element.clip.vertical {
		if u64(len(layout.ui_clips)) > u64(max(u32)) {
			layout_submit_failed(state, "clip index exceeds its representation")
			return
		}
		clip := UI_Clip{
			id           = CLAY.GetOpenElementId(),
			parent_index = layout.ui_clip_current_index,
			scrollable   = config.scrollable,
			axes         = {element.clip.horizontal, element.clip.vertical},
			radius       = element.clip.horizontal && element.clip.vertical ? element.cornerRadius : {},
		}
		index := u32(len(layout.ui_clips))
		if _, error := append(&layout.ui_clips, clip); error != nil {
			layout_submit_failed(state, "could not allocate a clip")
			return
		}
		_, slot, _, error := map_entry(&layout.ui_clip_indices, clip.id)
		if error != nil {
			layout_submit_failed(state, "could not index a clip")
			return
		}
		slot^ = index
		layout.ui_clip_current_index = index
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
	layout := &state.layout
	if layout.ui_skipped_boxes > 0 {
		layout.ui_skipped_boxes -= 1
		return
	}
	if len(layout.ui_boxes) == 0 {layout_submit_failed(state, "no box is open"); return}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	box_close_current(layout)
}

@(private)
box_close_current :: proc(layout: ^Layout) {
	layout.ui_clip_current_index = pop(&layout.ui_boxes).clip_index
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
	scratch_reset(&ui.text_scratch)
	run, ok := font_shape(
		&ui.fonts,
		config.fontId,
		config.fontSize,
		ui.layout.pixel_density,
		f32(config.letterSpacing),
		string(text.chars[:int(text.length)]),
		scratch_allocator(&ui.text_scratch),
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
	if len(value) > int(max(i32)) {
		layout_submit_failed(state, "text exceeds Clay's signed 32-bit length")
		return
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	clay := clay_text_config(config, theme_get(ui).color_text)
	if gradient, ok := config.color.(Gradient); ok && gradient.kind != .None {
		if u64(len(state.text_paints)) == u64(max(u32)) {
			layout_submit_failed(state, "gradient text index exceeds its representation")
			return
		}
		if _, error := append(&state.text_paints, Text_Paint_Style{color = gradient}); error != nil {
			layout_submit_failed(state, "could not allocate gradient text style")
			return
		}
		clay.textColor = clay_paint_marker(u32(len(state.text_paints)))
		state.text_paints[len(state.text_paints) - 1].id = CLAY.TextWithId(value, clay).id
		return
	}
	CLAY.Text(value, clay)
}

Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Paint_Layers :: union($T: typeid) {T, []T}
Shadows :: Paint_Layers(Shadow)
Borders :: Paint_Layers(Border)

@(private)
paint_layers :: proc(value: ^Paint_Layers($T)) -> []T {
	switch &layers in value^ {
	case T:
		return mem.slice_ptr(&layers, 1)
	case []T:
		return layers
	}
	return nil
}

@(private)
paint_layers_copy :: proc(value: Paint_Layers($T), allocator: mem.Allocator) -> (Paint_Layers(T), mem.Allocator_Error) {
	if layers, ok := value.([]T); ok {
		cloned, error := slice.clone(layers, allocator)
		return cloned, error
	}
	return value, nil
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

Draw_Rect :: struct {
	bounds: Bounds,
	radius: f32,
	color: Color,
}

Draw_Circle :: struct {
	center: [2]f32,
	radius: f32,
	color: Color,
}

Draw_Line :: struct {
	start, end: [2]f32,
	width: f32,
	color: Color,
}

Draw_Primitive :: union { Draw_Rect, Draw_Circle, Draw_Line, Draw_Path, Draw_Triangles }

@(private)
CANVAS_MAGIC :: 0x4341_4e56

@(private)
Canvas :: struct {
	magic: u32,
	primitives: []Draw_Primitive,
}

canvas :: proc(primitives: []Draw_Primitive, sizing: Sizing, id: ID = {}, ui: ^Context = nil) -> bool {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	allocator := scratch_allocator(&state.scratch)
	drawing := new(Canvas, allocator)
	shapes: [dynamic]Draw_Primitive
	shapes.allocator = allocator
	if drawing == nil || reserve(&shapes, len(primitives)) != nil {
		layout_submit_failed(state, "could not allocate canvas geometry")
		return false
	}
	for submitted in primitives {
		primitive := submitted
		switch shape in primitive {
		case Draw_Path:
			if !path_prepare(&shapes, shape, state.layout.pixel_density, allocator) {
				layout_submit_failed(state, "could not prepare canvas path")
				return false
			}
			continue
		case Draw_Triangles:
			triangles, err := make([][3][2]f32, len(shape.triangles), allocator)
			if err != nil {
				layout_submit_failed(state, "could not allocate canvas triangles")
				return false
			}
			copy(triangles, shape.triangles)
			primitive = Draw_Triangles{triangles, shape.color}
		case Draw_Rect, Draw_Circle, Draw_Line:
		}
		if _, err := append(&shapes, primitive); err != nil {
			layout_submit_failed(state, "could not store canvas primitive")
			return false
		}
	}
	drawing^ = {CANVAS_MAGIC, shapes[:]}

	if box_open_internal({sizing = sizing}, id, state.owner, drawing) != nil {box_close(state.owner)}
	return !state.layout.layout_failed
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
	paint := new(Prepared_Text, scratch_allocator(&state.scratch))
	if paint == nil {
		layout_submit_failed(state, "prepared text storage exhausted")
		return
	}
	paint^ = {magic = PREPARED_TEXT_MAGIC, run = run, color = color}
	if box_open_internal({width = run.width, height = run.height, floating = floating}, {}, state.owner, paint) != nil {box_close(state.owner)}
}

BOX_STYLE_MAGIC :: 0x424f_5853

Box_Style :: struct {
	magic:    u32,
	color:    Color,
	shadows:  Shadows,
	borders:  Borders,
	image:    Image_Reference,
}

@(private)
Overlay_Paint_Style :: struct {
	id: u32,
	color: Gradient,
}

// Decode the marker without touching the caller's Clay userData.
@(private)
ui_overlay_paint :: proc(state: ^State, tint: RGBA, element_id: u32) -> ^Gradient {
	index := clay_paint_marker_index(tint, len(state.overlay_paints))
	if index < 0 {return nil}
	style := &state.overlay_paints[index]
	return style.id == element_id ? &style.color : nil
}

@(private)
Text_Paint_Style :: struct {
	id: u32,
	color: Gradient,
	paint: Paint_Color,
}

// Clay copies text and overlay colors into commands. Use an out-of-range
// marker to carry a typed table index without replacing application userData.
@(private)
clay_paint_marker :: proc(index: u32) -> RGBA {
	return {f32(index & 0xffff), f32(index >> 16), -1, 255}
}

@(private)
clay_paint_marker_index :: proc(color: RGBA, count: int) -> int {
	if color.b != -1 || color.a != 255 ||
	   !(color.r >= 0 && color.r <= 65535 && color.g >= 0 && color.g <= 65535) {return -1}
	low, high := u32(color.r), u32(color.g)
	index := low | (high << 16)
	if color.r != f32(low) || color.g != f32(high) || index == 0 || u64(index) > u64(count) {return -1}
	return int(index) - 1
}

Text_Span :: struct {
	first, last: int,
	font: Maybe(Font),
	font_size: u16,
	letter_spacing: Maybe(u16),
	color: Color,
}

Rich_Text_Config :: struct {
	font: Font,
	font_size, letter_spacing: u16,
	color: Color,
	wrap_width, line_height: f32,
	alignment: Text_Alignment,
}

@(private)
Rich_Text_Style :: struct {
	font: Font,
	font_size, letter_spacing: u16,
}

@(private)
Rich_Text_Range :: struct {
	first, last: int,
	style: Rich_Text_Style,
	color: Color,
}

@(private)
Rich_Text_Run :: struct {
	run: Text_Run,
	first: int,
	x, y: f32,
}

@(private)
RICH_TEXT_MAGIC :: 0x5249_4348

@(private)
Rich_Text :: struct {
	magic: u32,
	ranges: []Rich_Text_Range,
	runs: []Rich_Text_Run,
}

@(private)
rich_text_range :: proc(ranges: []Rich_Text_Range, offset: int) -> int {
	lo, hi := 0, len(ranges)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if ranges[mid].last <= offset {lo = mid + 1} else {hi = mid}
	}
	return min(lo, len(ranges) - 1)
}

@(private)
rich_text_shape :: proc(state: ^State, value: string, ranges: []Rich_Text_Range, first, last: int,
	runs: ^[dynamic]Rich_Text_Run = nil) -> (width, ascent, descent: f32, ok: bool) {
	allocator := scratch_allocator(&state.scratch)
	density := state.layout.pixel_density
	if first == last {
		style := ranges[rich_text_range(ranges, first)].style
		if state.headless && style.font == FONT_DEFAULT && state.fonts.font_default == FONT_DEFAULT {
			return 0, f32(style.font_size), 0, true
		}
		run, shaped := font_shape(&state.fonts, u16(style.font), style.font_size, density,
			f32(style.letter_spacing), "", allocator)
		return 0, run.ascent, max(run.height - run.ascent, 0), shaped
	}
	at := first
	index := rich_text_range(ranges, first)
	for at < last {
		style := ranges[index].style
		end := min(ranges[index].last, last)
		for end < last && ranges[index + 1].style == style {
			index += 1
			end = min(ranges[index].last, last)
		}
		if state.headless && style.font == FONT_DEFAULT && state.fonts.font_default == FONT_DEFAULT {
			ascent = max(ascent, f32(style.font_size))
		} else {
			run, shaped := font_shape(&state.fonts, u16(style.font), style.font_size, density,
				f32(style.letter_spacing), value[at:end], allocator)
			if !shaped {return width, ascent, descent, false}
			if runs != nil {
				if _, err := append(runs, Rich_Text_Run{run = run, first = at, x = width}); err != nil {
					return width, ascent, descent, false
				}
			}
			width += run.width
			ascent = max(ascent, run.ascent)
			descent = max(descent, run.height - run.ascent)
		}
		if end < last {width += f32(style.letter_spacing)}
		at = end
		index += 1
	}
	return width, ascent, descent, true
}

rich_text :: proc(value: string, spans: []Text_Span, config: Rich_Text_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	state := frame_submit_state(ui)
	if state == nil || state.layout.layout_failed || len(value) > int(max(i32)) || !utf8.valid_string(value) ||
	   math.is_nan(config.wrap_width) || math.is_inf(config.wrap_width) || config.wrap_width < 0 ||
	   math.is_nan(config.line_height) || math.is_inf(config.line_height) || config.line_height < 0 {return false}
	if value == "" {return len(spans) == 0}
	base := Rich_Text_Style{config.font, config.font_size == 0 ? 18 : config.font_size, config.letter_spacing}
	color := config.color
	if color == nil {color = theme_get(ui).color_text}
	allocator := scratch_allocator(&state.scratch)
	ranges: [dynamic]Rich_Text_Range
	ranges.allocator = allocator
	at := 0
	for span in spans {
		if span.first < at || span.last <= span.first || span.last > len(value) ||
		   (u8(value[span.first]) & 0xc0) == 0x80 ||
		   (span.last < len(value) && (u8(value[span.last]) & 0xc0) == 0x80) {return false}
		if at < span.first {
			if _, err := append(&ranges, Rich_Text_Range{at, span.first, base, color}); err != nil {return false}
		}
		style := Rich_Text_Style{span.font.? or_else base.font,
			span.font_size == 0 ? base.font_size : span.font_size, span.letter_spacing.? or_else base.letter_spacing}
		fill := span.color
		if fill == nil {fill = color}
		if _, err := append(&ranges, Rich_Text_Range{span.first, span.last, style, fill}); err != nil {return false}
		at = span.last
	}
	if at < len(value) {
		if _, err := append(&ranges, Rich_Text_Range{at, len(value), base, color}); err != nil {return false}
	}
	if len(ranges) > 1 {
		aligned: [dynamic]Rich_Text_Range
		aligned.allocator = allocator
		index, previous := 0, -1
		iterator := utf8.decode_grapheme_iterator_make(value)
		for grapheme, position in utf8.decode_grapheme_iterate(&iterator) {
			first, last := position.byte_index, position.byte_index + len(grapheme)
			for ranges[index].last <= first {index += 1}
			owner_index := index
			owner := ranges[index]
			for index + 1 < len(ranges) && ranges[index].last < last {
				index += 1
				if ranges[index].style != owner.style {return false}
			}
			if owner_index == previous {
				aligned[len(aligned) - 1].last = last
			} else {
				if _, err := append(&aligned, Rich_Text_Range{first, last, owner.style, owner.color}); err != nil {return false}
				previous = owner_index
			}
		}
		ranges = aligned
	}
	runs: [dynamic]Rich_Text_Run
	runs.allocator = allocator
	width, height: f32
	breaks: [dynamic]int
	breaks.allocator = allocator
	start := 0
	for start <= len(value) {
		end := start
		for end < len(value) && value[end] != '\n' && value[end] != '\r' {end += 1}
		if start == end || config.wrap_width == 0 {
			if _, err := append(&breaks, end); err != nil {return false}
		} else {
			iterator := utf8.decode_grapheme_iterator_make(value[start:end])
			for _, grapheme in utf8.decode_grapheme_iterate(&iterator) {
				offset := start + grapheme.byte_index
				if offset > start && value[offset - 1] == ' ' && value[offset] != ' ' {
					if _, err := append(&breaks, offset); err != nil {return false}
				}
			}
			if _, err := append(&breaks, end); err != nil {return false}
		}
		next := 0
		for next < len(breaks) {
			chosen := next
			if config.wrap_width > 0 {
				remaining := len(breaks) - next - 1
				for stride := min(1, remaining); stride > 0; stride = min(stride * 2, remaining) {
					index := next + stride
					w, _, _, ok := rich_text_shape(state, value, ranges[:], start, breaks[index])
					if !ok {return false}
					if w <= config.wrap_width {
						chosen = index
						if stride == remaining {break}
						continue
					}
					lo, hi := chosen, index
					for hi - lo > 1 {
						mid := lo + (hi - lo) / 2
						w, _, _, ok = rich_text_shape(state, value, ranges[:], start, breaks[mid])
						if !ok {return false}
						if w <= config.wrap_width {lo = mid} else {hi = mid}
					}
					chosen = lo
					break
				}
			}
			end_line := breaks[chosen]
			if chosen + 1 < len(breaks) {
				for end_line > start && value[end_line - 1] == ' ' {end_line -= 1}
			}
			first_run := len(runs)
			line_width, ascent, descent, ok := rich_text_shape(state, value, ranges[:], start, end_line, &runs)
			if !ok {return false}
			line_height := max(ascent + descent, config.line_height)
			left: f32
			if config.wrap_width > line_width {
				switch config.alignment {
				case .Left:
				case .Center: left = (config.wrap_width - line_width) * 0.5
				case .Right: left = config.wrap_width - line_width
				}
			}
			baseline := height + ascent + (line_height - ascent - descent) * 0.5
			for &placed in runs[first_run:] {placed.x += left; placed.y = baseline - placed.run.ascent}
			width = max(width, line_width)
			height += line_height
			next = chosen + 1
			start = breaks[chosen]
		}
		clear(&breaks)
		if end == len(value) {break}
		start = end + 1
		if value[end] == '\r' && start < len(value) && value[start] == '\n' {start += 1}
	}
	placed := new(Rich_Text, allocator)
	if placed == nil {return false}
	placed^ = {RICH_TEXT_MAGIC, ranges[:], runs[:]}
	if box_open_internal({width = max(width, config.wrap_width), height = height}, id, ui, placed) != nil {box_close(ui)}
	return !state.layout.layout_failed
}
