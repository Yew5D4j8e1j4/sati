#+build windows
package sati

import "base:runtime"
import "core:mem"
import "core:strings"
import "core:unicode/utf16"
import win32 "core:sys/windows"

// Minimal DirectWrite COM wrapper for system font fallback ONLY:
// IDWriteFactory2::GetSystemFontFallback + IDWriteFontFallback::MapCharacters.
// Matches Rune (system_fonts/direct_write.rs) and Qt: asks Windows' own fallback
// table once per missing codepoint and caches the resolved font file path + face index.

foreign import dwrite_lib "system:dwrite.lib"

@(private)
@(default_calling_convention = "system")
foreign dwrite_lib {
	DWriteCreateFactory :: proc(factoryType: u32, iid: ^win32.GUID, factory: ^rawptr) -> win32.HRESULT ---
}

@(private)
DWRITE_FACTORY_TYPE_SHARED :: u32(0)

@(private)
IID_IDWriteFactory2 := win32.GUID{0x0439fc60, 0xca44, 0x4994, {0x8d, 0xee, 0x3a, 0x9a, 0xf7, 0xb7, 0x32, 0xec}}

@(private)
IID_IDWriteLocalFontFileLoader := win32.GUID{0xb2d9f3ec, 0xc9fe, 0x4a11, {0xa2, 0xec, 0xd8, 0x62, 0x08, 0xf7, 0xc0, 0xa2}}

@(private)
IID_IDWriteTextAnalysisSource := win32.GUID{0x688e1a58, 0x5094, 0x47c8, {0xad, 0xc8, 0xfb, 0xce, 0xa6, 0x0a, 0xe9, 0x2b}}

@(private)
IID_IUnknown_DW := win32.GUID{0x00000000, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}

@(private)
DW_IUnknown :: struct {
	vtbl: [^]rawptr,
}

@(private)
dw_release :: proc(obj: rawptr) {
	if obj == nil {return}
	u := cast(^DW_IUnknown)obj
	rel := cast(proc "system" (rawptr) -> u32)(u.vtbl[2])
	rel(obj)
}

@(private)
dw_query_interface :: proc(obj: rawptr, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT {
	if obj == nil {return -1}
	u := cast(^DW_IUnknown)obj
	qi := cast(proc "system" (rawptr, ^win32.GUID, ^rawptr) -> win32.HRESULT)(u.vtbl[0])
	return qi(obj, iid, out)
}

// Stack-allocated IDWriteTextAnalysisSource for a single codepoint (1-2 UTF-16 units).
@(private)
DW_Text_Source_Vtbl :: struct {
	QueryInterface:               proc "system" (this: ^DW_Text_Source, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT,
	AddRef:                       proc "system" (this: ^DW_Text_Source) -> u32,
	Release:                      proc "system" (this: ^DW_Text_Source) -> u32,
	GetTextAtPosition:            proc "system" (this: ^DW_Text_Source, pos: u32, text: ^[^]u16, length: ^u32) -> win32.HRESULT,
	GetTextBeforePosition:        proc "system" (this: ^DW_Text_Source, pos: u32, text: ^[^]u16, length: ^u32) -> win32.HRESULT,
	GetParagraphReadingDirection: proc "system" (this: ^DW_Text_Source) -> u32,
	GetLocaleName:                proc "system" (this: ^DW_Text_Source, pos: u32, length: ^u32, locale: ^win32.LPCWSTR) -> win32.HRESULT,
	GetNumberSubstitution:        proc "system" (this: ^DW_Text_Source, pos: u32, length: ^u32, sub: ^rawptr) -> win32.HRESULT,
}

@(private)
DW_Text_Source :: struct {
	vtbl:   ^DW_Text_Source_Vtbl,
	buf:    [4]u16,
	length: u32,
	locale: [6]u16, // "en-US\0"
}

@(private)
dw_src_qi :: proc "system" (this: ^DW_Text_Source, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT {
	if out == nil {return win32.HRESULT(transmute(i32)u32(win32.E_POINTER))}
	if iid^ == IID_IUnknown_DW || iid^ == IID_IDWriteTextAnalysisSource {
		out^ = this
		return 0
	}
	out^ = nil
	return win32.HRESULT(transmute(i32)u32(win32.E_NOINTERFACE))
}

@(private)
dw_src_addref :: proc "system" (_: ^DW_Text_Source) -> u32 {return 1}

@(private)
dw_src_release :: proc "system" (_: ^DW_Text_Source) -> u32 {return 1}

@(private)
dw_src_text_at :: proc "system" (this: ^DW_Text_Source, pos: u32, text: ^[^]u16, length: ^u32) -> win32.HRESULT {
	if pos >= this.length {
		text^ = nil
		length^ = 0
	} else {
		text^ = &this.buf[pos]
		length^ = this.length - pos
	}
	return 0
}

@(private)
dw_src_text_before :: proc "system" (this: ^DW_Text_Source, pos: u32, text: ^[^]u16, length: ^u32) -> win32.HRESULT {
	if pos == 0 || pos > this.length {
		text^ = nil
		length^ = 0
	} else {
		text^ = &this.buf[0]
		length^ = pos
	}
	return 0
}

@(private)
dw_src_dir :: proc "system" (_: ^DW_Text_Source) -> u32 {return 0} // DWRITE_READING_DIRECTION_LEFT_TO_RIGHT

@(private)
dw_src_locale :: proc "system" (this: ^DW_Text_Source, pos: u32, length: ^u32, locale: ^win32.LPCWSTR) -> win32.HRESULT {
	length^ = pos < this.length ? this.length - pos : 0
	locale^ = win32.LPCWSTR(&this.locale[0])
	return 0
}

@(private)
dw_src_numsub :: proc "system" (this: ^DW_Text_Source, pos: u32, length: ^u32, sub: ^rawptr) -> win32.HRESULT {
	length^ = pos < this.length ? this.length - pos : 0
	sub^ = nil
	return 0
}

@(private)
dw_text_source_vtbl := DW_Text_Source_Vtbl{
	QueryInterface               = dw_src_qi,
	AddRef                       = dw_src_addref,
	Release                      = dw_src_release,
	GetTextAtPosition            = dw_src_text_at,
	GetTextBeforePosition        = dw_src_text_before,
	GetParagraphReadingDirection = dw_src_dir,
	GetLocaleName                = dw_src_locale,
	GetNumberSubstitution        = dw_src_numsub,
}

@(private)
DW_Fallback_Key :: struct {
	path:       string,
	face_index: int,
}

@(private)
DW_Fallback_State :: struct {
	inited:       bool,
	factory2:     rawptr,
	fallback:     rawptr,
	rune_cache:   map[rune]Font,       // rune -> loaded Font handle (INVALID_FONT if none)
	path_cache:   map[string]Font,     // "path#index" -> Font handle
}

@(private)
dw_fallback_init :: proc(dw: ^DW_Fallback_State, alloc: mem.Allocator) {
	if dw == nil || dw.inited {return}
	dw.inited = true
	dw.rune_cache = make(map[rune]Font, 64, alloc)
	dw.path_cache = make(map[string]Font, 16, alloc)

	factory: rawptr
	if DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory2, &factory) < 0 || factory == nil {
		return
	}
	dw.factory2 = factory

	// IDWriteFactory2::GetSystemFontFallback is vtable slot 26.
	u := cast(^DW_IUnknown)factory
	get_fb := cast(proc "system" (rawptr, ^rawptr) -> win32.HRESULT)(u.vtbl[26])
	fb: rawptr
	if get_fb(factory, &fb) >= 0 && fb != nil {
		dw.fallback = fb
	}
}

@(private)
dw_fallback_shutdown :: proc(dw: ^DW_Fallback_State, alloc: mem.Allocator) {
	if dw == nil {return}
	if dw.fallback != nil {
		dw_release(dw.fallback)
		dw.fallback = nil
	}
	if dw.factory2 != nil {
		dw_release(dw.factory2)
		dw.factory2 = nil
	}
	for k in dw.path_cache {
		delete(k, alloc)
	}
	delete(dw.path_cache)
	delete(dw.rune_cache)
	dw^ = {}
}

// Ask DirectWrite's system font fallback which local font file covers codepoint `r`.
@(private)
dw_fallback_find_file :: proc(dw: ^DW_Fallback_State, r: rune, alloc: mem.Allocator) -> (path: string, face_index: int, ok: bool) {
	if dw == nil || dw.fallback == nil {return "", 0, false}

	src := DW_Text_Source{
		vtbl   = &dw_text_source_vtbl,
		locale = {'e', 'n', '-', 'U', 'S', 0},
	}
	r_arr := [1]rune{r}
	n16 := utf16.encode(src.buf[:], r_arr[:])
	if n16 <= 0 {return "", 0, false}
	src.length = u32(n16)

	// IDWriteFontFallback::MapCharacters is vtable slot 3.
	fb_u := cast(^DW_IUnknown)dw.fallback
	map_chars := cast(proc "system" (
		this: rawptr,
		source: ^DW_Text_Source,
		text_pos: u32,
		text_len: u32,
		base_collection: rawptr,
		base_family: win32.LPCWSTR,
		weight: u32,
		style: u32,
		stretch: u32,
		mapped_len: ^u32,
		mapped_font: ^rawptr,
		scale: ^f32,
	) -> win32.HRESULT)(fb_u.vtbl[3])

	mapped_len: u32
	mapped_font: rawptr
	scale: f32
	// DWRITE_FONT_WEIGHT_REGULAR = 400, DWRITE_FONT_STYLE_NORMAL = 0, DWRITE_FONT_STRETCH_NORMAL = 5
	hr := map_chars(dw.fallback, &src, 0, src.length, nil, nil, 400, 0, 5, &mapped_len, &mapped_font, &scale)
	if hr < 0 || mapped_font == nil {return "", 0, false}
	defer dw_release(mapped_font)

	// IDWriteFont::CreateFontFace is vtable slot 13.
	font_u := cast(^DW_IUnknown)mapped_font
	create_face := cast(proc "system" (rawptr, ^rawptr) -> win32.HRESULT)(font_u.vtbl[13])
	face: rawptr
	if create_face(mapped_font, &face) < 0 || face == nil {return "", 0, false}
	defer dw_release(face)

	// IDWriteFontFace::GetFiles is slot 4; GetIndex is slot 5.
	face_u := cast(^DW_IUnknown)face
	get_files := cast(proc "system" (rawptr, ^u32, ^rawptr) -> win32.HRESULT)(face_u.vtbl[4])
	get_index := cast(proc "system" (rawptr) -> u32)(face_u.vtbl[5])

	num_files: u32 = 0
	if get_files(face, &num_files, nil) < 0 || num_files == 0 {return "", 0, false}
	files := make([]rawptr, num_files, context.temp_allocator)
	if get_files(face, &num_files, raw_data(files)) < 0 || files[0] == nil {return "", 0, false}
	defer for f in files {dw_release(f)}

	file := files[0]
	idx := int(get_index(face))

	// IDWriteFontFile::GetReferenceKey is slot 3; GetLoader is slot 4.
	file_u := cast(^DW_IUnknown)file
	get_ref_key := cast(proc "system" (rawptr, ^rawptr, ^u32) -> win32.HRESULT)(file_u.vtbl[3])
	get_loader := cast(proc "system" (rawptr, ^rawptr) -> win32.HRESULT)(file_u.vtbl[4])

	ref_key: rawptr
	ref_key_size: u32
	if get_ref_key(file, &ref_key, &ref_key_size) < 0 || ref_key == nil {return "", 0, false}

	loader: rawptr
	if get_loader(file, &loader) < 0 || loader == nil {return "", 0, false}
	defer dw_release(loader)

	local_loader: rawptr
	if dw_query_interface(loader, &IID_IDWriteLocalFontFileLoader, &local_loader) < 0 || local_loader == nil {
		return "", 0, false
	}
	defer dw_release(local_loader)

	// IDWriteLocalFontFileLoader: GetFilePathLengthFromKey = slot 4, GetFilePathFromKey = slot 5.
	ll_u := cast(^DW_IUnknown)local_loader
	get_len := cast(proc "system" (rawptr, rawptr, u32, ^u32) -> win32.HRESULT)(ll_u.vtbl[4])
	get_path := cast(proc "system" (rawptr, rawptr, u32, [^]u16, u32) -> win32.HRESULT)(ll_u.vtbl[5])

	path_len: u32
	if get_len(local_loader, ref_key, ref_key_size, &path_len) < 0 || path_len == 0 {return "", 0, false}
	wpath := make([]u16, path_len + 1, context.temp_allocator)
	if get_path(local_loader, ref_key, ref_key_size, raw_data(wpath), path_len + 1) < 0 {return "", 0, false}

	utf8_path, err := win32.utf16_to_utf8_alloc(wpath[:path_len], alloc)
	if err != nil || len(utf8_path) == 0 {return "", 0, false}
	return utf8_path, idx, true
}
