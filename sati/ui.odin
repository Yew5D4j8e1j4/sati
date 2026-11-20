#+feature using-stmt
package sati

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import SDL_TTF "vendor:sdl3/ttf"

@(private)
font_pixel_size :: proc(using ui: ^State, font_size: u16) -> u16 {
	assert(font_size > 0, "font_pixel_size: font size must be positive")
	assert(pixel_density > 0, "font_pixel_size: pixel density must be positive")
	return max(u16(math.round(f32(font_size) * pixel_density)), 1)
}

@(private)
measure_text :: proc "c" (
	text      : CLAY.StringSlice,
	config    : ^CLAY.TextElementConfig,
	user_data : rawptr,
) -> CLAY.Dimensions {
	context = runtime.default_context()
	ui := cast(^State)user_data
	using ui

	entry, _ := font_resolve(ui, config.fontId)
	if entry == nil {
		gpu_report_unknown_font(ui, config.fontId)
		return {}
	}
	font := entry.font
	assert(config.fontSize > 0, "Clay: font size must be greater than zero")
	assert(pixel_density > 0, "Clay: pixel density must be positive")

	pixel_size := font_pixel_size(ui, config.fontSize)
	if !font_ensure_pixel_size(entry, pixel_size) {
		log_error(
			"SDL_ttf: failed to set the font size while measuring text",
			sdl_error(),
			"Clay receives a zero measurement, so this text is placed at zero height",
		)
		return {}
	}
	height := f32(SDL_TTF.GetFontHeight(font)) / pixel_density
	if text.length == 0 {
		return {0, height}
	}
	width, measured_height : c.int
	if !SDL_TTF.GetStringSize(font, text.chars, c.size_t(text.length), &width, &measured_height) {
		log_error(
			"SDL_ttf: failed to measure a text run",
			sdl_error(),
			"Clay receives zero width and height, so this text overlaps its neighbours",
		)
		return {}
	}
	character_count := 0
	for _ in string(text.chars[:int(text.length)]) {
		character_count += 1
	}
	spacing := f32(max(character_count - 1, 0)) * f32(config.letterSpacing)
	return {f32(width) / pixel_density + spacing, height}
}

MAX_SHADOWS :: 4
MAX_BORDERS :: 4

UI_CLIP_CAPACITY :: 128
UI_BOX_DEPTH_MAX :: 256
UI_CLIP_DEPTH_MAX :: 16

UI_Clip :: struct {
	id:     CLAY.ElementId,
	parent: u32,
	depth:  u32,
	config: CLAY.ClipElementConfig,
	radius: CLAY.CornerRadius,
}

@(private)
ui_begin_frame :: proc(using ui: ^State) {
	assert(ui_box_depth == 0, "ui: a box was not closed")
	assert(ui_clip_current == 0)
	ui_clip_count = 1
}

@(private)
ui_clip_contains :: proc(using ui: ^State, index: u32, pos: CLAY.Vector2) -> bool {
	assert(index < ui_clip_count)
	current := index
	for step: u32 = 0; current != 0 && step < UI_CLIP_DEPTH_MAX; step += 1 {
		clip := &ui_clips[current]
		data := CLAY.GetElementData(clip.id)
		if !data.found {
			return false
		}
		if !ui_clip_point_inside(data.boundingBox, clip.config, clip.radius, pos) {
			return false
		}
		current = clip.parent
	}
	assert(current == 0, "ui: corrupt clip ancestry")
	return true
}

@(private)
ui_clip_point_inside :: proc(
	box: CLAY.BoundingBox,
	config: CLAY.ClipElementConfig,
	radius: CLAY.CornerRadius,
	pos: CLAY.Vector2,
) -> bool {
	x := pos.x - box.x
	y := pos.y - box.y
	if config.horizontal && (x < 0 || x >= box.width) {
		return false
	}
	if config.vertical && (y < 0 || y >= box.height) {
		return false
	}
	if !config.horizontal || !config.vertical {
		return true
	}
	right := x >= box.width / 2
	bottom := y >= box.height / 2
	r := bottom ? radius.bottomLeft : radius.topLeft
	if right {
		r = bottom ? radius.bottomRight : radius.topRight
	}
	r = clamp(r, 0, min(box.width, box.height) / 2)
	dx := max(r - (right ? box.width - x : x), 0)
	dy := max(r - (bottom ? box.height - y : y), 0)
	return dx * dx + dy * dy <= r * r
}

Shadow :: struct {
	color:  CLAY.Color,
	offset: [2]f32, 
	blur:   f32, 
	spread: f32, 

	inset:  bool,
}

Shadow_List :: struct {
	items: [MAX_SHADOWS]Shadow,
	count: int,
}

shadows :: proc(items: ..Shadow) -> Shadow_List {
	out: Shadow_List
	out.count = min(len(items), MAX_SHADOWS)
	for i in 0 ..< out.count {
		out.items[i] = items[i]
	}
	return out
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

linear_gradient :: proc(start, end: CLAY.Color, angle_degrees: f32) -> Gradient {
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
	width: Border_Width,
	color: CLAY.Color,
}

Border_List :: struct {
	items: [MAX_BORDERS]Border,
	count: int,
}

borders :: proc(items: ..Border) -> Border_List {
	out: Border_List
	out.count = min(len(items), MAX_BORDERS)
	for i in 0 ..< out.count {
		out.items[i] = items[i]
	}
	return out
}

Image_Fit :: enum u8 {
	Stretch, 
	Cover,   
}

IMAGE_REF_MAGIC :: 0x494d_4752 

Image_Ref :: struct {
	magic: u32,
	image: rawptr,
	fit:   Image_Fit,
	focus: CLAY.Vector2, 
	zoom:  f32,          
	uv:    [4]f32,
}

Box_Config :: struct {
	using element: CLAY.ElementDeclaration,
	gradient:      Gradient,
	borders:       Border_List,
	shadows:       Shadow_List,

	image_fit:   Image_Fit,
	image_focus: CLAY.Vector2,
	image_zoom:  f32,
}

BOX_STYLE_MAGIC :: 0x424f_5853 

Box_Style :: struct {
	magic:    u32,
	fill:     CLAY.Color,
	gradient: Gradient,
	shadows:  Shadow_List,
	borders:  Border_List,
}

@(deferred_out = box_end)
box_auto_id :: proc(config: Box_Config, ui: ^Context = nil) -> ^Context {
	return box_begin(ui, config, {})
}

@(deferred_out = box_end)
box_with_id :: proc(config: Box_Config, id: CLAY.ElementId,
	ui: ^Context = nil) -> ^Context {
	return box_begin(ui, config, id)
}

box :: proc {
	box_auto_id,
	box_with_id,
}

@(private)
box_begin :: proc(ui: ^Context, config: Box_Config, id: CLAY.ElementId) -> ^Context {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	if id.id == 0 {
		CLAY.OpenElement()
	} else {
		CLAY.OpenElementWithId(id)
	}
	element := config.element

	assert(state.ui_box_depth < UI_BOX_DEPTH_MAX, "ui: box nesting limit exceeded")
	state.ui_box_clips[state.ui_box_depth] = state.ui_clip_current
	state.ui_box_depth += 1
	if element.clip.horizontal || element.clip.vertical {
		assert(state.ui_clip_count < UI_CLIP_CAPACITY, "ui: clip container limit exceeded")
		parent := state.ui_clip_current
		depth := state.ui_clips[parent].depth + 1
		assert(depth <= UI_CLIP_DEPTH_MAX, "ui: clip nesting limit exceeded")
		state.ui_clip_current = state.ui_clip_count
		state.ui_clip_count += 1
		state.ui_clips[state.ui_clip_current] = {
			id = {id = CLAY.GetOpenElementId()}, parent = parent, depth = depth,
			config = element.clip,
		}

		if element.clip.horizontal && element.clip.vertical {
			state.ui_clips[state.ui_clip_current].radius = element.cornerRadius
		}
	}
	if element.image.imageData != nil {
		ref := new(Image_Ref, mem.arena_allocator(&state.scratch))
		assert(ref != nil, "Sati frame scratch exhausted")
		ref^ = {
			magic = IMAGE_REF_MAGIC,
			image = element.image.imageData,
			fit = config.image_fit,
			focus = config.image_focus,
			zoom = max(config.image_zoom, 1),
		}
		element.image.imageData = ref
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
box_end :: proc(ui: ^Context) {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.ui_box_depth > 0, "ui: closing a box that was never opened")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	state.ui_box_depth -= 1
	state.ui_clip_current = state.ui_box_clips[state.ui_box_depth]
	CLAY.CloseElement()
}

@(private)
ui_image_uv :: proc(ref: ^Image_Ref, width, height: f32,
    box: CLAY.BoundingBox) -> [4]f32 {
    if ref.fit != .Cover || width <= 0 || height <= 0 ||
       box.width <= 0 || box.height <= 0 {
        return {0, 0, 1, 1}
    }
    scale := max(box.width / width, box.height / height)
    zoom := max(ref.zoom, 1)
    crop_w := min(box.width / (scale * zoom), width)
    crop_h := min(box.height / (scale * zoom), height)
    left := clamp(ref.focus.x, 0, 1) * (width - crop_w)
    top := clamp(ref.focus.y, 0, 1) * (height - crop_h)
    return {left / width, top / height, (left + crop_w) / width, (top + crop_h) / height}
}

@(private)
ui_prepare_images :: proc(ui: ^State, source: ^CLAY.ClayArray(CLAY.RenderCommand)) {
    for i in 0 ..< int(source.length) {
        cmd := CLAY.RenderCommandArray_Get(source, i32(i))^
        if cmd.commandType != .Image { continue }
        ref := cast(^Image_Ref)cmd.renderData.image.imageData
        if ref == nil || ref.magic != IMAGE_REF_MAGIC { continue }
        w, h := image_size(ref.image, ui.owner)
        ref.uv = ui_image_uv(ref, w, h, cmd.boundingBox)
    }
}

@(private)
ui_paint_build :: proc(ui: ^State, source: ^CLAY.ClayArray(CLAY.RenderCommand),
    frame: ^Paint_Frame, viewport: ClipRect) -> bool {
    ui_prepare_images(ui, source)
    return paint_build(ui, source, frame, viewport)
}
