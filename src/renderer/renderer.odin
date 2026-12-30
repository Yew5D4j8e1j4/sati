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
	Radial,
	Sweep,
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
	revision:        u32,
	vk_image_view:   u64, // non-zero = external app-owned vk.ImageView (zero-copy GPU canvas)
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
	glyphs:    []Text_Glyph,
	color:     Paint_Color,
	text:      string,
	font_size: u16,
}

Paint_Image :: struct {
	handle:   Image_Handle,
	uv:       [4]f32,
	revision: u32,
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

Shader_Handle :: u32

INVALID_SHADER_HANDLE :: Shader_Handle(0)

Shader_CPU_Fallback :: #type proc(x, y, w, h: f32, uniforms: [16]f32) -> RGBA

Shader_Desc :: struct {
	spirv:        []u32,
	revision:     u32,
	cpu_fallback: Shader_CPU_Fallback,
}

Shader_Resolver :: struct {
	data:    rawptr,
	resolve: proc(data: rawptr, handle: Shader_Handle) -> (Shader_Desc, bool),
}

Paint_Shader :: struct {
	handle:   Shader_Handle,
	uniforms: [16]f32,
}

Transform_2D :: struct {
	translate:   [2]f32,        // visual-only offset in logical px (does not reflow layout)
	scale:       [2]f32,        // {0, 0} or {1, 1} = identity (1x)
	rotate:      f32,           // radians clockwise around Z axis
	origin:      Maybe([2]f32), // normalized pivot in [0..1]; nil defaults to center {0.5, 0.5}
	skew:        [2]f32,        // radians {skew_x, skew_y}
	rotate_x:    f32,           // 3D pitch in radians around X axis
	rotate_y:    f32,           // 3D yaw in radians around Y axis
	perspective: f32,           // perspective focal distance in logical px (e.g. 800); 0 = orthographic
}

Transform_3D :: Transform_2D

Transform_Homography :: struct {
	// Forward 3x3 homography mapping local offset (lx, ly, 1) -> (wx*w, wy*w, w):
	//   [ h00 h01 0 ]
	//   [ h10 h11 0 ]
	//   [ h20 h21 1 ]
	h00, h01: f64,
	h10, h11: f64,
	h20, h21: f64,
	// Inverse 3x3 homography mapping screen offset (dx, dy, 1) -> (lx*w, ly*w, w):
	inv00, inv01: f64,
	inv10, inv11: f64,
	inv20, inv21: f64,
	valid:        bool,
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
	return transform_needs_matrix(t)
}

transform_needs_matrix :: proc(t: Transform_2D) -> bool {
	if t.rotate != 0 || t.rotate_x != 0 || t.rotate_y != 0 || t.skew.x != 0 || t.skew.y != 0 {return true}
	sc := transform_resolved_scale(t)
	return sc.x != 1 || sc.y != 1
}

// Builds the exact 3x3 projective homography and its analytical inverse for
// perspective(d) * rotateY(ry) * rotateX(rx) * rotateZ(rz) * skew(kx, ky) * scale(sx, sy).
transform_compute_homography :: proc(t: Transform_2D, scale: f64) -> Transform_Homography {
	sc := transform_resolved_scale(t)
	sx := f64(sc.x)
	sy := f64(sc.y)
	if abs(sx) < 1e-4 || abs(sy) < 1e-4 {return {}}

	tx_k := t.skew.x != 0 ? math.tan_f64(f64(t.skew.x)) : 0.0
	ty_k := t.skew.y != 0 ? math.tan_f64(f64(t.skew.y)) : 0.0

	// M_sk = skew * scale
	a00 := sx
	a01 := tx_k * sy
	a10 := ty_k * sx
	a11 := sy

	// Rotate Z
	cz := math.cos_f64(f64(t.rotate))
	sz := math.sin_f64(f64(t.rotate))
	b00 := cz * a00 - sz * a10
	b01 := cz * a01 - sz * a11
	b10 := sz * a00 + cz * a10
	b11 := sz * a01 + cz * a11

	// Rotate X (pitch): y' = cx*y, z' = sx_r*y
	cx := math.cos_f64(f64(t.rotate_x))
	sx_r := math.sin_f64(f64(t.rotate_x))
	c00 := b00
	c01 := b01
	c10 := cx * b10
	c11 := cx * b11
	c20 := sx_r * b10
	c21 := sx_r * b11

	// Rotate Y (yaw): x'' = cy*x' + sy_r*z', z'' = -sy_r*x' + cy*z'
	cy := math.cos_f64(f64(t.rotate_y))
	sy_r := math.sin_f64(f64(t.rotate_y))
	h00 := cy * c00 + sy_r * c20
	h01 := cy * c01 + sy_r * c21
	h10 := c10
	h11 := c11
	z20 := -sy_r * c00 + cy * c20
	z21 := -sy_r * c01 + cy * c21

	inv_d := (t.perspective > 1e-3 && scale > 0) ? (-1.0 / (f64(t.perspective) * scale)) : 0.0
	h20 := z20 * inv_d
	h21 := z21 * inv_d

	det := h00 * h11 - h01 * h10
	if abs(det) < 1e-8 {return {}}
	inv_det := 1.0 / det

	return Transform_Homography{
		h00   = h00,
		h01   = h01,
		h10   = h10,
		h11   = h11,
		h20   = h20,
		h21   = h21,
		inv00 = h11 * inv_det,
		inv01 = -h01 * inv_det,
		inv10 = -h10 * inv_det,
		inv11 = h00 * inv_det,
		inv20 = (h10 * h21 - h11 * h20) * inv_det,
		inv21 = (h01 * h20 - h00 * h21) * inv_det,
		valid = true,
	}
}

transform_project_aabb :: proc(
	h: Transform_Homography,
	rx, ry, rw, rh: f64,
	psx, psy, pdx, pdy: f64,
) -> (min_x, min_y, max_x, max_y: f64, ok: bool) {
	corners := [4][2]f64{
		{rx, ry},
		{rx + rw, ry},
		{rx + rw, ry + rh},
		{rx, ry + rh},
	}
	min_x, min_y = max(f64), max(f64)
	max_x, max_y = -max(f64), -max(f64)
	any_valid := false
	for pt in corners {
		lx := pt.x - psx
		ly := pt.y - psy
		w := h.h20 * lx + h.h21 * ly + 1.0
		if w <= 1e-3 {w = 1e-3}
		wx := pdx + (h.h00 * lx + h.h01 * ly) / w
		wy := pdy + (h.h10 * lx + h.h11 * ly) / w
		min_x = min(min_x, wx)
		min_y = min(min_y, wy)
		max_x = max(max_x, wx)
		max_y = max(max_y, wy)
		any_valid = true
	}
	return min_x, min_y, max_x, max_y, any_valid
}

Blend_Mode :: enum u8 {
	Normal,          // Source_Over (default)
	Multiply,        // W3C / Qt Multiply
	Screen,          // W3C / Qt Screen
	Overlay,         // W3C / Qt Overlay
	Darken,          // W3C / Qt Darken
	Lighten,         // W3C / Qt Lighten
	Difference,      // W3C / Qt Difference
	Destination_In,  // Keeps destination only where source alpha > 0 (mask)
	Destination_Out, // Erases destination where source alpha > 0 (cutout)
}

Color_Filter :: struct {
	brightness: f32, // 0 = default (1.0x); >0 scales RGB
	contrast:   f32, // 0 = default (1.0x); >0 scales around 0.5
	saturation: f32, // 0 = default (1.0x); >0 scales chroma
	grayscale:  f32, // 0..1
	sepia:      f32, // 0..1
	invert:     f32, // 0..1
	hue_rotate: f32, // degrees
}

color_filter_is_active :: proc(f: Color_Filter) -> bool {
	return (f.brightness > 0 && f.brightness != 1) ||
		(f.contrast > 0 && f.contrast != 1) ||
		(f.saturation > 0 && f.saturation != 1) ||
		f.grayscale > 0 || f.sepia > 0 || f.invert > 0 || f.hue_rotate != 0
}

// Compose a CSS-compatible Color_Filter into a 3x4 affine RGB matrix (row-major: out = M * [r,g,b,1]).
color_filter_matrix :: proc(f: Color_Filter) -> [3][4]f32 {
	m := [3][4]f32{
		{1, 0, 0, 0},
		{0, 1, 0, 0},
		{0, 0, 1, 0},
	}
	mul_mat :: proc(a, b: [3][4]f32) -> (out: [3][4]f32) {
		for r in 0 ..< 3 {
			for c in 0 ..< 3 {
				out[r][c] = a[r][0] * b[0][c] + a[r][1] * b[1][c] + a[r][2] * b[2][c]
			}
			out[r][3] = a[r][0] * b[0][3] + a[r][1] * b[1][3] + a[r][2] * b[2][3] + a[r][3]
		}
		return
	}
	if f.grayscale > 0 {
		g := clamp(f.grayscale, 0, 1)
		ig := 1 - g
		gm := [3][4]f32{
			{0.2126 * g + ig, 0.7152 * g,      0.0722 * g,      0},
			{0.2126 * g,      0.7152 * g + ig, 0.0722 * g,      0},
			{0.2126 * g,      0.7152 * g,      0.0722 * g + ig, 0},
		}
		m = mul_mat(gm, m)
	}
	if f.sepia > 0 {
		s := clamp(f.sepia, 0, 1)
		is := 1 - s
		sm := [3][4]f32{
			{0.393 * s + is, 0.769 * s,      0.189 * s,      0},
			{0.349 * s,      0.686 * s + is, 0.168 * s,      0},
			{0.272 * s,      0.534 * s,      0.131 * s + is, 0},
		}
		m = mul_mat(sm, m)
	}
	if f.saturation > 0 && f.saturation != 1 {
		s := max(f.saturation, 0)
		sr := (1 - s) * 0.2126
		sg := (1 - s) * 0.7152
		sb := (1 - s) * 0.0722
		satm := [3][4]f32{
			{sr + s, sg,     sb,     0},
			{sr,     sg + s, sb,     0},
			{sr,     sg,     sb + s, 0},
		}
		m = mul_mat(satm, m)
	}
	if f.hue_rotate != 0 {
		rad := f.hue_rotate * (3.14159265358979323846 / 180.0)
		// Standard W3C SVG feColorMatrix hueRotate
		c := cos_f32_approx(rad)
		s := sin_f32_approx(rad)
		hm := [3][4]f32{
			{0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0},
			{0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0},
			{0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0},
		}
		m = mul_mat(hm, m)
	}
	if f.invert > 0 {
		iv := clamp(f.invert, 0, 1)
		k := 1 - 2 * iv
		im := [3][4]f32{
			{k, 0, 0, iv},
			{0, k, 0, iv},
			{0, 0, k, iv},
		}
		m = mul_mat(im, m)
	}
	if f.contrast > 0 && f.contrast != 1 {
		c := max(f.contrast, 0)
		t := 0.5 * (1 - c)
		cm := [3][4]f32{
			{c, 0, 0, t},
			{0, c, 0, t},
			{0, 0, c, t},
		}
		m = mul_mat(cm, m)
	}
	if f.brightness > 0 && f.brightness != 1 {
		b := max(f.brightness, 0)
		bm := [3][4]f32{
			{b, 0, 0, 0},
			{0, b, 0, 0},
			{0, 0, b, 0},
		}
		m = mul_mat(bm, m)
	}
	return m
}

@(private)
cos_f32_approx :: proc(x: f32) -> f32 {
	// Wrap to [-PI, PI] and evaluate 6th-order minimax/Taylor cosine (exact to <1e-5).
	PI :: f32(3.14159265358979323846)
	TAU :: PI * 2
	v := x
	for v > PI {v -= TAU}
	for v < -PI {v += TAU}
	v2 := v * v
	return 1 - v2 * (0.5 - v2 * (1.0 / 24.0 - v2 * (1.0 / 720.0 - v2 * (1.0 / 40320.0))))
}

@(private)
sin_f32_approx :: proc(x: f32) -> f32 {
	return cos_f32_approx(x - 1.57079632679489661923)
}

Path_Verb_Kind :: enum u8 {
	Move_To,
	Line_To,
	Cubic_To,
	Close,
}

Path_Verb :: struct {
	kind:       Path_Verb_Kind,
	p0, p1, p2: [2]f32, // Move_To/Line_To use p0; Cubic_To uses p0(cp1), p1(cp2), p2(end)
}

Path_Fill_Rule :: enum u8 {
	Non_Zero,
	Even_Odd,
}

Path_Line_Cap :: enum u8 {
	Flat,
	Square,
	Round,
}

Path_Line_Join :: enum u8 {
	Miter,
	Bevel,
	Round,
}

Path_Stroke :: struct {
	width:       f32,
	cap:         Path_Line_Cap,
	join:        Path_Line_Join,
	miter_limit: f32, // 0 defaults to 4.0 (SVG/Qt standard)
	dash_len:    f32, // > 0 enables dashed stroke
	gap_len:     f32, // defaults to dash_len when <= 0
	dash_offset: f32,
}

Paint_Path :: struct {
	start:     u32,
	count:     u32,
	color:     Paint_Color,
	fill_rule: Path_Fill_Rule,
	is_stroke: bool,
	stroke:    Path_Stroke,
}

Paint_Layer_Draw :: struct {
	key:           u64,
	opacity:       f32,
	opaque:        bool,
	transform:     Transform_2D,
	blend_mode:    Blend_Mode,
	color_filter:  Color_Filter,
	mask_gradient: u32, // 1-based Paint_Frame.gradients index (0 = no mask)
}

Paint_Layer_Pass :: struct {
	key:             u64,
	origin:          [2]f32,
	size:            [2]f32,
	clear_color:     RGBA,
	opaque:          bool,
	blur:            f32,
	clip_path_start: u32,
	clip_path_count: u32,
	clip_path_rule:  Path_Fill_Rule,
	command_start:   u32,
	command_count:   u32,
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
	Paint_Path,
	Paint_Shape_Group_Begin,
	Paint_Shape_Group_End,
	Paint_Alpha_Barrier_Begin,
	Paint_Alpha_Barrier_End,
	Paint_Backdrop_Blur,
	Paint_Shader,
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

Paint_Scroll_Blit :: struct {
	rect:      Clip_Rect, // Full scroll blit viewport rect in logical units
	preserved: Clip_Rect, // Verified-clean shifted destination sub-rect in logical units
	delta:     [2]f32,    // Logical-unit pixel shift: prev_offset - cur_offset
	active:    bool,
}

// Convert Paint_Scroll_Blit logical coordinates into exact clamped device-pixel
// destination rect [l, t, r, b] and integer pixel shift (dx, dy) such that both
// dst=[l,t,r,b] and src=[l-dx, t-dy, r-dx, b-dy] lie strictly inside [0, width] x [0, height].
scroll_blit_pixel_bounds :: proc(frame: ^Paint_Frame, width, height: int) -> (dst: [4]int, dx, dy: int, ok: bool) {
	if frame == nil || !frame.scroll_blit.active || width <= 0 || height <= 0 {return}
	sb := frame.scroll_blit
	scale := f64(frame.pixel_density > 0 ? frame.pixel_density : 1.0)
	ox, oy := f64(frame.origin.x), f64(frame.origin.y)
	dx_f := f64(sb.delta.x) * scale
	dy_f := f64(sb.delta.y) * scale
	dx = int(math.round(dx_f))
	dy = int(math.round(dy_f))
	if abs(dx_f - f64(dx)) > 1e-2 || abs(dy_f - f64(dy)) > 1e-2 {return}
	if dx == 0 && dy == 0 {return}

	l := int(math.ceil((f64(sb.preserved.left) - ox) * scale))
	t := int(math.ceil((f64(sb.preserved.top) - oy) * scale))
	r := int(math.floor((f64(sb.preserved.right) - ox) * scale))
	b := int(math.floor((f64(sb.preserved.bottom) - oy) * scale))

	// Clamp so both dst and src = dst - (dx, dy) are strictly in-bounds.
	l = max(l, max(0, dx))
	t = max(t, max(0, dy))
	r = min(r, min(width, width + dx))
	b = min(b, min(height, height + dy))
	if r - l < 32 || b - t < 32 {return}
	return {l, t, r, b}, dx, dy, true
}

Paint_Frame :: struct {
	commands:        [dynamic]Render_Command,
	layer_passes:    [dynamic]Paint_Layer_Pass,
	layer_commands:  [dynamic]Render_Command,
	gradients:       [dynamic]Paint_Gradient,
	overlay_nodes:   [dynamic]Paint_Overlay_Node,
	clip_nodes:      [dynamic]Paint_Clip_Node,
	polyline_points: [dynamic][2]f32,
	path_verbs:      [dynamic]Path_Verb,
	viewport:        [2]f32,
	origin:          [2]f32,
	pixel_density:   f32,
	clear_color:     RGBA,
	opaque_backdrop: bool,
	scroll_blit:     Paint_Scroll_Blit,
	shaders:         Shader_Resolver,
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
