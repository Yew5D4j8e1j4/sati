#+build windows
package sati

import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import win32 "core:sys/windows"
import render "renderer"
import kbts "vendor:kb_text_shape"
import stbtt "vendor:stb/truetype"

// Backend-agnostic text shaping & rasterization vtable.
Text_Backend :: struct {
	data:            rawptr,
	shape_run:       proc(data: rawptr, fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	                      value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	                      right_to_left: bool) -> (Text_Run, bool),
	rasterize_glyph: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool),
	evict_font:      proc(data: rawptr, font: Font),
	shutdown:        proc(data: rawptr),
}

@(private)
Win_Font_Face :: struct {
	bytes:      []u8,
	owns_bytes: bool,
	stb:        stbtt.fontinfo,
	kb:         kbts.font,
	colr:       COLR_Table,
	dw_face:    rawptr, // IDWriteFontFace for hinted DirectWrite rasterization (local file fonts)
}

@(private)
CPU_Font_Cache :: struct {
	faces:           map[Font]Win_Font_Face,
	kb_ctx:          ^kbts.shape_context,
	kb_alloc:        mem.Allocator,
	kb_alloc_ready:  bool,
	raster_scratch:  render.Scratch,
	raster_path:     [dynamic]render.Path_Element,
	raster_rgba:     [dynamic]u32,
	scratch_inited:  bool,
	dw_fallback:     DW_Fallback_State,
	gamma_lut:       [256]u8,
	gamma_ready:     bool,
}

@(private)
win32_resolve_default_ui_font_path :: proc(alloc: mem.Allocator) -> (string, bool) {
	ncm: win32.NONCLIENTMETRICSW
	ncm.cbSize = size_of(win32.NONCLIENTMETRICSW)
	if !win32.SystemParametersInfoW(win32.SPI_GETNONCLIENTMETRICS, ncm.cbSize, &ncm, 0) {
		return "", false
	}
	wlen := 0
	for wlen < len(ncm.lfMessageFont.lfFaceName) && ncm.lfMessageFont.lfFaceName[wlen] != 0 {
		wlen += 1
	}
	if wlen == 0 {return "", false}
	family, ferr := win32.utf16_to_utf8_alloc(ncm.lfMessageFont.lfFaceName[:wlen], context.temp_allocator)
	if ferr != nil || len(family) == 0 {return "", false}

	subkey := win32.utf8_to_wstring(`SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts`, context.temp_allocator)
	hkey: win32.HKEY
	if win32.RegOpenKeyExW(win32.HKEY_LOCAL_MACHINE, subkey, 0, win32.KEY_READ, &hkey) != 0 {
		return "", false
	}
	defer win32.RegCloseKey(hkey)

	// Look for exact "<Family> (TrueType)" or "<Family> Regular (TrueType)" first.
	target_exact := strings.to_lower(family, context.temp_allocator)
	target_reg := strings.concatenate({target_exact, " regular"}, context.temp_allocator)
	name_buf: [256]u16
	data_buf: [512]u16
	for idx: win32.DWORD = 0; ; idx += 1 {
		name_len := win32.DWORD(len(name_buf))
		data_bytes := win32.DWORD(len(data_buf) * size_of(u16))
		val_type: win32.DWORD
		if win32.RegEnumValueW(hkey, idx, &name_buf[0], &name_len, nil, &val_type, cast(win32.LPBYTE)&data_buf[0], &data_bytes) != 0 {
			break
		}
		if val_type != win32.REG_SZ {continue}
		raw_name, nerr := win32.utf16_to_utf8_alloc(name_buf[:name_len], context.temp_allocator)
		if nerr != nil {continue}
		display := raw_name
		if paren := strings.index(display, " ("); paren > 0 {display = display[:paren]}
		low := strings.to_lower(display, context.temp_allocator)
		if low != target_exact && low != target_reg {continue}

		dlen := int(data_bytes) / 2
		for dlen > 0 && data_buf[dlen - 1] == 0 {dlen -= 1}
		raw_file, d_err := win32.utf16_to_utf8_alloc(data_buf[:dlen], context.temp_allocator)
		if d_err != nil || len(raw_file) == 0 {continue}
		full_path := raw_file
		if !strings.contains(raw_file, `\`) && !strings.contains(raw_file, `/`) {
			full_path = strings.concatenate({`C:\Windows\Fonts\`, raw_file}, context.temp_allocator)
		}
		if os.is_file(full_path) {
			cloned, cerr := strings.clone(full_path, alloc)
			return cloned, cerr == nil
		}
	}
	return "", false
}

@(private)
win_ensure_gamma_lut :: proc(fonts: ^Fonts) {
	if fonts.cpu_ft_cache.gamma_ready {return}
	fonts.cpu_ft_cache.gamma_ready = true
	// Query Windows ClearType/font smoothing contrast (Qt qwindowsfontdatabase.cpp:100-111).
	contrast: win32.UINT = 1400
	_ = win32.SystemParametersInfoW(win32.SPI_GETFONTSMOOTHINGCONTRAST, 0, &contrast, 0)
	gamma := f64(contrast) / 1000.0
	if gamma < 1.0 || gamma > 2.2 {gamma = 1.4}
	inv_gamma := 1.0 / gamma
	for i in 0 ..< 256 {
		if i == 0 {
			fonts.cpu_ft_cache.gamma_lut[i] = 0
		} else if i == 255 {
			fonts.cpu_ft_cache.gamma_lut[i] = 255
		} else {
			v := math.pow(f64(i) / 255.0, inv_gamma)
			fonts.cpu_ft_cache.gamma_lut[i] = u8(clamp(math.round(v * 255.0), 0.0, 255.0))
		}
	}
}

@(private)
win_font_allocator :: proc(fonts: ^Fonts) -> mem.Allocator {
	alloc := fonts.fonts.allocator
	if alloc.procedure == nil {alloc = context.allocator}
	return alloc
}

@(private)
win_ensure_kb_alloc :: proc(fonts: ^Fonts) -> (kbts.allocator_function, rawptr) {
	if !fonts.cpu_ft_cache.kb_alloc_ready {
		fonts.cpu_ft_cache.kb_alloc = win_font_allocator(fonts)
		fonts.cpu_ft_cache.kb_alloc_ready = true
	}
	return kbts.AllocatorFromOdinAllocator(&fonts.cpu_ft_cache.kb_alloc)
}

@(private)
win_validate_font_source :: proc(path: cstring, data: []u8, face_index: int) -> bool {
	if face_index < 0 {return false}
	bytes := data
	owned := false
	if path != nil {
		loaded, err := os.read_entire_file(string(path), context.temp_allocator)
		if err != nil || len(loaded) == 0 {return false}
		bytes = loaded
		owned = true
	}
	_ = owned
	if len(bytes) == 0 {return false}
	offset := stbtt.GetFontOffsetForIndex(raw_data(bytes), c.int(face_index))
	if offset < 0 {return false}
	info: stbtt.fontinfo
	return bool(stbtt.InitFont(&info, raw_data(bytes), offset))
}

@(private)
win_font_cache_get :: proc(fonts: ^Fonts, entry: ^Font_Entry) -> (^Win_Font_Face, bool) {
	if fonts == nil || entry == nil {return nil, false}
	if entry.path == nil && len(entry.memory_bytes) == 0 {return nil, false}
	if face := &fonts.cpu_ft_cache.faces[entry.handle]; face != nil {
		return face, true
	}

	alloc := win_font_allocator(fonts)
	if cap(fonts.cpu_ft_cache.faces) == 0 {
		fonts.cpu_ft_cache.faces = make(map[Font]Win_Font_Face, 16, alloc)
	}

	bytes := entry.memory_bytes
	owns_bytes := false
	if entry.path != nil {
		loaded, err := os.read_entire_file(string(entry.path), alloc)
		if err != nil || len(loaded) == 0 {return nil, false}
		bytes = loaded
		owns_bytes = true
	}

	offset := stbtt.GetFontOffsetForIndex(raw_data(bytes), c.int(entry.face_index))
	if offset < 0 {
		if owns_bytes {delete(bytes, alloc)}
		return nil, false
	}

	info: stbtt.fontinfo
	if !stbtt.InitFont(&info, raw_data(bytes), offset) {
		if owns_bytes {delete(bytes, alloc)}
		return nil, false
	}

	kb_fn, kb_data := win_ensure_kb_alloc(fonts)
	kb_font := kbts.FontFromMemory(bytes, c.int(entry.face_index), kb_fn, kb_data)
	if !kbts.FontIsValid(&kb_font) {
		kbts.FreeFont(&kb_font)
		if owns_bytes {delete(bytes, alloc)}
		return nil, false
	}

	dw := &fonts.cpu_ft_cache.dw_fallback
	if !dw.inited {dw_fallback_init(dw, alloc)}
	dw_face := entry.path != nil ? dw_create_font_face_from_path(dw.factory2, entry.path, entry.face_index) : nil

	fonts.cpu_ft_cache.faces[entry.handle] = Win_Font_Face{
		bytes      = bytes,
		owns_bytes = owns_bytes,
		stb        = info,
		kb         = kb_font,
		colr       = colr_table_parse(bytes, int(offset)),
		dw_face    = dw_face,
	}
	return &fonts.cpu_ft_cache.faces[entry.handle], true
}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {
	if state == nil || len(state.cpu_ft_cache.faces) == 0 {return}
	if face := &state.cpu_ft_cache.faces[font]; face != nil {
		if face.dw_face != nil {dw_release(face.dw_face)}
		kbts.FreeFont(&face.kb)
		if face.owns_bytes {
			delete(face.bytes, win_font_allocator(state))
		}
		delete_key(&state.cpu_ft_cache.faces, font)
	}
}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	alloc := win_font_allocator(state)
	for _, &face in state.cpu_ft_cache.faces {
		if face.dw_face != nil {dw_release(face.dw_face)}
		kbts.FreeFont(&face.kb)
		if face.owns_bytes {
			delete(face.bytes, alloc)
		}
	}
	delete(state.cpu_ft_cache.faces)
	state.cpu_ft_cache.faces = {}

	if state.cpu_ft_cache.kb_ctx != nil {
		kbts.DestroyShapeContext(state.cpu_ft_cache.kb_ctx)
		state.cpu_ft_cache.kb_ctx = nil
	}
	if state.cpu_ft_cache.scratch_inited {
		render.destroy_scratch(&state.cpu_ft_cache.raster_scratch)
		delete(state.cpu_ft_cache.raster_path)
		delete(state.cpu_ft_cache.raster_rgba)
		state.cpu_ft_cache.raster_path = nil
		state.cpu_ft_cache.raster_rgba = nil
		state.cpu_ft_cache.scratch_inited = false
	}
	dw_fallback_shutdown(&state.cpu_ft_cache.dw_fallback, alloc)
	state.cpu_ft_cache.kb_alloc_ready = false
}

// Native Windows kb_text_shape + stb_truetype (+ Sati outline rasterizer for synthetic bold/italic).
win32_text_backend :: proc(fonts: ^Fonts) -> Text_Backend {
	return {
		data            = fonts,
		shape_run       = win32_shape_run,
		rasterize_glyph = rasterize_win_glyph,
		evict_font      = proc(data: rawptr, font: Font) {cpu_font_cache_evict(cast(^Fonts)data, font)},
		shutdown        = proc(data: rawptr) {cpu_font_cache_shutdown(cast(^Fonts)data)},
	}
}

@(private)
win32_shape_run :: proc(
	_: rawptr,
	fonts: ^Fonts,
	entry: ^Font_Entry,
	pixel_size: u16,
	density, spacing: f32,
	value: string,
	allocator: mem.Allocator,
	positions: bool,
	editable: ^Text_Run_Buffer,
	right_to_left: bool,
) -> (Text_Run, bool) {
	primary_face, ok := win_font_cache_get(fonts, entry)
	if !ok || primary_face == nil {return {}, false}

	primary_scale := stbtt.ScaleForMappingEmToPixels(&primary_face.stb, f32(pixel_size))
	v_ascent, v_descent, v_line_gap: c.int
	stbtt.GetFontVMetrics(&primary_face.stb, &v_ascent, &v_descent, &v_line_gap)
	ascent_px := math.round(f32(v_ascent) * primary_scale)
	height_px := math.round(f32(v_ascent - v_descent + v_line_gap) * primary_scale)
	if height_px < 1 {height_px = f32(pixel_size)}
	ascent := ascent_px / density
	height := height_px / density

	if len(value) == 0 {
		return {height = height, ascent = ascent}, true
	}

	if fonts.cpu_ft_cache.kb_ctx == nil {
		kb_fn, kb_data := win_ensure_kb_alloc(fonts)
		fonts.cpu_ft_cache.kb_ctx = kbts.CreateShapeContext(kb_fn, kb_data)
	}
	kb_ctx := fonts.cpu_ft_cache.kb_ctx
	if kb_ctx == nil {return {}, false}

	// Segment into contiguous runs by font coverage (matching Linux HarfBuzz path).
	Seg :: struct {
		start, end: int,
		handle:     Font,
	}
	segs: [dynamic]Seg
	segs.allocator = context.temp_allocator
	primary_handle := entry.handle
	resolve_rune_handle :: proc(fonts: ^Fonts, primary_handle: Font, primary: ^Win_Font_Face, r: rune) -> Font {
		if r <= 0x20 || stbtt.FindGlyphIndex(&primary.stb, r) != 0 {
			return primary_handle
		}
		cur_entry := font_entry(fonts, primary_handle)
		if cur_entry != nil {
			for fb_handle in cur_entry.fallbacks {
				fb_entry := font_entry(fonts, fb_handle)
				if fb_entry == nil {continue}
				if fb_face, fb_ok := win_font_cache_get(fonts, fb_entry); fb_ok && fb_face != nil {
					if stbtt.FindGlyphIndex(&fb_face.stb, r) != 0 {
						return fb_handle
					}
				}
			}
		}
		// Ask DirectWrite's system font fallback once per missing codepoint and cache.
		dw := &fonts.cpu_ft_cache.dw_fallback
		alloc := win_font_allocator(fonts)
		if !dw.inited {dw_fallback_init(dw, alloc)}
		if cached, found := dw.rune_cache[r]; found {
			return cached != INVALID_FONT ? cached : primary_handle
		}
		fb_path, fb_idx, fb_ok := dw_fallback_find_file(dw, r, context.temp_allocator)
		if !fb_ok {
			dw.rune_cache[r] = INVALID_FONT
			return primary_handle
		}
		cache_key := fmt.tprintf("%s#%d", fb_path, fb_idx)
		if existing, has_path := dw.path_cache[cache_key]; has_path {
			dw.rune_cache[r] = existing
			return existing != INVALID_FONT ? existing : primary_handle
		}
		c_path, cerr := strings.clone_to_cstring(fb_path, context.temp_allocator)
		if cerr != nil {
			dw.rune_cache[r] = INVALID_FONT
			return primary_handle
		}
		if h, add_err := font_add(fonts, c_path, fb_idx, nil); add_err == .None {
			if owned_key, kerr := strings.clone(cache_key, alloc); kerr == nil {
				dw.path_cache[owned_key] = h
			}
			dw.rune_cache[r] = h
			return h
		}
		dw.rune_cache[r] = INVALID_FONT
		return primary_handle
	}
	cur_start := 0
	cur_handle := primary_handle
	have_cur := false
	for r, byte_idx in value {
		h := resolve_rune_handle(fonts, primary_handle, primary_face, r)
		if !have_cur {
			cur_start, cur_handle, have_cur = byte_idx, h, true
		} else if h != cur_handle {
			append(&segs, Seg{cur_start, byte_idx, cur_handle})
			cur_start, cur_handle = byte_idx, h
		}
	}
	if have_cur && cur_start < len(value) {
		append(&segs, Seg{cur_start, len(value), cur_handle})
	}

	Shaped_Glyph :: struct {
		gid:     u32,
		cluster: int,
		adv_px:  f32,
		ox_px:   f32,
		oy_px:   f32,
	}
	shaped_buf: [dynamic]Shaped_Glyph
	shaped_buf.allocator = context.temp_allocator

	run := Text_Run{height = height, ascent = ascent}
	pen_x_px: f32 = 0
	glyphs_dyn: [dynamic]Text_Glyph
	if positions {
		if editable != nil {
			clear(&editable.glyphs)
		} else {
			glyphs_dyn.allocator = allocator
		}
	}
	if editable != nil {
		clear(&editable.clusters)
		clear(&editable.visual_order)
	}

	para_dir: kbts.direction = right_to_left ? .KBTS_DIRECTION_RTL : .KBTS_DIRECTION_LTR

	for seg, seg_i in segs {
		seg_entry := font_entry(fonts, seg.handle)
		seg_face, seg_ok := win_font_cache_get(fonts, seg_entry)
		if !seg_ok || seg_face == nil {continue}
		scale := stbtt.ScaleForMappingEmToPixels(&seg_face.stb, f32(pixel_size))

		_ = kbts.ShapePushFont(kb_ctx, &seg_face.kb)
		kbts.ShapeBegin(kb_ctx, para_dir, .DONT_KNOW)
		kbts.ShapeUtf8WithUserId(kb_ctx, value[seg.start:seg.end], c.int(seg.start), .SOURCE_INDEX)
		kbts.ShapeEnd(kb_ctx)

		clear(&shaped_buf)
		for kb_run in kbts.ShapeRun(kb_ctx) {
			it := kb_run.Glyphs
			for g in kbts.GlyphIteratorNext(&it) {
				cluster := seg.start
				sc: kbts.shape_codepoint
				if kbts.ShapeGetShapeCodepoint(kb_ctx, g.UserIdOrCodepointIndex, &sc) {
					cluster = clamp(int(sc.UserId), seg.start, seg.end)
				}
				append(&shaped_buf, Shaped_Glyph{
					gid     = u32(g.Id),
					cluster = cluster,
					adv_px  = f32(g.AdvanceX) * scale,
					ox_px   = f32(g.OffsetX) * scale,
					oy_px   = f32(g.OffsetY) * scale,
				})
			}
		}
		_ = kbts.ShapePopFont(kb_ctx)

		n := len(shaped_buf)
		seg_x0 := pen_x_px

		for i in 0 ..< n {
			sg := shaped_buf[i]
			if positions {
				// Quarter-pixel horizontal subpixel binning (matches Rune windows.rs:19-24 & Qt).
				raw_x := pen_x_px + sg.ox_px
				q := math.floor((raw_x + 0.125) * 4.0)
				whole_x := math.floor(q / 4.0)
				sub_bin := u8(int(q) & 3)
				shift_x := f32(sub_bin) * 0.25

				x0, y0, x1, y1: c.int
				if cx0, cy0, cx1, cy1, colr_ok := colr_glyph_box(seg_face, sg.gid, scale); colr_ok {
					x0, y0, x1, y1 = cx0, cy0, cx1, cy1
					sub_bin = 0
					whole_x = math.round(raw_x)
				} else if seg_face.dw_face != nil {
					if dx0, dy0, dx1, dy1, dok := dw_glyph_bounds(fonts.cpu_ft_cache.dw_fallback.factory2, seg_face.dw_face, sg.gid, pixel_size, shift_x); dok {
						x0, y0, x1, y1 = c.int(dx0), c.int(dy0), c.int(dx1), c.int(dy1)
					} else {
						stbtt.GetGlyphBitmapBoxSubpixel(&seg_face.stb, c.int(sg.gid), scale, scale, shift_x, 0, &x0, &y0, &x1, &y1)
					}
				} else {
					stbtt.GetGlyphBitmapBoxSubpixel(&seg_face.stb, c.int(sg.gid), scale, scale, shift_x, 0, &x0, &y0, &x1, &y1)
				}
				gw := int(x1 - x0)
				gh := int(y1 - y0)
				if gw > 0 && gh > 0 {
					gx := (whole_x + f32(x0)) / density
					gy := (math.round(ascent_px - sg.oy_px) + f32(y0)) / density
					tg := Text_Glyph{
						key         = {seg.handle, sg.gid, pixel_size, {}, sub_bin},
						text_offset = i32(sg.cluster),
						source      = {0, 0, f32(gw), f32(gh)},
						bounds      = {gx, gy, f32(gw) / density, f32(gh) / density},
					}
					if editable != nil {append(&editable.glyphs, tg)} else {append(&glyphs_dyn, tg)}
				}
			}
			pen_x_px += sg.adv_px
			if i + 1 < n || seg_i + 1 < len(segs) {pen_x_px += spacing * density}
		}

		if editable != nil && n > 0 {
			x_px := seg_x0
			i := 0
			for i < n {
				cl_start := shaped_buf[i].cluster
				cl_adv: f32 = 0
				j := i
				for j < n && shaped_buf[j].cluster == cl_start {
					cl_adv += shaped_buf[j].adv_px
					if j + 1 < n || seg_i + 1 < len(segs) {cl_adv += spacing * density}
					j += 1
				}
				cl_end := seg.end
				if j < n {
					next_cl := shaped_buf[j].cluster
					if !right_to_left && next_cl > cl_start {
						cl_end = next_cl
					} else if right_to_left && i > 0 {
						prev_cl := shaped_buf[i - 1].cluster
						if prev_cl > cl_start {cl_end = prev_cl}
					}
				}
				vis_idx := len(editable.clusters)
				append(&editable.clusters, Text_Cluster{
					first        = cl_start,
					last         = clamp(cl_end, cl_start, len(value)),
					visual_index = vis_idx,
					left         = x_px / density,
					right        = (x_px + cl_adv) / density,
					rtl          = right_to_left,
				})
				append(&editable.visual_order, vis_idx)
				x_px += cl_adv
				i = j
			}
		}
	}

	run.width = pen_x_px / density
	if positions {
		run.glyphs = editable != nil ? editable.glyphs[:] : glyphs_dyn[:]
	}
	if editable != nil && len(editable.clusters) > 0 {
		if right_to_left && len(editable.clusters) > 1 {
			for a in 0 ..< len(editable.clusters) {
				for b := a + 1; b < len(editable.clusters); b += 1 {
					if editable.clusters[b].first < editable.clusters[a].first {
						editable.clusters[a], editable.clusters[b] = editable.clusters[b], editable.clusters[a]
					}
				}
			}
			for cl, log_i in editable.clusters {
				if cl.visual_index >= 0 && cl.visual_index < len(editable.visual_order) {
					editable.visual_order[cl.visual_index] = log_i
				}
			}
		}
		run.clusters = editable.clusters[:]
		run.visual_order = editable.visual_order[:]
	}
	return run, true
}

// Skia/Rune synthetic bold stroke width: ppem * lerp(1/24 at 9px .. 1/32 at 36px).
@(private)
win_synthetic_bold_stroke :: proc(ppem: f32) -> f32 {
	t := clamp((ppem - 9.0) / (36.0 - 9.0), 0.0, 1.0)
	return ppem * (1.0 / 24.0 + t * (1.0 / 32.0 - 1.0 / 24.0))
}

@(private)
rasterize_win_glyph_styled :: proc(fonts: ^Fonts, face: ^Win_Font_Face, key: render.Glyph_Key, scale: f32, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	verts: [^]stbtt.vertex
	num_verts := int(stbtt.GetGlyphShape(&face.stb, c.int(key.index), &verts))
	if num_verts <= 0 || verts == nil {return {}, false}
	defer stbtt.FreeShape(&face.stb, verts)

	alloc := win_font_allocator(fonts)
	if !fonts.cpu_ft_cache.scratch_inited {
		fonts.cpu_ft_cache.raster_scratch = render.init_scratch(alloc)
		fonts.cpu_ft_cache.raster_path = make([dynamic]render.Path_Element, 0, 64, alloc)
		fonts.cpu_ft_cache.raster_rgba = make([dynamic]u32, 0, 256, alloc)
		fonts.cpu_ft_cache.scratch_inited = true
	}

	bold := .Bold in key.style
	italic := .Italic in key.style
	lean: f64 = italic ? 0.2493280028 : 0.0 // tan(14 deg)
	stroke_w: f64 = bold ? f64(win_synthetic_bold_stroke(f32(key.pixel_size))) : 0.0
	pad := bold ? int(math.ceil(stroke_w * 0.5)) + 1 : 1
	sc := f64(scale)

	xform :: proc(vx, vy: stbtt.vertex_type, sc, lean: f64) -> render.Point {
		fx := f64(vx) * sc
		fy := f64(vy) * sc
		return {fx + fy * lean, -fy}
	}

	// Compute transformed bounding box.
	min_x := max(f64)
	min_y := max(f64)
	max_x := -max(f64)
	max_y := -max(f64)
	include_pt :: proc(p: render.Point, min_x, min_y, max_x, max_y: ^f64) {
		if p.x < min_x^ {min_x^ = p.x}
		if p.y < min_y^ {min_y^ = p.y}
		if p.x > max_x^ {max_x^ = p.x}
		if p.y > max_y^ {max_y^ = p.y}
	}
	for i in 0 ..< num_verts {
		v := verts[i]
		kind := stbtt.vmove(v.type)
		include_pt(xform(v.x, v.y, sc, lean), &min_x, &min_y, &max_x, &max_y)
		if kind == .vcurve {
			include_pt(xform(v.cx, v.cy, sc, lean), &min_x, &min_y, &max_x, &max_y)
		} else if kind == .vcubic {
			include_pt(xform(v.cx, v.cy, sc, lean), &min_x, &min_y, &max_x, &max_y)
			include_pt(xform(v.cx1, v.cy1, sc, lean), &min_x, &min_y, &max_x, &max_y)
		}
	}
	if min_x > max_x || min_y > max_y {return {}, false}

	ix0 := int(math.floor(min_x)) - pad
	iy0 := int(math.floor(min_y)) - pad
	ix1 := int(math.ceil(max_x)) + pad
	iy1 := int(math.ceil(max_y)) + pad
	w := ix1 - ix0
	h := iy1 - iy0
	if w <= 0 || h <= 0 || w > 2048 || h > 2048 {return {}, false}

	ox := -f64(ix0)
	oy := -f64(iy0)
	path := &fonts.cpu_ft_cache.raster_path
	clear(path)
	cur := render.Point{}
	in_contour := false
	for i in 0 ..< num_verts {
		v := verts[i]
		p := xform(v.x, v.y, sc, lean) + {ox, oy}
		#partial switch stbtt.vmove(v.type) {
		case .vmove:
			if in_contour {append(path, render.Close_Path{})}
			append(path, render.Move_To{point = p})
			cur = p
			in_contour = true
		case .vline:
			append(path, render.Line_To{point = p})
			cur = p
		case .vcurve:
			cp := xform(v.cx, v.cy, sc, lean) + {ox, oy}
			c1 := cur + (cp - cur) * (2.0 / 3.0)
			c2 := p + (cp - p) * (2.0 / 3.0)
			append(path, render.Cubic_To{first = c1, second = c2, end = p})
			cur = p
		case .vcubic:
			c1 := xform(v.cx, v.cy, sc, lean) + {ox, oy}
			c2 := xform(v.cx1, v.cy1, sc, lean) + {ox, oy}
			append(path, render.Cubic_To{first = c1, second = c2, end = p})
			cur = p
		}
	}
	if in_contour {append(path, render.Close_Path{})}

	count := w * h
	if non_zero_resize(&fonts.cpu_ft_cache.raster_rgba, count) != nil {return {}, false}
	mem.zero_slice(fonts.cpu_ft_cache.raster_rgba[:count])
	target := render.Target{
		pixels = fonts.cpu_ft_cache.raster_rgba[:count],
		width  = w,
		height = h,
		stride = w,
	}
	clip := render.Clip{0, 0, w, h}
	brush := render.Brush{color = 0xFFFFFFFF, composition = .Source_Over}
	_ = render.fill_path(target, &fonts.cpu_ft_cache.raster_scratch, path[:], brush, .Winding, clip, true)
	if bold {
		st := render.Stroke{
			width       = stroke_w,
			join        = .Miter,
			miter_limit = 4.0,
		}
		_ = render.stroke_path(target, &fonts.cpu_ft_cache.raster_scratch, path[:], st, brush, clip, true)
	}

	if non_zero_resize(pixels, count) != nil {return {}, false}
	for i in 0 ..< count {
		pixels^[i] = u8(fonts.cpu_ft_cache.raster_rgba[i] >> 24)
	}
	return {pixels = pixels^[:count], width = w, height = h, color = false}, true
}

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, rasterize_win_glyph}
}

@(private)
rasterize_win_glyph :: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	fonts := cast(^Fonts)data
	if fonts == nil || pixels == nil {return {}, false}
	if key.font == SYSTEM_EMOJI_FONT || key.pixel_size == 0 {return {}, false}

	entry := font_entry(fonts, key.font)
	if entry == nil || (entry.path == nil && len(entry.memory_bytes) == 0) {return {}, false}

	face, ok := win_font_cache_get(fonts, entry)
	if !ok || face == nil {return {}, false}

	scale := stbtt.ScaleForMappingEmToPixels(&face.stb, f32(key.pixel_size))
	if face.colr.valid {
		if bm, cok := rasterize_win_glyph_colr(fonts, face, key, scale, pixels); cok {
			return bm, true
		}
	}
	if key.style != {} {
		return rasterize_win_glyph_styled(fonts, face, key, scale, pixels)
	}

	win_ensure_gamma_lut(fonts)
	shift_x := f32(key.subpixel_x & 3) * 0.25
	if face.dw_face != nil {
		if bm, dok := dw_rasterize_glyph(fonts.cpu_ft_cache.dw_fallback.factory2, face.dw_face, key.index, key.pixel_size, shift_x, &fonts.cpu_ft_cache.gamma_lut, pixels); dok {
			return bm, true
		}
	}
	x0, y0, x1, y1: c.int
	stbtt.GetGlyphBitmapBoxSubpixel(&face.stb, c.int(key.index), scale, scale, shift_x, 0, &x0, &y0, &x1, &y1)
	w := int(x1 - x0)
	h := int(y1 - y0)
	if w <= 0 || h <= 0 {return {}, false}

	count := w * h
	if non_zero_resize(pixels, count) != nil {return {}, false}
	mem.zero_slice(pixels^[:count])
	stbtt.MakeGlyphBitmapSubpixel(&face.stb, raw_data(pixels^), c.int(w), c.int(h), c.int(w), scale, scale, shift_x, 0, c.int(key.index))
	for i in 0 ..< count {
		pixels^[i] = fonts.cpu_ft_cache.gamma_lut[pixels^[i]]
	}
	return {pixels = pixels^[:count], width = w, height = h, color = false}, true
}
