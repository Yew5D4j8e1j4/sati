#+build windows
package sati

import "core:mem"
import render "renderer"
import win32 "core:sys/windows"

// DirectWrite IDWriteGlyphRunAnalysis hinted glyph rasterizer (Qt QWindowsFontEngineDirectWrite parity).
// Uses DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC + DWRITE_TEXTURE_CLEARTYPE_3x1 -> qGray + Windows contrast gamma.

@(private)
DWRITE_GLYPH_OFFSET :: struct {
	advanceOffset:  f32,
	ascenderOffset: f32,
}

@(private)
DWRITE_GLYPH_RUN :: struct {
	fontFace:      rawptr,
	fontEmSize:    f32,
	glyphCount:    u32,
	glyphIndices:  ^u16,
	glyphAdvances: ^f32,
	glyphOffsets:  ^DWRITE_GLYPH_OFFSET,
	isSideways:    win32.BOOL,
	bidiLevel:     u32,
}

@(private)
DWRITE_MATRIX :: struct {
	m11, m12: f32,
	m21, m22: f32,
	dx, dy:   f32,
}

@(private)
DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC :: u32(5)
@(private)
DWRITE_MEASURING_MODE_NATURAL           :: u32(0)
@(private)
DWRITE_GRID_FIT_MODE_DEFAULT            :: u32(0)
@(private)
DWRITE_TEXT_ANTIALIAS_MODE_CLEARTYPE    :: u32(0)
@(private)
DWRITE_TEXTURE_CLEARTYPE_3x1            :: u32(1)

@(private)
dw_create_font_face_from_path :: proc(factory2: rawptr, path: cstring, face_index: int) -> rawptr {
	if factory2 == nil || path == nil || face_index < 0 {return nil}
	wpath := win32.utf8_to_wstring(string(path), context.temp_allocator)
	u := cast(^DW_IUnknown)factory2

	// IDWriteFactory::CreateFontFileReference is vtable slot 7 (IUnknown[0..2] + Factory[3..23], index 5 -> 3+4=7).
	create_file_ref := cast(proc "system" (rawptr, win32.LPCWSTR, rawptr, ^rawptr) -> win32.HRESULT)(u.vtbl[7])
	font_file: rawptr
	if create_file_ref(factory2, wpath, nil, &font_file) < 0 || font_file == nil {return nil}
	defer dw_release(font_file)

	// IDWriteFontFile::Analyze is vtable slot 5 (IUnknown[0..2], GetRefKey=3, GetLoader=4, Analyze=5).
	fu := cast(^DW_IUnknown)font_file
	analyze := cast(proc "system" (rawptr, ^win32.BOOL, ^u32, ^u32, ^u32) -> win32.HRESULT)(fu.vtbl[5])
	is_supported: win32.BOOL
	file_type, face_type, num_faces: u32
	if analyze(font_file, &is_supported, &file_type, &face_type, &num_faces) < 0 || !is_supported {
		return nil
	}
	if u32(face_index) >= num_faces {return nil}

	// IDWriteFactory::CreateFontFace is vtable slot 9 (index 7 -> 3+6=9).
	create_face := cast(proc "system" (rawptr, u32, u32, ^rawptr, u32, u32, ^rawptr) -> win32.HRESULT)(u.vtbl[9])
	face: rawptr
	files := [1]rawptr{font_file}
	if create_face(factory2, face_type, 1, &files[0], u32(face_index), 0, &face) < 0 || face == nil {
		return nil
	}
	return face
}

@(private)
dw_create_glyph_analysis :: proc(factory2, dw_face: rawptr, glyph_id: u32, pixel_size: u16, shift_x: f32) -> rawptr {
	if factory2 == nil || dw_face == nil || glyph_id > 0xFFFF || pixel_size == 0 {return nil}
	gid := u16(glyph_id)
	adv: f32 = 0
	off := DWRITE_GLYPH_OFFSET{0, 0}
	run := DWRITE_GLYPH_RUN{
		fontFace      = dw_face,
		fontEmSize    = f32(pixel_size),
		glyphCount    = 1,
		glyphIndices  = &gid,
		glyphAdvances = &adv,
		glyphOffsets  = &off,
		isSideways    = false,
		bidiLevel     = 0,
	}
	xform := DWRITE_MATRIX{
		m11 = 1, m12 = 0,
		m21 = 0, m22 = 1,
		dx  = shift_x, dy = 0,
	}
	// IDWriteFactory2::CreateGlyphRunAnalysis is vtable slot 30.
	u := cast(^DW_IUnknown)factory2
	create_analysis := cast(proc "system" (
		this: rawptr,
		glyph_run: ^DWRITE_GLYPH_RUN,
		transform: ^DWRITE_MATRIX,
		rendering_mode: u32,
		measuring_mode: u32,
		grid_fit_mode: u32,
		antialias_mode: u32,
		baseline_x: f32,
		baseline_y: f32,
		analysis: ^rawptr,
	) -> win32.HRESULT)(u.vtbl[30])

	analysis: rawptr
	hr := create_analysis(
		factory2,
		&run,
		&xform,
		DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC,
		DWRITE_MEASURING_MODE_NATURAL,
		DWRITE_GRID_FIT_MODE_DEFAULT,
		DWRITE_TEXT_ANTIALIAS_MODE_CLEARTYPE,
		0, 0,
		&analysis,
	)
	if hr < 0 {return nil}
	return analysis
}

@(private)
dw_glyph_bounds :: proc(factory2, dw_face: rawptr, glyph_id: u32, pixel_size: u16, shift_x: f32) -> (x0, y0, x1, y1: i32, ok: bool) {
	analysis := dw_create_glyph_analysis(factory2, dw_face, glyph_id, pixel_size, shift_x)
	if analysis == nil {return 0, 0, 0, 0, false}
	defer dw_release(analysis)

	// IDWriteGlyphRunAnalysis::GetAlphaTextureBounds is vtable slot 3.
	au := cast(^DW_IUnknown)analysis
	get_bounds := cast(proc "system" (rawptr, u32, ^win32.RECT) -> win32.HRESULT)(au.vtbl[3])
	rc: win32.RECT
	if get_bounds(analysis, DWRITE_TEXTURE_CLEARTYPE_3x1, &rc) < 0 {return 0, 0, 0, 0, false}
	return i32(rc.left), i32(rc.top), i32(rc.right), i32(rc.bottom), true
}

@(private)
dw_rasterize_glyph :: proc(
	factory2, dw_face: rawptr,
	glyph_id: u32,
	pixel_size: u16,
	shift_x: f32,
	gamma_lut: ^[256]u8,
	pixels: ^[dynamic]u8,
) -> (render.Glyph_Bitmap, bool) {
	analysis := dw_create_glyph_analysis(factory2, dw_face, glyph_id, pixel_size, shift_x)
	if analysis == nil {return {}, false}
	defer dw_release(analysis)

	au := cast(^DW_IUnknown)analysis
	get_bounds := cast(proc "system" (rawptr, u32, ^win32.RECT) -> win32.HRESULT)(au.vtbl[3])
	create_tex := cast(proc "system" (rawptr, u32, ^win32.RECT, [^]u8, u32) -> win32.HRESULT)(au.vtbl[4])

	rc: win32.RECT
	if get_bounds(analysis, DWRITE_TEXTURE_CLEARTYPE_3x1, &rc) < 0 {return {}, false}
	w := int(rc.right - rc.left)
	h := int(rc.bottom - rc.top)
	if w <= 0 || h <= 0 || w > 2048 || h > 2048 {return {}, false}

	rgb_size := w * h * 3
	rgb_buf, err := make([]u8, rgb_size, context.temp_allocator)
	if err != nil {return {}, false}
	if create_tex(analysis, DWRITE_TEXTURE_CLEARTYPE_3x1, &rc, raw_data(rgb_buf), u32(rgb_size)) < 0 {
		return {}, false
	}

	count := w * h
	if non_zero_resize(pixels, count) != nil {return {}, false}
	for i in 0 ..< count {
		r := u32(rgb_buf[i * 3 + 0])
		g := u32(rgb_buf[i * 3 + 1])
		b := u32(rgb_buf[i * 3 + 2])
		// Qt qGray formula: (r*11 + g*16 + b*5) / 32 (qwindowsfontenginedirectwrite.cpp:806-818).
		gray := u8((r * 11 + g * 16 + b * 5) >> 5)
		pixels^[i] = gamma_lut != nil ? gamma_lut[gray] : gray
	}
	return {pixels = pixels^[:count], width = w, height = h, color = false}, true
}
