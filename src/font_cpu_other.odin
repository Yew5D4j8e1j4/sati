#+build !linux
package sati

import render "renderer"

@(private)
CPU_Font_Cache :: struct {}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {}

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, rasterize_renderer_glyph}
}
