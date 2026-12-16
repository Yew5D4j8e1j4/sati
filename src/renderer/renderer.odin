package renderer

import "core:mem"
import "../layout"

Bounds :: layout.Bounds

RGBA :: [4]f32

Insets :: struct {left, top, right, bottom: f32}

Corner_Radius :: struct {top_left, top_right, bottom_right, bottom_left: f32}

Gradient_Kind :: enum {
	None,
	Linear,
}

GRADIENT_STOP_MAX :: 4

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

Font :: u16

Glyph_Style :: enum {Bold, Italic}

Glyph_Key :: struct {
	font:       Font,
	index:      u32,
	pixel_size: u16,
	style:      bit_set[Glyph_Style],
}

Text_Glyph :: struct {
	key:         Glyph_Key,
	text_offset: i32,
	source:      Bounds,
	bounds:      Bounds,
	ink:         Maybe(RGBA),
}

Glyph_Bitmap :: struct {
	pixels: []u8,
	width, height: int,
	color: bool,
}

Glyph_Rasterizer :: struct {
	data:      rawptr,
	rasterize: proc(data: rawptr, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool),
}

IMAGE_CAPACITY :: 128

IMAGE_INDEX_STRIDE :: 1 << (size_of(int) * 4)

Image_Handle :: int

INVALID_IMAGE_HANDLE :: 0

IMAGE_BYTES_PER_PIXEL :: 4

Image_Pixels :: struct {
	pixels:          [^]u8,
	width, height:   int,
	row_pitch_bytes: int,
	premultiplied:   bool,
}

Image_Resolver :: struct {
	data:    rawptr,
	resolve: proc(data: rawptr, handle: Image_Handle) -> (Image_Pixels, bool),
}

image_handle_index :: proc(handle: Image_Handle) -> int {
	return handle > 0 ? (handle - 1) % IMAGE_INDEX_STRIDE : -1
}

image_grow :: proc(storage: ^[]$T, needed: int, allocator: mem.Allocator) -> bool {
	if needed <= len(storage^) {return true}
	if needed > max(int) / size_of(T) {return false}
	capacity := max(IMAGE_CAPACITY, len(storage^))
	for capacity < needed {
		if capacity > max(int) / size_of(T) / 2 {
			capacity = needed
			break
		}
		capacity *= 2
	}
	next, error := make([]T, capacity, allocator)
	if error != nil {return false}
	copy(next, storage^)
	delete(storage^, allocator)
	storage^ = next
	return true
}

Clip_Rect :: struct {
	left, top, right, bottom: f32,
}

Paint_Color :: struct {
	solid:    RGBA,
	gradient: u32,
}

Paint_Gradient :: struct {
	value:  Gradient,
	bounds: Bounds,
}

Paint_Shadow :: struct {
	color:        Paint_Color,
	offset:       [2]f32,
	blur, spread: f32,
	inset:        bool,
}

Paint_Rect :: struct {
	fill:          Paint_Color,
	inset:         f32,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Text :: struct {
	glyphs: []Text_Glyph,
	color:  Paint_Color,
}

Paint_Image :: struct {
	handle: Image_Handle,
	uv:     [4]f32,
}

Paint_Border :: struct {
	inset: f32,
	width: Insets,
	color: Paint_Color,
}

Paint_Line :: struct {
	a, b:          [2]f32,
	thickness:     f32,
	round_cap:     bool,
	color:         Paint_Color,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Polyline :: struct {
	start, count: u32,
	thickness:    f32,
	color:        Paint_Color,
}

Paint_Triangle :: struct {
	p0, p1, p2:    [2]f32,
	stroke_width:  f32,
	corner_radius: f32,
	color:         Paint_Color,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Arc :: struct {
	center:                   [2]f32,
	radius:                   f32,
	start_angle, sweep_angle: f32,
	thickness:                f32,
	color:                    Paint_Color,
	op:                       Shape_Combine_Op,
	smooth_radius:            f32,
}

Shape_Combine_Op :: enum u8 {
	Union,
	Subtract,
	Intersect,
	Smooth_Union,
	Smooth_Subtract,
	Smooth_Intersect,
}

Paint_Circle :: struct {
	center:        [2]f32,
	radius:        f32,
	stroke_width:  f32,
	color:         Paint_Color,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Ring :: struct {
	center:        [2]f32,
	radius:        f32,
	thickness:     f32,
	color:         Paint_Color,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Diamond :: struct {
	center:        [2]f32,
	half_size:     [2]f32,
	corner_radius: f32,
	stroke_width:  f32,
	color:         Paint_Color,
	op:            Shape_Combine_Op,
	smooth_radius: f32,
}

Paint_Shape_Group_Style :: struct {
	fill:              Paint_Color,
	outline_color:     Paint_Color,
	outline_width:     f32,
	outline_offset:    f32,
	outer_glow_color:  RGBA,
	outer_glow_radius: f32,
	inner_glow_color:  RGBA,
	inner_glow_radius: f32,
	shadow_color:      RGBA,
	shadow_offset:     [2]f32,
	shadow_blur:       f32,
	shadow_spread:     f32,
}

Paint_Shape_Group_Begin :: struct {
	member_count: u32,
}

Paint_Shape_Group_End :: struct {
	member_count: u32,
	style:        Paint_Shape_Group_Style,
}

Paint_Alpha_Barrier_Begin :: struct {
	opacity: f32,
}

Paint_Alpha_Barrier_End :: struct {
	opacity: f32,
}

Paint_Layer_Draw :: struct {
	key:     u64,
	opacity: f32,
	opaque:  bool,
}

Paint_Layer_Pass :: struct {
	key:           u64,
	origin:        [2]f32,
	size:          [2]f32,
	clear_color:   RGBA,
	opaque:        bool,
	command_start: u32,
	command_count: u32,
}

Paint_Data :: union {
	Paint_Rect,
	Paint_Text,
	Paint_Image,
	Paint_Shadow,
	Paint_Border,
	Paint_Line,
	Paint_Polyline,
	Paint_Triangle,
	Paint_Arc,
	Paint_Circle,
	Paint_Ring,
	Paint_Diamond,
	Paint_Shape_Group_Begin,
	Paint_Shape_Group_End,
	Paint_Alpha_Barrier_Begin,
	Paint_Alpha_Barrier_End,
	Paint_Layer_Draw,
}

Render_Command :: struct {
	bounds:        Bounds,
	radii:         Corner_Radius,
	clip:          Clip_Rect,
	clip_index:    u32,
	overlay_index: u32,
	data:          Paint_Data,
}

Paint_Clip_Node :: struct {
	parent: u32,
	bounds: Bounds,
	radii:  Corner_Radius,
}

Paint_Overlay_Node :: struct {
	parent:   u32,
	gradient: u32,
	tint:     [4]f32,
}

Paint_Frame :: struct {
	commands:        [dynamic]Render_Command,
	layer_passes:    [dynamic]Paint_Layer_Pass,
	layer_commands:  [dynamic]Render_Command,
	gradients:       [dynamic]Paint_Gradient,
	overlay_nodes:   [dynamic]Paint_Overlay_Node,
	clip_nodes:      [dynamic]Paint_Clip_Node,
	polyline_points: [dynamic][2]f32,
	viewport:        [2]f32,
	origin:          [2]f32,
	pixel_density:   f32,
	clear_color:     RGBA,
	opaque_backdrop: bool,
}

Render_Result :: enum {
	Presented,
	Skipped_Transient,
	Failed,
	Swapchain_Busy,
}
