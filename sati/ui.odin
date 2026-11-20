package sati

import CLAY "../clay"
import "base:runtime"
import "core:mem"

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

MAX_SHADOWS :: 4
MAX_BORDERS :: 4

UI_CLIP_CAPACITY :: CLIP_CAPACITY
UI_BOX_DEPTH_MAX :: 256
UI_CLIP_DEPTH_MAX :: CLIP_DEPTH_MAX

UI_Clip :: struct {
	id:     CLAY.ElementId,
	parent: u32,
	depth:  u32,
	config: CLAY.ClipElementConfig,
	radius: CLAY.CornerRadius,
}

@(private)
ui_begin_frame :: proc(state: ^State) {
	assert(state.layout.ui_box_depth == 0, "ui: a box was not closed")
	assert(state.layout.ui_clip_current == 0)
	state.layout.ui_clip_count = 1
}

@(private)
ui_clip_point_inside :: proc(box: CLAY.BoundingBox,
	config: CLAY.ClipElementConfig, radius: CLAY.CornerRadius, pos: CLAY.Vector2) -> bool {
	return clip_contains_point({
		bounds = paint_bounds(box), radii = paint_radii(radius),
		axes = {config.horizontal, config.vertical},
	}, pos)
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
}

Element_Config :: struct {
	sizing:          Sizing,
	padding:         CLAY.Padding,
	childGap:        u16,
	childAlignment:  CLAY.ChildAlignment,
	layoutDirection: CLAY.LayoutDirection,

	backgroundColor: CLAY.Color,
	overlayColor:    CLAY.Color,
	cornerRadius:    CLAY.CornerRadius,
	aspectRatio:     CLAY.AspectRatioElementConfig,
	image:           CLAY.ImageElementConfig,
	floating:        CLAY.FloatingElementConfig,
	custom:          CLAY.CustomElementConfig,
	clip:            CLAY.ClipElementConfig,
	border:          CLAY.BorderElementConfig,
	transition:      CLAY.TransitionElementConfig,
	userData:        rawptr,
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

@(private)
clay_element :: proc(config: Element_Config) -> CLAY.ElementDeclaration {
	return {
		layout = {
			sizing          = clay_sizing(config.sizing),
			padding         = config.padding,
			childGap        = config.childGap,
			childAlignment  = config.childAlignment,
			layoutDirection = config.layoutDirection,
		},
		backgroundColor = config.backgroundColor,
		overlayColor    = config.overlayColor,
		cornerRadius    = config.cornerRadius,
		aspectRatio     = config.aspectRatio,
		image           = config.image,
		floating        = config.floating,
		custom          = config.custom,
		clip            = config.clip,
		border          = config.border,
		transition      = config.transition,
		userData        = config.userData,
	}
}

BOX_STYLE_MAGIC :: 0x424f_5853 

Box_Style :: struct {
	magic:    u32,
	fill:     CLAY.Color,
	gradient: Gradient,
	shadows:  Shadow_List,
	borders:  Border_List,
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
	state.layout.ui_box_clips[state.layout.ui_box_depth] = state.layout.ui_clip_current
	state.layout.ui_box_depth += 1
	if element.clip.horizontal || element.clip.vertical {
		assert(state.layout.ui_clip_count < UI_CLIP_CAPACITY, "ui: clip container limit exceeded")
		parent := state.layout.ui_clip_current
		depth := state.layout.ui_clips[parent].depth + 1
		assert(depth <= UI_CLIP_DEPTH_MAX, "ui: clip nesting limit exceeded")
		state.layout.ui_clip_current = state.layout.ui_clip_count
		state.layout.ui_clip_count += 1
		state.layout.ui_clips[state.layout.ui_clip_current] = {
			id = {id = CLAY.GetOpenElementId()}, parent = parent, depth = depth,
			config = element.clip,
		}

		if element.clip.horizontal && element.clip.vertical {
			state.layout.ui_clips[state.layout.ui_clip_current].radius = element.cornerRadius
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
box_close :: proc(ui: ^Context) {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.layout.ui_box_depth > 0, "ui: closing a box that was never opened")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	state.layout.ui_box_depth -= 1
	state.layout.ui_clip_current = state.layout.ui_box_clips[state.layout.ui_box_depth]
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



paint_color :: proc(color: CLAY.Color) -> Paint_Color {
    return {color.r, color.g, color.b, color.a}
}

paint_bounds :: proc(box: CLAY.BoundingBox) -> Paint_Bounds {
    return {box.x, box.y, box.width, box.height}
}

paint_radii :: proc(radius: CLAY.CornerRadius) -> [4]f32 {
    return {radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft}
}

ui_paint_command :: proc(box: CLAY.BoundingBox, radius: CLAY.CornerRadius,
    data: Paint_Data) -> Paint_Command {
    return {
        bounds = paint_bounds(box), radii = paint_radii(radius),
        data = data,
    }
}

ui_paint_box_shadows :: proc(frame: ^Paint_Source, style: ^Box_Style,
    box: CLAY.BoundingBox, radius: CLAY.CornerRadius, inset: bool) -> bool {
    for i := style.shadows.count - 1; i >= 0; i -= 1 {
        shadow := style.shadows.items[i]
        if shadow.inset != inset { continue }
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Shadow{
                color = paint_color(shadow.color), offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

ui_paint_box :: proc(frame: ^Paint_Source, cmd: CLAY.RenderCommand) -> bool {
    style := cast(^Box_Style)cmd.renderData.custom.customData
    if style == nil || style.magic != BOX_STYLE_MAGIC {
        log_warning("Paint: unknown custom style", "custom command ignored",
            "BOX_STYLE_MAGIC identifies Sati's box decoration")
        return true
    }
    box := cmd.boundingBox
    radius := cmd.renderData.custom.cornerRadius
    if !ui_paint_box_shadows(frame, style, box, radius, false) {
        return false
    }
    if style.gradient.kind == .Linear {
        if !paint_source_add(frame, ui_paint_command(box, radius, Paint_Gradient{
                start = paint_color(style.gradient.start),
                end = paint_color(style.gradient.end),
                angle_degrees = style.gradient.angle_degrees,
            })) { return false }
    } else if style.fill.a > 0 && box.width > 0 && box.height > 0 {
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Rect{fill = paint_color(style.fill)})) { return false }
    }
    if !ui_paint_box_shadows(frame, style, box, radius, true) {
        return false
    }
    for i in 0 ..< style.borders.count {
        ring := style.borders.items[i]
        if !paint_source_add(frame, ui_paint_command(box, radius,
            Paint_Border{
                inset = ring.inset,
                width = {
                    ring.width.left, ring.width.top, ring.width.right, ring.width.bottom,
                },
                color = paint_color(ring.color),
            })) {
            return false
        }
    }
    return true
}

layout_sync_fonts :: proc(ui: ^State) {
	if ui.layout.layout_font_version != ui.fonts.version {
		CLAY.ResetMeasureTextCache()
		ui.layout.layout_font_version = ui.fonts.version
	}
}

ui_resolve_clips :: proc(ui: ^State, clips: ^[CLIP_CAPACITY]Clip_Geometry) {
	clips[0] = {}
	for i: u32 = 1; i < ui.layout.ui_clip_count; i += 1 {
		clip := &ui.layout.ui_clips[i]
		data := CLAY.GetElementData(clip.id)
		clips[i] = {
			bounds = data.found ? paint_bounds(data.boundingBox) : Paint_Bounds{},
			radii = paint_radii(clip.radius), parent = clip.parent,
			axes = {clip.config.horizontal, clip.config.vertical},
		}
	}
}

// This is the only stage that translates Clay IDs and geometry into hit-test data.
ui_resolve_hits :: proc(ui: ^State) {
	scene := &ui.layout.hit_scene
	focus := &ui.interaction.focus
	scene.count = 0
	scene.clip_count = ui.layout.ui_clip_count
	ui_resolve_clips(ui, &scene.clips)
	for i: u32 = 0; i < focus.count; i += 1 {
		id := focus.candidates[i]
		data := CLAY.GetElementData({id = id.id})
		if !data.found { continue }
		scene.entries[scene.count] = {
			id = id, clip = ui.layout.focus_clips[i],
		}
		scene.count += 1
	}
}

focus_register :: proc(ui: ^State, id: CLAY.ElementId) {
	interaction_register(&ui.interaction, {id.id})
	for i: u32 = 0; i < ui.interaction.focus.count; i += 1 {
		if ui.interaction.focus.candidates[i].id == id.id {
			ui.layout.focus_clips[i] = ui.layout.ui_clip_current
			break
		}
	}
}

focus_candidate_under_pointer :: proc(ui: ^State, pos: CLAY.Vector2) -> CLAY.ElementId {
	// Only the Clay integration knows its floating/capture and pointer-over semantics.
	// Interaction receives the resulting ID, not this query or the layout tables.
	CLAY.SetPointerState(pos, ui.interaction.input.pointer.down)
	defer CLAY.SetPointerState(ui.interaction.input.pointer.pos, ui.interaction.input.pointer.down)
	over := CLAY.GetPointerOverIds()
	scene := &ui.layout.hit_scene
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		id := over.internalArray[i]
		for j: u32 = 0; j < scene.count; j += 1 {
			entry := &scene.entries[j]
			if entry.id.id != id.id { continue }
			clip := entry.clip
			inside := true
			for depth := 0; clip != 0 && depth < CLIP_DEPTH_MAX; depth += 1 {
				if clip >= scene.clip_count || !clip_contains_point(scene.clips[clip], pos) {
					inside = false
					break
				}
				clip = scene.clips[clip].parent
			}
			if inside && clip == 0 { return id }
		}
	}
	return {}
}

ui_resolve_pointer_targets :: proc(ui: ^State) {
	for i: u32 = 0; i < ui.interaction.input.event_count; i += 1 {
		event := &ui.interaction.input.events[i]
		if event.kind == .Pointer_Down || event.kind == .Pointer_Up {
			event.target = {focus_candidate_under_pointer(ui, event.pos).id}
		}
	}
	CLAY.SetPointerState(ui.interaction.input.pointer.pos, ui.interaction.input.pointer.down)
}

pointer_pressed :: proc(id: CLAY.ElementId, clicks: u8 = 1, ui: ^Context = nil) -> bool {
	return interaction_pressed(&get_state(ui).interaction, {id.id}, clicks)
}

pointer_clicked :: proc(id: CLAY.ElementId, clicks: u8 = 1, ui: ^Context = nil) -> bool {
	return interaction_clicked(&get_state(ui).interaction, {id.id}, clicks)
}

pointer_held :: proc(id: CLAY.ElementId, ui: ^Context = nil) -> bool {
	return interaction_held(&get_state(ui).interaction, {id.id})
}

pointer_hovered :: proc(id: CLAY.ElementId, ui: ^Context = nil) -> bool {
	return get_state(ui).interaction.focus.hovered.id == id.id
}

ui_paint_build :: proc(ui: ^State, commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	frame: ^Paint_Frame, viewport: ClipRect) -> bool {
	source := new(Paint_Source, mem.arena_allocator(&ui.scratch))
	if source == nil { return false }
	source.clip_count = ui.layout.ui_clip_count
	ui_resolve_clips(ui, &source.clips)
	for i in 0 ..< int(commands.length) {
		cmd := CLAY.RenderCommandArray_Get(commands, i32(i))^
		ok := true
		switch cmd.commandType {
		case .None:
		case .Rectangle:
			data := cmd.renderData.rectangle
			ok = paint_source_add(source, ui_paint_command(cmd.boundingBox, data.cornerRadius,
				Paint_Rect{fill = paint_color(data.backgroundColor)}))
		case .Border:
			data := cmd.renderData.border
			ok = paint_source_add(source, ui_paint_command(cmd.boundingBox, data.cornerRadius,
				Paint_Rect{
					border_color = paint_color(data.color),
					border_width = {f32(data.width.left), f32(data.width.top),
					                f32(data.width.right), f32(data.width.bottom)},
				}))
		case .Text:
			data := cmd.renderData.text
			value := string(data.stringContents.chars[:int(data.stringContents.length)])
			run, shaped := font_shape(&ui.fonts, data.fontId, data.fontSize, ui.layout.pixel_density,
				f32(data.letterSpacing), value, mem.arena_allocator(&ui.scratch))
			if !shaped { return false }
			ok = paint_source_add(source, ui_paint_command(cmd.boundingBox, {},
				Paint_Text{run = run, color = paint_color(data.textColor)}))
		case .Image:
			data := cmd.renderData.image
			ref := cast(^Image_Ref)data.imageData
			if ref != nil && ref.magic == IMAGE_REF_MAGIC {
				width, height := image_size(ref.image, ui.owner)
				ok = paint_source_add(source, ui_paint_command(cmd.boundingBox, data.cornerRadius,
					Paint_Image{
						handle = ref.image, uv = ui_image_uv(ref, width, height, cmd.boundingBox),
					}))
			}
		case .Custom:
			ok = ui_paint_box(source, cmd)
		case .ScissorStart:
			index: u32
			for j: u32 = 1; j < ui.layout.ui_clip_count; j += 1 {
				if ui.layout.ui_clips[j].id.id == cmd.id { index = j; break }
			}
			axes := Paint_Axes{cmd.renderData.clip.horizontal, cmd.renderData.clip.vertical}
			if !axes.horizontal && !axes.vertical { axes = {true, true} }
			ok = paint_source_scope(source, {
				kind = .Clip_Start, command = {bounds = paint_bounds(cmd.boundingBox)},
				clip_index = index, axes = axes,
			})
		case .ScissorEnd:
			ok = paint_source_scope(source, {kind = .Clip_End})
		case .OverlayColorStart:
			ok = paint_source_scope(source, {
				kind = .Overlay_Start, color = paint_color(cmd.renderData.overlayColor.color),
			})
		case .OverlayColorEnd:
			ok = paint_source_scope(source, {kind = .Overlay_End})
		}
		if !ok { return false }
	}
	return paint_build(source, frame, viewport)
}


Layout :: struct {
	clay: ^CLAY.Context,
	clay_memory: []u8,
	layout_failed: bool,
	layout_font_version: u64,
	pixel_density: f32,
	ui_clips: [UI_CLIP_CAPACITY]UI_Clip,
	ui_clip_count: u32,
	ui_clip_current: u32,
	ui_box_clips: [UI_BOX_DEPTH_MAX]u32,
	ui_box_depth: u32,
	hit_scene: Hit_Scene,
	focus_clips: [MAX_FOCUSABLES]u32,
}

Hit_Entry :: struct {
	id: Element_ID,
	clip: u32,
}

Hit_Scene :: struct {
	entries: [MAX_FOCUSABLES]Hit_Entry,
	count: u32,
	clips: [CLIP_CAPACITY]Clip_Geometry,
	clip_count: u32,
}
