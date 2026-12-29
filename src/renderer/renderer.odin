package renderer

import "core:math"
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
	subpixel_x: u8, // 0..3 quarter-pixel horizontal phase (0 = whole pixel)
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
	blur:    f32,
}

Paint_Alpha_Barrier_End :: struct {
	opacity: f32,
	blur:    f32,
}

Paint_Backdrop_Blur :: struct {
	radius: f32,
}

Transform_2D :: struct {
	translate: [2]f32,        // visual-only offset in logical px (does not reflow layout)
	scale:     [2]f32,        // {0, 0} or {1, 1} = identity (1x)
	rotate:    f32,           // radians clockwise
	origin:    Maybe([2]f32), // normalized pivot in [0..1]; nil defaults to center {0.5, 0.5}
}

transform_resolved_scale :: proc(t: Transform_2D) -> [2]f32 {
	sx := t.scale.x != 0 ? t.scale.x : 1
	sy := t.scale.y != 0 ? t.scale.y : 1
	return {sx, sy}
}

transform_resolved_origin :: proc(t: Transform_2D) -> [2]f32 {
	if o, ok := t.origin.?; ok {return o}
	return {0.5, 0.5}
}

transform_is_active :: proc(t: Transform_2D) -> bool {
	if t.translate.x != 0 || t.translate.y != 0 {return true}
	if t.rotate != 0 {return true}
	sc := transform_resolved_scale(t)
	return sc.x != 1 || sc.y != 1
}

transform_needs_matrix :: proc(t: Transform_2D) -> bool {
	if t.rotate != 0 {return true}
	sc := transform_resolved_scale(t)
	return sc.x != 1 || sc.y != 1
}

Paint_Layer_Draw :: struct {
	key:       u64,
	opacity:   f32,
	opaque:    bool,
	transform: Transform_2D,
}

Paint_Layer_Pass :: struct {
	key:           u64,
	origin:        [2]f32,
	size:          [2]f32,
	clear_color:   RGBA,
	opaque:        bool,
	blur:          f32,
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
	Paint_Backdrop_Blur,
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
	Unchanged,
	Skipped_Transient,
	Failed,
	Swapchain_Busy,
}

Painter_Stats :: struct {
	tiles_total:         u32,
	tiles_painted:       u32,
	tiles_cached:        u32,
	tile_overflows:      u32,
	commands_count:      u32,
	whole_frame_skipped: bool,
	cache_hit_ratio:     f32,
}

Painter_Debug_Config :: struct {
	force_uncached:        bool,
	highlight_dirty_tiles: bool,
}

Atlas_Stats :: struct {
	glyph_lookups:        u64,
	glyph_cache_hits:     u64,
	glyph_rasterizations: u64,
	atlas_uploads:        u64,
	atlas_pages:          u64,
	atlas_glyphs_cached:  u64,
	atlas_used_height_px: u64,
}

Renderer_Memory_Stats :: struct {
	gpu_commands:        u64,
	gpu_command_bytes:   u64,
	gpu_aux_vec4s:       u64,
	gpu_aux_bytes:       u64,
	gpu_chunks:          u64,
	coarse_bitset_bytes: u64,
	tile_list_bytes:     u64,
	tile_meta_bytes:     u64,
	tile_hash_bytes:     u64,
	dirty_tiles_bytes:   u64,
	vram_compute_bytes:  u64,
}

is_finite_bounds :: proc(bounds: Bounds) -> bool {
	return !math.is_nan(bounds.x) && !math.is_inf(bounds.x) &&
	       !math.is_nan(bounds.y) && !math.is_inf(bounds.y) &&
	       !math.is_nan(bounds.width) && !math.is_inf(bounds.width) &&
	       !math.is_nan(bounds.height) && !math.is_inf(bounds.height)
}

is_finite_clip :: proc(clip: Clip_Rect) -> bool {
	return !math.is_nan(clip.left) && !math.is_inf(clip.left) &&
	       !math.is_nan(clip.top) && !math.is_inf(clip.top) &&
	       !math.is_nan(clip.right) && !math.is_inf(clip.right) &&
	       !math.is_nan(clip.bottom) && !math.is_inf(clip.bottom)
}

clip_rect_empty :: proc(clip: Clip_Rect) -> bool {
	return !is_finite_clip(clip) || !(clip.right > clip.left && clip.bottom > clip.top)
}

color_premultiply :: proc(color: RGBA) -> RGBA {
	a := clamp(color.a, 0, 1)
	return {color.r * a, color.g * a, color.b * a, a}
}

paint_color_visible :: proc(color: Paint_Color) -> bool {
	return color.gradient != 0 || color.solid.a > 0
}
