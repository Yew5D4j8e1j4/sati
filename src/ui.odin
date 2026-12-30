package sati

import render "renderer"
import plat "platform"
import "core:math"
import "core:slice"
import "core:strings"
import "core:hash"
import "core:mem"
import "core:time"
import "core:unicode/utf8"
import layout_engine "layout"

RGBA :: render.RGBA
Transform_2D :: render.Transform_2D
Transform_3D :: render.Transform_3D
Blend_Mode :: render.Blend_Mode
Color_Filter :: render.Color_Filter
Color :: union {
	RGBA,
	Gradient,
}

srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 {return encoded / 12.92}
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

rgba8 :: proc(r, g, b: u8, a: u8 = 255) -> RGBA {
	return {f32(r) / 255.0, f32(g) / 255.0, f32(b) / 255.0, f32(a) / 255.0}
}

color_hex :: proc(rgb: u32, a: f32 = 1.0) -> RGBA {
	return {
		f32((rgb >> 16) & 0xFF) / 255.0,
		f32((rgb >> 8) & 0xFF) / 255.0,
		f32(rgb & 0xFF) / 255.0,
		clamp(a, 0, 1),
	}
}

@(private)
validate_rgba :: proc(color: RGBA) -> bool {
	for value in color {if !(0 <= value && value <= 1) {return false}}
	return true
}

@(private)
validate_color :: proc(color: Color) -> bool {
	switch value in color {
	case RGBA:
		return validate_rgba(value)
	case Gradient:
		if value.kind == .None {return true}
		if (value.kind != .Linear && value.kind != .Radial && value.kind != .Sweep) ||
		   value.count < 2 ||
		   value.count > GRADIENT_STOP_MAX ||
		   math.is_nan(value.angle_degrees) ||
		   math.is_inf(value.angle_degrees) {return false}
		previous := f32(0)
		for i in 0 ..< int(value.count) {
			stop := value.stops[i]
			if !(stop.offset >= previous && stop.offset <= 1) ||
			   !validate_rgba(stop.color) {return false}
			previous = stop.offset
		}
	}
	return true
}

Bounds         :: layout_engine.Bounds
Axis_Sizing    :: layout_engine.Axis_Sizing
Axis_Alignment :: layout_engine.Axis_Alignment
Alignment      :: layout_engine.Alignment

Insets :: render.Insets
Corner_Radius :: render.Corner_Radius

insets :: proc(value: f32) -> Insets {
	return {value, value, value, value}
}

corners :: proc(value: f32) -> Corner_Radius {
	return {value, value, value, value}
}

Layout_Direction :: enum {LeftToRight, TopToBottom}

Clip_Config :: struct {
	horizontal, vertical: bool,
}

Overscroll_Mode :: enum u8 {
	None,
	Elastic, // Rubber-band translation at touch scroll boundary
	Stretch, // Android 12+ / Compose GPU stretch-scale overscroll at scroll boundary
}

Scroll_Config :: struct {
	horizontal, vertical: bool,
	child_offset:         [2]f32,
	scroll_handoff:       bool,
	elastic:              bool, // Rubber-band at a touch scroll boundary (shorthand for overscroll = .Elastic).
	overscroll:           Overscroll_Mode,
	nested:               Nested_Scroll_Connection,
}

Floating_Anchor :: enum {None, Parent, Viewport, Element}
Floating_Config :: struct {
	anchor:                           Floating_Anchor,
	target:                           ID,
	target_alignment, self_alignment: Alignment,
	offset, expand:                   [2]f32,
	z_index:                          i16,
	inherit_clip:                     bool,
	clamp_to_viewport:                bool,
	flip_on_overflow:                 bool,
}

Sizing :: struct {
	width, height: Axis_Sizing,
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fit, min = min, max = max}
}

grow :: proc(min: f32 = 0, max: f32 = 0, weight: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Grow, min = min, max = max, value = weight}
}

fixed :: proc(size: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Fixed, value = size}
}

percent :: proc(fraction: f32) -> Axis_Sizing {
	return Axis_Sizing{mode = .Percent, value = fraction}
}

intrinsic_min :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Intrinsic_Min, min = min, max = max}
}

intrinsic_max :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing {
	return Axis_Sizing{mode = .Intrinsic_Max, min = min, max = max}
}

Text_Wrap_Mode :: enum {Words, Newlines, None}
Text_Alignment :: enum {Left, Center, Right}

Inline_Embed :: struct {
	id:       ID,
	width:    f32,
	height:   f32,
	baseline: f32,
}

Text_Config :: struct {
	color:          Color,
	font:           Font,
	font_size:      u16,
	auto_size_min:  u16, // When > 0 and < font_size, binary-searches font_size down to fit bounded container.
	letter_spacing: u16,
	line_height:    u16,
	wrap_mode:      Text_Wrap_Mode,
	alignment:      Text_Alignment,
	ellipsis:       bool,
	unscaled_text:  bool, // Use logical units rather than the user's text size.
	right_to_left:  bool,
	inline_embeds:  []Inline_Embed, // Positions for '\uFFFC' object replacement characters in text.
}

Window_Hit_Region :: plat.Window_Hit_Region

Window_Resize_Edge :: enum {
	Top_Left, Top, Top_Right, Right, Bottom_Right, Bottom, Bottom_Left, Left,
}

Grid_Track_Mode :: layout_engine.Grid_Track_Mode
Grid_Track      :: layout_engine.Grid_Track

Box_Style :: struct {
	using sizing:     Sizing,

	padding:          Insets,
	child_gap:        f32,
	alignment:        Alignment,
	layout_direction: Layout_Direction,
	shrink:           Clip_Config, // Explicit min-size: 0 shrink permission per axis (also automatic when clipped).

	color:            Color,
	corner_radius:    Corner_Radius,
	aspect_ratio:     f32,

	clip:             Clip_Config,
}

Box_Config :: struct {
	using style: Box_Style,
	border:      Border,
	shadow:      Shadow,
	scroll:      Scroll_Config,
}

Rich_Box_Config :: struct {
	using style:     Box_Style,
	border:          []Border,
	shadow:          []Shadow,
	scroll:          Scroll_Config,

	cross_gap:       f32, // Row gap for flex_wrap or 2D grid (defaults to child_gap when 0).
	flex_wrap:       bool,
	grid_columns:    u8,
	grid_tracks:     [layout_engine.GRID_MAX_COLUMNS]Grid_Track,

	overlay_color:   Color,
	opacity:         Maybe(f32),
	blur:            f32,
	backdrop_blur:   f32,
	transform:       Transform_2D,
	blend_mode:      Blend_Mode,
	color_filter:    Color_Filter,
	mask_gradient:   Maybe(Gradient),
	clip_path:       []Path_Verb,
	clip_path_rule:  Path_Fill_Rule,
	shader:          Shader_Handle,
	shader_uniforms: [16]f32,

	image:           Image_Handle,
	image_fit:       Image_Fit,
	image_focus:     [2]f32,
	image_zoom:      f32,

	floating:        Floating_Config,
	sticky_top:      Maybe(f32), // Pin vertically at this offset from nearest scrollable ancestor's top edge.
	consume_pointer: bool,
	capture_only:    bool, // Laid out for offscreen capture (e.g. compositor drag icon) without painting into the main window.
}

Layer_Box_Config :: struct {
	using box:  Rich_Box_Config,
	live:       bool,
	invalidate: bool,
	opaque:     bool,
}

DEFAULT_LAYER_BOX :: Layer_Box_Config{
	live = true,
}

Layer_Scope :: struct {
	opened:          bool,
	render_children: bool,
}

@(private)
Element_Layer :: struct {
	key:        u64,
	live:       bool,
	opacity:    f32,
	invalidate: bool,
	opaque:     bool,
	cached_hit: bool,
}

@(private)
Layer_Cache_Meta :: struct {
	width_px, height_px: u32,
	valid:               bool,
}

@(deferred_in_out = layer_box_end)
layer_box :: proc(config: Layer_Box_Config = DEFAULT_LAYER_BOX, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_layer_box(config, id, ctx).render_children
}

@(private)
layer_box_end :: proc(_: Layer_Box_Config, _: ID, ctx: ^Context, render_children: bool) {
	if render_children {close_element(get_context_state(ctx))}
}

open_layer_box :: proc(config: Layer_Box_Config = DEFAULT_LAYER_BOX, id: ID = {}, ctx: ^Context = nil) -> Layer_Scope {
	state := get_context_state(ctx)
	element := open_element(state, id)
	if element.id == 0 {return {}}

	prev, has_prev := previous_bounds(element, ctx)
	density := state.layout.pixel_density > 0 ? state.layout.pixel_density : f32(1)
	w_px := u32(math.ceil(max(prev.width, 0) * density))
	h_px := u32(math.ceil(max(prev.height, 0) * density))

	cached_hit := false
	if config.live {
		if !configure_open_rich_box(state, config.box) {
			close_element(state)
			return {}
		}
		return {opened = true, render_children = true}
	}
	if !config.invalidate && has_prev && w_px > 0 && h_px > 0 {
		if state.headless {
			if meta, _ := element_state(Layer_Cache_Meta, element, ctx); meta != nil {
				cached_hit = meta.valid && meta.width_px == w_px && meta.height_px == h_px
			}
		}
	}

	style := config.box
	opacity := clamp(style.opacity.? or_else f32(1), 0, 1)
	style.opacity = nil
	if cached_hit {
		if style.width.mode == .Fit {style.width = fixed(prev.width)}
		if style.height.mode == .Fit {style.height = fixed(prev.height)}
	}
	if !configure_open_rich_box(state, style) {
		close_element(state)
		return {}
	}
	if u64(len(state.layout.building.layers)) >= u64(max(u32)) {
		close_element(state)
		layout_submit_failed(state, "layer count exceeds representation")
		return {}
	}
	if _, err := append(&state.layout.building.layers, Element_Layer{
		key        = element.id,
		live       = config.live,
		opacity    = opacity,
		invalidate = config.invalidate,
		opaque     = config.opaque,
		cached_hit = cached_hit,
	}); err != nil {
		close_element(state)
		layout_submit_failed(state, "could not allocate layer metadata")
		return {}
	}
	elem_idx := state.layout.open
	state.layout.building.elements[elem_idx].layer_index = u32(len(state.layout.building.layers))
	if cached_hit {
		close_element(state)
		return {opened = false, render_children = false}
	}
	return {opened = true, render_children = true}
}

close_layer_box :: proc(scope: Layer_Scope, ctx: ^Context = nil) {
	if scope.opened {close_element(get_context_state(ctx))}
}

@(deferred_in_out = box_end)
box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_box(config, id, ctx)
}

open_box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if open_element(state, id).id == 0 {return false}
	if !configure_open_box(state, config) {
		close_element(state)
		return false
	}
	return true
}

@(private)
box_end :: proc(_: Box_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_box(ctx)}
}

@(deferred_in_out = rich_box_end)
rich_box :: proc(config: Rich_Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	return open_rich_box(config, id, ctx)
}

open_rich_box :: proc(config: Rich_Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if open_element(state, id).id == 0 {return false}
	if !configure_open_rich_box(state, config) {
		close_element(state)
		return false
	}
	return true
}

@(private)
rich_box_end :: proc(_: Rich_Box_Config, _: ID, ctx: ^Context, opened: bool) {
	if opened {close_box(ctx)}
}

close_box :: proc(ctx: ^Context = nil) {
	close_element(get_context_state(ctx))
}

// Declares a capture-only floating subtree (e.g. a multi-item drag preview grid)
// that participates in layout and can be captured via start_external_drag(icon_element=id)
// without painting into the main window.
@(deferred_in_out = drag_icon_box_end)
drag_icon_box :: proc(id: ID, config: Rich_Box_Config = {}, ctx: ^Context = nil) -> bool {
	cfg := config
	cfg.capture_only = true
	if cfg.floating.anchor == .None {
		cfg.floating.anchor = .Viewport
		cfg.floating.inherit_clip = false
	}
	return open_rich_box(cfg, id, ctx)
}

@(private)
drag_icon_box_end :: proc(_: ID, _: Rich_Box_Config, ctx: ^Context, opened: bool) {
	if opened {close_box(ctx)}
}

configure_box :: proc(config: Box_Config, ctx: ^Context = nil) -> bool {
	return configure_open_box(get_context_state(ctx), config)
}

configure_rich_box :: proc(config: Rich_Box_Config, ctx: ^Context = nil) -> bool {
	return configure_open_rich_box(get_context_state(ctx), config)
}

window_drag_region :: proc(ctx: ^Context = nil) {
	mark_window_hit_region(.Draggable, ctx)
}

window_resize_region :: proc(edge: Window_Resize_Edge, ctx: ^Context = nil) {
	regions := [Window_Resize_Edge]Window_Hit_Region {
		.Top_Left     = .Resize_Top_Left,
		.Top          = .Resize_Top,
		.Top_Right    = .Resize_Top_Right,
		.Right        = .Resize_Right,
		.Bottom_Right = .Resize_Bottom_Right,
		.Bottom       = .Resize_Bottom,
		.Bottom_Left  = .Resize_Bottom_Left,
		.Left         = .Resize_Left,
	}
	mark_window_hit_region(regions[edge], ctx)
}

@(private)
mark_window_hit_region :: proc(region: Window_Hit_Region, ctx: ^Context) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.open == 0 {return}
	frame := &state.layout
	frame.building.elements[frame.open].window_hit_region = region
	frame.building.has_window_hit_regions = true
}

@(private)
configure_open_box_base :: proc(state: ^State, config: Box_Style, border: []Border, scroll: Scroll_Config) -> bool {
	frame := &state.layout
	index := frame.open
	width, height := config.width, config.height
	if (width.mode == .Percent && width.value > 1) || (height.mode == .Percent && height.value > 1) {
		layout_submit_failed(state, "percent sizing exceeds 1")
		return false
	}
	padding := config.padding
	element := &frame.building.elements[index]
	node := &element.rules
	node.sizing = {.X = width, .Y = height}
	node.start = {.X = padding.left, .Y = padding.top}
	node.end = {.X = padding.right, .Y = padding.bottom}
	node.gap = config.child_gap
	node.direction = config.layout_direction == .TopToBottom ? .Y : .X
	node.alignment = config.alignment
	node.aspect_ratio = config.aspect_ratio
	element.clip_axes = {config.clip.horizontal || scroll.horizontal, config.clip.vertical || scroll.vertical}
	if scroll.horizontal {node.overflow += {.X}}
	if scroll.vertical {node.overflow += {.Y}}
	if config.clip.horizontal || config.shrink.horizontal {node.shrink += {.X}}
	if config.clip.vertical || config.shrink.vertical {node.shrink += {.Y}}
	element.radii = config.corner_radius
	if scroll.scroll_handoff {element.flags += {.Scroll_Handoff}}
	if scroll.elastic || scroll.overscroll == .Elastic || scroll.overscroll == .Stretch {
		element.flags += {.Scroll_Elastic}
	}
	if scroll.overscroll == .Stretch {
		element.flags += {.Scroll_Stretch}
	}
	if scroll.nested.consume != nil {
		ex, ok := element_extras_or_add(&frame.building, element)
		if !ok {layout_submit_failed(state, "could not allocate element extras"); return false}
		ex.nested_scroll = scroll.nested
	}
	offset := scroll.child_offset
	if node.overflow != {} {
		if previous_index := frame.completed.indices[element.id]; previous_index != 0 {
			previous := frame.completed.elements[previous_index].scroll
			if previous.found {offset = -previous.offset}
		}
	}
	node.child_offset = {.X = offset.x, .Y = offset.y}
	if len(border) != 0 {
		if !frame_set_element_borders(&frame.building, element, border) {
			layout_submit_failed(state, "could not store box borders")
			return false
		}
	}
	switch c in config.color {
	case RGBA:
		element.solid_color = c
		element.flags += {.Has_Solid_Color}
	case Gradient:
		ex, ok := element_extras_or_add(&frame.building, element)
		if !ok {layout_submit_failed(state, "could not allocate element extras"); return false}
		ex.gradient_color = c
	}
	return true
}

@(private)
configure_open_box :: proc(state: ^State, config: Box_Config) -> bool {
	borders: []Border
	border_arr: [1]Border
	if config.border != {} {
		border_arr[0] = config.border
		borders = border_arr[:]
	}
	if !configure_open_box_base(state, config.style, borders, config.scroll) {return false}
	if config.shadow != {} {
		frame := &state.layout
		element := &frame.building.elements[frame.open]
		shadow_arr := [1]Shadow{config.shadow}
		if !frame_set_element_shadows(&frame.building, element, shadow_arr[:]) {
			layout_submit_failed(state, "could not store box shadow")
			return false
		}
	} else {
		element := &state.layout.building.elements[state.layout.open]
		if .Has_Solid_Color not_in element.flags &&
		   element.border_count == 0 &&
		   element.clip_axes == {} &&
		   element.extras_index == 0 &&
		   element.layer_index == 0 &&
		   element.text == nil {
			element.flags += {.Non_Visual}
		}
	}
	return true
}

@(private)
configure_open_rich_box :: proc(state: ^State, config: Rich_Box_Config) -> bool {
	if !configure_open_box_base(state, config.style, config.border, config.scroll) {return false}
	frame := &state.layout
	index := frame.open
	element := &frame.building.elements[index]
	node := &element.rules
	allocator := scratch_allocator(state.layout.building.scratch)

	node.cross_gap = config.cross_gap
	node.wrap = config.flex_wrap
	node.grid_columns = config.grid_columns
	if config.grid_columns > 0 {
		has_custom_tracks := false
		for c in 0 ..< min(int(config.grid_columns), layout_engine.GRID_MAX_COLUMNS) {
			if config.grid_tracks[c] != {} {has_custom_tracks = true; break}
		}
		if has_custom_tracks {
			n_tracks := min(int(config.grid_columns), layout_engine.GRID_MAX_COLUMNS)
			tracks := config.grid_tracks
			cloned_tracks, err := slice.clone(tracks[:n_tracks], allocator)
			if err != nil {layout_submit_failed(state, "could not copy grid tracks"); return false}
			node.grid_tracks = cloned_tracks
		}
	}
	if config.consume_pointer {element.flags += {.Pointer_Blocker}}
	if config.capture_only {element.flags += {.Capture_Only}}

	floating := config.floating
	if floating.anchor != .None {
		target := element.parent
		switch floating.anchor {
		case .Viewport: target = 0
		case .Element:
			target = frame_lookup(&frame.building, element.parent, floating.target)
			if floating.target == nil || target == 0 || target >= index {
				layout_submit_failed(state, "a floating box must attach to an element declared before it")
				return false
			}
		case .None, .Parent:
		}
		node.attachment = layout_engine.Attachment{
			active = true,
			target = target,
			target_alignment = floating.target_alignment,
			node_alignment = floating.self_alignment,
			offset = {.X = floating.offset.x, .Y = floating.offset.y},
			clamp_to_viewport = floating.clamp_to_viewport,
			flip_on_overflow = floating.flip_on_overflow,
		}
		ex, ok := element_extras_or_add(&frame.building, element)
		if !ok {layout_submit_failed(state, "could not allocate element extras"); return false}
		ex.floating = {
			expand = floating.expand,
			z_index = floating.z_index,
			inherit_clip = floating.inherit_clip,
		}
	}
	node.sticky_top = config.sticky_top
	if len(config.shadow) != 0 {
		if !frame_set_element_shadows(&frame.building, element, config.shadow) {
			layout_submit_failed(state, "could not store box shadows")
			return false
		}
	}
	blur_v := is_finite_f32(config.blur) && config.blur > 0 ? config.blur : 0
	bblur_v := is_finite_f32(config.backdrop_blur) && config.backdrop_blur > 0 ? config.backdrop_blur : 0
	has_opacity := config.opacity != nil
	has_xf := render.transform_is_active(config.transform)
	has_fx := config.blend_mode != .Normal || render.color_filter_is_active(config.color_filter) || config.mask_gradient != nil || len(config.clip_path) > 0 || config.shader != INVALID_SHADER_HANDLE
	if config.overlay_color != nil || has_opacity || blur_v > 0 || bblur_v > 0 || has_xf || has_fx || config.image != INVALID_IMAGE_HANDLE {
		ex, ok := element_extras_or_add(&frame.building, element)
		if !ok {layout_submit_failed(state, "could not allocate element extras"); return false}
		ex.overlay_color = config.overlay_color
		if val, has := config.opacity.?; has {
			ex.opacity = clamp(val, 0, 1)
		}
		ex.blur = blur_v
		ex.backdrop_blur = bblur_v
		ex.transform = config.transform
		ex.blend_mode = config.blend_mode
		ex.color_filter = config.color_filter
		ex.mask_gradient = config.mask_gradient
		if len(config.clip_path) > 0 {
			cp, cp_err := slice_clone_path_verbs(state, config.clip_path)
			if cp_err != nil {layout_submit_failed(state, "could not copy clip_path"); return false}
			ex.clip_path = cp
			ex.clip_path_rule = config.clip_path_rule
		}
		ex.image = config.image
		ex.image_fit = config.image_fit
		ex.image_focus = config.image_focus
		ex.image_zoom = config.image_zoom
		ex.shader = config.shader
		ex.shader_uniforms = config.shader_uniforms
	}
	return true
}

@(private)
layout_submit_failed :: proc(state: ^State, cause: string) {
	state.layout.layout_failed = true
	log_error("Sati: layout submission failed", cause, "frame rejected")
}

text :: proc(value: string, config: Text_Config = {}, ctx: ^Context = nil) {
	_ = add_text(value, config, ctx)
}

@(private)
add_text :: proc(value: string, config: Text_Config, ctx: ^Context, ellipsis := false) -> int {
	if value == "" {return 0}
	state := get_context_state(ctx)
	index := add_element(state, nil)
	if index == 0 {return 0}
	allocator := scratch_allocator(state.layout.building.scratch)
	text := new(Frame_Text, allocator)
	if text == nil {layout_submit_failed(state, "could not allocate text"); return 0}
	owned, err := strings.clone(value, allocator)
	if err != nil {layout_submit_failed(state, "could not copy text"); return 0}
	text^ = {state = state, value = owned, config = config, ellipsis = ellipsis || config.ellipsis}
	if text.config.color == nil {
		if pal := get_palette_ptr(state); pal != nil {
			text.config.color = pal.color_text
		}
	}
	if text.config.font_size == 0 {text.config.font_size = 18}
	if !config.unscaled_text {
		text.config.font_size = scaled_text_size(text.config.font_size, ctx)
		text.config.line_height = scaled_text_size(text.config.line_height, ctx)
	}
	intrinsic, shaped := frame_text_intrinsic(text)
	if !shaped {layout_submit_failed(state, "text measurement failed"); return 0}
	element := &state.layout.building.elements[index]
	element.text = text
	element.rules.intrinsic = intrinsic
	if text.config.auto_size_min > 0 {
		element.rules.shrink = {.X, .Y}
	}
	if state.selection_scope.open {
		selection_scope_register_item(state, Element_ID{element.id}, owned, index)
	}
	return index
}

Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

Gradient_Kind :: render.Gradient_Kind

GRADIENT_STOP_MAX :: render.GRADIENT_STOP_MAX

Gradient_Stop :: struct {
	color:  Color,
	offset: f32,
}

Gradient_Color_Stop :: render.Gradient_Color_Stop

Gradient :: render.Gradient

linear_gradient :: proc {
	gradient_linear_solids,
	gradient_linear_colors,
	gradient_linear_stops,
}

radial_gradient :: proc {
	gradient_radial_solids,
	gradient_radial_colors,
	gradient_radial_stops,
}

sweep_gradient :: proc {
	gradient_sweep_solids,
	gradient_sweep_colors,
	gradient_sweep_stops,
}

@(private)
gradient_sweep_solids :: proc(start, end: RGBA, angle_degrees: f32 = 0) -> Gradient {
	return gradient_sweep_colors(start, end, angle_degrees)
}

@(private)
gradient_sweep_colors :: proc(start, end: Color, angle_degrees: f32 = 0) -> Gradient {
	return gradient_sweep_stops(
		angle_degrees,
		{color = start, offset = 0},
		{color = end, offset = 1},
	)
}

@(private)
gradient_sweep_stops :: proc(angle_degrees: f32 = 0, stops: ..Gradient_Stop) -> Gradient {
	g := gradient_linear_stops(angle_degrees, ..stops)
	g.kind = .Sweep
	return g
}

@(private)
gradient_radial_solids :: proc(inner, outer: RGBA) -> Gradient {
	return gradient_radial_colors(inner, outer)
}

@(private)
gradient_radial_colors :: proc(inner, outer: Color) -> Gradient {
	return gradient_radial_stops(
		{color = inner, offset = 0},
		{color = outer, offset = 1},
	)
}

@(private)
gradient_radial_stops :: proc(stops: ..Gradient_Stop) -> Gradient {
	g := gradient_linear_stops(0, ..stops)
	g.kind = .Radial
	return g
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

@(private)
gradient_linear_stops :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient {
	if !(2 <= len(stops) && len(stops) <= GRADIENT_STOP_MAX) ||
	   math.is_nan(angle_degrees) ||
	   math.is_inf(angle_degrees) {
		log_error("Sati: invalid gradient", "invalid stop count or angle", "")
		return {kind = .Linear}
	}
	result := Gradient {
		kind          = .Linear,
		count         = u8(len(stops)),
		angle_degrees = angle_degrees,
	}
	for stop, index in stops {
		solid, ok := stop.color.(RGBA)
		if !ok || !(0 <= stop.offset && stop.offset <= 1) || !validate_rgba(solid) {
			log_error(
				"Sati: invalid gradient stop",
				"expected finite RGBA and an offset in 0..1",
				"",
			)
			return {kind = .Linear}
		}
		result.stops[index] = {
			color  = solid,
			offset = stop.offset,
		}
	}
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

Border :: struct {
	inset: f32,
	width: Insets,
	color: Color,
}

Shape_Space :: enum u8 {
	Local,
	Normalized,
}

Shape_Direction :: enum u8 {
	Up,
	Down,
	Left,
	Right,
}

Shape_Combine_Op :: render.Shape_Combine_Op

@(private)
Shape_Line :: struct {
	a, b:          [2]f32,
	color:         Color,
	thickness:     f32,
	round_cap:     bool,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

@(private)
Shape_Polyline :: struct {
	points:    [][2]f32,
	color:     Color,
	thickness: f32,
	space:     Shape_Space,
}

@(private)
Shape_Triangle :: struct {
	p0, p1, p2:    [2]f32,
	color:         Color,
	stroke_width:  f32,
	corner_radius: f32,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

@(private)
Shape_Arc :: struct {
	center:                   [2]f32,
	radius:                   f32,
	start_angle, sweep_angle: f32,
	color:                    Color,
	thickness:                f32,
	space:                    Shape_Space,
	op:                       Shape_Combine_Op,
	smooth_radius:            f32,
}

@(private)
Shape_Circle :: struct {
	center:        [2]f32,
	radius:        f32,
	color:         Color,
	stroke_width:  f32,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

@(private)
Shape_Ring :: struct {
	center:        [2]f32,
	radius:        f32,
	thickness:     f32,
	color:         Color,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

@(private)
Shape_Diamond :: struct {
	center:        [2]f32,
	half_size:     [2]f32,
	corner_radius: f32,
	stroke_width:  f32,
	color:         Color,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Shape_Group_Outline :: struct {
	color:  Color,
	width:  f32,
	offset: f32,
}

Shape_Group_Glow :: struct {
	color:  Color,
	radius: f32,
}

Shape_Group_Shadow :: struct {
	color:  Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
}

Shape_Group_Config :: struct {
	fill:       Color,
	outline:    Shape_Group_Outline,
	outer_glow: Shape_Group_Glow,
	inner_glow: Shape_Group_Glow,
	shadow:     Shape_Group_Shadow,
}

@(private)
Shape_Group_Begin :: struct {
	config: Shape_Group_Config,
}

@(private)
Shape_Group_End :: struct {}

Shape_Layer :: enum u8 {
	Background,
	Foreground,
}

@(private)
Shape_Rect :: struct {
	bounds:        Bounds,
	color:         Color,
	radii:         Corner_Radius,
	space:         Shape_Space,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Canvas :: struct {
	build: ^Paint_Build,
	box:   Bounds,
	ok:    bool,
}

Custom_Paint_Proc :: #type proc(canvas: ^Paint_Canvas, bounds: Bounds, data: rawptr)

@(private)
Shape_Custom :: struct {
	paint: Custom_Paint_Proc,
	data:  rawptr,
}

@(private)
Shape_Path :: struct {
	verbs:     []Path_Verb,
	color:     Color,
	fill_rule: Path_Fill_Rule,
	is_stroke: bool,
	stroke:    Path_Stroke,
	space:     Shape_Space,
}

@(private)
Shape :: union {
	Shape_Rect,
	Shape_Line,
	Shape_Polyline,
	Shape_Triangle,
	Shape_Arc,
	Shape_Circle,
	Shape_Ring,
	Shape_Diamond,
	Shape_Path,
	Shape_Group_Begin,
	Shape_Group_End,
	Shape_Custom,
}

@(private)
Element_Shape :: struct {
	shape: Shape,
	layer: Shape_Layer,
}

@(private)
append_open_shape :: proc(state: ^State, shape: Shape, layer: Shape_Layer = .Background) {
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return}
	frame := &state.layout.building
	element := &frame.elements[state.layout.open]
	ex, ok := element_extras_or_add(frame, element)
	if !ok {layout_submit_failed(state, "could not allocate element extras"); return}
	if ex.shapes.allocator.procedure == nil {
		ex.shapes.allocator = scratch_allocator(frame.scratch)
	}
	target_layer := ex.shape_group_open ? ex.shape_group_layer : layer
	if _, err := append(&ex.shapes, Element_Shape{shape = shape, layer = target_layer}); err != nil {
		layout_submit_failed(state, "could not record element shape")
	}
}

@(deferred_in_out = shape_group_end)
shape_group :: proc(config: Shape_Group_Config = {}, layer: Shape_Layer = .Background, ctx: ^Context = nil) -> bool {
	return open_shape_group(config, layer, ctx)
}

@(private)
shape_group_end :: proc(_: Shape_Group_Config, _: Shape_Layer, ctx: ^Context, opened: bool) {
	if opened {close_shape_group(ctx)}
}

open_shape_group :: proc(config: Shape_Group_Config = {}, layer: Shape_Layer = .Background, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return false}
	frame := &state.layout.building
	element := &frame.elements[state.layout.open]
	ex, ok := element_extras_or_add(frame, element)
	if !ok {layout_submit_failed(state, "could not allocate element extras"); return false}
	if ex.shape_group_open {return false}
	if ex.shapes.allocator.procedure == nil {
		ex.shapes.allocator = scratch_allocator(frame.scratch)
	}
	if _, err := append(&ex.shapes, Element_Shape{shape = Shape_Group_Begin{config = config}, layer = layer}); err != nil {
		layout_submit_failed(state, "could not record shape group")
		return false
	}
	ex.shape_group_open = true
	ex.shape_group_layer = layer
	return true
}

close_shape_group :: proc(ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return}
	frame := &state.layout.building
	element := &frame.elements[state.layout.open]
	ex := element_extras(frame, element)
	if ex == nil || !ex.shape_group_open {return}
	if _, err := append(&ex.shapes, Element_Shape{shape = Shape_Group_End{}, layer = ex.shape_group_layer}); err != nil {
		layout_submit_failed(state, "could not close shape group")
	}
	ex.shape_group_open = false
}

draw_rect :: proc(
	bounds: Bounds,
	color: Color,
	radii: Corner_Radius = {},
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Rect{bounds = bounds, color = color, radii = radii, space = space, op = op, smooth_radius = smooth_radius}, layer)
}

draw_custom :: proc(paint: Custom_Paint_Proc, data: $T, layer: Shape_Layer = .Background, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 || paint == nil {return}
	slot, err := new(T, scratch_allocator(state.layout.building.scratch))
	if err != nil {
		layout_submit_failed(state, "could not allocate custom paint payload")
		return
	}
	slot^ = data
	append_open_shape(state, Shape_Custom{paint = paint, data = slot}, layer)
}

paint_canvas_rect :: proc(canvas: ^Paint_Canvas, bounds: Bounds, color: Color, radii: Corner_Radius = {}, space: Shape_Space = .Local) {
	canvas_rect(canvas, bounds, color, radii, space)
}

paint_canvas_border :: proc(canvas: ^Paint_Canvas, bounds: Bounds, radii: Corner_Radius, border: Border) {
	canvas_border(canvas, bounds, radii, border)
}

paint_canvas_line :: proc(canvas: ^Paint_Canvas, a, b: [2]f32, color: Color, thickness: f32 = 1, cap: bool = true, space: Shape_Space = .Local) {
	canvas_line(canvas, a, b, color, thickness, cap, space)
}

paint_canvas_arc :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius, start_angle, sweep_angle: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local) {
	canvas_arc(canvas, center, radius, start_angle, sweep_angle, color, thickness, space)
}

paint_canvas_circle :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius: f32, color: Color, stroke_width: f32 = 0, space: Shape_Space = .Local) {
	canvas_circle(canvas, center, radius, color, stroke_width, space)
}

paint_canvas_triangle :: proc(canvas: ^Paint_Canvas, p0, p1, p2: [2]f32, color: Color, stroke_width: f32 = 0, corner_radius: f32 = 0, space: Shape_Space = .Local) {
	canvas_triangle(canvas, p0, p1, p2, color, stroke_width, corner_radius, space)
}

paint_canvas_quad_bezier :: proc(canvas: ^Paint_Canvas, p0, p1, p2: [2]f32, color: Color, thickness: f32 = 1.5, segments: int = 24, space: Shape_Space = .Local) {
	if canvas == nil {return}
	n := clamp(segments, 4, 128)
	prev := p0
	for i in 1 ..= n {
		t := f32(i) / f32(n)
		u := 1.0 - t
		cur := p0 * (u * u) + p1 * (2.0 * u * t) + p2 * (t * t)
		canvas_line(canvas, prev, cur, color, thickness, true, space)
		prev = cur
	}
}

paint_canvas_cubic_bezier :: proc(canvas: ^Paint_Canvas, p0, p1, p2, p3: [2]f32, color: Color, thickness: f32 = 1.5, segments: int = 32, space: Shape_Space = .Local) {
	if canvas == nil {return}
	n := clamp(segments, 4, 128)
	prev := p0
	for i in 1 ..= n {
		t := f32(i) / f32(n)
		u := 1.0 - t
		u2 := u * u
		t2 := t * t
		cur := p0 * (u2 * u) + p1 * (3.0 * u2 * t) + p2 * (3.0 * u * t2) + p3 * (t2 * t)
		canvas_line(canvas, prev, cur, color, thickness, true, space)
		prev = cur
	}
}

paint_canvas_dashed_line :: proc(canvas: ^Paint_Canvas, a, b: [2]f32, color: Color, thickness: f32 = 1.5, dash_len: f32 = 6, gap_len: f32 = 4, space: Shape_Space = .Local) {
	if canvas == nil || !(dash_len > 0) {return}
	d := b - a
	total := math.sqrt(d.x * d.x + d.y * d.y)
	if total < 0.001 {return}
	dir := d / total
	step := dash_len + max(gap_len, 0.5)
	pos: f32 = 0
	for pos < total {
		end := min(pos + dash_len, total)
		canvas_line(canvas, a + dir * pos, a + dir * end, color, thickness, false, space)
		pos += step
	}
}

paint_canvas_polygon_fill :: proc(canvas: ^Paint_Canvas, points: [][2]f32, color: Color, space: Shape_Space = .Local) {
	if canvas == nil || len(points) < 3 {return}
	for i in 1 ..< len(points) - 1 {
		canvas_triangle(canvas, points[0], points[i], points[i + 1], color, 0, 0, space)
	}
}

draw_line :: proc(
	a, b: [2]f32,
	color: Color,
	thickness: f32 = 1,
	cap: bool = true,
	space: Shape_Space = .Local,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Line{a = a, b = b, color = color, thickness = thickness, round_cap = cap, space = space, op = op, smooth_radius = smooth_radius})
}

draw_polyline :: proc(points: [][2]f32, color: Color, thickness: f32 = 1, space: Shape_Space = .Local, ctx: ^Context = nil) {
	if len(points) < 2 {return}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed || state.layout.open == 0 {return}
	cloned, err := slice.clone(points, scratch_allocator(state.layout.building.scratch))
	if err != nil {
		layout_submit_failed(state, "could not copy polyline points")
		return
	}
	append_open_shape(state, Shape_Polyline{points = cloned, color = color, thickness = thickness, space = space})
}

draw_triangle :: proc(
	p0, p1, p2: [2]f32,
	color: Color,
	stroke_width: f32 = 0,
	corner_radius: f32 = 0,
	space: Shape_Space = .Local,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Triangle{
		p0 = p0, p1 = p1, p2 = p2, color = color, stroke_width = stroke_width, corner_radius = corner_radius,
		space = space, op = op, smooth_radius = smooth_radius,
	})
}

draw_arc :: proc(
	center: [2]f32,
	radius: f32,
	start_angle, sweep_angle: f32,
	color: Color,
	thickness: f32 = 2,
	space: Shape_Space = .Local,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Arc{
		center = center, radius = radius, start_angle = start_angle, sweep_angle = sweep_angle,
		color = color, thickness = thickness, space = space, op = op, smooth_radius = smooth_radius,
	})
}

draw_circle :: proc(
	center: [2]f32,
	radius: f32,
	color: Color,
	stroke_width: f32 = 0,
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Circle{
		center = center, radius = radius, color = color, stroke_width = stroke_width,
		space = space, op = op, smooth_radius = smooth_radius,
	}, layer)
}

draw_ring :: proc(
	center: [2]f32,
	radius: f32,
	color: Color,
	thickness: f32 = 2,
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Ring{
		center = center, radius = radius, thickness = thickness, color = color,
		space = space, op = op, smooth_radius = smooth_radius,
	}, layer)
}

draw_diamond :: proc(
	center: [2]f32,
	half_size: [2]f32,
	color: Color,
	corner_radius: f32 = 0,
	stroke_width: f32 = 0,
	space: Shape_Space = .Local,
	layer: Shape_Layer = .Background,
	ctx: ^Context = nil,
	op: Shape_Combine_Op = .Union,
	smooth_radius: f32 = 0,
) {
	state := get_context_state(ctx)
	append_open_shape(state, Shape_Diamond{
		center = center, half_size = half_size, corner_radius = corner_radius, stroke_width = stroke_width,
		color = color, space = space, op = op, smooth_radius = smooth_radius,
	}, layer)
}

draw_checkmark :: proc(color: Color, thickness: f32 = 2, ctx: ^Context = nil) {
	pts := [3][2]f32{{0.22, 0.52}, {0.42, 0.72}, {0.78, 0.30}}
	draw_polyline(pts[:], color, thickness, .Normalized, ctx)
}

draw_chevron :: proc(direction: Shape_Direction, color: Color, thickness: f32 = 1.75, ctx: ^Context = nil) {
	pts: [3][2]f32
	switch direction {
	case .Up:    pts = {{0.25, 0.62}, {0.50, 0.37}, {0.75, 0.62}}
	case .Down:  pts = {{0.25, 0.38}, {0.50, 0.63}, {0.75, 0.38}}
	case .Left:  pts = {{0.62, 0.25}, {0.37, 0.50}, {0.62, 0.75}}
	case .Right: pts = {{0.38, 0.25}, {0.63, 0.50}, {0.38, 0.75}}
	}
	draw_polyline(pts[:], color, thickness, .Normalized, ctx)
}

draw_cross :: proc(color: Color, thickness: f32 = 1.75, ctx: ^Context = nil) {
	draw_line({0.28, 0.28}, {0.72, 0.72}, color, thickness, true, .Normalized, ctx)
	draw_line({0.72, 0.28}, {0.28, 0.72}, color, thickness, true, .Normalized, ctx)
}

Image_Fit :: enum u8 {
	Stretch,
	Cover,
}

@(private)
Element_Flag :: enum u8 {
	Has_Solid_Color,
	Pointer_Blocker,
	Capture_Only,
	Scroll_Handoff,
	Scroll_Elastic,
	Scroll_Stretch,
	Non_Visual,
}

@(private)
Element_Flags :: bit_set[Element_Flag; u8]

@(private)
Element_Extras :: struct {
	gradient_color:    Color,
	overlay_color:     Color,
	opacity:           Maybe(f32),
	blur:              f32,
	backdrop_blur:     f32,
	transform:         Transform_2D,
	blend_mode:        Blend_Mode,
	color_filter:      Color_Filter,
	mask_gradient:     Maybe(Gradient),
	clip_path:         []Path_Verb,
	clip_path_rule:    Path_Fill_Rule,
	shader:            Shader_Handle,
	shader_uniforms:   [16]f32,
	shapes:            [dynamic]Element_Shape,
	shape_group_open:  bool,
	shape_group_layer: Shape_Layer,
	image:             Image_Handle,
	image_fit:         Image_Fit,
	image_focus:       [2]f32,
	image_zoom:        f32,
	text_canvas:       Maybe(Text_Canvas),
	nested_scroll:     Nested_Scroll_Connection,
	floating:          Floating_Layer,
}

@(private)
Packed_Color :: struct {
	solid:    RGBA,
	gradient: u32, // 1-based index into Element_Frame.gradients (0 = solid RGBA)
}

@(private)
Packed_Border :: struct {
	color: Packed_Color,
	width: Insets,
	inset: f32,
}

@(private)
Packed_Shadow :: struct {
	color:  Packed_Color,
	offset: [2]f32,
	blur:   f32,
	spread: f32,
	inset:  bool,
}

@(private)
Element :: struct {
	id:                u64,
	using node:        layout_engine.Node,
	text:              ^Frame_Text,
	last_child:        int,
	target_index:      int,
	paint_root:        int,
	subtree_end:       int,
	scroll:            Scroll_Info,
	solid_color:       RGBA,
	radii:             Corner_Radius,
	pointer_hit_slop:  [2]f32,
	auto_slots:        [Auto_ID_Kind]u32,
	border_start:      u32,
	shadow_start:      u32,
	border_count:      u16,
	shadow_count:      u16,
	clip_index:        u32,
	parent_clip:       u32,
	layer_index:       u32,
	extras_index:      u32,
	window_hit_region: Window_Hit_Region,
	flags:             Element_Flags,
	clip_axes:         Clip_Config,
}

@(private)
element_borders :: #force_inline proc(frame: ^Element_Frame, elem: ^Element) -> []Packed_Border {
	if frame == nil || elem == nil || elem.border_count == 0 {return nil}
	start := int(elem.border_start)
	end := start + int(elem.border_count)
	if start < 0 || end > len(frame.borders) {return nil}
	return frame.borders[start:end]
}

@(private)
element_shadows :: #force_inline proc(frame: ^Element_Frame, elem: ^Element) -> []Packed_Shadow {
	if frame == nil || elem == nil || elem.shadow_count == 0 {return nil}
	start := int(elem.shadow_start)
	end := start + int(elem.shadow_count)
	if start < 0 || end > len(frame.shadows) {return nil}
	return frame.shadows[start:end]
}

@(private)
packed_color_resolve :: #force_inline proc(frame: ^Element_Frame, pc: Packed_Color) -> Color {
	if pc.gradient != 0 && frame != nil && int(pc.gradient) <= len(frame.gradients) {
		return frame.gradients[pc.gradient - 1]
	}
	if pc.solid == {} {return nil}
	return pc.solid
}

@(private)
frame_pack_color :: proc(frame: ^Element_Frame, color: Color) -> (Packed_Color, bool) {
	switch c in color {
	case RGBA:
		return {solid = c}, true
	case Gradient:
		if len(frame.gradients) > 0 && frame.gradients[len(frame.gradients) - 1] == c {
			return {gradient = u32(len(frame.gradients))}, true
		}
		if u64(len(frame.gradients)) >= u64(max(u32)) {return {}, false}
		if _, err := append(&frame.gradients, c); err != nil {return {}, false}
		return {gradient = u32(len(frame.gradients))}, true
	}
	return {}, true
}

@(private)
frame_set_element_borders :: proc(frame: ^Element_Frame, elem: ^Element, borders: []Border) -> bool {
	n := len(borders)
	if n == 0 {
		elem.border_start = 0
		elem.border_count = 0
		return true
	}
	if n > int(max(u16)) {return false}
	elem.flags -= {.Non_Visual}
	// Fast 1-slot deduplication when consecutive elements share identical borders.
	if n == int(frame.last_border_count) {
		base := int(frame.last_border_start)
		if base + n <= len(frame.borders) {
			same := true
			for i in 0 ..< n {
				b := borders[i]
				p := frame.borders[base + i]
				if p.width != b.width || p.inset != b.inset {same = false; break}
				switch c in b.color {
				case RGBA:
					if p.color.gradient != 0 || p.color.solid != c {same = false}
				case Gradient:
					if p.color.gradient == 0 || int(p.color.gradient) > len(frame.gradients) || frame.gradients[p.color.gradient - 1] != c {same = false}
				case nil:
					if p.color.gradient != 0 || p.color.solid != {} {same = false}
				}
				if !same {break}
			}
			if same {
				elem.border_start = frame.last_border_start
				elem.border_count = frame.last_border_count
				return true
			}
		}
	}
	start := u32(len(frame.borders))
	for b in borders {
		pc, ok := frame_pack_color(frame, b.color)
		if !ok {return false}
		if _, err := append(&frame.borders, Packed_Border{color = pc, width = b.width, inset = b.inset}); err != nil {return false}
	}
	elem.border_start = start
	elem.border_count = u16(n)
	frame.last_border_start = start
	frame.last_border_count = u16(n)
	return true
}

@(private)
frame_set_element_shadows :: proc(frame: ^Element_Frame, elem: ^Element, shadows: []Shadow) -> bool {
	n := len(shadows)
	if n == 0 {
		elem.shadow_start = 0
		elem.shadow_count = 0
		return true
	}
	if n > int(max(u16)) {return false}
	elem.flags -= {.Non_Visual}
	// Fast 1-slot deduplication when consecutive elements share identical shadows.
	if n == int(frame.last_shadow_count) {
		base := int(frame.last_shadow_start)
		if base + n <= len(frame.shadows) {
			same := true
			for i in 0 ..< n {
				s := shadows[i]
				p := frame.shadows[base + i]
				if p.offset != s.offset || p.blur != s.blur || p.spread != s.spread || p.inset != s.inset {same = false; break}
				switch c in s.color {
				case RGBA:
					if p.color.gradient != 0 || p.color.solid != c {same = false}
				case Gradient:
					if p.color.gradient == 0 || int(p.color.gradient) > len(frame.gradients) || frame.gradients[p.color.gradient - 1] != c {same = false}
				case nil:
					if p.color.gradient != 0 || p.color.solid != {} {same = false}
				}
				if !same {break}
			}
			if same {
				elem.shadow_start = frame.last_shadow_start
				elem.shadow_count = frame.last_shadow_count
				return true
			}
		}
	}
	start := u32(len(frame.shadows))
	for s in shadows {
		pc, ok := frame_pack_color(frame, s.color)
		if !ok {return false}
		if _, err := append(&frame.shadows, Packed_Shadow{color = pc, offset = s.offset, blur = s.blur, spread = s.spread, inset = s.inset}); err != nil {return false}
	}
	elem.shadow_start = start
	elem.shadow_count = u16(n)
	frame.last_shadow_start = start
	frame.last_shadow_count = u16(n)
	return true
}

@(private)
element_extras :: #force_inline proc(frame: ^Element_Frame, elem: ^Element) -> ^Element_Extras {
	if frame == nil || elem == nil || elem.extras_index == 0 {return nil}
	return &frame.extras[elem.extras_index - 1]
}

@(private)
element_extras_or_add :: proc(frame: ^Element_Frame, elem: ^Element) -> (^Element_Extras, bool) {
	elem.flags -= {.Non_Visual}
	if elem.extras_index != 0 {
		return &frame.extras[elem.extras_index - 1], true
	}
	if _, err := append(&frame.extras, Element_Extras{}); err != nil {
		return nil, false
	}
	elem.extras_index = u32(len(frame.extras))
	return &frame.extras[elem.extras_index - 1], true
}

@(private)
element_color :: #force_inline proc(frame: ^Element_Frame, elem: ^Element) -> Color {
	if .Has_Solid_Color in elem.flags {return elem.solid_color}
	if ex := element_extras(frame, elem); ex != nil {return ex.gradient_color}
	return nil
}

@(private)
element_set_color :: proc(frame: ^Element_Frame, elem: ^Element, color: Color) -> bool {
	switch c in color {
	case RGBA:
		elem.solid_color = c
		elem.flags += {.Has_Solid_Color}
		if ex := element_extras(frame, elem); ex != nil {ex.gradient_color = nil}
	case Gradient:
		ex, ok := element_extras_or_add(frame, elem)
		if !ok {return false}
		ex.gradient_color = color
		elem.flags -= {.Has_Solid_Color}
	case nil:
		elem.flags -= {.Has_Solid_Color}
		if ex := element_extras(frame, elem); ex != nil {ex.gradient_color = nil}
	}
	return true
}

@(private)
Floating_Layer :: struct {
	expand:       [2]f32,
	z_index:      i16,
	inherit_clip: bool,
}

@(private)
Frame_Text :: struct {
	state:           ^State,
	value:           string,
	config:          Text_Config,
	lines:           []Text_Run,
	pre_shaped:      bool,
	ellipsis:        bool,
	has_wrapped:     bool,
	finalized:       bool,
	wrapped_width:   f32,
	offset:          [2]f32,
	line_origins:    [][2]f32,
	sel_start:       i32,
	sel_end:         i32,
	embed_positions: [][2]f32,
}

@(private)
next_text_line :: proc(value: string, wrap: Text_Wrap_Mode) -> (line, rest: string, more: bool) {
	if wrap != .None {
		for at in 0 ..< len(value) {
			character := value[at]
			if character != '\n' && character != '\r' {continue}
			next := at + 1
			if character == '\r' && next < len(value) && value[next] == '\n' {next += 1}
			return value[:at], value[next:], true
		}
	}
	return value, "", false
}

@(private)
frame_text_intrinsic :: proc(text: ^Frame_Text) -> (intrinsic: layout_engine.Intrinsic, ok: bool) {
	intrinsic.reflow_height = true
	state := text.state
	remaining := text.value
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		run, shaped := frame_shape(text, line, false)
		if !shaped {return {}, false}
		line_h := text_line_height(text, run)
		if intrinsic.baseline <= 0 {
			intrinsic.baseline = (line_h - run.height) * 0.5 + run.ascent
		}
		intrinsic.size[.X] = max(intrinsic.size[.X], run.width)
		intrinsic.size[.Y] = max(intrinsic.size[.Y], line_h)
		if text.config.wrap_mode == .Words {
			entry, handle := resolve_font(&state.fonts, text.config.font)
			density := state.layout.pixel_density
			pixel_size := u16(max(math.round(f32(text.config.font_size) * density), 1))
			key := Font_Run_Key{
				text          = line,
				font          = handle,
				pixel_size    = pixel_size,
				density       = transmute(u32)density,
				spacing       = transmute(u32)f32(text.config.letter_spacing),
				right_to_left = text.config.right_to_left,
			}
			cached := entry != nil ? &state.fonts.runs[key] : nil
			if cached != nil && cached.has_max_word {
				intrinsic.minimum[.X] = max(intrinsic.minimum[.X], cached.max_word_width)
			} else {
				max_w: f32
				for words := line; len(words) != 0; {
					word, _, tail := strings.partition(words, " ")
					if word != "" {
						part, measured := frame_shape(text, word, false)
						if !measured {return {}, false}
						max_w = max(max_w, part.width)
					}
					words = tail
				}
				// Re-lookup after frame_shape loop because shaping words may insert into and rehash state.fonts.runs.
				if entry != nil {
					if updated := &state.fonts.runs[key]; updated != nil {
						updated.max_word_width = max_w
						updated.has_max_word = true
					}
				}
				intrinsic.minimum[.X] = max(intrinsic.minimum[.X], max_w)
			}
		}
		if !more {break}
		remaining = rest
	}
	if text.config.wrap_mode != .Words && !text.ellipsis {intrinsic.minimum[.X] = intrinsic.size[.X]}
	intrinsic.minimum[.Y] = intrinsic.size[.Y]
	return intrinsic, true
}

@(private)
Element_Frame :: struct {
	scratch:                ^Frame_Scratch,
	viewport:               [2]f32,
	pixel_density:          f32,
	has_window_hit_regions: bool,
	elements:               [dynamic]Element,
	extras:                 [dynamic]Element_Extras,
	borders:                [dynamic]Packed_Border,
	shadows:                [dynamic]Packed_Shadow,
	gradients:              [dynamic]Gradient,
	last_border_start:      u32,
	last_border_count:      u16,
	last_shadow_start:      u32,
	last_shadow_count:      u16,
	indices:                map[u64]int,
	order:                  [dynamic]int,
	clips:                  [dynamic]Clip_Geometry,
	layers:                 [dynamic]Element_Layer,
}

@(private)
begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	layout.building.viewport = layout.viewport
	layout.building.pixel_density = layout.pixel_density
	layout.building.has_window_hit_regions = false
	clear(&layout.building.elements)
	clear(&layout.building.extras)
	clear(&layout.building.borders)
	clear(&layout.building.shadows)
	clear(&layout.building.gradients)
	layout.building.last_border_start = 0
	layout.building.last_border_count = 0
	layout.building.last_shadow_start = 0
	layout.building.last_shadow_count = 0
	clear(&layout.building.indices)
	clear(&layout.building.layers)
	layout.open = 0
	root := Element{}
	if _, error := append(&layout.building.elements, root); error != nil {
		layout_submit_failed(state, "could not allocate the viewport element")
		return false
	}
	return true
}

@(private)
open_element :: proc(state: ^State, identifier: ID, kind: Auto_ID_Kind = .Box) -> Element_ID {
	index := add_element(state, identifier, kind)
	if index == 0 {return {}}
	state.layout.open = index
	return {state.layout.building.elements[index].id}
}

@(private)
close_element :: proc(state: ^State) {
	if state == nil || !state.is_frame_open {return}
	frame := &state.layout
	if frame.open == 0 {
		layout_submit_failed(state, "close_box has no matching open_box")
		return
	}
	frame.open = frame.building.elements[frame.open].parent
}

@(private)
add_element :: proc(state: ^State, identifier: ID, kind: Auto_ID_Kind = .Leaf) -> int {
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return 0}
	layout := &state.layout
	frame := &layout.building
	element := Element{parent = layout.open}
	if !identify_element(state, &element, identifier, kind) {return 0}
	index := len(frame.elements)
	_, slot, inserted, error := map_entry(&frame.indices, element.id)
	if error != nil {
		layout_submit_failed(state, "could not index the element handle")
		return 0
	}
	if !inserted {
		layout_submit_failed(state, "duplicate element key or ID collision")
		return 0
	}
	if _, err := append(&frame.elements, element); err != nil {
		delete_key(&frame.indices, element.id)
		layout_submit_failed(state, "could not allocate frame element")
		return 0
	}
	slot^ = index
	parent := &frame.elements[layout.open]
	if parent.last_child != 0 {
		frame.elements[parent.last_child].next_sibling = index
	} else {
		parent.first_child = index
	}
	parent.last_child = index
	return index
}

@(private)
frame_shape :: proc(text: ^Frame_Text, value: string, glyphs: bool) -> (Text_Run, bool) {
	state := text.state
	if state.headless && text.config.font == DEFAULT_FONT && state.fonts.font_default == DEFAULT_FONT && state.fonts.builtin_font == DEFAULT_FONT {return {}, true}
	allocator := scratch_allocator(state.layout.building.scratch)
	if !glyphs {
		scratch_reset(&state.text_scratch)
		allocator = scratch_allocator(&state.text_scratch)
	}
	// Phase 4D: Backend-agnostic `\uFFFC` inline embed shaping (reserves exact embed.width/height,
	// suppresses `.notdef` tofu glyph, and preserves exact glyph x-offsets after each embed).
	OBJ_REPL :: "\uFFFC"
	if len(text.config.inline_embeds) > 0 && strings.contains(value, OBJ_REPL) {
		return frame_shape_with_embeds(text, value, glyphs, allocator)
	}
	return shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
		f32(text.config.letter_spacing), value, allocator, glyphs, nil, text.config.right_to_left)
}

@(private = "file")
frame_shape_with_embeds :: proc(text: ^Frame_Text, value: string, glyphs: bool, allocator: mem.Allocator) -> (Text_Run, bool) {
	state := text.state
	OBJ_REPL :: "\uFFFC"
	// Determine starting embed index by counting '\uFFFC' before `value` inside `text.value`.
	emb_idx := 0
	if len(value) > 0 && len(text.value) > 0 {
		v_ptr := uintptr(raw_data(value))
		t_ptr := uintptr(raw_data(text.value))
		if v_ptr >= t_ptr && v_ptr <= t_ptr + uintptr(len(text.value)) {
			prefix := text.value[:int(v_ptr - t_ptr)]
			emb_idx = strings.count(prefix, OBJ_REPL)
		}
	}

	combined: Text_Run
	out_glyphs: [dynamic]Text_Glyph
	if glyphs {out_glyphs.allocator = allocator}
	pen_x: f32 = 0
	pos := 0
	for pos < len(value) {
		rel := strings.index(value[pos:], OBJ_REPL)
		chunk_end := rel >= 0 ? pos + rel : len(value)
		if chunk_end > pos {
			sub := value[pos:chunk_end]
			sub_run, ok := shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
				f32(text.config.letter_spacing), sub, allocator, glyphs, nil, text.config.right_to_left)
			if !ok {return {}, false}
			combined.height = max(combined.height, sub_run.height)
			combined.ascent = max(combined.ascent, sub_run.ascent)
			if glyphs {
				for g in sub_run.glyphs {
					ng := g
					ng.bounds.x += pen_x
					ng.text_offset += i32(pos)
					_ = append(&out_glyphs, ng)
				}
			}
			pen_x += sub_run.width
		}
		if rel < 0 {break}
		// Reserve exact inline embed width & height (no .notdef glyph emitted!).
		if emb_idx < len(text.config.inline_embeds) {
			emb := text.config.inline_embeds[emb_idx]
			pen_x += max(emb.width, 0)
			combined.height = max(combined.height, emb.height)
			if emb.baseline > 0 {combined.ascent = max(combined.ascent, emb.baseline)}
		}
		emb_idx += 1
		pos = chunk_end + len(OBJ_REPL)
	}
	combined.width = pen_x
	if glyphs {combined.glyphs = out_glyphs[:]}
	return combined, true
}

@(private)
ellipsize_line :: proc(text: ^Frame_Text, line: string, width: f32) -> (string, bool) {
	suffix :: "…"
	mark, ok := frame_shape(text, suffix, false)
	if !ok {return "", false}
	if mark.width > width {return "", true}

	scratch := scratch_allocator(text.state.layout.building.scratch)
	ends: [dynamic]int
	ends.allocator = scratch
	iterator := utf8.decode_grapheme_iterator_make(line)
	for value, grapheme in utf8.decode_grapheme_iterate(&iterator) {
		end := grapheme.byte_index + len(value)
		if end < len(line) {
			if _, err := append(&ends, end); err != nil {return "", false}
		}
	}
	best := suffix
	low, high := 0, len(ends)
	for low < high {
		mid := low + (high - low) / 2
		candidate, err := strings.concatenate({line[:ends[mid]], suffix}, scratch)
		if err != nil {return "", false}
		run, shaped := frame_shape(text, candidate, false)
		if !shaped {return "", false}
		if run.width <= width {
			best = candidate
			low = mid + 1
		} else {
			high = mid
		}
	}
	return best, true
}

@(private)
wrap_text :: proc(text: ^Frame_Text, width: f32, out_lines: ^[dynamic]Text_Run = nil) -> (height: f32, ok: bool) {
	if out_lines != nil {clear(out_lines)}
	remaining := text.value
	breaks: [dynamic]int
	breaks.allocator = context.temp_allocator
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		measure, measured := frame_shape(text, line, false)
		if !measured {return 0, false}
		wrap := text.config.wrap_mode == .Words && measure.width > width
		for {
			visible := line
			take := len(line)
			if wrap {
				clear(&breaks)
				for character, at in line {
					if character == ' ' && at > 0 && line[at - 1] != ' ' {
						append(&breaks, at)
					}
				}
				if len(breaks) > 0 {
					// Binary search for the rightmost word boundary that fits within `width`.
					lo, hi := 0, len(breaks)
					for lo < hi {
						mid := lo + (hi - lo) / 2
						run, shaped := frame_shape(text, line[:breaks[mid]], false)
						if !shaped {return 0, false}
						if run.width <= width {
							lo = mid + 1
						} else {
							hi = mid
						}
					}
					if lo == 0 {
						take = breaks[0]
					} else if lo < len(breaks) {
						take = breaks[lo - 1]
					} else {
						// All prefix breaks fit; check if the full remainder fits.
						full_run, shaped := frame_shape(text, line, false)
						if !shaped {return 0, false}
						if full_run.width > width {take = breaks[len(breaks) - 1]}
					}
				}
				if take != len(line) {visible = strings.trim_right(line[:take], " ")}
			}
			run: Text_Run
			if out_lines != nil {
				shaped: bool
				if text.ellipsis && measure.width > width {
					visible, shaped = ellipsize_line(text, line, width)
					if !shaped {return 0, false}
				}
				run, shaped = frame_shape(text, visible, true)
				if !shaped {return 0, false}
				if _, err := append(out_lines, run); err != nil {return 0, false}
			} else if !wrap {
				run = measure
			} else {
				shaped: bool
				run, shaped = frame_shape(text, visible, false)
				if !shaped {return 0, false}
			}
			height += text_line_height(text, run)
			line = strings.trim_left(line[take:], " ")
			if len(line) == 0 {break}
		}
		if !more {break}
		remaining = rest
	}
	return height, true
}

// Qt QTextLayout paragraph cache: caches wrapped & positioned lines per (text, font, size, wrap_mode, width)
// so repeated or unchanged text blocks skip word-breaking, shaping, and per-frame scratch allocations.
@(private)
wrap_text_cached :: proc(text: ^Frame_Text, width: f32) -> (height: f32, ok: bool) {
	state := text.state
	fonts := &state.fonts
	if fonts.runs_revision != fonts.revision {
		font_runs_prune(fonts, release_all = true)
	}
	entry, handle := resolve_font(fonts, text.config.font)
	if entry != nil {
		density := state.layout.pixel_density
		pixel_size := u16(max(math.round(f32(text.config.font_size) * density), 1))
		needs_width := text.config.wrap_mode == .Words || text.ellipsis
		width_q := needs_width ? i32(math.round(width * 4.0)) : i32(-1)
		pkey := Paragraph_Key{
			text          = text.value,
			font          = handle,
			pixel_size    = pixel_size,
			density       = transmute(u32)density,
			spacing       = transmute(u32)f32(text.config.letter_spacing),
			line_height   = text.config.line_height,
			wrap_mode     = text.config.wrap_mode,
			ellipsis      = text.ellipsis,
			right_to_left = text.config.right_to_left,
			width_q       = width_q,
		}
		if cached := &fonts.paragraphs[pkey]; cached != nil {
			cached.last_frame = fonts.frame
			text.lines = cached.lines
			return cached.height, true
		}

		// Cache miss: wrap into a temp buffer, then store persistent cloned runs in fonts.paragraphs.
		tmp_lines: [dynamic]Text_Run
		tmp_lines.allocator = context.temp_allocator
		h, wok := wrap_text(text, width, &tmp_lines)
		if !wok {return 0, false}

		persistent := fonts.fonts.allocator
		owned_text, terr := strings.clone(text.value, persistent)
		if terr == nil {
			owned_lines, lerr := make([]Text_Run, len(tmp_lines), persistent)
			if lerr == nil {
				cloned_ok := true
				for run, i in tmp_lines {
					cr, cok := font_run_clone(run, persistent)
					if !cok {
						for j in 0 ..< i {font_run_free(owned_lines[j], persistent)}
						cloned_ok = false
						break
					}
					owned_lines[i] = cr
				}
				if cloned_ok {
					pkey.text = owned_text
					_, slot, _, merr := map_entry(&fonts.paragraphs, pkey)
					if merr == nil {
						slot^ = {lines = owned_lines, height = h, last_frame = fonts.frame}
						text.lines = slot.lines
						return h, true
					}
					for run in owned_lines {font_run_free(run, persistent)}
				}
				delete(owned_lines, persistent)
			}
			delete(owned_text, persistent)
		}
		// Fallback to frame scratch if persistent cache insert failed.
		scratch_alloc := scratch_allocator(state.layout.building.scratch)
		if cloned, cerr := slice.clone(tmp_lines[:], scratch_alloc); cerr == nil {
			text.lines = cloned
		}
		return h, true
	}

	tmp_lines: [dynamic]Text_Run
	tmp_lines.allocator = scratch_allocator(state.layout.building.scratch)
	h, wok := wrap_text(text, width, &tmp_lines)
	if !wok {return 0, false}
	text.lines = tmp_lines[:]
	return h, true
}

@(private)
frame_text_reflow :: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) {
	t := element.text
	if t.finalized {
		return wrap_text(t, width)
	}
	height, ok = wrap_text_cached(t, width)
	if ok {
		t.has_wrapped = true
		t.wrapped_width = width
	}
	return height, ok
}

@(private)
text_line_height :: proc(text: ^Frame_Text, run: Text_Run) -> f32 {
	return text.config.line_height != 0 ? f32(text.config.line_height) : run.height
}

Element_Key :: struct {
	name:  string,
	index: u64,
}

Scoped_Element_Key :: struct {
	parent: Element_ID,
	key:    Element_Key,
}

ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}

id :: proc(label: string, index: u64 = 0) -> Element_Key {
	return {name = label, index = index}
}

child_id :: proc(parent: ID, name: string, index: u64 = 0, ctx: ^Context = nil) -> ID {
	state := get_context_state(ctx)
	if state == nil {return nil}
	element := resolve_element_id(state, parent)
	if element.id == 0 {
		if state.is_frame_open && !state.layout.layout_failed {layout_submit_failed(state, "child ID has no parent")}
		return nil
	}
	return Scoped_Element_Key{parent = element, key = id(name, index)}
}

@(private)
Auto_ID_Kind :: enum {Box, Control, Leaf, Named}

@(private)
scoped_hash :: proc(parent: u64, kind: Auto_ID_Kind, key: Element_Key) -> u64 {
	prefix := [3]u64{parent, u64(kind), key.index}
	return hash.fnv64a(transmute([]u8)key.name, hash.fnv64a(mem.slice_to_bytes(prefix[:])))
}

@(private)
frame_lookup :: proc(frame: ^Element_Frame, parent: int, identifier: ID) -> int {
	if len(frame.elements) == 0 {return 0}
	parent_id := frame.elements[parent].id
	switch value in identifier {
	case string:             return frame.indices[scoped_hash(parent_id, .Named, {name = value})]
	case Element_Key:        return frame.indices[scoped_hash(parent_id, .Named, value)]
	case Scoped_Element_Key: return frame.indices[scoped_hash(value.parent.id, .Named, value.key)]
	case Element_ID:         return frame.indices[value.id]
	}
	return parent
}

@(private)
resolve_element_id :: proc(state: ^State, identifier: ID) -> Element_ID {
	layout := &state.layout
	parent := 0
	if state.is_frame_open {
		index := frame_lookup(&layout.building, layout.open, identifier)
		if index != 0 {return {layout.building.elements[index].id}}
		parent_id := layout.building.elements[layout.open].id
		parent = layout.completed.indices[parent_id]
		if parent == 0 && parent_id != 0 {
			switch _ in identifier {
			case Element_ID, Scoped_Element_Key:
			case string, Element_Key: return {}
			}
		}
	}
	if index := frame_lookup(&layout.completed, parent, identifier); index != 0 {
		return {layout.completed.elements[index].id}
	}
	return {}
}

get_element_id :: proc(id: ID = {}, ctx: ^Context = nil) -> Element_ID {
	state := get_context_state(ctx)
	return state != nil ? resolve_element_id(state, id) : Element_ID{}
}

@(private)
identify_element :: proc(state: ^State, element: ^Element, identifier: ID, kind: Auto_ID_Kind) -> bool {
	frame := &state.layout.building
	parent := &frame.elements[element.parent]
	if identifier == nil {
		element.id = scoped_hash(parent.id, kind, {index = u64(parent.auto_slots[kind])})
		parent.auto_slots[kind] += 1
	} else {
		switch value in identifier {
		case string:      element.id = scoped_hash(parent.id, .Named, {name = value})
		case Element_Key: element.id = scoped_hash(parent.id, .Named, value)
		case Scoped_Element_Key:
			if value.parent.id != parent.id {
				layout_submit_failed(state, "a scoped key must be declared under its parent")
				return false
			}
			element.id = scoped_hash(parent.id, .Named, value.key)
		case Element_ID:
			previous := &state.layout.completed
			index := previous.indices[value.id]
			if index == 0 || previous.elements[previous.elements[index].parent].id != parent.id {
				layout_submit_failed(state, "element handle does not belong to this parent")
				return false
			}
			element.id = value.id
		}
	}
	if element.id == 0 {
		layout_submit_failed(state, "duplicate element key or ID collision")
		return false
	}
	return true
}

// State retained between frames by element ID.

@(private)
ELEMENT_STATE_ARENA_INITIAL_BYTES :: 4 * 1024

@(private)
Element_State_Key :: struct {
	id:   Element_ID,
	type: typeid,
}

@(private)
Element_State_Buffer :: struct {
	arena:   Frame_Scratch,
	entries: map[Element_State_Key]rawptr,
}

// Double-buffered linear arena store for per-element POD state.
// Live entries touched in `curr` survive publish; failed frames roll back atomically on discard.
@(private)
Element_State_Store :: struct {
	prev: Element_State_Buffer,
	curr: Element_State_Buffer,
}

@(private)
element_state_buffer_init :: proc(buf: ^Element_State_Buffer, allocator: mem.Allocator) {
	buf.arena.blocks.allocator = allocator
	buf.arena.initial_bytes = ELEMENT_STATE_ARENA_INITIAL_BYTES
	buf.entries = make(map[Element_State_Key]rawptr, allocator)
}

@(private)
element_state_buffer_destroy :: proc(buf: ^Element_State_Buffer) {
	scratch_destroy(&buf.arena)
	delete(buf.entries)
	buf^ = {}
}

@(private)
element_state_buffer_reset :: proc(buf: ^Element_State_Buffer) {
	clear(&buf.entries)
	scratch_reset(&buf.arena)
}

@(private)
element_state_store_init :: proc(store: ^Element_State_Store, allocator: mem.Allocator) {
	element_state_buffer_init(&store.prev, allocator)
	element_state_buffer_init(&store.curr, allocator)
}

@(private)
element_state_store_destroy :: proc(store: ^Element_State_Store) {
	element_state_buffer_destroy(&store.prev)
	element_state_buffer_destroy(&store.curr)
	store^ = {}
}

@(private)
element_state_store_publish :: proc(store: ^Element_State_Store) {
	store.prev, store.curr = store.curr, store.prev
	element_state_buffer_reset(&store.curr)
}

@(private)
element_state_store_discard :: proc(store: ^Element_State_Store) {
	element_state_buffer_reset(&store.curr)
}

// Returns or allocates per-element state keyed by resolved Element_ID and type.
// `T` must be relocatable plain-old-data with no owned heap pointers (buffers swap without destructors),
// and the returned pointer is valid for the current frame.
element_state :: proc(
	$T: typeid,
	id: ID = {},
	ctx: ^Context = nil,
) -> (value: ^T, created: bool) {
	state := get_context_state(ctx)
	if state == nil {return nil, false}
	element := resolve_element_id(state, id)
	return element_state_by_id(T, element, state)
}

@(private)
element_state_by_id :: proc(
	$T: typeid,
	element: Element_ID,
	state: ^State,
) -> (value: ^T, created: bool) {
	if state == nil || element.id == 0 {return nil, false}
	key := Element_State_Key{id = element, type = T}
	store := &state.element_states
	_, slot, inserted, err := map_entry(&store.curr.entries, key)
	if err != nil {return nil, false}
	if !inserted {
		return cast(^T)slot^, false
	}
	prev_ptr, had_prev := store.prev.entries[key]
	dst: rawptr
	if size_of(T) > 0 {
		alloc := scratch_allocator(&store.curr.arena)
		bytes: []byte
		alloc_err: mem.Allocator_Error
		if had_prev {
			bytes, alloc_err = mem.alloc_bytes_non_zeroed(size_of(T), alignment = align_of(T), allocator = alloc)
		} else {
			bytes, alloc_err = mem.alloc_bytes(size_of(T), alignment = align_of(T), allocator = alloc)
		}
		if alloc_err != nil || len(bytes) != size_of(T) {
			delete_key(&store.curr.entries, key)
			return nil, false
		}
		dst = raw_data(bytes)
		if had_prev && prev_ptr != nil {mem.copy(dst, prev_ptr, size_of(T))}
	}
	slot^ = dst
	return cast(^T)dst, !had_prev
}

element_state_remove :: proc($T: typeid, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {return}
	key := Element_State_Key{id = element, type = T}
	store := &state.element_states
	delete_key(&store.curr.entries, key)
	delete_key(&store.prev.entries, key)
}

// Frame geometry and layout queries

@(private)
Clip_Geometry :: struct {
	bounds:       Bounds,
	parent_index: u32,
	axes:         Clip_Config,
	radii:        Corner_Radius,
	element_id:   u64,
}

@(private)
Frame_Root :: struct {
	index: int,
	z:     i16,
}

@(private)
Layout :: struct {
	viewport:       [2]f32,
	geometry_stale: bool,
	layout_failed:  bool,
	pixel_density:  f32,
	completed:      Element_Frame,
	building:       Element_Frame,
	roots:          [dynamic]Frame_Root,
	reuse_match:    [dynamic]int,
	open:           int,
}

Scroll_Info :: struct {
	offset:   [2]f32,
	viewport: [2]f32,
	content:  [2]f32,
	found:    bool,
}

@(private)
completed_element :: proc(layout: ^Layout, id: u64) -> ^Element {
	index := layout.completed.indices[id]
	return index != 0 ? &layout.completed.elements[index] : nil
}

@(private)
text_reflow_same :: proc(a, b: ^Frame_Text) -> bool {
	if a == nil && b == nil {return true}
	if a == nil || b == nil {return false}
	return a.value == b.value &&
		a.config.font == b.config.font &&
		a.config.font_size == b.config.font_size &&
		a.config.letter_spacing == b.config.letter_spacing &&
		a.config.line_height == b.config.line_height &&
		a.config.wrap_mode == b.config.wrap_mode &&
		a.config.unscaled_text == b.config.unscaled_text &&
		a.config.right_to_left == b.config.right_to_left &&
		a.ellipsis == b.ellipsis &&
		a.pre_shaped == b.pre_shaped
}

// Level 1: whole-tree exact / scroll-only layout reuse (zero map lookups, zero allocations).
@(private)
try_reuse_whole_layout :: proc(frame: ^Layout) -> bool {
	b_elems := frame.building.elements[:]
	c_elems := frame.completed.elements[:]
	if len(b_elems) <= 1 || len(b_elems) != len(c_elems) {return false}
	if frame.viewport != frame.completed.viewport || frame.pixel_density != frame.completed.pixel_density {return false}

	any_offset_changed := false
	for i in 1 ..< len(b_elems) {
		b := &b_elems[i]
		c := &c_elems[i]
		if b.parent != c.parent || b.first_child != c.first_child || b.next_sibling != c.next_sibling {return false}
		same_rules, same_off := layout_engine.layout_rules_same(&b.rules, &c.rules)
		if !same_rules {return false}
		if b.rules.intrinsic.reflow_height && !text_reflow_same(b.text, c.text) {return false}
		if !same_off {any_offset_changed = true}
	}

	for i in 0 ..< len(b_elems) {
		b_elems[i].geometry = c_elems[i].geometry
	}
	if any_offset_changed {
		layout_engine.position_nodes(b_elems)
	}
	return true
}

// Level 2: bottom-up partial subtree matching (Qt QLayout::invalidate / dirty-subtree parity).
// Populates frame.reuse_match[i] = j > 0 iff the entire subtree rooted at building[i] has
// identical layout rules, child topology, and reflow-text inputs to completed[j].
@(private)
build_layout_subtree_reuse :: proc(frame: ^Layout) -> []int {
	b_elems := frame.building.elements[:]
	c_elems := frame.completed.elements[:]
	if len(b_elems) <= 1 || len(c_elems) <= 1 || frame.pixel_density != frame.completed.pixel_density {return nil}
	if resize(&frame.reuse_match, len(b_elems)) != nil {return nil}
	match := frame.reuse_match[:]
	match[0] = 0
	any_match := false
	for i := len(b_elems) - 1; i > 0; i -= 1 {
		b := &b_elems[i]
		match[i] = 0
		if b.id == 0 || b.rules.attachment.active {continue}
		j := frame.completed.indices[b.id]
		if j <= 0 || j >= len(c_elems) {continue}
		c := &c_elems[j]
		if c.rules.attachment.active {continue}
		same_rules, same_off := layout_engine.layout_rules_same(&b.rules, &c.rules)
		if !same_rules || !same_off {continue}
		if b.rules.intrinsic.reflow_height && !text_reflow_same(b.text, c.text) {continue}

		// Verify all direct children match 1-to-1 in order (bottom-up guarantees children are already resolved).
		cb := b.first_child
		cc := c.first_child
		children_ok := true
		for cb != 0 && cc != 0 {
			if match[cb] != cc {
				children_ok = false
				break
			}
			cb = b_elems[cb].next_sibling
			cc = c_elems[cc].next_sibling
		}
		if children_ok && cb == 0 && cc == 0 {
			match[i] = j
			any_match = true
		}
	}
	return any_match ? match : nil
}

@(private)
prepaint :: proc(state: ^State) -> bool {
	frame := &state.layout
	if frame.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	elements := frame.building.elements[:]
	t_layout := time.tick_now()
	if !try_reuse_whole_layout(frame) {
		reuse := build_layout_subtree_reuse(frame)
		prev := reuse != nil ? frame.completed.elements[:] : nil
		if !layout_engine.compute_layout(elements, {.X = frame.viewport.x, .Y = frame.viewport.y}, frame_text_reflow, prev, reuse) {return false}
	}
	state.frame_timings.layout_solve_us = f64(time.tick_since(t_layout)) / 1000.0

	t_wrap := time.tick_now()
	for &element in elements {
		if element.text == nil || element.text.pre_shaped {continue}
		t := element.text
		bw := element.geometry.bounds.width
		bh := element.geometry.bounds.height
		// Phase 4C: Auto-sizing text (binary-search font_size in [auto_size_min .. font_size]).
		if t.config.auto_size_min > 0 && t.config.auto_size_min < t.config.font_size {
			fit_w := bw
			fit_h := bh
			if element.parent > 0 && element.parent < len(elements) {
				par := &elements[element.parent]
				pw := max(par.geometry.bounds.width - par.rules.start[.X] - par.rules.end[.X], 0)
				ph := max(par.geometry.bounds.height - par.rules.start[.Y] - par.rules.end[.Y], 0)
				if pw > 0 {fit_w = fit_w > 0 ? min(fit_w, pw) : pw}
				if ph > 0 {fit_h = fit_h > 0 ? min(fit_h, ph) : ph}
			}
			if fit_w > 0 || fit_h > 0 {
				orig_size := t.config.font_size
				lo := int(t.config.auto_size_min)
				hi := int(orig_size)
				best := lo
				for lo <= hi {
					mid := lo + (hi - lo) / 2
					t.config.font_size = u16(mid)
					fits := true
					if t.config.wrap_mode == .None {
						m, mok := frame_shape(t, t.value, false)
						fits = mok && (fit_w <= 0 || m.width <= fit_w + 0.5) && (fit_h <= 0 || m.height <= fit_h + 0.5)
					} else {
						h, hok := wrap_text_cached(t, fit_w)
						fits = hok && (fit_h <= 0 || h <= fit_h + 0.5)
					}
					if fits {
						best = mid
						lo = mid + 1
					} else {
						hi = mid - 1
					}
				}
				t.config.font_size = u16(best)
				t.has_wrapped = false
			}
		}
		if !t.has_wrapped || t.wrapped_width != bw {
			if _, ok := wrap_text_cached(t, bw); !ok {return false}
			t.has_wrapped = true
			t.wrapped_width = bw
		}
		// Phase 4D: Compute exact inline embed positions for '\uFFFC' placeholders.
		if len(t.config.inline_embeds) > 0 && len(t.lines) > 0 {
			alloc := scratch_allocator(frame.building.scratch)
			positions, perr := make([][2]f32, len(t.config.inline_embeds), alloc)
			if perr == nil {
				OBJ_REPL :: "\uFFFC"
				emb_i := 0
				line_y := t.offset.y
				for run, li in t.lines {
					lh := text_line_height(t, run)
					lx := t.offset.x
					switch t.config.alignment {
					case .Left:
					case .Center: lx += (bw - run.width) * 0.5
					case .Right:  lx += bw - run.width
					}
					if len(t.line_origins) == len(t.lines) {
						lx += t.line_origins[li].x
						line_y = t.offset.y + t.line_origins[li].y
					}
					// Find each '\uFFFC' inside this line by scanning glyph gaps or measuring prefix.
					// Locate the line's substring in t.value if needed, or scan t.value directly for single-line / multi-line.
					for emb_i < len(positions) {
						// Find byte offset of the emb_i-th '\uFFFC' in t.value.
						target_off := -1
						seen := 0
						scan := 0
						for scan < len(t.value) {
							rel := strings.index(t.value[scan:], OBJ_REPL)
							if rel < 0 {break}
							if seen == emb_i {
								target_off = scan + rel
								break
							}
							seen += 1
							scan += rel + len(OBJ_REPL)
						}
						if target_off < 0 {break}
						// Compute x from the rightmost glyph before target_off on this line.
						emb := t.config.inline_embeds[emb_i]
						ex := lx
						for g in run.glyphs {
							if int(g.text_offset) < target_off {
								ex = max(ex, lx + g.bounds.x + g.bounds.width)
							}
						}
						ey := line_y + max((lh - emb.height) * 0.5, 0)
						positions[emb_i] = {ex, ey}
						emb_i += 1
						break
					}
					line_y += lh
				}
				for emb_i < len(positions) {
					emb := t.config.inline_embeds[emb_i]
					positions[emb_i] = {t.offset.x + f32(emb_i) * emb.width, t.offset.y}
					emb_i += 1
				}
				t.embed_positions = positions
			}
		}
		t.finalized = true
	}
	reflow_text_input_canvases(state)
	state.frame_timings.text_wrap_us = f64(time.tick_since(t_wrap)) / 1000.0

	t_geom := time.tick_now()
	scroll_changed := false
	for &element in elements {
		if element.clip_axes == {} {continue}
		node := &element.rules
		geometry := &element.geometry
		content := geometry.content_size + node.start + node.end
		viewport := geometry.bounds
		if .X in node.overflow {
			offset := clamp(node.child_offset[.X], min(viewport.width - content[.X], 0), 0)
			scroll_changed |= offset != node.child_offset[.X]
			node.child_offset[.X] = offset
		}
		if .Y in node.overflow {
			offset := clamp(node.child_offset[.Y], min(viewport.height - content[.Y], 0), 0)
			scroll_changed |= offset != node.child_offset[.Y]
			node.child_offset[.Y] = offset
		}
	}
	// Keep the canonical scroll offset clamped for scrollbars, virtual lists
	// and programmatic scrolling. Only the presented geometry rubber-bands or stretches.
	elastic := &state.touch.elastic
	elastic_index := frame.building.indices[elastic.owner.id]
	if elastic_index != 0 && .Scroll_Elastic in elements[elastic_index].flags {
		if .Scroll_Stretch in elements[elastic_index].flags {
			// Compose / Android 12+ GPU StretchOverscrollEffect: non-uniform scale anchored at overscrolled edge.
			dx := elastic.motion.x.value
			dy := elastic.motion.y.value
			vp_w := max(elements[elastic_index].geometry.bounds.width, f32(1))
			vp_h := max(elements[elastic_index].geometry.bounds.height, f32(1))
			sx := min(abs(dx) / vp_w, f32(0.12))
			sy := min(abs(dy) / vp_h, f32(0.12))
			if sx > 1e-4 || sy > 1e-4 {
				if ex, ok := element_extras_or_add(&frame.building, &elements[elastic_index]); ok {
					ox: f32 = dx < 0 ? 0.0 : (dx > 0 ? 1.0 : 0.5)
					oy: f32 = dy < 0 ? 0.0 : (dy > 0 ? 1.0 : 0.5)
					sc := render.transform_resolved_scale(ex.transform)
					ex.transform.scale = {sc.x * (1.0 + sx), sc.y * (1.0 + sy)}
					ex.transform.origin = {ox, oy}
				}
			}
			if scroll_changed {layout_engine.position_nodes(elements)}
		} else {
			offset := &elements[elastic_index].rules.child_offset
			canonical := offset^
			offset[.X] -= elastic.motion.x.value
			offset[.Y] -= elastic.motion.y.value
			layout_engine.position_nodes(elements)
			offset^ = canonical
		}
	} else if scroll_changed {
		layout_engine.position_nodes(elements)
	}
	resolve_text_output_geometry(state)
	ok := prepare_geometry(&frame.building, &frame.roots)
	state.frame_timings.prepare_geom_us = f64(time.tick_since(t_geom)) / 1000.0
	return ok
}

@(private)
prepare_geometry :: proc(layout: ^Element_Frame, roots: ^[dynamic]Frame_Root) -> bool {
	count := len(layout.elements)
	if reserve(&layout.order, count - 1) != nil {return false}
	clear(&layout.clips)
	clear(&layout.order)
	clear(roots)
	append(&layout.clips, Clip_Geometry{})
	append(roots, Frame_Root{})
	elements := layout.elements[:]
	for &element, index in elements {
		if index == 0 {continue}
		node := &element.rules
		geometry := &element.geometry
		bounds := frame_element_bounds(layout, &element)
		parent_clip := elements[element.parent].clip_index
		element.paint_root = elements[element.parent].paint_root
		if attachment := node.attachment; attachment.active {
			element.paint_root = index
			parent_clip = 0
			fl := element_extras(layout, &element)
			if fl != nil && fl.floating.inherit_clip {
				parent_clip = elements[attachment.target].clip_index
			}
			append(roots, Frame_Root{index, fl != nil ? fl.floating.z_index : 0})
		}
		element.parent_clip = parent_clip
		element.clip_index = parent_clip
		if element.clip_axes != {} {
			if u64(len(layout.clips)) > u64(max(u32)) {return false}
			element.clip_index = u32(len(layout.clips))
			append(&layout.clips, Clip_Geometry{
				bounds = bounds, axes = element.clip_axes, radii = element.radii,
				parent_index = parent_clip, element_id = element.id,
			})
			content := geometry.content_size + node.start + node.end
			element.scroll = {
				found = node.overflow != {}, offset = {-node.child_offset[.X], -node.child_offset[.Y]},
				content = {content[.X], content[.Y]}, viewport = {bounds.width, bounds.height},
			}
		}
	}
	frame_order(layout, roots^[:])
	return true
}

@(private)
prepaint_record_headless_layers :: proc(state: ^State) {
	if state == nil || !state.headless {return}
	frame := &state.layout.completed
	for layer in frame.layers {
		idx := frame.indices[layer.key]
		if idx == 0 {continue}
		b := frame_element_bounds(frame, &frame.elements[idx])
		density := frame.pixel_density > 0 ? frame.pixel_density : f32(1)
		w_px := u32(math.ceil(max(b.width, 0) * density))
		h_px := u32(math.ceil(max(b.height, 0) * density))
		if meta, _ := element_state(Layer_Cache_Meta, Element_ID{layer.key}, state.ctx); meta != nil {
			if w_px > 0 && h_px > 0 {
				meta^ = {width_px = w_px, height_px = h_px, valid = true}
			} else {
				meta^ = {}
			}
		}
	}
}

@(private)
frame_order :: proc(layout: ^Element_Frame, roots: []Frame_Root) {
	// Insertion sort: roots is tiny (usually 1-8 floating layers) and this avoids instantiating slice.sort_by (~25KB+).
	for i := 1; i < len(roots); i += 1 {
		key := roots[i]
		j := i - 1
		for j >= 0 && (roots[j].z > key.z || (roots[j].z == key.z && roots[j].index > key.index)) {
			roots[j + 1] = roots[j]
			j -= 1
		}
		roots[j + 1] = key
	}
	// Iterative DFS (no recursion / no arbitrary nesting depth limit) that emits
	// non-sticky flow children before sticky flow children so pinned headers paint on top.
	Order_Frame :: struct {
		index:        int,
		next_child:   int,
		sticky_phase: bool,
		has_sticky:   bool,
	}
	elements := layout.elements[:]
	stack := make([dynamic]Order_Frame, 0, 32, context.temp_allocator)
	for tree in roots {
		clear(&stack)
		root := tree.index
		if root != 0 {append(&layout.order, root)}
		append(&stack, Order_Frame{
			index      = root,
			next_child = layout_engine.flow_element(elements, elements[root].first_child),
		})
		for len(stack) > 0 {
			top := &stack[len(stack) - 1]
			child := top.next_child
			for child != 0 {
				is_sticky := elements[child].rules.sticky_top != nil
				if !top.sticky_phase {
					if is_sticky {
						top.has_sticky = true
						child = layout_engine.flow_element(elements, elements[child].next_sibling)
						continue
					}
				} else if !is_sticky {
					child = layout_engine.flow_element(elements, elements[child].next_sibling)
					continue
				}
				break
			}
			if child != 0 {
				top.next_child = layout_engine.flow_element(elements, elements[child].next_sibling)
				append(&layout.order, child)
				append(&stack, Order_Frame{
					index      = child,
					next_child = layout_engine.flow_element(elements, elements[child].first_child),
				})
				continue
			}
			if !top.sticky_phase && top.has_sticky {
				top.sticky_phase = true
				top.next_child = layout_engine.flow_element(elements, elements[top.index].first_child)
				continue
			}
			elements[top.index].subtree_end = len(layout.order)
			pop(&stack)
		}
	}
}

// Jetpack Compose BoxWithConstraints parity: synchronously computes available
// (max_w, max_h) by walking the currently open ancestor boxes on the stack.
// Falls back to `previous_bounds` when an ancestor is unconstrained (.Fit/.Grow).
available_constraints :: proc(id: ID = {}, ctx: ^Context = nil) -> (max_w, max_h: f32, known: bool) {
	state := get_context_state(ctx)
	if state == nil {return 0, 0, false}
	if state.layout.open > 0 && state.layout.open < len(state.layout.building.elements) {
		elems := state.layout.building.elements[:]
		pad_x, pad_y: f32
		pct_x, pct_y: f32 = 1.0, 1.0
		w_known, h_known: bool
		w_val, h_val: f32
		cur := state.layout.open
		for cur > 0 {
			el := &elems[cur]
			pad_x += el.rules.start[.X] + el.rules.end[.X]
			pad_y += el.rules.start[.Y] + el.rules.end[.Y]
			if !w_known {
				if el.rules.sizing[.X].mode == .Fixed {
					w_val = max(el.rules.sizing[.X].value * pct_x - pad_x, 0)
					w_known = true
				} else if el.rules.sizing[.X].mode == .Percent && el.rules.sizing[.X].value > 0 {
					pct_x *= el.rules.sizing[.X].value
				} else if el.rules.sizing[.X].max > 0 {
					w_val = max(el.rules.sizing[.X].max * pct_x - pad_x, 0)
					w_known = true
				}
			}
			if !h_known {
				if el.rules.sizing[.Y].mode == .Fixed {
					h_val = max(el.rules.sizing[.Y].value * pct_y - pad_y, 0)
					h_known = true
				} else if el.rules.sizing[.Y].mode == .Percent && el.rules.sizing[.Y].value > 0 {
					pct_y *= el.rules.sizing[.Y].value
				} else if el.rules.sizing[.Y].max > 0 {
					h_val = max(el.rules.sizing[.Y].max * pct_y - pad_y, 0)
					h_known = true
				}
			}
			if w_known && h_known {break}
			cur = el.parent
		}
		if !w_known {
			w_val = max(state.layout.building.viewport.x * pct_x - pad_x, 0)
			w_known = state.layout.building.viewport.x > 0
		}
		if !h_known {
			h_val = max(state.layout.building.viewport.y * pct_y - pad_y, 0)
			h_known = state.layout.building.viewport.y > 0
		}
		if id != {} {
			if pb, ok := previous_bounds(id, ctx); ok && pb.width > 0 && pb.height > 0 {
				return pb.width, pb.height, true
			}
		}
		return w_val, h_val, w_known && h_known
	}
	if id != {} {
		if pb, ok := previous_bounds(id, ctx); ok {
			return pb.width, pb.height, true
		}
	}
	vp := state.layout.completed.viewport
	return vp.x, vp.y, vp.x > 0 && vp.y > 0
}

@(private)
prepare_hit_geometry :: proc(frame: ^Element_Frame, interaction: ^Interaction) {
	// Registration can occur after declaring a child, e.g. for a composite
	// widget. Tab traverses declaration order, not registration or z-order.
	write := 0
	for &element in frame.elements {
		id := Element_ID{element.id}
		slot := &interaction.target_index_by_id[id]
		if slot == nil {continue}
		index := slot^
		if index != write {
			displaced := interaction.targets[write].id
			interaction.targets[write], interaction.targets[index] = interaction.targets[index], interaction.targets[write]
			interaction.target_index_by_id[displaced] = index
			slot^ = write
		}
		interaction.targets[write].clip_index = element.clip_index
		element.target_index = write + 1
		write += 1
	}
	for target in interaction.targets[write:] {delete_key(&interaction.target_index_by_id, target.id)}
	resize(&interaction.targets, write)
}

@(private)
frame_contains :: proc(layout: ^Layout, index: int, position: [2]f32, use_hit_slop: bool) -> bool {
	element := &layout.completed.elements[index]
	bounds := frame_element_bounds(&layout.completed, element)
	if use_hit_slop {
		slop := element.pointer_hit_slop
		bounds = {bounds.x - slop.x, bounds.y - slop.y, bounds.width + 2 * slop.x, bounds.height + 2 * slop.y}
	}
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.completed.clips[:], element.parent_clip, position)
}

@(private)
frame_element_bounds :: proc(frame: ^Element_Frame, element: ^Element) -> Bounds {
	bounds := element.geometry.bounds
	ex := element_extras(frame, element)
	if ex == nil || ex.floating.expand == {} {return bounds}
	expand := ex.floating.expand
	return {bounds.x - expand.x, bounds.y - expand.y,
		bounds.width + 2 * expand.x, bounds.height + 2 * expand.y}
}

@(private)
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
	bounds := clips[clip].bounds
	if position.x < bounds.x || position.x >= bounds.x + bounds.width ||
		position.y < bounds.y || position.y >= bounds.y + bounds.height {return false}
	return clip_chain_contains(clips, clips[clip].parent_index, position)
}

@(private)
clip_contains_point :: proc(clip: Clip_Geometry, position: [2]f32) -> bool {
	box := clip.bounds
	x, y := position.x - box.x, position.y - box.y
	return (!clip.axes.horizontal || (0 <= x && x < box.width)) &&
		(!clip.axes.vertical || (0 <= y && y < box.height))
}

@(private)
scroll_geometry :: proc(data: ^Element) -> (position: ^[2]f32, limit: [2]f32) {
	if data == nil || !data.scroll.found {return}
	position = &data.scroll.offset
	if .X in data.rules.overflow {limit.x = max(data.scroll.content.x - data.scroll.viewport.x, 0)}
	if .Y in data.rules.overflow {limit.y = max(data.scroll.content.y - data.scroll.viewport.y, 0)}
	return
}

previous_bounds :: proc(id: ID = {}, ctx: ^Context = nil) -> (Bounds, bool) {
	state := get_context_state(ctx)
	if state == nil {return {}, false}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	if data == nil {return {}, false}
	return frame_element_bounds(&state.layout.completed, data), true
}

// Query the solved viewport-space bounds of inline embed `embed_index` inside a text element
// (paired with `\uFFFC` placeholders in `Text_Config.inline_embeds`).
inline_embed_bounds :: proc(text_id: ID, embed_index: int, ctx: ^Context = nil) -> (Bounds, bool) {
	state := get_context_state(ctx)
	if state == nil || embed_index < 0 {return {}, false}
	element := resolve_element_id(state, text_id)
	data := completed_element(&state.layout, element.id)
	if data == nil || data.text == nil {return {}, false}
	t := data.text
	if embed_index >= len(t.embed_positions) || embed_index >= len(t.config.inline_embeds) {return {}, false}
	tb := frame_element_bounds(&state.layout.completed, data)
	pos := t.embed_positions[embed_index]
	emb := t.config.inline_embeds[embed_index]
	return {tb.x + pos.x, tb.y + pos.y, emb.width, emb.height}, true
}

get_scroll_info :: proc(id: ID = {}, ctx: ^Context = nil) -> Scroll_Info {
	state := get_context_state(ctx)
	if state == nil {return {}}
	element := resolve_element_id(state, id)
	data := completed_element(&state.layout, element.id)
	return data != nil ? data.scroll : {}
}

set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot set scroll position", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, id)
	if math.is_nan(offset.x) || math.is_nan(offset.y) || math.is_inf(offset.x) || math.is_inf(offset.y) {return}
	position, limit := scroll_geometry(completed_element(&state.layout, element.id))
	if position == nil {return}
	next := scroll_clamp(offset, limit)
	if position^ == next {return}
	position^ = next
	if state.is_frame_open {
		if building_index := state.layout.building.indices[element.id]; building_index != 0 {
			state.layout.building.elements[building_index].rules.child_offset = {.X = -next.x, .Y = -next.y}
		}
	}
	request_frame(ctx)
}

@(private)
scroll_clamp :: proc(offset, limit: [2]f32) -> [2]f32 {
	return {clamp(offset.x, 0, max(limit.x, 0)), clamp(offset.y, 0, max(limit.y, 0))}
}

get_viewport_size :: proc(ctx: ^Context = nil) -> [2]f32 {
	state := get_context_state(ctx)
	return state != nil ? state.layout.viewport : {}
}

get_pixel_density :: proc(ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	return state != nil && state.layout.pixel_density > 0 ? state.layout.pixel_density : 1
}

@(private)
hit_test_window_region :: proc(state: ^State, position: [2]f32) -> Window_Hit_Region {
	if state == nil || state.layout.geometry_stale || !state.layout.completed.has_window_hit_regions {
		return .Normal
	}
	hits := pointer_hits(&state.layout, position)
	for element := next_pointer_hit(&hits); element != nil; element = next_pointer_hit(&hits) {
		if element.target_index != 0 {return .Normal}
		if element.window_hit_region != .Normal {return element.window_hit_region}
	}
	return .Normal
}

get_window_hit_region :: proc(position: [2]f32, ctx: ^Context = nil) -> Window_Hit_Region {
	return hit_test_window_region(get_context_state(ctx), position)
}

@(private)
focus_bounds_reveal :: proc(layout: ^Layout, target: Element_ID, clip_index: u32, keyboard_inset: f32 = 0) {
	data := completed_element(layout, target.id)
	if data == nil {return}
	bounds := frame_element_bounds(&layout.completed, data)
	clip := clip_index
	for clip != 0 {
		entry := layout.completed.clips[clip]
		position, limit := scroll_geometry(completed_element(layout, entry.element_id))
		parent := entry.bounds
		if keyboard_inset > 0 && entry.axes.vertical {
			visible_bottom := layout.viewport.y - keyboard_inset - 8.0
			if visible_bottom < parent.y + parent.height {
				parent.height = max(visible_bottom - parent.y, 0)
			}
		}
		if position != nil {
			move: [2]f32
			if entry.axes.horizontal {
				if bounds.x < parent.x {move.x = parent.x - bounds.x}
				if bounds.x + bounds.width > parent.x + parent.width {
					move.x = parent.x + parent.width - bounds.x - bounds.width
				}
			}
			if entry.axes.vertical {
				if bounds.y < parent.y {move.y = parent.y - bounds.y}
				if bounds.y + bounds.height > parent.y + parent.height {
					move.y = parent.y + parent.height - bounds.y - bounds.height
				}
			}
			before := position^
			position^ = scroll_clamp(before - move, limit)
			bounds.x += before.x - position.x
			bounds.y += before.y - position.y
		}
		clip = entry.parent_index
	}
}
