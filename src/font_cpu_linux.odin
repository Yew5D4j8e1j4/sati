#+build linux
package sati

import "core:c"
import "core:math"
import "core:mem"
import render "renderer"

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

// Native Linux HarfBuzz + FreeType bindings (zero SDL_ttf dependency).
foreign import harfbuzz "system:harfbuzz"

@(private)
HB_Glyph_Info :: struct {
	codepoint: u32,
	mask:      u32,
	cluster:   u32,
	var1:      u32,
	var2:      u32,
}

@(private)
HB_Glyph_Position :: struct {
	x_advance: i32,
	y_advance: i32,
	x_offset:  i32,
	y_offset:  i32,
	var1:      u32,
}

@(private)
HB_DIRECTION_LTR :: c.int(4)
@(private)
HB_DIRECTION_RTL :: c.int(5)

@(private)
foreign harfbuzz {
	hb_ft_font_create_referenced :: proc "c" (ft_face: rawptr) -> rawptr ---
	hb_font_destroy :: proc "c" (font: rawptr) ---
	hb_buffer_create :: proc "c" () -> rawptr ---
	hb_buffer_destroy :: proc "c" (buf: rawptr) ---
	hb_buffer_add_utf8 :: proc "c" (buf: rawptr, text: [^]u8, text_length: c.int, item_offset: c.uint, item_length: c.int) ---
	hb_buffer_guess_segment_properties :: proc "c" (buf: rawptr) ---
	hb_buffer_set_direction :: proc "c" (buf: rawptr, dir: c.int) ---
	hb_shape :: proc "c" (font: rawptr, buf: rawptr, features: rawptr, num_features: c.uint) ---
	hb_buffer_get_glyph_infos :: proc "c" (buf: rawptr, length: ^c.uint) -> [^]HB_Glyph_Info ---
	hb_buffer_get_glyph_positions :: proc "c" (buf: rawptr, length: ^c.uint) -> [^]HB_Glyph_Position ---
}

@(private)
CPU_Font_Key :: struct {
	font:       Font,
	pixel_size: u16,
}

@(private)
CPU_Font_Face :: struct {
	ft: ^render.FT_Font,
	hb: rawptr,
}

@(private)
CPU_Font_Cache :: struct {
	faces: map[CPU_Font_Key]CPU_Font_Face,
}

@(private)
cpu_font_cache_get :: proc(fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16) -> (CPU_Font_Face, bool) {
	if fonts == nil || entry == nil || entry.path == nil || pixel_size == 0 {return {}, false}
	key := CPU_Font_Key{font = entry.handle, pixel_size = pixel_size}
	if face, exists := fonts.cpu_ft_cache.faces[key]; exists {
		return face, true
	}
	alloc := fonts.fonts.allocator
	if alloc.procedure == nil {alloc = context.allocator}
	if cap(fonts.cpu_ft_cache.faces) == 0 {
		fonts.cpu_ft_cache.faces = make(map[CPU_Font_Key]CPU_Font_Face, 16, alloc)
	}
	ft_font, ok := render.ft_open(entry.path, int(pixel_size) * 64, entry.face_index, alloc)
	if !ok {return {}, false}
	hb_font := hb_ft_font_create_referenced(render.ft_face_raw(ft_font))
	face := CPU_Font_Face{ft = ft_font, hb = hb_font}
	fonts.cpu_ft_cache.faces[key] = face
	return face, true
}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {
	if state == nil || len(state.cpu_ft_cache.faces) == 0 {return}
	to_remove := make([dynamic]CPU_Font_Key, 0, len(state.cpu_ft_cache.faces), context.temp_allocator)
	for key, face in state.cpu_ft_cache.faces {
		if key.font == font {
			if face.hb != nil {hb_font_destroy(face.hb)}
			render.ft_close(face.ft)
			append(&to_remove, key)
		}
	}
	for key in to_remove {
		delete_key(&state.cpu_ft_cache.faces, key)
	}
}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	for _, face in state.cpu_ft_cache.faces {
		if face.hb != nil {hb_font_destroy(face.hb)}
		render.ft_close(face.ft)
	}
	delete(state.cpu_ft_cache.faces)
	state.cpu_ft_cache.faces = {}
}

// Native HarfBuzz + FreeType Text_Backend (zero SDL_ttf calls).
hb_ft_text_backend :: proc(fonts: ^Fonts) -> Text_Backend {
	return {
		data            = fonts,
		shape_run       = hb_ft_shape_run,
		rasterize_glyph = rasterize_cpu_glyph,
		evict_font      = proc(data: rawptr, font: Font) {cpu_font_cache_evict(cast(^Fonts)data, font)},
		shutdown        = proc(data: rawptr) {cpu_font_cache_shutdown(cast(^Fonts)data)},
	}
}

// Shape a single-line text run directly with HarfBuzz + FreeType (zero SDL_ttf).
hb_ft_shape_run :: proc(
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
	face, ok := cpu_font_cache_get(fonts, entry, pixel_size)
	if !ok || face.hb == nil || face.ft == nil {return {}, false}

	ascent_px, height_px := render.ft_metrics(face.ft)
	ascent := ascent_px / density
	height := height_px / density
	if len(value) == 0 {
		return {height = height, ascent = ascent}, true
	}

	buf := hb_buffer_create()
	if buf == nil {return {}, false}
	defer hb_buffer_destroy(buf)
	hb_buffer_add_utf8(buf, raw_data(value), c.int(len(value)), 0, c.int(len(value)))
	hb_buffer_set_direction(buf, right_to_left ? HB_DIRECTION_RTL : HB_DIRECTION_LTR)
	hb_buffer_guess_segment_properties(buf)
	hb_shape(face.hb, buf, nil, 0)

	count: c.uint
	infos := hb_buffer_get_glyph_infos(buf, &count)
	pos_arr := hb_buffer_get_glyph_positions(buf, &count)
	n := int(count)

	run := Text_Run{height = height, ascent = ascent}
	pen_x_px: f32 = 0
	glyphs: []Text_Glyph
	if positions && n > 0 {
		if editable != nil {
			if non_zero_resize(&editable.glyphs, n) != nil {return {}, false}
			glyphs = editable.glyphs[:]
		} else {
			gerr: mem.Allocator_Error
			glyphs, gerr = make([]Text_Glyph, n, allocator)
			if gerr != nil {return {}, false}
		}
	}

	g_out := 0
	for i in 0 ..< n {
		gid := infos[i].codepoint
		gp := pos_arr[i]
		adv_px := f32(gp.x_advance) / 64.0
		ox_px := f32(gp.x_offset) / 64.0
		oy_px := f32(gp.y_offset) / 64.0

		if positions {
			if g, gok := render.ft_glyph(face.ft, gid); gok && g.mask.width > 0 && g.mask.height > 0 {
				gx := (math.round(pen_x_px + ox_px) + f32(g.left)) / density
				gy := (math.round(ascent_px - oy_px) - f32(g.top)) / density
				glyphs[g_out] = {
					key         = {entry.handle, gid, pixel_size, {}},
					text_offset = i32(infos[i].cluster),
					source      = {0, 0, f32(g.mask.width), f32(g.mask.height)},
					bounds      = {gx, gy, f32(g.mask.width) / density, f32(g.mask.height) / density},
				}
				g_out += 1
			}
		}
		pen_x_px += adv_px
		if i + 1 < n {pen_x_px += spacing * density}
	}

	run.width = pen_x_px / density
	if positions {
		run.glyphs = glyphs[:g_out]
	}
	return run, true
}

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, rasterize_cpu_glyph}
}

@(private)
rasterize_cpu_glyph :: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	fonts := cast(^Fonts)data
	if fonts == nil || pixels == nil {return {}, false}

	if key.font == SYSTEM_EMOJI_FONT || key.style != {} || key.pixel_size == 0 {
		return font_rasterize(fonts, key, pixels)
	}
	entry := font_entry(fonts, key.font)
	if entry == nil || entry.path == nil {
		return font_rasterize(fonts, key, pixels)
	}

	face, ok := cpu_font_cache_get(fonts, entry, key.pixel_size)
	if !ok {
		return font_rasterize(fonts, key, pixels)
	}

	g, gok := render.ft_glyph(face.ft, key.index)
	if !gok {
		return font_rasterize(fonts, key, pixels)
	}
	if g.mask.width <= 0 || g.mask.height <= 0 || len(g.mask.pixels) == 0 {
		return {}, false
	}
	if non_zero_resize(pixels, len(g.mask.pixels)) != nil {
		return {}, false
	}
	copy(pixels^[:], g.mask.pixels)
	return {pixels = pixels^[:], width = g.mask.width, height = g.mask.height, color = false}, true
}
