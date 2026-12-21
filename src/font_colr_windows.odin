#+build windows
package sati

import "core:c"
import "core:encoding/endian"
import "core:mem"
import render "renderer"
import stbtt "vendor:stb/truetype"

// OpenType COLR v0 + CPAL table parser and CPU layer rasterizer.
// Renders Windows color emoji (e.g. Segoe UI Emoji) in full premultiplied RGBA8
// using Sati's Qt-derived smooth path rasterizer (render.fill_path).

@(private)
COLR_Table :: struct {
	valid:              bool,
	colr_off:           int,
	num_base_records:   int,
	base_records_off:   int,
	layer_records_off:  int,
	num_layer_records:  int,
	cpal_colors_off:    int,
	num_palette_colors: int,
}

@(private)
ot_u16 :: proc(data: []u8, off: int) -> (u16, bool) {
	if off < 0 || off + 2 > len(data) {return 0, false}
	return endian.unchecked_get_u16be(data[off:]), true
}

@(private)
ot_u32 :: proc(data: []u8, off: int) -> (u32, bool) {
	if off < 0 || off + 4 > len(data) {return 0, false}
	return endian.unchecked_get_u32be(data[off:]), true
}

@(private)
colr_table_parse :: proc(data: []u8, font_offset: int) -> COLR_Table {
	num_tables, ok := ot_u16(data, font_offset + 4)
	if !ok {return {}}

	colr_off := -1
	cpal_off := -1
	dir_off := font_offset + 12
	for i in 0 ..< int(num_tables) {
		rec := dir_off + i * 16
		tag, tok := ot_u32(data, rec)
		tbl_off, ook := ot_u32(data, rec + 8)
		if !tok || !ook {break}
		if tag == 0x434F4C52 { // 'COLR'
			colr_off = int(tbl_off)
		} else if tag == 0x4350414C { // 'CPAL'
			cpal_off = int(tbl_off)
		}
	}
	if colr_off < 0 || cpal_off < 0 {return {}}

	// COLR header (v0 or v1 — v1 starts with the exact same v0 header fields).
	ver, vok := ot_u16(data, colr_off)
	num_base, nbok := ot_u16(data, colr_off + 2)
	base_rel, brok := ot_u32(data, colr_off + 4)
	layer_rel, lrok := ot_u32(data, colr_off + 8)
	num_layers, nlok := ot_u16(data, colr_off + 12)
	if !vok || !nbok || !brok || !lrok || !nlok || (ver != 0 && ver != 1) || num_base == 0 || num_layers == 0 {
		return {}
	}

	// CPAL header.
	cver, cvok := ot_u16(data, cpal_off)
	num_pal_entries, npeok := ot_u16(data, cpal_off + 2)
	num_palettes, npok := ot_u16(data, cpal_off + 4)
	num_color_recs, ncrok := ot_u16(data, cpal_off + 6)
	colors_rel, crok := ot_u32(data, cpal_off + 8)
	first_pal_idx, fpok := ot_u16(data, cpal_off + 12)
	if !cvok || !npeok || !npok || !ncrok || !crok || !fpok || (cver != 0 && cver != 1) || num_palettes == 0 || num_pal_entries == 0 {
		return {}
	}
	if int(first_pal_idx) + int(num_pal_entries) > int(num_color_recs) {return {}}

	colors_off := cpal_off + int(colors_rel) + int(first_pal_idx) * 4
	if colors_off + int(num_pal_entries) * 4 > len(data) {return {}}

	return COLR_Table{
		valid              = true,
		colr_off           = colr_off,
		num_base_records   = int(num_base),
		base_records_off   = colr_off + int(base_rel),
		layer_records_off  = colr_off + int(layer_rel),
		num_layer_records  = int(num_layers),
		cpal_colors_off    = colors_off,
		num_palette_colors = int(num_pal_entries),
	}
}

@(private)
colr_find_layers :: proc(t: ^COLR_Table, data: []u8, glyph_id: u32) -> (first_layer: int, num_layers: int, found: bool) {
	if t == nil || !t.valid || glyph_id > 0xFFFF {return 0, 0, false}
	target := u16(glyph_id)
	lo := 0
	hi := t.num_base_records - 1
	for lo <= hi {
		mid := lo + (hi - lo) / 2
		off := t.base_records_off + mid * 6
		gid, ok := ot_u16(data, off)
		if !ok {return 0, 0, false}
		if gid == target {
			first, ok1 := ot_u16(data, off + 2)
			count, ok2 := ot_u16(data, off + 4)
			if !ok1 || !ok2 || int(first) + int(count) > t.num_layer_records {return 0, 0, false}
			return int(first), int(count), count > 0
		} else if gid < target {
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return 0, 0, false
}

@(private)
colr_layer_color_argb :: proc(t: ^COLR_Table, data: []u8, palette_idx: u16) -> u32 {
	if palette_idx == 0xFFFF {return 0xFFFFFFFF}
	if int(palette_idx) >= t.num_palette_colors {return 0xFFFFFFFF}
	off := t.cpal_colors_off + int(palette_idx) * 4
	if off + 4 > len(data) {return 0xFFFFFFFF}
	// CPAL ColorRecord is BGRA (straight alpha). Convert to premultiplied 0xAARRGGBB.
	b := u32(data[off + 0])
	g := u32(data[off + 1])
	r := u32(data[off + 2])
	a := u32(data[off + 3])
	if a == 255 {
		return (u32(255) << 24) | (r << 16) | (g << 8) | b
	}
	if a == 0 {return 0}
	pr := (r * a + 127) / 255
	pg := (g * a + 127) / 255
	pb := (b * a + 127) / 255
	return (a << 24) | (pr << 16) | (pg << 8) | pb
}

@(private)
colr_glyph_box :: proc(face: ^Win_Font_Face, glyph_id: u32, scale: f32) -> (x0, y0, x1, y1: c.int, is_colr: bool) {
	first, count, ok := colr_find_layers(&face.colr, face.bytes, glyph_id)
	if !ok {return 0, 0, 0, 0, false}

	has_any := false
	ux0, uy0, ux1, uy1: c.int
	for i in 0 ..< count {
		off := face.colr.layer_records_off + (first + i) * 4
		lgid, lok := ot_u16(face.bytes, off)
		if !lok {continue}
		lx0, ly0, lx1, ly1: c.int
		stbtt.GetGlyphBitmapBox(&face.stb, c.int(lgid), scale, scale, &lx0, &ly0, &lx1, &ly1)
		if lx1 <= lx0 || ly1 <= ly0 {continue}
		if !has_any {
			ux0, uy0, ux1, uy1 = lx0, ly0, lx1, ly1
			has_any = true
		} else {
			if lx0 < ux0 {ux0 = lx0}
			if ly0 < uy0 {uy0 = ly0}
			if lx1 > ux1 {ux1 = lx1}
			if ly1 > uy1 {uy1 = ly1}
		}
	}
	if !has_any {return 0, 0, 0, 0, false}
	return ux0, uy0, ux1, uy1, true
}

@(private)
rasterize_win_glyph_colr :: proc(fonts: ^Fonts, face: ^Win_Font_Face, key: render.Glyph_Key, scale: f32, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	first, count, ok := colr_find_layers(&face.colr, face.bytes, key.index)
	if !ok {return {}, false}

	ux0, uy0, ux1, uy1, box_ok := colr_glyph_box(face, key.index, scale)
	if !box_ok {return {}, false}
	w := int(ux1 - ux0)
	h := int(uy1 - uy0)
	if w <= 0 || h <= 0 || w > 2048 || h > 2048 {return {}, false}

	alloc := win_font_allocator(fonts)
	if !fonts.cpu_ft_cache.scratch_inited {
		fonts.cpu_ft_cache.raster_scratch = render.init_scratch(alloc)
		fonts.cpu_ft_cache.raster_path = make([dynamic]render.Path_Element, 0, 64, alloc)
		fonts.cpu_ft_cache.raster_rgba = make([dynamic]u32, 0, 256, alloc)
		fonts.cpu_ft_cache.scratch_inited = true
	}

	px_count := w * h
	if non_zero_resize(&fonts.cpu_ft_cache.raster_rgba, px_count) != nil {return {}, false}
	mem.zero_slice(fonts.cpu_ft_cache.raster_rgba[:px_count])
	target := render.Target{
		pixels = fonts.cpu_ft_cache.raster_rgba[:px_count],
		width  = w,
		height = h,
		stride = w,
	}
	clip := render.Clip{0, 0, w, h}
	ox := -f64(ux0)
	oy := -f64(uy0)
	sc := f64(scale)
	path := &fonts.cpu_ft_cache.raster_path

	for i in 0 ..< count {
		off := face.colr.layer_records_off + (first + i) * 4
		lgid, ok1 := ot_u16(face.bytes, off)
		pidx, ok2 := ot_u16(face.bytes, off + 2)
		if !ok1 || !ok2 {continue}

		verts: [^]stbtt.vertex
		nverts := int(stbtt.GetGlyphShape(&face.stb, c.int(lgid), &verts))
		if nverts <= 0 || verts == nil {continue}

		clear(path)
		cur := render.Point{}
		in_contour := false
		for vi in 0 ..< nverts {
			v := verts[vi]
			p := render.Point{f64(v.x) * sc + ox, -f64(v.y) * sc + oy}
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
				cp := render.Point{f64(v.cx) * sc + ox, -f64(v.cy) * sc + oy}
				c1 := cur + (cp - cur) * (2.0 / 3.0)
				c2 := p + (cp - p) * (2.0 / 3.0)
				append(path, render.Cubic_To{first = c1, second = c2, end = p})
				cur = p
			case .vcubic:
				c1 := render.Point{f64(v.cx) * sc + ox, -f64(v.cy) * sc + oy}
				c2 := render.Point{f64(v.cx1) * sc + ox, -f64(v.cy1) * sc + oy}
				append(path, render.Cubic_To{first = c1, second = c2, end = p})
				cur = p
			}
		}
		if in_contour {append(path, render.Close_Path{})}
		stbtt.FreeShape(&face.stb, verts)

		color := colr_layer_color_argb(&face.colr, face.bytes, pidx)
		brush := render.Brush{color = color, composition = .Source_Over}
		_ = render.fill_path(target, &fonts.cpu_ft_cache.raster_scratch, path[:], brush, .Winding, clip, true)
	}

	// Convert premultiplied 0xAARRGGBB -> premultiplied RGBA8 for CPU renderer's bm.color path.
	if non_zero_resize(pixels, px_count * 4) != nil {return {}, false}
	for i in 0 ..< px_count {
		argb := fonts.cpu_ft_cache.raster_rgba[i]
		pixels^[i * 4 + 0] = u8((argb >> 16) & 0xFF)
		pixels^[i * 4 + 1] = u8((argb >> 8) & 0xFF)
		pixels^[i * 4 + 2] = u8(argb & 0xFF)
		pixels^[i * 4 + 3] = u8((argb >> 24) & 0xFF)
	}
	return {pixels = pixels^[:px_count * 4], width = w, height = h, color = true}, true
}
