#+build linux
package sati

import render "renderer"

@(private)
CPU_Font_Key :: struct {
	font:       Font,
	pixel_size: u16,
}

@(private)
CPU_Font_Cache :: struct {
	faces: map[CPU_Font_Key]^render.FT_Font,
}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {
	if state == nil || len(state.cpu_ft_cache.faces) == 0 {return}
	to_remove := make([dynamic]CPU_Font_Key, 0, len(state.cpu_ft_cache.faces), context.temp_allocator)
	for key, face in state.cpu_ft_cache.faces {
		if key.font == font {
			render.ft_close(face)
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
		render.ft_close(face)
	}
	delete(state.cpu_ft_cache.faces)
	state.cpu_ft_cache.faces = {}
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

	cache_key := CPU_Font_Key{font = key.font, pixel_size = key.pixel_size}
	face, exists := fonts.cpu_ft_cache.faces[cache_key]
	if !exists {
		alloc := fonts.fonts.allocator
		if alloc.procedure == nil {alloc = context.allocator}
		if cap(fonts.cpu_ft_cache.faces) == 0 {
			fonts.cpu_ft_cache.faces = make(map[CPU_Font_Key]^render.FT_Font, 16, alloc)
		}
		opened, ok := render.ft_open(entry.path, int(key.pixel_size) * 64, entry.face_index, alloc)
		if !ok {
			return font_rasterize(fonts, key, pixels)
		}
		fonts.cpu_ft_cache.faces[cache_key] = opened
		face = opened
	}

	g, ok := render.ft_glyph(face, key.index)
	if !ok {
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
